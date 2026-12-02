# Maison Aurelia Smile — WordPress Demo

> **Demo project, not deployed.** Maison Aurelia Smile is a **fictional** dental clinic in Geneva, Switzerland. The
> clinic, doctors, address, phone numbers, prices and reviews are invented. Nothing on this site is medical advice.

A bilingual (French / English) WordPress site for a dental clinic, built locally with Hello Elementor and Elementor.
The whole setup is reproducible by scripts. The project plan and current status are in [docs/PLAN.md](docs/PLAN.md).

**Status:** work in progress. Phase 0 (repository scaffold) is done.

## Requirements (macOS)

- [Homebrew](https://brew.sh/)
- gitleaks, for the pre-commit secret scan: `brew install gitleaks`
- The rest of the stack (PHP, MariaDB, Caddy, WP-CLI, Mailpit, Node) is set up in Phase 1. This section will be
  completed then.

## After cloning

Enable the repository's git hooks. **Run this once in every new clone:**

```bash
git config core.hooksPath .githooks
```

From then on, every commit is scanned by [gitleaks](https://github.com/gitleaks/gitleaks) with the default rules plus
the project rules in `.gitleaks.toml`, which also catch plain passwords. The commit is blocked if:

- it contains a secret;
- it contains any `.env*` file other than `.env.local.example`;
- gitleaks is not installed.

Run the repository checks with `sh tests/scaffold.test.sh`.

Local settings go into `.env.local`, which is git-ignored. Copy the template and set your own values:

```bash
cp .env.local.example .env.local
```

## Run locally

To be written in Phase 1.

## Privacy policy

The privacy policy text on the site is a **template**. It must be checked by a lawyer before any real use.

## Licence

The code is under the [MIT License](LICENSE). Fonts and photos are under their own licences; see
[CREDITS.md](CREDITS.md).
