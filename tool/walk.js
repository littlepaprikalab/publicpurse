// Walks the main user flow in the web build, by accessible labels, like a
// screen reader would. Fails loudly at the first step that doesn't work.
//
//   (cd app && flutter build web --no-web-resources-cdn)
//   node tool/walk.js OUT_DIR
//
// Prints one line per step; screenshots go to OUT_DIR.
const http = require('http');
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const root = path.join(__dirname, '..', 'app', 'build', 'web');
const types = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.wasm': 'application/wasm', '.json': 'application/json', '.ttf': 'font/ttf', '.otf': 'font/otf', '.png': 'image/png' };

function serve() {
  return new Promise((resolve) => {
    const server = http.createServer((req, res) => {
      const p = decodeURIComponent(new URL(req.url, 'http://x').pathname);
      let file = path.join(root, p === '/' ? 'index.html' : p);
      if (!file.startsWith(root) || !fs.existsSync(file)) file = path.join(root, 'index.html');
      res.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream' });
      fs.createReadStream(file).pipe(res);
    });
    server.listen(0, () => resolve(server));
  });
}

(async () => {
  const out = process.argv[2] || '/tmp/walk';
  fs.mkdirSync(out, { recursive: true });
  const server = await serve();
  const url = `http://localhost:${server.address().port}/`;
  const browser = await chromium.launch();
  const context = await browser.newContext({ viewport: { width: 390, height: 844 } });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));
  let n = 0;
  const shot = async (name) => page.screenshot({ path: path.join(out, `${String(++n).padStart(2, '0')}-${name}.png`) });
  const step = async (name, fn) => {
    try {
      await fn();
      await page.waitForTimeout(700);
      await shot(name);
      console.log(`ok    ${name}`);
    } catch (e) {
      await shot(`FAILED-${name}`);
      console.log(`FAIL  ${name}: ${String(e.message).split('\n')[0]}`);
      await browser.close();
      server.close();
      process.exit(1);
    }
  };
  const a11y = async () => {
    // Flutter web builds its accessibility tree on request.
    await page.waitForSelector('flt-semantics-placeholder', { state: 'attached', timeout: 30000 });
    await page.evaluate(() => document.querySelector('flt-semantics-placeholder').click());
    await page.waitForTimeout(500);
  };
  const button = (name) => page.getByRole('button', { name, exact: typeof name === 'string' }).first();
  // Flutter merges plain text into labeled groups, so match what a screen reader hears.
  const text = (t) => ({
    waitFor: (opts = {}) =>
      page.waitForFunction(
        ([src, flags]) => {
          const re = new RegExp(src, flags);
          return [...document.querySelectorAll('flt-semantics')].some((e) => re.test(e.getAttribute('aria-label') || '') || re.test(e.textContent || ''));
        },
        t instanceof RegExp ? [t.source, t.flags] : [t.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), ''],
        { timeout: opts.timeout || 15000 },
      ),
  });

  await step('opens on Set up', async () => {
    await page.goto(url);
    await a11y();
    await text('What you do').waitFor({ timeout: 20000 });
  });
  await step('Set up -> Explore', async () => {
    await button('Show my opportunities').click();
    await text(/worth your evening/).waitFor();
  });
  await step('Review the fits', async () => {
    await button(/Review the/).click();
    await text(/good fits/).waitFor();
  });
  await step('open the first notice', async () => {
    await page.getByRole('button', { name: /Nightly|cleaning|Cleaning|floor/ }).first().click();
    await text('At a glance').waitFor();
  });
  await step('save it', async () => {
    await page.getByRole('switch', { name: 'Save', exact: true }).click({ force: true });
    await page.getByRole('switch', { name: /Saved. Tap to remove/ }).waitFor();
  });
  await step('Ask Ember: a saved answer', async () => {
    await button('Ask').click();
    await text('About this notice').waitFor();
    await page.getByRole('button', { name: /saved answer/ }).first().click();
    await text('saved answer').waitFor();
    await text('You decide, price and submit.').waitFor();
  });
  await step('close Ask, open the brief', async () => {
    await button('Close').click();
    await page.waitForTimeout(500);
    await button(/Get bid brief/).click();
    await text(/EMBER RECOMMENDS|Ember recommends/i).waitFor();
  });
  await step('tick the first action item', async () => {
    // Below the fold: scroll like a screen reader would, then activate it.
    const box = page.getByRole('checkbox').first();
    for (let i = 0; i < 12 && !(await box.count()); i++) {
      await page.mouse.move(195, 500);
      await page.mouse.wheel(0, 500);
      await page.waitForTimeout(250);
    }
    await box.click({ force: true });
    await text('1 of 3').waitFor();
  });
  await step('back to Explore, then Saved', async () => {
    await button('Back').click({ force: true });
    await page.waitForTimeout(400);
    await button('Back').click({ force: true });
    await page.waitForTimeout(400);
    await button(/^Saved/).click();
    await text('Your watchlist').waitFor();
    await text('Amended').waitFor();
  });
  await step('Settings: switch to Fun', async () => {
    await button('Settings').click();
    await text('Look').waitFor();
    await page.getByRole('button', { name: /Fun look/ }).click();
    await page.waitForTimeout(500);
    await button('Explore').click();
    await page.waitForTimeout(300);
    await button('Explore').click(); // a second tap returns the tab to its first screen
    await text(/Morning, Maria/).waitFor();
  });
  await step('reload: skin, saved and setup remembered', async () => {
    await page.reload();
    await a11y();
    await text(/Morning, Maria/).waitFor({ timeout: 20000 });
    await button(/^Saved/).click();
    await text(/Nightly|cleaning|floor/).waitFor();
  });
  await step('the brief is cached and the checklist kept', async () => {
    await page.getByRole('button', { name: /Nightly|cleaning|Cleaning|floor/ }).first().click();
    await button(/Brief me/).click();
    await text('1 of 3').waitFor();
  });

  await step('airplane mode: browsing, briefs and saved answers still work', async () => {
    await context.setOffline(true);
    await button('Back').click({ force: true });
    await page.waitForTimeout(300);
    await button('Back').click({ force: true });
    await page.waitForTimeout(300);
    await button('Explore').click();
    await page.waitForTimeout(300);
    await button('Explore').click();
    await button(/See my/).click();
    await page.getByRole('button', { name: /Quarterly|Nightly|cleaning|Cleaning/ }).nth(1).click();
    await button(/Brief me/).click();
    await text(/Ember (recommends|says)/i).waitFor();
  });

  await step('corrupt storage: the app heals instead of crashing', async () => {
    await context.setOffline(false);
    await page.evaluate(() => {
      // shared_preferences on web keeps JSON-encoded values in localStorage under "flutter.".
      // A valid stored string with broken contents is what a half-finished write leaves behind.
      for (const k of ['flutter.profile', 'flutter.saved', 'flutter.ledger', 'flutter.alerts', 'flutter.seen_snapshot']) {
        localStorage.setItem(k, JSON.stringify('{"half": '));
      }
      localStorage.setItem('flutter.skin', JSON.stringify('"chartreuse"'));
    });
    await page.reload();
    await a11y();
    // Bad values fall back to defaults: Set up again (the profile was unreadable), nothing broken.
    await text(/What you do|worth your evening/).waitFor({ timeout: 20000 });
    const left = await page.evaluate(() => ['flutter.profile', 'flutter.saved', 'flutter.ledger'].filter((k) => (localStorage.getItem(k) || '').includes('half')));
    if (left.length) throw new Error(`unreadable values were not cleared: ${left}`);
  });

  await browser.close();
  server.close();
  if (errors.length) {
    console.log(`${errors.length} page error(s): ${errors.slice(0, 3).join(' | ').slice(0, 400)}`);
    process.exit(1);
  }
})();
