#!/usr/bin/env bash
# Phase 3a: install.sh, then scripts/content.sh, in a throwaway project copy; then the rendered pages are
# checked (HTML facts, forbidden claims, external requests) and in headless Chromium (contrast with axe-core,
# 375 px and 1440 px, keyboard focus, the Elementor editor). Everything is separate from the working site
# (CLAUDE.md rule 9): own MariaDB (127.0.0.1:33308), own Caddy (8091) and PHP-FPM (9091), own .env.local with
# random passwords, all removed on exit. Mailpit is not used. Shared on purpose: the git-ignored .cache/ and
# node_modules/ of the real repository (downloads, Playwright, axe-core). Screenshots go to a fresh directory in
# the test's own temp dir, or to MAS_SHOTS_DIR if set; that directory is only written to (created if missing), never
# deleted or emptied. The suite deletes only the temp dir it created itself.
# Usage: bash tests/content-isolated.test.sh   (needs: npm install once; Chromium from ~/Library/Caches/ms-playwright)
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PASS=0
FAIL=0
START_TIME=$(date +%s)

ok()   { PASS=$((PASS + 1)); echo "  ok   $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi; }
contains() { local c; c=$(cat "$1" 2>/dev/null); [[ $c == *"$2"* ]]; }
# tally FILE: count the "PASS name" / "FAIL name" lines of a helper; show the other lines indented.
tally() {
  local line
  while IFS= read -r line; do
    case "$line" in
      "PASS "*) ok "${line#PASS }" ;;
      "FAIL "*) fail "${line#FAIL }" ;;
      "INFO "*) echo "       ${line#INFO }" ;;
      *) [ -n "$line" ] && echo "       $line" ;;
    esac
  done < "$1"
}

DB_PORT=33308
SITE_PORT=8091
FPM_PORT=9091
ORIGIN="http://127.0.0.1:$SITE_PORT"

TMP=$(mktemp -d -t mas-content)
SHOTS_DIR=${MAS_SHOTS_DIR:-$TMP/shots}
# The screenshot directory is only ever created, never deleted or emptied (it may be the owner's own folder).
prepare_shots_dir() { mkdir -p "$1"; }
SOCK="$TMP/mariadb.sock"
P="$TMP/p"
DB_PID=""
cleanup() {
  [ -f "$P/scripts/stop.sh" ] && bash "$P/scripts/stop.sh" >/dev/null 2>&1
  if [ -n "$DB_PID" ]; then kill "$DB_PID" 2>/dev/null; wait "$DB_PID" 2>/dev/null; fi
  rm -rf "$TMP"
}
trap cleanup EXIT

for port in "$DB_PORT" "$SITE_PORT" "$FPM_PORT"; do
  if lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1; then
    echo "Port $port is busy; cannot run the isolated content test." >&2
    exit 1
  fi
done

snap_real() {
  { find "$ROOT/public" "$ROOT/wp-content" "$ROOT/wp-config.php" "$ROOT/.env.local" -exec stat -f '%N %m %z' {} + 2>/dev/null
    ls -A "$ROOT/public" 2>/dev/null; } | sort | shasum | cut -d' ' -f1
}
REAL_BEFORE=$(snap_real)

echo "Throwaway MariaDB server on 127.0.0.1:$DB_PORT"
mariadb-install-db --no-defaults --datadir="$TMP/data" --auth-root-authentication-method=socket --skip-test-db \
  > "$TMP/install-db.log" 2>&1
mariadbd --no-defaults --datadir="$TMP/data" --socket="$SOCK" --port="$DB_PORT" \
  --bind-address=127.0.0.1 --pid-file="$TMP/mariadb.pid" --log-error="$TMP/mariadb.err" &
DB_PID=$!
for _ in $(seq 1 50); do
  [ -S "$SOCK" ] && mariadb --socket="$SOCK" -e "SELECT 1" >/dev/null 2>&1 && break
  sleep 0.2
done
check "the throwaway server is up" 'mariadb --socket="$SOCK" -e "SELECT 1" >/dev/null 2>&1'
export MAS_DB_ADMIN_SOCKET="$SOCK"

