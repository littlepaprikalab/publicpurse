// Renders HTML cards to PNG at 1920x1080 (used by compose.py).
//   node tool/video/render_cards.js JOBS.json
// JOBS.json: [{"html": "/abs/card.html", "png": "/abs/card.png", "transparent": false}, ...]
const fs = require('fs');
const { chromium } = require('playwright');

(async () => {
  const jobs = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1920, height: 1080 } });
  for (const j of jobs) {
    await page.goto('file://' + j.html);
    await page.evaluate(() => document.fonts.ready);
    await page.screenshot({ path: j.png, omitBackground: !!j.transparent });
  }
  await browser.close();
  console.log(`rendered ${jobs.length} cards`);
})();
