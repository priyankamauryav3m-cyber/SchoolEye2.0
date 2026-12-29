using System.Globalization;

namespace FeeMgt.DomainModel.Fee;

// =====================================================================
// Date-range fee position report (layout of the "Q2 Fee Details" workbook)
// Opening Dues | Dues in duration | Received in duration | Closing Balance | Advance Adjustment
// + Summary (dues / collection / adjustments per student) + Transactions (detail)
// For every fee-head column: Closing = Opening + Dues - Received.
// =====================================================================

public class FeePositionFilter
{
    public DateTime From { get; set; }
    public DateTime To { get; set; }
    public string? StudentNo { get; set; }
    public string? ClassCode { get; set; }
    public string? Section { get; set; }
    /// <summary>ALL (default), ACTIVE or INACTIVE.</summary>
    public string? StudentStatus { get; set; }
    public int? HeadId { get; set; }

    public string ToQuery() =>
        $"from={From:yyyy-MM-dd}&to={To:yyyy-MM-dd}&studentNo={Uri.EscapeDataString(StudentNo ?? "")}&classCode={Uri.EscapeDataString(ClassCode ?? "")}" +
        $"&section={Uri.EscapeDataString(Section ?? "")}&studentStatus={Uri.EscapeDataString(StudentStatus ?? "")}&headId={HeadId}";
}

public class FeePositionStudent
{
    public string StudentNo { get; set; } = string.Empty;
    public string StudentName { get; set; } = string.Empty;
    public string? ClassCode { get; set; }
    public string? Section { get; set; }
    public bool IsActive { get; set; }
    public string ClassSection => string.IsNullOrEmpty(Section) ? ClassCode ?? "" : $"{ClassCode} - {Section}";
    public string Status => IsActive ? "Active" : "Inactive";
}

public class FeePositionHeadCell
{
    public string StudentNo { get; set; } = string.Empty;
    public int HeadId { get; set; }
    public string HeadSession { get; set; } = string.Empty;
    public string HeadName { get; set; } = string.Empty;
    public int DisplayOrder { get; set; }
    public decimal Opening { get; set; }
    public decimal Dues { get; set; }
    public decimal Received { get; set; }
    public decimal Closing { get; set; }
}

public class FeePositionSummary
{
    public string StudentNo { get; set; } = string.Empty;
    public decimal OpeningDue { get; set; }
    public decimal OpeningAdvance { get; set; }
    public decimal DuesRaised { get; set; }
    /// <summary>Demand taken off by challan amendment / cancellation / receipt edit.</summary>
    public decimal DuesReduced { get; set; }
    public decimal PaidFromReceipts { get; set; }
    /// <summary>Fees settled by advance adjustment.</summary>
    public decimal PaidFromAdvance { get; set; }
    /// <summary>Receipt money held as advance (net of receipt corrections / cancellations).</summary>
    public decimal AdvanceFromReceipts { get; set; }
    /// <summary>Money given back by receipt edit (amount down) or receipt cancellation.</summary>
    public decimal ReceiptReductions { get; set; }
    public decimal AdvanceAdjusted { get; set; }
    public decimal Refunded { get; set; }
    public decimal TransferNet { get; set; }
    public decimal ClosingDue { get; set; }
    public decimal ClosingAdvance { get; set; }
    public decimal NetDues => DuesRaised - DuesReduced;
    /// <summary>Net money collected in the range (receipts less cancellations / reductions).</summary>
    public decimal Collection => PaidFromReceipts + AdvanceFromReceipts;
}

public class FeePositionTxn
{
    public long TransId { get; set; }
    public DateTime TransDate { get; set; }
    public string StudentNo { get; set; } = string.Empty;
    public string Bucket { get; set; } = string.Empty;
    public int HeadId { get; set; }
    public string? HeadName { get; set; }
    public int MonthNoFor { get; set; }
    public string TransType { get; set; } = string.Empty;
    public string CrDr { get; set; } = string.Empty;
    public decimal Amount { get; set; }
    public string? ChallanNo { get; set; }
    public string? ReceiptNo { get; set; }
    public string? EventType { get; set; }
    public string? Narration { get; set; }
    public string? TransBy { get; set; }
    public string? ApprovedBy { get; set; }
}

public class ClassSectionItem
{
    public string ClassCode { get; set; } = string.Empty;
    public string Section { get; set; } = string.Empty;
}

public class FeePositionReportDto
{
    public FeePositionFilter Filter { get; set; } = new();
    public string SessionFor { get; set; } = string.Empty;
    public List<FeePositionStudent> Students { get; set; } = new();
    public List<FeePositionHeadCell> Cells { get; set; } = new();
    public List<FeePositionSummary> Summaries { get; set; } = new();
    public List<FeePositionTxn> Transactions { get; set; } = new();
    public List<ClassSectionItem> Classes { get; set; } = new();
    public List<FeeHeadDto> Heads { get; set; } = new();
}

// ---------------------------------------------------------------------
// Generic sheet model: built once, rendered by the UI table and by the Excel export.
// ---------------------------------------------------------------------
public enum ReportCellKind { Text, Money, Date, Number }

