# Dependencies

How packages and tools are chosen, versioned, updated and checked. The templates are [Directory.Packages.props](../templates/Directory.Packages.props), [dependabot.yml](../templates/github/dependabot.yml), [dotnet-tools.json](../templates/dotnet-tools.json) and [global.json](../templates/global.json).

Sources: NuGet's documentation on [central package management](https://learn.microsoft.com/nuget/consume-packages/central-package-management), [auditing packages](https://learn.microsoft.com/nuget/concepts/auditing-packages), [package source mapping](https://learn.microsoft.com/nuget/consume-packages/package-source-mapping) and [ID prefix reservation](https://learn.microsoft.com/nuget/nuget-org/id-prefix-reservation); GitHub's [Dependabot options](https://docs.github.com/code-security/reference/supply-chain-security/dependabot-options-reference); the OpenSSF [guide to evaluating open source software](https://best.openssf.org/Concise-Guide-for-Evaluating-Open-Source-Software) and [Scorecard](https://scorecard.dev/); and the [.NET support policy](https://dotnet.microsoft.com/platform/support/policy/dotnet-core).

## Principles

- **Every package is code we ship but didn't write.** It must earn its place, and someone must keep it updated.
- **The framework first.** .NET and ASP.NET Core cover JSON, HTTP clients with resilience, validation, caching, time, logging, OpenAPI and authentication. Use a package when it does something the framework doesn't, or something we shouldn't write ourselves (security protocols, file formats).
- **Every version is pinned and reviewed.** Updates arrive as small, regular pull requests, never as a surprise in a build.

## Choosing a package

Before adding a package, answer these in the pull request:

| Question | What to look for |
|----------|------------------|
| Do we need it? | The framework can't do it, and our own version would be more than a few dozen lines |
| Licence | MIT, Apache 2.0 and BSD are fine. MPL and LGPL: check with the owner. GPL, AGPL, "source available" or commercial: only with the owner's approval and, if needed, a paid licence |
| Maintenance | A release in the last year, issues answered, more than one maintainer, support for the current .NET |
| Trust | Wide use, a reserved ID prefix or a known publisher on nuget.org, a linked source repository, a security policy; an [OpenSSF Scorecard](https://scorecard.dev/) result if there is one |
| Security | No open advisories, and past ones fixed quickly |
| Weight | What it brings with it (`dotnet nuget why`), and whether it works trimmed in WebAssembly if it runs in the browser |
| Exit | How hard it would be to replace. Keep a deep dependency (payments, email) behind our own interface in Infrastructure |

- **Do** check the licence again at every major version. Licences change: MediatR from version 13, AutoMapper from 15 and FluentAssertions from 8 need paid licences for many commercial uses, and Moq 4.20.0 briefly shipped code that read developers' Git email addresses during builds. The [backend architecture](../backend/architecture.md) and [testing](../backend/testing.md) docs name the free choices.
- **Do** get the owner's approval to add a package, or to move one to a new major version. `CODEOWNERS` puts `Directory.Packages.props` under the maintainers, and agents are told to ask ([AI agents](ai-agents.md#guardrails)).
- **Don't** add a package for a few lines of code, or two packages that do the same job (one mocking library, one assertion style per solution).

## Central package management

Every version lives in `Directory.Packages.props` at the repository root, and project files name packages without versions:

```xml
<!-- Directory.Packages.props -->
<PropertyGroup>
  <ManagePackageVersionsCentrally>true</ManagePackageVersionsCentrally>
  <CentralPackageTransitivePinningEnabled>true</CentralPackageTransitivePinningEnabled>
</PropertyGroup>
<ItemGroup Label="Data access and outbound HTTP">
  <PackageVersion Include="Microsoft.EntityFrameworkCore.SqlServer" Version="11.0.1" />
</ItemGroup>
```

```xml
<!-- src/Acme.Infrastructure/Acme.Infrastructure.csproj -->
<PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" />
```

- **Do** add packages with `dotnet add <project> package <id>`; with central management on, it writes the version into `Directory.Packages.props`.
- **Do** group the versions by purpose with `Label`s, as the template does, and delete the template's entries the solution doesn't use.
- **Do** use exact versions. **Never** use floating versions (`11.*`) or ranges, and **don't** use `VersionOverride` in a project.
- **Do** keep transitive pinning on: a version in `Directory.Packages.props` then also applies when another package brings it in. That is how a security fix is pinned ([below](#vulnerabilities)).
- **Don't** reference packages the shared framework already provides. Since .NET 10 the SDK drops them, and a direct reference to one gives NU1510, which fails the build here. Delete the reference.

## The SDK and tools

- `global.json` pins the SDK's major version and lets feature bands and patches roll forward (`"rollForward": "latestFeature"`), so every machine and CI build with the same compiler and analyzers.
- `dotnet-tools.json` at the repository root pins the command-line tools (`dotnet-ef`, `dotnet-stryker`); `dotnet tool restore` installs them. **Don't** install project tools globally.
- **Do** stay on a supported .NET release. Check the end of support on the [.NET support policy](https://dotnet.microsoft.com/platform/support/policy/dotnet-core) and plan each major upgrade as a change of its own, with Microsoft's breaking-changes list for that release.

## Updates

Dependabot opens the update pull requests ([template](../templates/github/dependabot.yml)):

- Weekly, for NuGet packages, the .NET SDK, GitHub Actions and Terraform providers.
- **Grouped** (Microsoft and Azure packages together, test packages together, all actions together), so a week's updates are a few pull requests, not dozens.
- With a **7-day cooldown**: a new release is proposed after a week, so a broken or compromised release is usually caught by others first. Security updates are not delayed.

Rules:

- **Do** merge the update pull requests every week, once CI passes. Updates that pile up turn into a risky big-bang upgrade.
- **Do** read the release notes of a major version before merging it, and treat it as a change of its own if it needs code changes.
- **Do** turn on the dependency graph, Dependabot alerts and Dependabot security updates in the repository's settings.

## Vulnerabilities

- NuGet checks every package, direct and transitive, against known advisories on every restore; high and critical advisories fail the build ([linting](linting-and-analyzers.md#package-advisories)). CI also prints the full list with `dotnet package list --vulnerable --include-transitive`.
- **Do** fix a high or critical advisory within days, and a low or moderate one with the next weekly update.
- **Do** fix it by updating the package that brings the vulnerable one. When that package has no fixed release yet, pin the fixed version in `Directory.Packages.props`, with a comment naming who brings it, and delete the pin when the parents catch up. The template has a real one:

```xml
<ItemGroup Label="Transitive pins (security fixes: delete each one when its parent package catches up)">
  <!-- NU1903: Microsoft.IdentityModel.Tokens, which SqlClient (EF Core, the SQL Server cache), JwtBearer and
       Microsoft.Identity.Web bring, asks for Microsoft.Bcl.Cryptography 10.0.2 or later, and 10.0.2 has a
       high-severity advisory. -->
  <PackageVersion Include="Microsoft.Bcl.Cryptography" Version="11.0.1" />
</ItemGroup>
```

- `dotnet nuget why <project> <package>` shows which packages bring a transitive one.

## Private feeds

Only when the organization publishes its own packages. Use one feed (Azure Artifacts or GitHub Packages), and map every package to exactly one source, so a public package with the same name can never be picked up instead of an internal one:

```xml
<?xml version="1.0" encoding="utf-8"?>
<configuration>
  <packageSources>
    <clear />
    <add key="nuget.org" value="https://api.nuget.org/v3/index.json" />
    <add key="acme" value="https://pkgs.dev.azure.com/acme/_packaging/acme/nuget/v3/index.json" />
  </packageSources>
  <packageSourceMapping>
    <packageSource key="nuget.org">
      <package pattern="*" />
    </packageSource>
    <packageSource key="acme">
      <package pattern="Acme.*" />
    </packageSource>
  </packageSourceMapping>
</configuration>
```

- The most specific pattern wins: `Acme.*` comes only from the internal feed, everything else only from nuget.org.
- **Do** reserve the organization's ID prefix (`Acme.`) on nuget.org, so nobody else can publish packages with it.
- **Never** put feed credentials in `nuget.config`. Developers sign in with the feed's credential provider; CI passes a read-only token from a secret in the `NuGetPackageSourceCredentials_acme` environment variable; Dependabot gets the feed in the `registries` section of `dependabot.yml`.

## Browser libraries

- **Don't** add npm or a JavaScript build to a Blazor app for one library. Copy the library's release files into `wwwroot/lib/<name>/` with its licence file, and record the name, version and source in `wwwroot/lib/README.md`. Dependabot can't see these files, so check them when you touch them and when an advisory names them.
- **Never** load scripts or styles from a public CDN. Serving them from the app's own origin keeps the [Content Security Policy](security.md#security-headers) strict and leaks nothing about users to a third party.

## Software bill of materials

- **Consider** publishing a software bill of materials when customers ask for one: GitHub exports one from the dependency graph (SPDX format), or generate one in the build with Microsoft's `sbom-tool`.
