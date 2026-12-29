namespace FeeMgt.DomainModel.Fee;

// ---------- Masters ----------
public class FeeHeadDto
{
    public int HeadId { get; set; }
    public string HeadName { get; set; } = string.Empty;
    public int DisplayOrder { get; set; }
    public string IncomeAccountCode { get; set; } = string.Empty;
    public bool IsActive { get; set; }
}

public class GLAccountDto
{
    public string AccountCode { get; set; } = string.Empty;
    public string AccountName { get; set; } = string.Empty;
    public string AccountType { get; set; } = string.Empty;
    public string AccountRole { get; set; } = string.Empty;
    public bool IsPlaceholder { get; set; }
}

public class PostingPeriodDto
{
    public DateTime PeriodStart { get; set; }
    public DateTime PeriodEnd { get; set; }
    public string Status { get; set; } = string.Empty;
    public string? ClosedBy { get; set; }
    public DateTime? ClosedAtUtc { get; set; }
}

public class MastersDto
{
    public List<FeeHeadDto> Heads { get; set; } = new();
    public List<GLAccountDto> Accounts { get; set; } = new();
    public List<PostingPeriodDto> Periods { get; set; } = new();
}

// ---------- Students ----------
public class StudentDto
{
    public string StudentNo { get; set; } = string.Empty;
    public string StudentName { get; set; } = string.Empty;
    public string ClassCode { get; set; } = string.Empty;
    public string? Section { get; set; }
    public string? GuardianName { get; set; }
    public string? Mobile { get; set; }
    public bool UsesTransport { get; set; }
    public bool IsActive { get; set; }
    public decimal Outstanding { get; set; }
    public decimal Advance { get; set; }
}

public class StudentProfileDto
{
    public string StudentNo { get; set; } = string.Empty;
    public string StudentName { get; set; } = string.Empty;
    public string ClassCode { get; set; } = string.Empty;
    public string? Section { get; set; }
    public string? GuardianName { get; set; }
    public string? Mobile { get; set; }
    public bool UsesTransport { get; set; }
    public decimal Outstanding { get; set; }
    public decimal Advance { get; set; }
    public decimal GLReceivable { get; set; }
    public decimal GLAdvance { get; set; }
    public string ReconStatus { get; set; } = "OK";
    public decimal TotalCollected { get; set; }
    public decimal TotalRefunded { get; set; }
}

public class StudentAccountDto
{
    public StudentProfileDto? Profile { get; set; }
    public List<ChallanListItem> Challans { get; set; } = new();
    public List<ReceiptListItem> Receipts { get; set; } = new();
    public List<AdvanceLotDto> Lots { get; set; } = new();
    public List<StudentLedgerRow> Statement { get; set; } = new();
    public List<RefundDto> Refunds { get; set; } = new();
    public List<AdjustmentDto> Adjustments { get; set; } = new();
}

// ---------- Challans ----------
public class ChallanListItem
{
    public long ChallanId { get; set; }
    public string ChallanNo { get; set; } = string.Empty;
    public string StudentNo { get; set; } = string.Empty;
    public string? StudentName { get; set; }
    public string? ClassCode { get; set; }
    public string ChallanType { get; set; } = string.Empty;
    public DateTime ChallanDate { get; set; }
    public DateTime DueDate { get; set; }
    public string Status { get; set; } = string.Empty;
    public int CurrentVersion { get; set; }
    public decimal Demand { get; set; }
    public decimal Paid { get; set; }
    public decimal Outstanding { get; set; }
    public int TotalCount { get; set; }
}

