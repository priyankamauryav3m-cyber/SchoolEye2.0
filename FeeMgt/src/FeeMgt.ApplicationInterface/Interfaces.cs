using FeeMgt.DomainModel.Common;
using FeeMgt.DomainModel.Fee;

namespace FeeMgt.ApplicationInterface;

/// <summary>Supplies the authenticated tenant and user (from token claims).</summary>
public interface ICurrentUser
{
    TenantContext Tenant { get; }
}

// ======================= Repositories (one method per stored procedure) =======================

public interface IMasterRepository
{
    Task<MastersDto> GetMastersAsync(int groupCode, int branchCode);
    Task<PostingResult> SetPeriodStatusAsync(TenantContext t, PeriodStatusRequest r);
}

public interface IStudentRepository
{
    Task<List<StudentDto>> SearchAsync(TenantContext t, string? search);
    Task<StudentAccountDto> GetAccountAsync(TenantContext t, string studentNo);
    Task<List<OpenLineDto>> GetOpenLinesAsync(TenantContext t, string studentNo);
}

public interface IChallanRepository
{
    Task<List<ChallanListItem>> GetChallansAsync(TenantContext t, string? studentNo, string? status, DateTime? from, DateTime? to, string? search, int pageNo, int pageSize);
    Task<ChallanDetailDto> GetDetailAsync(long challanId);
    Task<PostingResult> CreateAsync(TenantContext t, CreateChallanRequest r);
    Task<PostingResult> AmendAsync(AmendChallanRequest r, string makerId, string checkerId, string idempotencyKey);
    Task<PostingResult> CancelAsync(CancelChallanRequest r, string makerId, string checkerId, string idempotencyKey);
    Task<PostingResult> ReopenAsync(ReopenChallanRequest r, string makerId, string checkerId, string idempotencyKey);
}

public interface IReceiptRepository
{
    Task<List<ReceiptListItem>> GetReceiptsAsync(TenantContext t, string? studentNo, string? mode, string? status, DateTime? from, DateTime? to, string? search, int pageNo, int pageSize);
    Task<ReceiptDetailDto> GetDetailAsync(long receiptId);
    Task<PostingResult> CreateAsync(TenantContext t, CreateReceiptRequest r);
    Task<PostingResult> ReviseAsync(ReviseReceiptRequest r, string makerId, string? checkerId, string idempotencyKey);
    Task<PostingResult> ReallocateAsync(ReallocateRequest r, string makerId, string checkerId, string idempotencyKey);
    Task<List<ReceiptEditLineDto>> GetEditLinesAsync(TenantContext t, long receiptId);
    Task<PostingResult> EditAsync(EditReceiptRequest r, string makerId, string checkerId, string idempotencyKey);
    Task<PostingResult> CancelAsync(CancelReceiptRequest r, string makerId, string checkerId, string idempotencyKey);
}

public interface IAdvanceRepository
{
    Task<List<AdvanceLotDto>> GetLotsAsync(TenantContext t, string? studentNo, bool onlyOpen);
    Task<List<AdjustmentDto>> GetAdjustmentsAsync(TenantContext t, string? studentNo);
    Task<List<TransferDto>> GetTransfersAsync(TenantContext t);
    Task<PostingResult> AdjustAsync(int groupCode, int branchCode, string sessionFor, AdjustAdvanceRequest r, string makerId, string checkerId, string idempotencyKey);
    Task<PostingResult> ReverseAdjustmentAsync(ReverseAdjustmentRequest r, string makerId, string checkerId, string idempotencyKey);
    Task<PostingResult> TransferAsync(int groupCode, int branchCode, string sessionFor, TransferAdvanceRequest r, string makerId, string checkerId, string idempotencyKey);
}

