# Maison Aurelia Smile — WordPress Demo

> **Demo project, not deployed.** Maison Aurelia Smile is a **fictional** dental clinic in Geneva, Switzerland. The
> clinic, doctors, address, phone numbers, prices and reviews are invented. Nothing on this site is medical advice.

A bilingual (French / English) WordPress site for a dental clinic, built locally with Hello Elementor and Elementor.
The whole setup is reproducible by scripts. The project plan and current status are in [docs/PLAN.md](docs/PLAN.md).

**Header and footer:** they are PHP templates in the child theme, not Elementor templates. Menu items and contact
details are edited in WordPress (Appearance → Menus, one menu per language), but the layout of the header and footer
cannot be rebuilt in the Elementor editor. If Elementor Pro is bought later, they can be moved to Pro's Theme Builder.
The booking form is Contact Form 7, with one form per language.

**French texts:** every French text of the site (page content in `content/`, the child theme) is written by an AI
and must be checked by a native French speaker before publication. The English texts are the reference.

**Status:** work in progress. Phase 1 (local environment), Phase 2 (WordPress install by `scripts/install.sh`) and
Phase 3a (Elementor kit, header and footer, the home page in French and English, imported by `scripts/content.sh`) are
done, with the design "white, lavender, violet, metallic gold". Phase 3b-1 added the photos (`content/media/`, with
their credits in `CREDITS.md`) and the photo in the home page's first block. Phase 3b-2 added the Services
(`/soins/`, `/en/services/`), About (`/la-clinique/`, `/en/about/`, with three fictional demo profiles) and a short
Contact page (`/contact/`, `/en/contact-us/`: Polylang's free version cannot give two languages the same address).
Phase 3b-3 completed Contact (opening hours, access, drawn map, photo, emergency block) and added the privacy
policy template; the site sets no cookie (see "Cookies").
Phase 4a added the booking form on the Contact page (Contact Form 7, one form per language, see "Booking form").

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
| `bash tests/env.test.sh` | `.env.local` loading and guards, password generation, the allowed keys, duplicate keys and pinned local values, the Mailpit Host-header guard, the rebuild confirmation (with a fake database and curl) | nothing running |
| `bash tests/wp-cli.test.sh` | the WP-CLI wrapper `mas_wp`: only allow-listed environment variables reach PHP and WP-CLI, fixed binaries, working directory and config, no caller config files, passwords only on stdin (`--prompt`), never in arguments (with a fake PHP); one read-only `wp cli info` with the real WP-CLI | PHP and WP-CLI installed for the last check (otherwise it is skipped out loud) |
| `bash tests/rebuild-isolated.test.sh` | the real rebuild against a throwaway MariaDB server on port 33307 in a temporary directory | MariaDB installed |
| `bash tests/install-isolated.test.sh` | the real `install.sh` in a throwaway copy with its own MariaDB (port 33308), Caddy (8091) and PHP-FPM (9091): versions, plugins, Polylang, no default content, no tracking, no external requests on `/` and `/en/`, fonts (glyphs checked with fontTools), `.php` under `/wp-content/` refused, a test mail to Mailpit (deleted afterwards). The first run downloads WordPress and the plugins into `.cache/` | MariaDB, Caddy, PHP-FPM, Mailpit running, network on the first run |
| `bash tests/content-isolated.test.sh` | `install.sh` and `scripts/content.sh` in a throwaway copy with its own MariaDB (port 33308), Caddy (8091) and PHP-FPM (9091): the Elementor kit (palette, fonts), the ten pages (home, services, about, contact, privacy × fr/en), menus, links, the drawn map, no cookie, and their import, export and rollback, the photos (files, `media.json`, credits, media library in both languages, alt texts, `srcset`), the theme's shortcodes, SVG icons and stylesheet rules (gold only through `--gold-metal`), the `nosniff` header; then headless Chromium with axe-core at 375 px and 1440 px in French and English: contrast (0 violations, 0 undecided), the gold finish, buttons on one line, no horizontal scroll, alignment, photos (loaded, alt, never over text, hero layout, weight at 375 px), keyboard focus, the Elementor editor. Screenshots go to `MAS_SHOTS_DIR` if set | MariaDB, Caddy, PHP-FPM installed; `npm install` once (Playwright, axe-core) |
| `bash tests/local-env.test.sh` | starts the site, then: it answers; no port is reachable from the network; Mailpit rejects a foreign `Host` header; the database user's rights (read-only checks) | `.env.local`, shared services running |

## Booking form

The Contact page has a booking form (Contact Form 7). Its two forms are kept in `content/forms/booking.fr.json` and
`booking.en.json` and created by `scripts/content.sh import`, which updates them in place on `--force` (same IDs).

- Fields: name, email, phone (optional), contact language, service, message (optional) and the consent to send the
  request. The form never asks for symptoms or a diagnosis, and its hint asks not to write health information.
- The server checks every field again (lengths, phone characters and digits, the list of services and languages, no
  line break in a single-line field), whatever the browser sends.
- A request is sent as a plain-text email to `rendez-vous@example.com` with `Reply-To` set to the visitor. Nothing is
  stored in the database (no Flamingo). The only database change is WordPress's own: on the first request it creates
  the option `secret_key`, a random 64-character key for `wp_hash()` (Contact Form 7 hashes each submission with it);
  it holds no data from a request (tested).
- Locally every mail goes to Mailpit (<http://127.0.0.1:8025/>), which keeps it on this computer. For a real client
  site, mail must go through a real SMTP service instead of Mailpit, with a real sender domain (Phase 7).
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
    visitors needs a system scheduler (Phase 7).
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
- Re-check in Phase 4 (booking form) and Phase 7.

## Licence

The code is under the [MIT License](LICENSE). Fonts and photos are under their own licences; see
[CREDITS.md](CREDITS.md).
