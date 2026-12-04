"""Find every resource a page loads from outside one origin (standard library only).

Usage: python3 -I external_refs.py PAGE_URL ORIGIN        (example ORIGIN: http://127.0.0.1:8091)

Counted as a load reference: script src, link href for stylesheet / preload / modulepreload / prefetch /
prerender / icon / apple-touch-icon / manifest / dns-prefetch / preconnect, img src and srcset, source src and
srcset, iframe / embed / video / audio / track src, video poster, object data, inline style="..." and <style>
url() and @import, and url() / @import inside every same-origin CSS file the page loads (followed
recursively). Plain <a href>, <form action> and <link rel=canonical|alternate|...> are navigation or
metadata, not loads, and are ignored. Inline scripts are scanned for a short list of known third-party hosts.

Prints one line per problem, then a summary line:  REFS=<n> CSS=<n> EXTERNAL=<n> FETCH_ERRORS=<n>
Exit status 0 only if EXTERNAL and FETCH_ERRORS are both 0 and at least one reference was checked.
"""
import os
import re
import sys
import urllib.request
from html.parser import HTMLParser
from urllib.parse import urljoin, urlsplit

LOAD_RELS = {"stylesheet", "preload", "modulepreload", "prefetch", "prerender", "icon", "shortcut",
             "apple-touch-icon", "apple-touch-icon-precomposed", "mask-icon", "manifest", "dns-prefetch",
             "preconnect"}
KNOWN_BAD_HOSTS = ("s.w.org", "fonts.googleapis.com", "fonts.gstatic.com", "gravatar.com", "wordpress.org",
                   "elementor.com", "rankmath.com", "cloudflare", "jsdelivr", "unpkg.com", "googletagmanager",
                   "google-analytics", "youtube.com", "facebook.net", "mixpanel")
URL_RE = re.compile(r"""url\(\s*(?:"([^"]*)"|'([^']*)'|([^)\s'"]*))\s*\)""", re.I)
IMPORT_RE = re.compile(r"""@import\s+(?:"([^"]+)"|'([^']+)')""", re.I)


def css_refs(text):
    refs = []
    for m in URL_RE.finditer(text):
        refs.append(next(g for g in m.groups() if g is not None))
    for m in IMPORT_RE.finditer(text):
        refs.append(next(g for g in m.groups() if g is not None))
    return [r.strip() for r in refs if r.strip()]


def srcset_urls(value):
    return [part.strip().split()[0] for part in value.split(",") if part.strip()]


class Page(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.refs = []          # (kind, url)
        self.inline_scripts = []
        self._in_style = False
        self._in_script = False
        self._buf = []

    def add(self, kind, url):
        if url:
            self.refs.append((kind, url.strip()))

    def handle_starttag(self, tag, attrs):
        a = {k: (v or "") for k, v in attrs}
        if "style" in a:
            for u in css_refs(a["style"]):
                self.add("style-attr", u)
        if tag == "link":
            rels = set(a.get("rel", "").lower().split())
            if rels & LOAD_RELS:
                self.add("link", a.get("href"))
                for u in srcset_urls(a.get("imagesrcset", "")):
                    self.add("link-imagesrcset", u)
        elif tag == "script":
            self.add("script", a.get("src"))
            self._in_script = True
            self._buf = []
        elif tag == "style":
            self._in_style = True
            self._buf = []
        elif tag in ("img", "source"):
            self.add(tag, a.get("src"))
            for u in srcset_urls(a.get("srcset", "")):
                self.add(tag + "-srcset", u)
        elif tag in ("iframe", "embed", "video", "audio", "track", "input"):
            if tag != "input" or a.get("type", "").lower() == "image":
                self.add(tag, a.get("src"))
            self.add(tag + "-poster", a.get("poster"))
        elif tag == "object":
            self.add("object", a.get("data"))

    def handle_data(self, data):
        if self._in_style or self._in_script:
            self._buf.append(data)

    def handle_endtag(self, tag):
        if tag == "style" and self._in_style:
            for u in css_refs("".join(self._buf)):
                self.add("style-block", u)
            self._in_style = False
        elif tag == "script" and self._in_script:
            self.inline_scripts.append("".join(self._buf))
            self._in_script = False


# No proxy: ask the local server itself, whatever http_proxy is set to.
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def fetch(url):
    request = urllib.request.Request(url)
    cookie = os.environ.get("EXTERNAL_REFS_COOKIE")  # optional: a logged-in session for admin pages
    if cookie:
        request.add_header("Cookie", cookie)
    with OPENER.open(request, timeout=20) as r:
        return r.read().decode("utf-8", "replace")


def main(page_url, origin):
    allowed = urlsplit(origin).netloc
    problems = 0
    errors = 0
    checked = 0
    css_seen = set()
    queue = []

    def judge(kind, raw, base):
        nonlocal problems, checked
        if raw.startswith(("data:", "#", "about:", "javascript:")):
            return None
        full = urljoin(base, raw)
        parts = urlsplit(full)
        checked += 1
        if parts.scheme not in ("http", "https") or parts.netloc != allowed:
            problems += 1
            print("EXTERNAL %s %s (in %s)" % (kind, full, base))
            return None
        return full

    html = fetch(page_url)
    page = Page()
    page.feed(html)
    for kind, raw in page.refs:
        full = judge(kind, raw, page_url)
        if full and (kind in ("link", "style-block", "style-attr")) and urlsplit(full).path.endswith(".css"):
            queue.append(full)
    for script in page.inline_scripts:
        for host in KNOWN_BAD_HOSTS:
            if host in script:
                problems += 1
                print("EXTERNAL inline-script mentions %s (in %s)" % (host, page_url))
    while queue:
        css_url = queue.pop()
        if css_url in css_seen:
            continue
        css_seen.add(css_url)
        try:
            text = fetch(css_url)
        except Exception as exc:  # noqa: BLE001 - report every kind of failure
            errors += 1
            print("FETCH_ERROR %s (%s)" % (css_url, exc.__class__.__name__))
            continue
        for raw in css_refs(text):
            full = judge("css", raw, css_url)
            if full and urlsplit(full).path.endswith(".css"):
                queue.append(full)

    print("REFS=%d CSS=%d EXTERNAL=%d FETCH_ERRORS=%d" % (checked, len(css_seen), problems, errors))
    return 0 if (problems == 0 and errors == 0 and checked > 0) else 1


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    sys.exit(main(sys.argv[1], sys.argv[2]))
