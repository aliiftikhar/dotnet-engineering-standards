# Blazor frontend architecture

How Blazor frontends are shaped, laid out, signed in and connected to the backend. Rules for writing components are in [blazor-codebase-rules.md](blazor-codebase-rules.md); tests are in [testing.md](testing.md).

Sources: Microsoft's Blazor documentation on [render modes](https://learn.microsoft.com/aspnet/core/blazor/components/render-modes), [prerendering](https://learn.microsoft.com/aspnet/core/blazor/components/prerender), [securing a Blazor Web App with Microsoft Entra ID](https://learn.microsoft.com/aspnet/core/blazor/security/blazor-web-app-with-entra), [server-side state](https://learn.microsoft.com/aspnet/core/blazor/state-management/server) and [hosting server-side apps](https://learn.microsoft.com/aspnet/core/blazor/host-and-deploy/server/); the Azure Architecture Center's [Backends for Frontends pattern](https://learn.microsoft.com/azure/architecture/patterns/backends-for-frontends); and [RFC 10017, OAuth 2.0 for Browser-Based Applications](https://www.rfc-editor.org/rfc/rfc10017).

## Choose a shape

| Shape | Where the UI runs | Sign-in | Reaches the backend through | Use when |
|-------|-------------------|---------|-----------------------------|----------|
| **F1. Blazor Web App, Interactive Server** (the default) | On the server; the browser keeps a SignalR connection to it (a *circuit*) | OpenID Connect; a cookie in the browser, tokens in a server-side cache | The API over HTTP, with the user's access token | A signed-in business app used on reliable networks |
| **F1a. F1 calling use cases in process** | On the server | OpenID Connect and a cookie; no tokens | The mediator, in the same process | Blazor Server is the only client of the backend |
| **F2. Blazor WebAssembly, standalone** | In the browser, served as static files | MSAL in the browser; tokens in the browser | The API over HTTP, with an access token | Internal and admin tools |
| **F3. Blazor Web App, WebAssembly or Auto, with a `.Client` project** | Rendered on the server first, then in the browser | OpenID Connect on the server; the browser holds only a cookie | Its own server, which forwards calls to the API with the user's token (a backend for frontend) | Public apps with many users, where a circuit per user costs too much, or users on unreliable networks |
| **F4. Razor class library** | Wherever its host runs | The host's | The host's typed clients | Two or more hosts show the same components |
| **F5. .NET MAUI Blazor Hybrid** | In a native app's web view | MSAL.NET with the system browser | The API over HTTP, with an access token | A store app is needed and its screens can be shared with the web |

Decide in this order:

1. **Does anything other than this web app call the backend** (an admin app, a mobile app, partners)? If not, use **F1a** and add the API when a second client arrives. If so, the backend is an API; carry on.
2. **The main app** is **F1**, unless it has many anonymous or occasional users, or users on unreliable networks: then **F3**.
3. **An admin tool** is a few pages in the main app behind an admin role. When it grows into its own app, it's **F2**.
4. **Components that two hosts show** move into an **F4** library, when the second host arrives and not before.
5. **A store app** is **F5**, reusing F4's components.

### Render modes

- **Do** set one render mode for the whole app, on `Routes` and `HeadOutlet` in `App.razor`: `InteractiveServer` for F1, `InteractiveWebAssembly` or `InteractiveAuto` for F3. Each mode a page can run in is another set of cases its components must handle.
- **Consider**, in F3 only, serving public pages that only show content (a home page, help) with static server rendering, by excluding them from interactive routing with [`[ExcludeFromInteractiveRouting]`](https://learn.microsoft.com/aspnet/core/blazor/components/render-modes#static-ssr-pages-in-an-interactive-app). They then need no circuit and no download.

### Prerendering

The server renders each page to HTML first, so content shows before the circuit connects or the WebAssembly runtime downloads, then renders it again interactively.

- **Do** keep prerendering on (the default) and write every component so it works both prerendered and interactive:
  - Load data in `OnInitializedAsync` and keep it in a `[PersistentState]` property. The interactive render then reuses what the prerender loaded instead of calling the API again ([example](#calling-the-api)).
  - Call JavaScript, and anything built on it such as browser storage, only in `OnAfterRenderAsync(firstRender)`. Neither exists during prerendering.
- **Consider** turning prerendering off in an app that is entirely behind sign-in, where search engines see nothing and a quicker first paint matters less: `<Routes @rendermode="new InteractiveServerRenderMode(prerender: false)" />`. Components still follow the rules above, so it can be turned back on.

## Project structure

Pages live in the host, grouped by feature. A component moves into the F4 library when a second host shows it, and so do the API clients and their models when a second host calls the same API.

```
src/
├── Acme.Web/                          F1 host
│   ├── Components/
│   │   ├── App.razor                  the HTML document and the render mode
│   │   ├── Routes.razor               router; pages need sign-in unless they say otherwise
│   │   ├── _Imports.razor
│   │   ├── Layout/                    MainLayout, NavMenu, ReconnectModal, UserGreeting
│   │   └── Pages/
│   │       ├── _Imports.razor         @attribute [Authorize] for every page below
│   │       ├── Error.razor            [AllowAnonymous]
│   │       ├── NotFound.razor         [AllowAnonymous]
│   │       └── Orders/                one folder per feature
│   │           ├── OrdersPage.razor
│   │           ├── OrdersPage.razor.cs
│   │           ├── NewOrderPage.razor
│   │           ├── NewOrderPage.razor.cs
│   │           └── NewOrderForm.cs    the form's model
│   ├── Identity/                      sign-in endpoints, the access token handler, API options
│   ├── wwwroot/                       app.css (design tokens), images
│   ├── appsettings.json
│   └── Program.cs
├── Acme.UI/                           F4: shared by two or more hosts
│   ├── Api/                           OrdersApiClient, ApiResult, ApiProblem
│   ├── Orders/                        OrderSummaryCard.razor, .razor.cs, .razor.css; OrderSummary; NewOrder
│   └── _Imports.razor
├── Acme.Admin/                        F2, from `dotnet new blazorwasm --auth SingleOrg`
│   ├── Api/                           ApiAuthorizationMessageHandler
│   ├── Layout/                        MainLayout, NavMenu, LoginDisplay, RedirectToLogin
│   ├── Pages/                         Authentication.razor handles authentication/{action}
│   ├── wwwroot/
│   │   ├── appsettings.json           downloaded by every visitor: public values only
│   │   ├── index.html
│   │   └── staticwebapp.config.json   Azure Static Web Apps: fallback route and headers
│   └── Program.cs
└── Acme.Portal/                       F3
    ├── Acme.Portal/                   server: sign-in, the /api forwarder, pages rendered on the server
    └── Acme.Portal.Client/            components and pages that run in the browser
```

A .NET MAUI app (F5) starts from `dotnet new maui-blazor-web`, which creates the native app, a web app and the shared library they both use. The MAUI workload must be installed.

## Sign-in

Who the users are decides the identity provider: Microsoft Entra ID for staff, Microsoft Entra External ID for customers ([security](../platform/security.md#identifying-users)). Every shape signs in with OpenID Connect. What differs is where the tokens live.

### F1 and F1a: OpenID Connect on the server

The server signs the user in and keeps a cookie session. In F1 it also gets access tokens for the API and keeps them in a token cache on the server; they never reach the browser.

```csharp
builder.Services.AddAuthentication(OpenIdConnectDefaults.AuthenticationScheme)
    .AddMicrosoftIdentityWebApp(builder.Configuration.GetSection("AzureAd"))
    .EnableTokenAcquisitionToCallDownstreamApi()        // F1 only
    .AddDistributedTokenCaches();                       // F1 only
builder.Services.AddAuthorizationBuilder()
    .SetFallbackPolicy(new AuthorizationPolicyBuilder().RequireAuthenticatedUser().Build());
builder.Services.AddCascadingAuthenticationState();

if (builder.Environment.IsDevelopment())
{
    builder.Services.AddDistributedMemoryCache();
}
else
{
    // Tokens outlive restarts and deployments, are shared by every instance, and are encrypted at rest
    // with the data-protection keys below.
    builder.Services.AddDistributedSqlServerCache(options =>
    {
        options.ConnectionString = builder.Configuration.GetConnectionString("TokenCache")
            ?? throw new InvalidOperationException("Connection string 'TokenCache' is not configured.");
        options.SchemaName = "cache";
        options.TableName = "TokenCache";
    });
    builder.Services.Configure<MsalDistributedTokenCacheAdapterOptions>(options => options.Encrypt = true);

    var dataProtection = builder.Configuration.GetRequiredSection("DataProtection");
    TokenCredential credential = new ManagedIdentityCredential(
        ManagedIdentityId.FromUserAssignedClientId(dataProtection["ManagedIdentityClientId"]!));
    builder.Services.AddDataProtection()
        .SetApplicationName("Acme.Web")
        .PersistKeysToAzureBlobStorage(new Uri(dataProtection["BlobUri"]!), credential)
        .ProtectKeysWithAzureKeyVault(new Uri(dataProtection["KeyUri"]!), credential);
}
// ...
app.MapStaticAssets().AllowAnonymous();
app.MapAuthenticationEndpoints();
```

- **Do** give the app a credential with no secret in Azure: a federated credential that trusts the app's managed identity (`"ClientCredentials": [{ "SourceType": "SignedAssertionFromManagedIdentity", "ManagedIdentityClientId": "<client id>" }]` in the `AzureAd` section), or a certificate in Key Vault. Developers sign in to a separate development app registration whose secret is in user secrets.
- **Do** keep the token cache in a store that outlives the app and is shared by its instances, and set `Encrypt = true`. Microsoft's own guidance is to never run the in-memory cache in production: tokens vanish on every restart and differ between instances. The SQL Server cache costs no new service; create its table once per environment with `dotnet sql-cache create "<connection string>" cache TokenCache` (the `dotnet-sql-cache` tool). Use Redis instead when the product already runs one.
- **Do** share the data-protection keys between instances and deployment slots, in Blob Storage, encrypted with a Key Vault key. Cookies, antiforgery tokens, the encrypted token cache and circuits all depend on them. Use a versionless key identifier so Key Vault can rotate the key.
- **Do** require sign-in everywhere with the fallback policy, and say so on pages too: `@attribute [Authorize]` in `Components/Pages/_Imports.razor` covers every page below it, and `[AllowAnonymous]` marks the few public ones (`Error`, `NotFound`). The fallback policy guards HTTP requests, including the circuit's connection; the page attributes guard navigation inside the circuit. A test checks both ([frontend testing](testing.md#page-authorization)). `MapStaticAssets()` needs `AllowAnonymous()`, or the sign-in page loads without its styles.
- **Do** use `AuthorizeRouteView` in `Routes.razor` with a `NotAuthorized` message, for users who are signed in but lack a role.

Sign-in and sign-out are two endpoints. Sign-out is a `POST` from a form with an antiforgery token, so another site can't sign users out. Both endpoints only return to addresses inside the app:

```csharp
internal static class AuthenticationEndpoints
{
    public static IEndpointRouteBuilder MapAuthenticationEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/authentication");

        group.MapGet("/login", (string? returnUrl) => TypedResults.Challenge(
            new AuthenticationProperties { RedirectUri = LocalUrlOrRoot(returnUrl) }))
            .AllowAnonymous();

        group.MapPost("/logout", ([FromForm] string? returnUrl) => TypedResults.SignOut(
            new AuthenticationProperties { RedirectUri = LocalUrlOrRoot(returnUrl) },
            [CookieAuthenticationDefaults.AuthenticationScheme, OpenIdConnectDefaults.AuthenticationScheme]));

        return app;
    }

    // Only redirect back inside this app. "//host" and "/\host" are read by browsers as other sites.
    private static string LocalUrlOrRoot(string? returnUrl) =>
        returnUrl is not null
        && returnUrl.StartsWith('/')
        && !returnUrl.StartsWith("//", StringComparison.Ordinal)
        && !returnUrl.StartsWith("/\\", StringComparison.Ordinal)
            ? returnUrl
            : "/";
}
```

```razor
<AuthorizeView>
    <Authorized>
        Signed in as @context.User.Identity?.Name
        <form action="authentication/logout" method="post">
            <AntiforgeryToken />
            <button type="submit" class="btn btn-link">Sign out</button>
        </form>
    </Authorized>
    <NotAuthorized><a href="authentication/login">Sign in</a></NotAuthorized>
</AuthorizeView>
```

#### Adding the token to API calls (F1)

`IHttpClientFactory` runs message handlers in their own DI scope, so a handler can't see the circuit's signed-in user. A circuit handler copies the circuit's services into an async-local accessor for each piece of circuit activity, as Microsoft's [guidance on reaching circuit services from another scope](https://learn.microsoft.com/aspnet/core/blazor/fundamentals/dependency-injection#access-server-side-blazor-services-from-a-different-di-scope) shows:

```csharp
// Lets HttpClient handlers, which run in their own DI scope, reach the current circuit's services.
public sealed class CircuitServicesAccessor
{
    private static readonly AsyncLocal<IServiceProvider?> s_services = new();

    public IServiceProvider? Services
    {
        get => s_services.Value;
        set => s_services.Value = value;
    }
}

internal sealed class ServicesAccessorCircuitHandler(IServiceProvider services, CircuitServicesAccessor accessor) : CircuitHandler
{
    public override Func<CircuitInboundActivityContext, Task> CreateInboundActivityHandler(Func<CircuitInboundActivityContext, Task> next) =>
        async context =>
        {
            accessor.Services = services;
            await next(context);
            accessor.Services = null;
        };
}
```

The handler gets the user's token from the cache. When there is none (the session ended, or the cache was lost), it answers 401 as the API would, so the page asks the user to sign in again instead of showing an error:

```csharp
internal sealed class AccessTokenHandler(
    CircuitServicesAccessor circuitServices,
    IAuthorizationHeaderProvider authorizationHeaderProvider,
    IOptions<ApiOptions> apiOptions) : DelegatingHandler
{
    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        // Inside a circuit, take the user from the circuit; during prerendering it is null and
        // Microsoft.Identity.Web uses the current HttpContext user instead.
        var user = await GetCircuitUserAsync();
        string authorizationHeader;
        try
        {
            authorizationHeader = await authorizationHeaderProvider.CreateAuthorizationHeaderForUserAsync(
                apiOptions.Value.Scopes, claimsPrincipal: user, cancellationToken: cancellationToken);
        }
        catch (MicrosoftIdentityWebChallengeUserException)
        {
            return new HttpResponseMessage(HttpStatusCode.Unauthorized) { RequestMessage = request };
        }

        request.Headers.Authorization = AuthenticationHeaderValue.Parse(authorizationHeader);
        return await base.SendAsync(request, cancellationToken);
    }

    private async Task<ClaimsPrincipal?> GetCircuitUserAsync()
    {
        var authenticationStateProvider = circuitServices.Services?.GetService<AuthenticationStateProvider>();
        if (authenticationStateProvider is null)
        {
            return null;
        }

        var state = await authenticationStateProvider.GetAuthenticationStateAsync();
        return state.User;
    }
}
```

```csharp
builder.Services.AddScoped<CircuitServicesAccessor>();
builder.Services.AddScoped<CircuitHandler, ServicesAccessorCircuitHandler>();
builder.Services.AddTransient<AccessTokenHandler>();
builder.Services.AddOptions<ApiOptions>().BindConfiguration(ApiOptions.SectionName).ValidateDataAnnotations().ValidateOnStart();
builder.Services.AddHttpClient<OrdersApiClient>((serviceProvider, client) =>
        client.BaseAddress = new Uri(serviceProvider.GetRequiredService<IOptions<ApiOptions>>().Value.BaseAddress))
    .AddHttpMessageHandler<AccessTokenHandler>()
    .AddStandardResilienceHandler(options => options.Retry.DisableForUnsafeHttpMethods());
```

- **Never** keep tokens in browser storage, `ProtectedLocalStorage` included. The server-side cache is the only place for them.

### F2: MSAL in the browser

Create the app with `dotnet new blazorwasm --auth SingleOrg`: it adds MSAL, the `authentication/{action}` page and the sign-in display. Then replace the template's plain `HttpClient` with typed clients whose handler attaches tokens only for the API's address:

```csharp
var apiBaseAddress = builder.Configuration["Api:BaseAddress"]
    ?? throw new InvalidOperationException("Api:BaseAddress is not configured.");
var apiScope = builder.Configuration["Api:Scope"]
    ?? throw new InvalidOperationException("Api:Scope is not configured.");

builder.Services.AddMsalAuthentication(options =>
{
    builder.Configuration.Bind("AzureAd", options.ProviderOptions.Authentication);
    options.ProviderOptions.DefaultAccessTokenScopes.Add(apiScope);
    options.ProviderOptions.LoginMode = "redirect";
});

builder.Services.AddTransient<ApiAuthorizationMessageHandler>();
builder.Services.AddHttpClient<OrdersApiClient>(client => client.BaseAddress = new Uri(apiBaseAddress))
    .AddHttpMessageHandler<ApiAuthorizationMessageHandler>();
```

```csharp
// Attaches an access token only to requests for the API's own address.
public sealed class ApiAuthorizationMessageHandler : AuthorizationMessageHandler
{
    public ApiAuthorizationMessageHandler(IAccessTokenProvider provider, NavigationManager navigation, IConfiguration configuration)
        : base(provider, navigation)
    {
        ConfigureHandler(
            authorizedUrls: [configuration["Api:BaseAddress"] ?? throw new InvalidOperationException("Api:BaseAddress is not configured.")],
            scopes: [configuration["Api:Scope"] ?? throw new InvalidOperationException("Api:Scope is not configured.")]);
    }
}
```

- **Do** register the app as a single-page application in Entra ID, with redirect URIs ending in `/authentication/login-callback`. It is a public client: no secret, and MSAL uses PKCE.
- **Do** treat everything the app downloads as public. `wwwroot/appsettings.json` holds the authority, client id, API address and scope, and nothing secret.
- **Do** sign in with redirects (`LoginMode = "redirect"`); browsers block pop-ups.
- **Do** use F2 for internal tools. Its tokens live in the browser, where any script that runs on the page can read them, so it needs a strict Content Security Policy and no third-party scripts ([security headers](../platform/security.md#security-headers)). Customer-facing apps whose tokens reach personal data use F3, which keeps tokens on the server, as the IETF's guidance for browser-based apps recommends.
- **Never** rely on checks in WebAssembly code for security. Users can change the code running in their browser; the API checks every request.

### F3: a backend for frontend

The server signs in exactly as F1 does and keeps the tokens. Components running in the browser call `/api/...` on their own site with the sign-in cookie; the server forwards each call to the API with the user's token:

```csharp
builder.Services.AddRazorComponents()
    .AddInteractiveServerComponents()
    .AddInteractiveWebAssemblyComponents()
    .AddAuthenticationStateSerialization();

builder.Services.AddHttpForwarder();
// ...
// The browser calls /api/* with its sign-in cookie; the server swaps the cookie for an access token.
// The custom header blocks cross-site requests: a plain form or link can't send it.
app.Use(async (context, next) =>
{
    if (context.Request.Path.StartsWithSegments("/api") && !context.Request.Headers.ContainsKey("X-CSRF"))
    {
        context.Response.StatusCode = StatusCodes.Status400BadRequest;
        return;
    }

    await next(context);
});

app.MapForwarder("/api/{**path}", apiBaseAddress, transforms =>
{
    transforms.AddPathRemovePrefix("/api");
    transforms.AddRequestTransform(async context =>
    {
        var headerProvider = context.HttpContext.RequestServices.GetRequiredService<IAuthorizationHeaderProvider>();
        var header = await headerProvider.CreateAuthorizationHeaderForUserAsync(apiScopes, cancellationToken: context.CancellationToken);
        context.ProxyRequest.Headers.Authorization = AuthenticationHeaderValue.Parse(header);
    });
}).RequireAuthorization();
```

The `.Client` project reads the signed-in user from the state the server rendered into the page, and sends the header with every call:

```csharp
builder.Services.AddAuthorizationCore();
builder.Services.AddCascadingAuthenticationState();
builder.Services.AddAuthenticationStateDeserialization();

builder.Services.AddHttpClient<OrdersApiClient>(client =>
{
    client.BaseAddress = new Uri(new Uri(builder.HostEnvironment.BaseAddress), "api/");
    client.DefaultRequestHeaders.Add("X-CSRF", "1");
});
```

- The browser learns who is signed in once, when the app loads. Sign-in and sign-out are full page loads.
- The token cache, data-protection and credential rules of F1 apply to F3's server.

### F4 and F5

- **F4.** A library has no sign-in of its own. Its components use `AuthorizeView`, `[Authorize]` and the cascading authentication state, which every host provides. They never read tokens or start a sign-in.
- **F5.** MAUI signs in with MSAL.NET (`Microsoft.Identity.Client`) as a public client, through the system browser or the Microsoft Authenticator broker, and keeps tokens in the platform's secure storage. A custom `AuthenticationStateProvider` gives F4's components the user, and a message handler adds tokens to API calls. See Microsoft's [MAUI Blazor Hybrid security guidance](https://learn.microsoft.com/aspnet/core/blazor/hybrid/security/). The sample solution behind these standards has no MAUI app, so this shape is the least checked.

## Calling the API

Each API area has one typed client, named after the area, with one method per use case. Clients return `ApiResult<T>`: the value, or the API's problem. They never throw for an error status or a network failure, and they log failures.

```csharp
public sealed record ApiProblem(int Status, string? Title, string? Detail, IReadOnlyDictionary<string, string[]>? Errors = null);

public sealed class ApiResult<TValue>
{
    private ApiResult(TValue value)
    {
        Value = value;
        IsSuccess = true;
    }

    private ApiResult(ApiProblem problem)
    {
        Problem = problem;
    }

    [MemberNotNullWhen(true, nameof(Value))]
    [MemberNotNullWhen(false, nameof(Problem))]
    public bool IsSuccess { get; }

    public TValue? Value { get; }

    public ApiProblem? Problem { get; }

    public static implicit operator ApiResult<TValue>(TValue value) => new(value);

    public static implicit operator ApiResult<TValue>(ApiProblem problem) => new(problem);
}
```

```csharp
public sealed class OrdersApiClient(HttpClient httpClient, ILogger<OrdersApiClient> logger)
{
    public Task<ApiResult<List<OrderSummary>>> GetOrdersAsync(CancellationToken cancellationToken) =>
        GetAsync<List<OrderSummary>>("orders", cancellationToken);

    public Task<ApiResult<OrderSummary>> CreateOrderAsync(NewOrder order, CancellationToken cancellationToken) =>
        SendAsync<OrderSummary>(HttpMethod.Post, "orders", JsonContent.Create(order), cancellationToken);

    private Task<ApiResult<TValue>> GetAsync<TValue>(string path, CancellationToken cancellationToken) =>
        SendAsync<TValue>(HttpMethod.Get, path, content: null, cancellationToken);

    private async Task<ApiResult<TValue>> SendAsync<TValue>(HttpMethod method, string path, HttpContent? content, CancellationToken cancellationToken)
    {
        try
        {
            using var request = new HttpRequestMessage(method, new Uri(path, UriKind.Relative)) { Content = content };
            using var response = await httpClient.SendAsync(request, cancellationToken);
            if (!response.IsSuccessStatusCode)
            {
                return await ReadProblemAsync(response, cancellationToken);
            }

            var value = await response.Content.ReadFromJsonAsync<TValue>(cancellationToken);
            return value is null ? new ApiProblem(500, "Empty response", null) : value;
        }
        catch (HttpRequestException exception)
        {
            logger.LogWarning(exception, "{Method} {Path} failed", method, path);
            return new ApiProblem(503, "Service unavailable", null);
        }
    }

    private static async Task<ApiProblem> ReadProblemAsync(HttpResponseMessage response, CancellationToken cancellationToken)
    {
        var isProblem = response.Content.Headers.ContentType?.MediaType == "application/problem+json";
        var problem = isProblem ? await response.Content.ReadFromJsonAsync<ApiProblem>(cancellationToken) : null;
        return problem ?? new ApiProblem((int)response.StatusCode, response.ReasonPhrase, null);
    }
}
```

A page loads once, keeps what it loaded across prerendering, and shows each outcome:

```csharp
public sealed partial class OrdersPage(OrdersApiClient ordersApi, NavigationManager navigation) : IDisposable
{
    private readonly CancellationTokenSource _cancellation = new();
    private ApiProblem? _problem;

    [PersistentState]
    public List<OrderSummary>? Orders { get; set; }

    protected override async Task OnInitializedAsync()
    {
        if (Orders is not null)
        {
            return;
        }

        var result = await ordersApi.GetOrdersAsync(_cancellation.Token);
        if (result.IsSuccess)
        {
            Orders = result.Value;
        }
        else
        {
            _problem = result.Problem;
        }
    }

    private void OpenOrder(Guid orderId) => navigation.NavigateTo($"orders/{orderId}");

    public void Dispose()
    {
        _cancellation.Cancel();
        _cancellation.Dispose();
    }
}
```

```razor
@if (_problem is { Status: 401 })
{
    <p role="alert">Your session has ended. <a href="authentication/login?returnUrl=orders">Sign in again</a>.</p>
}
else if (_problem is not null)
{
    <p role="alert">We couldn't load your orders. Please try again.</p>
}
else if (Orders is null)
{
    <p role="status">Loading orders…</p>
}
else
{
    @foreach (var order in Orders)
    {
        <OrderSummaryCard @key="order.Id" Order="order" OnSelected="OpenOrder" />
    }
}
```

| The API answered | The page shows |
|------------------|----------------|
| 400 with field errors | Each message next to its field ([forms](blazor-codebase-rules.md#forms)) |
| 401 | "Your session has ended", with a sign-in link back to this page |
| 403 | "You don't have access to this" |
| 404 | The page's not-found message |
| 409, 422 | The problem's `detail`, which the API writes for users |
| 5xx, or no answer | "Please try again", with a retry button where it helps |

- **Do** register clients with `AddHttpClient<T>` in each host, with that host's way of adding tokens (above). **Never** inject `HttpClient` into components.
- **Do** pass a `CancellationToken` that the component cancels when it is disposed, so leaving a page stops its calls.
- **Do** add `AddStandardResilienceHandler(options => options.Retry.DisableForUnsafeHttpMethods())` to clients in server hosts (F1, F3's server), so a `POST` is never sent twice. **Avoid** automatic retries in the browser; show the error and let the user try again.
- **Never** show `Title` or exception messages to users. `Detail` is shown only for 409 and 422, whose messages the API writes for users.

### Contracts between the API and the frontends

- The frontend's models (`OrderSummary`, `NewOrder`) are its own: the fields it uses, named for what it shows. They read the API's camelCase JSON case-insensitively, so they keep the API's property names.
- Form models use the API's property names too (`NewOrderForm.Reference`), so the API's field errors land on the right inputs.
- **Never** reference `Acme.Application` or `Acme.Infrastructure` from code that runs in the browser (F2, F3's client, F4, F5): it ships the business logic and its packages to every visitor. Only F1a references them, on the server.
- The API keeps every change backward compatible for one release and deploys before the frontends ([API design](../backend/api-design.md#versioning-and-compatibility)).
- **Consider** generating the clients and models from the API's committed OpenAPI document, with [NSwag](https://github.com/RicoSuter/NSwag) or [Kiota](https://learn.microsoft.com/openapi/kiota/overview), once the API has more than a couple of dozen endpoints or more than one frontend calls it. A breaking change then fails the frontend's build instead of a user's request.

## State

| State | Where it lives |
|-------|----------------|
| One component's | Fields of the component |
| Shared by a parent and its children | Parameters down, `EventCallback` up |
| One user's, across pages (a wizard, a basket) | A scoped service named for what it holds (`CheckoutSession`). In F1 a scoped service lasts as long as the circuit; in WebAssembly, as long as the tab. |
| Anything that must survive a refresh or another device | The backend's database |
| Preferences that are harmless to lose or read (theme) | Browser storage, read in `OnAfterRenderAsync` |

- **Never** keep one user's data in a singleton or a static field: in F1 every user of the server shares it. Singletons hold only what is the same for everyone, such as reference data or settings.
- **Never** keep tokens or personal data in browser storage.
- **Avoid** a general-purpose state bag service (`AppState`, `SharedStateService`). Each piece of shared state gets a service named for it, which shows who reads and changes it.
- **Consider**, in F1 apps where users fill in long forms, keeping their work through reconnects and deployments with [circuit state persistence](https://learn.microsoft.com/aspnet/core/blazor/state-management/server#circuit-state-persistence): mark the state with `[PersistentState]`, and register a `HybridCache` backed by a distributed cache so a new instance can resume a circuit.

## Hosting and scaling

| Shape | Host | Settings |
|-------|------|----------|
| F1, F1a, F3's server | Azure App Service (Linux) | WebSockets on, session affinity (ARR affinity) on, a health check path, Always On |
| F2 | Azure Static Web Apps | `staticwebapp.config.json` with a navigation fallback to `index.html` and the security headers ([security](../platform/security.md#security-headers)) |
| F5 | App stores | |

- **Do** keep each circuit on one instance with session affinity. A circuit holds about 250 KB of server memory for a minimal app, more with real pages: measure, and budget memory per instance for the expected concurrent users.
- **Do** scale F1 out by adding instances. Azure SignalR Service isn't needed on App Service; **consider** it only when connections outgrow a handful of instances or users are spread across continents.
- **Do** keep the reconnect dialog (`ReconnectModal` in the template): circuits drop during deployments and network changes, and the dialog reconnects them.
- **Do** host F2 on Static Web Apps (Free for internal tools, Standard for a custom domain with an SLA). The fallback route must exclude `_framework/*` and static files, so a missing file returns 404 instead of `index.html`.

## F1a: calling use cases in process

When Blazor Server is the only client, it calls the use cases directly: no API, no access tokens, no token cache. The web host references Application and Infrastructure (backend [Shape B](../backend/architecture.md#shapes)) and registers them as the API host does:

```csharp
builder.Services.AddMediator(options =>
{
    options.ServiceLifetime = ServiceLifetime.Scoped;
    options.PipelineBehaviors = [typeof(FailureLoggingBehavior<,>)];
});
builder.Services.AddInfrastructure(builder.Configuration);
builder.Services.AddScoped<CircuitCurrentUser>();
builder.Services.AddScoped<ICurrentUser>(serviceProvider => serviceProvider.GetRequiredService<CircuitCurrentUser>());
builder.Services.AddScoped<UseCaseSender>();
```

Components never use `ISender` directly. They inject `UseCaseSender`, which runs each use case in its own DI scope, as an API request would. The circuit's own scope lasts as long as the user's session, so a `DbContext` resolved there would grow, serve stale data and be shared by overlapping events.

```csharp
// Components inject this instead of ISender. Each call runs in its own DI scope, so each use case gets
// a fresh DbContext, as in an API request; the circuit's own scope lasts as long as the user's session.
public sealed class UseCaseSender : IDisposable
{
    private readonly IServiceScopeFactory _scopeFactory;
    private readonly AuthenticationStateProvider _authenticationStateProvider;
    private Task<AuthenticationState> _authenticationState;

    public UseCaseSender(IServiceScopeFactory scopeFactory, AuthenticationStateProvider authenticationStateProvider)
    {
        _scopeFactory = scopeFactory;
        _authenticationStateProvider = authenticationStateProvider;
        _authenticationState = authenticationStateProvider.GetAuthenticationStateAsync();
        authenticationStateProvider.AuthenticationStateChanged += OnAuthenticationStateChanged;
    }

    public async Task<TResponse> SendAsync<TResponse>(IRequest<TResponse> request, CancellationToken cancellationToken)
    {
        var authenticationState = await _authenticationState;

        await using var scope = _scopeFactory.CreateAsyncScope();
        scope.ServiceProvider.GetRequiredService<CircuitCurrentUser>().User = authenticationState.User;
        return await scope.ServiceProvider.GetRequiredService<ISender>().Send(request, cancellationToken);
    }

    public void Dispose() => _authenticationStateProvider.AuthenticationStateChanged -= OnAuthenticationStateChanged;

    private void OnAuthenticationStateChanged(Task<AuthenticationState> authenticationState) =>
        _authenticationState = authenticationState;
}

public sealed class CircuitCurrentUser : ICurrentUser
{
    private const string UserIdClaim = "oid";

    public ClaimsPrincipal? User { get; set; }

    public string Id =>
        User?.FindFirst(UserIdClaim)?.Value
        ?? throw new InvalidOperationException("The circuit has no signed-in user.");
}
```

```csharp
var result = await useCases.SendAsync(new GetOrdersRequest(), _cancellation.Token);
```

- The sender follows sign-in changes through `AuthenticationStateChanged`. Blazor's analyzer (BL0013) rejects code that reads the authentication state without subscribing to its changes.
- Pages show a `Result`'s error the way they show an `ApiProblem`, by its type.
- An architecture test checks that types in `Acme.Web.Components` don't depend on `Acme.Infrastructure` or `Microsoft.EntityFrameworkCore` ([architecture tests](../backend/testing.md#architecture-tests)).
- When a second client arrives, add the API host. The use cases are already in Application, so the API only adds endpoints; then move pages from `UseCaseSender` to typed clients one at a time.

## What to avoid

- **Business rules in components.** A form checks input to answer quickly; the use case decides. Components that calculate prices or decide what a user may do duplicate the backend, and drift from it.
- **Calling the API from JavaScript**, or from the browser in F1. In F1 every call goes from the server, with the user's token from the cache.
- **An `HttpClient` that calls the app's own server** from F1 or F3 server code. Call the service directly.
- **Per-page render modes** outside F3's public pages.
- **Moving components to a library before a second host needs them.**
