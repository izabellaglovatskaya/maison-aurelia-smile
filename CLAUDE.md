# CLAUDE.md — Maison Aurelia Smile

Working rules for Claude on this project. The approved plan, all decisions, open questions and the current status are
in [docs/PLAN.md](docs/PLAN.md). **Read its Status section first.**

## Project basics

- **Language:** everything committed to the repo (code, comments, docs, commit messages) is in **English**. Conversation
  with the owner is in Russian.
- **What it is:** a local-only demo WordPress site for a fictional dental clinic in Geneva.
  - French is the primary language, English the second.
  - Theme: Hello Elementor with a child theme. Page builder: Elementor.
  - Plugins: Polylang, Rank Math. Mail goes to Mailpit.
- **Network:** everything listens on `127.0.0.1` only. The ports are listed in the plan.
- **Free plugins by default.** A paid option is only proposed for comparison, with its price, and the owner decides.

## Workflow rules

### 1. Phase flow

Each phase goes through these steps:

1. Explain the phase in plain words.
2. Wait for the owner's go-ahead.
3. Write the tests.
4. Write the code.
5. Run the reviewer agents.
6. Report.
7. Update the Status section of the plan.
8. Make one commit. The commit includes the Status update.
9. Stop.

Do not start the next phase until the owner says so.

### 1a. Agents

Use the project agents in [.claude/agents/](.claude/agents/) (from Everything Claude Code), not general-purpose agents:

| Agent | When |
|---|---|
| `planner` / `architect` | Planning a phase or a design decision |
| `tdd-guide` | Tests first for server code and scripts (rule 2) |
| `code-reviewer` | After every phase (rule 3) |
| `security-reviewer` | When a phase touches user input, the database, mail, secrets or server configuration |
| `build-error-resolver`, `refactor-cleaner`, `doc-updater` | Failing builds, dead code, documentation |

Agents follow this file too, including rule 13 (no passwords or hashes in output).

### 2. Test first for server code

For server code (spam protection, form handling, scripts that change data), use the **tdd-guide** agent and follow
red → green → refactor:

1. Write a failing test.
2. Run it and **show that it fails** (and why).
3. Write the minimum code that makes it pass, and show it passing.
4. Refactor with the tests still green.

Markup, styles and content also need tests, but those may be written after the code.

### 3. Review after every phase

- Run the **code-reviewer** agent after every phase.
- If the phase touches user input, the database, mail, secrets or server configuration, also run the
  **security-reviewer** agent.

### 4. Handling review findings

- **Important findings** (bugs, security issues, broken requirements): fix them before the commit, then show the owner
  what was found and how it was fixed.
- **Minor findings:** do not fix them silently. List them (severity, file, what is wrong); the owner decides.

### 5. Report agent usage

At the end of every phase, state which agents were used and what each of them found (or that it found nothing).

### 6. Explain before and after

Before each phase, briefly explain in plain words what will be done and why. After the phase, explain the result: what
was created, what was checked, what is left open.

### 7. Keep the plan's Status current

At the end of every phase, before its commit, update the **Status** section of [docs/PLAN.md](docs/PLAN.md):

- the current phase and the next step;
- what the work is blocked on;
- the new decisions and the open questions.

A new session must be able to continue from that file without this conversation.

### 8. One phase, one commit

- One phase = one commit, in [Conventional Commits](https://www.conventionalcommits.org) style (`feat:`, `fix:`,
  `chore:`, `build:`, `docs:`, `test:`…).
- Never commit secrets: `.env.local`, passwords, tokens, database dumps.
- The gitleaks pre-commit hook (`.githooks/pre-commit`) must pass. Never bypass hooks (`--no-verify` is forbidden).
- **Do not push** and do not create a GitHub repository until the owner says so. The repository will be private.

### 9. Never test destructive commands on the real database

Commands that delete or change data run only against a **separate test database** or a copy, never against the
working site database. This covers:

- the rebuild script, resets and migrations;
- `wp db reset`, `wp post delete`;
- manual SQL `UPDATE`/`DELETE`.

