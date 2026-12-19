# Backend architecture

How a backend is divided into layers, projects and folders, which shape to start with, and how it grows. The rules for the code inside each part are in [codebase-rules.md](codebase-rules.md).

The approach is Clean Architecture (frameworks and vendors at the edges, use cases in the middle) with vertical slices (one folder per use case). Sources: Microsoft's [common web application architectures](https://learn.microsoft.com/dotnet/architecture/modern-web-apps-azure/common-web-application-architectures), Jason Taylor's [Clean Architecture template](https://github.com/jasontaylordev/CleanArchitecture), Steve Smith's [Clean Architecture template](https://github.com/ardalis/CleanArchitecture), and Jimmy Bogard's [vertical slice architecture](https://www.jimmybogard.com/vertical-slice-architecture/).

## Layers

| Layer | Holds | May use |
|-------|-------|---------|
| **Domain** | Entities, enums, value objects, and rules that need nothing but the entities | Nothing else in the solution |
| **Application** | Use cases (request, response, handler, repository interface), interfaces for outside services, results and errors, pipeline behaviors | Domain; `Mediator.Abstractions`; the Microsoft.Extensions abstractions in the core framework (see below) |
| **Infrastructure** | The EF Core `DbContext`, entity configurations, migrations, repositories, clients for outside services (email, payments, storage, AI) and their options | Application, Domain, EF Core, Azure and vendor SDKs |
| **Api** (the host) | `Program.cs`, endpoints, authentication, error mapping, health checks, rate limits, the current-user adapter, background jobs, OpenAPI | Application, and Infrastructure to call `AddInfrastructure` |

Each use case is a vertical slice: its folder holds everything that is only about it, so changing a use case means changing one folder. The layers keep frameworks out of the use cases; the slices keep use cases apart from each other.

### Dependency rule

- **Do** point references inwards: Api → Infrastructure → Application → Domain. Never the other way.
- **Never** use EF Core, ASP.NET Core, `HttpClient`, Azure SDKs or vendor SDKs in Application or Domain. Application declares what it needs as an interface (`ICreateOrderRepository`, `IEmailSender`); Infrastructure implements it.
- **Never** use the `DbContext`, a repository or a vendor client from an endpoint. Endpoints send a request and map the result.
- **Do** check the rule with architecture tests ([testing](testing.md#architecture-tests)). In Shape B and C the project references enforce it too.

Why: the use cases are the part of the product that lasts and changes most. Kept free of frameworks, they're tested with plain unit tests, and hosts, databases and vendors can change without touching them.

In .NET 11 the core framework (`Microsoft.NETCore.App`) includes the Microsoft.Extensions abstractions for logging, options, configuration, dependency injection, hosting, caching and diagnostics. A plain class library can use `ILogger<T>`, `IOptions<T>`, `IServiceCollection`, `BackgroundService` and `HybridCache` without packages; adding those packages fails the build with NU1510. A library that needs `AddHttpClient`, options validation with data annotations or health checks adds `<FrameworkReference Include="Microsoft.AspNetCore.App" />`, as Infrastructure does.

## Shapes

Start with the smallest shape that fits. The folder names and namespaces are the same in every shape, so moving up is a matter of moving folders.

### Shape A: one project

For a new product with one team and one host.

```text
Acme.slnx
src/
  Acme.Api/
    Acme.Api.csproj                 <RootNamespace>Acme</RootNamespace>
    Program.cs
    Api/                            namespace Acme.Api.*
      BackgroundJobs/
      Endpoints/                    OrderEndpoints.cs, ErrorExtensions.cs
      Errors/                       DatabaseConflictExceptionHandler.cs
      Identity/                     HttpContextCurrentUser.cs
      RateLimiting/
    Application/                    namespace Acme.Application.*
      Common/
        Behaviors/                  FailureLoggingBehavior.cs
        Results/                    Result.cs, Error.cs, ErrorType.cs
        ICurrentUser.cs
      Domain/
        Orders/                     Order.cs, OrderStatus.cs
      Services/                     IEmailSender.cs
      UseCases/
        Orders/
          CancelOrder/
          CreateOrder/              CreateOrderRequest.cs, CreateOrderResponse.cs, CreateOrderHandler.cs, ICreateOrderRepository.cs
          GetOrder/
          GetOrders/
    Infrastructure/                 namespace Acme.Infrastructure.*
      DependencyInjection.cs        AddInfrastructure()
      Email/                        EmailSender.cs, EmailOptions.cs
      Persistence/
        AppDbContext.cs
        Configurations/             OrderConfiguration.cs
        Migrations/
        Repositories/               CreateOrderRepository.cs, GetOrderRepository.cs, ...
tests/
  Acme.Application.UnitTests/       references Acme.Api
  Acme.Api.IntegrationTests/
  Acme.ArchitectureTests/
```

- **Do** set `<RootNamespace>Acme</RootNamespace>` in `Acme.Api.csproj`. The folders `Api/`, `Application/` and `Infrastructure/` then give the namespaces `Acme.Api`, `Acme.Application` and `Acme.Infrastructure`, exactly as in Shape B, and the namespace rule (IDE0130) checks every file.
- **Do** apply the dependency rule between the three folders. The architecture tests check it by namespace.
- **Do** make a type `public` when code in another of the three folders uses it, as Shape B will require.

### Shape B: three projects (the default)

For products expected to grow, more than one host, or a team of more than three or four.

```text
Acme.slnx
src/
  Acme.Api/                         Program.cs, BackgroundJobs/, Endpoints/, Errors/, Identity/, RateLimiting/
  Acme.Application/                 Common/, Domain/, Services/, UseCases/
  Acme.Infrastructure/              DependencyInjection.cs, Email/, Persistence/
tests/
  Acme.Application.UnitTests/
  Acme.Api.IntegrationTests/
  Acme.ArchitectureTests/
```

The folders inside each project are the ones in Shape A.

| Project | References | Packages |
|---------|-----------|----------|
| `Acme.Application` | none | `Mediator.Abstractions` |
| `Acme.Infrastructure` | Application; `FrameworkReference Microsoft.AspNetCore.App` | `Microsoft.EntityFrameworkCore.SqlServer`, `Microsoft.Extensions.Http.Resilience`, vendor SDKs |
| `Acme.Api` | Application, Infrastructure | `Mediator.Abstractions`, `Mediator.SourceGenerator`, `Microsoft.AspNetCore.Authentication.JwtBearer`, `Microsoft.AspNetCore.OpenApi`, `Microsoft.EntityFrameworkCore.Design`, `Microsoft.Extensions.Diagnostics.HealthChecks.EntityFrameworkCore`, `Microsoft.Extensions.Caching.Hybrid`, `Azure.Monitor.OpenTelemetry.AspNetCore`, `Scalar.AspNetCore` |

The entities live in `Acme.Application/Domain/` in this shape: one project fewer, and only the use cases and the EF Core configurations use them.

### Shape C: four projects

For a rich domain model whose rules several applications share, or one large enough that keeping it apart from use-case code is worth a project.

Move `Acme.Application/Domain/` to a new `src/Acme.Domain/` project with no references and no packages, and reference it from Application. The namespaces change from `Acme.Application.Domain.*` to `Acme.Domain.*`. Record the move in an ADR.

## When to grow

| Move | When |
|------|------|
| A → B | A second host needs the use cases or the database code (an Azure Functions app, a worker, a Blazor Server app calling use cases in process); more than three or four developers work in the codebase; or the architecture tests keep catching boundary breaks |
| B → C | Domain rules are shared by more than one application, or the domain model is large enough to deserve its own project |
| A module becomes its own service | Only for a measured reason: it scales differently, a separate team releases it on its own schedule, or it must be isolated for security or compliance. Record an ADR. |

### Moving from Shape A to Shape B

1. Create the two projects and add them to the solution:

   ```bash
   dotnet new classlib -n Acme.Application -o src/Acme.Application
   dotnet new classlib -n Acme.Infrastructure -o src/Acme.Infrastructure
   ```

   Delete `Class1.cs`, the `Nullable` and `ImplicitUsings` lines, and add the `FrameworkReference` to Infrastructure.
2. Move the folders with git, so history follows them:

   ```bash
   git mv src/Acme.Api/Application/* src/Acme.Application/
   git mv src/Acme.Api/Infrastructure/* src/Acme.Infrastructure/
   git mv src/Acme.Api/Api/* src/Acme.Api/
   ```

3. Delete `<RootNamespace>Acme</RootNamespace>` from `Acme.Api.csproj`. No namespace changes.
4. Add the project references, move each package to the project that uses it, and point the unit tests at `Acme.Application`.
5. Build and run every test. Migrations keep their ids, so the database sees no change; the EF Core commands now take `--project src/Acme.Infrastructure --startup-project src/Acme.Api`.

**Why moving only the repositories doesn't work.** A codebase with use cases in the API project sometimes tries to grow by moving its repositories (or "providers") into a project of their own. The repositories implement interfaces declared in the use case folders and use the entities, so the new project must reference the API project, while the API project must reference the new project to register the repositories: a circular reference. Moving the use cases, entities and interfaces out first (to Application) breaks the cycle, and that is Shape B.

## The mediator

Endpoints, background jobs and Functions all call use cases the same way: they send a request object, and the mediator finds its handler and runs it inside the pipeline behaviors. The result is one way in to every use case, one place for cross-cutting concerns, and handlers that are found by their request type.

### Choosing one

| Option | Licence | Use |
|--------|---------|-----|
| [Mediator](https://github.com/martinothamar/Mediator) 3.x (martinothamar) | MIT | **Default.** A source generator wires handlers at compile time: a request without a handler fails the build, and there's no reflection at startup. |
| MediatR 12.x | Apache 2.0 | Existing codebases only. 12.x is the last open-source line; plan the move. |
| MediatR 13 and later | [Commercial](https://www.jimmybogard.com/automapper-and-mediatr-going-commercial/), with free use for some organisations; read the current terms | Only with a licence and an ADR |

Moving from MediatR 12 to Mediator 3 is mechanical: change `using MediatR;` to `using Mediator;`, handlers return `ValueTask<T>` instead of `Task<T>`, behaviors implement Mediator's `IPipelineBehavior<TMessage, TResponse>` and call `next(message, cancellationToken)`, and registration moves to `AddMediator` in the host.

### Setup

`Mediator.Abstractions` goes in every project with requests or handlers; `Mediator.SourceGenerator` goes only in each host (Api, a Functions app, a Blazor Server app that calls use cases in process), and finds the handlers in the projects it references. Register it in the host:

```csharp
builder.Services.AddMediator(options =>
{
    options.ServiceLifetime = ServiceLifetime.Scoped;
    options.PipelineBehaviors = [typeof(FailureLoggingBehavior<,>)];
});
```

- **Do** use the `Scoped` lifetime: handlers use scoped services such as the `DbContext`, and a singleton handler would hold one for the life of the app (`ValidateScopes` stops that at startup).
- **Do** send requests through `ISender`. Inject `IMediator` only where notifications are published.

### Pipeline behaviors

A behavior wraps every handler. Keep them few and only for concerns that apply to every use case.

```csharp
public sealed partial class FailureLoggingBehavior<TMessage, TResponse>(ILogger<FailureLoggingBehavior<TMessage, TResponse>> logger)
    : IPipelineBehavior<TMessage, TResponse>
    where TMessage : notnull, IMessage
{
    public async ValueTask<TResponse> Handle(TMessage message, MessageHandlerDelegate<TMessage, TResponse> next, CancellationToken cancellationToken)
    {
        try
        {
            return await next(message, cancellationToken);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            LogRequestFailed(logger, typeof(TMessage).Name, exception);
            throw;
        }
    }

    [LoggerMessage(Level = LogLevel.Error, Message = "{RequestName} failed")]
    private static partial void LogRequestFailed(ILogger logger, string requestName, Exception exception);
}
```

- **Avoid** behaviors for validation, authorization or transactions. Input validation happens at the endpoint; authorization and business checks belong in the handler, where readers look for them; each handler saves once, so it needs no transaction behavior.
- **Never** log the request object: it can hold personal data. Log its type name.

### Rules

- **Never** send a request from inside a handler. When two use cases share logic, move it into a service both handlers call (in `Application/Services/`). Nested sends hide a dependency between use cases, run the behaviors twice and make it unclear who saves.
- **Avoid** notifications (`INotification`) for anything the use case's outcome depends on. A handler calls what it needs, in order, where the reader can see it.
- **Do** use the mediator from every host the same way: a background job or a function creates a scope, gets `ISender` and sends a request ([background work](codebase-rules.md#background-work)).

## Other hosts

All hosts share Application and Infrastructure and call `AddInfrastructure` and `AddMediator`. A host holds only wiring and adapters; it never holds use-case logic.

- **Azure Functions.** Use the [isolated worker model](https://learn.microsoft.com/azure/azure-functions/dotnet-isolated-process-guide); support for the in-process model ended on 10 November 2026. Each function receives its trigger, sends one request and returns or logs the result. Use Functions for scheduled jobs (timer triggers run on one instance at a time, however far the app scales out), queue processing and blob processing.
- **Worker service** (`dotnet new worker`). For long-running processing that doesn't fit Functions' limits, such as a queue consumer holding connections open.
- **Background jobs inside the API.** Fine for small periodic work ([background work](codebase-rules.md#background-work)), with one catch: every running instance runs its own copy, and that includes a deployment slot while it is warming up or waiting to swap. Make jobs safe to run twice (an `UPDATE` with a condition, as `ExpireDraftOrders` does), switch them on with a setting that is off by default and off in staging slots, or move them to a Functions timer trigger.
- **Blazor Server calling use cases in process** (frontend shape F1a): see [frontend architecture](../frontend/blazor-architecture.md#f1a-calling-use-cases-in-process).

## Local orchestration

**Consider** [Aspire](https://aspire.dev/) once the solution has several things to start together (the API, a web app, SQL Server in a container, an Azure Storage emulator). An AppHost project starts them with one command, passes connection strings and shows logs, traces and metrics in one dashboard. One API and one web app don't need it.

## What to avoid

- **Generic repositories** (`IRepository<T>`) over EF Core. The `DbContext` already is a unit of work and a set of repositories; a generic layer hides the query each use case runs and invites `IQueryable` leaking upwards. Use one repository per use case.
- **Convention-based mappers** such as AutoMapper (which also became [commercial](https://www.jimmybogard.com/automapper-and-mediatr-going-commercial/)). Map by hand in the handler, where a missed field shows in review and in the mapping test. **Consider** [Mapperly](https://mapperly.riok.app/) (a source generator, MIT) only when mapping code becomes large and repetitive.
- **Microservices, message buses and event sourcing** before a measured need. A modular monolith is cheaper to build, test, deploy and debug.
- **Projects or folders named `Common`, `Core`, `Shared`, `Utils` or `Helpers`** that collect unrelated code. `Application/Common/` holds only the result types, behaviors and the current-user interface.
- **Repositories that return `IQueryable`**, and **service locator** calls (`IServiceProvider.GetService`) in application code. The exceptions are hosts creating scopes and framework adapters such as the Blazor circuit accessor.
- **Separate read and write databases** or a CQRS framework. Splitting requests into commands and queries, which the use case folders already do, is all the CQRS a mid-sized product needs.
