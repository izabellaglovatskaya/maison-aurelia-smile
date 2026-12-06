#!/usr/bin/env bash
# The server-side secret scan (.github/workflows/gitleaks.yml and .github/gitleaks-scan.sh), checked without GitHub:
#   - the workflow: every action pinned to a commit hash, no checkout token kept, a time limit, the gitleaks archive
#     checked against a SHA-256 written in the workflow (not against the release's own checksums file), the scan
#     script read from the default branch (R139, R140, R141);
#   - the scan script, run as the workflow runs it, in throwaway git repositories: the rules, the ignore file and the
#     script always come from the default branch, so a pull request or a branch push cannot weaken them; a pull
#     request that changes them fails; gitleaks:allow comments do not hide a secret (R141).
# Everything happens in a temporary directory; no network, no service. Needs gitleaks on PATH.
# Usage: bash tests/ci.test.sh
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PASS=0
FAIL=0
ok()   { PASS=$((PASS + 1)); echo "  ok   $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; }
# check NAME CONDITION: CONDITION is a fixed string from this file, evaluated as a shell test.
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi; }

WF="$ROOT/.github/workflows/gitleaks.yml"
SCAN="$ROOT/.github/gitleaks-scan.sh"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/mas-ci.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

echo "Workflow (R139, R140, R141)"
check "the workflow exists" '[ -f "$WF" ]'
check "every 'uses:' names an action by a full 40-character commit hash" \
  '[ "$(grep -cE "^[[:space:]-]*uses:" "$WF")" -ge 1 ] && ! grep -E "^[[:space:]-]*uses:" "$WF" | grep -vqE "uses: *[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+@[0-9a-f]{40}( *# *v[0-9.]+)?$"'
check "actions/checkout is v4.4.0 (11d5960a…), the version comment next to it" \
  'grep -qE "uses: actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4\.4\.0$" "$WF"'
check "the checkout does not keep its token (persist-credentials: false)" \
  'grep -qE "^[[:space:]]+persist-credentials: false$" "$WF"'
check "the checkout fetches the full history and all branches (fetch-depth: 0)" \
  'grep -qE "^[[:space:]]+fetch-depth: 0$" "$WF"'
check "the job has a time limit (timeout-minutes)" 'grep -qE "^[[:space:]]+timeout-minutes: [0-9]+$" "$WF"'
check "the workflow token can only read the repository (permissions: contents: read, nothing else)" \
  'python3 -I -c "
