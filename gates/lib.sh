#!/usr/bin/env bash
# Shared checks for the git hooks in gates/hooks. Each gate_* function prints why it
# blocked to stderr and returns 1, or returns 0 to let git carry on. They act at
# git's own boundary, so they hold for any harness, any model and any human, and
# they read the real staged files and identity instead of parsing a command string.
#
# Limit, stated plainly: a client-side hook is skipped by `git commit --no-verify`.
# The same checks belong in CI and in branch protection, which nobody can skip.

# Print the owner segment of origin's URL, empty when there is no remote. Handles
# https://host/owner/repo(.git) and git@host:owner/repo(.git).
gate_remote_owner() {
  local remote
  remote="$(git config --get remote.origin.url 2>/dev/null || true)"
  [ -z "$remote" ] && return 0
  printf '%s' "$remote" \
    | sed -E 's#^[a-z+]+://([^@]*@)?[^/]+/##; s#^[^@]+@[^:]+:##; s#/[^/]*$##; s#^.*/##'
}

# Block when the identity git would use is not a personal one, but only in a
# repository whose origin sits under my own account. Anything else passes: blocking
# a legitimate commit in somebody else's repository costs far more than missing one
# of mine before its first push.
#
# An identity is personal when its name is the expected one (AGD_GIT_NAME, default
# AGilbertDev) OR its email matches a personal pattern. The email test is needed
# because the work identity can share a display name with the personal one, so a
# name alone cannot tell them apart. Patterns come from `git config agd.personalEmail`
# (repeatable, shell globs) and default to *@users.noreply.github.com. Keeping the
# patterns in git config keeps any employer's address out of this public repository.
#
# Argument: GIT_AUTHOR_IDENT (commit) or GIT_COMMITTER_IDENT (push). `git var`
# includes GIT_AUTHOR_NAME style overrides, which a user.name check misses.
gate_identity() {
  local var=${1:-GIT_AUTHOR_IDENT}
  local expected="${AGD_GIT_NAME:-AGilbertDev}" owner_expected="${AGD_GIT_OWNER:-${AGD_GIT_NAME:-AGilbertDev}}"
  local owner ident name email pats pat
  owner="$(gate_remote_owner)"
  [ -z "$owner" ] && return 0
  [ "$owner" != "$owner_expected" ] && return 0
  ident="$(git var "$var" 2>/dev/null)" || return 0
  name="${ident%% <*}"
  email="${ident#*<}"; email="${email%%>*}"
  [ -z "$name" ] && return 0
  [ "$name" = "$expected" ] && return 0
  pats="$(git config --get-all agd.personalEmail 2>/dev/null || true)"
  [ -z "$pats" ] && pats='*@users.noreply.github.com'
  while IFS= read -r pat; do
    # shellcheck disable=SC2254
    case "$email" in $pat) return 0 ;; esac
  done <<<"$pats"
  {
    echo "Blocked: git identity is '$name <$email>', which is not a personal identity."
    echo "This is a personal repo. Set the local identity, then retry:"
    echo "  git config user.name \"$expected\""
    echo "  git config user.email \"<your personal email>\""
    echo "Or allow another personal address: git config --global --add agd.personalEmail '<glob>'"
  } >&2
  return 1
}

# Block a commit that stages a secrets file. .env.example is allowed on purpose.
gate_secrets() {
  local bad
  bad="$(git diff --cached --name-only --diff-filter=ACMR 2>/dev/null \
    | grep -Ev '(^|/)\.env\.example$' \
    | grep -E '(^|/)\.env(\.[A-Za-z0-9_.-]+)?$|(^|/)secrets/|\.pem$|\.key$|(^|/)id_rsa|(^|/)id_ed25519|(^|/)\.credentials\.json$|(^|/)\.npmrc$|(^|/)\.netrc$' || true)"
  if [ -n "$bad" ]; then
    {
      echo "Blocked: this commit stages a secrets file."
      printf '  %s\n' $bad
      echo "Unstage it (git restore --staged <file>) and keep the value out of git."
    } >&2
    return 1
  fi
  return 0
}

# Block a commit while the project's test script fails. Commits that stage only
# Markdown or text skip the run, since no code changed. Passes when there is
# nothing to run, so documentation repositories are not slowed down.
gate_tests() {
  local staged run="" log
  staged="$(git diff --cached --name-only 2>/dev/null || true)"
  if [ -n "$staged" ] && ! printf '%s\n' "$staged" | grep -Evq '\.(md|mdx|txt)$'; then
    return 0
  fi
  if [ -f package.json ] && node -e 'const s=require("./package.json").scripts||{}; process.exit(s.test?0:1)' 2>/dev/null; then
    if [ -f bun.lock ] || [ -f bun.lockb ]; then run="bun run test"
    elif [ -f pnpm-lock.yaml ]; then run="pnpm test"
    else run="npm test --silent"; fi
  elif ls ./*.sln ./*.csproj >/dev/null 2>&1; then
    run="dotnet test"
  fi
  [ -z "$run" ] && return 0
  log="$(mktemp)"
  if $run >"$log" 2>&1; then
    rm -f "$log"
    return 0
  fi
  {
    echo "Blocked: the test suite fails, so this commit does not happen. Fix the tests first."
    echo "Command: $run"
    echo "Last lines of output:"
    tail -n 25 "$log"
  } >&2
  rm -f "$log"
  return 1
}
