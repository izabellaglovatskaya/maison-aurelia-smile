# Credits

Third-party assets used in this project and their licences.

## Fonts

Both fonts are self-hosted (woff2 files in `wp-content/themes/maison-aurelia-child/assets/fonts/`); no request goes
to Google or any other server. The files were taken, unchanged, from the `@fontsource` npm packages by
`scripts/fetch-fonts.sh`. Only the latin subset is used: it holds all French letters, « » and the punctuation of French
typography (checked with fontTools in `tests/install-isolated.test.sh`).

| Font | Use | Weights | Source | Licence |
|---|---|---|---|---|
| Cormorant Garamond | Headings | 500, 600, 700 | `@fontsource/cormorant-garamond` 5.3.0, from the [Cormorant project](https://github.com/CatharsisFonts/Cormorant) (© 2015 The Cormorant Project Authors) | SIL Open Font License 1.1, text in `assets/fonts/OFL-Cormorant-Garamond.txt` |
| Inter | Body text | 400, 600 | `@fontsource/inter` 5.3.0, from the [Inter project](https://github.com/rsms/inter) (© 2016 The Inter Project Authors) | SIL Open Font License 1.1, text in `assets/fonts/OFL-Inter.txt` |

## Photos

Illustrative photos from [Unsplash](https://unsplash.com), cropped and saved as WebP (1440 px wide, metadata removed)
by `cwebp`. The violet treatment room was also cropped tightly and its white balance corrected (the background
only; the violet of the chair is unchanged). No real patients of the clinic appear in any photo (the clinic is
fictional). From Phase 3b-2 on, the pages that show people (the smile, the hands) say "Photo d’illustration /
Illustrative photo" under the photo. The Unsplash License allows free use, also commercial, and changes, without
attribution; the authors are named here anyway. The alt texts and these
details are also in `content/media/media.json`.

| File | Description | Author / source | Licence |
|---|---|---|---|
| `content/media/clinic-treatment-room.webp` | White dental chair in a bright treatment room by a window | [Katarzyna Zygnerska](https://unsplash.com/@katasha) on Unsplash, [photo page](https://unsplash.com/photos/44jaETSVX2I) | [Unsplash License](https://unsplash.com/license) |
| `content/media/clinic-reception.webp` | White reception desk with curved lines, orchids and stools | [何青蓝](https://unsplash.com/@heqinglan0602_tianya) on Unsplash, [photo page](https://unsplash.com/photos/ECBg5FQkBXI) | [Unsplash License](https://unsplash.com/license) |
| `content/media/care-dental-instruments.webp` | Dental probe and the edge of a mirror on a white surface | [Caroline LM](https://unsplash.com/@carocaro1987) on Unsplash, [photo page](https://unsplash.com/photos/ux18C551ghI) | [Unsplash License](https://unsplash.com/license) |
| `content/media/care-hygiene-toothbrushes.webp` | Bamboo toothbrushes in a glass jar with eucalyptus leaves | [Harold Hisona](https://unsplash.com/@harold_angus) on Unsplash, [photo page](https://unsplash.com/photos/VCC5Vc0X2F8) | [Unsplash License](https://unsplash.com/license) |
| `content/media/care-implant-model.webp` | Teaching model of a dental implant between two teeth | [Harold Hisona](https://unsplash.com/@harold_angus) on Unsplash, [photo page](https://unsplash.com/photos/IFL9Hj6os0U) | [Unsplash License](https://unsplash.com/license) |
| `content/media/care-aesthetic-smile.webp` | Close-up of front teeth with the lips held apart | [Ozkan Guner](https://unsplash.com/@dentistozkanguner) on Unsplash, [photo page](https://unsplash.com/photos/lilsT4lhaLQ) | [Unsplash License](https://unsplash.com/license) |
| `content/media/team-implant-demonstration.webp` | Hands showing implants on a model of a dental prosthesis | [Harold Hisona](https://unsplash.com/@harold_angus) on Unsplash, [photo page](https://unsplash.com/photos/LOgBp87WzIk) | [Unsplash License](https://unsplash.com/license) |
| `content/media/clinic-violet-room.webp` | Treatment room with a violet dental chair and stool | [Ozkan Guner](https://unsplash.com/@dentistozkanguner) on Unsplash, [photo page](https://unsplash.com/photos/0gI0IXURDgo) | [Unsplash License](https://unsplash.com/license) |
| `content/media/geneva-lake-aerial.webp` | Geneva and the lake seen from above, with mountains in the distance | [Xavier von Erlach](https://unsplash.com/@xavier_von_erlach) on Unsplash, [photo page](https://unsplash.com/photos/yEsQzAhDKQs) | [Unsplash License](https://unsplash.com/license) |

## Software

WordPress, Hello Elementor, Elementor, Contact Form 7, Polylang and Rank Math are under the GPL. They are installed by
scripts and are not included in this repository.

Development tools for the tests only (`package.json`, installed by `npm install`, never part of the site):
[Playwright](https://playwright.dev) (Apache License 2.0), [axe-core](https://github.com/dequelabs/axe-core) and
`@axe-core/playwright` (Mozilla Public License 2.0), [Lighthouse](https://github.com/GoogleChrome/lighthouse)
(Apache License 2.0). The drawn map (`assets/map-demo.svg`) and the icons are made for this project (MIT, as the code).

## Claude Code agents

The eight agents in [.claude/agents/](.claude/agents/) (`architect`, `build-error-resolver`, `code-reviewer`,
`doc-updater`, `planner`, `refactor-cleaner`, `security-reviewer`, `tdd-guide`) are unchanged copies from
[Everything Claude Code](https://github.com/affaan-m/ECC) (`agents/`, commit `4adeee6`, 2026-12-03),
© 2026 Affaan Mustafa, MIT License. The licence text is in [.claude/agents/LICENSE](.claude/agents/LICENSE).