import re, sys
t = open(sys.argv[1]).read()
m = re.search(r\"^permissions:\n((?:  .*\n)+)\", t, re.M)
assert m and m.group(1).strip() == \"contents: read\", m and m.group(1)
assert t.count(\"permissions:\") == 1
" "$WF"'
# The hash itself is written only in the workflow (scaffold allows that one 64-hex line, and no other).
check "R140: the gitleaks 8.30.1 archive is checked against a SHA-256 written in the workflow" \
  'grep -qE "^ +v=8\.30\.1$" "$WF" && [ "$(grep -cE "^ +sha=[0-9a-f]{64}$" "$WF")" = 1 ] && grep -qF "echo \"\$sha  \$f\" | sha256sum -c -" "$WF"'
check "R140: the release's own checksums file is not used" '! grep -vE "^[[:space:]]*#" "$WF" | grep -q "checksums"'
check "R141: the scan script is read from the default branch (git show origin/DEFAULT_BRANCH:.github/gitleaks-scan.sh)" \
  'grep -qF "git show \"refs/remotes/origin/\$DEFAULT_BRANCH:.github/gitleaks-scan.sh\"" "$WF"'
check "R141: the default branch comes from the event (github.event.repository.default_branch), through env" \
  'grep -qE "DEFAULT_BRANCH: \\\$\{\{ github\.event\.repository\.default_branch \}\}" "$WF"'
check "no \${{ … }} expression inside a run: script (values go through env)" \
  'python3 -I -c "
import re, sys
lines = open(sys.argv[1]).read().splitlines()
inrun = False; ind = 0; blocks = 0
for l in lines:
    s = l.lstrip(); i = len(l) - len(s)
    if inrun and s and i <= ind: inrun = False
    if inrun: assert \"\${{\" not in l, l
    m = re.match(r\"^(\s*)(?:- )?run: *\|\", l)
    if m: inrun = True; ind = len(m.group(1)); blocks += 1
assert blocks >= 2, blocks
" "$WF"'
check "the workflow does not run on pull_request_target (it would give a pull request the repository's secrets)" \
  '! grep -q "pull_request_target" "$WF"'

echo "Scan script (R141)"
check "the scan script exists" '[ -f "$SCAN" ]'
check "the scan script passes bash -n" 'bash -n "$SCAN"'
check "the scan script refuses to run outside GitHub Actions (it changes the checkout's .gitleaksignore)" \
  '( cd "$TMP" && env -u GITHUB_ACTIONS DEFAULT_BRANCH=main EVENT_NAME=push RUNNER_TEMP="$TMP" bash "$SCAN" >/dev/null 2>&1; [ $? = 2 ] )'
check "the scan script uses --ignore-gitleaks-allow and a trusted --gitleaks-ignore-path" \
  'grep -q -- "--ignore-gitleaks-allow" "$SCAN" && grep -q -- "--gitleaks-ignore-path" "$SCAN"'

if ! command -v gitleaks >/dev/null 2>&1; then
  fail "gitleaks is on PATH (needed for the scan runs)"
  echo
  echo "Result: $PASS passed, $FAIL failed"
  exit 1
fi

# A fake secret for the project rule (password assigned to a password-like variable); built at run time so this
# file itself holds no secret-like assignment.
SECRET_LINE="DB_PASS""WORD=Zq7$(LC_ALL=C tr -dc 'a-z0-9' < /dev/urandom | head -c 12)"

# Template repository: main holds the project's real rules and scan script. gitleaks scans every branch, so each
# scenario starts from a fresh copy of it (fresh NAME) with its own origin, cloned like actions/checkout does.
TEMPLATE="$TMP/template"
git init -q -b main "$TEMPLATE"
git -C "$TEMPLATE" config user.email "ci@example.com"
git -C "$TEMPLATE" config user.name "CI test"
git -C "$TEMPLATE" config core.hooksPath /dev/null
mkdir -p "$TEMPLATE/.github"
cp "$ROOT/.gitleaks.toml" "$TEMPLATE/.gitleaks.toml"
[ -f "$SCAN" ] && cp "$SCAN" "$TEMPLATE/.github/gitleaks-scan.sh"
echo "clean" > "$TEMPLATE/readme.txt"
git -C "$TEMPLATE" add -A && git -C "$TEMPLATE" commit -q -m "main"

SEED="" ORIGIN=""
fresh() {
  SEED="$TMP/seed-$1"; ORIGIN="$TMP/origin-$1.git"
  { cp -R "$TEMPLATE" "$SEED" && git clone -q --bare "$SEED" "$ORIGIN"; } || { echo "setup failed: fresh $1"; exit 99; }
}
# branch NAME: a branch from main in the seed repository, pushed to the origin after the caller's changes (commit_push).
branch() { git -C "$SEED" checkout -q main && git -C "$SEED" checkout -q -b "$1" || { echo "setup failed: branch $1"; exit 99; }; }
commit_push() {
  { git -C "$SEED" add -A && git -C "$SEED" commit -q -m "$1" \
    && git -C "$SEED" push -q "$ORIGIN" "HEAD:refs/heads/$(git -C "$SEED" rev-parse --abbrev-ref HEAD)"; } \
    || { echo "setup failed: commit_push $1"; exit 99; }
}

# run_scan NAME EVENT REF: clone the origin with all branches (as fetch-depth: 0 does), check out REF (for a pull
# request: a merge commit of REF into main, as GitHub's refs/pull/N/merge), then run the workflow's scan step.
# Output in $TMP/NAME.out, exit status in $TMP/NAME.rc.
run_scan() {
  local name=$1 event=$2 ref=$3 w="$TMP/run-$1"
  git clone -q "$ORIGIN" "$w"
  git -C "$w" config user.email "ci@example.com"; git -C "$w" config user.name "CI test"
  if [ "$event" = pull_request ]; then
    git -C "$w" checkout -q --detach origin/main
    git -C "$w" merge -q --no-ff --no-edit "origin/$ref" >/dev/null
  else
    git -C "$w" checkout -q --detach "origin/$ref"
  fi
  (
    cd "$w" || exit 99
    export GITHUB_ACTIONS=true DEFAULT_BRANCH=main EVENT_NAME="$event" RUNNER_TEMP="$TMP/rt-$name"
    mkdir -p "$RUNNER_TEMP"
    set -euo pipefail
    git show "refs/remotes/origin/$DEFAULT_BRANCH:.github/gitleaks-scan.sh" > "$RUNNER_TEMP/gitleaks-scan.sh"
    bash "$RUNNER_TEMP/gitleaks-scan.sh"
  ) > "$TMP/$name.out" 2>&1
  echo $? > "$TMP/$name.rc"
}
rc() { cat "$TMP/$1.rc"; }
found_project_rule() { grep -q "project-password-assignment" "$TMP/$1.out"; }

# 1. A push of clean main passes.
fresh main-clean
run_scan main-clean push main
check "a push of clean main passes" '[ "$(rc main-clean)" = 0 ]'
check "the clean run reports no leaks" 'grep -qi "no leaks found" "$TMP/main-clean.out"'

# 2. A pull request that adds a secret fails.
fresh pr-secret; branch pr-secret; echo "$SECRET_LINE" > "$SEED/app.env.txt"; commit_push "add a secret"
run_scan pr-secret pull_request pr-secret
check "a pull request that adds a secret fails" '[ "$(rc pr-secret)" != 0 ] && found_project_rule pr-secret'

# 3. A pull request that weakens .gitleaks.toml (drops the project rule) and adds a secret: still found with
#    main's rules, and the rules change itself fails the check.
fresh pr-rules; branch pr-rules
python3 -I -c "
import sys, re
p = sys.argv[1]; t = open(p).read()
t = t[: t.index('[[rules]]')]
open(p, 'w').write(t)
" "$SEED/.gitleaks.toml"
echo "$SECRET_LINE" > "$SEED/app.env.txt"; commit_push "weaken the rules"
run_scan pr-rules pull_request pr-rules
check "R141: a pull request with weakened rules is scanned with main's rules (the secret is found)" \
  '[ "$(rc pr-rules)" != 0 ] && found_project_rule pr-rules'
check "R141: the pull request is refused for changing .gitleaks.toml, named in the output" \
  'grep -q "changes the secret-scan rules" "$TMP/pr-rules.out" && grep -q "\.gitleaks\.toml" "$TMP/pr-rules.out"'

# 4. A pull request that only changes the rules (no secret) fails too.
fresh pr-rules-only; branch pr-rules-only; printf '\n# harmless comment\n' >> "$SEED/.gitleaks.toml"; commit_push "touch the rules"
run_scan pr-rules-only pull_request pr-rules-only
check "R141: a pull request that only changes .gitleaks.toml fails" \
  '[ "$(rc pr-rules-only)" != 0 ] && grep -q "changes the secret-scan rules" "$TMP/pr-rules-only.out"'

# 5. A pull request that adds a .gitleaksignore with the secret's fingerprint: ignored, the secret is found.
fresh pr-ignore; branch pr-ignore; echo "$SECRET_LINE" > "$SEED/app.env.txt"; commit_push "secret"
fp=$(cd "$SEED" && gitleaks git --no-banner --config .gitleaks.toml --report-format json --report-path "$TMP/fp.json" . >/dev/null 2>&1; python3 -I -c "import json,sys; print(json.load(open(sys.argv[1]))[0]['Fingerprint'])" "$TMP/fp.json" 2>/dev/null)
echo "$fp" > "$SEED/.gitleaksignore"; commit_push "ignore the secret"
check "the fixture has a fingerprint to ignore" '[ -n "$fp" ]'
(cd "$SEED" && gitleaks git --no-banner --config .gitleaks.toml . >/dev/null 2>&1); plain_rc=$?
check "the fixture's .gitleaksignore does hide the secret from a plain gitleaks run (so the next check means something)" '[ "$plain_rc" = 0 ]'
run_scan pr-ignore pull_request pr-ignore
check "R141: a .gitleaksignore added by a pull request does not hide a secret" \
  '[ "$(rc pr-ignore)" != 0 ] && found_project_rule pr-ignore'
check "R141: the pull request is refused for adding .gitleaksignore" \
  'grep -q "changes the secret-scan rules" "$TMP/pr-ignore.out" && grep -q "\.gitleaksignore" "$TMP/pr-ignore.out"'

# 5b. The default branch's own .gitleaksignore still works (the owner can ignore a known false positive).
fresh main-ignore; echo "$SECRET_LINE" > "$SEED/app.env.txt"; commit_push "secret on main"
fp=$(cd "$SEED" && gitleaks git --no-banner --config .gitleaks.toml --report-format json --report-path "$TMP/fp2.json" . >/dev/null 2>&1; python3 -I -c "import json,sys; print(json.load(open(sys.argv[1]))[0]['Fingerprint'])" "$TMP/fp2.json" 2>/dev/null)
echo "$fp" > "$SEED/.gitleaksignore"; commit_push "ignore it on main"
run_scan main-ignore push main
check "the default branch's own .gitleaksignore is honoured" '[ -n "$fp" ] && [ "$(rc main-ignore)" = 0 ]'

# 6. A gitleaks:allow comment on the secret's line does not hide it.
fresh pr-allow; branch pr-allow; echo "$SECRET_LINE # gitleaks:allow" > "$SEED/app.env.txt"; commit_push "allow comment"
(cd "$SEED" && gitleaks git --no-banner --config .gitleaks.toml . >/dev/null 2>&1); plain_rc=$?
check "the fixture's gitleaks:allow comment does hide the secret from a plain gitleaks run" '[ "$plain_rc" = 0 ]'
run_scan pr-allow pull_request pr-allow
check "R141: a gitleaks:allow comment does not hide a secret" '[ "$(rc pr-allow)" != 0 ] && found_project_rule pr-allow'

# 6b. A .gitattributes that marks files as binary (no text diff) does not hide a secret, in a pull request or in a
#     branch push; a pull request that adds it is refused (security review of R141).
for attr in "* -diff" "* binary"; do
  n=$(printf '%s' "$attr" | tr -c 'a-z' '-')
  fresh "pr-attr$n"; branch "pr-attr$n"; echo "$SECRET_LINE" > "$SEED/app.env.txt"; echo "$attr" > "$SEED/.gitattributes"
  commit_push "attributes $attr"
  (cd "$SEED" && gitleaks git --no-banner --config .gitleaks.toml . >/dev/null 2>&1); plain_rc=$?
  check "the fixture's .gitattributes '$attr' does hide the secret from a plain gitleaks run" '[ "$plain_rc" = 0 ]'
  run_scan "pr-attr$n" pull_request "pr-attr$n"
  check "a .gitattributes '$attr' in a pull request does not hide a secret, and is refused" \
    '[ "$(rc "pr-attr$n")" != 0 ] && found_project_rule "pr-attr$n" && grep -q "^ *\.gitattributes$" "$TMP/pr-attr$n.out"'
  run_scan "push-attr$n" push "pr-attr$n"
  check "a .gitattributes '$attr' in a branch push does not hide a secret" \
    '[ "$(rc "push-attr$n")" != 0 ] && found_project_rule "push-attr$n"'
done

# 7. A pull request that changes the scan script: main's script runs, and the change fails the check.
fresh pr-script; branch pr-script; printf '#!/usr/bin/env bash\necho "weakened script ran"; exit 0\n' > "$SEED/.github/gitleaks-scan.sh"
echo "$SECRET_LINE" > "$SEED/app.env.txt"; commit_push "weaken the script"
run_scan pr-script pull_request pr-script
check "R141: a pull request's own scan script never runs (main's runs and finds the secret)" \
  '! grep -q "weakened script ran" "$TMP/pr-script.out" && [ "$(rc pr-script)" != 0 ] && found_project_rule pr-script'
check "R141: the pull request is refused for changing the scan script" \
  'grep -q "\.github/gitleaks-scan\.sh" "$TMP/pr-script.out"'

# 8. A push to another branch with weakened rules is scanned with main's rules.
fresh feature-weak; branch feature-weak
python3 -I -c "
import sys
p = sys.argv[1]; t = open(p).read(); open(p, 'w').write(t[: t.index('[[rules]]')])
" "$SEED/.gitleaks.toml"
echo "$SECRET_LINE" > "$SEED/app.env.txt"; commit_push "branch push"
run_scan push-weak push feature-weak
check "R141: a branch push with weakened rules is scanned with main's rules" \
  '[ "$(rc push-weak)" != 0 ] && found_project_rule push-weak'

# 9. A pull request with an ordinary change passes.
fresh pr-ok; branch pr-ok; echo "more text" >> "$SEED/readme.txt"; commit_push "ordinary change"
run_scan pr-ok pull_request pr-ok
check "an ordinary pull request passes" '[ "$(rc pr-ok)" = 0 ]'

# 10. Fail closed: no .gitleaks.toml on the default branch.
fresh main-norules; git -C "$SEED" rm -q .gitleaks.toml && commit_push "drop the rules"
run_scan main-norules push main
check "fail closed: without .gitleaks.toml on the default branch the scan fails" \
  '[ "$(rc main-norules)" != 0 ] && grep -q "no .gitleaks.toml" "$TMP/main-norules.out"'

# 11. No secret value in any output (--redact).
check "no run prints the secret value (--redact)" \
  '! grep -qF "${SECRET_LINE#*=}" "$TMP"/*.out'

echo
echo "Result: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
