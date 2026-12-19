# Security

How users are identified and authorized, where secrets live, which headers every app sends, and how personal data is handled. Infrastructure settings (networks, TLS, Defender) are in [infrastructure-terraform.md](infrastructure-terraform.md#secure-defaults); pipeline security is in [ci-cd-github-actions.md](ci-cd-github-actions.md).

Sources: the [OWASP API Security Top 10 (2023)](https://api-security.owasp.org/editions/2023/en/0x11-t10/), the [OWASP Application Security Verification Standard](https://asvs.owasp.org/) and [Cheat Sheet Series](https://cheatsheetseries.owasp.org/); Microsoft's documentation on the [identity platform](https://learn.microsoft.com/entra/identity-platform/), [ASP.NET Core security](https://learn.microsoft.com/aspnet/core/security/), [Key Vault](https://learn.microsoft.com/azure/key-vault/general/secure-key-vault) and [managed identities](https://learn.microsoft.com/entra/identity/managed-identities-azure-resources/overview); and GitHub's [secret scanning](https://docs.github.com/code-security/concepts/secret-security/secret-scanning).

## Principles

- **Deny by default.** Every endpoint and page requires a signed-in user unless it is listed as public, and a test checks the list.
- **No secrets where a managed identity will do.** Apps reach Azure SQL, Storage, Key Vault and Service Bus as their managed identity, and pipelines reach Azure through OIDC.
- **Least privilege.** Each identity gets only the roles its job needs, on only the resources it uses.
- **Every input is untrusted** until the endpoint has validated it, including headers, query strings and what other services send.

## Identifying users

| Users | Identity provider |
|-------|-------------------|
| Staff and partners | Microsoft Entra ID, with multi-factor authentication required by Conditional Access |
| Customers | Microsoft Entra External ID. Azure AD B2C hasn't been sold to new customers since May 2025. |
| Other services | Their managed identity or app registration, with app roles (below) |

- **Never** store passwords. If a product must run its own accounts, use ASP.NET Core Identity, with passkeys.
- **Do** identify a user by the provider's immutable id: the `oid` claim for Entra ID and External ID, `sub` for other OpenID Connect providers, and `tid` with `oid` in multi-tenant apps. Store it as the owner of the user's records (`CustomerId`).
- **Never** identify or authorize users by email address, user principal name or display name. All three change, an address can pass to another person, and some providers issue email claims they haven't verified. Microsoft's guidance is the same.
- **Do** keep the details shown to people (name, email) as data about the user: read them from the token at sign-in and update them there, never use them as keys.

## Signing in to APIs

APIs accept access tokens issued for them, and nothing else:

```csharp
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.MapInboundClaims = false;                                // keep "oid" and "roles" as issued
        options.TokenValidationParameters.NameClaimType = "name";
        options.TokenValidationParameters.RoleClaimType = "roles";
    });
```

```json
{
  "Authentication": {
    "Schemes": {
      "Bearer": {
        "Authority": "https://login.microsoftonline.com/<tenant id>/v2.0",
        "ValidAudiences": [ "<API client id>" ]
      }
    }
  }
}
```

- **Do** set the API's app registration to issue version 2 tokens (`requested_access_token_version = 2` in the `api` block of Terraform's `azuread_application`; `requestedAccessTokenVersion` in the manifest). Version 1 tokens have a different issuer and audience, and the configuration above rejects them.
- **Do** let the authority's metadata supply the issuer and signing keys, as above: `AddJwtBearer` validates the issuer, audience, lifetime and signature by default, and reads the settings from `Authentication:Schemes:Bearer`.
- **Do** turn off claim mapping (`MapInboundClaims = false`). Otherwise ASP.NET Core renames `oid` to a long URI and `FindFirst("oid")` finds nothing.
- **Never** turn off issuer, audience, lifetime or signature validation, or accept tokens over plain HTTP, in any environment.
- **Do** give services that call the API app roles (`Orders.Process`) and let them sign in with their managed identity. The API checks the role like any other.

## Authorization

The fallback policy makes every endpoint require a signed-in user unless it says otherwise. Endpoint groups then add what their area needs:

```csharp
builder.Services.AddAuthorizationBuilder()
    .SetFallbackPolicy(new AuthorizationPolicyBuilder().RequireAuthenticatedUser().Build())
    .AddPolicy(Policies.ManageOrders, policy => policy.RequireRole(AppRoles.OrdersAdministrator));

var admin = app.MapGroup("/admin/orders").RequireAuthorization(Policies.ManageOrders);
```

- **Do** call `RequireAuthorization()` on every endpoint group, with a policy when the area needs more than sign-in. Public endpoints say `AllowAnonymous()`, and a test checks they're the listed ones ([backend](../backend/testing.md#security-tests), [frontend](../frontend/testing.md#page-authorization)).
- **Do** grant permissions with app roles defined in the app registration and assigned to groups, and check them through named policies (`Policies.ManageOrders`). **Never** keep lists of email addresses or user ids in code or settings to decide who is an administrator.
- **Do** check ownership in every query for a user's data: the repository method filters by the current user (`GetCustomerOrderAsync(orderId, customerId)`), and another user's record is "not found", so the API doesn't reveal that it exists. This is the top risk in the OWASP API Top 10.
- **Do** return only the fields a caller may see, through response records, and accept only the fields a caller may set, through request records. Entities never cross the API ([codebase rules](../backend/codebase-rules.md#responses)).
- **Do** check authorization in the handler when it depends on the data ("only the order's owner or an administrator can cancel it"). Policies check who the caller is; handlers check what they may do to this record.
- **Never** rely on the UI hiding a button. The API checks every request.

## Secrets

| Kind | Where it lives |
|------|----------------|
| Access to Azure resources (SQL, Storage, Key Vault, Service Bus) | Nothing to store: the app's managed identity, granted a role on the resource |
| Sign-in for the app's own Entra registration | Nothing to store: a federated credential that trusts the managed identity; otherwise a certificate in Key Vault |
| Pipelines signing in to Azure | Nothing to store: OIDC ([CI/CD](ci-cd-github-actions.md#sign-in-to-azure-with-oidc)) |
| Third-party API keys (payments, email) | Key Vault, read by the app through its managed identity |
| Developers' own copies | `dotnet user-secrets`, per developer, with development keys only |

- **Never** put a secret in source code, `appsettings*.json`, `launchSettings.json`, test files, documentation, issue text or commit messages. Settings files hold names and addresses; Key Vault holds values.
- **Do** read Key Vault secrets as configuration, either with Key Vault references in the app's settings (`@Microsoft.KeyVault(SecretUri=https://<vault>.vault.azure.net/secrets/<name>/)`) or with the Key Vault configuration provider. Name secrets after the setting they fill (`Payments--ApiKey` becomes `Payments:ApiKey`).
- **Do** use the most restricted key a vendor offers (a restricted payments key that can only create checkout sessions, not a full secret key).
- **Do** give every secret an owner and an expiry date, and rotate it before then.
- **Do** treat a secret that reached a repository as leaked, even after the commit is removed: rotate it first, then clean the history. Turn on GitHub secret scanning with push protection so it is caught before the push.
- **Never** log tokens, keys, connection strings or `Authorization` headers.

## Security headers

| Header | Value | Where |
|--------|-------|-------|
| `Strict-Transport-Security` | `UseHsts()` outside development; App Service set to HTTPS only | All web apps |
| `Content-Security-Policy` | Per shape, below | Web apps |
| `X-Content-Type-Options` | `nosniff` | Everything |
| `Referrer-Policy` | `strict-origin-when-cross-origin` | Web apps |
| `Permissions-Policy` | `camera=(), microphone=(), geolocation=()`, plus any feature the app uses | Web apps |
| `Cache-Control` | `no-store` on responses with personal data | APIs |

Blazor Web Apps (F1, F1a, F3) put most of their Content Security Policy in a `<meta>` tag in `App.razor`, starting from [Microsoft's policy for Blazor](https://learn.microsoft.com/aspnet/core/blazor/security/content-security-policy). The `<ImportMap />` component renders an inline script, which the policy allows by its hash; Microsoft's guide shows how `App.razor` computes it on each request. `frame-ancestors` only works as a response header, so a middleware sends it with the other headers:

```csharp
// The rest of the Content Security Policy is in App.razor, where the import map's hash is known.
app.Use(async (context, next) =>
{
    var headers = context.Response.Headers;
    headers.ContentSecurityPolicy = "frame-ancestors 'none'";
    headers.XContentTypeOptions = "nosniff";
    headers["Referrer-Policy"] = "strict-origin-when-cross-origin";
    headers["Permissions-Policy"] = "camera=(), microphone=(), geolocation=()";
    await next(context);
});
```

Standalone WebAssembly (F2) on Azure Static Web Apps sends its headers from `staticwebapp.config.json`:

```json
{
  "navigationFallback": {
    "rewrite": "/index.html",
    "exclude": ["/_framework/*", "/css/*", "/lib/*", "*.{css,js,json,wasm,png,svg,ico,woff2}"]
  },
  "globalHeaders": {
    "Content-Security-Policy": "base-uri 'self'; default-src 'self'; img-src 'self' data:; object-src 'none'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self'; connect-src 'self' https://api.example.com https://login.microsoftonline.com; frame-src https://login.microsoftonline.com; frame-ancestors 'none'; upgrade-insecure-requests",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "strict-origin-when-cross-origin",
    "Permissions-Policy": "camera=(), microphone=(), geolocation=()"
  }
}
```

- `wasm-unsafe-eval` lets the .NET runtime run WebAssembly; it doesn't allow JavaScript `eval`.
- `connect-src` lists the API and the sign-in host; `frame-src` lists the sign-in host, which MSAL uses to renew tokens silently.
- The template's `index.html` also has an inline import map, rewritten on each build. Allow it by its hash, calculated from the built `index.html` in the deployment step, and check the policy with `Content-Security-Policy-Report-Only` before enforcing it.
- **Never** add `'unsafe-inline'` or `'unsafe-eval'` to `script-src`. Fix the script instead.

### CORS

- F1 and F3 need no CORS: the browser only talks to its own site.
- F2 needs CORS on the API for the admin app's address only: `WithOrigins("https://admin.example.com")` with the methods and headers it uses. **Never** combine `AllowAnyOrigin` with credentials, or reflect the request's origin back.

### Cross-site request forgery

- Requests authenticated by a cookie that change something need protection. Blazor's forms include an antiforgery token; minimal API endpoints that bind `[FromForm]` check it; F3's `/api` forwarder requires the `X-CSRF` header ([frontend architecture](../frontend/blazor-architecture.md#f3-a-backend-for-frontend)).
- APIs authenticated by a bearer token in the `Authorization` header aren't exposed: the browser never adds that header by itself.

## Input and output

- **Do** validate every request at the endpoint ([API design](../backend/api-design.md#validation)), and limit sizes: strings, collections, page sizes and request bodies.
- **Do** reach the database only through EF Core or interpolated `FromSql`, which send values as parameters ([data access](../backend/data-access-ef-core.md#queries)).
- **Never** render user content with `MarkupString` or `@((MarkupString)...)`. Razor encodes everything else.
- **Do** redirect only to addresses inside the app ([sign-in endpoints](../frontend/blazor-architecture.md#f1-and-f1a-openid-connect-on-the-server)).
- **Never** call a URL that came from user input; outbound addresses come from configuration. This prevents server-side request forgery.
- **Do** treat uploads as hostile: limit the size, check the type from the content rather than the name, store them in Blob Storage under generated names (never under `wwwroot`), and serve them with `Content-Disposition: attachment` unless they're images the app shows.
- **Do** serialize with System.Text.Json. **Never** deserialize types named in the input.

## Abuse and rate limits

- **Do** rate-limit each signed-in user on the API, and each client address on public endpoints ([API design](../backend/api-design.md#rate-limits)).
- **Do** protect flows that cost money or send messages (sign-up, password reset, contact forms, anything calling an AI model) with stricter limits, and a bot check on public forms.
- **Do** cap work per request: page sizes, upload sizes, timeouts on outbound calls ([codebase rules](../backend/codebase-rules.md#calling-other-services-over-http)).

## Personal data

- **Do** collect only what a feature needs, and record each kind of personal data the product stores: what it is, why, where, who can see it and how long it is kept. Review the list in pull requests that add personal data (the template asks).
- **Do** delete or anonymize data when its retention period ends, with a background job, and support people's requests to see, correct, export or delete their data.
- **Never** put personal data in logs, URLs, analytics events, test data, issues or prompts sent to coding agents. Use the user's id, and made-up data in tests.
- **Do** ask for consent before setting cookies or loading scripts that aren't strictly needed (analytics, advertising), and keep working when it's refused.
- **Do** check the extra rules for the product's users: services likely to be used by children, health or financial data and some countries' laws add duties (in the UK, the ICO's Children's Code).

## Audit and monitoring

- **Do** log security events as structured logs: sign-in failures, authorization failures, rate-limit rejections, changes to roles and settings, and administrators' actions on other users' data, with the user's id and never their details ([observability](observability.md#logging)).
- **Do** alert on unusual volumes of authorization failures and rate-limit rejections ([alerts](observability.md#alerts)).
- **Consider** an audit table for administrators' changes that the business must be able to show (who changed what, when), written by the handler in the same save.

## Threat model

- **Do** keep a short threat model in the repository (`docs/threat-model.md`): the data the product holds, who could want it, how each part could be misused (including by coding agents), the controls in place and the known gaps. Update it in the pull request that adds a new kind of data, a new integration or a new way in.

## OWASP API Security Top 10 (2023)

| Risk | Where these standards cover it |
|------|--------------------------------|
| API1 Broken object level authorization | Ownership filters in repositories; "not found" for other users' records; endpoint tests for another user's data |
| API2 Broken authentication | Entra ID or External ID; validated tokens; no passwords stored |
| API3 Broken object property level authorization | Request and response records; no entities in the API |
| API4 Unrestricted resource consumption | Rate limits, maximum page sizes, request size limits, timeouts |
| API5 Broken function level authorization | Fallback policy, policies per endpoint group, the endpoint security tests |
| API6 Unrestricted access to sensitive business flows | Stricter limits and bot checks on costly flows |
| API7 Server-side request forgery | Outbound addresses only from configuration |
| API8 Security misconfiguration | Security headers, HTTPS only, no detailed errors outside development, CORS only where needed, [secure Azure defaults](infrastructure-terraform.md#secure-defaults) |
| API9 Improper inventory management | The OpenAPI document; versioning and retirement rules ([API design](../backend/api-design.md#versioning-and-compatibility)) |
| API10 Unsafe consumption of APIs | Typed clients with timeouts and resilience; responses from other services validated like input |

## Review checklist

- [ ] New endpoints and pages require sign-in, or are on the public list with a reason.
- [ ] Every query for user data filters by the current user; another user's record gives 404.
- [ ] No secrets, tokens or personal data in code, settings, tests, logs or the pull request.
- [ ] New personal data is recorded, with its retention.
- [ ] Uploads, redirects and outbound URLs follow the rules above.
- [ ] Packages added or changed are justified ([dependencies](dependencies.md)).
