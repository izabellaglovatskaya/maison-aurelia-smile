#!/usr/bin/env bash
# Phase 3a: install.sh, then scripts/content.sh, in a throwaway project copy; then the rendered pages are
# checked (HTML facts, forbidden claims, external requests) and in headless Chromium (contrast with axe-core,
# 375 px and 1440 px, keyboard focus, the Elementor editor). Everything is separate from the working site
# (CLAUDE.md rule 9): own MariaDB (127.0.0.1:33308), own Caddy (8091) and PHP-FPM (9091), own .env.local with
# random passwords, all removed on exit. Shared on purpose: the Mailpit on 127.0.0.1:1025/8025 (only the booking-form
# submissions of Phase 4a send mail; every test mail carries a unique random marker, and only messages found by that
# marker are ever read or deleted, also in the exit trap), and the git-ignored .cache/ and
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
# Mailpit is shared: the booking-form tests only search for, read and delete messages that contain this marker.
MAIL_MARK="mas-test-$(LC_ALL=C tr -dc 'a-z0-9' < /dev/urandom | head -c 16)"
MAILPIT="http://127.0.0.1:8025"
mail_delete() {
  curl -s -o /dev/null --noproxy '*' --max-time 5 -X DELETE -H "Host: 127.0.0.1:8025" \
    "$MAILPIT/api/v1/search?query=%22$MAIL_MARK%22" 2>/dev/null
}
mail_count() {
  curl -s --noproxy '*' --max-time 5 -H "Host: 127.0.0.1:8025" "$MAILPIT/api/v1/search?query=%22$MAIL_MARK%22" 2>/dev/null \
    | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["messages_count"])' 2>/dev/null
}
cleanup() {
  mail_delete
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
# Phase 4b: the form key (FORM_HMAC_KEY, 64 hex characters) is a secret too: it must never show up in any output.
( umask 077; { sed -n 's/^DB_PASSWORD=//p' "$P/.env.local"; sed -n 's/^WP_ADMIN_PASSWORD=//p' "$P/.env.local"; sed -n 's/^FORM_HMAC_KEY=//p' "$P/.env.local"; } > "$TMP/secrets" )
check "the copy's .env.local has a FORM_HMAC_KEY of 64 lowercase hex characters and the secrets file holds three secrets (mode 600)" \
  '[ "$(grep -cE "^FORM_HMAC_KEY=[a-f0-9]{64}$" "$P/.env.local")" = 1 ] && [ "$(wc -l < "$TMP/secrets" | tr -d " ")" = 3 ] && [ "$(stat -f %Lp "$TMP/secrets")" = 600 ]'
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
wpx plugin is-active elementor >/dev/null 2>&1 || { echo "    | install output (tail):"; tail -n 12 "$TMP/install.txt" | sed 's/^/    | /'; }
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
  '[ "$(kit_colors)" = "#2B2A33,#4A3277,#6D4AA8,#EDE7F6,#F5F1FA,#FFFFFF" ]'
check "the kit global fonts are exactly Cormorant Garamond and Inter" '[ "$(kit_fonts)" = "Cormorant Garamond|Inter" ]'
kit_body_h1() { ev '$k = \Elementor\Plugin::$instance->kits_manager->get_active_kit(); echo $k->get_settings( "body_typography_font_family" ), "/", $k->get_settings( "h1_typography_font_family" );'; }
check "the kit body font is Inter and the headings use Cormorant Garamond" '[ "$(kit_body_h1)" = "Inter/Cormorant Garamond" ]'

echo "Content script"
check "scripts/content.sh exists" '[ "$CONTENT" = 1 ]'
PAGE_FILES="home.fr.json home.en.json services.fr.json services.en.json about.fr.json about.en.json contact.fr.json contact.en.json privacy.fr.json privacy.en.json"
for f in $PAGE_FILES; do
  check "content/pages/$f is valid Elementor export JSON (content, page_settings, version, title, type)" \
    'python3 -I -c "import json,sys; d=json.load(open(sys.argv[1])); assert all(k in d for k in (\"content\",\"page_settings\",\"version\",\"title\",\"type\")) and d[\"content\"]" "$P/content/pages/$f"'
  # Image widgets are allowed since Phase 3b-1; tests/helpers/check_media.py checks that each names a photo of content/media.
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
assert len(refs)>=(15 if sys.argv[1].endswith(\"/home.fr.json\") or sys.argv[1].endswith(\"/home.en.json\") else 3) and all(r.startswith(\"globals/colors?id=\") for r in refs if \"colors\" in r), refs
" "$P/content/pages/$f"'
  check "content/pages/$f takes font families from the kit (no typography_font_family in the widgets)" \
    '! grep -q "typography_font_family" "$P/content/pages/$f"'
  check "content/pages/$f has no photo reference" '! grep -qiE "\.(jpe?g|png|webp|gif|avif)|<img" "$P/content/pages/$f"'
done
echo "Photos: files, media.json, CREDITS.md, Polylang setting, hero markup in the page JSON"
check "the project copy has content/media with media.json and the nine WebP files" \
  '[ -f "$P/content/media/media.json" ] && [ "$(ls "$P"/content/media/*.webp 2>/dev/null | wc -l | tr -d " ")" = 9 ]'
python3 -I "$ROOT/tests/helpers/check_media.py" "$ROOT" > "$TMP/media-static.txt" 2>&1
tally "$TMP/media-static.txt"
check "the media checker produced its checks (at least 50)" '[ "$(grep -c "^PASS \|^FAIL " "$TMP/media-static.txt")" -ge 50 ]'
# Phase 4a: the form files, the contact and privacy JSON, the README sentence (tests/helpers/check_forms.py, static).
echo "Booking form files, contact and privacy JSON, README (static)"
python3 -I -B "$ROOT/tests/helpers/check_forms.py" "$ROOT" > "$TMP/forms-static.txt" 2>&1
tally "$TMP/forms-static.txt"
# Exact since Phase 4b: 88 checks before Phase 4b + 27 new (spam messages 2, privacy wording 4, README 8, theme code and style 10,
# self-tests 3) = 115; R99 added 2 (the acceptance tag before the consent text, per form) = 117. Counted by
# running the checker on the repository (it is static): python3 -I -B tests/helpers/check_forms.py . | grep -c "^PASS \|^FAIL "
check "the forms checker produced exactly 117 checks" '[ "$(grep -c "^PASS \|^FAIL " "$TMP/forms-static.txt")" -eq 117 ]'
run_content() { (cd "$P" && bash scripts/content.sh "$@") > "$TMP/content-out.txt" 2>&1; }
page_id() { wpx post list --post_type=page --name="$1" --lang="$2" --format=ids 2>/dev/null; }
# The ten pages (Phase 3b-3): slug and language of each. load_ids sets one variable per page and ALL_IDS.
load_ids() {
  FR_ID=$(page_id accueil fr); EN_ID=$(page_id home en)
  SOINS_ID=$(page_id soins fr); SERVICES_ID=$(page_id services en)
  LACL_ID=$(page_id la-clinique fr); ABOUT_ID=$(page_id about en)
  CONTACT_FR_ID=$(page_id contact fr); CONTACT_EN_ID=$(page_id contact-us en)
  PRIV_FR_ID=$(page_id confidentialite fr); PRIV_EN_ID=$(page_id privacy en)
  ALL_IDS="$FR_ID,$EN_ID,$SOINS_ID,$SERVICES_ID,$LACL_ID,$ABOUT_ID,$CONTACT_FR_ID,$CONTACT_EN_ID,$PRIV_FR_ID,$PRIV_EN_ID"
}
all_ids_found() { [ -n "$FR_ID" ] && [ -n "$EN_ID" ] && [ -n "$SOINS_ID" ] && [ -n "$SERVICES_ID" ] && [ -n "$LACL_ID" ] && [ -n "$ABOUT_ID" ] && [ -n "$CONTACT_FR_ID" ] && [ -n "$CONTACT_EN_ID" ] && [ -n "$PRIV_FR_ID" ] && [ -n "$PRIV_EN_ID" ]; }
menu_pages() { ev '$o = array(); foreach ( array( "fr", "en" ) as $l ) { $id = (int) get_theme_mod( "nav_menu_locations" )[ $l === "fr" ? "primary" : "primary___en" ]; foreach ( (array) wp_get_nav_menu_items( $id ) as $i ) { $o[] = $l . ":" . $i->object_id; } } echo implode( ",", $o );'; }
menu_labels() { ev '$o = array(); foreach ( array( "fr", "en" ) as $l ) { $id = (int) get_theme_mod( "nav_menu_locations" )[ $l === "fr" ? "primary" : "primary___en" ]; foreach ( (array) wp_get_nav_menu_items( $id ) as $i ) { $o[] = $l . ":" . $i->title; } } echo implode( ",", $o );'; }
expected_menu_pages() { echo "fr:$FR_ID,fr:$SOINS_ID,fr:$LACL_ID,fr:$CONTACT_FR_ID,en:$EN_ID,en:$SERVICES_ID,en:$ABOUT_ID,en:$CONTACT_EN_ID"; }
run_content import
RC1=$?
check "content.sh import succeeds" '[ "$RC1" = 0 ]'
if [ "$RC1" != 0 ]; then tail -n 8 "$TMP/content-out.txt" | sed 's/^/    | /'; fi
check "the import output shows no password" 'no_secret_in "$TMP/content-out.txt"'
load_ids
form_ids() { wpx post list --post_type=wpcf7_contact_form --post_status=any --meta_key=_mas_form_key --meta_value="$1" --format=ids 2>/dev/null; }
FORM_FR_FIRST=$(form_ids booking.fr); FORM_EN_FIRST=$(form_ids booking.en)
check "the French home page exists (slug accueil, language fr)" '[ -n "$FR_ID" ]'
check "the English home page exists (slug home, language en)" '[ -n "$EN_ID" ]'
check "both are published and built with Elementor" \
  '[ "$(wpx post get "$FR_ID" --field=post_status 2>/dev/null)" = publish ] && [ "$(wpx post get "$EN_ID" --field=post_status 2>/dev/null)" = publish ] && [ "$(wpx post meta get "$FR_ID" _elementor_edit_mode 2>/dev/null)" = builder ] && [ "$(wpx post meta get "$EN_ID" _elementor_edit_mode 2>/dev/null)" = builder ]'
pll_en() { ev 'echo pll_get_post( '"$1"', "en" );'; }
pll_pair() { ev 'echo pll_get_post( '"$1"', "en" ), ",", pll_get_post( '"$2"', "fr" );'; }
check "they are Polylang translations of each other" '[ "$(pll_pair "$FR_ID" "$EN_ID")" = "$EN_ID,$FR_ID" ]'
check "the French page is the front page" '[ "$(wpx option get show_on_front 2>/dev/null)" = page ] && [ "$(wpx option get page_on_front 2>/dev/null)" = "$FR_ID" ]'
page_count() { wpx post list --post_type=page --post_status=any --format=count 2>/dev/null; }
check "there are exactly ten pages (5 French + 5 English, no duplicate, no sample page)" '[ "$(page_count)" = 10 ]'
check "all ten pages exist under the agreed slugs (accueil, soins, la-clinique, contact, confidentialite / home, services, about, contact-us, privacy)" 'all_ids_found'
check "all ten pages are published and built with Elementor" \
  '( for id in ${ALL_IDS//,/ }; do [ "$(wpx post get "$id" --field=post_status 2>/dev/null)" = publish ] && [ "$(wpx post meta get "$id" _elementor_edit_mode 2>/dev/null)" = builder ] || exit 1; done )'
check "each French page is the Polylang translation of its English page (soins/services, la-clinique/about, contact/contact-us, confidentialite/privacy)" \
  '[ "$(pll_pair "$SOINS_ID" "$SERVICES_ID")" = "$SERVICES_ID,$SOINS_ID" ] && [ "$(pll_pair "$LACL_ID" "$ABOUT_ID")" = "$ABOUT_ID,$LACL_ID" ] && [ "$(pll_pair "$CONTACT_FR_ID" "$CONTACT_EN_ID")" = "$CONTACT_EN_ID,$CONTACT_FR_ID" ] && [ "$(pll_pair "$PRIV_FR_ID" "$PRIV_EN_ID")" = "$PRIV_EN_ID,$PRIV_FR_ID" ]'
check "the front page is still the French home page (the English home is not the front page)" '[ "$(wpx option get page_on_front 2>/dev/null)" = "$FR_ID" ] && [ "$(wpx option get page_on_front 2>/dev/null)" != "$EN_ID" ]'
check "each primary menu has four items, in the agreed order, leading to the right pages" '[ "$(menu_pages)" = "$(expected_menu_pages)" ]'
check "no menu item leads to a privacy page (menus stay at four items each)" \
  '[ -n "$PRIV_FR_ID" ] && ! menu_pages | tr "," "\n" | grep -qE "^(fr:$PRIV_FR_ID|en:$PRIV_EN_ID)$" && [ "$(menu_pages | tr "," "\n" | grep -c .)" = 8 ]'
check "the menu labels are Accueil, Soins, La clinique, Contact / Home, Services, About, Contact" \
  '[ "$(menu_labels)" = "fr:Accueil,fr:Soins,fr:La clinique,fr:Contact,en:Home,en:Services,en:About,en:Contact" ]'
nav_menus() { ev '$l = get_option( "polylang" )["nav_menus"][ get_option( "stylesheet" ) ]["primary"] ?? array(); ksort( $l ); echo count( array_filter( $l ) ), ":", implode( ",", array_keys( $l ) );'; }
check "the primary menu is assigned per language through Polylang" \
  '[ "$(nav_menus)" = "2:en,fr" ]'
check "the content import left no template in the Elementor library" '[ "$(wpx post list --post_type=elementor_library --meta_key=_elementor_template_type --meta_value=wp-page --format=count 2>/dev/null)" = 0 ]'

echo "Content script: photos in the media library"
MEDIA_JSON="$P/content/media/media.json"
att_count() { mariadb --socket="$SOCK" --batch --skip-column-names -e "SELECT COUNT(*) FROM maison_aurelia.wp_posts WHERE post_type='attachment'" 2>/dev/null; }
att_ids() { mariadb --socket="$SOCK" --batch --skip-column-names -e "SELECT ID FROM maison_aurelia.wp_posts WHERE post_type='attachment' ORDER BY ID" 2>/dev/null | tr '\n' ','; }
# media_report: one line per media key with the facts of its French and English attachment ("KEY ok" or "KEY problem").
media_report() { ev '$m = json_decode( file_get_contents( "'"$MEDIA_JSON"'" ), true ); foreach ( $m as $k => $e ) { $r = "ok"; $q = get_posts( array( "post_type" => "attachment", "post_status" => "any", "numberposts" => -1, "lang" => "fr", "meta_key" => "_mas_media_key", "meta_value" => $k, "fields" => "ids" ) ); if ( count( $q ) !== 1 ) { echo $k, " fr-count-", count( $q ), "\n"; continue; } $fr = $q[0]; $en = pll_get_post( $fr, "en" ); if ( ! $en || $en == $fr ) { echo $k, " no-en-translation\n"; continue; } if ( pll_get_post_language( $fr ) !== "fr" || pll_get_post_language( $en ) !== "en" ) { $r = "language"; } elseif ( pll_get_post( $en, "fr" ) != $fr ) { $r = "not-linked-back"; } elseif ( get_post_meta( $fr, "_wp_attachment_image_alt", true ) !== $e["alt"]["fr"] ) { $r = "alt-fr"; } elseif ( get_post_meta( $en, "_wp_attachment_image_alt", true ) !== $e["alt"]["en"] ) { $r = "alt-en"; } elseif ( get_post_meta( $fr, "_mas_media_sha1", true ) !== sha1_file( dirname( "'"$MEDIA_JSON"'" ) . "/" . $e["file"] ) ) { $r = "sha1"; } elseif ( substr( (string) get_post_meta( $fr, "_wp_attached_file", true ), -5 ) !== ".webp" ) { $r = "not-webp"; } echo $k, " ", $r, "\n"; }'; }
media_ok() { local n; n=$(media_report | grep -c ' ok$'); [ "$n" = 9 ]; }
check "after the import the media library holds 18 attachments (9 French + 9 English)" '[ "$(att_count)" = 18 ]'
check "each of the nine keys has a French attachment (meta _mas_media_key, sha1 stored) linked to its English translation, with the alt text of each language from media.json" 'media_ok'
if ! media_ok; then media_report | grep -v ' ok$' | head -n 5 | sed 's/^/    | /'; fi
check "WordPress generated WebP sub-sizes for a photo (a file named *-768x*.webp or *-300x*.webp exists in uploads)" \
  '[ -n "$(find "$P/wp-content/uploads" \( -name "*-768x*.webp" -o -name "*-300x*.webp" \) 2>/dev/null | head -n 1)" ]'
check "Polylang media_support is on in the database" '[ "$(ev "echo get_option( \"polylang\" )[\"media_support\"] ? \"on\" : \"off\";")" = on ]'

echo "Content script: second run, --force, export"
post_sum() { mariadb --socket="$SOCK" --batch --skip-column-names -e "CHECKSUM TABLE maison_aurelia.wp_posts, maison_aurelia.wp_postmeta, maison_aurelia.wp_term_relationships" 2>/dev/null | sort | shasum | cut -d' ' -f1; }
BEFORE=$(post_sum)
run_content import
RC2=$?
check "a second import without --force refuses (non-zero status)" '[ "$RC2" != 0 ] && [ "$CONTENT" = 1 ]'
check "the refusal names --force" 'contains "$TMP/content-out.txt" "--force"'
check "nothing changed (posts, post meta, translations)" '[ -n "$BEFORE" ] && [ "$(post_sum)" = "$BEFORE" ] && [ "$(page_id accueil fr)" = "$FR_ID" ]'
IDS_BEFORE=$(att_ids)
wpx post update "$FR_ID" --post_title="EDITED-IN-THE-EDITOR" >/dev/null 2>&1
run_content import --force
RC3=$?
check "import --force succeeds" '[ "$RC3" = 0 ]'
NEW_FR=$(page_id accueil fr); NEW_EN=$(page_id home en)
check "--force overwrote the manual change (title is Accueil again)" '[ -n "$NEW_FR" ] && [ "$(wpx post get "$NEW_FR" --field=post_title 2>/dev/null)" = Accueil ]'
check "--force left exactly ten pages, every French page still linked to its English page, and still the front page" \
  '[ "$(page_count)" = 10 ] && [ "$(pll_en "$NEW_FR")" = "$NEW_EN" ] && [ "$(wpx option get page_on_front 2>/dev/null)" = "$NEW_FR" ] && [ "$(pll_en "$(page_id soins fr)")" = "$(page_id services en)" ] && [ "$(pll_en "$(page_id la-clinique fr)")" = "$(page_id about en)" ] && [ "$(pll_en "$(page_id contact fr)")" = "$(page_id contact-us en)" ] && [ "$(pll_en "$(page_id confidentialite fr)")" = "$(page_id privacy en)" ]'
check "import --force reused the photos: still 18 attachments, the same ids, no duplicate" '[ "$(att_count)" = 18 ] && [ "$(att_ids)" = "$IDS_BEFORE" ] && media_ok'
# A changed file under an existing key: the import must fail before it changes anything (a copy of content/, never the real one).
BAD_DIR="$TMP/content-bad"
cp -R "$P/content" "$BAD_DIR"
cp "$BAD_DIR/media/clinic-reception.webp" "$BAD_DIR/media/care-dental-instruments.webp"
BEFORE_BAD=$(post_sum); IDS_BAD_BEFORE=$(att_ids)
run_content import --force --dir "$BAD_DIR"
RC_BAD=$?
check "an import whose media file differs from the attachment of its key fails (non-zero status)" '[ "$RC_BAD" != 0 ]'
check "the failure names the media key" 'contains "$TMP/content-out.txt" "care-dental-instruments"'
check "the failed import changed nothing (posts, post meta, translations, attachments)" '[ -n "$BEFORE_BAD" ] && [ "$(post_sum)" = "$BEFORE_BAD" ] && [ "$(att_ids)" = "$IDS_BAD_BEFORE" ] && [ "$(att_count)" = 18 ]'
check "the failed import output shows no password" 'no_secret_in "$TMP/content-out.txt"'
# Polylang media support off: content.php refuses with a clear message.
ev '$o = get_option( "polylang" ); $o["media_support"] = 0; update_option( "polylang", $o );' >/dev/null
BEFORE_OFF=$(post_sum)
run_content import --force
RC_OFF=$?
ev '$o = get_option( "polylang" ); $o["media_support"] = 1; update_option( "polylang", $o );' >/dev/null
check "with Polylang media_support off the import refuses (non-zero status) and says why" '[ "$RC_OFF" != 0 ] && contains "$TMP/content-out.txt" "media_support"'
check "the refusal changed nothing" '[ "$(post_sum)" = "$BEFORE_OFF" ]'
# A page import that fails after the photo step: the attachments made by that run go again, a reused file stays.
echo "Content script: photos are rolled back when a page import fails"
ROLL_DIR="$TMP/content-rollback"
cp -R "$P/content" "$ROLL_DIR"
python3 -I -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p, encoding="utf-8")); d["type"]="section"; json.dump(d, open(p, "w", encoding="utf-8"), ensure_ascii=False)' "$ROLL_DIR/pages/home.en.json"
cp "$ROLL_DIR/media/clinic-reception.webp" "$ROLL_DIR/media/rollback-test.webp"
python3 -I -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p, encoding="utf-8")); e=dict(d["clinic-reception"]); e["file"]="rollback-test.webp"; d["rollback-test"]=e; json.dump(d, open(p, "w", encoding="utf-8"), ensure_ascii=False)' "$ROLL_DIR/media/media.json"
# The English translation of an existing French photo is removed first, so the failing run creates it again.
EN_ATT=$(ev '$q = get_posts( array( "post_type" => "attachment", "post_status" => "any", "numberposts" => 1, "fields" => "ids", "lang" => "fr", "meta_key" => "_mas_media_key", "meta_value" => "clinic-reception" ) ); echo $q ? pll_get_post( $q[0], "en" ) : "";')
FR_FILE=$(ev 'echo get_attached_file( pll_get_post( (int) "'"$EN_ATT"'", "fr" ) );')
ev 'wp_delete_attachment( (int) "'"$EN_ATT"'", true );' >/dev/null
check "deleting the English translation of a photo keeps the file the French photo shares" '[ -n "$EN_ATT" ] && [ -f "$FR_FILE" ] && [ "$(att_count)" = 17 ]'
IDS_ROLL=$(att_ids)
run_content import --force --dir "$ROLL_DIR"
RC_ROLL=$?
check "a page file of the wrong type makes the import fail after the photo step (non-zero status)" '[ "$RC_ROLL" != 0 ]'
check "the failed import removed every photo attachment it had created (same attachment ids as before)" '[ "$(att_ids)" = "$IDS_ROLL" ]'
check "the file of the reused French photo is still in uploads after the rollback" '[ -f "$FR_FILE" ]'
check "no file of the new photo key is left in uploads" '[ -z "$(find "$P/wp-content/uploads" -name "rollback-test*" 2>/dev/null | head -n 1)" ]'
run_content import --force
RC_REP=$?
check "a normal import afterwards brings the English photo back (18 attachments, every pair linked)" '[ "$RC_REP" = 0 ] && [ "$(att_count)" = 18 ] && media_ok'
NEW_FR=$(page_id accueil fr); NEW_EN=$(page_id home en)
FR_ID=$NEW_FR; EN_ID=$NEW_EN

