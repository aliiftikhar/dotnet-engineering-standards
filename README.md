# Engineering standards

Standards for .NET backends (ASP.NET Core APIs) and Blazor frontends: mid-sized applications that start small, matter to the business, and keep growing. People read them before starting or reviewing work; coding agents (Claude Code, Codex and others) read them before generating a solution or changing one.

They are opinionated on purpose. Each rule says what to do and, where it isn't obvious, why, with a link to the source. Sources are Microsoft's own documentation first, then recognised practitioners and organisations (OWASP, HashiCorp, Google Cloud, GitHub, the authors of the libraries used).

## Get started

Use the standards as a starter kit: a setup skill asks how you want the solution built, builds it to these standards with tests, and installs what keeps coding agents following them afterwards.

**You need:** git, the .NET SDK in [`templates/global.json`](templates/global.json), Python 3, Docker (for the integration tests), and Claude Code or Codex (signed in). The GitHub CLI (`gh`, signed in) only if you want the agent to create the GitHub repository.

**1. Install the setup skill (once per machine).**
In Claude Code:

```
/plugin marketplace add aliiftikhar/dotnet-engineering-standards
/plugin install dotnet-standards@dotnet-engineering-standards
```

For Codex, or another agent that reads Agent Skills:

```bash
npx skills add aliiftikhar/dotnet-engineering-standards --skill dotnet-standards-setup
```

**2. Open the agent in an empty folder** named for the product (or in an existing .NET repository, see below), and say:

> Set up a new .NET solution with the engineering standards.

**3. Answer its questions.** It asks these in four batches, recommends an answer for each (marked ✓ here) and says why for your project. Questions marked *several* take more than one answer. The backend is always an HTTP API.

| # | Question | Option 1 | Option 2 | Option 3 | Option 4 |
|---|----------|----------|----------|----------|----------|
| 1 | **Product name**, and one sentence on what it does and who uses it | Your answer, in PascalCase starting with a letter (`Orders` gives `Orders.Api`, `Orders.Web`) | | | |
| 2 | **Backend shape** | **A. One project**: `<Name>.Api` with `Api/`, `Application/` and `Infrastructure/` folders. A new product, one team, one host | ✓ **B. Three projects**: `<Name>.Api`, `<Name>.Application`, `<Name>.Infrastructure`. More than one host, or a team of more than three or four | **C. Four projects**: B plus `<Name>.Domain`. A rich domain model that several applications share | |
| 3 | **Blazor apps** (*several*; none means an API only) | ✓ **F1. Blazor Server**: the UI runs on the server over a SignalR connection. Signed-in business apps | **F2. WebAssembly, standalone**: static files that call the API with tokens from the browser. Admin and internal tools | **F3. Auto, with its own server in front of the API**: renders on the server, then runs in the browser. Public apps with many users or unreliable networks | **F5. MAUI Blazor Hybrid**: a native store app (needs the MAUI workload) |
| 4 | **API clients** | ✓ **Own apps only**: your frontends, admin tools, jobs and functions. No versioning; changes stay backward compatible for one release | **External clients too**: partners, mobile apps users don't update at once, public integrations. Versioned URLs, published OpenAPI, rate limits per client | | |
| 5 | **API network access** | **Restricted to your network**: only your own servers in Azure reach the API. Recommended when every caller runs on a server (F1, F3, jobs) | **Open to the internet**: every request still needs sign-in. Needed when browsers or devices call the API (F2, F5) or external clients do | | |
| 6 | **Sign-in** | ✓ **Microsoft Entra ID**: the organisation's own accounts. Staff and business users | **Microsoft Entra External ID**: customers sign up with email or social accounts | **None yet**: public pages; sign-in added later | |
| 7 | **Database** | ✓ **Azure SQL with EF Core**: SQL Server in a container locally and in tests | **None yet**: no `DbContext`, migrations or database tests | | |
| 8 | **Personal data** it holds | **None** | **Ordinary**: names, emails, addresses | **Sensitive**: special categories, children's, health or financial data. Adds a data protection impact assessment to the owner steps | |
| 9 | **First feature**: one complete example slice for later work to copy | **An entity you name** (for example "customers"): create, list and get, with endpoint, page, migration and tests at every level | **None**: an empty skeleton | | |
| 10 | **Hosting and infrastructure** | ✓ **Azure App Service with Terraform**: `infra/` for test and production, and the deploy workflows | **Azure, infrastructure later**: CI now, deploys and `infra/` later | **Not Azure, or decide later**: CI only | |
| 11 | **GitHub** | **Create a private repository** and push | **Create a public repository** and push | **Stay local** for now | |
| 12 | **Agents** that will work on it | **Claude Code**: `CLAUDE.md`, permission rules and the Stop hook | **Codex**: `AGENTS.md` and the review skill; the Git hooks and CI guard it | **Both** | |
| 13 | **Extras** (*several*) | ✓ **Mutation testing**: Stryker.NET on changed use-case code | ✓ **End-to-end tests**: Playwright with axe accessibility checks (you install the browser) | **Aspire**: runs the apps and database together locally | |

