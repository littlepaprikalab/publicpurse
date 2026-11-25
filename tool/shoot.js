// Screenshots the web build at phone size, for side-by-side checks against design/screens/*.png.
//
//   (cd app && flutter build web --no-web-resources-cdn)
//   node tool/shoot.js OUT_DIR "name=query" ["name=query" ...]
//
// Each argument is a file name and the query string the app reads in debug links,
// e.g. "Pro-Explore=skin=pro&screen=explore". Prints one line per screenshot.
const http = require('http');
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const root = path.join(__dirname, '..', 'app', 'build', 'web');
const types = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.wasm': 'application/wasm',
  '.json': 'application/json', '.png': 'image/png', '.ttf': 'font/ttf', '.otf': 'font/otf', '.css': 'text/css' };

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
  const [outDir, ...shots] = process.argv.slice(2);
  if (!outDir || !shots.length) {
    console.error('usage: node tool/shoot.js OUT_DIR "name=query" ...');
    process.exit(2);
  }
  fs.mkdirSync(outDir, { recursive: true });
  const server = await serve();
  const port = server.address().port;
  const browser = await chromium.launch();
  const scale = Number(process.env.SCALE || 1);
  const errors = [];
  for (const shot of shots) {
    const i = shot.indexOf('=');
    const name = shot.slice(0, i);
    const query = shot.slice(i + 1);
    const page = await browser.newPage({ viewport: { width: 390, height: 844 }, deviceScaleFactor: scale });
    page.on('pageerror', (e) => errors.push(`${name}: ${e.message}`));
    page.on('console', (m) => { if (m.type() === 'error') errors.push(`${name}: ${m.text()}`); });
    await page.goto(`http://localhost:${port}/?${query}`);
    await page.waitForSelector('flt-glass-pane, flutter-view', { timeout: 30000 });
    await page.waitForTimeout(Number(process.env.WAIT || 2500));
    const file = path.join(outDir, `${name}.png`);
    await page.screenshot({ path: file });
    console.log(`shot ${file}`);
    await page.close();
  }
  await browser.close();
  server.close();
  if (errors.length) {
    console.log(`${errors.length} browser error(s):`);
    for (const e of errors.slice(0, 10)) console.log('  ' + e.slice(0, 300));
  }
})();