public class ReportColumn
{
    public string Header { get; set; } = string.Empty;
    public ReportCellKind Kind { get; set; }
    public bool Total { get; set; }
    public ReportColumn() { }
    public ReportColumn(string header, ReportCellKind kind = ReportCellKind.Text, bool total = false) { Header = header; Kind = kind; Total = total; }
}

public class ReportSheet
{
    public string Name { get; set; } = string.Empty;
    public string Description { get; set; } = string.Empty;
    public List<ReportColumn> Columns { get; set; } = new();
    public List<object?[]> Rows { get; set; } = new();
    public bool HasTotals => Columns.Any(c => c.Total);
    public decimal ColumnTotal(int i) => Rows.Sum(r => r[i] is decimal d ? d : 0m);
}

public static class FeePositionSheets
{
    public const string StudentBalance = "Student Balance";
    public const string TotalAmount = "TotalAmount";

    private sealed record HeadKey(int HeadId, string Session, string Label, int Order, bool Prior);

    public static List<ReportSheet> Build(FeePositionReportDto r)
    {
        var students = r.Students;
        var sum = r.Summaries.ToDictionary(s => s.StudentNo);
        var cells = r.Cells.ToLookup(c => c.StudentNo);
        var keys = r.Cells
            .GroupBy(c => (c.HeadId, c.HeadSession))
            .Select(g => { var f = g.First(); var prior = !string.Equals(f.HeadSession, r.SessionFor, StringComparison.OrdinalIgnoreCase);
                           return new HeadKey(f.HeadId, f.HeadSession, prior ? $"{f.HeadName} {ShortSession(f.HeadSession)}" : f.HeadName, f.DisplayOrder, prior); })
            .OrderBy(k => k.Prior ? 0 : 1).ThenBy(k => k.Prior ? k.Session : "").ThenBy(k => k.Order).ThenBy(k => k.Label)
            .ToList();

        decimal Cell(string std, HeadKey k, Func<FeePositionHeadCell, decimal> pick) =>
            cells[std].Where(c => c.HeadId == k.HeadId && c.HeadSession == k.Session).Sum(pick);
        FeePositionSummary S(string std) => sum.TryGetValue(std, out var s) ? s : new FeePositionSummary { StudentNo = std };

        var range = $"{D(r.Filter.From)} to {D(r.Filter.To)}";
        var sheets = new List<ReportSheet>
        {
            HeadSheet("Opening Dues", $"Dues and advance as on {D(r.Filter.From.AddDays(-1))} (before the range)", students, keys,
                (s, k) => Cell(s, k, c => c.Opening), s => -S(s).OpeningAdvance, withStatus: false, withBalance: true, allRows: true),
            HeadSheet("Dues in duration", $"Fee demand raised in {range}, less amendments and cancellations", students, keys,
                (s, k) => Cell(s, k, c => c.Dues), null, withStatus: true, withBalance: false, allRows: false),
            HeadSheet("Received in duration", $"Fee received in {range} (receipts, advance adjustment, edits and cancellations). Student Balance = advance created (+) / used (-)", students, keys,
                (s, k) => Cell(s, k, c => c.Received), s => S(s).ClosingAdvance - S(s).OpeningAdvance, withStatus: true, withBalance: true, allRows: false),
            HeadSheet("Closing Balance", $"Dues and advance as on {D(r.Filter.To)}. Closing = Opening + Dues - Received", students, keys,
                (s, k) => Cell(s, k, c => c.Closing), s => -S(s).ClosingAdvance, withStatus: false, withBalance: true, allRows: true),
            AdvanceSheet(students, s => S(s).ClosingDue - S(s).ClosingAdvance, r.Filter.To),
            SummarySheet(students, S, range),
            TransactionSheet(r, range)
        };
        return sheets;
    }

    private static string D(DateTime d) => d.ToString("dd-MMM-yyyy", CultureInfo.InvariantCulture);

    /// <summary>Turns a negative zero (e.g. -0.00 from negating 0) into a plain 0.</summary>
    private static decimal Z(decimal v) => v == 0 ? 0m : v;

    public static string ShortSession(string session) =>
        session.Length == 9 && session[4] == '-' ? $"{session.Substring(2, 2)}-{session.Substring(7, 2)}" : session;

    private static ReportSheet HeadSheet(string name, string description, List<FeePositionStudent> students, List<HeadKey> allKeys,
        Func<string, HeadKey, decimal> value, Func<string, decimal>? balance, bool withStatus, bool withBalance, bool allRows)
    {
        // only fee heads that carry a value in this sheet (as the workbook does)
        var keys = allKeys.Where(k => students.Any(s => value(s.StudentNo, k) != 0)).ToList();
        var sh = new ReportSheet { Name = name, Description = description };
        sh.Columns.Add(new("Student No")); sh.Columns.Add(new("Student Name")); sh.Columns.Add(new("Class Section"));
        if (withStatus) sh.Columns.Add(new("Status"));
        foreach (var k in keys) sh.Columns.Add(new(k.Label, ReportCellKind.Money, true));
        if (withBalance) sh.Columns.Add(new(StudentBalance, ReportCellKind.Money, true));
        sh.Columns.Add(new(TotalAmount, ReportCellKind.Money, true));

        foreach (var s in students)
        {
            var vals = keys.Select(k => Z(value(s.StudentNo, k))).ToList();
            var bal = withBalance && balance is not null ? Z(balance(s.StudentNo)) : 0m;
            if (!allRows && vals.All(v => v == 0) && bal == 0) continue;
            var row = new List<object?> { s.StudentNo, s.StudentName, s.ClassSection };
            if (withStatus) row.Add(s.Status);
            row.AddRange(vals.Cast<object?>());
            if (withBalance) row.Add(bal);
            row.Add(Z(vals.Sum() + bal));
            sh.Rows.Add(row.ToArray());
        }
        return sh;
    }

