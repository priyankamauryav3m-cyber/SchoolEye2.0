using System.ComponentModel.DataAnnotations;

namespace FeeMgt.DomainModel.Fee;

/// <summary>Every posting request carries a client-generated key so a double click or retry never posts twice.</summary>
public abstract class IdempotentRequest
{
    [Required, StringLength(120, MinimumLength = 8)]
    public string IdempotencyKey { get; set; } = Guid.NewGuid().ToString("N");
}

// ---------- Operation 1: challan creation ----------
public class ChallanLineInput
{
    [Range(1, int.MaxValue, ErrorMessage = "Select a fee head")] public int HeadId { get; set; }
    [Range(1, 12, ErrorMessage = "Month must be 1 to 12")] public int MonthNoFor { get; set; }
    [Range(typeof(decimal), "0.01", "99999999", ErrorMessage = "Amount must be greater than zero")] public decimal Amount { get; set; }
}

public class CreateChallanRequest : IdempotentRequest
{
    [Required(ErrorMessage = "Student is required")] public string StudentNo { get; set; } = string.Empty;
    [Required] public string ChallanType { get; set; } = "REGULAR";
    [Required] public DateTime ChallanDate { get; set; } = DateTime.Today;
    [Required] public DateTime DueDate { get; set; } = DateTime.Today.AddDays(10);
    public long? ReplacesChallanId { get; set; }
    public long? RelatedChallanId { get; set; }
    [StringLength(500)] public string? Remarks { get; set; }
    [MinLength(1, ErrorMessage = "Add at least one fee line")] public List<ChallanLineInput> Lines { get; set; } = new();
}

// ---------- Operation 2: challan amendment ----------
public class AmendLineInput
{
    [Range(1, int.MaxValue)] public int HeadId { get; set; }
    [Range(1, 12)] public int MonthNoFor { get; set; }
    [Range(typeof(decimal), "0", "99999999", ErrorMessage = "New amount cannot be negative")] public decimal NewAmount { get; set; }
}

public class AmendChallanRequest : IdempotentRequest
{
    [Range(1, long.MaxValue)] public long ChallanId { get; set; }
    [MinLength(1, ErrorMessage = "Change at least one line")] public List<AmendLineInput> Lines { get; set; } = new();
    [Required(ErrorMessage = "Reason is required")] public string ReasonCode { get; set; } = string.Empty;
    [StringLength(500)] public string? Remarks { get; set; }
    public DateTime? TransDate { get; set; }
}

// ---------- Operation 3: challan cancellation ----------
public class CancelChallanRequest : IdempotentRequest
{
    [Range(1, long.MaxValue)] public long ChallanId { get; set; }
    [Required(ErrorMessage = "Reason is required")] public string ReasonCode { get; set; } = string.Empty;
    [StringLength(500)] public string? Remarks { get; set; }
    public DateTime? TransDate { get; set; }
}

/// <summary>Operation 3b: the demand of a cancelled challan is restored, so it is due again.</summary>
public class ReopenChallanRequest : IdempotentRequest
{
    [Range(1, long.MaxValue)] public long ChallanId { get; set; }
    [Required(ErrorMessage = "Reason is required")] public string ReasonCode { get; set; } = string.Empty;
    [StringLength(500)] public string? Remarks { get; set; }
}

// ---------- Operation 4: receipt creation ----------
public class AllocationInput
{
    [Range(1, long.MaxValue)] public long ChallanLineId { get; set; }
    [Range(typeof(decimal), "0.01", "99999999")] public decimal Amount { get; set; }
}

public class CreateReceiptRequest : IdempotentRequest
{
    [Required(ErrorMessage = "Student is required")] public string StudentNo { get; set; } = string.Empty;
    [Required] public string Channel { get; set; } = "COUNTER";
    [Required] public string PaymentMode { get; set; } = "CASH";
    [StringLength(100)] public string? InstrumentRef { get; set; }
    [StringLength(100)] public string? BankTransId { get; set; }
    [StringLength(30)] public string? PaymentGateway { get; set; }
    [Required] public DateTime ReceiptDate { get; set; } = DateTime.Today;
    [Range(typeof(decimal), "0.01", "99999999", ErrorMessage = "Amount must be greater than zero")] public decimal Amount { get; set; }
    /// <summary>When true and no allocations are given, the oldest challan lines are paid first.</summary>
    public bool AutoAllocate { get; set; } = true;
    public List<AllocationInput> Allocations { get; set; } = new();
    [StringLength(500)] public string? Remark { get; set; }
}

// ---------- Operation 5: receipt correction ----------
public class ReviseReceiptRequest : IdempotentRequest
{
    [Range(1, long.MaxValue)] public long ReceiptId { get; set; }
    /// <summary>METADATA, MODE, DATE, PARTY, AMOUNT_UP, AMOUNT_DOWN or DISHONOUR.</summary>
    [Required] public string RevisionType { get; set; } = "METADATA";
    public string? FieldName { get; set; }
    [StringLength(200)] public string? NewValue { get; set; }
    public decimal? Amount { get; set; }
    [StringLength(200)] public string? EvidenceRef { get; set; }
    [Required(ErrorMessage = "Reason is required")] public string ReasonCode { get; set; } = string.Empty;
    [StringLength(500)] public string? Remarks { get; set; }
    public DateTime? TransDate { get; set; }
}

