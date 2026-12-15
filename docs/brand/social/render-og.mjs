// Social cards rendered from the live page's own CSS and markup.
// node og.mjs <outdir> [guides]  -> og.jpg (1200x630) and og/guides/<slug>.jpg
import { chromium } from 'playwright-core';
import fs from 'fs';
const [out, mode] = process.argv.slice(2);
const base = process.env.BASE || 'http://127.0.0.1:3057';
const b = await chromium.launch({ executablePath: process.env.HOME + '/bin/google-chrome' });
const ctx = await b.newContext({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 1, colorScheme: 'light', reducedMotion: 'reduce' });
const p = await ctx.newPage();
await p.goto(base + '/', { waitUntil: 'networkidle' });
const css = `
  body{margin:0;overflow:hidden}
  .og{position:fixed;inset:0;width:1200px;height:630px;background:var(--bg);display:grid;grid-template-columns:600px 1fr;grid-template-rows:630px;overflow:hidden;font-family:var(--font)}
  .og-copy{padding:72px 0 64px 80px;display:flex;flex-direction:column}
  .og-copy > svg.brand-wordmark{height:34px;width:auto;flex:none;align-self:flex-start;color:var(--text)}
  .og-copy h1{margin-top:auto;font:600 76px/1 var(--font);letter-spacing:-.045em;color:var(--text);max-width:9ch}
  .og-copy p{margin-top:26px;font:400 25px/1.4 var(--font);color:var(--text-2);max-width:24ch}
  .og-ui{position:relative;padding:64px 0 0 20px}
  .og-ui .hero-ui{width:430px;justify-self:start}
  .og-ui .ui-sec-recent,.og-ui .ui-rows{display:block}
  .og-ui .ui-note{left:-60px;bottom:auto;top:430px}
  .og-ui .hero-ui::before{inset:-24px -400px -400px 40px;display:block}
  .og.guide{grid-template-columns:1fr}
  .og.guide .og-copy{padding:72px 80px 68px}
  .og.guide .og-copy h1{font-size:64px;max-width:20ch;line-height:1.06;letter-spacing:-.035em}
  .og-cat{display:flex;align-items:center;gap:12px;margin-top:auto;font:600 20px/1 var(--font);letter-spacing:.06em;text-transform:uppercase;color:var(--accent-text)}
  .og-cat .granary{font-size:30px}
  .og.guide .og-copy h1{margin-top:22px}
  .og-foot{margin-top:40px;padding-top:26px;border-top:1px solid var(--line);font:500 22px/1 var(--font);color:var(--text-2);display:flex;justify-content:space-between}
`;
await p.addStyleTag({ content: css });
// home card
await p.evaluate(() => {
  const og = document.createElement('div'); og.className = 'og';
  const logo = document.querySelector('.nav-mark').innerHTML;
  og.innerHTML = `<div class="og-copy">${logo}<h1>Know what's left, together.</h1><p>A shared cash envelope budget for the whole household.</p></div><div class="og-ui"></div>`;
  og.querySelector('.og-ui').append(document.getElementById('hero-ui').cloneNode(true));
  document.body.replaceChildren(og);
});
await p.waitForTimeout(300);
await p.screenshot({ path: `${out}/og.jpg`, type: 'jpeg', quality: 86 });
console.log('og.jpg');
if (mode === 'guides') {
  const guides = JSON.parse(fs.readFileSync(process.env.GUIDES, 'utf8'));
  fs.mkdirSync(`${out}/og/guides`, { recursive: true });
  const glyph = fs.readFileSync(process.env.GLYPH, 'utf8');
  const logo = await p.evaluate(() => document.querySelector('.og-copy').firstElementChild.outerHTML);
  for (const g of guides) {
    await p.evaluate(({ g, glyph, logo }) => {
      const og = document.createElement('div'); og.className = 'og guide';
      og.innerHTML = `<div class="og-copy">${logo}<span class="og-cat">${glyph}<span></span></span><h1></h1><div class="og-foot"><span></span><span>Dura guides</span></div></div>`;
      og.querySelector('.og-cat span').textContent = g.category;
      og.querySelector('h1').textContent = g.title;
      og.querySelector('.og-foot span').textContent = g.meta;
      document.body.replaceChildren(og);
    }, { g, glyph, logo });
    await p.screenshot({ path: `${out}/og/guides/${g.slug}.jpg`, type: 'jpeg', quality: 84 });
  }
  console.log(guides.length, 'guide cards');
}
await b.close();
