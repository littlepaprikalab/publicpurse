// Records the web build scene by scene for the demo video (see docs/DEMO_VIDEO.md).
//
//   (cd app && flutter build web --no-web-resources-cdn)
//   node tool/video/record.js OUT_DIR [scene ...]
//
// Each scene opens a debug link in a phone-sized window, waits for the app, then taps and
// scrolls like a person would, with a visible tap ring. Writes OUT_DIR/<scene>.mp4
// (780x1688, 30 fps), starting once the app has loaded.
const http = require('http');
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const root = path.join(__dirname, '..', '..', 'app', 'build', 'web');
const types = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.wasm': 'application/wasm',
  '.json': 'application/json', '.png': 'image/png', '.ttf': 'font/ttf', '.otf': 'font/otf', '.css': 'text/css' };

const W = 390, H = 844, SCALE = 2;
// The app renders ~8-15 frames a second here, so scenes are recorded at 1/SLOW speed and
// played back at normal speed: scrolling comes out smooth, transitions a little snappier.
const SLOW = Number(process.env.SLOW || 2);
// Flutter web moves about 1 CSS px per 4 px of wheel delta at this device scale.
const WHEEL = 4;

// What each scene shows. `link` is the debug-link query; `run` gets helpers.
const SCENES = {
  // 0:30-0:45, real snapshot: every line of work, then the map.
  browse: { link: 'skin=pro&screen=browse&data=live', run: async (h) => { await h.hold(2.5); await h.scroll(420, 3); await h.hold(2); } },
  where: { link: 'skin=pro&screen=where&data=live', run: async (h) => { await h.hold(3); await h.scroll(260, 2); await h.hold(2.5); } },
  // 0:45-1:30 in one take: the bulletin, Best bets, then the 42,000 sq ft office (cut at 20 s).
  explore: { link: 'skin=pro&screen=explore&data=demo', run: async (h) => {
    await h.hold(4);
    await h.scroll(160, 1.5); await h.hold(1.2);
    await h.tap(/^Custodial: /);
    await h.until(19.6);
    await h.tap(/^Nightly cleaning of a 42,000 sq ft federal office, 17 days left/); // its dot in the sweet spot
    await h.until(23.5);
    await h.scrollTo(/^WATCH OUT/, 330); // What Ember marked: the red pencil's catch
    await h.until(33);
    await h.scrollTo(/^Similar work running nearby/, 250); // Past awards like this
    await h.until(45.5);
  } },
  // 1:30-1:45: the bid brief.
  brief: { link: 'skin=pro&screen=brief&id=demo-01&data=demo', run: async (h) => {
    await h.hold(3.5); await h.scrollTo(/Five nights weekly/, 300); await h.until(9.5); await h.scrollTo(/^Attend mandatory site visit/, 500); await h.until(15.5);
  } },
  // 2:25-2:45: a real Ember reply whose quote the app couldn't find.
  checkthis: { link: 'skin=pro&screen=brief&id=demo-06&data=demo', run: async (h) => {
    await h.hold(2.5); await h.scrollTo(/Check this: quote/, 430, 420, 5); await h.until(20.5);
  } },
  // 2:45-2:52: the same notice in the Fun skin.
  fun: { link: 'skin=fun&screen=notice&id=demo-01&data=demo', run: async (h) => { await h.hold(2.5); await h.scroll(220, 2); await h.until(7.5); } },
};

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