public class ReallocateRequest : IdempotentRequest
{
    [Range(1, long.MaxValue)] public long ReceiptId { get; set; }
    [Range(1, long.MaxValue, ErrorMessage = "Select the allocation to move")] public long FromAllocationId { get; set; }
    [Range(1, long.MaxValue, ErrorMessage = "Select the target line")] public long ToChallanLineId { get; set; }
    [Range(typeof(decimal), "0.01", "99999999")] public decimal Amount { get; set; }
    [Required(ErrorMessage = "Reason is required")] public string ReasonCode { get; set; } = string.Empty;
    [StringLength(500)] public string? Remarks { get; set; }
}

/// <summary>One fee line of a receipt edit: what this receipt pays on it before and after. 0 after = head removed, 0 before = head added.
/// ChallanLineId 0 with HeadId and MonthNoFor = a head that is on no challan; its demand is raised on a new challan in the same posting.</summary>
public class ReceiptEditLineInput
{
    [Range(0, long.MaxValue)] public long ChallanLineId { get; set; }
    public int? HeadId { get; set; }
    [Range(1, 12)] public int? MonthNoFor { get; set; }
    [Range(typeof(decimal), "0", "99999999")] public decimal OldAmount { get; set; }
    [Range(typeof(decimal), "0", "99999999", ErrorMessage = "Fee head amount cannot be negative")] public decimal NewAmount { get; set; }
    /// <summary>For a reduced or removed line: also take the unpaid part off the challan, so it is not due again.</summary>
    public bool RemoveDemand { get; set; }
}

/// <summary>Operation 5c: add / remove / change fee heads and raise or lower the receipt amount in one posting.</summary>
public class EditReceiptRequest : IdempotentRequest
{
    [Range(1, long.MaxValue)] public long ReceiptId { get; set; }
    [Range(typeof(decimal), "0.01", "99999999", ErrorMessage = "Amount must be greater than zero; cancel the receipt instead")] public decimal NewAmount { get; set; }
    /// <summary>Revision the maker was looking at; the posting is refused if the receipt changed since.</summary>
    [Range(1, int.MaxValue)] public int ExpectedRevisionNo { get; set; }
    /// <summary>Only the lines that change.</summary>
    public List<ReceiptEditLineInput> Lines { get; set; } = new();
    [StringLength(200)] public string? EvidenceRef { get; set; }
    [Required(ErrorMessage = "Reason is required")] public string ReasonCode { get; set; } = string.Empty;
    [StringLength(500)] public string? Remarks { get; set; }
}

/// <summary>Operation 5b: the full amount is returned, unused advance is removed and every challan the receipt paid is due again.</summary>
public class CancelReceiptRequest : IdempotentRequest
{
    [Range(1, long.MaxValue)] public long ReceiptId { get; set; }
    [Required(ErrorMessage = "Evidence of the money returned is required"), StringLength(200)] public string EvidenceRef { get; set; } = string.Empty;
    /// <summary>Cancelled challans this receipt had paid that become due again. Null = all except those already replaced by another challan.</summary>
    public List<long>? ReopenChallanIds { get; set; }
    [Required(ErrorMessage = "Reason is required")] public string ReasonCode { get; set; } = string.Empty;
    [StringLength(500)] public string? Remarks { get; set; }
}

// ---------- Operation 7: advance ----------
public class AdjustAdvanceRequest : IdempotentRequest
{
    [Required(ErrorMessage = "Student is required")] public string StudentNo { get; set; } = string.Empty;
    public long? ChallanId { get; set; }
    public decimal? Amount { get; set; }
    public List<AllocationInput> Items { get; set; } = new();
    [Required] public string ReasonCode { get; set; } = "ADVANCE_APPLIED";
    [StringLength(500)] public string? Remarks { get; set; }
}

public class ReverseAdjustmentRequest : IdempotentRequest
{
    [Range(1, long.MaxValue)] public long AdjustmentId { get; set; }
    [Required(ErrorMessage = "Reason is required")] public string ReasonCode { get; set; } = string.Empty;
    [StringLength(500)] public string? Remarks { get; set; }
}

public class TransferAdvanceRequest : IdempotentRequest
{
    [Required(ErrorMessage = "From student is required")] public string FromStudentNo { get; set; } = string.Empty;
    [Required(ErrorMessage = "To student is required")] public string ToStudentNo { get; set; } = string.Empty;
    [Range(typeof(decimal), "0.01", "99999999")] public decimal Amount { get; set; }
    [Required(ErrorMessage = "Reason is required")] public string ReasonCode { get; set; } = string.Empty;
    [StringLength(500)] public string? Remarks { get; set; }
}

