import { spawn } from 'node:child_process';
import { once } from 'node:events';
import readline from 'node:readline';
import { setTimeout as delay } from 'node:timers/promises';

const [profile, expected] = process.argv.slice(2);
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
    replies.set(++id, { resolve, reject: error => reject(Error(`${method}: ${error.message}`)) });
    socket.send(JSON.stringify({ id, method, params }));
  });
  const sockets = new Set();
  const snapshot = Promise.withResolvers();
  const upgrade = Promise.withResolvers();
  const loading = Promise.withResolvers();
  const connected = Promise.all([snapshot.promise, upgrade.promise, loading.promise]);
  connected.catch(() => {});
  socket.addEventListener('close', () => {
    const stopped = new Error('Chrome debugger closed before the test completed');
    snapshot.reject(stopped);
    upgrade.reject(stopped);
    loading.reject(stopped);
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
      if (url.origin === 'ws://127.0.0.1:18080' && url.pathname === '/v1/websocket') sockets.add(params.requestId);
    }
    if (method === 'Network.webSocketHandshakeResponseReceived' && sockets.has(params.requestId) && params.response.status === 101) {
      upgrade.resolve();
    }
    // The snapshot's body is read while Chrome holds the response: the
    // Network domain keeps no body for it.
    if (method === 'Fetch.requestPaused') {
      const { requestId, request, responseStatusCode } = params;
      const read = request.method === 'POST' && responseStatusCode === 200
        ? send('Fetch.getResponseBody', { requestId })
        : null;
      if (read) snapshot.resolve(read);
      Promise.allSettled([read]).then(() => send('Fetch.continueRequest', { requestId })).catch(() => {});
    }
    if (method === 'Page.loadEventFired') loading.resolve();
  });
  await send('Network.enable');
  await send('Fetch.enable', {
    patterns: [{ urlPattern: 'http://127.0.0.1:18080/incidentConsole/snapshot*', requestStage: 'Response' }],
  });
  const session = process.env.CORRELIA_SESSION_COOKIE;
  if (!session) throw Error('Set CORRELIA_SESSION_COOKIE to a signed-in session cookie');
  const split = session.indexOf('=');
  await send('Network.setCookie', {
    name: session.slice(0, split), value: session.slice(split + 1), domain: '127.0.0.1', path: '/',
    httpOnly: true, sameSite: 'Strict',
  });
  await send('Page.enable');
  await send('Accessibility.enable');
  await send('Page.navigate', { url: 'http://127.0.0.1:18082/incidents' });
  const [{ body, base64Encoded }] = await connected;
  if (expected) {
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
