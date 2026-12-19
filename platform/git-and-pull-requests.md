# Git and pull requests

How changes reach `main`: branches, commits, pull requests, reviews, and the settings that make `main` safe to deploy at any time. The templates are [pull_request_template.md](../templates/github/pull_request_template.md) and [CODEOWNERS](../templates/github/CODEOWNERS).

Sources: Google's [engineering practices for code review](https://google.github.io/eng-practices/), [trunk-based development](https://trunkbaseddevelopment.com/), Chris Beams' [How to write a Git commit message](https://cbea.ms/git-commit/), and GitHub's documentation on [rulesets](https://docs.github.com/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/about-rulesets), [code owners](https://docs.github.com/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/about-code-owners) and [push protection](https://docs.github.com/code-security/concepts/secret-security/push-protection).

## Branches

- **Do** keep `main` releasable: every commit on it has passed CI and review, and is deployed to test straight away ([CI/CD](ci-cd-github-actions.md#deployments)).
- **Never** commit or push to `main` directly. Every change, however small, is a branch and a pull request.
- **Do** make one branch per change, named for what it does: `feature/order-export`, `fix/order-total-rounding`, `chore/update-packages`. Agents use the same names.
- **Do** keep branches short-lived: merge within a few days. A change too big for that is split into smaller pull requests, each one safe to deploy on its own (behind a setting or not yet linked from the UI when it isn't finished).
- **Do** bring `main` into a long-running branch often (merge or rebase), rather than resolving everything at the end.

## Commits

```text
Add CSV export to the orders page

Support staff export a day's orders for the warehouse. The export streams rows
so a busy day doesn't load every order into memory.
```

- **Do** write the subject in the imperative ("Add", "Fix", "Remove"), in sentence case, under about 72 characters, with no full stop. Say what changed, not "updates" or "WIP".
- **Do** add a body when the reason isn't obvious from the code: why the change was needed, and anything surprising.
- **Do** keep each commit to one step that builds. A bug fix's first commit is the test that reproduces it, on its own ([testing](../backend/testing.md#bug-fixes)).
- **Never** commit secrets, personal data, generated output (`bin/`, `obj/`, `publish/`, `TestResults/`) or local settings (`.env`, `*.local.json`). The `.gitignore` covers the usual ones, and push protection catches known secret formats.
- **Never** rewrite history that others have pulled, and never force-push to `main`.

## Pull requests

- **Do** fill in the [template](../templates/github/pull_request_template.md): what and why, how it was tested, screenshots for UI changes, the database change, the **Deploy** section (what to deploy, in which order, and new settings each environment needs), security and privacy, and who or which agent made it.
- **Do** keep pull requests small enough to review well: one purpose, ideally under a few hundred lines of hand-written code. Generated files (migrations, snapshots, lock files) don't count, but are still read.
- **Do** link the issue, spec or decision record the change comes from.
- **Do** attach desktop and phone screenshots for UI changes, before and after, and link images by commit SHA (`.../blob/<sha>/path.png?raw=true`), never by branch name: branch links break when the branch is deleted.
- **Do** open a draft pull request early when you want feedback on the approach, and mark it ready when it's done.
- **Do** number the titles of pull requests that must merge in order ("1. Add the orders table", "2. Show orders on the dashboard"), and say in each which one it depends on.
- **Do** say in the description when a pull request changes a [protected path](#protected-paths), and why.

## Reviews

- **Do** have every pull request reviewed by a person other than whoever wrote it: a teammate's by another teammate, an agent's by the person who owns the work. Review an agent's pull request as carefully as a colleague's.
- **Do** review within one working day. Look first at the design and the tests, then at the details: correctness, security and personal data, naming, and whether the standards were followed.
- **Do** say how much each comment matters: prefix optional ones with "Nit:" or "Optional:", and explain the reason for anything that blocks.
- **Do** answer every comment, with a fix ("Fixed in `<sha>`") or a reason, and let the reviewer resolve it.
- **Don't** approve what you haven't read or don't understand. Ask instead.

## Protecting main

A ruleset on `main` (repository settings, Rules):

| Rule | Setting |
|------|---------|
| Require a pull request before merging | 1 approval; dismiss stale approvals when new commits are pushed; require approval of the most recent push; require review from code owners; require conversation resolution. GitHub doesn't let people approve their own pull requests, so a solo maintainer sets 0 approvals and reviews before merging, until a second maintainer joins |
| Require status checks to pass | CI (and the other required workflows), with branches up to date before merging, or a merge queue |
| Block force pushes and deletion | On |
| Bypass list | Empty. An emergency bypass is used by an owner, and written up afterwards |

- **Do** turn on secret scanning with push protection, Dependabot alerts and security updates.
- **Do** set the repository's default `GITHUB_TOKEN` permissions to read-only, and leave "Allow GitHub Actions to create and approve pull requests" off.
- **Do** pick one merge method for the repository. Merge commits keep each branch's commits, such as the failing-test commit of a bug fix; squash merging gives one commit per pull request. Delete branches after merging.
- **Do** add local Git hooks as a second guard, so a mistaken commit on `main` stops on the developer's machine. Keep them in `.githooks/` and turn them on once per clone with `git config core.hooksPath .githooks`:

  ```sh
  #!/bin/sh
  # .githooks/pre-commit (and pre-merge-commit): changes reach main only through pull requests.
  branch=$(git symbolic-ref --short HEAD 2>/dev/null)
  if [ "$branch" = "main" ]; then
    echo "Blocked: don't commit directly to main. Create a branch (git switch -c <name>) and open a pull request." >&2
    exit 1
  fi
  ```

  ```sh
  #!/bin/sh
  # .githooks/pre-push
  while read local_ref local_sha remote_ref remote_sha; do
    if [ "$remote_ref" = "refs/heads/main" ]; then
      echo "Blocked: don't push directly to main. Push a branch and open a pull request." >&2
      exit 1
    fi
  done
  exit 0
  ```

- **Never** skip hooks (`--no-verify`) or change `core.hooksPath` to get around them.

## Protected paths

Some files decide what every other change is checked against. A change to them needs a code owner's review, and agents change them only when the owner asked for that change:

| Path | Why it's protected |
|------|--------------------|
| `.github/` (workflows, `CODEOWNERS`, templates) | Pipelines hold deployment rights; `CODEOWNERS` decides who reviews |
| `.githooks/`, `scripts/` | Local and CI checks |
| `.claude/`, `.codex/`, `.agents/`, `AGENTS.md` | Agents' permissions, hooks, skills and instructions ([AI agents](ai-agents.md#guardrails)) |
| `docs/standards/` | The project's pinned copy of these standards; it changes only when they are updated |
| `Directory.Build.props`, `.editorconfig`, `global.json` | Build, analyzer and SDK settings ([linting](linting-and-analyzers.md)) |
| `Directory.Packages.props`, new `PackageReference`s | New code from outside ([dependencies](dependencies.md#choosing-a-package)) |
| `infra/` | Production infrastructure ([Terraform](infrastructure-terraform.md)) |
| `**/Migrations/` | Generated by `dotnet ef`, never edited by hand ([data access](../backend/data-access-ef-core.md)) |

- `CODEOWNERS` lists these paths, and the ruleset requires code owners' review.
- **Never** change a protected path to make a failing check pass. Fix the code, or ask the owner to change the check in its own pull request.
- **Consider** a CI job that fails when a pull request touches a protected path until an owner adds a label (such as `protected-ok`): it makes the decision visible in the pull request, even for owners reviewing their own agents' work.
