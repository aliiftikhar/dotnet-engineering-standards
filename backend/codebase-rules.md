# Backend codebase rules

How the code inside a backend is written: use cases, handlers, results, repositories, services, endpoints, dependency injection, configuration, time, background work, outbound calls and caching. The layers and projects are in [architecture.md](architecture.md); naming and C# style in [csharp-style.md](../csharp-style.md); HTTP contracts in [api-design.md](api-design.md); EF Core in [data-access-ef-core.md](data-access-ef-core.md).

The code samples were compiled on .NET 11 with warnings as errors. All but the caching example come from a sample solution whose unit and integration tests pass.

## Use cases

A use case is one thing a user or system can do: place an order, cancel it, list orders. Each has its own folder.

```text
Application/UseCases/Orders/CreateOrder/
  CreateOrderRequest.cs        what the caller sends; implements IRequest<Result<CreateOrderResponse>>
  CreateOrderResponse.cs       what the caller gets back, and any row types it nests
  CreateOrderHandler.cs        the whole story of the use case
  ICreateOrderRepository.cs    the database operations this use case needs, and nothing else
Infrastructure/Persistence/Repositories/
  CreateOrderRepository.cs     the EF Core implementation
Api/Endpoints/
  OrderEndpoints.cs            maps POST /orders to the request
tests/Acme.Application.UnitTests/UseCases/Orders/CreateOrder/
  CreateOrderHandlerTests.cs
```

### Adding a use case

