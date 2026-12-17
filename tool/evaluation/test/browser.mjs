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
    replies.set(++id, { resolve, reject });
    socket.send(JSON.stringify({ id, method, params }));
  });
  const sockets = new Set();
  const snapshots = new Set();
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
    if (method === 'Network.responseReceived' && params.response.url === 'http://127.0.0.1:18080/incidentConsole/snapshot' && params.response.status === 200) {
      snapshots.add(params.requestId);
    }
    if (method === 'Network.loadingFinished' && snapshots.delete(params.requestId)) snapshot.resolve(params.requestId);
    if (method === 'Page.loadEventFired') loading.resolve();
  });
  await send('Network.enable');
  await send('Page.enable');
  await send('Accessibility.enable');
  await send('Page.navigate', { url: 'http://127.0.0.1:18082/incidents' });
  const [snapshotRequest] = await connected;
  if (expected) {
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
        const { result, exceptionDetails } = await send('Runtime.evaluate', {
          expression: `(() => {
            function find(root) {
              const button = root.querySelector('flt-semantics-placeholder');
              if (button) return button;
              for (const element of root.querySelectorAll('*')) {
                const child = element.shadowRoot && find(element.shadowRoot);
                if (child) return child;
              }
            }
            const bounds = find(document)?.getBoundingClientRect();
            if (bounds?.width && bounds.height) return {
              x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2
            };
            return null;
          })()`,
          returnByValue: true,
        });
        if (exceptionDetails) throw Error('Could not locate the accessibility control');
        if (result.value) {
          const point = { ...result.value, button: 'left', clickCount: 1 };
          await send('Input.dispatchMouseEvent', { ...point, type: 'mousePressed' });
          await send('Input.dispatchMouseEvent', { ...point, type: 'mouseReleased' });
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
