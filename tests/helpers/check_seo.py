#!/usr/bin/env python3
"""SEO checks (Phase 5): the ten pages' titles and descriptions, hreflang, canonical, the Dentist structured data and
the sitemap. Prints one line per assertion: "PASS name" or "FAIL name"; exit status 0 always (the caller counts).

Usage: python3 -I -B check_seo.py ORIGIN CONTENT_DIR
  ORIGIN       the site, for example http://127.0.0.1:8091 (an isolated copy) or http://127.0.0.1:8090 (the working site)
  CONTENT_DIR  the repository's content/ folder: pages/NAME.LANG.json hold the expected "seo" title and description

Every check is printed even when the site does not answer (it is then a FAIL), so the number of lines is fixed:
  python3 -I -B tests/helpers/check_seo.py http://127.0.0.1:1 content | grep -c "^PASS \\|^FAIL "
"""
import html
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from html.parser import HTMLParser

OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
LANGS = ("fr", "en")
PAGES = {  # name -> (fr path, en path)
    "home": ("/", "/en/"),
    "services": ("/soins/", "/en/services/"),
    "about": ("/la-clinique/", "/en/about/"),
    "contact": ("/contact/", "/en/contact-us/"),
    "privacy": ("/confidentialite/", "/en/privacy/"),
}
TITLE_LEN = (15, 60)
DESC_LEN = (70, 160)
DEMO_WORD = {"fr": r"\bd[ée]mo|\bfictive?s?\b", "en": r"\bdemo|\bfictional\b"}
# Rule 11: no claim without evidence (fr and en), no diploma or licence claims.
FORBIDDEN = r"\bmeilleur|\bbest\b|n[°o]\s?1\b|number one|\bgaranti|\bguarantee|sans douleur|painless|dipl[oô]m|licen[cs]e|certifi|accr[ée]dit"
# The clinic's fictional data, as the site shows it (theme strings and the contact page).
CLINIC = {
    "name": "Maison Aurelia Smile",
    "telephone": "+41 22 000 00 00",
    "email": "contact@example.com",
    "streetAddress": "Rue de l\u2019Exemple 1",
    "postalCode": "1200",
    "addressLocality": "Gen\u00e8ve",
    "addressCountry": "CH",
}
WEEKDAYS = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"]


def report(name, ok):
    print(("PASS " if ok else "FAIL ") + name)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


NOFOLLOW = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect)


def fetch_raw(url):
    """Status, Location header and body of one request, without following a redirect."""
    try:
        with NOFOLLOW.open(url, timeout=30) as r:
            return r.status, r.headers.get("Location", ""), r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.headers.get("Location", ""), e.read().decode("utf-8", "replace")
    except Exception:  # noqa: BLE001
        return 0, "", ""


