"""Facts about the rendered home pages (standard library only).

Usage: python3 -I check_pages.py ORIGIN SITE_NAME [MEDIA_JSON]
Fetches ORIGIN/ (French) and ORIGIN/en/ (English), prints one line per assertion: "PASS name" or "FAIL name".
Exit status 0 always; the caller counts the lines.
"""
import json
import re
import sys
import urllib.request
from html.parser import HTMLParser

VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"}
SKIP_TEXT = {"script", "style", "noscript", "template"}


class Node:
    def __init__(self, tag, attrs, parent):
        self.tag, self.attrs, self.parent = tag, dict(attrs), parent
        self.children, self.parts = [], []

    def classes(self):
        return (self.attrs.get("class") or "").split()

    def walk(self):
        yield self
        for c in self.children:
            yield from c.walk()

    def text(self):
        out = []
        for part in self.parts:
            out.append(part if isinstance(part, str) else part.text())
        return "".join(out)


class Tree(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.root = Node("#root", [], None)
        self.cur = self.root

    def handle_starttag(self, tag, attrs):
        n = Node(tag, [(k, v or "") for k, v in attrs], self.cur)
        self.cur.children.append(n)
        self.cur.parts.append(n)
        if tag not in VOID:
            self.cur = n

    def handle_endtag(self, tag):
        n = self.cur
        while n is not None and n.tag != tag:
            n = n.parent
        if n is not None and n.parent is not None:
            self.cur = n.parent

    def handle_data(self, data):
        if self.cur.tag not in SKIP_TEXT:
            self.cur.parts.append(data)


def visible_text(node):
    if node.tag in SKIP_TEXT:
        return ""
    return re.sub(r"\s+", " ", node.text()).strip()


OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def fetch(url):
    try:
        with OPENER.open(url, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except Exception:  # noqa: BLE001
        return 0, ""


def report(name, ok):
    print(("PASS " if ok else "FAIL ") + name)


def find(root, tag=None, cls=None):
    return [n for n in root.walk() if (tag is None or n.tag == tag) and (cls is None or cls in n.classes())]


FORBIDDEN = {
    "fr": r"meilleur|n°\s*1|num[ée]ro\s*1|sans douleur|indolore|garanti|100\s?%|leader|r[ée]sultats? (?:assur|certain)",
    "en": r"\bbest\b|no\.?\s*1\b|number one|\bpainless\b|guarantee|100\s?%|\bleading\b|\bperfect\b",
}
# Doctors are "demo profiles" only: no claim of a diploma, licence, certification or accreditation (any language).
CREDENTIALS = (r"dipl[ôo]m|\blicen[cs]|\bcertifi|\bagréé|\baccredit|board-certified")
# The privacy policy may legally mention a "licence" (for example of a software or a data licence).
CREDENTIALS_EXEMPT_PATHS = {"/confidentialite/", "/en/privacy/"}


def credential_claims(text, path):
    """Return the credential words found in text (empty for the privacy-policy pages)."""
    if path in CREDENTIALS_EXEMPT_PATHS:
        return []
    return [m.group(0) for m in re.finditer(CREDENTIALS, text, re.I)]


SYMPTOMS = {
    "fr": r"sympt[ôo]m|diagnostic|d[ée]crivez|douleur",
    "en": r"symptom|diagnos|describe your|\bpain\b",
}


GOLD_CLASSES = {"mas-icon", "mas-monogram", "mas-review__quote", "mas-gold-line", "mas-divider"}


def ancestors(node):
    n = node.parent
    while n is not None:
        yield n
        n = n.parent


def next_element(node):
    sib = node.parent.children if node.parent else []
    i = sib.index(node)
    return sib[i + 1] if i + 1 < len(sib) else None


def main(origin, site_name, media_path=None):
    media = {}
    if media_path:
        try:
            media = json.load(open(media_path, encoding="utf-8"))
        except Exception:  # noqa: BLE001
            media = {}
    spec = {
        "fr": dict(path="/", lang=r"^fr-FR$", other="en", other_path="/en/", demo="Démo",
                   rdemo="démo", appt="Prendre rendez-vous",
                   services=["Soins généraux", "Hygiène", "Implants", "esthétique"]),
        "en": dict(path="/en/", lang=r"^en-(US|GB)$", other="fr", other_path="/",
                   demo="Demo", rdemo="demo", appt="Book an appointment",
                   services=["General care", "Hygiene", "Implants", "Aesthetic"]),
    }
    for lang, s in spec.items():
        tag = "[%s]" % lang
        code, html = fetch(origin + s["path"])
        report("%s page returns 200" % tag, code == 200)
        tree = Tree()
        tree.feed(html)
        root = tree.root
        htmls = find(root, "html")
        report("%s html lang matches" % tag, bool(htmls) and re.match(s["lang"], htmls[0].attrs.get("lang", "")) is not None)
        body = (find(root, "body") or [root])[0]
        main_el = [n for n in find(root, "main") if n.attrs.get("id") == "content"]
        report("%s main#content exists (skip link target)" % tag, len(main_el) == 1)
        header = find(root, "header", "mas-header")
        footer = find(root, "footer", "mas-footer")
        report("%s header comes from the child theme (header.mas-header)" % tag, len(header) == 1)
        report("%s footer comes from the child theme (footer.mas-footer)" % tag, len(footer) == 1)
        links = [n for n in body.walk() if n.tag == "a"]
        report("%s the first link is the skip link to #content" % tag, bool(links) and links[0].attrs.get("href") == "#content" and "mas-skip-link" in links[0].classes())
        titles = [n for n in find(root, None, "mas-site-title")]
        report("%s the site name is shown in the header, in full" % tag,
               bool(titles) and visible_text(titles[0]) == site_name and bool(header) and titles[0] in list(header[0].walk()))
        navs = find(root, "nav")
        labels = [n.attrs.get("aria-label", "") for n in navs]
        report("%s at least two nav landmarks, each with its own aria-label" % tag, len(navs) >= 2 and all(labels) and len(set(labels)) == len(labels))
        report("%s exactly one h1" % tag, len(find(root, "h1")) == 1)
        notice = find(root, None, "mas-demo-notice")
        report("%s the demo notice is on the page and says %s" % (tag, s["demo"]), len(notice) == 1 and s["demo"] in visible_text(notice[0]))
        report("%s the demo notice is inside the header landmark" % tag, bool(notice) and bool(header) and notice[0] in list(header[0].walk()))
        sw = [n for n in find(root, "nav", "mas-lang")]
        sw_links = [n for n in (sw[0].walk() if sw else []) if n.tag == "a" and n.attrs.get("hreflang") == s["other"]]
        report("%s the language switcher leads to the %s version %s" % (tag, s["other"], s["other_path"]),
               len(sw_links) == 1 and sw_links[0].attrs.get("href") == origin + s["other_path"])
        report("%s the switcher marks the current language" % tag,
               any(n.attrs.get("aria-current") for n in (sw[0].walk() if sw else []) if n.tag == "a" and n.attrs.get("hreflang") == lang))
        menu = [n for n in find(root, "nav", "mas-nav")]
        menu_links = [n for n in (menu[0].walk() if menu else []) if n.tag == "a"]
        report("%s the primary menu (Polylang location) has a Home link to %s" % (tag, s["path"]),
               bool(menu_links) and menu_links[0].attrs.get("href") == origin + s["path"])
        reviews = find(root, None, "mas-review")
        report("%s at least 3 demo reviews, each visibly marked as demo" % tag,
               len(reviews) >= 3 and all(any(s["rdemo"] in visible_text(b).lower() for b in find(r, None, "mas-review__demo")) for r in reviews))
        # Gold finish (2026-12-05): every gold element is an empty, hidden decoration in its place.
        gold = [n for n in body.walk() if set(n.classes()) & GOLD_CLASSES]
        report("%s every gold element is empty and aria-hidden (%d)" % (tag, len(gold)),
               len(gold) >= 13 and all(n.attrs.get("aria-hidden") == "true" and not n.children and not visible_text(n) for n in gold))
        cards_row = find(root, None, "mas-service-cards")
        icons = [n for n in (cards_row[0].walk() if cards_row else []) if "mas-icon" in n.classes()]
        names = sorted(c for n in icons for c in n.classes() if c.startswith("mas-icon--"))
        report("%s each of the four service cards has its own icon (%s)" % (tag, " ".join(names)),
               names == ["mas-icon--brush", "mas-icon--implant", "mas-icon--sparkle", "mas-icon--tooth"])
        site_link = [n for n in (titles[0].walk() if titles else []) if n.tag == "a"]
        report("%s the header monogram is inside the site name link, which still reads only the site name" % tag,
               bool(site_link) and bool(find(site_link[0], "span", "mas-monogram")) and visible_text(site_link[0]) == site_name)
        fname = find(root, None, "mas-footer__name")
        report("%s the footer name has the monogram and still reads only the site name" % tag,
               bool(fname) and bool(find(fname[0], "span", "mas-monogram")) and visible_text(fname[0]) == site_name)
        report("%s each review has exactly one quotation mark decoration" % tag,
               bool(reviews) and all(len(find(r, None, "mas-review__quote")) == 1 for r in reviews))
        top_sections = [n for n in find(root, None, "mas-section") if not any("mas-section" in a.classes() for a in ancestors(n))]
        dividers = find(root, "span", "mas-divider")
        report("%s a divider element stands right before each top-level section (%d dividers, %d sections)" % (tag, len(dividers), len(top_sections)),
               len(top_sections) >= 4 and len(dividers) == len(top_sections)
               and all(next_element(d) is not None and "mas-section" in next_element(d).classes() for d in dividers))
        # Elementor lazy-loads the background images of later top-level containers (until they scroll into view), and
        # the gold is a background image: every section with gold inside opts out with Elementor's class e-no-lazyload.
        gold_marks = GOLD_CLASSES | {"mas-emergency", "mas-card-frame", "mas-hero__frame", "mas-btn-gold", "mas-review"}
        gold_sections = [n for n in top_sections if any(set(c.classes()) & gold_marks for c in n.walk())]
        report("%s every section with gold inside opts out of Elementor's lazy backgrounds (%d of %d)" % (tag, len(gold_sections), len(top_sections)),
               len(gold_sections) >= 4 and all("e-no-lazyload" in n.classes() for n in gold_sections))
        hero = find(root, None, "mas-hero")
        report("%s the hero is the first top-level section (its divider is the one hidden)" % tag,
               bool(top_sections) and "mas-hero" in top_sections[0].classes())
        frames = find(hero[0], None, "mas-hero__frame") if hero else []
        report("%s the hero h1 sits inside the passe-partout (mas-hero > mas-hero__frame)" % tag,
               len(hero) == 1 and len(frames) == 1 and len(find(frames[0], "h1")) == 1)
        gbtn = find(root, None, "mas-btn-gold")
        report("%s the gold-rimmed button is the hero call button (tel: link)" % tag,
               len(gbtn) == 1 and any(n.tag == "a" and n.attrs.get("href") == "tel:+41220000000" for n in gbtn[0].walk()))
        report("%s the line above the footer has the diamond variant" % tag,
               bool(footer) and any("mas-gold-line--diamond" in n.classes() for n in footer[0].children))
        emerg = find(root, None, "mas-emergency")
        report("%s the dental emergency block is there with the fictional phone link" % tag,
               len(emerg) == 1 and any(n.attrs.get("href") == "tel:+41220000000" for n in emerg[0].walk() if n.tag == "a"))
        mtext = visible_text(main_el[0]) if main_el else ""
        report("%s the hero has the appointment button %r" % (tag, s["appt"]), s["appt"] in mtext)
        report("%s the hero has a tel: link to +41 22 000 00 00" % tag,
               any(n.attrs.get("href") == "tel:+41220000000" for n in (main_el[0].walk() if main_el else []) if n.tag == "a"))
        report("%s the four services are listed" % tag, all(x in mtext for x in s["services"]))
        imgs = [n for n in (main_el[0].walk() if main_el else []) if n.tag == "img"]
        report("%s every image in the page content has a non-empty alt (%d images, at least 1)" % (tag, len(imgs)),
               len(imgs) >= 1 and all(n.attrs.get("alt", "").strip() for n in imgs))
        report("%s no video or picture element in the main content" % tag,
               not any(n.tag in ("picture", "video") for n in (main_el[0].walk() if main_el else [])))
        hero_imgs = [n for n in (hero[0].walk() if hero else []) if n.tag == "img"]
        want = media.get("clinic-treatment-room", {}).get("alt", {}).get(lang, "")
        report("%s the hero has exactly one photo with the %s alt text from media.json" % (tag, lang),
               len(hero_imgs) == 1 and bool(want) and hero_imgs[0].attrs.get("alt") == want)
        himg = hero_imgs[0] if len(hero_imgs) == 1 else None
        src = himg.attrs.get("src", "") if himg else ""
        report("%s the hero photo comes from this site's uploads and is a .webp file (%s)" % (tag, src[-40:]),
               src.startswith(origin + "/wp-content/uploads/") and re.search(r"\.webp$", src) is not None)
        report("%s the hero photo has width and height attributes" % tag,
               bool(himg) and himg.attrs.get("width", "").isdigit() and himg.attrs.get("height", "").isdigit())
        cands = [int(m) for m in re.findall(r"\s(\d+)w\b", (himg.attrs.get("srcset", "") if himg else ""))]
        report("%s the hero photo has a srcset with a candidate of 800w or less (%s)" % (tag, " ".join(map(str, cands))),
               bool(cands) and min(cands) <= 800)
        first = imgs[0] if imgs else None
        report("%s the first content image is not lazy-loaded" % tag,
               first is not None and first.attrs.get("loading", "").lower() != "lazy")
        ftext = visible_text(footer[0]) if footer else ""
        phones = re.findall(r"\+?\d[\d ]{7,}\d", ftext)
        report("%s the footer shows only the fictional phone +41 22 000 00 00" % tag, bool(phones) and all(p == "+41 22 000 00 00" for p in phones))
        emails = re.findall(r"[\w.+-]+@[\w.-]+", ftext)
        report("%s the footer shows only @example.com addresses" % tag, bool(emails) and all(e.endswith("@example.com") for e in emails))
        report("%s the footer has a fictional Geneva address and a copyright line" % tag, "Genève" in ftext and "©" in ftext)
        all_text = visible_text(body)
        report("%s no forbidden claim (best, No. 1, painless, guarantee ...)" % tag, re.search(FORBIDDEN[lang], all_text, re.I) is None)
        report("%s no claim of a diploma, licence, certification or accreditation" % tag,
               not credential_claims(all_text, s["path"]))
        report("%s no request for symptoms or a diagnosis" % tag, re.search(SYMPTOMS[lang], all_text, re.I) is None)
        report("%s the page says it is a fictional demo" % tag, bool(re.search(r"fictif|fictional", all_text, re.I)))
        report("%s no HTML comment of the editor leaks a path" % tag, "/Users/" not in html)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)
