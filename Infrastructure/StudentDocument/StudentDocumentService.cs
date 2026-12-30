using ApplicationInterface.GenerateFile;
using Azure.Core;
using ClosedXML.Excel;
using DomainModel.Admin;
using DomainModel.FinanceMNGT;
using DomainModel.SchoolAdmin;
using Infrastructure.FileGenerate;
using QuestPDF.Fluent;
using QuestPDF.Infrastructure;
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO.Packaging;
using System.Linq;
using System.Text;
using System.Threading.Tasks;

namespace Infrastructure.StudentDocument
{
    public class StudentDocumentService : IPrintStudentRec
    {
        public async Task<byte[]> GenerateRegistrationExcel(List<RegistrationDto> students)
        {

            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("Students");

            ws.Range("A2:Y2").Merge();
            ws.Cell("A2").Value = ReportHeaderContext.SchoolName;
            ws.Cell("A2").Style.Font.Bold = true;
            ws.Cell("A2").Style.Font.FontSize = 25;
            ws.Cell("A2").Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range("A3:Y3").Merge();
            ws.Cell("A3").Value = ReportHeaderContext.Address;
            ws.Cell("A3").Style.Font.Bold = true;
            ws.Cell("A3").Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range("A4:Y4").Merge();
            ws.Cell("A4").Value = "Registration Report";

            ws.Cell("A4").Style.Font.FontSize = 14;
            ws.Cell("A4").Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range("A5:Y5").Merge();
            ws.Cell("A5").Value = "Session : (2025-2026)";
            ws.Cell("A5").Style.Font.Bold = true;
            ws.Cell("A5").Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Cell("A7").Value = "S.No";
            ws.Cell("B7").Value = "Student Name";
            ws.Cell("C7").Value = "Class";
            ws.Cell("D7").Value = "Father Name";
            ws.Cell("E7").Value = "Mobile";
            ws.Cell("F7").Value = "Gender";
            ws.Cell("G7").Value = "Status";
            ws.Cell("H7").Value = "Date";

            var headerRange = ws.Range("A7:H7");
            headerRange.Style.Font.Bold = true;
            headerRange.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            headerRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            headerRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            int row = 8;
            int sr = 1;

            foreach (var s in students)
            {
                ws.Cell(row, 1).Value = sr++;
                ws.Cell(row, 2).Value = s.StudentName;
                ws.Cell(row, 3).Value = s.ClassName;
                ws.Cell(row, 4).Value = s.FatherName;
                ws.Cell(row, 5).Value = s.FatherContactNo;
                ws.Cell(row, 6).Value = s.Gender;
                ws.Cell(row, 7).Value = s.ApplicationStatus;
                ws.Cell(row, 8).Value = s.AppliedDate;

                row++;
            }

            ws.Columns().AdjustToContents();

            using var stream = new MemoryStream();
            workbook.SaveAs(stream);
            return stream.ToArray();
        }
        public async Task<byte[]> GenerateStudentPdf(RegistrationDto students)
        {
            QuestPDF.Settings.License = LicenseType.Community;
            var document = new CreateDocument { SelectedRow = students };


            var pdfBytes = document.GeneratePdf();
            return pdfBytes;
        }
        public async Task<byte[]> GenerateStudentPdf(RegistrationReceiptResponse students)
        {
            QuestPDF.Settings.License = LicenseType.Community;
            var document = new PrinReceiptDocument { SelectedRow = students };
            var pdfBytes = document.GeneratePdf();
            return pdfBytes;
        }
        public async Task<byte[]> GenerateAdmitChildReceiptPdf(AdmitChildReceiptPrintModel receipt)
        {
            QuestPDF.Settings.License = LicenseType.Community;
            var document = new AdmitChildReceiptPdfDocument(receipt);
            return document.GeneratePdf();
        }
        public async Task<byte[]> GenerateMultiReceiptPdf(List<AdmitChildReceiptPrintModel> receipts)
        {
            QuestPDF.Settings.License = LicenseType.Community;
            var document = new MultiReceiptPdfDocument(receipts);
            return document.GeneratePdf();
        }
        public async Task<byte[]> GenerateParentFormatReceiptPdf(ParentFormatReceiptPrintModel receipt)
        {
            QuestPDF.Settings.License = LicenseType.Community;
            var document = new ParentFormatReceiptPdfDocument(receipt);
            return document.GeneratePdf();
        }
        public async Task<byte[]> GenerateRefundReceiptPdf(RefundReceiptPrintModel refund, bool withCopies = false)
        {
            QuestPDF.Settings.License = LicenseType.Community;
            var document = new RefundReceiptPdfDocument(refund, withCopies ? new[] { "SCHOOL COPY", "PARENT COPY" } : null);
            return document.GeneratePdf();
        }
        public async Task<byte[]> GenerateStudentReceiptListPdf(StudentReceiptListPrintRequest request)
        {
            QuestPDF.Settings.License = LicenseType.Community;
            var document = new StudentReceiptListPdfDocument(request);
            return document.GeneratePdf();
        }
        // same columns and totals as the receipt list PDF
        public async Task<byte[]> GenerateStudentReceiptListExcel(StudentReceiptListPrintRequest request)
        {
            var receipts = request.Receipts ?? new List<StudentFeeReceiptListResponse>();
            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("Student Receipts");

            // Student Print (only active or only cancelled): no Receipt Type column, totals below the table
            var studentPrint = request.IsStudentPrint;
            var headers = new List<string> { "S.No.", "Receipt No.", "Student No.", "Student Name", "Class Section", "Total", "Paid",
                "Concession", "Receipt Date", "Mode", "Chq. No", "ChequeBank", "ChequeDate", "PeriodName", "Remarks" };
            if (!studentPrint)
                headers.Add("Receipt Type");
            int totalColumns = headers.Count;

            // ===== TITLE =====
            ws.Range(1, 1, 1, totalColumns).Merge();
            ws.Cell(1, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(1, 1).Style.Font.Bold = true;
            ws.Cell(1, 1).Style.Font.FontSize = 20;
            ws.Cell(1, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(2, 1, 2, totalColumns).Merge();
            ws.Cell(2, 1).Value = ReportHeaderContext.Address;
            ws.Cell(2, 1).Style.Font.Bold = true;
            ws.Cell(2, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(3, 1, 3, totalColumns).Merge();
            ws.Cell(3, 1).Value = $"Student Receipts between {request.FromDate:dd'/'MM'/'yyyy} and {request.ToDate:dd'/'MM'/'yyyy}";
            ws.Cell(3, 1).Style.Font.Bold = true;
            ws.Cell(3, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(4, 1, 4, totalColumns).Merge();
            ws.Cell(4, 1).Value = $"Date : {DateTime.Now:dd'/'MM'/'yyyy HH:mm:ss}";
            ws.Cell(4, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;

            // ===== HEADERS =====
            int headerRow = 5;
            for (int c = 0; c < totalColumns; c++)
                ws.Cell(headerRow, c + 1).Value = headers[c];
            ws.Range(headerRow, 1, headerRow, totalColumns).Style.Font.Bold = true;
            ws.Range(headerRow, 1, headerRow, totalColumns).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            // ===== DATA =====
            int row = headerRow + 1;
            int sNo = 1;
            foreach (var r in receipts)
            {
                ws.Cell(row, 1).Value = sNo++;
                ws.Cell(row, 2).Value = r.ReceiptNo;
                ws.Cell(row, 3).Value = r.StudentNo;
                ws.Cell(row, 4).Value = r.StudentName;
                ws.Cell(row, 5).Value = string.IsNullOrWhiteSpace(r.ClassSection) ? r.ClassName : r.ClassSection;
                ws.Cell(row, 6).Value = r.TotalAmount ?? 0;
                ws.Cell(row, 7).Value = r.PaidAmount ?? 0;
                ws.Cell(row, 8).Value = r.Concession ?? 0;
                ws.Cell(row, 9).Value = r.ReceiptDate?.ToString("dd'/'MM'/'yyyy");
                ws.Cell(row, 10).Value = r.PaymentMode;
                ws.Cell(row, 11).Value = r.ChequeNo;
                ws.Cell(row, 12).Value = r.ChequeBank;
                ws.Cell(row, 13).Value = r.ChequeDate?.ToString("dd'/'MM'/'yyyy");
                ws.Cell(row, 14).Value = r.PeriodName;
                ws.Cell(row, 15).Value = r.Remark;
                if (!studentPrint)
                    ws.Cell(row, 16).Value = r.Valid == true ? "Active" : "Cancel";

                ws.Range(row, 6, row, 8).Style.NumberFormat.Format = "0.00";
                row++;
            }

            if (studentPrint)
            {
                ws.Range(headerRow, 1, headerRow, totalColumns).Style.Fill.BackgroundColor = XLColor.FromHtml("#EEEEEE");
                var studentTable = ws.Range(headerRow, 1, row - 1, totalColumns);
                studentTable.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                studentTable.Style.Border.InsideBorder = XLBorderStyleValues.Thin;

                // ===== TOTALS below the table (same as the Student Print PDF) =====
                int sumRow = row + 1;
                foreach (var (label, value) in new[]
                         {
                             ("Total Amount :", receipts.Sum(x => x.TotalAmount ?? 0)),
                             ("Paid Amount :", receipts.Sum(x => x.PaidAmount ?? 0)),
                             ("Concession :", receipts.Sum(x => x.Concession ?? 0))
                         })
                {
                    ws.Cell(sumRow, 10).Value = label;
                    ws.Cell(sumRow, 11).Value = value;
                    ws.Cell(sumRow, 11).Style.NumberFormat.Format = "0.##";
                    ws.Range(sumRow, 10, sumRow, 11).Style.Font.Bold = true;
                    sumRow++;
                }

                ws.Columns().AdjustToContents();

                using var studentStream = new MemoryStream();
                workbook.SaveAs(studentStream);
                return studentStream.ToArray();
            }

            // ===== TOTAL ROW (last row of the table, same as the PDF) =====
            int totalRow = row;
            ws.Range(totalRow, 1, totalRow, 5).Merge();
            ws.Cell(totalRow, 1).Value = $"Total ({receipts.Count} Receipts)";
            ws.Cell(totalRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
            ws.Cell(totalRow, 6).Value = receipts.Sum(x => x.TotalAmount ?? 0);
            ws.Cell(totalRow, 7).Value = receipts.Sum(x => x.PaidAmount ?? 0);
            ws.Cell(totalRow, 8).Value = receipts.Sum(x => x.Concession ?? 0);
            ws.Range(totalRow, 6, totalRow, 8).Style.NumberFormat.Format = "#,##0.00";
            ws.Range(totalRow, 9, totalRow, totalColumns).Merge();

            var totalRange = ws.Range(totalRow, 1, totalRow, totalColumns);
            totalRange.Style.Font.Bold = true;
            totalRange.Style.Fill.BackgroundColor = XLColor.FromHtml("#EEEEEE");

            ws.Range(headerRow, 1, headerRow, totalColumns).Style.Fill.BackgroundColor = XLColor.FromHtml("#EEEEEE");

            // borders only on the table (header -> total row), not on the title rows
            var tableRange = ws.Range(headerRow, 1, totalRow, totalColumns);
            tableRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            tableRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            ws.Columns().AdjustToContents();

            // ===== EXPORT =====
            using var stream = new MemoryStream();
            workbook.SaveAs(stream);
            return stream.ToArray();
        }
        // View Student Receipt -> Collection Report: Cash/Cheque Collection Register (active receipts only),
        // receipt no. order, total row under the table and a total-by-mode summary below it
        public async Task<byte[]> GenerateCollectionReportExcel(StudentReceiptListPrintRequest request)
        {
            var receipts = (request.Receipts ?? new List<StudentFeeReceiptListResponse>())
                .Where(x => x.Valid == true)
                .OrderBy(x => x.ReceiptDate)
                .ThenBy(x => x.ReceiptNo)
                .ToList();

            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("Collection Report");

            var headers = new[] { "S.No", "Rpt No", "Admission No", "Student Name", "class", "Payment Mode", "Bank Name",
                "Branch Name", "Cheque No.", "Mode Date", "Receipt Date", "Amount", "Remarks" };
            int totalColumns = headers.Length;
            const int amountColumn = 12;

            // ===== TITLE =====
            ws.Range(1, 1, 1, totalColumns).Merge();
            ws.Cell(1, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(1, 1).Style.Font.Bold = true;
            ws.Cell(1, 1).Style.Font.FontSize = 20;
            ws.Cell(1, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(2, 1, 2, totalColumns).Merge();
            ws.Cell(2, 1).Value = ReportHeaderContext.Address;
            ws.Cell(2, 1).Style.Font.Bold = true;
            ws.Cell(2, 1).Style.Font.FontSize = 13;
            ws.Cell(2, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(4, 1, 4, totalColumns).Merge();
            ws.Cell(4, 1).Value = $"Cash/Cheque Collection Register From {request.FromDate:dd'/'MMM'/'yyyy} to {request.ToDate:dd'/'MMM'/'yyyy}";
            ws.Cell(4, 1).Style.Font.Bold = true;
            ws.Cell(4, 1).Style.Font.FontSize = 13;
            ws.Cell(4, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            // ===== HEADERS =====
            int headerRow = 5;
            for (int c = 0; c < totalColumns; c++)
                ws.Cell(headerRow, c + 1).Value = headers[c];
            var headerRange = ws.Range(headerRow, 1, headerRow, totalColumns);
            headerRange.Style.Font.Bold = true;
            headerRange.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            headerRange.Style.Fill.BackgroundColor = XLColor.FromHtml("#EEEEEE");

            // ===== DATA =====
            int row = headerRow + 1;
            int sNo = 1;
            foreach (var r in receipts)
            {
                // text columns stay text so leading zeros of receipt / admission no. are kept
                ws.Cell(row, 1).Value = sNo++;
                ws.Cell(row, 2).SetValue(r.ReceiptNo ?? "");
                ws.Cell(row, 3).SetValue(r.StudentNo ?? "");
                ws.Cell(row, 4).Value = r.StudentName;
                ws.Cell(row, 5).Value = string.IsNullOrWhiteSpace(r.ClassSection) ? r.ClassName : r.ClassSection;
                ws.Cell(row, 6).Value = r.PaymentMode;
                ws.Cell(row, 7).Value = r.ChequeBank;
                ws.Cell(row, 8).Value = "";
                ws.Cell(row, 9).SetValue(r.ChequeNo ?? "");
                // cheque / transaction date, cash receipts use the receipt date
                ws.Cell(row, 10).Value = (r.ChequeDate ?? r.ReceiptDate)?.ToString("dd-MM-yyyy");
                ws.Cell(row, 11).Value = r.ReceiptDate?.ToString("dd-MM-yyyy");
                ws.Cell(row, amountColumn).Value = r.PaidAmount ?? 0;
                ws.Cell(row, 13).Value = r.Remark;
                row++;
            }

            int lastDataRow = row - 1;
            if (lastDataRow > headerRow)
            {
                ws.Range(headerRow + 1, 1, lastDataRow, 3).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Range(headerRow + 1, 5, lastDataRow, 6).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Range(headerRow + 1, 9, lastDataRow, 11).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Range(headerRow + 1, amountColumn, lastDataRow, amountColumn).Style.NumberFormat.Format = "#,##0.00";
            }

            // ===== TOTAL ROW (last row of the table) =====
            var grandTotal = receipts.Sum(x => x.PaidAmount ?? 0);
            int totalRow = row;
            ws.Range(totalRow, 1, totalRow, totalColumns).Merge();
            ws.Cell(totalRow, 1).Value = $"Total Amount : {grandTotal:N2}";
            ws.Cell(totalRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
            ws.Cell(totalRow, 1).Style.Font.Bold = true;
            ws.Cell(totalRow, 1).Style.Fill.BackgroundColor = XLColor.FromHtml("#EEEEEE");

            var tableRange = ws.Range(headerRow, 1, totalRow, totalColumns);
            tableRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            tableRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            // ===== TOTAL BY MODE (Cash, Cheque, ... and Grand Total) =====
            // label in Mode Date + Receipt Date (merged), amount under the Amount column
            int summaryRow = totalRow + 3;
            int summaryStart = summaryRow;
            var modeTotals = receipts
                .GroupBy(x => string.IsNullOrWhiteSpace(x.PaymentMode) ? "Other" : x.PaymentMode!.Trim(), StringComparer.OrdinalIgnoreCase)
                .Select(g => new { Mode = g.Key, Count = g.Count(), Amount = g.Sum(x => x.PaidAmount ?? 0) })
                .OrderBy(x => x.Mode);

            foreach (var m in modeTotals)
            {
                ws.Range(summaryRow, 10, summaryRow, 11).Merge();
                ws.Cell(summaryRow, 10).Value = $"Total By {m.Mode} ({m.Count})";
                ws.Cell(summaryRow, amountColumn).Value = m.Amount;
                summaryRow++;
            }

            ws.Range(summaryRow, 10, summaryRow, 11).Merge();
            ws.Cell(summaryRow, 10).Value = $"Grand Total ({receipts.Count})";
            ws.Cell(summaryRow, amountColumn).Value = grandTotal;
            var grandRange = ws.Range(summaryRow, 10, summaryRow, amountColumn);
            grandRange.Style.Font.Bold = true;
            grandRange.Style.Fill.BackgroundColor = XLColor.FromHtml("#EEEEEE");

            var summaryRange = ws.Range(summaryStart, 10, summaryRow, amountColumn);
            summaryRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            summaryRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
            ws.Range(summaryStart, amountColumn, summaryRow, amountColumn).Style.NumberFormat.Format = "#,##0.00";
            ws.Range(summaryStart, amountColumn, summaryRow, amountColumn).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;

            ws.Columns().AdjustToContents(headerRow, totalRow - 1);
            ws.Column(amountColumn).Width = Math.Max(ws.Column(amountColumn).Width, 14);

            // ===== EXPORT =====
            using var stream = new MemoryStream();
            workbook.SaveAs(stream);
            return stream.ToArray();
        }

        // ---------------- Chq Report (Chq Combine / Print) ----------------
        // ---------------- Collection Report (with status) ----------------
        public async Task<byte[]> GenerateStudentCollectionReportPdf(StudentCollectionReport report)
        {
            QuestPDF.Settings.License = LicenseType.Community;
            return new StudentCollectionReportPdfDocument(report).GeneratePdf();
        }

        // same numbers as the PDF: summary, cash in hand, mode wise, receipts of the period, earlier receipts, edited receipts
        public async Task<byte[]> GenerateStudentCollectionReportExcel(StudentCollectionReport report)
        {
            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("Collection Report");
            const int lastCol = 11;
            const string money = "#,##,##0.00";
            var navy = XLColor.FromHtml("#0B2948");
            var grey = XLColor.FromHtml("#E2E8F0");

            void Title(int r, string text, double size, bool bold = true)
            {
                ws.Range(r, 1, r, lastCol).Merge();
                ws.Cell(r, 1).Value = text;
                ws.Cell(r, 1).Style.Font.Bold = bold;
                ws.Cell(r, 1).Style.Font.FontSize = size;
                ws.Cell(r, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            }

            void SectionTitle(int r, string text)
            {
                ws.Range(r, 1, r, lastCol).Merge();
                ws.Cell(r, 1).Value = text;
                ws.Cell(r, 1).Style.Font.Bold = true;
                ws.Cell(r, 1).Style.Font.FontSize = 12;
                ws.Cell(r, 1).Style.Font.FontColor = navy;
            }

            void HeaderRow(int r, string[] headers)
            {
                for (int c = 0; c < headers.Length; c++)
                    ws.Cell(r, c + 1).Value = headers[c];
                var range = ws.Range(r, 1, r, headers.Length);
                range.Style.Font.Bold = true;
                range.Style.Font.FontColor = XLColor.White;
                range.Style.Fill.BackgroundColor = navy;
                range.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            }

            void Box(int fromRow, int toRow, int cols)
            {
                var range = ws.Range(fromRow, 1, toRow, cols);
                range.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                range.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
            }

            var period = report.FromDate.Date == report.ToDate.Date
                ? $"{report.FromDate:dd/MMM/yyyy}"
                : $"{report.FromDate:dd/MMM/yyyy} to {report.ToDate:dd/MMM/yyyy}";

            Title(1, ReportHeaderContext.SchoolName, 18);
            Title(2, ReportHeaderContext.Address, 11);
            Title(3, $"Fee Collection Report : {period}", 13);

            // ===== SUMMARY =====
            int row = 5;
            SectionTitle(row++, "Summary");
            HeaderRow(row, new[] { "Particulars", "Receipts", "Amount", "Note" });
            int summaryStart = row++;
            void SummaryLine(string label, int? count, decimal amount, string note, string? color = null, bool bold = false)
            {
                ws.Cell(row, 1).Value = label;
                if (count.HasValue) ws.Cell(row, 2).Value = count.Value;
                ws.Cell(row, 3).Value = amount;
                ws.Cell(row, 4).Value = note;
                var line = ws.Range(row, 1, row, 4);
                if (color != null) line.Style.Font.FontColor = XLColor.FromHtml(color);
                if (bold) { line.Style.Font.Bold = true; line.Style.Fill.BackgroundColor = grey; }
                row++;
            }
            SummaryLine("Total Collection", report.Collected.Count, report.Collected.Amount, "receipts made in the period", bold: true);
            SummaryLine("Active Receipts", report.Active.Count, report.Active.Amount, "still valid", "#15803D");
            SummaryLine("Cancelled - Kept as Advance", report.Advance.Count, report.Advance.Amount, "amount stays with the school, adjusted in the next fee", "#1D4ED8");
            SummaryLine("Cancelled - Refunded", report.Refund.Count, report.Refund.Amount, "amount returned to the parent", "#B91C1C");
            SummaryLine("Cheque Bounce", report.Bounced.Count, report.Bounced.Amount, "money not received", "#B45309");
            if (report.Cancelled.Count > 0)
                SummaryLine("Cancelled (no settlement)", report.Cancelled.Count, report.Cancelled.Amount, "cancelled before the advance / refund option, not deducted", "#7C2D12");
            if (report.EarlierRows.Count > 0)
            {
                SummaryLine("Earlier receipts - Refunded in period", report.EarlierRefund.Count, report.EarlierRefund.Amount, "receipt date before the period", "#B91C1C");
                SummaryLine("Earlier receipts - Kept as Advance in period", report.EarlierAdvance.Count, report.EarlierAdvance.Amount, "receipt date before the period", "#1D4ED8");
                SummaryLine("Earlier receipts - Cheque Bounce in period", report.EarlierBounced.Count, report.EarlierBounced.Amount, "receipt date before the period", "#B45309");
            }
            if (report.EditRows.Count > 0)
                SummaryLine("Earlier receipts edited in period", report.EditRows.Select(x => x.ReceiptId).Distinct().Count(), report.EditChange, "change of the receipt amount (list below)", "#475569");
            SummaryLine("Less : Refunded in period", null, report.RefundedInPeriod, "all refunds made in the period", "#B91C1C");
            SummaryLine("Less : Cheque Bounce in period", null, report.BouncedInPeriod, "all cheque bounces in the period", "#B45309");
            if (report.AdvanceRefunds.Count > 0)
                SummaryLine("Less : Student advance refunded in period", report.AdvanceRefunds.Count, report.AdvanceRefunded, "advance paid back, no receipt cancelled (list below)", "#B91C1C");
            SummaryLine("Cash in Hand", null, report.CashInHand, "Collection" + (report.EditRows.Count > 0 ? " + Edited" : "") + " - Refunded - Cheque Bounce" + (report.AdvanceRefunds.Count > 0 ? " - Advance Refunded" : ""), bold: true);
            SummaryLine("Advance kept with the school in period", null, report.AdvanceInPeriod, "part of cash in hand, adjusted in the student's next fee", "#1D4ED8");
            if (report.Edited.Count > 0)
                SummaryLine("Edited receipts (not counted)", report.Edited.Count, report.Edited.Amount, "replaced by revised receipts", "#475569");
            Box(summaryStart, row - 1, 4);
            ws.Range(summaryStart + 1, 3, row - 1, 3).Style.NumberFormat.Format = money;

            // ===== MODE WISE =====
            row += 2;
            SectionTitle(row++, "Payment mode wise");
            HeaderRow(row, new[] { "Mode", "Collection", "Active", "Advance", "Refunded", "Cheque Bounce", "Cash in Hand", "Receipts" });
            int modeStart = row++;
            void ModeLine(string mode, CollectionAmount collected, CollectionAmount active, CollectionAmount advance, CollectionAmount refund, CollectionAmount bounced, bool bold = false)
            {
                ws.Cell(row, 1).Value = mode;
                ws.Cell(row, 2).Value = collected.Amount;
                ws.Cell(row, 3).Value = active.Amount;
                ws.Cell(row, 4).Value = advance.Amount;
                ws.Cell(row, 5).Value = refund.Amount;
                ws.Cell(row, 6).Value = bounced.Amount;
                ws.Cell(row, 7).Value = collected.Amount - refund.Amount - bounced.Amount;
                ws.Cell(row, 8).Value = collected.Count;
                if (bold) { ws.Range(row, 1, row, 8).Style.Font.Bold = true; ws.Range(row, 1, row, 8).Style.Fill.BackgroundColor = grey; }
                row++;
            }
            foreach (var m in report.ByMode)
                ModeLine(m.Mode, m.Collected, m.Active, m.Advance, m.Refund, m.Bounced);
            ModeLine("Total", report.Collected, report.Active, report.Advance, report.Refund, report.Bounced, bold: true);
            Box(modeStart, row - 1, 8);
            ws.Range(modeStart + 1, 2, row - 1, 7).Style.NumberFormat.Format = money;

            // ===== RECEIPT LISTS =====
            void ReceiptTable(string title, List<StudentCollectionReportRow> rows)
            {
                row += 2;
                SectionTitle(row++, $"{title} ({rows.Count})");
                HeaderRow(row, new[] { "S.No", "Receipt No", "Receipt Date", "Student No", "Student Name", "Class", "Mode", "Cheque No", "Amount", "Status", "Status Date" });
                int start = row++;
                int sNo = 1;
                foreach (var r in rows)
                {
                    ws.Cell(row, 1).Value = sNo++;
                    ws.Cell(row, 2).SetValue(string.IsNullOrWhiteSpace(r.OriginalReceiptNo) ? r.ReceiptNo ?? "" : $"{r.ReceiptNo} (rev. of {r.OriginalReceiptNo})");
                    ws.Cell(row, 3).Value = r.ReceiptDate?.ToString("dd-MM-yyyy");
                    ws.Cell(row, 4).SetValue(r.StudentNo ?? "");
                    ws.Cell(row, 5).Value = r.StudentName;
                    ws.Cell(row, 6).Value = r.ClassSection;
                    ws.Cell(row, 7).Value = r.PaymentMode;
                    ws.Cell(row, 8).SetValue(r.ChequeNo ?? "");
                    ws.Cell(row, 9).Value = r.PaidAmount;
                    ws.Cell(row, 10).Value = r.StatusText;
                    ws.Cell(row, 10).Style.Font.FontColor = XLColor.FromHtml(StudentCollectionReportPdfDocument.StatusColor(r.Status).Text);
                    ws.Cell(row, 10).Style.Font.Bold = true;
                    ws.Cell(row, 11).Value = r.EventDate?.ToString("dd-MM-yyyy") ?? "";
                    row++;
                }
                ws.Range(row, 1, row, 8).Merge();
                ws.Cell(row, 1).Value = "Total";
                ws.Cell(row, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
                ws.Cell(row, 9).Value = rows.Sum(x => x.PaidAmount);
                ws.Range(row, 1, row, lastCol).Style.Font.Bold = true;
                ws.Range(row, 1, row, lastCol).Style.Fill.BackgroundColor = grey;
                Box(start, row, lastCol);
                ws.Range(start + 1, 9, row, 9).Style.NumberFormat.Format = money;
                row++;
            }
            ReceiptTable("Receipts of the period", report.PeriodRows);
            if (report.EarlierRows.Count > 0)
                ReceiptTable("Earlier receipts cancelled / refunded / bounced in this period", report.EarlierRows);
            if (report.EditRows.Count > 0)
                ReceiptTable("Earlier receipts edited in this period (change of amount)", report.EditRows);
            if (report.EditedRows.Count > 0)
                ReceiptTable("Edited receipts (replaced, not counted in collection)", report.EditedRows);

            // ===== ADVANCE REFUNDS =====
            if (report.AdvanceRefunds.Count > 0)
            {
                row += 2;
                SectionTitle(row++, $"Student advance refunded in this period ({report.AdvanceRefunds.Count})");
                HeaderRow(row, new[] { "S.No", "Voucher No", "Refund Date", "Student No", "Student Name", "Class", "Mode", "Reference", "Amount", "Paid To", "By" });
                int start = row++;
                int sNo = 1;
                foreach (var r in report.AdvanceRefunds)
                {
                    ws.Cell(row, 1).Value = sNo++;
                    ws.Cell(row, 2).SetValue(r.VoucherNo ?? "");
                    ws.Cell(row, 3).Value = r.RefundDate?.ToString("dd-MM-yyyy");
                    ws.Cell(row, 4).SetValue(r.StudentNo ?? "");
                    ws.Cell(row, 5).Value = r.StudentName;
                    ws.Cell(row, 6).Value = r.ClassSection;
                    ws.Cell(row, 7).Value = r.PaymentMode;
                    ws.Cell(row, 8).SetValue(r.PaymentRef ?? "");
                    ws.Cell(row, 9).Value = r.Amount;
                    ws.Cell(row, 10).SetValue(r.PayeeName ?? "");
                    ws.Cell(row, 11).Value = r.CreatedBy;
                    row++;
                }
                ws.Range(row, 1, row, 8).Merge();
                ws.Cell(row, 1).Value = "Total";
                ws.Cell(row, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
                ws.Cell(row, 9).Value = report.AdvanceRefunded;
                ws.Range(row, 1, row, lastCol).Style.Font.Bold = true;
                ws.Range(row, 1, row, lastCol).Style.Fill.BackgroundColor = grey;
                Box(start, row, lastCol);
                ws.Range(start + 1, 9, row, 9).Style.NumberFormat.Format = money;
                row++;
            }

            ws.Columns(1, lastCol).AdjustToContents(5, row);
            ws.Column(1).Width = Math.Max(ws.Column(1).Width, 28);

            using var stream = new MemoryStream();
            workbook.SaveAs(stream);
            return stream.ToArray();
        }

        public async Task<byte[]> GenerateChqCombinePdf(StudentChequeReportRequest request, List<ChqCombineReportResponse> data)
        {
            QuestPDF.Settings.License = LicenseType.Community;
            return new ChqCombineReportPdfDocument(request, data).GeneratePdf();
        }

        public async Task<byte[]> GeneratePrintViewReceiptsPdf(StudentChequeReportRequest request, List<PrintViewStudentReceiptResponse> data)
        {
            QuestPDF.Settings.License = LicenseType.Community;
            return new PrintViewReceiptsPdfDocument(request, data).GeneratePdf();
        }

        // same columns and totals as the Chq Combine PDF
        public async Task<byte[]> GenerateChqCombineExcel(StudentChequeReportRequest request, List<ChqCombineReportResponse> data)
        {
            data ??= new List<ChqCombineReportResponse>();
            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("Cheque Combine");

            var headers = new[] { "S.No.", "Receipt No.", "Student No.", "Chq. No.", "Chq. Date", "Cheque Bank", "Paid" };
            int headerRow = WriteChequeReportTitle(ws, request, headers);

            int row = headerRow + 1;
            foreach (var r in data)
            {
                ws.Cell(row, 1).Value = r.SNo;
                ws.Cell(row, 2).SetValue(r.ReceiptNo ?? "");
                ws.Cell(row, 3).SetValue(r.StudentNo ?? "");
                ws.Cell(row, 4).SetValue(r.ChqNo ?? "");
                ws.Cell(row, 5).Value = r.ChqDate;
                ws.Cell(row, 6).Value = r.ChequeBank;
                ws.Cell(row, 7).Value = r.Paid ?? 0;
                row++;
            }
            FormatChequeReportTable(ws, headerRow, row - 1, headers.Length, new[] { 7 });

            WriteChequeReportTotals(ws, row + 1, headers.Length, new List<(string, decimal, bool)>
            {
                ("Total Cheques", data.Count, false),
                ("Total Amount", data.Sum(x => x.Paid ?? 0), true)
            });

            return SaveWorkbook(ws, workbook, headerRow, row - 1);
        }

        // same columns and totals as the Chq Report Print PDF
        public async Task<byte[]> GeneratePrintViewReceiptsExcel(StudentChequeReportRequest request, List<PrintViewStudentReceiptResponse> data)
        {
            data ??= new List<PrintViewStudentReceiptResponse>();
            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("Student Receipts");

            var headers = new[] { "S.No.", "Receipt No.", "Student No.", "Student Name", "Class Section", "Total", "Paid", "Concession",
                "ConcessionName", "Receipt Date", "Mode", "Chq. No", "ChequeBank", "ChequeDate", "PeriodName", "Remarks" };
            int headerRow = WriteChequeReportTitle(ws, request, headers);

            int row = headerRow + 1;
            foreach (var r in data)
            {
                ws.Cell(row, 1).Value = r.SNo;
                ws.Cell(row, 2).SetValue(r.ReceiptNo ?? "");
                ws.Cell(row, 3).SetValue(r.StudentNo ?? "");
                ws.Cell(row, 4).Value = r.StudentName;
                ws.Cell(row, 5).Value = r.ClassSection;
                ws.Cell(row, 6).Value = r.Total ?? 0;
                ws.Cell(row, 7).Value = r.Paid ?? 0;
                ws.Cell(row, 8).Value = r.Concession ?? 0;
                ws.Cell(row, 9).Value = r.ConcessionName;
                ws.Cell(row, 10).Value = r.ReceiptDate;
                ws.Cell(row, 11).Value = r.Mode;
                ws.Cell(row, 12).SetValue(r.ChqNo ?? "");
                ws.Cell(row, 13).Value = r.ChequeBank;
                ws.Cell(row, 14).Value = r.ChequeDate;
                ws.Cell(row, 15).Value = r.PeriodName;
                ws.Cell(row, 16).Value = r.Remarks;
                row++;
            }
            FormatChequeReportTable(ws, headerRow, row - 1, headers.Length, new[] { 6, 7, 8 });

            WriteChequeReportTotals(ws, row + 1, headers.Length, new List<(string, decimal, bool)>
            {
                ("Total Receipts", data.Count, false),
                ("Total Amount", data.Sum(x => x.Total ?? 0), true),
                ("Concession", data.Sum(x => x.Concession ?? 0), true),
                ("Paid Amount", data.Sum(x => x.Paid ?? 0), true)
            });

            return SaveWorkbook(ws, workbook, headerRow, row - 1);
        }

        public async Task<byte[]> GenerateOnlineTransPdf(List<OnlineTransPrintRow> data)
        {
            QuestPDF.Settings.License = LicenseType.Community;
            return new OnlineTransPdfDocument(data).GeneratePdf();
        }

        // same columns as the Online Transactions PDF: school name, address, website, title, then the list
        public async Task<byte[]> GenerateOnlineTransExcel(List<OnlineTransPrintRow> data)
        {
            data ??= new List<OnlineTransPrintRow>();
            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("Online Transactions");
            var headers = OnlineTransPdfDocument.Headers;
            int totalColumns = headers.Length;

            var titleLines = new List<(string Text, double Size)> { (ReportHeaderContext.SchoolName, 16), (ReportHeaderContext.Address, 11) };
            if (ReportHeaderContext.HasWebsite)
                titleLines.Add((ReportHeaderContext.Website, 11));
            titleLines.Add((OnlineTransPdfDocument.Title, 13));

            int row = 1;
            foreach (var (text, size) in titleLines)
            {
                ws.Range(row, 1, row, totalColumns).Merge();
                ws.Cell(row, 1).Value = text;
                ws.Cell(row, 1).Style.Font.Bold = true;
                ws.Cell(row, 1).Style.Font.FontSize = size;
                ws.Cell(row, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                row++;
            }

            int headerRow = row;
            for (int c = 0; c < totalColumns; c++)
                ws.Cell(headerRow, c + 1).Value = headers[c];
            var headerRange = ws.Range(headerRow, 1, headerRow, totalColumns);
            headerRange.Style.Font.Bold = true;
            headerRange.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            headerRange.Style.Fill.BackgroundColor = XLColor.FromHtml("#EEEEEE");

            row = headerRow + 1;
            foreach (var r in data)
            {
                ws.Cell(row, 1).SetValue(r.TransId ?? "");
                ws.Cell(row, 2).SetValue(r.StudentNo ?? "");
                ws.Cell(row, 3).SetValue(r.StudentName ?? "");
                ws.Cell(row, 4).Value = r.Amount ?? 0;
                ws.Cell(row, 5).SetValue(r.TransDate ?? "");
                ws.Cell(row, 6).SetValue(r.FeeType ?? "");
                ws.Cell(row, 7).SetValue(r.Status ?? "");
                ws.Cell(row, 8).SetValue(r.IsSettled ?? "");
                row++;
            }

            var table = ws.Range(headerRow, 1, Math.Max(headerRow, row - 1), totalColumns);
            table.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            table.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
            if (row - 1 > headerRow)
                ws.Range(headerRow + 1, 4, row - 1, 4).Style.NumberFormat.Format = "General";

            return SaveWorkbook(ws, workbook, headerRow, row - 1);
        }

        // school name, address, report title and date; returns the header row
        private static int WriteChequeReportTitle(IXLWorksheet ws, StudentChequeReportRequest request, string[] headers)
        {
            int totalColumns = headers.Length;

            ws.Range(1, 1, 1, totalColumns).Merge();
            ws.Cell(1, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(1, 1).Style.Font.Bold = true;
            ws.Cell(1, 1).Style.Font.FontSize = 20;
            ws.Cell(1, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(2, 1, 2, totalColumns).Merge();
            ws.Cell(2, 1).Value = ReportHeaderContext.Address;
            ws.Cell(2, 1).Style.Font.Bold = true;
            ws.Cell(2, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(3, 1, 3, totalColumns).Merge();
            ws.Cell(3, 1).Value = $"Student Cheque Receipts between {request.FromDate:dd'/'MM'/'yyyy} and {request.ToDate:dd'/'MM'/'yyyy}";
            ws.Cell(3, 1).Style.Font.Bold = true;
            ws.Cell(3, 1).Style.Font.FontSize = 13;
            ws.Cell(3, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(4, 1, 4, totalColumns).Merge();
            ws.Cell(4, 1).Value = $"Date : {DateTime.Now:dd'/'MM'/'yyyy HH:mm:ss}";
            ws.Cell(4, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;

            int headerRow = 5;
            for (int c = 0; c < totalColumns; c++)
                ws.Cell(headerRow, c + 1).Value = headers[c];
            var headerRange = ws.Range(headerRow, 1, headerRow, totalColumns);
            headerRange.Style.Font.Bold = true;
            headerRange.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            headerRange.Style.Fill.BackgroundColor = XLColor.FromHtml("#EEEEEE");
            return headerRow;
        }

        private static void FormatChequeReportTable(IXLWorksheet ws, int headerRow, int lastDataRow, int totalColumns, int[] amountColumns)
        {
            if (lastDataRow > headerRow)
            {
                ws.Range(headerRow + 1, 1, lastDataRow, 3).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                foreach (var c in amountColumns)
                    ws.Range(headerRow + 1, c, lastDataRow, c).Style.NumberFormat.Format = "0.00";
            }

            var table = ws.Range(headerRow, 1, Math.Max(headerRow, lastDataRow), totalColumns);
            table.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            table.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
        }

        // bordered label : value box at the right of the table; the last line is highlighted
        private static void WriteChequeReportTotals(IXLWorksheet ws, int startRow, int totalColumns, List<(string Label, decimal Value, bool IsAmount)> lines)
        {
            int labelFrom = Math.Max(1, totalColumns - 2), labelTo = totalColumns - 1;
            int row = startRow;
            foreach (var (label, value, isAmount) in lines)
            {
                if (labelTo > labelFrom)
                    ws.Range(row, labelFrom, row, labelTo).Merge();
                ws.Cell(row, labelFrom).Value = label;
                ws.Cell(row, totalColumns).Value = value;
                ws.Cell(row, totalColumns).Style.NumberFormat.Format = isAmount ? "#,##0.00" : "0";
                ws.Cell(row, totalColumns).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
                row++;
            }

            var box = ws.Range(startRow, labelFrom, row - 1, totalColumns);
            box.Style.Font.Bold = true;
            box.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            box.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
            ws.Range(row - 1, labelFrom, row - 1, totalColumns).Style.Fill.BackgroundColor = XLColor.FromHtml("#EEEEEE");
        }

        private static byte[] SaveWorkbook(IXLWorksheet ws, XLWorkbook workbook, int headerRow, int lastDataRow)
        {
            ws.Columns().AdjustToContents(headerRow, Math.Max(headerRow, lastDataRow));
            using var stream = new MemoryStream();
            workbook.SaveAs(stream);
            return stream.ToArray();
        }

        public async Task<byte[]> GenerateStudentListPdf(List<RegistrationDto> students)
        {
            QuestPDF.Settings.License = LicenseType.Community;

            var document = new StudentListPdfDocument(students);

            return document.GeneratePdf();
        }
        public async Task<byte[]> GenerateStudentListExcel(List<RegistrationDto> students)
        {
            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("Students");

            // ===== TITLE =====
            ws.Range(1, 1, 1, 10).Merge();
            ws.Cell(1, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(1, 1).Style.Font.Bold = true;
            ws.Cell(1, 1).Style.Font.FontSize = 20;
            ws.Cell(1, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(2, 1, 2, 10).Merge();
            ws.Cell(2, 1).Value = ReportHeaderContext.Address;
            ws.Cell(2, 1).Style.Font.Bold = true;
            ws.Cell(2, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            // ===== HEADERS =====
            int headerRow = 3;

            ws.Cell(headerRow, 1).Value = "Sr.No.";
            ws.Cell(headerRow, 2).Value = "Reg. No.";
            ws.Cell(headerRow, 3).Value = "Student Name";
            ws.Cell(headerRow, 4).Value = "Father Name";
            ws.Cell(headerRow, 5).Value = "Mobile No.";
            ws.Cell(headerRow, 6).Value = "Gender";
            ws.Cell(headerRow, 7).Value = "Class";
            ws.Cell(headerRow, 8).Value = "DOB";
            ws.Cell(headerRow, 9).Value = "App. Date";
            ws.Cell(headerRow, 10).Value = "Fee";

            ws.Range(headerRow, 1, headerRow, 10).Style.Font.Bold = true;
            ws.Range(headerRow, 1, headerRow, 10).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left; // headers 2-9 center

            // ===== DATA =====
            int row = headerRow + 1;
            int srNo = 1;
            decimal totalFee = 0;

            foreach (var s in students)
            {
                ws.Cell(row, 1).Value = srNo++; // Sr.No left
                ws.Cell(row, 2).Value = s.RegistrationNo;
                ws.Cell(row, 3).Value = s.StudentName;
                ws.Cell(row, 4).Value = s.FatherName;
                ws.Cell(row, 5).Value = s.FatherContactNo;
                ws.Cell(row, 6).Value = s.Gender;
                ws.Cell(row, 7).Value = s.ClassName;
                ws.Cell(row, 8).Value = s.DateOfBirth;
                ws.Cell(row, 9).Value = s.AppliedDate;
                ws.Cell(row, 10).Value = s.RegistrationFee;

                // Alignments
                ws.Cell(row, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left; // Sr.No
                ws.Range(row, 1, row, 10).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left; // 2-9 center
                ws.Cell(row, 10).Style.NumberFormat.Format = "0.00";

                totalFee += s.RegistrationFee ?? 0;
                row++;
            }

            // ===== TOTAL ROW =====
            ws.Range(row, 1, row, 9).Merge();
            ws.Cell(row, 1).Value = "Total Amount";
            ws.Cell(row, 1).Style.Font.Bold = true;
            ws.Cell(row, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;

            ws.Cell(row, 10).Value = totalFee;
            ws.Cell(row, 10).Style.Font.Bold = true;
            ws.Cell(row, 10).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
            ws.Cell(row, 10).Style.NumberFormat.Format = "0.00";

            // ===== FORMATTING =====
            ws.Column(8).Style.DateFormat.Format = "dd-MM-yyyy";
            ws.Column(9).Style.DateFormat.Format = "dd-MM-yyyy";

            ws.Columns().AdjustToContents();
            ws.RangeUsed().Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            ws.RangeUsed().Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            // ===== EXPORT =====
            using var stream = new MemoryStream();
            workbook.SaveAs(stream);
            return stream.ToArray();
        }
        public async Task<byte[]> GenerateStudentEnquerySummaryData(List<EnquirySummaryTableResponse> students)
        {
            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("Students");

            int totalColumns = 5;
            ws.Range(1, 1, 1, totalColumns).Merge();
            ws.Cell(1, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(1, 1).Style.Font.Bold = true;
            ws.Cell(1, 1).Style.Font.FontSize = 20;
            ws.Cell(1, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(2, 1, 2, totalColumns).Merge();
            ws.Cell(2, 1).Value = ReportHeaderContext.Address;
            ws.Cell(2, 1).Style.Font.Bold = true;
            ws.Cell(2, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            int headerRow = 3;
            ws.Cell(headerRow, 1).Value = "Sr.No.";
            ws.Cell(headerRow, 2).Value = "Class.";
            ws.Cell(headerRow, 3).Value = "No. Of Enquiry";
            ws.Cell(headerRow, 4).Value = "Convert Enq to Reg";
            ws.Cell(headerRow, 5).Value = "Convert Reg to Adm.";

            ws.Range(headerRow, 1, headerRow, totalColumns).Style.Font.Bold = true;
            ws.Range(headerRow, 1, headerRow, totalColumns).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            int row = headerRow + 1;
            int srNo = 1;

            foreach (var s in students)
            {
                ws.Cell(row, 1).Value = srNo++;
                ws.Cell(row, 2).Value = s.Class;
                ws.Cell(row, 3).Value = s.NoOfEnquiry;
                ws.Cell(row, 4).Value = s.ConvertEnqToReg;
                ws.Cell(row, 5).Value = s.ConvertRegToAdm;

                ws.Range(row, 1, row, totalColumns).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                row++;
            }
            ws.Columns(1, totalColumns).AdjustToContents();

            ws.Range(1, 1, row - 1, totalColumns).Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            ws.Range(1, 1, row - 1, totalColumns).Style.Border.InsideBorder = XLBorderStyleValues.Thin;
            using var stream = new MemoryStream();
            workbook.SaveAs(stream);
            return stream.ToArray();
        }
        public async Task<byte[]> GenerateStudentEnqueryListExcelData(List<EnquiryListResponseDto> students)
        {
            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("Students");
            ws.Range(1, 1, 1, 23).Merge();
            ws.Cell(1, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(1, 1).Style.Font.Bold = true;
            ws.Cell(1, 1).Style.Font.FontSize = 20;
            ws.Cell(1, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(2, 1, 2, 23).Merge();
            ws.Cell(2, 1).Value = ReportHeaderContext.Address;
            ws.Cell(2, 1).Style.Font.Bold = true;
            ws.Cell(2, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            int headerRow = 3;
            ws.Cell(headerRow, 1).Value = "Sr.No.";
            ws.Cell(headerRow, 2).Value = "Enquiry No.";
            ws.Cell(headerRow, 3).Value = "Student Name";
            ws.Cell(headerRow, 4).Value = "Gender";
            ws.Cell(headerRow, 5).Value = "Date Of Birth.";
            ws.Cell(headerRow, 6).Value = "Class Name";
            ws.Cell(headerRow, 7).Value = "Father Name";
            ws.Cell(headerRow, 8).Value = "Mother Name";
            ws.Cell(headerRow, 9).Value = "Email";
            ws.Cell(headerRow, 10).Value = "Mobile No";
            ws.Cell(headerRow, 11).Value = "Contact No.";
            ws.Cell(headerRow, 12).Value = "Address.";
            ws.Cell(headerRow, 13).Value = "Source Of Enquiry";
            ws.Cell(headerRow, 14).Value = "Remarks";
            ws.Cell(headerRow, 15).Value = "Enquiry Status.";
            ws.Cell(headerRow, 16).Value = "Enquiry Date";
            ws.Cell(headerRow, 17).Value = "Followup Status";
            ws.Cell(headerRow, 18).Value = "Next Followup Date";
            ws.Cell(headerRow, 19).Value = "FollowUp Remark";
            ws.Cell(headerRow, 20).Value = "Enquiry Convert to Reg";
            ws.Cell(headerRow, 21).Value = "Registration Date";
            ws.Cell(headerRow, 22).Value = "Converted Reg to Adm.";
            ws.Cell(headerRow, 23).Value = "Admission Date";
            ws.Range(headerRow, 1, headerRow, 10).Style.Font.Bold = true;
            ws.Range(headerRow, 1, headerRow, 10).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left; // headers 2-9 center
            int row = headerRow + 1;
            int srNo = 1;
            foreach (var s in students)
            {
                ws.Cell(row, 1).Value = srNo++; // Sr.No left
                ws.Cell(row, 2).Value = s.EnquiryNo;
                ws.Cell(row, 3).Value = s.StudentFirstName;
                ws.Cell(row, 4).Value = s.Gender;
                ws.Cell(row, 5).Value = s.DateOfBirth;
                ws.Cell(row, 6).Value = s.ClassName;
                ws.Cell(row, 7).Value = s.FatherName;
                ws.Cell(row, 8).Value = s.MotherName;
                ws.Cell(row, 9).Value = s.Email;
                ws.Cell(row, 10).Value = s.MobileNo;
                ws.Cell(row, 11).Value = s.ContactNo; // Sr.No left
                ws.Cell(row, 12).Value = s.Address;
                ws.Cell(row, 13).Value = s.SourceOfEnquiry;
                ws.Cell(row, 14).Value = s.Remarks;
                ws.Cell(row, 15).Value = s.EnquiryDate;
                ws.Cell(row, 16).Value = s.EnquiryStatus;
                ws.Cell(row, 17).Value = s.NextFollowupDate;
                ws.Cell(row, 18).Value = s.DateOfBirth;
                ws.Cell(row, 19).Value = s.FollowUpRemark;
                ws.Cell(row, 20).Value = s.EnquiryConverttoReg;
                ws.Cell(row, 21).Value = s.RegistrationDate;
                ws.Cell(row, 22).Value = s.ConvertedRegtoAdm;
                ws.Cell(row, 23).Value = s.AdmissionDate;
                // Alignments
                ws.Cell(row, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left; // Sr.No
                ws.Range(row, 1, row, 10).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left; // 2-9 center
                ws.Cell(row, 10).Style.NumberFormat.Format = "0.00";
                //totalFee += s.RegistrationFee ?? 0;
                row++;
            }

            ws.Cell(row, 23).Style.Font.Bold = true;
            ws.Cell(row, 23).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
            ws.Cell(row, 23).Style.NumberFormat.Format = "0.00";
            ws.Columns().AdjustToContents();
            ws.RangeUsed().Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            ws.RangeUsed().Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            // ===== EXPORT =====
            using var stream = new MemoryStream();
            workbook.SaveAs(stream);
            return stream.ToArray();
        }
        public async Task<byte[]> GenerateStudentMapTransportListExcelData(List<TransportStudentDataModel> students)
        {
            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("Students");
            ws.Range(1, 1, 1, 16).Merge();
            ws.Cell(1, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(1, 1).Style.Font.Bold = true;
            ws.Cell(1, 1).Style.Font.FontSize = 20;
            ws.Cell(1, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(2, 1, 2, 16).Merge();
            ws.Cell(2, 1).Value = ReportHeaderContext.Address;
            ws.Cell(2, 1).Style.Font.Bold = true;
            ws.Cell(2, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Range(3, 1, 3, 16).Merge();
            ws.Cell(3, 1).Value = "Student Transport List : 2025-2026";
            ws.Cell(3, 1).Style.Font.Bold = true;
            ws.Cell(3, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            int headerRow = 4;
            ws.Cell(headerRow, 1).Value = "Sr.No.";
            ws.Cell(headerRow, 2).Value = "Student No.";
            ws.Cell(headerRow, 3).Value = "Student Name";
            ws.Cell(headerRow, 4).Value = "Gender";
            ws.Cell(headerRow, 5).Value = "Class Section";
            ws.Cell(headerRow, 6).Value = "Father Name";
            ws.Cell(headerRow, 7).Value = "Mobile No.";
            ws.Cell(headerRow, 8).Value = "Mobile No1";
            ws.Cell(headerRow, 9).Value = "Father No";
            ws.Cell(headerRow, 10).Value = "Mother No";
            ws.Cell(headerRow, 11).Value = "Distance Name";
            ws.Cell(headerRow, 12).Value = "Transport Fee";
            ws.Cell(headerRow, 13).Value = "Pickup Route Name";
            ws.Cell(headerRow, 14).Value = "Transport Type";
            ws.Cell(headerRow, 15).Value = "Transport Applied Form";
            ws.Cell(headerRow, 16).Value = "Address";
            ws.Range(headerRow, 1, headerRow, 16).Style.Font.Bold = true;
            ws.Range(headerRow, 1, headerRow, 10).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
            int row = headerRow + 1;
            int srNo = 1;
            foreach (var s in students)
            {
                ws.Cell(row, 1).Value = srNo++;
                ws.Cell(row, 2).Value = s.StudentNo;
                ws.Cell(row, 3).Value = s.StudentName;
                ws.Cell(row, 4).Value = s.Gender;
                ws.Cell(row, 5).Value = s.ClassSection;
                ws.Cell(row, 6).Value = s.FatherName;
                ws.Cell(row, 7).Value = s.SMSMobileNo;
                ws.Cell(row, 8).Value = s.SMSMobileNo;
                ws.Cell(row, 9).Value = s.FatherContactNo;
                ws.Cell(row, 10).Value = s.MotherContactNo;
                ws.Cell(row, 11).Value = s.DistanceName;
                ws.Cell(row, 12).Value = s.Amount;
                ws.Cell(row, 13).Value = s.RouteName;
                ws.Cell(row, 14).Value = s.TptStatus;
                ws.Cell(row, 15).Value = s.TransportAppliedFrom;
                ws.Cell(row, 16).Value = s.CurrentAddress;
                // Alignments
                ws.Cell(row, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Range(row, 1, row, 10).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(row, 10).Style.NumberFormat.Format = "0.00";
                row++;
            }

            ws.Cell(row, 16).Style.Font.Bold = true;
            ws.Cell(row, 16).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
            ws.Cell(row, 16).Style.NumberFormat.Format = "0.00";
            ws.Columns().AdjustToContents();
            ws.RangeUsed().Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            ws.RangeUsed().Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            // ===== EXPORT =====
            using var stream = new MemoryStream();
            workbook.SaveAs(stream);
            return stream.ToArray();
        }
        public async Task<byte[]> GenerateStudentConcessionListExcelData(List<StudentWithConcessionDto> students)
        {
            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("Students");
            ws.Range(1, 1, 1, 11).Merge();
            ws.Cell(1, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(1, 1).Style.Font.Bold = true;
            ws.Cell(1, 1).Style.Font.FontSize = 20;
            ws.Cell(1, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(2, 1, 2, 11).Merge();
            ws.Cell(2, 1).Value = ReportHeaderContext.Address;
            ws.Cell(2, 1).Style.Font.Bold = true;
            ws.Cell(2, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            int headerRow = 3;
            ws.Cell(headerRow, 1).Value = "Sr.No.";
            ws.Cell(headerRow, 2).Value = "Student No.";
            ws.Cell(headerRow, 3).Value = "Student Name";
            ws.Cell(headerRow, 4).Value = "ClassSection";
            ws.Cell(headerRow, 5).Value = "MotherName";
            ws.Cell(headerRow, 6).Value = "Father Name";
            ws.Cell(headerRow, 7).Value = "Contact No";
            ws.Cell(headerRow, 8).Value = "Concession";
            ws.Cell(headerRow, 9).Value = "Valid From";
            ws.Cell(headerRow, 10).Value = "Valid Upto";
            ws.Cell(headerRow, 11).Value = "Remarks";
            ws.Range(headerRow, 1, headerRow, 11).Style.Font.Bold = true;
            ws.Range(headerRow, 1, headerRow, 11).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
            int row = headerRow + 1;
            int srNo = 1;
            foreach (var s in students)
            {
                ws.Cell(row, 1).Value = srNo++;
                ws.Cell(row, 2).Value = s.ControlNo;
                ws.Cell(row, 3).Value = s.StudentName;
                ws.Cell(row, 4).Value = s.ClassSection;
                ws.Cell(row, 5).Value = s.MotherName;
                ws.Cell(row, 6).Value = s.FatherName;
                ws.Cell(row, 7).Value = s.SMSMobileNo;
                ws.Cell(row, 8).Value = s.Concession;
                ws.Cell(row, 9).Value = s.ValidFrom;
                ws.Cell(row, 10).Value = s.ValidUpto;
                ws.Cell(row, 11).Value = s.Remarks;
                // Alignments
                ws.Cell(row, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Range(row, 1, row, 10).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(row, 10).Style.NumberFormat.Format = "0.00";
                row++;
            }

            ws.Cell(row, 11).Style.Font.Bold = true;
            ws.Cell(row, 11).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
            ws.Cell(row, 11).Style.NumberFormat.Format = "0.00";
            ws.Columns().AdjustToContents();
            ws.RangeUsed().Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            ws.RangeUsed().Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            // ===== EXPORT =====
            using var stream = new MemoryStream();
            workbook.SaveAs(stream);
            return stream.ToArray();
        }
        public Task<byte[]> GenerateStudentExcel(List<RegistrationDto> students)
        {
            throw new NotImplementedException();
        }
        public async Task<byte[]> GenerateAdmissionSlip(List<StudentListResponse> model)
        {
            QuestPDF.Settings.License = LicenseType.Community;

            var document = new AdmissionSlipDocument(model);
            return document.GeneratePdf();
        }
        public async Task<byte[]> ExportStudentPeriodType(List<IMSWFTPeriodType> model)
        {
            using (var workbook = new XLWorkbook())
            {
                var worksheet = workbook.Worksheets.Add("Student Report");

                int row = 1;

                // ===== HEADER =====
                worksheet.Range("A1:F1").Merge();
                worksheet.Cell("A1").Value = ReportHeaderContext.SchoolName;
                worksheet.Cell("A1").Style.Font.Bold = true;
                worksheet.Cell("A1").Style.Font.FontSize = 16;
                worksheet.Cell("A1").Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                worksheet.Range("A2:F2").Merge();
                worksheet.Cell("A2").Style.Font.Bold = true;
                worksheet.Cell("A2").Value = "Kotla Chail Road Kandaghat, Himachal Pradesh, 173215";
                worksheet.Cell("A2").Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                worksheet.Range("A3:F3").Merge();
                worksheet.Cell("A3").Style.Font.Bold = true;
                worksheet.Cell("A3").Value = "www.dwpschail.com";
                worksheet.Cell("A3").Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                worksheet.Range("A4:F4").Merge();
                worksheet.Cell("A4").Value = "Student With FeePeriod Type List : 2026-2027";
                worksheet.Cell("A4").Style.Font.Bold = true;
                worksheet.Cell("A4").Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                row = 6;

                // ===== TABLE HEADER =====
                var headers = new[]
                {
                "Sr No","Roll No","Student No","Student Name","Class-Section","Period Type"
                };

                for (int i = 0; i < headers.Length; i++)
                {
                    var cell = worksheet.Cell(row, i + 1);
                    cell.Value = headers[i];
                    cell.Style.Font.Bold = true;
                    cell.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                    cell.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                }

                row++;

                // ===== DATA =====
                int srNo = 1;

                foreach (var item in model)
                {
                    worksheet.Cell(row, 1).Value = srNo++;
                    worksheet.Cell(row, 2).Value = item.RollNo;
                    worksheet.Cell(row, 3).Value = item.StudentNo;
                    worksheet.Cell(row, 4).Value = item.StudentName;
                    worksheet.Cell(row, 5).Value = item.ClassSection;
                    worksheet.Cell(row, 6).Value = item.PeriodType;

                    for (int col = 1; col <= 6; col++)
                    {
                        var cell = worksheet.Cell(row, col);
                        cell.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                    }

                    row++;
                }

                // ===== ALIGNMENT =====
                worksheet.Column(1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                worksheet.Column(2).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                worksheet.Column(3).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                worksheet.Column(6).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                worksheet.Columns().AdjustToContents();

                using (var stream = new MemoryStream())
                {
                    workbook.SaveAs(stream);
                    return stream.ToArray();
                }
            }
        }
        public async Task<byte[]> ExportStudentReport(List<StudentListResponse> model)
        {
            using (var workbook = new XLWorkbook())
            {
                var worksheet = workbook.Worksheets.Add("Student Report");

                int row = 1;

                // ===== HEADER =====
                worksheet.Range("A1:K1").Merge();
                worksheet.Cell("A1").Value = ReportHeaderContext.SchoolName;
                worksheet.Cell("A1").Style.Font.Bold = true;
                worksheet.Cell("A1").Style.Font.FontSize = 16;
                worksheet.Cell("A1").Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                worksheet.Range("A2:K2").Merge();
                worksheet.Cell("A2").Value = "Address : Bethesda Christian Academy, Chattarpur";
                worksheet.Cell("A2").Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                worksheet.Range("A3:K3").Merge();
                worksheet.Cell("A3").Value = "Website : http://www.bethesdachristianacademy.in/";
                worksheet.Cell("A3").Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                worksheet.Range("A4:K4").Merge();
                worksheet.Cell("A4").Value = "Student Report : 2025-2026";
                worksheet.Cell("A4").Style.Font.Bold = true;
                worksheet.Cell("A4").Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                row = 6;

                // ===== TABLE HEADER =====
                var headers = new[]
                {
                "Roll No","Admission No","Student Name","Gender","DateOfBirth",
                "ClassSection","SMSMobileNo","FatherName","MotherName",
                "DistanceName","AdmissionDate"
            };

                for (int i = 0; i < headers.Length; i++)
                {
                    worksheet.Cell(row, i + 1).Value = headers[i];
                    worksheet.Cell(row, i + 1).Style.Font.Bold = true;
                    worksheet.Cell(row, i + 1).Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                }

                row++;

                // ===== DATA =====
                foreach (var item in model)
                {
                    worksheet.Cell(row, 1).Value = item.RollNo;
                    worksheet.Cell(row, 2).Value = item.AdmissionNo;
                    worksheet.Cell(row, 3).Value = item.StudentName;
                    worksheet.Cell(row, 4).Value = item.Gender;
                    worksheet.Cell(row, 5).Value = item.DateOfBirth;
                    worksheet.Cell(row, 6).Value = item.ClassSection;
                    worksheet.Cell(row, 7).Value = item.SMSMobileNo;
                    worksheet.Cell(row, 8).Value = item.FatherName;
                    worksheet.Cell(row, 9).Value = item.MotherName;
                    worksheet.Cell(row, 10).Value = item.DistanceName;
                    worksheet.Cell(row, 11).Value = item.AdmissionDate;

                    for (int col = 1; col <= 11; col++)
                    {
                        worksheet.Cell(row, col).Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                    }

                    row++;
                }

                worksheet.Columns().AdjustToContents();

                using (var stream = new MemoryStream())
                {
                    workbook.SaveAs(stream);
                    return stream.ToArray();
                }
            }
        }
        public async Task<byte[]> GenerateRegForms(List<StudentListResponse> model)
        {
            QuestPDF.Settings.License = LicenseType.Community;

            var document = new RegistrationFormDocument(model);
            return document.GeneratePdf();
        }
        public async Task<byte[]> BonafideCertificate(StudentListResponse model)
        {
            QuestPDF.Settings.License = LicenseType.Community;

            var document = new BonafideCertificateDocument(model);
            return document.GeneratePdf();
        }
        public async Task<byte[]> ExportStudentToExcel(List<StudentListResponse> model)
        {
            using (var workbook = new XLWorkbook())
            {
                var worksheet = workbook.Worksheets.Add("Student Report");

                int row = 1;

                // ===== HEADER =====
                worksheet.Range("A1:K1").Merge();
                worksheet.Cell("A1").Value = ReportHeaderContext.SchoolName;
                worksheet.Cell("A1").Style.Font.Bold = true;
                worksheet.Cell("A1").Style.Font.FontSize = 16;
                worksheet.Cell("A1").Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                worksheet.Range("A2:K2").Merge();
                worksheet.Cell("A2").Value = "Registration Fee Report From (02-07-2025 To 03-03-2026)";
                worksheet.Cell("A2").Style.Font.Bold = true;
                worksheet.Cell("A2").Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                row = 4;

                // ===== TABLE HEADER =====
                var headers = new[]
                {
                "Registration No","Name","Class",
                "Amount","ReceiptDate","PaymentMode"
            };

                for (int i = 0; i < headers.Length; i++)
                {
                    worksheet.Cell(row, i + 1).Value = headers[i];
                    worksheet.Cell(row, i + 1).Style.Font.Bold = true;
                    worksheet.Cell(row, i + 1).Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                }

                row++;

                // ===== DATA =====
                foreach (var item in model)
                {
                    worksheet.Cell(row, 1).Value = item.RollNo;
                    worksheet.Cell(row, 2).Value = item.AdmissionNo;
                    worksheet.Cell(row, 3).Value = item.StudentName;
                    worksheet.Cell(row, 4).Value = item.Gender;
                    worksheet.Cell(row, 5).Value = item.DateOfBirth;
                    worksheet.Cell(row, 6).Value = item.ClassSection;

                    for (int col = 1; col <= 6; col++)
                    {
                        worksheet.Cell(row, col).Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                    }

                    row++;
                }

                worksheet.Columns().AdjustToContents();

                using (var stream = new MemoryStream())
                {
                    workbook.SaveAs(stream);
                    return stream.ToArray();
                }
            }
        }
        public async Task<byte[]> GenerateStudentNotPromotedlistData(List<StudentNotPromotedModel> students)
        {
            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("StudentNotPromoted");
            ws.Range(1, 1, 1, 7).Merge();
            ws.Cell(1, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(1, 1).Style.Font.Bold = true;
            ws.Cell(1, 1).Style.Font.FontSize = 20;
            ws.Cell(1, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(2, 1, 2, 7).Merge();
            ws.Cell(2, 1).Value = "Not Promotion List Of Students";
            ws.Cell(2, 1).Style.Font.Bold = true;
            ws.Cell(2, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Range(3, 1, 3, 7).Merge();
            ws.Cell(3, 1).Value = "Session 2025-2026";
            ws.Cell(3, 1).Style.Font.Bold = true;
            ws.Cell(3, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Range(4, 1, 4, 7).Merge();
            ws.Cell(4, 1).Value = $"{DateTime.Now:dd-MM-yyyy hh:mm tt}";
            ws.Cell(4, 1).Style.Font.Bold = true;
            ws.Cell(4, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
            int headerRow = 5;
            ws.Cell(headerRow, 1).Value = "Sl.No.";
            ws.Cell(headerRow, 2).Value = "Admission No.";
            ws.Cell(headerRow, 3).Value = "Student Name";
            ws.Cell(headerRow, 4).Value = "Class Section";
            ws.Cell(headerRow, 5).Value = "EWS";
            ws.Cell(headerRow, 6).Value = "Due";
            ws.Cell(headerRow, 7).Value = "Active";
            ws.Range(headerRow, 1, headerRow, 7).Style.Font.Bold = true;
            ws.Range(headerRow, 1, headerRow, 2).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Range(headerRow, 3, headerRow, 4).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
            ws.Range(headerRow, 5, headerRow, 7).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            int row = headerRow + 1;
            foreach (var s in students)
            {
                ws.Cell(row, 1).Value = s.SlNo;
                ws.Cell(row, 2).Value = s.AdmissionNo;
                ws.Cell(row, 3).Value = s.StudentName;
                ws.Cell(row, 4).Value = s.ClassSection;
                ws.Cell(row, 5).Value = s.EWS;
                ws.Cell(row, 6).Value = s.Due;
                ws.Cell(row, 7).Value = s.Active;
                ws.Cell(row, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
                ws.Cell(row, 2).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Range(row, 3, row, 4).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(row, 5).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(row, 6).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
                ws.Cell(row, 7).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;

                row++;
            }

            ws.Cell(row, 23).Style.Font.Bold = true;
            ws.Cell(row, 23).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
            ws.Cell(row, 23).Style.NumberFormat.Format = "0.00";
            ws.Columns().AdjustToContents();
            ws.RangeUsed().Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            ws.RangeUsed().Style.Border.InsideBorder = XLBorderStyleValues.Thin;
            using var stream = new MemoryStream();
            workbook.SaveAs(stream);
            return stream.ToArray();
        }
        public async Task<byte[]> GenerateStudentNotPromotedListPdf(List<StudentNotPromotedModel> students)
        {
            QuestPDF.Settings.License = LicenseType.Community;
            var document = new StudentNotPromotedPdfDocument(students);
            return document.GeneratePdf();
        }
        public async Task<byte[]> GenerateViewStudentListExcelData(List<ViewStudentModal> students)
        {

            using var workbook = new XLWorkbook();

            var ws = workbook.AddWorksheet("Student");

            ws.Range(1, 1, 1, 12).Merge();

            ws.Cell(1, 1).Value = ReportHeaderContext.SchoolName;

            ws.Cell(1, 1).Style.Font.Bold = true;

            ws.Cell(1, 1).Style.Font.FontSize = 20;

            ws.Cell(1, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(2, 1, 2, 12).Merge();

            ws.Cell(2, 1).Value = ReportHeaderContext.Address;

            ws.Cell(2, 1).Style.Font.Bold = true;

            ws.Cell(2, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            ws.Range(3, 1, 3, 12).Merge();

            ws.Cell(3, 1).Value = "Student Report : 2026-2027";

            ws.Cell(3, 1).Style.Font.Bold = true;

            ws.Cell(3, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            int headerRow = 4;

            ws.Cell(headerRow, 1).Value = "Sr.No.";

            ws.Cell(headerRow, 2).Value = "Roll.No.";

            ws.Cell(headerRow, 3).Value = "Admission No.";

            ws.Cell(headerRow, 4).Value = "Student Name";

            ws.Cell(headerRow, 5).Value = "Gender";

            ws.Cell(headerRow, 6).Value = "DateOfBirth";

            ws.Cell(headerRow, 7).Value = "ClassSection";

            ws.Cell(headerRow, 8).Value = "SMSMobileNo";

            ws.Cell(headerRow, 9).Value = "FatherName";

            ws.Cell(headerRow, 10).Value = "MotherName";

            ws.Cell(headerRow, 11).Value = "DistanceName";

            ws.Cell(headerRow, 12).Value = "AdmissionDate";

            ws.Range(headerRow, 1, headerRow, 12).Style.Font.Bold = true;

            ws.Range(headerRow, 1, headerRow, 12).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            int row = headerRow + 1;

            int srNo = 1;

            foreach (var s in students)

            {

                ws.Cell(row, 1).Value = srNo++;

                ws.Cell(row, 2).Value = s.RollNo;

                ws.Cell(row, 3).Value = s.AdmissionNo;

                ws.Cell(row, 4).Value = s.StudentName;

                ws.Cell(row, 5).Value = s.Gender;

                ws.Cell(row, 6).Value = Convert.ToString(s.DateOfBirth);


                ws.Cell(row, 7).Value = s.ClassSection;

                ws.Cell(row, 8).Value = s.SMSMobileNo;

                ws.Cell(row, 9).Value = s.FatherName;

                ws.Cell(row, 10).Value = s.MotherName;

                ws.Cell(row, 11).Value = s.DistanceName;

                ws.Cell(row, 12).Value = Convert.ToString(s.AdmissionDate);

                ws.Range(row, 1, row, 2).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;

                ws.Cell(row, 3).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                ws.Cell(row, 6).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                ws.Cell(row, 8).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;

                ws.Cell(row, 12).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;

                row++;

            }

            ws.Cell(row, 12).Style.Font.Bold = true;

            ws.Cell(row, 12).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;

            ws.Columns().AdjustToContents();

            ws.RangeUsed().Style.Border.OutsideBorder = XLBorderStyleValues.Thin;

            ws.RangeUsed().Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            using var stream = new MemoryStream();

            workbook.SaveAs(stream);

            return stream.ToArray();

        }
        public async Task<byte[]> GenerateStudentInvoicePrintPdf(List<InvoiceDetailsResponse> students)
        {
            QuestPDF.Settings.License = LicenseType.Community;
            var document = new FeeChallanPdfDocument(students);
            return document.GeneratePdf();
        }
        public async Task<byte[]> GenerateAllStudentInvoicePrintPdf(List<StudentDuesModel> students)
        {
            QuestPDF.Settings.License = LicenseType.Community;

            var document = new AllStudentPdfChallanDuesDocument(students);

            return document.GeneratePdf();
        }
        public async Task<byte[]> GenerateAllStudentDuesChallanExcelData(List<StudentDuesModel> students)
        {

            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("ChallanDuesReports");
            ws.Range(1, 1, 1, 12).Merge();
            ws.Cell(1, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(1, 1).Style.Font.Bold = true;
            ws.Cell(1, 1).Style.Font.FontSize = 20;
            ws.Cell(1, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Range(2, 1, 2, 12).Merge();
            ws.Cell(2, 1).Value = ReportHeaderContext.Address;
            ws.Cell(2, 1).Style.Font.Bold = true;
            ws.Cell(2, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Range(3, 1, 3, 12).Merge();

            ws.Cell(3, 1).Value = "Fee Due Report";

            ws.Cell(3, 1).Style.Font.Bold = true;

            ws.Cell(3, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            int headerRow = 4;

            ws.Cell(headerRow, 1).Value = "Sr.No.";
            ws.Cell(headerRow, 2).Value = "Student.No.";
            ws.Cell(headerRow, 3).Value = "Student Name";
            ws.Cell(headerRow, 4).Value = "Father Name";
            ws.Cell(headerRow, 5).Value = "Address";
            ws.Cell(headerRow, 6).Value = "Class-Section";
            ws.Cell(headerRow, 7).Value = "Category";
            ws.Cell(headerRow, 8).Value = "Mobile No.";
            ws.Cell(headerRow, 9).Value = "Contact Email";
            ws.Cell(headerRow, 10).Value = "Due Amount";
            ws.Cell(headerRow, 11).Value = "CommentText";

            ws.Range(headerRow, 1, headerRow, 11).Style.Font.Bold = true;
            ws.Cell(headerRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
            ws.Cell(headerRow, 2).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Range(headerRow, 3, headerRow, 6).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
            ws.Range(headerRow, 7, headerRow, 8).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Cell(headerRow, 9).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
            ws.Cell(headerRow, 10).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
            ws.Cell(headerRow, 11).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
            int row = headerRow + 1;

            int srNo = 1;

            foreach (var s in students)

            {

                ws.Cell(row, 1).Value = srNo++;
                ws.Cell(row, 2).Value = s.ControlNo;
                ws.Cell(row, 3).Value = s.StudentName;
                ws.Cell(row, 4).Value = s.FatherName;
                ws.Cell(row, 5).Value = s.CurrentAddress;
                ws.Cell(row, 6).Value = s.ClassSection;
                ws.Cell(row, 7).Value = s.Category;
                ws.Cell(row, 8).Value = s.SMSMobileNo;
                ws.Cell(row, 9).Value = s.FatherEMail;
                ws.Cell(row, 10).Value = s.Amount;
                ws.Cell(row, 11).Value = s.CommentText;
                ws.Cell(row, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
                ws.Cell(row, 2).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Range(row, 3, row, 6).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Range(row, 7, row, 8).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(row, 9).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(row, 10).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
                ws.Cell(row, 11).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;

                row++;

            }

            ws.Cell(row, 11).Style.Font.Bold = true;

            ws.Cell(row, 11).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;

            ws.Columns().AdjustToContents();

            ws.RangeUsed().Style.Border.OutsideBorder = XLBorderStyleValues.Thin;

            ws.RangeUsed().Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            using var stream = new MemoryStream();

            workbook.SaveAs(stream);

            return stream.ToArray();

        }
        public async Task<byte[]> GenerateRegistrationReceiptExcel(List<RegistrationReceiptResponse> receipts)
        {
            using var workbook = new XLWorkbook();

            var ws = workbook.AddWorksheet("Registration Fee Report");
            ws.Range(1, 1, 1, 7).Merge();
            ws.Cell(1, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(1, 1).Style.Font.Bold = true;
            ws.Cell(1, 1).Style.Font.FontSize = 20;
            ws.Cell(1, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Range(2, 1, 2, 7).Merge();
            ws.Cell(2, 1).Value = "Registration Fee Report";
            ws.Cell(2, 1).Style.Font.Bold = true;
            ws.Cell(2, 1).Style.Font.FontSize = 14;
            ws.Cell(2, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Range(3, 1, 3, 7).Merge();

            ws.Cell(3, 1).Value = "Registration Fee Receipt";

            ws.Cell(3, 1).Style.Font.Bold = true;
            ws.Cell(3, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Range(4, 1, 4, 7).Merge();
            ws.Cell(4, 1).Value = $"Print Date : {DateTime.Now:dd-MM-yyyy hh:mm tt}";

            ws.Cell(4, 1).Style.Font.Bold = true;
            ws.Cell(4, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
            int headerRow = 5;

            ws.Cell(headerRow, 1).Value = "Sr.";
            ws.Cell(headerRow, 2).Value = "Reg. No.";
            ws.Cell(headerRow, 3).Value = "Student Name";
            ws.Cell(headerRow, 4).Value = "Class";
            ws.Cell(headerRow, 5).Value = "Amount";
            ws.Cell(headerRow, 6).Value = "Receipt Date";
            ws.Cell(headerRow, 7).Value = "Payment Mode";

            var headerRange = ws.Range(headerRow, 1, headerRow, 7);

            headerRange.Style.Font.Bold = true;
            headerRange.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
            headerRange.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            int row = headerRow + 1;
            int srNo = 1;
            foreach (var item in receipts)
            {
                ws.Cell(row, 1).Value = srNo++;
                ws.Cell(row, 2).Value = item.RegistrationNo ?? "";
                ws.Cell(row, 3).Value = item.StudentName ?? "";
                ws.Cell(row, 4).Value = item.ClassName ?? "";
                ws.Cell(row, 5).Value = item.Amount;
                if (DateTime.TryParse(item.ReceiptDate, out DateTime receiptDate))
                {
                    ws.Cell(row, 6).Value = receiptDate;
                    ws.Cell(row, 6).Style.DateFormat.Format = "dd-MMM-yy";
                }
                else
                {
                    ws.Cell(row, 6).Value = item.ReceiptDate ?? "";
                }

                ws.Cell(row, 7).Value = item.PaymentMode ?? "";
                ws.Cell(row, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                ws.Cell(row, 2).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                ws.Cell(row, 3).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;

                ws.Cell(row, 4).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                ws.Cell(row, 5).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;

                ws.Cell(row, 6).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                ws.Cell(row, 7).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(row, 5).Style.NumberFormat.Format = "0.00";

                row++;
            }
            var usedRange = ws.RangeUsed();
            if (usedRange != null)
            {
                usedRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;

                usedRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
            }
            ws.Column(1).Width = 8;
            ws.Column(2).Width = 15;
            ws.Column(3).Width = 28;
            ws.Column(4).Width = 15;
            ws.Column(5).Width = 14;
            ws.Column(6).Width = 18;
            ws.Column(7).Width = 18;
            ws.Rows().AdjustToContents();
            ws.PageSetup.PageOrientation = XLPageOrientation.Landscape;
            ws.PageSetup.PaperSize = XLPaperSize.A4Paper;
            ws.PageSetup.Margins.Top = 0.5;
            ws.PageSetup.Margins.Bottom = 0.5;
            ws.PageSetup.Margins.Left = 0.3;
            ws.PageSetup.Margins.Right = 0.3;

            using var stream = new MemoryStream();

            workbook.SaveAs(stream);

            return stream.ToArray();
        }
        public async Task<byte[]> GenerateStudentReceiptToPdfData(List<RegistrationReceiptResponse> students)
        {
            QuestPDF.Settings.License = LicenseType.Community;

            var document = new RegistrationReceiptPdfDocument(students);

            return document.GeneratePdf();
        }
        public async Task<byte[]> GeneratePublishingListExcel(List<PublishingListResponse> publishingList)
        {
            using var workbook = new XLWorkbook();

            var ws = workbook.AddWorksheet("Publishing List");

            const int totalColumns = 11;

            // =========================================================
            // SCHOOL NAME
            // =========================================================

            ws.Range(1, 1, 1, totalColumns).Merge();

            ws.Cell(1, 1).Value = ReportHeaderContext.SchoolName;

            ws.Cell(1, 1).Style.Font.Bold = true;
            ws.Cell(1, 1).Style.Font.FontSize = 20;
            ws.Cell(1, 1).Style.Alignment.Horizontal =
                XLAlignmentHorizontalValues.Center;
            ws.Cell(1, 1).Style.Alignment.Vertical =
                XLAlignmentVerticalValues.Center;


            // =========================================================
            // SCHOOL ADDRESS
            // =========================================================

            ws.Range(2, 1, 2, totalColumns).Merge();

            ws.Cell(2, 1).Value =
                ReportHeaderContext.Address;

            ws.Cell(2, 1).Style.Font.Bold = true;
            ws.Cell(2, 1).Style.Font.FontSize = 12;
            ws.Cell(2, 1).Style.Alignment.Horizontal =
                XLAlignmentHorizontalValues.Center;
            ws.Cell(2, 1).Style.Alignment.Vertical =
                XLAlignmentVerticalValues.Center;


            // =========================================================
            // BLANK ROW
            // =========================================================

            ws.Range(3, 1, 3, totalColumns).Merge();


            // =========================================================
            // REPORT TITLE
            // =========================================================

            ws.Range(5, 1, 5, 3).Merge();

            ws.Cell(5, 1).Value = "Selected Student Of";

            ws.Cell(5, 1).Style.Font.Bold = true;
            ws.Cell(5, 1).Style.Alignment.Horizontal =
                XLAlignmentHorizontalValues.Left;
            ws.Cell(5, 1).Style.Alignment.Vertical =
                XLAlignmentVerticalValues.Center;


            // =========================================================
            // PUBLISH LIST
            // =========================================================

            ws.Range(5, 4, 5, 7).Merge();

            int listNo = publishingList
                .FirstOrDefault()?.ListNo ?? 0;

            string sessionName = publishingList
                .FirstOrDefault()?.SessionName ?? "";

            ws.Cell(5, 4).Value =
                $"PublishList : {listNo} for Session ({sessionName})";

            ws.Cell(5, 4).Style.Font.Bold = true;
            ws.Cell(5, 4).Style.Alignment.Horizontal =
                XLAlignmentHorizontalValues.Center;
            ws.Cell(5, 4).Style.Alignment.Vertical =
                XLAlignmentVerticalValues.Center;


            // =========================================================
            // PRINT DATE
            // =========================================================

            ws.Range(5, 8, 5, totalColumns).Merge();

            ws.Cell(5, 8).Value =
                $"Date: {DateTime.Now:dd-MM-yyyy HH:mm:ss}";

            ws.Cell(5, 8).Style.Font.Bold = true;
            ws.Cell(5, 8).Style.Alignment.Horizontal =
                XLAlignmentHorizontalValues.Right;
            ws.Cell(5, 8).Style.Alignment.Vertical =
                XLAlignmentVerticalValues.Center;


            // =========================================================
            // HEADER
            // =========================================================

            int headerRow = 6;

            ws.Cell(headerRow, 1).Value = "S. No.";
            ws.Cell(headerRow, 2).Value = "Reg. No.";
            ws.Cell(headerRow, 3).Value = "Student Name";
            ws.Cell(headerRow, 4).Value = "Father Name";
            ws.Cell(headerRow, 5).Value = "Mother Name";
            ws.Cell(headerRow, 6).Value = "Gender";
            ws.Cell(headerRow, 7).Value = "Class Name";
            ws.Cell(headerRow, 8).Value = "Mobile No";
            ws.Cell(headerRow, 9).Value = "Points";
            ws.Cell(headerRow, 10).Value = "Application Status";
            ws.Cell(headerRow, 11).Value = "Application Status Date";

            var headerRange = ws.Range(
                headerRow,
                1,
                headerRow,
                totalColumns);

            headerRange.Style.Font.Bold = true;

            headerRange.Style.Alignment.Horizontal =
                XLAlignmentHorizontalValues.Center;

            headerRange.Style.Alignment.Vertical =
                XLAlignmentVerticalValues.Center;

            headerRange.Style.Border.OutsideBorder =
                XLBorderStyleValues.Thin;

            headerRange.Style.Border.InsideBorder =
                XLBorderStyleValues.Thin;


            // =========================================================
            // DATA
            // =========================================================

            int row = headerRow + 1;
            int srNo = 1;

            foreach (var item in publishingList)
            {
                ws.Cell(row, 1).Value = srNo++;

                ws.Cell(row, 2).Value =
                    item.RegistrationNo ?? "";

                ws.Cell(row, 3).Value =
                    item.StudentName ?? "";

                ws.Cell(row, 4).Value =
                    item.FatherName ?? "";

                ws.Cell(row, 5).Value =
                    item.MotherName ?? "";

                ws.Cell(row, 6).Value =
                    item.Gender ?? "";

                ws.Cell(row, 7).Value =
                    item.ClassName ?? "";

                ws.Cell(row, 8).Value =
                    item.SMSMobileNo ?? "";

                ws.Cell(row, 9).Value =
                    item.Points;

                ws.Cell(row, 10).Value =
                    item.ApplicationStatus ?? "";

                // Application Status Date
                if (item.AdmissionDate.HasValue)
                {
                    ws.Cell(row, 11).Value =
                        item.AdmissionDate.Value;

                    ws.Cell(row, 11)
                        .Style
                        .DateFormat
                        .Format = "dd-MM-yyyy";
                }
                else
                {
                    ws.Cell(row, 11).Value = "";
                }


                // =====================================================
                // ALIGNMENT
                // =====================================================

                ws.Cell(row, 1).Style.Alignment.Horizontal =
                    XLAlignmentHorizontalValues.Center;

                ws.Cell(row, 2).Style.Alignment.Horizontal =
                    XLAlignmentHorizontalValues.Center;

                ws.Cell(row, 3).Style.Alignment.Horizontal =
                    XLAlignmentHorizontalValues.Left;

                ws.Cell(row, 4).Style.Alignment.Horizontal =
                    XLAlignmentHorizontalValues.Left;

                ws.Cell(row, 5).Style.Alignment.Horizontal =
                    XLAlignmentHorizontalValues.Left;

                ws.Cell(row, 6).Style.Alignment.Horizontal =
                    XLAlignmentHorizontalValues.Center;

                ws.Cell(row, 7).Style.Alignment.Horizontal =
                    XLAlignmentHorizontalValues.Center;

                ws.Cell(row, 8).Style.Alignment.Horizontal =
                    XLAlignmentHorizontalValues.Center;

                ws.Cell(row, 9).Style.Alignment.Horizontal =
                    XLAlignmentHorizontalValues.Center;

                ws.Cell(row, 10).Style.Alignment.Horizontal =
                    XLAlignmentHorizontalValues.Left;

                ws.Cell(row, 11).Style.Alignment.Horizontal =
                    XLAlignmentHorizontalValues.Center;

                row++;
            }


            // =========================================================
            // BORDER
            // =========================================================

            var usedRange = ws.RangeUsed();

            if (usedRange != null)
            {
                usedRange.Style.Border.OutsideBorder =
                    XLBorderStyleValues.Thin;

                usedRange.Style.Border.InsideBorder =
                    XLBorderStyleValues.Thin;
            }


            // =========================================================
            // AUTO COLUMN WIDTH
            // =========================================================

            ws.ColumnsUsed().AdjustToContents();


            // =========================================================
            // ROW HEIGHT
            // =========================================================

            ws.Row(1).Height = 30;
            ws.Row(2).Height = 22;
            ws.Row(3).Height = 8;
            ws.Row(5).Height = 24;
            ws.Row(6).Height = 25;


            // =========================================================
            // FREEZE HEADER
            // =========================================================

            ws.SheetView.FreezeRows(6);


            // =========================================================
            // PAGE SETUP
            // =========================================================

            ws.PageSetup.PageOrientation =
                XLPageOrientation.Landscape;

            ws.PageSetup.PaperSize =
                XLPaperSize.A4Paper;

            ws.PageSetup.Margins.Top = 0.5;
            ws.PageSetup.Margins.Bottom = 0.5;
            ws.PageSetup.Margins.Left = 0.3;
            ws.PageSetup.Margins.Right = 0.3;


            // Repeat header on every printed page
            ws.PageSetup.SetRowsToRepeatAtTop(1, 6);

            ws.PageSetup.PagesWide = 1;
            ws.PageSetup.PagesTall = 0;


            // =========================================================
            // SAVE
            // =========================================================

            using var stream = new MemoryStream();

            workbook.SaveAs(stream);

            return await Task.FromResult(stream.ToArray());
        }
        public async Task<byte[]> GeneratePublishingListPdf(List<PublishingListResponse> publishingList)
        {
            QuestPDF.Settings.License = LicenseType.Community;

            var document = new PublishingListPdfDocument(publishingList);

            return document.GeneratePdf();
        }
        public async Task<byte[]> GenerateClassListPdf(ClassListRequest request)
        {

            QuestPDF.Settings.License = LicenseType.Community;

            var document = new ClassListPdfDocument(request);

            return await Task.FromResult(document.GeneratePdf());
        }
        public async Task<byte[]> GenerateClassListExcel(ClassListRequest request)
        {
            request ??= new ClassListRequest();

            var students = request.Students ?? new List<GetSearchedViewStudentModel>();
            string className = request.ClassName ?? "";
            string sectionName = request.SectionName ?? "";
            string sessionName = request.SessionName ?? "";
            string classSessionText = string.Join(" - ",
           new[] { className, sectionName }
           .Where(x => !string.IsNullOrWhiteSpace(x)));

            if (!string.IsNullOrWhiteSpace(sessionName))
            {
                classSessionText += $" (SESSION {sessionName})";
            }
            int blankColumnCount = Math.Clamp(request.BlankColumnCount, 1, 5);


            using var workbook = new XLWorkbook();

            var ws = workbook.AddWorksheet("Class List");

            const int studentsPerPage = 36;

            int totalColumns = 4 + blankColumnCount;

            int currentRow = 1;
            int srNo = 1;

            var studentPages = students
                .Select((student, index) => new
                {
                    Student = student,
                    Index = index
                })
                .GroupBy(x => x.Index / studentsPerPage)
                .Select(x => x.Select(y => y.Student).ToList())
                .ToList();

            if (!studentPages.Any())
            {
                studentPages.Add(new List<GetSearchedViewStudentModel>());
            }

            foreach (var pageStudents in studentPages)
            {
                ws.Range(currentRow, 1, currentRow, totalColumns).Merge();

                ws.Cell(currentRow, 1).Value = ReportHeaderContext.SchoolName;
                ws.Cell(currentRow, 1).Style.Font.Bold = true;
                ws.Cell(currentRow, 1).Style.Font.FontSize = 16;
                ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                currentRow++;

                ws.Range(currentRow, 1, currentRow, totalColumns).Merge();

                ws.Cell(currentRow, 1).Value = "CLASS LIST";
                ws.Cell(currentRow, 1).Style.Font.Bold = true;
                ws.Cell(currentRow, 1).Style.Font.FontSize = 12;
                ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                currentRow++;

                ws.Range(currentRow, 1, currentRow, totalColumns).Merge();

                ws.Cell(currentRow, 1).Value = classSessionText;
                ws.Cell(currentRow, 1).Style.Font.Bold = true;
                ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                currentRow++;

                ws.Range(currentRow, 1, currentRow, totalColumns).Merge();

                ws.Cell(currentRow, 1).Value = "CLASS TEACHER : Prakshi Jain";
                ws.Cell(currentRow, 1).Style.Font.Bold = true;
                ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                currentRow++;

                ws.Range(currentRow, 1, currentRow, totalColumns).Merge();

                ws.Cell(currentRow, 1).Value = $"Date: {DateTime.Now:dd-MM-yyyy HH:mm:ss}";
                ws.Cell(currentRow, 1).Style.Font.Bold = true;
                ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;

                currentRow++;

                int headerRow = currentRow;

                ws.Cell(headerRow, 1).Value = "S. NO.";
                ws.Cell(headerRow, 2).Value = "ROLL NO.";
                ws.Cell(headerRow, 3).Value = "ADM. NO.";
                ws.Cell(headerRow, 4).Value = "STUDENT NAME";

                for (int i = 1; i <= blankColumnCount; i++)
                {
                    ws.Cell(headerRow, 4 + i).Value = "---";
                }

                var headerRange = ws.Range(headerRow, 1, headerRow, totalColumns);

                headerRange.Style.Font.Bold = true;
                headerRange.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                headerRange.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                headerRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                headerRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;

                currentRow++;

                foreach (var item in pageStudents)
                {
                    ws.Cell(currentRow, 1).Value = srNo++;
                    ws.Cell(currentRow, 2).Value = item.RollNo ?? "";
                    ws.Cell(currentRow, 3).Value = item.ControlNo ?? "";
                    ws.Cell(currentRow, 4).Value = item.StudentName ?? "";

                    if (item.Gender?.Equals("Female", StringComparison.OrdinalIgnoreCase) == true)
                    {
                        ws.Cell(currentRow, 4).Style.Font.Bold = true;
                    }

                    for (int i = 1; i <= blankColumnCount; i++)
                    {
                        ws.Cell(currentRow, 4 + i).Value = "";
                    }

                    currentRow++;
                }

                int blankRows = studentsPerPage - pageStudents.Count;

                for (int i = 0; i < blankRows; i++)
                {
                    for (int col = 1; col <= totalColumns; col++)
                    {
                        ws.Cell(currentRow, col).Value = "";
                    }

                    currentRow++;
                }

                int generalBoys = pageStudents.Count(x =>
                    x.StudentCategoryName?.Equals("General", StringComparison.OrdinalIgnoreCase) == true &&
                    x.Gender?.Equals("Male", StringComparison.OrdinalIgnoreCase) == true);

                int generalGirls = pageStudents.Count(x =>
                    x.StudentCategoryName?.Equals("General", StringComparison.OrdinalIgnoreCase) == true &&
                    x.Gender?.Equals("Female", StringComparison.OrdinalIgnoreCase) == true);

                int ewsBoys = pageStudents.Count(x =>
                    x.StudentCategoryName?.Equals("EWS", StringComparison.OrdinalIgnoreCase) == true &&
                    x.Gender?.Equals("Male", StringComparison.OrdinalIgnoreCase) == true);

                int ewsGirls = pageStudents.Count(x =>
                    x.StudentCategoryName?.Equals("EWS", StringComparison.OrdinalIgnoreCase) == true &&
                    x.Gender?.Equals("Female", StringComparison.OrdinalIgnoreCase) == true);

                int totalStudents = pageStudents.Count;

                int summaryRow = currentRow + 1;

                ws.Range(summaryRow, 1, summaryRow, 2).Merge();
                ws.Cell(summaryRow, 1).Value = "GENERAL";

                ws.Range(summaryRow, 3, summaryRow, 4).Merge();
                ws.Cell(summaryRow, 3).Value = "EWS";

                ws.Range(summaryRow, 5, summaryRow + 1, totalColumns).Merge();
                ws.Cell(summaryRow, 5).Value = "TOTAL";

                int subHeaderRow = summaryRow + 1;

                ws.Cell(subHeaderRow, 1).Value = "Boys";
                ws.Cell(subHeaderRow, 2).Value = "Girls";
                ws.Cell(subHeaderRow, 3).Value = "Boys";
                ws.Cell(subHeaderRow, 4).Value = "Girls";

                int valueRow = summaryRow + 2;

                ws.Cell(valueRow, 1).Value = generalBoys;
                ws.Cell(valueRow, 2).Value = generalGirls;
                ws.Cell(valueRow, 3).Value = ewsBoys;
                ws.Cell(valueRow, 4).Value = ewsGirls;

                ws.Range(valueRow, 5, valueRow, totalColumns).Merge();
                ws.Cell(valueRow, 5).Value = totalStudents;

                var summaryRange = ws.Range(summaryRow, 1, valueRow, totalColumns);

                summaryRange.Style.Font.Bold = true;
                summaryRange.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                summaryRange.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                summaryRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                summaryRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;

                var dataRange = ws.Range(headerRow, 1, currentRow - 1, totalColumns);

                dataRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                dataRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;

                currentRow = valueRow + 3;
            }

            ws.Column(1).Width = 8;
            ws.Column(2).Width = 12;
            ws.Column(3).Width = 12;
            ws.Column(4).Width = 28;

            for (int column = 5; column <= totalColumns; column++)
            {
                ws.Column(column).Width = 10;
            }

            ws.PageSetup.PageOrientation = XLPageOrientation.Landscape;
            ws.PageSetup.PaperSize = XLPaperSize.A4Paper;
            ws.PageSetup.Margins.Top = 0.3;
            ws.PageSetup.Margins.Bottom = 0.3;
            ws.PageSetup.Margins.Left = 0.2;
            ws.PageSetup.Margins.Right = 0.2;
            ws.PageSetup.PagesWide = 1;
            ws.PageSetup.PagesTall = 0;

            using var stream = new MemoryStream();

            workbook.SaveAs(stream);

            return await Task.FromResult(stream.ToArray());
        }
        public async Task<byte[]> StudentBoardRollNoPdf(List<AdmSearchedStudentResponse> request, bool isBoardRollNo)
        {

            QuestPDF.Settings.License = LicenseType.Community;

            var document = new StudentBoardRollNoPdfDocument(request, isBoardRollNo);

            return await Task.FromResult(document.GeneratePdf());
        }

        public async Task<byte[]> GenerateStudentBoardRollNoExcel(List<AdmSearchedStudentResponse> students, bool isBoardRollNo)
        {
            students ??= new List<AdmSearchedStudentResponse>();


            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet(isBoardRollNo ? "Student Board Roll No" : "Student CBSE Reg No");

            const int totalColumns = 7;

            int currentRow = 1;

            ws.Range(currentRow, 1, currentRow, totalColumns).Merge();
            ws.Cell(currentRow, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(currentRow, 1).Style.Font.Bold = true;
            ws.Cell(currentRow, 1).Style.Font.FontSize = 16;
            ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Cell(currentRow, 1).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

            currentRow++;

            ws.Range(currentRow, 1, currentRow, totalColumns).Merge();
            ws.Cell(currentRow, 1).Value = ReportHeaderContext.Address;
            ws.Cell(currentRow, 1).Style.Font.Bold = true;
            ws.Cell(currentRow, 1).Style.Font.FontSize = 10;
            ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            currentRow++;

            ws.Range(currentRow, 1, currentRow, totalColumns).Merge();
            ws.Cell(currentRow, 1).Value = ReportHeaderContext.Website; // blank when no website in V3M_MstReportHeader
            ws.Cell(currentRow, 1).Style.Font.Bold = true;
            ws.Cell(currentRow, 1).Style.Font.FontSize = 9;
            ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            currentRow++;

            ws.Range(currentRow, 1, currentRow, totalColumns).Merge();
            ws.Cell(currentRow, 1).Value = isBoardRollNo ? "Student Board Roll No" : "Student CBSE Registration No";
            ws.Cell(currentRow, 1).Style.Font.Bold = true;
            ws.Cell(currentRow, 1).Style.Font.FontSize = 11;
            ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            currentRow++;

            int tableHeaderRow = currentRow;

            ws.Cell(currentRow, 1).Value = "Sl No";
            ws.Cell(currentRow, 2).Value = "Student No";
            ws.Cell(currentRow, 3).Value = "Student Name";
            ws.Cell(currentRow, 4).Value = "Class";
            ws.Cell(currentRow, 5).Value = "Section";
            ws.Cell(currentRow, 6).Value = "Date of Birth";
            ws.Cell(currentRow, 7).Value = isBoardRollNo ? "Board Roll No" : "CBSE Reg No";

            var headerRange = ws.Range(currentRow, 1, currentRow, totalColumns);

            headerRange.Style.Font.Bold = true;
            headerRange.Style.Font.FontSize = 10;
            headerRange.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            headerRange.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
            headerRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            headerRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            ws.Row(currentRow).Height = 22;

            currentRow++;

            int srNo = 1;

            foreach (var item in students)
            {
                ws.Cell(currentRow, 1).Value = srNo;
                ws.Cell(currentRow, 2).Value = item.ControlNo ?? "";
                ws.Cell(currentRow, 3).Value = item.StudentName ?? "";
                ws.Cell(currentRow, 4).Value = item.ClassName ?? "";
                ws.Cell(currentRow, 5).Value = item.SectionName ?? "";

                if (item.DateOfBirth.HasValue)
                {
                    ws.Cell(currentRow, 6).Value = item.DateOfBirth.Value;
                    ws.Cell(currentRow, 6).Style.DateFormat.Format = "dd MMM yyyy";
                }

                ws.Cell(currentRow, 7).Value = isBoardRollNo ? item.BoardRollNo ?? "" : item.CBSERegNo ?? "";

                ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 2).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 3).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 4).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 5).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 6).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 7).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

                ws.Cell(currentRow, 1).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 2).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 3).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 4).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 5).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 6).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 7).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Row(currentRow).Height = 20;

                srNo++;
                currentRow++;
            }

            int lastDataRow = currentRow - 1;

            if (lastDataRow >= tableHeaderRow)
            {
                var completeTableRange = ws.Range(tableHeaderRow, 1, lastDataRow, totalColumns);

                completeTableRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                completeTableRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
            }

            ws.Column(1).Width = 7;
            ws.Column(2).Width = 14;
            ws.Column(3).Width = 28;
            ws.Column(4).Width = 8;
            ws.Column(5).Width = 10;
            ws.Column(6).Width = 16;
            ws.Column(7).Width = 16;

            ws.PageSetup.PageOrientation = XLPageOrientation.Portrait;
            ws.PageSetup.PaperSize = XLPaperSize.A4Paper;
            ws.PageSetup.PagesWide = 1;
            ws.PageSetup.Margins.Top = 0.3;
            ws.PageSetup.Margins.Bottom = 0.3;
            ws.PageSetup.Margins.Left = 0.2;
            ws.PageSetup.Margins.Right = 0.2;

            using var stream = new MemoryStream();

            workbook.SaveAs(stream);

            return await Task.FromResult(stream.ToArray());
        }

        public async Task<byte[]> GenerateAbscondedStudentExcel(List<GetAbscondedStudentResponse> students)
        {
            students ??= new List<GetAbscondedStudentResponse>();

            using var workbook = new XLWorkbook();

            var ws = workbook.AddWorksheet("Student Report");

            const int totalColumns = 15;

            int currentRow = 1;

            ws.Style.Font.FontSize = 10;

            string sessionName = students.FirstOrDefault()?.SessionName ?? "";

            ws.Range(currentRow, 1, currentRow, totalColumns).Merge();

            ws.Cell(currentRow, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(currentRow, 1).Style.Font.Bold = true;
            ws.Cell(currentRow, 1).Style.Font.FontSize = 10;
            ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Cell(currentRow, 1).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

            ws.Row(currentRow).Height = 20;

            currentRow++;

            ws.Range(currentRow, 1, currentRow, totalColumns).Merge();

            ws.Cell(currentRow, 1).Value = ReportHeaderContext.Address;
            ws.Cell(currentRow, 1).Style.Font.Bold = true;
            ws.Cell(currentRow, 1).Style.Font.FontSize = 10;
            ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Cell(currentRow, 1).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

            ws.Row(currentRow).Height = 18;

            currentRow++;

            ws.Range(currentRow, 1, currentRow, totalColumns).Merge();

            ws.Cell(currentRow, 1).Value = $"Student Report : {sessionName}";
            ws.Cell(currentRow, 1).Style.Font.Bold = true;
            ws.Cell(currentRow, 1).Style.Font.FontSize = 10;
            ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Cell(currentRow, 1).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

            ws.Row(currentRow).Height = 18;

            currentRow++;

            int tableHeaderRow = currentRow;

            ws.Cell(currentRow, 1).Value = "RollNo";
            ws.Cell(currentRow, 2).Value = "ControlNo";
            ws.Cell(currentRow, 3).Value = "StudentName";
            ws.Cell(currentRow, 4).Value = "Gender";
            ws.Cell(currentRow, 5).Value = "DateOfBirth";
            ws.Cell(currentRow, 6).Value = "ClassName";
            ws.Cell(currentRow, 7).Value = "SectionName";
            ws.Cell(currentRow, 8).Value = "SMSMobileNo";
            ws.Cell(currentRow, 9).Value = "FatherName";
            ws.Cell(currentRow, 10).Value = "FatherContactNo";
            ws.Cell(currentRow, 11).Value = "MotherName";
            ws.Cell(currentRow, 12).Value = "MotherContactNo";
            ws.Cell(currentRow, 13).Value = "IsReservedSeat";
            ws.Cell(currentRow, 14).Value = "AdmissionDate";
            ws.Cell(currentRow, 15).Value = "StudentStatus";

            var headerRange = ws.Range(currentRow, 1, currentRow, totalColumns);

            headerRange.Style.Font.Bold = true;
            headerRange.Style.Font.FontSize = 10;
            headerRange.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            headerRange.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
            headerRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            headerRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            ws.Row(currentRow).Height = 20;

            currentRow++;

            foreach (var item in students)
            {
                ws.Cell(currentRow, 1).Value = item.RollNo ?? "";
                ws.Cell(currentRow, 2).Value = item.ControlNo ?? "";
                ws.Cell(currentRow, 3).Value = item.StudentName ?? "";
                ws.Cell(currentRow, 4).Value = item.Gender ?? "";

                if (item.DateOfBirth.HasValue)
                {
                    ws.Cell(currentRow, 5).Value = item.DateOfBirth.Value;
                    ws.Cell(currentRow, 5).Style.DateFormat.Format = "dd-MM-yyyy";
                }
                else
                {
                    ws.Cell(currentRow, 5).Value = "";
                }

                ws.Cell(currentRow, 6).Value = item.ClassName ?? "";
                ws.Cell(currentRow, 7).Value = item.SectionName ?? "";
                ws.Cell(currentRow, 8).Value = item.SMSMobileNo ?? "";
                ws.Cell(currentRow, 9).Value = item.FatherName ?? "";
                ws.Cell(currentRow, 10).Value = item.FatherContactNo ?? "";
                ws.Cell(currentRow, 11).Value = item.MotherName ?? "";
                ws.Cell(currentRow, 12).Value = item.MotherContactNo ?? "";
                ws.Cell(currentRow, 13).Value = item.IsReservedSeat ?? "";

                if (item.AdmissionDate.HasValue)
                {
                    ws.Cell(currentRow, 14).Value = item.AdmissionDate.Value;
                    ws.Cell(currentRow, 14).Style.DateFormat.Format = "dd-MM-yyyy";
                }
                else
                {
                    ws.Cell(currentRow, 14).Value = "";
                }

                ws.Cell(currentRow, 15).Value = item.StudentStatus ?? "";

                ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 1).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 2).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 2).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 3).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 3).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 4).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 4).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 5).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 5).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 6).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 6).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 7).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 7).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 8).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 8).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 9).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 9).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 10).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 10).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 11).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 11).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 12).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 12).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 13).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 13).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 14).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 14).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 15).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 15).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Row(currentRow).Height = 18;

                currentRow++;
            }

            int lastDataRow = currentRow - 1;

            if (lastDataRow >= tableHeaderRow)
            {
                var completeTableRange = ws.Range(
                    tableHeaderRow,
                    1,
                    lastDataRow,
                    totalColumns);

                completeTableRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                completeTableRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
            }

            ws.Columns(1, totalColumns).AdjustToContents();

            ws.PageSetup.PageOrientation = XLPageOrientation.Landscape;
            ws.PageSetup.PaperSize = XLPaperSize.A4Paper;
            ws.PageSetup.PagesWide = 1;
            ws.PageSetup.PagesTall = 0;

            ws.PageSetup.Margins.Top = 0.15;
            ws.PageSetup.Margins.Bottom = 0.15;
            ws.PageSetup.Margins.Left = 0.1;
            ws.PageSetup.Margins.Right = 0.1;
            ws.PageSetup.Margins.Header = 0;
            ws.PageSetup.Margins.Footer = 0;

            ws.PageSetup.SetRowsToRepeatAtTop(
                tableHeaderRow,
                tableHeaderRow);

            using var stream = new MemoryStream();

            workbook.SaveAs(stream);

            return await Task.FromResult(stream.ToArray());
        }
        public async Task<byte[]> GenerateStudentRTEExcel(List<StudentRTEResponse> students)
        {
            students ??= new List<StudentRTEResponse>();

            using var workbook = new XLWorkbook();

            var ws = workbook.AddWorksheet("Student RTE");

            const int totalColumns = 19;

            int currentRow = 1;

            ws.Cell(currentRow, 1).Value = "Sl. No";
            ws.Cell(currentRow, 2).Value = "Student No";
            ws.Cell(currentRow, 3).Value = "Student Name";
            ws.Cell(currentRow, 4).Value = "Admission Date";
            ws.Cell(currentRow, 5).Value = "Class Admitted";
            ws.Cell(currentRow, 6).Value = "Admission No";
            ws.Cell(currentRow, 7).Value = "Class";
            ws.Cell(currentRow, 8).Value = "Gender";
            ws.Cell(currentRow, 9).Value = "Registration No.";
            ws.Cell(currentRow, 10).Value = "Father Name";
            ws.Cell(currentRow, 11).Value = "Mother Name";
            ws.Cell(currentRow, 12).Value = "SMS Mobile No.";
            ws.Cell(currentRow, 13).Value = "Admission Session";
            ws.Cell(currentRow, 14).Value = "Bank Name";
            ws.Cell(currentRow, 15).Value = "Account Holder Name";
            ws.Cell(currentRow, 16).Value = "IFSC CODE";
            ws.Cell(currentRow, 17).Value = "Account Number";
            ws.Cell(currentRow, 18).Value = "Student RTE Category";
            ws.Cell(currentRow, 19).Value = "Student RTE SubCategory";

            var headerRange = ws.Range(currentRow, 1, currentRow, totalColumns);

            headerRange.Style.Font.Bold = true;
            headerRange.Style.Font.FontSize = 10;
            headerRange.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            headerRange.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
            headerRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            headerRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            ws.Row(currentRow).Height = 22;

            currentRow++;

            int srNo = 1;

            foreach (var item in students)
            {
                ws.Cell(currentRow, 1).Value = srNo;
                ws.Cell(currentRow, 2).Value = item.ControlNo ?? "";
                ws.Cell(currentRow, 3).Value = item.StudentName ?? "";

                if (item.AdmissionDate.HasValue)
                {
                    ws.Cell(currentRow, 4).Value = item.AdmissionDate.Value;
                    ws.Cell(currentRow, 4).Style.DateFormat.Format = "dd/MM/yyyy";
                }

                ws.Cell(currentRow, 5).Value = item.ClassName ?? "";
                ws.Cell(currentRow, 6).Value = item.AdmissionNo ?? "";
                ws.Cell(currentRow, 7).Value = item.ClassSection ?? "";
                ws.Cell(currentRow, 8).Value = item.Gender ?? "";
                ws.Cell(currentRow, 9).Value = item.RegistrationNo ?? "";
                ws.Cell(currentRow, 10).Value = item.FatherName ?? "";
                ws.Cell(currentRow, 11).Value = item.MotherName ?? "";
                ws.Cell(currentRow, 12).Value = item.SMSMobileNo ?? "";
                ws.Cell(currentRow, 13).Value = item.AdmissionSession ?? "";
                ws.Cell(currentRow, 14).Value = item.BankName ?? "";
                ws.Cell(currentRow, 15).Value = item.AccountHolderName ?? "";
                ws.Cell(currentRow, 16).Value = item.IFSCCODE ?? "";
                ws.Cell(currentRow, 17).Value = item.AccountNumber ?? "";
                ws.Cell(currentRow, 18).Value = item.CategoryName ?? "";
                ws.Cell(currentRow, 19).Value = item.SubCategoryName ?? "";

                ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 2).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 3).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 4).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 5).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 6).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 7).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 8).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 9).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 10).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 11).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 12).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 13).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 14).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 15).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 16).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 17).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 18).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 19).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;

                ws.Cell(currentRow, 1).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 2).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 3).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 4).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 5).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 6).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 7).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 8).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 9).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 10).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 11).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 12).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 13).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 14).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 15).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 16).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 17).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 18).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 19).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                //ws.Row(currentRow).Height = 20;
                ws.Row(currentRow).AdjustToContents();

                currentRow++;
                srNo++;
            }

            int lastDataRow = currentRow - 1;

            if (lastDataRow >= 1)
            {
                var completeRange = ws.Range(1, 1, lastDataRow, totalColumns);

                completeRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                completeRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
            }

            ws.Columns().AdjustToContents();

            ws.PageSetup.PageOrientation = XLPageOrientation.Landscape;
            ws.PageSetup.PaperSize = XLPaperSize.A4Paper;
            ws.PageSetup.PagesWide = 1;
            ws.PageSetup.PagesTall = 0;
            ws.PageSetup.Margins.Top = 0.3;
            ws.PageSetup.Margins.Bottom = 0.3;
            ws.PageSetup.Margins.Left = 0.2;
            ws.PageSetup.Margins.Right = 0.2;

            using var stream = new MemoryStream();

            workbook.SaveAs(stream);

            return await Task.FromResult(stream.ToArray());
        }
        public async Task<byte[]> GenerateDisabilityStudentExcel(List<DisabilityStudentResponse> students)
        {
            students ??= new List<DisabilityStudentResponse>();

            using var workbook = new XLWorkbook();

            var ws = workbook.AddWorksheet("Disability Student");

            const int totalColumns = 9;

            int currentRow = 1;

            ws.Cell(currentRow, 1).Value = "Sl. No";
            ws.Cell(currentRow, 2).Value = "Roll No";
            ws.Cell(currentRow, 3).Value = "Student No";
            ws.Cell(currentRow, 4).Value = "Student Name";
            ws.Cell(currentRow, 5).Value = "Class";
            ws.Cell(currentRow, 6).Value = "Gender";
            ws.Cell(currentRow, 7).Value = "Date Of Birth";
            ws.Cell(currentRow, 8).Value = "Is Disability";
            ws.Cell(currentRow, 9).Value = "Description of the Disability";

            var headerRange = ws.Range(currentRow, 1, currentRow, totalColumns);

            headerRange.Style.Font.Bold = true;
            headerRange.Style.Font.FontSize = 10;
            headerRange.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            headerRange.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
            headerRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            headerRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            currentRow++;

            int srNo = 1;

            foreach (var item in students)
            {
                ws.Cell(currentRow, 1).Value = srNo;
                ws.Cell(currentRow, 2).Value = item.RollNo ?? "";
                ws.Cell(currentRow, 3).Value = item.StudentNo ?? "";
                ws.Cell(currentRow, 4).Value = item.StudentName ?? "";
                ws.Cell(currentRow, 5).Value = item.ClassSection ?? "";
                ws.Cell(currentRow, 6).Value = item.Gender ?? "";

                if (item.DateOfBirth.HasValue)
                {
                    ws.Cell(currentRow, 7).Value = item.DateOfBirth.Value;
                    ws.Cell(currentRow, 7).Style.DateFormat.Format = "dd/MM/yyyy";
                }

                ws.Cell(currentRow, 8).Value = item.IsDisability ?? "";
                ws.Cell(currentRow, 9).Value = item.NatureOfDisability ?? "";

                ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 2).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 3).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 4).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 5).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 6).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 7).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 8).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 9).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;

                ws.Cell(currentRow, 1).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 2).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 3).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 4).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 5).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 6).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 7).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 8).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 9).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Row(currentRow).Style.Alignment.WrapText = true;

                currentRow++;
                srNo++;
            }

            int lastDataRow = currentRow - 1;

            if (lastDataRow >= 1)
            {
                var completeRange = ws.Range(1, 1, lastDataRow, totalColumns);

                completeRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                completeRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
            }

            ws.Columns().AdjustToContents();

            ws.Rows().AdjustToContents();

            ws.PageSetup.PageOrientation = XLPageOrientation.Landscape;
            ws.PageSetup.PaperSize = XLPaperSize.A4Paper;
            ws.PageSetup.PagesWide = 1;
            ws.PageSetup.PagesTall = 0;

            ws.PageSetup.Margins.Top = 0.3;
            ws.PageSetup.Margins.Bottom = 0.3;
            ws.PageSetup.Margins.Left = 0.2;
            ws.PageSetup.Margins.Right = 0.2;

            using var stream = new MemoryStream();

            workbook.SaveAs(stream);

            return await Task.FromResult(stream.ToArray());
        }

        public async Task<byte[]> GenerateSiblingListExcel(List<SiblingListResponse> students)
        {
            students ??= new List<SiblingListResponse>();

            using var workbook = new XLWorkbook();

            var ws = workbook.AddWorksheet("Student Sibling");

            const int totalColumns = 8;

            int currentRow = 1;

            string sessionName = students.FirstOrDefault()?.SessionName ?? "";


            ws.Range(currentRow, 1, currentRow, totalColumns).Merge();

            ws.Cell(currentRow, 1).Value =
                $"Student Sibling report for session {sessionName}";

            ws.Cell(currentRow, 1).Style.Font.Bold = true;
            ws.Cell(currentRow, 1).Style.Font.FontSize = 16;
            ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Cell(currentRow, 1).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

            ws.Range(currentRow, 1, currentRow, totalColumns).Style.Border.OutsideBorder = XLBorderStyleValues.Thin;

            ws.Row(currentRow).Height = 28;

            currentRow++;

            ws.Cell(currentRow, 1).Value = "BranchName";
            ws.Cell(currentRow, 2).Value = "Student No";
            ws.Cell(currentRow, 3).Value = "Student Name";
            ws.Cell(currentRow, 4).Value = "Class";
            ws.Cell(currentRow, 5).Value = "Father Name";
            ws.Cell(currentRow, 6).Value = "Mother Name";
            ws.Cell(currentRow, 7).Value = "Mobile No";
            ws.Cell(currentRow, 8).Value = "SiblingID";

            var headerRange = ws.Range(
                currentRow,
                1,
                currentRow,
                totalColumns
            );

            headerRange.Style.Font.Bold = true;
            headerRange.Style.Font.FontSize = 10;
            headerRange.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            headerRange.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
            headerRange.Style.Alignment.WrapText = true;
            headerRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            headerRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            ws.Row(currentRow).Height = 25;

            currentRow++;

            foreach (var item in students)
            {
                ws.Cell(currentRow, 1).Value = item.BranchName ?? "";
                ws.Cell(currentRow, 2).Value = item.StudentNo ?? "";
                ws.Cell(currentRow, 3).Value = item.StudentName ?? "";
                ws.Cell(currentRow, 4).Value = item.ClassSection ?? "";
                ws.Cell(currentRow, 5).Value = item.FatherName ?? "";
                ws.Cell(currentRow, 6).Value = item.MotherName ?? "";
                ws.Cell(currentRow, 7).Value = item.SMSMobileNo ?? "";
                ws.Cell(currentRow, 8).Value = item.SiblingId ?? "";


                ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 2).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 3).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 4).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 5).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 6).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 7).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                ws.Cell(currentRow, 8).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
                ws.Cell(currentRow, 1).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 2).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 3).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 4).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 5).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                ws.Cell(currentRow, 6).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 7).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Cell(currentRow, 8).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

                ws.Row(currentRow).Style.Alignment.WrapText = true;

                currentRow++;
            }


            int lastDataRow = currentRow - 1;

            if (lastDataRow >= 2)
            {
                var completeRange = ws.Range(
                    2,
                    1,
                    lastDataRow,
                    totalColumns
                );

                completeRange.Style.Border.OutsideBorder =
                    XLBorderStyleValues.Thin;

                completeRange.Style.Border.InsideBorder =
                    XLBorderStyleValues.Thin;
            }


            ws.Columns().AdjustToContents();


            if (ws.Column(1).Width < 25)
                ws.Column(1).Width = 25;

            if (ws.Column(1).Width > 30)
                ws.Column(1).Width = 30;

            if (ws.Column(2).Width < 14)
                ws.Column(2).Width = 14;

            if (ws.Column(3).Width < 22)
                ws.Column(3).Width = 22;

            if (ws.Column(3).Width > 30)
                ws.Column(3).Width = 30;

            if (ws.Column(4).Width < 14)
                ws.Column(4).Width = 14;

            if (ws.Column(4).Width > 20)
                ws.Column(4).Width = 20;

            if (ws.Column(5).Width < 22)
                ws.Column(5).Width = 22;

            if (ws.Column(5).Width > 30)
                ws.Column(5).Width = 30;

            if (ws.Column(6).Width < 22)
                ws.Column(6).Width = 22;

            if (ws.Column(6).Width > 30)
                ws.Column(6).Width = 30;

            if (ws.Column(7).Width < 15)
                ws.Column(7).Width = 15;

            if (ws.Column(7).Width > 18) ws.Column(7).Width = 18;

            if (ws.Column(8).Width < 30) ws.Column(8).Width = 30;

            if (ws.Column(8).Width > 38) ws.Column(8).Width = 38;


            if (lastDataRow >= 2)
            {
                ws.Rows(2, lastDataRow).AdjustToContents();

                for (int row = 3; row <= lastDataRow; row++)
                {
                    if (ws.Row(row).Height < 20)
                        ws.Row(row).Height = 20;
                }
            }


            ws.SheetView.FreezeRows(2);

            ws.PageSetup.PageOrientation = XLPageOrientation.Landscape;

            ws.PageSetup.PaperSize = XLPaperSize.A4Paper;

            ws.PageSetup.PagesWide = 1;
            ws.PageSetup.PagesTall = 0;

            ws.PageSetup.Margins.Top = 0.3;
            ws.PageSetup.Margins.Bottom = 0.3;
            ws.PageSetup.Margins.Left = 0.2;
            ws.PageSetup.Margins.Right = 0.2;

            ws.PageSetup.SetRowsToRepeatAtTop(1, 2);
            using var stream = new MemoryStream();
            workbook.SaveAs(stream);
            return await Task.FromResult(stream.ToArray());
        }

        public async Task<byte[]> GenerateStudentBirthdayExcel(List<BirthdayStudentResponse> students)
        {
            students ??= new List<BirthdayStudentResponse>();

            using var workbook = new XLWorkbook();

            var ws = workbook.AddWorksheet("Student Birthday Report");

            const int totalColumns = 9;

            int currentRow = 1;

            ws.Range(currentRow, 1, currentRow, totalColumns).Merge();
            ws.Cell(currentRow, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(currentRow, 1).Style.Font.Bold = true;
            ws.Cell(currentRow, 1).Style.Font.FontSize = 14;
            ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Cell(currentRow, 1).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

            currentRow++;

            var birthdayLabel = students.Count > 0 && !string.IsNullOrWhiteSpace(students[0].BirthdayDate)
                ? $"Birthday on : {students[0].BirthdayDate}"
                : "Birthday on : ";

            ws.Range(currentRow, 1, currentRow, 6).Merge();
            ws.Cell(currentRow, 1).Value = birthdayLabel;
            ws.Cell(currentRow, 1).Style.Font.Bold = true;
            ws.Cell(currentRow, 1).Style.Font.FontSize = 10;
            ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
            ws.Cell(currentRow, 1).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

            ws.Range(currentRow, 7, currentRow, 9).Merge();
            ws.Cell(currentRow, 7).Value = $"Dated: {DateTime.Now:dd-MM-yyyy hh:mm tt}";
            ws.Cell(currentRow, 7).Style.Font.Bold = true;
            ws.Cell(currentRow, 7).Style.Font.FontSize = 10;
            ws.Cell(currentRow, 7).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Cell(currentRow, 7).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
            ws.Cell(currentRow, 7).Style.Border.OutsideBorder = XLBorderStyleValues.Thin;

            currentRow++;

            int tableHeaderRow = currentRow;

            ws.Cell(currentRow, 1).Value = "Sr No";
            ws.Cell(currentRow, 2).Value = "Student No";
            ws.Cell(currentRow, 3).Value = "Student Name";
            ws.Cell(currentRow, 4).Value = "Date of Birth";
            ws.Cell(currentRow, 5).Value = "Class";
            ws.Cell(currentRow, 6).Value = "Father Name";
            ws.Cell(currentRow, 7).Value = "Mobile No";
            ws.Cell(currentRow, 8).Value = "Email Id";
            ws.Cell(currentRow, 9).Value = "Birthday Date";

            var headerRange = ws.Range(currentRow, 1, currentRow, totalColumns);

            headerRange.Style.Font.Bold = true;
            headerRange.Style.Font.FontSize = 10;
            headerRange.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            headerRange.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
            headerRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            headerRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            ws.Row(currentRow).Height = 22;

            currentRow++;

            int srNo = 1;

            foreach (var item in students)
            {
                ws.Cell(currentRow, 1).Value = srNo;
                ws.Cell(currentRow, 2).Value = item.ControlNo ?? "";
                ws.Cell(currentRow, 3).Value = item.StudentName ?? "";

                if (item.DateOfBirth.HasValue)
                {
                    ws.Cell(currentRow, 4).Value = item.DateOfBirth.Value;
                    ws.Cell(currentRow, 4).Style.DateFormat.Format = "dd-MM-yyyy";
                }

                ws.Cell(currentRow, 5).Value = item.ClassSection ?? "";
                ws.Cell(currentRow, 6).Value = item.FatherName ?? "";
                ws.Cell(currentRow, 7).Value = item.SMSMobileNo ?? "";
                ws.Cell(currentRow, 8).Value = item.FatherEMail ?? item.MotherEMail ?? "";
                ws.Cell(currentRow, 9).Value = item.BirthdayDate ?? "";

                for (int col = 1; col <= totalColumns; col++)
                {
                    ws.Cell(currentRow, col).Style.Alignment.Horizontal =
                        col == 3 || col == 6 ? XLAlignmentHorizontalValues.Left : XLAlignmentHorizontalValues.Center;
                    ws.Cell(currentRow, col).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                }

                ws.Row(currentRow).Height = 20;

                srNo++;
                currentRow++;
            }

            int lastDataRow = currentRow - 1;

            if (lastDataRow >= tableHeaderRow)
            {
                var completeTableRange = ws.Range(tableHeaderRow, 1, lastDataRow, totalColumns);

                completeTableRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                completeTableRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
            }

            ws.Column(1).Width = 7;
            ws.Column(2).Width = 12;
            ws.Column(3).Width = 22;
            ws.Column(4).Width = 14;
            ws.Column(5).Width = 12;
            ws.Column(6).Width = 20;
            ws.Column(7).Width = 14;
            ws.Column(8).Width = 24;
            ws.Column(9).Width = 14;

            ws.PageSetup.PageOrientation = XLPageOrientation.Landscape;
            ws.PageSetup.PaperSize = XLPaperSize.A4Paper;
            ws.PageSetup.PagesWide = 1;
            ws.PageSetup.Margins.Top = 0.3;
            ws.PageSetup.Margins.Bottom = 0.3;
            ws.PageSetup.Margins.Left = 0.2;
            ws.PageSetup.Margins.Right = 0.2;

            using var stream = new MemoryStream();

            workbook.SaveAs(stream);

            return await Task.FromResult(stream.ToArray());
        }

        public async Task<byte[]> GenerateStudentSiblingExcel(List<SiblingListResponse> students)
        {
            students ??= new List<SiblingListResponse>();

            using var workbook = new XLWorkbook();

            var ws = workbook.AddWorksheet("Student Sibling Report");

            const int totalColumns = 8;

            int currentRow = 1;

            var sessionName = students.Count > 0 ? students[0].SessionName : null;

            ws.Range(currentRow, 1, currentRow, totalColumns).Merge();
            ws.Cell(currentRow, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(currentRow, 1).Style.Font.Bold = true;
            ws.Cell(currentRow, 1).Style.Font.FontSize = 16;
            ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            ws.Cell(currentRow, 1).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;

            currentRow++;

            ws.Range(currentRow, 1, currentRow, totalColumns).Merge();
            ws.Cell(currentRow, 1).Value = ReportHeaderContext.Address;
            ws.Cell(currentRow, 1).Style.Font.Bold = true;
            ws.Cell(currentRow, 1).Style.Font.FontSize = 10;
            ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            currentRow++;

            ws.Range(currentRow, 1, currentRow, totalColumns).Merge();
            ws.Cell(currentRow, 1).Value = string.IsNullOrWhiteSpace(sessionName)
                ? "Student Sibling Report"
                : $"Student Sibling report for session {sessionName}";
            ws.Cell(currentRow, 1).Style.Font.Bold = true;
            ws.Cell(currentRow, 1).Style.Font.FontSize = 11;
            ws.Cell(currentRow, 1).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            currentRow++;

            int tableHeaderRow = currentRow;

            ws.Cell(currentRow, 1).Value = "Sr. No";
            ws.Cell(currentRow, 2).Value = "ControlNo";
            ws.Cell(currentRow, 3).Value = "StudentName";
            ws.Cell(currentRow, 4).Value = "ClassSection";
            ws.Cell(currentRow, 5).Value = "FatherName";
            ws.Cell(currentRow, 6).Value = "MotherName";
            ws.Cell(currentRow, 7).Value = "SMSMobileNo";
            ws.Cell(currentRow, 8).Value = "SiblingDetails";

            var headerRange = ws.Range(currentRow, 1, currentRow, totalColumns);

            headerRange.Style.Font.Bold = true;
            headerRange.Style.Font.FontSize = 10;
            headerRange.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            headerRange.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
            headerRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
            headerRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;

            currentRow++;

            int srNo = 1;

            foreach (var item in students)
            {
                ws.Cell(currentRow, 1).Value = srNo;
                ws.Cell(currentRow, 2).Value = item.ControlNo ?? "";
                ws.Cell(currentRow, 3).Value = item.StudentName ?? "";
                ws.Cell(currentRow, 4).Value = item.ClassSection ?? "";
                ws.Cell(currentRow, 5).Value = item.FatherName ?? "";
                ws.Cell(currentRow, 6).Value = item.MotherName ?? "";
                ws.Cell(currentRow, 7).Value = item.SMSMobileNo ?? "";
                ws.Cell(currentRow, 8).Value = item.SiblingDetails ?? "";

                for (int col = 1; col <= totalColumns; col++)
                {
                    ws.Cell(currentRow, col).Style.Alignment.Horizontal =
                        col == 3 || col == 5 || col == 6 || col == 8
                            ? XLAlignmentHorizontalValues.Left
                            : XLAlignmentHorizontalValues.Center;
                    ws.Cell(currentRow, col).Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
                }

                ws.Cell(currentRow, 8).Style.Alignment.WrapText = true;

                srNo++;
                currentRow++;
            }

            int lastDataRow = currentRow - 1;

            if (lastDataRow >= tableHeaderRow)
            {
                var completeTableRange = ws.Range(tableHeaderRow, 1, lastDataRow, totalColumns);

                completeTableRange.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
                completeTableRange.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
            }

            ws.Columns(1, totalColumns).AdjustToContents();

            if (lastDataRow >= tableHeaderRow)
            {
                if (ws.Column(8).Width > 40)
                {
                    ws.Column(8).Width = 40;
                }

                ws.Rows(tableHeaderRow, lastDataRow).AdjustToContents();
            }

            ws.PageSetup.PageOrientation = XLPageOrientation.Landscape;
            ws.PageSetup.PaperSize = XLPaperSize.A4Paper;
            ws.PageSetup.PagesWide = 1;
            ws.PageSetup.Margins.Top = 0.3;
            ws.PageSetup.Margins.Bottom = 0.3;
            ws.PageSetup.Margins.Left = 0.2;
            ws.PageSetup.Margins.Right = 0.2;

            using var stream = new MemoryStream();

            workbook.SaveAs(stream);

            return await Task.FromResult(stream.ToArray());
        }
        public async Task<byte[]> GenerateStudentReceiptHeadWisePdf(StudentReceiptHeadWiseRequest request, List<StudentReceiptHeadWiseResponse> data)
        {
            QuestPDF.Settings.License = LicenseType.Community;

            var document = new StudentReceiptHeadWisePdfDocument(
                request,
                data);

            return await Task.FromResult(document.GeneratePdf());
        }

        public async Task<byte[]> GenerateStudentLedgerPdf(List<StudentLedgerResponse> ledger)
        {
            QuestPDF.Settings.License = LicenseType.Community;
            var document = new StudentLedgerPdfDocument(ledger);
            return await Task.FromResult(document.GeneratePdf());
        }

        public async Task<byte[]> GenerateStudentReceiptHeadWiseExcel( StudentReceiptHeadWiseRequest request, List<StudentReceiptHeadWiseResponse> data)
        {
            var receipts = data ?? new List<StudentReceiptHeadWiseResponse>();

            using var workbook = new XLWorkbook();
            var ws = workbook.AddWorksheet("Receipt Head Wise");

            var columns = GetStudentReceiptHeadWiseExcelColumns(receipts);

            int totalColumns = columns.Count;
            int headerRow = 5;

            // Title
            ws.Range(1, 1, 1, totalColumns).Merge();
            ws.Cell(1, 1).Value = ReportHeaderContext.SchoolName;
            ws.Cell(1, 1).Style.Font.Bold = true;
            ws.Cell(1, 1).Style.Font.FontSize = 20;
            ws.Cell(1, 1).Style.Alignment.Horizontal =
                XLAlignmentHorizontalValues.Center;

            ws.Range(2, 1, 2, totalColumns).Merge();
            ws.Cell(2, 1).Value =
                ReportHeaderContext.Address;
            ws.Cell(2, 1).Style.Font.Bold = true;
            ws.Cell(2, 1).Style.Alignment.Horizontal =
                XLAlignmentHorizontalValues.Center;

            ws.Range(3, 1, 3, totalColumns).Merge();
            ws.Cell(3, 1).Value =
                $"Receipt Head-Wise Detail between " +
                $"{request.FromDate:dd/MM/yyyy} and {request.ToDate:dd/MM/yyyy}";
            ws.Cell(3, 1).Style.Font.Bold = true;
            ws.Cell(3, 1).Style.Alignment.Horizontal =
                XLAlignmentHorizontalValues.Center;

            ws.Range(4, 1, 4, totalColumns).Merge();
            ws.Cell(4, 1).Value =
                $"Printed on: {DateTime.Now:dd MMM yyyy hh:mm:ss tt}";
            ws.Cell(4, 1).Style.Alignment.Horizontal =
                XLAlignmentHorizontalValues.Right;

            // Headers
            for (int c = 0; c < totalColumns; c++)
            {
                ws.Cell(headerRow, c + 1).Value = columns[c];
            }

            var headerRange = ws.Range(
                headerRow, 1, headerRow, totalColumns);

            headerRange.Style.Font.Bold = true;
            headerRange.Style.Fill.BackgroundColor =
                XLColor.FromHtml("#EEEEEE");
            headerRange.Style.Alignment.Horizontal =
                XLAlignmentHorizontalValues.Center;
            headerRange.Style.Alignment.Vertical =
                XLAlignmentVerticalValues.Center;
            headerRange.Style.Alignment.WrapText = true;

            // Data
            int row = headerRow + 1;

            foreach (var receipt in receipts)
            {
                for (int c = 0; c < totalColumns; c++)
                {
                    string column = columns[c];

                    receipt.Values.TryGetValue(column, out var value);

                    var cell = ws.Cell(row, c + 1);

                    if (IsStudentReceiptHeadWiseAmountColumn(column))
                    {
                        cell.Value = ToStudentReceiptHeadWiseDecimal(value);
                        cell.Style.NumberFormat.Format = "#,##0";
                        cell.Style.Alignment.Horizontal =
                            XLAlignmentHorizontalValues.Right;
                    }
                    else
                    {
                        cell.Value = value == null || value == DBNull.Value
                            ? string.Empty
                            : Convert.ToString(
                                value, CultureInfo.InvariantCulture) ?? string.Empty;
                    }

                    cell.Style.Alignment.Vertical =
                        XLAlignmentVerticalValues.Center;
                }

                row++;
            }

            // Table Grand Total
            int totalRow = row;

            if (receipts.Count > 0)
            {
                ws.Cell(totalRow, 1).Value =
                    $"Grand Total ({receipts.Count} Receipts)";

                ws.Cell(totalRow, 1).Style.Alignment.Horizontal =
                    XLAlignmentHorizontalValues.Right;

                for (int c = 1; c < totalColumns; c++)
                {
                    string column = columns[c];

                    if (IsStudentReceiptHeadWiseAmountColumn(column))
                    {
                        decimal total = receipts.Sum(receipt =>
                        {
                            receipt.Values.TryGetValue(column, out var value);
                            return ToStudentReceiptHeadWiseDecimal(value);
                        });

                        ws.Cell(totalRow, c + 1).Value = total;
                        ws.Cell(totalRow, c + 1).Style.NumberFormat.Format =
                            "#,##0";
                        ws.Cell(totalRow, c + 1).Style.Alignment.Horizontal =
                            XLAlignmentHorizontalValues.Right;
                    }
                }
            }
            else
            {
                ws.Cell(totalRow, 1).Value = "No records found";

                if (totalColumns > 1)
                {
                    ws.Range(totalRow, 1, totalRow, totalColumns).Merge();
                }
            }

            var totalRange = ws.Range(
                totalRow, 1, totalRow, totalColumns);

            totalRange.Style.Font.Bold = true;
            totalRange.Style.Fill.BackgroundColor =
                XLColor.FromHtml("#EEEEEE");

            // Borders: headers through Grand Total
            var tableRange = ws.Range(
                headerRow, 1, totalRow, totalColumns);

            tableRange.Style.Border.OutsideBorder =
                XLBorderStyleValues.Thin;
            tableRange.Style.Border.InsideBorder =
                XLBorderStyleValues.Thin;

            // Cash, Cheque and Grand Total summary
            int summaryRow = totalRow + 2;

            decimal cashTotal =
                GetStudentReceiptHeadWiseTotal(receipts, "Cash Collection");

            decimal chequeTotal =
                GetStudentReceiptHeadWiseTotal(receipts, "Cheque Collection");

            decimal grandTotal =
                GetStudentReceiptHeadWiseTotal(receipts, "Total Amount");

            WriteStudentReceiptHeadWiseSummary(
                ws, summaryRow++, totalColumns, "Total By Cash", cashTotal);

            WriteStudentReceiptHeadWiseSummary(
                ws, summaryRow++, totalColumns, "Total By Cheque", chequeTotal);

            WriteStudentReceiptHeadWiseSummary(
                ws, summaryRow, totalColumns, "Grand Total", grandTotal);

            ws.SheetView.FreezeRows(headerRow);
            ws.PageSetup.PageOrientation = XLPageOrientation.Landscape;
            ws.PageSetup.PaperSize = XLPaperSize.A4Paper;
            ws.PageSetup.FitToPages(1, 0);
            ws.PageSetup.PagesWide = 1;
            ws.PageSetup.CenterHorizontally = true;
            ws.PageSetup.Margins.Top = 0.3;
            ws.PageSetup.Margins.Bottom = 0.3;
            ws.PageSetup.Margins.Left = 0.2;
            ws.PageSetup.Margins.Right = 0.2;

            ws.Columns().AdjustToContents();

            // Limit very wide dynamic columns
            foreach (var column in ws.ColumnsUsed())
            {
                if (column.Width > 28)
                    column.Width = 28;
            }

            using var stream = new MemoryStream();
            workbook.SaveAs(stream);

            return await Task.FromResult(stream.ToArray());
        }

        private static List<string> GetStudentReceiptHeadWiseExcelColumns(
            List<StudentReceiptHeadWiseResponse> receipts)
        {
            var fixedColumns = new[]
            {
        "Sl. No",
        "Receipt No",
        "Student No",
        "Student Name",
        "Class Name",
        "Category",
        "Reciept Date"
    };

            var endingColumns = new[]
            {
        "Previous Balance",
        "Late Fee",
        "Payment Mode",
        "Cheque No.",
        "Cheque Date",
        "Cheque Collection",
        "Cash Collection",
        "Total Amount",
        "Balance",
        "Period",
        "Remarks"
    };

            var available = receipts
                .SelectMany(x => x.Values.Keys)
                .Distinct(StringComparer.OrdinalIgnoreCase)
                .ToList();

            var result = fixedColumns
                .Where(x => available.Contains(
                    x, StringComparer.OrdinalIgnoreCase))
                .ToList();

            result.AddRange(available.Where(x =>
                !result.Contains(x, StringComparer.OrdinalIgnoreCase) &&
                !endingColumns.Contains(x, StringComparer.OrdinalIgnoreCase)));

            foreach (var column in endingColumns)
            {
                if (available.Contains(
                    column, StringComparer.OrdinalIgnoreCase))
                {
                    result.Add(column);
                }
            }

            if (result.Count == 0)
            {
                result.AddRange(fixedColumns);
                result.AddRange(new[]
                {
            "Payment Mode",
            "Cheque No.",
            "Cheque Date",
            "Cheque Collection",
            "Cash Collection",
            "Total Amount",
            "Balance",
            "Period",
            "Remarks"
        });
            }

            return result;
        }

        private static bool IsStudentReceiptHeadWiseAmountColumn(
            string column)
        {
            var textColumns = new HashSet<string>(
                StringComparer.OrdinalIgnoreCase)
    {
        "Sl. No",
        "Receipt No",
        "Student No",
        "Student Name",
        "Class Name",
        "Category",
        "Reciept Date",
        "Payment Mode",
        "Cheque No.",
        "Cheque Date",
        "Period",
        "Remarks"
    };

            return !textColumns.Contains(column);
        }

        private static decimal ToStudentReceiptHeadWiseDecimal(object? value)
        {
            if (value == null || value == DBNull.Value)
                return 0;

            try
            {
                return Convert.ToDecimal(value, CultureInfo.InvariantCulture);
            }
            catch
            {
                return decimal.TryParse(
                    value.ToString(),
                    NumberStyles.Any,
                    CultureInfo.InvariantCulture,
                    out var result)
                    ? result
                    : 0;
            }
        }

        private static decimal GetStudentReceiptHeadWiseTotal(
            List<StudentReceiptHeadWiseResponse> receipts,
            string column)
        {
            return receipts.Sum(receipt =>
            {
                receipt.Values.TryGetValue(column, out var value);
                return ToStudentReceiptHeadWiseDecimal(value);
            });
        }

        private static void WriteStudentReceiptHeadWiseSummary(
            IXLWorksheet ws,
            int row,
            int totalColumns,
            string label,
            decimal amount)
        {
            int labelColumn = Math.Max(1, totalColumns - 1);
            int amountColumn = totalColumns;

            ws.Cell(row, labelColumn).Value = $"{label} :";
            ws.Cell(row, amountColumn).Value = amount;

            ws.Cell(row, labelColumn).Style.Font.Bold = true;
            ws.Cell(row, labelColumn).Style.Alignment.Horizontal =
                XLAlignmentHorizontalValues.Right;

            ws.Cell(row, amountColumn).Style.Font.Bold = true;
            ws.Cell(row, amountColumn).Style.NumberFormat.Format = "#,##0";
            ws.Cell(row, amountColumn).Style.Alignment.Horizontal =
                XLAlignmentHorizontalValues.Right;
        }

    }


}
