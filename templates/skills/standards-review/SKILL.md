---
name: standards-review
description: Review the current branch's changes against this repository's engineering standards (docs/standards) and AGENTS.md before opening or updating a pull request. Use before every pull request, when asked to check work against the standards, or after a large change.
---

# Review a change against the standards

You check the branch's changes against `docs/standards/` and `AGENTS.md`, fix what breaks a rule, and report the rest. The standards are a pinned copy: never edit `docs/standards/` to make a change pass.

## 1. What changed

```bash
base=$(git merge-base HEAD origin/main 2>/dev/null || git merge-base HEAD main)
git diff --stat "$base"
git diff "$base"
git status --short             # include uncommitted and new files
```

## 2. Read the rules for what changed

Read `AGENTS.md`, then the standards files for each kind of change, using the "Which standard to read" table in `AGENTS.md`. Read the whole file for an area the change touches, not only the part you remember. Read `docs/decisions/`: an accepted decision record wins over the standards for its topic.

## 3. Check

For every changed file, check it against each **Do** and **Never** rule in the files you read, and in particular:

- **Structure**: the file is in the folder and project its shape says; references follow the dependency rule; nothing new bypasses the mediator, the repositories or the typed clients.
- **Names and style**: `csharp-style.md` (the analyzers catch most; check what they can't: names that say what a thing is, no abbreviations, comments only where the code can't say it).
- **Behaviour**: errors are results or ProblemDetails as the standards say; validation, authorization and ownership checks are present; time comes from `TimeProvider`; cancellation tokens are passed on.
- **Data**: queries select what they use and don't track what they only read; a model change has a migration made by `dotnet ef migrations add`, and the migration was not edited.
- **Security and personal data**: no secrets, keys, real names or emails in code, tests, logs or config; new endpoints and pages are covered by authorization; nothing logs personal data.
- **Tests**: every behaviour change has tests at the levels `backend/testing.md` and `frontend/testing.md` ask for, error and edge cases included; a bug fix starts with a test that failed because of the bug.
- **Packages and protected paths**: no new package or changed protected path (listed in `AGENTS.md`) unless the owner asked for it, and the pull request says so.
- **Simplicity**: no abstraction, option or branch the current requirement doesn't need (`principles.md`).

## 4. Run the checks

```bash
dotnet format --verify-no-changes
dotnet build
dotnet test                    # integration tests need Docker; say so if it isn't running
```

## 5. Fix and report

- Fix every break of a **Do** or **Never** rule in this branch, then run step 4 again.
- A **Prefer** or **Avoid** you departed from: keep it only with a reason, and put the reason in the pull request.
- A rule that doesn't fit this change: don't break it silently. Propose a decision record in `docs/decisions/` and ask the owner.

Report in a few lines: what you checked, what you fixed, and what is left for the owner (with the rule and file for each). Add that report to the pull request description.
