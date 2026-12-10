// Telecharge les fichiers d'une page itch.io gratuite (packs CC0 de Quaternius) via Chromium headless :
// node tools_itch_download.js <url de la page> <dossier> [filtre de nom]
const { chromium } = require('playwright');
(async () => {
  const [,, page_url, out_dir, match] = process.argv;
  const b = await chromium.launch();
  const ctx = await b.newContext({ acceptDownloads: true });
  const p = await ctx.newPage();
  await p.goto(page_url + '/purchase', { waitUntil: 'domcontentloaded' });
  await p.click('a.direct_download_btn, a:has-text("No thanks")');
  await p.waitForSelector('a.download_btn', { timeout: 30000 });
  const btns = await p.$$('div.upload');
  for (const u of btns) {
    const name = await u.$eval('.name', e => e.getAttribute('title'));
    if (match && !name.includes(match)) continue;
    const [dl] = await Promise.all([p.waitForEvent('download', { timeout: 600000 }), u.$eval('a.download_btn', e => e.click())]);
    await dl.saveAs(out_dir + '/' + name);
    console.log('OK', name);
  }
  await b.close();
})().catch(e => { console.error(e); process.exit(1); });
