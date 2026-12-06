# Screenshots

Taken on 2026-12-06 from the local demo site (<http://127.0.0.1:8090/>) in Playwright's headless Chromium, full page,
after scrolling once so that every lazy-loaded photo is in. Desktop: 1440 px wide. Mobile: 390 px wide at 2× pixel
density (780 px files). Compressed to a 256-colour palette. No form was filled or sent.

| File | Page |
|---|---|
| `home-desktop.png`, `home-mobile.png` | Home, French (`/`) |
| `services-desktop.png`, `services-mobile.png` | Services, French (`/soins/`) |
| `contact-desktop.png`, `contact-mobile.png` | Contact with the booking form, French (`/contact/`) |
| `home-en-desktop.png`, `home-en-mobile.png` | Home, English (`/en/`) |
| `lighthouse-mobile.png` | Lighthouse scores on mobile, all ten public pages; raw numbers in `lighthouse-mobile.json` |

The Lighthouse run is `node tests/helpers/lighthouse.mjs http://127.0.0.1:8090 OUT.json 95` (see
[docs/perf/README.md](../perf/README.md)).
