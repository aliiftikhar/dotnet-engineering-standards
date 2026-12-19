# Observability

How the apps report what they're doing, and how the team finds out when something is wrong: logs, traces and metrics through OpenTelemetry to Application Insights, health checks, alerts and runbooks. The rules for writing log calls in code are in [backend codebase rules](../backend/codebase-rules.md#logging).

Sources: Microsoft's documentation on the [Azure Monitor OpenTelemetry distro](https://learn.microsoft.com/azure/azure-monitor/app/opentelemetry-enable?tabs=aspnetcore), [logging in .NET](https://learn.microsoft.com/dotnet/core/extensions/logging/overview) and [health checks](https://learn.microsoft.com/aspnet/core/host-and-deploy/health-checks); the distro's own changelog for its sampling defaults; [OpenTelemetry](https://opentelemetry.io/docs/concepts/signals/) and [W3C Trace Context](https://www.w3.org/TR/trace-context/); and Google's [Site Reliability Engineering](https://sre.google/sre-book/monitoring-distributed-systems/) chapter on monitoring.

## Principles

- **One pipeline.** Every app sends its logs, traces and metrics through OpenTelemetry to one Application Insights resource per environment.
- **Each signal answers one question.** Logs say what happened, traces where the time went, metrics how much and how often.
- **Alert on what users feel** (errors, slowness, the site being down), not on every cause, and give every alert a runbook.
- **No personal data in telemetry.** Ids, never names, emails or what people typed.

## Setup

Every ASP.NET Core host (the API and the Blazor Server apps) uses the Azure Monitor OpenTelemetry distro, `Azure.Monitor.OpenTelemetry.AspNetCore`:

```csharp
// Traces, metrics and logs go to Application Insights when its connection string is set (App Service sets it).
if (!string.IsNullOrEmpty(builder.Configuration["APPLICATIONINSIGHTS_CONNECTION_STRING"]))
{
    // Keep every log, errors included, even when sampling drops its request's trace.
    builder.Services.AddOpenTelemetry().UseAzureMonitor(options => options.EnableTraceBasedLogsSampler = false);
}
```

Blazor Server apps (F1, F1a and F3's server) also record how many circuits are open, which is what limits how many users one instance can hold:

```csharp
builder.Services.AddOpenTelemetry()
    .UseAzureMonitor(options => options.EnableTraceBasedLogsSampler = false)
    .WithMetrics(metrics => metrics.AddMeter("Microsoft.AspNetCore.Components.Server.Circuits"));
```

- **Do** use the distro in new apps, as Microsoft recommends. It collects incoming requests, outgoing HTTP and SQL calls, exceptions, `ILogger` logs and the standard metrics. **Don't** add the classic Application Insights SDK (`Microsoft.ApplicationInsights.AspNetCore`) next to it.
- **Do** create Application Insights on a Log Analytics workspace, one per environment, in Terraform, and set the app's `APPLICATIONINSIGHTS_CONNECTION_STRING` from it. Locally the variable is unset and logs go to the console only.
- **Do** set up Azure Functions (isolated worker) the way [Microsoft's Functions guide](https://learn.microsoft.com/azure/azure-functions/opentelemetry-howto) shows instead: `Microsoft.Azure.Functions.Worker.OpenTelemetry` with the Azure Monitor exporter, and `"telemetryMode": "OpenTelemetry"` in `host.json`.
- **Consider** turning off local authentication on Application Insights and sending telemetry with the app's managed identity (`options.Credential`), so nothing else can write to it.
- **F2 (WebAssembly in the browser):** the API's telemetry covers every call the app makes. Add the Application Insights JavaScript SDK only when browser errors must be seen; it needs a `connect-src` entry in the [Content Security Policy](security.md#security-headers) and, in a customer app, consent.

### Sampling

- Since version 1.5.0 the distro keeps at most **5 traces a second** by default and drops the rest. A mid-sized app is often below that rate, so it keeps everything; busier apps keep a sample.
- The **standard metrics** (request rate, failed requests, response times, dependency calls) are counted before sampling, so charts and [alerts](#alerts) built on them are exact. Build alerts on these metrics, not on counting rows in the `requests` table.
- By default the distro also **drops the logs of a dropped trace, errors included**. `EnableTraceBasedLogsSampler = false`, as above, keeps every log, so the trace id in an error response always finds its log entries.
- **Do** keep the default rate until a question can't be answered with it. When it must change, raise `TracesPerSecond` rather than turning sampling off, and check the cost first.

## Logging

| Level | Use it for | Example |
|-------|-----------|---------|
| `Trace`, `Debug` | Details for local debugging. Off outside development | Values in a calculation |
| `Information` | Events the business or support would ask about | "Order {OrderId} was placed", "Expired {ExpiredCount} draft orders" |
| `Warning` | Something went wrong and was handled, or will need attention if it keeps happening | A declined payment, a retry, a setting near its limit |
| `Error` | An operation failed and someone may need to act | An unhandled exception, a background job run that failed |
| `Critical` | The app can't continue | It can't reach its database at startup |

Production settings in `appsettings.json`:

```json
{
  "Logging": {
    "LogLevel": {
      "Default": "Information",
      "Microsoft.AspNetCore": "Warning",
      "Microsoft.EntityFrameworkCore": "Warning"
    }
  }
}
```

- **Do** log with message templates and named placeholders in PascalCase (`{OrderId}`). Each placeholder becomes a column in Application Insights (`customDimensions.OrderId`), so use the same name for the same thing everywhere.
- **Do** log an exception once, where it's handled, passing the exception object. Unhandled exceptions are already logged by the exception handler, and failed handlers by the failure logging behavior ([backend architecture](../backend/architecture.md)): **don't** catch, log and rethrow.
- **Never** log personal data, secrets, tokens, connection strings, or whole request and response bodies ([security](security.md#personal-data)). Log the record's id instead.
- **Don't** log at `Information` inside loops or on every request: the request itself is already recorded.
- **Do** set how long logs are kept on the Log Analytics workspace (for example 90 days in production and 30 in test), and a daily cap in test environments.

## Correlation

Every request gets a [W3C trace context](https://www.w3.org/TR/trace-context/), and `HttpClient` and the Azure SDKs pass it on. One click in the browser, the web app's call to the API and the API's SQL queries share one **operation id** in Application Insights, and the application map and the end-to-end transaction view show them together.

The `traceId` in every problem details response is that context: `00-<trace id>-<span id>-<flags>`. The 32 characters of the trace id are the `operation_Id` to search for in Application Insights, under Logs:

```kusto
union requests, dependencies, traces, exceptions
| where operation_Id == "d8d6fa574dead5d8b2044419dfd0c34c"
| project timestamp, itemType, name, message, resultCode, duration, problemId
| order by timestamp asc
```

- **Do** keep `traceId` in error responses ([API design](../backend/api-design.md)) and show it on the web app's error page as a reference people can quote to support. The Blazor template's error page shows it as the request id.
- **Consider** starting an activity for each background job run, so the run's logs and SQL calls share an operation id too: an `ActivitySource` named after the app (`Acme.Api.BackgroundJobs`), registered with `.WithTracing(tracing => tracing.AddSource(...))`, and `using var activity = activitySource.StartActivity("ExpireDraftOrders");` at the start of each run.

## Metrics

- The distro's standard metrics cover the [four golden signals](https://sre.google/sre-book/monitoring-distributed-systems/#xref_monitoring_golden-signals) for requests: traffic (request rate), errors (failed requests), latency (response times) and, with the host's CPU and memory metrics, saturation.
- **Do** watch open circuits per instance in Blazor Server apps. Each circuit holds the user's component state on the server, so memory grows with them ([frontend hosting](../frontend/blazor-architecture.md#hosting-and-scaling)).
- **Consider** a business metric (orders placed, sign-ups) with a `System.Diagnostics.Metrics.Meter` when the business wants it on a dashboard. Name the meter after the app and the instruments in lowercase dotted form (`acme.orders.placed`), and register the meter with `.WithMetrics(metrics => metrics.AddMeter(...))`.

## Health checks

The API and the web apps expose `/health/live` and `/health/ready` ([API design](../backend/api-design.md#health-endpoints)).

| Who calls it | Endpoint | What happens when it fails |
|--------------|----------|----------------------------|
| The deployment, before swapping slots | `/health/ready` | The deployment stops, and production keeps the old version ([CI/CD](ci-cd-github-actions.md#deployments)) |
| App Service's health check | `/health/ready` | The instance stops getting traffic, and is replaced if it stays unhealthy. App Service never takes out every instance at once |
| Container Apps probes | Liveness: `/health/live`. Readiness: `/health/ready` | Liveness restarts the container; readiness stops traffic to it |
| An Application Insights standard availability test, from several regions | `/health/ready` | The "site down" alert below |

- **Do** check only what the app can't work without (its database), keep each check fast, and return no details: the default response is just `Healthy` or `Unhealthy`.
- **Don't** check other teams' services or optional features in `/health/ready`: their outage would take your app out of service too. Watch them with dependency alerts instead.

## Alerts

Starting set for every product, created in Terraform with the infrastructure. Tune the thresholds after a few weeks of real traffic.

| Alert | Signal | Starting threshold | Severity |
|-------|--------|--------------------|----------|
| Site down | Availability test | Failing from 2 or more locations for 5 minutes | 0 (critical) |
| Server errors | Failed requests (standard metric) | More than 10 in 15 minutes; scale it with traffic | 1 (error) |
| Slow responses | Server response time (standard metric) | Average over 1 second for 15 minutes | 2 (warning) |
| A dependency failing | Failed dependency calls (standard metric) | More than 10 in 15 minutes | 1 |
| Background job failed | Error logs from the job (log search alert) | Any in 1 hour | 2 |
| Database under pressure | Azure SQL CPU or data IO; storage | Over 80% for 15 minutes; storage over 85% | 2 |
| App Service under pressure | Plan CPU or memory; health check status | Over 80% for 15 minutes; health check below 100% | 2 |
| Unusual access failures | Requests with result code 401, 403 or 429 | A dynamic threshold (well above the usual rate) | 2 |
| Spending | Cost Management budget | 80% and 100% of the monthly budget | Email only |

- **Do** send every alert to an action group (email plus the team's chat or on-call tool), with a severity (Azure Monitor counts from 0, critical, to 4), and put the link to its runbook in the alert's description.
- **Do** use metric alerts on the standard metrics where they fit: they are cheap, near real time and unaffected by sampling. Use log search alerts only for what the metrics can't express.
- **Do** alert on symptoms users feel first. A cause (high CPU) alerts only when it predicts a symptom.
- **Do** delete or retune an alert that fires without anyone needing to act. Alerts people learn to ignore hide the real ones.
- **Do** create the same alerts in the test environment, sent to the team's chat only, so changes to them are tested before production.

## Runbooks

Each alert has a runbook in `docs/runbooks/<alert>.md`:

```markdown
# Server errors

**What it means:** more than 1% of requests to the API failed with a server error over 15 minutes.
**Who is affected:** users of <the features behind the failing endpoints>.

## Check
1. Application Insights, Failures: which operations fail, and the top exception.
2. Was there a deployment in the last hour? (GitHub, the Deploy workflow.)
3. Are dependencies failing? (Failures, Dependencies tab; Azure status page.)

## Fix
- Caused by a deployment: swap the slots back (see "Rolling back" in the deploy guide).
- A dependency is down: <what the app does meanwhile, who to contact>.
- Otherwise: <steps>.

## After
If users were affected, write an incident note within two working days.
```

- **Do** write an incident note for every incident users noticed: what happened, the timeline, the cause, and actions as issues. Keep it blameless: ask what let it happen, not who did it.

## Review checklist

- [ ] New code paths log what support would need, at the right level, with ids and no personal data.
- [ ] Errors are logged once, with the exception.
- [ ] A new dependency that matters has a dependency alert, or is covered by an existing one.
- [ ] A new background job logs its runs and failures, and its failure alert exists.
- [ ] A new alert has a runbook.
