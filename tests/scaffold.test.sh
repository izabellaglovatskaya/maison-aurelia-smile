#!/bin/sh
# Phase 0 checks: git identity, ignore rules and the gitleaks pre-commit hook.
# Usage: sh tests/scaffold.test.sh   (from any directory)
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); echo "  ok   $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; }
# check NAME CONDITION: CONDITION is a fixed string from this file, evaluated as a shell test.
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi; }
# flat FILE: the file's text on one line (Markdown wraps lines anywhere).
flat() { tr '\n' ' ' < "$1" | tr -s ' '; }
# touches_working_services FILE: true if a line of FILE (comments ignored) runs the working site's start.sh or stop.sh
# from "$ROOT", writes under "$ROOT/run" (the working pid files and logs), or links to the project root or to its
# scripts, run, config, public or wp-content folder (or a folder named by a variable). Reading a script (grep "$ROOT/scripts/start.sh") and the shared
# download cache link ($ROOT/.cache) are fine. Tests run start.sh and stop.sh only inside their own temporary copy,
# whose run/ is a real folder of that copy.
touches_working_services() {
  grep -vE '^[[:space:]]*#' "$1" | grep -qE \
    -e 'cd "?\$\{?ROOT\}?"? *&& *(ba)?sh +(\./)?scripts/(start|stop)\.sh' \
    -e '(^|[;&|(]|(ba)?sh)[[:space:]]*"?\$\{?ROOT\}?/scripts/(start|stop)\.sh' \
    -e '\$\{?ROOT\}?/run([/"[:space:]]|$)' \
    -e 'ln +-[a-zA-Z]*s[a-zA-Z]* +"?\$\{?(ROOT|PWD)\}?(/(scripts|run|config|public|wp-content|\$\{?[A-Za-z_][A-Za-z0-9_]*\}?))?/?"?([[:space:]]|$)'
}

echo "Repository settings"
check "user.email is a GitHub noreply address" \
  'git -C "$ROOT" config --local user.email | grep -q "@users.noreply.github.com$"'
check "core.hooksPath is .githooks" \
  '[ "$(git -C "$ROOT" config --local core.hooksPath)" = ".githooks" ]'
check "pre-commit hook is executable" \
  '[ -x "$ROOT/.githooks/pre-commit" ]'

echo "Ignore rules: must be ignored"
for f in .env.local .env .env.production .env.local.example.bak .envrc .npmrc certs/site.key \
  .claude/settings.local.json \
  wp-config.php public/wp-config.php public/index.php \
  wp-content/plugins/elementor/elementor.php wp-content/themes/hello-elementor/style.css \
  wp-content/uploads/a.jpg wp-content/languages/fr_FR.mo wp-content/object-cache.php wp-content/debug.log \
  backups/site.sql dump.sql site.sql.gz backup.zip site.tar.gz data.db \
  run/caddy.pid run/Caddyfile run/mailpit.db \
  playwright/.auth/admin.json storageState.json session.har .lighthouseci/lhr.json \
  .cache/wp-cli/core-fr_FR-7.1.5.tar.gz .cache/venv/bin/python .cache/fonts/x.tgz \
  wp-content/uploads/2026/x.php wp-content/plugins/elementor/elementor.php node_modules/playwright/package.json; do
  check "$f" 'git -C "$ROOT" check-ignore -q "$f"'
done

echo "Ignore rules: must stay tracked"
for f in .env.local.example .gitleaks.toml .githooks/pre-commit docs/PLAN.md tests/scaffold.test.sh \
  wp-content/themes/maison-aurelia-child/style.css wp-content/themes/maison-aurelia-child/functions.php \
  wp-content/mu-plugins/booking-guard.php config/Caddyfile.tpl scripts/start.sh docs/perf/README.md \
  scripts/install.sh scripts/fetch-fonts.sh config/versions.sh scripts/wp/polylang-setup.php \
  wp-content/mu-plugins/mas-mail-smtp.php wp-content/mu-plugins/mas-no-external-requests.php \
  wp-content/themes/maison-aurelia-child/assets/css/fonts.css \
  wp-content/themes/maison-aurelia-child/assets/fonts/inter-latin-400-normal.woff2 \
  wp-content/themes/maison-aurelia-child/assets/fonts/OFL-Inter.txt \
  tests/install-isolated.test.sh tests/helpers/external_refs.py tests/helpers/check_glyphs.py \
  tests/content-isolated.test.sh tests/helpers/check_pages.py tests/helpers/browser-checks.mjs package.json package-lock.json \
  scripts/content.sh scripts/wp/content.php scripts/wp/elementor-kit.php content/pages/home.fr.json content/pages/home.en.json content/menus.json \
  wp-content/themes/maison-aurelia-child/header.php wp-content/themes/maison-aurelia-child/footer.php \
  content/pages/privacy.fr.json content/pages/privacy.en.json wp-content/themes/maison-aurelia-child/assets/map-demo.svg \
  .claude/agents/code-reviewer.md .claude/agents/LICENSE; do
  check "$f" '! git -C "$ROOT" check-ignore -q "$f"'
