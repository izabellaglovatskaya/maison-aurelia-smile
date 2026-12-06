# Maison Aurelia Smile

**Demo project, fictional clinic.** A bilingual WordPress site for an invented dental clinic in Geneva, Switzerland.
The clinic, doctors, address, phone numbers, prices and reviews are made up; nothing on the site is medical advice.
It runs locally only and is not deployed. The French texts are AI-written and the privacy policy is a template: both
need a native speaker's and a lawyer's check before any real use.

Built with an AI-assisted workflow (Claude Code): plan, tests first, reviewer agents and one reviewed commit per phase
([docs/PLAN.md](docs/PLAN.md)).

## Screenshots

| Desktop (1440 px) | Mobile (390 px) |
|---|---|
| ![Home page, French, desktop](docs/screenshots/home-desktop.png) | ![Home page, French, mobile](docs/screenshots/home-mobile.png) |
| ![Services page, desktop](docs/screenshots/services-desktop.png) | ![Services page, mobile](docs/screenshots/services-mobile.png) |
| ![Contact page with the booking form, desktop](docs/screenshots/contact-desktop.png) | ![Contact page with the booking form, mobile](docs/screenshots/contact-mobile.png) |
| ![Home page in English, desktop](docs/screenshots/home-en-desktop.png) | ![Home page in English, mobile](docs/screenshots/home-en-mobile.png) |

![Lighthouse mobile scores of the ten public pages](docs/screenshots/lighthouse-mobile.png)

How they were taken: [docs/screenshots/README.md](docs/screenshots/README.md).

## Features

- **Two languages:** French and English (Polylang), with a language switcher that leads to the translation of each
  page and `hreflang` links.
- **Booking form without a CAPTCHA:** Contact Form 7, one form per language. Spam is stopped by a hidden honeypot
  field, a signed single-use time token, a limit per address and hour and a link check; no third-party service, no
  cookie. Requests go by email only and are not stored.
- **SEO:** titles and descriptions per page (Rank Math), `hreflang` with `x-default`, `Dentist` structured data,
  a sitemap.
- **Speed and accessibility:** Lighthouse 99–100 on mobile on all ten pages (performance, accessibility, best
  practices, SEO); self-hosted fonts, no jQuery or Elementor scripts on public pages; axe-core finds no contrast or
  WCAG issue at 375 and 1440 px.
- **Security headers:** a Content-Security-Policy (site-only sources, inline scripts and styles allowed because
  WordPress prints some, sandboxed SVG files), `Permissions-Policy`, `nosniff`, `X-Frame-Options`,
  `Referrer-Policy`; everything listens on `127.0.0.1` only.
- **Backup and restore scripts** with checksums, a safety backup before every restore and tests on throwaway database
  servers.
- **Reproducible:** WordPress, plugins, pages, menus, photos and forms are installed by scripts from the repository;
  more than 4,500 automated checks (shell, PHP, Python, Playwright); secret scanning with gitleaks before each commit
  and on GitHub.
- **No cookie for visitors,** so no cookie banner. A client guide for the person who edits the site:
  [docs/CLIENT-GUIDE.md](docs/CLIENT-GUIDE.md).

## Stack

- **Site:** WordPress 7.1, Hello Elementor with a child theme, Elementor, Polylang, Rank Math, Contact Form 7 (free
  plugins only; exact versions pinned in [config/versions.sh](config/versions.sh)).
- **Server:** PHP-FPM, MariaDB, Caddy, Mailpit for local mail; Bash scripts and WP-CLI.
- **Tests:** shell, Python and PHP checks, Playwright with axe-core, Lighthouse; gitleaks.

## Quick start

On macOS with [Homebrew](https://brew.sh/). Details are in "Requirements (macOS)", "Shared services (MariaDB and
Mailpit)" and "Run locally" below.