public class ChallanHeaderDto
{
    public long ChallanId { get; set; }
    public string ChallanNo { get; set; } = string.Empty;
    public int GroupCode { get; set; }
    public int BranchCode { get; set; }
    public string SessionFor { get; set; } = string.Empty;
    public string StudentNo { get; set; } = string.Empty;
    public string? StudentName { get; set; }
    public string? ClassCode { get; set; }
    public string ChallanType { get; set; } = string.Empty;
    public DateTime ChallanDate { get; set; }
    public DateTime DueDate { get; set; }
    public string Status { get; set; } = string.Empty;
    public int CurrentVersion { get; set; }
    public long? ReplacesChallanId { get; set; }
    public string? ReplacesChallanNo { get; set; }
    public long? RelatedChallanId { get; set; }
    public string? RelatedChallanNo { get; set; }
    public string? CreatedBy { get; set; }
    public long CreatedFinancialEventId { get; set; }
}

public class ChallanLineDto
{
    public long ChallanLineId { get; set; }
    public int HeadId { get; set; }
    public string? HeadName { get; set; }
    public int MonthNoFor { get; set; }
    public int DisplayOrder { get; set; }
    public decimal OriginalAmount { get; set; }
    public decimal Demand { get; set; }
    public decimal PaidFromReceipts { get; set; }
    public decimal PaidFromAdvance { get; set; }
    public decimal Outstanding { get; set; }
}

public class AllocationDto
{
    public long AllocationId { get; set; }
    public string FundingType { get; set; } = string.Empty;
    public long ChallanId { get; set; }
    public string? ChallanNo { get; set; }
    public long ChallanLineId { get; set; }
    public int HeadId { get; set; }
    public string? HeadName { get; set; }
    public int MonthNoFor { get; set; }
    public decimal AllocatedAmount { get; set; }
    public decimal ReleasedAmount { get; set; }
    public decimal ActiveAmount { get; set; }
    public long? ReceiptId { get; set; }
    public string? ReceiptNo { get; set; }
    public long? SourceLotId { get; set; }
    public string? AdjustmentNo { get; set; }
    public string? StudentNo { get; set; }
    public string AllocationKind { get; set; } = string.Empty;
    public DateTime? TransDate { get; set; }
}

public class AmendmentRowDto
{
    public long AmendmentId { get; set; }
    public string AmendmentNo { get; set; } = string.Empty;
    public int FromVersion { get; set; }
    public int ToVersion { get; set; }
    public string ReasonCode { get; set; } = string.Empty;
    public string? Remarks { get; set; }
    public string MakerId { get; set; } = string.Empty;
    public string? CheckerId { get; set; }
    public DateTime CreatedAtUtc { get; set; }
    public int HeadId { get; set; }
    public int MonthNoFor { get; set; }
    public decimal OldAmount { get; set; }
    public decimal NewAmount { get; set; }
    public decimal DeltaAmount { get; set; }
    public decimal ReleasedToAdvance { get; set; }
}

public class CancellationDto
{
    public long CancellationId { get; set; }
    public string CancellationNo { get; set; } = string.Empty;
    public string ReasonCode { get; set; } = string.Empty;
    public string? Remarks { get; set; }
    public string MakerId { get; set; } = string.Empty;
    public string? CheckerId { get; set; }
    public decimal ReleasedToAdvance { get; set; }
    public DateTime CreatedAtUtc { get; set; }
    public long FinancialEventId { get; set; }
    /// <summary>Event that reopened the challan; null while it is still cancelled.</summary>
    public long? ReopenedFinancialEventId { get; set; }
    /// <summary>Demand that reopening would restore.</summary>
    public decimal? Demand { get; set; }
    public string? DuplicateOf { get; set; }
}

/// <summary>A cancelled challan that this receipt had paid.</summary>
public class ReopenableChallanDto
{
    public long ChallanId { get; set; }
    public string ChallanNo { get; set; } = string.Empty;
    public string StudentNo { get; set; } = string.Empty;
    public decimal Demand { get; set; }
    /// <summary>Active challan that already demands one of the same heads and months; reopening would charge it twice.</summary>
    public string? DuplicateOf { get; set; }
    public decimal PaidByThisReceipt { get; set; }
}

