"""Static checks of the booking forms (Phase 4a), standard library only.

Usage: python3 -I -B check_forms.py PROJECT_DIR
Prints "PASS name" or "FAIL name" per assertion; exit status 0 always (the caller counts the lines).

Covers (all from the files of the repository, no site needed):
  - content/forms/booking.fr.json and booking.en.json: valid JSON, the agreed keys, the seven fields with their CF7
    types and required markers, radio values, select options, labels, the consent link, the hint, no symptom words,
    French typography, the mail (recipient, sender, Reply-To, subject, body, plain text) and the messages;
  - content/pages/contact.{fr,en}.json: [mas_booking_form] inside the booking block, the old sentence gone;
  - content/pages/privacy.{fr,en}.json: the wording about the form (R87), with the patterns of check_pages.P4;
  - README.md: the sentence that a real client needs a real SMTP service instead of Mailpit (Phase 7).
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_pages as cp  # noqa: E402  (patterns shared with the rendered-page checks)

LANGS = ("fr", "en")
NBSP = " "
SERVICES = cp.FORM_SERVICES
PRIVACY_PATH = {"fr": "/confidentialite/", "en": "/en/privacy/"}
BOOKING_ID = {"fr": "rendez-vous", "en": "appointment"}
TOP_KEYS = {"title", "form", "mail", "messages"}
OPTIONAL_TOP_KEYS = {"additional_settings"}  # CF7 additional settings, e.g. acceptance_as_validation: on (the implementer decides)
MAIL_KEYS = {"subject", "sender", "recipient", "body", "additional_headers", "use_html"}
# The CF7 message keys the booking form needs (the others of CF7 are for modules it does not use).
MESSAGE_KEYS = ["mail_sent_ok", "mail_sent_ng", "validation_error", "spam", "accept_terms", "invalid_required",
                "invalid_too_long", "invalid_too_short", "invalid_email", "invalid_tel"]
CF7_MESSAGE_KEYS = set(MESSAGE_KEYS) | {"invalid_url", "invalid_number", "invalid_date", "upload_failed", "upload_file_too_large",
                                       "upload_file_type_invalid", "upload_failed_php_error", "quiz_answer_not_correct", "captcha_not_match",
                                       "invalid_too_early", "invalid_too_late", "invalid_date_too_early", "invalid_date_too_late"}
SUBJECT = {"fr": "Demande de rendez-vous" + NBSP + ": [service]", "en": "Appointment request: [service]"}
BODY_TAGS = ["[your-name]", "[your-email]", "[your-phone]", "[contact-language]", "[service]", "[your-message]"]
LAST_LINE = {"fr": r"envoy[ée].*d[ée]mo", "en": r"sent .*demo"}
# Words of the other language: a French text must not hold English function words and the other way round.
OTHER_LANG = {"fr": r"\b(?:the|your|please|field|sent|and)\b", "en": r"\b(?:veuillez|champ|votre|vous|merci|envoyé)\b"}
OWN_LANG = {"fr": r"champ|erreur|vérif|corrig", "en": r"field|error|check|correct"}
README_SENTENCE = r"real[^.]{0,80}SMTP|SMTP[^.]{0,120}real"


def report(name, ok):
    print(("PASS " if ok else "FAIL ") + name)


def load(root, *parts):
    try:
        with open(os.path.join(root, *parts), encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def walk(e):
    yield e
    for c in e.get("elements", []):
        yield from walk(c)


def strings(o):
    if isinstance(o, str):
        yield o
    elif isinstance(o, dict):
        for v in o.values():
            yield from strings(v)
    elif isinstance(o, list):
        for v in o:
            yield from strings(v)


# ---- Reading a CF7 form template ----
TAG_RE = re.compile(r"\[(?P<type>[a-z_]+\*?)(?:\s+(?P<name>[\w.-]+))?(?P<rest>(?:\s+(?:\"[^\"]*\"|'[^']*'|[^\s\]]+))*)\s*\]")


def parse_tags(form):
    """List of the CF7 tags of a form template: type, name, options (unquoted words), strings (quoted), position."""
    tags = []
    for m in TAG_RE.finditer(form):
        toks = re.findall(r"\"[^\"]*\"|'[^']*'|[^\s]+", m.group("rest") or "")
        tags.append(dict(type=m.group("type"), name=m.group("name"), pos=m.start(), end=m.end(),
                         options=[t for t in toks if t[0] not in "\"'"], strings=[t[1:-1] for t in toks if t[0] in "\"'"]))
    return tags


def labels_of(form):
    """The <label> elements of the template: (start, end, attributes, inner text without html tags and CF7 tag brackets)."""
    out = []
    for m in re.finditer(r"<label\b([^>]*)>(.*?)</label>", form, re.S | re.I):
        inner = re.sub(r"<[^>]+>", " ", m.group(2))
        inner = re.sub(r"\[/?[a-z_]+\*?(?:\s+[\w.-]+)?(?:\s+(?:\"[^\"]*\"|'[^']*'|[^\s\]]+))*\s*\]", " ", inner)
        out.append((m.start(), m.end(), m.group(1), re.sub(r"\s+", " ", inner.replace(NBSP, " ")).strip(), m.group(2)))
    return out


def visible_strings(form):
    """Text a visitor reads: text outside tags and HTML, the labels of radio buttons and options (value part of a|b cut)."""
    text = re.sub(r"<[^>]+>", " ", form)
    chunks = [re.sub(r"\[/?[a-z_]+\*?[^\]]*\]", " ", text)]
    for t in parse_tags(form):
        chunks.extend(s.split("|")[0] for s in t["strings"])
    return chunks


def field_checks(root, lang):
    tag = "[forms %s]" % lang
    name = "content/forms/booking.%s.json" % lang
    d = load(root, "content", "forms", "booking.%s.json" % lang)
    ok = isinstance(d, dict)
    report("%s %s exists and is a JSON object" % (tag, name), ok)
    d = d if ok else {}
    keys = set(d)
    report("%s the keys are title, form, mail, messages (and at most additional_settings): %s" % (tag, " ".join(sorted(keys)) or "none"),
           ok and TOP_KEYS <= keys <= TOP_KEYS | OPTIONAL_TOP_KEYS)
    title, form, mail, msgs = d.get("title"), d.get("form"), d.get("mail"), d.get("messages")
    report("%s title and form are non-empty strings, mail and messages are objects" % tag,
           isinstance(title, str) and title.strip() != "" and isinstance(form, str) and form.strip() != ""
           and isinstance(mail, dict) and isinstance(msgs, dict))
    form = form if isinstance(form, str) else ""
    mail = mail if isinstance(mail, dict) else {}
    msgs = msgs if isinstance(msgs, dict) else {}
    tags = parse_tags(form)
    by = {t["name"]: t for t in tags if t["name"]}

    # Types and required markers.
    # CF7 has no radio* tag: a radio group is always required (modules/checkbox.php), so the language is plain radio.
    want = {"your-name": "text*", "your-email": "email*", "your-phone": "tel", "contact-language": "radio",
            "service": "select*", "your-message": "textarea", "consent": "acceptance"}
    got = {k: by[k]["type"] if k in by else None for k in want}
    report("%s the CF7 tags: your-name text*, your-email email*, your-phone tel (optional), contact-language radio (always required in CF7), service select*, your-message textarea (optional), consent acceptance (%s)"
           % (tag, " ".join("%s=%s" % (k, v) for k, v in got.items())), got == want)
    report("%s the seven fields are in this order: %s" % (tag, " ".join(cp.FORM_FIELDS)),
           [t["name"] for t in tags if t["name"] in want] == cp.FORM_FIELDS)
    report("%s the language radio group preselects nothing (no default: option), so a missing choice is refused" % tag,
           "contact-language" in by and not any(o.startswith("default:") for o in by["contact-language"]["options"]))
    report("%s the consent is required (the acceptance tag has no optional option)" % tag,
           "consent" in by and "optional" not in by["consent"]["options"])
    report("%s the form has a submit tag" % tag, re.search(r"\[submit\b[^\]]*\]", form) is not None)

    # Radio and select values.
    radio = by.get("contact-language", {"strings": [], "options": []})
    rvals = [s.split("|")[-1] for s in radio["strings"]]
    rlabs = [s.split("|")[0] for s in radio["strings"]]
    report("%s the radio buttons have the values fr and en, shown as Français / English (%s)" % (tag, " ".join(radio["strings"])),
           rvals == ["fr", "en"] and rlabs == ["Français", "English"])
    sel = by.get("service", {"strings": [], "options": []})
    placeholder = "first_as_label" in sel["options"]
    sopts = sel["strings"][1:] if placeholder else sel["strings"]
    report("%s the select has an empty first choice (include_blank or first_as_label), so that an empty submit is invalid" % tag,
           "include_blank" in sel["options"] or placeholder)
    report("%s the select offers exactly the four services, labels and values equal: %s" % (tag, " | ".join(SERVICES[lang])),
           [o.split("|")[0] for o in sopts] == SERVICES[lang] and [o.split("|")[-1] for o in sopts] == SERVICES[lang])

    # Labels.
    labs = labels_of(form)
    unlabelled = []
    for k in ("your-name", "your-email", "your-phone", "service", "your-message", "consent"):
        t = by.get(k)
        if not t:
            unlabelled.append(k)
            continue
        inside = [l for l in labs if l[0] < t["pos"] and t["end"] <= l[1] and l[3]]
        idm = [o for o in t["options"] if o.startswith("id:")]
        byfor = [l for l in labs if idm and re.search(r"\bfor\s*=\s*[\"']%s[\"']" % re.escape(idm[0][3:]), l[2]) and l[3]]
        if not inside and not byfor:
            unlabelled.append(k)
    report("%s every field has a visible <label> with text, wrapping the tag or tied to it with for= and id: (without: %s)"
           % (tag, " ".join(unlabelled) or "none"), not unlabelled and len(labs) >= 6)
    rt = by.get("contact-language")
    grouped = False
    if rt:
        before = form[:rt["pos"]]
        fs_open = before.lower().rfind("<fieldset")
        grouped = (fs_open >= 0 and before.lower().rfind("</fieldset>") < fs_open
                   and re.search(r"<legend\b[^>]*>[^<]*\S", before[fs_open:], re.I) is not None) \
            or re.search(r"role\s*=\s*[\"']radiogroup[\"'][^>]*aria-labelledby", before, re.I) is not None
    report("%s the language radio group has a visible group label (fieldset with legend, or role=radiogroup with aria-labelledby)" % tag, grouped)

    # Consent link.
    ct = by.get("consent")
    cons_labels = [l for l in labs if ct and l[0] < ct["pos"] and ct["end"] <= l[1]]
    cons_html = (cons_labels[0][4] if cons_labels else "")
    # The acceptance tag may carry its text between [acceptance] and [/acceptance], or after it in the label.
    hrefs = re.findall(r"<a\b[^>]*\bhref\s*=\s*[\"']([^\"']*)[\"']", cons_html, re.I)
    report("%s the consent text links to the privacy page %s (found: %s)" % (tag, PRIVACY_PATH[lang], " ".join(hrefs) or "no link"),
           hrefs == [PRIVACY_PATH[lang]])
    report("%s no other link in the form points to the other language's privacy page" % tag,
           bool(form) and (PRIVACY_PATH["en" if lang == "fr" else "fr"]) not in form)

    # Hint, symptom words, typography.
    texts = " \n".join(visible_strings(form)).replace(NBSP, " ")
    report("%s the message hint asks not to give health information" % tag, re.search(cp.FORM_SPEC[lang]["hint"], texts, re.I) is not None)
    report("%s no symptom or diagnosis wording in the form, its title or its messages (pattern of check_pages)" % tag,
           bool(form) and re.search(cp.SYMPTOMS[lang], " ".join(visible_strings(form)) + " " + str(title) + " " + " ".join(map(str, msgs.values())), re.I) is None)
    if lang == "fr":
        loose = [b for s in visible_strings(form) + [str(title)] + [str(v) for v in msgs.values()] for b in cp.french_spacing_problems(s)]
        report("%s French typography: a non-breaking space before : ; ? ! in the form text, title and messages (%d found: %s)" % (tag, len(loose), " | ".join(loose[:3]) or "none"),
               bool(form) and not loose)
        raw = "".join(visible_strings(form)) + "".join(str(v) for v in msgs.values())
        report("%s the French form text and messages use the apostrophe ’, not '" % tag, bool(form) and "'" not in raw)

    # Mail.
    report("%s mail has exactly the keys subject, sender, recipient, body, additional_headers, use_html" % tag, set(mail) == MAIL_KEYS)
    report("%s mail is plain text (use_html is false)" % tag, mail.get("use_html") is False)
    report("%s the mail goes to rendez-vous@example.com" % tag, mail.get("recipient") == "rendez-vous@example.com")
    report("%s the sender is \"[_site_title] <no-reply@example.com>\"" % tag, mail.get("sender") == "[_site_title] <no-reply@example.com>")
    heads = [l.strip() for l in str(mail.get("additional_headers", "")).splitlines() if l.strip()]
    report("%s the only additional header is Reply-To: [your-email] (no Cc, no Bcc)" % tag, heads == ["Reply-To: [your-email]"])
    report("%s the subject is %r" % (tag, SUBJECT[lang]), mail.get("subject") == SUBJECT[lang])
    body = str(mail.get("body", ""))
    report("%s the body lists the name, email, phone, language, service and message tags" % tag, all(t in body for t in BODY_TAGS))
    lines = [l for l in body.splitlines() if l.strip()]
    report("%s the last line of the body says the mail was sent from the demo site, and holds no field tag" % tag,
           bool(lines) and re.search(LAST_LINE[lang], lines[-1], re.I) is not None and "[" not in lines[-1])

    # Messages.
    missing = [k for k in MESSAGE_KEYS if not (isinstance(msgs.get(k), str) and msgs[k].strip())]
    report("%s the messages hold the %d keys the form needs, each a non-empty text (missing: %s)" % (tag, len(MESSAGE_KEYS), " ".join(missing) or "none"),
           not missing and set(msgs) <= CF7_MESSAGE_KEYS)
    allm = " ".join(str(v) for v in msgs.values())
    report("%s the messages are in the page language (no %s words)" % (tag, "English" if lang == "fr" else "French"),
           bool(allm) and re.search(OTHER_LANG[lang], allm, re.I) is None and re.search(OWN_LANG[lang], str(msgs.get("validation_error", "")), re.I) is not None)


def contact_checks(root):
    for lang in LANGS:
        name = "contact.%s.json" % lang
        d = load(root, "content", "pages", name) or {"content": []}
        top = d["content"]
        block = [x for t in top for x in walk(t) if x.get("settings", {}).get("_element_id") == BOOKING_ID[lang]]
        inside = [x for b in block for x in walk(b) if x.get("widgetType") == "shortcode" and x.get("settings", {}).get("shortcode") == "[mas_booking_form]"]
        every = [x for t in top for x in walk(t) if x.get("widgetType") == "shortcode" and "mas_booking_form" in str(x.get("settings", {}).get("shortcode"))]
        report("%s: the booking block (id %s) holds one shortcode widget [mas_booking_form], and it is the only one on the page" % (name, BOOKING_ID[lang]),
               len(block) == 1 and len(inside) == 1 and len(every) == 1)
        blob = json.dumps(d, ensure_ascii=False)
        report("%s: the old 'form will be added soon' sentence is gone" % name,
               re.search(cp.FORM_SPEC[lang]["old"], blob, re.I) is None)
        keep = {"fr": "Numéro, email et adresse fictifs, pour la démonstration", "en": "Fictional details (phone, email and address), for the demo"}[lang]
        report("%s: the details stay: the phone and email links, the address and the fictional-demo note" % name,
               "tel:+41220000000" in blob and "mailto:contact@example.com" in blob and "Rue de l’Exemple 1" in blob and keep in blob)


def privacy_checks(root):
    for lang in LANGS:
        name = "privacy.%s.json" % lang
        p4 = cp.P4[lang]
        d = load(root, "content", "pages", name) or {"content": []}
        sections, cur = {}, None
        for x in (y for t in d["content"] for y in walk(t)):
            s = x.get("settings", {})
            if x.get("widgetType") == "heading":
                cur = str(s.get("title", "")).replace(NBSP, " ")
                sections.setdefault(cur, "")
            elif x.get("widgetType") == "text-editor" and cur is not None:
                sections[cur] += " " + str(s.get("editor", ""))
        data, keep = sections.get(p4["data_h"], ""), sections.get(p4["retention_h"], "")
        whole = " ".join(sections.values())
        report("%s: the data section (%r) and the retention section (%r) exist" % (name, p4["data_h"], p4["retention_h"]), bool(data) and bool(keep))
        report("%s: the data section names the fields: name, email, phone, language, service, message" % name,
               bool(data) and all(re.search(r, data, re.I) for r in p4["fields"]))
        report("%s: the data section says a submission is sent by email to the clinic only" % name, cp.has_sentence(data, *p4["sent"]))
        report("%s: the data section says a submission is not stored in the site's database" % name, cp.has_sentence(data, *p4["not_stored"]))
        report("%s: the data section says health information in the message only goes into that email and is not stored in the database" % name,
               cp.has_sentence(data, *p4["health"]))
        report("%s: the retention section says the email is kept by the clinic and the periods are for a lawyer" % name,
               cp.has_sentence(keep, *p4["kept"]) and cp.has_sentence(keep, *p4["periods"]))
        report("%s: no 'no active form' sentence, no 'added later', no preferred time, and the retention section no longer says no data is kept" % name,
               bool(whole) and re.search(p4["gone"], whole, re.I) is None and re.search(cp.P3[lang]["no_keep"], keep, re.I) is None)
        n = whole.replace("’", "'")
        report("%s: the lawyer notice, no cookie, no analytics and the law names stay" % name,
               all(re.search(r, whole, re.I) for r in cp.P3[lang]["notice"]) and re.search(cp.P3[lang]["no_cookie"], n, re.I) is not None
               and re.search(cp.P3[lang]["no_analytics"], n, re.I) is not None and all(re.search(r, whole) for r in cp.P3[lang]["law"]))
    # The patterns take the wording they are meant for and refuse looser texts.
    fr = cp.P4["fr"]
    good = "Si vous écrivez des informations sur votre santé dans le message, elles figurent seulement dans cet e-mail et ne sont pas enregistrées dans la base de données."
    report("privacy self-test (fr): the health pattern takes the real sentence and refuses a sentence without the database",
           cp.has_sentence(good, *fr["health"]) and not cp.has_sentence("Votre santé est importante. Le message part par e-mail. La base de données est sauvegardée.", *fr["health"]))
    en = cp.P4["en"]
    report("privacy self-test (en): the sent-by-email pattern takes the real sentence and refuses 'sent' without 'only'",
           cp.has_sentence("A request is sent by email only to the clinic's mailbox.", *en["sent"])
           and not cp.has_sentence("A request is sent by email to the clinic and a partner.", *en["sent"]))
    report("privacy self-test: the old wording is caught",
           re.search(fr["gone"], "Ce site n’a aucun formulaire actif.", re.I) is not None
           and re.search(en["gone"], "For now this demo site has no active form.", re.I) is not None
           and re.search(fr["gone"], "Le formulaire envoie un e-mail.", re.I) is None)


def readme_checks(root):
    try:
        text = re.sub(r"\s+", " ", open(os.path.join(root, "README.md"), encoding="utf-8").read())
    except OSError:
        text = ""
    sents = re.split(r"(?<=[.!?])\s+", text)
    hit = [s for s in sents if re.search(README_SENTENCE, s, re.I) and re.search(r"Mailpit", s)]
    report("README: one sentence says that a real client needs a real SMTP service instead of Mailpit",
           any(re.search(r"client|customer|site", s, re.I) and re.search(r"instead of Mailpit|rather than Mailpit|not Mailpit|replac\w+ Mailpit", s, re.I) for s in hit))
    report("README: that sentence names Phase 7", any(re.search(r"Phase 7", s) for s in hit))


def aligned_arrows(text):
    """{language: sorted set of the columns of the => arrows of its 'key' => lines} for the 'fr' and 'en' arrays of mas_t()."""
    cols, lang = {}, None
    for line in text.splitlines():
        m = re.match(r"^\t+'(fr|en)' => array\($", line)
        if m:
            lang = m.group(1)
            cols[lang] = set()
            continue
        if lang and re.match(r"^\t+\),?$", line):
            lang = None
            continue
        m = re.match(r"^(\t+'[A-Za-z0-9_]+'\s*)=> ", line)
        if lang and m:
            cols[lang].add(len(m.group(1).expandtabs(4)))
    return cols


def i18n_checks(root):
    """R89: in each language array of mas_t(), the => arrows of the 'key' => lines are in the same column."""
    path = os.path.join(root, "wp-content", "themes", "maison-aurelia-child", "inc", "i18n.php")
    try:
        text = open(path, encoding="utf-8").read()
    except OSError:
        text = ""
    cols = aligned_arrows(text)
    for lang in LANGS:
        c = cols.get(lang, set())
        report("i18n.php: the %s array of mas_t() has its => arrows in one column (columns found: %s)"
               % (lang, " ".join(map(str, sorted(c))) or "none"), len(c) == 1)
    good = "\t\t\t'fr' => array(\n\t\t\t\t'a'   => 'x',\n\t\t\t\t'bcd' => 'y',\n\t\t\t),\n"
    bad = good.replace("'a'   =>", "'a' =>")
    report("i18n reader self-test: aligned arrows give one column, a misaligned arrow gives two",
           len(aligned_arrows(good).get("fr", ())) == 1 and len(aligned_arrows(bad).get("fr", ())) == 2)


def main(root):
    for lang in LANGS:
        field_checks(root, lang)
    contact_checks(root)
    privacy_checks(root)
    readme_checks(root)
    i18n_checks(root)
    # Self-tests of the readers.
    t = parse_tags('<label>Nom [text* your-name minlength:2 maxlength:80]</label> [radio* contact-language use_label_element "Français|fr" "English|en"] [submit "Envoyer"]')
    report("form reader self-test: tags, options and quoted strings are found",
           [x["name"] for x in t if x["name"]] == ["your-name", "contact-language"] and t[0]["options"] == ["minlength:2", "maxlength:80"]
           and t[1]["strings"] == ["Français|fr", "English|en"])
    report("form reader self-test: a label is found with its text, the tag brackets are not text",
           [l[3] for l in labels_of("<label>Nom [text* your-name]</label><label> [acceptance consent] J’accepte [/acceptance]</label>")] == ["Nom", "J’accepte"])


if __name__ == "__main__":
    main(sys.argv[1])
