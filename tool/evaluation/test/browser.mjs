import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { text } from 'node:stream/consumers';
import readline from 'node:readline';
import { setTimeout as delay } from 'node:timers/promises';

const [profile, expected] = process.argv.slice(2);
const { email, code } = JSON.parse(await text(process.stdin));
const chrome = spawn(process.env.CHROME_EXECUTABLE || 'google-chrome', [
  '--headless=new', '--force-renderer-accessibility', '--remote-debugging-port=0',
  '--disable-background-networking', '--disable-extensions', '--no-first-run',
  `--user-data-dir=${profile}`, 'about:blank',
], { stdio: ['ignore', 'ignore', 'pipe'] });
const exited = once(chrome, 'exit');
const timeout = setTimeout(() => {
  console.error('Chrome did not finish the local snapshot, WebSocket and rendering checks');
  chrome.kill('SIGKILL');
  process.exitCode = 1;
}, 180_000);

function check(condition, what) {
  if (!condition) throw Error(`Sign-in check failed: ${what}`);
}

/**
 * Signs in from the console page and opens Incidents with the real cookie.
 * console_sign_in.mjs drives the forms.
 */
async function signIn(send, firstCookie, listed) {
  const evaluate = async expression => {
    const { result, exceptionDetails } = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
    if (exceptionDetails) throw Error(`The page failed: ${exceptionDetails.exception?.description}`);
    return result.value;
  };
  const call = (path, body = {}, headers = { 'x-serverpod-auth-mode': 'cookie' }) => evaluate(`
    fetch('http://127.0.0.1:18080/${path}', {
      method: 'POST',
      credentials: 'include',
      headers: { 'content-type': 'application/json', ...${JSON.stringify(headers)} },
      body: ${JSON.stringify(JSON.stringify(body))},
    }).then(async reply => ({ status: reply.status, text: await reply.text() }))`);
  const cookies = async () => (await send('Network.getCookies', { urls: ['http://127.0.0.1:18080/'] })).cookies;
  const readsSelf = async () => {
    const { status, text } = await call('me/get');
    return status === 200 && JSON.parse(text).email === email;
  };

  check(await evaluate('location.origin') === 'http://127.0.0.1:18082', 'page origin');
  check(!await readsSelf(), 'no access before sign-in');
  const signedIn = await call('codeSignIn/signIn', { email, code });
  check(signedIn.status === 200, `sign-in answered ${signedIn.status}`);
  const [cookie, ...others] = await cookies();
  check(cookie && others.length === 0, 'exactly one cookie');
  check(cookie.httpOnly && cookie.sameSite === 'Lax' && cookie.path === '/' && cookie.domain === '127.0.0.1', 'cookie attributes');
  check(/;\s*max-age=604800(;|$)/i.test(await firstCookie), 'the cookie lasts seven days');
  check(!signedIn.text.includes(cookie.value), 'the reply hides the session');
  const visible = () => evaluate('JSON.stringify([document.cookie, { ...localStorage }, { ...sessionStorage }])');
  check(!(await visible()).includes(cookie.value), 'script and storage hide the session');
  check(await readsSelf(), 'access after sign-in');
  check((await call('me/get', {}, {})).status === 401, 'the cookie alone is not enough');

  check(!listed(), 'no list before sign-in');
  await send('Page.navigate', { url: 'http://127.0.0.1:18082/incidents' });
  return { call, cookie, cookies, readsSelf, visible };
}

/** Continues on the page that [signIn] opened. */
async function cookieSurvivesReloadButNotSignOut(send, { call, cookie, cookies, readsSelf, visible }) {
  check(await readsSelf(), 'access after reload');
  check(!(await visible()).includes(cookie.value), 'script and storage hide the session after reload');
  check((await call('codeSignIn/signIn', { email, code })).status === 400, 'a used code is refused');
  check(await readsSelf(), 'a refused code keeps the session');

  check((await call('serverpod_auth_core.status/signOutDevice')).status === 200, 'sign-out');
  check(!await readsSelf(), 'no access after sign-out');
  await send('Network.setCookie', { url: 'http://127.0.0.1:18080/', name: cookie.name, value: cookie.value, httpOnly: true });
  check((await cookies()).some(({ value }) => value === cookie.value), 'the old cookie is back');
  check(!await readsSelf(), 'the old cookie is worthless');
  console.log('cookie survives reload but not sign-out');
}

