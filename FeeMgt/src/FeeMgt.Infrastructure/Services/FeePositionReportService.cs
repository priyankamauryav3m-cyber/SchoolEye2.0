using ClosedXML.Excel;
using FeeMgt.ApplicationInterface;
using FeeMgt.DomainModel.Fee;

namespace FeeMgt.Infrastructure.Services;

/// <summary>Date-range fee position report and its Excel export (ClosedXML). Tenant comes from the token.</summary>
public sealed class FeePositionReportService : IFeePositionReportService
{
    private readonly IFeeReportRepository _repo; private readonly ICurrentUser _user;
    public FeePositionReportService(IFeeReportRepository repo, ICurrentUser user) { _repo = repo; _user = user; }

    public Task<FeePositionReportDto> GetAsync(FeePositionFilter f) => _repo.GetFeePositionAsync(_user.Tenant, Normalize(f));

    public async Task<(byte[] Content, string FileName)> ExportAsync(FeePositionFilter f)
    {
        var report = await GetAsync(f);
        var bytes = FeePositionExcel.Build(report, FeePositionSheets.Build(report), _user.Tenant.DisplayName);
        return (bytes, string.Create(System.Globalization.CultureInfo.InvariantCulture, $"Fee Details {report.Filter.From:ddMMMyy} to {report.Filter.To:ddMMMyy}.xlsx"));
    }

    private static FeePositionFilter Normalize(FeePositionFilter f)
    {
        if (f.From == default || f.To == default) throw new ArgumentException("Select both From and To dates.");
        if (f.To.Date < f.From.Date) throw new ArgumentException("To date must be on or after From date.");
        static string? Clean(string? v) => string.IsNullOrWhiteSpace(v) ? null : v.Trim();
        return new FeePositionFilter
        {
            From = f.From.Date, To = f.To.Date,
            StudentNo = Clean(f.StudentNo), ClassCode = Clean(f.ClassCode), Section = Clean(f.Section),
            StudentStatus = Clean(f.StudentStatus)?.ToUpperInvariant() is "ACTIVE" or "INACTIVE" ? f.StudentStatus!.Trim().ToUpperInvariant() : null,
            HeadId = f.HeadId is > 0 ? f.HeadId : null
        };
    }
}

/// <summary>Writes the report sheets to an .xlsx in the workbook's layout: header row, one row per student,
/// a SUM total row, frozen header, filters, number format.</summary>
internal static class FeePositionExcel
{
    private const string MoneyFormat = "#,##0.00;[Red]-#,##0.00;0";
    private static readonly XLColor HeaderFill = XLColor.FromHtml("#1F4E79");
    private static readonly XLColor TotalFill = XLColor.FromHtml("#E8F0F8");

    public static byte[] Build(FeePositionReportDto report, List<ReportSheet> sheets, string? user)
    {
        using var wb = new XLWorkbook();
        foreach (var sheet in sheets) WriteSheet(wb.Worksheets.Add(SafeName(sheet.Name)), sheet);
        WriteFilterSheet(wb.Worksheets.Add("Report Info"), report, user);
        wb.Worksheet(1).SetTabActive();
        using var ms = new MemoryStream();
        wb.SaveAs(ms);
        return ms.ToArray();
    }

    private static void WriteSheet(IXLWorksheet ws, ReportSheet sheet)
    {
        var cols = sheet.Columns.Count;
        for (var c = 0; c < cols; c++) ws.Cell(1, c + 1).Value = sheet.Columns[c].Header;
        var header = ws.Range(1, 1, 1, cols);
        header.Style.Font.Bold = true; header.Style.Font.FontColor = XLColor.White; header.Style.Fill.BackgroundColor = HeaderFill;
        header.Style.Alignment.WrapText = true; header.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

        var r = 2;
        foreach (var row in sheet.Rows)
        {
            for (var c = 0; c < cols; c++)
            {
                var cell = ws.Cell(r, c + 1);
                switch (row[c])
                {
                    case null: break;
                    case decimal d: cell.Value = d; break;
                    case int i: cell.Value = i; break;
                    case long l: cell.Value = l; break;
                    case DateTime dt: cell.Value = dt; break;
                    default: cell.Value = row[c]!.ToString(); break;
                }
            }
            r++;
        }
        var lastData = r - 1;

        for (var c = 0; c < cols; c++)
        {
            var col = sheet.Columns[c];
            var range = ws.Range(2, c + 1, Math.Max(2, lastData + 1), c + 1);
            if (col.Kind == ReportCellKind.Money) range.Style.NumberFormat.Format = MoneyFormat;
            else if (col.Kind == ReportCellKind.Date) range.Style.DateFormat.Format = "dd-mmm-yyyy";
        }

        if (sheet.HasTotals)
        {
            ws.Cell(r, 1).Value = "Total";
            for (var c = 0; c < cols; c++)
            {
                if (!sheet.Columns[c].Total) continue;
                var letter = ws.Column(c + 1).ColumnLetter();
                ws.Cell(r, c + 1).FormulaA1 = lastData >= 2 ? $"SUM({letter}2:{letter}{lastData})" : "0";
            }
            var total = ws.Range(r, 1, r, cols);
            total.Style.Font.Bold = true; total.Style.Fill.BackgroundColor = TotalFill;
            total.Style.Border.TopBorder = XLBorderStyleValues.Thin;
        }

        if (lastData >= 2) ws.Range(1, 1, lastData, cols).SetAutoFilter();
        ws.SheetView.FreezeRows(1);
        ws.SheetView.FreezeColumns(Math.Min(3, cols));
        ws.Columns(1, cols).AdjustToContents(1, Math.Min(r, 500), 8, 40);
        ws.Row(1).Height = 32;
    }

    private static void WriteFilterSheet(IXLWorksheet ws, FeePositionReportDto r, string? user)
    {
        var f = r.Filter;
        var head = f.HeadId is null ? "All" : r.Heads.FirstOrDefault(h => h.HeadId == f.HeadId)?.HeadName ?? f.HeadId.ToString() ?? "";
        var rows = new (string, object)[]
        {
            ("Report", "Fee details by date range"),
            ("Session", r.SessionFor),
            ("From", f.From), ("To", f.To),
            ("Student No", f.StudentNo ?? "All"), ("Class", f.ClassCode ?? "All"), ("Section", f.Section ?? "All"),
            ("Student status", f.StudentStatus ?? "All"), ("Fee head", head),
            ("Students", r.Students.Count),
            ("Generated", DateTime.Now), ("Generated by", user ?? ""),
            ("Rule", "Closing = Opening + Dues - Received, for every fee head. Student Balance = advance (negative = held by school).")
        };
        for (var i = 0; i < rows.Length; i++)
        {
            ws.Cell(i + 1, 1).Value = rows[i].Item1;
            var c = ws.Cell(i + 1, 2);
            switch (rows[i].Item2)
            {
                case DateTime d: c.Value = d; c.Style.DateFormat.Format = d.TimeOfDay == TimeSpan.Zero ? "dd-mmm-yyyy" : "dd-mmm-yyyy hh:mm"; break;
                case int n: c.Value = n; break;
                default: c.Value = rows[i].Item2.ToString(); break;
            }
        }
        ws.Column(1).Style.Font.Bold = true;
        ws.Column(1).Width = 18; ws.Column(2).Width = 60;
    }

    private static string SafeName(string name)
    {
        var n = string.Concat(name.Where(ch => ch is not ('\\' or '/' or '?' or '*' or '[' or ']' or ':')));
        return n.Length > 31 ? n[..31] : n;
    }
}
