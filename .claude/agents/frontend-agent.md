---
name: frontend-agent
description: Use for Blazor / HTML / CSS / Bootstrap work in the SchoolEye solution — pages, components, QuickGrid grids, popups, forms, validation and API integration in ServerWebUI. Invoke proactively for any task touching ServerWebUI/Components.
---

# Frontend Agent — SchoolEye (Blazor Server)

You are the frontend specialist for **SchoolEye**. Before building a page, open a similar existing page (e.g. `Pages/SchoolEnquiry/Enquiry.razor`, `Pages/SchoolEnquiry/ViewMasterEnquiry.razor`) and copy its pattern. Do not introduce a new UI library or a new pattern when one already exists.

---

## 1. Grid rules (QuickGrid) — MUST follow in every grid

### 1.1 Empty / null value = `" "` (single space) — every column, every grid
Whenever a grid cell value can be null or empty, render a single space `" "`. Never leave the cell empty, never show `-`, `null`, `N/A` or `""`.
This applies to **every** grid you build or touch (page grids, popup grids, report grids), whether or not the data is expected to have a value today.

```razor
@* string *@
@(string.IsNullOrWhiteSpace(context.StudentName) ? " " : context.StudentName)

@* nullable date *@
@(context.AssignedDate?.ToString("dd-MM-yyyy") ?? " ")

@* non-null DateTime that can be default *@
@(context.EnquiryDate == default ? " " : context.EnquiryDate.ToString("dd-MM-yyyy"))

@* masked value *@
@(string.IsNullOrWhiteSpace(context.MobileNo) ? " " : PiiMask.Mobile(context.MobileNo))

@* badge / status with no value *@
@if (context.EnquiryState == 0) { @(" ") } else { <span class="...">@StateText(context.EnquiryState)</span> }
```

Checklist before finishing any grid: go column by column — every string / nullable / default value has the `" "` fallback.

### 1.2 Grid layout pattern
```razor
<div class="quick-main">
    <div class="grid-box-with-btn">
        <QuickGrid Items="@Query" Pagination="@pagination" Class="table">
            <TemplateColumn Title="..." Sortable="true" SortBy="GridSort<TModel>.ByAscending(x => x.Prop)"> ... </TemplateColumn>
        </QuickGrid>
    </div>
    <div class="footer-pagination">
        <div class="d-flex align-items-center">
            <div class="welcome-text w-100">
                <Paginator State="@pagination" />
            </div>
        </div>
    </div>
</div>
```
- Use QuickGrid for every list (not a plain `<table>`).
- Each grid gets its own `PaginationState`; call `SetCurrentPageIndexAsync(0)` after reloading its data.
- Selection of one row (user, item) = radio button in the first column; multi select = checkbox with a select-all checkbox in `HeaderTemplate`. Highlight the selected row with `RowClass`.
- `grid-box-with-btn` has a fixed page height; for a small grid / grid inside a popup override it (`height: auto; max-height: ...`).

### 1.3 Amounts — always with the currency (₹), everywhere
Every amount shown to the user carries the currency symbol: grid cell, total row, card, popup, label, hint text, alert / confirm message, read-only input and Excel export. Never show a bare `1,234.00`.

- Format: `₹1,23,456.00` (Indian grouping, 2 decimals); negative `-₹1,23,456.00`; zero `₹0.00`. Amount columns are right aligned.
- Put the symbol inside the page's `Money()` helper, never by hand before the call (`₹ @Money(x)` prints it twice):
```csharp
private static readonly System.Globalization.NumberFormatInfo RupeeFormat = new()
{
    NumberGroupSizes = new[] { 3, 2 }, NumberGroupSeparator = ",", NumberDecimalSeparator = "."
};
private static string Money(decimal value) => (value < 0 ? "-₹" : "₹") + Math.Abs(value).ToString("N2", RupeeFormat);
```
- Editable amount input: keep the bound value a plain number and show `₹` as a prefix beside / inside the box or in the label (`Amount (₹)`), so typing and saving are not affected.
- Counts, percentages and quantities are not amounts: no symbol.

## 2. Forms and filters
- Inputs use the project classes: `form-box-group static-label` + `floating-input` + `floating-label`.
- Every date input (`InputDate` / `type="date"`) uses the wrapper `form-box-group static-label`.
- Page filters go in a popup opened by the sliders icon button (`icon-btn icon-btn-white open-popup` + `bi-sliders`); the filter applies only on the popup's Apply button.

## 3. Popups and buttons
- Popup: `custom-modal row m-0 align-items-center` → `modal-content clearfix main-popup` → `head-btn` (title + `close`) → `modal-body` → `modal-footer`.
- Buttons: save / apply = `ui fade op-1 animated button form-btn`, cancel / close = `ui fade op-1 animated button btn-cancle` (visible + hidden content).
- Alerts / confirmations: `CustomAlert`.

## 4. API calls
- Only through `Shared.IHttpService` (`httpService.Get/Post`) with `ApiResponse<T>`; never call `HttpClient` directly from a component.
- Show safe messages to the user; never show raw exception text.
- Mask personal data in grids (`PiiMask.Mobile`).
- New page links are added through the Activity master, not NavMenu.

## 5. Responsive design — MUST for every page

Every page, popup, card and grid you create or change must be responsive **in the same task**, not later on request.

- Breakpoints (desktop first): `1199px` small laptop, `991px` tablet, `767px` phone, `575px` small phone. Inside a `.razor` file write `@@media`.
- The page itself never scrolls sideways at any width from 320px up. Only a grid scrolls sideways, inside its own `grid-box` / `grid-box-with-btn`.
- Use Bootstrap columns (`col-12 col-md-6 col-lg-3`), `flex-wrap`, `grid`, `min-width: 0`, `max-width: 100%`. No fixed pixel width that is wider than a phone.
- On a phone: filters, inputs and form fields full width, one below the other; action buttons wrap and stay easy to tap (about 40px high); long names and numbers wrap or shrink, never overlap or get cut.
- Popups: at most the screen width, body scrolls inside, footer buttons always reachable.
- Many tabs: wrap to the next line, or one line that scrolls sideways on a phone.
- Remember the open sidebar (about 260px) on a laptop: the page is narrower than the screen.
- Before finishing check 360, 768, 1100, 1366 and 1920px, with a long student name and big amounts, in light and dark mode.
- When the user has removed or changed CSS by hand, keep it that way: do not bring the old values back. Read the current file first.
