# API design

The HTTP contract of a backend: URLs, methods, status codes, errors, validation, JSON, lists, retries, concurrency, versioning and documentation. How endpoints are written is in [codebase-rules.md](codebase-rules.md#endpoints); security controls in [security.md](../platform/security.md).

Sources: [Microsoft REST API guidelines](https://github.com/microsoft/api-guidelines), Google's [API improvement proposals](https://google.aip.dev/), [Zalando RESTful API guidelines](https://opensource.zalando.com/restful-api-guidelines/), [RFC 9110](https://www.rfc-editor.org/rfc/rfc9110) (HTTP semantics), [RFC 9457](https://www.rfc-editor.org/rfc/rfc9457) (problem details), and the [OWASP API Security Top 10 (2023)](https://api-security.owasp.org/editions/2023/en/0x11-t10/).

## URLs

| Rule | Example |
|------|---------|
| Resources are plural nouns in lower case, words joined with hyphens | `/orders`, `/order-lines` |
| An item is its collection plus its id | `/orders/{orderId}` |
| Nest one level at most, for things that only exist inside their parent | `/orders/{orderId}/lines` |
| An action that isn't create, read, update or delete is a POST to a verb under the item | `POST /orders/{orderId}/cancel` |
| Query parameters are camelCase | `/orders?pageSize=50&status=placed` |
| Admin-only routes sit under `/admin`, with an admin policy on the group | `/admin/orders` |

- **Do** scope collections to the signed-in user by default: `GET /orders` returns the caller's orders. Another user's data is only reachable through admin routes.
- **Never** put verbs in resource names (`/getOrders`), file extensions (`/orders.json`), trailing slashes or personal data (emails, names) in URLs. URLs end up in logs, browser history and analytics.
- **Do** use GUIDs as ids in URLs. **Never** expose sequential numbers for records users own: they let anyone guess other records.

## Methods and status codes

| Method | Use | Success |
|--------|-----|---------|
| `GET` | Read; never changes anything | `200` with the resource; a list with nothing in it is `200` with no items, never `404` |
| `POST` on a collection | Create | `201` with a `Location` header and the created resource |
| `POST` on an action | Run the action | `200` with a body, or `204` when there's nothing to return |
| `PUT` | Replace a resource the client sends whole | `200` with the resource, or `204` |
| `PATCH` | Change some fields, with `application/merge-patch+json` | `200` with the resource. **Avoid** until a client needs it: prefer actions and `PUT`. |
| `DELETE` | Remove | `204`; a second delete of the same item is `404` |

| Status | When |
|--------|------|
| `400 Bad Request` | The input is invalid: field errors from validation, or a rule the handler checks (`Error.Validation`) |
| `401 Unauthorized` | No valid sign-in. The authentication middleware sends it. |
| `403 Forbidden` | Signed in, but not allowed: a missing role or policy, or `Error.Forbidden` |
| `404 Not Found` | No such record, or one the caller may not see |
| `409 Conflict` | The request clashes with the current state: a duplicate, the wrong status, a stale version |
| `412 Precondition Failed` | An `If-Match` ETag no longer matches (only for APIs that use ETags) |
| `413 Content Too Large`, `415 Unsupported Media Type` | Sent by the framework |
| `429 Too Many Requests` | Rate limit reached. Set `RejectionStatusCode` to 429; the rate limiter's default is 503. |
| `500 Internal Server Error` | A bug or failed infrastructure. The body says nothing about the cause. |
| `503 Service Unavailable` | A dependency is down; the ready health check fails too |

- **Do** use `400` for every validation failure. **Avoid** `422`: mixing the two makes clients handle both for the same problem.
- **Do** keep requests short. Azure App Service ends a request after 230 seconds; work that may take more than a few seconds is a [long-running operation](#long-running-operations).

## Errors

Every error response is a [problem details](https://www.rfc-editor.org/rfc/rfc9457) document (`application/problem+json`), produced by `AddProblemDetails()`, `UseExceptionHandler()`, `UseStatusCodePages()` and the [`ToProblem()`](codebase-rules.md#results-and-errors) mapping. These are real responses from the sample API:

```json
{
  "type": "https://tools.ietf.org/html/rfc9110#section-15.5.10",
  "title": "Conflict",
  "status": 409,
  "detail": "Only a placed order can be cancelled.",
  "code": "order.not_cancellable",
  "traceId": "00-d8d6fa574dead5d8b2044419dfd0c34c-f1236313336167a6-02"
}
```

```json
{
  "type": "https://tools.ietf.org/html/rfc9110#section-15.5.1",
  "title": "One or more validation errors occurred.",
  "status": 400,
  "errors": {
    "Reference": ["The Reference field is required."],
    "Total": ["The field Total must be between 0.01 and 1000000."]
  },
  "traceId": "00-3c1b8a6df61c4ed4e63e7409ed49a1b8-d39bc516b1e62eaa-02"
}
```

- **Do** include the `code` extension for every error a handler returns. Clients branch on `status` and `code`; `title` and `detail` are for people and may change.
- **Do** keep the `traceId`. Support staff search the logs with it ([observability](../platform/observability.md#correlation)).
- **Never** return exception messages, stack traces, SQL, or another user's data in an error. In production the exception handler returns only the status, title and trace id.
- Validation error keys are the C# property names (`Reference`, `PageSize`), while JSON bodies are camelCase. Clients match keys without regard to case.

## Validation

Two layers, each doing what it's good at:

1. **At the endpoint**, before the handler runs: `builder.Services.AddValidation()` checks the data annotations on request bodies, route values and `[AsParameters]` query records, and returns the 400 above. It covers required fields, lengths, ranges, formats and sizes.
2. **In the handler**: rules that need data or compare fields ("you already have an order with this reference", "the end date is before the start date") return `Error.Validation` or `Error.Conflict` with a code.

- **Do** put a limit on everything a client sends: string lengths (`[StringLength]`), number ranges (`[Range]`), collection sizes (`[MaxLength]` on lists), page sizes.
- **Never** use the C# `required` keyword on a type bound from a request body. System.Text.Json rejects a body with a missing required member before validation runs, so the client gets a 400 with no field errors. Use `[Required]` with a default value (`= string.Empty`).
- **Do** bind only what the client may set. A request type has no `Id`, `Status`, `CreatedAt`, owner or role fields unless the client legitimately chooses them, so extra JSON properties can't change them (mass assignment).

## JSON

- **Do** use System.Text.Json with the web defaults: camelCase property names, case-insensitive reading. **Never** add Newtonsoft.Json to a new project.
- **Do** send enums as strings: `ConfigureHttpJsonOptions(options => options.SerializerOptions.Converters.Add(new JsonStringEnumConverter()))`. Clients must accept enum values they don't know, so adding one isn't a breaking change.
- **Do** send moments as ISO 8601 with an offset (`2026-12-01T09:30:00+00:00`, from `DateTimeOffset`), calendar dates as `2026-12-01` (`DateOnly`) and durations as numbers with the unit in the name (`timeoutSeconds`).
- **Do** send money as a JSON number from a `decimal`, with a `currency` field (ISO 4217, such as `GBP`) when more than one currency is possible.
- **Never** wrap responses in an envelope (`{ "success": true, "data": … }`). The status code says whether it worked; problem details describe failures.
- **Do** return lists inside an object (`{ "items": [...], "totalCount": 3 }`), so paging fields can be added without breaking clients.

## Lists, paging, filtering and sorting

Every list endpoint is bounded. The sample `GET /orders` takes `page` (default 1) and `pageSize` (default 20, at most 100):

```csharp
public sealed record GetOrdersRequest(
    [property: Range(1, 10_000)] int Page = 1,
    [property: Range(1, 100)] int PageSize = 20) : IRequest<Result<GetOrdersResponse>>;

public sealed record GetOrdersResponse(IReadOnlyList<GetOrdersItem> Items, int Page, int PageSize, int TotalCount);
```

| Paging | Use for | How |
|--------|---------|-----|
| By page number | Admin tables, short lists, anything shown with page numbers | `page`, `pageSize`, `totalCount`; `Skip` and `Take` in the query |
| By key | Long or endless lists (feeds, exports, sync) | The client sends the last item's sort key (`after`); the query takes rows after it. No count, no skipping, stable while rows are added. |

- **Do** sort by a unique key last (`OrderByDescending(CreatedAt).ThenBy(Id)`), so pages never repeat or skip rows.
- **Do** accept sort fields and filters from an allow-list of names; never build queries from raw client strings.
- **Do** give list items only the fields a list shows. The full record comes from the item's own endpoint.
- **Consider** a shared `PagedResult<TItem>` in `Application/Common/` once several list use cases return the same paging fields.

## Retries and idempotency

Clients and networks retry. Design so a repeated request does no harm.

- `GET`, `PUT` and `DELETE` are idempotent by definition: repeating them leaves the same state.
- **Do** protect creating requests that people or networks may repeat (orders, payments, sign-ups) with a natural key the client chooses (the sample's order `Reference` is unique per customer, so a repeat gets 409), or an `Idempotency-Key` header: store each key with its response for 24 hours and return the stored response for a repeat.
- **Do** make actions safe to repeat when that's natural: cancelling a cancelled order returns a clear 409, never a second side effect.

## Concurrency

When two people may edit the same record (admin data, shared documents), last-write-wins silently loses one person's change. Use optimistic concurrency:

- The entity has a `rowversion` column ([data access](data-access-ef-core.md#concurrency)).
- `GET` returns it as `version` (a base64 string); the update request sends it back.
- When it no longer matches, EF Core throws `DbUpdateConcurrencyException`, and the [exception handler](codebase-rules.md#results-and-errors) returns 409 asking the user to reload.

Public APIs may use the HTTP form instead: `ETag` on `GET`, `If-Match` required on updates, `412` when it doesn't match.

## Long-running operations

- **Do** return `202 Accepted` with a `Location` header for work that takes more than a few seconds (reports, imports, bulk changes). The request queues the work; a background job or function does it; `GET` on the location returns its status and, when done, a link to the result.
- **Never** hold a request open while waiting for slow work, and never start it with `Task.Run` ([background work](codebase-rules.md#background-work)).

## Who calls the API

Decide the clients when the API is created, and network access when its hosting is chosen; record both in the project's decision records:

| Decision | Options | What follows |
|----------|---------|--------------|
| **Clients** | **Own apps only**: the product's own frontends, admin tools, jobs and functions, deployed by the same team | No versioning; every change stays backward compatible for one release ([versioning](#versioning-and-compatibility)); OpenAPI in development only |
| | **External clients too**: partners, mobile apps that users don't update at once, public integrations | Versioned URLs, announced retirement, a published OpenAPI document, rate limits per client ([rate limits](#rate-limits)) |
| **Network** | **Restricted to your network**: only the product's own servers can reach the API | App Service access restrictions deny everything but the callers' subnet ([Terraform](../platform/infrastructure-terraform.md#an-api-restricted-to-your-network)) |
| | **Open to the internet** | Reachable from anywhere; every request still needs sign-in |

- **Do** restrict the API to your network when every caller runs on a server in your Azure network: Blazor Server (F1), F3's server, jobs and functions with virtual network integration. It's a second layer, not a replacement: requests still need a valid token.
- The API must stay **open** when browsers or devices call it directly: standalone WebAssembly (F2), MAUI (F5), external clients. Restrict it then only if every user is on the company network or VPN.

## Versioning and compatibility

Most of our APIs serve our own frontends, which deploy with the API. For those:

- **Do** keep every change backward compatible for one release, and deploy the API before the apps that call it. The old frontend keeps working until it's replaced.
- **Never** version these APIs. Versions cost every endpoint a second code path.

When outside clients call the API (partners, or mobile apps that users don't update at once):

- **Do** put the major version in the URL (`/v1/orders`) using [`Asp.Versioning.Http`](https://github.com/dotnet/aspnet-api-versioning), and support the previous version for a period announced in advance (at least six months for mobile apps).
- **Do** announce retirement with the `Deprecation` and `Sunset` ([RFC 8594](https://www.rfc-editor.org/rfc/rfc8594)) response headers before switching a version off.

| Compatible | Breaking |
|------------|----------|
| A new endpoint | Removing or renaming an endpoint, field or query parameter |
| A new optional request field | A new required request field, or tighter validation on an existing one |
| A new response field | Changing a field's type or meaning |
| A new enum value (clients tolerate unknown values) | Changing a status code or an error `code` |

## OpenAPI

```csharp
builder.Services.AddOpenApi();
// ...
if (app.Environment.IsDevelopment())
{
    app.MapOpenApi().AllowAnonymous();
    app.MapScalarApiReference().AllowAnonymous();
}
```

- **Do** describe the API with ASP.NET Core's built-in OpenAPI document (`/openapi/v1.json`) and browse it with [Scalar](https://github.com/scalar/scalar) in development. **Avoid** Swashbuckle in new projects.
- **Do** let the code produce an accurate document: `TypedResults` with `Results<...>` unions, `WithName`, `WithTags` and data annotations describe every response and field without extra attributes.
- **Do** publish the document outside development only when outside clients need it, behind sign-in if they're known partners.
- **Consider** generating the document at build time (`Microsoft.Extensions.ApiDescription.Server`) and committing it, so every pull request shows contract changes in its diff, and generating typed clients for the frontends from it ([frontend architecture](../frontend/blazor-architecture.md#contracts-between-the-api-and-the-frontends)).

## Health endpoints

```csharp
builder.Services.AddHealthChecks().AddDbContextCheck<AppDbContext>(tags: ["ready"]);
// ...
app.MapHealthChecks("/health/live", new HealthCheckOptions { Predicate = _ => false }).AllowAnonymous();
app.MapHealthChecks("/health/ready", new HealthCheckOptions { Predicate = check => check.Tags.Contains("ready") }).AllowAnonymous();
```

- `/health/live` runs no checks: it answers while the process can serve requests. A platform restarts the app when it fails.
- `/health/ready` checks what the app can't work without (the database). The deployment waits for it, and load balancers stop sending traffic while it fails.
- **Never** check optional or outside services in `ready` (an email provider being down shouldn't take the app out of rotation), and never return details in the response.

## Rate limits

```csharp
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.AddPolicy(RateLimitPolicies.PerUser, httpContext => RateLimitPartition.GetTokenBucketLimiter(
        httpContext.User.FindFirstValue("oid") ?? httpContext.Connection.RemoteIpAddress?.ToString() ?? "unknown",
        _ => new TokenBucketRateLimiterOptions
        {
            TokenLimit = 60,
            TokensPerPeriod = 60,
            ReplenishmentPeriod = TimeSpan.FromMinutes(1),
            QueueLimit = 0,
        }));
});
// ...
app.UseRateLimiter();
```

- **Do** rate-limit every group per user (per IP for anonymous endpoints), with stricter limits on expensive or abusable endpoints: sign-up, password and email flows, search, AI calls, exports.
- The built-in limiter counts per instance. With several instances, the real limit is the configured one times the instance count; set it with that in mind, or rate-limit at the edge (Azure Front Door or API Management) when it must be exact.

## Incoming webhooks

Payment and email providers call back with events.

- **Do** verify the signature on every call with the provider's SDK or its documented scheme (an HMAC of the raw body with a shared secret, compared in constant time), and reject old timestamps to stop replays.
- **Do** record each event's id and ignore ids already processed: providers deliver events more than once.
- **Do** answer `2xx` quickly and do the work afterwards, through a queue, so the provider doesn't time out and retry.
- Webhook endpoints allow anonymous calls, so they are on the anonymous allow-list test ([security](../platform/security.md#authorization)) and their signature check is their authentication.