public class ChallanDetailDto
{
    public ChallanHeaderDto? Header { get; set; }
    public List<ChallanLineDto> Lines { get; set; } = new();
    public List<AllocationDto> Allocations { get; set; } = new();
    public List<AmendmentRowDto> Amendments { get; set; } = new();
    public CancellationDto? Cancellation { get; set; }
}

public class OpenLineDto
{
    public long ChallanLineId { get; set; }
    public long ChallanId { get; set; }
    public string ChallanNo { get; set; } = string.Empty;
    public DateTime ChallanDate { get; set; }
    public DateTime DueDate { get; set; }
    public int HeadId { get; set; }
    public string? HeadName { get; set; }
    public int MonthNoFor { get; set; }
    public int DisplayOrder { get; set; }
    public decimal Demand { get; set; }
    public decimal Paid { get; set; }
    public decimal Outstanding { get; set; }
}

// ---------- Receipts ----------
public class ReceiptListItem
{
    public long ReceiptId { get; set; }
    public string ReceiptNo { get; set; } = string.Empty;
    public DateTime ReceiptDate { get; set; }
    public string StudentNo { get; set; } = string.Empty;
    public string? StudentName { get; set; }
    public string? ClassCode { get; set; }
    public string Channel { get; set; } = string.Empty;
    public string PaymentMode { get; set; } = string.Empty;
    public string? InstrumentRef { get; set; }
    public string? BankTransId { get; set; }
    public decimal OriginalAmount { get; set; }
    public decimal CurrentAmount { get; set; }
    public string Status { get; set; } = string.Empty;
    public int RevisionNo { get; set; }
    public string ClearanceStatus { get; set; } = string.Empty;
    public DateTime? SettleDate { get; set; }
    public string? UTRNo { get; set; }
    public string? CreatedBy { get; set; }
    public int TotalCount { get; set; }
}

public class ReceiptHeaderDto : ReceiptListItem
{
    public int GroupCode { get; set; }
    public int BranchCode { get; set; }
    public string SessionFor { get; set; } = string.Empty;
    public string CashAccountCode { get; set; } = string.Empty;
    public string? CashAccountName { get; set; }
    public string? PaymentGateway { get; set; }
    public string? Remark { get; set; }
    public DateTime? ClearanceDate { get; set; }
    public long FinancialEventId { get; set; }
}

public class ReceiptRevisionDto
{
    public long RevisionId { get; set; }
    public int RevisionNo { get; set; }
    public string RevisionType { get; set; } = string.Empty;
    public string FieldName { get; set; } = string.Empty;
    public string? OldValue { get; set; }
    public string? NewValue { get; set; }
    public decimal AmountDelta { get; set; }
    public string? EvidenceRef { get; set; }
    public string ReasonCode { get; set; } = string.Empty;
    public string? Remarks { get; set; }
    public string MakerId { get; set; } = string.Empty;
    public string? CheckerId { get; set; }
    public string Status { get; set; } = string.Empty;
    public long? FinancialEventId { get; set; }
    public DateTime CreatedAtUtc { get; set; }
}

public class ReceiptConservationDto
{
    public decimal CurrentAmount { get; set; }
    public decimal DirectAllocated { get; set; }
    public decimal AllocatedFromAdvance { get; set; }
    public decimal AdvanceRemaining { get; set; }
    public decimal Refunded { get; set; }
    public decimal Difference { get; set; }
}

public class ReceiptDetailDto
{
    public ReceiptHeaderDto? Header { get; set; }
    public List<AllocationDto> Allocations { get; set; } = new();
    public List<ReceiptRevisionDto> Revisions { get; set; } = new();
    public List<AdvanceLotDto> Lots { get; set; } = new();
    public ReceiptConservationDto? Conservation { get; set; }
    public List<ReopenableChallanDto> ReopenableChallans { get; set; } = new();
}

