import { createRequire } from 'node:module';

const playwright = createRequire(`${process.env.PLAYWRIGHT_DIR}/`)('playwright');

/** Opens a console path in a fresh context of [engine] and requires its form. */
async function opensForm(engine, path, heading) {
  const browser = await playwright[engine].connect(process.env.PLAYWRIGHT_SERVER);
  try {
    const page = await (await browser.newContext()).newPage();
    await page.goto(`http://127.0.0.1:18082${path}`);
    await page.getByRole('heading', { name: heading, exact: true }).waitFor();
    console.log(`${engine}: ${path} opened`);
  } finally {
    await browser.close();
  }
}

let failed = false;
for (const engine of ['chromium', 'firefox', 'webkit']) {
  for (const [path, heading] of [['/sign-in', 'Sign in'], ['/first-admin', 'Create the first admin']]) {
    await opensForm(engine, path, heading).catch(error => {
      failed = true;
      console.error(`${engine}: ${path} has no "${heading}" form\n${error.message}`);
    });
  }
}
process.exitCode = failed ? 1 : 0;