// ---------- Operation 8: refunds ----------
public class RefundRequestInput
{
    [Required(ErrorMessage = "Student is required")] public string StudentNo { get; set; } = string.Empty;
    [Range(typeof(decimal), "0.01", "99999999")] public decimal Amount { get; set; }
    [Required] public string PaymentMode { get; set; } = "NEFT";
    [Required(ErrorMessage = "Beneficiary name is required"), StringLength(100)] public string BeneficiaryName { get; set; } = string.Empty;
    /// <summary>Masked reference only (for example XXXX1234). Never store the full account number here.</summary>
    [StringLength(100), RegularExpression(@"^[Xx*]*[0-9]{0,4}$|^$", ErrorMessage = "Enter a masked account (e.g. XXXX1234), not the full number")]
    public string? BeneficiaryAccountRef { get; set; }
    [Required(ErrorMessage = "Reason is required")] public string ReasonCode { get; set; } = string.Empty;
    [StringLength(500)] public string? Remarks { get; set; }
}

public class DecisionRequest
{
    public bool Approve { get; set; }
    [StringLength(500)] public string? Remarks { get; set; }
}

public class PayRefundRequest : IdempotentRequest
{
    [Required(ErrorMessage = "Payment reference is required"), StringLength(100)] public string PaymentRef { get; set; } = string.Empty;
    public DateTime? PaidDate { get; set; }
}

// ---------- Settlement, clearance, periods ----------
public class SettleGatewayRequest : IdempotentRequest
{
    [MinLength(1, ErrorMessage = "Select at least one receipt")] public List<long> ReceiptIds { get; set; } = new();
    [Required(ErrorMessage = "Settlement UTR is required"), StringLength(60)] public string UTRNo { get; set; } = string.Empty;
    [Required] public DateTime SettleDate { get; set; } = DateTime.Today;
    [Range(typeof(decimal), "0", "99999999")] public decimal Charges { get; set; }
}

public class ClearChequeRequest : IdempotentRequest
{
    [Range(1, long.MaxValue)] public long ReceiptId { get; set; }
    [Required] public DateTime ClearanceDate { get; set; } = DateTime.Today;
}

public class PeriodStatusRequest
{
    [Required] public DateTime PeriodStart { get; set; }
    [Required, RegularExpression("^(OPEN|CLOSED)$")] public string Status { get; set; } = "CLOSED";
}

public static class ApprovalTypes
{
    public const string ChallanAmend = "CHALLAN_AMEND";
    public const string ChallanCancel = "CHALLAN_CANCEL";
    public const string ChallanReopen = "CHALLAN_REOPEN";
    public const string ReceiptRevision = "RECEIPT_REVISION";
    public const string ReceiptReallocation = "RECEIPT_REALLOCATION";
    public const string ReceiptEdit = "RECEIPT_EDIT";
    public const string ReceiptCancel = "RECEIPT_CANCEL";
    public const string AdvanceAdjust = "ADVANCE_ADJUST";
    public const string AdvanceAdjustReversal = "ADVANCE_ADJUST_REVERSAL";
    public const string AdvanceTransfer = "ADVANCE_TRANSFER";
}

public static class FeeLookups
{
    public static readonly string[] PaymentModes = { "CASH", "UPI", "GATEWAY", "CARD", "CHEQUE", "DD", "NEFT", "RTGS", "IMPS" };
    public static readonly string[] RefundModes = { "NEFT", "RTGS", "IMPS", "UPI", "GATEWAY", "CHEQUE", "CASH" };
    public static readonly string[] Channels = { "COUNTER", "BANK", "GATEWAY" };
    public static readonly string[] ChallanTypes = { "REGULAR", "LATE_FEE", "MISC" };
    public static readonly string[] RevisionTypes = { "METADATA", "MODE", "DATE", "PARTY", "AMOUNT_UP", "AMOUNT_DOWN", "DISHONOUR" };
    // ASSUMPTION: reason codes are placeholders until SchoolEye's reason master is confirmed (Q-21).
    public static readonly string[] ReasonCodes =
    {
        "WRONG_AMOUNT", "WRONG_HEAD", "WRONG_MONTH", "CONCESSION", "SCHOLARSHIP", "TRANSPORT_STOPPED", "STUDENT_LEFT",
        "DUPLICATE", "WRONG_STUDENT", "WRONG_MODE", "WRONG_DATE", "BANK_MISMATCH", "CHEQUE_RETURNED", "ADVANCE_APPLIED",
        "SIBLING_TRANSFER", "EXCESS_PAID", "OTHER"
    };
    public static readonly string[] MonthNames = { "", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };
    /// <summary>Academic year order April to March.</summary>
    public static readonly int[] SessionMonths = { 4, 5, 6, 7, 8, 9, 10, 11, 12, 1, 2, 3 };
    public static string Month(int m) => m is >= 1 and <= 12 ? MonthNames[m] : "-";
}
