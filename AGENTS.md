# claude-plugins

This repository is a Claude Code marketplace and the single source for my conventions in every other agent harness too.

## Source of truth

- Skills are plain Agent Skills folders in `plugins/*/skills/`. The always-on core is `plugins/workflow/core.md`.
- Claude Code gets them as plugins, updated centrally. Every other harness gets them from `scripts/agent-kit sync <project>`, which copies the core into the project's `AGENTS.md` and the skills into `.agents/skills/`. The git gates in `gates/` enforce identity, secrets and tests for every tool.
- Never edit a vendored copy in a project. Change it here, then run `agent-kit sync` there. `agent-kit check <project>` fails on drift.

## Before pushing

Run all four. CI runs them too.

```bash
claude plugin validate . --strict
bash plugins/workflow/hooks/tests/run.sh
bash gates/tests/run.sh
python3 -m unittest discover -s scripts/tests
```

Work on a branch and open a pull request. Never push to `main`.
