#!/usr/bin/env bash
# Secret scan for .github/workflows/gitleaks.yml (R141). The workflow always runs this file as it is on the default
# branch (git show), never the copy in the commit being checked, and this file in turn takes the rules
# (.gitleaks.toml) and the ignore file (.gitleaksignore, if any) from the default branch. So a pull request or a push
# to another branch cannot weaken the scan for itself:
#   - its own .gitleaks.toml, .gitleaksignore and copy of this script are not used;
#   - gitleaks:allow comments are ignored (--ignore-gitleaks-allow);
#   - a .gitattributes that marks files as binary (no text diff) does not hide them: git log runs with --text;
#   - a pull request that changes any of these files, or the workflow, fails: the rules change only by a commit to
#     the default branch.
# What this cannot stop: a pull request that edits the workflow itself decides what its own run does (its check then
# shows the change to the workflow), and a direct push to the default branch is scanned with the rules it brings.
# Branch protection on the default branch (pull requests only, a required review) closes both.
# Environment (set by the workflow): DEFAULT_BRANCH, EVENT_NAME, RUNNER_TEMP. gitleaks must be on PATH.
# CI only: it replaces or removes the checkout's .gitleaksignore, so it refuses to run outside GitHub Actions.
set -euo pipefail

if [ "${GITHUB_ACTIONS:-}" != true ]; then
  echo "gitleaks-scan.sh runs only in GitHub Actions (it changes the checkout's .gitleaksignore)" >&2
  exit 2
fi

: "${DEFAULT_BRANCH:?DEFAULT_BRANCH is not set}"
: "${EVENT_NAME:?EVENT_NAME is not set}"
: "${RUNNER_TEMP:?RUNNER_TEMP is not set}"

trusted="refs/remotes/origin/$DEFAULT_BRANCH"
work=$(mktemp -d "$RUNNER_TEMP/gitleaks.XXXXXX")
trap 'rm -rf "$work"' EXIT

if ! git cat-file -e "$trusted:.gitleaks.toml" 2>/dev/null; then
  echo "::error::no .gitleaks.toml on the default branch ($DEFAULT_BRANCH): refusing to scan without the project rules"
  exit 1
fi
git show "$trusted:.gitleaks.toml" > "$work/gitleaks.toml"
mkdir "$work/ignore"
if git cat-file -e "$trusted:.gitleaksignore" 2>/dev/null; then
  git show "$trusted:.gitleaksignore" > "$work/ignore/.gitleaksignore"
fi

status=0
if [ "$EVENT_NAME" = pull_request ]; then
  # The checkout of a pull request is GitHub's merge commit: its first parent is the target branch.
  guarded=$(git diff --name-only HEAD^1 HEAD -- \
    .gitleaks.toml .gitleaksignore .gitattributes .github/gitleaks-scan.sh .github/workflows/gitleaks.yml)
  if [ -n "$guarded" ]; then
    echo "::error::this pull request changes the secret-scan rules; they change only by a commit to $DEFAULT_BRANCH:"
    printf '  %s\n' $guarded
    status=1
  fi
fi

# gitleaks (8.30.1) also reads ./.gitleaksignore from the scanned folder, whatever --gitleaks-ignore-path says. The
# scan reads the git history, not the working tree, so the checkout's copy is replaced by the default branch's (or
# removed) in this throwaway CI checkout.
rm -f .gitleaksignore
if [ -f "$work/ignore/.gitleaksignore" ]; then
  cp "$work/ignore/.gitleaksignore" .gitleaksignore
fi

echo "Scanning the full history with the rules from $DEFAULT_BRANCH"
gitleaks git --redact --no-banner --verbose \
  --config "$work/gitleaks.toml" \
  --gitleaks-ignore-path "$work/ignore" \
  --ignore-gitleaks-allow \
  --log-opts="--full-history --all --text" \
  . || status=1

exit "$status"
