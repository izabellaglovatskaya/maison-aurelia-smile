#!/usr/bin/env bash
# Import the pages of content/ into WordPress (Elementor's own JSON export format), or export them back.
#   bash scripts/content.sh import [--force] [--dir DIR]
#   bash scripts/content.sh export [--dir DIR]
# DIR (default: content/) holds pages/NAME.LANG.json, menus.json, media/ and forms/NAME.LANG.json (Contact Form 7
# forms, created once and then updated in place with the same ID). WordPress must be installed
# (bash scripts/install.sh). The repository is the source of truth:
#   - import creates the pages, links the translations, sets the front page and builds the menus; if a page
#     already exists it refuses and changes nothing, unless --force is given (then the page is deleted and
#     imported again from the file);
#   - export writes the pages back to DIR/pages/, so a change made in the Elementor editor can be committed.
# Runs through mas_wp as the administrator of .env.local (no password is needed or shown).
set -euo pipefail
. "$(dirname "$0")/lib/common.sh"

usage() { mas_die "usage: bash scripts/content.sh import [--force] [--dir DIR] | export [--dir DIR]"; }
[ $# -ge 1 ] || usage
mode=$1; shift
case "$mode" in import | export) ;; *) usage ;; esac

force="" dir="$MAS_ROOT/content"
while [ $# -gt 0 ]; do
  case "$1" in
    --force) [ "$mode" = import ] || usage; force=force; shift ;;
    --dir) [ $# -ge 2 ] || usage; dir=$2; shift 2 ;;
    *) usage ;;
  esac
done
[ -d "$dir" ] || mas_die "directory not found: $dir"
dir=$(cd "$dir" && pwd)

mas_load_env
mas_wp core is-installed || mas_die "WordPress is not installed. Run first: bash scripts/install.sh"
mas_wp eval-file "$MAS_ROOT/scripts/wp/content.php" "$mode" "$dir" ${force:+"$force"} --user="$WP_ADMIN_USER"