/// <summary>A fee line the receipt edit screen can change.</summary>
public class ReceiptEditLineDto
{
    public long ChallanLineId { get; set; }
    public long ChallanId { get; set; }
    public string ChallanNo { get; set; } = string.Empty;
    public int HeadId { get; set; }
    public string? HeadName { get; set; }
    public int MonthNoFor { get; set; }
    public decimal Demand { get; set; }
    public decimal Outstanding { get; set; }
    public decimal PaidByThisReceipt { get; set; }
    /// <summary>The challan was raised by a receipt edit, so removing the head normally removes the fee too.</summary>
    public bool AddedByReceiptEdit { get; set; }
}

// ---------- Advance ----------
public class AdvanceLotDto
{
    public long LotId { get; set; }
    public string StudentNo { get; set; } = string.Empty;
    public string? StudentName { get; set; }
    public string OriginType { get; set; } = string.Empty;
    public long SourceReceiptId { get; set; }
    public string? SourceReceiptNo { get; set; }
    public string? ProvenanceChallanNo { get; set; }
    public int? ProvenanceHeadId { get; set; }
    public int? ProvenanceMonthNo { get; set; }
    public decimal OriginalAmount { get; set; }
    public decimal RemainingAmount { get; set; }
    public DateTime? CreatedOn { get; set; }
}

public class AdjustmentDto
{
    public long AdjustmentId { get; set; }
    public string AdjustmentNo { get; set; } = string.Empty;
    public string StudentNo { get; set; } = string.Empty;
    public string? StudentName { get; set; }
    public decimal Amount { get; set; }
    public bool IsReversal { get; set; }
    public long? ReversalOfAdjustmentId { get; set; }
    public string? ReversalOfNo { get; set; }
    public string? ReasonCode { get; set; }
    public string MakerId { get; set; } = string.Empty;
    public string? CheckerId { get; set; }
    public DateTime TransDate { get; set; }
    public decimal ActiveAmount { get; set; }
}

public class TransferDto
{
    public long TransferId { get; set; }
    public string TransferNo { get; set; } = string.Empty;
    public string FromStudentNo { get; set; } = string.Empty;
    public string ToStudentNo { get; set; } = string.Empty;
    public decimal Amount { get; set; }
    public string ReasonCode { get; set; } = string.Empty;
    public string MakerId { get; set; } = string.Empty;
    public string? CheckerId { get; set; }
    public string Status { get; set; } = string.Empty;
    public DateTime TransDate { get; set; }
}

// ---------- Refunds ----------
public class RefundDto
{
    public long RefundId { get; set; }
    public string RequestNo { get; set; } = string.Empty;
    public string? RefundNo { get; set; }
    public string StudentNo { get; set; } = string.Empty;
    public string? StudentName { get; set; }
    public decimal Amount { get; set; }
    public string PaymentMode { get; set; } = string.Empty;
    public string? BeneficiaryName { get; set; }
    public string? BeneficiaryAccountRef { get; set; }
    public string Status { get; set; } = string.Empty;
    public string ReasonCode { get; set; } = string.Empty;
    public string? Remarks { get; set; }
    public string RequestedBy { get; set; } = string.Empty;
    public DateTime RequestedAtUtc { get; set; }
    public string? ApprovedBy { get; set; }
    public DateTime? ApprovedAtUtc { get; set; }
    public string? PaymentRef { get; set; }
    public DateTime? PaidAtUtc { get; set; }
    public long? FinancialEventId { get; set; }
    public decimal AvailableAdvance { get; set; }
}

