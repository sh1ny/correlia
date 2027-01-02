// Proves the console's sign-in in real browsers against fresh evaluation installs.
// docs/sign-in.md explains how to run it. Prints no code, token or cookie.
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { chmod, cp, mkdtemp, readFile, readdir, rm } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { promisify } from 'node:util';

const { CORRELIA_EVAL_TEST_BUNDLE: bundle, PLAYWRIGHT_DIR, PLAYWRIGHT_SERVER } = process.env;
const playwright = createRequire(`${PLAYWRIGHT_DIR}/`)('playwright');
const run = promisify(execFile);
const consoleUrl = 'http://127.0.0.1:18082';
const apiUrl = 'http://127.0.0.1:18080';
const source = 'a63282a7-6aa6-4d61-97c3-66ff84362db1';
const installer = 'installer@example.test';
const reader = 'reader@example.test';
/** Ends a hung run. No expectation depends on how long a step takes. */
const hangGuard = 120_000;

/** One evaluation install with its mailbox, under its own Compose project. */
class Install {
  static async start() {
    const install = new Install();
    install.directory = await mkdtemp(path.join(tmpdir(), 'correlia-console-sign-in-'));
    install.project = path.basename(install.directory).toLowerCase();
    try {
      for (const name of await readdir(bundle)) {
        if (!/\.(tar|md)$/.test(name)) await cp(path.join(bundle, name), install.file(name));
      }
      await chmod(install.file('setup'), 0o700);
      await install.execute('./setup');
      await install.compose('up', '--wait');
      return install;
    } catch (error) {
      await install.remove();
      throw error;
    }
  }

  file = name => path.join(this.directory, name);

  async execute(program, ...args) {
    const { stdout } = await run(program, args, {
      cwd: this.directory,
      env: { ...process.env, COMPOSE_PROJECT_NAME: this.project },
      maxBuffer: 64 * 1024 * 1024,
    });
    return stdout;
  }

  compose = (...args) =>
    this.execute('docker', 'compose', '-f', 'compose.yaml', '-f', 'compose.mail.yaml', ...args);

  async setupToken() {
    const log = await this.compose('logs', '--no-log-prefix', 'correlia');
    return [...log.matchAll(/First admin setup token: ([\w-]{43})/g)].at(-1)[1];
  }

  sql = async statement => (await this.compose(
    'exec', '-T', '--user', 'postgres', 'postgres', 'psql', '-X', '-At', '-v', 'ON_ERROR_STOP=1', '-d', 'correlia', '-c', statement,
  )).trim();

  mailbox = async resource =>
    this.compose('exec', '-T', 'mail', 'wget', '-q', '-O', '-', `http://127.0.0.1:8025/${resource}`);

  mails = async () => JSON.parse(await this.mailbox('api/v1/messages')).messages;

  /** The saved code request for [address], or an empty string. */
  savedRequest = address => this.sql(
    `SELECT id FROM serverpod_auth_idp_email_account_otp_login_request WHERE email = '${address}'`,
  );

  /** Runs [request] and returns the code from the one mail it causes, once the server has saved that code. */
  async codeMailedBy(request, address) {
    const before = new Set((await this.mails()).map(({ ID }) => ID));
    const earlier = await this.savedRequest(address);
    await request();
    const started = Date.now();
    while (['', earlier].includes(await this.savedRequest(address))) {
      assert.ok(Date.now() - started < hangGuard, 'the server saves the code');
    }
    const [mail, ...others] = (await this.mails()).filter(({ ID }) => !before.has(ID));
    assert.ok(mail && others.length === 0, 'one request sends one mail');
    assert.deepEqual(mail.To.map(({ Address }) => Address), [address]);
    return (await this.mailbox(`view/${mail.ID}.txt`)).match(/code is ([0-9]{6})\./)[1];
  }

  /** Sends one firing alert through the real webhook. */
  async sendAlert(name) {
    const labels = { alertname: name, instance: 'fixture.invalid', severity: 'critical' };
    const bearer = (await readFile(this.file('.private/alertmanager.bearer'), 'utf8')).trim();
    const reply = await fetch(`${consoleUrl}/hooks/alertmanager/${source}`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: `Bearer ${bearer}` },
      body: JSON.stringify({
        version: '4', groupKey: name, status: 'firing', receiver: 'correlia',
        groupLabels: { alertname: name }, commonLabels: labels, commonAnnotations: {},
        externalURL: 'http://127.0.0.1:19093',
        alerts: [{
          status: 'firing', labels, annotations: {}, startsAt: new Date().toISOString(),
          endsAt: '0001-01-01T00:00:00Z', generatorURL: '', fingerprint: '1234567890abcdef',
        }],
      }),
    });
    assert.ok(reply.ok, `the alert was answered with ${reply.status}`);
  }

  image = async () => process.env.CORRELIA_IMAGE ??
    /\$\{CORRELIA_IMAGE:-(.+)\}/.exec(await readFile(this.file('compose.yaml'), 'utf8'))[1];

  async remove() {
    try {
      await this.compose('down', '-v', '--remove-orphans');
    } finally {
      // The server's private files belong to its own user.
      const image = await this.image();
      await this.execute('docker', 'run', '--rm', '--pull', 'never', '--network', 'none', '--user', '0:0',
        '--entrypoint', 'chown', '--mount', `type=bind,source=${this.directory},target=/install`,
        image, '-R', `${process.getuid()}:${process.getgid()}`, '/install');
      await rm(this.directory, { recursive: true });
    }
  }
}

/** One browser profile on the console, with everything it sent and received. */
class Reader {
  static async open(browser, route, prepare = async () => {}, options = {}) {
    const self = new Reader();
    self.context = await browser.newContext(options);
    self.context.setDefaultTimeout(hangGuard);
    self.page = await self.context.newPage();
    self.watch(self.page);
    await prepare(self.page);
    await self.reload(() => self.visit(route));
    return self;
  }

  /** URLs, console lines, storage and page text, where no private value belongs. */
  exposed = [];
  /** Request bodies, reply bodies and stream messages. */
  exchanged = [];
  hosts = new Set();
  sockets = [];
  requests = [];
  secrets = new Set();
  bodies = [];
  onFrame = () => {};

