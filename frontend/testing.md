# Frontend testing

How Blazor frontends are tested: components with bUnit, the main journeys and accessibility in a real browser with Playwright. Backend tests are in [backend/testing.md](../backend/testing.md); its rules on naming, layout, made-up data and flaky tests apply here too.

Sources: Microsoft's [testing Razor components](https://learn.microsoft.com/aspnet/core/blazor/test), [bUnit](https://bunit.dev/docs/getting-started/), [Playwright for .NET](https://playwright.dev/dotnet/docs/intro) and Deque's [axe-core for .NET](https://github.com/dequelabs/axe-core-nuget).

## Test projects

| Project | Tests | Tools | Runs |
|---------|-------|-------|------|
| `Acme.Web.Tests` | Components, pages, forms, page authorization | NUnit, bUnit | Every build, in milliseconds |
| `Acme.EndToEndTests` | The main journeys and accessibility, in a browser, against the running app | NUnit, Playwright, axe | A CI job of its own, in minutes |

Each frontend host has a bUnit project, which also tests the library components the host uses. A library shared by several hosts gets its own test project.

## Component tests with bUnit

bUnit renders a component in memory, without a browser, and lets a test click, type and read the result. Test what the user sees and does, not how the component works inside.

```csharp
public sealed class OrderSummaryCardTests
{
    [Test]
    public async Task ViewOrderButton_Clicked_RaisesOnSelectedWithTheOrderId()
    {
        await using var context = new BunitContext();
        var order = new OrderSummary(Guid.NewGuid(), "PO-1", 10m, "Placed");
        Guid? selectedId = null;

        var card = context.Render<OrderSummaryCard>(parameters => parameters
            .Add(component => component.Order, order)
            .Add(component => component.OnSelected, (Guid id) => selectedId = id));
        card.Find("button").Click();

        Assert.That(selectedId, Is.EqualTo(order.Id));
    }
}
```

Pages are tested with their real typed client over a fake HTTP handler, so the client's handling of each status is tested too. Typed clients are sealed classes without interfaces; the handler is the seam.

```csharp
public sealed class OrdersPageTests
{
    [Test]
    public async Task OrdersPage_ApiUnreachable_ShowsAnErrorMessage()
    {
        await using var context = new BunitContext();
        var httpClient = new HttpClient(new UnreachableHandler()) { BaseAddress = new Uri("https://api.test/") };
        context.Services.AddSingleton(new OrdersApiClient(httpClient, NullLogger<OrdersApiClient>.Instance));

        var page = context.Render<OrdersPage>();

        page.WaitForAssertion(() => Assert.That(page.Find("[role=alert]").TextContent, Does.Contain("couldn't load")));
    }

    [Test]
    public async Task OrdersPage_ApiReturnsOrders_ShowsOneCardPerOrder()
    {
        await using var context = new BunitContext();
        var json = """[{"id":"6f1c8f5e-1d2b-4c3a-9e8f-0a1b2c3d4e5f","reference":"PO-9","total":12.5,"status":"Placed"}]""";
        var httpClient = new HttpClient(new JsonHandler(json)) { BaseAddress = new Uri("https://api.test/") };
        context.Services.AddSingleton(new OrdersApiClient(httpClient, NullLogger<OrdersApiClient>.Instance));

        var page = context.Render<OrdersPage>();

        page.WaitForAssertion(() => Assert.That(page.FindAll("article.order-card"), Has.Count.EqualTo(1)));
    }

    private sealed class UnreachableHandler : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            throw new HttpRequestException("Connection refused");
    }

    private sealed class JsonHandler(string json) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(json, Encoding.UTF8, "application/json") });
    }
}
```

Forms are tested by filling them in and submitting, including the API's answers:

```csharp
[Test]
public async Task Save_ApiRejectsAField_ShowsTheMessageNextToThatField()
{
    await using var context = new BunitContext();
    const string ValidationProblem = """{"title":"One or more validation errors occurred.","status":400,"errors":{"Reference":["This reference is not valid."]}}""";
    var httpClient = new HttpClient(new ProblemHandler(HttpStatusCode.BadRequest, ValidationProblem)) { BaseAddress = new Uri("https://api.test/") };
    context.Services.AddSingleton(new OrdersApiClient(httpClient, NullLogger<OrdersApiClient>.Instance));
    var page = context.Render<NewOrderPage>();

    page.Find("#reference").Change("PO-1");
    page.Find("#total").Change("10");
    page.Find("form").Submit();

    page.WaitForAssertion(() => Assert.That(page.Find(".validation-message").TextContent, Is.EqualTo("This reference is not valid.")));
}
```

Components that depend on the signed-in user get a fake one:

```csharp
[Test]
public async Task UserGreeting_SignedIn_ShowsTheUserName()
{
    await using var context = new BunitContext();
    context.AddAuthorization().SetAuthorized("Sam Example");

    var greeting = context.Render<UserGreeting>();

    Assert.That(greeting.Markup, Does.Contain("Signed in as Sam Example"));
}
```

`AddAuthorization()` alone gives a user who isn't signed in; `SetRoles` and `SetClaims` add roles and claims.

### What each page's tests cover

1. **Loading**: what shows while data loads, when the page shows anything.
2. **Success**: the data, and the empty state when there is none.
3. **Every problem the API can return**: 401 (sign in again), 403, 404, 409 or 422 (the problem's detail), 5xx and no answer (try again).
4. **Forms**: a rule the form checks itself, the API's field errors next to their fields, a conflict, and the button disabled while saving.
5. **Events**: what each button and link raises or navigates to.

### Rules

- **Do** find elements the way a user identifies them: by `id`, label, role or visible text. **Avoid** selectors that depend on layout (`div > div:nth-child(2)`).
- **Do** wait with `WaitForAssertion` for anything that happens after an `await`. **Never** use `Thread.Sleep` or `Task.Delay`.
- **Avoid** comparing whole markup snapshots: any harmless change to the markup breaks them.
- **Do** keep bUnit's JavaScript interop strict (the default), so an unexpected call fails the test, and set up the calls a component should make with `context.JSInterop`.
- **Never** test the framework (that `InputText` binds, that `NavLink` adds a class).

## Page authorization

Two tests check that every page states its authorization, and that only the listed pages are open to everyone. They are the frontend version of the API's [endpoint security tests](../backend/testing.md#security-tests).

```csharp
public sealed class PageAuthorizationTests
{
    private static readonly string[] s_allowedAnonymousPages = ["/Error", "/not-found"];

    [Test]
    public void AnonymousPages_AreOnlyTheAllowedOnes()
    {
        var anonymousPages = Pages()
            .Where(page => page.IsDefined(typeof(AllowAnonymousAttribute), inherit: true))
            .SelectMany(Routes)
            .Order(StringComparer.Ordinal);

        Assert.That(anonymousPages, Is.EqualTo(s_allowedAnonymousPages));
    }

    [Test]
    public void OtherPages_RequireAuthorization()
    {
        var unprotected = Pages()
            .Where(page => !page.IsDefined(typeof(AllowAnonymousAttribute), inherit: true))
            .Where(page => !page.IsDefined(typeof(AuthorizeAttribute), inherit: true))
            .SelectMany(Routes);

        Assert.That(unprotected, Is.Empty);
    }

    private static IEnumerable<Type> Pages() =>
        typeof(App).Assembly.GetTypes().Where(type => type.IsDefined(typeof(RouteAttribute), inherit: false));

    private static IEnumerable<string> Routes(Type page) =>
        page.GetCustomAttributes(typeof(RouteAttribute), inherit: false).Cast<RouteAttribute>().Select(route => route.Template);
}
```

A page outside `Components/Pages` (which `_Imports.razor` doesn't cover) with no attribute fails the second test. Adding a page to `s_allowedAnonymousPages` is a security decision; the pull request says why.

## End-to-end tests with Playwright

End-to-end tests drive a real browser against the running app. They're slower and more fragile than bUnit tests, so they cover only the journeys that would hurt most if broken: signing in, the product's main task, paying.

```bash
dotnet new nunit -n Acme.EndToEndTests -o tests/Acme.EndToEndTests
dotnet add tests/Acme.EndToEndTests package Microsoft.Playwright.NUnit
dotnet add tests/Acme.EndToEndTests package Deque.AxeCore.Playwright
dotnet build tests/Acme.EndToEndTests
pwsh tests/Acme.EndToEndTests/bin/Debug/net11.0/playwright.ps1 install --with-deps chromium
```

Each Playwright release expects its own browser build, so install the browser again after updating the package.

```csharp
[Parallelizable(ParallelScope.Self)]
public sealed class OrdersPageTests : PageTest
{
    public override BrowserNewContextOptions ContextOptions() => new()
    {
        BaseURL = TestContext.Parameters.Get("BaseUrl", "https://localhost:7001"),
    };

    [Test]
    public async Task OrdersPage_CustomerWithTwoOrders_ShowsBothOrders()
    {
        await Page.GotoAsync("/orders");

        await Expect(Page.GetByRole(AriaRole.Heading, new() { Name = "Orders", Level = 1 })).ToBeVisibleAsync();
        await Expect(Page.GetByRole(AriaRole.Article)).ToHaveCountAsync(2);
    }
}
```

- **Do** find elements by role and accessible name (`GetByRole`, `GetByLabel`, `GetByText`). Add a `data-testid` only where nothing a user sees identifies the element. Tests written this way also check that the page is accessible.
- **Do** rely on Playwright's assertions, which wait (`Expect(...).ToBeVisibleAsync()`). **Never** wait a fixed time.
- **Do** give each test its own made-up data. `PageTest` gives each test a new browser context, so tests share no cookies or storage.
- **Do** run headless Chromium by default. Add WebKit when many users are on iPhones or Safari.
- **Do** turn on tracing (`Context.Tracing.StartAsync`) only while investigating a failure; it slows every test.

### Signing in during end-to-end tests

- **Never** script the identity provider's real sign-in page. Multi-factor prompts, bot checks and lockouts make it fail, and it needs real credentials in CI.
- **Do** give the apps a test sign-in mode that works only in the environments named `Ci` and `Development`. It signs in made-up users (for example a free and a paying customer), and the API accepts their test tokens in the same mode. Both apps refuse to start with it anywhere else:

  ```csharp
  public static bool IsTestSignInEnabled(this WebApplicationBuilder builder)
  {
      var enabled = builder.Configuration.GetValue<bool>("TestSignIn:Enabled");
      if (enabled && !builder.Environment.IsEnvironment("Ci") && !builder.Environment.IsDevelopment())
      {
          throw new InvalidOperationException("Test sign-in is only allowed in the Ci and Development environments.");
      }

      return enabled;
  }
  ```

  A WebAssembly app (F2, F3's `.Client`) has the same guard on `WebAssemblyHostBuilder`, reading `builder.Configuration["TestSignIn:Enabled"]` and checking `builder.HostEnvironment`.
- **Do** turn it on in both apps' `appsettings.Development.json` (`"TestSignIn": { "Enabled": true }`; for F2 the file is `wwwroot/appsettings.Development.json`), so a new clone runs locally before the app registrations exist. The fallback policy, `[Authorize]` and the API's authorization still apply: a request without a test user gets 401. Development is allowed because no deployed app runs in it; the guard keeps the mode out of every other environment.
- **Do** test the guard in the API's integration tests: in Development a request with the test user gets 200 and one without gets 401, and the API refuses to start with test sign-in on in Production and Staging. The factory uses the API's own test sign-in, not the test scheme from [backend testing](../backend/testing.md#integration-tests), and the test database's connection string (expose it from `TestEnvironment` as `DatabaseConnectionString`). The WebAssembly guard has no test: a unit test can't create a `WebAssemblyHostBuilder`.

  ```csharp
  public sealed class TestSignInTests
  {
      [Test]
      public async Task TestSignIn_InDevelopment_SignsInTheUserInTheHeader()
      {
          await using var api = new TestSignInApiFactory("Development");
          using var client = api.CreateClient();
          client.DefaultRequestHeaders.Add("X-Test-User", "test-user-1");

          using var response = await client.GetAsync(new Uri("/orders", UriKind.Relative));

          Assert.That(response.StatusCode, Is.EqualTo(HttpStatusCode.OK));
      }

      [Test]
      public async Task TestSignIn_InDevelopmentWithoutTheHeader_Returns401()
      {
          await using var api = new TestSignInApiFactory("Development");
          using var client = api.CreateClient();

          using var response = await client.GetAsync(new Uri("/orders", UriKind.Relative));

          Assert.That(response.StatusCode, Is.EqualTo(HttpStatusCode.Unauthorized));
      }

      [TestCase("Production")]
      [TestCase("Staging")]
      public async Task TestSignIn_OutsideCiAndDevelopment_RefusesToStart(string environment)
      {
          await using var api = new TestSignInApiFactory(environment);

          Assert.Throws<InvalidOperationException>(() => api.CreateClient());
      }

      private sealed class TestSignInApiFactory(string environment) : WebApplicationFactory<Program>
      {
          protected override void ConfigureWebHost(IWebHostBuilder builder)
          {
              builder.UseEnvironment(environment);
              builder.UseSetting("TestSignIn:Enabled", "true");
              builder.UseSetting("ConnectionStrings:Database", TestEnvironment.DatabaseConnectionString);
          }
      }
  }
  ```

- **Do** say in `AGENTS.md` how to sign in with Entra ID locally instead: once the app registrations exist and their placeholders are filled in, set `TestSignIn:Enabled` to `false` in both `appsettings.Development.json` files without committing it (for a server host, the environment variable `TestSignIn__Enabled=false` also works). Consider turning it off in Development for good once the registrations exist, so local runs catch sign-in problems early.

- **Do** switch off every setting that reaches an outside service (payments, email, AI, analytics) in `appsettings.Ci.json`, so CI never calls a live service. Add the switch there when adding the setting.
- **Do** start each run from a fresh database in a container, seeded with made-up data.
- **Consider**, for checks against a shared test environment from a developer's machine, signing in once by hand and reusing the saved session (`BrowserNewContextOptions.StorageStatePath`). Saved sessions never go in the repository or CI.

## Accessibility checks

Each end-to-end test that opens a page also runs axe on it once it has loaded, and allows no violations:

```csharp
[Test]
public async Task OrdersPage_Loaded_HasNoAccessibilityViolations()
{
    await Page.GotoAsync("/orders");
    await Expect(Page.GetByRole(AriaRole.Heading, new() { Name = "Orders", Level = 1 })).ToBeVisibleAsync();

    var result = await Page.RunAxe();

    Assert.That(result.Violations.Select(violation => $"{violation.Id}: {violation.Help}"), Is.Empty);
}
```

- **Do** fix violations rather than disabling rules. A rule may be disabled only for a third-party component the team can't change, with the reason next to it.
- Automated checks find only some problems. Keyboard and screen-reader checks ([accessibility](blazor-codebase-rules.md#accessibility)) cover the rest.

## Screenshots

- **Do** attach screenshots of each changed page, at desktop and phone widths, to pull requests that change the UI ([pull requests](../platform/git-and-pull-requests.md#pull-requests)). Playwright takes them with `Page.SetViewportSizeAsync` and `Page.ScreenshotAsync(new() { FullPage = true })`.
- **Consider** drawing a mock-up of a new or reshaped page, with the app's own styles and made-up data, and agreeing on it before writing the code.

## In CI

- bUnit tests run in the main CI job with every other test (`dotnet test`).
- End-to-end tests run in a job of their own: start SQL Server in a container, start the API and the web app in the `Ci` environment, install the browser, run the tests, and upload screenshots of failures. Add the job when the app has its first journey worth protecting; until then the bUnit tests are enough.