// ---------- Approvals ----------
public class ApprovalDto
{
    public long RequestId { get; set; }
    public string SessionFor { get; set; } = string.Empty;
    public string? StudentNo { get; set; }
    public string RequestType { get; set; } = string.Empty;
    public string? DocumentRef { get; set; }
    public string Summary { get; set; } = string.Empty;
    public decimal? Amount { get; set; }
    public string MakerId { get; set; } = string.Empty;
    public DateTime RequestedAtUtc { get; set; }
    public string Status { get; set; } = string.Empty;
    public string? CheckerId { get; set; }
    public DateTime? DecidedAtUtc { get; set; }
    public string? DecisionRemarks { get; set; }
    public long? FinancialEventId { get; set; }
    public string? ResultMessage { get; set; }
}

/// <summary>Row returned by Usp_FEE_ClaimApproval.</summary>
public class ApprovalClaim
{
    public long RequestId { get; set; }
    public int GroupCode { get; set; }
    public int BranchCode { get; set; }
    public string SessionFor { get; set; } = string.Empty;
    public string? StudentNo { get; set; }
    public string RequestType { get; set; } = string.Empty;
    public string? DocumentRef { get; set; }
    public string Summary { get; set; } = string.Empty;
    public decimal? Amount { get; set; }
    public string PayloadJson { get; set; } = string.Empty;
    public string IdempotencyKey { get; set; } = string.Empty;
    public string MakerId { get; set; } = string.Empty;
}

// ---------- Ledgers ----------
public class FeeHeadLedgerRow
{
    public long TransId { get; set; }
    public DateTime TransDate { get; set; }
    public string StudentNo { get; set; } = string.Empty;
    public string Bucket { get; set; } = string.Empty;
    public int HeadId { get; set; }
    public string? HeadName { get; set; }
    public int MonthNoFor { get; set; }
    public decimal Amount { get; set; }
    public string CrDr { get; set; } = string.Empty;
    public string TransType { get; set; } = string.Empty;
    public string? ChallanNo { get; set; }
    public string? ReceiptNo { get; set; }
    public long? AllocationId { get; set; }
    public long? AdvanceTxnId { get; set; }
    public long? ReversalOfTransId { get; set; }
    public string? Narration { get; set; }
    public long FinancialEventId { get; set; }
    public string? SourceDocumentType { get; set; }
    public long? GLJournalId { get; set; }
    public string? TransBy { get; set; }
    public string? ApprovedBy { get; set; }
    public int TotalCount { get; set; }
}

public class StudentLedgerRow
{
    public long StudentLedgerId { get; set; }
    public DateTime TransDate { get; set; }
    public string? StudentNo { get; set; }
    public string? EventType { get; set; }
    public string? SourceDocumentType { get; set; }
    public string SubAccount { get; set; } = string.Empty;
    public string CrDr { get; set; } = string.Empty;
    public decimal Amount { get; set; }
    public decimal BalanceBefore { get; set; }
    public decimal BalanceAfter { get; set; }
    public string? ChallanNo { get; set; }
    public string? ReceiptNo { get; set; }
    public string? Narration { get; set; }
    public long FinancialEventId { get; set; }
    public int TotalCount { get; set; }
}

public class AdvanceLedgerRow
{
    public long AdvanceTxnId { get; set; }
    public DateTime TransDate { get; set; }
    public string StudentNo { get; set; } = string.Empty;
    public long LotId { get; set; }
    public string CrDr { get; set; } = string.Empty;
    public decimal Amount { get; set; }
    public string TransType { get; set; } = string.Empty;
    public decimal AvailableBefore { get; set; }
    public decimal AvailableAfter { get; set; }
    public string? SourceReceiptNo { get; set; }
    public long? AllocationId { get; set; }
    public long? ReleaseId { get; set; }
    public long? RefundId { get; set; }
    public long? TransferId { get; set; }
    public string? Narration { get; set; }
    public long FinancialEventId { get; set; }
    public int TotalCount { get; set; }
}

