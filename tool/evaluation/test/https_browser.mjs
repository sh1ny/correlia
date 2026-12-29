// A headless Chrome on the HTTPS console. https_access_test.dart sends it one command per line.
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import readline from 'node:readline';
import { setTimeout as delay } from 'node:timers/promises';

const [profile, origin, certificate] = process.argv.slice(2);
const chrome = spawn(process.env.CHROME_EXECUTABLE || 'google-chrome', [
  '--headless=new', '--remote-debugging-port=0', '--disable-background-networking', '--disable-extensions',
  '--no-first-run', '--window-size=1280,800', `--user-data-dir=${profile}`, `--host-resolver-rules=MAP ${new URL(origin).host} 127.0.0.1`,
  // Trusts this one test certificate. Every other TLS error stays fatal.
  `--ignore-certificate-errors-spki-list=${certificate}`, 'about:blank',
], { stdio: ['ignore', 'ignore', 'pipe'] });
const exited = once(chrome, 'exit');
// Listens before Chrome is up: the input can end during any step, and a step can wait forever.
const input = readline.createInterface({ input: process.stdin });
const lines = input[Symbol.asyncIterator]();
input.once('close', async () => {
  chrome.kill('SIGTERM');
  await exited;
  process.exit();
});

let debuggerUrl;
for await (const line of readline.createInterface({ input: chrome.stderr })) {
  debuggerUrl = line.match(/^DevTools listening on (.+)$/)?.[1];
  if (debuggerUrl) break;
}
chrome.stderr.resume();
const pages = await (await fetch(`http://${new URL(debuggerUrl).host}/json/list`)).json();
const socket = new WebSocket(pages.find(({ type }) => type === 'page').webSocketDebuggerUrl);
await once(socket, 'open');

let id = 0;
const replies = new Map();
const send = (method, params = {}) => new Promise((resolve, reject) => {
  replies.set(++id, { resolve, reject });
  socket.send(JSON.stringify({ id, method, params }));
});
const seen = { hosts: new Set(), sockets: [] };
/** Finished POST calls by path, for the next [reply] that waits for one. */
const calls = [];
const waiting = new Set();
socket.addEventListener('message', ({ data }) => {
  const { id, error, result, method, params } = JSON.parse(data);
  if (id) {
    if (error) replies.get(id).reject(Error(error.message)); else replies.get(id).resolve(result);
    replies.delete(id);
  } else if (method === 'Network.requestWillBeSent') {
    const { url, method: verb } = params.request;
    if (/^https?:/.test(url)) seen.hosts.add(new URL(url).origin);
    if (verb === 'POST') calls.push({ id: params.requestId, path: new URL(url).pathname });
  } else if (method === 'Network.webSocketCreated') {
    seen.sockets.push(params.url);
  } else if (method === 'Network.responseReceived') {
    const call = calls.find(({ id }) => id === params.requestId);
    if (call) call.status = params.response.status;
  } else if (method === 'Network.loadingFinished') {
    const call = calls.find(({ id }) => id === params.requestId);
    for (const wait of waiting) if (call && wait.path === call.path) wait.resolve(call);
  }
});

/** Runs [act] and returns the reply of the call to [path] that follows. */
async function reply(path, act) {
  const wait = { path, ...Promise.withResolvers() };
  waiting.add(wait);
  await act();
  const { id, status } = await wait.promise;
  waiting.delete(wait);
  const { body } = await send('Network.getResponseBody', { requestId: id }).catch(() => ({ body: '' }));
  return { status, body };
}

async function run(expression) {
  const { result, exceptionDetails } = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
  if (exceptionDetails) throw Error(`The page failed: ${exceptionDetails.exception?.description}`);
  return result.value;
}

/** Waits until [expression] holds in the page. The test's limit for each reply ends a hang. */
async function until(expression) {
  while (!await run(expression)) await delay(50);
}

/**
 * Clicks the middle of the element that [expression] finds.
 *
 * The page must no longer move: this measures first and clicks later, so a click on a moving element misses.
 */
async function click(expression) {
  await until(`!!(${expression})`);
  const [x, y] = await run(`(() => { const { x, y, width, height } = (${expression}).getBoundingClientRect(); return [x + width / 2, y + height / 2]; })()`);
  for (const type of ['mousePressed', 'mouseReleased']) {
    await send('Input.dispatchMouseEvent', { type, x, y, button: 'left', clickCount: 1 });
  }
}

/** Loads a page and waits until the console has shown who the server says this is. */
async function load(act) {
  await reply('/rpc/me/get', act);
  await run('new Promise(done => requestAnimationFrame(() => requestAnimationFrame(() => done())))');
}

const commands = {
  open: path => load(() => send('Page.navigate', { url: origin + path })),
  reload: () => load(() => send('Page.reload')),
  async type(label, text) {
    const field = `[...document.querySelectorAll('input')].find(input => input.ariaLabel === ${JSON.stringify(label)})`;
    await click(field);
    // Flutter handles the mouse on this element once it takes over editing. Keys before that are lost.
    await until(`(input => document.activeElement === input && !input.dispatchEvent(new MouseEvent('mouseup', { cancelable: true })))(${field})`);
    await send('Input.insertText', { text });
  },
  press: (name, path) => reply(path, () => click(
    `[...document.querySelectorAll('[role=button]')].find(button => (button.ariaLabel || button.textContent).trim() === ${JSON.stringify(name)} && button.ariaDisabled !== 'true')`,
  )),
  sees: text => until(`[...document.querySelectorAll('flt-semantics')].some(node => \`\${node.ariaLabel} \${node.textContent}\`.includes(${JSON.stringify(text)}))`),
  storage: () => run('JSON.stringify([document.cookie, { ...localStorage }, { ...sessionStorage }])'),
  cookies: async url => (await send('Network.getCookies', { urls: [url] })).cookies,
  traffic: () => ({ ...seen, hosts: [...seen.hosts] }),
};

try {
  for (const domain of ['Network', 'Page']) await send(`${domain}.enable`);
  for await (const line of lines) {
    const [name, ...args] = JSON.parse(line);
    console.log(JSON.stringify(await commands[name](...args) ?? null));
  }
} finally {
  socket.close();
  chrome.kill('SIGTERM');
  await exited;
}