done

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "Server config templates (ports are template variables)"
# render TPL SITE_PORT FPM_PORT: what start.sh does (envsubst with the same variable list).
render() {
  MAS_ROOT="/srv/demo site" MAS_RUN="/srv/demo site/run" MAS_SITE_PORT=$2 MAS_FPM_PORT=$3 \
    envsubst '${MAS_ROOT} ${MAS_RUN} ${MAS_SITE_PORT} ${MAS_FPM_PORT}' < "$ROOT/config/$1"
}
check "start.sh renders the two port variables too" \
  'grep -E "^[[:space:]]*envsubst " "$ROOT/scripts/start.sh" | grep -q "MAS_SITE_PORT.*MAS_FPM_PORT"'
check "start.sh exports the two port variables" 'grep -qE "^export .*MAS_SITE_PORT.*MAS_FPM_PORT" "$ROOT/scripts/start.sh"'
render Caddyfile.tpl 8090 9090 > "$TMP/c90.txt"
render Caddyfile.tpl 8091 9091 > "$TMP/c91.txt"
render php-fpm.conf.tpl 9090 9090 > "$TMP/f90.txt"
render php-fpm.conf.tpl 9090 9091 > "$TMP/f91.txt"
check "Caddyfile 8090/9090: site block listens on 127.0.0.1:8090 and localhost:8090" \
  'grep -qxE "http://127.0.0.1:8090, http://localhost:8090 \{" "$TMP/c90.txt"'
check "Caddyfile 8090/9090: php_fastcgi 127.0.0.1:9090" 'grep -qE "^\s*php_fastcgi 127.0.0.1:9090( |$)" "$TMP/c90.txt"'
check "Caddyfile 8091/9091: site block on 8091" 'grep -qxE "http://127.0.0.1:8091, http://localhost:8091 \{" "$TMP/c91.txt"'
check "Caddyfile 8091/9091: php_fastcgi 127.0.0.1:9091" 'grep -qE "^\s*php_fastcgi 127.0.0.1:9091( |$)" "$TMP/c91.txt"'
check "Caddyfile 8091/9091: no real port is left" '! grep -qE "8090|9090" "$TMP/c91.txt"'
check "Caddyfile: no unreplaced variable is left (8090 and 8091 files)" '! grep -q "[$]{" "$TMP/c90.txt" && ! grep -q "[$]{" "$TMP/c91.txt"'
check "Caddyfile: bind 127.0.0.1, admin off, no automatic https" \
  'grep -qE "^\s*bind 127.0.0.1$" "$TMP/c90.txt" && grep -qE "^\s*admin off$" "$TMP/c90.txt" && grep -qE "^\s*auto_https off$" "$TMP/c90.txt"'
check "Caddyfile: the root of the site is the quoted public/ directory" 'grep -qF "root * \"/srv/demo site/public\"" "$TMP/c90.txt"'
check "Caddyfile: /wp-content/* is served from the quoted wp-content/ directory" 'grep -qF "\"/srv/demo site/wp-content\"" "$TMP/c90.txt"'
check "Caddyfile: .php under /wp-content/ answers 403" 'grep -qE "respond.* 403" "$TMP/c90.txt" && grep -q "wp-content" "$TMP/c90.txt"'
check "php-fpm 9090: listens on 127.0.0.1:9090" 'grep -qxE "listen = 127.0.0.1:9090" "$TMP/f90.txt"'
check "php-fpm 9091: listens on 127.0.0.1:9091" 'grep -qxE "listen = 127.0.0.1:9091" "$TMP/f91.txt"'
check "php-fpm: only 127.0.0.1 may connect, clear_env stays on" \
  'grep -qxE "listen.allowed_clients = 127.0.0.1" "$TMP/f90.txt" && grep -qxE "clear_env = yes" "$TMP/f90.txt"'