  watch(page) {
    page.on('console', message => this.exposed.push(message.text()));
    page.on('pageerror', error => this.exposed.push(error.message));
    page.on('request', request => {
      this.exposed.push(request.url());
      this.exchanged.push(request.postData() ?? '');
      const url = new URL(request.url());
      if (url.protocol.startsWith('http')) this.hosts.add(url.origin);
      if (request.method() === 'POST') this.requests.push(request);
    });
    page.on('response', response => {
      if (!response.url().startsWith(apiUrl) || response.request().method() !== 'POST') return;
      // A reload discards the replies of the old page. The entry replies are read directly.
      this.bodies.push(response.text().then(text => this.exchanged.push(text), () => {}));
    });
    page.on('websocket', socket => {
      this.exposed.push(socket.url());
      this.hosts.add(new URL(socket.url()).origin);
      const opened = { url: socket.url(), sent: [], received: [] };
      this.sockets.push(opened);
      for (const [event, frames] of [['framesent', opened.sent], ['framereceived', opened.received]]) {
        socket.on(event, ({ payload }) => {
          frames.push(`${payload}`);
          this.exchanged.push(`${payload}`);
          this.onFrame();
        });
      }
    });
  }

  visit = route => this.page.goto(consoleUrl + route);

  button = name => this.page.getByRole('button', { name, exact: true });

  sees = (text, exact = true) => this.page.getByText(text, { exact }).first().waitFor();

  shows = (email, role) => this.sees(`Signed in as ${email}, ${role}`);

  /** Counts the list calls and live connections this browser has started. */
  listTraffic = () => this.sockets.length +
    this.requests.filter(request => /^\/(alert|incident)Console\//.test(new URL(request.url()).pathname)).length;

  /** Waits until one alert stream opened after the first [skipped] connections has brought [count] messages. */
  delivers = (count, skipped) => new Promise((resolve, reject) => {
    const guard = setTimeout(() => reject(new Error(`no alert stream brought ${count} messages`)), hangGuard);
    this.onFrame = () => {
      const streams = this.sockets.slice(skipped).flatMap(({ received }) => received.map(text => JSON.parse(text)))
        .filter(({ type, data }) => type === 'msm' && data.en === 'alertConsole')
        .map(({ data }) => data.cid);
      if (!streams.some(stream => streams.filter(other => other === stream).length >= count)) return;
      this.onFrame = () => {};
      clearTimeout(guard);
      resolve();
    };
    this.onFrame();
  });

  /** Loads the page again with [load] and waits until it has shown who the server says this is. */
  async reload(load = () => this.page.reload()) {
    const [identity] = await Promise.all([
      this.page.waitForResponse(reply => new URL(reply.url()).pathname === '/me/get' && reply.request().method() === 'POST'),
      load(),
    ]);
    await identity.finished();
    // The page draws the answer in its next frame, so the second one from here shows it.
    await this.page.evaluate(() => new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done))));
    return identity;
  }

  /** Requires the sign-in form in place of the lists, and no list traffic since the first [before] requests. */
  async mustSignIn(before) {
    await this.page.getByLabel('Email address', { exact: true }).waitFor();
    for (const text of [/Signed in as/, /^Last update /]) {
      assert.equal(await this.page.getByText(text).count(), 0, 'no person and no list is shown');
    }
    assert.equal(this.listTraffic(), before, 'no list is read before sign-in');
  }

  /** Requires the form with the notice of a confirmed end, and no warning. */
  async isSignedOut(before) {
    await this.sees('You are signed out.');
    await this.mustSignIn(before);
    assert.equal(await this.page.getByText('did not confirm the sign-out').count(), 0, 'no false warning');
    assert.equal(await this.field('Search incidents').count(), 0, 'the search is gone');
  }

  field = label => this.page.getByLabel(label, { exact: true });

  /** Waits until the focused [field] takes keys. */
  takesKeys = async field =>
    // Flutter handles the mouse on this element once it takes over editing. Keys before that are lost.
    this.page.waitForFunction(
      element => document.activeElement === element && !element.dispatchEvent(new MouseEvent('mouseup', { cancelable: true })),
      await field.elementHandle(),
    );

  async type(label, text) {
    const field = this.field(label);
    await field.click();
    await this.takesKeys(field);
    await this.page.keyboard.press('ControlOrMeta+A');
    await this.page.keyboard.type(text);
    // A failed assert.equal would print the value, which can be a token or code.
    assert.ok(await field.inputValue() === text, `${label} holds what was typed`);
  }

  /** Reads the field [label]. Flutter gives the page its text only while it has the keyboard. */
  async holds(label) {
    const field = this.field(label);
    await field.click();
    await this.takesKeys(field);
    return field.inputValue();
  }

  /** Presses [name] and returns the reply of the [call] it makes. */
  async press(name, call) {
    const replied = this.page.waitForResponse(
      reply => new URL(reply.url()).pathname === `/${call}` && reply.request().method() === 'POST',
    );
    await this.button(name).click();
    return replied;
  }

  calls = call => this.requests.filter(request => new URL(request.url()).pathname === `/${call}`).length;

  /** Calls the API from the console page, as the generated client does. */
  call = (call, body = {}, headers = { 'x-serverpod-auth-mode': 'cookie' }) =>
    this.page.evaluate(async ([url, body, headers]) => {
      const reply = await fetch(url, {
        method: 'POST',
        credentials: 'include',
        headers: { 'content-type': 'application/json', ...headers },
        body: JSON.stringify(body),
      });
      return { status: reply.status, text: await reply.text() };
    }, [`${apiUrl}/${call}`, body, headers]);

  cookies = () => this.context.cookies(apiUrl);

  async person() {
    const { status, text } = await this.call('me/get');
    return status === 200 ? JSON.parse(text).email : status;
  }

  async rememberPage() {
    this.exposed.push(await this.page.content(), await this.page.evaluate(
      () => JSON.stringify([document.cookie, { ...localStorage }, { ...sessionStorage }]),
    ));
    const others = await this.page.evaluate(async () => [await indexedDB.databases(), await caches.keys()]);
    assert.deepEqual(others, [[], []], 'the console keeps no database and no cache');
  }

  /** Requires an accepted entry whose session only the browser can read. */
  async keepsSessionPrivate(reply) {
    const sent = await reply.request().allHeaders();
    const headers = await reply.allHeaders();
    assert.equal(reply.status(), 200);
    assert.equal(sent.origin, consoleUrl);
    assert.match(sent['x-serverpod-auth-mode'], /^cookie(-transport)?$/);
    assert.equal(headers['access-control-allow-origin'], consoleUrl);
    assert.equal(headers['access-control-allow-credentials'], 'true');
    const [raw, ...others] = await reply.headerValues('set-cookie');
    assert.equal(others.length, 0, 'one cookie');
    const [pair, ...attributes] = raw.split(/;\s*/);
    const flags = attributes.map(value => value.toLowerCase());
    for (const flag of ['httponly', 'samesite=lax', 'path=/', 'max-age=604800']) {
      assert.ok(flags.includes(flag), `the cookie has ${flag}`);
    }
    assert.ok(!flags.some(flag => flag.startsWith('domain')), 'the cookie is for this host only');
    const value = pair.slice(pair.indexOf('=') + 1);
    const [cookie, ...rest] = await this.cookies();
    assert.ok(cookie?.value === value && rest.length === 0, 'the browser keeps this cookie');
    assert.ok(cookie.httpOnly && cookie.sameSite === 'Lax' && cookie.path === '/' && cookie.domain === '127.0.0.1');
    this.secrets.add(value);
    const body = await reply.json();
    assert.ok(body.token === '', 'the reply hides the session');
    this.exchanged.push(JSON.stringify(body));
    await this.rememberPage();
    console.log(`  cookie ${flags.filter(flag => !flag.startsWith('expires')).join('; ')}, origin ${sent.origin}, reply hides the session`);
    return cookie;
  }

  /** Requires that nothing seen so far gives a private value away. */
  async close(entered) {
    await this.rememberPage();
    await Promise.all(this.bodies);
    const secrets = [...this.secrets].flatMap(value => [value, decodeURIComponent(value)]);
    const holds = (texts, values) => texts.some(text => values.some(value => text.includes(value)));
    assert.ok(!holds(this.exchanged, secrets), 'no body or stream message holds a session');
    assert.ok(!holds(this.exposed, [...secrets, ...entered]), 'no URL, log, page or storage holds a private value');
    assert.deepEqual([...this.hosts].sort(), [apiUrl, consoleUrl, apiUrl.replace('http', 'ws')].sort());
    const opens = this.sockets.flatMap(({ sent }) => sent.map(text => JSON.parse(text)))
      .filter(({ type }) => type === 'omsc');
    assert.ok(opens.length > 0 && opens.every(({ data }) => data.am === 'cookie' && !data.auth), 'every live open uses cookie mode');
    console.log(`  contacted ${[...this.hosts].sort().join(', ')}; ${this.exchanged.length} bodies and stream messages hold no session`);
    await this.context.close();
  }
}