echo "Booking forms (Phase 4a): created by the import, updated in place, never duplicated"
form_count() { wpx post list --post_type=wpcf7_contact_form --post_status=any --format=count 2>/dev/null; }
keyed_count() { wpx post list --post_type=wpcf7_contact_form --post_status=any --meta_key=_mas_form_key --format=count 2>/dev/null; }
# The CF7 default form ("Contact form 1", made when the plugin is activated) has no _mas_form_key: one line of its facts.
default_form_state() { ev '$q = get_posts( array( "post_type" => "wpcf7_contact_form", "post_status" => "any", "numberposts" => -1, "meta_query" => array( array( "key" => "_mas_form_key", "compare" => "NOT EXISTS" ) ) ) ); foreach ( $q as $p ) { echo $p->ID, "|", $p->post_title, "|", $p->post_modified_gmt, "|", md5( (string) get_post_meta( $p->ID, "_form", true ) ), "|", md5( serialize( get_post_meta( $p->ID, "_mail", true ) ) ), "\n"; }'; }
# form_matches ID LANG: "ok", or the names of the fields where the stored form differs from content/forms/booking.LANG.json.
form_matches() { ev '$f = json_decode( (string) @file_get_contents( "'"$P"'/content/forms/booking.'"$2"'.json" ), true ); $c = WPCF7_ContactForm::get_instance( (int) "'"$1"'" ); if ( ! $c || ! is_array( $f ) ) { echo "missing"; return; } $n = function ( $s ) { return trim( str_replace( "\r\n", "\n", (string) $s ) ); }; $bad = array(); if ( $c->title() !== $f["title"] ) { $bad[] = "title"; } if ( $n( $c->prop( "form" ) ) !== $n( $f["form"] ) ) { $bad[] = "form"; } $m = $c->prop( "mail" ); foreach ( array( "subject", "sender", "recipient", "body", "additional_headers" ) as $k ) { if ( $n( $m[ $k ] ?? "" ) !== $n( $f["mail"][ $k ] ?? "" ) ) { $bad[] = "mail." . $k; } } if ( ! empty( $m["use_html"] ) ) { $bad[] = "use_html"; } $ms = $c->prop( "messages" ); foreach ( (array) $f["messages"] as $k => $v ) { if ( ( $ms[ $k ] ?? null ) !== $v ) { $bad[] = "messages." . $k; } } echo $bad ? implode( ",", $bad ) : "ok";'; }
FORM_FR=$(form_ids booking.fr); FORM_EN=$(form_ids booking.en)
is_id() { [[ $1 =~ ^[0-9]+$ ]]; }
check "the import made exactly 2 forms with _mas_form_key booking.fr and booking.en (one each, different IDs)" \
  'is_id "$FORM_FR" && is_id "$FORM_EN" && [ "$FORM_FR" != "$FORM_EN" ] && [ "$(keyed_count)" = 2 ]'
check "the CF7 default form Contact form 1 is still there, alone without a key (3 forms in all)" \
  '[ "$(form_count)" = 3 ] && [ "$(default_form_state | grep -c .)" = 1 ] && default_form_state | grep -q "|Contact form 1|"'
check "the form IDs are the ones the first import made, though several --force imports ran since (updated in place)" \
  '[ "$FORM_FR" = "$FORM_FR_FIRST" ] && [ "$FORM_EN" = "$FORM_EN_FIRST" ] && is_id "$FORM_FR"'
check "the stored French form equals content/forms/booking.fr.json (title, form, mail, messages, plain text)" '[ "$(form_matches "$FORM_FR" fr)" = ok ]'
check "the stored English form equals content/forms/booking.en.json (title, form, mail, messages, plain text)" '[ "$(form_matches "$FORM_EN" en)" = ok ]'
DEFAULT_STATE=$(default_form_state)
run_content import
RC_F1=$?
check "an import without --force still refuses, and the two forms keep their IDs (no duplicate, 3 forms)" \
  '[ "$RC_F1" != 0 ] && [ "$(form_ids booking.fr)" = "$FORM_FR" ] && [ "$(form_ids booking.en)" = "$FORM_EN" ] && [ "$(form_count)" = 3 ] && [ "$(keyed_count)" = 2 ]'
wpx post update "$FORM_FR" --post_title="EDITED-FORM" >/dev/null 2>&1
wpx post meta update "$FORM_EN" _form "<p>EDITED</p>" >/dev/null 2>&1
run_content import --force
RC_F2=$?
check "import --force succeeds again" '[ "$RC_F2" = 0 ]'
check "import --force updated the forms in place: same IDs, still 3 forms, no duplicate" \
  '[ "$(form_ids booking.fr)" = "$FORM_FR" ] && [ "$(form_ids booking.en)" = "$FORM_EN" ] && [ "$(form_count)" = 3 ] && [ "$(keyed_count)" = 2 ]'
check "...and put back what the files say (the manual edits of the title and of the form are gone)" \
  '[ "$(form_matches "$FORM_FR" fr)" = ok ] && [ "$(form_matches "$FORM_EN" en)" = ok ]'
check "...and left the CF7 default form untouched (ID, title, modified time, form, mail)" '[ -n "$DEFAULT_STATE" ] && [ "$(default_form_state)" = "$DEFAULT_STATE" ]'
check "the import output shows no password" 'no_secret_in "$TMP/content-out.txt"'
load_ids

echo "Content script: bad input and unreadable files give a clean error and change nothing"
# edit_json FILE PYTHON-STATEMENT-ON-d: load FILE as d, run the statement, write it back.
edit_json() { python3 -I -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p, encoding="utf-8")); exec(sys.argv[2]); json.dump(d, open(p, "w", encoding="utf-8"), ensure_ascii=False)' "$1" "$2"; }
no_crash_in() { ! grep -qE "TypeError|Fatal error|Uncaught|Warning" "$1" 2>/dev/null; }
# R63: a photo file that cannot be read leaves no temporary file behind.
UNR_DIR="$TMP/content-unreadable"
cp -R "$P/content" "$UNR_DIR"
cp "$UNR_DIR/media/clinic-reception.webp" "$UNR_DIR/media/unreadable-test.webp"
edit_json "$UNR_DIR/media/media.json" 'e=dict(d["clinic-reception"]); e["file"]="unreadable-test.webp"; d["unreadable-test"]=e'
chmod 000 "$UNR_DIR/media/unreadable-test.webp"
WP_TMP=$(ev 'echo get_temp_dir();')
# Leftovers of earlier runs of this test (the temp dir may be shared, e.g. /var/tmp) would give a false failure.
[ -n "$WP_TMP" ] && find "$WP_TMP" -maxdepth 1 -type f -name "unreadable-test*" -delete 2>/dev/null
IDS_UNR=$(att_ids); SUM_UNR=$(post_sum)
run_content import --force --dir "$UNR_DIR"
RC_UNR=$?
cp "$TMP/content-out.txt" "$TMP/out-unreadable.txt"
chmod 644 "$UNR_DIR/media/unreadable-test.webp"
check "an unreadable photo file makes the import fail (non-zero status)" '[ "$RC_UNR" != 0 ]'
[ -z "$(find "$WP_TMP" -maxdepth 1 -name "unreadable-test*" 2>/dev/null | head -n 1)" ] || { echo "    | left in the temp dir:"; find "$WP_TMP" -maxdepth 1 -name "unreadable-test*" | sed 's/^/    | /'; }
check "the temp dir of WordPress was found" '[ -n "$WP_TMP" ] && [ -d "$WP_TMP" ]'
check "no temporary file of the unreadable photo is left in the WordPress temp dir" \
  '[ -n "$WP_TMP" ] && [ -z "$(find "$WP_TMP" -maxdepth 1 -name "unreadable-test*" 2>/dev/null | head -n 1)" ]'