check "php-fpm 9091: no real port is left" '! grep -qE "9090" "$TMP/f91.txt"'
if command -v caddy >/dev/null 2>&1; then
  check "caddy accepts the rendered 8090 config" 'caddy adapt --config "$TMP/c90.txt" --adapter caddyfile >/dev/null 2>&1'
  check "caddy accepts the rendered 8091 config" 'caddy adapt --config "$TMP/c91.txt" --adapter caddyfile >/dev/null 2>&1'
else
  fail "caddy is not installed, the rendered config cannot be checked"
fi
check "the placeholder page is copied only while WordPress is absent" 'grep -q "wp-load.php" "$ROOT/scripts/start.sh"'

echo "Pre-commit hook (in a temporary repository)"
REPO="$TMP/repo"
mkdir -p "$REPO/.githooks"
git -C "$REPO" init -q -b main
git -C "$REPO" config user.email "test@example.com"
git -C "$REPO" config user.name "test"
git -C "$REPO" config commit.gpgsign false
git -C "$REPO" config core.hooksPath .githooks
cp "$ROOT/.githooks/pre-commit" "$REPO/.githooks/pre-commit"
cp "$ROOT/.gitleaks.toml" "$REPO/.gitleaks.toml"

# commit_blocked NAME FILE CONTENT [OUTFILE]: stage FILE and expect the commit to be rejected.
commit_blocked() {
  printf '%s\n' "$3" > "$REPO/$2"
  git -C "$REPO" add -f "$2"
  if (cd "$REPO" && git commit -q -m "test" >"${4:-$TMP/out.txt}" 2>&1); then
    fail "$1"
  else
    ok "$1"
  fi
  git -C "$REPO" reset -q
  rm -f "$REPO/$2"
}

# A clean file and the placeholder template must commit.
echo "hello" > "$REPO/clean.txt"
cp "$ROOT/.env.local.example" "$REPO/.env.local.example"
git -C "$REPO" add clean.txt .env.local.example .gitleaks.toml .githooks
check "clean files and .env.local.example pass the hook" \
  '(cd "$REPO" && git commit -q -m "clean" >"$TMP/clean.txt" 2>&1)'

# Fake secrets, assembled at run time so this test file holds no secret.
FAKE_TOKEN="ghp_$(printf 'A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7r8')"
FAKE_PW="summer$(printf '%s' 2026)x"

commit_blocked "fake GitHub token is blocked" "notes.txt" "token: $FAKE_TOKEN" "$TMP/token.txt"
check "gitleaks reported the token" 'grep -qi "leaks found" "$TMP/token.txt"'
check "the hook output redacts the token" '! grep -q "$FAKE_TOKEN" "$TMP/token.txt"'

commit_blocked "plain DB password in a script is blocked" "setup.sh" "DB_PASSWORD=$FAKE_PW"
commit_blocked "WordPress-style password define is blocked" "wp-config-sample.php" \
  "define( 'DB_PASSWORD', '$FAKE_PW' );"
commit_blocked "forced .env.local is blocked" ".env.local" "SITE_TITLE=demo" "$TMP/env.txt"
check "the hook names the env file" 'grep -q ".env.local" "$TMP/env.txt"'

check "no fake secret reached the history" \
  '! git -C "$REPO" log --all -p | grep -qE "$FAKE_TOKEN|$FAKE_PW"'

# Without gitleaks on PATH the hook must block, not silently pass.
echo "hello" > "$REPO/x.txt"
git -C "$REPO" add x.txt
if (cd "$REPO" && env PATH="/usr/bin:/bin" git commit -q -m "no gitleaks" >"$TMP/nogl.txt" 2>&1); then
  fail "commit is blocked when gitleaks is missing"
else
  ok "commit is blocked when gitleaks is missing"
fi
check "the hook explains that gitleaks is missing" 'grep -q "gitleaks is not installed" "$TMP/nogl.txt"'

