const { chromium } = require('playwright-core');
const exe = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
(async () => {
  const b = await chromium.launch({ executablePath: exe, headless: true });
  for (const scheme of ['light','dark']) {
    const ctx = await b.newContext({ viewport:{width:2064,height:1293}, deviceScaleFactor:2, colorScheme:scheme, locale:'en-US',
      userAgent:'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36' });
    const p = await ctx.newPage();
    await p.goto('https://www.wikipedia.org/', {waitUntil:'networkidle', timeout:45000}).catch(e=>console.log(e.message));
    await p.waitForTimeout(1500);
    console.log(scheme, p.url(), await p.title());
    await p.screenshot({ path:`page-${scheme}.png` });
    await ctx.close();
  }
  await b.close();
})();