/** Asks for a code on the open form and enters it, once each. */
async function enter(install, person, { address, token, entry, button }) {
  const request = token ? 'firstAdmin/requestCode' : 'codeSignIn/requestCode';
  const before = [person.calls(request), person.calls(entry)];
  if (token) await person.type('Token from the server log', token);
  await person.type(token ? 'Your email address' : 'Email address', address);
  const code = await install.codeMailedBy(async () => {
    assert.equal((await person.press('Send me a code', request)).status(), 200);
  }, address);
  await person.type('Code', code);
  const reply = await person.press(button, entry);
  assert.deepEqual([person.calls(request), person.calls(entry)], before.map(count => count + 1), 'nothing is sent twice');
  return { code, reply };
}

/** Requires that keys typed after a refused setup token go to the token without a click. */
async function correctRefusedToken(person) {
  const token = person.field('Token from the server log');
  await person.type('Token from the server log', 'A'.repeat(43));
  await person.type('Your email address', installer);
  let answer;
  const held = new Promise(resolve => { answer = resolve; });
  await person.page.route('**/firstAdmin/requestCode', async route => {
    await held;
    await route.continue();
  });
  const [refused] = await Promise.all([
    person.press('Send me a code', 'firstAdmin/requestCode'),
    person.page.getByRole('button', { name: 'Send me a code', disabled: true }).waitFor().then(answer),
  ]);
  assert.notEqual(refused.status(), 200);
  await person.sees('This token is wrong, or somebody has already used it.');
  await person.takesKeys(token);
  assert.ok(await token.isEditable(), 'the token can be corrected');
  await person.page.keyboard.press('ControlOrMeta+A');
  await person.page.keyboard.type('corrected');
  assert.equal(await token.inputValue(), 'corrected');
  assert.equal(await person.field('Your email address').inputValue(), installer);
  await person.page.unroute('**/firstAdmin/requestCode');
  console.log('  typing after a refused setup token corrects the token, not the email');
}