public class JournalDto
{
    public long GLJournalId { get; set; }
    public string JournalNo { get; set; } = string.Empty;
    public DateTime PostingDate { get; set; }
    public string? Memo { get; set; }
    public string Status { get; set; } = string.Empty;
    public long FinancialEventId { get; set; }
    public string EventType { get; set; } = string.Empty;
    public string? StudentNo { get; set; }
    public decimal TotalDebit { get; set; }
    public decimal TotalCredit { get; set; }
    public bool IsTallySynced { get; set; }
    public int TotalCount { get; set; }
}

public class JournalLineDto
{
    public string? JournalNo { get; set; }
    public DateTime? PostingDate { get; set; }
    public int LineNumber { get; set; }
    public string AccountCode { get; set; } = string.Empty;
    public string AccountName { get; set; } = string.Empty;
    public decimal Debit { get; set; }
    public decimal Credit { get; set; }
    public string? StudentNo { get; set; }
    public int? HeadId { get; set; }
    public int? MonthNoFor { get; set; }
    public string? Narration { get; set; }
}

public class TrialBalanceRow
{
    public string AccountCode { get; set; } = string.Empty;
    public string AccountName { get; set; } = string.Empty;
    public string AccountType { get; set; } = string.Empty;
    public string AccountRole { get; set; } = string.Empty;
    public decimal TotalDebit { get; set; }
    public decimal TotalCredit { get; set; }
    public decimal NetDebit { get; set; }
}

public class EventDto
{
    public long FinancialEventId { get; set; }
    public int GroupCode { get; set; }
    public int BranchCode { get; set; }
    public string EventType { get; set; } = string.Empty;
    public string SourceDocumentType { get; set; } = string.Empty;
    public long SourceDocumentId { get; set; }
    public string? StudentNo { get; set; }
    public DateTime TransDate { get; set; }
    public DateTime PostingDate { get; set; }
    public string? ReasonCode { get; set; }
    public string? Remarks { get; set; }
    public string MakerId { get; set; } = string.Empty;
    public string? CheckerId { get; set; }
    public string? EnteredVia { get; set; }
    public DateTime CreatedAtUtc { get; set; }
    public string? IdempotencyKey { get; set; }
    public int TotalCount { get; set; }
}

public class EventDetailDto
{
    public EventDto? Event { get; set; }
    public List<FeeHeadLedgerRow> FeeHeadRows { get; set; } = new();
    public List<StudentLedgerRow> StudentRows { get; set; } = new();
    public List<AdvanceLedgerRow> AdvanceRows { get; set; } = new();
    public List<JournalLineDto> GLLines { get; set; } = new();
}

public class StudentPositionDto
{
    public string StudentNo { get; set; } = string.Empty;
    public string? StudentName { get; set; }
    public decimal FHL_Receivable { get; set; }
    public decimal SL_Receivable { get; set; }
    public decimal GL_Receivable { get; set; }
    public decimal Challan_Outstanding { get; set; }
    public decimal Cache_Receivable { get; set; }
    public decimal FHL_Advance { get; set; }
    public decimal SL_Advance { get; set; }
    public decimal AL_Available { get; set; }
    public decimal Lots_Remaining { get; set; }
    public decimal GL_Advance { get; set; }
    public decimal Cache_Advance { get; set; }
    public string ReconStatus { get; set; } = string.Empty;
}

public class UnbalancedJournalDto
{
    public long GLJournalId { get; set; }
    public string JournalNo { get; set; } = string.Empty;
    public string Status { get; set; } = string.Empty;
    public decimal? TotalDebit { get; set; }
    public decimal? TotalCredit { get; set; }
}

public class CollectionSummaryDto
{
    public decimal Collections { get; set; }
    public decimal Refunds { get; set; }
    public decimal NetCollections { get; set; }
    public decimal CashTypeBalance { get; set; }
    public string ReconStatus { get; set; } = string.Empty;
}

public class ReceiptBreakDto
{
    public long ReceiptId { get; set; }
    public string ReceiptNo { get; set; } = string.Empty;
    public string StudentNo { get; set; } = string.Empty;
    public decimal CurrentAmount { get; set; }
    public decimal Difference { get; set; }
}

