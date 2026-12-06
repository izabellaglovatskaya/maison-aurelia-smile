"""Facts about the rendered pages: the five pages of each language (standard library only).

Usage: python3 -I check_pages.py ORIGIN SITE_NAME [MEDIA_JSON]
Fetches the five pages of each language (home, services, about, contact, privacy), prints one line per assertion: "PASS name" or "FAIL name".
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


# Phase 3b-3 (E): French typography. A space before : ; ? ! is a non-breaking space (U+00A0 or U+202F), never a
# normal one. visible_text() cannot be used for this: Python's \s also matches U+00A0, so it hides the difference.
LOOSE_PUNCT_RE = re.compile(r"[ \t\r\n][:;?!]")


def french_spacing_problems(text):
    """Return the places (a few characters around each) where a normal space or a line break stands before : ; ? !"""
    return [text[max(0, m.start() - 12):m.end() + 1].replace("\n", "\\n") for m in LOOSE_PUNCT_RE.finditer(text)]


def raw_text_and_attributes(root):
    """All the text of the page without any whitespace folding, plus alt, title and aria-label values."""
    parts = [root.text()]
    for n in root.walk():
        for a in ("alt", "title", "aria-label"):
            if n.attrs.get(a):
                parts.append(n.attrs[a])
    return "\n".join(parts)


def text_between(node, start_tag_text, stop_tags=("h1", "h2", "h3")):
    """Text in document order after the first heading whose text is start_tag_text, up to the next heading."""
    out, state = [], {"on": False, "done": False}

    def go(n):
        if state["done"]:
            return
        for part in n.parts:
            if state["done"]:
                return
            if isinstance(part, str):
                if state["on"]:
                    out.append(part)
            else:
                if part.tag in stop_tags:
                    if state["on"]:
                        state["done"] = True
                        return
                    if visible_text(part).replace("\u00a0", " ") == start_tag_text:
                        state["on"] = True
                        continue
                if state["on"]:
                    out.append(" ")  # an element boundary (<br>, <p>) separates words
                go(part)

    go(node)
    return re.sub(r"\s+", " ", "".join(out)).strip()


def text_before_first_h2(node):
    out, state = [], {"done": False}

    def go(n):
        for part in n.parts:
            if state["done"]:
                return
            if isinstance(part, str):
                out.append(part)
            elif part.tag == "h2":
                state["done"] = True
                return
            else:
                go(part)

    go(node)
    return re.sub(r"\s+", " ", "".join(out)).strip()


NAV = {
    "fr": [("Accueil", "/"), ("Soins", "/soins/"), ("La clinique", "/la-clinique/"), ("Contact", "/contact/")],
    "en": [("Home", "/en/"), ("Services", "/en/services/"), ("About", "/en/about/"), ("Contact", "/en/contact-us/")],
}
PAGES = {  # key -> (fr path, en path); privacy is not in the menu (Phase 3b-3)
    "home": ("/", "/en/"), "services": ("/soins/", "/en/services/"),
    "about": ("/la-clinique/", "/en/about/"), "contact": ("/contact/", "/en/contact-us/"),
    "privacy": ("/confidentialite/", "/en/privacy/"),
}
THEME_URL = "/wp-content/themes/maison-aurelia-child"
# Phase 3b-3 (A, B, C): expected texts per language.
P3 = {
    "fr": dict(hours_h="Horaires", access_h="Acc\u00e8s", map_cap="Plan sch\u00e9matique (fictif)", map_alt_end=r"fictif\W*$",
               map_alt_kind=r"plan|sch\u00e9mat", privacy_h1="Politique de confidentialit\u00e9", footer_link="Politique de confidentialit\u00e9",
               footer_href="/confidentialite/", notice=(r"juriste", r"mod[e\u00e8]le"), law=(r"\bLPD\b", r"\bRGPD\b"),
               no_cookie=r"(?:aucun|pas de|sans)\s+cookies?", no_analytics=r"(?:aucun|aucune|pas d['\u2019]|pas de|sans)\s*(?:outils?\s+d['\u2019]\s*)?(?:analy\w+|statistiques?|mesures?\s+d['\u2019]audience)",
               h2s=[r"responsable", r"donn[e\u00e9]es", r"cookie", r"conserv|dur[e\u00e9]e", r"droits", r"contact"],
               login_cookies=r"cookies? de connexion", retention_h="Dur\u00e9e de conservation",
               no_keep=r"aucune donn[ée]e n['\u2019]est conserv[ée]e"),
    "en": dict(hours_h="Opening hours", access_h="Getting here", map_cap="Schematic map (fictional)", map_alt_end=r"fictional\W*$",
               map_alt_kind=r"map", privacy_h1="Privacy policy", footer_link="Privacy policy",
               footer_href="/en/privacy/", notice=(r"lawyer", r"template"), law=(r"\bFADP\b|Data Protection Act", r"\bGDPR\b"),
               no_cookie=r"(?:no|without)\s+cookies?|(?:does|do) not (?:set|use)(?: any)? cookies?", no_analytics=r"no\s+(?:analytics|tracking|statistics)|without\s+(?:analytics|tracking)",
               h2s=[r"controller", r"data", r"cookie", r"retention|how long|keep", r"rights", r"contact"],
               login_cookies=r"login cookies?", retention_h="How long we keep data",
               no_keep=r"keeps? no data|no data is kept"),
}
def sentences(text):
    """Split text (HTML tags are dropped) into sentences at . ! ? followed by a space."""
    text = re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", text)).strip()
    return [x.strip() for x in re.split(r"(?<=[.!?])\s+", text) if x.strip()]


def has_sentence(text, *patterns):
    """True when ONE sentence of text matches every pattern (case-insensitive)."""
    return any(all(re.search(p, s, re.I) for p in patterns) for s in sentences(text))


# Phase 4a (R87, owner's decisions): what the privacy policy says now that the booking form exists. Each tuple is a list
# of patterns that must all match in ONE sentence of the section (fields: each pattern anywhere in the section).
#   fields     the form's fields are named: name, email, phone, language, service, message
#   sent       a submission is sent by email to the clinic's mailbox ONLY
#   not_stored the submission is NOT stored in the site's database
#   health     health information written in the message goes only into that email and is not stored in the database
#   kept       (retention) the email is kept by the clinic
#   periods    (retention) the real periods are for a lawyer
#   gone       wording that must be gone from the whole page (the old "no active form" text and the invented "preferred time")
# The IP-address and rate-limit wording comes in Phase 4b, not here.
P4 = {
    "fr": dict(data_h="Donn\u00e9es collect\u00e9es", retention_h="Dur\u00e9e de conservation",
               fields=(r"\bnom\b", r"e-?mail|courriel", r"t[\u00e9e]l[\u00e9e]phone", r"langue", r"soin|service", r"message"),
               sent=(r"envoy[\u00e9e]", r"e-?mail|courriel", r"clinique", r"uniquement|seulement|exclusivement"),
               not_stored=(r"\bpas\b|\baucun", r"enregistr|conserv|stock", r"base de donn[\u00e9e]es"),
               health=(r"sant[\u00e9e]", r"e-?mail|courriel", r"base de donn[\u00e9e]es", r"\bpas\b|\baucun"),
               kept=(r"e-?mail|courriel", r"conserv", r"clinique"), periods=(r"dur[\u00e9e]es?", r"juriste"),
               gone=r"aucun formulaire actif|aucun formulaire\b|ajout[\u00e9e] plus tard|moment souhait[\u00e9e]|pas de formulaire actif"),
    "en": dict(data_h="Data we collect", retention_h="How long we keep data",
               fields=(r"\bname\b", r"e-?mail", r"phone", r"language", r"service", r"message"),
               sent=(r"\bsent\b", r"e-?mail", r"clinic", r"\bonly\b"),
               not_stored=(r"\bnot\b|\bnever\b|\bno\b", r"stored|saved|kept", r"database"),
               health=(r"health", r"e-?mail", r"database", r"\bnot\b"),
               kept=(r"e-?mail", r"\bkept\b", r"clinic"), periods=(r"periods?", r"lawyer"),
               gone=r"no active form|added later|preferred time"),
}
# Phase 4b: what the privacy policy says about the IP address (rate limit, 5 requests per hour). Each tuple is a list of
# patterns that must all match in ONE sentence of the page's main text.
#   ip_hash    the IP address is kept only as a keyed hash (HMAC / empreinte / hachage with a secret key), at most one hour,
#              together with the number of requests, for protection against abuse
#   ip_not_raw the IP address itself is not stored
P4B = {
    "fr": dict(ip_hash=(r"adresse IP|\bIP\b", r"empreinte|hachage|hach[\u00e9e]|HMAC", r"cl[\u00e9e] secr[\u00e8e]te",
                        r"(?:une|1) heure|60 minutes", r"au plus|au maximum|maximum|maximale|pas plus|jusqu|ne d[\u00e9e]passe",
                        r"nombre|compteur|compt", r"abus|prot[\u00e9e]ger|protection"),
               ip_not_raw=(r"adresse IP|\bIP\b", r"\bpas\b|\bjamais\b|\baucun", r"enregistr|conserv|stock",
                           r"elle-m[\u00ea]me|elle m[\u00ea]me|en clair|brute?\b|telle quelle|comme telle")),
    "en": dict(ip_hash=(r"IP address|\bIP\b", r"hash|HMAC|fingerprint", r"secret key", r"(?:one|1) hour|60 minutes",
                        r"at most|maximum|up to|no longer than|no more than|not (?:more|longer)",
                        r"count|number of|counter", r"abuse|protect"),
               ip_not_raw=(r"IP address|\bIP\b", r"\bnot\b|\bnever\b|\bnor\b", r"stored|saved|kept|recorded",
                           r"itself|raw|plain|as such|in clear")),
}
# The honeypot and the signed time token of the booking form (Phase 4b). R100: the token is single-use and has a random
# part: TIME.NONCE.SIGNATURE (10 digits, 16 hex, 64 hex).
HP_NAME = "mas-website"
TS_NAME = "_mas_ts"
TS_VALUE = r"^[0-9]{10}\.[a-f0-9]{16}\.[a-f0-9]{64}$"
# The booking form on the contact page (Phase 4a): the fixed field names, the hint without health words, the consent.
FORM_FIELDS = ["your-name", "your-email", "your-phone", "contact-language", "service", "your-message", "consent"]
FORM_SERVICES = {
    "fr": ["Soins g\u00e9n\u00e9raux", "Hygi\u00e8ne", "Implants", "Dentisterie esth\u00e9tique"],
    "en": ["General care", "Hygiene", "Implants", "Aesthetic dentistry"],
}
FORM_SPEC = {
    "fr": dict(privacy="/confidentialite/", hint=r"ne pas (?:indiquer|donner|mentionner)[^.;]*sant[\u00e9e]", radio_labels=["Fran\u00e7ais", "English"],
               old=r"formulaire de rendez-vous en ligne sera ajout"),
    "en": dict(privacy="/en/privacy/", hint=r"do not (?:include|give|provide|share)[^.;]*health", radio_labels=["Fran\u00e7ais", "English"],
               old=r"online appointment form will be added"),
}
HIDDEN_LABEL_CLASSES = {"screen-reader-text", "sr-only", "mas-sr-only", "visually-hidden", "wpcf7-screen-reader-response"}
LABEL_SKIP = {"select", "option", "textarea", "input", "script", "style"}


def label_own_text(label):
    """The text of a <label> without the controls inside it (a select's options are not the label)."""
    out = []

    def go(n):
        for part in n.parts:
            if isinstance(part, str):
                out.append(part)
            elif part.tag not in LABEL_SKIP:
                go(part)

    go(label)
    return re.sub(r"\s+", " ", "".join(out).replace("\u00a0", " ")).strip()


def visible_label(label):
    """True for a label with text that is not hidden from sighted users by a known class or an inline style."""
    chain = [label] + list(ancestors(label))
    for n in chain:
        if set(n.classes()) & HIDDEN_LABEL_CLASSES or re.search(r"display\s*:\s*none|visibility\s*:\s*hidden", n.attrs.get("style", ""), re.I):
            return False
        if "hidden" in n.attrs:
            return False
    return bool(label_own_text(label))


def control_labelled(ctl, root):
    """True when the form control has a visible <label>: a wrapping label, or label[for=id]."""
    for a in ancestors(ctl):
        if a.tag == "label" and visible_label(a):
            return True
    cid = ctl.attrs.get("id")
    return bool(cid) and any(n.tag == "label" and n.attrs.get("for") == cid and visible_label(n) for n in root.walk())


def group_labelled(ctl, root):
    """A radio group is named by a fieldset with a legend, or by role=radiogroup with aria-labelledby to visible text."""
    for a in ancestors(ctl):
        if a.tag == "fieldset":
            lg = [n for n in a.children if n.tag == "legend"]
            if lg and visible_label(lg[0]):
                return True
        if a.attrs.get("role") == "radiogroup" and a.attrs.get("aria-labelledby"):
            ids = a.attrs["aria-labelledby"].split()
            tgt = [n for n in root.walk() if n.attrs.get("id") in ids]
            if tgt and all(visible_text(t) for t in tgt):
                return True
    return False


def form_text_and_attrs(form):
    """Everything a visitor reads in the form: text (NBSP kept), option texts, and placeholder/value/title/aria-label."""
    parts = [form.text()]
    for n in form.walk():
        for a in ("placeholder", "title", "aria-label"):
            if n.attrs.get(a):
                parts.append(n.attrs[a])
        if n.tag == "input" and n.attrs.get("type") in ("submit", "button") and n.attrs.get("value"):
            parts.append(n.attrs["value"])
    return "\n".join(parts)


CARE = ["care-dental-instruments", "care-hygiene-toothbrushes", "care-implant-model", "care-aesthetic-smile"]
DOCTORS = ["\u00c9lise Varenne", "Mathieu Delorme", "In\u00e8s Fontanel"]
LANG_SPEC = {
    "fr": dict(lang=r"^fr-FR$", other="en", demo="D\u00e9mo", rdemo="d\u00e9mo", appt="Prendre rendez-vous",
               appt_href="/contact/#rendez-vous", booking_id="rendez-vous", caption="Photo d’illustration",
               label="Profil de d\u00e9monstration", langs_word=r"Langues",
               services=["Soins g\u00e9n\u00e9raux", "Hygi\u00e8ne", "Implants", "esth\u00e9tique"]),
    "en": dict(lang=r"^en-GB$", other="fr", demo="Demo", rdemo="demo", appt="Book an appointment",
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
    if key == "privacy":  # not in the menu: no menu link is current
        report("%s no menu link has aria-current (the privacy page is not in the menu)" % tag,
               sum(1 for n in menu_links if "aria-current" in n.attrs) == 0)
    else:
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
    # The privacy page is plain text: it may have no gold inside a section (the implementer confirms).
    report("%s every section with gold inside opts out of Elementor's lazy backgrounds (%d of %d)" % (tag, len(gold_sections), len(top_sections)),
           len(gold_sections) >= (4 if home else 0 if key == "privacy" else 1) and all("e-no-lazyload" in n.classes() for n in gold_sections))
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
    # The drawn map (figure.mas-map, Phase 3b-3) is an image of the theme, not a photo of media.json.
    photos = [n for n in imgs if not any(a.tag == "figure" and "mas-map" in a.classes() for a in ancestors(n))]
    wants_img = key in ("home", "services", "about", "contact")
    report("%s every image in the page content has a non-empty alt (%d images)" % (tag, len(imgs)),
           (len(imgs) >= 1 or not wants_img) and all(n.attrs.get("alt", "").strip() for n in imgs))
    report("%s no video or picture element in the main content" % tag, not any(n.tag in ("picture", "video") for n in mwalk))
    # Phase 3b-2 (item 9): the alt text of every photo is the one of its language from media.json.
    def key_of(img):
        hits = [k for k in media if k in (img.attrs.get("src", "") + " " + img.attrs.get("data-src", ""))]
        return max(hits, key=len) if hits else None
    wrong = [n.attrs.get("src", "")[-30:] for n in photos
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
    first = photos[0] if photos else None
    # On the contact page photo 9 is far below the top, so it must be lazy (R82); every other photo page keeps the rule.
    if key == "contact":
        report("%s photo 9 (below the fold) is lazy-loaded (R82)" % tag,
               first is not None and first.attrs.get("loading", "").lower() == "lazy")
    else:
        report("%s the first content photo is not lazy-loaded" % tag,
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
    if key not in ("contact", "privacy"):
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
        report("%s the booking block shows the fictional address Rue de l’Exemple 1, 1200 Genève (R79)" % tag,
               "Rue de l’Exemple 1" in btext and "1200 Genève" in btext)

        # Phase 4a: the booking form (Contact Form 7), rendered by [mas_booking_form] inside the booking block.
        fs = FORM_SPEC[lang]
        all_forms = [n for n in body.walk() if n.tag == "form"]
        forms = [n for n in all_forms if "wpcf7-form" in n.classes()]
        report("%s the page has exactly one <form> and it is a Contact Form 7 form (%d forms)" % (tag, len(all_forms)),
               len(all_forms) == 1 and len(forms) == 1)
        fm = forms[0] if len(forms) == 1 else Node("#none", [], None)
        report("%s the form is inside the booking block (id %s)" % (tag, s["booking_id"]), len(forms) == 1 and fm in list(bl.walk()))
        report("%s the form posts to this site (its action is a relative address or starts with %s)" % (tag, origin),
               len(forms) == 1 and (fm.attrs.get("action", "").startswith(("/", "#", origin))))
        report("%s the old sentence that a form will be added soon is gone" % tag, re.search(fs["old"], btext, re.I) is None)
        # The honeypot (Phase 4b, by name) and hidden inputs (CF7's own and _mas_ts) are not fields of the visitor.
        fields = [n for n in fm.walk() if n.tag in ("input", "select", "textarea") and n.attrs.get("type") not in ("hidden", "submit", "button")
                  and n.attrs.get("name") != HP_NAME]
        names = []
        for n in fields:
            if n.attrs.get("name") not in names:
                names.append(n.attrs.get("name"))
        report("%s the form has exactly the fields %s, in this order (found: %s)" % (tag, " ".join(FORM_FIELDS), " ".join(map(str, names))),
               names == FORM_FIELDS)

        def of(name):
            return [n for n in fields if n.attrs.get("name") == name]
        kinds = {"your-name": ("input", "text"), "your-email": ("input", "email"), "your-phone": ("input", "tel"),
                 "your-message": ("textarea", None), "service": ("select", None), "consent": ("input", "checkbox")}
        # Phase 4b: the honeypot and the signed time token.
        wraps = [n for n in fm.walk() if "mas-hp" in n.classes()]
        hp_inputs = [n for n in fm.walk() if n.tag == "input" and n.attrs.get("name") == HP_NAME]
        w0 = wraps[0] if len(wraps) == 1 else None
        inner = [n for n in (w0.walk() if w0 else []) if n.tag == "input" and n.attrs.get("name") == HP_NAME]
        labs = [n for n in (w0.walk() if w0 else []) if n.tag == "label" and visible_text(n).strip()]
        i0 = inner[0] if len(inner) == 1 else Node("#none", [], None)
        report("%s the form has exactly one honeypot wrapper .mas-hp (aria-hidden=\"true\") holding one text input %s (tabindex -1, autocomplete off, empty value) and a label (wrappers %d, inputs %d)"
               % (tag, HP_NAME, len(wraps), len(hp_inputs)),
               len(forms) == 1 and w0 is not None and w0.attrs.get("aria-hidden") == "true" and len(inner) == 1 and len(hp_inputs) == 1
               and i0.attrs.get("type") == "text" and i0.attrs.get("tabindex") == "-1" and i0.attrs.get("autocomplete") == "off"
               and i0.attrs.get("value", "") == "" and bool(labs))
        ts_inputs = [n for n in fm.walk() if n.tag == "input" and n.attrs.get("name") == TS_NAME]
        report("%s the form has exactly one hidden %s input whose value is TIME.NONCE.SIGNATURE (10 digits, 16 and 64 lowercase hex characters, dot-separated; found %d)" % (tag, TS_NAME, len(ts_inputs)),
               len(forms) == 1 and len(ts_inputs) == 1 and ts_inputs[0].attrs.get("type") == "hidden"
               and re.match(TS_VALUE, ts_inputs[0].attrs.get("value", "")) is not None)
        report("%s the field types are: text, email, tel, textarea, select, checkbox, and radio buttons for the language" % tag,
               all(len(of(k)) == 1 and of(k)[0].tag == t and (ty is None or of(k)[0].attrs.get("type") == ty) for k, (t, ty) in kinds.items())
               and len(of("contact-language")) == 2 and all(n.attrs.get("type") == "radio" for n in of("contact-language")))
        radios = of("contact-language")
        rlabels = []
        for r in radios:
            labs = [a for a in ancestors(r) if a.tag == "label"]
            rlabels.append(label_own_text(labs[0]) if labs else "")
        report("%s the language radio buttons are fr and en, shown as Français / English (%s)" % (tag, " ".join(r.attrs.get("value", "") for r in radios)),
               [r.attrs.get("value") for r in radios] == ["fr", "en"] and rlabels == fs["radio_labels"])
        opts = [(o.attrs.get("value", ""), visible_text(o).replace("\u00a0", " ")) for n in of("service") for o in n.walk() if o.tag == "option"]
        real = [o for o in opts if o[0] != ""]
        report("%s the service select offers exactly %s, after one empty first choice (%d options)" % (tag, " | ".join(FORM_SERVICES[lang]), len(opts)),
               [o[0] for o in real] == FORM_SERVICES[lang] and [o[1] for o in real] == FORM_SERVICES[lang]
               and len(opts) == 5 and opts[0][0] == "")
        bad = [str(n.attrs.get("name")) for n in fields if n.attrs.get("name") != "contact-language" and not control_labelled(n, fm)]
        report("%s every field has a visible label (without a label: %s)" % (tag, " ".join(bad) or "none"), bool(fields) and not bad)
        report("%s the language radio group has a visible group label (fieldset with legend, or role=radiogroup with aria-labelledby)" % tag,
               len(radios) == 2 and all(control_labelled(r, fm) and group_labelled(r, fm) for r in radios))
        req = [bool(of(k)) and of(k)[0].attrs.get("aria-required") == "true" for k in ("your-name", "your-email", "service")]
        opt = [bool(of(k)) and of(k)[0].attrs.get("aria-required") != "true" and "required" not in of(k)[0].attrs for k in ("your-phone", "your-message")]
        report("%s the required fields (name, email, service) are marked aria-required, the optional ones (phone, message) are not" % tag,
               len(forms) == 1 and all(req) and all(opt))
        cons = of("consent")
        cl = [a for c in cons for a in ancestors(c) if a.tag == "label"]
        links = [n for n in (cl[0].walk() if cl else []) if n.tag == "a"]
        report("%s the consent text has one link to the privacy page %s" % (tag, fs["privacy"]),
               len(links) == 1 and rel(links[0].attrs.get("href", "")) == fs["privacy"])
        sub = [n for n in fm.walk() if (n.tag == "input" and n.attrs.get("type") == "submit") or (n.tag == "button" and n.attrs.get("type", "submit") == "submit")]
        report("%s the form has exactly one submit button with a text" % tag,
               len(sub) == 1 and bool(((sub[0].attrs.get("value") if sub[0].tag == "input" else visible_text(sub[0])) or "").strip()))
        ftxt = form_text_and_attrs(fm)
        report("%s the message hint asks not to give health information" % tag, re.search(fs["hint"], ftxt.replace("\u00a0", " "), re.I) is not None)
        report("%s the form (text, options, placeholders, labels) has no request for symptoms or a diagnosis" % tag,
               len(forms) == 1 and re.search(SYMPTOMS[lang], ftxt, re.I) is None)
        if lang == "fr":
            badf = french_spacing_problems(ftxt)
            report("%s French typography in the form: only a non-breaking space stands before : ; ? ! (%d found: %s)" % (tag, len(badf), " | ".join(badf[:3]) or "none"),
                   len(forms) == 1 and not badf)
            report("%s the form has no straight apostrophe in its French text" % tag, len(forms) == 1 and "'" not in ftxt)

    # Phase 4a: the form is rendered on the contact page only.
    if key != "contact":
        report("%s no booking form and no Contact Form 7 element on this page" % tag,
               not any(n.tag == "form" or "wpcf7" in n.classes() or n.attrs.get("name", "").startswith("_wpcf7") for n in body.walk()))

    # Phase 3b-2: photos with captions.
    def caption_of(img):
        for a in ancestors(img):
            if a.tag == "figure":
                caps = [n for n in a.walk() if n.tag == "figcaption"]
                return visible_text(caps[0]).replace("\u00a0", " ").strip() if caps else None  # R79: ’ kept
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

    # ---- Phase 3b-3 ----
    t3 = P3[lang]
    # C: the footer link to the privacy policy of the current language, on every page.
    plinks = [n for n in (footer[0].walk() if footer else []) if n.tag == "a" and origin + t3["footer_href"] == n.attrs.get("href")]
    report("%s the footer has one link to the privacy policy %s, reading %r" % (tag, t3["footer_href"], t3["footer_link"]),
           len(plinks) == 1 and visible_text(plinks[0]) == t3["footer_link"])
    # E: French typography, in the rendered page (text, alt, title, aria-label; the page <title> too).
    if lang == "fr":
        bad = french_spacing_problems(raw_text_and_attributes(root))
        report("%s French typography: only a non-breaking space stands before : ; ? ! (%d found: %s)" % (tag, len(bad), " | ".join(bad[:3]) or "none"), not bad)

    if key == "contact":
        # A: opening hours, access, emergency block, photo 9, drawn map.
        hl = [n for n in mwalk if n.tag == "h2" and visible_text(n) == t3["hours_h"]]
        report("%s the page has an h2 %r" % (tag, t3["hours_h"]), len(hl) == 1)
        hours = text_between(main_el[0], t3["hours_h"]) if main_el else ""
        report("%s the opening hours section gives times like 08:00\u201318:00 (en dash, 24-hour, no space)" % tag,
               re.search(r"\b\d{2}:\d{2}\u2013\d{2}:\d{2}\b", hours) is not None)
        report("%s no time is written like 8 h or 08h00 anywhere on the page" % tag,
               re.search(r"\b\d{1,2}\s?h(?:\s?\d{2})?\b", mtext) is None)
        al = [n for n in mwalk if n.tag == "h2" and visible_text(n) == t3["access_h"]]
        report("%s the page has an h2 %r" % (tag, t3["access_h"]), len(al) == 1)
        access = text_between(main_el[0], t3["access_h"]) if main_el else ""
        report("%s the access section has text in general words (at least 8 words, no link out, no map service)" % tag,
               len(access.split()) >= 8 and not re.search(r"https?:|//|google|openstreetmap|maps?\.", access, re.I))
        emerg = find(root, None, "mas-emergency")
        report("%s the dental emergency block is on the page, inside the main content, with the fictional phone link" % tag,
               len(emerg) == 1 and emerg[0] in mwalk and any(n.attrs.get("href") == "tel:+41220000000" for n in emerg[0].walk() if n.tag == "a"))
        report("%s exactly one photo, geneva-lake-aerial, with the %s alt text of media.json and no caption" % (tag, lang),
               len(photos) == 1 and key_of(photos[0]) == "geneva-lake-aerial"
               and bool(media.get("geneva-lake-aerial", {}).get("alt", {}).get(lang))
               and photos[0].attrs.get("alt") == media["geneva-lake-aerial"]["alt"][lang] and caption_of(photos[0]) is None)
        figs = [n for n in mwalk if n.tag == "figure" and "mas-map" in n.classes()]
        report("%s exactly one <figure class=\"mas-map\"> in the main content" % tag, len(figs) == 1)
        fig = figs[0] if len(figs) == 1 else Node("#none", [], None)
        mimgs = [n for n in fig.walk() if n.tag == "img"]
        report("%s the map figure has one <img> whose src is the theme's assets/map-demo.svg" % tag,
               len(mimgs) == 1 and mimgs[0].attrs.get("src", "").split("?")[0] == origin + THEME_URL + "/assets/map-demo.svg")
        malt = mimgs[0].attrs.get("alt", "") if len(mimgs) == 1 else ""
        report("%s the map alt text is in %s, describes a schematic map and ends by saying it is fictional (%r)" % (tag, lang, malt[-40:]),
               bool(malt.strip()) and re.search(t3["map_alt_kind"], malt, re.I) is not None and re.search(t3["map_alt_end"], malt, re.I) is not None)
        mcap = [n for n in fig.walk() if n.tag == "figcaption"]
        report("%s the map figure has the figcaption %r" % (tag, t3["map_cap"]),
               len(mcap) == 1 and visible_text(mcap[0]).replace("\u00a0", " ") == t3["map_cap"])
        svg_code, svg_body = fetch(origin + THEME_URL + "/assets/map-demo.svg")
        report("%s the map image is served (200, an <svg> document of at most 30 KB)" % tag,
               svg_code == 200 and "<svg" in svg_body and len(svg_body.encode("utf-8")) <= 30 * 1024)
        report("%s no iframe, embed or object, and no link or image leaves the site (no map service)" % tag,
               not any(n.tag in ("iframe", "embed", "object") for n in body.walk())
               and not any(n.tag == "a" and re.match(r"https?://", n.attrs.get("href", "")) and not n.attrs["href"].startswith(origin)
                           for n in mwalk)
               and not any(re.match(r"(https?:)?//", n.attrs.get("src", "")) and not n.attrs["src"].startswith(origin) for n in mwalk if n.tag == "img"))

    if key == "privacy":
        # B: the privacy policy page.
        h1s = find(root, "h1")
        report("%s the h1 reads %r" % (tag, t3["privacy_h1"]), len(h1s) == 1 and visible_text(h1s[0]).replace("\u00a0", " ") == t3["privacy_h1"])
        top = text_before_first_h2(main_el[0]) if main_el else ""
        report("%s a visible notice before the first h2 says the text is a template to be checked by a lawyer" % tag,
               all(re.search(r, top, re.I) for r in t3["notice"]))
        h2s = [visible_text(n) for n in mwalk if n.tag == "h2"]
        missing = [r for r in t3["h2s"] if not any(re.search(r, h, re.I) for h in h2s)]
        report("%s h2 sections for controller, data, cookies, retention, rights, contact (at least 6 h2; missing patterns: %s)" % (tag, " ".join(missing) or "none"),
               len(h2s) >= 6 and not missing)
        n_text = norm(mtext)
        report("%s names the controller: Rue de l\u2019Exemple 1, 1200 Gen\u00e8ve and contact@example.com" % tag,
               "Rue de l\u2019Exemple 1" in mtext and "1200 Gen\u00e8ve" in mtext and "contact@example.com" in mtext)
        report("%s mentions the Swiss data protection law and the GDPR (%s)" % (tag, " + ".join(t3["law"])),
               all(re.search(r, mtext) for r in t3["law"]))
        report("%s says it sets no cookie" % tag, re.search(t3["no_cookie"], n_text, re.I) is not None)
        report("%s says that only people who log in to manage the site get WordPress login cookies (R83)" % tag,
               re.search(t3["login_cookies"], n_text, re.I) is not None)
        p4 = P4[lang]
        keep = text_between(main_el[0], p4["retention_h"]) if main_el else ""
        report("%s the retention section says the email is kept by the clinic and that the real periods are for a lawyer (R86, R87)" % tag,
               has_sentence(keep, *p4["kept"]) and has_sentence(keep, *p4["periods"]))
        report("%s the retention section no longer says there is no active form or that no data is kept (R87)" % tag,
               bool(keep) and re.search(p4["gone"], keep, re.I) is None and re.search(t3["no_keep"], keep, re.I) is None)
        data = text_between(main_el[0], p4["data_h"]) if main_el else ""
        report("%s the data section names the form's fields: name, email, phone, language, service, message (R87)" % tag,
               bool(data) and all(re.search(r, data, re.I) for r in p4["fields"]))
        report("%s the data section says a submission is sent by email to the clinic only (R87)" % tag, has_sentence(data, *p4["sent"]))
        report("%s the data section says a submission is not stored in the site's database (R87)" % tag, has_sentence(data, *p4["not_stored"]))
        report("%s the data section says health information in the message only goes into that email and is not stored in the database (R87)" % tag,
               has_sentence(data, *p4["health"]))
        report("%s the page no longer says there is no active form, or promises a preferred time (R87)" % tag,
               re.search(p4["gone"], n_text, re.I) is None)
        p4b = P4B[lang]
        report("%s says the IP address is kept only as a keyed hash (HMAC with a secret key), at most one hour, with the number of requests, for protection against abuse (Phase 4b)" % tag,
               has_sentence(mtext, *p4b["ip_hash"]))
        report("%s says the IP address itself is not stored (Phase 4b)" % tag, has_sentence(mtext, *p4b["ip_not_raw"]))
        report("%s says there is no analytics" % tag, re.search(t3["no_analytics"], n_text, re.I) is not None)
        report("%s has no image and no form" % tag, not imgs and not any(n.tag in ("form", "input", "textarea") for n in mwalk))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)