/** Requires that keys typed after an error go only to the rejected field. Each mistake gets a fresh page and fixed replies. */
async function correctRejectedFields(browser) {
  const headers = {
    'access-control-allow-origin': consoleUrl,
    'access-control-allow-credentials': 'true',
    'access-control-allow-headers': 'authorization, content-type, x-serverpod-auth-mode',
  };
  const refusal = JSON.stringify({ className: 'SignInRefusedException', data: { message: 'refused' } });
  const badAddress = 'Enter a full email address.';
  const refusedCode = 'This code did not work. Ask for a new one.';
  const attempt = async (route, act, refused) => {
    const person = await Reader.open(browser, route, page => page.route(`${apiUrl}/**`, async call => {
      if (call.request().method() !== 'POST') return call.fulfill({ status: 204, headers });
      if (call.request().url().endsWith('/requestCode')) return call.fulfill({ headers, body: 'null' });
      if (call.request().url().endsWith('/me/get')) return call.fulfill({ status: 401, headers });
      await refused;
      return call.fulfill({ status: 400, headers, body: refusal });
    }));
    const address = route === '/sign-in' ? 'Email address' : 'Your email address';
    const ask = () => person.button('Send me a code').click();
    const enterCode = async code => {
      if (route !== '/sign-in') await person.type('Token from the server log', 'A'.repeat(43));
      await person.type(address, reader);
      await ask();
      await person.type('Code', code);
      await person.button(route === '/sign-in' ? 'Sign in' : 'Create the admin').click();
    };
    /** Types one 7 without a click after [message], when the field kept [entered] and [sent] codes were asked for and entered. */
    const corrects = async (label, entered, message, sent) => {
      const inputs = () => person.page.locator('input').evaluateAll(all => all.map(
        input => [input.ariaLabel, input.value, input === document.activeElement && !input.readOnly],
      ));
      // Crosses the frames and tasks that the browser had queued before each step.
      const settle = () => person.page.evaluate(async () => {
        for (let turn = 0; turn < 2; turn++) {
          await new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)));
          await new Promise(done => setTimeout(done));
        }
      });
      await person.sees(message);
      await settle();
      const before = await inputs();
      assert.deepEqual(before.filter(([, , takesKeys]) => takesKeys), [[label, entered, true]], message);
      await person.page.keyboard.type('7');
      await settle();
      assert.deepEqual(await inputs(), before.map(([name, value, on]) => [name, on ? `${value}7` : value, on]));
      const calls = person.requests.map(request => new URL(request.url()).pathname.split('/').at(-1));
      assert.deepEqual([calls.filter(call => call === 'requestCode').length,
        calls.filter(call => call === 'claim' || call === 'signIn').length], sent);
    };
    await act({ person, address, ask, enterCode, corrects });
    await person.context.close();
  };

  for (const [route, key] of [['/first-admin'], ['/sign-in'], ['/sign-in', 'Enter']]) {
    await attempt(route, async ({ person, address, ask, corrects }) => {
      if (route !== '/sign-in') await person.type('Token from the server log', 'A'.repeat(43));
      await person.type(address, 'nope');
      await (key ? person.page.keyboard.press(key) : ask());
      await corrects(address, 'nope', badAddress, [0, 0]);
    });
  }
  await attempt('/first-admin', async ({ enterCode, corrects }) => {
    await enterCode('12345');
    await corrects('Code', '12345', 'The code has six digits.', [1, 0]);
  });
  await attempt('/first-admin', async ({ person, address, ask, corrects }) => {
    await person.type(address, 'nope');
    await person.type('Token from the server log', ' ');
    await ask();
    await corrects('Token from the server log', ' ', 'Paste the token from the server log.', [0, 0]);
    for (const mistake of ['nope', 'nope7']) {
      await ask();
      await corrects(address, mistake, badAddress, [0, 0]);
    }
  });
  for (const route of ['/first-admin', '/sign-in']) {
    await attempt(route, async ({ enterCode, corrects }) => {
      await enterCode('123456');
      await corrects('Code', '123456', refusedCode, [1, 1]);
    });
  }
  let refuse;
  const held = new Promise(resolve => { refuse = resolve; });
  await attempt('/first-admin', async ({ person, enterCode, corrects }) => {
    await enterCode('123456');
    await person.page.getByRole('button', { name: 'Create the admin', disabled: true }).waitFor();
    refuse();
    await corrects('Code', '123456', refusedCode, [1, 1]);
  }, held);
  console.log('  Typing corrects only the rejected field');
}

const signIn = (install, person) =>
  enter(install, person, { address: reader, entry: 'codeSignIn/signIn', button: 'Sign in' });

