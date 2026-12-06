# Maison Aurelia Smile — Project Plan

This file holds the approved plan, all decisions made so far, open questions and the current status.
It is the single source of truth for continuing the work in a new session.

## Status

| | |
|---|---|
| Current phase | **Ready to go public** (2026-12-06): R139–R142 fixed, screenshots, README showcase, pre-publication check done (see "Before going public") |
| Next step | The owner decides: push the new commits, rewrite the history (local paths in old commits) or not, make the repository public, turn on branch protection for `main` |
| Tests (2026-12-06, before going public) | `content-isolated` 3191, `install-isolated` 224, `rebuild-isolated` 15, `backup-isolated` 88, `env` 603, `wp-cli` 138, `ci` 42, `scaffold` 198, `local-env` 47 — all passed (4546), one after another. Lighthouse on 8090: 60/60 against the target |
| Blocked on | Nothing |
| Decided (2026-12-06, before going public) | R139–R142 fixed; see "Before going public" |
| Tests (2026-12-06, R139–R142) | `ci` 42 (new), `scaffold` 172, `content-isolated` 3188 (before the review's allow-list change), `env` 603, `wp-cli` 138 — all passed. Red first: `ci` 24 failed before the code; the review's `.gitattributes` bypass 4 failed before its fix; the `.gitleaksignore` case failed on the first version of the script; CORS on uploaded files shown on 8090 and on a throwaway Caddy before the change |
| Decided (2026-12-06, after Phase 7) | See "Owner's decisions after Phase 7" |
| Tests (2026-12-06, after Phase 7) | `content-isolated` 3184, `install-isolated` 224, `rebuild-isolated` 15, `backup-isolated` 88, `env` 603, `wp-cli` 138, `scaffold` 170, `local-env` 47 — all passed. On 8090: pages 579/579, SEO 203/203, speed 130/130, Lighthouse 60/60 (CLS 0), no CSP violation (20/20), the contact page at localhost:8090 loads with no CSP violation or failed request |
| Decided (2026-12-06, Phase 7) | README sections (SEO, Speed, Backup and restore, Security headers, Known limitations, Moving to a real site), CREDITS, client guide `docs/CLIENT-GUIDE.md`; `scripts/backup.sh` and `scripts/restore.sh` (restore tested only on throwaway servers); Permissions-Policy and Content-Security-Policy in Caddy (public self-only, SVG sandbox R85, editor-safe policy for admin, login and preview), live on 8090 after a restart. Details: "Phase 7 result" |
| Tests (2026-12-06, Phase 7) | Final acceptance run: see "Final acceptance run". Red first: headers on 8090 before the change (no CSP, no Permissions-Policy); `backup-isolated` 24 failed before the scripts existed; the row-count warning check failed before its fix |
| Decided (2026-12-06, Phase 6) | Speed target from the first run: Lighthouse mobile performance ≥ 95 on every page, LCP ≤ 2.5 s, CLS ≤ 0.1, accessibility and SEO 100, best practices ≥ 90. Public pages without Elementor's frontend scripts and jQuery; Contact Form 7 only on the contact pages; only the first image loads early. Theme only (live on 8090 at once, no database change). Details: "Phase 6 result" |
| Tests (2026-12-06, Phase 6) | `content-isolated` 3121, `scaffold` 147 — all passed. Red: `check_perf.py` on 8090 before the code, 64 of 120 failed. On 8090 after: speed checks 120/120, page checks 579/579, Lighthouse 60/60 |
| Decided (2026-12-06, Phase 5) | Titles and descriptions in `content/pages/*.json` (`seo`), written to Rank Math by `content.sh import`; `hreflang` fr / en / x-default (French); `Dentist` structured data with the site's fictional data and "CHF 80–400 (fictional prices)"; no `Article` / author `Person` nodes; the administrator's user name is not published (author archives redirect, REST users hidden from visitors, oEmbed without author, no "Written by"). Sitemap: Rank Math, pages only. Working site: dump `~/Backups/maison-aurelia-before-phase5-20261206-105016/`, then `import --force` (front page 234). Details: "Phase 5 result" |
| Tests (2026-12-06, Phase 5) | `content-isolated` 2938, `scaffold` 147 (3 of its checks cover Phase 6–7 files already in the working tree) — all passed. A first green run had 1 failure ("the working site was not touched"), caused by my own page requests to 8090 during the run (`wp-content` folder time changed, no file in it); a second run crashed its throwaway MariaDB (signal 11) while another throwaway server ran in parallel; the third run, alone and without requests to 8090, passed. Rule kept: no request to 8090 and no other throwaway database server during an isolated run. On 8090: SEO checks 203/203, page checks 579/579. Red evidence: the SEO checks against 8090 before the code (166 of 180 failed; after the reviews, 10 and then 13 new checks failed before their fixes). `install-isolated`, `env`, `wp-cli` not re-run (no change to what they test) |
| Decided (2026-12-06, R99, R109) | R99: in both forms the `[acceptance consent]` tag comes before the consent text, so Tab reaches the checkbox before the privacy link (as shown, WCAG 2.4.3); CSS: the consent label is a flex column, the checkbox stays in front of the text, the field wrapper with the error message goes below the text (`order`). R109: `mas_message_has_link()` counts a pattern that cannot run (`preg_match` false, for example invalid UTF-8) as a link, so such a message is refused (fail closed) |
| Tests (2026-12-06, R99, R109) | `content-isolated` 2723, `scaffold` 143 — all passed. Red run before the code: 7 failed (2 static order checks, 4 browser Tab-order checks at 375 and 1440 px in fr and en, 1 R109 check); the new "error message below the text" check was green from the start (a guard for the new markup). `install-isolated`, `env`, `wp-cli` not re-run (no change to what they test). Page checks on 8090 after the CSS change: 579/579 |
| Decided (2026-12-06, Phase 4c) | Dump in `~/Backups/maison-aurelia-before-4c-20261206-101740/` (folder 700, files 600: database dump, `uploads.tar.gz`, `wp-config.php.before`, row counts). The working `.env.local` got `FORM_HMAC_KEY` (`init-env.sh --add-missing`, no other line changed); `set-form-key.sh` wrote `MAS_FORM_HMAC_KEY` (backup `backups/wp-config.php.20261206-081809.bak`, identical to the dumped copy; atomic replace); `content.sh import --force` re-imported the ten pages (new IDs, front page 116) and created the forms `booking.en` (154) and `booking.fr` (155). The test mails were deleted from Mailpit by their marker. The rate-limit and used-token rows of the check expire by themselves (no manual change to the working database) |
| Tests (2026-12-06, Phase 4c, working site) | Dump check: 19 tables, 996 rows, identical in every table after a load into a throwaway MariaDB (`127.0.0.1:33309`, removed afterwards), "Dump completed" marker, 66 entries in the uploads archive. On 8090: page checks 579/579, no external request 10/10, no `Set-Cookie`, form checks 9/9 (fr and en accepted with mail in Mailpit, the same token twice refused, a link refused, the 6th request of the hour refused), `local-env` 47/47, no secret in any output or committable file |
| Decided (2026-12-06, R100–R107) | Owner: fix R100, R104, R105 (tests first), R106 (wording); R101, R102, R103 are not fixed but listed in the README under "Known limitations of the spam protection"; R96–R99 and R107 listed for the owner. R100: token `TIME.NONCE.SIGNATURE` (16 random hex characters), signed over `mas-form-time|FORM_ID|TIME|NONCE`; once the request's mail is sent (`wpcf7_mail_sent`), the token is marked as used in the transient `mas_tk_` + 40 hex of an HMAC of the token (no personal data) until TIME + 2 h; a request refused by the field checks, or whose mail fails, keeps its token; old two-part tokens refused. R104: also bare domains of a list of common TLDs (with or without a path), `hxxp://`, `[.]` / `(.)` / `[dot]`; email addresses (also `anna.li@…`), abbreviations and decimals stay allowed. R105: `scripts/wp/set-form-key.php` sets `umask 077`, writes a temporary file next to `wp-config.php`, keeps a backup of the old file in `backups/` (600, folder 700, must be a real folder of this user) and renames the new file over it; nothing changes if any step fails; a symbolic link is refused; the same key writes nothing. A page cache must not serve the contact pages (README) |
| Tests (2026-12-06, R100–R107) | `content-isolated` 2710, `install-isolated` 224, `scaffold` 143, `env` 603, `wp-cli` 138 — all passed (`env` and `wp-cli` run before the review fixes, which do not touch what they test). Red runs before the code: `content-isolated` 95 failed and `install-isolated` 12, all new checks; after the reviews, again red first: `content-isolated` 13 failed (email like `anna.li@`, token kept after a failed mail), `install-isolated` 1 (umask). `local-env` not run (working site's services and data unchanged) |
| Decided (2026-12-06, Phase 4b) | Honeypot field `mas-website` (hidden off-screen, `aria-hidden`, `tabindex="-1"`); signed time field `_mas_ts` (HMAC of form id and time; refused under 3 s or over 2 h, or from the other form); 5 accepted submissions per hour per client address (`REMOTE_ADDR` only), kept as a transient named by an HMAC of the address with the secret `FORM_HMAC_KEY` (64 hex, `.env.local`, never in git, never shown; copied into `wp-config.php` as `MAS_FORM_HMAC_KEY` through standard input only), value = count and start, expiry at most one hour; expired entries removed on each valid booking request and by an hourly WP-cron event (WP-cron needs a visit: strict removal without visitors needs a system scheduler, Phase 7); `MAS_FORM_RATE_LIMIT` in `wp-config.php` overrides 5 (test copies only). Links in the message refused (`http://`, `https://`, `ftp://`, `www.`, `<a `, `[url`). No valid key: every submission refused (fail closed). One generic spam message per language (reload, try later, or call). Policy (fr, en) and README describe it |
| Tests (2026-12-06, Phase 4b) | `content-isolated` 2626, `install-isolated` 205, `env` 603, `scaffold` 143, `wp-cli` 138, `rebuild-isolated` 15 — all passed (red run before the code: `content-isolated` 121 failed, `install-isolated` 19, `env` 28, `scaffold` 1). `local-env` not run (working site unchanged) |
| Decided (2026-12-05, R88–R95) | Fixed (tests first): R88, R89, R90, R91, R93, R95. R92: Contact Form 7 stays pinned (`MAS_CF7_VERSION` in `config/versions.sh`, already 6.2.6); rule: after any CF7 update, run the form's browser tests (`content-isolated`) before using it (README, `versions.sh`). R94: rule: the forms are edited in the repository (`content/forms/*.json`, then `import --force`), not in the CF7 screen, or `import --force` overwrites the change (README; client guide in Phase 7) |
| Tests (2026-12-05, R88–R95) | `content-isolated` 2456, `scaffold` 138 — all passed (red run: 22 failed in `content-isolated` and 1 in `scaffold`, all new checks; R90 and R95 green from the start as expected, R95 with a self-test on the old layout) |
| Decided (2026-12-05, Phase 4a) | Phone optional, email required (owner). Phone: 6–15 digits, only digits, spaces and `+ ( ) . / -` (owner accepted 15, the limit of Contact Form 7's own rule and of international numbers). The language radio group is plain `[radio]` (Contact Form 7 has no `radio*`; a radio group is always required; empty, unknown and label values refused on the server, tested). Policy: a request goes by email to the clinic only and is not stored in the database; health information written in the message is only in that email; the email is kept by the clinic; periods for a lawyer. The only database change caused by a submission is WordPress core's option `secret_key` (see "Phase 4a result"), named in the policy and the README. README: a real client site needs a real SMTP service instead of Mailpit (Phase 7). R87 resolved (the privacy text about the form is rewritten) |
| Tests (2026-12-05, Phase 4a) | `content-isolated` 2411, `install-isolated` 179, `scaffold` 136 — all passed (red run before the code: 2066 passed, 336 failed). `env`, `wp-cli`, `rebuild-isolated` not re-run (no change to what they test); `local-env` not run (working site unchanged) |
| Decided (2026-12-05) | New palette approved by the owner and in the project: white `#FFFFFF`, lavender `#EDE7F6` / `#F5F1FA`, violet `#6D4AA8` (buttons, links), deep violet `#4A3277` (headings), text `#2B2A33`; light oak and dark walnut removed. Metallic gold only as decoration through `--gold-metal`: never a text colour, never under or over text, no animation. Gold finish of the home page (10 items) approved. Fixed after review: hero ornament reset stronger than Elementor's overlay, `-webkit-` mask twins, menu line only on `a[aria-current="page"]`, `X-Content-Type-Options: nosniff` in the Caddy template, every theme PHP file guarded by `ABSPATH`, an early `exit` in a test loop now runs in a subshell. Kept as documented rules (Design, README): hero inset and gold-button padding change in CSS and Elementor together; `e-no-lazyload` on every new section; no dividers in the Elementor editor preview. The working site's theme files are the project's own, so the new theme already shows on 8090; its database and Caddy are unchanged |
| Owner decisions pending | Photo sources (before 3b). Security headers for Phase 7 (security review 2026-12-05, Low): `Content-Security-Policy: frame-ancestors 'self'`, a report-only CSP (a strict CSP would break Elementor), `Permissions-Policy` for camera, microphone and geolocation; no HSTS on plain-HTTP localhost. Minor findings: R2, R4, R5, R6, R8, R10, R11, R13, R14, R15, R17, R18, R22–R45, R48–R62 (R46 and the `aria-current` part of R47 fixed in 3b-2); deferred from the Phase 3b-1 review: R64, R65, R70, R73 (rare cases), R74 (Phase 5). R75–R79 fixed (owner's decision); from the Phase 3b-3 reviews: R80, R82, R83, R84, R86 fixed, R81 skipped, R85 deferred to Phase 7 (CSP sandbox for SVG) |
| Decided (2026-12-05, Phase 3b) | Plan of 3b approved: four steps 3b-1…3b-4, one commit each; page addresses `/soins/`, `/la-clinique/`, `/contact/`, `/confidentialite/` and `/en/services/`, `/en/about/`, `/en/contact/` (changed in 3b-2 to `/en/contact-us/`, see below), `/en/privacy/`. Photos chosen by the owner (the 8 recommended ones, Geneva: `yEsQzAhDKQs`). Photo 1 in the hero next to the text, inside the gold frame, not lazy. "Photo d’illustration / Illustrative photo" under photos 6 and 7. Doctors: demo profile only, no diploma, licence or certification words (CLAUDE.md rule 11, tested). Photos in the media library with Polylang media translations (`media_support` on) |
| Decided (2026-12-05, Phase 3b-2) | English contact page at `/en/contact-us/` (owner's choice): free Polylang cannot give the fr and en pages the same slug; Polylang Pro (shared slugs, €99/year ex VAT for one site) declined. R46: in 3b-2 a short Contact page with the booking block (`#rendez-vous` / `#appointment`: heading, phone, email); 3b-3 adds the map, photo 9 and the rest. Every appointment button leads there; no link may be a bare `#` (tested). Services texts and FAQ: no medical advice, no promise of results; prices and durations only in general words ("à titre indicatif, discuté lors du rendez-vous"), tested by the price and duration checks. Fictional team: Élise Varenne, Mathieu Delorme, Inès Fontanel (names checked against Geneva dentists, no match), each "Profil de démonstration" / "Demo profile", initials instead of a portrait. Nested Elementor containers must have `isInner: true` (otherwise Elementor treats them as top-level and its lazy backgrounds blank the gold frames; tested) |
| Decided (2026-12-05, Phase 3b-3) | Cookies measured on the isolated copy first (headers and a real browser, all public pages): only Polylang's `pll_language` (365 days), no analytics, no third-party request, no storage. Decision: `PLL_COOKIE` false in `wp-config.php` through `install.sh` (not a mu-plugin: `wp-content` is shared with the working site, which must not change before 3b-4); no cookie banner; README "Cookies". French typography: U+00A0 before `:` `;` `?` `!` in all French texts (pages, theme strings, alt texts), ’ in French alt texts (tested). Map: own drawn SVG, palette colours only, no map service. Privacy policy: template marked for a lawyer; it does not claim access logs the server does not keep |
| Tests (2026-12-05, Phase 3b on the working site) | On `127.0.0.1:8090`: 10 pages 200 and no `Set-Cookie`; page checks 519/519; browser 990/990 (axe 0 violations and 0 other WCAG findings at 375 and 1440 px on all 10 pages, no cookie or storage also after the language switcher, photos, map); no external request on any page (10/10); the Elementor editor opens all 10 pages (21/21); no password in any output; `local-env` 47/47 |
| Tests (2026-12-05, R80–R86 fixes) | `content-isolated` 2025, `scaffold` 134 — all passed (red run before the fixes: 7 failed, all from the new checks) |
| Tests (2026-12-05, Phase 3b-3) | `content-isolated` 2020, `install-isolated` 179, `scaffold` 134 — all passed. `env`, `wp-cli`, `rebuild-isolated` not re-run (no change to what they test); `local-env` not run (working site unchanged) |
| Tests (2026-12-05, R75–R79 fixes) | `content-isolated` 1581, `scaffold` 131 — all passed (red run before the fixes: 27 failed, all from the new checks) |
| Tests (2026-12-05, Phase 3b-2) | `content-isolated` 1569, `install-isolated` 176, `scaffold` 131 — all passed. `env`, `wp-cli`, `rebuild-isolated` not re-run (no change to the scripts they test); `local-env` not run (working site unchanged) |
| Tests (2026-12-05, Phase 3b-1) | `content-isolated` 602, `install-isolated` 176, `scaffold` 131, `env` 545, `wp-cli` 138, `rebuild-isolated` 15 — all passed. `local-env` not run (it checks the working site, unchanged) |
| Decided (2026-12-05, home page move) | Moved with the owner's go-ahead after a verified dump (`~/Backups/maison-aurelia-before-home-20261205-115249/`). A working site installed before Phase 3a must run `scripts/wp/polylang-setup.php` once (`redirect_lang`: `/en/`, not `/en/home/`); done on 8090. `tests/local-env.test.sh` accepts for localhost only 200, or a 301 to exactly `http://127.0.0.1:8090/`. CSP and `Permissions-Policy` wait for Phase 7. Rollback only on a separate go-ahead. New CLAUDE.md rule 9a: test runs in temporary copies never call the working `start.sh` / `stop.sh` and never touch the working pid files or `run/`; no links from a copy to project folders; checked by `tests/scaffold.test.sh` (R60–R62 skipped by the owner) |
| Decided (2026-12-05, after the design commit) | Review findings D1, D2, D4, D5 fixed: CLAUDE.md says the gold colours are written only once in the theme's CSS; a forced-colors fallback (system-colour outline on the gold frames, system-colour fill on the masked icons); the README points to the list of the 10 gold elements; the Caddy template also sends `X-Frame-Options: SAMEORIGIN` (not DENY: the Elementor editor uses a same-origin frame) and `Referrer-Policy: strict-origin-when-cross-origin`, each once. Skipped by the owner: D3 (a test that the first divider is the page wrapper's first child) and D6 (validating `MAS_SHOTS_DIR`, create-only). The working Caddy gets the new headers at the one restart planned with the home page move |
| Tests (2026-12-05, home page move) | `local-env` 47, `scaffold` 110, `env` 545 — all passed. On the working site: pages 76/76, browser 282/282, editor 5/5, no external requests. The isolated suites were not re-run (no theme, content or script change) |
| Tests (2026-12-05, after the fixes) | `content-isolated` 460, `install-isolated` 176, `scaffold` 110 — all passed. With the design commit: `content-isolated` 450, `install-isolated` 176, `scaffold` 108, `env` 545, `wp-cli` 138, `rebuild-isolated` 15 — all passed; `local-env` not run (it checks the working site) |
| Decided (2026-12-04) | Booking form: Contact Form 7, two forms (fr, en). Header and footer: child-theme templates; trade-off in "Before Phase 2 — decision". WP-CLI passwords: standard input with `--prompt` (fallback: 600 temp file, owner told) |
| Not yet done | — (the private repository exists; see "Owner's decisions after Phase 7") |

Update this section at the end of every phase (see [CLAUDE.md](../CLAUDE.md)).

## Project

- **Name:** Maison Aurelia Smile (fictional).
- **Business:** dental clinic in Geneva, Switzerland (fictional).
- **Visitor goals:** book an appointment, send a request, or call the clinic.
- **Demo:** all data is fictional (address, phone `+41 22 ...`, doctors, prices in CHF, reviews). The site shows a
  visible "demo" notice; reviews are marked as demo.
- **Languages:** French (primary, at `/`) and English (at `/en/`).
- **Pages (5 per language):**
  1. Home
  2. Services: general treatment, hygiene, implants, aesthetic dentistry
  3. About the clinic and doctors
  4. Contact and booking
  5. Privacy policy
- **Features:** booking form, FAQ, demo reviews, static map (an image, no external scripts), "dental emergency" block.
  No blog and no price page.
- **Location:** any local folder whose path has no spaces (the project was moved once, on 2026-12-03, with `mv`; all
  tests passed afterwards). Local only, served on `127.0.0.1`.

## Decisions

### Stack

- WordPress, installed and configured by scripts with WP-CLI. One command to start, one to rebuild from scratch.
- **Theme:** Hello Elementor with a child theme. **Page builder:** Elementor (free).
  - Text is edited in the Elementor editor, not the block editor.
- **Free plugins by default.** Paid options are listed only for comparison.
- **Multilingual:** Polylang. **SEO:** Rank Math.
- **Booking form:** Contact Form 7, two separate forms (French and English). **Header and footer:** PHP templates in
  the child theme (decided before Phase 2, see there).
- **Local stack (Homebrew):** PHP 8.6 (PHP-FPM), MariaDB, Caddy, Mailpit, WP-CLI, Node.
- **Mail:** captured locally by Mailpit. Production will need SMTP (documented in Phase 7).

### Repository layout (confirmed in Phase 1)

| Path | In git | Contents |
|---|---|---|
| `public/` | no | WordPress core, installed by scripts; served by Caddy |
| `wp-config.php` | no | Generated from `.env.local` by scripts |
| `wp-content/` | partly | `WP_CONTENT_DIR` points here. Only `themes/maison-aurelia-child/` and `mu-plugins/` are tracked. Third-party themes and plugins, uploads and languages are installed or generated by scripts |
| `config/` | yes | Templates for Caddy and PHP-FPM (`*.tpl`), the Phase 1 placeholder page |
| `run/` | no | Generated configs, logs, pid files |
| `scripts/` | yes | `init-env.sh`, `start.sh`, `stop.sh`, `rebuild.sh`, shared helpers in `scripts/lib/` |
| `content/` | yes | Page content, Elementor templates, images to import |
| `tests/`, `docs/` | yes | Tests, plan, performance reports |

### Ports and network

| Service | Address | Notes |
|---|---|---|
| Caddy (site) | `127.0.0.1:8090` | Other local projects use 8088 |
| PHP-FPM | `127.0.0.1:9090` | Other local projects use 9086 |
| MariaDB | `127.0.0.1:3306` | Shared Homebrew service. Own database `maison_aurelia` (utf8mb4) and user `'maison_aurelia'@'127.0.0.1'` with rights on that database only |
| Mailpit SMTP / UI | `127.0.0.1:1025` / `127.0.0.1:8025` | Shared Homebrew service |

### Design

Approved by the owner on 2026-12-05 (white, lavender, violet, metallic gold). It replaces the first palette, light oak
and dark walnut: it is gone from the site, and the tests forbid it.

- **Style:** premium, calm, light. White page; lavender blocks and cards with soft shadows and 16–20 px corners;
  violet is the one accent; metallic gold is a thin decorative finish.
- **Palette:**

  | Role | Colour |
  |---|---|
  | Page background, text on buttons | white `#FFFFFF` |
  | Blocks, cards | lavender `#EDE7F6`, light lavender `#F5F1FA` |
  | Accent: pill buttons, links | violet `#6D4AA8` |
  | Headings | deep violet `#4A3277` |
  | Body text | `#2B2A33` |
  | Decoration only | metallic gold, `--gold-metal: linear-gradient(90deg, #A67C2E, #E6C972, #FFF1B8, #D4AF5A, #9A722A)` |

- **Contrast rule:** text contrast must be at least 4.5:1 (WCAG AA), checked with axe-core at 375 px and 1440 px, in
  French and English: 0 violations and 0 undecided elements. Measured pairs:

  | Text on background | White | Lavender `#EDE7F6` | Light lavender `#F5F1FA` |
  |---|---|---|---|
  | Body text `#2B2A33` | 14.17 | 11.72 | 12.72 |
  | Deep violet `#4A3277` (headings) | 10.43 | 8.62 | 9.36 |
  | Violet `#6D4AA8` (links) | 6.57 | 5.43 | 5.90 |
  | White on violet (buttons) | 6.57 | | |

  The gold colours are far below 4.5:1 (from 1.07:1 for `#FFF1B8` on lavender to 4.36:1 for `#9A722A` on white),
  so gold is never a text colour.
- **Metallic gold, the rules:**
  - Only through `--gold-metal`; the five gold colours appear nowhere else in the stylesheet. No animation.
  - Never a text colour, text fill, text background or underline. Never under or over text: axe-core must be able to
    decide the contrast of every text.
  - Every gold element is empty and decorative: an empty `aria-hidden` element, or a pseudo-element.
  - How it is built, so that axe-core stays decided:
    - A frame is a wrapper. The gold is the wrapper's background, it has 1–2 px padding, and its one child is opaque.
      This is used for the service cards, the hero passe-partout, the emergency block and the second hero button.
    - An absolutely positioned gold pseudo-element on an element that contains text stays under 400 px². Larger
      ones are static.
    - Icons, the monogram and the review quotation mark are empty spans painted through an SVG mask
      (`assets/icons/`, own drawings).
  - Violet stays the accent: buttons stay violet.
- **The gold finish of the home page (approved 2026-12-05):**
  1. A 1 px frame on the service cards.
  2. Own outline icons in a gold circle above each service name, through the shortcode `[mas_icon name=""]`.
  3. The hero passe-partout: 24 px from the band's edges (12 px on a phone, text 28 px from the edge), with four corner
     ornaments.
  4. Dividers between sections: two lines (2 px and 1 px) on each side of an 11 px diamond, about 320 px long.
  5. A 3 px × 80 px line with a diamond under the section headings.
  6. An "A" monogram next to the site name, in the header and the footer.
  7. A 2 px line under the current menu item.
  8. A 2 px gold rim on the second hero button. Its text stays violet; violet 3 px focus outline; lavender on hover.
  9. Reviews: no frame, a 3 px strip on top and a quotation mark in the corner. No star rating, because the reviews
     are demo reviews.
  10. A 2 px line with a diamond above the footer.
- **Rules for future edits (keep the gold in place):**
  - **Hero passe-partout:** the 24 px / 12 px inset is set twice, as the hero container's padding in Elementor and as
    `--mas-hero-inset` in `style.css` (it places the bottom corner ornaments). Change both together. The same holds
    for the 767 px phone breakpoint.
  - **Gold-rimmed button:** its size is set twice. Elementor's padding of the button is the 2 px rim; `style.css`
    sets the inner pill to 14 px / 29 px, which is the other buttons' 15 px / 30 px minus the rim. Change both
    together.
  - **New sections:** every top-level section needs the CSS classes `mas-section e-no-lazyload`. Elementor
    lazy-loads the background images of later sections until they scroll into view, and the gold is a background
    image: without `e-no-lazyload` it stays blank. The tests check this.
  - **Elementor editor preview:** the dividers between sections are printed by the theme
    (`elementor/frontend/container/before_render`), so they do not appear in the editor's preview, only on the site.
- **Fonts:** Cormorant Garamond (headings, weight 700; 500 and 600 also shipped) and Inter (body, 400 and 600), both
  under the SIL Open Font License.
  - Self-hosted; no requests to Google servers. Elementor's Google Fonts loading is disabled.
  - Check that the French characters (é è ê ë à â ç ù û ô î ï œ æ « ») are covered.
- **Photos:** Unsplash or AI-generated. No real patients. Every licence is recorded in `CREDITS.md`.
- **Mobile:** gallery and cards use 2 columns.

### Content rules

- No promises of treatment results. No "best", "No. 1" or similar claims without evidence.
- The form must not ask for a diagnosis or symptoms; the message hint says so.
- The privacy policy is a template: the README marks it as text to be checked by a lawyer.
- The repository contains fictional data only (see CLAUDE.md).

### Tooling

- **Secret scanning:** gitleaks 8.30.1 (Homebrew) runs from the `.githooks/pre-commit` hook. Each new clone must run
  `git config core.hooksPath .githooks`.
  - `.gitleaks.toml` adds a rule for plain passwords (`DB_PASSWORD=...`, `define( 'DB_PASSWORD', ... )`); the
    default rules miss them.
  - The hook also refuses any staged `.env*` file except `.env.local.example`, even one added with `git add -f`.
  - The hook is local only and can be skipped with `--no-verify` (forbidden by CLAUDE.md). Server-side protection
    is an open question for the first push.
- **Lighthouse:** uses Playwright's Chromium through `CHROME_PATH`, for example
  `~/Library/Caches/ms-playwright/chromium-1255/chrome-mac-arm64/...`. Google Chrome is not installed. Verify in
  Phase 6.
- **Git:** local noreply email, Conventional Commits, one phase = one commit. Nothing is pushed until the owner says so.

## Phases

Every phase follows these steps:

1. Explain the phase.
2. Get the owner's go-ahead.
3. Write the tests.
4. Write the code.
5. Run reviewer agents.
6. Report findings: important ones are fixed before the commit and shown to the owner; minor ones are listed.
7. Update **Status**.
8. Commit once. The commit includes the Status update.
9. Wait for the go-ahead for the next phase.

### Phase 0 — Repository scaffold ✅

- git with a local noreply identity.
- gitleaks pre-commit hook in `.githooks/`.
- `.gitignore` and `.env.local.example`.
- `CLAUDE.md`, this plan, and starter `README.md`, `CREDITS.md`, `LICENSE` (MIT for code).

### Phase 1 — Local environment ✅

- Scripts `start` and `rebuild` (from scratch).
- Caddy and PHP-FPM on `127.0.0.1` only, using the ports above, with all paths quoted.
- MariaDB and Mailpit restricted to localhost.
- Own database and user; the real `.env.local` is created here.
- The scripts refuse to run while any value in `.env.local` is still the `change-me` placeholder.
- Tests:
  - the site answers;
  - the ports are not reachable from outside localhost.

Result:

- `scripts/init-env.sh` creates `.env.local` (mode 600) with random passwords (DB 32, admin 24 letters and digits);
  it never overwrites and never prints them.
- `scripts/start.sh` / `stop.sh` / `rebuild.sh`. Services start with an empty environment (`env -i`, PHP-FPM
  `clear_env = yes`), so no secret reaches Caddy or PHP-FPM. `stop.sh` stops a process only if its command line is
  exactly this project's service.
- `rebuild.sh` names the database, asks to type `maison_aurelia`, and refuses any other database or user in `.env.local`.
- `public/index.php` is a placeholder page until WordPress is installed in Phase 2 (Phase 2 replaces it).
- Tests: `tests/env.test.sh` (fake DB client), `tests/rebuild-isolated.test.sh` (throwaway MariaDB on port 33307),
  `tests/local-env.test.sh` (running site, read-only DB checks).

Shared Homebrew services changed on 2026-12-03 (owner approved). Backups and rollback commands:
`~/Backups/homebrew-services-2026-12-03/` (`ROLLBACK.txt`).

- MariaDB: `/opt/homebrew/etc/my.cnf.d/bind-localhost.cnf` sets `bind-address = 127.0.0.1`.
- MariaDB: the anonymous users, the `test` database and the `PUBLIC` grants on `test` / `test\_%` were removed (same
  as `mariadb-secure-installation`).
- Mailpit: `--smtp 127.0.0.1:1025 --listen 127.0.0.1:8025` added to `~/Library/LaunchAgents/sh.brew.mailpit.plist`.
  `brew services restart mailpit` and upgrades rewrite this file; `start.sh` then refuses to run (see README).
- Mailpit (fix 8, 2026-12-03): `--allowed-hosts 127.0.0.1,localhost` added to the same plist; a foreign `Host` header
  now gets 403. Backup of the previous plist: `~/Backups/mailpit-allowed-hosts-2026-12-03/`. Restart it with
  `launchctl bootout` and, once the process is gone, `launchctl bootstrap` (an immediate bootstrap fails with error 5).
- After each change the other local project (port 8088) was checked: its pages load and its booking form delivers an
  email to Mailpit.

### Phase 1 review: minor findings

Fixed before the commit (important): `stop.sh` could stop another project's PHP-FPM through a stale PID file
(now an exact command-line match, also in `start.sh`); the live test passed real passwords to `grep` as arguments
(now `grep -F -f` with a 600 file); anonymous MariaDB users and `test` grants (removed, see above).

Owner's decision (2026-12-03): findings 2 and 8 matter for Phase 2 and are fixed before it, tests first. The other
eight are accepted risks of the local environment (below).

**Fixed before Phase 2:**

| # | File | Finding | Fix |
|---|---|---|---|
| 2 | `scripts/lib/common.sh` | The loader accepted any `WP_*` / `SMTP_*` key and did not pin local values (`WP_CLI_PHP` could choose the PHP binary WP-CLI runs; `SMTP_HOST` could send mail off the machine) | Exact list of 12 keys; a key given twice is refused; `SITE_URL`, `SMTP_HOST`, `SMTP_PORT` are pinned to `http://127.0.0.1:8090`, `127.0.0.1`, `1025` |
| 8 | shared Mailpit | The Mailpit UI did not check the Host header (DNS rebinding could read captured mail, such as password-reset mails) | Mailpit runs with `--allowed-hosts 127.0.0.1,localhost` (a foreign Host gets 403); `start.sh` refuses to run otherwise |

**Accepted risks of the local environment.** The site runs only on this Mac, on `127.0.0.1`, with fictional data,
for one macOS user. Re-check them before any deployment.

| # | File | Risk | Why it is accepted |
|---|---|---|---|
| 1 | `scripts/lib/common.sh` | `.env.local` values are exported, so short-lived helpers (`mariadb`, `curl`, …) carry the passwords in their environment, visible to the same macOS user with `ps eww` | Only the same macOS user can see it, and that user can read `.env.local` anyway. Long-running services start with an empty environment |
| 3 | `scripts/lib/common.sh` | SQL with the password goes through a heredoc; bash 3.2 writes it to a short-lived 600 temp file in `$TMPDIR` | The file is readable by the owner only and lives for milliseconds in the per-user `$TMPDIR`; the same user can read `.env.local` anyway |
| 4 | `scripts/lib/common.sh` | An exported `CDPATH` makes `MAS_ROOT` wrong | The scripts then fail safely (files not found); nothing is changed in the wrong place. `CDPATH` is not set on this machine |
| 5 | `scripts/start.sh` | Mailpit ports are fixed in the scripts, not read from `SMTP_PORT` | Since fix 2, `SMTP_PORT` is pinned to `1025`, so the values cannot disagree |
| 6 | `scripts/init-env.sh` | The leftover-`change-me` check also matches comment lines of the template | It can only refuse too much, never too little; the loader checks the values themselves |
| 7 | `config/php-fpm.conf.tpl` | PHP-FPM on TCP `127.0.0.1:9090` can be reached by any local process; a Unix socket with mode 600 is stricter | Only local processes of this Mac can reach it; the plan fixed port 9090, and the other project uses the same set-up. Revisit for any shared host |
| 9 | `.gitleaks.toml` | Not caught: `IDENTIFIED BY '…'`, `MYSQL_PWD=`, `DB_PW=`, `mariadb -p…`, `$pass = '…'` | Real values live only in git-ignored `.env.local`; the hook refuses staged `.env*` files; the repo stays private and unpushed. Server-side scanning is planned with the first push (open questions) |
| 10 | `scripts/lib/common.sh` | The loopback check uses `lsof` without root and sees only this user's listeners | The shared services run as this user, so their listeners are visible; `tests/local-env.test.sh` also probes the LAN addresses directly |

### Review of fixes 2 and 8: minor findings

Reviewed on 2026-12-03 by `code-reviewer` and `security-reviewer` (project agent instructions, run as general
agents): no critical, high or medium findings. Owner's decision (2026-12-03): R1 fixed before the commit; R3 and R7
are the first tasks of Phase 2; R2, R4, R5, R6 stay open (minor). Tests after the R1 fix: `env` 103, `local-env` 33,
`scaffold` 54, all passed.

**Fixed:** R1 — the Mailpit `curl` checks (`scripts/lib/common.sh`, `tests/local-env.test.sh`) honoured
`http_proxy` / `ALL_PROXY`, so with a proxy set they would test the proxy. Now `--noproxy '*'`; `tests/env.test.sh`
checks it with a fake proxy.

**Open (minor):**

| # | File | Finding |
|---|---|---|
| R2 | `tests/env.test.sh` | "start.sh calls the Host header guard" only greps for the function name; a comment would satisfy it |
| R4 | `tests/local-env.test.sh` | Mailpit ports `1025` / `8025` are hard-coded instead of `MAS_SMTP_PORT` / `MAS_MAILPIT_UI_PORT` |
| R5 | `scripts/lib/common.sh` | `$(echo $MAS_ENV_KEYS)` starts a subshell per line; `case " $MAS_ENV_KEYS "` would do (no security effect) |
| R6 | `README.md` | The Mailpit bullet line is longer than the others |

R3 and R7 moved to the start of Phase 2 (see there).

Notes for Phase 2 from the review: block `.php` under `wp-content/uploads/` in Caddy; never pass the admin password
as a WP-CLI argument.

### Before Phase 2 — decision (owner) ✅

Decided by the owner on 2026-12-04, from free options with pros and cons (Elementor Pro, from $60 a year in 2026
reviews, listed for comparison only).

- **Booking form: Contact Form 7**, two separate forms, one French and one English, each placed on its language's
  page. No glue plugin between CF7 and Polylang is needed.
  - Why: CF7 does not store submissions in the database by default (less personal data); its hooks
    (`wpcf7_validate`, `wpcf7_spam`) let the Phase 4 spam protection be written and tested as our own code; mail goes
    through `wp_mail`, so to Mailpit.
  - Rejected: Fluent Forms and Forminator (store submissions in the database, heavier, Polylang support unconfirmed);
    a hand-made form (more code to maintain).
- **Header and footer: PHP templates in the child theme**, no header/footer plugin.
  - Menus are assigned per language in Appearance → Menus (Polylang); the language switcher uses Polylang's
    function. Menu items and contact details can be changed without code.
  - Why: the only option known to work with free Polylang; no extra CSS or JS; easy to test and to check at 375 px.
  - Rejected: Ultimate Addons for Elementor (Polylang support unconfirmed, reports of a missing header with
    Polylang), Hello Plus (needs a Hello+ theme such as Hello Biz).
  - **Trade-off (accepted):** the client cannot rebuild the header and footer in Elementor; their layout changes only
    in code. If Elementor Pro is bought later, they can be moved to Pro's Theme Builder (with the free Connect
    Polylang for Elementor plugin for the two languages). The README says so.

### Phase 2 — WordPress and plugins

First tasks, tests first, then code (from the review of fixes 2 and 8):

1. ✅ **R3:** `tests/env.test.sh` also refuses `PATH`, `IFS`, `BASH_ENV` (and `ENV`, `CDPATH`) as `.env.local` keys,
   and the error does not show the value. The loader should already pass; the test documents why the allow-list exists.
2. ✅ **R7:** `SITE_TITLE`, `WP_ADMIN_USER`, `WP_ADMIN_EMAIL`, `BOOKING_TO_EMAIL` get a format check in `mas_load_env`
   (tests first: a valid value loads; quotes, `$`, backticks, newlines, `;` and a value starting with `-` are refused,
   without showing the value). Pass them to WP-CLI quoted, never through `eval`.

#### R3 and R7 result (2026-12-03)

- **R3:** the tests passed at once (the allow-list already refused the keys). Proof that they can fail: with `PATH`
  temporarily added to `MAS_ENV_KEYS`, the check "PATH is refused by the allow-list" failed; the line was then
  restored. `PATH` gets a working value in the test, so only the allow-list can make the load fail.
- **R7:** `mas_valid_format` in `scripts/lib/common.sh`. All four keys are required. Errors name the key and the
  allowed set, never the value. Checks run on bytes under `LC_ALL=C`; the tests run under `LC_ALL=C` and
  `fr_FR.UTF-8` (`en_US.UTF-8` if the French locale is missing) with the same results. Lengths count characters
  (each French letter is two bytes but counts as one).
- **Values are taken from `.env.local` only:** `mas_load_env` first unsets all 12 keys, so a value inherited from the
  caller's environment is never used. A value containing a line break is refused.
- **Fixed after the agent review (2026-12-04), tests first** (7 new tests failed, then passed):
  - `mas_valid_format` with an unknown kind (a typo such as `titel`) accepted every value: the empty pattern matched
    everything. It now fails closed (`*) return 1`).
  - BSD `/usr/bin/grep` reads options from `GREP_OPTIONS`: an inherited `GREP_OPTIONS=-v` turned every check upside
    down (bad values passed, good ones were refused). The library now runs `unset GREP_OPTIONS` when it is sourced.

Allowed formats (anything else is refused):

| Key | Length | Allowed characters | Other rules |
|---|---|---|---|
| `SITE_TITLE` | 1–100 characters | `A–Z a–z 0–9`, space, `.` `,` `-`, and the French letters `à â ä ç é è ê ë î ï ô ö ù û ü ÿ œ æ À Â Ä Ç É È Ê Ë Î Ï Ô Ö Ù Û Ü Ÿ Œ Æ` | Starts with a letter or digit; does not end with a space. Refused, for example: `'` `’` `"` `$` `` ` `` `;` `\` `\|` `&` `<` `>` `(` `)` tab, CR, line break, non-breaking space, other non-ASCII letters, emoji, invalid UTF-8 |
| `WP_ADMIN_USER` | 1–60 characters (WordPress `user_login` limit) | `A–Z a–z 0–9` `.` `_` `-` (ASCII only) | Starts with a letter or digit |
| `WP_ADMIN_EMAIL`, `BOOKING_TO_EMAIL` | 6–100 characters (WordPress `user_email` limit) | `A–Z a–z 0–9` `.` `_` `+` `-` and one `@` (ASCII only) | Form `local@domain.tld`: local part starts with a letter or digit; domain starts with a letter or digit and ends with `.` and at least 2 letters; no `..` |

The surrounding pair of quotes in `.env.local` (`SITE_TITLE="Maison Aurelia Smile"`) is removed before the check, as
before; quotes inside the value are refused.

**R3/R7 review — agents used (2026-12-04).** The real project agents from `.claude/agents/` were run, review only;
the earlier review of 2026-12-03 used general agents and is replaced by this one.

| Agent | What it found |
|---|---|
| `tdd-guide` | Every R3/R7 requirement has a test, and each code guard would be caught if removed. MEDIUM: unknown kind fails open (fixed). LOW: R14–R18 |
| `code-reviewer` | Nothing new; approve. Re-check of the two fixes: nothing new; approve |
| `security-reviewer` | No critical or high. LOW, treated as important because it bypasses the check: `GREP_OPTIONS` (fixed); unknown kind (same as above, fixed). LOW: R19, R20, and again R13. Re-check of the fixes: correct; LOW: R21 |

Review of the follow-ups R9, R12, R16, R21 (2026-12-04, same agents):

| Agent | What it found |
|---|---|
| `code-reviewer` | Approve; checked on `/bin/bash` 3.2 and with no UTF-8 locale. LOW: R22 |
| `security-reviewer` | No medium or higher; `${!required:-}` is safe (fixed key list). LOW: R22; the R20 task was incomplete (absolute paths, more variables, config files in `HOME` and the working directory, passwords in arguments) — completed above; the R19 note now also covers `Subject` |

**Fixed on 2026-12-04 (owner's decision), tests first:**

| # | Fix | Proof |
|---|---|---|
| R9 | The required-keys loop uses `${!required:-}`; `scripts/lib/common.sh` has no `eval` left | The test "no eval outside comments" failed, then passed. Checked under macOS `/bin/bash` 3.2 |
| R12 | Tests: a title of only `.` or `-`, and a user with a French letter, are refused (C and UTF-8) | They passed at once (the code already refused them). With the code broken on purpose (title may start with `.` `-`; French letters flattened for the user), all 12 failed; the file was then restored |
| R16 | `utf8_works` checks that bash really runs in the locale (`é` is one character). Tried in order: `fr_FR.UTF-8`, `en_US.UTF-8`, `C.UTF-8` (override: `MAS_TEST_UTF8_LOCALES`). Without one, the check **fails** and the suite prints `SKIP every UTF-8 run below`; the UTF-8 runs never run again under C | With `MAS_TEST_UTF8_LOCALES="xx_XX.UTF-8 C"`: one FAIL, the SKIP line, zero UTF-8 runs. With `C.UTF-8`: all pass |
| R21 | `mas_load_env` repeats `unset GREP_OPTIONS` | Two tests (library sourced, then `GREP_OPTIONS=-v`, then load) failed, then passed |

Moved into the plan: **R20** is a required Phase 2 task (below); **R19** is a Phase 4 note.

**R3/R7 review: minor findings (open, the owner decides):**

| # | Severity | File | Finding |
|---|---|---|---|
| R8 | low | `scripts/lib/common.sh` | The e-mail check is looser than the form says: `a.@b.cd`, `a@b-.cd`, `a@b.-x.com` pass. No injection risk (no spaces, quotes, commas or shell characters); WordPress's own `is_email` rejects them |
| R10 | low | `scripts/lib/common.sh` | `user` and `email` skip the French-letter flattening on purpose (non-ASCII must be refused); a one-line comment would make that clear |
| R11 | low | `tests/env.test.sh` | In the R3 loop, "the error names KEY" is redundant: the check before it already requires `unknown key KEY` |
| R13 | low | `scripts/lib/common.sh` | A title with a combining accent (`e` + U+0301 instead of `é`) is refused; usability only |
| R14 | low | `tests/env.test.sh` | `BAD_CHARS` misses characters the table refuses: `&` `(` `)` `!` `*` `#` `%` `{` `}` `:` `=`, a space in a user name, a non-breaking space in user or e-mail (all refused today) |
| R15 | low | `tests/env.test.sh` | Untested e-mail cases: a second `@`, a comma or space in the local part, `..` in the domain, a leading `.` or `_` (all refused today) |
| R17 | low | `tests/env.test.sh` | The "error does not show the value" check is weak for short values such as `admin@`; embed `$MARK` |
| R18 | low | `tests/env.test.sh` | For the user and e-mails, a valid value is only checked to load, not to arrive unchanged |
| R22 | low | `tests/env.test.sh` | The "no eval outside comments" test cuts each line at the first `#`, also a `#` in code (`'#'*)`, `${#v}`): an `eval` after it on the same line would be missed. It does not look for `bash -c`, `sh -c`, `source <(`. No `eval` today. Found by `code-reviewer` and `security-reviewer` |

Then:

- **Required — WP-CLI runs only with a clean environment (R20).** Every WP-CLI call goes through one wrapper:
  - It starts PHP and WP-CLI by **absolute path** (no `PATH` lookup) with `env -i` and an explicit allow-list
    (`PATH` fixed to system directories, `HOME`, `LC_ALL`, and only the values WP-CLI needs).
  - Inherited variables never reach WP-CLI, PHP or the MySQL client: `MYSQL_PWD`, `MYSQL_HOST`, `MYSQL_HOME`,
    `MYSQL_TCP_PORT`, `MYSQL_UNIX_PORT`, `MARIADB_*`, `WP_CLI_*` (incl. `WP_CLI_PHP`, `WP_CLI_REQUIRE`,
    `WP_CLI_PACKAGES_DIR`), `PHPRC`, `PHP_INI_SCAN_DIR`, `BASH_ENV`, `ENV`, `LD_*`, `DYLD_*`, `GREP_OPTIONS`.
  - **No config from files either:** `HOME` is a dedicated empty directory under `run/`, the working directory is
    fixed, `WP_CLI_CONFIG_PATH` points to a file in the repo, `--path` is always given, so `~/.my.cnf`,
    `~/.wp-cli/config.yml`, `~/.mariadb` and a stray `wp-cli.yml` are never read.
  - **No secrets in arguments** (they show in `ps`): the database and admin passwords are never WP-CLI arguments.
    Owner's decision (2026-12-04): they go through **standard input with WP-CLI's `--prompt`** (for example
    `--prompt=dbpass`, `--prompt=admin_password`). If `--prompt` does not work for a command, that one command uses a
    600 temp file read by a small `wp eval-file` script and removed at once (with guaranteed clean-up), and the
    owner is told.
  - Values are passed in the attached form `--opt="$VALUE"`, so a value starting with `-` cannot become an option.
  - Install-time calls use `--skip-plugins --skip-themes` where possible.
  - **Tests, written first with the wrapper** (fictional values with a marker, nothing printed):
    - a fake `wp` prints its environment: with all the names above exported (and a generic set of marker names),
      only the allow-listed names appear;
    - a planted `.my.cnf`, `.wp-cli/config.yml` in the caller's `HOME` and a `wp-cli.yml` in the caller's directory
      are not read;
    - the fake `wp` records its arguments: no password appears in them.
#### R20 result (2026-12-04)

- `mas_wp` in `scripts/lib/common.sh`, test suite `tests/wp-cli.test.sh` (134 checks), config `config/wp-cli.yml`.
- Red first: 46 of 134 checks failed (no wrapper yet); the 88 that passed are "is not run" / "is not shown" checks
  that pass trivially without a wrapper. Then green: 134 passed, 0 skipped (the real `wp cli info` ran).
- How it works:
  - PHP and WP-CLI by absolute path (`/opt/homebrew/bin/php`, `/opt/homebrew/bin/wp`), set in the library, never
    read from the environment.
  - `/usr/bin/env -i` with only `PATH` (fixed), `HOME` (`run/wp-cli-home`, mode 700), `LC_ALL=C.UTF-8`,
    `WP_CLI_CONFIG_PATH` (`config/wp-cli.yml`) and `WP_CLI_DISABLE_AUTO_CHECK_UPDATE=1` (no update check over the
    network).
  - Working directory `config/`: it holds `wp-cli.yml`, so WP-CLI's upward search for `wp-cli.yml` stops there and
    never reaches the caller's directory or its parents.
  - `--path=public` is always given; stdin is passed through; the exit status is returned.
  - Refused without showing the argument: the options `--dbpass`, `--admin_password`, `--user_pass`, `--password`
    (both forms) and any argument containing the value of `DB_PASSWORD` or `WP_ADMIN_PASSWORD` (compared inside
    bash, never passed to another command).
- Agents: `tdd-guide` wrote the tests first, then the code. `code-reviewer`: approve; it broke the wrapper on purpose
  in a copy (no `env -i`, no `cd`, no config path, no secret check) and each change was caught; LOW: R28, R29, and the
  missing README row (added). `security-reviewer`: no critical, high or medium; LOW: R23–R27, and `wp-config.php`
  permissions (added to the install task below).

**R20 review: minor findings (open, the owner decides):**

| # | File | Finding |
|---|---|---|
| R23 | `scripts/lib/common.sh` | The secret-by-value check does nothing if `mas_load_env` has not run (the option-name check still applies) |
| R24 | `scripts/lib/common.sh` | Literal match only; `config set DB_PASSWORD <value>` style is not blocked by name. Callers always use `--prompt=FIELD` with the field name, never a bare `--prompt` |
| R25 | `scripts/lib/common.sh` | `TMPDIR` is cleared, so PHP uses the shared `/tmp`; `TMPDIR="$home/tmp"` would be stricter. System `my.cnf` and PHP ini files are still read (admin-controlled, accepted) |
| R26 | `scripts/lib/common.sh` | File descriptors above 2 are inherited; `/opt/homebrew` paths mean Apple-silicon Macs only |
| R27 | `scripts/lib/common.sh` | `mkdir -p` / `chmod` of `run/wp-cli-home` follow a symlink (`run/` is 700, single user) |
| R28 | `tests/wp-cli.test.sh` | Exporting `IFS` and `SHELLOPTS` in the dirty environment tests nothing (bash ignores or refuses them) |
| R29 | `scripts/lib/common.sh` | `MAS_WP_BIN` must be executable though it is run through PHP; a missing `C.UTF-8` falls back to C silently; a caller's later `--path=` would win |
| R30 | `scripts/lib/common.sh` | `mas_die` inside a pipeline (`printf … \| mas_wp …`) exits only the subshell: callers use `\|\| exit` or `set -e`. A `wp-cli.local.yml` inside `config/` would take precedence |

#### Phase 2 install result (2026-12-04, tested in isolation only)

Built test first by `tdd-guide`: the new suite `tests/install-isolated.test.sh` failed first (106 of 145 checks: no
`install.sh` yet; plus 4 `wp-cli` and 10 `scaffold` checks), then passed. It runs the real `install.sh` in a
throwaway copy with its own MariaDB (33308), Caddy (8091) and PHP-FPM (9091); the working database and site were
not touched.

**Pinned versions** (`config/versions.sh`, chosen 2026-12-04, newest stable on wordpress.org). Update on purpose:
change the number, run the tests, record it here.

| Component | Version |
|---|---|
| WordPress (fr_FR) | 7.1.5 |
| Hello Elementor | 3.5.2 |
| Elementor | 4.4.2 |
| Contact Form 7 | 6.2.6 |
| Polylang | 3.9.2 |
| Rank Math SEO | 1.0.283 |
| Fonts: `@fontsource/inter`, `@fontsource/cormorant-garamond` | 5.3.0 (latin subset; woff2 committed) |

What `install.sh` does: refuses if anything is installed (wp-config, core files, tables, a non-placeholder
`public/`) or if Caddy still runs the old config (`/wp-content/` must answer 403); WordPress in French, English
(`en_GB`) via Polylang (`/en/`); child theme active; the four plugins only; default content removed; `wp-config.php`
at the repo root, born 600 (umask 077) and set to 600; passwords on stdin with `--prompt` (it worked for both
`config create` and `core install`; WP-CLI echoes the command with the password, so the stdout of those two calls is
discarded); downloads cached in `.cache/` (git-ignored).

**External requests.** Public pages `/` and `/en/` load nothing from other hosts (tested, including CSS files).
`WP_HTTP_BLOCK_EXTERNAL` is on everywhere; under WP-CLI only `api.wordpress.org`, `downloads.wordpress.org` and
`translate.wordpress.org` are reachable (install-time downloads). A mu-plugin drops external scripts, styles and
resource hints, the emoji script and avatars. Tracking off: Elementor usage tracking and Google Fonts, Rank Math
usage tracking; set-up wizards skipped, no account connected.

**What cannot be switched off** (all admin-side or install-time; public pages are clean):

| Plugin / part | What | Mitigation |
|---|---|---|
| Elementor App (`admin.php?page=elementor-app`, onboarding / kit library) | Its CSS `@import`s Google Fonts (Roboto, DM Sans, Source Serif Pro); the browser loads them only if that screen is opened | Do not open that screen |
| Elementor | Server-side calls (cloud template library, promo feeds, Connect, licence) have no off switch | Blocked by `WP_HTTP_BLOCK_EXTERNAL`; the cloud library stays empty |
| Rank Math | Tracking / Content AI code stays in the plugin; news feed and update calls | Tracking option off, no account; calls blocked |
| WordPress core | Update checks are not a setting | Blocked; `AUTOMATIC_UPDATER_DISABLED` |
| Admin pages | Documentation links and the text `s.w.org` in inline scripts | Text only, not requests |
| Install time | WP-CLI downloads from wordpress.org and translate.wordpress.org | On purpose; later runs use the cache |

**Agents.**

| Agent | What it found |
|---|---|
| `tdd-guide` | Wrote the tests first, then the code; mutation checks (password echo, Caddy 403 block) were caught |
| `code-reviewer` | No critical or high. MEDIUM: on a Caddy still running the old config, the install succeeded but every `/wp-content/` asset was 404 — **fixed test first** (`install.sh` refuses unless `/wp-content/` answers 403). LOW: R38–R41 |
| `security-reviewer` | No critical or high. MEDIUM: `WP_HTTP_BLOCK_EXTERNAL` was off under WP-CLI — **fixed test first** (on everywhere, three wordpress.org hosts under WP-CLI only). MEDIUM: R31 (PHP-FPM over TCP, already accepted risk 7). LOW: R32–R37 |

Fix run: 9 new checks failed first, then `install-isolated` 171 passed.

**Phase 2 review: minor findings (open, the owner decides):**

| # | File | Finding |
|---|---|---|
| R31 | `config/php-fpm.conf.tpl` | MEDIUM on a multi-user machine (LOW here): any local process can send FastCGI requests to 127.0.0.1:9090 and run a PHP file it chooses. Accepted risk 7; `open_basedir` or a 600 Unix socket in `run/` would close it |
| R32 | `wp-content/mu-plugins/mas-mail-smtp.php` | Fails open: without the `MAS_SMTP_*` constants WordPress falls back to `mail()`; the host is not re-checked as loopback; priority 99 would beat other plugins |
| R33 | `config/versions.sh`, `scripts/install.sh`, `scripts/fetch-fonts.sh` | Versions pinned but no checksums; language packs unpinned; the cache is reused without re-checking; `npm` uses `~/.npmrc` (registry). Owner's note: packages come only from the official wordpress.org, and their versions are pinned |
| R34 | `config/php-fpm.conf.tpl`, `mas_wp` | `zend.exception_ignore_args` is Off: an uncaught exception during a DB connect could write the credentials to `run/php-error.log` or WP-CLI's stderr |
| R35 | `scripts/start.sh` | `envsubst` puts `MAS_ROOT` into the Caddy and FPM configs; a path with `"` `{` `}` would break them |
| R36 | `scripts/install.sh` | The `.[!.]*` glob skips names starting with `..` |
| R37 | `tests/install-isolated.test.sh` | `.cache/wp-cli` and `run/wp-cli-home` are not scanned for secrets |
| R38 | `scripts/rebuild.sh` | Keeps the installed parts of `wp-content/` (plugins, uploads, languages): old uploads stay as orphans after a rebuild. Clean the git-ignored parts, or document it |
| R39 | `tests/install-isolated.test.sh` | `pip install fonttools brotli` is unpinned |
| R40 | `tests/install-isolated.test.sh` | Weak checks: "created under umask 077" greps the script text; "Rank Math tracking off" passes on a fresh install even without the setting |
| R41 | `config/Caddyfile.tpl` | `.phps`, `.pht`, `.inc` under `/wp-content/` are served as text (never executed) |

Other notes: only the latin font subset is shipped (covers French; latin-ext skipped); WordPress's default sender
`wordpress@127.0.0.1` is rejected by PHPMailer, so the mu-plugin uses `no-reply@example.com` until Phase 4 sets the
real sender (R19 applies); after updating, the working Caddy must be restarted once (`stop.sh`, `start.sh`).

#### Install on the working site (2026-12-04, owner's go-ahead)

- The working database was dumped first: `~/Backups/maison_aurelia-before-phase2-20261204-171633.sql` (mode 600,
  folder 700). The database was empty (0 tables), so the dump holds only its definition. Restore, if ever needed:
  `rebuild.sh`, then load the dump as the MariaDB administrator.
- `stop.sh`, `start.sh` (new Caddy config: `/wp-content/` answers 403), then `scripts/install.sh`: exit 0, no
  password in its output (checked against a 600 file). `wp-config.php` at the repo root, mode 600; none in `public/`.
- `tests/local-env.test.sh`: the Phase 1 check "the page reports the PHP version" only fits the placeholder. It now
  checks `<html lang="fr-FR">` once WordPress is installed, and the placeholder before that.
- Browser check (headless Chromium, 375 × 812 and 1440 × 900, `/` and `/en/`): the site is empty as expected (no
  content before Phase 3); the self-hosted fonts render (Cormorant Garamond headings, Inter text, French letters);
  the footer text follows the language. **At 375 px the site title in Hello Elementor's default header is cut off on
  the right, and its colour (`#CC3366`) is the theme default, not the palette.** The child-theme header of Phase 3
  replaces it; check it at 375 px there.

- WP-CLI install; admin credentials come from `.env.local`.
- `wp-config.php` gets mode 600 right after it is created (it holds the database password; PHP-FPM runs as the same
  user). A test checks the mode.
- Install:
  - Hello Elementor and the child theme;
  - Elementor;
  - Contact Form 7 (no header/footer plugin: the header and footer are child-theme templates);
  - Polylang (fr primary, en second);
  - Rank Math.
- Mail goes to Mailpit.
- Handle the automatic `/privacy-policy/` draft (remove or reuse it).
- Self-hosted fonts with the French character check. Disable Elementor's Google Fonts.
- Caddy refuses to run `.php` under `wp-content/uploads/`.
- **No external requests (test).** Every public page of the site loads fonts, scripts, styles and images only from
  `127.0.0.1:8090` (the test reads each page's HTML and the CSS it loads, and fails on any other host).
  Admin and plugins: usage tracking and statistics are switched off, no external account is connected (for example
  in the Rank Math set-up wizard). What cannot be switched off is listed here, with the plugin and the reason.
- Tests run against a separate test database (CLAUDE.md rule 9).

### Before Phase 3 — Elementor approach (owner) ✅

Decided by the owner on 2026-12-04:

- **The repository is the source of truth.** Pages are stored as JSON in Elementor's own export format in `content/`
  and imported by script. A manual edit in the editor is exported back with Elementor's export. No sync logic, no
  fingerprints: the import overwrites an existing page **only with an explicit flag** (`--force`), otherwise it
  refuses.
- **Repeating blocks** (demo notice, dental emergency, map, demo reviews) live in the child theme and are placed with
  Elementor's free Shortcode widget. The demo notice is on every page automatically.
- **Classic Elementor widgets**, not the version 4 atomic elements. Check on 2026-12-04 (read-only, Elementor 4.4.2):
  all classic widgets are registered (69, incl. heading, text, image, button, icon list, shortcode, accordion), but on
  sites installed with 4.x Elementor switches on `e_atomic_elements` (beta), `e_opt_in_v4` (alpha), `editor_events`
  (alpha, editor event collection) and `e_mcp_revision_snapshots` (beta). Phase 3a switches these four off (tested);
  the stable ones stay (containers, optimized markup, SVG icons).
- **Demo reviews:** a static grid, no carousel.
- **Phase 3 in two steps.** 3a: global colours and fonts, child-theme header and footer, the home page in French and
  English, the demo notice, tests; screenshots at 375 px and desktop width go to the owner, who judges the style
  before 3b. 3b: the other pages in the same style.
- **Photos:** before proposing photos, the sources and their licences are described, and the chosen photos are shown
  to the owner before import. All licences go into `CREDITS.md`.
- **French texts are written by AI;** the README says a native speaker must check them before publication.

Original task (kept for reference):

Describe the following and wait for the go-ahead:

- what is scripted (template JSON import from the repo, global colours and fonts);
- what is done by hand in the editor;
- the risks: Elementor versions, Polylang compatibility, extra CSS and JS.

### Phase 3 — Content

- Child-theme header and footer (decided before Phase 2); the site title must fit at 375 px (Hello's default header
  cuts it off) and use the palette.

#### Phase 3a result (2026-12-04, tested in isolation only; not yet on the working site)

- Built test first by `tdd-guide` in a throwaway copy (`tests/content-isolated.test.sh`): red 84 failed (nothing
  existed), then green. Review fixes (below): red 14 failed, then green — `content-isolated` 183 passed.
- Elementor kit: the six palette colours as global colours, Cormorant Garamond / Inter as global fonts, default
  schemes off; experiments `e_atomic_elements`, `e_opt_in_v4`, `editor_events`, `e_mcp_revision_snapshots` off.
  Every colour in the page JSON is a reference to a global colour (no raw hex); fonts come from the kit.
- Child-theme header (site name, menu per language, FR/EN switcher, skip link) and footer (fictional address,
  `+41 22 000 00 00`, `contact@example.com`); demo notice on every page; home page fr (`/`) and en (`/en/`) from
  `content/pages/home.*.json` (Elementor's export format), dental emergency and demo reviews as shortcodes.
- `scripts/content.sh`: import refuses existing pages without `--force`; with `--force` it imports the new pages
  first and switches over only when all succeeded (tested with an injected failure); export helper for editor changes.
- Checks: contrast with axe-core (0 violations, 375 and 1440 px, both languages), no horizontal overflow at 375 px,
  the Elementor editor opens both pages without console errors, no external requests, forbidden claims absent,
  reviews marked demo. Dev dependencies (tests only): `playwright` 1.65.2, `@axe-core/playwright` 4.14.1.
- Until 3b: the "Prendre rendez-vous / Book an appointment" button links to `#`; no privacy link in the footer yet.
- Style judged by the owner (2026-12-04). Fixed on the owner's request, test first (red 30 failed, then green
  `content-isolated` 221 passed): the demo notice, header, footer columns and footer copyright line now share the
  edges of the Elementor content (1140 px, side padding 20 px up to 767 px, 24 px above), checked in the browser at
  375 and 1440 px in both languages; the service cards grow to fill their row (Elementor "Size: Grow",
  `_flex_size`); the language links are read as "FR (Français)" / "EN (English)" (R47, label in name).
  `code-reviewer` on these fixes: no critical or high; two MEDIUM fixed test first (red 12 failed, then green
  `content-isolated` 273 passed): the alignment is now also checked at 768, 1024, 1180 and 1200 px, and the card row
  is found by its CSS class `mas-service-cards` instead of by page structure (cards in one row are grouped with a
  2 px tolerance). LOW: R58, R59; the `aria-current` part of R47 again.
- **Required in Phase 3b (R46):** the "Prendre rendez-vous / Book an appointment" button must link to the real
  appointment page in each language, not `#`, with a test that no internal link or button points to `#`.
- Also cannot be switched off (admin-side): the Elementor editor in the browser calls `https://assets.elementor.com`.

Agents: `tdd-guide` (tests, code, fixes); `code-reviewer`: two MEDIUM fixed test first (the test deleted a screenshot
folder given from outside and held a session path; `--force` deleted the old pages before importing); plus the raw
hex colours (against the agreed approach) fixed; LOW: R42–R48, R57. `security-reviewer`: no critical, high or medium;
LOW: R49–R56.

**Phase 3a review: minor findings (open, the owner decides):**

| # | File | Finding |
|---|---|---|
| R42 | `scripts/wp/content.php` | `setAccessible(true)` is deprecated in PHP 8.5+ (may print "Deprecated" on export); calling Elementor's protected export method by reflection is fragile across versions |
| R43 | `scripts/wp/content.php` | Loop variable `$args` shadows WP-CLI's `$args` (harmless) |
| R44 | `scripts/content.sh` | Menus are always rebuilt from scratch: menu items edited by hand are lost; not said in the script header |
| R45 | `tests/content-isolated.test.sh` | No direct check that menu items point to the new page IDs after `--force` |
| R46 | `content/pages/home.*.json` | **Required in Phase 3b** (owner): the appointment button links to `#`; it must link to the appointment page |
| R47 | `wp-content/themes/maison-aurelia-child/header.php` | Switcher: `aria-current="true"` (use `"page"`). The label-in-name part (WCAG 2.5.3) is **fixed** |
| R48 | `scripts/content.sh` export | Links edited in the editor may embed `http://127.0.0.1:8090/…` into the exported JSON |
| R49 | `scripts/wp/content.php` | `--force` permanently deletes any page with the same slug and language, also one made by hand |
| R50 | `scripts/wp/content.php` | A menu with the same name, made by hand, would be emptied |
| R51 | `scripts/wp/content.php` | A failure in the final switch step (after the old pages are deleted) has no rollback: the new pages stay as unkeyed drafts, `page_on_front` points to a deleted page, and a re-run without `--force` could duplicate them. Trashing the old pages until the end would allow a rollback |
| R56 | `scripts/wp/content.php` | If Elementor's import throws after it created the post, that draft is left behind (not public) |
| R57 | `scripts/wp/content.php` | The fallback to `mas_content_pages_by_key()` and the missing-page error in the menu loop are unreachable after the up-front validation (dead code) |
| R58 | `tests/helpers/browser-checks.mjs` | The content edges are taken from the h1 widget; a later layout with the h1 in a narrower column would make every alignment check fail (loudly; noted in a comment) |
| R59 | `tests/helpers/browser-checks.mjs` | The accessible name is read from `ariaSnapshot()` with a regex that would break on a name containing `"` (fails, never passes by mistake) |
| R52 | `tests/` | No test scans `content/*.json` for `<script`, `on*=`, `javascript:` (content is stored raw; admin has `unfiltered_html`) |
| R53 | `wp-content/mu-plugins/mas-no-external-requests.php` | The Gravatar strip only handles array-form `image`; string form or other keys would survive |
| R54 | `tests/helpers/browser-checks.mjs` | Request blocking does not cover WebSockets |
| R55 | `package.json`, README | Prefer `npm ci --ignore-scripts` and a committed `.npmrc` with `ignore-scripts=true`; the Chromium download is a separate, unpinned step |

#### Install on the working site (2026-12-05, owner's go-ahead)

The 3a home page with the new design, moved to the working site (`127.0.0.1:8090`).

- **Dump first:** `~/Backups/maison-aurelia-before-home-20261205-115249/` (folder 700, files 600): database dump
  (`mariadb-dump --single-transaction --routines --triggers`), `uploads.tar.gz`, the old `run/Caddyfile` and the row
  count of every table. Checked before anything changed: the dump ends with "Dump completed"; it loads into a
  throwaway MariaDB (`127.0.0.1:33309`, temporary data folder, removed afterwards); same 19 tables and the same row
  count in every table (261 rows); `tar -tzf` reads the archive (11 entries).
- **Rollback, if ever needed** (owner's separate go-ahead): `stop.sh`, load the dump as the MariaDB administrator,
  unpack `uploads.tar.gz` over `wp-content/uploads/`, `start.sh`. Not needed so far.
- **Move:** `stop.sh` and `start.sh` once (the new Caddy template: `X-Content-Type-Options`, `X-Frame-Options`,
  `Referrer-Policy`, each sent once; only `127.0.0.1` listens); `scripts/wp/elementor-kit.php`; `content.sh import`
  without `--force` (fr page 11 at `/`, en page 7 at `/en/`).
- **Counts** (read-only, numbers only):

  | | Before | After |
  |---|---|---|
  | Pages | 0 | 2 |
  | Menus / menu items | 0 / 0 | 2 / 2 |
  | Front page | latest posts | static page (fr page 11) |
  | Elementor kit colours | Elementor defaults | the six palette colours |
  | Active theme / users | child theme / 1 | child theme / 1 |

- **Finding: `redirect_lang`.** After the import two page checks failed: the language switcher and the English menu
  linked to `/en/home/`, and `/en/` answered 301. The Polylang option `redirect_lang` (a language's front page is
  the language home, `/en/`) was added to `scripts/wp/polylang-setup.php` in Phase 3a, after the working site was
  installed in Phase 2. Fixed by running `polylang-setup.php` again on the working site (it keeps the existing
  languages and only sets the options), then cleaning Polylang's language cache and flushing the rewrite rules:
  `/en/` answers 200, `/en/home/` redirects to `/en/`. **Rule: a working site installed before Phase 3a must run
  `scripts/wp/polylang-setup.php` once** (then clean the language cache and flush the rewrite rules).
- **Checks on the working site:** pages 76/76, browser (axe-core contrast at 375 and 1440 px, keyboard focus, gold)
  282/282, the Elementor editor opens both pages 5/5, no external requests on `/` and `/en/`, no password in any
  output (checked against a 600 file). Screenshots (fr and en, 375 and 1440 px) are kept outside the repository.
- **`tests/local-env.test.sh`:** "localhost answers" required 200, but WordPress sends every other host to its site
  address (301 to `http://127.0.0.1:8090/`). The check now accepts 200 with no `Location`, or a 301 whose single
  `Location` is exactly `http://127.0.0.1:8090/`; any other status, path, host, scheme or a second `Location` is
  refused (helper with self-tests). Red run first (helper missing, 3 failed), then green; a mutation (helper always
  "yes") makes all 12 refusal cases fail. The last recorded run of this test is from Phase 1 (placeholder, 33/33);
  no run after the WordPress install was recorded, so it most likely failed since Phase 2.

Agents: `code-reviewer` on the test change: approved, no important findings. Minor (open, the owner decides):

| # | File | Finding |
|---|---|---|
| R60 | `tests/local-env.test.sh` | The `Location` value is not trimmed on the right: a trailing space would be refused (the safe direction; WordPress does not send one) |
| R61 | `tests/local-env.test.sh` | The two-`Location` self-test is a multi-line literal inside single quotes; `$'…\n…'` would read better |
| R62 | `tests/local-env.test.sh` | The header comment says the test starts the site with `start.sh` (it does; the reviewer finds the wording unclear); the `localhost_answer_ok` comment is long. Wording only |

#### Phase 3b — plan (approved by the owner 2026-12-05)

Four steps, one commit each: **3b-1** photos; **3b-2** Services (`/soins/`, `/en/services/`) and About the clinic and
doctors (`/la-clinique/`, `/en/about/`), R46, `aria-current="page"` (R47); **3b-3** Contact and booking (`/contact/`,
`/en/contact-us/` since 3b-2, booking block `#rendez-vous` / `#appointment`, form in Phase 4) and Privacy policy
(`/confidentialite/`, `/en/privacy/`), own drawn static map, FAQ with `<details>`, cookie decision; **3b-4** install
on the working site (dump first, separate go-ahead). Each step: tests first, red run, code, browser check at 375 and
1440 px, `code-reviewer` (+ `security-reviewer` for 3b-1 and 3b-3), report, Status, commit, stop.

- Photos (owner's choice): 1 `clinic-treatment-room` (home, first block, text left and photo right inside the gold
  frame, photo under the text on phones, not lazy), 2 `clinic-reception`, 8 `clinic-violet-room` (About), 3–6
  `care-*` (Services), 7 `team-implant-demonstration` (About, team), 9 `geneva-lake-aerial` (Contact). Under photos 6
  and 7: "Photo d’illustration" / "Illustrative photo".
- Doctors: "demo profile" only; no diploma, licence, certification or accreditation words (CLAUDE.md rule 11, tested).
- Limits: a file in `content/media/` ≤ 250 KB; at 375 px each photo ≤ 800 px wide and ≤ 120 KB transferred, all photos
  of a page ≤ 500 KB; no photo box meets a text box at 375 and 1440 px.

#### Phase 3b-1 result (2026-12-05, isolated copy only; not yet on the working site)

- Photos: the 9 chosen Unsplash photos, downloaded by their "Download" link into a folder outside the repository,
  checked by eye (brand engraving on the mirror of photo 3 cropped out; on photo 9 only the road marking "LAUSANNE"
  is readable, no shop sign; no face on any photo), cropped to 3:2 (Geneva 16:9) and saved by `cwebp` as WebP,
  1440 px wide, no metadata (18–211 KB). Contact sheet shown to the owner before the commit. On the owner's request
  photo 8 was cropped tightly to the chair and the stool and its white balance corrected (background neutral to
  slightly cool; only low-saturation pixels changed, the violet pixels checked unchanged): 87 KB. Contact sheet v2.
- `content/media/media.json`: alt texts fr/en, author, source, licence, `illustrative` (photos 6 and 7).
  `CREDITS.md`: one row per photo with author, link and Unsplash License.
- `scripts/wp/content.php`: photos go into the media library once (French attachment + English Polylang media
  translation, alt per language) and are reused; page files name photos by key with an empty image (Elementor's
  importer never downloads); export maps them back. Checked before any change: `media.json`, Polylang
  `media_support`, the sha1 of existing photos (a changed file under a key stops the import), the photo keys of the
  pages. Photos created by a run whose page import then fails are deleted again (a file shared with a reused French
  photo stays: Polylang keeps files still in use).
- `scripts/wp/polylang-setup.php`: `media_support` on. **A working site installed before 3b-1 runs
  `polylang-setup.php` once** (done in 3b-4 together with the import).
- Home page: the hero box is a row (text 54 %, photo 40 %), a column on phones; the photo is a normal `<img>` with
  `srcset` (WordPress makes 300/768/1024 px WebP copies), width and height, not lazy.
- Tests written first by `tdd-guide`: red 101 failed (all photo checks), then green. One Phase 3a check ("no image
  widget") was removed: image widgets are allowed now and `check_media.py` checks each names a photo of
  `content/media/`. After review: rollback tests (a page import failing after the photo step) were green at once,
  so no bug; a mutation (no photo rollback) makes 3 of them fail.
- Minor findings fixed on the owner's request, tests first (`tdd-guide`; red 4 failed: R63, R66 ×2, R69; R67, R68
  and R72 passed at once, a mutation run made the R67 and R68 checks fail): R63 temp file removed when the copy
  fails; R66 a page whose content is not a list stops with "Nothing was changed"; R67 tests for a missing
  `media.json`, an unknown photo key and the alt refresh; R68 the credential-words check skips the privacy-policy
  pages (`credential_claims()`); R69 CREDITS.md says the "Photo d’illustration" captions come in 3b-2; R72 a photo
  entry that is not an object stops with a clear message. Deferred by the owner: R64, R65, R70, R73 (rare cases),
  R71 (in the Status), R74 (Phase 5).
- Note: the R63 test looks for leftover `unreadable-test*` files in WordPress's temp dir, which is the shared
  `/var/tmp` here; it removes only files with that name.
- Tests: `content-isolated` 602, `install-isolated` 176, `scaffold` 131, `env` 545, `wp-cli` 138, `rebuild-isolated` 15
  — all passed.

Agents: `tdd-guide` (tests, red run); `code-reviewer`: one important finding (photo rollback untested, possible loss of a
shared file) — answered with tests and a mutation, no code change needed; minor R63–R71. `security-reviewer`: no
critical, high or medium; low R72–R74.

**Phase 3b-1 review: minor findings** (fixed: R63, R66, R67, R68, R69, R72; deferred by the owner: R64, R65, R70, R71, R73, R74):

| # | File | Finding |
|---|---|---|
| R63 | `scripts/wp/content.php` | If `wp_tempnam` works but `copy` fails, the temp file is not removed before the abort |
| R64 | `scripts/wp/content.php` | A French photo deleted by hand while its English one stays: the import makes a new French and a second English attachment for the key (only French is sha1-checked) |
| R65 | `scripts/wp/content.php` | The alt texts of reused photos are rewritten on every import, also by a run that then fails (not rolled back); the header only says "reused" |
| R66 | `scripts/wp/content.php` | A page file whose `content` is not an array gives a PHP TypeError instead of a clean "Nothing was changed" message |
| R67 | `tests/` | No test for: `media.json` missing while a page names a photo; an unknown photo key; alt refresh on reuse |
| R68 | `tests/helpers/check_pages.py` | The credential words (`licen[cs]`, `certifi`) run on every public page: a future privacy or credits page mentioning "licence" would fail; scope it to the doctors and team content |
| R69 | `CREDITS.md` | "Pages that show people say 'Photo d’illustration'…" describes 3b-2, not yet built |
| R70 | `tests/content-isolated.test.sh` | The WebP sub-size check depends on the server's WebP support; its message should say so |
| R71 | `docs/PLAN.md` | Existing installs need `polylang-setup.php` again for `media_support` (recorded above and in the Status) |
| R72 | `scripts/wp/content.php` | `media.json` entries are not type-checked (a string or null entry gives a PHP warning or TypeError, still before any change) |
| R73 | `scripts/wp/content.php` | A crash (not `WP_CLI::error`) between the upload and the key meta would leave an attachment without its key; a rerun would upload it again |
| R74 | `scripts/wp/polylang-setup.php` | With `media_support`, attachment pages stay public and now exist in fr and en; redirect or noindex them later (Rank Math, Phase 5) |

#### Phase 3b-2 result (2026-12-05, isolated copy only; not yet on the working site)

- New page files `content/pages/{services,about,contact}.{fr,en}.json` (titles Soins / Services, La clinique / About,
  Contact / Contact us; the slug comes from the title): built with the same conventions as the home page (global
  colours only, `mas-section e-no-lazyload` on every top-level section, card frames for the gold).
  - Services: intro with the appointment button; four sections, photo beside the text on wide screens (sides
    alternate), stacked on phones; "Photo d’illustration" / "Illustrative photo" under photo 6; FAQ of six native
    `<details>` questions (prices, duration, booking, check-up, languages, insurance) with a demo note; closing
    appointment section.
  - About: intro with photo 2 (heading first on phones), premises with photo 8, team of three demo profiles (initials
    in a violet circle, `aria-hidden`; name, role, languages, "Profil de démonstration" / "Demo profile"; no
    portrait), photo 7 with its caption, appointment section.
  - Contact (short, R46): intro and the booking block with the id `rendez-vous` / `appointment`: heading, phone
    `tel:+41220000000`, `contact@example.com`, "fictional, for the demo", "online form will be added soon".
- `content/menus.json`: Accueil, Soins, La clinique, Contact / Home, Services, About, Contact. WordPress marks the
  current menu link with `aria-current="page"`; the language switcher now does too (R47) and leads to the translation
  of the current page (Polylang).
- Home: the hero appointment button leads to `/contact/#rendez-vous` / `/en/contact-us/#appointment` (R46).
- Child theme CSS: FAQ (`.mas-faq`), caption size, profile initials; `summary` gets the visible focus outline.
- Tests written first by `tdd-guide`: red 442 failed (the new pages, menus, the home button `#` link and the switcher
  `aria-current`), then green. The checks now run on all eight pages (rendered HTML, axe at 375 and 1440 px, photos,
  links and fragments, gold, editor, external requests); new: captions, FAQ, profiles, booking block, price and
  duration amounts, `isInner`. The first green run found a real bug: nested containers written with `isInner: false`
  had their gold frames blanked by Elementor's lazy backgrounds; fixed, and a static check added (shown red on the
  bad file). Two checks of the new tests were corrected after the red run: R67a now accepts any photo key in the
  "unknown photo" error (other pages now name photos before the home page), and the page-checker count minimum is
  370 (real count 379; 400 was an estimate).
- Screenshots: a local folder outside the repository (16 files: 4 pages × fr/en × 375/1440).

Agents: `tdd-guide` (tests, red run); `code-reviewer`: no critical, high or medium; minor R75–R79 (below). Its sixth
note (caption colour key `text_color` might be wrong) is not a defect: `text_color` is the caption colour control of
Elementor's image widget. No `security-reviewer`: no user input, database, mail, secrets or server configuration
change.

**Phase 3b-2 review: minor findings** (all fixed on the owner's decision, tests first, commit `chore: tests and content fixes (R75-R79)`):

| # | File | Finding |
|---|---|---|
| R75 | `tests/content-isolated.test.sh` | The R67a error check is looser than needed; match the real message `unknown photo KEY (not in media/media.json)` |
| R76 | `tests/content-isolated.test.sh` | The page-checker count minimum 370 lets up to 9 checks disappear unnoticed; use the exact count or compute it |
| R77 | `tests/helpers/browser-checks.mjs` | On the non-home pages some minimums are 0 or low (forced-colors frames, pill buttons, cards, headings) although the pages have them; require at least 1 |
| R78 | `tests/helpers/check_pages.py` | A leftover `if True:` block from the refactor (works, but noise) |
| R79 | `content/pages/*.json` | FAQ "languages" answer says French and English while the profiles also list German and Italian; `Photo d’illustration` uses a straight apostrophe (the rest of the French text uses ’); the contact note says "number and address" but the page shows no address (the footer does) |

Fixes R75–R79 (2026-12-05): R75 the R67a check matches the exact message, with a self-test of the pattern; R76 the
page checker must give exactly `PAGE_CHECKS` checks (380; update it with every new check); R77 per-page minimums in
`browser-checks.mjs` (table `MIN`, the real counts) and the gold card frames count as cards — this found that
`.mas-card-frame` had no soft shadow (design rule), now added; R78 the `if True:` block removed; R79 the contact
booking block shows the fictional address, the FAQ languages answer names the languages of the profiles (tested
against `about.*.json`), "Photo d’illustration" with ’ everywhere (tested). Red run 27 failed, then green.
Screenshots: a local folder outside the repository.

#### Phase 3b-3 result (2026-12-05, isolated copy only; not yet on the working site)

- Contact (`content/pages/contact.{fr,en}.json`): booking block (unchanged id), "Horaires" / "Opening hours"
  (08:00–18:00, fictional), "Accès" / "Getting here" in general words, the drawn map and photo 9 side by side
  (stacked on phones), the emergency block. Map: `wp-content/themes/maison-aurelia-child/assets/map-demo.svg`
  (a fictional lakeside neighbourhood, palette colours only, no text, no script, no external reference), shown by the
  new shortcode `[mas_map]` as a figure with alt text and the caption "Plan schématique (fictif)" / "Schematic map
  (fictional)".
- Privacy policy (`content/pages/privacy.{fr,en}.json`, `/confidentialite/`, `/en/privacy/`, not in the menu): the
  notice "template to be checked by a lawyer" at the top; controller (fictional), data collected, cookies, retention,
  rights (LPD / RGPD, FADP / GDPR), contact. After the reviews the "data collected" text no longer says "no personal
  data" next to the IP address, and no longer claims access logs (Caddy keeps none): "may record technical data, such
  as the IP address, in its error logs; to be confirmed with the hosting provider".
- Footer: link to the privacy page of the current language (`mas_privacy_url()` in `inc/i18n.php`).
- Cookies: see the Status and README "Cookies". `scripts/install.sh` sets `PLL_COOKIE` false. Tested: no `Set-Cookie`
  on any public page, no cookie and no storage in a real browser also after the language switcher, `/en/` in English
  without a cookie.
- French typography and apostrophes (owner's decision on the 3b-2 notes): non-breaking space before `:` `;` `?` `!`
  in the French pages, theme strings and alt texts; ’ in the five French alt texts of `media.json`.
- CSS: links in running text are underlined (axe `link-in-text-block` on the privacy page); map and footer link.
- Tests written first by `tdd-guide`: red content 275 failed, install 3 failed (all from the missing change), then
  green. Two test bugs found during the green run and fixed: the "menus stay at four items" check counted lines with
  `wc -l` on output without a final newline (7 for 8); `text_between()` joined the text across `<br>` ("18:00Samedi").
  The browser minimums for contact and privacy were set to the real counts. One full run broke while I edited page
  files during its install (563 failed in the Elementor kit step); the rerun on the finished files passed.
- Screenshots: a local folder outside the repository (20 files).

Agents: `tdd-guide` (tests, red run); `code-reviewer`: no critical or high; one medium (privacy text contradicts itself:
"no personal data" and IP logs) — fixed; low R80–R83. `security-reviewer`: no critical or high; medium: the privacy
text claims access logs that Caddy does not keep — fixed; the other medium (server-side blocking does not prove
browser-side behaviour) is answered by the browser measurement tests; low R84–R86.

Fixes R80–R86 (2026-12-05, owner's decision; tests first, red run 7 failed): R80 the stray `“?` removed; R82 photo 9 on
the contact page must be lazy-loaded — it was not (WordPress loads the first photo of a page at once), so image
widgets with the CSS class `mas-lazy` are now lazy (filter `mas_lazy_image_widget` in the child theme's
`functions.php`); R83 the privacy page says only people who log in to manage the site get WordPress login cookies;
R84 the README command has `--type=constant`; R86 the retention section says this demo keeps no data from a form and
real periods are for a lawyer. R81 skipped by the owner. **R85 deferred to Phase 7** (with the CSP).
Review of these fixes (`code-reviewer`): no critical, high or medium. Minor, open for the owner: **R87** the privacy
sentence "no active form, so no data kept" must be rewritten in Phase 4 when the booking form arrives (no Phase 4 item
says so yet); **R88** the edited README line in "Cookies" is longer than the surrounding lines (cosmetic).

**Phase 3b-3 review: minor findings** (fixed: R80, R82, R83, R84, R86; skipped: R81; deferred to Phase 7: R85):

| # | File | Finding |
|---|---|---|
| R80 | `tests/helpers/check_pages.py` | The hours regex has a stray optional `“?`; harmless, remove it |
| R81 | `tests/helpers/check_pages.py` | `text_between()` now adds a space at every element boundary, also inside inline elements (`<strong>`, `<a>`); fine for the hours and access checks it serves |
| R82 | `tests/helpers/check_pages.py` | The "first photo not lazy" check skips the contact page (photo 9 is below the fold); it could assert `loading="lazy"` there instead |
| R83 | `content/pages/privacy.*.json` | The privacy page says nothing about editors' login cookies (the README does); fine for a visitor-facing policy |
| R84 | `README.md` | The working-site command `wp config set PLL_COOKIE false --raw` should also say `--type=constant`, like `install.sh` |
| R85 | `config/Caddyfile.tpl` | Defence in depth: no `Content-Security-Policy: sandbox` for `.svg` under `/wp-content/` (only trusted theme files today; matters if SVG uploads are ever allowed; Phase 7 with the CSP) |
| R86 | `content/pages/privacy.*.json` | "Data is kept only as long as needed, then deleted" reads as a promise; the periods are left to a lawyer and the page is marked as a template; could add "demo" wording |

#### Install Phase 3b on the working site (2026-12-05, owner's go-ahead)

Phase 3b (photos, Services, About, Contact, Privacy, no cookie) moved to the working site (`127.0.0.1:8090`).

- **Dump first:** `~/Backups/maison-aurelia-before-3b-20261205-193320/` (folder 700, files 600): database dump,
  `uploads.tar.gz`, `run/Caddyfile` and a copy of `wp-config.php` taken before it was changed (identical to the
  original; its content was never printed). Checked before anything changed: "Dump completed" marker; loads into a
  throwaway MariaDB (`127.0.0.1:33309`, temporary data folder, removed afterwards); same 19 tables and the same row
  count in every table (411 rows); the uploads archive reads (13 entries).
- **Steps:** `scripts/wp/polylang-setup.php` again (Polylang `media_support` on); `wp config set PLL_COOKIE false --raw
  --type=constant` (`wp-config.php` stays 600); `content.sh import`.
- **Finding: `import` without `--force` refused** ("Already there: home.en, home.fr. Nothing was imported or
  changed"), as designed: the 3a home pages exist. The move stopped there and the owner was asked. Before `--force`
  a read-only preview listed what it would delete: only pages 7 (Home, en) and 11 (Accueil, fr) with their 8
  revisions, and the menu items 17 and 18 (the script empties the two menus and fills them again; the menus 10 and 11
  stay). Owner's go-ahead for exactly that; then `content.sh import --force`: 10 pages published (fr 58 front page,
  74, 42, 50, 66; en 54, 70, 38, 46, 62), 9 photos added with their English translations, 4 + 4 menu items.
- **Counts** (read-only, numbers only):

  | | Before | After |
  |---|---|---|
  | Pages | 2 | 10 |
  | Photo attachments | 0 | 18 |
  | Menus / menu items | 2 / 2 | 2 / 8 |
  | Front page | page 11 | page 58 |
  | Files in uploads | 5 | 46 |
  | Polylang `media_support` / `PLL_COOKIE` | off / `pll_language` | on / false |
  | Users / active plugins | 1 / 4 | 1 / 4 |

- **Objects that had to stay unchanged** (fingerprint before and after): the user, the active plugins, the Contact
  Form 7 form and the menus 10 and 11 are identical. **Elementor kit (Default Kit, ID 4): one meta field changed** —
  Elementor removed `_elementor_css` (the kit's generated-CSS cache metadata) during the import. Its settings
  (`_elementor_page_settings`: palette, fonts) are byte-identical with the dump; the cache entry came back when the
  pages were first shown. Reported to the owner. The one record of type `post` keeps its count (1 before and after;
  its status is outside the fingerprint's selection).
- **Checks on the working site:** all 10 pages answer 200 without `Set-Cookie`; page checks 519/519 (language
  switcher to the translation, photo alt texts, booking block, privacy page, French typography); browser 990/990
  (axe-core: 0 contrast violations and 0 other WCAG findings at 375 and 1440 px on all 10 pages; no cookie and no
  storage, also after the switcher; photos, map, gold, focus); no external request on any page; the Elementor editor
  opens all 10 pages without console errors; no password in any output (checked against a 600 file);
  `tests/local-env.test.sh` 47/47. Screenshots (20) kept outside the repository.
- **Rollback, if ever needed** (owner's separate go-ahead): `stop.sh`, load the dump as the MariaDB administrator,
  unpack `uploads.tar.gz` over `wp-content/uploads/`, put back `wp-config.php.before` (mode 600), `start.sh`. Not
  needed.

#### Phase 3b — remaining plan (done in 3b-1 … 3b-4; kept for the record)

- 5 pages × 2 languages, menus and footer.
- FAQ, demo reviews, "dental emergency" block, static map image, site-wide demo notice.
- **Cookie notice decision:** check for analytics, third-party scripts and non-essential cookies. Record the decision
  and the reason in the README. Re-check in Phase 7.
- Tests:
  - all pages return 200 and internal links work;
  - the language switcher leads to the translation of the current page;
  - Elementor opens every page without errors.

### Phase 4 — Booking form and spam protection (tests first)

- **Fields:**
  - name, email, phone;
  - preferred language of communication;
  - service (select);
  - message (the hint asks not to describe symptoms);
  - required consent checkbox with a link to the privacy policy.
- **Spam protection without CAPTCHA:** honeypot, minimum fill time, rate limit, field validation.
- Tests:
  - an email with all fields reaches Mailpit, in both languages;
  - every spam case is rejected and sends no email.
- Security review is required.
- **Note (R19):** `SITE_TITLE` may contain `,` and `.`. Where it is used as a mail display name (`From`, `Reply-To`),
  it is always quoted (RFC 5322 quoted-string) and encoded (RFC 2047 for French letters), never placed raw. The
  same applies if it goes into `Subject` or any other header.

#### Phase 4a result (2026-12-05)

Done on the isolated copy only; the working site and its database were not touched.

- **Forms:** `content/forms/booking.fr.json` and `booking.en.json` (title, form template, mail, messages,
  `acceptance_as_validation: on`). `scripts/content.sh import` checks every form file before anything changes (a
  broken file stops the import with "Nothing was changed."), creates each form once with the meta `_mas_form_key`
  (`booking.fr`, `booking.en`) and the locale of its language, and updates it in place on `--force` (same ID). The
  Contact Form 7 default form is never touched. `export` does not write the forms back (the files are the source).
- **Fields:** name (2–80), email, phone (optional, 6–15 digits), contact language (Français / English, values `fr` /
  `en`), service (the four services, an empty first choice), message (optional, at most 1000, hint not to write health
  information), consent with a link to the privacy page. Labels for every field, a fieldset with a legend for the
  language.
- **Server-side checks** (`inc/booking-form.php` in the child theme, only for the two forms): no control character in
  name, email or phone; phone characters and digit count; service and language only from the list; the language
  radio buttons send `fr` / `en` (the pipe's second part) and get `aria-invalid`; Contact Form 7's message for an
  unknown value is replaced by one in the form's language; an empty optional field is an em dash in the mail.
- **Mail:** plain text to `rendez-vous@example.com`, `From: [_site_title] <no-reply@example.com>` (quoted or RFC 2047
  encoded by PHPMailer, R19 tested with a comma, a dot and an accent), one `Reply-To: [your-email]` header, no Cc or
  Bcc; header injection attempts in every field refused (tested).
- **Nothing stored:** posts, post meta and options keep their row counts across 60+ submissions; a full dump of the test
  database afterwards holds none of the submitted data (marker, names, messages). **The one new row is the option
  `secret_key`**: WordPress core's `wp_salt()` (`wp-includes/pluggable.php`, branch for a scheme without its own key
  constant) creates it once, with `wp_generate_password( 64 )`, the first time anything calls `wp_hash()` with such a
  scheme. Contact Form 7 does so on the first submission (`create_posted_data_hash()`, scheme `wpcf7_submission`,
  hashed in memory and only sent back in the answer). Its value is random, 64 characters, and unrelated to the
  request (tested: one row, length 64, no marker; never printed). Named in the privacy policy and the README.
- **Tests changed after the red run** (each checked by `code-reviewer`: none weakens a check):
  1. `check_forms.py`: language tag `radio*` → `radio` (CF7 has no `radio*`); new check: no `default:` option.
  2. `check_booking.py`: accepted phone 20 → 15 digits, refused 21 → 16 digits (owner accepted 6–15).
  3. `check_booking.py`: new refused cases: empty language, the label "Français" instead of `fr`; counts 21 → 23
     answers, 40 → 44 texts.
  4. `browser-checks.mjs`: the Tab order of the seven fields and the button ignores the privacy link inside the
     consent label.
  5. `browser-checks.mjs`: an error message counts as linked when `aria-describedby` points to an element with the
     same text (CF7 links the field to its screen-reader list, the visible tip is `aria-hidden`).
  6. `content-isolated.test.sh`: `secret_key` left out of the options count; three new checks (only `secret_key` added,
     its facts, no submitted data anywhere in a dump).
- **Found in the screenshots after the reviews:** the consent checkbox stood after the text (CF7 gives the field
  wrapper `position: relative`); fixed in `style.css`, suites re-run (2411 passed). No test caught it (R95).
- Agents: `tdd-guide` (tests, red run); `code-reviewer`: no critical, high or medium, low R89–R92, all seven test
  changes judged not weakening; `security-reviewer`: no critical, high or medium, low R93; notes for 4b recorded below.
- **Notes for 4b (security review):** use the `wpcf7_spam` filter (status `spam`, the existing message); store only an
  HMAC of the IP and a counter, never the email or message (transients live in `wp_options`); no cookie for the fill
  time (a signed hidden field instead); the test client must not hit the rate limit (the suite sends 60+ requests);
  the honeypot name must not clash with the field names.

**Phase 4a review: minor findings** (open for the owner):

| # | File | Finding |
|---|---|---|
| R89 | `inc/i18n.php` | The two new keys are not aligned with the other `=>` arrows (coding-standard nit) |
| R90 | `tests/helpers/browser-checks.mjs` | The privacy link inside the consent label is no longer in the Tab-order check, and its focus outline is not checked |
| R91 | `scripts/wp/content.php` | Form message keys are only checked to be texts, not against Contact Form 7's key list (a typo would be saved silently; `check_forms.py` covers the shipped files) |
| R92 | `inc/booking-form.php` | The `aria-invalid` on the radio buttons is added with a regex that relies on CF7 6.2.6's attribute order (tested today; could break with a CF7 update) |
| R93 | `inc/booking-form.php` | The control-character check does not cover Unicode line separators (U+2028, U+2029, U+0085) or format characters in name and phone; no header injection path (CF7 and PHPMailer cut headers at CR/LF), only cosmetic in the mail |
| R94 | `scripts/content.sh` | `export` does not write the forms back: a change made in the Contact Form 7 screen is overwritten by the next `import --force` (README could say so) |
| R95 | `tests/helpers/browser-checks.mjs` | No check that the consent checkbox stands before its text (the layout bug found in the screenshots) |

#### Fixes R88–R95 (2026-12-05, owner's decision)

Tests first (`tdd-guide`), red run, then the fix:

- **R88:** README prose lines at most 120 characters (scaffold check with a fixture self-test); two lines wrapped.
- **R89:** the `=>` arrows of each language array of `mas_t()` in one column (static check).
- **R90:** Tab reaches the privacy link in the consent text, after the message field and before the button, with a
  visible focus outline of at least 2 px.
- **R91:** the import refuses a form message key that is not a Contact Form 7 key (`wpcf7_messages()`), before any
  change.
- **R93:** name, email and phone refuse control characters (C0, C1), invisible format characters (`\p{Cf}`: zero
  width, bidi overrides, soft hyphen) and U+2028 / U+2029; text that is not valid UTF-8 too. Names with accents and ’
  stay accepted (tested).
- **R95:** the consent checkbox stands before its text (browser check at 375 and 1440 px, self-test on the old layout).
- **R92, R94:** rules written down (Status, README, `config/versions.sh`, Phase 7 client guide).
- Agents: `tdd-guide` (tests); `code-reviewer`: no critical or high; one medium — the re-alignment had also padded two
  keys of an unrelated array in `mas_language_links()` — fixed (back to the committed lines); low R96–R97.
  `security-reviewer`: no critical, high or medium; low R98.

**Review of R88–R95: minor findings** (open for the owner):

| # | File | Finding |
|---|---|---|
| R96 | `tests/helpers/check_booking.py` | The phone case with U+2028 is probably already refused by CF7's own phone rule, so it does not prove the theme's new check (the name cases do) |
| R97 | `inc/booking-form.php` | `\p{Cf}` also refuses ZWJ / ZWNJ (U+200D, U+200C), used in some Persian and Indic names; fine for a French / English demo, could be noted in the README |
| R98 | `inc/booking-form.php` | Some invisible or blank-looking characters are not `Cf` and still pass in the name (U+034F, Hangul fillers U+115F / U+1160 / U+3164 / U+FFA0, variation selectors, U+2800, wide spaces); no header path, only a blank-looking name in the mail |
| R99 | `content/forms/*.json` | In the consent line the text comes before the checkbox in the HTML (so an error message follows the text), while the checkbox is shown first: Tab reaches the privacy link before the checkbox, against the visual order (WCAG 2.4.3, minor) |

#### Phase 4b result (2026-12-06, isolated copy only)

- **Code:** `inc/booking-form.php` (token, honeypot, rate limit, cleanup, link check, fail closed), `inc/i18n.php`
  (texts), `style.css` (honeypot off-screen); forms `content/forms/*.json` (spam message fr, en); privacy page (fr, en).
- **Key plumbing:** `FORM_HMAC_KEY` in `.env.local` (format checked by `mas_load_env`, refused as a WP-CLI argument by
  `mas_wp`); `scripts/init-env.sh --add-missing` adds it to an existing `.env.local` without printing it;
  `scripts/install.sh` and the new `scripts/set-form-key.sh` write `MAS_FORM_HMAC_KEY` into `wp-config.php` through
  `scripts/wp/set-form-key.php`, which reads the key from standard input (WP-CLI's `--prompt` does not work for the
  positional arguments of `wp config set`).
- **Test changes after the red run** (`code-reviewer` checked each one: none weakens a check):
  1. `env.test.sh`: the "all placeholders filled" case also fills `FORM_HMAC_KEY` (the format check now runs first;
     `change-me` stays refused in its own case); the umask leftover check leaves out `.env.local.example`.
  2. `install-isolated.test.sh`: the static checks expect the standard-input helper instead of `--prompt`.
  3. `content-isolated.test.sh`: `restore_key` uses the same helper.
  4. `content-isolated.test.sh`: the setup check of `MAS_FORM_RATE_LIMIT` had quoting that could never pass; fixed.
  5. `content-isolated.test.sh`: the token-format check ended in `\\` instead of `\`, so its condition never ran (it
     passed for nothing); fixed, the check is real now.
  6. `content-isolated.test.sh`: `fpm_settle` (3 s) after every change to the copy's `wp-config.php`: PHP-FPM's
     opcache looks at a changed file again only after 2 s, so the next request could still see the old key.
- Screenshots: a local folder outside the repository (20 files, 375 and 1440 px); the honeypot is not visible.
- Agents: `tdd-guide` (tests, red run); `code-reviewer`: no critical, high or medium, low R106, R107 (and R100, R103
  also found by the security review); `security-reviewer`: no critical or high, medium R100, low R101–R105.

**Phase 4b review: minor findings** (open for the owner):

| # | File | Finding |
|---|---|---|
| R100 | `inc/booking-form.php` | Medium. The time token can be used again and again for 2 hours and from any address (bound to the form, not single-use): the 3-second check only stops naive bots; the per-address limit is the real control. Fix: single-use token (a 2-hour transient of the token's HMAC, no personal data) |
| R101 | `inc/booking-form.php` | The rate counter is read, then written, without a lock: parallel requests can pass the limit by a few |
| R102 | `inc/booking-form.php` | An IPv6 client can change its address inside its /64 and get a new counter each time (fix: hash the /64 prefix) |
| R103 | `inc/booking-form.php`, privacy page | An expired fingerprint is unused at once, but its row stays in `wp_options` until the next valid booking request or WP-cron run (which needs a visit); the policy says "deleted automatically" (true, but not at the hour) |
| R104 | `inc/booking-form.php` | The link check is a heuristic: bare domains (`example.com/x`) and disguised links (`hxxp`, `example[.]com`) pass |
| R105 | `scripts/wp/set-form-key.php` | `wp-config.php` is rewritten in place, not atomically: a crash or a full disk could leave it cut (fix: backup copy with mode 600, or temp file and `mv`) |
| R106 | `inc/booking-form.php`, README | The cleanup runs on every *valid* booking request (inside `wpcf7_spam`), while the comment and README say "every booking request" |
| R107 | `tests/install-isolated.test.sh` | The static check `no_key_on_cmdline` looks only at lines with `config set`, so it passes trivially for the helper call (the `ps` sampler is the real proof) |

Notes from the reviews, not findings: the honeypot is read through `get_posted_data()` (fails closed if a CF7 update
changes that; the tests would show it); a page cache would serve old tokens (keep the form pages out of any cache);
behind a reverse proxy all visitors would share one limit (`REMOTE_ADDR`); `mas_load_env` exports the key to child
processes of the scripts (`mas_wp` runs WP-CLI with an empty environment).

#### Fixes R100–R107 (2026-12-06, owner's decision; isolated copies only)

- **Fixed, tests first:** R100 (single-use token, marked only after the mail is sent), R104 (bare domains, `hxxp://`,
  `[.]`), R105 (atomic write of `wp-config.php` with a backup in `backups/`). **Wording:** R106 (the cleanup runs on a
  request that passes the field checks; theme comment and README).
- **Documented, not fixed (owner):** R101, R102, R103 in the README, "Known limitations of the spam protection".
- **Test fix found on the way:** `tests/helpers/check_forms.py` stripped `//` comments with `.*` under `re.S`, so a
  line comment swallowed the rest of `booking-form.php` and its static checks saw too little; now `[^\n]*`.
- Agents: `tdd-guide` (review of the red tests: weak checks tightened — temp files found by a full folder listing,
  README checks per sentence, more malformed tokens, 1 s margin on the expiry); `code-reviewer`: no critical or high,
  medium: email `anna.li@…` refused as a link and a failed mail used up the token — both fixed (tests first);
  `security-reviewer`: no critical or high, medium: files born with the caller's umask before `chmod 600` and a
  backup folder that could be a link or another user's — fixed (`umask 077`, folder checks), and the token marked
  even when the mail fails — fixed as above. Low findings below.

**Review of the fixes: minor findings** (open for the owner):

| # | File | Finding |
|---|---|---|
| R108 | `inc/booking-form.php` | `mas_rl_cleanup()` fetches every expired row with no `LIMIT`; a flood of rows (only possible by rotating IPv6 addresses, see R102) could make one cleanup run long (fix: `LIMIT 500`) |
| R109 | `inc/booking-form.php` | If a link regex fails (`preg_match` returns `false`, for example on invalid UTF-8), `mas_message_has_link()` answers "no link" (fails open; Contact Form 7 normally cleans the text first) |
| R110 | `scripts/wp/set-form-key.php` | After a hard kill or power cut a temporary file `.wp-config.php.*.tmp` (mode 600, holds the database password) can stay in the project root; no sweep of stale ones |
| R111 | `scripts/set-form-key.sh` | `BACKUP=$(…)` takes all of WP-CLI's standard output: a PHP warning printed there would be shown as the backup path (cosmetic; fix: accept only a line under `backups/`) |
| R112 | `scripts/wp/set-form-key.php` | `fsync()` needs PHP 8.1 or newer (local PHP is 8.6; no guard); the folder entry is not flushed after the rename; a failed rename leaves an extra backup |
| R113 | `inc/booking-form.php` | A missing space after a full stop before a word that is also a TLD ("D’accord.Ca", "Merci.No") is refused as a link |
| R114 | `inc/booking-form.php` | Other disguises still pass (full-width dot `。`, unusual TLDs); the README calls the check a heuristic |

#### Install Phase 4 on the working site (4c) (2026-12-06, owner's go-ahead)

- **Dump first:** `~/Backups/maison-aurelia-before-4c-20261206-101740/` (folder 700, files 600): database dump
  (1.6 MB, single transaction), `uploads.tar.gz` (66 entries), `wp-config.php.before` (identical to the original; never
  printed), row counts. Checked before anything changed: "Dump completed" marker, no dump error, 19 tables; loads into a
  throwaway MariaDB (`127.0.0.1:33309`, temporary data folder, removed afterwards) with the same row count in every
  table (996 rows).
- **Steps:** `init-env.sh --add-missing` (FORM_HMAC_KEY added, 64 hex, `.env.local` stays 600, no other line changed);
  `set-form-key.sh` (new inode, one define, mode 600; backup `backups/wp-config.php.20261206-081809.bak` identical to
  the dumped copy; the constant equals the key of `.env.local`, checked in PHP, yes/no only); `content.sh import
  --force` (pages not edited on the site since the 3b import, checked by their dates first; photos reused).
- **Counts** (read-only, numbers only):

  | | Before | After |
  |---|---|---|
  | Pages / revisions | 10 / 41 | 10 / 41 (new IDs 96–132) |
  | Photo attachments | 18 | 18 |
  | Menu items | 8 | 8 |
  | Contact Form 7 forms | 1 (default, unused) | 3 (+ booking.en 154, booking.fr 155) |
  | Front page | 58 | 116 |
  | Users / active plugins | 1 / 4 | 1 / 4 |

- **Checks on 8090:** see the Status row "Tests (2026-12-06, Phase 4c, working site)". Five test mails (marker
  `mas-4c-…`) were deleted from Mailpit afterwards. The check's rate-limit counter (5 of 5) and used-token rows stay
  until they expire (at most 1 h and 2 h); a booking from 127.0.0.1 is refused until the window ends.
- **Rollback, if ever needed** (owner's separate go-ahead): `stop.sh`, load the dump as the MariaDB administrator, put
  back `wp-config.php.before` (mode 600), remove the `FORM_HMAC_KEY` line from `.env.local`, `start.sh`. Not needed.

| # | File | Finding (Phase 4c) |
|---|---|---|
| R115 | `scripts/wp/set-form-key.php` | The backup file name uses UTC time (`gmdate`): `wp-config.php.20261206-081809.bak` was made at 10:18 local time; the README does not say so |

#### Fixes R99 and R109 (2026-12-06, owner's go-ahead)

- Tests first (red: 7 failed), then the code (green: `content-isolated` 2723/2723). Files: `content/forms/booking.*.json`,
  `style.css`, `inc/booking-form.php`; tests in `browser-checks.mjs`, `check_forms.py` (117 checks), `content-isolated`.
- Agents: `code-reviewer`: no critical, high or medium; low R116, R117. `security-reviewer`: no critical, high or
  medium; no bypass of R109 (on invalid UTF-8 the `/u` pattern always fails first); low: same as R116, and optional
  `/u` on the two other patterns (part of R116).

| # | File | Finding |
|---|---|---|
| R116 | `inc/booking-form.php` | A message refused because a pattern could not run (invalid UTF-8, or a PCRE limit on a long text) gets the generic "no links" message; a distinct "invalid characters" message, an early `mb_check_encoding`, or `/u` on the two other patterns would make it explicit |
| R117 | `style.css` | The consent label's `position: relative` and the wrapper's `position: static` must stay together (otherwise the checkbox anchors to the wrapper); a one-line comment would say so |

### Phase 5 — SEO

- Rank Math: title and description on every page.
- `hreflang` fr / en / x-default.
- Sitemap with both languages.
- `Dentist` structured data with fictional address, phone, opening hours and price range in CHF.
- Tests check the tags on every page.

#### Phase 5 result (2026-12-06, owner's go-ahead for Phases 5–7 in a row)

- **Before:** `content.sh import --force` on 8090 for the R99 form markup, after a verified dump
  (`~/Backups/maison-aurelia-before-r99-import-20261206-104238/`); page checks 579/579.
- **Titles and descriptions:** each `content/pages/*.json` has a last key `seo` (`title` 15–60 characters,
  `description` 70–160, all marked as demo, French spacing). `content.sh import` checks them (plain text only, otherwise
  nothing changes) and writes Rank Math's `rank_math_title` / `rank_math_description`; `export` writes them back.
- **Theme (`inc/seo.php`):** `hreflang="x-default"` added to Polylang's fr / en, pointing to the French version.
  Rank Math's knowledge-graph node (`#person` / `#organization`) becomes a `Dentist` with the fictional data the site
  shows (Rue de l’Exemple 1, 1200 Genève, CH; `+41 22 000 00 00`; `contact@example.com`; Monday–Friday 08:00–18:00;
  `priceRange` "CHF 80–400 (fictional prices)"). Pages are not articles: the `Article` node and its author `Person` are
  removed. The administrator's user name is not published: author archives and `/?author=N` redirect home (301), the
  REST user routes exist only for users who may list users, oEmbed has no author, no "Written by" sharing tag.
- **Sitemap:** Rank Math's `sitemap_index.xml` lists only `page-sitemap.xml`, which lists the ten pages (fr and en);
  `robots.txt` names it.
- **Working site:** verified dump `~/Backups/maison-aurelia-before-phase5-20261206-105016/` (19 tables, 1038 rows,
  identical after a load into the throwaway MariaDB on 33309), then `content.sh import --force` (new page IDs, front page
  234; forms 154 and 155 updated in place). On 8090: SEO checks 203/203, page checks 579/579.
- **Tests:** `tests/helpers/check_seo.py` (203 checks: static JSON checks, per-page title / description / Open Graph /
  canonical / hreflang / Dentist / no author, sitemap, robots, author archive, REST users, oEmbed), run by
  `content-isolated`, which also checks that `export` keeps `seo`. Red evidence before the code: the checks against
  8090 (166 of 180 failed before the code; after the review, 10 failed for the Article node and 13 for the admin-name
  checks). No full-suite red run of `content-isolated` for this phase.
- **Agents:** `code-reviewer`: one high (the author `Person` became a second `Dentist` and showed the administrator's
  name) — fixed, tested; medium: `priceRange` is invented (no prices on the pages) — kept because the owner asked for
  prices in CHF, the owner decides (R118). `security-reviewer`: the administrator's user name was exposed through
  `twitter:data1`, `/?author=1`, the REST users route and oEmbed — fixed, tested (red first: 13 failed).

| # | File | Finding (Phase 5) |
|---|---|---|
| R118 | `inc/seo.php` | `priceRange` "CHF 80–400" is not shown anywhere on the pages (they speak of prices only in general words); owner: keep, change, or remove — **removed** (see "Owner's decisions after Phase 7") |
| R119 | `inc/seo.php` | The `Dentist` node has no `image`, `logo` or `geo` (optional for Google's local-business results) |
| R120 | `inc/seo.php`, `check_seo.py` | Postcode, town and opening hours are written in PHP and in the test, not taken from the theme strings |
| R121 | `check_seo.py` | The sitemap check expects exactly one sitemap (`page-sitemap.xml`); enabling posts or media sitemaps breaks it on purpose |
| R122 | `inc/seo.php` | Every other `Person` node is removed from the graph (broad; fine while the site has no real authors) |
| R123 | `scripts/wp/content.php` | The plain-text check (`wp_strip_all_tags` unchanged) lets a bare `<` or `&` through; Rank Math escapes them on output |

### Phase 6 — Responsive layout and speed

- Tests:
  - no horizontal scroll at 375 px;
  - contrast check;
  - 2 columns on mobile.
- First Lighthouse mobile run with Playwright's Chromium. **Propose the speed target after this first run** and agree
  it with the owner.
- Then optimise: WebP, lazy loading, unused Elementor scripts disabled. Run Lighthouse again.
- Record before and after in `docs/perf/`.

#### Phase 6 result (2026-12-06)

- **First Lighthouse run** (mobile, Lighthouse 13.7.0 in Playwright's Chromium, all ten pages on 8090): performance
  98–99, accessibility 100, best practices 100, SEO 100; 32–39 requests and 235–329 KiB per page, 126 KiB of scripts.
- **Target (set from that run):** performance ≥ 95 on every page, LCP ≤ 2.5 s, CLS ≤ 0.1 (tightened to 0.05 by R130), accessibility 100, SEO 100,
  best practices ≥ 90. Checked by `tests/helpers/lighthouse.mjs` (60 checks) in `content-isolated`.
- **Changes (`inc/performance.php`, theme only, no database change):** no Elementor frontend scripts, jQuery UI,
  Hello's frontend script, and so no jQuery / jQuery Migrate on the public pages (the editor and its preview keep
  them); Contact Form 7's script and style only on the two contact pages; only the first image loads early, every
  other image is lazy (Elementor's image loading, which loaded three images early and wrote `loading="lazy"` twice, is
  switched off through a `pre_option_` filter; WordPress's threshold set to 1). The photos were already WebP.
- **After:** performance 98–100, 17–26 requests, 106–216 KiB, 0 KiB of scripts (15 KiB on the contact pages). Table:
  `docs/perf/README.md`, raw data `docs/perf/before.json` / `after.json`.
- **Tests:** `tests/helpers/check_perf.py` (120 markup checks) — red on 8090 before the code (64 of 120 failed: CF7 on
  every page, eager images, duplicated `loading`, the Elementor / jQuery scripts), then 120/120 on 8090; page checks
  579/579 on 8090; `content-isolated` 3121/3121. The responsive checks of the plan (no horizontal scroll at 375 px,
  contrast with axe at 375 and 1440 px, the service cards in 2 columns at 375 px) already existed and stay green.
- **Agents:** `code-reviewer`: no critical or high; minor R124–R129; R130 (CLS 0.093 on one page) noted from the Lighthouse runs.

| # | File | Finding (Phase 6) |
|---|---|---|
| R124 | `inc/performance.php` | The form is found only in the page's content or its own Elementor data: a form placed in an Elementor template or the footer would lose Contact Form 7's script and style (CF7's documented alternative: `wpcf7_load_js` off and enqueue when the form is printed) |
| R125 | `check_perf.py` | Nothing checks the assumption "no widget needs Elementor's scripts" (no `elementor-invisible`, no animation settings, widget types on an allow-list, no background image on a container) |
| R126 | `inc/performance.php` | A comment about jQuery is attached to nothing (cosmetic) |
| R127 | `inc/performance.php` | Elementor's setting "Optimized Image Loading" shows as off and cannot be turned on (the filter wins); the README / client guide could say so |
| R128 | `content-isolated`, `lighthouse.mjs` | The target 95 is below the current 98–100, so a small slowdown passes; stable limits (requests ≤ 30, script KiB) would catch more |
| R129 | `lighthouse.mjs` | Fixed DevTools port 9339 (127.0.0.1 only) could collide with a parallel run |
| R130 | `/confidentialite/` | CLS 0.093 on the French privacy page (limit 0.1), the same in both runs; preloading the heading font would likely lower it |

### Phase 7 — Documentation and final check

- **README:**
  - how to run;
  - demo notice;
  - privacy policy as a template for a lawyer;
  - SMTP for production;
  - cookie notice decision.
- **CREDITS** (fonts, photos, licences) and **LICENSE**.
- **Deferred to this phase (R85):** a `Content-Security-Policy: sandbox` header for `.svg` files under `/wp-content/`
  in the Caddy template (defence in depth; together with the CSP and `Permissions-Policy` decision).
- **Client guide:** how to edit text, photos, menu and footer in Elementor. The booking form is edited in the
  repository (`content/forms/*.json`, then `scripts/content.sh import --force`), not in the Contact Form 7 screen:
  `import --force` overwrites a change made there (R94).
- **Backup:** how to make a backup of the site (database and uploads) and how to restore it.
- Run all acceptance criteria.

#### Phase 7 result (2026-12-06)

- **README:** status, client-guide link, new sections SEO, Speed, Backup and restore, Security headers, Known
  limitations (R96–R98, R101–R103, R107, R108, R110–R117 as the owner asked, plus R118–R120), Moving to a real site
  (SMTP, HTTPS and HSTS, page cache, scheduler, lawyer and French check); the cookie decision re-checked (no cookie).
  The booking section now says that the content of a request is not stored (the spam rows are short-lived).
- **CREDITS** (adds Contact Form 7 and the test tools: Playwright, axe-core, Lighthouse); **LICENSE** MIT (unchanged).
- **Client guide** `docs/CLIENT-GUIDE.md`: texts, photos, menu, header and footer, SEO fields, the booking form (edited
  in the repository, R94), backups; what not to change in Elementor.
- **Backup and restore:** `scripts/backup.sh` (database dump over the administrator's socket, uploads archive,
  `wp-config.php`, row counts, SHA256SUMS; `backups/site-STAMP/`, 700 / 600; refuses links in uploads) and
  `scripts/restore.sh` (checks private copies first: pinned checksum list, complete dump with only the site's tables,
  archive with only folders and files under `uploads/`, `php -l` for `--with-config`; typed confirmation; a safety
  backup whose path every later error names; the database emptied by the administrator and loaded by the site's user
  with `--sandbox`, `--local-infile=0` and its own defaults file; uploads swapped by rename and put back on failure;
  row-count differences only a warning). Tested only on throwaway servers: `tests/backup-isolated.test.sh` (88 checks;
  red first: 24 failed before the scripts existed). A real backup of the working site
  (`backups/site-20261206-114334/`, 19 tables, 1066 rows, 60 files, read-only) was restored into a throwaway MariaDB
  (port 33309): row counts identical. No restore was run on the working site.
- **Security headers** (`config/Caddyfile.tpl`): `Permissions-Policy` on every response; `Content-Security-Policy`
  once per response: public pages self-only (inline allowed), SVG under `/wp-content/` sandboxed (R85), admin, login
  and Elementor preview `frame-ancestors 'self'; object-src 'none'; base-uri 'self'` (replaces the login policy
  WordPress sends). Red first on 8090 (no CSP or Permissions-Policy). The working Caddy was restarted
  (`stop.sh` / `start.sh`, no database change).
- **Agents:** `security-reviewer` (first pass on the backup scripts): 1 high (a crafted dump could run statements and
  client commands as the MariaDB administrator) and 4 medium (archive checks, checking then using the files later,
  partial restore, `--with-config`) — all fixed with tests (the new tests were written before the fix but first run
  after it). Second pass: no critical or high; medium: `DELIMITER` in the denylist and the `DEFINER` check would
  refuse a dump with triggers (`DELIMITER` fixed and tested; DEFINER: R131), the denylist is only defence in depth
  (hardened: own defaults file, `--local-infile=0`; documented), `--with-config` trusts the backup (documented); low
  fixed: row counts on a running site (warning, tested), `find | head` under pipefail. `code-reviewer`: no critical or
  high; medium fixed: the client guide said nothing from a request is stored, false row-count failure on a running
  site; low fixed: demo label names, French non-breaking spaces advice, which file holds the password, a check's
  message; the rest below.

| # | File | Finding (Phase 7) |
|---|---|---|
| R131 | `scripts/restore.sh` | A dump with a trigger, view or routine whose DEFINER is the administrator (as `backup.sh` would write it if a plugin ever added one) is refused; none exists today |
| R132 | `config/Caddyfile.tpl` | Optional extra headers: `Cross-Origin-Opener-Policy` (public pages only), `Cross-Origin-Resource-Policy`, `X-Permitted-Cross-Domain-Policies`, removing `Server` |
| R133 | `config/Caddyfile.tpl` | The Customizer's preview frame gets the public CSP (allowed by its rules, not tested); a bare `?elementor-preview` without a value is not tested |
| R134 | Caddy / WordPress | The site answers on `127.0.0.1` and `localhost`; WordPress's address is `127.0.0.1`, so on `localhost` the form's request goes to another origin and the CSP (`connect-src 'self'`) blocks it; use `127.0.0.1` (a redirect would fix it) |
| R135 | `README.md` | The booking section keeps its own short list of spam-protection limitations next to the new "Known limitations" section (two lists to keep in step; the content suite checks the first) |
| R136 | `tests/backup-isolated.test.sh` | Some single refusal checks accept any non-zero exit; the shared "nothing changed" check and the message checks back most of them |
| R137 | `scripts/restore.sh` | `mktemp -d -t` is macOS syntax; after a SIGKILL the 600 defaults file with the site password can stay in the private temp folder |
| R138 | `scripts/restore.sh` | `SHA256SUMS` detects damage, not tampering; `--with-config` restores PHP code checked only by `php -l` (documented: only your own backups) |

#### Owner's decisions after Phase 7 (2026-12-06)

- **R118 fixed:** no `priceRange` in the structured data (the pages show no prices). Test first: `check_seo.py` now
  checks its absence (red on 8090: 10 failed), then removed from `inc/seo.php`.
- **R134 fixed:** the site works at `localhost:8090` as well as `127.0.0.1:8090`. Both addresses are listed as the
  site in every CSP directive, and fonts and SVG icons under `/wp-content/` (fetched with CORS, the icons as CSS
  masks) send `Access-Control-Allow-Origin: http://localhost:PORT`. Test first: browser checks open both contact pages
  at localhost (no CSP violation, every request succeeds, fonts and images load) and send a real request each (mail in
  Mailpit); header checks for the new CSP and CORS. Red evidence: on 8090 at localhost every stylesheet, script and
  photo was blocked by the CSP (20 violations), then the monogram mask by CORS.
- **R130 fixed:** the three first-screen fonts (Inter 400 and 600, Cormorant Garamond 700) are preloaded
  (`inc/performance.php`); test first (`check_perf.py` 130 checks, red: 10 failed). CLS 0 on every page (was 0.093 on
  `/confidentialite/`); the Lighthouse check now requires CLS ≤ 0.05. `docs/perf/` updated.
- **All other open findings** (R96–R98, R101–R103, R107, R108, R110–R117, R119–R129, R131–R133, R135–R138) are
  listed in the README's "Known limitations"; `scaffold` checks the list and that R118, R130, R134 are not in it.
- **Backups out of the project:** `backups/site-20261206-114334/` and `backups/wp-config.php.20261206-081809.bak`
  moved to `~/Backups/maison-aurelia-project-backups-20261206/` (700, checksums still OK). Only `.env.local` and
  `wp-config.php` (both git-ignored, needed to run the site) hold a password in the project.
- **Secret check before the first push:** gitleaks over the full history (34 commits): no leak; none of the real
  secret values (database and admin passwords, form key) in any commit, blob or unreachable object; no `.env*` (other
  than the example), dump, archive, `wp-config.php` or backup ever committed; no 64-hex literal. gitleaks on the
  working folder flags only git-ignored files (`.env.local`, `wp-config.php`, third-party code in `public/` and
  plugins).
- **Reviews:** `code-reviewer` and `security-reviewer`: no critical or high. Fixed: stale counts and CLS target in this
  plan, the README's security section (both addresses, CORS). Minor, listed in the README:

| # | File | Finding (after Phase 7) |
|---|---|---|
| R139 | `.github/workflows/gitleaks.yml` | `actions/checkout@v4` by tag, not by commit hash; `persist-credentials` not off; no `timeout-minutes` |
| R140 | `.github/workflows/gitleaks.yml` | The tarball is checked against the checksums file of the same release (corruption, not a compromised release) |
| R141 | `.github/workflows/gitleaks.yml` | A pull request runs with its own `.gitleaks.toml` and could weaken the rules; branch protection or CODEOWNERS would prevent it |
| R142 | `config/Caddyfile.tpl` | The CORS header also covers SVG files in uploads; no `Vary: Origin` (harmless with a fixed value) |

- **Server-side scan:** `.github/workflows/gitleaks.yml` runs gitleaks 8.30.1 (checked against the release
  checksums) over the full history on every push and pull request. GitHub push protection for a private repository
  needs GitHub Advanced Security (paid); not enabled.

#### Before going public (2026-12-06)

The owner asked to close R139–R142 before the repository is made public (no push, no change to the working database
or `wp-config.php` without a separate go-ahead).

- **R139 fixed:** `actions/checkout` pinned to `11d5960a326750d5838078e36cf38b85af677262` (v4.4.0, checked as a commit
  through the GitHub API), `persist-credentials: false`, `timeout-minutes: 10`.
- **R140 fixed:** the gitleaks 8.30.1 archive is checked against a SHA-256 written in the workflow. Its value came
  from GitHub's own digest of the release asset (API) and matched a separate download and the release's checksums
  file. The checksums file is no longer used.
- **R141 fixed:** the workflow runs `.github/gitleaks-scan.sh` as it is on the default branch (`git show`); the script
  takes `.gitleaks.toml` and `.gitleaksignore` from the default branch, ignores `gitleaks:allow`, runs `git log` with
  `--text` (a `.gitattributes` with `-diff` or `binary` hid every secret: found by the security review, red first),
  replaces the checkout's `.gitleaksignore` (gitleaks 8.30.1 always reads it from the scanned folder, found by the
  test) and fails a pull request that changes any of these files or the workflow. It refuses to run outside GitHub
  Actions. Tested offline in throwaway repositories (`tests/ci.test.sh`). Not covered, in the README: a pull request
  that edits the workflow itself, a direct push to `main`; branch protection closes both.
- **R142 fixed:** CORS only on fonts and SVG under `/wp-content/themes|plugins|mu-plugins/` (an allow-list); nothing
  under uploads, in any case. `Vary: Origin` is not needed (fixed value). Applied on 8090 by `stop.sh` / `start.sh`
  (no database change).
- **Agents:** `security-reviewer`: 1 high (the `.gitattributes` bypass, fixed with tests), 1 medium (direct push to
  `main`, documented), 2 low (fixed: allow-list instead of a deny-list for CORS, though Caddy already cleans `//`,
  `/./` and `..` before matching, shown on a throwaway Caddy; `rm` before copying the ignore file). `code-reviewer`: no
  critical or high; medium: the `/themes/../uploads/` probe depends on Caddy cleaning the path (shown, and checked in
  `content-isolated`); low fixed: CI-only guard in the script, the `${{` check requires a `run:` block, setup helpers
  stop the test on error; low kept: the fingerprint check comes after its use (cosmetic).

- **Screenshots** (`docs/screenshots/`): home, services, contact with the form (not filled, not sent) and the English
  home, at 1440 px and 390 px (2×), full page, 256-colour PNG (2.3 MB in all, no metadata); Lighthouse mobile table
  of the ten pages on 8090 (performance 99–100, accessibility, best practices and SEO 100, LCP ≤ 2.0 s, CLS 0) with
  its JSON. No console error, no failed request, every image loaded. `scaffold` checks format, width, size and names.
- **README showcase:** title, "Demo project, fictional clinic", screenshots, features, stack, quick start, licence,
  "Built with an AI-assisted workflow (Claude Code)"; the earlier introduction under "About this project", Known
  limitations below. `code-reviewer`: no critical or high, no false claim; medium fixed (Quick start lacked
  `npx playwright install chromium`); low fixed: the CSP allows inline code (said), exact section names, the French
  and privacy caveat in the first lines; low kept: long table rows of the screenshot table (tables are exempt), the
  "About this project" text keeps the phase history.
- **Pre-publication check:** gitleaks over the full history (37 commits) and over every tracked or new file: no leak.
  No default password (only `change-me` placeholders, which the scripts refuse). Emails only `@example.com` and
  synthetic test patterns; phones only `+41 22 000 00 00`. Authors and committers of every commit: the GitHub
  noreply address. Fixed in the files: the project path and screenshot folders under the home Desktop folder in this
  plan, and a test value equal to the local user name in `tests/env.test.sh`; `scaffold` now refuses local home or
  Desktop paths in tracked files (red on the previous plan: 5 lines). Still in the history (left as is until the
  owner decides): those paths in older versions of this plan and in one commit message, the user name in the old
  test line. The GitHub user name in `LICENSE` is public anyway (the repository address).

## Acceptance criteria (tests are built from these)

1. Every page returns 200; internal links work.
2. The form sends a request; the email reaches Mailpit with all fields, in both languages.
3. Every kind of spam is rejected and sends no email.
4. The language switcher leads to the translation of the current page.
5. Elementor opens every page without errors; texts, menu and footer can be edited without code.
6. SEO tags on every page; a sitemap exists.
7. No horizontal scroll at 375 px; text contrast ≥ 4.5:1; Lighthouse mobile meets the target agreed after the first
   run.

### Final acceptance run (2026-12-06, Phase 7)

All suites, one after another (no two throwaway database servers at once, no request to 8090 during an isolated run):
`content-isolated` 3154, `install-isolated` 224, `rebuild-isolated` 15, `backup-isolated` 88, `env` 603, `wp-cli` 138
(0 skipped), `scaffold` 169, `local-env` 47 — all passed. On the working site (8090) after the Caddy restart: page
checks 579/579, SEO 203/203, speed 120/120 (130 after R130), Lighthouse 60/60, no CSP violation on the ten pages at 375 and 1440 px
(20/20), a real backup restored into a throwaway server with identical row counts.

| Criterion | Evidence |
|---|---|
| 1. Pages 200, internal links | `check_pages.py` (579, on 8090 and the copy), browser checks |
| 2. Form sends, mail in Mailpit, fr and en | `content-isolated`: REST submissions and real browser submissions in both languages, mail read from Mailpit by marker |
| 3. Spam rejected, no mail | `check_booking.py` / `check_forms.py` in `content-isolated` (honeypot, time, single-use token, rate limit, links) |
| 4. Language switcher | browser checks: the switcher leads to the translation of every page |
| 5. Elementor opens every page | browser checks: the editor opens all ten pages with their widgets (with the new CSP); client guide for editing |
| 6. SEO tags, sitemap | `check_seo.py` (203) on 8090 and the copy |
| 7. No horizontal scroll at 375 px, contrast, Lighthouse | browser checks with axe at 375 and 1440 px (0 violations, 0 undecided); Lighthouse 60/60 against the Phase 6 target |

## Open questions

| Question | When |
|---|---|
| Elementor approach: what is scripted, what is manual, risks | Before Phase 3 |
| Cookie notice needed? | Phase 3; re-checked in Phase 7: no cookie for visitors, no banner ✅ |
| Lighthouse speed target | Set in Phase 6 from the first run (the owner left it to Claude): performance ≥ 95, LCP ≤ 2.5 s, CLS ≤ 0.1, tightened to 0.05 by R130 ✅ |
| GitHub repository (private) and first push | Done 2026-12-06 on the owner's go-ahead ✅ |
| Server-side secret scanning before the first push: a GitHub Actions job running gitleaks over the full history, and GitHub push protection if available for a private repo | Done: `.github/workflows/gitleaks.yml`; push protection needs paid Advanced Security for a private repo ✅ |

## Lessons from another local project

- A space in the project path breaks the Caddy config. This project lives in a path without spaces, and paths are
  still quoted.
- Grid layouts can break in ways that markup checks miss: check every grid in the browser.
- On mobile, the gallery uses 2 columns.
- `/privacy-policy/` may already be taken by the draft that WordPress creates automatically.
- MariaDB and Mailpit listen on all interfaces by default: restrict them to localhost (done in Phase 1).
- Caddy answers an empty `200` to a host name its site block does not list: the other project answers only at
  `localhost:8088`, not `127.0.0.1:8088`. This project lists both `127.0.0.1:8090` and `localhost:8090`.
