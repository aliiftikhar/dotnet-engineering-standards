# Infrastructure with Terraform

How Azure resources are defined, named, secured, checked and recovered. Everything an environment needs is in Terraform in `infra/`, applied only by the [Terraform workflow](../templates/github/workflows/terraform.yml).

Sources: HashiCorp's [Terraform style guide](https://developer.hashicorp.com/terraform/language/style) and the [azurerm provider documentation](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs) (argument names below were checked against version 5.16.0); Microsoft's [Cloud Adoption Framework naming guidance](https://learn.microsoft.com/azure/cloud-adoption-framework/ready/azure-best-practices/resource-naming), [Well-Architected Framework](https://learn.microsoft.com/azure/well-architected/) and [Terraform state in Azure Storage](https://learn.microsoft.com/azure/developer/terraform/store-state-in-azure-storage); and the security baselines for [App Service](https://learn.microsoft.com/security/benchmark/azure/baselines/app-service-security-baseline) and [Azure SQL](https://learn.microsoft.com/security/benchmark/azure/baselines/azure-sql-security-baseline).

## Principles

- **Everything in code.** If it isn't in Terraform, it doesn't exist: no changes in the portal, except in an emergency that is written back into Terraform the same day.
- **Every environment has the same shape.** Test and production differ in sizes and a few settings, never in which resources exist.
- **Secure by default.** The settings below are the starting point; a pull request that loosens one says why.
- **No secret values in Terraform.** Terraform's state stores every value it manages in plain text. Terraform creates the Key Vault and grants access to it; people or the services themselves put secrets in it.

## Versions

| Tool | Version | Pinned in |
|------|---------|-----------|
| Terraform | 1.17.3 | `required_version` and the workflow's `terraform_version` |
| `hashicorp/azurerm` | 5.16 | `required_providers`, and the lock file |
| `Azure/azapi` | 2.14, only when needed | `required_providers` |
| tflint, azurerm ruleset | 0.66.0, 0.33.0 | The workflow and `infra/.tflint.hcl` |

Dependabot proposes provider updates weekly ([dependencies](dependencies.md#updates)).

## Layout

```text
infra/
  .tflint.hcl
  modules/
    app/                   App Service plan, web apps and their staging slots, the apps' managed identities
    data/                  SQL server and database, storage account, Key Vault
    monitoring/            Log Analytics, Application Insights, action group, alerts, budget
  environments/
    test/
      versions.tf          Terraform and provider versions, and the state backend
      main.tf              the modules, with this environment's sizes
      variables.tf
      terraform.tfvars     non-secret values: names, sizes, ids
      .terraform.lock.hcl
    production/
      (the same files)
```

- **Do** keep one root module and one state per environment, so a change to test can't touch production and each plan stays small.
- **Do** write local modules for the parts of the product, not one module per resource type. **Consider** [Azure Verified Modules](https://azure.github.io/Azure-Verified-Modules/) for complicated resources, pinned to an exact version. **Don't** use other public modules.
- **Do** commit `.terraform.lock.hcl`, with the hashes for every platform the team and CI use: `terraform providers lock -platform=linux_amd64 -platform=darwin_arm64 -platform=windows_amd64`.
- **Do** follow HashiCorp's style guide: `snake_case` names, `terraform fmt`, a `description` and a `type` on every variable and output, and `sensitive = true` on any output that could hold a secret.
- **Do** use `azapi` only for a setting azurerm doesn't support yet, with a comment, and move back to azurerm when it does.

## State

```hcl
# infra/environments/production/versions.tf
terraform {
  required_version = "~> 1.17.3"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
  }

  backend "azurerm" {
    resource_group_name  = "rg-acme-pipeline"
    storage_account_name = "stacmetfstate"
    container_name       = "production"
    key                  = "acme.tfstate"
    use_azuread_auth     = true
  }
}

provider "azurerm" {
  features {}
  storage_use_azuread = true
}
```

- State lives in an Azure storage account with versioning and soft delete, and **one container per environment**, so each environment's identities can be given access to their own state only.
- `use_azuread_auth` and `storage_use_azuread` sign in with Entra ID, so the storage account needs no shared keys. In GitHub Actions, `ARM_USE_OIDC`, `ARM_CLIENT_ID`, `ARM_TENANT_ID` and `ARM_SUBSCRIPTION_ID` come from the workflow ([OIDC](ci-cd-github-actions.md#sign-in-to-azure-with-oidc)); locally, `az login`.
- Terraform locks the state with a blob lease while it applies. **Never** force-unlock unless you're sure no apply is running.
- **Never** commit state or plan files (`*.tfstate*`, `tfplan`), or change state by hand. Use `terraform state mv` or `moved` blocks for renames, and `import` blocks to adopt existing resources, in a reviewed pull request.

## Naming and tags

Names follow the [Cloud Adoption Framework abbreviations](https://learn.microsoft.com/azure/cloud-adoption-framework/ready/azure-best-practices/resource-abbreviations): `<abbreviation>-<product>[-<component>]-<environment>`, with short environment codes (`test`, `prod`) because some names are limited to 24 characters.

| Resource | Abbreviation | Example |
|----------|--------------|---------|
| Resource group | `rg` | `rg-acme-prod` |
| App Service plan | `asp` | `asp-acme-prod` |
| Web app | `app` | `app-acme-api-prod`, `app-acme-web-prod` |
| Managed identity | `id` | `id-acme-api-prod` |
| SQL server and database | `sql`, `sqldb` | `sql-acme-prod`, `sqldb-acme-prod` |
| Storage account (letters and digits only) | `st` | `stacmeprod` |
| Key Vault | `kv` | `kv-acme-prod` |
| Log Analytics, Application Insights | `log`, `appi` | `log-acme-prod`, `appi-acme-prod` |
| Virtual network, subnet, private endpoint | `vnet`, `snet`, `pep` | `vnet-acme-prod`, `snet-acme-apps-prod`, `pep-sql-acme-prod` |

- **Do** add a region code (`-uks`) only when the product runs in more than one region.
- **Do** tag every resource group with `product`, `environment` and `owner` (a team, not a person), and let resources inherit them. Cost reports group by these tags.

## Secure defaults

Starting settings for the resources a typical product uses. Several are already azurerm 5's defaults; write them anyway, so review sees them.

```hcl
resource "azurerm_user_assigned_identity" "api" {
  name                = "id-acme-api-${var.environment}"
  resource_group_name = var.resource_group_name
  location            = var.location
}

resource "azurerm_linux_web_app" "api" {
  name                = "app-acme-api-${var.environment}"
  resource_group_name = var.resource_group_name
  location            = var.location
  service_plan_id     = azurerm_service_plan.main.id

  https_only                                     = true
  ftp_publish_basic_authentication_enabled       = false
  webdeploy_publish_basic_authentication_enabled = false
  virtual_network_subnet_id                      = var.apps_subnet_id
  key_vault_reference_identity_id                = azurerm_user_assigned_identity.api.id

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.api.id]
  }

  site_config {
    always_on                         = true
    http2_enabled                     = true
    minimum_tls_version               = "1.2"
    scm_minimum_tls_version           = "1.2"
    ftps_state                        = "Disabled"
    health_check_path                 = "/health/ready"
    health_check_eviction_time_in_min = 5

    application_stack {
      dotnet_version = "11.0"
    }
  }

  app_settings = {
    APPLICATIONINSIGHTS_CONNECTION_STRING              = var.application_insights_connection_string
    ConnectionStrings__Database                        = "Server=tcp:${var.sql_server_fqdn},1433;Database=${var.database_name};Authentication=Active Directory Managed Identity;User Id=${azurerm_user_assigned_identity.api.client_id};Encrypt=True;"
    Authentication__Schemes__Bearer__Authority         = "https://login.microsoftonline.com/${var.tenant_id}/v2.0"
    Authentication__Schemes__Bearer__ValidAudiences__0 = var.api_client_id
    Payments__ApiKey                                   = "@Microsoft.KeyVault(SecretUri=${var.key_vault_uri}secrets/payments-api-key/)"
  }
}
```

| Resource | Settings |
|----------|----------|
| App Service | HTTPS only, TLS 1.2 or later, FTP and basic-authentication publishing off. A **user-assigned** managed identity, so the staging slot and production share one identity and one database user. Secrets only as Key Vault references. Settings that must not swap with the slot (none, usually) marked as slot settings. Blazor Server apps also need `websockets_enabled = true` and `client_affinity_enabled = true` ([frontend hosting](../frontend/blazor-architecture.md#hosting-and-scaling)) |
| Azure SQL | `azuread_administrator` with `azuread_authentication_only = true`, and a group, not a person, as the administrator. Database users for the identities ([data access](../backend/data-access-ef-core.md#azure-sql-database)). **Never** the "Allow Azure services and resources to access this server" rule: it admits every Azure customer's resources |
| Storage | `allow_nested_items_to_be_public = false`, `shared_access_key_enabled = false`, `default_to_oauth_authentication = true`; blob versioning and soft delete |
| Key Vault | `rbac_authorization_enabled = true`, `purge_protection_enabled = true`, 90 days of soft delete. Apps get **Key Vault Secrets User** (or Crypto User for the data-protection key) on the vault, nothing more |
| Application Insights | On a Log Analytics workspace; IP masking left on (the default). **Consider** `local_authentication_enabled = false` once the apps send telemetry with their identity ([observability](observability.md#setup)) |
| Network | Once the product holds personal data: regional VNet integration for the apps, private endpoints (with private DNS zones) for SQL, Storage and Key Vault, and public network access off on all three. Until then, public endpoints limited to the apps' subnet. The deployment's migration step then needs a runner inside the network ([CI/CD](ci-cd-github-actions.md#database-migrations)) |
| Subscription | Microsoft Defender for Cloud's free recommendations reviewed monthly. **Consider** the Defender plans for App Service, SQL and Storage in production. The activity log sent to the Log Analytics workspace |

### An API restricted to your network

When the API's callers all run on servers in your network ([who calls the API](../backend/api-design.md#who-calls-the-api)), the API app (and its staging slot, which keeps its own rules) accepts only the callers' subnet:

```hcl
site_config {
  ip_restriction_default_action = "Deny"
  scm_use_main_ip_restriction   = false # deployments sign in with Entra ID through the SCM site

  ip_restriction {
    name                      = "apps"
    priority                  = 100
    action                    = "Allow"
    virtual_network_subnet_id = var.apps_subnet_id
  }

  ip_restriction {
    name        = "availability-tests"
    priority    = 200
    action      = "Allow"
    service_tag = "ApplicationInsightsAvailability"
  }
}
```

- The calling apps have regional virtual network integration into that subnet (`virtual_network_subnet_id` on the app), and the subnet has the `Microsoft.Web` service endpoint (`service_endpoints = ["Microsoft.Web"]`), so their calls arrive from the subnet.
- The deploy workflow checks `/health/ready` on the staging slot from a GitHub runner: set the environment variable `API_NETWORK_RESTRICTED` to `true` and it allows the runner's address on the slot for that run only ([CI/CD](ci-cd-github-actions.md#deployments)).

- **Do** put a `CanNotDelete` management lock on production's stateful resources (SQL server, storage account with user files, Key Vault). Removing it is a deliberate, reviewed change.
- **Do** grant roles to identities and Entra groups, never to individual people, at the smallest scope that works.

## Backups and recovery

| What | How it's protected | Starting setting |
|------|--------------------|------------------|
| Azure SQL | Automatic point-in-time backups; long-term retention when the business or law needs older copies | `short_term_retention_policy { retention_days = 35 }` in production, 7 in test; `long_term_retention_policy` (for example `weekly_retention = "P8W"`, `monthly_retention = "P12M"`); backups geo-redundant (`storage_account_type = "Geo"`, the default) |
| Blob Storage | Versioning, soft delete for blobs and containers | 30 days |
| Key Vault | Soft delete and purge protection | 90 days |
| Terraform state | Versioning and soft delete on the state account | 30 days |
| App code and settings | Rebuilt from Git and Terraform | Nothing to back up |

- **Do** write down the recovery targets with the business: how much data the product may lose (recovery point objective) and how long it may be down (recovery time objective). Point-in-time restore gives minutes of data loss; a region outage restored from geo-backups takes hours. Pay for more (zone redundancy, a failover group) only when the targets need it.
- **Do** practise a restore at least twice a year: restore production's database to a new database at a point in time, check it, delete it, and note how long it took.
- **Do** keep a recovery runbook in `docs/runbooks/` next to the alert runbooks ([observability](observability.md#runbooks)).

## Cost

- **Do** create a Cost Management budget for each environment's resource group (`azurerm_consumption_budget_resource_group`), alerting at 80% of actual and 100% of forecast spend.
- **Do** start small and scale on evidence: the smallest Premium v3 App Service plan (P0v3) and a General Purpose database in production; in test, a Standard or P0v3 plan (deployment slots need Standard or higher) and a serverless database that pauses when idle. Scale when the [metrics](observability.md#metrics) show the need.
- **Do** cap log ingestion in test (`daily_quota_gb`), and keep log retention as short as support needs.
- **Consider** a savings plan or reservations once production's size has been stable for a few months.
- **Consider** showing each pull request's cost change (for example with Infracost) when the infrastructure grows.

## Checks

The Terraform workflow runs, on every pull request that touches `infra/`:

1. `terraform fmt -check -recursive`
2. `terraform validate` for each environment
3. `tflint` with the azurerm ruleset, which catches invalid SKUs, names and deprecated arguments before Azure does:

   ```hcl
   # infra/.tflint.hcl
   plugin "terraform" {
     enabled = true
     preset  = "recommended"
   }

   plugin "azurerm" {
     enabled = true
     version = "0.33.0"
     source  = "github.com/terraform-linters/tflint-ruleset-azurerm"
   }
   ```

4. A plan for each environment, shown in the job summary, with a read-only identity.

On `main`, it plans again and applies the saved plans: test first, then production after a reviewer approves.

- **Do** read the plan before approving: every `destroy` or replacement (`-/+`) needs a reason in the pull request. Replacing a database, storage account or Key Vault loses data.
- **Consider** a weekly scheduled plan with `-detailed-exitcode` that opens an issue when the environment has drifted from the code.
- **Consider** a misconfiguration scanner (such as Checkov) once the infrastructure grows past a few modules.

## Bootstrap

Done once by an owner, before the first workflow run. Terraform can't create the storage for its own state or the identity it signs in as.

1. **State storage**, in a resource group outside the environments:

   ```bash
   az group create --name rg-acme-pipeline --location uksouth
   az storage account create --name stacmetfstate --resource-group rg-acme-pipeline --location uksouth \
     --sku Standard_ZRS --min-tls-version TLS1_2 --allow-blob-public-access false --allow-shared-key-access false
   az storage account blob-service-properties update --account-name stacmetfstate --resource-group rg-acme-pipeline \
     --enable-versioning true --enable-delete-retention true --delete-retention-days 30 \
     --enable-container-delete-retention true --container-delete-retention-days 30
   az storage container-rm create --storage-account stacmetfstate --resource-group rg-acme-pipeline --name test
   az storage container-rm create --storage-account stacmetfstate --resource-group rg-acme-pipeline --name production
   ```

2. **For each environment:** its resource group (`rg-acme-test`, `rg-acme-prod`), and the change and plan identities in `rg-acme-pipeline`, each with a federated credential for its GitHub environment and the roles in [CI/CD](ci-cd-github-actions.md#sign-in-to-azure-with-oidc):

   ```bash
   az identity create --name id-acme-github-prod --resource-group rg-acme-pipeline
   az identity federated-credential create --name github-production --identity-name id-acme-github-prod \
     --resource-group rg-acme-pipeline --issuer https://token.actions.githubusercontent.com \
     --subject repo:<org>/<repo>:environment:production --audiences api://AzureADTokenExchange
   ```

3. **GitHub:** the environments and their variables ([CI/CD](ci-cd-github-actions.md#environments)).
4. **After the first apply:** a member of the SQL administrators group creates the database users for the apps' identities and for the change identity ([data access](../backend/data-access-ef-core.md#azure-sql-database)), and, for Blazor Server apps that keep the token cache in SQL, its table ([frontend](../frontend/blazor-architecture.md#f1-and-f1a-openid-connect-on-the-server)).

Keep these steps in `infra/README.md`, with the real names, so the next environment is set up the same way.