echo "Project copy, services, install"
mkdir -p "$P/wp-content/themes" "$ROOT/.cache/wp-cli"
cp -R "$ROOT/scripts" "$ROOT/config" "$P/"
[ -d "$ROOT/content" ] && cp -R "$ROOT/content" "$P/"
cp "$ROOT/.env.local.example" "$P/"
[ -d "$ROOT/wp-content/themes/maison-aurelia-child" ] && cp -R "$ROOT/wp-content/themes/maison-aurelia-child" "$P/wp-content/themes/"
[ -d "$ROOT/wp-content/mu-plugins" ] && cp -R "$ROOT/wp-content/mu-plugins" "$P/wp-content/"
ln -s "$ROOT/.cache" "$P/.cache"
(cd "$P" && bash scripts/init-env.sh) >/dev/null 2>&1
sed -i '' -e "s/^DB_HOST=.*/DB_HOST=127.0.0.1:$DB_PORT/" -e "s#^SITE_URL=.*#SITE_URL=$ORIGIN#" "$P/.env.local"
sed -i '' -e "s/^MAS_SITE_PORT=8090\$/MAS_SITE_PORT=$SITE_PORT/" -e "s/^MAS_FPM_PORT=9090\$/MAS_FPM_PORT=$FPM_PORT/" \
  "$P/scripts/lib/common.sh"
check "the copy's library uses the test ports and .env.local the throwaway database" \
  'grep -qx "MAS_SITE_PORT=$SITE_PORT" "$P/scripts/lib/common.sh" && [ "$(sed -n "s/^DB_HOST=//p" "$P/.env.local")" = "127.0.0.1:$DB_PORT" ]'
( umask 077; { sed -n 's/^DB_PASSWORD=//p' "$P/.env.local"; sed -n 's/^WP_ADMIN_PASSWORD=//p' "$P/.env.local"; } > "$TMP/secrets" )
no_secret_in() { ! grep -qF -f "$TMP/secrets" "$1" 2>/dev/null; }
ADMIN_USER=$(sed -n 's/^WP_ADMIN_USER=//p' "$P/.env.local")
SITE_NAME=$(sed -n 's/^SITE_TITLE=//p' "$P/.env.local" | sed -e 's/^"//' -e 's/"$//')

wpx() { (cd "$P" && . scripts/lib/common.sh && mas_load_env && mas_wp "$@"); }
ev() { wpx eval "$1" 2>/dev/null; }
http_code() { curl -s -o /dev/null -w '%{http_code}' --noproxy '*' --max-time 15 "$@"; }

if grep -q 'MAS_SITE_PORT' "$P/config/Caddyfile.tpl"; then
  (cd "$P" && bash scripts/start.sh) > "$TMP/start.txt" 2>&1
else
  echo "  ABORT services are not started: the templates still contain fixed ports"
  : > "$TMP/start.txt"
fi
(cd "$P" && bash scripts/install.sh) > "$TMP/install.txt" 2>&1
check "install.sh succeeds in the copy" 'wpx core is-installed >/dev/null 2>&1'
if [ -f "$P/scripts/content.sh" ]; then CONTENT=1; else CONTENT=0; fi

echo "Elementor: experiments, default schemes, kit"
exp_active() { ev 'echo \Elementor\Plugin::$instance->experiments->is_feature_active( "'"$1"'" ) ? "on" : "off";'; }
for e in e_atomic_elements e_opt_in_v4 editor_events e_mcp_revision_snapshots; do
  check "experiment $e is off" '[ "$(exp_active $e)" = off ]'
done
check "the stable experiment container stays on" '[ "$(exp_active container)" = on ]'
check "the stable experiment e_font_icon_svg (no Font Awesome) stays on" '[ "$(exp_active e_font_icon_svg)" = on ]'
check "Elementor's default colour schemes are disabled" '[ "$(wpx option get elementor_disable_color_schemes 2>/dev/null)" = yes ]'
check "Elementor's default font schemes are disabled" '[ "$(wpx option get elementor_disable_typography_schemes 2>/dev/null)" = yes ]'
kit_colors() { ev '$k = \Elementor\Plugin::$instance->kits_manager->get_active_kit(); $c = array(); foreach ( array_merge( (array) $k->get_settings( "system_colors" ), (array) $k->get_settings( "custom_colors" ) ) as $x ) { $c[] = strtoupper( $x["color"] ); } sort( $c ); echo implode( ",", $c );'; }
kit_fonts() { ev '$k = \Elementor\Plugin::$instance->kits_manager->get_active_kit(); $f = array(); foreach ( array_merge( (array) $k->get_settings( "system_typography" ), (array) $k->get_settings( "custom_typography" ) ) as $x ) { $f[] = $x["typography_font_family"] ?? ""; } $f = array_unique( $f ); sort( $f ); echo implode( "|", $f );'; }
check "the kit has exactly the six palette colours as global colours" \
  '[ "$(kit_colors)" = "#2B2A33,#5B4636,#6D4AA8,#D9BE9A,#EDE7F6,#FFFFFF" ]'
