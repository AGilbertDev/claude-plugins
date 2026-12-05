#!/usr/bin/env bash
# Turn the gates on for one repository, or off again.
#   gates/install.sh <repo>              set core.hooksPath to this kit's hooks
#   gates/install.sh <repo> --uninstall  remove it
# Refuses to replace a hooksPath already set to something else (Husky, for example)
# unless --force is given. The setting is local to the repository and never committed.
set -euo pipefail
repo="${1:?usage: install.sh <repo> [--uninstall|--force]}"
mode="${2:-install}"
hooks="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)/hooks"
current="$(git -C "$repo" config --local --get core.hooksPath || true)"
case "$mode" in
  --uninstall)
    [ "$current" = "$hooks" ] && git -C "$repo" config --local --unset core.hooksPath
    echo "gates off in $repo"; exit 0 ;;
  install|--force) ;;
  *) echo "unknown option $mode" >&2; exit 2 ;;
esac
if [ -n "$current" ] && [ "$current" != "$hooks" ] && [ "$mode" != "--force" ]; then
  echo "core.hooksPath is already '$current' in $repo. Use --force to replace it." >&2
  exit 1
fi
chmod +x "$hooks/pre-commit" "$hooks/pre-push"
git -C "$repo" config --local core.hooksPath "$hooks"
echo "gates on in $repo ($hooks)"
