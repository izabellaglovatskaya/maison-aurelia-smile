#!/usr/bin/env python3
"""Speed checks in the markup (Phase 6): which scripts and styles each public page loads, and how its images load.
Prints one line per assertion: "PASS name" or "FAIL name"; exit status 0 always (the caller counts).

Usage: python3 -I -B check_perf.py ORIGIN
  ORIGIN  the site, for example http://127.0.0.1:8091 (an isolated copy) or http://127.0.0.1:8090 (the working site)

What is checked on each of the ten pages:
  - no jQuery, jQuery Migrate, jQuery UI, Elementor frontend scripts or Hello Elementor's frontend script: the pages use
    only containers, headings, text, images, buttons and shortcodes, which need no script on the site (the Elementor
    editor still loads them; the content suite opens every page in the editor);
  - Contact Form 7's script and style only on the two contact pages;
  - every image has width and height (no layout shift), every uploaded photo is WebP;
  - at most one image is loaded early (fetchpriority="high", not lazy): the first photo at the top of the page; every
    other image has loading="lazy", written once;
  - the three fonts of the first screen (Inter 400 and 600, Cormorant Garamond 700) are preloaded, so the text does
    not move when they arrive (R130: layout shift).

Every check is printed even when the site does not answer (it is then a FAIL), so the number of lines is fixed:
  python3 -I -B tests/helpers/check_perf.py http://127.0.0.1:1 | grep -c "^PASS \\|^FAIL "
"""
import re
import sys
import urllib.request
from html.parser import HTMLParser

OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
PAGES = {  # path -> (has the booking form, has a photo at the top that loads early)
    "/": (False, True),
    "/en/": (False, True),
    "/soins/": (False, True),
    "/en/services/": (False, True),
    "/la-clinique/": (False, True),
    "/en/about/": (False, True),
    "/contact/": (True, False),
    "/en/contact-us/": (True, False),
    "/confidentialite/": (False, False),
    "/en/privacy/": (False, False),
}
# Script handles (WordPress prints them as id="HANDLE-js") that no public page needs.
NOT_NEEDED = {
    "jQuery": ("jquery-core",),
    "jQuery Migrate": ("jquery-migrate",),
    "jQuery UI": ("jquery-ui-core",),
    "the Elementor frontend scripts": ("elementor-webpack-runtime", "elementor-frontend-modules", "elementor-frontend"),
    "Hello Elementor's frontend script": ("hello-theme-frontend",),
}
CF7 = ("swv-js", "contact-form-7-js", "contact-form-7-css")
PRELOAD_FONTS = ("inter-latin-400-normal.woff2", "inter-latin-600-normal.woff2", "cormorant-garamond-latin-700-normal.woff2")


def report(name, ok):
    print(("PASS " if ok else "FAIL ") + name)


def fetch(url):
    try:
        with OPENER.open(url, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except Exception:  # noqa: BLE001 - any failure is a FAIL of the checks that use it
        return 0, ""


class Assets(HTMLParser):
    """Collects the ids of script and link elements and every img with its raw attribute list."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.ids = set()
        self.imgs = []
        self.preloads = []

    def handle_starttag(self, tag, attrs):
        if tag in ("script", "link", "style"):
            for k, v in attrs:
                if k == "id" and v:
                    self.ids.add(v)
        elif tag == "img":
            self.imgs.append(attrs)
        if tag == "link":
            d = dict(attrs)
            if d.get("rel") == "preload":
                self.preloads.append(d)

    handle_startendtag = handle_starttag


def check_page(origin, path, has_form, has_top_photo):
    tag = f"[{path}]"
    status, body = fetch(origin + path)
    report(f"{tag} answers 200 ({status})", status == 200)
    a = Assets()
    if body:
        a.feed(body)
    ok = status == 200
    for label, handles in NOT_NEEDED.items():
        found = [h for h in handles if f"{h}-js" in a.ids]
        report(f"{tag} {label} not loaded ({' '.join(found) or 'none'})", ok and not found)
    cf7 = [i for i in CF7 if i in a.ids]
    if has_form:
        report(f"{tag} Contact Form 7's script and style are loaded for the form ({' '.join(cf7) or 'none'})",
               ok and len(cf7) == len(CF7))
    else:
        report(f"{tag} Contact Form 7's script and style are not loaded on a page without the form ({' '.join(cf7) or 'none'})",
               ok and not cf7)

    imgs = a.imgs
    no_size = [dict(i).get("src", "?") for i in imgs if not dict(i).get("width") or not dict(i).get("height")]
    report(f"{tag} every image has width and height ({len(imgs)} images; without: {' '.join(no_size) or 'none'})",
           ok and not no_size)
    uploads = [dict(i).get("src", "") for i in imgs if "/wp-content/uploads/" in dict(i).get("src", "")]
    not_webp = [u for u in uploads if not re.search(r"\.webp(?:\?|$)", u)]
    report(f"{tag} every uploaded photo is WebP ({len(uploads)} photos; other: {' '.join(not_webp) or 'none'})",
           ok and not not_webp)
    dup = [dict(i).get("src", "?") for i in imgs if len({k for k, _ in i}) != len(i)]
    report(f"{tag} no image has an attribute written twice ({' '.join(dup) or 'none'})", ok and not dup)

    early = [i for i in imgs if dict(i).get("fetchpriority") == "high"]
    if has_top_photo:
        first = imgs[0] if imgs else []
        report(f"{tag} the first image (the photo at the top) loads early: fetchpriority=high, not lazy "
               f"({len(early)} early images)",
               ok and len(early) == 1 and early[0] is first and dict(first).get("loading") != "lazy")
    else:
        report(f"{tag} no image loads early on a page without a photo at the top ({len(early)} early images)",
               ok and not early)
    fonts = [p.get("href", "").split("?")[0].rsplit("/", 1)[-1] for p in a.preloads
             if p.get("as") == "font" and p.get("type") == "font/woff2" and "crossorigin" in p
             and "/themes/maison-aurelia-child/assets/fonts/" in p.get("href", "")]
    report(f"{tag} the three first-screen fonts are preloaded as font/woff2 with crossorigin, each once ({' '.join(fonts) or 'none'})",
           ok and sorted(fonts) == sorted(PRELOAD_FONTS))
    rest = [i for i in imgs if dict(i).get("fetchpriority") != "high"]
    eager = [dict(i).get("src", "?").rsplit("/", 1)[-1] for i in rest if dict(i).get("loading") != "lazy"]
    report(f"{tag} every other image is lazy-loaded ({len(rest)} images; not lazy: {' '.join(eager) or 'none'})",
           ok and not eager)


def main():
    origin = sys.argv[1].rstrip("/")
    for path, (has_form, has_top_photo) in PAGES.items():
        check_page(origin, path, has_form, has_top_photo)


if __name__ == "__main__":
    main()