check "the unreadable-photo import changed nothing (attachment ids, posts, post meta)" '[ "$(att_ids)" = "$IDS_UNR" ] && [ "$(post_sum)" = "$SUM_UNR" ]'
# R66: a page whose "content" is not a list.
STR_DIR="$TMP/content-string-page"
cp -R "$P/content" "$STR_DIR"
edit_json "$STR_DIR/pages/home.en.json" 'd["content"]="x"'
IDS_STR=$(att_ids); SUM_STR=$(post_sum)
run_content import --force --dir "$STR_DIR"
RC_STR=$?
contains "$TMP/content-out.txt" "Nothing was changed" || { echo "    | output of the non-list page import (tail):"; tail -n 4 "$TMP/content-out.txt" | cut -c1-200 | sed 's/^/    | /'; }
check "a page file with a non-list content fails with a non-zero status" '[ "$RC_STR" != 0 ]'
check "...and a clean error that says Nothing was changed" 'contains "$TMP/content-out.txt" "Nothing was changed"'
check "...without TypeError, Fatal error or Uncaught in the output" 'no_crash_in "$TMP/content-out.txt"'
check "...and nothing changed (posts, post meta, attachment ids)" '[ "$(post_sum)" = "$SUM_STR" ] && [ "$(att_ids)" = "$IDS_STR" ]'
# R72: a media.json entry that is not an object.
ENT_DIR="$TMP/content-string-entry"
cp -R "$P/content" "$ENT_DIR"
edit_json "$ENT_DIR/media/media.json" 'd["geneva-lake-aerial"]="x"'
IDS_ENT=$(att_ids); SUM_ENT=$(post_sum)
run_content import --force --dir "$ENT_DIR"
RC_ENT=$?
check "a media.json entry that is not an object fails with a non-zero status" '[ "$RC_ENT" != 0 ]'
check "...and a clean error that says Nothing was changed" 'contains "$TMP/content-out.txt" "Nothing was changed"'
check "...without TypeError, Fatal error, Uncaught or Warning in the output" 'no_crash_in "$TMP/content-out.txt"'
check "...and nothing changed (posts, post meta, attachment ids)" '[ "$(post_sum)" = "$SUM_ENT" ] && [ "$(att_ids)" = "$IDS_ENT" ]'
# R67 (behaviour the code should already have): unknown photo keys.
NOJSON_DIR="$TMP/content-no-media-json"
cp -R "$P/content" "$NOJSON_DIR"
rm -f "$NOJSON_DIR/media/media.json"
IDS_NJ=$(att_ids); SUM_NJ=$(post_sum)
run_content import --force --dir "$NOJSON_DIR"
RC_NJ=$?
check "R67a: without media.json a page that names a photo fails the import" '[ "$RC_NJ" != 0 ]'
# R75: the exact message of content.php, for whichever photo key the first page in glob order names.
R67A_RE='unknown photo [a-z0-9-]+ \(not in media/media\.json\)'
check "R67a self-test: the message pattern takes the real message and refuses looser ones" \
  'printf "%s\n" "x.json: unknown photo clinic-reception (not in media/media.json). Nothing was changed." | grep -qE "$R67A_RE" &&
   ! printf "%s\n" "photo clinic-reception is unknown" | grep -qE "$R67A_RE" &&
   ! printf "%s\n" "unknown photo clinic-reception" | grep -qE "$R67A_RE"'
check "R67a: the error says: unknown photo KEY (not in media/media.json)" 'grep -qE "$R67A_RE" "$TMP/content-out.txt"'
check "R67a: nothing changed" '[ "$(post_sum)" = "$SUM_NJ" ] && [ "$(att_ids)" = "$IDS_NJ" ]'
NOKEY_DIR="$TMP/content-no-such-photo"
cp -R "$P/content" "$NOKEY_DIR"
sed -i '' 's/clinic-treatment-room/no-such-photo/g' "$NOKEY_DIR/pages/home.fr.json"
SUM_NK=$(post_sum)
run_content import --force --dir "$NOKEY_DIR"
RC_NK=$?
check "R67b: a page naming an unknown photo key fails the import" '[ "$RC_NK" != 0 ]'
check "R67b: the error names the key no-such-photo" 'contains "$TMP/content-out.txt" "no-such-photo"'
check "R67b: nothing changed" '[ "$(post_sum)" = "$SUM_NK" ] && [ "$(att_ids)" = "$IDS_NJ" ]'
# R67c: a reused photo gets the alt texts of the current media.json.
ALT_DIR="$TMP/content-new-alt"
cp -R "$P/content" "$ALT_DIR"
edit_json "$ALT_DIR/media/media.json" 'd["clinic-reception"]["alt"]={"fr":"Nouveau texte alternatif de test","en":"New test alternative text"}'
run_content import --force --dir "$ALT_DIR"
RC_ALT=$?
alt_of() { ev '$q = get_posts( array( "post_type" => "attachment", "post_status" => "any", "numberposts" => 1, "fields" => "ids", "lang" => "fr", "meta_key" => "_mas_media_key", "meta_value" => "clinic-reception" ) ); echo get_post_meta( $q[0], "_wp_attachment_image_alt", true ), "|", get_post_meta( pll_get_post( $q[0], "en" ), "_wp_attachment_image_alt", true );'; }
check "R67c: an import with new alt texts succeeds (--force --dir)" '[ "$RC_ALT" = 0 ]'
check "R67c: both attachments of the key carry the new alt texts, and no attachment was added" \
  '[ "$(alt_of)" = "Nouveau texte alternatif de test|New test alternative text" ] && [ "$(att_count)" = 18 ] && [ "$(att_ids)" = "$IDS_NJ" ]'
run_content import --force
RC_ALT2=$?
check "R67c: a normal import --force restores the original alt texts (every pair ok again)" '[ "$RC_ALT2" = 0 ] && media_ok && [ "$(att_count)" = 18 ]'
load_ids
check "the pages exist again after these checks" 'all_ids_found'
# Phase 4a: a form file that cannot be used stops the import before anything changes (copies of content/ only).
echo "Content script: a broken form file stops the import and changes nothing (Phase 4a)"
for variant in syntax-error no-mail-key not-an-object unknown-message-key; do
  BADF_DIR="$TMP/content-bad-form-$variant"
  cp -R "$P/content" "$BADF_DIR"
  mkdir -p "$BADF_DIR/forms"
  case $variant in
    syntax-error) printf '{"title": "Broken", "form": ' > "$BADF_DIR/forms/booking.en.json" ;;
    no-mail-key) printf '{"title": "No mail", "form": "<p>x</p>", "messages": {}}' > "$BADF_DIR/forms/booking.en.json" ;;
    not-an-object) printf '["not", "an", "object"]' > "$BADF_DIR/forms/booking.en.json" ;;
    # R91: the real file plus one misspelled message key (it must be compared with Contact Form 7's own list of keys).
    unknown-message-key) python3 -I -c "
