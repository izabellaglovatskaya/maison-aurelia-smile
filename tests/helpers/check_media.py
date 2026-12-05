"""Static checks of the photos (Phase 3b-1), standard library only.

Usage: python3 -I check_media.py PROJECT_DIR
Prints "PASS name" or "FAIL name" per assertion; exit status 0 always (the caller counts the lines).
Covers: the nine WebP files (format, canvas size, size limit, no metadata chunks), content/media/media.json,
the CREDITS.md photo table, the Polylang media_support setting and the photo in the home page JSON.
"""
import json
import os
import re
import struct
import sys

SIZES = {
    "clinic-treatment-room": (1440, 960), "clinic-reception": (1440, 960), "care-dental-instruments": (1440, 960),
    "care-hygiene-toothbrushes": (1440, 960), "care-implant-model": (1440, 960), "care-aesthetic-smile": (1440, 960),
    "team-implant-demonstration": (1440, 960), "clinic-violet-room": (1440, 960), "geneva-lake-aerial": (1440, 810),
}
ILLUSTRATIVE = {"care-aesthetic-smile", "team-implant-demonstration"}
METADATA = {b"EXIF", b"XMP ", b"ICCP"}
MAX_BYTES = 250 * 1024


def report(name, ok):
    print(("PASS " if ok else "FAIL ") + name)


