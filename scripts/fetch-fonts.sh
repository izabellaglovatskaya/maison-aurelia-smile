#!/usr/bin/env bash
# Fetch the self-hosted fonts from the @fontsource npm packages (SIL Open Font License 1.1) into the
# child theme. Run it only to update the fonts: the woff2 files are tracked in git, and nothing at
# run time needs npm or the network.
#   Inter                  400, 600   latin subset
#   Cormorant Garamond     500, 600, 700   latin subset
# The latin subset holds all French letters (U+00C0-00FF, U+0152-0153) and the punctuation of
# French typography; tests/install-isolated.test.sh checks the glyphs with fontTools.
# npm only downloads the tarballs (npm pack runs no package script); they are unpacked in a temporary directory.
# Usage: bash scripts/fetch-fonts.sh
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DEST="$ROOT/wp-content/themes/maison-aurelia-child/assets/fonts"
INTER_VERSION="5.3.0"
CORMORANT_VERSION="5.3.0"

command -v npm >/dev/null 2>&1 || { echo "Error: npm is not installed" >&2; exit 1; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$DEST"

# fetch PACKAGE VERSION PREFIX LICENCE_NAME WEIGHT...
fetch() {
  local pkg=$1 version=$2 prefix=$3 licence=$4 weight
  shift 4
  mkdir -p "$TMP/$prefix"
  (cd "$TMP/$prefix" && npm pack --silent --ignore-scripts "@fontsource/$pkg@$version" >/dev/null \
    && tar -xzf ./*.tgz)
  for weight in "$@"; do
    cp "$TMP/$prefix/package/files/$prefix-latin-$weight-normal.woff2" "$DEST/"
  done
  cp "$TMP/$prefix/package/LICENSE" "$DEST/$licence"
}
fetch inter "$INTER_VERSION" inter OFL-Inter.txt 400 600
fetch cormorant-garamond "$CORMORANT_VERSION" cormorant-garamond OFL-Cormorant-Garamond.txt 500 600 700
echo "Fonts written to $DEST"
