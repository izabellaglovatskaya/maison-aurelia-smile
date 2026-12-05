"""Facts about the rendered pages: the four pages of each language (standard library only).

Usage: python3 -I check_pages.py ORIGIN SITE_NAME [MEDIA_JSON]
Fetches the four pages of each language (home, services, about, contact), prints one line per assertion: "PASS name" or "FAIL name".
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


# Phase 3b-2: prices and durations are told in general words only.
PRICE_RE = re.compile(r"\d[\d'\u2019 .,]*\s*(?:CHF|Fr\.|Fr\b|francs?|\u20ac|EUR)|(?:CHF|Fr\.|\u20ac|EUR)\s*\d", re.I)
DURATION_RE = re.compile(r"\d+\s*(?:min(?:utes?)?|heures?|hours?|h|jours?|days?|semaines?|weeks?|mois|months?)(?![\w\u00c0-\u017f])", re.I)


def price_amounts(text):
    """Return the price amounts (digits next to CHF, Fr., francs, euro sign or EUR) found in text."""
    return [m.group(0) for m in PRICE_RE.finditer(text)]


def numeric_durations(text):
    """Return the numeric durations (digits followed by a time unit, French or English) found in text."""
    return [m.group(0) for m in DURATION_RE.finditer(text)]


def norm(text):
    return text.replace("\u2019", "'").replace("\u00a0", " ")


NAV = {
    "fr": [("Accueil", "/"), ("Soins", "/soins/"), ("La clinique", "/la-clinique/"), ("Contact", "/contact/")],
    "en": [("Home", "/en/"), ("Services", "/en/services/"), ("About", "/en/about/"), ("Contact", "/en/contact-us/")],
}
PAGES = {  # key -> (fr path, en path)
    "home": ("/", "/en/"), "services": ("/soins/", "/en/services/"),
    "about": ("/la-clinique/", "/en/about/"), "contact": ("/contact/", "/en/contact-us/"),
}
CARE = ["care-dental-instruments", "care-hygiene-toothbrushes", "care-implant-model", "care-aesthetic-smile"]
DOCTORS = ["\u00c9lise Varenne", "Mathieu Delorme", "In\u00e8s Fontanel"]
LANG_SPEC = {
    "fr": dict(lang=r"^fr-FR$", other="en", demo="D\u00e9mo", rdemo="d\u00e9mo", appt="Prendre rendez-vous",
               appt_href="/contact/#rendez-vous", booking_id="rendez-vous", caption="Photo d'illustration",
               label="Profil de d\u00e9monstration", langs_word=r"Langues",
               services=["Soins g\u00e9n\u00e9raux", "Hygi\u00e8ne", "Implants", "esth\u00e9tique"]),
    "en": dict(lang=r"^en-(US|GB)$", other="fr", demo="Demo", rdemo="demo", appt="Book an appointment",
               appt_href="/en/contact-us/#appointment", booking_id="appointment", caption="Illustrative photo",
               label="Demo profile", langs_word=r"Languages",
               services=["General care", "Hygiene", "Implants", "Aesthetic"]),
}


def main(origin, site_name, media_path=None):
    media = {}
    if media_path:
        try:
            media = json.load(open(media_path, encoding="utf-8"))
        except Exception:  # noqa: BLE001
            media = {}
    for lang, ls in LANG_SPEC.items():
        for key, paths in PAGES.items():
            idx = 0 if lang == "fr" else 1
            s = dict(ls, path=paths[idx], other_path=paths[1 - idx], key=key)
            check_page(origin, site_name, media, lang, s)


def check_page(origin, site_name, media, lang, s):
    key = s["key"]
    home = key == "home"
    tag = "[%s]" % lang if home else "[%s %s]" % (lang, key)
    if True:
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
        sw_all = [n for n in (sw[0].walk() if sw else []) if n.tag == "a"]
        report("%s the switcher marks the current language with aria-current=\"page\" (and only it)" % tag,
               len(sw_all) == 2 and [n.attrs.get("aria-current") for n in sw_all if n.attrs.get("hreflang") == lang] == ["page"]
               and [n.attrs.get("aria-current") for n in sw_all if n.attrs.get("hreflang") != lang] == [None])
        menu = [n for n in find(root, "nav", "mas-nav")]
        menu_links = [n for n in (menu[0].walk() if menu else []) if n.tag == "a"]
        report("%s the primary menu has the four links %s" % (tag, ", ".join(l for l, _ in NAV[lang])),
               [(visible_text(n), n.attrs.get("href")) for n in menu_links] == [(l, origin + h) for l, h in NAV[lang]])
        report("%s exactly one menu link has aria-current=\"page\", the link to %s" % (tag, s["path"]),
               [n.attrs.get("href") for n in menu_links if n.attrs.get("aria-current") == "page"] == [origin + s["path"]]
               and sum(1 for n in menu_links if "aria-current" in n.attrs) == 1)
        reviews = find(root, None, "mas-review")
        if home:
            report("%s at least 3 demo reviews, each visibly marked as demo" % tag,
                   len(reviews) >= 3 and all(any(s["rdemo"] in visible_text(b).lower() for b in find(r, None, "mas-review__demo")) for r in reviews))
        # Gold finish (2026-12-05): every gold element is an empty, hidden decoration in its place.
        gold = [n for n in body.walk() if set(n.classes()) & GOLD_CLASSES]
        report("%s every gold element is empty and aria-hidden (%d)" % (tag, len(gold)),
               len(gold) >= (13 if home else 1) and all(n.attrs.get("aria-hidden") == "true" and not n.children and not visible_text(n) for n in gold))
        if home:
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
        if home:
            report("%s each review has exactly one quotation mark decoration" % tag,
                   bool(reviews) and all(len(find(r, None, "mas-review__quote")) == 1 for r in reviews))
        top_sections = [n for n in find(root, None, "mas-section") if not any("mas-section" in a.classes() for a in ancestors(n))]
        dividers = find(root, "span", "mas-divider")
        report("%s a divider element stands right before each top-level section (%d dividers, %d sections)" % (tag, len(dividers), len(top_sections)),
               len(top_sections) >= (4 if home else 2) and len(dividers) == len(top_sections)
               and all(next_element(d) is not None and "mas-section" in next_element(d).classes() for d in dividers))
        # Elementor lazy-loads the background images of later top-level containers (until they scroll into view), and
        # the gold is a background image: every section with gold inside opts out with Elementor's class e-no-lazyload.
        gold_marks = GOLD_CLASSES | {"mas-emergency", "mas-card-frame", "mas-hero__frame", "mas-btn-gold", "mas-review"}
        gold_sections = [n for n in top_sections if any(set(c.classes()) & gold_marks for c in n.walk())]
        report("%s every section with gold inside opts out of Elementor's lazy backgrounds (%d of %d)" % (tag, len(gold_sections), len(top_sections)),
               len(gold_sections) >= (4 if home else 1) and all("e-no-lazyload" in n.classes() for n in gold_sections))
        report("%s every top-level section opts out of Elementor's lazy backgrounds (%d)" % (tag, len(top_sections)),
               bool(top_sections) and all("e-no-lazyload" in n.classes() for n in top_sections))
        hero = find(root, None, "mas-hero")
        if home:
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
        mtext = visible_text(main_el[0]) if main_el else ""
        mwalk = list(main_el[0].walk()) if main_el else []
        if home:
            emerg = find(root, None, "mas-emergency")
            report("%s the dental emergency block is there with the fictional phone link" % tag,
                   len(emerg) == 1 and any(n.attrs.get("href") == "tel:+41220000000" for n in emerg[0].walk() if n.tag == "a"))
            report("%s the hero has the appointment button %r" % (tag, s["appt"]), s["appt"] in mtext)
            report("%s the hero has a tel: link to +41 22 000 00 00" % tag,
                   any(n.attrs.get("href") == "tel:+41220000000" for n in mwalk if n.tag == "a"))
            report("%s the four services are listed" % tag, all(x in mtext for x in s["services"]))
        imgs = [n for n in mwalk if n.tag == "img"]
        wants_img = key in ("home", "services", "about")
        report("%s every image in the page content has a non-empty alt (%d images)" % (tag, len(imgs)),
               (len(imgs) >= 1 or not wants_img) and all(n.attrs.get("alt", "").strip() for n in imgs))
        report("%s no video or picture element in the main content" % tag, not any(n.tag in ("picture", "video") for n in mwalk))
        # Phase 3b-2 (item 9): the alt text of every photo is the one of its language from media.json.
        def key_of(img):
            hits = [k for k in media if k in (img.attrs.get("src", "") + " " + img.attrs.get("data-src", ""))]
            return max(hits, key=len) if hits else None
        wrong = [n.attrs.get("src", "")[-30:] for n in imgs
                 if key_of(n) is None or n.attrs.get("alt") != media[key_of(n)].get("alt", {}).get(lang)]
        report("%s every photo has the %s alt text of its media.json entry (wrong: %s)" % (tag, lang, " ".join(wrong) or "none"),
               bool(media) and not wrong)
        if home:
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
               (first is not None or not wants_img) and (first is None or first.attrs.get("loading", "").lower() != "lazy"))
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
        report("%s no price amount (digits next to CHF, Fr., francs, euro, EUR): %s" % (tag, " | ".join(price_amounts(all_text)) or "none"),
               not price_amounts(all_text))
        report("%s no numeric duration (digits followed by min, heure, jour, semaine, mois, hour, day, week, month ...): %s" % (tag, " | ".join(numeric_durations(all_text)) or "none"),
               not numeric_durations(all_text))
        report("%s the page says it is a fictional demo" % tag, bool(re.search(r"fictif|fictional", all_text, re.I)))
        report("%s no HTML comment of the editor leaks a path" % tag, "/Users/" not in html)

        # Phase 3b-2 (R46): links.
        all_links = [n for n in body.walk() if n.tag == "a"]
        bad = [n.attrs.get("href") for n in all_links if n.attrs.get("href", "").strip() in ("", "#")]
        report("%s no link anywhere is empty, missing or a bare # (%d links)" % (tag, len(all_links)), bool(all_links) and not bad)
        ids = {n.attrs["id"] for n in body.walk() if n.attrs.get("id")}
        frag = [n.attrs["href"] for n in all_links if n.attrs.get("href", "").startswith("#") and len(n.attrs["href"]) > 1]
        report("%s every in-page #fragment link points to an element id on the page (%s)" % (tag, " ".join(frag)),
               all(f[1:] in ids for f in frag))
        def rel(h):
            return h[len(origin):] if h.startswith(origin) else h
        appt = [n for n in all_links if s["appt"] in visible_text(n)]
        if key != "contact":
            report("%s the page has an appointment button %r" % (tag, s["appt"]), len(appt) >= 1)
        report("%s every appointment button leads to %s (%d found)" % (tag, s["appt_href"], len(appt)),
               all(rel(n.attrs.get("href", "")) == s["appt_href"] for n in appt))
        if key == "contact":
            blk = [n for n in body.walk() if n.attrs.get("id") == s["booking_id"]]
            report("%s the page has an element with the id %s" % (tag, s["booking_id"]), len(blk) == 1)
            bl = blk[0] if len(blk) == 1 else Node("#none", [], None)
            btext = visible_text(bl)
            hl = [n for n in bl.walk() if n.tag in ("h2", "h3")]
            report("%s the booking block has a heading" % tag, bool(hl) and bool(visible_text(hl[0])))
            report("%s the booking block has the tel:+41220000000 link" % tag,
                   any(n.tag == "a" and n.attrs.get("href") == "tel:+41220000000" for n in bl.walk()))
            report("%s the booking block has the mailto:contact@example.com link" % tag,
                   any(n.tag == "a" and n.attrs.get("href") == "mailto:contact@example.com" for n in bl.walk()))
            report("%s the booking block says the details are fictional, for the demo" % tag,
                   re.search(r"fictif|fictional", btext, re.I) is not None and re.search(r"d[ée]mo", btext, re.I) is not None)

        # Phase 3b-2: photos with captions.
        def caption_of(img):
            for a in ancestors(img):
                if a.tag == "figure":
                    caps = [n for n in a.walk() if n.tag == "figcaption"]
                    return norm(visible_text(caps[0])) if caps else None
            return None
        if key == "services":
            by = {key_of(n): n for n in imgs}
            report("%s the four care photos are on the page, in order" % tag, [key_of(n) for n in imgs] == CARE)
            report("%s at least 5 h2 headings (four sections and the FAQ)" % tag, len(find(root, "h2")) >= 5)
            report("%s the illustrative care photo has the figcaption %r and the other three have none" % (tag, s["caption"]),
                   len(by) == 4 and caption_of(by["care-aesthetic-smile"]) == s["caption"]
                   and all(caption_of(by[k]) is None for k in CARE[:3]))
            det = [n for n in mwalk if n.tag == "details"]
            report("%s the FAQ has at least 5 <details> elements (%d)" % (tag, len(det)), len(det) >= 5)
            report("%s every <details> starts with a non-empty <summary>" % tag,
                   len(det) >= 5 and all(d.children and d.children[0].tag == "summary" and visible_text(d.children[0]) for d in det))
        if key == "about":
            by = {key_of(n): n for n in imgs}
            report("%s the photos clinic-reception, clinic-violet-room and team-implant-demonstration are on the page" % tag,
                   {"clinic-reception", "clinic-violet-room", "team-implant-demonstration"} <= set(by))
            report("%s the team photo has the figcaption %r" % (tag, s["caption"]),
                   "team-implant-demonstration" in by and caption_of(by["team-implant-demonstration"]) == s["caption"])
            docs = find(root, None, "mas-doctor")
            report("%s exactly 3 mas-doctor profiles, with the names %s" % (tag, ", ".join(DOCTORS)),
                   [[visible_text(h) for h in find(d, "h3")] for d in docs] == [[n] for n in DOCTORS])
            report("%s each profile shows the label %r and the languages spoken" % (tag, s["label"]),
                   len(docs) == 3 and all(s["label"] in visible_text(d) and re.search(s["langs_word"], visible_text(d)) for d in docs))
            report("%s each profile has a role besides name, languages and label" % tag,
                   len(docs) == 3 and all(len([n for n in d.walk() if n.tag in ("p", "div", "span") and any(isinstance(x, str) and x.strip() for x in n.parts)]) >= 3 for d in docs))
            report("%s no image inside a profile (no portraits)" % tag, len(docs) == 3 and not any(find(d, "img") for d in docs))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)