import json, sys
d = json.load(open(sys.argv[1]))
d[\"messages\"][\"mail_sent_okk\"] = \"Typo key\"
json.dump(d, open(sys.argv[2], \"w\"), ensure_ascii=False)
" "$ROOT/content/forms/booking.en.json" "$BADF_DIR/forms/booking.en.json" ;;
  esac
  SUM_BF=$(post_sum); IDS_BF=$(att_ids); MENUS_BF=$(menu_pages); NAV_BF=$(nav_menus); PAGES_BF=$ALL_IDS
  FORMS_BF="$(form_ids booking.fr)-$(form_ids booking.en)-$(form_count)"
  run_content import --force --dir "$BADF_DIR"
  RC_BF=$?
  check "$variant: the import with a broken booking.en.json fails (non-zero status)" '[ "$RC_BF" != 0 ]'
  check "$variant: the error says: Nothing was changed." 'contains "$TMP/content-out.txt" "Nothing was changed."'
  check "$variant: the error names booking.en.json" 'contains "$TMP/content-out.txt" "booking.en.json"'
  [ "$variant" = unknown-message-key ] && check "$variant: the error names the key mail_sent_okk" 'contains "$TMP/content-out.txt" "mail_sent_okk"'
  check "$variant: no TypeError, Fatal error, Uncaught or Warning in the output" 'no_crash_in "$TMP/content-out.txt"'
  check "$variant: nothing changed in posts, post meta, translations, attachments" '[ -n "$SUM_BF" ] && [ "$(post_sum)" = "$SUM_BF" ] && [ "$(att_ids)" = "$IDS_BF" ]'
  check "$variant: the ten pages keep their IDs (an old page was not deleted)" '[ "$(page_count)" = 10 ] && load_ids && [ "$ALL_IDS" = "$PAGES_BF" ]'
  check "$variant: both forms keep their IDs and there are still 3 forms (no duplicate, none deleted)" '[ "$FORMS_BF" = "$(form_ids booking.fr)-$(form_ids booking.en)-$(form_count)" ] && [ "$(form_count)" = 3 ]'
  check "$variant: the menus and their assignment to the languages are unchanged" '[ -n "$MENUS_BF" ] && [ "$(menu_pages)" = "$MENUS_BF" ] && [ "$(nav_menus)" = "$NAV_BF" ]'
  check "$variant: the output shows no password" 'no_secret_in "$TMP/content-out.txt"'
done
load_ids
# R68: the credential words are not checked on the privacy policy, and are checked on every other page.
# Phase 3b-2 (item 8): the price and duration detectors catch amounts and numbers, and leave general words alone.
check "price_amounts finds digits next to CHF, Fr., francs, euro and EUR, and no general word about prices" \
  'python3 -I -B -c "
import sys
sys.path.insert(0, sys.argv[1])
import check_pages as c
for t in (\"CHF 120\", \"120 CHF\", \"150 Fr.\", \"80 EUR\", \"50 francs\", \"80 \u20ac\", \"\u20ac 80\"):
    assert c.price_amounts(t), t
for t in (\"Les tarifs sont donn\u00e9s sur devis, en francs suisses\", \"Prices on request\", \"Fribourg\"):
    assert not c.price_amounts(t), t
" "$ROOT/tests/helpers"'
check "numeric_durations finds digits followed by min, minutes, h, heures, jours, semaines, mois, hours, days, weeks, months, and no general word" \
  'python3 -I -B -c "
import sys
sys.path.insert(0, sys.argv[1])
import check_pages as c
for t in (\"30 min\", \"45 minutes\", \"1 h\", \"2 heures\", \"3 jours\", \"2 semaines\", \"6 mois\", \"2 hours\", \"3 days\", \"1 week\", \"4 months\", \"30min\"):
    assert c.numeric_durations(t), t
for t in (\"quelques minutes\", \"une heure\", \"a few days\", \"+41 22 000 00 00\"):
    assert not c.numeric_durations(t), t
" "$ROOT/tests/helpers"'
check "R68: credential_claims ignores the privacy pages and finds claims on every other page" \
  'python3 -I -B -c "
import sys
sys.path.insert(0, sys.argv[1])
import check_pages as c
assert c.credential_claims(\"licence\", \"/confidentialite/\") == []
assert c.credential_claims(\"licence\", \"/en/privacy/\") == []
assert c.credential_claims(\"médecin diplômé\", \"/la-clinique/\")
assert c.credential_claims(\"board-certified\", \"/en/about/\")
assert c.credential_claims(\"licence\", \"/\")
" "$ROOT/tests/helpers"'
EXPORT_DIR="$TMP/export"
mkdir -p "$EXPORT_DIR/pages"
run_content export --dir "$EXPORT_DIR"
RC4=$?
check "content.sh export succeeds" '[ "$RC4" = 0 ]'
for f in $PAGE_FILES; do
  check "export wrote $f, valid JSON in Elementor's format, with as many elements as the source" \
    'python3 -I -c "
import json,sys
def n(els): return sum(1+n(e.get(\"elements\",[])) for e in els)
a=json.load(open(sys.argv[1])); b=json.load(open(sys.argv[2]))
assert all(k in b for k in (\"content\",\"page_settings\",\"version\",\"title\",\"type\"))
assert n(a[\"content\"])==n(b[\"content\"]) and a[\"title\"]==b[\"title\"]
" "$P/content/pages/$f" "$EXPORT_DIR/pages/$f"'
  # Phase 5: the page's SEO title and description (Rank Math) go back to the file unchanged, as its last key.
  check "export wrote the seo title and description of $f unchanged, as the last key of the file" \
    'python3 -I -c "
import json,sys
a=json.load(open(sys.argv[1])); b=json.load(open(sys.argv[2]))
assert isinstance(a.get(\"seo\"), dict) and a[\"seo\"]==b.get(\"seo\") and list(b)[-1]==\"seo\"
" "$P/content/pages/$f" "$EXPORT_DIR/pages/$f"'
done
check "the export keeps mas_media (same keys in the same order as the source) on the photo widgets of every page, with image id and url empty and the captions kept" \
  'python3 -I -c "
import json, sys
def walk(e):
    yield e
    for c in e.get(\"elements\", []): yield from walk(c)
def imgs(f):
    d = json.load(open(f))
    return [x[\"settings\"] for t in d[\"content\"] for x in walk(t) if x.get(\"widgetType\") == \"image\"]
n = 0
for name in sys.argv[3:]:
    a, b = imgs(sys.argv[1] + \"/\" + name), imgs(sys.argv[2] + \"/\" + name)
    assert [x[\"mas_media\"] for x in a] == [x.get(\"mas_media\") for x in b], name
    assert [x.get(\"caption\") for x in a] == [x.get(\"caption\") for x in b], name
    for s in b:
        assert s[\"image\"][\"id\"] == \"\" and s[\"image\"][\"url\"] == \"\", s[\"image\"]
    n += len(b)
assert n >= 18, n
" "$P/content/pages" "$EXPORT_DIR/pages" $PAGE_FILES'
check "the exported JSON holds no site URL (no 127.0.0.1, no http image URL, no uploads path)" \
  '[ -s "$EXPORT_DIR/pages/home.fr.json" ] && ! grep -qE "127\.0\.0\.1|https?://[^\"]*\.(webp|jpe?g|png)|wp-content/uploads" "$EXPORT_DIR"/pages/*.json'
cp "$P/content/menus.json" "$EXPORT_DIR/" 2>/dev/null
cp -R "$P/content/media" "$EXPORT_DIR/" 2>/dev/null
check "the exported files import again with --force (round trip)" \
  'run_content import --force --dir "$EXPORT_DIR" && [ "$(page_count)" = 10 ]'
run_content import --force
load_ids
check "the repository content is imported again (back to the source)" 'all_ids_found'

echo "Content script: a failed --force import leaves the site as it was"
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
IDS_BEFORE_FAIL=$ALL_IDS
check "the old pages are still there under the same IDs (all ten)" '[ "$(page_id accueil fr)" = "$FR_ID" ] && [ "$(page_id home en)" = "$EN_ID" ] && [ "$(page_count)" = 10 ] && load_ids && [ "$ALL_IDS" = "$IDS_BEFORE_FAIL" ]'
check "page_on_front still points to the old French page, and the translations are linked" \
  '[ "$(wpx option get page_on_front 2>/dev/null)" = "$FR_ID" ] && [ "$(pll_pair "$FR_ID" "$EN_ID")" = "$EN_ID,$FR_ID" ]'
check "the menus are unchanged and still lead to the old pages ($MENUS_OK)" '[ -n "$MENUS_OK" ] && [ "$(menu_pages)" = "$MENUS_OK" ] && [ "$(nav_menus)" = "$NAV_OK" ]'
check "no page was left half-imported (posts, post meta and term relationships are byte-for-byte as before)" '[ "$(post_sum)" = "$SUM_OK" ]'
check "the site still serves the old front page and the English page (200)" '[ "$(http_code "$ORIGIN/")" = 200 ] && [ "$(http_code "$ORIGIN/en/")" = 200 ]'
run_content import --force
check "the same --force import succeeds once the failure is gone" '[ "$?" = 0 ]'
load_ids
check "after it the front page, translations and menus point to the new pages" \
  '[ -n "$FR_ID" ] && [ "$(wpx option get page_on_front 2>/dev/null)" = "$FR_ID" ] && [ "$(pll_pair "$FR_ID" "$EN_ID")" = "$EN_ID,$FR_ID" ] && [ "$(menu_pages)" = "$(expected_menu_pages)" ] && all_ids_found'

echo "Gold finish: shortcodes, icon files, stylesheet, page structure"
THEME="$ROOT/wp-content/themes/maison-aurelia-child"
cat > "$TMP/icons.php" <<'PHP'
<?php
// Each line: the attribute, a tab, what the shortcode returns.
$names = array( 'tooth', 'brush', 'implant', 'sparkle', 'nope', 'TOOTH', '../style', 'tooth" onmouseover="alert(1)', '', 'tooth ', 'tooth" class="evil' );
foreach ( $names as $n ) {
	echo str_replace( array( "\t", "\n" ), ' ', $n ), "\t", do_shortcode( '[mas_icon name="' . $n . '"]' ), "\n";
}
echo "noattr\t", do_shortcode( '[mas_icon]' ), "\n";
echo "unquoted\t", do_shortcode( '[mas_icon name=tooth]' ), "\n";
echo "breakout\t", do_shortcode( "[mas_icon name='x\"><script>alert(1)</script>']" ), "\n";
PHP
wpx eval-file "$TMP/icons.php" > "$TMP/icons.txt" 2>/dev/null
icon_out() { awk -F '\t' -v k="$1" '$1 == k { print $2 }' "$TMP/icons.txt"; }
for n in tooth brush implant sparkle; do
  check "[mas_icon name=\"$n\"] returns one empty hidden span with its own class" \
    '[ "$(icon_out "$n")" = "<span class=\"mas-icon mas-icon--$n\" aria-hidden=\"true\"></span>" ]'
done
check "[mas_icon] with an unknown, upper-case, path-like or missing name returns nothing" \
  '[ "$(wc -l < "$TMP/icons.txt" | tr -d " ")" = 14 ] && [ -z "$(icon_out nope)$(icon_out TOOTH)$(icon_out ../style)$(icon_out "")$(icon_out noattr)$(icon_out "tooth ")" ]'
check "[mas_icon] with a quote-breaking name returns no markup of its own (no script, no stray tag)" \
  '! grep -F "breakout" "$TMP/icons.txt" | grep -qiE "<script|<span|\"" '
check "[mas_icon name=tooth] without quotes works like the quoted form" \
  '[ "$(icon_out unquoted)" = "<span class=\"mas-icon mas-icon--tooth\" aria-hidden=\"true\"></span>" ]'
# WordPress reads name="tooth" onmouseover="..." as name plus an unknown attribute: the extra attribute never reaches
# the output.
check "[mas_icon] drops injected extra attributes (onmouseover, class): the output is the plain tooth icon" \
  '[ "$(icon_out "tooth\" onmouseover=\"alert(1)")" = "<span class=\"mas-icon mas-icon--tooth\" aria-hidden=\"true\"></span>" ] && [ "$(icon_out "tooth\" class=\"evil")" = "<span class=\"mas-icon mas-icon--tooth\" aria-hidden=\"true\"></span>" ]'
check "the icon, monogram and quote masks are plain local SVG files: no script, event, link, style or colour other than black" \
  'python3 -I -c "
import sys, xml.etree.ElementTree as ET
ok = True
for n in (\"tooth\",\"brush\",\"implant\",\"sparkle\",\"monogram\",\"quote\"):
    p = sys.argv[1] + \"/assets/icons/\" + n + \".svg\"
    root = ET.parse(p).getroot()
    assert root.tag.endswith(\"svg\") and root.get(\"viewBox\"), p
    assert any(e.tag.split(\"}\")[-1] in (\"path\",\"circle\",\"line\",\"polyline\",\"rect\",\"ellipse\",\"polygon\") for e in root.iter()), p
    for e in root.iter():
        tag = e.tag.split(\"}\")[-1]
        assert tag in (\"svg\",\"path\",\"circle\",\"line\",\"polyline\",\"rect\",\"g\",\"ellipse\",\"polygon\"), (p, tag)
        for k, v in e.attrib.items():
            k = k.split(\"}\")[-1]
            assert not k.startswith(\"on\") and k not in (\"href\",\"style\",\"class\"), (p, k)
            if k in (\"fill\",\"stroke\",\"color\",\"stop-color\"):
                assert v in (\"none\",\"#000\",\"#000000\",\"black\"), (p, k, v)
" "$THEME"'
check "in style.css the five gold colours appear only in the --gold-metal definition, with no animation" \
  'python3 -I -c "
import re, sys
css = re.sub(r\"/\*.*?\*/\", \"\", open(sys.argv[1]).read(), flags=re.S)
stops = (\"A67C2E\",\"E6C972\",\"FFF1B8\",\"D4AF5A\",\"9A722A\")
lines = [l for l in css.splitlines() if any(s in l.upper() for s in stops)]
assert len(lines) == 1 and \"--gold-metal:\" in lines[0], lines
assert lines[0].strip() == \"--gold-metal: linear-gradient(90deg, #A67C2E, #E6C972, #FFF1B8, #D4AF5A, #9A722A);\", lines
assert not re.search(r\"@keyframes|animation\s*:\", css)
" "$THEME/style.css"'
check "in style.css var(--gold-metal) is only ever a background, never text (no background-clip: text)" \
  'python3 -I -c "
import re, sys
css = re.sub(r\"/\*.*?\*/\", \"\", open(sys.argv[1]).read(), flags=re.S)
uses = re.findall(r\"([-a-z]+)\s*:[^;{}]*var\(--gold-metal\)\", css)
assert len(uses) >= 10 and set(uses) <= {\"background\", \"background-image\"}, uses
assert not re.search(r\"background-clip\s*:\s*text\", css)
" "$THEME/style.css"'
check "every mask in style.css is a local icon file of the theme" \
  'python3 -I -c "
import re, sys
css = open(sys.argv[1]).read()
urls = re.findall(r\"url\(([^)]*)\)\", css)
masks = [u.strip(\"\\\"\x27 \") for u in urls if \"icons\" in u]
assert all(re.fullmatch(r\"assets/icons/[a-z]+\.svg\", m) for m in masks), masks
assert {m[13:-4] for m in masks} == {\"tooth\",\"brush\",\"implant\",\"sparkle\",\"monogram\",\"quote\"}, masks
assert not any(u.strip(\"\\\"\x27 \").startswith((\"http\", \"//\")) for u in urls), urls
" "$THEME/style.css"'
check "the hero corner ornaments are reset with a selector stronger than Elementor's .e-con::before overlay, and their background colour is reset" \
  'python3 -I -c "
import re, sys
css = re.sub(r\"/\*.*?\*/\", \"\", open(sys.argv[1]).read(), flags=re.S)
rules = re.findall(r\"([^{}]+)\{([^{}]*)\}\", css)
sels = [s.strip() for sel, body in rules for s in sel.split(\",\") if re.search(r\"mas-hero(__frame)?::(before|after)\", s)]
assert len(sels) >= 8, sels
assert all(s.startswith(\".e-con.mas-hero\") for s in sels), sels
reset = [body for sel, body in rules if sel.count(\"::\") == 4 and \"mas-hero\" in sel]
assert len(reset) == 1 and re.search(r\"background-color\s*:\s*transparent\", reset[0]) and re.search(r\"inset\s*:\s*auto\", reset[0]), reset
" "$THEME/style.css"'
check "every mask property in style.css has its -webkit- twin in the same rule (Chrome < 120, Safari < 15.4)" \
  'python3 -I -c "
import re, sys
css = re.sub(r\"/\*.*?\*/\", \"\", open(sys.argv[1]).read(), flags=re.S)
n = 0
for sel, body in re.findall(r\"([^{}]+)\{([^{}]*)\}\", css):
    decl = {}
    for d in body.split(\";\"):
        if \":\" in d:
            k, v = d.split(\":\", 1)
            decl[k.strip()] = v.strip()
    for k, v in decl.items():
        if k.startswith(\"mask\"):
            n += 1
            assert decl.get(\"-webkit-\" + k) == v, (sel.strip(), k)
assert n >= 10, n
" "$THEME/style.css"'
check "the gold menu line is tied to the current menu link only (a[aria-current=page]), not to any element with aria-current" \
  'python3 -I -c "
import re, sys
css = re.sub(r\"/\*.*?\*/\", \"\", open(sys.argv[1]).read(), flags=re.S)
sels = [s.strip() for sel, body in re.findall(r\"([^{}]+)\{([^{}]*)\}\", css) for s in sel.split(\",\") if \"mas-nav\" in s and \"::after\" in s]
assert sels == [\".mas-nav a[aria-current=\\\"page\\\"]::after\"], sels
" "$THEME/style.css"'
check "every PHP file of the child theme stops when loaded outside WordPress (defined ABSPATH || exit, before any code)" \
  '( for f in "$THEME"/*.php "$THEME"/inc/*.php; do python3 -I -c "
import re, sys
src = open(sys.argv[1]).read()
body = re.sub(r\"/\*.*?\*/\", \"\", src, count=1, flags=re.S)
first = [l.strip() for l in body.splitlines() if l.strip() and l.strip() != \"<?php\"][0]
assert first == \"defined( \x27ABSPATH\x27 ) || exit;\", (sys.argv[1], first)
" "$f" || exit 1; done )'
SVG_URL="$ORIGIN/wp-content/themes/maison-aurelia-child/assets/icons/tooth.svg"
curl -s -D "$TMP/svg-headers.txt" -o /dev/null --noproxy '*' --max-time 15 "$SVG_URL"
curl -s -D "$TMP/home-headers.txt" -o /dev/null --noproxy '*' --max-time 15 "$ORIGIN/"
curl -s -D "$TMP/login-headers.txt" -o /dev/null --noproxy '*' --max-time 15 "$ORIGIN/wp-login.php"
check "the test Caddy serves the icon SVG as image/svg+xml with X-Content-Type-Options: nosniff" \
  'grep -qiE "^HTTP/[0-9.]+ 200" "$TMP/svg-headers.txt" && grep -qi "^content-type: image/svg+xml" "$TMP/svg-headers.txt" && grep -qiE "^x-content-type-options: nosniff" "$TMP/svg-headers.txt"'
# The security headers, each exactly once with its value, on a static file, the front page and the login page
# (WordPress sends some of them itself on the login page: Caddy replaces them, never doubles them). SAMEORIGIN, not
# DENY: the Elementor editor shows the page in a same-origin frame.
sec_header() { [ "$(grep -ci "^$2:" "$1")" = 1 ] && grep -qiE "^$2: *$3"$'\r'"?$" "$1"; }
for h in svg home login; do
  check "security headers on the $h response: nosniff, X-Frame-Options SAMEORIGIN, Referrer-Policy strict-origin-when-cross-origin, each once" \
    'sec_header "$TMP/$h-headers.txt" x-content-type-options nosniff && sec_header "$TMP/$h-headers.txt" x-frame-options SAMEORIGIN && sec_header "$TMP/$h-headers.txt" referrer-policy strict-origin-when-cross-origin'
done
# Phase 7: Permissions-Policy and Content-Security-Policy, each exactly once. Public pages: everything from the site
# only. SVG files under /wp-content/ (R85): sandboxed, nothing runs or loads. Admin, login and the Elementor preview:
# only the rules that never break the editor.
curl -s -D "$TMP/admin-headers.txt" -o /dev/null --noproxy '*' --max-time 15 "$ORIGIN/wp-admin/"
curl -s -D "$TMP/preview-headers.txt" -o /dev/null --noproxy '*' --max-time 15 "$ORIGIN/?elementor-preview=1"
curl -s -D "$TMP/svgq-headers.txt" -o /dev/null --noproxy '*' --max-time 15 "$SVG_URL?elementor-preview=1"
PP="camera=\(\), microphone=\(\), geolocation=\(\), payment=\(\), usb=\(\), browsing-topics=\(\)"
# R134: the site's two addresses (127.0.0.1 and localhost, same port) count as the site.
SITE_SRC="'self' http://127.0.0.1:$SITE_PORT http://localhost:$SITE_PORT"
CSP_PUBLIC="default-src $SITE_SRC; script-src $SITE_SRC 'unsafe-inline'; style-src $SITE_SRC 'unsafe-inline'; img-src $SITE_SRC data:; font-src $SITE_SRC data:; connect-src $SITE_SRC; frame-src $SITE_SRC; frame-ancestors $SITE_SRC; form-action $SITE_SRC; base-uri 'self'; object-src 'none'"
CSP_SVG="default-src 'none'; style-src 'unsafe-inline'; sandbox"
CSP_BACKEND="frame-ancestors $SITE_SRC; object-src 'none'; base-uri 'self'"
for h in svg home login admin preview svgq; do
  check "Permissions-Policy on the $h response, once: no camera, microphone, location, payment, USB or topics" \
    'sec_header "$TMP/$h-headers.txt" permissions-policy "\"?$PP\"?"'
done
check "the front page has the public Content-Security-Policy, once" 'sec_header "$TMP/home-headers.txt" content-security-policy "$CSP_PUBLIC"'
check "R85: an SVG file under /wp-content/ has the sandbox Content-Security-Policy, once" 'sec_header "$TMP/svg-headers.txt" content-security-policy "$CSP_SVG"'
check "R85: the SVG keeps the sandbox policy even with ?elementor-preview in its address" 'sec_header "$TMP/svgq-headers.txt" content-security-policy "$CSP_SVG"'
check "the login page has the editor-safe Content-Security-Policy, once" 'sec_header "$TMP/login-headers.txt" content-security-policy "$CSP_BACKEND"'
check "the admin (its redirect to the login) has the editor-safe Content-Security-Policy, once" 'sec_header "$TMP/admin-headers.txt" content-security-policy "$CSP_BACKEND"'
check "the Elementor preview has the editor-safe Content-Security-Policy, once" 'sec_header "$TMP/preview-headers.txt" content-security-policy "$CSP_BACKEND"'
check "no Strict-Transport-Security on the plain-HTTP local site" '! grep -qi "^strict-transport-security:" "$TMP/home-headers.txt"'
# R134: a font requested by a page opened at localhost comes from 127.0.0.1 (another origin): it needs CORS.
FONT_URL="$ORIGIN/wp-content/themes/maison-aurelia-child/assets/fonts/inter-latin-400-normal.woff2"
curl -s -D "$TMP/font-headers.txt" -o /dev/null --noproxy '*' --max-time 15 -H "Origin: http://localhost:$SITE_PORT" "$FONT_URL"
check "R134: a font file allows the localhost page (Access-Control-Allow-Origin: http://localhost:$SITE_PORT, once)" \
  'grep -qiE "^HTTP/[0-9.]+ 200" "$TMP/font-headers.txt" && sec_header "$TMP/font-headers.txt" access-control-allow-origin "http://localhost:$SITE_PORT"'
curl -s -D "$TMP/icon-cors-headers.txt" -o /dev/null --noproxy '*' --max-time 15 -H "Origin: http://localhost:$SITE_PORT" "$SVG_URL"
check "R134: an SVG icon (used as a CSS mask) allows the localhost page too, and keeps its sandbox policy" \
  'sec_header "$TMP/icon-cors-headers.txt" access-control-allow-origin "http://localhost:$SITE_PORT" && sec_header "$TMP/icon-cors-headers.txt" content-security-policy "$CSP_SVG"'
# R142: CORS only for the theme's and plugins' own fonts and icons. Files in uploads (what editors upload) never get
# it, and an uploaded SVG keeps the sandbox policy. The probe files live in this copy's uploads only.
printf '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1 1"><rect width="1" height="1"/></svg>\n' > "$P/wp-content/uploads/mas-cors-probe.svg"
printf 'wOF2' > "$P/wp-content/uploads/mas-cors-probe.woff2"
for f in svg woff2; do
  curl -s -D "$TMP/up-$f-headers.txt" -o /dev/null --noproxy '*' --max-time 15 -H "Origin: http://localhost:$SITE_PORT" "$ORIGIN/wp-content/uploads/mas-cors-probe.$f"
  check "R142: an uploaded .$f file is served (200) without Access-Control-Allow-Origin" \
    'grep -qiE "^HTTP/[0-9.]+ 200" "$TMP/up-$f-headers.txt" && ! grep -qi "^access-control-allow-origin:" "$TMP/up-$f-headers.txt"'
done
check "R142: an uploaded SVG keeps the sandbox Content-Security-Policy" 'sec_header "$TMP/up-svg-headers.txt" content-security-policy "$CSP_SVG"'
curl -s -D "$TMP/up-case-headers.txt" -o /dev/null --noproxy '*' --max-time 15 -H "Origin: http://localhost:$SITE_PORT" "$ORIGIN/wp-content/UPLOADS/mas-cors-probe.svg"
check "R142: no Access-Control-Allow-Origin under /wp-content/UPLOADS/ either (any case)" \
  '! grep -qi "^access-control-allow-origin:" "$TMP/up-case-headers.txt"'
for q in "//uploads/" "/./uploads/" "/themes/../uploads/"; do
  curl -s --path-as-is -D "$TMP/up-odd-headers.txt" -o /dev/null --noproxy '*' --max-time 15 -H "Origin: http://localhost:$SITE_PORT" "$ORIGIN/wp-content${q}mas-cors-probe.svg"
  check "R142: no Access-Control-Allow-Origin for an uploaded SVG asked as /wp-content${q}…" \
    '! grep -qi "^access-control-allow-origin:" "$TMP/up-odd-headers.txt"'
done
rm -f "$P/wp-content/uploads/mas-cors-probe.svg" "$P/wp-content/uploads/mas-cors-probe.woff2"
check "no tracked file uses light oak #D9BE9A or dark walnut #5B4636 (only the tests, which forbid them, and the plan's history name them)" \
  '! (cd "$ROOT" && git grep -qiE "D9BE9A|5B4636" -- . ":!tests/" ":!docs/PLAN.md")'
for f in home.fr.json home.en.json; do
  check "content/pages/$f: the hero is band > passe-partout > opaque lavender box with the h1; the call button has the gold rim" \
    'python3 -I -c "
import json, sys
d = json.load(open(sys.argv[1]))
hero = d[\"content\"][0]
s = hero[\"settings\"]
assert set(s[\"css_classes\"].split()) == {\"mas-section\", \"mas-hero\", \"e-no-lazyload\"}, s.get(\"css_classes\")
assert len(hero[\"elements\"]) == 1
frame = hero[\"elements\"][0]
assert frame[\"elType\"] == \"container\" and frame[\"settings\"].get(\"css_classes\") == \"mas-hero__frame\"
assert \"background_background\" not in frame[\"settings\"]
assert len(frame[\"elements\"]) == 1
box = frame[\"elements\"][0]
assert box[\"settings\"][\"__globals__\"][\"background_color\"] == \"globals/colors?id=masl002\"
def walk(e):
    yield e
    for c in e.get(\"elements\", []): yield from walk(c)
els = list(walk(box))
assert sum(1 for e in els if e.get(\"settings\", {}).get(\"header_size\") == \"h1\") == 1
btns = [e for e in els if e.get(\"widgetType\") == \"button\"]
assert len(btns) == 2 and btns[1][\"settings\"].get(\"_css_classes\") == \"mas-btn-gold\" and not btns[0][\"settings\"].get(\"_css_classes\")
assert btns[1][\"settings\"][\"link\"][\"url\"] == \"tel:+41220000000\"
" "$P/content/pages/$f"'
  check "content/pages/$f: each service card is a gold frame around one light-lavender box that starts with its own icon" \
    'python3 -I -c "
import json, sys
d = json.load(open(sys.argv[1]))
def walk(e):
    yield e
    for c in e.get(\"elements\", []): yield from walk(c)
row = [e for top in d[\"content\"] for e in walk(top) if e.get(\"settings\", {}).get(\"css_classes\") == \"mas-service-cards\"]
assert len(row) == 1 and len(row[0][\"elements\"]) == 4
names = []
for card in row[0][\"elements\"]:
    s = card[\"settings\"]
    assert s.get(\"css_classes\") == \"mas-card-frame\" and \"background_background\" not in s, s
    assert len(card[\"elements\"]) == 1
    box = card[\"elements\"][0]
    assert box[\"settings\"][\"__globals__\"][\"background_color\"] == \"globals/colors?id=accent\"
    first = box[\"elements\"][0]
    assert first[\"widgetType\"] == \"shortcode\", first
    sc = first[\"settings\"][\"shortcode\"]
    assert sc.startswith(\"[mas_icon name=\\\"\") and sc.endswith(\"\\\"]\"), sc
    names.append(sc)
    assert box[\"elements\"][1].get(\"settings\", {}).get(\"header_size\") == \"h3\"
assert len(set(names)) == 4, names
" "$P/content/pages/$f"'
done

echo "Rendered pages"
python3 -I "$ROOT/tests/helpers/check_pages.py" "$ORIGIN" "$SITE_NAME" "$P/content/media/media.json" > "$TMP/pages.txt" 2>&1
tally "$TMP/pages.txt"
# R76: the exact number of checks, so that a check cannot disappear unnoticed (update it with every new check).
# Computed the way R76 did: run the checker against an address nothing listens on (every check is still printed, as a
# FAIL) and count the lines:
#   python3 -I -B tests/helpers/check_pages.py http://127.0.0.1:1 X | grep -c "^PASS \|^FAIL "
# 380 for the eight pages of Phase 3b-2; 515 for the ten pages of Phase 3b-3 (footer link, French typography, contact
# and privacy checks); 519 after R75-R86; 571 for Phase 4a (booking form, privacy wording about it, no form on the other
# pages); 579 for Phase 4b (per contact page: the honeypot wrapper and the _mas_ts input = 2 x 2; per privacy page: the IP
# hash sentence and the "IP itself is not stored" sentence = 2 x 2). The implementer sets the final number if a check is
# added or removed during the green phase.
PAGE_CHECKS=579
check "the page checker produced exactly $PAGE_CHECKS checks for the ten pages" '[ "$(grep -c "^PASS \|^FAIL " "$TMP/pages.txt")" -eq "$PAGE_CHECKS" ]'

echo "SEO (Phase 5): titles, descriptions, hreflang, canonical, Dentist structured data, sitemap"
python3 -I -B "$ROOT/tests/helpers/check_seo.py" "$ORIGIN" "$P/content" > "$TMP/seo.txt" 2>&1
tally "$TMP/seo.txt"
# Exact, so that a check cannot disappear unnoticed: python3 -I -B tests/helpers/check_seo.py http://127.0.0.1:1 content | grep -c "^PASS \|^FAIL "
SEO_CHECKS=203
check "the SEO checker produced exactly $SEO_CHECKS checks" '[ "$(grep -c "^PASS \|^FAIL " "$TMP/seo.txt")" -eq "$SEO_CHECKS" ]'
check "the SEO output shows no secret" 'no_secret_in "$TMP/seo.txt"'

echo "Speed (Phase 6): scripts, Contact Form 7 only with the form, images, Lighthouse on mobile"
python3 -I -B "$ROOT/tests/helpers/check_perf.py" "$ORIGIN" > "$TMP/perf.txt" 2>&1
tally "$TMP/perf.txt"
# Exact: python3 -I -B tests/helpers/check_perf.py http://127.0.0.1:1 | grep -c "^PASS \|^FAIL "
PERF_CHECKS=130
check "the speed checker produced exactly $PERF_CHECKS checks" '[ "$(grep -c "^PASS \|^FAIL " "$TMP/perf.txt")" -eq "$PERF_CHECKS" ]'
# Lighthouse's default mobile settings on the ten pages; the target (performance >= 95) was set from the first run on
# the working site (docs/perf/README.md). 6 checks per page.
LH_TARGET=95
LH_CHECKS=60
node "$ROOT/tests/helpers/lighthouse.mjs" "$ORIGIN" "$TMP/lighthouse.json" "$LH_TARGET" > "$TMP/lighthouse.txt" 2>&1
tally "$TMP/lighthouse.txt"
check "Lighthouse produced exactly $LH_CHECKS checks" '[ "$(grep -c "^PASS \|^FAIL " "$TMP/lighthouse.txt")" -eq "$LH_CHECKS" ]'
check "the speed and Lighthouse output shows no secret" 'no_secret_in "$TMP/perf.txt" && no_secret_in "$TMP/lighthouse.txt"'

echo "No external requests"
for pair in "/:fr-home" "/soins/:fr-services" "/la-clinique/:fr-about" "/contact/:fr-contact" "/en/:en-home" "/en/services/:en-services" "/en/about/:en-about" "/en/contact-us/:en-contact" "/confidentialite/:fr-privacy" "/en/privacy/:en-privacy"; do
  path=${pair%%:*}; name=${pair##*:}
  python3 -I "$ROOT/tests/helpers/external_refs.py" "$ORIGIN$path" "$ORIGIN" > "$TMP/ext-$name.txt" 2>&1
  RC_EXT=$?
  check "$path: every load reference points to $ORIGIN only" '[ "$RC_EXT" = 0 ]'
  [ "$RC_EXT" != 0 ] && sed 's/^/    | /' "$TMP/ext-$name.txt" | head -n 10
  CSS=$(sed -n 's/^REFS=[0-9]* CSS=\([0-9]*\) .*/\1/p' "$TMP/ext-$name.txt")
  check "$path: the Elementor and theme stylesheets were followed (CSS files: ${CSS:-0} >= 4)" '[ "${CSS:-0}" -ge 4 ]'
done

echo "Booking form (Phase 4a): submissions through Contact Form 7's REST endpoint, mail in Mailpit"
# POST multipart/form-data to /wp-json/contact-form-7/v1/contact-forms/ID/feedback with _wpcf7, _wpcf7_version,
# _wpcf7_locale, _wpcf7_unit_tag, _wpcf7_container_post and the fields (see tests/helpers/check_booking.py). Mailpit is
# shared: every submission carries MAIL_MARK, and only messages found by it are read; the exit trap deletes them.
check "Mailpit answers on 127.0.0.1:8025 (shared service; this suite only touches messages that contain its own marker)" \
  '[ "$(curl -s -o /dev/null -w "%{http_code}" --noproxy "*" --max-time 5 -H "Host: 127.0.0.1:8025" "$MAILPIT/api/v1/info")" = 200 ]'
check "before the submissions Mailpit holds no message with this run's marker" '[ "$(mail_count)" = 0 ]'
FORM_FR=$(form_ids booking.fr); FORM_EN=$(form_ids booking.en)
TITLE_ACCENT="Maison Aurélia, Smile. Genève"
TITLE_ASCII="Maison Aurelia, Smile. Geneve"
# Row counts of the three tables a submission must not grow. Transients are left out: WordPress itself may write
# and delete a transient (for example the cron lock) on any request; CF7 6.2.6 uses none (checked in its code).
# The option secret_key is left out too: WordPress creates it once, with a random value, the first time anything asks
# wp_hash() for a scheme without its own key constant (CF7's posted-data hash does); it holds nothing about a visitor.
db_rows() { mariadb --socket="$SOCK" --batch --skip-column-names -e "SELECT (SELECT COUNT(*) FROM maison_aurelia.wp_posts), (SELECT COUNT(*) FROM maison_aurelia.wp_postmeta), (SELECT COUNT(*) FROM maison_aurelia.wp_options WHERE option_name NOT LIKE '\\_transient\\_%' AND option_name NOT LIKE '\\_site\\_transient\\_%' AND option_name <> 'secret_key')" 2>/dev/null | tr '\t' ' '; }
wpx option update blogname "$TITLE_ACCENT" >/dev/null 2>&1
check "the site title is set for the test to a value with a comma, a dot and an accented letter" '[ "$(wpx option get blogname 2>/dev/null)" = "$TITLE_ACCENT" ]'
opt_names() { mariadb --socket="$SOCK" --batch --skip-column-names -e "SELECT option_name FROM maison_aurelia.wp_options WHERE option_name NOT LIKE '\\_transient\\_%' AND option_name NOT LIKE '\\_site\\_transient\\_%' ORDER BY 1" 2>/dev/null; }
opt_names > "$TMP/options-before.txt"
# Phase 4b: the bulk run sends 111 requests from one address, so the rate limit is set high first (in the copy's wp-config.php
# only); the real limit of 5 is tested in its own block below. The same block also needs a correctly signed token that is too
# old and one that is old but still valid: minted inside the copy (a token is not a secret; the key is never printed).
# R100: a token is TIME.NONCE.SIGNATURE, signed over "mas-form-time|FORM_ID|TIME|NONCE" (NONCE = 16 random hex characters).
mint_token() { ev '$t = time() - '"$2"'; $n = bin2hex( random_bytes( 8 ) ); echo $t . "." . $n . "." . hash_hmac( "sha256", "mas-form-time|'"$1"'|" . $t . "|" . $n, '"$3"' );'; }
TOKEN_RE='^[0-9]{10}\.[a-f0-9]{16}\.[a-f0-9]{64}$'
# The used-token row of TOKEN: mas_tk_ + the first 40 hex characters of HMAC-SHA256("mas-used|" + TOKEN, key); in PHP, $n.
tk_name_php() { printf '%s' '$n = "mas_tk_" . substr( hash_hmac( "sha256", "mas-used|'"$1"'", MAS_FORM_HMAC_KEY ), 0, 40 );'; }
tk_rows() { mariadb --socket="$SOCK" --batch --skip-column-names -e "SELECT COUNT(*) FROM maison_aurelia.wp_options WHERE option_name LIKE '%mas\\_tk\\_%'" 2>/dev/null; }
tk_names() { mariadb --socket="$SOCK" --batch --skip-column-names -e "SELECT option_name FROM maison_aurelia.wp_options WHERE option_name LIKE '%mas\\_tk\\_%' ORDER BY 1" 2>/dev/null; }
tk_clear() { ev 'global $wpdb; $wpdb->query( $wpdb->prepare( "DELETE FROM {$wpdb->options} WHERE option_name LIKE %s", "%" . $wpdb->esc_like( "mas_tk_" ) . "%" ) ); echo "cleared";' >/dev/null; }
rl_rows() { mariadb --socket="$SOCK" --batch --skip-column-names -e "SELECT COUNT(*) FROM maison_aurelia.wp_options WHERE option_name LIKE '%mas\\_rl\\_%'" 2>/dev/null; }
rl_names() { mariadb --socket="$SOCK" --batch --skip-column-names -e "SELECT option_name FROM maison_aurelia.wp_options WHERE option_name LIKE '%mas\\_rl\\_%' ORDER BY 1" 2>/dev/null; }
rl_clear() { ev 'global $wpdb; $wpdb->query( $wpdb->prepare( "DELETE FROM {$wpdb->options} WHERE option_name LIKE %s", "%" . $wpdb->esc_like( "mas_rl_" ) . "%" ) ); echo "cleared";' >/dev/null; }
all_opt_names() { mariadb --socket="$SOCK" --batch --skip-column-names -e "SELECT option_name FROM maison_aurelia.wp_options ORDER BY 1" 2>/dev/null; }
# PHP-FPM caches compiled files (opcache) and looks at a changed file again only after opcache.revalidate_freq (2 s
# here). After every change to the copy's wp-config.php the test waits 3 s, so the next request sees the new value.
fpm_settle() { sleep 3; }
wpx config set MAS_FORM_RATE_LIMIT 1000 --type=constant --raw >/dev/null 2>&1
fpm_settle
check "(setup) MAS_FORM_RATE_LIMIT is 1000 in the copy's wp-config.php for the bulk run" '[ "$(ev "echo defined( \"MAS_FORM_RATE_LIMIT\" ) ? MAS_FORM_RATE_LIMIT : \"undefined\";")" = 1000 ]'
TOKEN_OLD_FR=$(mint_token "$FORM_FR" 7300 MAS_FORM_HMAC_KEY); TOKEN_OLD_EN=$(mint_token "$FORM_EN" 7300 MAS_FORM_HMAC_KEY)
TOKEN_NEAR_FR=$(mint_token "$FORM_FR" 6900 MAS_FORM_HMAC_KEY); TOKEN_NEAR_EN=$(mint_token "$FORM_EN" 6900 MAS_FORM_HMAC_KEY)
check "four signed tokens were minted in the copy: 2 aged 7300 s (too old) and 2 aged 6900 s (still valid), TIME.NONCE.SIGNATURE" \
  '( for t in "$TOKEN_OLD_FR" "$TOKEN_OLD_EN" "$TOKEN_NEAR_FR" "$TOKEN_NEAR_EN"; do printf "%s" "$t" | grep -qE "$TOKEN_RE" || exit 1; done ) && [ "$TOKEN_OLD_FR" != "$TOKEN_OLD_EN" ]'
# R100: every accepted submission needs its own token. The pool (mode 600, in the test's temp dir) holds 90 valid tokens
# per form, aged 600 s (so no waiting), and one token per form in the OLD two-part format TIME.SIGNATURE with a valid
# signature over "mas-form-time|FORM_ID|TIME" (it must be refused now). Tokens are not secrets; the key is never printed.
POOL_FILE="$TMP/token-pool.txt"
( umask 077; ev 'foreach ( array( "fr" => (int) "'"$FORM_FR"'", "en" => (int) "'"$FORM_EN"'" ) as $l => $id ) { for ( $i = 0; $i < 90; $i++ ) { $t = time() - 600; $n = bin2hex( random_bytes( 8 ) ); echo "pool " . $l . " " . $t . "." . $n . "." . hash_hmac( "sha256", "mas-form-time|" . $id . "|" . $t . "|" . $n, MAS_FORM_HMAC_KEY ) . "\n"; } $t = time() - 600; echo "old2 " . $l . " " . $t . "." . hash_hmac( "sha256", "mas-form-time|" . $id . "|" . $t, MAS_FORM_HMAC_KEY ) . "\n"; }' > "$POOL_FILE" )
check "the token pool has mode 600, 90 three-part tokens per form, all different, and one old two-part token per form" \
  '[ "$(stat -f %Lp "$POOL_FILE")" = 600 ] && [ "$(grep -cE "^pool fr [0-9]{10}\\.[a-f0-9]{16}\\.[a-f0-9]{64}$" "$POOL_FILE")" = 90 ] && [ "$(grep -cE "^pool en [0-9]{10}\\.[a-f0-9]{16}\\.[a-f0-9]{64}$" "$POOL_FILE")" = 90 ] && [ "$(cut -d" " -f3 "$POOL_FILE" | sort -u | grep -c .)" = 182 ] && [ "$(grep -cE "^old2 (fr|en) [0-9]{10}\\.[a-f0-9]{64}$" "$POOL_FILE")" = 2 ]'
tk_clear
check "(setup) no used-token row (mas_tk_) is left before the bulk run" '[ "$(tk_rows)" = 0 ]'
all_opt_names > "$TMP/options-all-before.txt"
ROWS_BEFORE=$(db_rows)
python3 -I -B "$ROOT/tests/helpers/check_booking.py" full "$ORIGIN" "$MAIL_MARK" "$FORM_FR" "$FORM_EN" "$CONTACT_FR_ID" "$CONTACT_EN_ID" "$TITLE_ACCENT" "$TOKEN_OLD_FR" "$TOKEN_OLD_EN" "$TOKEN_NEAR_FR" "$TOKEN_NEAR_EN" "$POOL_FILE" > "$TMP/booking.txt" 2>&1
wpx option update blogname "$TITLE_ASCII" >/dev/null 2>&1
python3 -I -B "$ROOT/tests/helpers/check_booking.py" title "$ORIGIN" "$MAIL_MARK" "$FORM_FR" "$FORM_EN" "$CONTACT_FR_ID" "$CONTACT_EN_ID" "$TITLE_ASCII" > "$TMP/booking-title.txt" 2>&1
ROWS_AFTER=$(db_rows)
opt_names > "$TMP/options-after.txt"
all_opt_names > "$TMP/options-all-after.txt"
rl_names > "$TMP/rl-names-after-bulk.txt"
tk_names > "$TMP/tk-names-after-bulk.txt"
TK_EXPIRY_OK=$(ev 'global $wpdb; $v = $wpdb->get_col( "SELECT option_value FROM {$wpdb->options} WHERE option_name LIKE \"\\_transient\\_timeout\\_mas\\_tk\\_%\"" ); $ok = (bool) $v; foreach ( $v as $x ) { if ( (int) $x > time() + 7201 || (int) $x <= time() ) { $ok = false; } } echo $ok ? "yes" : "no";')
# A dump of the whole test database after the submissions (mode 600, in the test's own temp dir, never printed, deleted
# at once): every submission carried MAIL_MARK in its email address and message, so a stored submission would show it.
( umask 077; mariadb-dump --socket="$SOCK" --skip-comments maison_aurelia > "$TMP/db-after.sql" 2>/dev/null )
DUMP_LINES=$(grep -c . "$TMP/db-after.sql" 2>/dev/null); DUMP_MARK=$(grep -c -F "$MAIL_MARK" "$TMP/db-after.sql" 2>/dev/null)
DUMP_NAMES=$(grep -c -F -e "Zoé O’Brien-Müller" -e "Test Visitor" -e "Demande de test" "$TMP/db-after.sql" 2>/dev/null)
rm -f "$TMP/db-after.sql"
# secret_key: facts only (does it exist, its length, does it hold the marker); the value itself is never shown.
SECRET_FACTS=$(mariadb --socket="$SOCK" --batch --skip-column-names -e "SELECT COUNT(*), COALESCE(MAX(CHAR_LENGTH(option_value)), 0), COALESCE(MAX(LOCATE('$MAIL_MARK', option_value)), 0) FROM maison_aurelia.wp_options WHERE option_name = 'secret_key'" 2>/dev/null | tr '\t' ' ')
wpx option update blogname "$SITE_NAME" >/dev/null 2>&1
tally "$TMP/booking.txt"
tally "$TMP/booking-title.txt"
# Exact: 191 checks for 143 submissions (SUBMISSIONS_IN_FULL_RUN in check_booking.py), counted by running the checker with
# every network call stubbed (no server needed). 150 / 111 in Phase 4b; R100 and R104 added: 1 page-token check (two loads,
# two tokens), 2 valid cases per language (an email address in the message, abbreviations), 6 spam cases per language (nonce
# not hex, nonce swapped, nonce of 15 hex, upper-case nonce, time in the future, old two-part token), 2 replay cases per
# language (2 checks each), 5 link cases per language (domain, domain with path, hxxp, [.], upper-case domain) and 1 pool
# check; after the review, 1 more valid case per language (an email address like anna.li@example.com). Update both when a
# case is added or removed.
check "the booking checker produced exactly 191 checks" '[ "$(grep -c "^PASS \|^FAIL " "$TMP/booking.txt")" -eq 191 ]'
check "the site title is back to the value of .env.local" '[ "$(wpx option get blogname 2>/dev/null)" = "$SITE_NAME" ]'
check "the rows of wp_posts, wp_postmeta and wp_options (without transients) are the same before and after all the submissions (nothing is stored, and at least 27 submissions were really accepted: ${ROWS_BEFORE:-none} / ${ROWS_AFTER:-none})" \
  '[ -n "$ROWS_BEFORE" ] && [ "$ROWS_BEFORE" = "$ROWS_AFTER" ] && [ "$(grep -c "^PASS \[.* status mail_sent" "$TMP/booking.txt")" -ge 27 ]'
check "the submissions added no option except WordPress's secret_key and removed none (added: $(comm -13 "$TMP/options-before.txt" "$TMP/options-after.txt" | tr '\n' ' ')removed: $(comm -23 "$TMP/options-before.txt" "$TMP/options-after.txt" | tr '\n' ' '))" \
  '[ -s "$TMP/options-before.txt" ] && [ -z "$(comm -13 "$TMP/options-before.txt" "$TMP/options-after.txt" | grep -vx secret_key)" ] && [ -z "$(comm -23 "$TMP/options-before.txt" "$TMP/options-after.txt")" ]'
# Phase 4b: with transients included, the submissions added only the mas_rl_ rate-limit rows (one value and one timeout row per
# client address), the R100 used-token rows mas_tk_ (one pair per accepted request) and WordPress's own cron lock; nothing
# else was added or removed.
check "the submissions added no row to wp_options except secret_key, the mas_rl_ rate-limit rows, the mas_tk_ used-token rows and the cron lock (added: $(comm -13 "$TMP/options-all-before.txt" "$TMP/options-all-after.txt" | grep -vxE 'secret_key|_transient_(timeout_)?mas_(rl|tk)_[a-f0-9]{40}|_transient_(timeout_)?doing_cron' | tr '\n' ' '))" \
  '[ -s "$TMP/options-all-before.txt" ] && [ -z "$(comm -13 "$TMP/options-all-before.txt" "$TMP/options-all-after.txt" | grep -vxE "secret_key|_transient_(timeout_)?mas_(rl|tk)_[a-f0-9]{40}|_transient_(timeout_)?doing_cron")" ] && [ -z "$(comm -23 "$TMP/options-all-before.txt" "$TMP/options-all-after.txt" | grep -vxE "_transient_(timeout_)?doing_cron")" ]'
# R100: one used-token pair per accepted request of the bulk run (the full run and the title run), named mas_tk_ + 40 hex,
# each expiring at most 2 hours from now (the life of a token), and none in the past.
check "R100: the bulk run left one used-token pair (mas_tk_ + 40 hex, value and timeout row) per accepted request, at least 28 (pairs: $(grep -cE "^_transient_mas_tk_[a-f0-9]{40}$" "$TMP/tk-names-after-bulk.txt"), rows: $(grep -c . "$TMP/tk-names-after-bulk.txt"))" \
  '[ "$(grep -cE "^_transient_mas_tk_[a-f0-9]{40}$" "$TMP/tk-names-after-bulk.txt")" -ge 28 ] && [ "$(grep -cE "^_transient_timeout_mas_tk_[a-f0-9]{40}$" "$TMP/tk-names-after-bulk.txt")" = "$(grep -cE "^_transient_mas_tk_[a-f0-9]{40}$" "$TMP/tk-names-after-bulk.txt")" ] && [ "$(grep -c . "$TMP/tk-names-after-bulk.txt")" = "$(grep -cE "^_transient_(timeout_)?mas_tk_[a-f0-9]{40}$" "$TMP/tk-names-after-bulk.txt")" ]'
check "R100: every used-token row expires within 2 hours (+1 s) from now and not in the past" '[ "$TK_EXPIRY_OK" = yes ]'
check "every rate-limit row left by the bulk run is named _transient_[timeout_]mas_rl_ plus 40 hex characters, as one pair for the one client address (rows: $(grep -c . "$TMP/rl-names-after-bulk.txt"))" \
  '[ "$(grep -c . "$TMP/rl-names-after-bulk.txt")" = 2 ] && [ "$(grep -cE "^_transient_mas_rl_[a-f0-9]{40}$" "$TMP/rl-names-after-bulk.txt")" = 1 ] && [ "$(grep -cE "^_transient_timeout_mas_rl_[a-f0-9]{40}$" "$TMP/rl-names-after-bulk.txt")" = 1 ]'
check "secret_key is WordPress's random key (wp_salt, 64 characters; one row) and holds nothing of a submission (count, length, marker position: ${SECRET_FACTS:-none})" \
  '[ "$SECRET_FACTS" = "1 64 0" ]'
check "no row of the whole database holds this run's marker, nor a submitted name or message after the submissions (dump of ${DUMP_LINES:-0} lines: marker ${DUMP_MARK:-?}, names and messages ${DUMP_NAMES:-?})" \
  '[ "${DUMP_LINES:-0}" -gt 100 ] && [ "$DUMP_MARK" = 0 ] && [ "$DUMP_NAMES" = 0 ]'
check "Flamingo (which would store submissions as posts) is not active" '! wpx plugin is-active flamingo >/dev/null 2>&1'
check "no password appears in the booking output" 'no_secret_in "$TMP/booking.txt" && no_secret_in "$TMP/booking-title.txt"'
mail_delete
check "the test mail of this run was deleted from Mailpit again (found by the marker only)" '[ "$(mail_count)" = 0 ]'

echo "Booking form (R100): a token is single-use; a refused (invalid) request does not use it up"
# One fresh token (60 s old): an INVALID request with it (empty email) is refused by validation and must not use it up;
# then a valid request with the same token is accepted (one mail, one used-token pair); then the same token again is spam.
# The rate limit is still 1000 here. The row stores an HMAC of the token, never the token itself.
TK_ONCE=$(mint_token "$FORM_FR" 60 MAS_FORM_HMAC_KEY)
check "(setup) a fresh three-part token was minted and no mail with this run's marker is in Mailpit" \
  'printf "%s" "$TK_ONCE" | grep -qE "$TOKEN_RE" && [ "$(mail_count)" = 0 ]'
tk_has_once() { ev "$(tk_name_php "$TK_ONCE")"' echo false !== get_transient( $n ) ? "yes" : "no";'; }
python3 -I -B "$ROOT/tests/helpers/check_booking.py" invalid "$ORIGIN" "$MAIL_MARK" "$FORM_FR" "$FORM_EN" "$CONTACT_FR_ID" "$CONTACT_EN_ID" "$SITE_NAME" fr "$TK_ONCE" > "$TMP/booking-once.txt" 2>&1
tally "$TMP/booking-once.txt"
check "after the invalid request the token is not marked as used (no mas_tk_ row for it)" '[ "$(tk_has_once)" = no ]'
python3 -I -B "$ROOT/tests/helpers/check_booking.py" one "$ORIGIN" "$MAIL_MARK" "$FORM_FR" "$FORM_EN" "$CONTACT_FR_ID" "$CONTACT_EN_ID" "$SITE_NAME" mail_sent fr "$TK_ONCE" > "$TMP/booking-once.txt" 2>&1
tally "$TMP/booking-once.txt"
check "the same token is then accepted once (one mail) and is now marked as used" '[ "$(mail_count)" = 1 ] && [ "$(tk_has_once)" = yes ]'
TK_ONCE_TIME=${TK_ONCE%%.*}
TK_TIMEOUT_1=$(ev "$(tk_name_php "$TK_ONCE")"' echo (int) get_option( "_transient_timeout_" . $n );')
TK_NOW=$(date +%s)
check "its used-token row expires when the token would be too old anyway: at most TIME + 7201 and later than now + 7000 (expiry ${TK_TIMEOUT_1:-none}, token time $TK_ONCE_TIME)" \
  '[ -n "$TK_TIMEOUT_1" ] && [ "$TK_TIMEOUT_1" -le $(( TK_ONCE_TIME + 7201 )) ] && [ "$TK_TIMEOUT_1" -gt $(( TK_NOW + 7000 )) ]'
# The helper's "one" mode finds its mail by a marker shared by all its runs: the accepted mail is deleted first, so the
# third request is checked against an empty Mailpit.
mail_delete
check "(setup) the accepted request's mail was deleted before the third request" '[ "$(mail_count)" = 0 ]'
python3 -I -B "$ROOT/tests/helpers/check_booking.py" one "$ORIGIN" "$MAIL_MARK" "$FORM_FR" "$FORM_EN" "$CONTACT_FR_ID" "$CONTACT_EN_ID" "$SITE_NAME" spam fr "$TK_ONCE" > "$TMP/booking-once-2.txt" 2>&1
tally "$TMP/booking-once-2.txt"
TK_TIMEOUT_2=$(ev "$(tk_name_php "$TK_ONCE")"' echo (int) get_option( "_transient_timeout_" . $n );')
check "sent a third time the token is spam: no new mail, and the row's expiry did not move ($TK_TIMEOUT_1 / $TK_TIMEOUT_2)" \
  '[ "$(mail_count)" = 0 ] && [ -n "$TK_TIMEOUT_1" ] && [ "$TK_TIMEOUT_1" = "$TK_TIMEOUT_2" ]'
TK_NONCE=$(printf '%s' "$TK_ONCE" | cut -d. -f2)
TK_PLAIN_ROWS=$(mariadb --socket="$SOCK" --batch --skip-column-names -e "SELECT COUNT(*) FROM maison_aurelia.wp_options WHERE option_name LIKE '%$TK_NONCE%' OR option_value LIKE '%$TK_NONCE%'" 2>/dev/null)
check "no row of wp_options holds the token or its random part (only an HMAC of the token is stored; rows: ${TK_PLAIN_ROWS:-?})" \
  '[ -n "$TK_NONCE" ] && [ "$TK_PLAIN_ROWS" = 0 ]'
check "the booking outputs of this block show no secret" 'no_secret_in "$TMP/booking-once.txt" && no_secret_in "$TMP/booking-once-2.txt"'
mail_delete
check "the test mail of this block was deleted from Mailpit again" '[ "$(mail_count)" = 0 ]'

echo "Booking form (R109): when a link pattern cannot be checked, the message is refused (fail closed)"
# Invalid UTF-8 makes the /u pattern fail (preg_match returns false). The theme's own function is called in the copy.
has_link() { ev 'echo mas_message_has_link( '"$1"' ) ? "link" : "text";'; }
check "R109: a message with invalid UTF-8 (the domain pattern fails) counts as a link, so it is refused" '[ "$(has_link '"'"'"Bonjour \xC3\x28 merci"'"'"')" = link ]'
check "R109: ...and the PCRE error is really what happens with that text (preg_match returns false, a UTF-8 error)" \
  '[ "$(ev '"'"'var_dump( preg_match( "/x/u", "Bonjour \xC3\x28 merci" ) ); echo preg_last_error() === PREG_BAD_UTF8_ERROR ? "utf8" : "other";'"'"' | tr -d "\n")" = "bool(false)utf8" ]'
check "R109 (control): plain text without a link is still fine, a bare domain is still a link" \
  '[ "$(has_link '"'"'"Bonjour, merci. p.ex. 12.03"'"'"')" = text ] && [ "$(has_link '"'"'"Voyez example.com"'"'"')" = link ]'

echo "Booking form (R100, review): a request whose mail fails does not use up its token"
# The copy's SMTP port is set to 1 (nothing listens there), so Contact Form 7 answers mail_failed. The token must stay
# unused, so the visitor can send the same form again once mail works; with the port back, the same token is accepted.
TK_MF=$(mint_token "$FORM_FR" 60 MAS_FORM_HMAC_KEY)
tk_has_mf() { ev "$(tk_name_php "$TK_MF")"' echo false !== get_transient( $n ) ? "yes" : "no";'; }
wpx config set MAS_SMTP_PORT 1 --type=constant --raw >/dev/null 2>&1
fpm_settle
check "(setup) the copy's MAS_SMTP_PORT is 1 (no SMTP server), a fresh token was minted" \
  '[ "$(ev "echo MAS_SMTP_PORT;")" = 1 ] && printf "%s" "$TK_MF" | grep -qE "$TOKEN_RE"'
python3 -I -B "$ROOT/tests/helpers/check_booking.py" one "$ORIGIN" "$MAIL_MARK" "$FORM_FR" "$FORM_EN" "$CONTACT_FR_ID" "$CONTACT_EN_ID" "$SITE_NAME" mail_failed fr "$TK_MF" > "$TMP/booking-mf.txt" 2>&1
tally "$TMP/booking-mf.txt"
check "after the failed mail the token is not marked as used (no mas_tk_ row for it)" '[ "$(tk_has_mf)" = no ]'
wpx config set MAS_SMTP_PORT 1025 --type=constant --raw >/dev/null 2>&1
fpm_settle
check "(setup) the copy's MAS_SMTP_PORT is 1025 again" '[ "$(ev "echo MAS_SMTP_PORT;")" = 1025 ]'
python3 -I -B "$ROOT/tests/helpers/check_booking.py" one "$ORIGIN" "$MAIL_MARK" "$FORM_FR" "$FORM_EN" "$CONTACT_FR_ID" "$CONTACT_EN_ID" "$SITE_NAME" mail_sent fr "$TK_MF" > "$TMP/booking-mf-2.txt" 2>&1
tally "$TMP/booking-mf-2.txt"
check "the same token is then accepted (one mail) and marked as used" '[ "$(mail_count)" = 1 ] && [ "$(tk_has_mf)" = yes ]'
check "the outputs of this block show no secret" 'no_secret_in "$TMP/booking-mf.txt" && no_secret_in "$TMP/booking-mf-2.txt"'
mail_delete
check "the test mail of this block was deleted from Mailpit again" '[ "$(mail_count)" = 0 ]'

echo "Booking form (Phase 4b): rate limit, no raw IP, hourly cleanup (separate block, limit 5)"
# One client address (127.0.0.1) is the only one the test has. MAS_FORM_RATE_LIMIT is set to 5 in the copy's wp-config.php and
# the mas_rl_ rows are cleared, so the count starts at zero. Only submissions that would send mail count.
RL_CHECKS=8
rl_name_php='$n = "mas_rl_" . substr( hash_hmac( "sha256", "mas-rate|127.0.0.1", MAS_FORM_HMAC_KEY ), 0, 40 );'
wpx config set MAS_FORM_RATE_LIMIT 5 --type=constant --raw >/dev/null 2>&1
fpm_settle
check "MAS_FORM_RATE_LIMIT is 5 in the copy" '[ "$(ev "echo defined( \"MAS_FORM_RATE_LIMIT\" ) ? MAS_FORM_RATE_LIMIT : \"undefined\";")" = 5 ]'
rl_clear
check "(setup) no mas_rl_ row is left" '[ "$(rl_rows)" = 0 ]'
check "(setup) no mail with this run's marker is in Mailpit" '[ "$(mail_count)" = 0 ]'
python3 -I -B "$ROOT/tests/helpers/check_booking.py" limit "$ORIGIN" "$MAIL_MARK" "$FORM_FR" "$FORM_EN" "$CONTACT_FR_ID" "$CONTACT_EN_ID" "$SITE_NAME" > "$TMP/booking-limit.txt" 2>&1
tally "$TMP/booking-limit.txt"
check "the rate-limit checker produced exactly $RL_CHECKS checks (5 accepted, the 6th French and a 7th English refused, 5 mails)" '[ "$(grep -c "^PASS \|^FAIL " "$TMP/booking-limit.txt")" -eq "$RL_CHECKS" ]'
check "exactly one rate-limit transient exists: one value row and one timeout row, nothing else named mas_rl_ ($(rl_rows) rows)" \
  '[ "$(rl_rows)" = 2 ] && [ "$(rl_names | grep -cE "^_transient_mas_rl_[a-f0-9]{40}$")" = 1 ] && [ "$(rl_names | grep -cE "^_transient_timeout_mas_rl_[a-f0-9]{40}$")" = 1 ]'
check "its name is mas_rl_ plus the first 40 hex characters of HMAC-SHA256(\"mas-rate|\" + the client address, key) (checked in PHP, only yes/no shown)" \
  '[ "$(ev "$rl_name_php"'"'"' global $wpdb; $v = (int) $wpdb->get_var( $wpdb->prepare( "SELECT COUNT(*) FROM {$wpdb->options} WHERE option_name = %s", "_transient_" . $n ) ); $t = (int) $wpdb->get_var( $wpdb->prepare( "SELECT COUNT(*) FROM {$wpdb->options} WHERE option_name = %s", "_transient_timeout_" . $n ) ); echo 1 === $v && 1 === $t ? "yes" : "no";'"'"')" = yes ]'
check "its expiry is the start of the window plus one hour: between now + 3500 s and now + 3600 s (the first accepted request was seconds ago)" \
  '[ "$(ev "$rl_name_php"'"'"' $to = (int) get_option( "_transient_timeout_" . $n ); echo $to <= time() + 3600 && $to >= time() + 3500 ? "yes" : "no";'"'"')" = yes ]'
TIMEOUT_1=$(ev "$rl_name_php"'echo (int) get_option( "_transient_timeout_" . $n );')
python3 -I -B "$ROOT/tests/helpers/check_booking.py" one "$ORIGIN" "$MAIL_MARK" "$FORM_FR" "$FORM_EN" "$CONTACT_FR_ID" "$CONTACT_EN_ID" "$SITE_NAME" spam fr > "$TMP/booking-limit-more.txt" 2>&1
tally "$TMP/booking-limit-more.txt"
TIMEOUT_2=$(ev "$rl_name_php"'echo (int) get_option( "_transient_timeout_" . $n );')
check "the window is fixed: a refused request does not move the expiry (before $TIMEOUT_1, after $TIMEOUT_2) and adds no row" \
  '[ -n "$TIMEOUT_1" ] && [ "$TIMEOUT_1" = "$TIMEOUT_2" ] && [ "$(rl_rows)" = 2 ]'
check "the window's count is kept in the transient value (the transient exists and holds something)" \
  '[ "$(ev "$rl_name_php"'"'"'echo false !== get_transient( $n ) ? "yes" : "no";'"'"')" = yes ]'
# No raw address and no plain hash of it anywhere in the database (a dump in a 600 file, never printed, deleted at once).
( umask 077; mariadb-dump --socket="$SOCK" --skip-comments --skip-extended-insert maison_aurelia > "$TMP/db-rl.sql" 2>/dev/null
  { printf '%s' "127.0.0.1" | md5 -q; printf '%s' "127.0.0.1" | shasum -a 1 | cut -d' ' -f1; printf '%s' "127.0.0.1" | shasum -a 256 | cut -d' ' -f1; } > "$TMP/ip-hashes" )
DUMP_RL_LINES=$(grep -c . "$TMP/db-rl.sql" 2>/dev/null)
RL_ROW_LINES=$(grep "INSERT INTO .wp_options. VALUES" "$TMP/db-rl.sql" 2>/dev/null | grep -cE "VALUES \([0-9]+,'[^']*mas_rl_")
MAS_ROWS_WITH_IP=$(grep "INSERT INTO .wp_options. VALUES" "$TMP/db-rl.sql" 2>/dev/null | grep -E "VALUES \([0-9]+,'[^']*mas_" | grep -cE "127\.0\.0\.1([^:/0-9.]|$)")
RL_ROWS_WITH_IP=$(grep "INSERT INTO .wp_options. VALUES" "$TMP/db-rl.sql" 2>/dev/null | grep -E "VALUES \([0-9]+,'[^']*mas_rl_" | grep -cF "127.0.0.1")
DUMP_IP_HASHES=$(grep -cF -f "$TMP/ip-hashes" "$TMP/db-rl.sql" 2>/dev/null)
rm -f "$TMP/db-rl.sql"
check "the dump of the whole database was readable and holds the two rate-limit rows (dump of ${DUMP_RL_LINES:-0} lines, mas_rl_ rows: ${RL_ROW_LINES:-?})" '[ "${DUMP_RL_LINES:-0}" -gt 100 ] && [ "$RL_ROW_LINES" = 2 ]'
check "no mas_ row of wp_options holds the client address 127.0.0.1 as a value (rows with it: ${MAS_ROWS_WITH_IP:-?}; in a mas_rl_ row: ${RL_ROWS_WITH_IP:-?})" \
  '[ "$MAS_ROWS_WITH_IP" = 0 ] && [ "$RL_ROWS_WITH_IP" = 0 ]'
check "no plain MD5, SHA-1 or SHA-256 of 127.0.0.1 is anywhere in the database (lines: ${DUMP_IP_HASHES:-?})" '[ "$DUMP_IP_HASHES" = 0 ]'
rm -f "$TMP/ip-hashes"
check "the booking submissions of this block show no secret" 'no_secret_in "$TMP/booking-limit.txt" && no_secret_in "$TMP/booking-limit-more.txt"'
# Cleanup: an hourly WP-cron event removes expired rows; every booking submission does the same.
check "the cron event mas_rl_cleanup is scheduled, hourly" '[ "$(ev "echo wp_get_schedule( \"mas_rl_cleanup\" );")" = hourly ]'
ev "$rl_name_php"'update_option( "_transient_timeout_" . $n, time() - 10 ); echo "moved";' >/dev/null
check "(setup) the window's expiry is now in the past; the two rows are still there before the event runs" \
  '[ "$(rl_rows)" = 2 ] && [ "$(ev "$rl_name_php"'"'"'echo (int) get_option( "_transient_timeout_" . $n ) < time() ? "past" : "future";'"'"')" = past ]'
# R100: the same event also removes expired used-token rows (mas_tk_) and leaves live ones.
tk_clear
ev '$z = "mas_tk_" . str_repeat( "0", 40 ); $f = "mas_tk_" . str_repeat( "f", 40 ); set_transient( $z, 1, 7200 ); update_option( "_transient_timeout_" . $z, time() - 10 ); set_transient( $f, 1, 7200 ); echo "planted";' >/dev/null
check "(setup) an expired and a live used-token pair are planted (4 mas_tk_ rows)" '[ "$(tk_rows)" = 4 ]'
wpx cron event run mas_rl_cleanup > "$TMP/cron-run.txt" 2>&1
RC_CRON=$?
check "wp cron event run mas_rl_cleanup succeeds" '[ "$RC_CRON" = 0 ]'
check "...and removed the expired rate-limit rows (rows left: $(rl_rows))" '[ "$(rl_rows)" = 0 ]'
check "...and removed the expired used-token pair, keeping the live one (mas_tk_ rows left: $(tk_rows))" \
  '[ "$(tk_rows)" = 2 ] && [ "$(tk_names | grep -c "mas_tk_ffffffffffffffffffffffffffffffffffffffff$")" = 2 ]'
tk_clear
check "the cron output shows no secret" 'no_secret_in "$TMP/cron-run.txt"'
# A booking submission also removes expired mas_rl_ rows, leaves live ones and leaves other transients alone.
ev '$z = "mas_rl_" . str_repeat( "0", 40 ); $f = "mas_rl_" . str_repeat( "f", 40 ); set_transient( $z, array( 1, time() ), 3600 ); update_option( "_transient_timeout_" . $z, time() - 10 ); set_transient( $f, array( 1, time() ), 3600 ); set_transient( "mas_other_keep", "x", 3600 ); update_option( "_transient_timeout_mas_other_keep", time() - 10 ); echo "planted";' >/dev/null
check "(setup) three rows are planted as pairs: an expired mas_rl_ one, a live mas_rl_ one, and an expired transient of another name" \
  '[ "$(rl_rows)" = 4 ] && [ "$(mariadb --socket="$SOCK" --batch --skip-column-names -e "SELECT COUNT(*) FROM maison_aurelia.wp_options WHERE option_name LIKE \"%mas\\_other\\_keep\"" 2>/dev/null)" = 2 ]'
ev '$z = "mas_tk_" . str_repeat( "0", 40 ); set_transient( $z, 1, 7200 ); update_option( "_transient_timeout_" . $z, time() - 10 ); echo "planted";' >/dev/null
check "(setup) an expired used-token pair is planted too" '[ "$(tk_rows)" = 2 ]'
python3 -I -B "$ROOT/tests/helpers/check_booking.py" one "$ORIGIN" "$MAIL_MARK" "$FORM_FR" "$FORM_EN" "$CONTACT_FR_ID" "$CONTACT_EN_ID" "$SITE_NAME" mail_sent fr > "$TMP/booking-cleanup.txt" 2>&1
tally "$TMP/booking-cleanup.txt"
rl_has() { mariadb --socket="$SOCK" --batch --skip-column-names -e "SELECT COUNT(*) FROM maison_aurelia.wp_options WHERE option_name LIKE '%$1'" 2>/dev/null; }
check "after one booking submission the expired mas_rl_ rows are gone (both rows), the live ones stay, the new address row exists, another transient is untouched" \
  '[ "$(rl_has "mas\\_rl\\_0000000000000000000000000000000000000000")" = 0 ] && [ "$(rl_has "mas\\_rl\\_ffffffffffffffffffffffffffffffffffffffff")" = 2 ] && [ "$(rl_has "mas\\_other\\_keep")" = 2 ] && [ "$(rl_rows)" = 4 ]'
check "R100: ...the expired used-token pair is gone and the request's own used-token pair exists (mas_tk_ rows: $(tk_rows))" \
  '[ "$(tk_names | grep -c "mas_tk_0000000000000000000000000000000000000000$")" = 0 ] && [ "$(tk_rows)" = 2 ]'
ev 'delete_transient( "mas_rl_" . str_repeat( "f", 40 ) ); delete_transient( "mas_other_keep" ); echo "removed";' >/dev/null
tk_clear
rl_clear
mail_delete
check "the test mail of this block was deleted from Mailpit again" '[ "$(mail_count)" = 0 ]'

echo "Booking form (Phase 4b): fail closed without a valid key, then works again"
# Tokens are minted first: one signed with the real key, one signed with an EMPTY key, one with a 62-character key, one with a
# 64-character uppercase key. With the constant missing or invalid every one of them must still be refused (a valid token is
# not enough). The tokens are not secrets; the key is never printed.
wpx config set MAS_FORM_RATE_LIMIT 1000 --type=constant --raw >/dev/null 2>&1
SHORT_KEY=$(printf 'ab%.0s' $(seq 1 31)); UPPER_KEY=$(printf 'AB%.0s' $(seq 1 32))
TK_REAL_FR=$(mint_token "$FORM_FR" 60 MAS_FORM_HMAC_KEY); TK_REAL_EN=$(mint_token "$FORM_EN" 60 MAS_FORM_HMAC_KEY)
TK_EMPTY=$(mint_token "$FORM_FR" 60 '""')
TK_SHORT=$(mint_token "$FORM_FR" 60 '"'"$SHORT_KEY"'"')
TK_UPPER=$(mint_token "$FORM_FR" 60 '"'"$UPPER_KEY"'"')
check "five tokens were minted (real key fr and en, empty key, 62-character key, uppercase key)" \
  '( for t in "$TK_REAL_FR" "$TK_REAL_EN" "$TK_EMPTY" "$TK_SHORT" "$TK_UPPER"; do printf "%s" "$t" | grep -qE "$TOKEN_RE" || exit 1; done )'
restore_key() { (cd "$P" && . scripts/lib/common.sh && mas_load_env && printf '%s\n' "$FORM_HMAC_KEY" | mas_wp eval-file "$P/scripts/wp/set-form-key.php" "$P/wp-config.php" --skip-wordpress >/dev/null 2>&1); }
key_ok() {
  (cd "$P" && . scripts/lib/common.sh && mas_load_env \
    && printf '%s\n' "$FORM_HMAC_KEY" | mas_wp eval 'echo defined( "MAS_FORM_HMAC_KEY" ) && is_string( MAS_FORM_HMAC_KEY ) && hash_equals( MAS_FORM_HMAC_KEY, trim( (string) fgets( STDIN ) ) ) ? "yes" : "no";' 2>/dev/null)
}
check "(before) the constant equals FORM_HMAC_KEY of .env.local (yes/no only)" '[ "$(key_ok)" = yes ]'
wpx config delete MAS_FORM_HMAC_KEY --type=constant >/dev/null 2>&1
fpm_settle
check "(setup) the constant MAS_FORM_HMAC_KEY is removed from the copy's wp-config.php" '[ "$(ev "echo defined( \"MAS_FORM_HMAC_KEY\" ) ? \"defined\" : \"missing\";")" = missing ]'
for run in "fr $TK_REAL_FR" "fr $TK_EMPTY" "en $TK_REAL_EN"; do
  python3 -I -B "$ROOT/tests/helpers/check_booking.py" one "$ORIGIN" "$MAIL_MARK" "$FORM_FR" "$FORM_EN" "$CONTACT_FR_ID" "$CONTACT_EN_ID" "$SITE_NAME" spam ${run%% *} ${run#* } > "$TMP/booking-closed.txt" 2>&1
  tally "$TMP/booking-closed.txt"
done
wpx config set MAS_FORM_HMAC_KEY "$SHORT_KEY" --type=constant >/dev/null 2>&1
fpm_settle
python3 -I -B "$ROOT/tests/helpers/check_booking.py" one "$ORIGIN" "$MAIL_MARK" "$FORM_FR" "$FORM_EN" "$CONTACT_FR_ID" "$CONTACT_EN_ID" "$SITE_NAME" spam fr "$TK_SHORT" > "$TMP/booking-closed.txt" 2>&1
tally "$TMP/booking-closed.txt"
wpx config set MAS_FORM_HMAC_KEY "$UPPER_KEY" --type=constant >/dev/null 2>&1
fpm_settle
python3 -I -B "$ROOT/tests/helpers/check_booking.py" one "$ORIGIN" "$MAIL_MARK" "$FORM_FR" "$FORM_EN" "$CONTACT_FR_ID" "$CONTACT_EN_ID" "$SITE_NAME" spam fr "$TK_UPPER" > "$TMP/booking-closed.txt" 2>&1
tally "$TMP/booking-closed.txt"
check "with the constant missing, 62 characters long, and 64 uppercase hex characters, no mail was sent (found by the marker: $(mail_count))" '[ "$(mail_count)" = 0 ]'
restore_key
fpm_settle
check "the constant is back: it equals FORM_HMAC_KEY of .env.local (yes/no only), and wp-config.php has mode 600" '[ "$(key_ok)" = yes ] && [ "$(stat -f %Lp "$P/wp-config.php")" = 600 ]'
python3 -I -B "$ROOT/tests/helpers/check_booking.py" one "$ORIGIN" "$MAIL_MARK" "$FORM_FR" "$FORM_EN" "$CONTACT_FR_ID" "$CONTACT_EN_ID" "$SITE_NAME" mail_sent en > "$TMP/booking-reopened.txt" 2>&1
tally "$TMP/booking-reopened.txt"
check "after the key is back, a valid English submission is accepted again (one mail)" '[ "$(mail_count)" = 1 ]'
check "no secret in the outputs of the fail-closed block, nor in the copy's theme, scripts or config" \
  'no_secret_in "$TMP/booking-closed.txt" && no_secret_in "$TMP/booking-reopened.txt" && ! grep -rlF -f "$TMP/secrets" "$P/scripts" "$P/config" "$P/wp-content/themes" "$P/wp-content/mu-plugins" "$P/content" 2>/dev/null | grep -q .'
rl_clear
wpx config set MAS_FORM_RATE_LIMIT 1000 --type=constant --raw >/dev/null 2>&1
fpm_settle
mail_delete
check "the test mail of this block was deleted from Mailpit again; the limit is high again for the browser block" \
  '[ "$(mail_count)" = 0 ] && [ "$(ev "echo MAS_FORM_RATE_LIMIT;")" = 1000 ]'

echo "Phase 3b-3: map shortcode and file, French typography rule, cookies"
check "the [mas_map] shortcode is registered by the theme" '[ "$(ev "echo shortcode_exists( \"mas_map\" ) ? \"yes\" : \"no\";")" = yes ]'
MAP_URL="$ORIGIN/wp-content/themes/maison-aurelia-child/assets/map-demo.svg"
curl -s -D "$TMP/map-headers.txt" -o "$TMP/map.svg" --noproxy '*' --max-time 15 "$MAP_URL"
check "the test Caddy serves map-demo.svg (200, image/svg+xml, nosniff)" \
  'grep -qiE "^HTTP/[0-9.]+ 200" "$TMP/map-headers.txt" && grep -qi "^content-type: image/svg+xml" "$TMP/map-headers.txt" && grep -qiE "^x-content-type-options: nosniff" "$TMP/map-headers.txt"'
check "the served map-demo.svg is the theme file" 'cmp -s "$TMP/map.svg" "$THEME/assets/map-demo.svg"'
check "French spacing rule self-test: a normal space before : ; ? ! is found; NBSP, U+202F, times and URLs are not" \
  'python3 -I -B -c "
import sys
sys.path.insert(0, sys.argv[1])
import check_pages as c
for t in (\"Qui ?\", \"a :b\", \"Voir ;\", \"Attention !\", \"x\ny :\"):
    assert c.french_spacing_problems(t), t
for t in (\"Qui ?\", \"a :b\", \"08:00–18:00\", \"http://127.0.0.1:8091/a?b=1\", \"Langues : français\"):
    assert not c.french_spacing_problems(t), t
" "$ROOT/tests/helpers"'
# D: the only cookie the site set was the Polylang one, pll_language; PLL_COOKIE false removes it. Header names only, no cookie jar.
# Phase 4a: this loop runs after the booking submissions above, so it also covers a page view after a submission.
for path in / /soins/ /la-clinique/ /contact/ /confidentialite/ /en/ /en/services/ /en/about/ /en/contact-us/ /en/privacy/; do
  curl -s -D "$TMP/cookie-hdr.txt" -o "$TMP/cookie-body.html" --noproxy '*' --max-time 20 "$ORIGIN$path"
  check "$path: status 200 and no Set-Cookie header (no cookie jar, header names only)" \
    'grep -qiE "^HTTP/[0-9.]+ 200" "$TMP/cookie-hdr.txt" && ! grep -qi "^set-cookie:" "$TMP/cookie-hdr.txt"'
done
curl -s --noproxy '*' --max-time 20 "$ORIGIN/en/" -o "$TMP/nocookie-en.html"
curl -s --noproxy '*' --max-time 20 "$ORIGIN/" -o "$TMP/nocookie-fr.html"
check "without any cookie /en/ answers with <html lang=\"en-GB\"> and / with lang=\"fr-FR\"" \
  'grep -qE "<html[^>]* lang=\"en-GB\"" "$TMP/nocookie-en.html" && grep -qE "<html[^>]* lang=\"fr-FR\"" "$TMP/nocookie-fr.html"'


echo "Browser: contrast, 375 px and 1440 px, keyboard focus (headless Chromium, axe-core)"
check "Playwright and axe-core are installed (run: npm install)" '[ -d "$ROOT/node_modules/playwright" ] && [ -d "$ROOT/node_modules/@axe-core/playwright" ]'
prepare_shots_dir "$SHOTS_DIR"
# Phase 4b: at 1440 px the browser also sends one real booking request per language (marker in MAIL_MARK, limit high).
(cd "$ROOT" && MAIL_MARK="$MAIL_MARK" node tests/helpers/browser-checks.mjs public "$ORIGIN" "$SHOTS_DIR") > "$TMP/browser.txt" 2>&1
tally "$TMP/browser.txt"
# R134: two more from the contact pages opened at localhost:PORT (one per language).
check "the browser sent exactly four real booking requests (fr and en at 127.0.0.1, fr and en at localhost): 4 mails with this run's marker (found $(mail_count))" '[ "$(mail_count)" = 4 ]'
check "the twelve real-submission checks ran (3 per language at 1440 px, at 127.0.0.1 and at localhost) and none ran at 375 px" \
  '[ "$(grep -c "real submission" "$TMP/browser.txt")" = 12 ] && [ "$(grep "real submission" "$TMP/browser.txt" | grep -c "localhost")" = 6 ] && ! grep "real submission" "$TMP/browser.txt" | grep -q "375"'
mail_delete
check "the four browser mails were deleted from Mailpit again (found by the marker only)" '[ "$(mail_count)" = 0 ]'
check "the browser script takes each screenshot once, in the clean state before the keyboard check (no later overwrite)" \
  '[ "$(grep -c "page.screenshot" "$ROOT/tests/helpers/browser-checks.mjs")" = 1 ]'
for s in fr-375 fr-1440 en-375 en-1440 $(for l in fr en; do for pg in services about contact privacy; do for w in 375 1440; do echo "$l-$pg-$w"; done; done; done); do
  check "screenshot $s.png saved" '[ "$(head -c 4 "$SHOTS_DIR/$s.png" 2>/dev/null | tail -c 3)" = PNG ]'
done

echo "Browser: the Elementor editor opens all ten pages"
if all_ids_found; then
  (cd "$ROOT" && sed -n 's/^WP_ADMIN_PASSWORD=//p' "$P/.env.local" | node tests/helpers/browser-checks.mjs editor "$ORIGIN" "$ADMIN_USER" ${ALL_IDS//,/ }) > "$TMP/editor.txt" 2>&1
else
  echo "FAIL the ten pages do not exist, so the editor cannot be opened" > "$TMP/editor.txt"
fi
tally "$TMP/editor.txt"
check "the editor check covered all ten pages (10 opened with widgets)" '[ "$(grep -c "^PASS the Elementor editor opens page" "$TMP/editor.txt")" = 10 ]'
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
check "the README has a Cookies section that names pll_language and PLL_COOKIE, says no analytics, and says no cookie banner is needed" \
  'python3 -I -c "
import re, sys
t = open(sys.argv[1], encoding=\"utf-8\").read()
m = re.search(r\"^## Cookies\\s*\\n(.*?)(?=^## |\\Z)\", t, re.S | re.M)
assert m, \"no Cookies section\"
x = m.group(1)
assert \"pll_language\" in x and \"PLL_COOKIE\" in x, \"names\"
assert re.search(r\"analytics\", x, re.I) and re.search(r\"third-party\", x, re.I), \"why\"
assert re.search(r\"no cookie banner|cookie banner is not needed|does not need a cookie banner|no banner\", x, re.I), \"banner\"
" "$ROOT/README.md"'
check "the README gives the working-site command for PLL_COOKIE with --raw and --type=constant, like install.sh (R84)" \
  'grep -qE "wp config set PLL_COOKIE false( --raw --type=constant| --type=constant --raw)" "$ROOT/README.md"'
check "the README says a native speaker must check the French texts" 'grep -qi "native" "$ROOT/README.md" && grep -qi "french" "$ROOT/README.md"'
# R100, R104, R106 and the known limitations R101-R103 (owner's decision 2026-12-06: documented, not fixed).
readme_booking() { python3 -I -c "
import re, sys
t = open(sys.argv[1], encoding=\"utf-8\").read()
m = re.search(r\"^## Booking form\\s*\\n(.*?)(?=^## |\\Z)\", t, re.S | re.M)
print(m.group(1) if m else \"\")
" "$ROOT/README.md"; }
# readme_sentence PATTERN...: true when one sentence of the README's Booking form section matches every pattern (case ignored).
readme_sentence() { readme_booking | python3 -I -c "
import re, sys
t = re.sub(r\"\\s+\", \" \", sys.stdin.read())
s = re.split(r\"(?<=[.;:])\\s+(?=[A-Z(\\x60-])\", t)
sys.exit(0 if any(all(re.search(p, x, re.I) for p in sys.argv[1:]) for x in s) else 1)
" "$@"; }
check "R100: the README says the form's token is single-use, and that a fingerprint of a used token is kept for at most 2 hours" \
  'readme_sentence "token" "single-use|used only once" && readme_sentence "fingerprint" "used token" "2 hours|two hours"'
check "R104: the README says bare domains and disguised links (hxxp, [.]) are refused as links" \
  'readme_sentence "bare domain" "link|refused" && readme_booking | grep -qF "hxxp" && readme_booking | grep -qF "[.]"'
check "R106: the README and the theme say the cleanup runs on a request that passes the field checks (the old wording is gone)" \
  'readme_sentence "expired" "deleted" "passes the field checks" && ! readme_booking | grep -qF "Expired entries are deleted by the next request and by" && ! grep -qiE "expired entries are deleted by every" "$THEME/inc/booking-form.php" && grep -qiE "passes? the field checks" "$THEME/inc/booking-form.php"'
check "R101-R103: the README lists the known limitations: parallel requests without a lock, IPv6 addresses in one /64, expired rows kept until the next check or WP-cron run, which needs a visit" \
  'readme_booking | grep -qiE "known limitations" && readme_sentence "parallel|at the same time" "lock" && readme_sentence "IPv6" "/64" && readme_sentence "expired" "database|row" "WP-cron" "visit"'
check "the working site and the real .env.local were not touched" '[ "$(snap_real)" = "$REAL_BEFORE" ]'

echo
echo "$PASS passed, $FAIL failed ($(( $(date +%s) - START_TIME )) seconds)"
[ "$FAIL" -eq 0 ]