let socket;
try {
  const lines = readline.createInterface({ input: chrome.stderr });
  let debuggerUrl;
  for await (const line of lines) {
    if (line.startsWith('DevTools listening on ')) {
      debuggerUrl = new URL(line.slice('DevTools listening on '.length));
      break;
    }
  }
  if (!debuggerUrl) throw Error('Chrome failed to start its debugger');
  chrome.stderr.resume();
  const pages = await (await fetch(`http://${debuggerUrl.host}/json/list`)).json();
  const page = pages.find(({ type }) => type === 'page');
  if (!page) throw Error('Chrome debugger returned no page');
  socket = new WebSocket(page.webSocketDebuggerUrl);
  await once(socket, 'open');
  let id = 0;
  const replies = new Map();
  const send = (method, params = {}) => new Promise((resolve, reject) => {
    replies.set(++id, { resolve, reject });
    socket.send(JSON.stringify({ id, method, params }));
  });
  const sockets = new Set();
  const snapshots = new Set();
  const snapshot = Promise.withResolvers();
  const upgrade = Promise.withResolvers();
  const loading = Promise.withResolvers();
  const identity = Promise.withResolvers();
  let listed = false;
  const firstCookie = Promise.withResolvers();
  const connected = Promise.all([snapshot.promise, upgrade.promise]);
  connected.catch(() => {});
  loading.promise.catch(() => {});
  identity.promise.catch(() => {});
  socket.addEventListener('close', () => {
    const stopped = new Error('Chrome debugger closed before the test completed');
    snapshot.reject(stopped);
    upgrade.reject(stopped);
    loading.reject(stopped);
    identity.reject(stopped);
    for (const { reject } of replies.values()) reject(stopped);
  });
  socket.addEventListener('message', ({ data }) => {
    const { id, error, result, method, params } = JSON.parse(data);
    if (replies.has(id)) {
      const { resolve, reject } = replies.get(id);
      replies.delete(id);
      if (error) reject(Error(error.message)); else resolve(result);
      return;
    }
    if (method === 'Network.webSocketCreated') {
      const url = new URL(params.url);
      if (url.origin === 'ws://127.0.0.1:18080' && url.pathname === '/v1/websocket') {
        sockets.add(params.requestId);
        listed = true;
      }
    }
    if (method === 'Network.requestWillBeSent' && /^\/(alert|incident)Console\//.test(new URL(params.request.url).pathname)) listed = true;
    if (method === 'Network.webSocketHandshakeResponseReceived' && sockets.has(params.requestId) && params.response.status === 101) {
      upgrade.resolve();
    }
    if (method === 'Network.responseReceived' && params.type !== 'Preflight' && params.response.url === 'http://127.0.0.1:18080/me/get') {
      identity.resolve(params.response.status);
    }
    // The preflight has the same address and no body.
    if (method === 'Network.responseReceived' && params.type !== 'Preflight' && params.response.url === 'http://127.0.0.1:18080/incidentConsole/snapshot' && params.response.status === 200) {
      snapshots.add(params.requestId);
    }
    if (method === 'Network.loadingFinished' && snapshots.delete(params.requestId)) snapshot.resolve(params.requestId);
    if (method === 'Network.responseReceivedExtraInfo') {
      const header = Object.keys(params.headers).find(name => name.toLowerCase() === 'set-cookie');
      if (header) firstCookie.resolve(params.headers[header]);
    }
    if (method === 'Page.loadEventFired') loading.resolve();
  });
  await send('Network.enable');
  await send('Page.enable');
  await send('Accessibility.enable');
  await send('Page.navigate', { url: 'http://127.0.0.1:18082/incidents' });
  await loading.promise;
  // Until the console has its own answer, it would take this script's session for its reader's.
  check(await identity.promise === 401, 'the console asks who is signed in and is refused');
  const session = await signIn(send, firstCookie.promise, () => listed);
  const [snapshotRequest] = await connected;
  if (expected === '--sign-in') {
    await cookieSurvivesReloadButNotSignOut(send, session);
  } else if (expected) {
    const { body, base64Encoded } = await send('Network.getResponseBody', { requestId: snapshotRequest });
    const data = base64Encoded ? Buffer.from(body, 'base64').toString() : body;
    if (!data.includes(expected)) throw Error('Chrome received a snapshot without the fixture incident');
    let activated = false;
    for (;;) {
      const { nodes } = await send('Accessibility.getFullAXTree');
      if (nodes.some(node => !node.ignored && [node.name, node.description].some(label => label?.value?.includes(expected)))) {
        console.log('Chrome rendered the fixture incident');
        break;
      }
      if (!activated) {
        const { root } = await send('DOM.getDocument', { depth: -1, pierce: true });
        function placeholder(node) {
          if (node.localName === 'flt-semantics-placeholder') return node;
          for (const child of [...(node.children || []), ...(node.shadowRoots || [])]) {
            const found = placeholder(child);
            if (found) return found;
          }
        }
        const target = placeholder(root);
        if (target) {
          // Flutter puts its opt-in button offscreen for assistive technology.
          const { object } = await send('DOM.resolveNode', { backendNodeId: target.backendNodeId });
          const { exceptionDetails } = await send('Runtime.callFunctionOn', {
            objectId: object.objectId,
            functionDeclaration: 'function activate() { this.click(); }',
          });
          if (exceptionDetails) throw Error('The Flutter accessibility control could not be activated');
          activated = true;
        }
      }
      await delay(100);
    }
  }
  console.log('Chrome completed the incident snapshot and upgraded the local wake-up WebSocket');
} finally {
  clearTimeout(timeout);
  socket?.close();
  chrome.kill('SIGTERM');
  await exited;
}