def fetch(url):
    try:
        with OPENER.open(url, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except Exception:  # noqa: BLE001 - any failure is a FAIL of the checks that use it
        return 0, ""


class Head(HTMLParser):
    """The tags of <head> that matter here, and the JSON-LD scripts."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.title, self.in_title, self.metas, self.links, self.ld, self.in_ld = None, False, [], [], [], False

    def handle_starttag(self, tag, attrs):
        a = {k: (v or "") for k, v in attrs}
        if tag == "title" and self.title is None:
            self.in_title, self.title = True, ""
        elif tag == "meta":
            self.metas.append(a)
        elif tag == "link":
            self.links.append(a)
        elif tag == "script" and a.get("type") == "application/ld+json":
            self.in_ld = True
            self.ld.append("")

    def handle_endtag(self, tag):
        if tag == "title":
            self.in_title = False
        elif tag == "script":
            self.in_ld = False

    def handle_data(self, data):
        if self.in_title:
            self.title += data
        if self.in_ld:
            self.ld[-1] += data

    def meta(self, key, value):
        return [m.get("content", "") for m in self.metas if m.get(key) == value]


def expected_seo(content_dir, name, lang):
    try:
        data = json.load(open(os.path.join(content_dir, "pages", "%s.%s.json" % (name, lang)), encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    seo = data.get("seo")
    return seo if isinstance(seo, dict) else {}


def french_spacing_ok(text):
    """French typography: a no-break space (U+00A0 or U+202F) before : ; ? ! and never a plain space."""
    return re.search(r"(?:^|[^\u00a0\u202f])[:;?!]", re.sub(r"https?://\S+|\d:\d", "", text)) is None


def types_of(node):
    t = node.get("@type", [])
    return t if isinstance(t, list) else [t]


def ld_nodes(blocks):
    """All nodes of the JSON-LD blocks (@graph flattened); None when a block is not valid JSON."""
    out = []
    for b in blocks:
        try:
            d = json.loads(b)
        except ValueError:
            return None
        for item in (d if isinstance(d, list) else [d]):
            if isinstance(item, dict):
                out.extend(n for n in item.get("@graph", [item]) if isinstance(n, dict))
    return out


def check_dentist(tag, lang, nodes, origin):
    dentists = [n for n in (nodes or []) if "Dentist" in types_of(n)]
    report("%s the structured data is valid JSON and holds exactly one Dentist node (found %d)" % (tag, len(dentists)),
           nodes is not None and len(dentists) == 1)
    d = dentists[0] if len(dentists) == 1 else {}
    report("%s no node of type Person is left (the knowledge graph is the clinic, not a person)" % tag,
           nodes is not None and not any("Person" in types_of(n) for n in nodes))
    blob = json.dumps(nodes or [])
    report("%s no Article node and no author: a page is not an article, and the admin's user name and /author/ address are not published" % tag,
           nodes is not None and not any("Article" in types_of(n) or "author" in n for n in nodes) and "/author/" not in blob)
    addr = d.get("address") if isinstance(d.get("address"), dict) else {}
    report("%s Dentist: the fictional name, telephone and email of the site (%s, %s, %s)" % (tag, d.get("name"), d.get("telephone"), d.get("email")),
           all(d.get(k) == CLINIC[k] for k in ("name", "telephone", "email")))
    report("%s Dentist: a PostalAddress with the fictional street, postcode, town and country CH" % tag,
           addr.get("@type") == "PostalAddress" and all(addr.get(k) == CLINIC[k] for k in ("streetAddress", "postalCode", "addressLocality", "addressCountry")))
    specs = d.get("openingHoursSpecification") or []
    specs = specs if isinstance(specs, list) else [specs]
    days = sorted(day for s in specs if isinstance(s, dict) for day in (s.get("dayOfWeek") if isinstance(s.get("dayOfWeek"), list) else [s.get("dayOfWeek")]))
    report("%s Dentist: opening hours Monday to Friday 08:00-18:00, closed at the weekend (as on the contact page)" % tag,
           bool(specs) and all(isinstance(s, dict) and s.get("@type") == "OpeningHoursSpecification" and s.get("opens") == "08:00" and s.get("closes") == "18:00" for s in specs)
           and days == sorted(WEEKDAYS))
    # R118 (owner, 2026-12-06): the pages show no prices, so the structured data has no price range either.
    report("%s Dentist: no priceRange (the pages show no prices) (%r)" % (tag, d.get("priceRange")), bool(d) and "priceRange" not in d)
    report("%s Dentist: its description says the clinic is fictional, in the page language" % tag,
           isinstance(d.get("description"), str) and re.search(DEMO_WORD[lang], d.get("description", ""), re.I) is not None)
    home = origin + ("/" if lang == "fr" else "/en/")
    report("%s Dentist: its url is the home page of the page language (%s)" % (tag, d.get("url")), d.get("url") in (home, home.rstrip("/")))


def main(origin, content_dir):
    origin = origin.rstrip("/")
    titles, descs = {}, {}
    # Static: the repository's SEO texts.
    for name in PAGES:
        for lang in LANGS:
            tag = "[%s.%s json]" % (name, lang)
            seo = expected_seo(content_dir, name, lang)
            t, d = seo.get("title"), seo.get("description")
            report("%s has seo.title (%d-%d characters) and seo.description (%d-%d characters)" % ((tag,) + TITLE_LEN + DESC_LEN),
                   isinstance(t, str) and TITLE_LEN[0] <= len(t) <= TITLE_LEN[1] and isinstance(d, str) and DESC_LEN[0] <= len(d) <= DESC_LEN[1])
            text = "%s %s" % (t or "", d or "")
            report("%s the description says the site is a demo / the clinic is fictional, in its language" % tag,
                   isinstance(d, str) and re.search(DEMO_WORD[lang], d, re.I) is not None)
            report("%s no forbidden claim (best, No. 1, guaranteed, painless, diploma, licence, certified) in the title or description" % tag,
                   bool(t) and re.search(FORBIDDEN, text, re.I) is None)
            if lang == "fr":
                report("%s French typography: a no-break space before : ; ? ! and the typographic apostrophe" % tag,
                       bool(t) and french_spacing_ok(text) and "'" not in text)
            titles[(name, lang)], descs[(name, lang)] = t, d
    report("[json] the ten titles are all different and the ten descriptions are all different",
           len(set(titles.values())) == 10 and len(set(descs.values())) == 10 and None not in titles.values())

    # Live: every page.
    for name, paths in PAGES.items():
        urls = {lang: origin + p for lang, p in zip(LANGS, paths)}
        for lang in LANGS:
            tag = "[%s %s]" % (lang, paths[LANGS.index(lang)])
            seo = expected_seo(content_dir, name, lang)
            status, body = fetch(urls[lang])
            h = Head()
            try:
                h.feed(body[: body.find("</head>")] if "</head>" in body else body)
            except Exception:  # noqa: BLE001
                pass
            title = html.unescape((h.title or "").strip())
            report("%s status 200 and <title> is the page's seo.title (%r)" % (tag, title[:70]), status == 200 and bool(seo.get("title")) and title == seo.get("title"))
            desc = h.meta("name", "description")
            report("%s exactly one meta description, equal to the page's seo.description" % tag, len(desc) == 1 and desc[0] == seo.get("description"))
            report("%s og:title and og:description are the same title and description" % tag,
                   h.meta("property", "og:title") == [seo.get("title")] and h.meta("property", "og:description") == [seo.get("description")])
            canon = [l.get("href") for l in h.links if l.get("rel") == "canonical"]
            report("%s canonical is the page's own address (%s)" % (tag, " ".join(canon) or "none"), canon == [urls[lang]])
            alts = [(l.get("hreflang"), l.get("href")) for l in h.links if l.get("rel") == "alternate" and l.get("hreflang")]
            langs = sorted(a for a, _ in alts)
            report("%s hreflang links: exactly fr, en and x-default, once each (found: %s)" % (tag, " ".join(langs) or "none"), langs == sorted(["fr", "en", "x-default"]))
            got = dict(alts)
            report("%s hreflang fr and en point to the two language versions, x-default to the French one" % tag,
                   got.get("fr") == urls["fr"] and got.get("en") == urls["en"] and got.get("x-default") == urls["fr"])
            check_dentist(tag, lang, ld_nodes(h.ld), origin)
            labels = [m.get("content", "") for m in h.metas if m.get("name", "").startswith("twitter:label")]
            report("%s no \"Written by\" sharing tag (twitter:label/data with the author's name); labels: %s" % (tag, " | ".join(labels) or "none"),
                   status == 200 and not any(re.search(r"written by|[ée]crit par|r[ée]dig[ée] par|auteur|author", l, re.I) for l in labels))
            if status == 200 and title:
                titles[("live",) + (name, lang)] = title
    live_titles = [v for k, v in titles.items() if k[0] == "live"]
    report("[live] the ten pages have ten different titles (%d different of %d)" % (len(set(live_titles)), len(live_titles)), len(set(live_titles)) == 10)

    # The administrator's user name is not published (author archives, REST users, oEmbed).
    status, loc, _ = fetch_raw(origin + "/?author=1")
    report("/?author=1 does not lead to an author archive (status %s, Location %s)" % (status, loc or "none"),
           status in (301, 302, 404) and "/author/" not in loc and status != 0)
    status, _, body = fetch_raw(origin + "/wp-json/wp/v2/users")
    report("/wp-json/wp/v2/users does not list users to a visitor (status %s)" % status, status in (401, 403, 404))
    status, _, body = fetch_raw(origin + "/wp-json/oembed/1.0/embed?url=" + urllib.parse.quote(origin + "/", safe=""))
    try:
        emb = json.loads(body)
    except ValueError:
        emb = None
    report("the oEmbed answer for the home page has no author_name or author_url (status %s)" % status,
           status == 200 and isinstance(emb, dict) and "author_name" not in emb and "author_url" not in emb)

    # Sitemap and robots.txt.
    status, idx = fetch(origin + "/sitemap_index.xml")
    locs = re.findall(r"<loc>([^<]+)</loc>", idx)
    report("sitemap_index.xml answers 200 and lists only the page sitemap (found: %s)" % (" ".join(l.replace(origin, "") for l in locs) or "none"),
           status == 200 and locs == [origin + "/page-sitemap.xml"])
    status, pages = fetch(origin + "/page-sitemap.xml")
    plocs = sorted(html.unescape(l) for l in re.findall(r"<loc>([^<]+)</loc>", pages))
    want = sorted(origin + p for paths in PAGES.values() for p in paths)
    report("page-sitemap.xml lists exactly the ten pages, French and English (%d listed)" % len(plocs), status == 200 and plocs == want)
    status, robots = fetch(origin + "/robots.txt")
    report("robots.txt names the sitemap (Sitemap: %s/sitemap_index.xml)" % origin,
           status == 200 and re.search(r"(?mi)^Sitemap:\s*" + re.escape(origin + "/sitemap_index.xml") + r"\s*$", robots) is not None)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