/** Drives the list's choices, address and history as a person does, with one open critical incident. */
async function keepsChoices(person) {
  const { page } = person;
  const at = route => page.waitForURL(consoleUrl + route);
  const choice = name => page.getByRole('button', { name, exact: true });
  const focused = async name =>
    page.waitForFunction(element => element.contains(document.activeElement), await choice(name).elementHandle());
  const failed = () => page.getByRole('heading', { name: 'This link does not work', exact: true }).waitFor();
  const steps = () => page.evaluate(() => history.length);
  const press = key => page.keyboard.press(key);

  // The start page becomes no extra history step, so one Back leaves it.
  await person.reload(() => person.visit('/alerts'));
  await person.reload(() => person.visit('/'));
  await choice('Status: Open and ended').waitFor();
  await page.goBack();
  await at('/alerts');
  await person.reload(() => person.visit('/'));

  await choice('Severity: Any severity').click();
  await page.getByRole('menuitemradio', { name: 'Any severity', exact: true, checked: true }).waitFor();
  await press('Escape');
  await focused('Severity: Any severity');
  const before = await steps();
  await press('Enter');
  await page.getByRole('menuitemradio', { name: 'Error and above', exact: true }).waitFor();
  await press('ArrowDown');
  await press('ArrowDown');
  await press('Enter');
  await at('/incidents?severity=error');
  await focused('Severity: Error and above');
  assert.equal(await steps(), before + 1, 'one choice is one history step');
  await person.sees('Filtered: 1 of 1 open, 0 of 0 resolved or closed');
  // Each key press moves to the next stop that a person can see, in both directions.
  const stops = ['View: none of your views', 'Save as view', 'Search incidents', 'Search', 'Opening time: any', 'Group: Not grouped', 'Status: Open and ended', 'Severity: Error and above', 'Clear filters', 'Order: Most severe first', 'Team: Any team', 'Owner: Any owner', 'Rule: Any rule', 'Source: Any source', /^Incident \d+, Open/];
  const reached = stop => stop === 'Search incidents' ? person.takesKeys(person.field(stop)) : focused(stop);
  await choice(stops[0]).click();
  await page.getByRole('menuitemradio', { name: 'All incidents', exact: true, checked: false }).waitFor();
  await press('Escape');
  await focused(stops[0]);
  for (const stop of stops.slice(1)) {
    await press('Tab');
    await reached(stop);
  }
  for (const stop of stops.slice(0, -1).reverse()) {
    await press('Shift+Tab');
    await reached(stop);
  }

  // The whole life of a view needs only the keyboard. Saving it changes no address.
  const saved = await steps();
  await press('Tab');
  await press('Enter');
  await person.takesKeys(person.field('View name'));
  await page.keyboard.type('errors');
  for (const key of ['Home', 'Delete', 'M', 'y', 'Space', 'e', 'Enter']) await press(key);
  await focused('View: My errors');
  assert.equal(page.url(), `${consoleUrl}/incidents?severity=error`);
  assert.equal(await steps(), saved, 'a saved view is no history step');
  await person.reload();
  await choice('View: My errors').focus();
  await press('Enter');
  await page.getByRole('menuitemradio', { name: 'My errors', exact: true, checked: true }).waitFor();
  await press('Home');
  await press('Enter');
  await at('/incidents');
  await focused('View: All incidents');
  await page.goBack();
  await at('/incidents?severity=error');
  await choice('View: My errors').focus();
  await press('Enter');
  await choice('Remove a view').focus();
  await press('Enter');
  await page.getByRole('menuitem', { name: 'My errors', exact: true }).focus();
  await press('Enter');
  await focused('Cancel');
  await press('Tab');
  await press('Enter');
  await focused('View: none of your views');
  console.log('  a view was saved, kept through a reload, opened and removed with the keyboard');

  await choice('Order: Most severe first').click();
  await page.getByRole('menuitemradio', { name: 'Newest first', exact: true }).click();
  await at('/incidents?severity=error&sort=new');
  await choice('Status: Open and ended').click();
  await page.getByRole('menuitemradio', { name: 'Ended only', exact: true }).waitFor();
  await page.goBack();
  await at('/incidents?severity=error');
  await page.getByRole('menuitemradio').first().waitFor({ state: 'detached' });
  await choice('Order: Most severe first').waitFor();
  await page.goForward();
  await at('/incidents?severity=error&sort=new');
  await choice('Order: Newest first').waitFor();
  await person.reload();
  await choice('Severity: Error and above').waitFor();

  // An address in another order stays as it was opened.
  await person.reload(() => person.visit('/incidents?sort=new&st=open'));
  await choice('Status: Open only').waitFor();
  assert.equal(page.url(), `${consoleUrl}/incidents?sort=new&st=open`);
  await page.goBack();
  await at('/incidents?severity=error&sort=new');
  await choice('Severity: Error and above').waitFor();

  // The web server refuses to load an address that cannot be decoded. In the browser's history it shows the error.
  const reads = person.requests.filter(request => request.url().includes('/incidentConsole/')).length;
  const logged = person.exposed.length;
  await page.evaluate(() => {
    for (const address of ['/incidents?st=%FF', '/incidents']) history.pushState(history.state, '', address);
    history.back();
  });
  await at('/incidents?st=%FF');
  await failed();
  assert.equal(person.requests.filter(request => request.url().includes('/incidentConsole/')).length, reads, 'a broken link reads no incidents');
  await choice('Show all incidents').click();
  await at('/incidents');
  await choice('Status: Open and ended').waitFor();
  await page.goBack();
  await failed();
  await page.goForward();
  await at('/incidents');
  await choice('Status: Open and ended').waitFor();
  const errors = person.exposed.slice(logged).filter(text => /exception|error/i.test(text) && !text.startsWith('http'));
  // Flutter names the first error only. The release build shortens each repeat to one line without its type.
  assert.match(errors[0], /FormatException/);
  assert.ok(errors.slice(1).every(text => /FormatException|^Another exception was thrown: Instance of/.test(text)), 'only the decoding of the address is reported');
  console.log(`  choices kept their address through Back, Forward and reload; a broken link logged ${errors.length} decoding errors`);

  await person.reload(() => person.visit('/incidents?severity=critical'));
  const team = page.getByRole('heading', { name: 'No team, 1 open', exact: true });
  const row = page.getByRole('button', { name: /^Group team No team\. Incident \d+, Open/ });
  await choice('Group: Not grouped').focus();
  await press('Enter');
  await page.getByRole('menuitemradio', { name: 'Not grouped', exact: true, checked: true }).waitFor();
  await press('ArrowDown');
  await press('Enter');
  await at('/incidents?severity=critical&group=team');
  await focused('Group: By team');
  await team.waitFor();
  await row.waitFor();
  await page.goBack();
  await at('/incidents?severity=critical');
  await team.waitFor({ state: 'detached' });
  await page.goForward();
  await at('/incidents?severity=critical&group=team');
  await team.waitFor();
  await person.reload();
  await team.waitFor();
  await choice('Severity: Critical only').waitFor();
  // A heading is no stop of its own.
  await choice('Source: Any source').focus();
  await press('Tab');
  await page.waitForFunction(element => element.contains(document.activeElement), await row.elementHandle());
  console.log('  a grouping kept its address and its heading through Back, Forward and reload');
}

