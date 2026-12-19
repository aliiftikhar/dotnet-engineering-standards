# Templates

Files to copy into a new repository. The .NET files were checked with the .NET 11.0.101 SDK: Shapes A, B and C, F1a, and every Blazor shape but F5 (the MAUI workload wasn't installed), built with no warnings, all their tests passed, and `dotnet format --verify-no-changes` was clean. The workflow files are valid YAML but have not run on GitHub, and the Terraform workflow needs the layout in [infrastructure-terraform.md](../platform/infrastructure-terraform.md). Check both on the first pull request of a new repository.

| File | Copy to | Notes |
|------|---------|-------|
| `.editorconfig` | `/.editorconfig` | Formatting, style, naming and analyzer severities. See [linting-and-analyzers.md](../platform/linting-and-analyzers.md). |
| `Directory.Build.props` | `/Directory.Build.props` | Nullable, implicit usings, warnings as errors, analyzers. |
| `Directory.Packages.props` | `/Directory.Packages.props` | Central package versions. Delete the packages you don't use. |
| `global.json` | `/global.json` | Pins the SDK band; CI installs from it. |
| `dotnet-tools.json` | `/dotnet-tools.json` | Pinned `dotnet-ef` and Stryker. `dotnet tool restore` installs them. |
| `AGENTS.template.md` | `/AGENTS.md` | Fill in the placeholders. Named `.template` so agents don't load it from here. |
| `CLAUDE.template.md` | `/CLAUDE.md` | Imports `AGENTS.md`; Claude-only notes. |
| `claude/settings.json` | `/.claude/settings.json` | Claude Code's deny and ask rules, and the Stop hook. Keep the `ask` list in step with the protected paths. See [ai-agents.md](../platform/ai-agents.md#guardrails). |
| `claude/hooks/verify.sh` | `/.claude/hooks/verify.sh` | Builds, runs the fast tests and checks formatting before Claude finishes a turn. Tested on a bootstrapped solution: build errors, failing tests and formatting each block once. |
| `skills/standards-review/SKILL.md` | `/.claude/skills/standards-review/` and `/.agents/skills/standards-review/` | The review agents run before each pull request: the change checked against `docs/standards/` and `AGENTS.md`. Claude Code reads `.claude/skills`, Codex `.agents/skills`. |
| `githooks/pre-commit`, `pre-merge-commit`, `pre-push` | `/.githooks/` | Block commits and pushes to `main`. Turn on once per clone: `git config core.hooksPath .githooks`. |
| `adr-template.md` | `/docs/decisions/0000-template.md` | Copy for each decision record. |
| `github/workflows/ci.yml` | `/.github/workflows/ci.yml` | Format, build, all tests, migration check, vulnerable packages. |
| `github/workflows/deploy.yml` and `deploy-environment.yml` | `/.github/workflows/` | Build once; migrate, then deploy through staging slots, test then production. |
| `github/workflows/terraform.yml` and `terraform-apply.yml` | `/.github/workflows/` | Plan on pull requests; apply the saved plan on main after approval. |
| `github/dependabot.yml` | `/.github/dependabot.yml` | NuGet, .NET SDK, Actions and Terraform, weekly and grouped. |
| `github/pull_request_template.md` | `/.github/pull_request_template.md` | |
| `github/CODEOWNERS` | `/.github/CODEOWNERS` | Replace the placeholder teams. |

Replace `Acme` with the product name everywhere. Also create these, which have no template here:

- `.gitignore`: run `dotnet new gitignore`, then add `.env`, `*.local.json`, `.terraform/`, `*.tfstate*`, `tfplan`, `publish/` and `TestResults/`.
- `.gitattributes`: `* text=auto eol=lf`, plus `binary` for image and font types. See [linting](../platform/linting-and-analyzers.md#editorconfig).
- `nuget.config`: only if the solution uses a private feed. See [dependencies.md](../platform/dependencies.md#private-feeds).