```bash
brew install php mariadb caddy mailpit wp-cli node gettext gitleaks
brew services start mariadb mailpit   # then bind both to 127.0.0.1, see "Shared services"
git config core.hooksPath .githooks   # gitleaks before every commit
npm install                            # test tools only
npx playwright install chromium        # the browser for the browser tests
bash scripts/init-env.sh               # .env.local with new random passwords (never printed)
bash scripts/start.sh                  # PHP-FPM and Caddy on 127.0.0.1
bash scripts/install.sh                # WordPress, theme, plugins, languages
bash scripts/content.sh import         # pages, menus, photos, forms
```

Then open <http://127.0.0.1:8090/> (mail in Mailpit at <http://127.0.0.1:8025/>). The administrator's user name and
password are in `.env.local`, which is git-ignored.

## Licence

The code is under the [MIT License](LICENSE). Fonts (SIL Open Font License) and photos (Unsplash License) keep their
own licences, listed in [CREDITS.md](CREDITS.md) with the tools used.

## About this project

**Header and footer:** they are PHP templates in the child theme, not Elementor templates. Menu items and contact
details are edited in WordPress (Appearance → Menus, one menu per language), but the layout of the header and footer
cannot be rebuilt in the Elementor editor. If Elementor Pro is bought later, they can be moved to Pro's Theme Builder.
The booking form is Contact Form 7, with one form per language.

**French texts:** every French text of the site (page content in `content/`, the child theme) is written by an AI
and must be checked by a native French speaker before publication. The English texts are the reference.

**Status:** complete as a local demo (Phases 0–7, see [docs/PLAN.md](docs/PLAN.md)). Phase 1 (local environment),
Phase 2 (WordPress install by `scripts/install.sh`) and Phase 3a (Elementor kit, header and footer, the home page in
French and English, imported by `scripts/content.sh`) are done, with the design "white, lavender, violet, metallic
gold". Phase 3b-1 added the photos (`content/media/`, with their credits in `CREDITS.md`) and the photo in the home
page's first block. Phase 3b-2 added the Services (`/soins/`, `/en/services/`), About (`/la-clinique/`,
`/en/about/`, with three fictional demo profiles) and a short Contact page (`/contact/`, `/en/contact-us/`:
Polylang's free version cannot give two languages the same address). Phase 3b-3 completed Contact (opening hours,
access, drawn map, photo, emergency block) and added the privacy policy template; the site sets no cookie (see
"Cookies"). Phase 4a added the booking form on the Contact page (Contact Form 7, one form per language, see "Booking
form"), Phase 4b its spam protection. Phase 5 added the search-engine data (see "SEO"), Phase 6 the speed work (see
"Speed"), Phase 7 the backups, the security headers and this documentation.

**For the person who edits the site:** [docs/CLIENT-GUIDE.md](docs/CLIENT-GUIDE.md) explains how to change texts,
photos, the menu, the header and footer, and what is changed by the developer.

## Design rules for future edits

The palette is white, lavender `#EDE7F6` / `#F5F1FA`, violet `#6D4AA8` for buttons and links, deep violet `#4A3277`
for headings and `#2B2A33` for text. Metallic gold is decoration only, always through the CSS variable `--gold-metal`,
never a text colour. The full rules are in [docs/PLAN.md](docs/PLAN.md), "Design". The 10 gold elements of the home
page are listed in [docs/PLAN.md](docs/PLAN.md) ("The gold finish of the home page"). Three things to keep in mind when
editing:

- **Hero passe-partout and the gold-rimmed button:** some sizes are set twice, in Elementor and in the child theme's
  `style.css`. Change both together:
  - the hero's 24 px / 12 px inset: Elementor padding and `--mas-hero-inset`;
  - the call button's padding: Elementor's 2 px rim and the 14 px / 29 px inner pill.
- **New sections:** every top-level Elementor section needs the CSS classes `mas-section e-no-lazyload`. Without
  `e-no-lazyload`, Elementor's lazy loading leaves the gold decorations blank until the section is scrolled into view.
- **Elementor editor:** the gold dividers between sections are added by the theme, so they show on the site but not in
  the editor's preview.

