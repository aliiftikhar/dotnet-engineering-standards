# Blazor codebase rules

How components, pages, forms and styles are written. Shapes, sign-in and API clients are in [blazor-architecture.md](blazor-architecture.md); naming is in [csharp-style.md](../csharp-style.md#naming); tests are in [testing.md](testing.md).

Sources: Microsoft's Blazor documentation on [components](https://learn.microsoft.com/aspnet/core/blazor/components/), [the component lifecycle](https://learn.microsoft.com/aspnet/core/blazor/components/lifecycle), [forms](https://learn.microsoft.com/aspnet/core/blazor/forms/), [JavaScript interop](https://learn.microsoft.com/aspnet/core/blazor/javascript-interoperability/), [CSS isolation](https://learn.microsoft.com/aspnet/core/blazor/components/css-isolation), [handling errors](https://learn.microsoft.com/aspnet/core/blazor/fundamentals/handle-errors) and [performance](https://learn.microsoft.com/aspnet/core/blazor/performance/); the W3C's [WCAG 2.2](https://www.w3.org/TR/WCAG22/) and [ARIA Authoring Practices](https://www.w3.org/WAI/ARIA/apg/).

## Components

- **Do** write one component per file. Markup goes in `Name.razor`, code in a `public sealed partial class Name` in `Name.razor.cs`, and styles in `Name.razor.css`. An `@code` block is fine for a few lines in a small component.
- **Do** inject services through the code-behind's primary constructor: `public sealed partial class OrdersPage(OrdersApiClient ordersApi, NavigationManager navigation)`. Use `@inject` only in components with no code-behind.
- **Do** let pages load data and handle every outcome, and let the components they use receive data through parameters and report events. Child components don't call APIs or services that fetch data, so they can be reused, moved into a library and tested with plain parameters.
- **Do** split a component when it handles more than one concern or its markup no longer fits on a screen.
- **Never** put business rules in components ([architecture](blazor-architecture.md#what-to-avoid)).

```razor
<article class="order-card">
    <h2 class="order-card-title">@Order.Reference</h2>
    <p>@Order.Total.ToString("C", CultureInfo.CurrentCulture)</p>
    <p>@Order.Status</p>
    <button type="button" class="btn btn-primary" @onclick="SelectAsync">View order</button>
</article>
```

```csharp
public sealed partial class OrderSummaryCard
{
    [Parameter, EditorRequired]
    public OrderSummary Order { get; set; } = default!;

    [Parameter]
    public EventCallback<Guid> OnSelected { get; set; }

    private Task SelectAsync() => OnSelected.InvokeAsync(Order.Id);
}
```

## Parameters

- **Do** mark parameters the component can't work without `[Parameter, EditorRequired]`, so a missing one is a build warning (an error with warnings as errors).
- **Do** pass immutable records and simple values. A mutable object shared by parent and child makes it unclear who changed what.
- **Never** assign to a parameter inside the component: the parent's next render overwrites it. Copy it into a private field in `OnParametersSet` if the component needs its own copy.
- **Do** report events with `EventCallback` or `EventCallback<T>`, named `On<What happened>` (`OnSelected`). **Never** use `Action` or `Func` parameters: `EventCallback` awaits async handlers and re-renders the parent.
- **Do** type route parameters with constraints (`@page "/orders/{OrderId:guid}"`), and read query strings with `[SupplyParameterFromQuery]`, validating them as user input.
- **Avoid** cascading values except for what most of the tree needs: the signed-in user, the edit context, the theme. Register app-wide ones in DI with `AddCascadingValue`.
- **Avoid** `CaptureUnmatchedValues`, except in components that wrap a single HTML element.

## Lifecycle

| Method | Use it for |
|--------|------------|
| `OnInitializedAsync` | Loading data that depends on nothing that changes while the component is shown |
| `OnParametersSetAsync` | Loading or recalculating when a parameter changes, including a route parameter: going from `orders/1` to `orders/2` reuses the same page instance |
| `OnAfterRenderAsync(firstRender)` | JavaScript, setting focus, browser storage |
| `Dispose` / `DisposeAsync` | Cancelling calls, unsubscribing from events, stopping timers, releasing JavaScript references |

- **Do** cancel work when the component goes away: keep a `CancellationTokenSource`, pass its token to every call, and cancel it in `Dispose` ([example](blazor-architecture.md#calling-the-api)).
- **Do** keep data loaded during prerendering with `[PersistentState]` ([prerendering](blazor-architecture.md#prerendering)).
- **Never** call `StateHasChanged()` at the end of an event handler or lifecycle method; Blazor renders after both. Call `InvokeAsync(StateHasChanged)` only when something outside Blazor changed the state: a timer, or an event raised by a service.
- **Never** block on a task (`.Result`, `.Wait()`, `GetAwaiter().GetResult()`). It deadlocks an F1 circuit and freezes WebAssembly, which has one thread.
- **Never** write `async void` methods. Handlers and lifecycle methods return `Task`.

## Events

- **Do** bind events to methods (`@onclick="SelectAsync"`); a lambda is fine when it only passes an argument (`@onclick="() => RemoveAsync(line.Id)"`).
- **Do** disable a button while its action runs, so a second click doesn't send it twice.
- **Do** use `@bind:after="SearchAsync"` to run code after a bound value changes, rather than splitting `@bind` into a value and a change handler.
- **Do** use `@onclick:preventDefault` and `@onclick:stopPropagation` instead of JavaScript.
- **Avoid** `@bind:event="oninput"` on fields that start work. In F1 every keystroke is a round trip to the server; when search must react as the user types, wait until typing pauses.

## Forms

A form binds to its own model class, validates with data annotations for a quick answer, and shows the API's errors, because the API decides.

```razor
<EditForm EditContext="_editContext" OnValidSubmit="SaveAsync">
    <DataAnnotationsValidator />

    <label for="reference">Reference</label>
    <InputText id="reference" @bind-Value="_form.Reference" />
    <ValidationMessage For="() => _form.Reference" />

    <label for="total">Total</label>
    <InputNumber id="total" @bind-Value="_form.Total" />
    <ValidationMessage For="() => _form.Total" />

    @if (_errorMessage is not null)
    {
        <p role="alert">@_errorMessage</p>
    }

    <button type="submit" class="btn btn-primary" disabled="@_saving">Save order</button>
</EditForm>
```

```csharp
// Property names match the API's request, so the API's field errors land on the right inputs.
public sealed class NewOrderForm
{
    [Required, StringLength(50)]
    public string Reference { get; set; } = string.Empty;

    [Range(0.01, 1_000_000)]
    public decimal Total { get; set; }
}

public sealed partial class NewOrderPage(OrdersApiClient ordersApi, NavigationManager navigation) : IDisposable
{
    private readonly CancellationTokenSource _cancellation = new();
    private readonly NewOrderForm _form = new();
    private EditContext _editContext = default!;
    private ValidationMessageStore _serverErrors = default!;
    private string? _errorMessage;
    private bool _saving;

    protected override void OnInitialized()
    {
        _editContext = new EditContext(_form);
        _serverErrors = new ValidationMessageStore(_editContext);
        _editContext.OnFieldChanged += (_, args) => _serverErrors.Clear(args.FieldIdentifier);
    }

    private async Task SaveAsync()
    {
        _saving = true;
        _errorMessage = null;
        _serverErrors.Clear();

        var result = await ordersApi.CreateOrderAsync(new NewOrder(_form.Reference, _form.Total), _cancellation.Token);
        _saving = false;

        if (result.IsSuccess)
        {
            navigation.NavigateTo($"orders/{result.Value.Id}");
        }
        else if (result.Problem.Errors is { } fieldErrors)
        {
            foreach (var (field, messages) in fieldErrors)
            {
                _serverErrors.Add(_editContext.Field(field), messages);
            }

            _editContext.NotifyValidationStateChanged();
        }
        else
        {
            _errorMessage = result.Problem.Detail ?? "We couldn't save the order. Please try again.";
        }
    }

    public void Dispose()
    {
        _cancellation.Cancel();
        _cancellation.Dispose();
    }
}
```

- **Do** give each form a model class of its own, named `<Thing>Form`, with the API's property names. It is not the API's request record: it holds what the user is typing, which may be incomplete.
- **Do** use the built-in inputs (`InputText`, `InputNumber`, `InputDate`, `InputSelect`, `InputCheckbox`, `InputRadioGroup`, `InputFile`). They bind, mark invalid fields with `aria-invalid` and CSS classes, and work with `ValidationMessage`.
- **Do** give every input a `<label for>`. A placeholder isn't a label.
- **Do** clear a field's server error when the user changes the field, as above.
- Static server-rendered forms (F3's public pages) also need `FormName` and `[SupplyParameterFromForm]`; interactive forms don't.

## JavaScript interop

- **Avoid** JavaScript. Build behaviour with Blazor and CSS. In F1 each call is a round trip to the browser; scripts can't run during prerendering, need their own tests and widen the Content Security Policy. JavaScript does work in .NET MAUI Blazor Hybrid, so reuse isn't the reason; cost is.
- When a browser feature needs it (the clipboard, a chart library, file downloads):
  - **Do** put the script in a module next to the component (`Name.razor.js`), import it with `IJSRuntime.InvokeAsync<IJSObjectReference>("import", "./Components/.../Name.razor.js")`, and never add functions to `window`.
  - **Do** call it only from `OnAfterRenderAsync` or event handlers.
  - **Do** dispose the module reference in `DisposeAsync`, catching `JSDisconnectedException`: in F1 the circuit may already be gone.
  - **Do** wrap a feature that several components use in a C# service (`ClipboardService`), so components and tests depend on the service.
  - **Never** use inline scripts, inline event handler attributes or `eval`; the Content Security Policy forbids them.
- **Do** load third-party scripts (analytics, chat) only from hosts the Content Security Policy lists, and only after consent when they use cookies or personal data.

## Styling

- **Do** keep component styles in `Name.razor.css` (CSS isolation). `wwwroot/app.css` holds only the design tokens and base element styles.
- **Do** define design tokens as CSS custom properties in `app.css`: colours (`--color-text`, `--color-surface`, `--color-accent`), spacing (`--space-1` to `--space-8`), radii, font sizes and shadows. Components use only tokens:

  ```css
  .order-card {
      display: grid;
      gap: var(--space-2);
      padding: var(--space-4);
      border: 1px solid var(--color-border);
      border-radius: var(--radius-md);
  }
  ```

- **Never** write colour values (hex, `rgb()`, named colours) in component CSS. For a see-through variant, keep the colour's channels as a token (`--color-accent-rgb: 47 111 235`) and write `rgb(var(--color-accent-rgb) / 0.3)`.
- **Do** switch themes by changing token values under `[data-theme="dark"]` or `@media (prefers-color-scheme: dark)`. Components don't know which theme is on.
- **Never** use inline `style` attributes, except for values calculated at run time (a bar's width).
- **Do** use `::deep` only to style child components the component renders itself.
- **Never** write `transition: all`. List the properties that change, and turn movement off under `@media (prefers-reduced-motion: reduce)`.
- **Do** draw icons from an SVG sprite or inline SVG, `aria-hidden="true"` when text sits next to them and with an accessible name when they stand alone. **Never** use emoji or icon fonts as icons.
- **Avoid** UI component libraries in customer-facing apps: they set the look, add download size and change with their release cycle. **Consider** one ([Fluent UI Blazor](https://www.fluentui-blazor.net/)) for internal tools, where speed of building matters more than the look. Use one CSS framework at most.

## Accessibility

Target [WCAG 2.2](https://www.w3.org/TR/WCAG22/) level AA.

- **Do** use the HTML element for the job: `<button>` for actions, `<a href>` for navigation, headings in order, lists for lists, `<table>` with `<th scope>` for tables. **Never** make a `<div>` or `<span>` clickable.
- **Do** give each page exactly one `<h1>` and a unique `<PageTitle>` ("Orders – Acme"). `FocusOnNavigate` moves focus to the `<h1>` after each navigation, so screen readers announce the new page.
- **Do** announce changes: `role="status"` for loading and results, `role="alert"` for errors.
- **Do** make everything work from the keyboard, with a visible focus style. **Never** remove the focus outline without a replacement.
- **Do** meet contrast ratios in both themes: 4.5:1 for text, 3:1 for large text, icons and the edges of controls.
- **Do** make targets at least 24 by 24 CSS pixels.
- **Never** show information by colour alone; add text or an icon with a name.
- **Do** give images `alt` text, and `alt=""` when they're decoration.
- **Do** move focus into a dialog when it opens, keep it there, close it with Escape and return focus to what opened it.
- **Do** check each page with axe in its end-to-end test ([frontend testing](testing.md#accessibility-checks)), and by keyboard and a screen reader before a release that changes it.

## Performance

- **Do** set `@key` on repeated components and elements, using a stable id (`@key="order.Id"`).
- **Do** page long lists in the API, and use `<Virtualize>` when a page must show hundreds of rows.
- **Avoid** overriding `ShouldRender` except where a measurement shows a component renders too often.
- **Do** keep F1 circuits small: hold only what the page shows, not whole result sets.
- **Do** keep WebAssembly downloads small: Release builds trim unused code; avoid large packages; load rarely used areas on demand with lazy-loaded assemblies. **Consider** ahead-of-time compilation only for CPU-heavy work, after measuring: it makes downloads larger.
- **Do** reference static files through `@Assets["app.css"]`, so they get fingerprinted names and long caching, and give images sizes and `loading="lazy"` below the fold.

## Errors

The main layout wraps the page in an error boundary, so an exception shows a message instead of ending the circuit, and clears it when the user navigates:

```razor
<article class="content px-4">
    <ErrorBoundary @ref="_errorBoundary">
        <ChildContent>@Body</ChildContent>
        <ErrorContent>
            <p role="alert">Something went wrong. Please try again, or go back to the <a href="">home page</a>.</p>
        </ErrorContent>
    </ErrorBoundary>
</article>

@code {
    private ErrorBoundary? _errorBoundary;

    // The layout gets new parameters on every navigation: clear an error the previous page caused.
    protected override void OnParametersSet() => _errorBoundary?.Recover();
}
```

- **Do** treat failed API calls as results, not exceptions ([calling the API](blazor-architecture.md#calling-the-api)). The error boundary is for bugs.
- **Never** show exception messages or stack traces to users. Turn on `DetailedErrors` only in `appsettings.Development.json`.
- **Do** keep the template's `Error` page and `blazor-error-ui` element for errors outside the boundary.

## Navigation and URLs

- **Do** write links and `NavigateTo` targets without a leading slash (`orders/new`), so the app works under a path base.
- **Do** use `NavLink` in menus; it marks the current page.
- **Do** use `NavigateTo(url, forceLoad: true)` to reach server endpoints, such as sign-in, from code.
- **Do** keep `<BlazorDisableThrowNavigationException>true</BlazorDisableThrowNavigationException>` from the templates: navigating during static rendering then redirects instead of throwing.

## Time, numbers and text

- **Do** remember that F1 runs on the server: `DateTime.Now` and the local time zone are the server's, UTC on Azure App Service. Pass `DateTimeOffset` values and convert to the user's time zone only to display them, using the time zone in the user's profile ([dates and times](../csharp-style.md#dates-times-numbers-and-text)).
- **Do** format with an explicit culture (`ToString("C", CultureInfo.CurrentCulture)`), and set the app's culture at startup: `UseRequestLocalization` on the server, `CultureInfo.DefaultThreadCurrentCulture` in WebAssembly, with `<BlazorWebAssemblyLoadAllGlobalizationData>true</BlazorWebAssemblyLoadAllGlobalizationData>` in its project file: without it the app fails to start in every browser whose language isn't that culture. A single-market app sets its one culture (for example `en-GB`) rather than depending on the server or browser.
- **Do** write text for users in plain words in the markup. **Consider** resource files and `IStringLocalizer` only when a second language is planned.

## Configuration

- **Do** bind server settings to validated options classes ([codebase rules](../backend/codebase-rules.md#configuration-and-options)).
- **Do** remember that WebAssembly settings (`wwwroot/appsettings.json`) are downloaded by every visitor: public values only.

## Review checklist

- [ ] Each new page has one `<h1>`, a `<PageTitle>` and its authorization stated.
- [ ] Data loads with a cancellation token, survives prerendering, and every problem the API can return shows a message; 401 offers sign-in.
- [ ] Components use typed clients (or `UseCaseSender` in F1a); no `HttpClient`, repositories or `DbContext`.
- [ ] Buttons disable while they work; forms show the API's field errors.
- [ ] No new JavaScript; if there must be some, it is a module next to its component and disposed.
- [ ] Styles use tokens only, with no colour values and no inline styles.
- [ ] Everything works by keyboard; inputs have labels; status and errors are announced.
- [ ] bUnit tests cover the new behaviour, and the end-to-end accessibility check passes.
