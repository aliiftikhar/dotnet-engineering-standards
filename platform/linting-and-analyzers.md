# Linting and analyzers

How style and code quality are checked: `.editorconfig`, the .NET analyzers, warnings as errors, `dotnet format`, and when a rule may be turned off. The settings are in [templates/.editorconfig](../templates/.editorconfig) and [templates/Directory.Build.props](../templates/Directory.Build.props); the conventions they enforce are in [C# style](../csharp-style.md).

Sources: Microsoft's documentation on [code analysis](https://learn.microsoft.com/dotnet/fundamentals/code-analysis/overview), [code-style rules](https://learn.microsoft.com/dotnet/fundamentals/code-analysis/style-rules/), [naming rules](https://learn.microsoft.com/dotnet/fundamentals/code-analysis/style-rules/naming-rules), [`dotnet format`](https://learn.microsoft.com/dotnet/core/tools/dotnet-format) and [NuGet auditing](https://learn.microsoft.com/nuget/concepts/auditing-packages); the [.NET runtime's coding style](https://github.com/dotnet/runtime/blob/main/docs/coding-guidelines/coding-style.md).

## What runs where

| Check | Locally | In CI |
|-------|---------|-------|
| Compiler, .NET analyzers and code-style rules, warnings as errors | Every build, and live in the editor | `dotnet build` |
| Formatting, import order and naming | Format on save; `dotnet format` | `dotnet format --verify-no-changes` |
| Known vulnerabilities in packages (NuGet audit) | Every restore | Restore, and `dotnet package list --vulnerable --include-transitive` |
| Test framework rules (`NUnit.Analyzers`) | Build of test projects | Build |
| Terraform format, validation and lint | `terraform fmt`, `tflint` | The Terraform workflow ([infrastructure](infrastructure-terraform.md)) |
| Workflow files | `actionlint`, if installed | Review ([CI/CD](ci-cd-github-actions.md)) |

A problem fails the build where possible: the build runs on every machine, in every agent's hook and in CI, so it is the one check nobody can skip.

## Build settings

`Directory.Build.props` at the repository root applies to every project:

| Setting | Why |
|---------|-----|
| `Nullable`, `ImplicitUsings` enabled | Set once here. Delete the two lines `dotnet new` puts in each `.csproj` |
| `TreatWarningsAsErrors` | A warning is either fixed or turned off with a reason. Warnings that are allowed to stay pile up until nobody reads them |
| `WarningsNotAsErrors`: `NU1901;NU1902` | Low and moderate package advisories stay warnings, so one new advisory doesn't break every build at once. High and critical ones fail it |
| `AnalysisLevel` `latest-recommended` | The SDK's recommended set of quality rules (`CA*`), above the small default set |
| `EnforceCodeStyleInBuild` | Code-style rules (`IDE*`) at `warning` in `.editorconfig` fail the build, not just the editor |
| `GenerateDocumentationFile`, with `CS1591` off | IDE0005 (unused `using`s) only runs in the build when documentation files are generated; without it, the build stops and asks for it. XML comments stay optional |
| `ContinuousIntegrationBuild` in GitHub Actions | Deterministic paths in the built files |

- **Do** expect a new SDK to bring new recommended rules. The SDK version is pinned in `global.json`, so new rules arrive in the Dependabot pull request that updates it, where CI shows what to fix.

## .editorconfig

One `.editorconfig` at the repository root (`root = true`) sets:

- **Whitespace for every file:** UTF-8, LF line endings, a final newline, four spaces (two in JSON, YAML, XML, project files and Terraform).
- **C# formatting:** the `dotnet format` defaults written out (Allman braces, spacing).
- **Code style that fails the build:** file-scoped namespaces, `using`s outside the namespace with `System` first, braces always, no `this.`, `string` rather than `String`, explicit accessibility modifiers, `readonly` fields, no unused `using`s, private members or assigned values, and namespaces that match the folder (IDE0130).
- **Suggestions only:** `var`, expression bodies, primary constructors, pattern matching, collection expressions. The editor offers them; reviews don't insist.
- **Naming rules**, at `warning`: `IPascalCase` interfaces, `TPascalCase` type parameters, PascalCase constants and public members, `_camelCase` private fields, `s_camelCase` private static fields, camelCase parameters and locals ([C# style](../csharp-style.md#naming)).
- **Analyzer adjustments**, each with its reason on the same line (below).
- **Generated code:** `**/Migrations/**.cs` is marked `generated_code = true`, so analyzers skip it.
- **Test projects:** `[tests/**.cs]` turns off three rules that don't fit tests.

Naming rules need one extra line to fail the build. Without `dotnet_diagnostic.IDE1006.severity = warning`, the build ignores them even at `warning`, and only `dotnet format` reports a lower-case constant. The template has the line; keep it.

Add a `.gitattributes` beside it, so Git on Windows checks files out with the same LF endings the `.editorconfig` asks for:

```gitattributes
* text=auto eol=lf
*.png binary
*.jpg binary
*.ico binary
*.woff2 binary
```

## Analyzer adjustments

| Rule | Setting | Reason |
|------|---------|--------|
| CA1716 (identifiers that clash with keywords in other languages) | Off | C# only; it flags names like `Error` and `Shared` |
| CA1062 (validate arguments of public methods) | Off | Nullable reference types already cover null arguments |
| CA2007 (`ConfigureAwait(false)`) | Off | Application code, not a library; Blazor needs the synchronization context |
| CA1848 (use `LoggerMessage` delegates) | Suggestion | `[LoggerMessage]` is preferred, but a plain log call is fine off hot paths |
| CA2016 (forward the `CancellationToken`) | Raised to warning | A dropped token keeps work running after the user has gone |
| CA2254 (constant log message templates) | Raised to warning | Interpolated messages lose their structure and their placeholders' columns |
| CA1849 (call the async method when there is one) | Raised to warning | Sync-over-async blocks threads |
| CA1707, CA1849, CA1861 in tests | Off | Test names use underscores; sync setup is fine; inline expected arrays read better |

## Turning a rule off

In order of preference:

1. **Fix the code.**
2. **A line in `.editorconfig`** with the reason on the same line, for a rule that doesn't fit the whole repository or a folder (like the tests section).
3. **`[SuppressMessage]` with a `Justification`** on the one member, when the rule is right in general but wrong here.
4. **`#pragma warning disable <id>`** around the fewest lines possible, with a comment, and `#pragma warning restore` after them.

- **Never** turn a rule off, or lower its severity, to get a build through. The reason must be about the code, not the deadline.
- **Never** use `<NoWarn>` in a `.csproj` for analyzer rules: it hides the decision from the place reviewers look. `CS1591` in `Directory.Build.props` is the one exception, and it says why.
- **Do** question every new suppression in review. A suppression without a reason is a review comment.
- **Do** add a new rule in its own pull request: set it to `warning`, fix every violation in the same pull request, and say why in the description.

## Analyzer packages

- The .NET SDK includes the quality (`CA*`) and code-style (`IDE*`) analyzers, and the Razor compiler includes the Blazor ones (`BL*`, such as BL0005 for setting a component's parameter from outside it). They need no package.
- **Do** add `NUnit.Analyzers` to test projects; it catches wrong assertions and test signatures.
- **Don't** add third-party rule packs (StyleCop.Analyzers, Roslynator, SonarAnalyzer) by default. They overlap the built-in rules and add noise. Add one only to answer a specific need, with the team's agreement, in its own pull request ([dependencies](dependencies.md)).

## Formatting

- **Do** run `dotnet format` before committing; it fixes whitespace, applies the code-style fixes and sorts `using`s. CI runs `dotnet format <solution> --verify-no-changes --no-restore` and fails on any difference.
- `dotnet format` doesn't format `.razor` markup. Use the editor's Format Document on the files you change, and keep markup tidy in review.
- **Don't** reformat files you aren't changing. A pull request with unrelated formatting changes is hard to review; format the whole repository in a pull request of its own.

## Package advisories

- NuGet checks every package, direct and transitive, against the GitHub Advisory Database on restore. Advisories are reported as NU1901 (low) to NU1904 (critical), and the build fails on high and critical ones.
- **Do** fix an advisory by updating the package that brings it. When that package has no fixed release yet, pin the fixed version of the vulnerable package in `Directory.Packages.props` with a comment saying which parent brings it, and delete the pin when the parent catches up ([dependencies](dependencies.md#vulnerabilities)).
- **Never** silence an advisory with `NuGetAuditSuppress` unless the vulnerable code can't be reached in this app, and say why next to it.
