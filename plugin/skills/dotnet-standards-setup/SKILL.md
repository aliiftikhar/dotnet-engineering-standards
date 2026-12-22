---
name: dotnet-standards-setup
description: Set up a new .NET solution to the dotnet-engineering-standards (ASP.NET Core API, Blazor, EF Core), adopt the standards in an existing .NET repository, or update a project to a newer version of them. Asks eight questions about the solution's structure (product, backend shape A, B or C, Blazor apps, API clients, sign-in, database, first feature, extras), builds the solution with tests, and installs AGENTS.md, a copy of the standards, analyzers, hooks, CI and guardrails for Claude Code and Codex so agents keep following the standards. Leaves hosting to the project's engineers. Use when the user wants to start a .NET project "with the engineering standards", bootstrap a solution, adopt or update the standards.
---

# Set up a .NET solution to the engineering standards

You build a solution that follows the standards at https://github.com/aliiftikhar/dotnet-engineering-standards, or bring an existing one in line, and you leave behind what keeps every later agent on them: `AGENTS.md`, a pinned copy of the standards, analyzers, architecture tests, hooks, CI and a review skill. The standards are the source of truth: read them, don't work from memory, and never weaken a check to get the setup through.

Work in the folder the owner opened. Say what you're doing as you go, a line or two per step.

## 0. Before you start

- **Mode.** If `.dotnet-standards.json` exists, follow "Updating" at the end. If the folder has a `.sln`/`.slnx` or `.csproj` files, it's **adopt**: follow "Adopting an existing solution". Otherwise it's **new**: the folder is empty or holds only a README, a licence or `.git`.
- **Tools.** Check `dotnet --version` (the standards' `global.json` pins the SDK band: install that SDK if it's missing, or ask the owner to), `git`, `python3`. Docker is needed for the integration tests and `gh` (signed in) only to create the GitHub repository. Report what's missing; don't install system tools without asking.
- **`dotnet` on PATH.** If `command -v dotnet` finds nothing but `/usr/local/share/dotnet/dotnet` exists (macOS), the SDK is installed but not on PATH. Use the full path for this setup, and tell the owner to run `echo /usr/local/share/dotnet | sudo tee /etc/paths.d/dotnet` and open a new terminal (and restart their editor and Claude Code). Without it, the hooks, tasks and tools that call `dotnet` by name fail: the Claude Code Stop hook (`.claude/hooks/verify.sh`) fails with empty errors. Don't run the `sudo` command yourself. Put it in the hand-over too.
- **Git identity.** Check `git config user.name` and `git config user.email`. If either is missing, ask the owner which name and email to commit with (for a public repository, suggest their GitHub noreply address) and set them for this repository only. **Never** take a name or email from anywhere else, such as the account you run under or the environment. If nobody can answer, use `Setup <setup@example.invalid>` for this repository and list it in the hand-over.
- **Templates and workloads** (`dotnet new install`, `dotnet workload install`) change the owner's machine: ask first, and list what you installed.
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

The README's **Get started** table lists the same eight questions and options for the owner to read beforehand; a change to the questions here changes that table too.

**Batch 1: the product**