The shared component library (**F4**) isn't a question: it's added when two of your Blazor apps show the same components. Every project gets `AGENTS.md`, the Git hooks, CI and the `standards-review` skill. Blazor Server calling the use cases without an API (F1a) is described in the standards but not offered by the setup.

It shows what it will create and waits for your yes.

**4. Let it build.** It makes one initial commit on `main`, then works on a `chore/standards-setup` branch: creates the projects, writes `Program.cs` and the first feature with tests at every level, adds the CI and deploy workflows and `infra/` you chose, copies these standards into `docs/standards/`, writes `AGENTS.md`, and runs format, build and every test until they pass.

**5. Review and merge the setup pull request**, or the branch if you kept it local. Then do the owner-only steps it lists: register the apps in Entra, set user-secrets, protect `main`, and the one-time Azure setup for deploys.

**6. Work as usual.** Ask an agent for a change. It reads `AGENTS.md` and the standards files for the area it changes, the analyzers and architecture tests catch what breaks the rules, Claude Code's hook builds and tests before it finishes, and it runs the `standards-review` skill before opening the pull request. You review and merge.

**An existing solution:** open the agent in its repository and say *"Adopt the engineering standards in this repo."* It doesn't restructure your code: it adds the standards, `AGENTS.md`, the checks and the guardrails, asks whether to bring in the strict build settings now or one rule at a time, and lists the gaps in `docs/standards-gaps.md`.

**Later:** say *"Update the engineering standards"* to move the project to a newer version of them, as a pull request.

**Other developers on the team** don't need the skill: after cloning, they run `git config core.hooksPath .githooks` and `dotnet tool restore`. Their agents follow `AGENTS.md`.

