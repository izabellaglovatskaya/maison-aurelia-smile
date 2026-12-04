"""Check that each given woff2 font has a glyph for every French character (fontTools).

Usage: python -I check_glyphs.py FONT.woff2 [FONT.woff2 ...]     (needs fonttools and brotli)
Prints one line per missing character; exit status 0 only if every font covers every character.
"""
import sys

from fontTools.ttLib import TTFont

FRENCH = "éèêëàâçùûôîïœæ«»ÉÈÊËÀÂÇÙÛÔÎÏŒÆ"
TYPOGRAPHY = "’“”–—…€"  # apostrophe, quotes, dashes, ellipsis, euro (prices are in CHF; the euro sign is common)

bad = 0
if len(sys.argv) < 2:
    print(__doc__)
    sys.exit(2)
for path in sys.argv[1:]:
    cmap = TTFont(path).getBestCmap()
    missing = [c for c in FRENCH + TYPOGRAPHY if ord(c) not in cmap]
    for c in missing:
        print("MISSING %s U+%04X in %s" % (c, ord(c), path))
    bad += len(missing)
    print("CHECKED %s: %d characters, %d missing" % (path, len(FRENCH + TYPOGRAPHY), len(missing)))
sys.exit(1 if bad else 0)
