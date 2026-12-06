# Speed: Lighthouse on mobile (Phase 6)

Measured on the working site (<http://127.0.0.1:8090/>) on 2026-12-06 with Lighthouse 13.7.0 in Playwright's
headless Chromium, Lighthouse's default mobile settings (a mid-range phone, simulated slow 4G, 4× CPU slowdown), all
ten public pages (the "after" run again after the R130 font preload). Raw summaries: [before.json](before.json)
(before the changes) and [after.json](after.json).

Re-run (read-only, takes about a minute):

```bash
node tests/helpers/lighthouse.mjs http://127.0.0.1:8090 /tmp/lighthouse.json 95
```

The local site has no network delay of its own: Lighthouse simulates the slow connection, so the numbers compare the
pages with each other and before / after, not with a hosted site.

## Target

Set from the first run, where every page already scored 98–99:

- **performance ≥ 95** on every page on mobile (a margin for the run-to-run spread);
- largest contentful paint ≤ 2.5 s and cumulative layout shift ≤ 0.05 (stricter than Google's "good" 0.1, since
  R130);
- accessibility 100, SEO 100, best practices ≥ 90.

`tests/content-isolated.test.sh` checks the same target on the isolated copy (60 checks), and
`tests/helpers/check_perf.py` checks the markup behind it (120 checks).

## What changed

- **No script that the pages do not need.** The pages use only Elementor containers, headings, text, images, buttons
  and shortcodes, which work without Elementor's frontend scripts. Elementor's frontend scripts, jQuery UI, Hello
  Elementor's frontend script, and with them jQuery and jQuery Migrate, are no longer loaded on the public pages. The
  Elementor editor and its preview still load everything (`inc/performance.php`).
- **Contact Form 7 only where the form is:** its script and style load only on the two contact pages.
- **Lazy loading:** only the first photo of a page loads early (`fetchpriority="high"`); every other image is
  lazy-loaded. Elementor's own image loading loaded the first three images early and wrote `loading="lazy"` twice
  on images that already had it; WordPress's own logic is used instead (no database change).
- **Font preload (R130, after the first "after" run):** the French privacy page shifted by 0.093 (limit 0.1) when the
  fonts arrived (`font-display: swap`). The three fonts of the first screen (Inter 400 and 600, Cormorant Garamond
  700) are now preloaded: the layout shift is 0 on every page. "After" below is measured with the preload.
- **WebP:** every photo was already WebP (1440 px wide, with the smaller sizes WordPress makes for `srcset`), so
  nothing changed there. The fonts are self-hosted WOFF2.

## Before → after

| Page | Performance | FCP (s) | LCP (s) | TBT (ms) | CLS | Requests | Weight (KiB) | Scripts (KiB) |
|---|---|---|---|---|---|---|---|---|
| `/` | 99 → 100 | 1.7 → 1.2 | 1.7 → 1.2 | 0 → 0 | 0.06 → 0 | 39 → 24 | 263 → 149 | 126 → 0 |
| `/en/` | 98 → 100 | 1.8 → 1.2 | 2.0 → 1.2 | 0 → 0 | 0.023 → 0 | 39 → 24 | 263 → 149 | 126 → 0 |
| `/soins/` | 98 → 100 | 1.8 → 1.2 | 1.8 → 1.2 | 0 → 0 | 0.023 → 0 | 37 → 22 | 320 → 207 | 126 → 0 |
| `/en/services/` | 98 → 100 | 1.8 → 1.2 | 1.8 → 1.7 | 0 → 0 | 0.023 → 0 | 37 → 22 | 319 → 206 | 126 → 0 |
| `/la-clinique/` | 98 → 99 | 1.8 → 1.2 | 2.0 → 2.0 | 0 → 0 | 0.023 → 0 | 36 → 21 | 321 → 207 | 126 → 0 |
| `/en/about/` | 98 → 99 | 1.8 → 1.2 | 2.0 → 2.0 | 0 → 0 | 0 → 0 | 36 → 21 | 320 → 206 | 126 → 0 |
| `/contact/` | 98 → 100 | 2.0 → 1.5 | 2.0 → 1.5 | 1 → 0 | 0.023 → 0 | 36 → 26 | 329 → 235 | 126 → 18 |
| `/en/contact-us/` | 98 → 100 | 2.0 → 1.5 | 2.0 → 1.5 | 0 → 0 | 0.023 → 0 | 36 → 26 | 328 → 234 | 126 → 18 |
| `/confidentialite/` | 98 → 100 | 2.0 → 1.2 | 2.0 → 1.2 | 0 → 0 | 0 → 0 | 32 → 17 | 236 → 119 | 126 → 0 |
| `/en/privacy/` | 98 → 100 | 2.0 → 1.2 | 2.0 → 1.2 | 0 → 0 | 0 → 0 | 32 → 17 | 235 → 118 | 126 → 0 |

Script weight is the transferred size of JavaScript. The contact pages keep Contact Form 7's script (about 18 KiB
transferred).
