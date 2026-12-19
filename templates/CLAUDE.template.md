<!--
Template for a new repository's CLAUDE.md. Copy it to the repository root as CLAUDE.md.
All shared instructions live in AGENTS.md; put only Claude Code-specific notes here.
-->
@AGENTS.md

## Claude Code

- Project instructions are in `AGENTS.md`, which other agents read too. Change them there, not here.
- A Stop hook (`.claude/hooks/verify.sh`, configured in `.claude/settings.json`) builds the solution, runs the fast tests and checks formatting when you finish a turn in which code changed. Fix what it reports before finishing.
- Permission rules in `.claude/settings.json` deny merging pull requests, running workflows and skipping hooks, and ask before edits to protected paths. Keep the `ask` list in step with the protected paths in `AGENTS.md`.