public class EventBreakDto
{
    public long FinancialEventId { get; set; }
    public string EventType { get; set; } = string.Empty;
    public string ReconStatus { get; set; } = string.Empty;
}

public class CancelledAllocatedDto
{
    public long ChallanId { get; set; }
    public string ChallanNo { get; set; } = string.Empty;
    public decimal StillAllocated { get; set; }
}

public class ReconciliationDto
{
    public List<StudentPositionDto> Positions { get; set; } = new();
    public List<UnbalancedJournalDto> UnbalancedJournals { get; set; } = new();
    public CollectionSummaryDto? Collections { get; set; }
    public List<ReceiptBreakDto> ReceiptBreaks { get; set; } = new();
    public List<EventBreakDto> EventBreaks { get; set; } = new();
    public List<CancelledAllocatedDto> CancelledWithAllocation { get; set; } = new();
    public bool AllOk => Positions.All(p => p.ReconStatus == "OK") && UnbalancedJournals.Count == 0
        && (Collections is null || Collections.ReconStatus == "OK") && ReceiptBreaks.Count == 0
        && EventBreaks.Count == 0 && CancelledWithAllocation.Count == 0;
}

// ---------- Settlement ----------
public class PendingSettlementDto
{
    public long ReceiptId { get; set; }
    public string ReceiptNo { get; set; } = string.Empty;
    public DateTime ReceiptDate { get; set; }
    public string StudentNo { get; set; } = string.Empty;
    public string? StudentName { get; set; }
    public string PaymentMode { get; set; } = string.Empty;
    public string? BankTransId { get; set; }
    public string? InstrumentRef { get; set; }
    public decimal CurrentAmount { get; set; }
}

public class PendingClearingDto
{
    public List<PendingSettlementDto> GatewayUnsettled { get; set; } = new();
    public List<PendingSettlementDto> ChequesPending { get; set; } = new();
}

// ---------- Dashboard ----------
public class DashboardKpi
{
    public decimal TotalDemand { get; set; }
    public decimal TotalCollected { get; set; }
    public decimal CollectedToday { get; set; }
    public decimal CollectedThisMonth { get; set; }
    public decimal TotalOutstanding { get; set; }
    public decimal AdvanceHeld { get; set; }
    public decimal RefundsPaid { get; set; }
    public int PendingApprovals { get; set; }
    public int PendingRefunds { get; set; }
    public decimal UnsettledGateway { get; set; }
    public decimal UnclearedCheques { get; set; }
    public int StudentsWithDues { get; set; }
    public int ReconMismatches { get; set; }
    public int OverdueChallans { get; set; }
}

public class ModeAmount { public string PaymentMode { get; set; } = string.Empty; public int Receipts { get; set; } public decimal Amount { get; set; } }
public class DayAmount { public DateTime Day { get; set; } public decimal Amount { get; set; } }
public class MonthDemand { public int MonthNoFor { get; set; } public decimal Demand { get; set; } public decimal Collected { get; set; } public decimal Outstanding { get; set; } }
public class TopDue { public string StudentNo { get; set; } = string.Empty; public string? StudentName { get; set; } public string? ClassCode { get; set; } public decimal Outstanding { get; set; } public decimal Advance { get; set; } }
public class HeadAmount { public int HeadId { get; set; } public string? HeadName { get; set; } public decimal Amount { get; set; } }

public class DashboardDto
{
    public DashboardKpi Kpi { get; set; } = new();
    public List<ModeAmount> ByMode { get; set; } = new();
    public List<DayAmount> Daily { get; set; } = new();
    public List<MonthDemand> ByMonth { get; set; } = new();
    public List<TopDue> TopDues { get; set; } = new();
    public List<EventDto> RecentEvents { get; set; } = new();
    public List<HeadAmount> ByHead { get; set; } = new();
}
