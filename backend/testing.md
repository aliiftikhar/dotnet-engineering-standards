# Backend testing

Which tests a backend has, how each kind is written, and what must pass before a pull request merges. Frontend tests are in [frontend/testing.md](../frontend/testing.md).

Sources: Microsoft's [unit testing best practices](https://learn.microsoft.com/dotnet/core/testing/unit-testing-best-practices) and [integration tests in ASP.NET Core](https://learn.microsoft.com/aspnet/core/test/integration-tests), [Testcontainers for .NET](https://dotnet.testcontainers.org/), [NUnit](https://docs.nunit.org/), [NetArchTest](https://github.com/BenMorris/NetArchTest) and [Stryker.NET](https://stryker-mutator.io/docs/stryker-net/introduction/).

## Test projects

| Project | Tests | Tools | Speed |
|---------|-------|-------|-------|
| `Acme.Application.UnitTests` | Handlers, domain rules, application services | NUnit, Moq, `FakeTimeProvider` | Milliseconds |
| `Acme.Api.IntegrationTests` | Endpoints over HTTP, repositories, migrations, security rules, against SQL Server | NUnit, `WebApplicationFactory`, Testcontainers | Seconds (Docker) |
| `Acme.ArchitectureTests` | The dependency rule and the use case boundaries | NUnit, NetArchTest | Milliseconds |
| `Acme.Web.Tests` and end-to-end tests | Components and pages | bUnit, Playwright ([frontend testing](../frontend/testing.md)) | |

```bash
dotnet test Acme.slnx                                  # everything; Docker must be running
dotnet test tests/Acme.Application.UnitTests           # one project
dotnet test Acme.slnx --filter "FullyQualifiedName~CreateOrder"
```

All of them run in CI on every pull request, the integration tests included: GitHub's Ubuntu runners have Docker.

## Tools and setup

- **NUnit** with the constraint model (`Assert.That(actual, Is.EqualTo(expected))`) and NUnit.Analyzers, which catch misused assertions at build time.
- **Moq** for test doubles. NSubstitute is an equally good choice; use one per solution.
- **Avoid** FluentAssertions 8 and later, which needs a paid licence for commercial use. NUnit's constraints are enough; if a fluent style is wanted, Shouldly or AwesomeAssertions are free.
- `Microsoft.Extensions.TimeProvider.Testing` for `FakeTimeProvider`.

Each test project has an `AssemblyInfo.cs`:

```csharp
[assembly: FixtureLifeCycle(LifeCycle.InstancePerTestCase)]
[assembly: Parallelizable(ParallelScope.Fixtures)]   // unit tests only
```

With a new instance per test, fields and the constructor set up each test from scratch: no `[SetUp]`, and no state leaking between tests. The project file adds `<Using Include="NUnit.Framework" />`.

## Writing tests

- **Do** name tests `Method_Scenario_Expected`: `Handle_ReferenceAlreadyUsed_ReturnsConflictAndSavesNothing`. The name says what broke without opening the test.
- **Do** lay each test out as arrange, act, assert, separated by blank lines, with no comments marking them.
- **Do** test one behaviour per test. Several assertions about the same outcome are fine.
- **Never** put logic in a test (`if`, loops over cases, calculations of expected values). Use `[TestCase]` for variations and write expected values out.
- **Do** use made-up data only: `"customer-1"`, `"PO-1"`, invented names and emails at `example.com`. **Never** copy production data into tests, fixtures or seed files.
- **Do** keep helpers that build requests or entities in the test class (`NewRequest()`), and move them to a shared builder only when several test classes need them.

## What every handler test file covers

