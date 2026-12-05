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
    sentences = [x for x in re.split(r"(?<=[.!?])\s+", flat) if "Photo d'illustration" in x]
    report("the CREDITS.md sentence about \"Photo d'illustration\" says it is planned (names Phase 3b-2)",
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


if __name__ == "__main__":
    main(sys.argv[1])