**With the [agentic SDLC kit](https://github.com/aliiftikhar/agentic-dotnet-sdlc):** set up the standards first, merge, then install the kit; it merges its own instructions, hooks and CI into these.

The setup's instructions are in [plugin/skills/dotnet-standards-setup/SKILL.md](plugin/skills/dotnet-standards-setup/SKILL.md); without an agent, follow "Bootstrap a new solution" below by hand.

## How to read a rule

| Word | Meaning |
|------|---------|
| **Do** / **Never** | A rule. Breaking it needs a recorded decision (an ADR, see [principles](principles.md#record-decisions)). |
| **Prefer** / **Avoid** | The default. Depart from it when there's a reason, and give the reason in the pull request. |
| **Consider** | Worth weighing; no default either way. |

A project's own `AGENTS.md` and decision records win over these files for that project. These files win over tool and framework defaults.

## Files

| File | Covers |
|------|--------|
| [principles.md](principles.md) | How to choose: simplicity first, growth triggers, decisions, tests |
| [csharp-style.md](csharp-style.md) | Naming (types, methods, variables, constants, fields, files), formatting, language features, async, nullability, comments |
| [backend/architecture.md](backend/architecture.md) | Backend shapes A to C, layers and dependency rules, project structure, the mediator, growing from one project to three, other hosts |
| [backend/codebase-rules.md](backend/codebase-rules.md) | Use cases, handlers, results and errors, repositories, services, endpoints, DI, configuration, time, background work, outbound HTTP, caching |
| [backend/api-design.md](backend/api-design.md) | URLs, methods, status codes, ProblemDetails, validation, JSON, paging, idempotency, concurrency, versioning, OpenAPI |
| [backend/data-access-ef-core.md](backend/data-access-ef-core.md) | DbContext, entity configuration, keys, queries, saving, transactions, concurrency, migrations, Azure SQL |
| [backend/testing.md](backend/testing.md) | Unit, integration, architecture and mutation tests; bug-fix tests |
| [frontend/blazor-architecture.md](frontend/blazor-architecture.md) | Blazor shapes F1 to F5, render modes, project structure, sign-in for each shape, calling the API, state |
| [frontend/blazor-codebase-rules.md](frontend/blazor-codebase-rules.md) | Components, parameters, lifecycle, events, forms, JavaScript interop, styling, accessibility, performance, errors |
| [frontend/testing.md](frontend/testing.md) | bUnit component tests, Playwright end-to-end and accessibility tests |
| [platform/security.md](platform/security.md) | Identity, authorization, secrets, headers, CORS, CSRF, rate limits, personal data, OWASP API Top 10 |
| [platform/observability.md](platform/observability.md) | Logging, OpenTelemetry, health checks, alerts, runbooks |
| [platform/linting-and-analyzers.md](platform/linting-and-analyzers.md) | `.editorconfig`, analyzers, warnings as errors, `dotnet format`, suppressions |
| [platform/dependencies.md](platform/dependencies.md) | Central package management, choosing packages, licences, updates, vulnerabilities |
| [platform/ci-cd-github-actions.md](platform/ci-cd-github-actions.md) | CI, workflow hardening, OIDC to Azure, environments, deploy order, migrations in deployments |
| [platform/infrastructure-terraform.md](platform/infrastructure-terraform.md) | Terraform layout, state, naming, azurerm 5, secure Azure defaults, checks, cost, backups |
| [platform/git-and-pull-requests.md](platform/git-and-pull-requests.md) | Branches, commits, pull requests, reviews, protected paths |
| [platform/ai-agents.md](platform/ai-agents.md) | `AGENTS.md`, guardrails for coding agents, the bootstrap prompt |
| [templates/](templates/README.md) | Files to copy into a new repository |
| [plugin/](plugin/skills/dotnet-standards-setup/SKILL.md) | The setup skill (Claude Code plugin and Agent Skill) |

## Choose the shapes

Pick one backend shape and the frontend shapes the product needs. Start with the smallest that fits: each file says when to move up, and the folder layout makes moving up mechanical.

### Backend

| Shape | Projects | Use when | Move up when |
|-------|----------|----------|--------------|
| **A. One project** | `Acme.Api`, with folders `Domain/`, `UseCases/`, `Infrastructure/`, `Endpoints/` | A new product with one team and one host | A second host (Functions, a worker) needs the use cases or the database code, or the architecture tests keep catching boundary breaks |
| **B. Three projects** (default for products expected to grow) | `Acme.Api`, `Acme.Application`, `Acme.Infrastructure` | More than one host, or a team larger than three or four | The domain model has rules that several applications share |
| **C. Four projects** | Shape B plus `Acme.Domain` | A rich domain model shared by several applications | |

Details: [backend/architecture.md](backend/architecture.md#shapes).

### Frontend

| Shape | What it is | Use when |
|-------|-----------|----------|
| **F1. Blazor Web App, Interactive Server** | The UI runs on the server and updates the browser over a SignalR connection | Signed-in business apps used on reliable networks. The default. |
| **F1a. F1 calling use cases in process** | The same server app, calling the backend's use cases directly instead of over HTTP | Blazor Server is the only client of the backend |
| **F2. Blazor WebAssembly, standalone** | Static files; the app runs in the browser and calls the API with tokens | Admin and internal tools hosted as a static site |
| **F3. Blazor Web App, Auto or WebAssembly, with a `.Client` project** | The server renders first, then components run in the browser | Public apps with many users, where a server connection per user costs too much |
| **F4. Razor class library** | Components shared by several hosts | Two or more frontends share UI |
| **F5. .NET MAUI Blazor Hybrid** | A native app that hosts F4's components | A store app is needed and its UI can be shared with the web |

Details: [frontend/blazor-architecture.md](frontend/blazor-architecture.md#choose-a-shape).

## Bootstrap a new solution

These commands were run with the .NET 11.0.101 SDK; the result built with the templates' warnings-as-errors settings and its tests passed. Replace `Acme` with the product name. Names must start with a letter (a name like `24Seven` becomes the namespace `_24Seven`).

```bash
# 1. Repository files
mkdir Acme && cd Acme && git init
cp <standards>/templates/{.editorconfig,Directory.Build.props,Directory.Packages.props,global.json,dotnet-tools.json} .
dotnet new gitignore
printf '\n.env\n*.local.json\n.terraform/\n*.tfstate*\ntfplan\npublish/\nTestResults/\n' >> .gitignore
printf '* text=auto eol=lf\n*.png binary\n*.jpg binary\n*.ico binary\n*.woff2 binary\n' > .gitattributes
dotnet new sln -n Acme                                    # writes Acme.slnx

# 2. Backend, Shape B (Shape A: see the notes after this block)
dotnet new webapi   -n Acme.Api            -o src/Acme.Api
dotnet new classlib -n Acme.Application    -o src/Acme.Application
dotnet new classlib -n Acme.Infrastructure -o src/Acme.Infrastructure
dotnet new nunit    -n Acme.Application.UnitTests -o tests/Acme.Application.UnitTests
dotnet new nunit    -n Acme.Api.IntegrationTests  -o tests/Acme.Api.IntegrationTests
dotnet new nunit    -n Acme.ArchitectureTests     -o tests/Acme.ArchitectureTests

# 3. Frontends and their tests: only the shapes you chose
dotnet new blazor        -n Acme.Web    -o src/Acme.Web --interactivity Server --all-interactive   # F1
dotnet new blazorwasm    -n Acme.Admin  -o src/Acme.Admin --auth SingleOrg                        # F2, with MSAL sign-in
dotnet new blazor        -n Acme.Portal -o src/Acme.Portal --interactivity Auto                   # F3: Acme.Portal + Acme.Portal.Client
dotnet new razorclasslib -n Acme.UI     -o src/Acme.UI                                            # F4
dotnet new nunit         -n Acme.Web.Tests     -o tests/Acme.Web.Tests                            # bUnit tests
dotnet new nunit         -n Acme.EndToEndTests -o tests/Acme.EndToEndTests                        # Playwright tests

# 4. The templates write package versions (error NU1008 under central package management) and
#    Nullable/ImplicitUsings, which Directory.Build.props already sets. Remove both.
python3 - <<'EOF'
import pathlib, re
for p in pathlib.Path('.').rglob('*.csproj'):
    s = p.read_text(encoding='utf-8-sig')
    s = re.sub(r'(<PackageReference Include="[^"]+")\s+Version="[^"]+"', r'\1', s)
    s = re.sub(r'\s*<(Nullable|ImplicitUsings)>enable</\1>', '', s)
    p.write_text(s, encoding='utf-8')
EOF

# 5. Remove the template samples that fail the analyzers, and start the API from an empty host
rm -f src/Acme.UI/Component1.razor src/Acme.UI/Component1.razor.css src/Acme.UI/ExampleJsInterop.cs \
  src/Acme.UI/wwwroot/background.png src/Acme.UI/wwwroot/exampleJsInterop.js
cat > src/Acme.Api/Program.cs <<'EOF'
var builder = WebApplication.CreateBuilder(args);
builder.Services.AddOpenApi();

var app = builder.Build();
if (app.Environment.IsDevelopment())
{
    app.MapOpenApi();
}

app.UseHttpsRedirection();
app.Run();
EOF

# 6. Add the projects to the solution one at a time (adding several at once fails on SDK 11.0.101)
for project in $(find src tests -name '*.csproj' | sort); do
  dotnet sln add --include-references false "$project"
done

# 7. References follow the dependency rule (backend/architecture.md#dependency-rule)
dotnet add src/Acme.Infrastructure reference src/Acme.Application
dotnet add src/Acme.Api reference src/Acme.Application src/Acme.Infrastructure
dotnet add tests/Acme.Application.UnitTests reference src/Acme.Application
dotnet add tests/Acme.Api.IntegrationTests reference src/Acme.Api
dotnet add tests/Acme.ArchitectureTests reference src/Acme.Api
dotnet add src/Acme.Web reference src/Acme.UI                                     # F4 shared by F1,
dotnet add src/Acme.Admin reference src/Acme.UI                                   # F2
dotnet add src/Acme.Portal/Acme.Portal.Client reference src/Acme.UI               # and F3
dotnet add tests/Acme.Web.Tests reference src/Acme.Web

# 8. Packages: versions come from Directory.Packages.props
dotnet add src/Acme.Application package Mediator.Abstractions
dotnet add src/Acme.Api package Mediator.Abstractions
dotnet add src/Acme.Api package Mediator.SourceGenerator
dotnet add src/Acme.Api package Microsoft.AspNetCore.Authentication.JwtBearer
dotnet add src/Acme.Api package Microsoft.EntityFrameworkCore.Design
dotnet add src/Acme.Api package Microsoft.Extensions.Diagnostics.HealthChecks.EntityFrameworkCore
dotnet add src/Acme.Api package Microsoft.Extensions.Caching.Hybrid
dotnet add src/Acme.Api package Azure.Monitor.OpenTelemetry.AspNetCore
dotnet add src/Acme.Api package Scalar.AspNetCore
dotnet add src/Acme.Infrastructure package Microsoft.EntityFrameworkCore.SqlServer
dotnet add src/Acme.Infrastructure package Microsoft.Extensions.Http.Resilience
dotnet add src/Acme.Web package Microsoft.Identity.Web                                          # F1
dotnet add src/Acme.Web package Microsoft.Extensions.Http.Resilience
dotnet add src/Acme.Web package Microsoft.Extensions.Caching.SqlServer
dotnet add src/Acme.Web package Azure.Identity
dotnet add src/Acme.Web package Azure.Extensions.AspNetCore.DataProtection.Blobs
dotnet add src/Acme.Web package Azure.Extensions.AspNetCore.DataProtection.Keys
dotnet add src/Acme.Web package Azure.Monitor.OpenTelemetry.AspNetCore
dotnet add src/Acme.Admin package Microsoft.Extensions.Http                                     # F2 (the template added MSAL)
dotnet add src/Acme.Portal/Acme.Portal package Microsoft.Identity.Web                           # F3
dotnet add src/Acme.Portal/Acme.Portal package Yarp.ReverseProxy
dotnet add src/Acme.Portal/Acme.Portal.Client package Microsoft.AspNetCore.Components.WebAssembly.Authentication
dotnet add src/Acme.Portal/Acme.Portal.Client package Microsoft.Extensions.Http
dotnet add tests/Acme.Application.UnitTests package Moq
dotnet add tests/Acme.Application.UnitTests package Microsoft.Extensions.TimeProvider.Testing
dotnet add tests/Acme.Api.IntegrationTests package Microsoft.AspNetCore.Mvc.Testing
dotnet add tests/Acme.Api.IntegrationTests package Testcontainers.MsSql
dotnet add tests/Acme.ArchitectureTests package NetArchTest.Rules
dotnet add tests/Acme.Web.Tests package bunit
dotnet add tests/Acme.EndToEndTests package Microsoft.Playwright.NUnit
dotnet add tests/Acme.EndToEndTests package Deque.AxeCore.Playwright
dotnet tool restore

# 9. Fix the templates' formatting (byte-order marks, an unused using), then build and test
dotnet format Acme.slnx
dotnet build Acme.slnx
dotnet test Acme.slnx
```

**Shape A** changes three steps. In step 2, create only `Acme.Api` and the three test projects, and add `<RootNamespace>Acme</RootNamespace>` to `Acme.Api.csproj`, so its `Api/`, `Application/` and `Infrastructure/` folders give the same namespaces as Shape B's projects ([architecture](backend/architecture.md#shape-a-one-project)). In step 7, the three test projects reference `src/Acme.Api`. In step 8, the packages listed for `Acme.Application` and `Acme.Infrastructure` go to `Acme.Api`.

**F1a** (Blazor Server calling the use cases, no API) uses Shape B without `Acme.Api`: `Acme.Web` references `Acme.Application` and `Acme.Infrastructure` and takes the API's packages for Mediator, EF Core Design, the EF Core health check and Azure Monitor; the integration test project is `Acme.Web.IntegrationTests`, and it and the architecture tests reference `src/Acme.Web` ([F1a](frontend/blazor-architecture.md#f1a-calling-use-cases-in-process)).

**Shape C** adds two lines to Shape B: in step 2, `dotnet new classlib -n Acme.Domain -o src/Acme.Domain`, and in step 7, `dotnet add src/Acme.Application reference src/Acme.Domain`. The domain project takes no packages and no other references ([architecture](backend/architecture.md#shape-c-four-projects)).

Then:

1. Shape B: add `<FrameworkReference Include="Microsoft.AspNetCore.App" />` to `Acme.Infrastructure.csproj`, so options validation, `IHttpClientFactory` and health checks come from the shared framework rather than packages.
2. Delete the remaining template samples (`Class1.cs`, `UnitTest1.cs`, the Counter and Weather pages) as you write the real code.
3. Write `Program.cs`, the first use case, its endpoint and its tests from [backend/codebase-rules.md](backend/codebase-rules.md) and [backend/testing.md](backend/testing.md); the frontend's `Program.cs` from [frontend/blazor-architecture.md](frontend/blazor-architecture.md).
4. Create the first migration ([data-access-ef-core.md](backend/data-access-ef-core.md#migrations)).
5. Copy the GitHub templates, write `AGENTS.md` and `CLAUDE.md`, and add the agent guardrails and Git hooks ([templates](templates/README.md), [AI agents](platform/ai-agents.md#guardrails)). Turn the hooks on with `git config core.hooksPath .githooks`.
6. Install Playwright's browser for the end-to-end tests ([frontend testing](frontend/testing.md#end-to-end-tests-with-playwright)).
7. Write the infrastructure and do the one-time Azure and GitHub setup ([Terraform](platform/infrastructure-terraform.md#bootstrap)).
8. Run `dotnet format Acme.slnx`, then `dotnet build Acme.slnx` and `dotnet test Acme.slnx` (Docker must be running for the integration tests).

## Versions

The one place in these standards where versions are listed. Checked on 2026-12-19.

| Component | Version | Notes |
|-----------|---------|-------|
| .NET SDK and runtime | SDK 11.0.101, runtime 11.0 | .NET 11 is a standard-term release, supported until 14 November 2028, the same day as .NET 10 (LTS). Plan the move to .NET 12 (LTS, November 2027) within six months of its release. |
| C# | 15 | |
| ASP.NET Core, EF Core, Blazor packages | 11.0.1 | |
| Microsoft.Extensions.Http.Resilience, Caching.Hybrid, TimeProvider.Testing | 11.1.0 | |
| Mediator (martinothamar) | 3.0.2 | MIT, source-generated |
| Microsoft.Identity.Web | 4.19.0 | |
| Azure.Monitor.OpenTelemetry.AspNetCore | 1.6.0 | |
| Azure.Identity | 1.21.0 | |
| Yarp.ReverseProxy | 2.3.0 | F3 only |
| Scalar.AspNetCore | 3.6.0 | Development only |
| Asp.Versioning.Http | 10.2.3 | Only for APIs with external clients |
| NUnit, NUnit3TestAdapter, NUnit.Analyzers | 5.0.0, 6.4.0, 4.16.0 | |
| Moq | 4.21.0 | |
| bUnit | 2.15.2 | |
| Testcontainers.MsSql | 4.17.0 | |
| Microsoft.Playwright.NUnit, Deque.AxeCore.Playwright | 1.66.1, 4.14.0 | |
| NetArchTest.Rules | 1.3.2 | |
| Stryker.NET (`dotnet-stryker`) | 5.2.0 | |
| `dotnet-ef` | 11.0.1 | |
| Aspire | 17.0.2 | Optional, for local orchestration |
| SQL Server | 2025 (compatibility level 170) | Azure SQL Database in Azure |
| Terraform | 1.17.3 | |
| azurerm provider, azapi provider | 5.16.0, 2.14.0 | |
| TFLint, azurerm ruleset | 0.66.0, 0.33.0 | |
| GitHub Actions | see [the pins table](platform/ci-cd-github-actions.md#action-pins) | Pinned by commit SHA |

## Keeping these standards current

- Update the versions table each quarter, and when a new .NET ships each November. Change the templates in the same pull request.
- One change per pull request, with the reason and a link to the source.
- When a project finds a rule that doesn't work, it records an ADR and raises a change here, so the next project starts from the better rule.