def parse_webp(path):
    """Return (chunks, (width, height)) or None when the file is not a well-formed RIFF/WEBP."""
    try:
        data = open(path, "rb").read()
    except OSError:
        return None
    if len(data) < 20 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
        return None
    chunks, pos, size = [], 12, None
    while pos + 8 <= len(data):
        tag, n = data[pos:pos + 4], struct.unpack("<I", data[pos + 4:pos + 8])[0]
        body = data[pos + 8:pos + 8 + n]
        chunks.append(tag)
        if tag == b"VP8X" and len(body) >= 10:
            size = (1 + int.from_bytes(body[4:7], "little"), 1 + int.from_bytes(body[7:10], "little"))
        elif tag == b"VP8 " and len(body) >= 10 and size is None:
            size = (struct.unpack("<H", body[6:8])[0] & 0x3FFF, struct.unpack("<H", body[8:10])[0] & 0x3FFF)
        elif tag == b"VP8L" and len(body) >= 5 and body[0] == 0x2F and size is None:
            bits = int.from_bytes(body[1:5], "little")
            size = ((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1)
        pos += 8 + n + (n & 1)
    return chunks, size


def walk(e):
    yield e
    for c in e.get("elements", []):
        yield from walk(c)


PAGES = {  # page key -> {lang: (title, slug)}
    "home": {"fr": "Accueil", "en": "Home"}, "services": {"fr": "Soins", "en": "Services"},
    "about": {"fr": "La clinique", "en": "About"}, "contact": {"fr": "Contact", "en": "Contact us"},
    "privacy": {"fr": "Confidentialité", "en": "Privacy"},  # Phase 3b-3: slugs confidentialite and privacy, not in the menu
}
APPT = {"fr": ("Prendre rendez-vous", "/contact/#rendez-vous"), "en": ("Book an appointment", "/en/contact-us/#appointment")}
BOOKING_ID = {"fr": "rendez-vous", "en": "appointment"}
CAPTION = {"fr": "Photo d’illustration", "en": "Illustrative photo"}  # R79: typographic apostrophe
CARE = ["care-dental-instruments", "care-hygiene-toothbrushes", "care-implant-model", "care-aesthetic-smile"]
DOCTORS = ["Élise Varenne", "Mathieu Delorme", "Inès Fontanel"]
DOCTOR_LABEL = {"fr": "Profil de démonstration", "en": "Demo profile"}
MENUS = {
    "fr": [("Accueil", "home"), ("Soins", "services"), ("La clinique", "about"), ("Contact", "contact")],
    "en": [("Home", "home"), ("Services", "services"), ("About", "about"), ("Contact", "contact")],
}


def load(root, *parts):
    try:
        return json.load(open(os.path.join(root, *parts), encoding="utf-8"))
    except Exception:  # noqa: BLE001
        return None


def text_of(e):
    """All the text-like settings of an element subtree, in one string."""
    return " ".join(str(v) for x in walk(e) for k, v in x.get("settings", {}).items()
                    if k in ("title", "text", "editor", "caption", "html"))


def page_checks(root, meta):
    pages_dir = os.path.join(root, "content", "pages")
    for key, titles in PAGES.items():
        for lang, title in titles.items():
            name = "%s.%s.json" % (key, lang)
            d = load(root, "content", "pages", name)
            report("%s exists, is valid JSON and has the title %r" % (name, title),
                   isinstance(d, dict) and d.get("title") == title and bool(d.get("content")))
            if not isinstance(d, dict) or not d.get("content"):
                d = {"content": [], "title": ""}
            els = [x for top in d["content"] for x in walk(top)]
            imgs = [x for x in els if x.get("widgetType") == "image"]
            report("%s: every image widget has an empty image url and a known mas_media key" % name,
                   all(x["settings"].get("image", {}).get("url") == "" and x["settings"].get("mas_media") in SIZES for x in imgs))
            # Elementor prints a container with isInner false as a top-level "e-parent"; its lazy backgrounds would
            # then blank the gold of a nested card frame (found in Phase 3b-2).
            def inner_ok(e, depth):
                ok = e.get("elType") != "container" or e.get("isInner") is (depth > 0)
                return ok and all(inner_ok(c, depth + 1) for c in e.get("elements", []))
            report("%s: only top-level containers have isInner false" % name, all(inner_ok(t, 0) for t in d["content"]))
            report("%s: every top-level section carries mas-section and e-no-lazyload" % name,
                   bool(d["content"]) and all({"mas-section", "e-no-lazyload"} <= set(str(t.get("settings", {}).get("css_classes", "")).split())
                                              for t in d["content"]))
            links = [(x, x["settings"]["link"]) for x in els if isinstance(x.get("settings", {}).get("link"), dict)]
            urls = [l.get("url") for _, l in links]
            report("%s: no link url is empty or a bare #" % name, all(isinstance(u, str) and u.strip() not in ("", "#") for u in urls))
            report("%s: no link holds a site URL (relative paths, tel:, mailto: and fragments only)" % name,
                   all(isinstance(u, str) and not re.match(r"https?://|//", u) and "127.0.0.1" not in u and "localhost" not in u for u in urls))
            ids = {x.get("settings", {}).get("_element_id") for x in els}
            frags = [u[1:] for u in urls if isinstance(u, str) and u.startswith("#") and len(u) > 1]
            report("%s: every in-page #fragment link points to an element id on the page" % name, all(f in ids for f in frags))
            appt_text, appt_url = APPT[lang]
            appts = [x for x in els if x.get("widgetType") == "button" and x["settings"].get("text") == appt_text]
            if key not in ("contact", "privacy"):
                report("%s: has at least one %r button" % (name, appt_text), len(appts) >= 1)
            report("%s: every %r button links to %s" % (name, appt_text, appt_url),
                   all(x["settings"].get("link", {}).get("url") == appt_url for x in appts))
            # Captions: exactly the illustrative photos have the caption, as a custom Elementor caption.
            ok_cap = True
            for x in imgs:
                st = x["settings"]
                ill = bool(meta.get(st.get("mas_media"), {}).get("illustrative"))
                has = st.get("caption_source") == "custom" and st.get("caption") == CAPTION[lang]
                ok_cap = ok_cap and (has if ill else not st.get("caption"))
            report("%s: the illustrative photos have the custom caption %r and no other photo has a caption" % (name, CAPTION[lang]), ok_cap)
            if key == "services":
                keys = [x["settings"].get("mas_media") for x in imgs]
                report("%s: the four care photos in order %s" % (name, " ".join(CARE)), keys == CARE)
                h1 = [x for x in els if x.get("settings", {}).get("header_size") == "h1"]
                report("%s: exactly one h1" % name, len(h1) == 1)
                sec_ok = len(imgs) == 4
                for im in imgs:
                    best = None
                    for t in els:
                        if t.get("elType") != "container" or im not in list(walk(t)):
                            continue
                        sub = list(walk(t))
                        if any(x.get("settings", {}).get("header_size") == "h2" for x in sub):
                            if best is None or len(sub) < len(list(walk(best))):
                                best = t
                    sub = list(walk(best)) if best else []
                    sec_ok = sec_ok and best is not None and sum(1 for x in sub if x.get("widgetType") == "image") == 1 \
                        and sum(1 for x in sub if x.get("settings", {}).get("header_size") == "h2") == 1 \
                        and any(x.get("widgetType") == "text-editor" for x in sub)
                report("%s: each care photo sits in a section with one h2 and a text" % name, sec_ok)
                n_details = len(re.findall(r"<details", json.dumps(d)))
                report("%s: the FAQ has at least 5 <details> elements (%d)" % (name, n_details), n_details >= 5)
                report("%s: every <details> has a <summary>" % name,
                       n_details >= 5 and len(re.findall(r"<summary", json.dumps(d))) >= n_details)
            if key == "about":
                keys = [x["settings"].get("mas_media") for x in imgs]
                report("%s: the photos are clinic-reception, clinic-violet-room and team-implant-demonstration" % name,
                       sorted(keys) == ["clinic-reception", "clinic-violet-room", "team-implant-demonstration"])
                report("%s: exactly one h1" % name, sum(1 for x in els if x.get("settings", {}).get("header_size") == "h1") == 1)
                docs = [x for x in els if "mas-doctor" in str(x.get("settings", {}).get("css_classes", "")).split()]
                report("%s: exactly 3 mas-doctor containers" % name, len(docs) == 3 and all(x.get("elType") == "container" for x in docs))
                names = [[x["settings"].get("title") for x in walk(dc) if x.get("settings", {}).get("header_size") == "h3"] for dc in docs]
                report("%s: the profiles are %s, each with one h3 name" % (name, ", ".join(DOCTORS)), names == [[n] for n in DOCTORS])
                report("%s: each profile has a role, the languages and the label %r, and no image" % (name, DOCTOR_LABEL[lang]),
                       len(docs) == 3 and all(DOCTOR_LABEL[lang] in text_of(dc) and re.search(r"Langues|Languages", text_of(dc))
                                              and not any(x.get("widgetType") == "image" for x in walk(dc))
                                              and sum(1 for x in walk(dc) if x.get("elType") == "widget") >= 4 for dc in docs))
            if lang == "fr":
                # R79: French texts use the typographic apostrophe (’), never the straight one.
                straight = [re.sub(r"<[^>]+>", "", str(v))[:40] for x in els for k, v in x.get("settings", {}).items()
                            if k in ("title", "text", "editor", "caption") and "'" in re.sub(r"<[^>]+>", "", str(v))]
                report("%s: no straight apostrophe in the French texts (%s)" % (name, " | ".join(straight) or "none"), not straight)
            if key == "contact":
                bid = BOOKING_ID[lang]
                blk = [x for x in els if x.get("settings", {}).get("_element_id") == bid]
                report("%s: one element has the id %s (the booking block)" % (name, bid), len(blk) == 1)
                b = blk[0] if len(blk) == 1 else {"elements": []}
                sub = list(walk(b))
                dump = json.dumps(b, ensure_ascii=False)
                report("%s: the booking block has a heading, a tel:+41220000000 link, a mailto:contact@example.com link and says it is fictional/demo" % name,
                       len(blk) == 1 and any(x.get("widgetType") == "heading" for x in sub)
                       and "tel:+41220000000" in dump and "mailto:contact@example.com" in dump
                       and re.search(r"fictif|fictional", text_of(b), re.I) is not None)
                # R79: the note says "number and address"; the fictional address is shown in the same block.
                report("%s: the booking block shows the fictional address Rue de l’Exemple 1, 1200 Genève" % name,
                       "Rue de l’Exemple 1" in text_of(b) and "1200 Genève" in text_of(b))
    # R79: the FAQ answer about languages names every language of the team profiles on the About page.
    for lang in ("fr", "en"):
        about = load(root, "content", "pages", "about.%s.json" % lang) or {"content": []}
        services = load(root, "content", "pages", "services.%s.json" % lang) or {"content": []}
        spoken = set()
        for x in (y for t in about["content"] for y in walk(t)):
            m = re.search(r"(?:Langues|Languages)\s*:\s*([^<]+)", str(x.get("settings", {}).get("editor", "")))
            if m:
                spoken |= {w.strip().lower() for w in m.group(1).split(",") if w.strip()}
        faq = " ".join(str(x.get("settings", {}).get("editor", "")) for t in services["content"] for x in walk(t))
        answer = [d for d in re.findall(r"<details>(.*?)</details>", faq, re.S) if re.search(r"langues|languages", d, re.I)]
        report("services.%s.json: the FAQ answer about languages names every language of the profiles (%s)" % (lang, ", ".join(sorted(spoken))),
               len(spoken) >= 2 and len(answer) == 1 and all(w in answer[0].lower() for w in spoken))
    # R79: "Photo d'illustration" with a straight apostrophe nowhere in the project's texts.
    bad = []
    for rel in ["CREDITS.md", "README.md", os.path.join("docs", "PLAN.md")] + [os.path.join("content", "pages", f) for f in
                                                                               (os.listdir(pages_dir) if os.path.isdir(pages_dir) else [])]:
        try:
            if "Photo d'illustration" in open(os.path.join(root, rel), encoding="utf-8").read():
                bad.append(rel)
        except OSError:
            pass
    report("\"Photo d’illustration\" is written with ’ everywhere (straight apostrophe in: %s)" % (" ".join(bad) or "none"), not bad)
    files = sorted(f for f in os.listdir(pages_dir) if f.endswith(".json")) if os.path.isdir(pages_dir) else []
    report("content/pages holds exactly the 10 page files", files == sorted("%s.%s.json" % (k, l) for k in PAGES for l in ("fr", "en")))
    report("page titles give the agreed slugs (soins, services, la-clinique, about, contact, contact-us, confidentialite, privacy)",
           [PAGES[k][l] for k, l in (("services", "fr"), ("services", "en"), ("about", "fr"), ("about", "en"), ("contact", "fr"), ("contact", "en"),
                                     ("privacy", "fr"), ("privacy", "en"))]
           == ["Soins", "Services", "La clinique", "About", "Contact", "Contact us", "Confidentialité", "Privacy"])
    m = load(root, "content", "menus.json") or {}
    for lang, want in MENUS.items():
        items = ((m.get("menus") or {}).get(lang) or {}).get("items") or []
        report("menus.json %s: the items are %s" % (lang, ", ".join("%s (%s)" % w for w in want)),
               [(i.get("label"), i.get("page")) for i in items] == want)


def main(root):
    media_dir = os.path.join(root, "content", "media")
    files = sorted(f for f in os.listdir(media_dir) if f.endswith(".webp")) if os.path.isdir(media_dir) else []
    stems = [f[:-5] for f in files]
    report("content/media has exactly the nine agreed WebP files (%d found)" % len(files), set(stems) == set(SIZES) and len(files) == 9)
    for stem, (w, h) in sorted(SIZES.items()):
        path = os.path.join(media_dir, stem + ".webp")
        parsed = parse_webp(path)
        report("%s.webp is a RIFF/WebP file" % stem, parsed is not None)
        report("%s.webp is %dx%d (VP8, VP8L or VP8X canvas)" % (stem, w, h), parsed is not None and parsed[1] == (w, h))
        report("%s.webp has no EXIF, XMP or ICCP chunk" % stem, parsed is not None and not (set(parsed[0]) & METADATA))
        report("%s.webp is at most 250 KB" % stem, os.path.isfile(path) and os.path.getsize(path) <= MAX_BYTES)

    try:
        meta = json.load(open(os.path.join(media_dir, "media.json"), encoding="utf-8"))
    except Exception:  # noqa: BLE001
        meta = None
    report("content/media/media.json is a JSON object", isinstance(meta, dict))
    meta = meta if isinstance(meta, dict) else {}
    report("media.json is keyed by the nine file stems", set(meta) == set(SIZES))
    report("every media key matches [a-z0-9-]+", bool(meta) and all(re.fullmatch(r"[a-z0-9-]+", k) for k in meta))
    ok_file = ok_alt = ok_author = ok_lic = ok_ill = bool(meta)
    for k, e in meta.items():
        if not isinstance(e, dict):
            ok_file = ok_alt = ok_author = ok_lic = ok_ill = False
            continue
        ok_file = ok_file and e.get("file") == k + ".webp"
        a = e.get("alt") if isinstance(e.get("alt"), dict) else {}
        fr, en = a.get("fr"), a.get("en")
        ok_alt = ok_alt and all(isinstance(x, str) and x.strip() for x in (fr, en)) and fr != en \
            and not ({fr, en} & {k, k + ".webp"})
        ok_author = ok_author and isinstance(e.get("author"), str) and e["author"].strip() != "" \
            and re.fullmatch(r"https://unsplash\.com/@[A-Za-z0-9._-]+", str(e.get("author_url"))) is not None \
            and re.fullmatch(r"https://unsplash\.com/photos/[A-Za-z0-9_-]+", str(e.get("source"))) is not None
        ok_lic = ok_lic and e.get("license") == "Unsplash License"
        ok_ill = ok_ill and e.get("illustrative") is (k in ILLUSTRATIVE)
    report("every media entry names its file (key + .webp)", ok_file)
    report("every media entry has a French and an English alt: non-empty, different, not the file name", ok_alt)
    report("every media entry has an author, an unsplash.com/@handle author_url and an unsplash.com/photos/ID source", ok_author)
    report('every media entry has the licence "Unsplash License"', ok_lic)
    report("illustrative is true exactly for care-aesthetic-smile and team-implant-demonstration", ok_ill)

    try:
        credits = open(os.path.join(root, "CREDITS.md"), encoding="utf-8").read()
    except OSError:
        credits = ""
    m = re.search(r"^## Photos\s*\n(.*?)(?=^## |\Z)", credits, re.S | re.M)
    section = m.group(1) if m else ""
    rows = [r for r in section.splitlines() if r.startswith("|") and not re.match(r"^\|[\s|:-]+$", r)][1:]
    report("CREDITS.md has a Photos section", m is not None)
    report("the Photos placeholder line is gone", "To be added in Phase 3." not in credits)
    report("CREDITS.md has one Photos row per file in content/media (%d rows, %d files)" % (len(rows), len(files)),
           len(rows) == len(files) and bool(files) and all(sum(1 for r in rows if f in r) == 1 for f in files))
    named = {x for r in rows for x in re.findall(r"[a-z0-9-]+\.webp", r)}
    report("no Photos row names a file that does not exist", named <= set(files))
    report("each Photos row has its author, source link and Unsplash License",
           bool(files) and all(
               any(f in r and "Unsplash License" in r and meta.get(f[:-5], {}).get("source", "\0") in r
                   and meta.get(f[:-5], {}).get("author", "\0") in r for r in rows) for f in files))

    flat = re.sub(r"\s+", " ", section)
    sentences = [x for x in re.split(r"(?<=[.!?])\s+", flat) if "Photo d’illustration" in x]
    report("the CREDITS.md sentence about \"Photo d’illustration\" names Phase 3b-2",
           len(sentences) == 1 and "Phase 3b-2" in sentences[0])

    try:
        pll = open(os.path.join(root, "scripts", "wp", "polylang-setup.php"), encoding="utf-8").read()
    except OSError:
        pll = ""
    report("polylang-setup.php sets the Polylang option media_support to true",
           re.search(r"['\"]media_support['\"]\s*=>\s*true", pll) is not None)

    for lang in ("fr", "en"):
        name = "home.%s.json" % lang
        try:
            d = json.load(open(os.path.join(root, "content", "pages", name), encoding="utf-8"))
        except Exception:  # noqa: BLE001
            d = {"content": []}
        els = [x for top in d["content"] for x in walk(top)]
        frame = next((x for x in els if x.get("settings", {}).get("css_classes") == "mas-hero__frame"), {})
        box = frame["elements"][0] if len(frame.get("elements", [])) == 1 else {}
        imgs = [x for x in els if x.get("widgetType") == "image"]
        kids = box.get("elements", [])
        report("%s: the hero box is the only child of the gold frame (mas-hero__frame)" % name, bool(box))
        report("%s: the hero box has two children, a text container then the image widget" % name,
               len(kids) == 2 and kids[0].get("elType") == "container" and kids[1].get("widgetType") == "image")
        text = kids[0] if kids else {}
        t_els = list(walk(text)) if text else []
        report("%s: the text container holds the h1, the text and both buttons" % name,
               sum(1 for x in t_els if x.get("settings", {}).get("header_size") == "h1") == 1
               and sum(1 for x in t_els if x.get("widgetType") == "text-editor") == 1
               and sum(1 for x in t_els if x.get("widgetType") == "button") == 2)
        s = box.get("settings", {})
        report("%s: the hero box is a row on desktop and a column at 767 px and below" % name,
               s.get("flex_direction") == "row" and s.get("flex_direction_mobile") == "column")
        im = kids[1].get("settings", {}) if len(kids) == 2 else {}
        report("%s: the hero image widget is clinic-treatment-room with an empty id and url, size full" % name,
               im.get("mas_media") == "clinic-treatment-room" and im.get("image") == {"id": "", "url": ""} and im.get("image_size") == "full")
        report("%s: every image widget on the page has an empty image url and a known mas_media key" % name,
               bool(imgs) and all(x["settings"].get("image", {}).get("url") == "" and x["settings"].get("mas_media") in SIZES for x in imgs))
        report("%s: the hero image has no background-image setting under text" % name,
               not any("background_image" in json.dumps(x.get("settings", {})) for x in els if x.get("id") in ("a70001", "a70002")))
    page_checks(root, meta)
    phase_3b3_checks(root, meta)


# ---------------------------------------------------------------------------------------------------------------
# Phase 3b-3: the drawn map (SVG), the contact and privacy page files, French typography in the sources.
PALETTE = {"#ffffff", "#ede7f6", "#f5f1fa", "#6d4aa8", "#4a3277", "#2b2a33"}
COLOUR_PROPS = ("fill", "stroke", "stop-color", "color", "flood-color", "lighting-color")
SHAPES = {"path", "rect", "circle", "ellipse", "polygon", "polyline", "text"}
GOLD_STOPS = ("A67C2E", "E6C972", "FFF1B8", "D4AF5A", "9A722A")
SVG_MAX_BYTES = 30 * 1024


def svg_problems(raw):
    """Return the list of rule violations of an SVG file (bytes); an empty list means the file is acceptable."""
    import xml.etree.ElementTree as ET
    bad = []
    if len(raw) > SVG_MAX_BYTES:
        bad.append("larger than 30 KB")
    text = raw.decode("utf-8", "replace")
    if re.search(r"<!DOCTYPE|<!ENTITY", text, re.I):
        bad.append("DOCTYPE or ENTITY")
    if any(g.lower() in text.lower() for g in GOLD_STOPS):
        bad.append("gold colour")
    try:
        root = ET.fromstring(raw)
    except ET.ParseError:
        return bad + ["not well-formed XML"]
    if root.tag != "{http://www.w3.org/2000/svg}svg":
        bad.append("root is not an svg in the SVG namespace")
    if not root.get("viewBox"):
        bad.append("no viewBox")
    parents = {c: p for p in root.iter() for c in p}

    def effective(e, prop):
        n = e
        while n is not None:
            if prop in n.attrib:
                return n.attrib[prop]
            st = dict((k.strip(), v.strip()) for k, _, v in (d.partition(":") for d in n.attrib.get("style", "").split(";")) if k.strip())
            if prop in st:
                return st[prop]
            n = parents.get(n)
        return None

    def colour_ok(v):
        v = v.strip().lower()
        return v in PALETTE or v in ("none", "currentcolor")

    n_shapes = 0
    for e in root.iter():
        tag = e.tag.split("}")[-1]
        if tag in ("script", "image", "foreignObject", "iframe"):
            bad.append("<%s>" % tag)
        for k, v in e.attrib.items():
            k = k.split("}")[-1]
            if k.lower().startswith("on"):
                bad.append("attribute " + k)
            if k == "href" and not v.startswith("#"):
                bad.append("href to " + v[:30])
            if re.search(r"https?:|(^|[\s(\"'=])//|javascript:", v, re.I):
                bad.append("external reference in " + k)
            for u in re.findall(r"url\(\s*['\"]?([^)'\"]*)", v, re.I):
                if not u.startswith("#"):
                    bad.append("url() to " + u[:30])
            if k in COLOUR_PROPS and not colour_ok(v):
                bad.append("%s=%s" % (k, v))
            if k == "style":
                for d in v.split(";"):
                    name, _, val = d.partition(":")
                    if name.strip() in COLOUR_PROPS and not colour_ok(val):
                        bad.append("style %s:%s" % (name.strip(), val.strip()))
        if tag == "style":
            css = e.text or ""
            if re.search(r"@import|url\(", css, re.I):
                bad.append("<style> with @import or url()")
            for name, val in re.findall(r"([a-z-]+)\s*:\s*([^;}]+)", css, re.I):
                if name in COLOUR_PROPS and not colour_ok(val):
                    bad.append("css %s:%s" % (name, val.strip()))
        if tag in SHAPES:
            n_shapes += 1
            # The default fill is black, which is not in the palette: every shape must get its fill from itself or an ancestor.
            if effective(e, "fill") is None:
                bad.append("<%s> without an explicit fill (the default is black)" % tag)
    if n_shapes < 3:
        bad.append("fewer than 3 drawn shapes")
    return sorted(set(bad))


GOOD_SVG = (b'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10" fill="#EDE7F6" stroke="#4A3277">'
            b'<g fill="none"><path d="M0 0L5 5" stroke="#6d4aa8"/></g><rect width="4" height="4" fill="#FFFFFF"/>'
            b'<circle cx="2" cy="2" r="1" fill="currentColor"/></svg>')
BAD_SVGS = {
    "script": GOOD_SVG.replace(b"</svg>", b"<script>alert(1)</script></svg>"),
    "onload": GOOD_SVG.replace(b"<g ", b'<g onclick="x()" '),
    "image": GOOD_SVG.replace(b"</svg>", b'<image href="#a"/></svg>'),
    "foreignObject": GOOD_SVG.replace(b"</svg>", b"<foreignObject/></svg>"),
    "external href": GOOD_SVG.replace(b"</svg>", b'<a href="http://example.com"/></svg>'),
    "xlink href": GOOD_SVG.replace(b"<svg ", b'<svg xmlns:xlink="http://www.w3.org/1999/xlink" ').replace(b"</svg>", b'<use xlink:href="map.svg#a"/></svg>'),
    "url()": GOOD_SVG.replace(b'fill="#FFFFFF"', b'style="fill:url(http://x/y.svg#a)"'),
    "off-palette": GOOD_SVG.replace(b"#FFFFFF", b"#FF0000"),
    "gold": GOOD_SVG.replace(b"#FFFFFF", b"#D4AF5A"),
    "no viewBox": GOOD_SVG.replace(b'viewBox="0 0 10 10"', b""),
    "protocol-relative": GOOD_SVG.replace(b"</svg>", b'<g stroke="#4A3277" data-x="//evil.example/a"/></svg>'),
    "default black": GOOD_SVG.replace(b' fill="#EDE7F6"', b"").replace(b'<g fill="none">', b"<g>").replace(b'fill="#FFFFFF"', b"").replace(b'fill="currentColor"', b""),
    "not xml": b"<svg><path></svg>",
    "doctype": b'<!DOCTYPE svg [<!ENTITY x "y">]>' + GOOD_SVG,
    "too big": GOOD_SVG.replace(b"</svg>", b"<!--" + b"x" * 31000 + b"--></svg>"),
}


def phase_3b3_checks(root, meta):
    theme = os.path.join(root, "wp-content", "themes", "maison-aurelia-child")
    # The SVG rules, shown on good and bad samples first.
    report("svg checker: the good sample (palette colours, currentColor, none) has no problem", svg_problems(GOOD_SVG) == [])
    for name, raw in BAD_SVGS.items():
        report("svg checker: the bad sample %r is refused (%s)" % (name, ", ".join(svg_problems(raw))[:60] or "NOT refused"), svg_problems(raw) != [])
    path = os.path.join(theme, "assets", "map-demo.svg")
    try:
        raw = open(path, "rb").read()
    except OSError:
        raw = None
    report("the theme has assets/map-demo.svg", raw is not None)
    problems = svg_problems(raw) if raw is not None else ["missing"]
    report("map-demo.svg: valid XML with a viewBox, no script, event attribute, external reference, image or foreignObject, palette colours only, no gold, at most 30 KB (%s)" % (", ".join(problems) or "ok"),
           raw is not None and not problems)

    # The contact page files.
    for lang in ("fr", "en"):
        name = "contact.%s.json" % lang
        d = load(root, "content", "pages", name) or {"content": []}
        els = [x for top in d["content"] for x in walk(top)]
        h2 = [str(x["settings"].get("title")) for x in els if x.get("settings", {}).get("header_size") == "h2"]
        want = ("Horaires", "Accès") if lang == "fr" else ("Opening hours", "Getting here")
        report("%s: h2 headings %r and %r are there" % (name, want[0], want[1]), all(w in h2 for w in want))
        sc = [x["settings"].get("shortcode") for x in els if x.get("widgetType") == "shortcode"]
        report("%s: the shortcode widgets include [mas_emergency] and [mas_map], once each" % name, sc.count("[mas_emergency]") == 1 and sc.count("[mas_map]") == 1)
        imgs = [x for x in els if x.get("widgetType") == "image"]
        report("%s: exactly one image widget, mas_media geneva-lake-aerial, no caption" % name,
               len(imgs) == 1 and imgs[0]["settings"].get("mas_media") == "geneva-lake-aerial" and not imgs[0]["settings"].get("caption"))
        txt = " ".join(str(x.get("settings", {}).get("editor", "")) for x in els)
        report("%s: the times are written like 08:00\u201318:00 and never like 8 h" % name,
               re.search(r"\d{2}:\d{2}\u2013\d{2}:\d{2}", txt) is not None and not re.search(r"\b\d{1,2}\s?h\b", txt))
        report("%s: the booking block is still there (id %s)" % (name, BOOKING_ID[lang]),
               sum(1 for x in els if x.get("settings", {}).get("_element_id") == BOOKING_ID[lang]) == 1)

    # The privacy page files.
    for lang, want_h1 in (("fr", "Politique de confidentialité"), ("en", "Privacy policy")):
        name = "privacy.%s.json" % lang
        d = load(root, "content", "pages", name) or {"content": []}
        els = [x for top in d["content"] for x in walk(top)]
        h1 = [x["settings"].get("title") for x in els if x.get("settings", {}).get("header_size") == "h1"]
        report("%s: exactly one h1, %r" % (name, want_h1), len(h1) == 1 and str(h1[0]).replace("\u00a0", " ") == want_h1)
        h2 = [x for x in els if x.get("settings", {}).get("header_size") == "h2"]
        report("%s: at least 6 h2 sections" % name, len(h2) >= 6)
        report("%s: no image and no button (plain text page)" % name, bool(els) and not any(x.get("widgetType") in ("image", "button") for x in els))
        blob = json.dumps(els, ensure_ascii=False)
        report("%s: the controller is fictional: Rue de l’Exemple 1, 1200 Genève, contact@example.com" % name,
               "Rue de l’Exemple 1" in blob and "1200 Genève" in blob and "contact@example.com" in blob)

    # E: French typography and apostrophes in the sources.
    def french_loose(text):
        return [text[max(0, m.start() - 12):m.end() + 1] for m in re.finditer(r"[ \t\r\n][:;?!]", text)]

    def strings(o):
        if isinstance(o, str):
            yield o
        elif isinstance(o, dict):
            for v in o.values():
                yield from strings(v)
        elif isinstance(o, list):
            for v in o:
                yield from strings(v)

    self_ok = (french_loose("Qui ?") and french_loose("a :b") and french_loose("x\n!")
               and not french_loose("Qui\u00a0?") and not french_loose("Qui\u202f?") and not french_loose("08:00\u201318:00 http://x.test/a?b=1"))
    report("french spacing rule: a normal space or line break before : ; ? ! is found, NBSP, U+202F, times and URLs are not", bool(self_ok))
    for key in PAGES:
        name = "%s.fr.json" % key
        d = load(root, "content", "pages", name) or {"content": []}
        bad = [b for t in d["content"] for x in walk(t) for v in strings(x.get("settings", {})) for b in french_loose(re.sub(r"<[^>]+>", "", v))]
        report("%s: every space before : ; ? ! is a non-breaking space (%d found: %s)" % (name, len(bad), " | ".join(bad[:3]) or "none"), bool(d["content"]) and not bad)
    bad = [(k, b) for k, e in meta.items() if isinstance(e, dict) and isinstance(e.get("alt"), dict)
           for b in french_loose(str(e["alt"].get("fr", "")))]
    report("media.json: the French alt texts have a non-breaking space before : ; ? ! (%d found)" % len(bad), not bad)
    bad = [k for k, e in meta.items() if isinstance(e, dict) and isinstance(e.get("alt"), dict) and "'" in str(e["alt"].get("fr", ""))]
    report("media.json: no straight apostrophe in the French alt texts (%s)" % (" ".join(bad) or "none"), not bad)
    try:
        i18n = open(os.path.join(theme, "inc", "i18n.php"), encoding="utf-8").read()
    except OSError:
        i18n = ""
    block = re.search(r"'fr'\s*=>\s*array\((.*?)\n\t\t\t\),", i18n, re.S)
    vals = [v.replace("\\'", "'") for v in re.findall(r"=>\s*'((?:[^'\\]|\\.)*)'", block.group(1))] if block else []
    bad = [b for v in vals for b in french_loose(v)]
    report("i18n.php: the French strings (%d found) have a non-breaking space before : ; ? ! (%d found: %s)" % (len(vals), len(bad), " | ".join(bad[:3]) or "none"),
           len(vals) >= 20 and not bad)
    report("i18n.php: the French strings contain no straight apostrophe (the escaped \\' form)", block is not None and "\\'" not in block.group(1))


if __name__ == "__main__":
    main(sys.argv[1])
