#!/usr/bin/env bash
# Tests for the git-hook gates. Run from anywhere: bash gates/tests/run.sh
# Each case makes a real repository, turns the gates on with install.sh, runs a real
# `git commit` and checks whether git let it through.
set -uo pipefail
GATES="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
check() { # label expected actual
  if [ "$3" = "$2" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL  $1  got $3, expected $2"; fi
}
# mkrepo name git-name remote-url test-script   ->  repo with a.ts staged and gates on
mkrepo() {
  local d="$TMP/$1"; mkdir -p "$d"
  ( cd "$d" && git init -q && git config user.name "$2" && git config user.email t@t
    [ -n "$3" ] && git remote add origin "$3"
    printf '{"name":"%s","scripts":{"test":"%s"}}' "$1" "$4" > package.json
    touch package-lock.json; echo 'export const a = 1' > a.ts
    git add package.json package-lock.json a.ts )
  bash "$GATES/install.sh" "$d" >/dev/null
}
commit() { # dir [env assignments...]  -> exit code of git commit
  local d=$1; shift
  ( cd "$d" && env "$@" git commit -q -m x >/dev/null 2>&1 ); echo $?
}
ME=https://github.com/AGilbertDev/x.git

# ---- identity ----
mkrepo ok AGilbertDev "$ME" 'echo ok';              check "right identity, own repo"        0 "$(commit "$TMP/ok")"
mkrepo bad WorkAccount "$ME" 'echo ok';             check "wrong identity, own repo"        1 "$(commit "$TMP/bad")"
mkrepo bad-ssh WorkAccount git@github.com:AGilbertDev/x.git 'echo ok'
                                                    check "wrong identity, own repo (ssh)"  1 "$(commit "$TMP/bad-ssh")"
mkrepo other WorkAccount https://github.com/Employer/p.git 'echo ok'
                                                    check "wrong identity, someone else's repo passes" 0 "$(commit "$TMP/other")"
mkrepo norem WorkAccount "" 'echo ok';              check "no remote passes"                0 "$(commit "$TMP/norem")"
mkrepo envov AGilbertDev "$ME" 'echo ok'
check "env override of author name is caught" 1 "$(commit "$TMP/envov" GIT_AUTHOR_NAME=Intruder)"
mkrepo custom Bob https://github.com/Bob/x.git 'echo ok'
check "AGD_GIT_NAME changes the expected name" 0 "$(commit "$TMP/custom" AGD_GIT_NAME=Bob)"

mkrepo noreply "Alexandre Gilbert" "$ME" 'echo ok'
git -C "$TMP/noreply" config user.email 'agilbertdev@users.noreply.github.com'
check "same display name as work, personal noreply email passes" 0 "$(commit "$TMP/noreply")"
mkrepo workmail "Alexandre Gilbert" "$ME" 'echo ok'
git -C "$TMP/workmail" config user.email 'alex@corp.example'
check "same display name as work, work email is blocked" 1 "$(commit "$TMP/workmail")"
mkrepo extra "Alexandre Gilbert" "$ME" 'echo ok'
git -C "$TMP/extra" config user.email 'me@mail.example'
check "unlisted personal email is blocked" 1 "$(commit "$TMP/extra")"
git -C "$TMP/extra" config --add agd.personalEmail '*@mail.example'
check "agd.personalEmail adds an allowed pattern" 0 "$(commit "$TMP/extra")"
mkrepo alexh AlexHubelia "$ME" 'echo ok'
git -C "$TMP/alexh" config user.email 'alex@corp.example'
check "the work identity (AlexHubelia) is blocked in a personal repo" 1 "$(commit "$TMP/alexh")"

# ---- secrets ----
sec() { # repo file content -> commit code with that file staged
  ( cd "$TMP/$1" && mkdir -p "$(dirname "$2")" && echo "$3" > "$2" && git add -f "$2" ); commit "$TMP/$1"; }
mkrepo s1 AGilbertDev "$ME" 'echo ok'; check "staged .env blocked"          1 "$(sec s1 .env K=1)"
mkrepo s2 AGilbertDev "$ME" 'echo ok'; check "staged .env.local blocked"    1 "$(sec s2 app/.env.local K=1)"
mkrepo s3 AGilbertDev "$ME" 'echo ok'; check "staged .env.example allowed"  0 "$(sec s3 .env.example K=)"
mkrepo s4 AGilbertDev "$ME" 'echo ok'; check "staged secrets/ blocked"      1 "$(sec s4 secrets/x.txt a)"
mkrepo s5 AGilbertDev "$ME" 'echo ok'; check "staged .pem blocked"          1 "$(sec s5 certs/a.pem a)"
mkrepo s6 AGilbertDev "$ME" 'echo ok'; check "an env-named source file passes" 0 "$(sec s6 src/environment.ts a)"

# ---- tests gate ----
mkrepo t1 AGilbertDev "$ME" 'exit 1';  check "failing tests block the commit"  1 "$(commit "$TMP/t1")"
mkrepo t2 AGilbertDev "$ME" 'echo ok'; check "passing tests allow the commit"  0 "$(commit "$TMP/t2")"
mkrepo t3 AGilbertDev "$ME" 'exit 1'
( cd "$TMP/t3" && git reset -q a.ts package.json package-lock.json && echo hi > NOTES.md && git add NOTES.md )
check "markdown-only commit skips the tests" 0 "$(commit "$TMP/t3")"
mkdir -p "$TMP/docs" && ( cd "$TMP/docs" && git init -q && git config user.name AGilbertDev && git config user.email t@t \
  && echo x > README.md && git add README.md ) && bash "$GATES/install.sh" "$TMP/docs" >/dev/null
check "repo with no test script passes" 0 "$(commit "$TMP/docs")"

# ---- pre-push identity ----
push() { ( cd "$TMP/$1" && env "${@:2}" bash "$GATES/hooks/pre-push" origin "$ME" </dev/null >/dev/null 2>&1 ); echo $?; }
check "push, right identity"            0 "$(push ok)"
check "push, wrong identity"            1 "$(push bad)"
check "push, someone else's repo"       0 "$(push other)"
check "push, env override of committer" 1 "$(push ok GIT_COMMITTER_NAME=Intruder)"

# ---- installer ----
d="$TMP/hp"; mkdir -p "$d" && git -C "$d" init -q && git -C "$d" config core.hooksPath .husky
bash "$GATES/install.sh" "$d" >/dev/null 2>&1; check "installer refuses to replace another hooksPath" 1 "$?"
bash "$GATES/install.sh" "$d" --force >/dev/null 2>&1; check "installer --force replaces it" 0 "$?"
bash "$GATES/install.sh" "$d" --uninstall >/dev/null 2>&1
check "uninstall removes it" "" "$(git -C "$d" config --local --get core.hooksPath || true)"

echo "gates: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
