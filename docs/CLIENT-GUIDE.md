# Client guide — editing the Maison Aurelia Smile site

> **Demo site.** Maison Aurelia Smile is a fictional clinic: every name, address, phone number and review on the site
> is invented. This guide shows how the site is edited; the same steps apply to a real site built from it.

This guide is for the person who edits the site's texts and photos. It needs no programming. A few changes (the
booking form, the header and footer layout) are made by the developer in the repository; they are marked
**Developer**.

## Before you start

- Log in at <http://127.0.0.1:8090/wp-admin/> with the administrator account you were given. The site runs only on
  this computer.
- The site has two languages. **French is the main language**, English the second. Every page exists twice, once
  per language, and the two are linked (Polylang). **Change both versions** when you change a text.
- French typography: the French texts put a non-breaking space (U+00A0) before `:` `;` `?` `!` (the tests check
  it). In a Text Editor widget, open its **Text** tab and type `&nbsp;` instead of the space; in a heading, ask the
  developer.
- Keep the site a demo: the "Démo" / "Demo" notices and the "Avis démo" / "Demo review" labels stay.
- No promises of results, no "best", "No. 1" or "painless guaranteed"; no diploma, licence or certification claims
  for the fictional doctors. The booking form never asks about symptoms or a diagnosis.

## Edit a page's text

1. **Pages → All pages.** The flag column shows the language of each page.
2. Hover the page and click **Edit with Elementor**.
3. Click the text on the page preview and change it in the panel on the left. Headings, paragraphs and buttons are
   edited the same way.
4. Click **Update** (bottom left), then open the page on the site to check it, on a phone-sized window too.
5. Do the same on the page in the other language (Pages → the page with the other flag).

**Keep the change in the repository (developer, or you if you were shown how):** run
`bash scripts/content.sh export`, check the changed files in `content/pages/` and commit them. The repository is the
source of truth: `bash scripts/content.sh import --force` re-creates the pages from those files, so a change that was
never exported is lost at the next forced import.

### Things not to change in Elementor

- The CSS classes of sections (**Advanced → CSS Classes**), such as `mas-section e-no-lazyload`,
  `mas-service-cards`, `mas-card-frame`, `mas-lazy`: the design and the tests rely on them. A **new section** needs
  `mas-section e-no-lazyload`.
- The **Shortcode** widgets (`[mas_booking_form]`, `[mas_map]`, `[mas_demo_reviews]`, `[mas_emergency]`,
  `[mas_icon …]`): they print the booking form, the map, the demo reviews, the emergency block and the icons.
- Colours and fonts: they come from the site's style (white, lavender, violet; Cormorant Garamond and Inter). Do not
  pick other colours in a widget: text must stay readable (contrast is tested), and metallic gold is decoration only.
- The hero's inner margin and the gold-rimmed button's padding are also set in the theme's stylesheet: ask the
  developer before changing them.

## Change a photo

1. Prepare the photo: landscape, **WebP**, 1440 px wide, without location data (metadata removed). No real patients.
2. **Developer:** add it to `content/media/` under a **new file name** with its alt texts (French and English),
   author, source and licence in `content/media/media.json`, and its credit in `CREDITS.md`; then
   `bash scripts/content.sh import --force`. An existing name with a different file is refused on purpose.
3. Or, for a quick change on this computer only: **Edit with Elementor** → click the photo → **Choose image** →
   upload it in the media library, fill in its **alternative text** (what the photo shows, in the page's language),
   **Update**. Export the page afterwards (see above); the developer then adds the photo to `content/media/`.

Every photo needs an alternative text. A photo shown only for decoration says "Photo d’illustration / Illustrative
photo" under it, as on the Services and About pages.

## Edit the menu

The menus are created from `content/menus.json` (one menu per language) by `scripts/content.sh import`.

- **Developer (lasting change):** edit `content/menus.json`, then `bash scripts/content.sh import --force`.
- **Quick change on this computer:** **Appearance → Menus**, pick "Menu principal" (French) or "Main menu" (English),
  rename or reorder the items, **Save Menu**. The next `import --force` builds the menus again from the file.

## Edit the header and footer

The header and footer are part of the child theme (PHP templates), not Elementor templates.

- The **menu** in the header: see "Edit the menu".
- The clinic's **name**: **Settings → General → Site Title**.
- **Developer:** the tagline, address, phone, email and the other footer texts are in
  `wp-content/themes/maison-aurelia-child/inc/i18n.php`, in French and English. The opening hours are on the Contact
  pages (Elementor). The address, phone and opening hours also appear in the search engines' structured data
  (`inc/seo.php`), so change them there too.

## Search engines (titles and descriptions)

Each page's search title and description (Rank Math) are kept in its file in `content/pages/` (the `seo` part) and
written by `scripts/content.sh import`. **Developer:** change them there; keep the title at 15–60 characters and
the description at 70–160, and keep the word "démo" / "demo" while the site is a demo.

## The booking form

**Developer:** the two forms (French and English) are kept in `content/forms/booking.fr.json` and
`booking.en.json`. Change them there, then run `bash scripts/content.sh import --force`. **Do not edit them in the
Contact Form 7 screen** (Contact → Contact Forms): the next `import --force` puts back what the files say and the
change is lost.

Requests go by email to the clinic's address; on this computer every mail is caught by Mailpit
(<http://127.0.0.1:8025/>). The content of a request (name, email, message) is not stored in the database; the spam
protection keeps only a hashed address counter and used-token markers, which expire within two hours. The form
refuses links in the message and more than 5 requests per hour from one address (spam protection, see the README).

## Backups

Make a backup before any larger change: see "Backup and restore" in the [README](../README.md).

## Who to ask

For anything marked **Developer**, and whenever a page looks wrong on a phone after a change, ask the developer.