1. Create `UseCases/<Area>/<UseCase>/`, named verb + noun (`CancelOrder`, `GetOrders`).
2. Add `<UseCase>Request` implementing `IRequest<Result<<UseCase>Response>>` (or `IRequest<Result<Unit>>` when it returns nothing).
3. Add `<UseCase>Response` with only the fields the caller uses.
4. Add `I<UseCase>Repository` with the database operations the handler needs.
5. Add `<UseCase>Handler`.
6. Add `<UseCase>Repository` in `Infrastructure/Persistence/Repositories/` and register it in `AddInfrastructure`.
7. Map the endpoint in the area's endpoint module.
8. Add `<UseCase>HandlerTests` covering every category in [testing](testing.md#what-every-handler-test-file-covers), and an integration test for the endpoint.
9. Build and run all tests.

### Requests

```csharp
public sealed record CreateOrderRequest : IRequest<Result<CreateOrderResponse>>
{
    [Required]
    [StringLength(50)]
    public string Reference { get; init; } = string.Empty;

    [Range(0.01, 1_000_000)]
    public decimal Total { get; init; }
}
```

- **Do** make requests `sealed record`s. Use positional records for requests built from route values and query strings (`GetOrderRequest(Guid OrderId)`), and init-only properties for request bodies.
- **Do** describe input rules with data annotations, so the endpoint rejects bad input before the handler runs ([API design](api-design.md#validation)). Put attributes on positional record parameters with `property:` (`[property: Range(1, 100)] int PageSize = 20`).
- **Never** take the user's identity, role or tenant from the request. The handler gets them from `ICurrentUser`.
- **Never** use a request or response of another use case, even when the fields match.

### Responses

```csharp
public sealed record CreateOrderResponse(Guid Id, string Reference, decimal Total, OrderStatus Status, DateTimeOffset CreatedAt);
```

- **Do** return only what the caller uses. **Never** return an entity: a new column would leak to every client, and the API contract would change with every database change.
- **Do** put the row types a response nests in the response's file (`GetOrdersItem` next to `GetOrdersResponse`).
- **Do** use domain enums in responses when the caller needs the value; they're sent as strings.

### Where supporting types live

A type that only one use case needs lives in that use case's folder. It moves when a second use case genuinely needs it, never "just in case":

| Kind of type | Moves to |
|--------------|----------|
| Entity, enum, value object, or a rule about them | `Application/Domain/<Area>/` (a method on the entity when it guards the entity's state) |
| Logic that needs other services, shared by handlers | `Application/Services/` |
| Interface for an outside service (email, payments, storage) | `Application/Services/` |
| Result types, behaviors, `ICurrentUser` | `Application/Common/` |

**Never** import from another use case's folder; the architecture tests fail if you do. A request or response never moves: if two handlers need the same logic, it moves to a service both call.

## Handlers

The handler tells the use case's whole story, in this order: guard the request, identify the user, load, check existence, apply business rules, change, save once, map the response.

```csharp
public sealed class CreateOrderHandler(
    ICreateOrderRepository repository,
    ICurrentUser currentUser,
    TimeProvider timeProvider) : IRequestHandler<CreateOrderRequest, Result<CreateOrderResponse>>
{
    public async ValueTask<Result<CreateOrderResponse>> Handle(CreateOrderRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);

        if (await repository.CustomerHasOrderWithReferenceAsync(currentUser.Id, request.Reference, cancellationToken))
        {
            return Error.Conflict("order.reference_in_use", $"You already have an order with reference '{request.Reference}'.");
        }

        var order = new Order
        {
            CustomerId = currentUser.Id,
            Reference = request.Reference,
            Total = request.Total,
            Status = OrderStatus.Placed,
            CreatedAt = timeProvider.GetUtcNow(),
        };

        repository.AddOrder(order);
        await repository.SaveChangesAsync(cancellationToken);

        return new CreateOrderResponse(order.Id, order.Reference, order.Total, order.Status, order.CreatedAt);
    }
}
```

An update loads the tracked entity, checks the rules, changes properties and saves:

```csharp
public sealed class CancelOrderHandler(ICancelOrderRepository repository, ICurrentUser currentUser)
    : IRequestHandler<CancelOrderRequest, Result<Unit>>
{
    public async ValueTask<Result<Unit>> Handle(CancelOrderRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);

        var order = await repository.GetCustomerOrderForUpdateAsync(request.OrderId, currentUser.Id, cancellationToken);
        if (order is null)
        {
            return Error.NotFound("order.not_found", "The order was not found.");
        }

        if (order.Status != OrderStatus.Placed)
        {
            return Error.Conflict("order.not_cancellable", "Only a placed order can be cancelled.");
        }

        order.Status = OrderStatus.Cancelled;
        await repository.SaveChangesAsync(cancellationToken);

        return Unit.Value;
    }
}
```

- **Do** make every decision in the handler, where readers look for it: existence checks, ownership, eligibility, duplicates, what to return when nothing needs doing. **Never** hide a decision in a repository.
- **Do** load data the user may not see as if it didn't exist: query by id *and* owner, and return not found. Saying "forbidden" would confirm the record exists.
- **Do** save once, at the end, with `SaveChangesAsync`. One save is one transaction, so the use case either happens or doesn't.
- **Do** return an `Error` for an expected failure; throw only for bugs and broken infrastructure ([results and errors](#results-and-errors)).
- **Do** keep a handler readable top to bottom. When it grows past a screen, extract private methods named after the step, a method on the entity, or a service.
- **Do** put a rule on the entity (`order.CanBeCancelled()`) once a second use case must obey it. Until then it stays in the handler.
- **Never** use `HttpContext`, `IConfiguration` or the `DbContext` in a handler. They come through `ICurrentUser`, options and the repository.
- **Never** send another request from a handler ([architecture](architecture.md#rules)).

## Results and errors

Expected failures are values, not exceptions: the handler returns them, the endpoint maps them to HTTP, and the unit tests assert on them.

```csharp
public enum ErrorType
{
    Validation,
    NotFound,
    Conflict,
    Forbidden,
}

public sealed record Error(ErrorType Type, string Code, string Message)
{
    public static Error Validation(string code, string message) => new(ErrorType.Validation, code, message);

    public static Error NotFound(string code, string message) => new(ErrorType.NotFound, code, message);

    public static Error Conflict(string code, string message) => new(ErrorType.Conflict, code, message);

    public static Error Forbidden(string code, string message) => new(ErrorType.Forbidden, code, message);
}

public sealed class Result<TValue>
{
    private Result(TValue value)
    {
        Value = value;
        IsSuccess = true;
    }

    private Result(Error error)
    {
        Error = error;
    }

    [MemberNotNullWhen(true, nameof(Value))]
    [MemberNotNullWhen(false, nameof(Error))]
    public bool IsSuccess { get; }

    public TValue? Value { get; }

    public Error? Error { get; }

    public static implicit operator Result<TValue>(TValue value) => new(value);

    public static implicit operator Result<TValue>(Error error) => new(error);
}
```

Handlers return either a value or an error, and the implicit conversions keep that short: `return response;` or `return Error.NotFound(...)`. A use case that returns no data returns `Result<Unit>` and ends with `return Unit.Value;` (`Unit` comes from Mediator).

| Situation | Do | HTTP |
|-----------|----|------|
| Input breaks a rule the attributes can't express (an end date before a start date) | `Error.Validation` | 400 |
| The record doesn't exist, or the user may not see it | `Error.NotFound` | 404 |
| The request clashes with the current state (a duplicate, the wrong status) | `Error.Conflict` | 409 |
| The user is known but not allowed to do this | `Error.Forbidden` | 403 |
| A null request, a missing signed-in user, a broken invariant | Throw (`ArgumentNullException`, `InvalidOperationException`) | 500 |
| A database or network failure | Let it throw | 500, or 409 for database conflicts |

- **Do** give each error a stable code, `area.reason` in lower snake case (`order.not_cancellable`). Clients may branch on codes, so changing one is a breaking change. Messages are for people and may change.
- **Do** write messages a user can act on, with no internal detail (table names, stack traces, other users' data).
- **Never** catch an exception to turn it into a result inside a handler, except a specific, expected one from an outside service that the use case has a decision for.

The endpoint maps an error to [problem details](api-design.md#errors):

```csharp
internal static class ErrorExtensions
{
    public static ProblemHttpResult ToProblem(this Error error)
    {
        var statusCode = error.Type switch
        {
            ErrorType.Validation => StatusCodes.Status400BadRequest,
            ErrorType.NotFound => StatusCodes.Status404NotFound,
            ErrorType.Conflict => StatusCodes.Status409Conflict,
            ErrorType.Forbidden => StatusCodes.Status403Forbidden,
            _ => StatusCodes.Status500InternalServerError,
        };

        return TypedResults.Problem(
            detail: error.Message,
            statusCode: statusCode,
            extensions: new Dictionary<string, object?> { ["code"] = error.Code });
    }
}
```

Unexpected exceptions reach `UseExceptionHandler()`, which logs them and returns a 500 problem with no details. Database conflicts that a handler can't prevent, because two requests raced, become 409s through an exception handler:

```csharp
// Turns database conflicts that a handler can't prevent (two requests racing) into 409 responses.
internal sealed class DatabaseConflictExceptionHandler(IProblemDetailsService problemDetailsService) : IExceptionHandler
{
    private const int DuplicateKeyInUniqueIndex = 2601;
    private const int DuplicateKeyInUniqueConstraint = 2627;

    public async ValueTask<bool> TryHandleAsync(HttpContext httpContext, Exception exception, CancellationToken cancellationToken)
    {
        var detail = exception switch
        {
            DbUpdateConcurrencyException => "Someone else changed this record. Reload it and try again.",
            DbUpdateException { InnerException: SqlException { Number: DuplicateKeyInUniqueIndex or DuplicateKeyInUniqueConstraint } }
                => "A record with the same details already exists.",
            _ => null,
        };
        if (detail is null)
        {
            return false;
        }

        httpContext.Response.StatusCode = StatusCodes.Status409Conflict;
        return await problemDetailsService.TryWriteAsync(new ProblemDetailsContext
        {
            HttpContext = httpContext,
            Exception = exception,
            ProblemDetails =
            {
                Status = StatusCodes.Status409Conflict,
                Detail = detail,
            },
        });
    }
}
```

Register it with `builder.Services.AddExceptionHandler<DatabaseConflictExceptionHandler>();`. The handler's own duplicate check gives the friendly error; the unique index and this handler cover the race.

## Repositories

A repository holds the database operations of one use case. It is a thin, literal layer over EF Core: each method does what its name says and nothing else.

```csharp
internal sealed class GetOrderRepository(AppDbContext context) : IGetOrderRepository
{
    public Task<Order?> GetCustomerOrderAsync(Guid orderId, string customerId, CancellationToken cancellationToken) =>
        context.Orders
            .AsNoTracking()
            .FirstOrDefaultAsync(order => order.Id == orderId && order.CustomerId == customerId, cancellationToken);
}

internal sealed class CancelOrderRepository(AppDbContext context) : ICancelOrderRepository
{
    public Task<Order?> GetCustomerOrderForUpdateAsync(Guid orderId, string customerId, CancellationToken cancellationToken) =>
        context.Orders.FirstOrDefaultAsync(order => order.Id == orderId && order.CustomerId == customerId, cancellationToken);

    public Task SaveChangesAsync(CancellationToken cancellationToken) => context.SaveChangesAsync(cancellationToken);
}
```

- **Do** give every use case its own repository interface, in the use case's folder, even when two use cases run the same query. Each can then change without affecting the other.
- **Do** make implementations `internal sealed`, in `Infrastructure/Persistence/Repositories/`, registered as scoped.
- **Do** name methods after the operation, with the filters they apply in the name:

| Pattern | Does | Example |
|---------|------|---------|
| `Get<Thing>Async` | Reads without tracking (`AsNoTracking`), or projects to the use case's own type | `GetCustomerOrderAsync(orderId, customerId)` |
| `Get<Thing>ForUpdateAsync` | Reads tracked entities the handler will change | `GetCustomerOrderForUpdateAsync` |
| `Count<Things>Async`, `<Condition>Async` returning `bool` | Counts or checks existence | `CountCustomerOrdersAsync`, `CustomerHasOrderWithReferenceAsync` |
| `Add<Thing>` | Adds a new entity to the context; doesn't save | `AddOrder` |
| `Remove<Thing>` | Marks a loaded entity for deletion; doesn't save | `RemoveOrder` |
| `<Verb><Things><Condition>Async` | A set-based update or delete (`ExecuteUpdateAsync`, `ExecuteDeleteAsync`) that runs immediately | `CancelDraftOrdersCreatedBeforeAsync` |
| `SaveChangesAsync` | Saves everything the handler changed | |

- **Do** filter in the query and select only the columns the caller uses, as long as the name says what the filter is: `GetCustomerOrdersNewestFirstAsync` may filter by customer and sort; a filter the name doesn't mention is hidden logic.
- **Never** put business decisions in a repository: eligibility rules, duplicate handling, silent no-ops, retries, swallowed exceptions.
- **Never** call `Update()`, `UpdateRange()` or set `EntityState.Modified` on an existing row ([data access](data-access-ef-core.md#saving)).
- **Never** return `IQueryable`. Return `T?`, `List<T>`, a number or a `bool`.

A list query projects straight into the use case's row type:

```csharp
internal sealed class GetOrdersRepository(AppDbContext context) : IGetOrdersRepository
{
    public Task<List<GetOrdersItem>> GetCustomerOrdersNewestFirstAsync(string customerId, int skip, int take, CancellationToken cancellationToken) =>
        context.Orders
            .Where(order => order.CustomerId == customerId)
            .OrderByDescending(order => order.CreatedAt)
            .ThenBy(order => order.Id)
            .Skip(skip)
            .Take(take)
            .Select(order => new GetOrdersItem(order.Id, order.Reference, order.Total, order.Status, order.CreatedAt))
            .ToListAsync(cancellationToken);

    public Task<int> CountCustomerOrdersAsync(string customerId, CancellationToken cancellationToken) =>
        context.Orders.CountAsync(order => order.CustomerId == customerId, cancellationToken);
}
```

Repositories have no unit tests (they would only test mocks of EF Core); the integration tests run them against SQL Server ([testing](testing.md#integration-tests)).

## Services

### Outside services

Anything outside the process (email, payments, storage, AI models, other APIs) sits behind an interface that Application owns and Infrastructure implements.

```csharp
// Application/Services/IEmailSender.cs
public interface IEmailSender
{
    Task SendAsync(string to, string subject, string htmlBody, CancellationToken cancellationToken);
}

// Infrastructure/Email/EmailSender.cs
internal sealed class EmailSender(HttpClient httpClient, IOptions<EmailOptions> options) : IEmailSender
{
    public async Task SendAsync(string to, string subject, string htmlBody, CancellationToken cancellationToken)
    {
        var message = new { From = options.Value.FromAddress, To = to, Subject = subject, Html = htmlBody };
        using var response = await httpClient.PostAsJsonAsync("emails", message, cancellationToken);
        response.EnsureSuccessStatusCode();
    }
}
```

- **Do** shape the interface around what the application needs, not around the vendor's API, so changing vendor changes one class.
- **Do** put the interface in the use case folder while one use case uses it, and in `Application/Services/` once two do.
- **Do** keep vendor types (SDK models, exceptions) inside Infrastructure.

### Shared application logic

When two handlers need the same logic, it becomes a class in `Application/Services/` that both call, registered as scoped. Give it an interface only when the handlers' tests need to replace it, typically because it calls a repository or an outside service. Logic that needs nothing but its inputs is better as a method on an entity or a static method in `Domain/`.

## Endpoints

Each area has one endpoint module that maps its routes and turns results into HTTP responses.

```csharp
internal static class OrderEndpoints
{
    public static IEndpointRouteBuilder MapOrderEndpoints(this IEndpointRouteBuilder app)
    {
        var orders = app.MapGroup("/orders")
            .WithTags("Orders")
            .RequireAuthorization()
            .RequireRateLimiting(RateLimitPolicies.PerUser);

        orders.MapGet("/", GetOrdersAsync).WithName("GetOrders");
        orders.MapPost("/", CreateOrderAsync).WithName("CreateOrder");
        orders.MapGet("/{orderId:guid}", GetOrderAsync).WithName("GetOrder");
        orders.MapPost("/{orderId:guid}/cancel", CancelOrderAsync).WithName("CancelOrder");

        return app;
    }

    private static async Task<Results<Ok<GetOrdersResponse>, ProblemHttpResult>> GetOrdersAsync(
        [AsParameters] GetOrdersRequest request,
        ISender sender,
        CancellationToken cancellationToken)
    {
        var result = await sender.Send(request, cancellationToken);
        return result.IsSuccess ? TypedResults.Ok(result.Value) : result.Error.ToProblem();
    }

    private static async Task<Results<Created<CreateOrderResponse>, ProblemHttpResult>> CreateOrderAsync(
        CreateOrderRequest request,
        ISender sender,
        CancellationToken cancellationToken)
    {
        var result = await sender.Send(request, cancellationToken);
        return result.IsSuccess
            ? TypedResults.Created($"/orders/{result.Value.Id}", result.Value)
            : result.Error.ToProblem();
    }

    private static async Task<Results<NoContent, ProblemHttpResult>> CancelOrderAsync(
        Guid orderId,
        ISender sender,
        CancellationToken cancellationToken)
    {
        var result = await sender.Send(new CancelOrderRequest(orderId), cancellationToken);
        return result.IsSuccess ? TypedResults.NoContent() : result.Error.ToProblem();
    }

    // GetOrderAsync follows the same pattern.
}
```

- **Do** use minimal APIs with one `Map<Area>Endpoints` extension per area in `Api/Endpoints/`, called from `Program.cs`. `Program.cs` holds wiring only.
- **Do** write each endpoint as a `private static` method named `<UseCase>Async`, returning `TypedResults` with a `Results<...>` union. The union documents every response in OpenAPI and the compiler checks it.
- **Do** keep endpoints to three steps: bind, send, map. No logic, no database, no `try`/`catch`.
- **Do** call `RequireAuthorization()` on every group, with a policy when the area needs a role. The fallback policy catches anything that slips through, and a test checks both ([security](../platform/security.md#authorization)).
- **Do** name every endpoint with `WithName("<UseCase>")`; it becomes the OpenAPI operation id that generated clients use.
- **Do** take route values as parameters (`Guid orderId`) with a route constraint (`{orderId:guid}`), query strings through `[AsParameters]` on a request record, and bodies as the request type.

## The current user

```csharp
// Application/Common/ICurrentUser.cs
public interface ICurrentUser
{
    string Id { get; }
}

// Api/Identity/HttpContextCurrentUser.cs
internal sealed class HttpContextCurrentUser(IHttpContextAccessor httpContextAccessor) : ICurrentUser
{
    // Entra ID's object id: the same for this user in every app in the tenant, and never reused.
    // For another OpenID Connect provider use its stable subject claim, "sub".
    private const string UserIdClaim = "oid";

    public string Id =>
        httpContextAccessor.HttpContext?.User.FindFirst(UserIdClaim)?.Value
        ?? throw new InvalidOperationException("The request has no signed-in user.");
}
```

- **Do** identify users by the identity provider's immutable id. **Never** use an email address or a name: both change, and an email can move to another person ([security](../platform/security.md#identifying-users)).
- **Do** throw when there's no user. Every endpoint that reaches a handler using `ICurrentUser` requires a signed-in user, so a missing one is a bug, not a client error.
- **Do** add members to `ICurrentUser` (such as `IsInRole`) when a handler needs them, not before.

## Dependency injection

| Service | Lifetime | Registered by |
|---------|----------|---------------|
| `DbContext` | Scoped | `AddDbContext` |
| Repositories, application services, `ICurrentUser` | Scoped | `AddScoped` |
| Handlers and behaviors | Scoped | `AddMediator` with `ServiceLifetime.Scoped` |
| Typed HTTP clients | Transient, with pooled handlers | `AddHttpClient<TClient>` |
| `TimeProvider`, Azure SDK clients, other stateless thread-safe services | Singleton | `AddSingleton` |
| Background jobs | Singleton | `AddHostedService` |

- **Do** register application services as scoped by default: one instance per request, sharing the request's `DbContext`.
- **Do** turn on scope and build validation, so a singleton holding a scoped service, or a missing registration, stops the app at startup instead of failing later:

  ```csharp
  builder.Host.UseDefaultServiceProvider(options =>
  {
      options.ValidateScopes = true;
      options.ValidateOnBuild = true;
  });
  ```

- **Do** register Infrastructure's services in one `AddInfrastructure(IConfiguration)` method in Infrastructure, and the host's own services in `Program.cs`. Register each service explicitly, one per line; **avoid** assembly scanning, which hides what is registered.
- **Prefer** constructor injection through primary constructors. **Never** resolve services from `IServiceProvider` in application code.

## Configuration and options

Settings are bound to options classes, validated when the app starts, and injected as `IOptions<T>`.

```csharp
public sealed class EmailOptions
{
    public const string SectionName = "Email";

    [Required]
    [Url]
    public string BaseAddress { get; init; } = string.Empty;

    [Required]
    public string FromAddress { get; init; } = string.Empty;
}
```

```csharp
services.AddOptions<EmailOptions>()
    .BindConfiguration(EmailOptions.SectionName)
    .ValidateDataAnnotations()
    .ValidateOnStart();
```

- **Do** give each section an options class with a `SectionName` constant and data annotations for every rule; add `IValidateOptions<T>` for rules across properties.
- **Do** validate on start, so a missing or wrong setting stops the deployment at its health check instead of failing a user's request later.
- **Never** read `IConfiguration` in handlers or services, and **never** pass a fallback default to `GetValue`. A default in code hides a missing setting and drifts from the configuration files. A required setting has no default; an optional one has a default in its options class and a comment saying why it's optional.
- **Do** keep settings in the right place:

| Setting | Lives in |
|---------|----------|
| Values that are the same everywhere and not secret | `appsettings.json` |
| Values for one environment | App Service application settings or `appsettings.<Environment>.json` |
| Secrets (connection strings with passwords, API keys) | Key Vault, referenced from App Service settings; [user secrets](https://learn.microsoft.com/aspnet/core/security/app-secrets) on developers' machines |
| Values non-developers change often (prices, limits, copy) | The database, with an admin page and an audit trail |

- **Prefer** managed identities to secrets altogether: Azure SQL, Storage and Key Vault accept the app's identity, so there's no password to store ([security](../platform/security.md#secrets)).
- **Do** use `IOptions<T>` by default, and `IOptionsMonitor<T>` only in singletons that must see changes without a restart.

## Logging

Details are in [observability](../platform/observability.md#logging). In code:

- **Do** inject `ILogger<T>` and log with message templates and named placeholders: `LogWarning("Payment {PaymentId} was declined", paymentId)`. Never interpolate (CA2254 is an error).
- **Prefer** `[LoggerMessage]` source-generated methods, as in the samples here: no allocations when the level is off, and the template lives in one place.
- **Never** log personal data, secrets, tokens, or whole request and response bodies.

## Time

- **Do** inject `TimeProvider` (registered once as `builder.Services.AddSingleton(TimeProvider.System)`) and call `GetUtcNow()`. Tests pass a `FakeTimeProvider` from `Microsoft.Extensions.TimeProvider.Testing` and control the clock.
- **Do** store moments as `DateTimeOffset` in UTC ([C# style](../csharp-style.md#dates-times-numbers-and-text)).

## Background work

A background job is a host adapter, like an endpoint: it lives in the host (`Api/BackgroundJobs/`), creates a scope for each run and sends a request.

```csharp
internal sealed partial class ExpireDraftOrdersJob(
    IServiceScopeFactory scopeFactory,
    TimeProvider timeProvider,
    ILogger<ExpireDraftOrdersJob> logger) : BackgroundService
{
    private static readonly TimeSpan s_interval = TimeSpan.FromHours(1);

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(s_interval, timeProvider);
        do
        {
            try
            {
                // A new scope per run: the DbContext and repositories are scoped, this service is a singleton.
                await using var scope = scopeFactory.CreateAsyncScope();
                var sender = scope.ServiceProvider.GetRequiredService<ISender>();
                var result = await sender.Send(new ExpireDraftOrdersRequest(), stoppingToken);
                LogRunFinished(logger, result.Value?.ExpiredCount ?? 0);
            }
            catch (Exception exception) when (exception is not OperationCanceledException)
            {
                LogRunFailed(logger, exception);
            }
        }
        while (await timer.WaitForNextTickAsync(stoppingToken));
    }

    [LoggerMessage(Level = LogLevel.Information, Message = "Expired {ExpiredCount} draft orders")]
    private static partial void LogRunFinished(ILogger logger, int expiredCount);

    [LoggerMessage(Level = LogLevel.Error, Message = "Expiring draft orders failed")]
    private static partial void LogRunFailed(ILogger logger, Exception exception);
}
```

```csharp
// Program.cs. Off unless switched on: every running instance, staging slots included, would run its own copy.
if (builder.Configuration.GetValue<bool>("BackgroundJobs:Enabled"))
{
    builder.Services.AddHostedService<ExpireDraftOrdersJob>();
}
```

- **Do** create a new scope for each run. A job is a singleton; the `DbContext` is scoped and must not live for the life of the app.
- **Do** catch and log failures inside the loop, so one failed run doesn't stop the job. An exception that escapes `ExecuteAsync` stops the whole app (the default `BackgroundServiceExceptionBehavior` is `StopHost`).
- **Do** make every run safe to repeat and safe to run on two instances at once: set-based updates with a condition (as `CancelDraftOrdersCreatedBeforeAsync` does), or claim rows before working on them. See [architecture](architecture.md#other-hosts) for running jobs elsewhere.
- **Never** start work from a request with `Task.Run` or a discarded task. Write it to a queue (a database table or an Azure Storage queue) that a job or a function processes.

## Calling other services over HTTP

```csharp
services.AddHttpClient<IEmailSender, EmailSender>((serviceProvider, httpClient) =>
        httpClient.BaseAddress = new Uri(serviceProvider.GetRequiredService<IOptions<EmailOptions>>().Value.BaseAddress))
    .AddStandardResilienceHandler();
```

- **Do** use typed clients from `IHttpClientFactory`. **Never** create an `HttpClient` per call (it exhausts sockets) or keep one in a static field (it misses DNS changes).
- **Do** add `AddStandardResilienceHandler()` from [`Microsoft.Extensions.Http.Resilience`](https://learn.microsoft.com/dotnet/core/resilience/http-resilience) to every client: timeouts, retries with backoff and a circuit breaker, tuned for HTTP.
- **Do** stop retries for requests that aren't safe to repeat, such as a POST that takes a payment, unless the service supports idempotency keys: `.AddStandardResilienceHandler(options => options.Retry.DisableForUnsafeHttpMethods())`, with `using Microsoft.Extensions.Http.Resilience;`.
- **Do** read the base address and keys from validated options, and keys from Key Vault.
- **Prefer** the vendor's official .NET SDK when one exists and is maintained. Register its client as a singleton; Azure SDK clients are thread-safe and meant to be reused.
- **Avoid** referencing Polly directly; the resilience package wraps it with defaults that suit HTTP.

## Caching

Cache only when a measurement shows a need: a slow query read far more often than its data changes.

```csharp
public sealed class GetProductHandler(IGetProductRepository repository, HybridCache cache)
    : IRequestHandler<GetProductRequest, Result<GetProductResponse>>
{
    private static readonly HybridCacheEntryOptions s_cacheOptions = new() { Expiration = TimeSpan.FromMinutes(10) };

    public async ValueTask<Result<GetProductResponse>> Handle(GetProductRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);

        var product = await cache.GetOrCreateAsync(
            $"products:{request.ProductId}",
            async cancel => await repository.GetProductAsync(request.ProductId, cancel),
            s_cacheOptions,
            cancellationToken: cancellationToken);
        if (product is null)
        {
            return Error.NotFound("product.not_found", "The product was not found.");
        }

        return new GetProductResponse(product.Id, product.Name, product.Price);
    }
}
```

- **Do** use [`HybridCache`](https://learn.microsoft.com/aspnet/core/performance/caching/hybrid) (`builder.Services.AddHybridCache()`): an in-memory cache that stops many requests loading the same entry at once, with an optional shared second level (Redis) when the app runs on several instances.
- **Do** name keys `<area>:<id>` and set an explicit expiry. When the data changes, the handler that changes it removes the key (`cache.RemoveAsync`).
- **Never** cache data for one user under a key without the user's id, and **avoid** caching personal data at all.
- **Do** cache response-shaped data, never tracked entities.

## Review checklist

A pull request that adds or changes a use case:

- [ ] One folder per use case; nothing imported from another use case's folder.
- [ ] The handler tells the whole story; the repository methods are literal, and their names state their filters.
- [ ] Expected failures are `Error`s with stable codes; nothing catches exceptions to hide them.
- [ ] Data is filtered by the current user (or tenant) in the query; another user's record gives 404.
- [ ] No entity in a response; only the fields the caller uses.
- [ ] One `SaveChangesAsync`; no `Update()`.
- [ ] Every async method takes and passes a `CancellationToken`.
- [ ] New settings are in an options class validated on start, and secrets are not in `appsettings.json`.
- [ ] The handler tests cover every category, the endpoint has an integration test, and mutation testing finds no surviving mutants in the changed code.
- [ ] A schema change has its migration, and it is backward compatible with the version in production.