async function record(browser, port, out, name, scene) {
  const frames = path.join(out, `.${name}`);
  fs.rmSync(frames, { recursive: true, force: true });
  fs.mkdirSync(frames, { recursive: true });
  const context = await browser.newContext({ viewport: { width: W, height: H }, deviceScaleFactor: SCALE });
  const page = await context.newPage();
  await page.goto(`http://localhost:${port}/?${scene.link}`);
  await page.waitForSelector('flt-semantics-placeholder', { state: 'attached', timeout: 60000 });
  await page.waitForTimeout(2500);
  await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
  // A ring that shows each tap, like Android's "Show taps".
  await page.evaluate((SLOW) => {
    const s = document.createElement('style');
    s.textContent = '.tapring{position:fixed;width:44px;height:44px;margin:-22px 0 0 -22px;border-radius:50%;background:rgba(200,40,40,.28);border:2px solid rgba(200,40,40,.7);pointer-events:none;z-index:99999;transition:transform ' + (0.45 * SLOW) + 's ease-out,opacity ' + (0.45 * SLOW) + 's ease-out}';
    document.head.appendChild(s);
  }, SLOW);
  await page.waitForTimeout(600);

  // Chrome's screencast sends full-resolution frames whenever the screen changes;
  // each frame is kept with the time it arrived, so holds keep their real length.
  const cdp = await context.newCDPSession(page);
  const list = [];
  cdp.on('Page.screencastFrame', async ({ data, sessionId }) => {
    const f = path.join(frames, `${String(list.length).padStart(5, '0')}.jpg`);
    fs.writeFileSync(f, Buffer.from(data, 'base64'));
    list.push({ f, t: Date.now() });
    await cdp.send('Page.screencastFrameAck', { sessionId }).catch(() => {});
  });
  await cdp.send('Page.startScreencast', { format: 'jpeg', quality: 92, maxWidth: W * SCALE, maxHeight: H * SCALE, everyNthFrame: 1 });
  await page.waitForTimeout(300);
  const t0 = Date.now();

  const log = (m) => { if (process.env.VERBOSE) console.log(`  ${name}: ${m}`); };
  const ring = async (x, y) => page.evaluate(([x, y, SLOW]) => {
    const d = document.createElement('div'); d.className = 'tapring'; d.style.left = x + 'px'; d.style.top = y + 'px';
    document.body.appendChild(d);
    requestAnimationFrame(() => { d.style.transform = 'scale(1.5)'; d.style.opacity = '0'; });
    setTimeout(() => d.remove(), 700 * SLOW);
  }, [x, y, SLOW]);
  const h = {
    hold: (s) => page.waitForTimeout(s * 1000 * SLOW),
    until: async (s) => { const left = t0 + s * 1000 * SLOW - Date.now(); if (left > 0) await page.waitForTimeout(left); },
    scroll: async (px, seconds) => {
      // Paced by the clock: one small wheel step about every 90 ms of recording time.
      const ms = seconds * 1000 * SLOW, steps = Math.max(1, Math.round(ms / 90)), start = Date.now();
      await page.mouse.move(W / 2, H / 2);
      for (let i = 0; i < steps; i++) {
        await page.mouse.wheel(0, (px * WHEEL) / steps);
        const left = start + ((i + 1) * ms) / steps - Date.now();
        if (left > 0) await page.waitForTimeout(left);
      }
    },
    // Scroll at a steady speed until something whose label matches `re` sits at `y` (CSS px) or higher.
    // (Fixed distances drift: the app drops some wheel steps while it renders.)
    scrollTo: async (re, y = 140, pxPerSec = 380, maxSec = 6) => {
      const ms = 90, step = (pxPerSec * WHEEL * ms) / 1000, start = Date.now();
      await page.mouse.move(W / 2, H / 2);
      for (let i = 0; Date.now() - start < maxSec * 1000 * SLOW; i++) {
        const top = await page.evaluate(([src, flags]) => {
          const r = new RegExp(src, flags);
          let best = null;
          for (const e of document.querySelectorAll('flt-semantics')) {
            const t = e.getAttribute('aria-label') || e.textContent || '';
            if (!r.test(t)) continue;
            const b = e.getBoundingClientRect();
            if (b.height > 0 && (!best || b.width * b.height < best.a)) best = { a: b.width * b.height, top: b.top };
          }
          return best ? best.top : null;
        }, [re.source, re.flags]);
        if (top !== null && top <= y) { log(`reached ${re} at ${Math.round(top)}`); return; }
        await page.mouse.wheel(0, step);
        const left = start + (i + 1) * ms * SLOW - Date.now();
        if (left > 0) await page.waitForTimeout(left);
      }
      log(`did not reach ${re}`);
    },
    tap: async (label) => {
      log(`tap ${label}`);
      const el = page.getByRole('button', { name: label }).first();
      await el.waitFor({ timeout: 15000 });
      const b = await el.boundingBox();
      const x = b.x + b.width / 2, y = b.y + b.height / 2;
      await page.mouse.move(x, y); await ring(x, y); await page.waitForTimeout(250 * SLOW);
      await el.click({ force: true });
    },
  };
  await scene.run(h);
  const t1 = Date.now();
  await cdp.send('Page.stopScreencast').catch(() => {});
  await context.close();

  // Frames -> a 30 fps clip: each frame lasts until the next one arrived.
  const first = list.findIndex((x) => x.t >= t0);
  const use = list.slice(Math.max(0, first - 1));
  const lines = [];
  use.forEach((x, i) => {
    const from = Math.max(x.t, t0), to = i + 1 < use.length ? Math.max(use[i + 1].t, t0) : t1;
    if (to > from) lines.push(`file '${x.f}'`, `duration ${((to - from) / 1000 / SLOW).toFixed(4)}`);
  });
  lines.push(`file '${use[use.length - 1].f}'`);
  const concat = path.join(frames, 'list.txt');
  fs.writeFileSync(concat, lines.join('\n'));
  const file = path.join(out, `${name}.mp4`);
  require('child_process').execFileSync('ffmpeg', ['-v', 'error', '-y', '-f', 'concat', '-safe', '0', '-i', concat,
    '-vf', `scale=${W * SCALE}:${H * SCALE}:flags=lanczos,fps=30,format=yuv420p`, '-c:v', 'libx264', '-crf', '16', '-preset', 'medium', file]);
  fs.rmSync(frames, { recursive: true, force: true });
  console.log(`${name}: ${file} (${((t1 - t0) / 1000 / SLOW).toFixed(1)} s, ${use.length} frames)`);
}

(async () => {
  const [out, ...names] = process.argv.slice(2);
  if (!out) { console.error('usage: node tool/video/record.js OUT_DIR [scene ...]'); process.exit(2); }
  fs.mkdirSync(out, { recursive: true });
  const server = await serve();
  const browser = await chromium.launch();
  for (const name of names.length ? names : Object.keys(SCENES)) {
    if (!SCENES[name]) { console.error(`no scene ${name}`); continue; }
    try { await record(browser, server.address().port, out, name, SCENES[name]); }
    catch (e) { console.log(`FAIL ${name}: ${String(e.message).split('\n')[0]}`); }
  }
  await browser.close();
  server.close();
})();