/** Chooses names with the keyboard, without an answer and on a phone. */
async function choosesNames(browser, person) {
  const { page } = person;
  const { keyboard } = page;
  const unnamed = `ID ${source}`;
  const option = (name, on = page) => on.getByRole('menuitemradio', { name, exact: true });
  const focused = async (locator, on = page) =>
    on.waitForFunction(element => element.contains(document.activeElement), await locator.elementHandle());
  const choices = '**/incidentConsole/choices';
  await person.reload(() => person.visit('/incidents'));
  await person.type('Search incidents', 'draft');

  await person.button('Rule: Any rule').focus();
  await keyboard.press('Enter');
  const rule = person.field('Find a rule');
  await option('same-alertname').waitFor();
  await person.takesKeys(rule);
  await keyboard.type('sme');
  await keyboard.press('ArrowLeft');
  await keyboard.press('ArrowLeft');
  await keyboard.type('a');
  await keyboard.press('ArrowRight');
  await keyboard.type('x');
  assert.equal(await rule.inputValue(), 'samxe', 'Left and Right move the cursor of the browser');
  await person.sees('Nothing starts with "samxe".');
  await keyboard.press('Backspace');
  await option('same-alertname').waitFor();
  await keyboard.press('ArrowDown');
  await focused(option('same-alertname'));
  await keyboard.press('Enter');
  await page.waitForURL(`${consoleUrl}/incidents?rule=same-alertname`);
  await focused(person.button('Rule: same-alertname'));
  assert.equal(await person.holds('Search incidents'), 'draft', 'a name keeps what is typed elsewhere');

  // A lost request can be repeated. Tab visits the field, the button and the choice, and then leaves.
  await page.route(choices, route => route.abort());
  await person.button('Source: Any source').focus();
  await keyboard.press('Enter');
  await person.sees('The names did not load.');
  const find = person.field('Find a source');
  await person.takesKeys(find);
  await keyboard.press('Tab');
  await focused(person.button('Try again'));
  await page.unroute(choices);
  await keyboard.press('Enter');
  await option(unnamed).waitFor();
  await person.takesKeys(find);
  await keyboard.press('Tab');
  await focused(option('Any source'));
  await keyboard.press('Shift+Tab');
  await person.takesKeys(find);
  await keyboard.press('Shift+Tab');
  await focused(person.button('Source: Any source'));
  await option(unnamed).waitFor({ state: 'detached' });
  await keyboard.press('Enter');
  await option(unnamed).click();
  const link = `/incidents?rule=same-alertname&source=${source}`;
  await page.waitForURL(consoleUrl + link);
  await person.button(`Source: ${unnamed}`).waitFor();
  await page.goBack();
  await person.button('Source: Any source').waitFor();
  await page.goForward();
  await person.button(`Source: ${unnamed}`).waitFor();
  await person.reload();
  await person.button('Rule: same-alertname').waitFor();
  await person.button(`Source: ${unnamed}`).waitFor();
  await person.sees('Filtered: 1 of 1 open', false);

  // On a phone the field never has the focus by itself, so no keyboard covers the names.
  const cookies = await person.context.cookies();
  const phone = await Reader.open(browser, link, to => to.context().addCookies(cookies), { viewport: { width: 390, height: 844 } });
  let answer;
  const asked = new Promise(seen => phone.page.route(choices, async route => {
    if (route.request().method() === 'POST') await new Promise(go => { answer = go; seen(); });
    await route.continue();
  }));
  await phone.page.getByRole('button', { name: /^Filters/ }).click();
  await phone.button('Rule: same-alertname').click();
  await asked;
  await focused(option('same-alertname', phone.page), phone.page);
  answer();
  await phone.page.getByText('Loading names').first().waitFor({ state: 'detached' });
  await focused(option('same-alertname', phone.page), phone.page);
  await option('same-alertname', phone.page).and(phone.page.locator('[aria-checked=true]')).waitFor();
  await phone.context.close();
  console.log('  names were typed, chosen, repeated after a lost request and kept by a link; a phone focused the choice, not the field');
}

/** Searches and sets opening times as a person does, in four time zones with a fixed clock. */
async function searches(browser, { page: signedIn }) {
  const cookies = await signedIn.context().cookies();
  const open = (route, timezoneId) => Reader.open(browser, route, async page => {
    await page.context().addCookies(cookies);
    await page.clock.setFixedTime('2026-12-30T14:20:00Z');
  }, { timezoneId });
  const berlin = await open('/incidents', 'Europe/Berlin');
  const { page } = berlin;
  const at = route => page.waitForURL(consoleUrl + route);
  const reads = () => berlin.requests.filter(request => request.url().includes('/incidentConsole/')).length;
  const steps = () => page.evaluate(() => history.length);
  const edit = async (field, text) => {
    await berlin.takesKeys(field);
    await page.keyboard.press('ControlOrMeta+A');
    await page.keyboard.type(text);
  };
  const search = berlin.field('Search incidents');
  const from = page.getByLabel(/^From, UTC/);

  // Typing only marks the text. A second click must not take the keyboard away.
  const [readsBefore, stepsBefore] = [reads(), await steps()];
  await search.click();
  await search.click();
  await edit(search, 'DISCONNECT');
  await berlin.sees('Search is not applied yet.', false);
  assert.deepEqual([reads(), await steps()], [readsBefore, stepsBefore], 'typing sends and stores nothing');
  await page.keyboard.press('Enter');
  await at('/incidents?q=DISCONNECT');
  assert.equal(await steps(), stepsBefore + 1, 'one search is one history step');
  await berlin.sees('Filtered: 1 of 1 open', false);

  // A skipped hour names the times that work, and the keys go on correcting it.
  await berlin.button('Opening time: any').click();
  await edit(from, '2026-03-29 02:30');
  await page.keyboard.press('Enter');
  await page.locator('[aria-invalid=true][aria-description^="The clocks skipped 02:30 on 29 March 2026."]').waitFor();
  await berlin.takesKeys(from);
  console.log(`  a wrong time is spoken as ${JSON.stringify(await from.evaluate(
    ({ ariaLabel, ariaInvalid, ariaDescription }) => ({ ariaLabel, ariaInvalid, ariaDescription }),
  ))}`);
  await edit(from, '14:05');
  await page.keyboard.press('Enter');
  const link = '/incidents?q=DISCONNECT&from=2026-12-30T13:05:00Z';
  await at(link);
  await berlin.button('Opening time: from 14:05').waitFor();
  await page.goBack();
  await at('/incidents?q=DISCONNECT');
  await berlin.button('Opening time: any').waitFor();
  await page.goForward();
  await at(link);
  await berlin.reload();
  await berlin.button('Opening time: from 14:05').waitFor();
  assert.equal(await berlin.holds('Search incidents'), 'DISCONNECT');

  for (const [zone, time] of [['America/New_York', '08:05'], ['UTC', '13:05'], ['Australia/Lord_Howe', '00:05']]) {
    const other = await open(link, zone);
    await other.button(`Opening time: from ${time}`).waitFor();
    assert.equal(other.page.url(), consoleUrl + link);
    await other.context.close();
  }
  await berlin.context.close();
  console.log('  a search and a time kept one address through Back, Forward, reload and three other time zones');
}