    private static ReportSheet AdvanceSheet(List<FeePositionStudent> students, Func<string, decimal> closingTotal, DateTime to)
    {
        var sh = new ReportSheet { Name = "Advance Adjustment", Description = $"Students holding advance (closing total below zero) on {D(to)}" };
        sh.Columns.AddRange(new ReportColumn[] { new("Sr No", ReportCellKind.Number), new("Student no"), new("Student Name"), new("Class Section"), new(TotalAmount, ReportCellKind.Money, true) });
        var i = 0;
        foreach (var s in students)
        {
            var t = closingTotal(s.StudentNo);
            if (t < 0) sh.Rows.Add(new object?[] { ++i, s.StudentNo, s.StudentName, s.ClassSection, Z(t) });
        }
        return sh;
    }

    private static ReportSheet SummarySheet(List<FeePositionStudent> students, Func<string, FeePositionSummary> S, string range)
    {
        var sh = new ReportSheet { Name = "Summary", Description = $"Per student, {range}: dues, collection, adjustments and advance" };
        sh.Columns.AddRange(new ReportColumn[]
        {
            new("Student No"), new("Student Name"), new("Class Section"), new("Status"),
            new("Opening Due", ReportCellKind.Money, true), new("Opening Advance", ReportCellKind.Money, true),
            new("Dues Raised", ReportCellKind.Money, true), new("Dues Reduced (Amend/Cancel)", ReportCellKind.Money, true), new("Net Dues", ReportCellKind.Money, true),
            new("Collection (Net)", ReportCellKind.Money, true), new("Paid from Receipts", ReportCellKind.Money, true), new("Advance from Receipts", ReportCellKind.Money, true),
            new("Receipt Edit/Cancel (-)", ReportCellKind.Money, true), new("Advance Adjusted", ReportCellKind.Money, true),
            new("Refund", ReportCellKind.Money, true), new("Transfer Net", ReportCellKind.Money, true),
            new("Closing Due", ReportCellKind.Money, true), new("Closing Advance", ReportCellKind.Money, true), new("Net Balance", ReportCellKind.Money, true)
        });
        foreach (var st in students)
        {
            var s = S(st.StudentNo);
            sh.Rows.Add(new object?[] { st.StudentNo, st.StudentName, st.ClassSection, st.Status,
                s.OpeningDue, s.OpeningAdvance, s.DuesRaised, s.DuesReduced, s.NetDues,
                s.Collection, s.PaidFromReceipts, s.AdvanceFromReceipts, s.ReceiptReductions, s.AdvanceAdjusted,
                s.Refunded, s.TransferNet, s.ClosingDue, s.ClosingAdvance, s.ClosingDue - s.ClosingAdvance });
        }
        return sh;
    }

    private static ReportSheet TransactionSheet(FeePositionReportDto r, string range)
    {
        var names = r.Students.ToDictionary(s => s.StudentNo, s => s.StudentName);
        var sh = new ReportSheet { Name = "Transactions", Description = $"Every fee-head ledger posting in {range} (HEAD = fee due, ADV = advance)" };
        sh.Columns.AddRange(new ReportColumn[]
        {
            new("Date", ReportCellKind.Date), new("Student No"), new("Student Name"), new("Event"), new("Trans Type"), new("Bucket"),
            new("Fee Head"), new("Month"), new("Debit", ReportCellKind.Money, true), new("Credit", ReportCellKind.Money, true),
            new("Challan No"), new("Receipt No"), new("Narration"), new("By"), new("Approved By")
        });
        foreach (var t in r.Transactions)
            sh.Rows.Add(new object?[] { t.TransDate, t.StudentNo, names.GetValueOrDefault(t.StudentNo), Pretty(t.EventType), t.TransType, t.Bucket,
                t.HeadId == 0 ? "Advance" : t.HeadName ?? $"Head {t.HeadId}", FeeLookups.Month(t.MonthNoFor),
                t.CrDr == "DR" ? t.Amount : 0m, t.CrDr == "CR" ? t.Amount : 0m,
                t.ChallanNo, t.ReceiptNo, t.Narration, t.TransBy, t.ApprovedBy });
        return sh;
    }

    private static string Pretty(string? code) =>
        string.IsNullOrEmpty(code) ? "" : CultureInfo.InvariantCulture.TextInfo.ToTitleCase(code.Replace('_', ' ').ToLowerInvariant());
}
