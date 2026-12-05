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

To be added in Phase 3. No real patients appear in any photo.

| File | Description | Author / source | Licence |
|---|---|---|---|

## Software

WordPress, Hello Elementor, Elementor, Polylang and Rank Math are under the GPL. They are installed by scripts and
are not included in this repository.

## Claude Code agents

The eight agents in [.claude/agents/](.claude/agents/) (`architect`, `build-error-resolver`, `code-reviewer`,
`doc-updater`, `planner`, `refactor-cleaner`, `security-reviewer`, `tdd-guide`) are unchanged copies from
[Everything Claude Code](https://github.com/affaan-m/ECC) (`agents/`, commit `4adeee6`, 2026-12-03),
© 2026 Affaan Mustafa, MIT License. The licence text is in [.claude/agents/LICENSE](.claude/agents/LICENSE).