/** Takes a team away while its incident is on the page and a new search is typed. */
async function losesTeam(install, admin, person) {
  const allowed = async (call, body) => assert.equal((await admin.call(call, body)).status, 200, call);
  await allowed('teams/create', { key: 'storage', name: 'Storage' });
  await allowed('teams/setMember', { key: 'storage', email: reader, role: 'viewer' });
  await install.sendAlert('TeamOnly');
  await person.reload(() => person.visit('/incidents?q=teamonly&group=team'));
  const row = person.page.getByRole('button', { name: /Incident \d+, Open.* TeamOnly/ });
  const group = name => person.page.getByRole('heading', { name: `${name}, 1 open`, exact: true });
  await row.waitFor();
  await group('No team').waitFor();
  // The bundled rule names no team.
  const moved = await install.sql(`UPDATE incidents SET team_id = 'storage' WHERE display_parts::text LIKE '%TeamOnly%' RETURNING team_id`);
  assert.match(moved, /^storage/);
  await person.reload();
  await row.waitFor();
  await group('Team Storage').waitFor();
  await person.button('Team: Any team').click();
  await person.page.getByRole('menuitemradio', { name: 'Storage', exact: true }).click();
  await person.page.waitForURL(`${consoleUrl}/incidents?q=teamonly&group=team&team=key:storage`);
  await row.waitFor();
  await person.type('Search incidents', 'draft');
  await person.sees('Search is not applied yet.', false);
  await allowed('teams/setMember', { key: 'storage', email: reader, role: 'remove' });
  await row.waitFor({ state: 'detached' });
  await group('Team Storage').waitFor({ state: 'detached' });
  await person.sees('No incident matches the filters');
  assert.equal(await person.holds('Search incidents'), 'teamonly', 'other rights drop the draft');
  await person.button('Team: Team not available').click();
  await person.sees('There is no team to choose yet.');
  assert.equal(await person.page.getByText('Storage').count(), 0, 'the lost name is gone');
  assert.equal(person.page.url(), `${consoleUrl}/incidents?q=teamonly&group=team&team=key:storage`);

  // The admin sees every team, here more than fit.
  for (let n = 10; n < 30; n++) await allowed('teams/create', { key: `team-${n}`, name: `Group ${n}` });
  await admin.reload(() => admin.visit('/incidents'));
  await admin.button('Team: Any team').click();
  const last = admin.page.getByRole('menuitemradio', { name: 'Storage', exact: true });
  await last.waitFor();
  await admin.takesKeys(admin.field('Find a team'));
  await admin.page.keyboard.press('ArrowDown');
  await admin.page.keyboard.press('End');
  await admin.page.waitForFunction(element => element.contains(document.activeElement), await last.elementHandle());
  const [name, { height }] = [await last.boundingBox(), admin.page.viewportSize()];
  assert.ok(name.y > 0 && name.y + name.height <= height, 'the last name came into view');
  await admin.page.keyboard.press('Escape');
  console.log('  a lost team removed its incident, its name and the draft, and kept the address; the last of 21 names came into view');
}

