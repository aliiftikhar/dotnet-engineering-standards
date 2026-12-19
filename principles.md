# Principles

These settle the cases the other files don't cover. When two rules seem to conflict, the one that serves these principles better wins.

## Build for today, keep room to grow

- **Do** write the simplest code that meets today's requirement. Add an abstraction, option, layer, package or service call when its first real use arrives, and a generalisation when the second one does.
- **Do** keep the few seams that make growth cheap: one folder per use case, interfaces at the edges (database, email, payments, clock, current user), and folders named after the projects they would become.
- **Never** build for imagined futures: a base class with one subclass, a generic repository, settings nobody changes, a plugin system, a "manager" or "helper" that collects unrelated code.
- **Do** grow when a written trigger fires ([backend](backend/architecture.md#when-to-grow), [frontend](frontend/blazor-architecture.md#choose-a-shape)), not on a hunch. Growing is cheap because of the seams above.
- **Prefer** a modular monolith to microservices. Split a service out only for a measured reason: a different scaling profile, a separate team with its own release cycle, or a hard isolation requirement.

## Make the right way the easy way

- **Do** let tools carry the rules: templates, analyzers, formatting checks, architecture tests and CI. A rule that matters and can be checked by a tool is checked by a tool, so reviews can focus on behaviour and design.
- **Do** make the secure choice the default: every endpoint and page needs a signed-in user unless it opts out, and a test lists the ones that opt out ([security](platform/security.md#authorization)).
- **Do** fail fast. Invalid configuration stops the app at startup, a scoped service captured by a singleton fails at startup, warnings fail the build, a vulnerable package fails the restore.

## Make code obvious

- **Do** write code that explains itself through names. A comment says why, never what.
- **Do** have one way to do each thing in a codebase. When a better way arrives, move the whole codebase to it or record why both exist.
- **Prefer** plain, explicit code to clever code: early returns, simple conditionals, small methods, no reflection or dynamic tricks in application code.
- **Do** keep decisions where readers look for them: a use case's whole story is in its handler ([codebase rules](backend/codebase-rules.md#handlers)), not spread over repositories, filters and events.

## Record decisions

- **Do** write an Architecture Decision Record ([template](templates/adr-template.md)) in `docs/decisions/` when you:
  - choose a shape, a hosting model or a cross-cutting pattern,
  - add a package with licence, cost or lock-in impact,
  - break a **Do** or **Never** rule in these standards,
  - make any choice someone will ask "why?" about a year from now.
- **Do** keep each ADR to a page. Never rewrite an accepted decision: supersede it with a new one.

## Test what matters

- **Do** ship every behaviour change with tests that fail without it.
- **Do** start a bug fix with a test that reproduces the bug and fails for that reason ([testing](backend/testing.md#bug-fixes)).
- **Do** test through the public surface: handlers through `Handle`, endpoints through HTTP, components through their rendered output.
- **Prefer** fewer, meaningful tests to many shallow ones. Mutation testing shows whether tests actually check the behaviour ([testing](backend/testing.md#mutation-testing)).

## Protect people's data

- **Do** collect only the personal data the product needs, know where each piece lives, and delete it on a schedule.
- **Never** put personal data in logs, test data, issues, prompts to AI tools, or screenshots. Use made-up data.
- **Do** treat children's data and other special categories with extra care: a data protection impact assessment before building, and the strictest defaults.

## Keep people in charge

- Coding agents write code, tests and documentation. People decide what to build, approve plans, review and merge pull requests, approve production deployments, and hold secrets and permissions ([AI agents](platform/ai-agents.md)).

## Prefer boring technology

- **Prefer** first-party Microsoft packages and widely used, well-maintained libraries over new or niche ones. Every dependency is code you must update, secure and eventually replace ([dependencies](platform/dependencies.md)).
- **Do** stay on supported versions of everything: .NET, packages, SQL Server, Terraform providers, GitHub Actions.
