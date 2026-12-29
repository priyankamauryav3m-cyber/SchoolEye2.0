using System;
using System.Collections.Generic;
using System.ComponentModel.DataAnnotations;

namespace DomainModel.FinanceMNGT
{
    // ---------------- reopen a cancelled invoice (V3M_FIN_UspReopenStudentChallan) ----------------
    public class ReopenStudentChallanRequest
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
        public int InvoiceId { get; set; }
        public string? CreatedBy { get; set; }
        [StringLength(120, ErrorMessage = "Reason cannot exceed 120 characters.")]
        public string? Reason { get; set; }
    }

    // ---------------- student advance: transfer / refund / reversal (V3M_FIN_UspPostAdvanceTransaction) ----------------
    public static class AdvanceTransType
    {
        public const string Transfer = "TRANSFER";
        public const string Refund = "REFUND";
        public const string Reversal = "REVERSAL";
    }

    public class AdvanceTransactionRequest
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
        public long SessionId { get; set; }
        // AdvanceTransType
        public string? TransType { get; set; }
        public long StudentId { get; set; }
        public decimal Amount { get; set; }
        public long? ToStudentId { get; set; }
        // reversal: V3M_FIN_FeeHeadLedger.TransId of the adjustment, and its invoice
        public long? SourceLedgerId { get; set; }
        public long? InvoiceId { get; set; }
        [StringLength(30)]
        public string? PaymentMode { get; set; }
        [StringLength(100, ErrorMessage = "Payment reference cannot exceed 100 characters.")]
        public string? PaymentRef { get; set; }
        [StringLength(100, ErrorMessage = "Payee name cannot exceed 100 characters.")]
        public string? PayeeName { get; set; }
        [StringLength(200, ErrorMessage = "Reason cannot exceed 200 characters.")]
        public string? Reason { get; set; }
        // one key per Submit: the same key again (double click / retry) returns the first voucher
        [StringLength(50)]
        public string? RequestKey { get; set; }
        public string? CreatedBy { get; set; }
    }

    // payment of an approved advance refund
    public class PayAdvanceRefundRequest
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
        public long RequestId { get; set; }
        [StringLength(100, ErrorMessage = "Payment reference cannot exceed 100 characters.")]
        public string? PaymentRef { get; set; }
        public string? CreatedBy { get; set; }
    }

    public class StudentAdvanceAccountRequest
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
        public long SessionId { get; set; }
        [StringLength(50)]
        public string? StudentNo { get; set; }
    }

    public class StudentAdvanceAccount
    {
        public long StudentId { get; set; }
        public string? ControlNo { get; set; }
        public string? StudentName { get; set; }
        public string? FatherName { get; set; }
        public string? ClassSection { get; set; }
        public bool IsActive { get; set; }
        public decimal Advance { get; set; }
        public List<AdvanceAdjustmentLine> Adjustments { get; set; } = new();
        public List<AdvanceVoucher> Vouchers { get; set; } = new();
        public List<AdvanceOpenRequest> OpenRequests { get; set; } = new();
    }

    // dues cleared from the advance (ledger TransType ADJ)
    public class AdvanceAdjustmentLine
    {
        public long TransId { get; set; }
        public DateTime? TransDate { get; set; }
        public long? InvoiceId { get; set; }
        public string? InvoiceNo { get; set; }
        public string? FeeHeadName { get; set; }
        public int? MonthNo { get; set; }
        public decimal Amount { get; set; }
        public string? TransBy { get; set; }
        public string? ReversalNo { get; set; }
        public bool CanReverse { get; set; }
    }

    public class AdvanceVoucher
    {
        public string? VoucherNo { get; set; }
        public string? TransType { get; set; }
        public decimal Amount { get; set; }
        public DateTime CreatedDate { get; set; }
        public string? CreatedBy { get; set; }
        public string? PaymentMode { get; set; }
        public string? PaymentRef { get; set; }
        public string? PayeeName { get; set; }
        public string? Reason { get; set; }
        // transfer received from OtherStudent
        public bool IsIncoming { get; set; }
        public string? OtherStudent { get; set; }
        public string? OtherControlNo { get; set; }
    }

    public class AdvanceOpenRequest
    {
        public long RequestId { get; set; }
        public string? RequestType { get; set; }
        public string? Status { get; set; }
        public decimal? Amount { get; set; }
        public string? Summary { get; set; }
        public string? MakerName { get; set; }
        public DateTime CreatedDate { get; set; }
        public string? CheckerName { get; set; }
        public string? PaymentMode { get; set; }
        // refund approved, money not paid yet
        public bool CanPay => RequestType == FeeApproval.AdvanceRefund && Status == "APPROVED";
    }

    // ---------------- fee position report (V3M_FIN_UspGetFeePositionReport) ----------------
    public class FeePositionReportRequest
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
        public long SessionId { get; set; }
        public DateTime? FromDate { get; set; }
        public DateTime? ToDate { get; set; }
        public string? ClassCode { get; set; }
        // part of the student no. or name
        [StringLength(100)]
        public string? StudentNo { get; set; }
        // 0 = all
        public int FeeHeadId { get; set; }
    }

    public class FeePositionHeadRow
    {
        public long StudentId { get; set; }
        public string? ControlNo { get; set; }
        public string? StudentName { get; set; }
        public string? ClassSection { get; set; }
        public int HeadId { get; set; }
        public string? FeeHeadName { get; set; }
        public decimal Opening { get; set; }
        public decimal Dues { get; set; }
        // part of Dues; null = older version of the procedure without this column
        public decimal? LateFee { get; set; }
        public decimal Concession { get; set; }
        public decimal Received { get; set; }
        public decimal Closing { get; set; }
    }

    public class FeePositionAdvanceRow
    {
        public long StudentId { get; set; }
        public string? ControlNo { get; set; }
        public string? StudentName { get; set; }
        public string? ClassSection { get; set; }
        public decimal OpeningAdvance { get; set; }
        public decimal ClosingAdvance { get; set; }
    }

    public class FeePositionReportData
    {
        public List<FeePositionHeadRow> Heads { get; set; } = new();
        public List<FeePositionAdvanceRow> Advances { get; set; } = new();
        public List<FeePositionMovementRow> Movements { get; set; } = new();
        // ledger rows of the period (V3M_FIN_UspGetFeeTransactionList, same filters): "Transactions" tab and the student popup
        public List<FeeTransactionRow> Transactions { get; set; } = new();

        // one row per student (fee heads added up), in the order of the report; students with only an advance at the end
        public List<FeePositionStudentRow> ByStudent()
        {
            var rows = new List<FeePositionStudentRow>();
            var index = new Dictionary<long, FeePositionStudentRow>();

            FeePositionStudentRow Row(long id, string? no, string? name, string? cls)
            {
                if (!index.TryGetValue(id, out var row))
                {
                    row = new FeePositionStudentRow { StudentId = id, ControlNo = no, StudentName = name, ClassSection = cls };
                    index[id] = row;
                    rows.Add(row);
                }
                return row;
            }

            foreach (var h in Heads)
            {
                var row = Row(h.StudentId, h.ControlNo, h.StudentName, h.ClassSection);
                row.Opening += h.Opening;
                row.Dues += h.Dues;
                if (h.LateFee != null)
                    row.LateFee = (row.LateFee ?? 0) + h.LateFee;
                row.Concession += h.Concession;
                row.Received += h.Received;
                row.Closing += h.Closing;
            }
            foreach (var a in Advances)
            {
                var row = Row(a.StudentId, a.ControlNo, a.StudentName, a.ClassSection);
                row.OpeningAdvance = a.OpeningAdvance;
                row.ClosingAdvance = a.ClosingAdvance;
            }
            foreach (var m in Movements)
            {
                var row = Row(m.StudentId, m.ControlNo, m.StudentName, m.ClassSection);
                row.FromReceipts = m.FromReceipts;
                row.FromAdvance = m.FromAdvance;
                row.CashReceived = m.CashReceived;
                row.Refunded = m.Refunded;
                row.TransferNet = m.TransferNet;
            }
            return rows;
        }
    }

    // money of the period: Received = FromReceipts + FromAdvance;
    // closing advance = opening advance + AdvanceAdded - FromAdvance - Refunded + TransferNet
    public class FeePositionMovementRow
    {
        public long StudentId { get; set; }
        public string? ControlNo { get; set; }
        public string? StudentName { get; set; }
        public string? ClassSection { get; set; }
        public decimal FromReceipts { get; set; }
        public decimal FromAdvance { get; set; }
        public decimal CashReceived { get; set; }
        public decimal Refunded { get; set; }
        public decimal TransferNet { get; set; }
    }

    public class FeePositionStudentRow : FeePositionAdvanceRow
    {
        public decimal FromReceipts { get; set; }
        public decimal FromAdvance { get; set; }
        public decimal CashReceived { get; set; }
        public decimal Refunded { get; set; }
        public decimal TransferNet { get; set; }
        // paid by the parent or freed by a cancelled invoice, kept as student advance
        public decimal AdvanceAdded => CashReceived - FromReceipts;
        public decimal Opening { get; set; }
        public decimal Dues { get; set; }
        // late fee charged in the period, already inside Dues
        public decimal? LateFee { get; set; }
        public decimal Concession { get; set; }
        public decimal Received { get; set; }
        public decimal Closing { get; set; }
    }

    // ---------------- ledger rows behind the reports (V3M_FIN_UspGetFeeTransactionList) ----------------
    public class FeeTransactionRequest
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
        public long SessionId { get; set; }
        public long StudentId { get; set; }
        public DateTime? FromDate { get; set; }
        public DateTime? ToDate { get; set; }
        // rows of one audit trail entry (instead of the dates)
        public long? FromTransId { get; set; }
        public long? ToTransId { get; set; }
    }

    public class FeeTransactionRow
    {
        public long TransId { get; set; }
        public DateTime? TransDate { get; set; }
        public long StudentId { get; set; }
        public string? ControlNo { get; set; }
        public string? StudentName { get; set; }
        public string? ClassSection { get; set; }
        public string? InvoiceNo { get; set; }
        public string? ReceiptNo { get; set; }
        public string? FeeHeadName { get; set; }
        public int? MonthNo { get; set; }
        public string? TransType { get; set; }
        public decimal Debit { get; set; }
        public decimal Credit { get; set; }
        public string? Narration { get; set; }
        public string? TransBy { get; set; }

        public string TypeText => TransType switch
        {
            "DUE" => "Due",
            "CON" => "Concession",
            "RECV" => "Received",
            "ADJ" => "Adjusted from advance",
            "WO" => "Waive off",
            "LF" => "Late fee",
            "SB" => "Student advance",
            _ => TransType ?? ""
        };

        public string MonthName => MonthNo is >= 1 and <= 12
            ? System.Globalization.CultureInfo.InvariantCulture.DateTimeFormat.GetAbbreviatedMonthName(MonthNo.Value) : "";
    }

    // ---------------- reconciliation (V3M_FIN_UspGetFeeReconciliation) ----------------
    public class FeeReconciliationRequest
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
        public long SessionId { get; set; }
    }

    // Students / Invoices / Receipts hold only the rows that do not match
    public class FeeReconciliationData
    {
        public FeeReconciliationTotals Totals { get; set; } = new();
        public List<FeeReconciliationStudentRow> Students { get; set; } = new();
        public List<FeeReconciliationInvoiceRow> Invoices { get; set; } = new();
        public List<FeeReconciliationReceiptRow> Receipts { get; set; } = new();

        public bool AllOk => Students.Count == 0 && Invoices.Count == 0 && Receipts.Count == 0;
    }

    public class FeeReconciliationAmounts
    {
        public decimal LedgerDue { get; set; }
        public decimal InvoiceDue { get; set; }
        public decimal LedgerAdvance { get; set; }
        public decimal BalanceAdvance { get; set; }
        public decimal LedgerNet { get; set; }
        public decimal StudentLedgerNet { get; set; }
    }

    public class FeeReconciliationTotals : FeeReconciliationAmounts
    {
        public int Students { get; set; }
        public int Invoices { get; set; }
        public int Receipts { get; set; }
    }

    public class FeeReconciliationStudentRow : FeeReconciliationAmounts
    {
        public long StudentId { get; set; }
        public string? ControlNo { get; set; }
        public string? StudentName { get; set; }
        public string? ClassSection { get; set; }
    }

    public class FeeReconciliationInvoiceRow
    {
        public long InvoiceId { get; set; }
        public string? InvoiceNo { get; set; }
        public string? ControlNo { get; set; }
        public string? StudentName { get; set; }
        public bool IsCancelled { get; set; }
        public decimal LedgerDue { get; set; }
        public decimal InvoiceDue { get; set; }
        public decimal HeaderReceived { get; set; }
        public decimal LinesReceived { get; set; }
    }

    public class FeeReconciliationReceiptRow
    {
        public long ReceiptId { get; set; }
        public string? ReceiptNo { get; set; }
        public DateTime? ReceiptDate { get; set; }
        public string? ControlNo { get; set; }
        public string? StudentName { get; set; }
        public bool IsCancelled { get; set; }
        public decimal PaidAmount { get; set; }
        public decimal ExpectedAmount { get; set; }
        public decimal LedgerAmount { get; set; }
    }

    // ---------------- audit trail (V3M_FIN_UspGetFeeAuditTrail) ----------------
    public class FeeAuditTrailRequest
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
        public long SessionId { get; set; }
        public DateTime? FromDate { get; set; }
        public DateTime? ToDate { get; set; }
        // part of the student no. or name
        [StringLength(100)]
        public string? StudentNo { get; set; }
        [StringLength(30)]
        public string? EventType { get; set; }
    }

    public class FeeAuditTrailRow
    {
        public string? EventType { get; set; }
        public long StudentId { get; set; }
        public string? ControlNo { get; set; }
        public string? StudentName { get; set; }
        public string? ClassSection { get; set; }
        public long FirstTransId { get; set; }
        public long LastTransId { get; set; }
        public DateTime? RecordedDate { get; set; }
        public DateTime? TransDate { get; set; }
        public string? DocumentNo { get; set; }
        public decimal DueChange { get; set; }
        public decimal AdvanceChange { get; set; }
        public string? TransBy { get; set; }
        public string? ApprovedBy { get; set; }
        public string? Remarks { get; set; }

        public string EventText => FeeAuditEvent.Text(EventType);
    }

    // ---------------- one audit trail entry, table by table (V3M_FIN_UspGetFeeEventDetail) ----------------
    public class FeeEventDetailRequest
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
        public long SessionId { get; set; }
        public long StudentId { get; set; }
        public long FromTransId { get; set; }
        public long ToTransId { get; set; }
    }

    public class FeeEventTableRow
    {
        public int Seq { get; set; }
        public string? TableName { get; set; }
        public string? Action { get; set; }
        public string? DocumentNo { get; set; }
        public string? Detail { get; set; }
        public decimal Debit { get; set; }
        public decimal Credit { get; set; }
        public DateTime? RecordedOn { get; set; }
        public string? DoneBy { get; set; }

        public string TableText => TableName switch
        {
            "V3M_FIN_FeeHeadLedger" => "Fee head ledger",
            "V3M_FIN_MstInvoice" => "Invoice",
            "V3M_FIN_StudentReceiptMaster" => "Receipt",
            "V3M_Fin_StudentBalance" => "Student advance",
            "V3M_FIN_AdvanceTransaction" => "Advance voucher",
            "V3M_FIN_ApprovalRequest" => "Approval",
            _ => TableName ?? ""
        };
    }

    public static class FeeAuditEvent
    {
        public static readonly IReadOnlyDictionary<string, string> All = new Dictionary<string, string>
        {
            ["INVOICE_CREATE"] = "Invoice generated",
            ["INVOICE_EDIT"] = "Invoice edited",
            ["INVOICE_CANCEL"] = "Invoice cancelled",
            ["INVOICE_REOPEN"] = "Invoice reopened",
            ["CONCESSION"] = "Concession",
            ["WAIVE_OFF"] = "Waive off",
            ["RECEIPT_CREATE"] = "Fee received",
            ["RECEIPT_EDIT"] = "Receipt edited",
            ["RECEIPT_CANCEL"] = "Receipt cancelled",
            ["ADVANCE_ADJUST"] = "Advance adjusted",
            ["ADVANCE_REVERSAL"] = "Advance adjustment reversed",
            ["ADVANCE_TRANSFER"] = "Advance transferred",
            ["ADVANCE_REFUND"] = "Advance refunded",
            ["OTHER"] = "Other"
        };

        public static string Text(string? eventType) => eventType != null && All.TryGetValue(eventType, out var text) ? text : eventType ?? "";
    }
}
