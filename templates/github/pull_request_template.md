## What and why

<!-- One or two sentences on what changes for users or developers, and why. Link the issue, spec or ADR. -->

## How it was tested

- [ ] Unit tests added or updated for every changed handler or component
- [ ] Integration tests added or updated for changed endpoints or repositories
- [ ] Ran locally: build, `dotnet test`, `dotnet format --verify-no-changes`
- Manual checks:

## Screenshots

<!-- UI changes only: before and after, desktop and phone. Link images by commit SHA, not branch name. -->

## Database

- [ ] No schema change
- [ ] Migration included, made with `dotnet ef migrations add`, never edited by hand
- [ ] Backward compatible with the app version now in production (expand and contract)

## Deploy

<!-- What to deploy after merge, in order: migration, then the API, then the apps that call it. Or "Nothing to deploy". Mention new settings or secrets each environment needs. -->

## Security and privacy

- [ ] No new personal data, or it is listed here with where it's stored and how long it's kept
- [ ] No secrets in code, config or logs
- [ ] Authorization checked for every new endpoint or page

## Standards

<!-- The standards-review report: what was checked and fixed, any Prefer/Avoid departed from and why, and decision records added or proposed. -->

## Made by

<!-- Person, or agent and model (for example "Claude Code" or "Codex"), and who reviewed it. -->
