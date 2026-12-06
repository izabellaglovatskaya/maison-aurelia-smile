"""End-to-end checks of the booking form (Phase 4a) through Contact Form 7's REST endpoint, standard library only.

Usage: python3 -I -B check_booking.py MODE ORIGIN MARK FR_FORM_ID EN_FORM_ID FR_PAGE_ID EN_PAGE_ID SITE_TITLE [EXTRA...]
  MODE   full   all submissions (valid, invalid, spam, links) with the accented site title, then the cookie checks.
                EXTRA: OLD_FR OLD_EN NEAR_FR NEAR_EN POOL_FILE. The four tokens are correctly signed tokens minted inside the
                copy by the caller (aged 7300 s: too old; aged 6900 s: still valid). POOL_FILE is a mode 600 file of lines
                "KIND LANG TOKEN" minted inside the copy with the real key, aged about 600 s: KIND pool = a valid token of
                the form of LANG (every accepted submission needs its own, R100); KIND old2 = a token of the OLD two-part
                format TIME.SIG with a valid signature. A token is not a secret; the key never reaches this script
         title  one valid submission, to see how a site title with a comma and a dot but no accent is written in From
         limit  rate limit: 5 valid French submissions are accepted, the 6th (French) and a 7th (English) are spam; each
                of the 7 submissions has its own freshly fetched page token (so the 6th is refused because of the limit,
                never because of a replayed token)
         one    one valid submission; EXTRA: EXPECTED_STATUS (mail_sent or spam) LANG [TOKEN]: with TOKEN that token is sent
                as it is (no page fetch, no waiting), without it the page is fetched and the 3 seconds are waited
         invalid  one INVALID submission (the required email is empty); EXTRA: LANG TOKEN: validation_failed, the email field
                flagged, no mail. A refused submission must not use up its token (the caller checks that)
Phase 4b / R100: every submission carries a single-use _mas_ts token TIME.NONCE.SIGNATURE and an empty mas-website (the
honeypot). A token that was accepted once is spam the second time.
  MARK   a unique random marker of this test run (every submission carries it)
Prints "PASS name" or "FAIL name"; exit status 0 always (the caller counts the lines). The caller sets the site title
(wp option update blogname) before the run and puts it back afterwards, and counts the database rows before and after.

The CF7 REST call (CF7 6.2.6, includes/rest-api.php): POST /wp-json/contact-form-7/v1/contact-forms/ID/feedback as
multipart/form-data with _wpcf7 (form id), _wpcf7_version, _wpcf7_locale (fr_FR / en_GB), _wpcf7_unit_tag
(wpcf7-fID-pPAGE-o1), _wpcf7_container_post (the contact page id), _wpcf7_posted_data_hash (empty) and the fields.
The answer is JSON: status (mail_sent, validation_failed, ...), message, invalid_fields [{field, message, idref, error_id}].

Mailpit is shared (127.0.0.1:1025 SMTP, 8025 API): this script only SEARCHES for MARK (quoted phrase) and reads and
deletes the messages that search returns, never any other message. Every submission carries MARK in the message, and
every address it uses is TOKEN-MARK@example.com. The caller deletes everything found by MARK on exit.
"""
import email
import email.header
import email.utils
import json
import re
import smtplib
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from email.message import EmailMessage

MAILPIT = "http://127.0.0.1:8025"
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
CF7_VERSION = "6.2.6"
LOCALE = {"fr": "fr_FR", "en": "en_GB"}
SERVICES = {
    "fr": ["Soins généraux", "Hygiène", "Implants", "Dentisterie esthétique"],
    "en": ["General care", "Hygiene", "Implants", "Aesthetic dentistry"],
}
NBSP = " "
SUBJECT = {"fr": "Demande de rendez-vous" + NBSP + ": %s", "en": "Appointment request: %s"}
NOT_OWN_LANG = {"fr": r"\b(?:the|your|please|field|sent)\b", "en": r"\b(?:veuillez|champ|votre|vous|merci)\b"}
PAGES = {"fr": "/contact/", "en": "/en/contact-us/"}
SPAM_MSG = {"fr": "L’envoi n’a pas pu être accepté. Veuillez recharger la page et réessayer plus tard, ou appeler la clinique.",
            "en": "Your request could not be accepted. Please reload the page and try again later, or call the clinic."}
LINK_MSG = {"fr": "Merci de ne pas mettre de lien dans le message.", "en": "Please do not put links in the message."}
TOKEN_RE = r"^[0-9]{10}\.[a-f0-9]{16}\.[a-f0-9]{64}$"
OLD_TOKEN_RE = r"^[0-9]{10}\.[a-f0-9]{64}$"  # the two-part format before R100: refused now, even with a valid signature
WAIT_SECONDS = 3.5  # a little more than the 3 seconds the server asks for
RECIPIENT = "rendez-vous@example.com"
SENDER = "no-reply@example.com"

# Every submission of the full run: 25 valid (16 French, 9 English), 58 invalid (29 per language), 2 name-injection,
# 26 spam (13 per language), 4 replay (2 per language: the first accepted, the second with the same token refused),
# 28 link cases (14 per language) = 143. Update with every case added or removed.
SUBMISSIONS_IN_FULL_RUN = 143
ACCEPTED_IN_FULL_RUN = 27  # 25 valid + the 2 first submissions of the replay cases (the 2 name-injection ones may add 2 more)


def report(name, ok):
    print(("PASS " if ok else "FAIL ") + name)


