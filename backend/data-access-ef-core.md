# Data access with EF Core

How the database is modelled, queried, changed and migrated, with EF Core 11 on SQL Server 2025 or Azure SQL Database. Repository rules are in [codebase-rules.md](codebase-rules.md#repositories).

Sources: Microsoft's EF Core documentation on [efficient querying](https://learn.microsoft.com/ef/core/performance/efficient-querying), [efficient updating](https://learn.microsoft.com/ef/core/performance/efficient-updating), [concurrency conflicts](https://learn.microsoft.com/ef/core/saving/concurrency), [connection resiliency](https://learn.microsoft.com/ef/core/miscellaneous/connection-resiliency), [migrations in teams](https://learn.microsoft.com/ef/core/managing-schemas/migrations/teams) and [applying migrations](https://learn.microsoft.com/ef/core/managing-schemas/migrations/applying), and Azure SQL's [security best practices](https://learn.microsoft.com/azure/azure-sql/database/security-best-practice).

## The DbContext

```csharp
public sealed class AppDbContext(DbContextOptions<AppDbContext> options) : DbContext(options)
{
    public DbSet<Order> Orders => Set<Order>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        modelBuilder.ApplyConfigurationsFromAssembly(typeof(AppDbContext).Assembly);
    }
}
```

```csharp
var connectionString = configuration.GetConnectionString("Database")
    ?? throw new InvalidOperationException("Connection string 'Database' is not configured.");

services.AddDbContext<AppDbContext>(options => options.UseSqlServer(connectionString, sqlServer => sqlServer
    .UseCompatibilityLevel(170)
    .EnableRetryOnFailure()));
```

- **Do** have one `DbContext` per database, in `Infrastructure/Persistence/`, registered as scoped with `AddDbContext`.
- **Do** pin the compatibility level the SQL is generated for (170 is SQL Server 2025 and current Azure SQL). Raise a database's level before deploying an app version that targets a higher one.
- **Do** turn on `EnableRetryOnFailure()`: Azure SQL drops connections during failovers and maintenance, and the retry hides those blips. It changes how explicit transactions are written ([transactions](#transactions)).
- **Never** turn on lazy loading. It runs a query per navigation property, often in a loop.
- **Never** call `EnableSensitiveDataLogging()` outside development: it writes parameter values, including personal data, to the logs.

## Entities and their configuration

Entities are plain classes in `Application/Domain/`. Their mapping lives in one `IEntityTypeConfiguration<T>` class per entity in `Infrastructure/Persistence/Configurations/`, so the domain doesn't know about the database.

```csharp
public sealed class Order
{
    public Guid Id { get; init; }

    public required string CustomerId { get; init; }

    public required string Reference { get; set; }

    public decimal Total { get; set; }

    public OrderStatus Status { get; set; }

    public DateTimeOffset CreatedAt { get; init; }
}

internal sealed class OrderConfiguration : IEntityTypeConfiguration<Order>
{
    public void Configure(EntityTypeBuilder<Order> builder)
    {
        builder.Property(order => order.CustomerId).HasMaxLength(128);
        builder.Property(order => order.Reference).HasMaxLength(50);
        builder.Property(order => order.Total).HasPrecision(18, 2);
        builder.Property(order => order.Status).HasConversion<string>().HasMaxLength(20);

        builder.HasIndex(order => new { order.CustomerId, order.Reference }).IsUnique();
    }
}
```

| Kind of value | Rule |
|---------------|------|
| Keys | `Guid Id { get; init; }`. EF Core generates the value when the entity is added, in an order SQL Server indexes efficiently. **Never** add `HasDefaultValueSql("NEWID()")`: random values fragment the clustered index and the app doesn't know the id until it saves. **Avoid** `Guid.CreateVersion7()` for SQL Server keys: SQL Server sorts GUIDs by their last bytes first, so version 7 values aren't in order there. |
| Text | Always `HasMaxLength`. Use `nvarchar(max)` only for genuinely long text. |
| Money and exact numbers | `decimal` with `HasPrecision` (18, 2 for money). |
| Enums | Stored as strings (`HasConversion<string>().HasMaxLength(...)`): readable in SQL, and safe when members are reordered. |
| Moments, dates | `DateTimeOffset` (stored as `datetimeoffset`), `DateOnly`, `TimeOnly`. |
| Required or optional | Follows nullability: `string` is `NOT NULL`, `string?` is nullable. |
| Lists and nested values | JSON columns: primitive collections for lists of simple values, complex collections with `ToJson()` for lists of objects. Query inside them with LINQ. **Never** hand-write value converters for lists. |

- **Do** set the column type of every JSON column explicitly. At compatibility level 170, EF Core 11 maps them to SQL Server's native `json` type (the best choice for new columns); columns created at a lower level are `nvarchar(max)`. Writing the type down (`HasColumnType("json")` or `HasColumnType("nvarchar(max)")`) stops a change of compatibility level from quietly generating a migration that converts columns.
- **Do** enforce uniqueness with a unique index. A handler's "already exists" check gives a friendly error; only the index guarantees it.
- **Do** add an index for each filter and sort that a list query uses (`CustomerId, CreatedAt` for "a customer's orders, newest first"). EF Core indexes foreign keys automatically.
- **Do** configure relationships explicitly, and **prefer** `DeleteBehavior.Restrict`. Cascade deletes only for rows that can't exist without their parent (an order's lines).
- **Prefer** complex types (`ComplexProperty`) for value objects such as an address, mapped to columns of the owning table.
- **Do** keep reference data that never changes at run time (countries, statuses) in `HasData`, so migrations create it. Test and demo data never goes in migrations.

## Queries

- **Do** read without tracking: `AsNoTracking()`, or a projection with `Select`, which never tracks.
- **Do** select only the columns the caller uses, directly into the use case's type ([example](codebase-rules.md#repositories)).
- **Do** filter, sort and page in the database: everything before `ToListAsync()` becomes SQL. **Never** call `ToList()` and then filter in memory.
- **Do** use the async methods (`ToListAsync`, `FirstOrDefaultAsync`, `AnyAsync`, `CountAsync`) and pass the `CancellationToken`.
- **Do** load related data deliberately: `Include` when loading entities to change, projection for reads. Add `AsSplitQuery()` when a query includes two or more collections, to avoid one huge joined result.
- **Do** write raw SQL only with interpolated `FromSql($"...")`, `SqlQuery($"...")` and `ExecuteSql($"...")`, which turn values into parameters. **Never** build SQL by concatenating strings or use the `...Raw` methods with user input.
- **Do** filter by owner or tenant in every query for user data, in the repository method that says so in its name (`GetCustomerOrderAsync`). **Consider** a global query filter on `TenantId` as a second line of defence in multi-tenant databases; it doesn't replace the explicit filter.
- **Avoid** compiled queries, query hints and stored procedures until a measurement shows a need.

## Saving

- **Do** add new entities with `Add`, change loaded (tracked) entities by setting their properties, and save once with `SaveChangesAsync`. EF Core writes only the changed columns.
- **Never** call `Update()`, `UpdateRange()` or set `EntityState.Modified` on a row that exists. They mark every column as changed, so stale values in memory overwrite what another request or job changed in the meantime.
- **Do** change many rows at once with `ExecuteUpdateAsync` or `ExecuteDeleteAsync`. They run immediately as one statement, without loading rows or calling `SaveChangesAsync`:

  ```csharp
  public Task<int> CancelDraftOrdersCreatedBeforeAsync(DateTimeOffset createdBefore, CancellationToken cancellationToken) =>
      context.Orders
          .Where(order => order.Status == OrderStatus.Draft && order.CreatedAt < createdBefore)
          .ExecuteUpdateAsync(setters => setters.SetProperty(order => order.Status, OrderStatus.Cancelled), cancellationToken);
  ```

- **Do** delete with `Remove` and `SaveChangesAsync`, or `ExecuteDeleteAsync` for many rows. **Consider** a soft delete (a `DeletedAt` column) where people need to undo or audit deletions; personal data that must be erased is deleted for real.

### Transactions

`SaveChangesAsync` is a transaction on its own. When one use case must run several statements together (a `SaveChangesAsync` and an `ExecuteDeleteAsync`, say), wrap them in a transaction inside the retry strategy, so a retry repeats the whole unit:

```csharp
var strategy = context.Database.CreateExecutionStrategy();
await strategy.ExecuteAsync(
    async cancel =>
    {
        await using var transaction = await context.Database.BeginTransactionAsync(cancel);
        await context.SaveChangesAsync(cancel);
        await context.Orders.Where(order => order.Status == OrderStatus.Draft).ExecuteDeleteAsync(cancel);
        await transaction.CommitAsync(cancel);
    },
    cancellationToken);
```

This lives in a repository method whose name says what it does together. **Never** hold a transaction open while calling an outside service.

## Concurrency

Use optimistic concurrency for records that several people may edit at once:

```csharp
public byte[] RowVersion { get; set; } = [];                 // on the entity

builder.Property(order => order.RowVersion).IsRowVersion();  // in its configuration
```

SQL Server changes a `rowversion` column on every update, and EF Core adds it to the `WHERE` clause of each `UPDATE`. When someone else saved first, no row matches and `SaveChangesAsync` throws `DbUpdateConcurrencyException`, which the API turns into a 409 ([results and errors](codebase-rules.md#results-and-errors)).

When the version comes from the client (the user edited what they saw a minute ago), the repository sets it as the original value after loading, so the check compares against what the user saw:

```csharp
public void SetExpectedVersion(Order order, byte[] expectedVersion) =>
    context.Entry(order).Property(entity => entity.RowVersion).OriginalValue = expectedVersion;
```

## Migrations

Migrations come only from the EF Core tools, pinned in `dotnet-tools.json`:

```bash
dotnet tool restore
dotnet ef migrations add AddOrderReference \
  --project src/Acme.Infrastructure --startup-project src/Acme.Api --output-dir Persistence/Migrations
dotnet ef migrations remove \
  --project src/Acme.Infrastructure --startup-project src/Acme.Api       # undo the last one, to add it again
```

The startup project needs a connection string to start at design time; `migrations add` doesn't connect to it. Set one in the environment: `ConnectionStrings__Database="Server=localhost;Database=Acme;Encrypt=true"`.

- **Do** create one migration per model change, named after the change (`AddOrderReference`).
- **Never** write, edit or delete a migration file by hand. To change a migration that isn't on `main` yet, remove it and add it again. A migration on `main` never changes: fix forward with a new one.
- **Do** commit the three files the tool writes: the migration, its `.Designer.cs` (EF Core finds the migration through it) and the model snapshot.
- **Do** remove your migration, merge `main`, and add it again when `main` gained a migration after you branched, so the snapshot includes both.
- **Do** check in CI that no model change is missing a migration, after a Release build:

  ```bash
  dotnet ef migrations has-pending-model-changes \
    --project src/Acme.Infrastructure --startup-project src/Acme.Api --configuration Release --no-build
  ```

- **Do** flag in review any migration that drops or renames a column or table, changes a column's type or length, or makes a column non-nullable without a default. Each can lose data or break the version that is still running.

### Expand and contract

During a deployment the database is migrated first, then the new app version replaces the old one. For a while the old version runs against the new schema, and if the release is rolled back it does so for longer. So every migration must work with the version currently in production.

A change that the old version can't live with is done in two releases:

1. **Expand**: add the new column, nullable or with a default, and ship code that writes both the old and new columns and reads the new one when present. Copy the existing data across.
2. **Contract**: in a later release, once nothing uses the old column, drop it.

A rename is an add, a copy and a later drop. A new required column starts nullable, is filled in, and is made required in a later release.

### Applying migrations

| Where | How |
|-------|-----|
| Deployments | A migration bundle, built once in CI and run by the pipeline before the API is deployed: `dotnet ef migrations bundle --project src/Acme.Infrastructure --startup-project src/Acme.Api --configuration Release --self-contained --target-runtime linux-x64 --output publish/efbundle`, then `efbundle --connection "<connection string>"` ([CI/CD](../platform/ci-cd-github-actions.md#database-migrations)) |
| Reviewed by a DBA, or applied by hand | `dotnet ef migrations script --idempotent --output migrate.sql`, which can run against a database at any earlier migration |
| Integration tests | `await context.Database.MigrateAsync()` against a SQL Server container ([testing](testing.md#integration-tests)) |
| Developers' databases | `dotnet ef database update` |

- **Never** call `Database.Migrate()` when the app starts in a deployed environment: several instances race to migrate, and the app's identity would need permission to change the schema.
- **Never** use `EnsureCreated()`: it creates a schema migrations can't update.
- **Do** give the app's database identity only data permissions (`db_datareader`, `db_datawriter`), and the deployment identity permission to change the schema as well (`db_ddladmin`, plus `db_datareader` and `db_datawriter` for the migrations history table and data changes).

EF Core 11 names generated migration classes with their timestamp (`_20261219115157_InitialCreate`). Scripts that inspect migrations should read the id from the `[Migration]` attribute or the file name, not the class name.

## Azure SQL Database

- **Do** turn on Microsoft Entra-only authentication. There are no SQL logins or passwords to leak or rotate.
- **Do** connect as the app's managed identity, created as a contained database user:

  ```sql
  CREATE USER [acme-api-production] FROM EXTERNAL PROVIDER;
  ALTER ROLE db_datareader ADD MEMBER [acme-api-production];
  ALTER ROLE db_datawriter ADD MEMBER [acme-api-production];
  ```

  The connection string holds no secret: `Server=tcp:<server>.database.windows.net,1433;Database=<database>;Authentication=Active Directory Managed Identity;User Id=<client id of the identity>;Encrypt=True;`. Developers and pipelines use `Authentication=Active Directory Default`, which signs in as whoever ran `az login`.
- **Do** close public network access where the app reaches the database privately, or allow only the app's outbound addresses ([infrastructure](../platform/infrastructure-terraform.md#secure-defaults)).
- **Do** keep point-in-time backups for 35 days in production, add long-term retention when the business or law needs it, and practise a restore ([infrastructure](../platform/infrastructure-terraform.md#backups-and-recovery)).
- **Do** develop and test against the same engine: SQL Server 2025 in a container (`mcr.microsoft.com/mssql/server:2025-latest`).

## Finding slow queries

- **Do** watch query durations in Application Insights: the OpenTelemetry distribution records every SQL call as a dependency, with its duration.
- **Do** read Query Store's top queries in Azure SQL (on by default) when the database is busy, and add the indexes it shows are missing after checking they're used.
- **Do** log generated SQL in development by setting the `Microsoft.EntityFrameworkCore.Database.Command` category to `Information`. Keep it at `Warning` elsewhere.