echo "Test suites"
# A check runs its condition with eval inside the check function: a bare "exit" there would end the whole suite
# (and hide the summary) instead of failing one check. Loops that exit early run in a subshell: "( for ... done )".
check "no check of any test suite calls exit outside a subshell (an early exit stays one failed check)" \
  '! grep -nE "\|\| exit [0-9]+; done'"'"'" "$ROOT"/tests/*.test.sh | grep -vE "done \)'"'"'" | grep -q .'

echo "Test suites never touch the working services (CLAUDE.md rule 9a)"
# Fixture lines are built with printf so that this file holds none of the patterns literally.
FX="$TMP/fixtures"; mkdir -p "$FX"
printf '(cd "$ROOT" && bash scripts/%s.sh) > "$TMP/x.txt"\n' start > "$FX/cd-root-start.sh"
printf 'bash "$ROOT/scripts/%s.sh"\n' stop > "$FX/root-stop.sh"
printf 'echo 1 > "$ROOT/%s/php-fpm.pid"\n' run > "$FX/root-pid.sh"
printf 'ln -s "$ROOT/%s" "$P/run"\n' run > "$FX/link-run.sh"
printf 'ln -sfn "$ROOT/%s" "$M/root/scripts"\n' scripts > "$FX/link-scripts.sh"
printf 'ln -s "$%s" "$M/root"\n' ROOT > "$FX/link-root.sh"
printf 'for f in scripts run; do ln -sfn "$%s/$f" "$M/root/$f"; done\n' PWD > "$FX/link-loop.sh"
printf '(cd "$P" && bash scripts/%s.sh) > "$TMP/start.txt"\n# (cd "$ROOT" && bash scripts/%s.sh) in a comment\n' start start > "$FX/copy-start.sh"
printf 'grep -q "guard" "$ROOT/scripts/%s.sh"\nln -s "$ROOT/.cache" "$P/.cache"\n' start > "$FX/read-and-cache.sh"
for f in cd-root-start root-stop root-pid link-run link-scripts link-root link-loop; do
  check "the scan flags fixture $f" 'touches_working_services "$FX/$f.sh"'