## Requirements (macOS)

- [Homebrew](https://brew.sh/)
- The stack: `brew install php mariadb caddy mailpit wp-cli node gettext gitleaks`
  (`gettext` provides `envsubst`, used to render the server configs).
- MariaDB and Mailpit run as Homebrew services: `brew services start mariadb mailpit`.

## After cloning

Enable the repository's git hooks. **Run this once in every new clone:**

```bash
git config core.hooksPath .githooks
```

From then on, every commit is scanned by [gitleaks](https://github.com/gitleaks/gitleaks) with the default rules plus
the project rules in `.gitleaks.toml`, which also catch plain passwords. The commit is blocked if:

- it contains a secret;
- it contains any `.env*` file other than `.env.local.example`;
- gitleaks is not installed.

On GitHub, `.github/workflows/gitleaks.yml` scans the full history again on every push and pull request. Its actions
are pinned to commit hashes and the gitleaks archive to its SHA-256. The scan script, the rules and the ignore file
always come from the default branch. `gitleaks:allow` comments and a `.gitattributes` that hides file contents from
`git log` have no effect, and a pull request that changes the rules fails (`.github/gitleaks-scan.sh`, tested by
`tests/ci.test.sh`). See "Known limitations" for what only branch protection can stop.

## Run locally

Everything listens on `127.0.0.1` only.

| Command | What it does |
|---|---|
| `bash scripts/init-env.sh` | Once: creates `.env.local` (mode 600) from the template with new random passwords and a new form key. Never overwrites an existing file and never prints a password or key. `--add-missing` adds a key an older file lacks |
| `bash scripts/start.sh` | Creates the database `maison_aurelia` and its user if missing, then starts PHP-FPM (`127.0.0.1:9090`) and Caddy (`127.0.0.1:8090`). Safe to run again |
| `bash scripts/stop.sh` | Stops this project's Caddy and PHP-FPM. MariaDB and Mailpit keep running |
| `bash scripts/install.sh` | Once, after `start.sh`: installs WordPress (pinned versions in `config/versions.sh`, French) into the database, with Hello Elementor, the child theme, Elementor, Contact Form 7, Polylang (fr / en) and Rank Math; removes the default content; switches off tracking, Google Fonts and the set-up wizards. Refuses, and changes nothing, if WordPress is already installed. Passwords reach WP-CLI on standard input only. Downloads are cached in `.cache/` (git-ignored) |
| `bash scripts/rebuild.sh` | Deletes the database `maison_aurelia`, its user and the generated files (`public/`, `run/`, `wp-config.php`), then starts from scratch. Asks you to type the database name first. Works with no other database |

- Site: <http://127.0.0.1:8090/>. Mailpit: <http://127.0.0.1:8025/>.
- The scripts refuse to run while `.env.local` still has a `change-me` value, or if it names a database or user other
  than `maison_aurelia`.
- After a change of `config/*.tpl`, `start.sh` prints a note: a running Caddy or PHP-FPM keeps its old config until
  `bash scripts/stop.sh && bash scripts/start.sh`. This also applies once after updating to the version that serves
  `/wp-content/` (Caddy answers 403 for any `.php` file there).
- Fonts (Inter, Cormorant Garamond) are self-hosted in the child theme; `scripts/fetch-fonts.sh` re-downloads them from
  the `@fontsource` npm packages (only needed to update them). Licences are in `CREDITS.md`.
- Photos live in `content/media/` (WebP, 1440 px wide) with `media.json` (alt texts in French and English, author,
  source, licence). `scripts/content.sh import` puts each photo into the media library once, in French and English
  (Polylang media translations), and reuses it later. To change a photo, add it under a new name: a different file
  under an existing name stops the import. A working site installed before Phase 3b-1 runs
  `scripts/wp/polylang-setup.php` once first (it turns on Polylang's media support).
- Logs: `run/caddy.log`, `run/php-fpm.log`, `run/php-error.log`.

### Shared services (MariaDB and Mailpit)

By default Homebrew's MariaDB and Mailpit listen on all network interfaces. `start.sh` refuses to run until they
listen on localhost only:

- **MariaDB:** create `/opt/homebrew/etc/my.cnf.d/bind-localhost.cnf` with

  ```ini
  [mysqld]
  bind-address = 127.0.0.1
  ```

  then `brew services restart mariadb`.
- **Mailpit:** add `--smtp 127.0.0.1:1025 --listen 127.0.0.1:8025 --allowed-hosts 127.0.0.1,localhost` to
  `ProgramArguments` in `~/Library/LaunchAgents/sh.brew.mailpit.plist`, then reload it with
  `launchctl bootout gui/$(id -u)/sh.brew.mailpit` and
  `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/sh.brew.mailpit.plist`.
  **`brew services restart mailpit` and Mailpit upgrades rewrite this file** and open the ports again; repeat the
  change afterwards. `--allowed-hosts` makes the web UI reject foreign `Host` headers (DNS rebinding could otherwise
  let a web page read captured mail); `start.sh` refuses to run without it. `start.sh` and `tests/local-env.test.sh`
  detect all of this.

## Tests

| Command | Checks | Needs |
|---|---|---|
| `sh tests/scaffold.test.sh` | git settings, ignore rules, the pre-commit hook | git, gitleaks |
| `bash tests/ci.test.sh` | the GitHub secret-scan workflow: pinned actions and gitleaks hash, no kept token, time limit; the scan script in throwaway repositories (rules, ignore file and script from the default branch; weakened rules, `.gitleaksignore` and `gitleaks:allow` in a pull request do not hide a secret) | gitleaks |
| `bash tests/env.test.sh` | `.env.local` loading and guards, password generation, the allowed keys, duplicate keys and pinned local values, the Mailpit Host-header guard, the rebuild confirmation (with a fake database and curl) | nothing running |
| `bash tests/wp-cli.test.sh` | the WP-CLI wrapper `mas_wp`: only allow-listed environment variables reach PHP and WP-CLI, fixed binaries, working directory and config, no caller config files, passwords only on stdin (`--prompt`), never in arguments (with a fake PHP); one read-only `wp cli info` with the real WP-CLI | PHP and WP-CLI installed for the last check (otherwise it is skipped out loud) |
| `bash tests/rebuild-isolated.test.sh` | the real rebuild against a throwaway MariaDB server on port 33307 in a temporary directory | MariaDB installed |
| `bash tests/install-isolated.test.sh` | the real `install.sh` in a throwaway copy with its own MariaDB (port 33308), Caddy (8091) and PHP-FPM (9091): versions, plugins, Polylang, no default content, no tracking, no external requests on `/` and `/en/`, fonts (glyphs checked with fontTools), `.php` under `/wp-content/` refused, a test mail to Mailpit (deleted afterwards). The first run downloads WordPress and the plugins into `.cache/` | MariaDB, Caddy, PHP-FPM, Mailpit running, network on the first run |
| `bash tests/content-isolated.test.sh` | `install.sh` and `scripts/content.sh` in a throwaway copy with its own MariaDB (port 33308), Caddy (8091) and PHP-FPM (9091): the Elementor kit (palette, fonts), the ten pages (home, services, about, contact, privacy × fr/en), menus, links, the drawn map, no cookie, and their import, export and rollback, the photos (files, `media.json`, credits, media library in both languages, alt texts, `srcset`), the theme's shortcodes, SVG icons and stylesheet rules (gold only through `--gold-metal`), the `nosniff` header; then headless Chromium with axe-core at 375 px and 1440 px in French and English: contrast (0 violations, 0 undecided), the gold finish, buttons on one line, no horizontal scroll, alignment, photos (loaded, alt, never over text, hero layout, weight at 375 px), keyboard focus, the Elementor editor; the SEO data (`check_seo.py`), the speed rules (`check_perf.py`) and Lighthouse on mobile against the speed target; the security headers and no Content-Security-Policy violation in the browser. Screenshots go to `MAS_SHOTS_DIR` if set | MariaDB, Caddy, PHP-FPM installed; `npm install` once (Playwright, axe-core) |
| `bash tests/backup-isolated.test.sh` | `scripts/backup.sh` and `scripts/restore.sh` against a throwaway MariaDB (port 33307) and a temporary project copy: what a backup holds, modes, checksums, a full restore (database, uploads, `--with-config`), and every refusal (wrong answer, damaged backup, crafted dump or archive) | MariaDB installed |
| `bash tests/local-env.test.sh` | starts the site, then: it answers; no port is reachable from the network; Mailpit rejects a foreign `Host` header; the database user's rights (read-only checks) | `.env.local`, shared services running |

## Booking form

The Contact page has a booking form (Contact Form 7). Its two forms are kept in `content/forms/booking.fr.json` and
`booking.en.json` and created by `scripts/content.sh import`, which updates them in place on `--force` (same IDs).

- Fields: name, email, phone (optional), contact language, service, message (optional) and the consent to send the
  request. The form never asks for symptoms or a diagnosis, and its hint asks not to write health information.
- The server checks every field again (lengths, phone characters and digits, the list of services and languages, no
  line break in a single-line field), whatever the browser sends.
- A request is sent as a plain-text email to `rendez-vous@example.com` with `Reply-To` set to the visitor. The content
  of a request is not stored in the database (no Flamingo). WordPress itself creates, on the first request, the option
  `secret_key`, a random 64-character key for `wp_hash()` (Contact Form 7 hashes each submission with it); it holds no
  data from a request (tested). The spam protection keeps only short-lived rows (see below).
- Locally every mail goes to Mailpit (<http://127.0.0.1:8025/>), which keeps it on this computer. For a real client
  site, mail must go through a real SMTP service instead of Mailpit, with a real sender domain (see "Moving to a real
  site").
- **Spam protection (Phase 4b, no CAPTCHA, no cookie).** A request that fails one of these checks gets Contact Form
  7's "spam" answer and sends no mail:
  - The form has a honeypot: a hidden field that real visitors never see or fill in.
  - A form sent less than 3 seconds after the page was shown, or more than 2 hours after, is refused (the page
    carries a signed time with a random part).
  - The form's token is single-use: once a request's mail is sent, the same token is refused. To know that, the site
    keeps a fingerprint of each used token (an HMAC with the secret key; not the token, nothing about the visitor)
    until the token would be too old anyway, at most 2 hours. A request refused by the field checks, or whose mail
    could not be sent, does not use up its token, so the visitor can correct the form or simply send it again. A
    page cache would serve one token to every visitor: keep the contact pages out of any cache.
  - At most 5 requests per hour are accepted from one IP address; the address is kept only as an HMAC with a secret
    key, with a counter, for at most one hour.
  - Expired entries (rate-limit counters and used-token fingerprints) are deleted by the next request that passes
    the field checks (Contact Form 7 runs the spam checks only then) and by an hourly WordPress cron job (WP-cron
    runs when the site is visited).
  - The limit of 5 can be changed with the constant MAS_FORM_RATE_LIMIT in `wp-config.php` (the tests use it).
  - A message with a link is refused with a message: `http://`, `https://`, `ftp://`, `www`, HTML or BBCode links,
    a bare domain name such as `example.com` or `example.ch/page` (common top-level domains), and disguised links
    such as `hxxp://` or `example[.]com`. Email addresses, abbreviations (`p.ex.`) and numbers (`12.03`) are fine.
- **Known limitations of the spam protection** (accepted for this demo, not fixed):
  - The rate-limit counter and the used-token fingerprint are read, then written, without a lock: requests sent in
    parallel, at the same time, can pass the limit by a few or use one token more than once.
  - Each IPv6 address is counted on its own. A client that owns a whole IPv6 /64 network can change its address
    inside it and get a new counter each time.
  - An expired entry is no longer used, but its row stays in the database until the next request that passes the
    field checks or the next WP-cron run, which needs a visit to the site. Strict removal on the hour without
    visitors needs a system scheduler, which this demo does not set up.
  - The link check is a heuristic: a domain with an unusual top-level domain or other disguises can still pass.
- **The form's secret key:** the key FORM_HMAC_KEY lives in `.env.local` and never in git; `init-env.sh` creates it
  and `install.sh` writes it into `wp-config.php` as `MAS_FORM_HMAC_KEY` (through standard input, never shown).
  For an older `.env.local`, `bash scripts/init-env.sh --add-missing` adds the key (FORM_HMAC_KEY) and changes no
  other line. On an already installed site, `bash scripts/set-form-key.sh` then puts the key into `wp-config.php`.
  When the file changes, the script first keeps a backup copy of the old file in `backups/` (mode 600, folder mode
  700; git-ignored and outside the web root; it holds the database password, so delete old copies when they are not
  needed), then writes the new file next to it and replaces `wp-config.php` with it atomically (a rename), so a crash
  or a full disk never leaves a cut file. If no backup can be made, nothing changes. A second run with the same key
  changes nothing and makes no backup.
  Without a valid key the form refuses every request.
- **Edit the forms in the repository, not in the Contact Form 7 screen.** Change `content/forms/*.json` and run
  `scripts/content.sh import --force`: the import puts back what the files say, so a change made in the WordPress
  admin is overwritten by the next `import --force` (`export` does not write the forms back).
- **Contact Form 7 is pinned** (`MAS_CF7_VERSION` in `config/versions.sh`). The theme relies on details of its HTML
  and its checks (`inc/booking-form.php`). After any Contact Form 7 update, run the form's browser tests
  (`bash tests/content-isolated.test.sh`) before using the new version.

## SEO

Each page's search title and description (Rank Math) are in its file in `content/pages/` (the `seo` part) and
written by `scripts/content.sh import`. The theme (`inc/seo.php`) adds `hreflang="x-default"` (French), turns Rank
Math's structured data into a `Dentist` with the site's fictional address, phone and opening hours (no price range:
the pages show no prices), and keeps the administrator's user name off the public site (no author archive, no public
user list in the REST API, no author in oEmbed). Rank Math's sitemap (`/sitemap_index.xml`) lists the ten pages.

## Speed

Measured with Lighthouse on mobile; the target, the changes and the before / after numbers are in
[docs/perf/README.md](docs/perf/README.md). The public pages load no Elementor or jQuery script (the editor still does),
Contact Form 7's files only on the contact pages, and only the first photo of a page early.

## Backup and restore

Back up before any larger change (an update of WordPress or a plugin, a forced import, a restore):

```bash
bash scripts/backup.sh
```

It writes a new folder `backups/site-YYYYmmdd-HHMMSS/` (folder mode 700, files mode 600; `backups/` is git-ignored and
outside the web root) with:

| File | What it is |
|---|---|
| `database.sql` | a consistent dump of the database `maison_aurelia` only (the site keeps running) |
| `uploads.tar.gz` | `wp-content/uploads` (the photos and other media) |
| `wp-config.php` | a copy of the site's configuration |
| `counts.txt` | the number of rows of each table, to check a restore |
| `SHA256SUMS` | checksums of the four files |

`wp-config.php` holds the database password and the form key, and the dump holds the users' password hashes: keep
the backup private, copy it to an encrypted disk if it leaves this computer, and delete old backups. The code itself
is in git; `.env.local` is not in the backup (keep your own copy of it, it holds the passwords).

To restore:

```bash
bash scripts/restore.sh backups/site-YYYYmmdd-HHMMSS
```

- It first checks private copies of the backup's files: the checksums, a complete dump with nothing but the site's
  tables, and an uploads archive with nothing outside `uploads/` and no links. A damaged backup is refused and nothing
  changes. The checksums detect damage, not deliberate changes: restore only your own backups.
- The dump is loaded by the site's own database user, which has rights on its database only, with the MariaDB
  client's `--sandbox` (no file or shell command).
- It asks you to type the database name, then **makes a backup of the current state** (so a restore can be undone
  the same way).
- It replaces the database (other databases and the database user are not touched) and the uploads folder (unpacked
  next to it first, then swapped in), and compares the row counts with the backup. The counts are taken just after the
  dump while the site runs, so a visit in between can change a few rows of `wp_options`: that is shown as a warning.
- Every error after the confirmation names the backup of the previous state and how to restore it.
- `wp-config.php` is kept, because it must match `.env.local` (database password, form key). Add `--with-config` only
  to go back to the backup's own copy (checked with `php -l`; it is code, so only from your own backups).
- A link or special file in `wp-content/uploads` stops `backup.sh` (and so a restore, which backs up first).
- Reload the site afterwards. A restore never changes `.env.local`, the code or the server configs.

Restores are tested only on a throwaway database server (`tests/backup-isolated.test.sh`), never on the working site.

## Security headers

Caddy (`config/Caddyfile.tpl`) sends on every response, each header exactly once:

- `X-Content-Type-Options: nosniff`, `X-Frame-Options: SAMEORIGIN`, `Referrer-Policy: strict-origin-when-cross-origin`;
- `Permissions-Policy`: no camera, microphone, location, payment, USB or interest-based topics;
- `Content-Security-Policy`:
  - public pages: scripts, styles, images, fonts and requests from this site only (its two addresses,
    `127.0.0.1:8090` and `localhost:8090`); inline scripts and styles are allowed (WordPress and Elementor print
    some); no plugins, no framing by other sites, forms post only to this site;
  - SVG files under `/wp-content/`: sandboxed, they run and load nothing when opened on their own (R85);
  - the admin, the login page and the Elementor preview: only `frame-ancestors` (the site's two addresses),
    `object-src 'none'` and `base-uri 'self'`, so the editor keeps working.
- `Access-Control-Allow-Origin: http://localhost:8090` on the theme's and plugins' fonts and SVG icons: WordPress
  writes its links with `127.0.0.1`, so a page opened at `localhost` loads them from the other address (R134; the
  booking form works at both addresses, tested). Nothing under `/wp-content/uploads/` gets it (R142).
- No HSTS: the local site is plain HTTP. A real site needs HTTPS and then HSTS.

A running Caddy keeps its old headers until `bash scripts/stop.sh && bash scripts/start.sh`.

## Known limitations

Accepted for this demo; each one is listed with its number in [docs/PLAN.md](docs/PLAN.md).

- **Spam protection** (see "Booking form"): no lock around the counters (R101); each IPv6 address counted on its own
  (R102); expired rows stay until the next check or WP-cron run (R103); the link check is a heuristic (R113, R114).
- **Form input:** invisible format characters (Unicode `Cf`) are refused in the name, which also refuses the joiners
  used in some Persian and Indic names (R97); some other blank-looking characters still pass and only make a blank
  name in the mail (R98). A refused message whose characters cannot be checked gets the generic "no links" message
  (R116).
- **Clean-up:** one clean-up run reads every expired row at once (R108); after a hard kill, a temporary
  `wp-config.php` file can stay in the project root (R110).
- **Form key script:** a PHP warning could be printed as the backup path (R111); a folder entry is not flushed after
  the rename (R112); the backup file name uses UTC time (R115).
- **Tests:** one phone test case does not prove the theme's own check (R96); one static check of the install test
  passes trivially, the process sampler is the real proof (R107). The consent checkbox's position depends on two CSS
  rules kept together (R117).
- **SEO:** the clinic entry has no image, logo or map position (R119); postcode, town and hours are written in the
  code and the test (R120); the sitemap test expects the page sitemap only, so enabling another Rank Math sitemap
  fails it on purpose (R121); every other `Person` node is removed from the structured data, fine while the site has
  no real authors (R122); the plain-text check of the SEO fields lets a bare `<` or `&` through, Rank Math escapes it
  (R123).
- **Speed:** Contact Form 7's files load only on pages whose own content holds the form: a form moved into an
  Elementor template, a global widget or the footer would lose its script and style (R124); nothing tests that no
  widget needs Elementor's frontend scripts (no animation, no accordion, no background image), so adding such a widget
  needs `inc/performance.php` changed first (R125); a comment about jQuery in that file is attached to nothing
  (R126); Elementor's setting "Optimized Image Loading" shows as off and cannot be turned on there (R127); the
  Lighthouse target 95 is below the current 98–100, so a small slowdown still passes (R128); the Lighthouse helper
  uses the fixed DevTools port 9339 on 127.0.0.1 (R129).
- **Backup and restore:** a dump with a trigger, view or routine owned by the MariaDB administrator is refused (none
  exists today) (R131); the checksums detect damage, not deliberate changes, and `--with-config` restores PHP code
  checked only by `php -l`: restore only your own backups (R138); `restore.sh` uses macOS's `mktemp -d -t`, and
  after a hard kill its private temporary folder can keep a 600 file with the site's database password (R137); some
  single refusal tests accept any non-zero exit, the shared "nothing changed" checks back them (R136).
- **Security headers:** optional extra headers are not set (`Cross-Origin-Opener-Policy`,
  `Cross-Origin-Resource-Policy`, `X-Permitted-Cross-Domain-Policies`, hiding `Server`) (R132); the Customizer's
  preview and a bare `?elementor-preview` without a value are not tested against the policies (R133).
- **CI secret scan:** a pull request that edits the workflow file itself decides what its own run does (its check
  fails and shows the change), and a direct push to `main` is scanned with the rules it brings. Branch protection on
  `main` (changes only through pull requests, with a required review) closes both; it is a GitHub setting.
- **Documentation:** the "Booking form" section keeps its own short list of spam-protection limitations next to this
  one; keep both in step (R135).

## Moving to a real site

This repository is a local demo. Before any real use:

- replace every fictional value (clinic, doctors, address, phone, emails, prices, reviews) and remove the demo
  notices only once the content is real and checked;
- have the French texts checked by a native speaker and the privacy policy by a lawyer;
- send mail through a real SMTP service with a real sender domain (SPF, DKIM) instead of Mailpit;
- serve the site over HTTPS and add HSTS; keep the security headers of `config/Caddyfile.tpl`;
- keep the contact pages out of any page cache (the form carries a single-use token);
- set up a system scheduler for WP-cron and regular backups (`scripts/backup.sh`) copied off the server.

## Privacy policy

The privacy policy text on the site (`/confidentialite/`, `/en/privacy/`, linked in the footer) is a **template**. It
must be checked by a lawyer before any real use.

## Cookies

Decision (Phase 3b-3): **the public site sets no cookie, so no cookie banner is needed.**

- Measured on an isolated copy before the decision, on all public pages (HTTP headers and a real browser): the only
  cookie was Polylang's language cookie `pll_language` (365 days). No analytics, no third-party request, no
  `localStorage` or `sessionStorage`.
- That cookie is not needed here: the language is in the URL (`/` French, `/en/` English) and the browser language is
  not used. `scripts/install.sh` therefore sets the `wp-config.php` constant `PLL_COOKIE` to `false`. Without any
  cookie, `/en/` still opens in English and the language switcher still leads to the translation of each page
  (tested).
- A working site installed before Phase 3b-3 needs the constant too
  (`wp config set PLL_COOKIE false --raw --type=constant`, as `install.sh` does): that is part of installing Phase 3b
  on the working site (3b-4).
- Logged-in editors still get WordPress's own login cookies; they are not set for visitors.
- Re-checked after the booking form (Phase 4) and in the final run (Phase 7): still no cookie and no storage for
  visitors (the browser tests check every public page).