This also applies to agents. Read-only checks print counts only.

### 9a. Test runs never touch the working services

Tests and checks that run in a temporary copy (the isolated suites, scratch copies, mutation runs) never call the
working site's `start.sh` or `stop.sh` and never create, change or delete the pid files (or anything else in `run/`)
of the working services.

- They run `start.sh` and `stop.sh` only inside their own copy, whose `run/` is a real folder of that copy.
- A copy never links to project folders (`ln -s` to `scripts/`, `run/` or the project root): through a link, the
  copy's scripts act on the working site.
- Only `tests/local-env.test.sh` starts the working site, because checking it is that suite's job.
- `tests/scaffold.test.sh` checks the test suites for this. This also applies to agents.

### 10. Fictional data only

- README, docs, tests, fixtures, comments, commit messages and screenshots use **fictional data only**: names, phone
  numbers (`+41 22 000 00 00`), addresses, emails (`@example.com`), tokens.
- Real values (admin password, any real address) live only in `.env.local`, which is git-ignored.
- Never copy real values from command output into a committed file.

### 11. Content rules

- The site is clearly marked as a **demo**; reviews are marked as demo.
- No promises of treatment results. No "best", "No. 1", "painless guaranteed" or similar claims without evidence.
- The booking form never asks for a diagnosis or symptoms.
- The fictional doctors have a "demo profile" only: no diploma, licence, certification or accreditation claims (fr
  and en). The forbidden-claims test rejects these words on every public page.
- The privacy policy is a template to be checked by a lawyer; the README says so.

### 12. Design rules

- **Palette** (approved 2026-12-05; the full table is in the plan):
  - Page background white `#FFFFFF`. Blocks and cards lavender `#EDE7F6` and light lavender `#F5F1FA`, with soft
    shadows and 16–20 px corners.
  - Violet `#6D4AA8` is the accent: pill buttons (white text on violet) and links.
  - Deep violet `#4A3277` is for headings. Body text is `#2B2A33`.
- **Contrast:** text contrast ≥ 4.5:1, checked with axe-core at 375 px and desktop width (0 violations and 0
  undecided elements). Every text colour above passes on white and on both lavenders.
- **Metallic gold:** decoration only, always through the CSS variable `--gold-metal` (the only place in the theme's
  CSS where the gold colours are written).
  - Gold is never a text colour, and it never lies under or over text.
  - Gold elements are empty and `aria-hidden`. No animation.
  - Violet stays the main accent: buttons stay violet, gold is a thin finish.
- **Fonts:** Cormorant Garamond 700 for headings and Inter for body text. Self-hosted: no requests to Google Fonts
  or other external CDNs.
- **Scripts:** no external scripts (maps, analytics, widgets) unless the owner approves them.
- **Check in a real browser:** check layouts in a real browser at 375 px and at desktop width, not only in markup.

### 13. Never print passwords or password hashes

- Agents and scripts never print a password or a password hash: not in command output, logs, reports, test output or
  chat. This includes `.env.local` values, `mysql.user` / `mysql.global_priv` columns and WP-CLI user fields.
- To check a database user's rights, use **only `SHOW GRANTS`**. Its output can contain the password hash
  (`IDENTIFIED BY PASSWORD '*…'`), so it is filtered (`grep -c`, `grep -q`) or the hash is cut out before anything is
  shown. Do not query `mysql.user`, `mysql.global_priv` or `SHOW CREATE USER`.
- To prove that a secret is absent from some output, compare against a 600 temp file (`grep -qF -f FILE`); never pass
  the secret as a command-line argument.

### 14. Environment safety

- Keep all paths quoted in scripts and server configs.
- Values from `.env.local` are passed to WP-CLI and any other command only as quoted arguments (`"$SITE_TITLE"`),
  never through `eval`, never unquoted and never built into a command string. `mas_load_env` checks their format
  first (the allowed characters are listed in the plan).
- Services bind to `127.0.0.1` only.
- Do not touch other projects (for example another local project on ports 8088/9086).