done
check "the scan accepts start.sh in the test's own copy and ignores comments" '! touches_working_services "$FX/copy-start.sh"'
check "the scan accepts reading start.sh with grep and the shared .cache link" '! touches_working_services "$FX/read-and-cache.sh"'
for f in "$ROOT"/tests/*.test.sh "$ROOT"/tests/helpers/*; do
  [ "$(basename "$f")" = local-env.test.sh ] && continue  # the one suite that checks the working site itself
  check "$(basename "$f") does not start, stop or link the working services" '! touches_working_services "$f"'
done
check "CLAUDE.md says test runs in temporary copies never touch the working services" \
  'flat "$ROOT/CLAUDE.md" | grep -qF "never call the working site'"'"'s \`start.sh\` or \`stop.sh\`" && flat "$ROOT/CLAUDE.md" | grep -qF "pid files"'

echo "Design documentation"
check "CLAUDE.md rule 12 says --gold-metal is the only place in the theme's CSS where the gold colours are written" \
  'flat "$ROOT/CLAUDE.md" | grep -qF "the only place in the theme'"'"'s CSS where the gold colours are written" && ! flat "$ROOT/CLAUDE.md" | grep -qF "the one place where the gold colours are written"'
check "the README points to the list of the 10 gold elements in the plan" \
  'flat "$ROOT/README.md" | grep -qF "The 10 gold elements of the home page are listed in [docs/PLAN.md](docs/PLAN.md)"'

echo "README layout"
# R88: every prose line of the README (not a table row, not inside a fenced code block) is at most 120 characters.
readme_long_prose() {
  awk '/^[[:space:]]*```/ { fence = !fence; next } fence { next } /^[[:space:]]*\|/ { next } length($0) > 120 { print FNR ": " length($0) " characters" }' "$1"
}
check "every README.md prose line is at most 120 characters (too long: $(readme_long_prose "$ROOT/README.md" | tr '\n' ',' ))" \
  '[ -z "$(readme_long_prose "$ROOT/README.md")" ]'
printf 'short\n| a table row %0200d |\n```\n%0200d\n```\n  ```ini\n%0200d\n  ```\n%0121d\n' 0 0 0 0 > "$FX/readme-long.md"
check "the README line check flags a prose line of 121 characters and skips table rows and fenced code" \
  '[ "$(readme_long_prose "$FX/readme-long.md" | wc -l | tr -d " ")" = 1 ] && readme_long_prose "$FX/readme-long.md" | grep -q "^9:"'

echo "Form key (Phase 4b)"
check ".env.local.example has the line FORM_HMAC_KEY=change-me, once" \
  '[ "$(grep -c "^FORM_HMAC_KEY=" "$ROOT/.env.local.example")" = 1 ] && grep -qx "FORM_HMAC_KEY=change-me" "$ROOT/.env.local.example"'
# hex64_literals FILE...: files that hold a literal of 64 lowercase hex characters (the format of the key).
hex64_literals() { grep -lE '(^|[^a-f0-9])[a-f0-9]{64}([^a-f0-9]|$)' "$@" 2>/dev/null; }
printf 'KEY=%s\n' "$(printf 'cd%.0s' $(seq 1 32))" > "$FX/hex64.txt"
printf 'KEY=%s\n' "$(printf 'cd%.0s' $(seq 1 31))" > "$FX/hex63.txt"
printf 'KEY=%s\n' "$(printf 'cd%.0s' $(seq 1 32))e" > "$FX/hex65.txt"
check "the 64-hex scan flags a literal of 64 hex characters and ignores 63 and 65" \
  '[ "$(hex64_literals "$FX/hex64.txt" "$FX/hex63.txt" "$FX/hex65.txt")" = "$FX/hex64.txt" ]'
# Every file git tracks or would add (not the ignored ones: .env.local, public/, .cache/). Obviously fake fixtures built
# from a repeated pattern ("ab" * 32) are produced at run time and so never sit in a file as a literal.
# One exception: the pinned SHA-256 of the gitleaks archive, on its own "sha=" line of the CI workflow (R140).
check "no 64-hex literal (a form key) is committed anywhere in the repository (only the workflow's pinned gitleaks sha= line)" \
  '[ -z "$(git -C "$ROOT" ls-files -co --exclude-standard -z | (cd "$ROOT" && xargs -0 grep -nE "(^|[^a-f0-9])[a-f0-9]{64}([^a-f0-9]|$)" 2>/dev/null) | grep -vE "^\.github/workflows/gitleaks\.yml:[0-9]+: +sha=[0-9a-f]{64}$")" ]'
check "tests build fake keys from a repeated pattern, never from a literal" \
  '! grep -rEl "(^|[^a-f0-9])[a-f0-9]{64}([^a-f0-9]|$)" "$ROOT/tests" 2>/dev/null | grep -q .'
check "no script prints FORM_HMAC_KEY (no echo, printf to stdout or mas_info of its value)" \
  '! grep -hvE "^[[:space:]]*#" "$ROOT"/scripts/*.sh "$ROOT"/scripts/lib/common.sh | grep -E "(echo|mas_info|mas_die)[^|>]*[$][{]?(FORM_HMAC_KEY|KEY_VALUE)" | grep -q .'

echo "Documentation (Phase 7)"
R="$ROOT/README.md"
SS_JSON="$ROOT/docs/screenshots/lighthouse-mobile.json"
# readme_section TITLE: the lines of the README section "## TITLE", up to the next "## ".
readme_section() { awk -v t="## $1" '$0 == t {on = 1; next} on && /^## / {on = 0} on' "$R"; }
for t in "Backup and restore" "Security headers" "Known limitations" "Moving to a real site" "SEO" "Speed" \
  "Privacy policy" "Cookies" "Licence" "Run locally" "Booking form"; do
  check "the README has the section '$t'" '[ -n "$(readme_section "$t")" ]'
done
check "the known limitations list every open finding: R96–R98, R101–R103, R107, R108, R110–R117, R119–R129, R131–R133, R135–R138" \
  '( sec=$(readme_section "Known limitations"); for r in R96 R97 R98 R101 R102 R103 R107 R108 R110 R111 R112 R113 R114 R115 R116 R117 R119 R120 R121 R122 R123 R124 R125 R126 R127 R128 R129 R131 R132 R133 R135 R136 R137 R138; do printf "%s" "$sec" | grep -qw "$r" || exit 1; done )'
check "the fixed findings R118 (price range), R130 (layout shift), R134 (localhost) and R139–R142 (CI, CORS) are not listed as limitations" \
  '! readme_section "Known limitations" | grep -qwE "R118|R130|R134|R139|R140|R141|R142"'
check "the README test table lists every test suite in tests/" \
  '( for f in "$ROOT"/tests/*.test.sh; do grep -qF "tests/$(basename "$f")" "$R" || exit 1; done )'
check "the README backup section names backup.sh, restore.sh, --with-config and the safety backup" \
  'sec=$(readme_section "Backup and restore"); printf "%s" "$sec" | grep -q "scripts/backup.sh" && printf "%s" "$sec" | grep -q "scripts/restore.sh" && printf "%s" "$sec" | grep -q -- "--with-config" && printf "%s" "$sec" | grep -qi "backup of the current state"'
check "the README security section names CSP, Permissions-Policy and the SVG sandbox (R85)" \
  'sec=$(readme_section "Security headers"); printf "%s" "$sec" | grep -q "Content-Security-Policy" && printf "%s" "$sec" | grep -q "Permissions-Policy" && printf "%s" "$sec" | grep -q "R85"'
check "the README says the privacy policy is a template for a lawyer, and names SMTP for a real site" \
  'readme_section "Privacy policy" | grep -qi "lawyer" && readme_section "Moving to a real site" | grep -q "SMTP"'
check "the README links the client guide and the speed report" \
  'grep -q "docs/CLIENT-GUIDE.md" "$R" && grep -q "docs/perf/README.md" "$R"'
G="$ROOT/docs/CLIENT-GUIDE.md"
check "the client guide exists and covers text, photos, menu, header and footer, the form and backups" \
  '[ -f "$G" ] && ( for h in "Edit a page" "Change a photo" "Edit the menu" "Edit the header and footer" "The booking form" "Backups"; do grep -q "^## $h" "$G" || exit 1; done )'
check "the client guide says to edit the forms in the repository, not in the Contact Form 7 screen (R94)" \
  'grep -q "content/forms" "$G" && grep -q "import --force" "$G" && grep -qi "not edit them in the" "$G"'
check "the client guide marks the site as a demo" 'grep -qi "demo" "$G"'
check "every prose line of the client guide and the speed report is at most 120 characters" \
  '! awk "length > 120 && !/^\\|/ {print FILENAME}" "$ROOT"/docs/CLIENT-GUIDE.md "$ROOT"/docs/perf/README.md | grep -q .'
check "CREDITS.md names the fonts (OFL) and the photos (Unsplash)" \
  'grep -q "SIL Open Font License" "$ROOT/CREDITS.md" && grep -q "Unsplash" "$ROOT/CREDITS.md"'
check "LICENSE is the MIT License" 'head -n 1 "$ROOT/LICENSE" | grep -qx "MIT License"'

echo "README showcase (before going public)"
# readme_top: the README up to its section "## Known limitations".
readme_top() { awk '/^## Known limitations$/ {exit} {print}' "$R"; }
check "the README starts with the title '# Maison Aurelia Smile'" '[ "$(head -n 1 "$R")" = "# Maison Aurelia Smile" ]'
check "the README says 'Demo project, fictional clinic' in its first five lines" \
  'head -n 5 "$R" | grep -qF "Demo project, fictional clinic"'
check "the README shows every desktop and mobile screenshot and the Lighthouse table, all above Known limitations" \
  '( top=$(readme_top); for f in home services contact home-en; do for s in desktop mobile; do printf "%s" "$top" | grep -qF "](docs/screenshots/$f-$s.png)" || exit 1; done; done; printf "%s" "$top" | grep -qF "](docs/screenshots/lighthouse-mobile.png)" )'
check "every image the README links exists" \
  '( grep -oE "\]\(docs/screenshots/[a-z0-9-]+\.png\)" "$R" | sed -E "s/^\]\(//; s/\)$//" | while read -r f; do [ -f "$ROOT/$f" ] || exit 1; done )'
for s in "Features" "Stack" "Quick start" "Licence"; do
  check "the showcase has the section '$s' above Known limitations" 'readme_top | grep -qx "## $s"'
done
check "the features name two languages, the spam protection without a CAPTCHA, SEO, Lighthouse, CSP and backups" \
  '( sec=$(readme_section "Features"); for w in "French and English" "CAPTCHA" "SEO" "Lighthouse" "Content-Security-Policy" "Backup"; do printf "%s" "$sec" | grep -qF "$w" || exit 1; done )'
check "the features quote the Lighthouse range that docs/screenshots/lighthouse-mobile.json shows" \
  'range=$(python3 -I -c "
import json, sys
p = json.load(open(sys.argv[1]))[\"pages\"]
v = [x[k] for x in p for k in (\"performance\", \"accessibility\", \"bestPractices\", \"seo\")]
print(\"%d–%d\" % (min(v), max(v)))
" "$SS_JSON"); readme_section "Features" | grep -qF "Lighthouse $range"'
check "the README has the line 'Built with an AI-assisted workflow (Claude Code)' above Known limitations" \
  'readme_top | grep -qF "Built with an AI-assisted workflow (Claude Code)"'
check "the Licence section links LICENSE and CREDITS.md" \
  'readme_section "Licence" | grep -qF "(LICENSE)" && readme_section "Licence" | grep -qF "(CREDITS.md)"'
check "the README has exactly one '## Licence' section" '[ "$(grep -cx "## Licence" "$R")" = 1 ]'
check "Known limitations is still in the README, below the showcase" \
  '[ "$(grep -nx "## Known limitations" "$R" | cut -d: -f1)" -gt "$(grep -nx "## Quick start" "$R" | cut -d: -f1)" ]'

echo "No personal data (before going public)"
# local_paths FILE...: lines that name a home folder (macOS, Linux, Windows) or a Desktop folder.
local_paths() { grep -nE '(/Users/[A-Za-z]|~/Desktop/|/home/[a-z]|[A-Za-z]:[\\/]Users[\\/])' "$@" 2>/dev/null; }
printf 'see ~/Desktop/x\n' > "$FX/p1.txt"; printf 'C:\\Users\\x\n' > "$FX/p2.txt"; printf 'a "/Users/" check\n' > "$FX/p3.txt"
check "the local-path scan flags ~/Desktop/ and C:\\Users\\, and accepts a bare \"/Users/\" string" \
  'local_paths "$FX/p1.txt" >/dev/null && local_paths "$FX/p2.txt" >/dev/null && ! local_paths "$FX/p3.txt" >/dev/null'
check "no tracked text file names a local home or Desktop folder (other than this file's own patterns)" \
  '[ -z "$(cd "$ROOT" && git ls-files -co --exclude-standard -z -- . ":!tests/scaffold.test.sh" ":!*.png" | xargs -0 grep -nIE "(/Users/[A-Za-z]|~/Desktop/|/home/[a-z]|[A-Za-z]:[\\/]Users[\\/])" 2>/dev/null)" ]'

echo "Screenshots (before going public)"
SS="$ROOT/docs/screenshots"
for f in home services contact home-en; do
  for s in desktop mobile; do
    check "docs/screenshots/$f-$s.png is a PNG of the right width, at most 600 KiB" \
      'python3 -I -c "
import struct, sys, os
p, w = sys.argv[1], int(sys.argv[2])
b = open(p, \"rb\").read(24)
assert b[:8] == b\"\\x89PNG\\r\\n\\x1a\\n\", \"not a PNG\"
assert struct.unpack(\">I\", b[16:20])[0] == w, struct.unpack(\">I\", b[16:20])
assert os.path.getsize(p) <= 600 * 1024, os.path.getsize(p)
" "$SS/$f-$s.png" "$([ "$s" = desktop ] && echo 1440 || echo 780)"'
  done
done
check "docs/screenshots/lighthouse-mobile.png and its JSON exist (ten pages)" \
  '[ -s "$SS/lighthouse-mobile.png" ] && python3 -I -c "import json,sys; assert len(json.load(open(sys.argv[1]))[\"pages\"]) == 10" "$SS/lighthouse-mobile.json"'
check "every file name in docs/screenshots (besides README.md) is lower-case Latin letters, digits and dashes" \
  '! ls "$SS" | grep -vx "README.md" | grep -vqE "^[a-z0-9-]+\.(png|json)$"'

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