1. **Product name**: used for namespaces and project names (`<Name>.Api`, `<Name>.Web`). PascalCase, starting with a letter. Also ask for one sentence on what it does and who uses it. If that sentence shows the product will hold sensitive personal data (special categories, children's, health or financial data), say so in `AGENTS.md`'s opening paragraph and add a data protection impact assessment to the owner steps (`platform/security.md#personal-data`).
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
   - **Own apps only** (recommended unless outside clients are planned): the product's own frontends, admin tools, jobs and functions. No versioning; every change stays backward compatible for one release.
   - **External clients too**: partners, mobile apps users don't update at once, public integrations. Versioned URLs (`/v1/...`) and rate limits per client.

**Batch 2: sign-in, data, the first feature and extras**

5. **Sign-in**:
   - **Sign-in now** (recommended for most products): Microsoft Identity Web in the hosts, an authorization policy that every page and endpoint must pass, and tests that check it. The same code works with Microsoft Entra ID (staff) or Entra External ID (customers); which one is chosen when the app is registered, so it isn't asked here.
   - **None yet**: public pages and endpoints; sign-in added later (`platform/security.md`).
6. **Database**:
   - **SQL Server with EF Core** (recommended): a `DbContext`, migrations, and SQL Server in a container locally and in the integration tests.
   - **None yet**: no `DbContext`, migrations or database tests.
7. **First feature**: the entity for one complete example slice (for example "customers": create, list and get, with its endpoint, page, migration and tests at every level), which later work copies. Or **none**: an empty skeleton.

8. **Extras** (multi-select; recommend the first two for a product that matters):
    - **Mutation testing** with Stryker.NET on changed use-case code.
    - **End-to-end tests** with Playwright and axe accessibility checks (the owner installs the browser).
    - **Aspire** for running the apps and database together locally.

The questions are about the solution's structure and tools only. **Don't** ask about or decide hosting, the cloud, infrastructure, network access or deployments: the project's engineers decide those later, with `platform/` and the templates.

Then say in a few lines what you'll create (the projects, the test projects, the files) and wait for the owner's yes.

## 3. Create the solution (new)

1. `git init` if needed, add `.gitignore` (`dotnet new gitignore` plus the README's extra lines) and `.gitattributes`, and make one **initial commit on `main`** with only those files. Everything after it goes on the branch `chore/standards-setup`, so the setup lands as a pull request.
2. Run the README's **Bootstrap a new solution** steps for the chosen shapes, with `Acme` replaced by the product name and `<standards>` by `$standards`:
   - Leave out the projects for shapes that weren't chosen, and their references and packages.
   - Shape A and Shape C: follow the notes after the block.
   - **F4**: create `<Name>.UI` only when two chosen hosts show the same components.
   - **F5**: `dotnet new maui-blazor-web` (`frontend/blazor-architecture.md`); if the MAUI workload is missing, tell the owner and leave F5 out.
   - No Blazor app: the API, its tests and the architecture tests only.
   - **External clients**: add `Asp.Versioning.Http` with versions in the URL, and rate limits per client (`backend/api-design.md`). **Own apps only**: no versioning, and leave `Asp.Versioning.Http` out of `Directory.Packages.props`.
   - No database: leave out EF Core, the migration tooling and Testcontainers; the integration tests use `WebApplicationFactory` only.
   - No end-to-end tests: leave out `<Name>.EndToEndTests`. No mutation testing: remove `dotnet-stryker` from `dotnet-tools.json`.
   - **Aspire**: follow `backend/architecture.md#local-orchestration`.
   - In `Directory.Packages.props`, delete the versions of packages the solution doesn't use.
3. Do the README's **Then** steps, writing the code from the standards, not from memory:
   - `Program.cs` for each host: the API from `backend/codebase-rules.md` and `backend/api-design.md` (ProblemDetails, health checks `/health/live` and `/health/ready`, security headers, OpenAPI with Scalar in development, Azure Monitor only when its connection string is set); the web apps from `frontend/blazor-architecture.md` for their shape, sign-in included, each with the security headers and Content Security Policy that `platform/security.md#security-headers` gives for its shape. These are part of the skeleton, not extras to suggest.
   - Sign-in: configuration with placeholders (`<tenant id>`, `<client id>`) and a comment saying where the values come from; never real values. Without sign-in, leave the authorization fallback policy out and say so in `AGENTS.md`.
   - Test sign-in, when sign-in is chosen and there is a Blazor app or end-to-end tests: the mode from `frontend/testing.md#signing-in-during-end-to-end-tests` in the API and each Blazor app, allowed in the `Ci` and `Development` environments and refused everywhere else, with `"TestSignIn": { "Enabled": true }` in the API's and each web app's `appsettings.Development.json` (F2: `wwwroot/appsettings.Development.json`), and the integration tests from that section (Development with the `X-Test-User` header gets 200, without it 401; Production and Staging refuse to start). This lets the owner run the apps locally before the Entra app registrations exist.
   - The first feature, if chosen, with only the operations described here (list further operations or screens as suggestions, don't build them): entity, configuration, repository, use cases, endpoints or pages, typed client for F1/F2/F3, and tests at every level the standards describe (unit, integration, architecture, bUnit, end to end), all with made-up data. Then the first migration with `dotnet ef migrations add`, never written by hand.
   - The architecture tests from `backend/testing.md#architecture-tests`, adapted to the shape.
   - Delete the template samples (`Class1.cs`, `UnitTest1.cs`, Counter, Weather).
4. **Not in the setup**: `infra/`, the deploy and Terraform workflows, and anything about where the solution is hosted. Leave them to the project's engineers; `AGENTS.md` says hosting isn't decided yet and points to `platform/`.

## 4. Install what keeps agents on the standards

1. **The standards copy**: copy `$standards` into `docs/standards/`, without `.git/`, `.claude-plugin/` and `plugin/`. It's read-only in the project: updates come only through this skill's "Updating".
2. **`AGENTS.md`** from `templates/AGENTS.template.md`: fill in every placeholder (product, shapes, API clients, projects, hosting as "not decided yet", the commit from step 1, commands with the real project names, how to run locally). Remove lines that don't apply (no `infra/`, no migrations, no Stryker); keep the "Which standard to read" table and the "What agents never do" list whole.
3. **Per-project `AGENTS.md`**: a short one in each `src/` project folder that names the project's role in the shape, what it may reference, and the two or three standards files that govern it. Agents read the nearest `AGENTS.md`.
4. **Decision records**: `docs/decisions/0000-template.md` from `templates/adr-template.md`, and `docs/decisions/0001-solution-shape.md` (status Accepted) recording the owner's answers and why each was chosen.
5. **Repository files** from `templates/` (see `templates/README.md`): `ci.yml` (not the deploy or Terraform workflows), `dependabot.yml` (NuGet, the .NET SDK and Actions; not Terraform), `pull_request_template.md`, `CODEOWNERS` (owner's GitHub handle or team if known, else the placeholder, listed in the PR), and the Git hooks in `.githooks/`. Replace `Acme` everywhere and fill in project paths in the workflows.
   - **F2 with the API**: `.vscode/launch.json` and `.vscode/tasks.json` from `templates/vscode/`. Rename `Acme.Admin` to the F2 project and `Acme` to the product, and replace `<api https port>` and `<admin https port>` with the `https` profile's ports in each project's `Properties/launchSettings.json`. Check that `.gitignore` keeps them (`!.vscode/launch.json`, `!.vscode/tasks.json`; `dotnet new gitignore` has both). For F1 and F3 there is no template: their servers start from the C# Dev Kit or a `coreclr` launch with the `https` profile (`templates/README.md#vs-code-and-f2`), so add none unless the owner asks.
6. **Agents**: install both, whichever the owner uses today; the files are small and teams change agents.
   - Claude Code: `CLAUDE.md` from `templates/CLAUDE.template.md`, `.claude/hooks/verify.sh` (executable), and the review skill in `.claude/skills/standards-review/SKILL.md`. `.claude/settings.json` comes last (step 9).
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
       "product": "<Name>", "backend": "B", "frontends": ["F1"], "apiClients": "own",
       "signIn": "now", "database": "sql-server",
       "extras": ["mutation", "end-to-end"]
     }
   }
   ```

9. **Last: `.claude/settings.json`** from `templates/claude/settings.json`. Claude Code asks the owner before writing this file; say what it is when it asks. If it's refused, put the `cp` command in the hand-over. Install it only after every file above is written and the Git hooks are on: from then on its rules ask before any edit to a protected path (`AGENTS.md`, `.github/`, `.githooks/`, `docs/standards/`, the build files) and deny changing `core.hooksPath`, which applies to you too. If you must change a protected file after this, say so and expect the owner to approve it.

## 5. Prove it works

Run each and fix the setup, never the check, until it passes:

- `dotnet format <Name>.slnx --verify-no-changes`, `dotnet build <Name>.slnx` (0 warnings: warnings are errors) and `dotnet test <Name>.slnx` with Docker running. If Docker isn't running, run everything but the integration tests and say so.
- If a database was chosen: `dotnet ef migrations has-pending-model-changes` reports none.
- `bash -n` on every hook and script; `python3 -m json.tool` on every JSON file; parse every workflow as YAML.
- Run `.claude/hooks/verify.sh` with `{"stop_hook_active": false}` on stdin; it exits 0.
- The Git hooks: `.githooks/pre-commit` exits 1 on `main` and 0 on the setup branch.
- Search the project for leftover `Acme`, `<placeholders>` written in words, and real-looking secrets. Format examples inside code blocks (`<sha>`, `<Name>`) stay.

## 6. Commit, then hand over

Commit on `chore/standards-setup` in a few readable commits (solution skeleton; code and tests; repository files and guardrails; standards copy), with messages in the imperative. Then ask the owner whether to create a GitHub repository for it now: **private**, **public**, or **not yet**, and its name. Only on a yes, create it and push (`gh repo create <name> --<private|public> --source . --push`) and open the pull request; otherwise give the same content as the hand-over in your reply. The pull request has:

- the choices and the standards commit;
- what was created, and every guess the owner should confirm;
- the checks run and their results, and what couldn't be checked;
- the **owner setup** steps, only those that apply:
  - fill in the sign-in placeholders: register the apps in Entra (`frontend/blazor-architecture.md`, `platform/security.md`), values in user-secrets locally;
  - set the local connection string in user-secrets and start SQL Server (or Aspire);
  - `pwsh tests/<Name>.EndToEndTests/bin/Debug/net11.0/playwright.ps1 install chromium` for the end-to-end tests;
  - protect `main` with a ruleset and turn on secret scanning (`platform/git-and-pull-requests.md#protecting-main`);
  - when the engineers choose hosting: `platform/infrastructure-terraform.md`, `platform/ci-cd-github-actions.md` and the deploy and Terraform templates;
  - Codex users: choose its sandbox and approval settings to match `platform/ai-agents.md#guardrails`;
  - every clone: `git config core.hooksPath .githooks` and `dotnet tool restore`;
  - if the tools check found `dotnet` only in `/usr/local/share/dotnet`: `echo /usr/local/share/dotnet | sudo tee /etc/paths.d/dotnet`, then restart the terminal, the editor and Claude Code; until then the Claude Stop hook fails with empty errors;
  - with test sign-in: the apps sign in locally as a made-up user; to use Entra ID instead, fill in the placeholders and set `TestSignIn:Enabled` to `false` in both `appsettings.Development.json` files without committing it;
  - F2 in VS Code: Run and Debug > "API and Web" (F5), or Run > Run Without Debugging (⌃F5); not right-click > Debug on the WebAssembly project, which fails. Known limits: breakpoints in the WebAssembly app don't stop, the `wait: web` task needs a POSIX shell and `curl`, and the browser entry needs Chrome.

End by telling the owner where the solution is, the PR link if there is one, and the first thing to try: ask an agent for a small change and watch it read `AGENTS.md`, follow the standards and run the review skill before the pull request.

If the owner also uses the agentic SDLC kit (https://github.com/aliiftikhar/agentic-dotnet-sdlc), it goes on after this setup is merged; it merges its own `AGENTS.md`, hooks and CI into the files this setup created.

## Adopting an existing solution

Don't restructure working code. Bring the guidance and the checks in, and list the gaps.

1. Get the standards (step 1). Read the solution: projects, references, packages, test projects, `.editorconfig`, `Directory.*.props`, `AGENTS.md`/`CLAUDE.md`, workflows.
2. Ask only what the code doesn't answer: which backend and frontend shapes it is closest to (or is growing into), and whether to bring in the strict build settings now or in stages.
3. On a branch `chore/adopt-standards`, add the standards copy, `AGENTS.md` (merged into any existing one: keep the owner's rules, and where they conflict with the standards, keep the owner's and record it), the per-project `AGENTS.md` files, the review skill, the agent guardrails and Git hooks, `.dotnet-standards.json` with `"mode": "adopt"`, and an ADR for each place the solution knowingly differs. As for a new solution, `.claude/settings.json` goes in last (step 4.9).
4. Build settings: add the templates' `.editorconfig` and `Directory.Build.props` only if the owner chose "now". Run the build; if analyzers or warnings-as-errors fail it, show the owner the counts by rule and ask: fix them in this branch, or keep the stricter rules at `suggestion` severity and raise them one rule at a time in later pull requests (record which in the ADR).
5. Write `docs/standards-gaps.md`: what differs from the standards (structure, error handling, tests, security, CI), most important first, each with the standards file it comes from. Don't fix these here unless the owner asks; each becomes its own change.
6. Prove (step 5) and hand over (step 6) as for a new solution.

## Updating

When `.dotnet-standards.json` exists:

1. Get the standards at the latest `main` (or the tag the owner names). Show the owner `git -C "$standards" log --oneline <recorded commit>..HEAD`: what changed since the project's copy.
2. On a branch `chore/update-standards`, replace `docs/standards/` with the new copy and update `commit` and `installed` in `.dotnet-standards.json`.
3. For each template the project uses (`.editorconfig`, `Directory.*.props`, `global.json`, `dotnet-tools.json`, workflows, hooks, `.claude/settings.json`, the review skill, `.vscode/launch.json` and `tasks.json`), compare the old and new template (`git -C "$standards" diff <recorded commit> HEAD -- templates/`) and apply the changes to the project's file, keeping the project's own edits. List anything you couldn't apply cleanly.
4. Version changes (SDK, packages, actions): apply them as the standards' "Versions" table says, then build and test. Ask the owner before taking a major version.
5. Rules that changed: find code that now breaks a **Do**/**Never** rule and list it in the PR; fix it only if the owner asks.
6. Prove (step 5) and open the PR as in step 6, with what the update changed.
