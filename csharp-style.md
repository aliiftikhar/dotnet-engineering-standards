# C# style

How C# reads and looks in every project. Most of it is enforced: [`.editorconfig`](templates/.editorconfig) holds the formatting, style and naming rules, and the build turns violations into errors ([linting](platform/linting-and-analyzers.md)). The rest is for authors and reviewers.

Sources: Microsoft's [identifier naming rules and conventions](https://learn.microsoft.com/dotnet/csharp/fundamentals/coding-style/identifier-names), [C# coding conventions](https://learn.microsoft.com/dotnet/csharp/fundamentals/coding-style/coding-conventions), the [framework design guidelines for names](https://learn.microsoft.com/dotnet/standard/design-guidelines/naming-guidelines), and David Fowler's [async guidance](https://github.com/davidfowl/AspNetCoreDiagnosticScenarios/blob/master/AsyncGuidance.md).

## Naming

### Casing

| Element | Style | Example | Checked by the build |
|---------|-------|---------|:-:|
| Project, assembly | `Company.Product[.Part]`, starting with a letter | `Acme.Infrastructure` | |
| Namespace | Matches the project and folder path | `Acme.Application.UseCases.Orders.CreateOrder` | |
| Class, record, struct | PascalCase noun or noun phrase | `OrderSummary`, `CreateOrderHandler` | ✓ |
| Interface | `I` + PascalCase | `IEmailSender` | ✓ |
| Type parameter | `T`, or `T` + PascalCase | `T`, `TResponse` | ✓ |
| Method | PascalCase verb phrase | `PlaceOrder`, `GetCustomerOrderAsync` | ✓ |
| Property | PascalCase noun | `CreatedAt`, `Total` | ✓ |
| Event | PascalCase verb phrase | `OrderPlaced`, `Closing` | ✓ |
| Enum | Singular PascalCase noun; plural for `[Flags]` | `OrderStatus`, `Permissions` | ✓ |
| Enum member | PascalCase, without the enum's name | `Placed`, not `OrderStatusPlaced` | ✓ |
| Constant (field or local) | PascalCase | `MaxPageSize`, `SectionName` | ✓ |
| Static field that isn't private | PascalCase | `Empty` | ✓ |
| Private static field | `s_` + camelCase | `s_jsonOptions` | ✓ |
| Private or internal instance field | `_` + camelCase | `_repository` | ✓ |
| Parameter, local variable, primary constructor parameter | camelCase | `orderId`, `cancellationToken` | ✓ |
| Local function | PascalCase | `IsLocalUrl` | ✓ |
| Razor component | PascalCase; file name = class name | `OrderSummaryCard.razor` | |
| Routable component (page) | PascalCase + `Page` | `OrdersPage.razor` | |
| Test class, test method | `<Class>Tests`, `Method_Scenario_Expected` | `Handle_ReferenceAlreadyUsed_ReturnsConflict` | |

- **Never** use SCREAMING_CASE constants, Hungarian notation (`strName`, `iCount`), or `m_` prefixes.
- Page components end in `Page` so a page and its feature folder or model never share a name (`Orders/OrdersPage.razor` next to `Orders/OrderSummary.cs`).

### Choosing names

- **Do** use whole words: `customerId`, `cancellationToken`, `configuration`. Abbreviate only what everyone abbreviates (`Id`, `Url`, `Html`, `Api`).
- **Do** treat acronyms of three or more letters as words (`HtmlEncoder`, `ApiClient`, `JsonOptions`); keep two-letter acronyms upper case (`IO`, `UI`). `Id` and `Ok` are abbreviations, so not `ID`, `OK`.
- **Do** name things by what they mean, not their type: `orders`, not `orderList`; `total`, not `decimalValue`.
- **Do** start methods with a verb and make booleans read as yes/no questions: `IsActive`, `HasExpired`, `CanCancel`, `ShouldNotify`. Phrase booleans positively (`IsEnabled`, not `IsNotDisabled`).
- **Do** end every method that returns `Task`, `ValueTask` or `IAsyncEnumerable<T>` with `Async`, unless an interface you implement fixes the name (`Handle`, `TryHandleAsync`).
- **Do** put the unit in names of numbers that carry one (`TimeoutSeconds`, `MaxSizeInBytes`), or use a type that carries it (`TimeSpan`).
- **Do** name moments with `At` (`CreatedAt`, a `DateTimeOffset`) and dates with `On` (`DueOn`, a `DateOnly`).
- **Never** use names that say nothing: `Manager`, `Helper`, `Utils`, `Processor`, `Data`, `Info`, `Common`, `Misc`, `Base` (for a class with one subclass).
- **Prefer** domain verbs to CRUD verbs: `CancelOrder`, not `UpdateOrderStatus`.

### Use case names (backend)

| Item | Pattern | Example |
|------|---------|---------|
| Use case folder | Verb + noun, inside an area folder | `UseCases/Orders/CreateOrder/` |
| Request, response, handler | `<UseCase>Request`, `<UseCase>Response`, `<UseCase>Handler` | `CreateOrderRequest` |
| Repository interface and class | `I<UseCase>Repository`, `<UseCase>Repository` | `ICreateOrderRepository` |
| Endpoint method | `<UseCase>Async` | `CreateOrderAsync` |
| Error code | `area.reason`, lower snake case | `order.reference_in_use` |
| Lists | Plural noun | `GetOrders`, returning `GetOrdersResponse` |

Repository method names are in [codebase rules](backend/codebase-rules.md#repositories).

### Files and folders

- **Do** put one top-level type in each file, named after the type. A generic type's file drops the type parameters (`Result.cs` for `Result<TValue>`). A use case's response file may also hold the small row types the response nests.
- **Do** keep namespaces equal to the folder path, so moving a folder into its own project changes nothing but the project file.
- **Do** keep a component's files together: `Name.razor`, `Name.razor.cs`, `Name.razor.css`, `Name.razor.js`.

## Layout

All enforced by `.editorconfig` and `dotnet format`:

- File-scoped namespaces.
- `using` directives outside the namespace, `System` first, sorted; no unused ones (IDE0005). Implicit usings cover the common namespaces, so don't repeat them.
- Braces on every `if`, `else`, `for`, `foreach`, `while`, even for one line.
- Four spaces, braces on their own line, one statement per line.
- No `this.`; `string` and `int` rather than `String` and `Int32`; an explicit access modifier on every member.

For reviewers:

- Order members: constants, static fields, instance fields, constructors, properties, public methods, then private methods. Nested types last.
- Keep lines under about 120 characters. Break long method chains one call per line.
- **Never** use `#region`. A file that needs regions needs splitting.

## Types and members

- **Prefer** `sealed` classes. Leave a class open only when it is designed for inheritance.
- **Prefer** `internal` for types used only inside their project (repositories, EF configurations, endpoint modules, options validators); `public` for what other projects use.
- **Do** use records for data that is passed around (requests, responses, DTOs, value objects). Use classes for EF Core entities, which have identity and are tracked.
- **Do** use `init` for properties set once, and `required` when the creator must set a member.
- **Never** use the `required` keyword on a type bound from an HTTP request body. System.Text.Json rejects the body before validation runs, so the client gets a bare 400 without field errors. Use `[Required]` with `{ get; init; } = string.Empty;` instead ([API design](backend/api-design.md#validation)).
- **Prefer** primary constructors for dependency injection in services, handlers, repositories and components. Treat their parameters as read-only: never assign to them.
- **Prefer** expression-bodied members for one-line methods and properties.
- **Do** write extension methods only for registration (`AddInfrastructure`), endpoint mapping (`MapOrderEndpoints`) and small conversions (`ToProblem`). To add behaviour to your own type, add a method to it.
- **Do** name every magic number and string: a constant when it's fixed by code, an option when someone may need to change it, an enum when it's one of a set.
- **Prefer** `static readonly` to `const` for public values another assembly reads: a `const` is copied into callers at compile time.

## Nullability

- Nullable reference types are on everywhere, and their warnings are errors.
- **Never** use the null-forgiving operator (`!`) in production code without a comment saying why it's safe. Tests may use `null!` to check null handling.
- **Do** guard entry points that outside code calls: `ArgumentNullException.ThrowIfNull(request)` at the top of a handler, `ArgumentException.ThrowIfNullOrWhiteSpace(name)` for strings.
- **Do** return empty collections, never null.
- **Do** default string properties of DTOs to `string.Empty` unless null means something different from empty.
- **Do** use `[MemberNotNullWhen]` and similar attributes so callers of `TryX` and result types get correct null analysis.

## Async

- **Never** block on async code: no `.Result`, `.Wait()` or `.GetAwaiter().GetResult()`. It wastes threads and can deadlock.
- **Do** take a `CancellationToken` as the last parameter of every async method you write, and pass it on to every call that accepts one (CA2016 is an error).
- **Never** write `async void`. Blazor event handlers return `Task` too.
- **Never** start work and walk away (`_ = SendAsync(...)`). Queue it for a background service ([codebase rules](backend/codebase-rules.md#background-work)).
- **Never** wrap synchronous code in `Task.Run` inside a request.
- **Do** use `ValueTask` only where an interface requires it (Mediator handlers) or a measurement justifies it. Never await one twice.
- **Never** call `ConfigureAwait(false)` in application code (CA2007 is off). Blazor components need the synchronization context it would skip.
- **Prefer** `Task.WhenAll` for independent I/O, but never run two queries on one `DbContext` at the same time.

## Exceptions

- **Do** use exceptions for the unexpected: bugs, broken invariants, failed infrastructure. Expected outcomes (not found, conflict, invalid input, forbidden) are results ([codebase rules](backend/codebase-rules.md#results-and-errors)).
- **Do** use the guard helpers for programming errors: `ArgumentNullException.ThrowIfNull`, `ArgumentOutOfRangeException.ThrowIfNegative`, `ObjectDisposedException.ThrowIf`.
- **Never** catch `Exception`, except at a boundary that logs it and decides what happens next: the global exception handler, one iteration of a background loop, an error boundary in the UI.
- **Never** swallow an exception. Log and rethrow with `throw;`, or translate it to a result or a more specific exception that keeps the original as `InnerException`.
- **Do** create a custom exception only when a caller catches it by type. Seal it, and end its name in `Exception`.

## Dates, times, numbers and text

- **Do** use `DateTimeOffset` for moments, `DateOnly` and `TimeOnly` for calendar values, and `TimeSpan` for durations. Store and send moments in UTC; convert to the user's time zone only to display them.
- **Never** read the clock directly (`DateTime.Now`, `DateTimeOffset.UtcNow`) in code that tests need to control. Inject `TimeProvider` and call `GetUtcNow()`; tests use `FakeTimeProvider`.
- **Do** use `decimal` for money and other exact quantities, never `double` or `float`. Keep the currency next to the amount when there can be more than one.
- **Do** use `CultureInfo.InvariantCulture` for text machines read (keys, file names, identifiers) and the current culture only for text people read.
- **Do** compare identifiers with `StringComparison.Ordinal` or `OrdinalIgnoreCase`.
- **Prefer** string interpolation; raw string literals (`"""`) for multi-line text and JSON in tests; `StringBuilder` when building in a loop.

## Collections and LINQ

- **Prefer** collection expressions (`[]`, `[..items, extra]`).
- **Do** return `IReadOnlyList<T>` or `IReadOnlyCollection<T>` from methods; accept the least specific type a method needs.
- **Prefer** LINQ when it reads better than a loop, and a loop on hot paths or when it reads better.
- **Never** enumerate an `IEnumerable<T>` twice: materialise it once with `ToList()` or `ToArray()`.

## Comments and documentation

- **Do** comment why: a business reason, a workaround and its link, a constraint that isn't visible in the code. **Never** comment what the code does.
- **Never** commit commented-out code; git keeps the history.
- **Do** link a ticket in every TODO: `// TODO(#123): remove once the payment provider supports refunds`.
- **Do** write XML documentation comments (`///`) for public APIs that other teams consume (shared packages, a shared Razor class library). They're optional in application code (CS1591 is off).
- **Never** add file headers, author names or change logs to code files.

## Language version and new features

- Use the SDK's default language version (C# 15 on .NET 11). **Never** set `LangVersion` to `preview` in production code.
- **Do** adopt a new language feature deliberately and across the codebase at once (an ADR when it changes a pattern, such as unions for result types), after the IDE and analyzers support it.

## Generated code

- **Prefer** source generators to reflection: Mediator (handler registration), `[LoggerMessage]` (logging), `[GeneratedRegex]` (regular expressions), `JsonSerializerContext` (JSON on hot paths and in WebAssembly).
- **Never** edit generated files. Mark generated folders `generated_code = true` in `.editorconfig`, as the template does for EF Core migrations.
