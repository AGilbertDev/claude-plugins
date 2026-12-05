#!/usr/bin/env bash
# SessionStart: print the always-on core into context, unless the project already
# carries it. `scripts/agent-kit sync` puts the core into the project's AGENTS.md
# between marker comments. When the project's CLAUDE.md imports AGENTS.md, Claude Code
# already loads that text, and printing it again would load the same core twice.
proj="${CLAUDE_PROJECT_DIR:-$PWD}"
core="$(dirname "${BASH_SOURCE[0]}")/../core.md"
if grep -qs 'agent-kit:core:start' "$proj/AGENTS.md" && grep -Eqs '^@AGENTS\.md' "$proj/CLAUDE.md"; then
  exit 0
fi
cat "$core"
