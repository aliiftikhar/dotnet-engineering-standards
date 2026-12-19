# CI/CD with GitHub Actions

What the pipelines do, in what order an app reaches production, and the rules that keep the pipelines themselves safe. The workflows are in [templates/github/workflows](../templates/github/workflows); the rules for branches and pull requests are in [git and pull requests](git-and-pull-requests.md).

Sources: GitHub's [secure use reference](https://docs.github.com/actions/reference/security/secure-use), [OpenID Connect](https://docs.github.com/actions/concepts/security/openid-connect) and [deployment environments](https://docs.github.com/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments) documentation; Microsoft's guides to [signing in to Azure from GitHub Actions](https://learn.microsoft.com/azure/developer/github/connect-from-azure-openid-connect), [deployment slots](https://learn.microsoft.com/azure/app-service/deploy-staging-slots) and [applying EF Core migrations](https://learn.microsoft.com/ef/core/managing-schemas/migrations/applying); the [OWASP Top 10 CI/CD Security Risks](https://owasp.org/projects/top-10-cicd-security-risks); and the [OpenSSF Scorecard](https://github.com/ossf/scorecard/blob/main/docs/checks.md) checks for pinned dependencies and token permissions.

## The workflows

| Workflow | Runs | What it does |
|----------|------|--------------|
| `ci.yml` | Every pull request, and every push to `main` | Restores, checks formatting, builds with warnings as errors, runs every test (integration tests start SQL Server in Docker), checks every model change has a migration, lists vulnerable packages |
| `deploy.yml` | Every push to `main`, or by hand | Builds the release once (API, web app, migration bundle), deploys it to test, then to production after approval |
| `deploy-environment.yml` | Called by `deploy.yml` for each environment | Migrates the database, then deploys the API and then the web app, each through a staging slot |
| `terraform.yml` | Pull requests and pushes to `main` that change `infra/` | Formats, validates, lints and plans each environment; on `main`, applies to test, then production after approval |
| `terraform-apply.yml` | Called by `terraform.yml` | Applies the saved plan for one environment |
| `dependabot.yml` (configuration) | Weekly | Update pull requests for packages, the SDK, actions and Terraform providers ([dependencies](dependencies.md#updates)) |

- **Do** make CI a required check on `main`, with branches up to date before merging (or a merge queue), so `main` is always a tested state. The deploy workflow builds from `main` without testing again ([rulesets](git-and-pull-requests.md#protecting-main)).
- **Do** keep CI under about ten minutes. When it grows past that, look at the slowest tests first, then split jobs.
- **Do** keep every check a developer needs runnable locally with the same command CI uses.

## Workflow security

```yaml
permissions:
  contents: read

jobs:
  deploy:
    permissions:
      contents: read
      id-token: write          # only the jobs that sign in to Azure
    timeout-minutes: 45
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false
```

- **Do** set `permissions: contents: read` at the top of every workflow, and give a job more only when it needs it. Set the repository's default `GITHUB_TOKEN` permission to read-only too.
- **Do** pin every action to a full commit SHA, with its version in a comment ([pins](#action-pins)). A tag can be moved to point at other code; a commit SHA can't. Dependabot updates both the SHA and the comment.
- **Do** check out with `persist-credentials: false`, so later steps can't reuse the token.
- **Do** give every job a `timeout-minutes`.
- **Never** put untrusted text straight into a `run:` script: pull request titles, branch names, issue and comment bodies, commit messages. Pass it through an environment variable and quote it:

  ```yaml
  - name: Check the title
    env:
      PR_TITLE: ${{ github.event.pull_request.title }}
    run: ./scripts/check-title.sh "$PR_TITLE"
  ```

- **Never** use `pull_request_target` or `workflow_run` to build or run code from a pull request: they run with the repository's secrets and write access.
- **Do** use actions from GitHub (`actions/*`), Microsoft (`azure/*`) and the tool's own publisher (`hashicorp/*`). Read the source of any other action before pinning it, and limit the organization to the allowed actions in its settings.
- **Do** keep values that aren't secret (client ids, tenant id, subscription id, resource names) in environment **variables**, and the few real secrets in environment **secrets**. Azure needs no secrets at all ([OIDC](#sign-in-to-azure-with-oidc)).
- **Never** run self-hosted runners for public repositories. For private ones, use them only when the network requires it, and make them ephemeral.
- **Consider** running `actionlint` locally before pushing workflow changes.

## Action pins

Current on 2026-12-19. Dependabot keeps them current; to pin a new action, look up the commit for its release tag with `gh api repos/<owner>/<action>/commits/<tag> --jq .sha`.

| Action | Version | Commit |
|--------|---------|--------|
| `actions/checkout` | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| `actions/setup-dotnet` | v6.1.0 | `0f4a354dd5547a28c70b7853dbd95d5b67886e73` |
| `actions/cache` | v6.1.0 | `55cc8345863c7cc4c66a329aec7e433d2d1c52a9` |
| `actions/upload-artifact` | v7.0.2 | `cf430e030ddbb5b0abf93d22962f4752f3646cd9` |
| `actions/download-artifact` | v8.0.2 | `9000827ccba6bdab643e8b6fd33ac0654aef8333` |
| `azure/login` | v3.1.0 | `a641126d1b8aa4d1fa005f4f92df94a3a4c4c906` |
| `hashicorp/setup-terraform` | v4.0.1 | `dfe3c3f87815947d99a8997f908cb6525fc44e9e` |
| `terraform-linters/setup-tflint` | v6.3.2 | `6ffdbaa3be476b3431f7275c26966ef32ff60337` |

## Environments

| GitHub environment | Used by | Protection |
|--------------------|---------|------------|
| `test` | Deploys and Terraform applies to test | Only the `main` branch, so a job in a pull request can't sign in as the change identity. No reviewers: test gets every merge |
| `production` | Deploys and Terraform applies to production | Required reviewers (not the person who started the run), and only the `main` branch |
| `test-plan`, `production-plan` | Terraform plans in pull requests | None. They hold a read-only identity, so a plan can't change anything |

Each environment holds the variables its jobs need: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, and for deploys `RESOURCE_GROUP`, `API_APP_NAME`, `WEB_APP_NAME`, `SQL_SERVER_NAME` and `SQL_DATABASE_NAME`, plus `API_NETWORK_RESTRICTED` (`true` when the API accepts only your network: [restricted API](infrastructure-terraform.md#an-api-restricted-to-your-network)).

## Sign in to Azure with OIDC

Jobs sign in to Azure with a short-lived token from GitHub, which Azure trusts through a **federated credential** on an identity. Nothing is stored in GitHub that could be stolen and reused.

```yaml
- uses: azure/login@a641126d1b8aa4d1fa005f4f92df94a3a4c4c906 # v3.1.0
  with:
    client-id: ${{ vars.AZURE_CLIENT_ID }}
    tenant-id: ${{ vars.AZURE_TENANT_ID }}
    subscription-id: ${{ vars.AZURE_SUBSCRIPTION_ID }}
```

Each environment has two identities, both user-assigned managed identities:

| Identity | Federated credential subject | Azure roles |
|----------|------------------------------|-------------|
| **Change** (deploys and Terraform applies) | `repo:<org>/<repo>:environment:production` | Contributor, and Role Based Access Control Administrator limited to the roles the infrastructure assigns, on the environment's resource group; Storage Blob Data Contributor on the Terraform state container; a database user with `db_ddladmin`, `db_datareader` and `db_datawriter` |
| **Plan** (Terraform plans in pull requests) | `repo:<org>/<repo>:environment:production-plan` | Reader on the resource group, plus a custom role with `Microsoft.Web/sites/config/list/action` and `Microsoft.Web/sites/slots/config/list/action`, which Terraform needs to read app settings; Storage Blob Data Reader on the state container |

- **Do** tie each federated credential to a GitHub environment (`:environment:production`), not to a branch. Only jobs that passed the environment's protection rules can then sign in as the change identity.
- **Do** keep test and production identities separate, so nothing that runs for test can touch production.
- **Do** keep the plan identity read-only. Plans run for every pull request, before anyone has approved anything, so a changed workflow in a pull request could otherwise change the environment.
- **Consider** separate identities and GitHub environments for deploying and for applying Terraform when different people approve each.
- **Never** create client secrets or download publish profiles for pipelines, and turn off basic authentication for deployments on App Service ([infrastructure](infrastructure-terraform.md#secure-defaults)).
- An owner creates these identities once per environment, before the first run ([bootstrap](infrastructure-terraform.md#bootstrap)). Terraform can't create the identity it runs as.

## Deployments

Every push to `main` builds the release once and deploys the same files everywhere:

1. **Build:** publish the API and the web app, and build the migration bundle. The files are kept as the run's `release` artifact for 30 days.
2. **Test environment**, automatically: migrate the database, deploy the API, deploy the web app.
3. **Production**, after a reviewer approves: the same steps with the same files.

Within an environment the order is always:

| Step | Why this order |
|------|----------------|
| 1. Database migrations | The schema must suit both the old and the new code ([expand and contract](../backend/data-access-ef-core.md#expand-and-contract)), so the running version keeps working |
| 2. The API | A new API must keep serving the web app that's still running (additive changes, [versioning](../backend/api-design.md#versioning-and-compatibility)) |
| 3. The apps that call the API | They can now use what the new API added |

Each app goes through its **staging slot**: the new version is deployed there, must answer `/health/ready`, and is then swapped into production. App Service warms the new instances before the swap, so users don't wait for a cold start.

- **Never** build separately for each environment, deploy from a developer's machine, or change an environment by hand in the portal. Settings come from Terraform; code comes from the pipeline.
- **Do** say in each pull request what must be deployed and in what order, and which new settings each environment needs (the template asks).
- **Do** expect Blazor Server users to lose their connection when the swap moves traffic: the page reconnects, and with circuit state kept in a distributed cache, users carry on where they were ([frontend hosting](../frontend/blazor-architecture.md#hosting-and-scaling)). Without it, deploy busy apps at quiet times.

### Rolling back

- **App code:** swap the slots back. After a swap the staging slot holds the previous version, so swapping again restores it in seconds: `az webapp deployment slot swap --resource-group <group> --name <app> --slot staging --target-slot production`, for the web app first, then the API.
- **Database:** migrations are never rolled back automatically. Expand and contract keeps the previous version working on the new schema, so rolling back the code is enough. A migration that went wrong is fixed with a new migration.
- **Do** practise a rollback in the test environment before the first production release, and after changing the pipeline.

## Database migrations

- The build job makes a **migration bundle**: a self-contained executable that applies the pending migrations (`dotnet ef migrations bundle ... --self-contained --target-runtime linux-x64`). It's built once and run in each environment before the apps deploy.
- The deploy identity runs it, signed in through the Azure CLI session (`Authentication=Active Directory Default` in the connection string), as a database user allowed to change the schema. The app's own identity can only read and write data ([data access](../backend/data-access-ef-core.md#applying-migrations)).
- Azure SQL accepts only listed addresses, so the job adds the runner's address to the firewall for that run and removes it afterwards, even when the migration fails. Where the database has no public access at all, run this job on a runner inside the network instead.
- **Never** migrate from the app at startup, or apply migrations by hand to test or production. A DBA who must review the SQL first gets `dotnet ef migrations script --idempotent`.
- **Do** check a migration's generated SQL in the pull request when it rebuilds a table, changes a column's type, or touches large tables: these can lock the table or take minutes.

## Review checklist for workflow changes

- [ ] Permissions are the least each job needs; `id-token: write` only where a job signs in to Azure.
- [ ] Every action is pinned to a commit SHA with its version in a comment.
- [ ] No untrusted input goes straight into a script.
- [ ] Production steps run only in the `production` environment, after approval.
- [ ] The pull request says why the pipeline changed. Pipelines are a [protected path](git-and-pull-requests.md#protected-paths).