check "the kit global fonts are exactly Cormorant Garamond and Inter" '[ "$(kit_fonts)" = "Cormorant Garamond|Inter" ]'
kit_body_h1() { ev '$k = \Elementor\Plugin::$instance->kits_manager->get_active_kit(); echo $k->get_settings( "body_typography_font_family" ), "/", $k->get_settings( "h1_typography_font_family" );'; }
check "the kit body font is Inter and the headings use Cormorant Garamond" '[ "$(kit_body_h1)" = "Inter/Cormorant Garamond" ]'

echo "Content script"
check "scripts/content.sh exists" '[ "$CONTENT" = 1 ]'
for f in home.fr.json home.en.json; do
  check "content/pages/$f is valid Elementor export JSON (content, page_settings, version, title, type)" \
    'python3 -I -c "import json,sys; d=json.load(open(sys.argv[1])); assert all(k in d for k in (\"content\",\"page_settings\",\"version\",\"title\",\"type\")) and d[\"content\"]" "$P/content/pages/$f"'
  check "content/pages/$f uses classic widgets only (containers and widgets, no e-* atomic elements)" \
    'python3 -I -c "
import json,sys
d=json.load(open(sys.argv[1]))
def walk(els):
    for e in els:
        yield e
        yield from walk(e.get(\"elements\",[]))
els=list(walk(d[\"content\"]))
assert els
assert all(e[\"elType\"] in (\"container\",\"widget\") for e in els)
assert not any(str(e.get(\"widgetType\",\"\")).startswith(\"e-\") for e in els)
assert not any(e.get(\"widgetType\")==\"image\" for e in els)
" "$P/content/pages/$f"'
  check "content/pages/$f has no raw hex colour (every colour is a global colour reference)" \
    'python3 -I -c "
import json,re,sys
d=json.load(open(sys.argv[1]))
bad=[]; refs=[]
def walk(o):
    if isinstance(o,dict):
        for k,v in o.items():
            if isinstance(v,str) and re.fullmatch(r\"#[0-9A-Fa-f]{3,8}\",v): bad.append(k)
            if k==\"__globals__\": refs.extend(v.values())
            walk(v)
    elif isinstance(o,list):
        for v in o: walk(v)
walk(d)
assert not bad, bad
assert len(refs)>=15 and all(r.startswith(\"globals/colors?id=\") for r in refs if \"colors\" in r), refs
" "$P/content/pages/$f"'
  check "content/pages/$f takes font families from the kit (no typography_font_family in the widgets)" \
    '! grep -q "typography_font_family" "$P/content/pages/$f"'
  check "content/pages/$f has no photo reference" '! grep -qiE "\.(jpe?g|png|webp|gif|avif)|<img" "$P/content/pages/$f"'
done
run_content() { (cd "$P" && bash scripts/content.sh "$@") > "$TMP/content-out.txt" 2>&1; }
page_id() { wpx post list --post_type=page --name="$1" --lang="$2" --format=ids 2>/dev/null; }
run_content import
RC1=$?
check "content.sh import succeeds" '[ "$RC1" = 0 ]'
if [ "$RC1" != 0 ]; then tail -n 8 "$TMP/content-out.txt" | sed 's/^/    | /'; fi
check "the import output shows no password" 'no_secret_in "$TMP/content-out.txt"'
FR_ID=$(page_id accueil fr); EN_ID=$(page_id home en)
check "the French home page exists (slug accueil, language fr)" '[ -n "$FR_ID" ]'
check "the English home page exists (slug home, language en)" '[ -n "$EN_ID" ]'
check "both are published and built with Elementor" \
  '[ "$(wpx post get "$FR_ID" --field=post_status 2>/dev/null)" = publish ] && [ "$(wpx post get "$EN_ID" --field=post_status 2>/dev/null)" = publish ] && [ "$(wpx post meta get "$FR_ID" _elementor_edit_mode 2>/dev/null)" = builder ] && [ "$(wpx post meta get "$EN_ID" _elementor_edit_mode 2>/dev/null)" = builder ]'
pll_en() { ev 'echo pll_get_post( '"$1"', "en" );'; }
pll_pair() { ev 'echo pll_get_post( '"$1"', "en" ), ",", pll_get_post( '"$2"', "fr" );'; }
check "they are Polylang translations of each other" '[ "$(pll_pair "$FR_ID" "$EN_ID")" = "$EN_ID,$FR_ID" ]'
check "the French page is the front page" '[ "$(wpx option get show_on_front 2>/dev/null)" = page ] && [ "$(wpx option get page_on_front 2>/dev/null)" = "$FR_ID" ]'
check "there are exactly two pages (no duplicate, no sample page)" '[ "$(wpx post list --post_type=page --post_status=any --format=count 2>/dev/null)" = 2 ]'
nav_menus() { ev '$l = get_option( "polylang" )["nav_menus"][ get_option( "stylesheet" ) ]["primary"] ?? array(); ksort( $l ); echo count( array_filter( $l ) ), ":", implode( ",", array_keys( $l ) );'; }
check "the primary menu is assigned per language through Polylang" \
  '[ "$(nav_menus)" = "2:en,fr" ]'
check "the content import left no template in the Elementor library" '[ "$(wpx post list --post_type=elementor_library --meta_key=_elementor_template_type --meta_value=wp-page --format=count 2>/dev/null)" = 0 ]'

echo "Content script: second run, --force, export"
post_sum() { mariadb --socket="$SOCK" --batch --skip-column-names -e "CHECKSUM TABLE maison_aurelia.wp_posts, maison_aurelia.wp_postmeta, maison_aurelia.wp_term_relationships" 2>/dev/null | sort | shasum | cut -d' ' -f1; }
BEFORE=$(post_sum)
run_content import
RC2=$?
check "a second import without --force refuses (non-zero status)" '[ "$RC2" != 0 ] && [ "$CONTENT" = 1 ]'
check "the refusal names --force" 'contains "$TMP/content-out.txt" "--force"'
check "nothing changed (posts, post meta, translations)" '[ -n "$BEFORE" ] && [ "$(post_sum)" = "$BEFORE" ] && [ "$(page_id accueil fr)" = "$FR_ID" ]'
wpx post update "$FR_ID" --post_title="EDITED-IN-THE-EDITOR" >/dev/null 2>&1
run_content import --force
RC3=$?
check "import --force succeeds" '[ "$RC3" = 0 ]'
NEW_FR=$(page_id accueil fr); NEW_EN=$(page_id home en)
check "--force overwrote the manual change (title is Accueil again)" '[ -n "$NEW_FR" ] && [ "$(wpx post get "$NEW_FR" --field=post_title 2>/dev/null)" = Accueil ]'
check "--force left exactly two pages, still linked and still the front page" \
  '[ "$(wpx post list --post_type=page --post_status=any --format=count 2>/dev/null)" = 2 ] && [ "$(pll_en "$NEW_FR")" = "$NEW_EN" ] && [ "$(wpx option get page_on_front 2>/dev/null)" = "$NEW_FR" ]'
FR_ID=$NEW_FR; EN_ID=$NEW_EN
EXPORT_DIR="$TMP/export"
mkdir -p "$EXPORT_DIR/pages"
run_content export --dir "$EXPORT_DIR"
RC4=$?
check "content.sh export succeeds" '[ "$RC4" = 0 ]'
for f in home.fr.json home.en.json; do
  check "export wrote $f, valid JSON in Elementor's format, with as many elements as the source" \
    'python3 -I -c "
import json,sys
def n(els): return sum(1+n(e.get(\"elements\",[])) for e in els)
a=json.load(open(sys.argv[1])); b=json.load(open(sys.argv[2]))
assert all(k in b for k in (\"content\",\"page_settings\",\"version\",\"title\",\"type\"))
assert n(a[\"content\"])==n(b[\"content\"]) and a[\"title\"]==b[\"title\"]
" "$P/content/pages/$f" "$EXPORT_DIR/pages/$f"'
done
cp "$P/content/menus.json" "$EXPORT_DIR/" 2>/dev/null
check "the exported files import again with --force (round trip)" \
  'run_content import --force --dir "$EXPORT_DIR" && [ "$(wpx post list --post_type=page --post_status=any --format=count 2>/dev/null)" = 2 ]'
run_content import --force
FR_ID=$(page_id accueil fr); EN_ID=$(page_id home en)
check "the repository content is imported again (back to the source)" '[ -n "$FR_ID" ] && [ -n "$EN_ID" ]'

echo "Content script: a failed --force import leaves the site as it was"
menu_pages() { ev '$o = array(); foreach ( array( "fr", "en" ) as $l ) { $id = (int) get_theme_mod( "nav_menu_locations" )[ $l === "fr" ? "primary" : "primary___en" ]; foreach ( (array) wp_get_nav_menu_items( $id ) as $i ) { $o[] = $l . ":" . $i->object_id; } } echo implode( ",", $o );'; }
FLAG="$TMP/fail-second-page-insert"
cat > "$P/wp-content/mu-plugins/zz-test-fail-import.php" <<PHP
<?php
// Test-only (exists only in the throwaway copy): while the flag file exists, the second page insert fails.
add_filter( 'wp_insert_post_empty_content', function ( \$empty, \$postarr ) {
	static \$n = 0;
	if ( file_exists( '$FLAG' ) && isset( \$postarr['post_type'] ) && 'page' === \$postarr['post_type'] && ++\$n >= 2 ) {
		return true;
	}
	return \$empty;
}, 10, 2 );
PHP
SUM_OK=$(post_sum); MENUS_OK=$(menu_pages); NAV_OK=$(nav_menus)
touch "$FLAG"
run_content import --force
RC5=$?
rm -f "$FLAG"
check "an injected failure of the second page import makes import --force fail" '[ "$RC5" != 0 ]'
check "the error says the existing pages, front page and menus were not changed" 'contains "$TMP/content-out.txt" "not changed"'
check "the old pages are still there under the same IDs" '[ "$(page_id accueil fr)" = "$FR_ID" ] && [ "$(page_id home en)" = "$EN_ID" ] && [ "$(wpx post list --post_type=page --post_status=any --format=count 2>/dev/null)" = 2 ]'
check "page_on_front still points to the old French page, and the translations are linked" \
  '[ "$(wpx option get page_on_front 2>/dev/null)" = "$FR_ID" ] && [ "$(pll_pair "$FR_ID" "$EN_ID")" = "$EN_ID,$FR_ID" ]'
check "the menus are unchanged and still lead to the old pages ($MENUS_OK)" '[ -n "$MENUS_OK" ] && [ "$(menu_pages)" = "$MENUS_OK" ] && [ "$(nav_menus)" = "$NAV_OK" ]'
check "no page was left half-imported (posts, post meta and term relationships are byte-for-byte as before)" '[ "$(post_sum)" = "$SUM_OK" ]'
check "the site still serves the old front page and the English page (200)" '[ "$(http_code "$ORIGIN/")" = 200 ] && [ "$(http_code "$ORIGIN/en/")" = 200 ]'
run_content import --force
check "the same --force import succeeds once the failure is gone" '[ "$?" = 0 ]'
FR_ID=$(page_id accueil fr); EN_ID=$(page_id home en)
check "after it the front page, translations and menus point to the new pages" \
  '[ -n "$FR_ID" ] && [ "$(wpx option get page_on_front 2>/dev/null)" = "$FR_ID" ] && [ "$(pll_pair "$FR_ID" "$EN_ID")" = "$EN_ID,$FR_ID" ] && [ "$(menu_pages)" = "fr:$FR_ID,en:$EN_ID" ]'

echo "Rendered pages"
python3 -I "$ROOT/tests/helpers/check_pages.py" "$ORIGIN" "$SITE_NAME" > "$TMP/pages.txt" 2>&1
tally "$TMP/pages.txt"
check "the page checker produced its checks (at least 50)" '[ "$(grep -c "^PASS \|^FAIL " "$TMP/pages.txt")" -ge 50 ]'

echo "No external requests"
for pair in "/:fr" "/en/:en"; do
  path=${pair%%:*}; name=${pair##*:}
  python3 -I "$ROOT/tests/helpers/external_refs.py" "$ORIGIN$path" "$ORIGIN" > "$TMP/ext-$name.txt" 2>&1
  RC_EXT=$?
  check "$path: every load reference points to $ORIGIN only" '[ "$RC_EXT" = 0 ]'
  [ "$RC_EXT" != 0 ] && sed 's/^/    | /' "$TMP/ext-$name.txt" | head -n 10
  CSS=$(sed -n 's/^REFS=[0-9]* CSS=\([0-9]*\) .*/\1/p' "$TMP/ext-$name.txt")
  check "$path: the Elementor and theme stylesheets were followed (CSS files: ${CSS:-0} >= 4)" '[ "${CSS:-0}" -ge 4 ]'
done

echo "Browser: contrast, 375 px and 1440 px, keyboard focus (headless Chromium, axe-core)"
check "Playwright and axe-core are installed (run: npm install)" '[ -d "$ROOT/node_modules/playwright" ] && [ -d "$ROOT/node_modules/@axe-core/playwright" ]'
prepare_shots_dir "$SHOTS_DIR"
(cd "$ROOT" && node tests/helpers/browser-checks.mjs public "$ORIGIN" "$SHOTS_DIR") > "$TMP/browser.txt" 2>&1
tally "$TMP/browser.txt"
check "the browser script takes each screenshot once, in the clean state before the keyboard check (no later overwrite)" \
  '[ "$(grep -c "page.screenshot" "$ROOT/tests/helpers/browser-checks.mjs")" = 1 ]'
for s in fr-375 fr-1440 en-375 en-1440; do
  check "screenshot $s.png saved" '[ "$(head -c 4 "$SHOTS_DIR/$s.png" 2>/dev/null | tail -c 3)" = PNG ]'
done

echo "Browser: the Elementor editor opens both home pages"
if [ -n "$FR_ID" ] && [ -n "$EN_ID" ]; then
  (cd "$ROOT" && sed -n 's/^WP_ADMIN_PASSWORD=//p' "$P/.env.local" | node tests/helpers/browser-checks.mjs editor "$ORIGIN" "$ADMIN_USER" "$FR_ID" "$EN_ID") > "$TMP/editor.txt" 2>&1
else
  echo "FAIL the home pages do not exist, so the editor cannot be opened" > "$TMP/editor.txt"
fi
tally "$TMP/editor.txt"
check "no password appears in any output of this test" 'no_secret_in "$TMP/editor.txt" && no_secret_in "$TMP/browser.txt" && no_secret_in "$TMP/content-out.txt" && no_secret_in "$TMP/pages.txt"'

echo "Test hygiene (no local paths, no deletion outside our own temp dir)"
mkdir -p "$TMP/pre-existing-shots" && : > "$TMP/pre-existing-shots/sentinel.txt"
prepare_shots_dir "$TMP/pre-existing-shots"; prepare_shots_dir "$TMP/new/nested/shots"
check "a sentinel file in a pre-existing screenshot directory survives, and a missing one is created" \
  '[ -f "$TMP/pre-existing-shots/sentinel.txt" ] && [ -d "$TMP/new/nested/shots" ]'
check "the suite never runs rm on the screenshot directory" '! grep -nE "rm +-[a-zA-Z]+ +.*SHOTS_DIR" "$ROOT/tests/content-isolated.test.sh" | grep -v "^[0-9]*: *#" | grep -q .'
check "no session-specific temp path in any committed or committable file" \
  '! (cd "$ROOT" && git ls-files -co --exclude-standard -z | xargs -0 grep -IlE "claude-5""01|scratch""pad" 2>/dev/null | grep -q .)'

echo "Documentation and isolation"
check "the README says a native speaker must check the French texts" 'grep -qi "native" "$ROOT/README.md" && grep -qi "french" "$ROOT/README.md"'
check "the working site and the real .env.local were not touched" '[ "$(snap_real)" = "$REAL_BEFORE" ]'

echo
echo "$PASS passed, $FAIL failed ($(( $(date +%s) - START_TIME )) seconds)"
[ "$FAIL" -eq 0 ]