# ---------------------------------------------------------------- Mailpit (only what MARK finds)
def mp(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(MAILPIT + path, data=data, method=method,
                                 headers={"Host": "127.0.0.1:8025", "Content-Type": "application/json"})
    try:
        with OPENER.open(req, timeout=10) as r:
            return r.read()
    except Exception:  # noqa: BLE001
        return None


def mp_search(token):
    """Summaries of the messages that contain the quoted phrase TOKEN (None when Mailpit cannot be reached)."""
    raw = mp("GET", "/api/v1/search?limit=200&query=" + urllib.parse.quote('"%s"' % token))
    try:
        return json.loads(raw)["messages"]
    except Exception:  # noqa: BLE001
        return None


def mp_message(mid):
    raw = mp("GET", "/api/v1/message/" + urllib.parse.quote(mid))
    try:
        return json.loads(raw)
    except Exception:  # noqa: BLE001
        return None


def mp_raw(mid):
    raw = mp("GET", "/api/v1/message/%s/raw" % urllib.parse.quote(mid))
    return raw.decode("utf-8", "replace") if raw is not None else ""


def mp_find(token, expect, wait=4.0):
    """Wait until the search finds EXPECT messages (for 0: look twice), return the summaries."""
    end, found = time.time() + wait, None
    while True:
        found = mp_search(token)
        if found is not None and len(found) >= expect and (expect > 0 or time.time() > end - wait + 0.3):
            return found
        if time.time() > end:
            return found or []
        time.sleep(0.25)


# ---------------------------------------------------------------- the CF7 REST call
def submit(origin, form_id, page_id, lang, fields):
    """POST the fields as multipart/form-data. Return (http status, headers, parsed JSON or {})."""
    boundary = "----masboundary7d4a1c"
    items = [("_wpcf7", str(form_id)), ("_wpcf7_version", CF7_VERSION), ("_wpcf7_locale", LOCALE[lang]),
             ("_wpcf7_unit_tag", "wpcf7-f%s-p%s-o1" % (form_id, page_id)), ("_wpcf7_container_post", str(page_id)),
             ("_wpcf7_posted_data_hash", "")]
    items += [(k, v) for k, v in fields.items() if v is not None]
    body = b""
    for k, v in items:
        body += ("--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n" % (boundary, k)).encode() + v.encode("utf-8") + b"\r\n"
    body += ("--%s--\r\n" % boundary).encode()
    req = urllib.request.Request("%s/wp-json/contact-form-7/v1/contact-forms/%s/feedback" % (origin, form_id), data=body, method="POST",
                                 headers={"Content-Type": "multipart/form-data; boundary=" + boundary, "Accept": "application/json",
                                          "User-Agent": "mas-booking-test"})
    try:
        with OPENER.open(req, timeout=30) as r:
            code, headers, raw = r.status, r.headers, r.read()
    except urllib.error.HTTPError as e:
        code, headers, raw = e.code, e.headers, e.read()
    except Exception:  # noqa: BLE001
        return 0, {}, {}
    try:
        return code, headers, json.loads(raw.decode("utf-8", "replace"))
    except ValueError:
        return code, headers, {}


def fetch_page(origin, lang):
    """The contact page HTML of one language ('' when it cannot be read)."""
    try:
        with OPENER.open(origin + PAGES[lang], timeout=30) as r:
            return r.read().decode("utf-8", "replace")
    except Exception:  # noqa: BLE001
        return ""


def inputs_named(html, name):
    """The attribute dicts of every <input> of the page with this name."""
    out = []
    for tag in re.findall(r"<input\b[^>]*>", html, re.I):
        attrs = dict(re.findall(r'([\w:-]+)\s*=\s*"([^"]*)"', tag))
        if attrs.get("name") == name:
            out.append(attrs)
    return out


def page_token(origin, lang):
    """The value of the page's hidden _mas_ts input ('' when there is none or more than one)."""
    found = inputs_named(fetch_page(origin, lang), "_mas_ts")
    return found[0].get("value", "") if len(found) == 1 else ""


def has_cookie(headers):
    return bool(headers) and any(k.lower() == "set-cookie" for k in headers.keys())


# ---------------------------------------------------------------- the cases
def digits(s):
    return sum(c.isdigit() for c in s)


PHONE_OK = "+41 22 000 00 00"
PHONE_6 = "12 34 56"
# 15 digits is the most an international number has (E.164) and Contact Form 7's own phone rule (browser and server).
PHONE_15 = "022 (000) 00.00/12345"
assert digits(PHONE_6) == 6 and digits(PHONE_15) == 15 and digits(PHONE_OK) == 11


class Pool:
    """The tokens minted by the caller (file of "KIND LANG TOKEN" lines). Each token is handed out once."""

    def __init__(self, path):
        self.pool, self.old2, self.used, self.short = {"fr": [], "en": []}, {"fr": [], "en": []}, [], 0
        try:
            lines = open(path, encoding="utf-8").read().splitlines() if path else []
        except OSError:
            lines = []
        for line in lines:
            parts = line.split()
            if len(parts) == 3 and parts[1] in ("fr", "en") and parts[0] in ("pool", "old2"):
                (self.pool if parts[0] == "pool" else self.old2)[parts[1]].append(parts[2])

    def take(self, lang):
        """The next unused valid token of the form of LANG ('' when the pool is empty)."""
        if not self.pool[lang]:
            self.short += 1
            return ""
        tok = self.pool[lang].pop(0)
        self.used.append(tok)
        return tok

    def old_format(self, lang):
        return self.old2[lang][0] if self.old2[lang] else ""


class Ctx:
    def __init__(self, origin, mark, ids, pages, near=None):
        self.origin, self.mark, self.ids, self.pages = origin, mark, ids, pages
        self.near = near or {}  # correctly signed tokens aged 6900 s, minted by the caller


# The messages that must be refused as links (each holds exactly one link form), and case variants. R104: a bare domain
# (with or without a path), a disguised scheme (hxxp) and a disguised dot ([.]) count as links too.
LINK_FORMS = [("domain", "Voyez example.com"), ("domain-path", "Voyez clinique-exemple.ch/rdv"), ("http", "Voyez http://example.com"),
              ("https", "Voyez https://example.com/page"), ("ftp", "Voyez ftp://example.com/f"),
              ("www", "Voyez www.example.com"), ("anchor", 'Voyez <a href="x">ici'), ("bbcode", "Voyez [url=x]ici"),
              ("hxxp", "Voyez hxxp://exemple"), ("dot-in-brackets", "Voyez exemple[.]com"),
              ("HTTP-upper", "Voyez HTTP://EXAMPLE.COM"), ("WWW-mixed", "Voyez WwW.Example.com"), ("URL-upper", "Voyez [URL]x"),
              ("DOMAIN-upper", "Voyez EXAMPLE.ORG")]


def link_cases(ctx, lang):
    """(id, fields): each must give validation_failed on your-message, with the message in the page language, and no mail."""
    out = []
    for n, text in LINK_FORMS:
        tok = "%slink-%s-%s" % (lang, n.lower(), ctx.mark)
        out.append(dict(id="%s-link-%s" % (lang, n), token=tok, fields=base(lang, tok, **{"your-message": "%s %s" % (text, tok)})))
    return out


def three_parts(tok):
    """TIME, NONCE, SIGNATURE of a valid token ('', '', '' when it has not three parts)."""
    p = tok.split(".")
    return tuple(p) if len(p) == 3 else ("", "", "")


def spam_cases(ctx, lang, pool, old):
    """(id, token, fields): each must give status spam with the spam message of the page language, and no mail."""
    other = "en" if lang == "fr" else "fr"
    good = pool.take(lang)
    t, n, g = three_parts(good)
    forged = ".".join((t, n, g[:-1] + ("0" if g[-1:] != "0" else "1"))) if g else "1690000000." + "0" * 16 + "." + "0" * 64
    not_hex = ".".join((t, "z" * 16, g)) if g else "1690000000." + "z" * 16 + "." + "0" * 64
    swapped = ".".join((t, "0123456789abcdef" if n != "0123456789abcdef" else "fedcba9876543210", g)) if g else "1690000000." + "0" * 16 + "." + "0" * 64
    nonce15 = ".".join((t, n[:15], g)) if g else "1690000000." + "0" * 15 + "." + "0" * 64
    upper = ".".join((t, n.upper() if n.upper() != n else "ABCDEF0123456789", g)) if g else "1690000000." + "A" * 16 + "." + "0" * 64
    future = ".".join((str(int(t) + 86400), n, g)) if g else "2690000000." + "0" * 16 + "." + "0" * 64
    plan = [("honeypot-filled", {"mas-website": "https://example.com/", "_mas_ts": pool.take(lang)}),
            ("token-missing", {"_mas_ts": None}),
            ("token-malformed", {"_mas_ts": "not-a-token"}),
            ("token-forged-signature", {"_mas_ts": forged}),
            ("token-nonce-not-hex", {"_mas_ts": not_hex}),
            ("token-nonce-swapped-signature-kept", {"_mas_ts": swapped}),
            ("token-nonce-15-hex", {"_mas_ts": nonce15}),
            ("token-nonce-uppercase-hex", {"_mas_ts": upper}),
            ("token-time-in-the-future", {"_mas_ts": future}),
            ("token-of-the-other-language-form", {"_mas_ts": pool.take(other)}),
            ("token-too-fresh", {"_mas_ts": "FRESH"}),
            ("token-too-old-7300s", {"_mas_ts": old.get(lang, "")}),
            ("token-old-two-part-format-valid-signature", {"_mas_ts": pool.old_format(lang)})]
    out = []
    for n, over in plan:
        tok = "%ss-%s-%s" % (lang, n, ctx.mark)
        out.append(dict(id="%s-spam-%s" % (lang, n), token=tok, over=over, fields=base(lang, tok)))
    return out


def base(lang, token, **over):
    """A valid submission; any key can be replaced, None leaves the field out."""
    f = {"your-name": "Test Visitor", "your-email": "%s@example.com" % token, "your-phone": PHONE_OK,
         "contact-language": "fr", "service": SERVICES[lang][0], "your-message": "Demande de test %s" % token, "consent": "1"}
    f.update(over)
    return f


def run_valid_cases(ctx, lang):
    """The valid submissions of one page language: (case id, fields, expectations)."""
    cases = []
    for i, service in enumerate(SERVICES[lang]):
        tok = "%sv%02d-%s" % (lang, i + 1, ctx.mark)
        cases.append(dict(id="%sv%02d" % (lang, i + 1), token=tok, lang=lang, service=service, primary=True,
                          phone=PHONE_OK if i % 2 == 0 else "", clang="fr" if i % 2 == 0 else "en", empty_msg=False,
                          fields=base(lang, tok, service=service, **{"your-phone": PHONE_OK if i % 2 == 0 else "",
                                                                   "contact-language": "fr" if i % 2 == 0 else "en"})))
    # Phase 4b: an email address and the word "example" are not a link; a token 6900 s old is still inside the 2 hours.
    tok = "%slookalike-%s" % (lang, ctx.mark)
    cases.append(dict(id=lang + "-link-lookalikes", token=tok, lang=lang, service=SERVICES[lang][0], primary=False, phone=PHONE_OK,
                      clang="fr", empty_msg=False,
                      fields=base(lang, tok, **{"your-message": "Demande %s : \u00e9crire \u00e0 contact@example.com, par example." % tok})))
    # R104: an email address written in the message is not a link (the bare-domain check ignores it).
    tok = "%semailinmsg-%s" % (lang, ctx.mark)
    cases.append(dict(id=lang + "-email-address-in-message", token=tok, lang=lang, service=SERVICES[lang][0], primary=False, phone=PHONE_OK,
                      clang="fr", empty_msg=False,
                      fields=base(lang, tok, **{"your-message": "Demande %s. Mon autre adresse : autre-%s@example.com" % (tok, tok)})))
    # R104 (review): an email address whose local part ends like a domain (anna.li@, jean.fr@) is not a link either.
    tok = "%semaildots-%s" % (lang, ctx.mark)
    cases.append(dict(id=lang + "-email-local-part-like-a-domain", token=tok, lang=lang, service=SERVICES[lang][0], primary=False, phone=PHONE_OK,
                      clang="fr", empty_msg=False,
                      fields=base(lang, tok, **{"your-message": "Demande %s : anna.li@example.com ou jean.fr@example.com" % tok})))
    # R104: abbreviations, decimal numbers and a dot without a space are not a domain.
    tok = "%sabbrev-%s" % (lang, ctx.mark)
    cases.append(dict(id=lang + "-abbreviations-not-a-domain", token=tok, lang=lang, service=SERVICES[lang][0], primary=False, phone=PHONE_OK,
                      clang="fr", empty_msg=False,
                      fields=base(lang, tok, **{"your-message": "Demande %s : p.ex. le 12.03 vers 9.30, s.v.p., M.Dupont, etc." % tok})))
    tok = "%saged-%s" % (lang, ctx.mark)
    cases.append(dict(id=lang + "-token-6900s-old", token=tok, lang=lang, service=SERVICES[lang][0], primary=False, phone=PHONE_OK,
                      clang="fr", empty_msg=False, fields=base(lang, tok, **{"_mas_ts": ctx.near.get(lang, "")})))
    if lang == "fr":
        more = [("name2", {"your-name": "Zo"}), ("name80", {"your-name": "Xx" * 40}), ("phone6", {"your-phone": PHONE_6}),
                ("phone15", {"your-phone": PHONE_15}),
                ("unicode", {"your-name": "Zoé O’Brien-Müller"})]
        for n, over in more:
            tok = "fr%s-%s" % (n, ctx.mark)
            cases.append(dict(id="fr-" + n, token=tok, lang=lang, service=SERVICES[lang][0], primary=False,
                              phone=over.get("your-phone", PHONE_OK), clang="fr", empty_msg=False, fields=base(lang, tok, **over)))
        tok = "frmsg1000-%s" % ctx.mark
        msg = (tok + " ").ljust(1000, "x")
        cases.append(dict(id="fr-message-1000", token=tok, lang=lang, service=SERVICES[lang][0], primary=False, phone=PHONE_OK,
                          clang="fr", empty_msg=False, fields=base(lang, tok, **{"your-message": msg})))
        tok = "frheaderinmsg-%s" % ctx.mark
        msg = "Bonjour %s\r\nBcc: attacker-%s@example.com\r\nCc: other-%s@example.com" % (tok, tok, tok)
        cases.append(dict(id="fr-header-text-in-message", token=tok, lang=lang, service=SERVICES[lang][0], primary=False, phone=PHONE_OK,
                          clang="fr", empty_msg=False, attacker="attacker-" + tok, fields=base(lang, tok, **{"your-message": msg})))
    return cases


def invalid_cases(ctx, lang):
    """(id, field that must be flagged, fields): each must give validation_failed and no mail."""
    out = []

    def add(n, field, **over):
        tok = "%si-%s-%s" % (lang, n, ctx.mark)
        over = {k: (v.replace("@TOKEN@", tok) if isinstance(v, str) else v) for k, v in over.items()}
        f = base(lang, tok, **{"your-message": "Demande invalide %s" % tok})
        f.update(over)
        out.append(dict(id="%s-invalid-%s" % (lang, n), token=tok, field=field, fields=f))

    add("name-1-char", "your-name", **{"your-name": "A"})
    add("name-81-chars", "your-name", **{"your-name": "Xx" * 40 + "x"})
    add("name-empty", "your-name", **{"your-name": ""})
    add("email-empty", "your-email", **{"your-email": ""})
    add("email-not-an-address", "your-email", **{"your-email": "not-an-email"})
    add("email-two-addresses", "your-email", **{"your-email": "a@example.com, b@example.com"})
    add("email-header-injection", "your-email", **{"your-email": "v@example.com\r\nBcc: attacker@TOKEN@@example.com"})
    add("email-header-injection-lf", "your-email", **{"your-email": "v@example.com\nCc: attacker@example.com"})
    add("phone-letters", "your-phone", **{"your-phone": "abc 123456"})
    add("phone-5-digits", "your-phone", **{"your-phone": "12 345"})
    add("phone-16-digits", "your-phone", **{"your-phone": "022 000 00 00/123456"})
    add("phone-bad-characters", "your-phone", **{"your-phone": "+41 22 000 00 00 #5"})
    add("phone-header-injection", "your-phone", **{"your-phone": "0220000000\r\nBcc: attacker@example.com"})
    add("service-unknown", "service", **{"service": "Orthodontie" if lang == "fr" else "Orthodontics"})
    add("service-other-language", "service", **{"service": SERVICES["en" if lang == "fr" else "fr"][0]})
    add("service-empty", "service", **{"service": ""})
    add("service-header-injection", "service", **{"service": SERVICES[lang][1] + "\r\nBcc: attacker@example.com"})
    add("language-unknown", "contact-language", **{"contact-language": "de"})
    add("language-missing", "contact-language", **{"contact-language": None})
    # The radio group is plain [radio] (CF7 has no radio*): an empty value and the shown label instead of fr / en
    # must be refused by the server too.
    add("language-empty", "contact-language", **{"contact-language": ""})
    add("language-label-not-value", "contact-language", **{"contact-language": "Français"})
    # R93: Unicode line and paragraph separators and invisible format characters are refused in the name and the phone.
    for n, ch in (("2028", "\u2028"), ("2029", "\u2029"), ("0085", "\u0085"), ("200b", "\u200b"), ("202e", "\u202e")):
        add("name-u%s" % n, "your-name", **{"your-name": "Test" + ch + "Visitor"})
    add("phone-u2028", "your-phone", **{"your-phone": "022 000" + "\u2028" + "00 00"})
    add("message-1001-chars", "your-message", **{"your-message": ("x" * 1001)})
    add("consent-missing", "consent", **{"consent": None})
    return out


# ---------------------------------------------------------------- checking one message
def split_headers(raw):
    head = re.split(r"\r?\n\r?\n", raw, maxsplit=1)[0]
    return re.sub(r"\r?\n[ \t]+", " ", head)


def from_display(raw_head):
    m = re.search(r"(?mi)^From:[ \t]*(.*)$", raw_head)
    return m.group(1).strip() if m else ""


def quoted_or_encoded(from_hdr):
    m = re.match(r"^(?P<disp>.*?)\s*<%s>\s*$" % re.escape(SENDER), from_hdr)
    if not m:
        return False
    disp = m.group("disp")
    if re.fullmatch(r'"(?:[^"\\]|\\.)+"', disp):
        return True
    # RFC 2047 in a phrase: a mix of encoded-words and plain words made only of atext characters (no , . ; : < > ( ) @ " \ [ ]).
    enc = r"=\?[\w-]+\?[BbQq]\?[^?\s]+\?="
    atom = r"[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+"
    return bool(re.fullmatch(r"(?:%s|%s)(?:\s+(?:%s|%s))*" % (enc, atom, enc, atom), disp) and re.search(enc, disp))


def decoded_name(from_hdr):
    name = email.utils.parseaddr(from_hdr)[0]
    return str(email.header.make_header(email.header.decode_header(name)))


def addrs(lst):
    return [a.get("Address") for a in (lst or [])]


def mail_problems(m, raw, case, site_title):
    """The ways in which a delivered booking mail differs from item 3 of the plan (empty list: none)."""
    p = []
    lang, tok = case["lang"], case["token"]
    head = split_headers(raw)
    if addrs(m.get("To")) != [RECIPIENT]:
        p.append("To")
    if addrs(m.get("Cc")) or addrs(m.get("Bcc")):
        p.append("Cc/Bcc recipients")
    if re.search(r"(?mi)^(?:Bcc|Cc):", head):
        p.append("Bcc/Cc header")
    if len(re.findall(r"(?mi)^To:", head)) != 1 or len(re.findall(r"(?mi)^Reply-To:", head)) != 1:
        p.append("To/Reply-To header count")
    if addrs(m.get("ReplyTo")) != ["%s@example.com" % tok]:
        p.append("Reply-To")
    if (m.get("From") or {}).get("Address") != SENDER:
        p.append("From address")
    if m.get("Subject") != SUBJECT[lang] % case["service"]:
        p.append("subject %r" % m.get("Subject"))
    if case.get("attacker") and case["attacker"] in head:
        p.append("attacker address in the headers")
    return p


def body_problems(m, case):
    p = []
    text = m.get("Text") or ""
    lines = [l for l in text.splitlines() if l.strip()]
    flat = text.replace(NBSP, " ")
    f = case["fields"]
    if (f["your-name"] not in text) or (f["your-email"] not in text):
        p.append("name/email")
    if case["phone"]:
        if case["phone"] not in text:
            p.append("phone")
    elif not re.search(r"(?m)^[^\n]*:\s*—\s*$", flat):
        p.append("empty phone is not an em dash")
    if any(re.search(r"[:]\s*$", l.replace(NBSP, " ")) for l in lines):
        p.append("a label with no value")
    if not re.search(r":\s*%s\b" % case["clang"], flat):
        p.append("language value")
    if case["service"] not in text:
        p.append("service")
    if f["your-message"].splitlines()[0].strip()[:60] not in text:
        p.append("message")
    last = {"fr": r"envoy[ée].*d[ée]mo", "en": r"sent .*demo"}[case["lang"]]
    if not lines or not re.search(last, lines[-1], re.I):
        p.append("last line (demo site)")
    if (m.get("HTML") or "").strip():
        p.append("HTML part (must be plain text)")
    return p


# ---------------------------------------------------------------- the run
def bootstrap(origin):
    """Fetch the token of each language's page, then wait until both are older than 3 seconds (once)."""
    tokens = {lang: page_token(origin, lang) for lang in ("fr", "en")}
    time.sleep(WAIT_SECONDS)
    return tokens


def main(mode, origin, mark, fr_form, en_form, fr_page, en_page, site_title, *extra):
    extra = list(extra) + [""] * 5
    near = {"fr": extra[2], "en": extra[3]} if mode == "full" else {}
    pool = Pool(extra[4] if mode == "full" else "")
    ctx = Ctx(origin, mark, {"fr": fr_form, "en": en_form}, {"fr": fr_page, "en": en_page}, near)
    tokens = {} if mode in ("one", "invalid", "limit") else bootstrap(origin)
    if mode == "invalid":
        lang, override = extra[0] or "fr", extra[1]
        tok = "invalid-%s-%s" % (lang, mark)
        f = base(lang, tok, **{"_mas_ts": override, "mas-website": "", "your-email": ""})
        code, hdrs, js = submit(origin, ctx.ids[lang], ctx.pages[lang], lang, f)
        found = mp_find(tok, 0)
        flagged = [x.get("field") for x in js.get("invalid_fields", [])]
        report("[%s invalid submission] status validation_failed and your-email flagged (status %s, flagged: %s)" % (lang, js.get("status"), " ".join(map(str, flagged)) or "none"),
               code == 200 and js.get("status") == "validation_failed" and "your-email" in flagged)
        report("[%s invalid submission] no mail in Mailpit for it (found %d)" % (lang, len(found or [])), not found)
        return
    if mode == "one":
        want, lang = extra[0], extra[1] or "fr"
        override = extra[2]
        if not override:
            tokens = {lang: page_token(origin, lang)}
            time.sleep(WAIT_SECONDS)
        tok = "one-%s-%s" % (lang, mark)
        f = base(lang, tok, **{"_mas_ts": override or tokens.get(lang, ""), "mas-website": ""})
        code, hdrs, js = submit(origin, ctx.ids[lang], ctx.pages[lang], lang, f)
        found = mp_find(tok, 1 if want == "mail_sent" else 0)
        report("[%s one submission] status %s (got %s)" % (lang, want, js.get("status")), code == 200 and js.get("status") == want)
        report("[%s one submission] %d mail(s) in Mailpit for this submission (found %d)" % (lang, 1 if want == "mail_sent" else 0, len(found or [])),
               len(found or []) == (1 if want == "mail_sent" else 0))
        msg = js.get("message", "")
        report("[%s one submission] the answer message %s" % (lang, "is the spam message of the page language" if want == "spam" else "is the form's own, not the spam message"),
               (msg == SPAM_MSG[lang]) if want == "spam" else (bool(msg) and msg not in SPAM_MSG.values()))
        return
    if mode == "limit":
        sent = 0
        # R100: each of the 7 submissions has its own freshly fetched token (two loads give two tokens), waited 3.5 s once.
        fresh = {n: page_token(origin, "en" if n == 7 else "fr") for n in range(1, 8)}
        time.sleep(WAIT_SECONDS)
        for n in range(1, 8):
            lang = "en" if n == 7 else "fr"
            tok = "rl%d-%s" % (n, mark)
            code, hdrs, js = submit(origin, ctx.ids[lang], ctx.pages[lang], lang, base(lang, tok, **{"_mas_ts": fresh[n], "mas-website": ""}))
            found = mp_find(tok, 1 if n <= 5 else 0)
            if n <= 5:
                sent += len(found or [])
                report("[rate limit] submission %d of 5 is accepted: mail_sent and one mail (status %s, mails %d)" % (n, js.get("status"), len(found or [])),
                       code == 200 and js.get("status") == "mail_sent" and len(found or []) == 1)
            else:
                report("[rate limit] submission %d (%s form) is over the limit of 5 per hour for this address: status spam, the spam message of the %s page, no mail (status %s, mails %d)"
                       % (n, lang, lang, js.get("status"), len(found or [])),
                       code == 200 and js.get("status") == "spam" and js.get("message") == SPAM_MSG[lang] and not found)
        report("[rate limit] Mailpit holds exactly the 5 accepted mails of this block", sent == 5)
        return
    cookies = []  # every response of the run: did it set a cookie?

    # Plumbing: send a canned message through SMTP, find it by its marker, read it, delete it by its id.
    st = "selftest-%s" % mark
    sent = False
    try:
        em = EmailMessage()
        em["From"], em["To"], em["Subject"] = "Test <%s>" % SENDER, "selftest@example.com", st
        em.set_content("Self-test of the Mailpit helper, %s." % st)
        with smtplib.SMTP("127.0.0.1", 1025, timeout=10) as s:
            s.send_message(em)
        sent = True
    except Exception:  # noqa: BLE001
        pass
    got = mp_find(st, 1) if sent else []
    detail = mp_message(got[0]["ID"]) if len(got) == 1 else None
    report("mail helper self-test: a message sent through SMTP is found by its marker and read back (Mailpit reachable)",
           len(got) == 1 and bool(detail) and detail.get("Subject") == st)
    if got:
        mp("DELETE", "/api/v1/messages", {"IDs": [g["ID"] for g in got]})
    report("mail helper self-test: the message is gone after its id was deleted", sent and mp_find(st, 0) == [])

    statuses = []

    for lang in ("fr", "en"):
        html = fetch_page(origin, lang)
        ts, hp = inputs_named(html, "_mas_ts"), inputs_named(html, "mas-website")
        report("[%s] the contact page has exactly one _mas_ts input of the form TIME.NONCE.SIGNATURE (10 digits, dot, 16 hex, dot, 64 hex)" % lang,
               len(ts) == 1 and bool(re.match(TOKEN_RE, ts[0].get("value", ""))) and bool(re.match(TOKEN_RE, tokens.get(lang, ""))))
        report("[%s] two loads of the contact page give two different valid tokens (the random part differs even in the same second)" % lang,
               len(ts) == 1 and bool(re.match(TOKEN_RE, ts[0].get("value", ""))) and bool(re.match(TOKEN_RE, tokens.get(lang, "")))
               and ts[0].get("value") != tokens.get(lang))
        report("[%s] the contact page has exactly one mas-website input (the honeypot) and its value is empty" % lang,
               len(hp) == 1 and hp[0].get("value", "x") == "")

    def sub(lang, fields):
        fields = dict(fields)
        if "_mas_ts" not in fields:  # every submission gets its own token (R100); None (set by a case) leaves the field out
            fields["_mas_ts"] = pool.take(lang)
        fields.setdefault("mas-website", "")
        code, hdrs, js = submit(origin, ctx.ids[lang], ctx.pages[lang], lang, fields)
        cookies.append(has_cookie(hdrs))
        statuses.append(js.get("status"))
        return code, js

    if mode == "title":
        case = run_valid_cases(ctx, "fr")[0]
        case["token"] = "fr-title-" + mark
        case["fields"] = base("fr", case["token"], **{"_mas_ts": tokens.get("fr", ""), "mas-website": ""})
        code, js = sub("fr", case["fields"])
        found = mp_find(case["token"], 1)
        m = mp_message(found[0]["ID"]) if len(found) == 1 else None
        head = split_headers(mp_raw(found[0]["ID"])) if m else ""
        hdr = from_display(head)
        report("a site title with a comma and a dot (no accent) is written in From as a quoted string or encoded words, never bare (%s)" % (hdr[:70] or "no mail"),
               code == 200 and js.get("status") == "mail_sent" and bool(m) and quoted_or_encoded(hdr) and decoded_name(hdr) == site_title)
        report("the plain site title never appears as a bare, unquoted display name in the From header", bool(hdr) and not re.match(r"^[^\"=<]*,", hdr))
        return

    # ---- valid submissions
    sent_tokens, all_cases = [], []
    for lang in ("fr", "en"):
        for case in run_valid_cases(ctx, lang):
            all_cases.append(case)
            code, js = sub(lang, case["fields"])
            case["resp"] = (code, js)
            found = mp_find(case["token"], 1)
            case["found"] = found
            case["m"] = mp_message(found[0]["ID"]) if len(found) == 1 else None
            case["raw"] = mp_raw(found[0]["ID"]) if case["m"] else ""
            tag = "[%s %s]" % (lang, case["id"])
            ok = code == 200 and js.get("status") == "mail_sent" and len(found) == 1 and bool(case["m"])
            probs = mail_problems(case["m"], case["raw"], case, site_title) if ok else ["no mail"]
            report("%s status mail_sent, exactly one Mailpit message, To %s only, Reply-To the visitor, no Cc or Bcc, From %s, subject as agreed (%s; status %s)"
                   % (tag, RECIPIENT, SENDER, ", ".join(probs) or "ok", js.get("status")), ok and not probs)
            if case["primary"]:
                m = case["m"] or {}
                hdr = from_display(split_headers(case["raw"]))
                report("%s the From display name is the site title %r, quoted or RFC 2047 encoded (From: %s)" % (tag, site_title, hdr[:80]),
                       bool(case["m"]) and quoted_or_encoded(hdr) and decoded_name(hdr) == site_title and (m.get("From") or {}).get("Name") == site_title)
                bp = body_problems(m, case) if case["m"] else ["no mail"]
                report("%s the plain-text body has name, email, phone (or an em dash), language, service, message and a last line from the demo site (%s)"
                       % (tag, ", ".join(bp) or "ok"), case["m"] is not None and not bp)
            else:
                bp = body_problems(case["m"], case) if case["m"] else ["no mail"]
                report("%s the body is complete (%s)" % (tag, ", ".join(bp) or "ok"), case["m"] is not None and not bp)
            if case["m"]:
                sent_tokens.append(case["token"])

    # ---- invalid submissions: validation_failed, the field is flagged, no mail
    messages = {"fr": [], "en": []}  # only from real CF7 validation_failed answers (a WordPress 404 text proves nothing)
    top = {"fr": [], "en": []}
    for lang in ("fr", "en"):
        for case in invalid_cases(ctx, lang):
            code, js = sub(lang, case["fields"])
            flagged = [x.get("field") for x in js.get("invalid_fields", [])]
            if js.get("status") == "validation_failed":
                top[lang].append(js.get("message", ""))
                messages[lang] += [js.get("message", "")] + [x.get("message", "") for x in js.get("invalid_fields", [])]
            found = mp_find(case["token"], 0)
            report("[%s %s] status validation_failed (not mail_failed, spam or acceptance_missing), the field %s is flagged, and no mail is sent (status %s, flagged: %s, mails %d)"
                   % (lang, case["id"], case["field"], js.get("status"), " ".join(map(str, flagged)) or "none", len(found or [])),
                   code == 200 and js.get("status") == "validation_failed" and case["field"] in flagged and not found)

    # A header-injection attempt in the name: rejected, or the value is neutralised. Never a Bcc, Cc or extra To.
    for lang in ("fr", "en"):
        tok = "%ssafe-name-%s" % (lang, mark)
        f = base(lang, tok, **{"your-name": "Eve\r\nBcc: attacker-%s@example.com\r\nCc: other-%s@example.com" % (tok, tok)})
        code, js = sub(lang, f)
        found = mp_find(tok, 0 if js.get("status") == "validation_failed" else 1)
        probs = []
        for x in found:
            raw = mp_raw(x["ID"])
            m = mp_message(x["ID"]) or {}
            if "attacker" in split_headers(raw) or "other-" in split_headers(raw):
                probs.append("injected address in headers")
            if addrs(m.get("To")) != [RECIPIENT] or addrs(m.get("Cc")) or addrs(m.get("Bcc")):
                probs.append("recipients")
            if re.search(r"(?mi)^(?:Bcc|Cc):", split_headers(raw)):
                probs.append("Bcc/Cc header")
        status_ok = js.get("status") in ("validation_failed", "mail_sent") and (js.get("status") == "mail_sent") == (len(found) == 1)
        report("[%s header injection in the name] rejected (validation_failed, no mail) or neutralised (mail_sent with To %s only, no Cc, no Bcc, nothing injected in the headers) (status %s, problems: %s)"
               % (lang, RECIPIENT, js.get("status"), ", ".join(probs) or "none"), code == 200 and status_ok and not probs)
        if found:
            sent_tokens.append(tok)

    # ---- spam: honeypot, token, minimum time; each is a valid form otherwise, status spam, the spam message, no mail
    old = {"fr": extra[0], "en": extra[1]}
    for lang in ("fr", "en"):
        for case in spam_cases(ctx, lang, pool, old):
            fields = dict(case["fields"])
            fields.update(case["over"])
            if fields.get("_mas_ts") == "FRESH":
                fields["_mas_ts"] = page_token(origin, lang)  # just fetched, submitted at once: under 3 seconds old
            code, js = sub(lang, fields)
            found = mp_find(case["token"], 0)
            report("[%s %s] status spam (not mail_sent or validation_failed), the spam message of the page language, no mail (status %s, mails %d)"
                   % (lang, case["id"], js.get("status"), len(found or [])),
                   code == 200 and js.get("status") == "spam" and js.get("message") == SPAM_MSG[lang] and not found)

    # ---- R100 replay: the first submission with a token is accepted, the second with the same token is spam, no mail
    for lang in ("fr", "en"):
        shared = pool.take(lang)
        t1, t2 = "%sreplay1-%s" % (lang, mark), "%sreplay2-%s" % (lang, mark)
        code, js = sub(lang, base(lang, t1, **{"_mas_ts": shared}))
        found = mp_find(t1, 1)
        report("[%s replay-first] status mail_sent and one mail: the token is used for the first time (status %s, mails %d)" % (lang, js.get("status"), len(found or [])),
               code == 200 and js.get("status") == "mail_sent" and len(found or []) == 1)
        if found:
            sent_tokens.append(t1)
        code, js = sub(lang, base(lang, t2, **{"_mas_ts": shared}))
        found = mp_find(t2, 0)
        report("[%s replay-second] the same token again: status spam, the spam message of the page language, no mail (status %s, mails %d)" % (lang, js.get("status"), len(found or [])),
               code == 200 and js.get("status") == "spam" and js.get("message") == SPAM_MSG[lang] and not found)

    # ---- links in the message: validation_failed on your-message, the message in the page language, no mail
    for lang in ("fr", "en"):
        for case in link_cases(ctx, lang):
            code, js = sub(lang, case["fields"])
            found = mp_find(case["token"], 0)
            bad = [x for x in js.get("invalid_fields", []) if x.get("field") == "your-message"]
            report("[%s %s] status validation_failed, your-message flagged with %r, no mail (status %s, flagged: %s, mails %d)"
                   % (lang, case["id"], LINK_MSG[lang], js.get("status"), " ".join(str(x.get("field")) for x in js.get("invalid_fields", [])) or "none", len(found or [])),
                   code == 200 and js.get("status") == "validation_failed" and len(bad) == 1 and bad[0].get("message") == LINK_MSG[lang] and not found)

    # ---- messages in the page language
    for lang in ("fr", "en"):
        msgs = [x for x in messages[lang] if x]
        own = {"fr": r"champ|erreur|v\u00e9rif|corrig", "en": r"field|error|check|correct"}[lang]
        report("[%s] the validation messages of the 29 validation_failed answers (the form's own and each field's, %d texts) are in the page language"
               % (lang, len(msgs)),
               len(top[lang]) == 29 and len(msgs) >= 56 and all(re.search(own, x, re.I) for x in top[lang])
               and not any(re.search(NOT_OWN_LANG[lang], x, re.I) for x in msgs))

    # ---- everything Mailpit holds for this run
    left = mp_search(mark) or []
    odd = []
    for x in left:
        m = mp_message(x["ID"]) or {}
        if addrs(m.get("To")) != [RECIPIENT] or addrs(m.get("Cc")) or addrs(m.get("Bcc")):
            odd.append(x["ID"][:6])
    report("Mailpit holds exactly the %d mails of the accepted submissions (found %d), all to %s only with no Cc or Bcc recipient (odd: %s)"
           % (len(sent_tokens), len(left), RECIPIENT, " ".join(odd) or "none"), len(left) == len(sent_tokens) and not odd and len(sent_tokens) >= ACCEPTED_IN_FULL_RUN)

    # ---- no cookie on any answer, nor on the contact pages afterwards
    report("none of the %d feedback responses (%d of them mail_sent) sets a cookie (no Set-Cookie header)" % (len(cookies), statuses.count("mail_sent")),
           len(cookies) == SUBMISSIONS_IN_FULL_RUN and statuses.count("mail_sent") >= ACCEPTED_IN_FULL_RUN and not any(cookies))
    report("[token pool] the pool held a token for every submission (missing %d) and no pool token was handed out twice (%d used)" % (pool.short, len(pool.used)),
           pool.short == 0 and len(set(pool.used)) == len(pool.used) and bool(pool.used) and all(re.match(TOKEN_RE, x) for x in pool.used)
           and all(re.match(OLD_TOKEN_RE, pool.old_format(l) or "x") for l in ("fr", "en")))
    for lang, path in (("fr", "/contact/"), ("en", "/en/contact-us/")):
        try:
            with OPENER.open(origin + path, timeout=30) as r:
                code, hdrs = r.status, r.headers
        except Exception:  # noqa: BLE001
            code, hdrs = 0, {}
        report("[%s] the contact page after the submissions: status 200 and no Set-Cookie header" % lang, code == 200 and not has_cookie(hdrs))


if __name__ == "__main__":
    a = sys.argv[1:]
    main(*a[:8], *a[8:])
