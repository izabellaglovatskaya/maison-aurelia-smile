// Lighthouse on mobile (Phase 6): the ten public pages, with Lighthouse's default mobile settings (a mid-range phone,
// simulated slow 4G, 4x CPU slowdown), in Playwright's headless Chromium. Nothing is sent anywhere: Lighthouse runs
// locally and only opens the site's own pages.
//
// Usage: node tests/helpers/lighthouse.mjs ORIGIN OUT.json [TARGET]
//   ORIGIN  the site, for example http://127.0.0.1:8091 (an isolated copy) or http://127.0.0.1:8090 (the working site)
//   OUT     where to write the summary (scores and key metrics per page, JSON)
//   TARGET  optional: the minimum mobile performance score (0-100). With it, one line per check is printed:
//           "PASS name" or "FAIL name" (performance >= TARGET, accessibility 100, SEO 100, best practices >= 90,
//           LCP <= 2500 ms, CLS <= 0.05); exit status 0 always (the caller counts). The number of lines is fixed
//           (6 per page).
import { writeFileSync } from 'node:fs';
import { chromium } from 'playwright';
import lighthouse from 'lighthouse';

const [origin, out, targetArg] = process.argv.slice(2);
if (!origin || !out) {
  console.error('usage: node tests/helpers/lighthouse.mjs ORIGIN OUT.json [TARGET]');
  process.exit(2);
}
const target = targetArg === undefined ? null : Number(targetArg);
const PATHS = ['/', '/en/', '/soins/', '/en/services/', '/la-clinique/', '/en/about/', '/contact/', '/en/contact-us/',
  '/confidentialite/', '/en/privacy/'];
const PORT = 9339; // Chromium's DevTools port, on 127.0.0.1 only, for Lighthouse to drive the browser

const browser = await chromium.launch({ args: [`--remote-debugging-port=${PORT}`, '--remote-debugging-address=127.0.0.1'] });
const pages = [];
for (const path of PATHS) {
  let row = { path, error: null };
  try {
    const r = await lighthouse(origin + path, {
      port: PORT, output: 'json', logLevel: 'error',
      onlyCategories: ['performance', 'accessibility', 'best-practices', 'seo'],
    });
    const lhr = r.lhr;
    const score = (c) => (lhr.categories[c] && lhr.categories[c].score !== null ? Math.round(lhr.categories[c].score * 100) : null);
    const num = (id) => (lhr.audits[id] ? lhr.audits[id].numericValue : null);
    row = {
      path,
      error: lhr.runtimeError ? lhr.runtimeError.code : null,
      performance: score('performance'),
      accessibility: score('accessibility'),
      bestPractices: score('best-practices'),
      seo: score('seo'),
      fcpMs: Math.round(num('first-contentful-paint')),
      lcpMs: Math.round(num('largest-contentful-paint')),
      tbtMs: Math.round(num('total-blocking-time')),
      cls: Math.round(num('cumulative-layout-shift') * 1000) / 1000,
      speedIndexMs: Math.round(num('speed-index')),
      totalKiB: Math.round(num('total-byte-weight') / 1024),
      requests: lhr.audits['network-requests'] ? lhr.audits['network-requests'].details.items.length : null,
      scriptKiB: Math.round((lhr.audits['resource-summary'] && lhr.audits['resource-summary'].details.items
        .find((i) => i.resourceType === 'script') || { transferSize: 0 }).transferSize / 1024),
      lighthouse: lhr.lighthouseVersion,
    };
  } catch (e) {
    row.error = String(e && e.message ? e.message : e).slice(0, 200);
  }
  pages.push(row);
}
await browser.close();

writeFileSync(out, JSON.stringify({ origin, formFactor: 'mobile', pages }, null, 2) + '\n');

for (const p of pages) {
  console.log(`INFO ${p.path} perf ${p.performance} a11y ${p.accessibility} bp ${p.bestPractices} seo ${p.seo} `
    + `FCP ${p.fcpMs} LCP ${p.lcpMs} TBT ${p.tbtMs} CLS ${p.cls} SI ${p.speedIndexMs} ${p.totalKiB} KiB ${p.requests} req`
    + (p.error ? ` error ${p.error}` : ''));
}
if (target !== null) {
  const report = (name, ok) => console.log(`${ok ? 'PASS' : 'FAIL'} ${name}`);
  for (const p of pages) {
    const ok = !p.error;
    report(`[${p.path}] Lighthouse mobile performance >= ${target} (${p.performance})`, ok && p.performance >= target);
    report(`[${p.path}] Lighthouse accessibility 100 (${p.accessibility})`, ok && p.accessibility === 100);
    report(`[${p.path}] Lighthouse SEO 100 (${p.seo})`, ok && p.seo === 100);
    report(`[${p.path}] Lighthouse best practices >= 90 (${p.bestPractices})`, ok && p.bestPractices >= 90);
    report(`[${p.path}] largest contentful paint <= 2500 ms (${p.lcpMs})`, ok && p.lcpMs > 0 && p.lcpMs <= 2500);
    report(`[${p.path}] cumulative layout shift <= 0.05 (${p.cls}; R130: the first-screen fonts are preloaded)`, ok && p.cls !== null && p.cls <= 0.05);
  }
}
