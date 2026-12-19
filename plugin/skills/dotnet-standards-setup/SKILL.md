---
name: dotnet-standards-setup
description: Set up a new .NET solution to the dotnet-engineering-standards (ASP.NET Core API, Blazor, EF Core, Azure), adopt the standards in an existing .NET repository, or update a project to a newer version of them. Asks for the backend shape (A, B or C), the Blazor shapes, sign-in, data, hosting, CI/CD and agents, builds the solution with tests, and installs AGENTS.md, a copy of the standards, analyzers, hooks, CI and agent guardrails so agents keep following the standards. Use when the user wants to start a .NET project "with the engineering standards", bootstrap a solution, adopt or update the standards.
---

# Set up a .NET solution to the engineering standards

You build a solution that follows the standards at https://github.com/aliiftikhar/dotnet-engineering-standards, or bring an existing one in line, and you leave behind what keeps every later agent on them: `AGENTS.md`, a pinned copy of the standards, analyzers, architecture tests, hooks, CI and a review skill. The standards are the source of truth: read them, don't work from memory, and never weaken a check to get the setup through.

Work in the folder the owner opened. Say what you're doing as you go, a line or two per step.

## 0. Before you start

- **Mode.** If `.dotnet-standards.json` exists, follow "Updating" at the end. If the folder has a `.sln`/`.slnx` or `.csproj` files, it's **adopt**: follow "Adopting an existing solution". Otherwise it's **new**: the folder is empty or holds only a README, a licence or `.git`.
- **Tools.** Check `dotnet --version` (the standards' `global.json` pins the SDK band: install that SDK if it's missing, or ask the owner to), `git`, `python3`. Docker is needed for the integration tests and `gh` (signed in) only to create the GitHub repository. Report what's missing; don't install system tools without asking.
- **Never** sign in anywhere, type or ask for secrets, create Azure or GitHub resources, or push without the owner's yes.

## 1. Get the standards

Use a local copy if the owner named one or `$DOTNET_STANDARDS` is set; otherwise clone into a temporary folder outside the project:

```bash
standards=$(mktemp -d)/dotnet-engineering-standards
git clone --quiet https://github.com/aliiftikhar/dotnet-engineering-standards.git "$standards"
git -C "$standards" rev-parse HEAD        # record this commit
```

To use a specific release, check out its tag first. Read `README.md` in full (the shape tables, "Bootstrap a new solution", "Versions"), then `principles.md`. Read the other files when a step below names them.

## 2. Ask the owner

Ask in batches with your question tool if you have one (up to four questions each), otherwise as a short numbered list, and wait for the answers. Give each option its one-line meaning, recommend one, and say why in a few words. Skip a question the owner has already answered.

The README's **Get started** table lists the same thirteen questions and options for the owner to read beforehand; a change to the questions here changes that table too.

**Batch 1: the product**

1. **Product name**: used for namespaces and project names (`<Name>.Api`, `<Name>.Web`). PascalCase, starting with a letter. Also ask for one sentence on what it does and who uses it.
2. **Backend shape**. The backend is always an HTTP API (`<Name>.Api`):
   - **A. One project**: `<Name>.Api` with `Api/`, `Application/` and `Infrastructure/` folders. For a new product with one team and one host.
   - **B. Three projects** (recommended for products expected to grow): `<Name>.Api`, `<Name>.Application`, `<Name>.Infrastructure`. For more than one host, or a team larger than three or four.
   - **C. Four projects**: B plus `<Name>.Domain`. For a rich domain model that several applications share.
3. **Blazor apps** (multi-select). Choosing none means the product is an API only.
   - **F1. Blazor Web App, Interactive Server** (recommended for signed-in business apps): the UI runs on the server over a SignalR connection.
   - **F2. Blazor WebAssembly, standalone**: static files that call the API with tokens from the browser. For admin and internal tools.
   - **F3. Blazor Web App, Auto, with its own server in front of the API**: renders on the server, then runs in the browser. For public apps with many users or unreliable networks.
   - **F5. .NET MAUI Blazor Hybrid**: a native store app (needs the MAUI workload).
   - The Razor class library (**F4**) isn't a choice: add it when two chosen apps show the same components.
4. **API clients** (`backend/api-design.md#who-calls-the-api`):
   - **Own apps only** (recommended unless outside clients are planned): the product's own frontends, admin tools, jobs and functions. No versioning; every change stays backward compatible for one release; OpenAPI in development only.
   - **External clients too**: partners, mobile apps users don't update at once, public integrations. Versioned URLs (`/v1/...`), a published OpenAPI document, rate limits per client.