public interface IRefundRepository
{
    Task<List<RefundDto>> GetRefundsAsync(TenantContext t, string? status, string? studentNo);
    Task<PostingResult> RequestAsync(TenantContext t, RefundRequestInput r);
    Task<PostingResult> DecideAsync(TenantContext t, long refundId, DecisionRequest r);
    Task<PostingResult> PayAsync(TenantContext t, long refundId, PayRefundRequest r);
}

public interface IApprovalRepository
{
    Task<List<ApprovalDto>> GetApprovalsAsync(TenantContext t, string? status);
    Task<PostingResult> SubmitAsync(TenantContext t, string? studentNo, string requestType, string? documentRef, string summary, decimal? amount, string payloadJson, string idempotencyKey);
    Task<(PostingResult Result, ApprovalClaim? Claim)> ClaimAsync(long requestId, string checkerId);
    Task<PostingResult> CompleteAsync(long requestId, string checkerId, string status, string? remarks, long? financialEventId, string? resultMessage);
}

public interface ILedgerRepository
{
    Task<List<FeeHeadLedgerRow>> GetFeeHeadLedgerAsync(TenantContext t, string? studentNo, long? challanId, DateTime? from, DateTime? to, string? transType, int pageNo, int pageSize);
    Task<List<StudentLedgerRow>> GetStudentLedgerAsync(TenantContext t, string? studentNo, int pageNo, int pageSize);
    Task<List<AdvanceLedgerRow>> GetAdvanceLedgerAsync(TenantContext t, string? studentNo, int pageNo, int pageSize);
    Task<List<JournalDto>> GetJournalsAsync(TenantContext t, DateTime? from, DateTime? to, string? accountCode, int pageNo, int pageSize);
    Task<List<JournalLineDto>> GetJournalLinesAsync(TenantContext t, long journalId);
    Task<List<TrialBalanceRow>> GetTrialBalanceAsync(TenantContext t, DateTime? asOf);
    Task<ReconciliationDto> GetReconciliationAsync(TenantContext t);
    Task<List<EventDto>> GetEventsAsync(TenantContext t, string? studentNo, string? eventType, DateTime? from, DateTime? to, int pageNo, int pageSize);
    Task<EventDetailDto> GetEventDetailAsync(long financialEventId);
    Task<DashboardDto> GetDashboardAsync(TenantContext t, DateTime? asOf);
}

public interface IFeeReportRepository
{
    Task<FeePositionReportDto> GetFeePositionAsync(TenantContext t, FeePositionFilter f);
}

public interface ISettlementRepository
{
    Task<PendingClearingDto> GetPendingAsync(TenantContext t);
    Task<PostingResult> SettleAsync(TenantContext t, SettleGatewayRequest r);
    Task<PostingResult> ClearChequeAsync(TenantContext t, ClearChequeRequest r);
}

// ======================= Services (business flow, tenant scoping, maker-checker) =======================

public interface IAuthService
{
    LoginResponse? ValidateUser(LoginRequest request);
}

public interface IStudentService
{
    Task<List<StudentDto>> SearchAsync(string? search);
    Task<StudentAccountDto> GetAccountAsync(string studentNo);
    Task<List<OpenLineDto>> GetOpenLinesAsync(string studentNo);
}

public interface IChallanService
{
    Task<List<ChallanListItem>> GetChallansAsync(string? studentNo, string? status, DateTime? from, DateTime? to, string? search, int pageNo, int pageSize);
    Task<ChallanDetailDto?> GetDetailAsync(long challanId);
    Task<PostingResult> CreateAsync(CreateChallanRequest r);
    Task<PostingResult> SubmitAmendmentAsync(AmendChallanRequest r);
    Task<PostingResult> SubmitCancellationAsync(CancelChallanRequest r);
    Task<PostingResult> SubmitReopeningAsync(ReopenChallanRequest r);
}