Every handler has a test class named `<Handler>Tests` in the matching folder (`UseCases/Orders/CreateOrder/CreateOrderHandlerTests.cs`). A test checks that no handler is missing one ([architecture tests](#architecture-tests)). Cover each category that applies:

1. **Happy path**: valid input gives the expected result.
2. **Null request**: `Handle(null!, ...)` throws `ArgumentNullException`.
3. **Validation**: each rule the handler checks returns `Error.Validation` with its code.
4. **Ownership and authorization**: the repository is asked for the current user's data; another user's record gives not found; a missing role gives `Error.Forbidden`.
5. **Not found**: the repository returns nothing and the handler returns `Error.NotFound`.
6. **Every business branch**: each condition and each value that changes the outcome.
7. **Side effects**: what is saved or sent, and that nothing is saved or sent when the handler returns an error.
8. **Mapping**: every response field. Compare the whole response record with `Is.EqualTo`, so a new field that isn't mapped fails the test.

```csharp
public sealed class CreateOrderHandlerTests
{
    private const string CustomerId = "customer-1";
    private static readonly DateTimeOffset s_now = new(2026, 12, 1, 9, 30, 0, TimeSpan.Zero);

    private readonly Mock<ICreateOrderRepository> _repository = new();
    private readonly Mock<ICurrentUser> _currentUser = new();
    private readonly FakeTimeProvider _timeProvider = new(s_now);
    private readonly CreateOrderHandler _handler;

    public CreateOrderHandlerTests()
    {
        _currentUser.Setup(user => user.Id).Returns(CustomerId);
        _handler = new CreateOrderHandler(_repository.Object, _currentUser.Object, _timeProvider);
    }

    [Test]
    public async Task Handle_NullRequest_ThrowsArgumentNullException()
    {
        await Assert.ThrowsAsync<ArgumentNullException>(async () => await _handler.Handle(null!, CancellationToken.None));
    }

    [Test]
    public async Task Handle_ReferenceAlreadyUsed_ReturnsConflictAndSavesNothing()
    {
        _repository
            .Setup(repository => repository.CustomerHasOrderWithReferenceAsync(CustomerId, "PO-1", It.IsAny<CancellationToken>()))
            .ReturnsAsync(true);

        var result = await _handler.Handle(NewRequest(), CancellationToken.None);

        Assert.That(result.IsSuccess, Is.False);
        Assert.That(result.Error!.Type, Is.EqualTo(ErrorType.Conflict));
        _repository.Verify(repository => repository.AddOrder(It.IsAny<Order>()), Times.Never);
        _repository.Verify(repository => repository.SaveChangesAsync(It.IsAny<CancellationToken>()), Times.Never);
    }

    [Test]
    public async Task Handle_NewReference_SavesPlacedOrderForCurrentUser()
    {
        Order? added = null;
        _repository.Setup(repository => repository.AddOrder(It.IsAny<Order>())).Callback<Order>(order => added = order);

        var result = await _handler.Handle(NewRequest(), CancellationToken.None);

        Assert.That(result.IsSuccess, Is.True);
        Assert.That(added, Is.Not.Null);
        Assert.That(added!.CustomerId, Is.EqualTo(CustomerId));
        Assert.That(added.Status, Is.EqualTo(OrderStatus.Placed));
        _repository.Verify(repository => repository.SaveChangesAsync(It.IsAny<CancellationToken>()), Times.Once);
    }

    [Test]
    public async Task Handle_NewReference_MapsEveryResponseField()
    {
        var result = await _handler.Handle(NewRequest(), CancellationToken.None);

        Assert.That(result.Value, Is.EqualTo(new CreateOrderResponse(Guid.Empty, "PO-1", 120.50m, OrderStatus.Placed, s_now)));
    }

    private static CreateOrderRequest NewRequest() => new() { Reference = "PO-1", Total = 120.50m };
}
```

### Test doubles

- **Do** replace only what the handler depends on through an interface: repositories, outside services, `ICurrentUser`. Use real entities, real value objects and a `FakeTimeProvider`.
- **Do** assert on results for reads, and verify calls only for side effects (a save, an email sent). Verifying every call ties the test to how the handler works instead of what it does.
- **Never** mock EF Core (`DbSet`, `DbContext`). Repositories are tested against a real database.

## Integration tests

Integration tests start the real API in memory with `WebApplicationFactory`, against a real SQL Server in a container, and call it over HTTP. They test what unit tests can't: routing, binding, validation, authorization, serialization, repositories, SQL and migrations.

One container serves the whole run, and the schema comes from the migrations, so the migrations are tested too:

```csharp
[SetUpFixture]
public sealed class TestEnvironment
{
    private static MsSqlContainer? s_database;

    public static ApiFactory Api { get; private set; } = null!;

    [OneTimeSetUp]
    public static async Task StartAsync()
    {
        s_database = new MsSqlBuilder("mcr.microsoft.com/mssql/server:2025-latest").Build();
        await s_database.StartAsync();

        Api = new ApiFactory(s_database.GetConnectionString());
        await using var scope = Api.Services.CreateAsyncScope();
        await scope.ServiceProvider.GetRequiredService<AppDbContext>().Database.MigrateAsync();
    }

    [OneTimeTearDown]
    public static async Task StopAsync()
    {
        await Api.DisposeAsync();
        if (s_database is not null)
        {
            await s_database.DisposeAsync();
        }
    }
}
```

The factory points the API at the container and replaces sign-in with a test scheme that turns a header into a user:

```csharp
public sealed class ApiFactory(string connectionString) : WebApplicationFactory<Program>
{
    public HttpClient CreateClientFor(string userId)
    {
        var client = CreateClient();
        client.DefaultRequestHeaders.Add(TestAuthHandler.UserHeader, userId);
        return client;
    }

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");
        builder.UseSetting("ConnectionStrings:Database", connectionString);
        builder.ConfigureTestServices(services => services
            .AddAuthentication(TestAuthHandler.SchemeName)
            .AddScheme<AuthenticationSchemeOptions, TestAuthHandler>(TestAuthHandler.SchemeName, _ => { }));
    }
}

internal sealed class TestAuthHandler(IOptionsMonitor<AuthenticationSchemeOptions> options, ILoggerFactory logger, UrlEncoder encoder)
    : AuthenticationHandler<AuthenticationSchemeOptions>(options, logger, encoder)
{
    public const string SchemeName = "Test";
    public const string UserHeader = "X-Test-User";

    protected override Task<AuthenticateResult> HandleAuthenticateAsync()
    {
        if (!Request.Headers.TryGetValue(UserHeader, out var userId))
        {
            return Task.FromResult(AuthenticateResult.NoResult());
        }

        var identity = new ClaimsIdentity([new Claim("oid", userId.ToString())], SchemeName);
        var ticket = new AuthenticationTicket(new ClaimsPrincipal(identity), SchemeName);
        return Task.FromResult(AuthenticateResult.Success(ticket));
    }
}
```

The test scheme exists only in the test project; the API never contains a way to sign in without a real token.

```csharp
public sealed class OrderEndpointsTests
{
    [Test]
    public async Task CreateOrder_NoSignedInUser_Returns401()
    {
        using var client = TestEnvironment.Api.CreateClient();

        using var response = await client.PostAsJsonAsync("/orders", new { reference = "PO-1", total = 10m });

        Assert.That(response.StatusCode, Is.EqualTo(HttpStatusCode.Unauthorized));
    }

    [Test]
    public async Task GetOrder_AnotherCustomersOrder_Returns404()
    {
        using var owner = TestEnvironment.Api.CreateClientFor("customer-d");
        using var otherCustomer = TestEnvironment.Api.CreateClientFor("customer-e");

        using var created = await owner.PostAsJsonAsync("/orders", new { reference = "PO-4", total = 5m });
        using var fetched = await otherCustomer.GetAsync(created.Headers.Location);

        Assert.That(fetched.StatusCode, Is.EqualTo(HttpStatusCode.NotFound));
    }
}
```

- **Do** test each endpoint for: no sign-in (401), invalid input (400 with field errors), success (status, body and `Location`), the expected errors (404, 409), and another user's data (404).
- **Do** give each test its own users and data (`customer-d`, `PO-4`), so tests don't depend on each other or on order, and nothing needs cleaning up. Where tests must start from an empty database, reset it between tests with [Respawn](https://github.com/jbogard/Respawn).
- **Do** run integration tests one at a time within the project (no `Parallelizable` attribute): they share one database and one app.
- **Do** test every repository through a real database: through its endpoint, or directly from a scope (`TestEnvironment.Api.Services.CreateAsyncScope()`) for repositories that background jobs use.
- **Do** cover every new save path with a two-context test: load an entity, change a different column of the same row from another context, save the first, and check both changes survived. It proves the save writes only what it changed:

```csharp
[Test]
public async Task SaveChanges_AnotherRequestChangedADifferentColumn_KeepsTheirChange()
{
    var orderId = await AddPlacedOrderAsync();
    await using var cancelScope = TestEnvironment.Api.Services.CreateAsyncScope();
    var repository = cancelScope.ServiceProvider.GetRequiredService<ICancelOrderRepository>();
    var order = await repository.GetCustomerOrderForUpdateAsync(orderId, CustomerId, CancellationToken.None);

    await using (var otherScope = TestEnvironment.Api.Services.CreateAsyncScope())
    {
        await otherScope.ServiceProvider.GetRequiredService<AppDbContext>().Orders
            .Where(row => row.Id == orderId)
            .ExecuteUpdateAsync(setters => setters.SetProperty(row => row.Total, 99m));
    }

    order!.Status = OrderStatus.Cancelled;
    await repository.SaveChangesAsync(CancellationToken.None);

    await using var assertScope = TestEnvironment.Api.Services.CreateAsyncScope();
    var saved = await assertScope.ServiceProvider.GetRequiredService<AppDbContext>().Orders.AsNoTracking().SingleAsync(row => row.Id == orderId);
    Assert.That((saved.Status, saved.Total), Is.EqualTo((OrderStatus.Cancelled, 99m)));
}
```

### Security tests

Two tests guard the [fallback authorization policy](../platform/security.md#authorization): only the listed endpoints allow anonymous calls, and every other endpoint states its authorization.

```csharp
public sealed class EndpointSecurityTests
{
    private static readonly string[] s_allowedAnonymousRoutes = ["/health/live", "/health/ready"];

    [Test]
    public void AnonymousEndpoints_AreOnlyTheAllowedOnes()
    {
        var anonymousRoutes = Endpoints()
            .Where(endpoint => endpoint.Metadata.GetMetadata<IAllowAnonymous>() is not null)
            .Select(endpoint => endpoint.RoutePattern.RawText)
            .Order();

        Assert.That(anonymousRoutes, Is.EqualTo(s_allowedAnonymousRoutes));
    }

    [Test]
    public void OtherEndpoints_RequireAuthorization()
    {
        var unprotected = Endpoints()
            .Where(endpoint => endpoint.Metadata.GetMetadata<IAllowAnonymous>() is null)
            .Where(endpoint => endpoint.Metadata.GetMetadata<IAuthorizeData>() is null)
            .Select(endpoint => endpoint.RoutePattern.RawText);

        Assert.That(unprotected, Is.Empty);
    }

    private static IEnumerable<RouteEndpoint> Endpoints() =>
        TestEnvironment.Api.Services.GetRequiredService<EndpointDataSource>().Endpoints.OfType<RouteEndpoint>();
}
```

Adding a route to `s_allowedAnonymousRoutes` is a security decision: the pull request says why, and the owner approves it.

## Architecture tests

The dependency rule and the use case boundaries are checked on every run:

```csharp
public sealed class DependencyTests
{
    private const string UseCasesNamespace = "Acme.Application.UseCases";
    private static readonly Assembly s_application = typeof(CreateOrderHandler).Assembly;

    [Test]
    public void Application_DoesNotDependOnInfrastructureOrWebFrameworks()
    {
        var result = Types.InAssembly(s_application)
            .ShouldNot()
            .HaveDependencyOnAny("Acme.Infrastructure", "Acme.Api", "Microsoft.EntityFrameworkCore", "Microsoft.AspNetCore")
            .GetResult();

        Assert.That(result.FailingTypeNames ?? [], Is.Empty);
    }

    [Test]
    public void UseCases_DoNotDependOnOtherUseCases()
    {
        var useCaseNamespaces = s_application.GetTypes()
            .Select(type => type.Namespace)
            .OfType<string>()
            .Where(name => name.StartsWith(UseCasesNamespace + ".", StringComparison.Ordinal))
            .Distinct()
            .ToList();

        var violations = new List<string>();
        foreach (var useCase in useCaseNamespaces)
        {
            var otherUseCases = useCaseNamespaces.Where(other => other != useCase).ToArray();
            var result = Types.InAssembly(s_application)
                .That().ResideInNamespaceMatching($"^{Regex.Escape(useCase)}$")
                .ShouldNot().HaveDependencyOnAny(otherUseCases)
                .GetResult();
            violations.AddRange(result.FailingTypeNames ?? []);
        }

        Assert.That(violations, Is.Empty);
    }
}
```

- `ResideInNamespace` matches by prefix, so the use case test matches each namespace exactly with `ResideInNamespaceMatching`. Without that, `Orders.GetOrder` would include `Orders.GetOrders`.
- In Shape A everything is one assembly: point the tests at `typeof(Program).Assembly` and start the first one with `.That().ResideInNamespace("Acme.Application")`.

The unit test project also checks that every handler has a test class:

```csharp
public sealed class HandlerTestCoverageTests
{
    [Test]
    public void EveryHandler_HasATestClass()
    {
        var testClassNames = typeof(HandlerTestCoverageTests).Assembly.GetTypes()
            .Select(type => type.Name)
            .ToHashSet(StringComparer.Ordinal);

        var handlersWithoutTests = typeof(CreateOrderHandler).Assembly.GetTypes()
            .Where(type => type.GetInterfaces().Any(IsRequestHandler))
            .Where(type => !testClassNames.Contains(type.Name + "Tests"))
            .Select(type => type.FullName);

        Assert.That(handlersWithoutTests, Is.Empty);
    }

    private static bool IsRequestHandler(Type type) =>
        type.IsGenericType && type.GetGenericTypeDefinition() == typeof(IRequestHandler<,>);
}
```

**Never** add an exception to an architecture test to make a change pass. Fix the code, or record the exception in an ADR with the owner's approval.

## Mutation testing

Code coverage shows which lines ran, not whether any test would notice them being wrong. [Stryker.NET](https://stryker-mutator.io/docs/stryker-net/introduction/) changes the code one small way at a time (a `>` becomes `>=`, a condition becomes `true`, a statement disappears) and runs the tests against each change. A change no test fails on is a surviving mutant: a gap in the tests.

```bash
cd tests/Acme.Application.UnitTests
dotnet stryker --project Acme.Application.csproj --since:main \
  --threshold-high 100 --threshold-low 100 --break-at 100
```

- **Do** run it on the changed code (`--since:main`) before opening a pull request that changes use cases, services or domain code, and fix every survivor. `--break-at 100` fails the run if any mutant survives or isn't covered by a test.
- **Do** add or strengthen tests to kill survivors. **Never** change production code to make a mutant disappear.
- When a mutant can't be killed because the change has no observable effect, disable it where it is, with the reason: `// Stryker disable once Equality : the boundary value is impossible here`. Mention it in the pull request.
- Repositories are covered by integration tests. In Shape B they are in Infrastructure, outside the run; in Shape A, leave them out with `--mutate "!**/Repositories/**"`.
- With the agentic SDLC kit, run its `scripts/mutation-check.sh` instead: it checks the changed files the same way and gives the line the pull request asks for.
- **Do** run it locally or as a separate, non-blocking CI job: it takes minutes, not seconds.

## Bug fixes

1. Write a test that reproduces the bug and run it. It must fail because of the bug, not because it doesn't compile or its setup is wrong.
2. Commit the test on its own.
3. Fix the production code until the test passes. **Never** change that test to make it pass; if the test turns out to be wrong, say so in the pull request and get it reviewed.

When no automated test can reproduce it (some UI behaviour), write the reproduction steps in the pull request and check them by hand.

## Flaky tests

A test that sometimes fails teaches people to ignore failures. Fix it the day it's found: usually shared data, real time (use `FakeTimeProvider`), ordering, or waiting on something without a condition. If it can't be fixed at once, skip it with `[Ignore("<reason>, <issue link>")]` and fix it that week. **Never** retry failed tests automatically.

## Coverage

Collect coverage (`coverlet.collector`) to see which areas have no tests at all, but **never** set a coverage percentage as a gate: it rewards tests that run code without checking it. Mutation testing on changed code is the gate.