**Batch 2: access and data**

5. **API network access** (`backend/api-design.md#who-calls-the-api`):
   - **Restricted to your network**: only the product's own servers in Azure reach the API (access restrictions to the apps' subnet). Recommend it when every caller runs on a server: F1, F3, jobs, own clients only.
   - **Open to the internet**: reachable from anywhere; every request still needs sign-in. Required when browsers or devices call the API directly (F2, F5) or external clients do, unless every user is on the company network or VPN: say so when recommending.
6. **Sign-in**:
   - **Microsoft Entra ID** (recommended for staff and business users): the organisation's own accounts.
   - **Microsoft Entra External ID**: customers sign up with email or social accounts.
   - **None yet**: public pages; sign-in added later (`platform/security.md`).
7. **Database**:
   - **Azure SQL with EF Core** (recommended): SQL Server in a container locally and in tests.
   - **None yet**: no `DbContext`, migrations or database tests.
8. **Personal data**: **none**; **ordinary** (names, emails, addresses); or **sensitive** (special categories, children's, health or financial data). This sets the personal-data rules in `AGENTS.md` (`platform/security.md#personal-data`); sensitive data adds a data protection impact assessment to the owner steps.

**Batch 3: delivery**

9. **First feature**: the entity for one complete example slice (for example "customers": create, list and get, with its endpoint, page, migration and tests at every level), which later work copies. Or **none**: an empty skeleton.
10. **Hosting and infrastructure**:
    - **Azure App Service with Terraform** (recommended): `infra/` for test and production, and the deploy workflows.
    - **Azure, infrastructure later**: CI now; deploys and `infra/` later.
    - **Not Azure, or decide later**: CI only.
11. **GitHub**: create a **private** repository and push, create a **public** one and push, or **stay local** for now. Ask for the repository name if it's created.
12. **Agents** that will work on it: **Claude Code** (`CLAUDE.md`, permission rules and the Stop hook), **Codex** (`AGENTS.md` and the review skill; the Git hooks and CI guard it), or **both**.

**Batch 4: extras**

13. **Extras** (multi-select; recommend the first two for a product that matters):
    - **Mutation testing** with Stryker.NET on changed use-case code.
    - **End-to-end tests** with Playwright and axe accessibility checks (the owner installs the browser).
    - **Aspire** for running the apps and database together locally.

Then say in a few lines what you'll create (the projects, the test projects, the files) and wait for the owner's yes.

## 3. Create the solution (new)

1. `git init` if needed, add `.gitignore` (`dotnet new gitignore` plus the README's extra lines) and `.gitattributes`, and make one **initial commit on `main`** with only those files. Everything after it goes on the branch `chore/standards-setup`, so the setup lands as a pull request.
2. Run the README's **Bootstrap a new solution** steps for the chosen shapes, with `Acme` replaced by the product name and `<standards>` by `$standards`:
   - Leave out the projects for shapes that weren't chosen, and their references and packages.
   - Shape A and Shape C: follow the notes after the block.
   - **F4**: create `<Name>.UI` only when two chosen hosts show the same components.
   - **F5**: `dotnet new maui-blazor-web` (`frontend/blazor-architecture.md`); if the MAUI workload is missing, tell the owner and leave F5 out.
   - No Blazor app: the API, its tests and the architecture tests only.
   - **External clients**: add `Asp.Versioning.Http` with versions in the URL, publish the OpenAPI document behind sign-in, and add rate limits per client (`backend/api-design.md`). **Own apps only**: no versioning, and leave `Asp.Versioning.Http` out of `Directory.Packages.props`.
   - No database: leave out EF Core, the migration tooling and Testcontainers; the integration tests use `WebApplicationFactory` only.
   - No end-to-end tests: leave out `<Name>.EndToEndTests`. No mutation testing: remove `dotnet-stryker` from `dotnet-tools.json`.
   - **Aspire**: follow `backend/architecture.md#local-orchestration`.
   - In `Directory.Packages.props`, delete the versions of packages the solution doesn't use.
3. Do the README's **Then** steps, writing the code from the standards, not from memory:
   - `Program.cs` for each host: the API from `backend/codebase-rules.md` and `backend/api-design.md` (ProblemDetails, health checks `/health/live` and `/health/ready`, security headers, OpenAPI with Scalar in development, Azure Monitor only when its connection string is set); the web apps from `frontend/blazor-architecture.md` for their shape, sign-in included.
   - Sign-in: configuration with placeholders (`<tenant id>`, `<client id>`) and a comment saying where the values come from; never real values. Without sign-in, leave the authorization fallback policy out and say so in `AGENTS.md`.
   - The first feature, if chosen: entity, configuration, repository, use cases, endpoints or pages, typed client for F1/F2/F3, and tests at every level the standards describe (unit, integration, architecture, bUnit, end to end), all with made-up data. Then the first migration with `dotnet ef migrations add`, never written by hand.
   - The architecture tests from `backend/testing.md#architecture-tests`, adapted to the shape.
   - Delete the template samples (`Class1.cs`, `UnitTest1.cs`, Counter, Weather).
4. **Infrastructure** (if chosen): `infra/` as in `platform/infrastructure-terraform.md`, sized for the chosen hosts and database. **Restricted** API: the access restrictions, the apps' virtual network integration and the subnet's `Microsoft.Web` service endpoint from `platform/infrastructure-terraform.md#an-api-restricted-to-your-network`, on the API and its staging slot, and `API_NETWORK_RESTRICTED=true` in the owner steps for the deploy environments. Without Terraform, record the restriction in the decision record and the owner steps. If `terraform` is installed, run `terraform fmt -recursive` and `terraform validate` in each environment (`init -backend=false`); if not, say it's unchecked.

## 4. Install what keeps agents on the standards

1. **The standards copy**: copy `$standards` into `docs/standards/`, without `.git/`, `.claude-plugin/` and `plugin/`. It's read-only in the project: updates come only through this skill's "Updating".
2. **`AGENTS.md`** from `templates/AGENTS.template.md`: fill in every placeholder (product, shapes, projects, hosting, the commit from step 1, commands with the real project names, how to run locally, the personal-data answer). Remove lines that don't apply (no `infra/`, no migrations, no Stryker); keep the "Which standard to read" table and the "What agents never do" list whole.
3. **Per-project `AGENTS.md`**: a short one in each `src/` project folder that names the project's role in the shape, what it may reference, and the two or three standards files that govern it. Agents read the nearest `AGENTS.md`.
4. **Decision records**: `docs/decisions/0000-template.md` from `templates/adr-template.md`, and `docs/decisions/0001-solution-shape.md` (status Accepted) recording the owner's answers and why each was chosen.
5. **Repository files** from `templates/` (see `templates/README.md`): the GitHub workflows for what was chosen (`ci.yml` always; the deploy and Terraform workflows only with Azure and Terraform), `dependabot.yml` (drop ecosystems not used), `pull_request_template.md`, `CODEOWNERS` (owner's GitHub handle or team if known, else the placeholder, listed in the PR), and the Git hooks in `.githooks/`. Replace `Acme` everywhere and fill in project paths in the workflows.
6. **Agents**:
   - Claude Code: `CLAUDE.md` from `templates/CLAUDE.template.md`, `.claude/settings.json` and `.claude/hooks/verify.sh` (executable), and the review skill in `.claude/skills/standards-review/SKILL.md`.
   - Codex: the review skill in `.agents/skills/standards-review/SKILL.md`. Codex reads `AGENTS.md` and doesn't run Claude's hooks; the Git hooks and CI guard it.
   - The review skill comes from `templates/skills/standards-review/SKILL.md`.
7. **Turn on the Git hooks**: `git config core.hooksPath .githooks`, then `dotnet tool restore`.
8. **`.dotnet-standards.json`** at the root:

   ```json
   {
     "standards": "https://github.com/aliiftikhar/dotnet-engineering-standards",
     "commit": "<the commit from step 1>",
     "installed": "<YYYY-MM-DD>",
     "choices": {
       "product": "<Name>", "backend": "B", "frontends": ["F1"], "apiClients": "own", "apiNetwork": "restricted",
       "signIn": "entra-id", "database": "azure-sql", "personalData": "ordinary",
       "hosting": "app-service-terraform", "agents": ["claude", "codex"],
       "extras": ["mutation", "end-to-end"]
     }
   }
   ```

## 5. Prove it works

Run each and fix the setup, never the check, until it passes:

- `dotnet format <Name>.slnx --verify-no-changes`, `dotnet build <Name>.slnx` (0 warnings: warnings are errors) and `dotnet test <Name>.slnx` with Docker running. If Docker isn't running, run everything but the integration tests and say so.
- If a database was chosen: `dotnet ef migrations has-pending-model-changes` reports none.
- `bash -n` on every hook and script; `python3 -m json.tool` on every JSON file; parse every workflow as YAML.
- Claude Code chosen: run `.claude/hooks/verify.sh` with `{"stop_hook_active": false}` on stdin; it exits 0.
- The Git hooks: `.githooks/pre-commit` exits 1 on `main` and 0 on the setup branch.
- Search the project for leftover `Acme`, `<placeholders>` written in words, and real-looking secrets. Format examples inside code blocks (`<sha>`, `<Name>`) stay.

## 6. Commit, then hand over

Commit on `chore/standards-setup` in a few readable commits (solution skeleton; code and tests; repository files and guardrails; standards copy), with messages in the imperative. If the owner chose GitHub, ask before creating the repository and pushing (`gh repo create <name> --<private|public> --source . --push`), then open the pull request with:

- the choices and the standards commit;
- what was created, and every guess the owner should confirm;
- the checks run and their results, and what couldn't be checked;
- the **owner setup** steps, only those that apply:
  - fill in the sign-in placeholders: register the apps in Entra (`frontend/blazor-architecture.md`, `platform/security.md`), values in user-secrets locally and Key Vault in Azure;
  - set the local connection string in user-secrets and start SQL Server (or Aspire);
  - `pwsh tests/<Name>.EndToEndTests/bin/Debug/net11.0/playwright.ps1 install chromium` for the end-to-end tests;
  - protect `main` with a ruleset and turn on secret scanning (`platform/git-and-pull-requests.md#protecting-main`);
  - the one-time Azure and GitHub setup for deploys (`platform/infrastructure-terraform.md#bootstrap`);
  - Codex users: choose its sandbox and approval settings to match `platform/ai-agents.md#guardrails`;
  - every clone: `git config core.hooksPath .githooks` and `dotnet tool restore`.

End by telling the owner where the solution is, the PR link if there is one, and the first thing to try: ask an agent for a small change and watch it read `AGENTS.md`, follow the standards and run the review skill before the pull request.

If the owner also uses the agentic SDLC kit (https://github.com/aliiftikhar/agentic-dotnet-sdlc), it goes on after this setup is merged; it merges its own `AGENTS.md`, hooks and CI into the files this setup created.

## Adopting an existing solution

Don't restructure working code. Bring the guidance and the checks in, and list the gaps.

1. Get the standards (step 1). Read the solution: projects, references, packages, test projects, `.editorconfig`, `Directory.*.props`, `AGENTS.md`/`CLAUDE.md`, workflows.
2. Ask only what the code doesn't answer: which backend and frontend shapes it is closest to (or is growing into), the personal-data question, the agents, and whether to bring in the strict build settings now or in stages.
3. On a branch `chore/adopt-standards`, add the standards copy, `AGENTS.md` (merged into any existing one: keep the owner's rules, and where they conflict with the standards, keep the owner's and record it), the per-project `AGENTS.md` files, the review skill, the agent guardrails and Git hooks, `.dotnet-standards.json` with `"mode": "adopt"`, and an ADR for each place the solution knowingly differs.
4. Build settings: add the templates' `.editorconfig` and `Directory.Build.props` only if the owner chose "now". Run the build; if analyzers or warnings-as-errors fail it, show the owner the counts by rule and ask: fix them in this branch, or keep the stricter rules at `suggestion` severity and raise them one rule at a time in later pull requests (record which in the ADR).
5. Write `docs/standards-gaps.md`: what differs from the standards (structure, error handling, tests, security, CI), most important first, each with the standards file it comes from. Don't fix these here unless the owner asks; each becomes its own change.
6. Prove (step 5) and hand over (step 6) as for a new solution.

## Updating

When `.dotnet-standards.json` exists:

1. Get the standards at the latest `main` (or the tag the owner names). Show the owner `git -C "$standards" log --oneline <recorded commit>..HEAD`: what changed since the project's copy.
2. On a branch `chore/update-standards`, replace `docs/standards/` with the new copy and update `commit` and `installed` in `.dotnet-standards.json`.
3. For each template the project uses (`.editorconfig`, `Directory.*.props`, `global.json`, `dotnet-tools.json`, workflows, hooks, `.claude/settings.json`, the review skill), compare the old and new template (`git -C "$standards" diff <recorded commit> HEAD -- templates/`) and apply the changes to the project's file, keeping the project's own edits. List anything you couldn't apply cleanly.
4. Version changes (SDK, packages, actions): apply them as the standards' "Versions" table says, then build and test. Ask the owner before taking a major version.
5. Rules that changed: find code that now breaks a **Do**/**Never** rule and list it in the PR; fix it only if the owner asks.
6. Prove (step 5) and open the PR as in step 6, with what the update changed.