public interface IReceiptService
{
    Task<List<ReceiptListItem>> GetReceiptsAsync(string? studentNo, string? mode, string? status, DateTime? from, DateTime? to, string? search, int pageNo, int pageSize);
    Task<ReceiptDetailDto?> GetDetailAsync(long receiptId);
    Task<PostingResult> CreateAsync(CreateReceiptRequest r);
    /// <summary>METADATA posts immediately; every money-changing revision goes to the approval queue.</summary>
    Task<PostingResult> ReviseAsync(ReviseReceiptRequest r);
    Task<PostingResult> SubmitReallocationAsync(ReallocateRequest r);
    Task<List<ReceiptEditLineDto>> GetEditLinesAsync(long receiptId);
    Task<PostingResult> SubmitEditAsync(EditReceiptRequest r);
    Task<PostingResult> SubmitCancellationAsync(CancelReceiptRequest r);
}

public interface IAdvanceService
{
    Task<List<AdvanceLotDto>> GetLotsAsync(string? studentNo, bool onlyOpen);
    Task<List<AdjustmentDto>> GetAdjustmentsAsync(string? studentNo);
    Task<List<TransferDto>> GetTransfersAsync();
    Task<PostingResult> SubmitAdjustmentAsync(AdjustAdvanceRequest r);
    Task<PostingResult> SubmitReversalAsync(ReverseAdjustmentRequest r);
    Task<PostingResult> SubmitTransferAsync(TransferAdvanceRequest r);
}

public interface IRefundService
{
    Task<List<RefundDto>> GetRefundsAsync(string? status, string? studentNo);
    Task<PostingResult> RequestAsync(RefundRequestInput r);
    Task<PostingResult> DecideAsync(long refundId, DecisionRequest r);
    Task<PostingResult> PayAsync(long refundId, PayRefundRequest r);
}

public interface IApprovalService
{
    Task<List<ApprovalDto>> GetApprovalsAsync(string? status);
    Task<PostingResult> SubmitAsync(string requestType, string? studentNo, string? documentRef, string summary, decimal? amount, object payload, string idempotencyKey);
    Task<PostingResult> DecideAsync(long requestId, DecisionRequest r);
}

public interface IReportService
{
    Task<MastersDto> GetMastersAsync();
    Task<DashboardDto> GetDashboardAsync(DateTime? asOf);
    Task<List<FeeHeadLedgerRow>> GetFeeHeadLedgerAsync(string? studentNo, long? challanId, DateTime? from, DateTime? to, string? transType, int pageNo, int pageSize);
    Task<List<StudentLedgerRow>> GetStudentLedgerAsync(string? studentNo, int pageNo, int pageSize);
    Task<List<AdvanceLedgerRow>> GetAdvanceLedgerAsync(string? studentNo, int pageNo, int pageSize);
    Task<List<JournalDto>> GetJournalsAsync(DateTime? from, DateTime? to, string? accountCode, int pageNo, int pageSize);
    Task<List<JournalLineDto>> GetJournalLinesAsync(long journalId);
    Task<List<TrialBalanceRow>> GetTrialBalanceAsync(DateTime? asOf);
    Task<ReconciliationDto> GetReconciliationAsync();
    Task<List<EventDto>> GetEventsAsync(string? studentNo, string? eventType, DateTime? from, DateTime? to, int pageNo, int pageSize);
    Task<EventDetailDto> GetEventDetailAsync(long financialEventId);
}

public interface IFeePositionReportService
{
    Task<FeePositionReportDto> GetAsync(FeePositionFilter f);
    /// <summary>Builds the .xlsx (ClosedXML) for the same filter. Returns file bytes and a file name.</summary>
    Task<(byte[] Content, string FileName)> ExportAsync(FeePositionFilter f);
}

public interface ISettlementService
{
    Task<PendingClearingDto> GetPendingAsync();
    Task<PostingResult> SettleAsync(SettleGatewayRequest r);
    Task<PostingResult> ClearChequeAsync(ClearChequeRequest r);
    Task<PostingResult> SetPeriodStatusAsync(PeriodStatusRequest r);
}
