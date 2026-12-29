namespace FeeMgt.ServerWebUI.Services;

/// <summary>One list of menu pages, used by the sidebar and by the page banner (section name and icon).</summary>
public static class NavMap
{
    public sealed record Item(string Href, string Text, string Icon, string Group);

    public static readonly IReadOnlyList<Item> Items = new Item[]
    {
        new("", "Dashboard", "bi-speedometer2", "Overview"),
        new("students", "Students", "bi-people", "Collect"),
        new("receipts/new", "Collect fee", "bi-cash-coin", "Collect"),
        new("challans/new", "New challan", "bi-file-earmark-plus", "Collect"),
        new("challans", "Challans", "bi-receipt", "Documents"),
        new("receipts", "Receipts", "bi-journal-check", "Documents"),
        new("advance", "Advance", "bi-piggy-bank", "Documents"),
        new("refunds", "Refunds", "bi-arrow-counterclockwise", "Documents"),
        new("approvals", "Approvals", "bi-check2-square", "Documents"),
        new("ledgers/fee-head", "Fee-head ledger", "bi-list-columns", "Ledgers"),
        new("ledgers/student", "Student ledger", "bi-person-lines-fill", "Ledgers"),
        new("ledgers/advance", "Advance ledger", "bi-wallet2", "Ledgers"),
        new("ledgers/gl", "General ledger", "bi-bank", "Ledgers"),
        new("reports/fee-details", "Fee details report", "bi-file-earmark-spreadsheet", "Reports"),
        new("reconciliation", "Reconciliation", "bi-shield-check", "Control"),
        new("settlement", "Settlement & cheques", "bi-arrow-left-right", "Control"),
        new("events", "Audit trail", "bi-clock-history", "Control"),
        new("periods", "Posting periods", "bi-calendar-check", "Control"),
    };

    /// <summary>Menu item a path belongs to: the longest match wins, so challans/7 is "Challans" and challans/new is "New challan".</summary>
    public static Item? Find(string relativePath)
    {
        var path = relativePath.Split('?', '#')[0].Trim('/');
        if (path.Length == 0) return Items[0];
        return Items.Where(i => i.Href.Length > 0 && (path.Equals(i.Href, StringComparison.OrdinalIgnoreCase) || path.StartsWith(i.Href + "/", StringComparison.OrdinalIgnoreCase)))
            .MaxBy(i => i.Href.Length);
    }
}