async function prove(engine) {
  const install = await Install.start();
  const browser = await playwright[engine].connect(PLAYWRIGHT_SERVER).catch(async error => {
    await install.remove();
    throw error;
  });
  try {
    console.log(`${engine} ${browser.version()}, image ${await install.image()}`);
    await correctRejectedFields(browser);
    const signOut = 'serverpod_auth_core.status/signOutDevice';
    const token = await install.setupToken();

    const admin = await Reader.open(browser, '/');
    await admin.mustSignIn(0);
    for (const route of ['/alerts', '/incidents']) {
      await admin.reload(() => admin.visit(route));
      await admin.mustSignIn(0);
    }
    console.log('  every list address showed the sign-in form and read no list');
    await admin.visit('/first-admin');
    await correctRefusedToken(admin);
    const claim = await enter(install, admin, {
      address: installer, token, entry: 'firstAdmin/claim', button: 'Create the admin',
    });
    await admin.shows(installer, 'admin');
    assert.equal(admin.page.url(), `${consoleUrl}/incidents`);
    await admin.keepsSessionPrivate(claim.reply);
    assert.equal((await admin.call('people/invite', { email: reader, role: 'viewer' })).status, 200);
    console.log('  the installer claimed the first admin and invited a reader');

    const person = await Reader.open(browser, '/sign-in');
    const codes = [];
    const first = await signIn(install, person);
    codes.push(first.code);
    await person.shows(reader, 'viewer');
    const cookie = await person.keepsSessionPrivate(first.reply);
    assert.equal(await person.person(), reader);
    assert.equal((await person.call('me/get', {}, {})).status, 401, 'the cookie alone is not enough');
    assert.notEqual((await person.call('serverpod_auth_core.status/isSignedIn')).status, 200, 'the status check stays off');
    assert.equal((await admin.call('people/changeRole', { email: reader, role: 'incidentOperator' })).status, 200);
    await person.reload();
    await person.shows(reader, 'operator');
    console.log('  the reader signed in, and a reload showed the changed role');

    await person.page.getByRole('link', { name: /^Alerts/ }).click();
    await install.sendAlert('BeforeDisconnect');
    await person.sees('BeforeDisconnect', false);
    await searches(browser, person);
    await choosesNames(browser, person);
    await keepsChoices(person);
    await person.button('Team: Any team').click();
    await person.page.getByRole('menuitemradio', { name: 'No team', exact: true }).click();
    await person.button('Team: No team').waitFor();
    await person.page.getByRole('link', { name: /^Alerts/ }).click();
    await person.sees('BeforeDisconnect', false);
    const lost = person.sockets.length;
    const reopened = person.page.waitForEvent('websocket', {
      predicate: socket => socket.waitForEvent('framereceived', {
        predicate: ({ payload }) => `${payload}`.includes('"omsr"') && `${payload}`.includes('"success"'),
        timeout: hangGuard,
      }).then(() => true, () => false),
    });
    await install.compose('stop', 'correlia');
    // The new search waits until the server has said again who this is.
    await person.page.getByRole('link', { name: /^Incidents/ }).click();
    await person.sees('Offline');
    await person.button('Team: No team').click();
    await person.sees('Names appear when the connection is back.');
    const none = person.page.getByRole('menuitemradio', { name: 'No team', exact: true, checked: true });
    await person.page.waitForFunction(element => element.contains(document.activeElement), await none.elementHandle());
    assert.ok(await person.field('Find a team').isDisabled());
    await person.page.keyboard.press('Escape');
    await none.waitFor({ state: 'detached' });
    const [calls, late] = [person.requests.length, 'severity=critical&q=reconnect&group=team&team=none'];
    await person.type('Search incidents', 'reconnect');
    await person.page.keyboard.press('Enter');
    await person.page.waitForURL(`${consoleUrl}/incidents?${late}`);
    await install.compose('up', '--wait', 'correlia');
    // The mailbox shares the network of the server's old process.
    await install.compose('up', '--wait', '--force-recreate', '--no-deps', 'mail');
    await reopened;
    assert.ok(person.sockets.length > lost);
    const read = person.requests.findIndex((request, index) => index >= calls && request.url().includes('/incidentConsole/'));
    const confirmed = await Promise.all(person.requests.slice(calls, read)
      .filter(request => request.url().endsWith('/me/get')).map(async request => (await request.response())?.status()));
    assert.ok(confirmed.includes(200), 'no list is read before the person is confirmed');
    await person.page.getByRole('link', { name: /^Alerts/ }).click();
    // A new stream may start with one message about older activity, so only the second one proves a change.
    await install.sendAlert('Reconnected');
    await person.delivers(1, lost);
    await install.sendAlert('AfterReconnect');
    await person.delivers(2, lost);
    await person.sees('AfterReconnect', false);
    await person.shows(reader, 'operator');
    await person.page.getByRole('link', { name: /^Incidents/ }).click();
    await person.sees('AfterReconnect', false);
    assert.equal(person.page.url(), `${consoleUrl}/incidents?${late}`, 'the list kept its filters');
    assert.equal(await person.page.getByRole('button', { name: /Incident \d+, .*BeforeDisconnect/ }).count(), 0, 'the search made offline applies');
    await person.button('Severity: Critical only').waitFor();
    console.log('  after a server restart both lists reconnected in cookie mode and showed a new alert');

    await person.page.route(`**/${signOut}`, route => route.abort());
    await person.button('Sign out').click();
    await person.sees('Correlia did not confirm the sign-out.', false);
    await person.mustSignIn(person.listTraffic());
    await person.page.unroute(`**/${signOut}`);
    await person.reload();
    await person.shows(reader, 'operator');
    assert.equal(person.calls(signOut), 1, 'an interrupted sign-out is not repeated');
    assert.equal((await person.press('Sign out', signOut)).status(), 200);
    let reads = person.listTraffic();
    await person.isSignedOut(reads);
    assert.equal(await person.person(), 401);
    await person.context.addCookies([cookie]);
    assert.equal(await person.person(), 401, 'the old cookie is worthless');
    await person.reload();
    await person.mustSignIn(reads);
    assert.equal(person.calls(signOut), 2);
    console.log('  an interrupted sign-out was reported and not repeated, a confirmed one ended the session');

    await person.context.clearCookies();
    await person.visit('/sign-in');
    // The browser never gets the cookie, as when its settings refuse it.
    let issued;
    await person.page.route('**/codeSignIn/signIn', async route => {
      const request = route.request();
      if (request.method() !== 'POST') return route.fallback();
      const { origin, 'content-type': type, 'x-serverpod-auth-mode': mode } = await request.allHeaders();
      const reply = await fetch(request.url(), {
        method: 'POST',
        headers: { origin, 'content-type': type, 'x-serverpod-auth-mode': mode },
        body: request.postData(),
      });
      const headers = Object.fromEntries(reply.headers);
      const body = await reply.text();
      issued = { status: reply.status, cookie: headers['set-cookie'], body };
      delete headers['set-cookie'];
      return route.fulfill({ status: reply.status, headers, body });
    });
    codes.push((await signIn(install, person)).code);
    await person.page.getByRole('heading', { name: 'Not confirmed', exact: true }).waitFor();
    assert.equal(issued.status, 200, 'the server accepted the code');
    // As above, a failed check must not print the cookie or the token.
    assert.ok(/max-age=604800/i.test(issued.cookie ?? ''), 'the server issued a cookie');
    assert.ok(JSON.parse(issued.body).token === '', 'the reply hides the session');
    assert.equal(await person.person(), 401);
    await person.page.unroute('**/codeSignIn/signIn');
    await person.button('Start again').click();
    const again = await signIn(install, person);
    codes.push(again.code);
    await person.shows(reader, 'operator');
    await person.keepsSessionPrivate(again.reply);
    assert.equal(person.calls(signOut), 2, 'a later sign-in causes no sign-out');
    await person.context.clearCookies();
    assert.equal((await person.press('Sign out', signOut)).status(), 401);
    reads = person.listTraffic();
    await person.isSignedOut(reads);
    await person.reload();
    await person.mustSignIn(reads);
    console.log('  a refused cookie was not shown as success, a new sign-in worked, an expired cookie signed out without a warning');

    codes.push((await signIn(install, person)).code);
    await person.shows(reader, 'operator');
    await person.reload(() => person.visit('/incidents?severity=critical&team=none'));
    await person.button('Team: No team').waitFor();
    await person.sees('AfterReconnect', false);
    await person.button('Severity: Critical only').waitFor();
    assert.equal((await admin.call('people/remove', { email: reader })).status, 200);
    await person.sees('You are signed out.');
    reads = person.listTraffic();
    await install.sendAlert('AfterRemoval');
    await admin.sees('AfterRemoval', false);
    await person.isSignedOut(reads);
    assert.equal(await person.page.getByText('AfterReconnect').count(), 0, 'the rows are gone');
    assert.equal(await person.button('Severity: Critical only').count(), 0, 'the choices are gone');
    assert.equal(await person.button('Team: No team').count(), 0, 'the names are gone');
    assert.equal(await person.person(), 401);
    assert.equal((await admin.call('people/invite', { email: reader, role: 'viewer' })).status, 200);
    codes.push((await signIn(install, person)).code);
    await person.shows(reader, 'viewer');
    await person.sees('AfterRemoval', false);
    console.log('  removal cleared the open list and stopped it for good, and a new invitation let the reader back in');
    await losesTeam(install, admin, person);

    await person.close(codes);
    await admin.close([token, claim.code]);
    console.log(`${engine}: real forms survive reload and reconnect without exposing credentials`);
  } finally {
    await browser.close();
    await install.remove();
  }
}

for (const engine of process.argv.length > 2 ? process.argv.slice(2) : ['chromium', 'firefox', 'webkit']) {
  await prove(engine);
}
