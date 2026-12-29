using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace DomainModel.FinanceMNGT
{
    // ---------------- fee position report: tabs on the screen = sheets of the Excel ----------------
    // Built once from FeePositionReportData (V3M_FIN_UspGetFeePositionReport + V3M_FIN_UspGetFeeTransactionList).
    // For every fee head column and for TotalAmount:  Closing = Opening + Dues - Concession - Received.
    // "Student Balance" is the student advance, shown below zero (money the school holds for the student).
    public enum FeeReportCellKind { Text, Money, Number }

    public class FeeReportColumn
    {
        public FeeReportColumn() { }

        public FeeReportColumn(string header, FeeReportCellKind kind = FeeReportCellKind.Text, bool total = false)
        {
            Header = header;
            Kind = kind;
            Total = total;
        }

        public string Header { get; set; } = string.Empty;
        public FeeReportCellKind Kind { get; set; }
        // added up in the total strip / Excel total row
        public bool Total { get; set; }
        public bool IsAmount => Kind == FeeReportCellKind.Money;
    }

    public class FeeReportRow
    {
        public long StudentId { get; set; }
        public object?[] Cells { get; set; } = Array.Empty<object?>();

        public decimal Amount(int i) => i < Cells.Length && Cells[i] is decimal d ? d : 0m;
        public string Text(int i) => i < Cells.Length ? Cells[i]?.ToString() ?? "" : "";
    }

    public class FeeReportSheet
    {
        public string Key { get; set; } = string.Empty;
        public string Name { get; set; } = string.Empty;
        public string Icon { get; set; } = "bi-table";
        public string Description { get; set; } = string.Empty;
        public List<FeeReportColumn> Columns { get; set; } = new();
        public List<FeeReportRow> Rows { get; set; } = new();

        public decimal ColumnTotal(int i, IEnumerable<FeeReportRow>? rows = null) => (rows ?? Rows).Sum(r => r.Amount(i));
    }

    public static class FeePositionSheets
    {
        public const string StudentBalance = "Student Balance";
        public const string TotalAmount = "Total Amount";

        private sealed record Head(int HeadId, string Name);

        public static List<FeeReportSheet> Build(FeePositionReportData report, DateTime fromDate, DateTime toDate)
        {
            var students = report.ByStudent();
            var cells = report.Heads.ToLookup(h => h.StudentId);
            // fee heads in name order; a head is shown in a tab only when it has an amount there
            var heads = report.Heads
                .GroupBy(h => h.HeadId)
                .Select(g => new Head(g.Key, g.First().FeeHeadName ?? $"Fee Head {g.Key}"))
                .OrderBy(h => h.Name, StringComparer.OrdinalIgnoreCase)
                .ToList();

            decimal Cell(long studentId, Head head, Func<FeePositionHeadRow, decimal> pick) =>
                cells[studentId].Where(c => c.HeadId == head.HeadId).Sum(pick);

            var range = $"{D(fromDate)} to {D(toDate)}";
            return new List<FeeReportSheet>
            {
                HeadSheet("opening", "Opening Dues", "bi-hourglass-top",
                    $"Dues and advance as on {D(fromDate.AddDays(-1))} (before the period).",
                    students, heads, (s, h) => Cell(s.StudentId, h, c => c.Opening), s => -s.OpeningAdvance, allRows: true),
                HeadSheet("dues", "Dues in duration", "bi-receipt",
                    $"Fee raised in {range}: invoices, fee heads added / removed, invoices cancelled / reopened, late fee.",
                    students, heads, (s, h) => Cell(s.StudentId, h, c => c.Dues), null, allRows: false),
                HeadSheet("concession", "Concession in duration", "bi-percent",
                    $"Concession and waive off given in {range}.",
                    students, heads, (s, h) => Cell(s.StudentId, h, c => c.Concession), null, allRows: false),
                HeadSheet("received", "Received in duration", "bi-cash-coin",
                    $"Fee received in {range} (receipts and advance adjusted, less cancelled receipts). Student Balance = advance added (+) / used (-).",
                    students, heads, (s, h) => Cell(s.StudentId, h, c => c.Received), s => s.ClosingAdvance - s.OpeningAdvance, allRows: false),
                HeadSheet("closing", "Closing Balance", "bi-hourglass-bottom",
                    $"Dues and advance as on {D(toDate)}. Closing = Opening + Dues - Concession - Received.",
                    students, heads, (s, h) => Cell(s.StudentId, h, c => c.Closing), s => -s.ClosingAdvance, allRows: true),
                AdvanceSheet(students, toDate),
                SummarySheet(students, range),
                TransactionSheet(report.Transactions, range)
            };
        }

        private static string D(DateTime d) => d.ToString("dd-MMM-yyyy", CultureInfo.InvariantCulture);

        // -0.00 (from negating 0) shown as 0
        private static decimal Z(decimal v) => v == 0 ? 0m : v;

        private static FeeReportSheet HeadSheet(string key, string name, string icon, string description,
            List<FeePositionStudentRow> students, List<Head> allHeads,
            Func<FeePositionStudentRow, Head, decimal> value, Func<FeePositionStudentRow, decimal>? balance, bool allRows)
        {
            var heads = allHeads.Where(h => students.Any(s => value(s, h) != 0)).ToList();
            var sheet = new FeeReportSheet { Key = key, Name = name, Icon = icon, Description = description };
            sheet.Columns.Add(new FeeReportColumn("Student No"));
            sheet.Columns.Add(new FeeReportColumn("Student Name"));
            sheet.Columns.Add(new FeeReportColumn("Class"));
            foreach (var h in heads)
                sheet.Columns.Add(new FeeReportColumn(h.Name, FeeReportCellKind.Money, true));
            if (balance != null)
                sheet.Columns.Add(new FeeReportColumn(StudentBalance, FeeReportCellKind.Money, true));
            sheet.Columns.Add(new FeeReportColumn(TotalAmount, FeeReportCellKind.Money, true));

            foreach (var s in students)
            {
                var values = heads.Select(h => Z(value(s, h))).ToList();
                var bal = balance != null ? Z(balance(s)) : 0m;
                if (!allRows && values.All(v => v == 0) && bal == 0)
                    continue;
                var row = new List<object?> { s.ControlNo, s.StudentName, s.ClassSection };
                row.AddRange(values.Cast<object?>());
                if (balance != null)
                    row.Add(bal);
                row.Add(Z(values.Sum() + bal));
                sheet.Rows.Add(new FeeReportRow { StudentId = s.StudentId, Cells = row.ToArray() });
            }
            return sheet;
        }

        // closing dues less advance below zero: the school owes the student
        private static FeeReportSheet AdvanceSheet(List<FeePositionStudentRow> students, DateTime toDate)
        {
            var sheet = new FeeReportSheet
            {
                Key = "advance", Name = "Advance Adjustment", Icon = "bi-piggy-bank",
                Description = $"Students whose advance is more than their dues on {D(toDate)} (net balance below zero)."
            };
            sheet.Columns.AddRange(new[]
            {
                new FeeReportColumn("Sr No", FeeReportCellKind.Number), new FeeReportColumn("Student No"), new FeeReportColumn("Student Name"),
                new FeeReportColumn("Class"), new FeeReportColumn("Closing Due", FeeReportCellKind.Money, true),
                new FeeReportColumn("Closing Advance", FeeReportCellKind.Money, true), new FeeReportColumn(TotalAmount, FeeReportCellKind.Money, true)
            });
            var i = 0;
            foreach (var s in students)
            {
                var net = Z(s.Closing - s.ClosingAdvance);
                if (net < 0)
                    sheet.Rows.Add(new FeeReportRow { StudentId = s.StudentId, Cells = new object?[] { ++i, s.ControlNo, s.StudentName, s.ClassSection, Z(s.Closing), Z(s.ClosingAdvance), net } });
            }
            return sheet;
        }

        private static FeeReportSheet SummarySheet(List<FeePositionStudentRow> students, string range)
        {
            var sheet = new FeeReportSheet
            {
                Key = "summary", Name = "Summary", Icon = "bi-clipboard-data",
                Description = $"Per student, {range}: dues, concession, collection, advance and closing balance."
            };
            sheet.Columns.AddRange(new[]
            {
                new FeeReportColumn("Student No"), new FeeReportColumn("Student Name"), new FeeReportColumn("Class"),
                new FeeReportColumn("Opening Due", FeeReportCellKind.Money, true), new FeeReportColumn("Opening Advance", FeeReportCellKind.Money, true),
                new FeeReportColumn("Dues", FeeReportCellKind.Money, true), new FeeReportColumn("Concession", FeeReportCellKind.Money, true),
                new FeeReportColumn("Received", FeeReportCellKind.Money, true), new FeeReportColumn("From Receipts", FeeReportCellKind.Money, true),
                new FeeReportColumn("From Advance", FeeReportCellKind.Money, true), new FeeReportColumn("Collection (Net)", FeeReportCellKind.Money, true),
                new FeeReportColumn("Advance Added", FeeReportCellKind.Money, true), new FeeReportColumn("Refund", FeeReportCellKind.Money, true),
                new FeeReportColumn("Transfer Net", FeeReportCellKind.Money, true), new FeeReportColumn("Closing Due", FeeReportCellKind.Money, true),
                new FeeReportColumn("Closing Advance", FeeReportCellKind.Money, true), new FeeReportColumn("Net Balance", FeeReportCellKind.Money, true)
            });
            foreach (var s in students)
            {
                sheet.Rows.Add(new FeeReportRow
                {
                    StudentId = s.StudentId,
                    Cells = new object?[]
                    {
                        s.ControlNo, s.StudentName, s.ClassSection,
                        Z(s.Opening), Z(s.OpeningAdvance), Z(s.Dues), Z(s.Concession), Z(s.Received), Z(s.FromReceipts), Z(s.FromAdvance),
                        Z(s.CashReceived), Z(s.AdvanceAdded), Z(s.Refunded), Z(s.TransferNet), Z(s.Closing), Z(s.ClosingAdvance), Z(s.Closing - s.ClosingAdvance)
                    }
                });
            }
            return sheet;
        }

        private static FeeReportSheet TransactionSheet(List<FeeTransactionRow> transactions, string range)
        {
            var sheet = new FeeReportSheet
            {
                Key = "transactions", Name = "Transactions", Icon = "bi-list-ul",
                Description = $"Every fee head ledger row of {range} (Debit = due / advance used, Credit = received / advance added)."
            };
            sheet.Columns.AddRange(new[]
            {
                new FeeReportColumn("Date"), new FeeReportColumn("Student No"), new FeeReportColumn("Student Name"), new FeeReportColumn("Class"),
                new FeeReportColumn("Invoice No"), new FeeReportColumn("Receipt No"), new FeeReportColumn("Fee Head"), new FeeReportColumn("Month"),
                new FeeReportColumn("Type"), new FeeReportColumn("Debit", FeeReportCellKind.Money, true), new FeeReportColumn("Credit", FeeReportCellKind.Money, true),
                new FeeReportColumn("Narration"), new FeeReportColumn("By")
            });
            foreach (var t in transactions)
            {
                sheet.Rows.Add(new FeeReportRow
                {
                    StudentId = t.StudentId,
                    Cells = new object?[]
                    {
                        t.TransDate?.ToString("dd-MM-yyyy"), t.ControlNo, t.StudentName, t.ClassSection, t.InvoiceNo, t.ReceiptNo,
                        t.FeeHeadName, t.MonthName, t.TypeText, t.Debit, t.Credit, t.Narration, t.TransBy
                    }
                });
            }
            return sheet;
        }
    }
}
