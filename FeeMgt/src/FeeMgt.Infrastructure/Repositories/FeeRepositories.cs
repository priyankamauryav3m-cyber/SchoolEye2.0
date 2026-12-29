using System.Data;
using System.Text.Json;
using Dapper;
using FeeMgt.ApplicationInterface;
using FeeMgt.DomainModel.Common;
using FeeMgt.DomainModel.Fee;
using FeeMgt.Infrastructure.Data;

namespace FeeMgt.Infrastructure.Repositories;

internal static class Json
{
    private static readonly JsonSerializerOptions Camel = new(JsonSerializerDefaults.Web);
    public static string Of<T>(T value) => JsonSerializer.Serialize(value, Camel);
}

public sealed class MasterRepository : IMasterRepository
{
    private readonly ProcRunner _db;
    public MasterRepository(ProcRunner db) => _db = db;

    public async Task<MastersDto> GetMastersAsync(int groupCode, int branchCode)
    {
        using var cn = _db.Open();
        using var g = await cn.QueryMultipleAsync("dbo.Usp_FEE_GetMasters", new { GroupCode = groupCode, BranchCode = branchCode }, commandType: CommandType.StoredProcedure);
        return new MastersDto
        {
            Heads = (await g.ReadAsync<FeeHeadDto>()).AsList(),
            Accounts = (await g.ReadAsync<GLAccountDto>()).AsList(),
            Periods = (await g.ReadAsync<PostingPeriodDto>()).AsList()
        };
    }

    public Task<PostingResult> SetPeriodStatusAsync(TenantContext t, PeriodStatusRequest r)
    {
        var p = new DynamicParameters(new { t.GroupCode, t.BranchCode, PeriodStart = r.PeriodStart.Date, r.Status, UserId = t.UserId });
        return _db.PostAsync("dbo.Usp_FEE_SetPeriodStatus", p, hasEvent: false);
    }
}

public sealed class StudentRepository : IStudentRepository
{
    private readonly ProcRunner _db;
    public StudentRepository(ProcRunner db) => _db = db;

    public Task<List<StudentDto>> SearchAsync(TenantContext t, string? search) =>
        _db.ListAsync<StudentDto>("dbo.Usp_FEE_SearchStudents", new { t.GroupCode, t.BranchCode, t.SessionFor, Search = string.IsNullOrWhiteSpace(search) ? null : search.Trim() });

    public async Task<StudentAccountDto> GetAccountAsync(TenantContext t, string studentNo)
    {
        using var cn = _db.Open();
        using var g = await cn.QueryMultipleAsync("dbo.Usp_FEE_GetStudentAccount", new { t.GroupCode, t.BranchCode, t.SessionFor, StudentNo = studentNo }, commandType: CommandType.StoredProcedure);
        return new StudentAccountDto
        {
            Profile = await g.ReadFirstOrDefaultAsync<StudentProfileDto>(),
            Challans = (await g.ReadAsync<ChallanListItem>()).AsList(),
            Receipts = (await g.ReadAsync<ReceiptListItem>()).AsList(),
            Lots = (await g.ReadAsync<AdvanceLotDto>()).AsList(),
            Statement = (await g.ReadAsync<StudentLedgerRow>()).AsList(),
            Refunds = (await g.ReadAsync<RefundDto>()).AsList(),
            Adjustments = (await g.ReadAsync<AdjustmentDto>()).AsList()
        };
    }

    public Task<List<OpenLineDto>> GetOpenLinesAsync(TenantContext t, string studentNo) =>
        _db.ListAsync<OpenLineDto>("dbo.Usp_FEE_GetOpenLines", new { t.GroupCode, t.BranchCode, t.SessionFor, StudentNo = studentNo });
}

public sealed class ChallanRepository : IChallanRepository
{
    private readonly ProcRunner _db;
    public ChallanRepository(ProcRunner db) => _db = db;

    public Task<List<ChallanListItem>> GetChallansAsync(TenantContext t, string? studentNo, string? status, DateTime? from, DateTime? to, string? search, int pageNo, int pageSize) =>
        _db.ListAsync<ChallanListItem>("dbo.Usp_FEE_GetChallans", new { t.GroupCode, t.BranchCode, t.SessionFor, StudentNo = studentNo, Status = status, FromDate = from, ToDate = to, Search = search, PageNo = pageNo, PageSize = pageSize });

    public async Task<ChallanDetailDto> GetDetailAsync(long challanId)
    {
        using var cn = _db.Open();
        using var g = await cn.QueryMultipleAsync("dbo.Usp_FEE_GetChallanDetail", new { ChallanId = challanId }, commandType: CommandType.StoredProcedure);
        return new ChallanDetailDto
        {
            Header = await g.ReadFirstOrDefaultAsync<ChallanHeaderDto>(),
            Lines = (await g.ReadAsync<ChallanLineDto>()).AsList(),
            Allocations = (await g.ReadAsync<AllocationDto>()).AsList(),
            Amendments = (await g.ReadAsync<AmendmentRowDto>()).AsList(),
            Cancellation = await g.ReadFirstOrDefaultAsync<CancellationDto>()
        };
    }

    public Task<PostingResult> CreateAsync(TenantContext t, CreateChallanRequest r)
    {
        var p = new DynamicParameters(new
        {
            t.GroupCode, t.BranchCode, t.SessionFor, r.StudentNo, r.ChallanType, ChallanDate = r.ChallanDate.Date, DueDate = r.DueDate.Date,
            r.ReplacesChallanId, r.RelatedChallanId, LinesJson = Json.Of(r.Lines), r.Remarks, r.IdempotencyKey, MakerId = t.UserId
        });
        return _db.PostAsync("dbo.Usp_FEE_CreateChallan", p, "@ChallanId", "@ChallanNo");
    }

    public Task<PostingResult> AmendAsync(AmendChallanRequest r, string makerId, string checkerId, string idempotencyKey)
    {
        var p = new DynamicParameters(new
        {
            r.ChallanId, LinesJson = Json.Of(r.Lines), r.ReasonCode, r.Remarks, TransDate = r.TransDate?.Date,
            IdempotencyKey = idempotencyKey, MakerId = makerId, CheckerId = checkerId
        });
        return _db.PostAsync("dbo.Usp_FEE_AmendChallan", p, "@AmendmentId");
    }

    public Task<PostingResult> CancelAsync(CancelChallanRequest r, string makerId, string checkerId, string idempotencyKey)
    {
        var p = new DynamicParameters(new { r.ChallanId, r.ReasonCode, r.Remarks, TransDate = r.TransDate?.Date, IdempotencyKey = idempotencyKey, MakerId = makerId, CheckerId = checkerId });
        return _db.PostAsync("dbo.Usp_FEE_CancelChallan", p, "@CancellationId");
    }

    public Task<PostingResult> ReopenAsync(ReopenChallanRequest r, string makerId, string checkerId, string idempotencyKey)
    {
        var p = new DynamicParameters(new { r.ChallanId, r.ReasonCode, r.Remarks, IdempotencyKey = idempotencyKey, MakerId = makerId, CheckerId = checkerId });
        return _db.PostAsync("dbo.Usp_FEE_ReopenChallan", p, "@CancellationId");
    }
}

public sealed class ReceiptRepository : IReceiptRepository
{
    private readonly ProcRunner _db;
    public ReceiptRepository(ProcRunner db) => _db = db;

    public Task<List<ReceiptListItem>> GetReceiptsAsync(TenantContext t, string? studentNo, string? mode, string? status, DateTime? from, DateTime? to, string? search, int pageNo, int pageSize) =>
        _db.ListAsync<ReceiptListItem>("dbo.Usp_FEE_GetReceipts", new { t.GroupCode, t.BranchCode, t.SessionFor, StudentNo = studentNo, PaymentMode = mode, Status = status, FromDate = from, ToDate = to, Search = search, PageNo = pageNo, PageSize = pageSize });

    public async Task<ReceiptDetailDto> GetDetailAsync(long receiptId)
    {
        using var cn = _db.Open();
        using var g = await cn.QueryMultipleAsync("dbo.Usp_FEE_GetReceiptDetail", new { ReceiptId = receiptId }, commandType: CommandType.StoredProcedure);
        return new ReceiptDetailDto
        {
            Header = await g.ReadFirstOrDefaultAsync<ReceiptHeaderDto>(),
            Allocations = (await g.ReadAsync<AllocationDto>()).AsList(),
            Revisions = (await g.ReadAsync<ReceiptRevisionDto>()).AsList(),
            Lots = (await g.ReadAsync<AdvanceLotDto>()).AsList(),
            Conservation = await g.ReadFirstOrDefaultAsync<ReceiptConservationDto>(),
            ReopenableChallans = (await g.ReadAsync<ReopenableChallanDto>()).AsList()
        };
    }

    public Task<PostingResult> CreateAsync(TenantContext t, CreateReceiptRequest r)
    {
        var allocations = r.Allocations.Where(a => a.Amount > 0).ToList();
        var p = new DynamicParameters(new
        {
            t.GroupCode, t.BranchCode, t.SessionFor, r.StudentNo, r.Channel, r.PaymentMode, r.InstrumentRef, r.BankTransId, r.PaymentGateway,
            ReceiptDate = r.ReceiptDate.Date, r.Amount, AllocationsJson = allocations.Count == 0 ? null : Json.Of(allocations),
            r.AutoAllocate, r.Remark, r.IdempotencyKey, MakerId = t.UserId
        });
        return _db.PostAsync("dbo.Usp_FEE_CreateReceipt", p, "@ReceiptId", "@ReceiptNo", hasAdvance: true);
    }

    public Task<PostingResult> ReviseAsync(ReviseReceiptRequest r, string makerId, string? checkerId, string idempotencyKey)
    {
        var p = new DynamicParameters(new
        {
            r.ReceiptId, r.RevisionType, r.FieldName, r.NewValue, r.Amount, r.EvidenceRef, r.ReasonCode, r.Remarks, TransDate = r.TransDate?.Date,
            IdempotencyKey = idempotencyKey, MakerId = makerId, CheckerId = checkerId
        });
        return _db.PostAsync("dbo.Usp_FEE_ReviseReceipt", p, "@RevisionId");
    }

    public Task<PostingResult> ReallocateAsync(ReallocateRequest r, string makerId, string checkerId, string idempotencyKey)
    {
        var p = new DynamicParameters(new { r.FromAllocationId, r.ToChallanLineId, r.Amount, r.ReasonCode, r.Remarks, IdempotencyKey = idempotencyKey, MakerId = makerId, CheckerId = checkerId });
        return _db.PostAsync("dbo.Usp_FEE_ReallocateReceipt", p, "@RevisionId");
    }

    public Task<List<ReceiptEditLineDto>> GetEditLinesAsync(TenantContext t, long receiptId) =>
        _db.ListAsync<ReceiptEditLineDto>("dbo.Usp_FEE_GetReceiptEditLines", new { ReceiptId = receiptId, t.GroupCode, t.BranchCode });

    public Task<PostingResult> EditAsync(EditReceiptRequest r, string makerId, string checkerId, string idempotencyKey)
    {
        var p = new DynamicParameters(new
        {
            r.ReceiptId, r.NewAmount, LinesJson = r.Lines.Count == 0 ? null : Json.Of(r.Lines), r.ExpectedRevisionNo, r.EvidenceRef, r.ReasonCode, r.Remarks,
            IdempotencyKey = idempotencyKey, MakerId = makerId, CheckerId = checkerId
        });
        return _db.PostAsync("dbo.Usp_FEE_EditReceipt", p, "@RevisionId");
    }

    public Task<PostingResult> CancelAsync(CancelReceiptRequest r, string makerId, string checkerId, string idempotencyKey)
    {
        var reopen = r.ReopenChallanIds is { Count: > 0 } ids ? Json.Of(ids) : null;
        var p = new DynamicParameters(new { r.ReceiptId, r.EvidenceRef, r.ReasonCode, r.Remarks, ReopenChallanIds = reopen, IdempotencyKey = idempotencyKey, MakerId = makerId, CheckerId = checkerId });
        return _db.PostAsync("dbo.Usp_FEE_CancelReceipt", p, "@RevisionId");
    }
}

public sealed class AdvanceRepository : IAdvanceRepository
{
    private readonly ProcRunner _db;
    public AdvanceRepository(ProcRunner db) => _db = db;

    public Task<List<AdvanceLotDto>> GetLotsAsync(TenantContext t, string? studentNo, bool onlyOpen) =>
        _db.ListAsync<AdvanceLotDto>("dbo.Usp_FEE_GetAdvanceLots", new { t.GroupCode, t.BranchCode, t.SessionFor, StudentNo = studentNo, OnlyOpen = onlyOpen });

    public Task<List<AdjustmentDto>> GetAdjustmentsAsync(TenantContext t, string? studentNo) =>
        _db.ListAsync<AdjustmentDto>("dbo.Usp_FEE_GetAdjustments", new { t.GroupCode, t.BranchCode, t.SessionFor, StudentNo = studentNo });

    public Task<List<TransferDto>> GetTransfersAsync(TenantContext t) =>
        _db.ListAsync<TransferDto>("dbo.Usp_FEE_GetTransfers", new { t.GroupCode, t.BranchCode, t.SessionFor });

    public Task<PostingResult> AdjustAsync(int groupCode, int branchCode, string sessionFor, AdjustAdvanceRequest r, string makerId, string checkerId, string idempotencyKey)
    {
        var items = r.Items.Where(i => i.Amount > 0).ToList();
        var p = new DynamicParameters(new
        {
            GroupCode = groupCode, BranchCode = branchCode, SessionFor = sessionFor, r.StudentNo, r.ChallanId, r.Amount,
            ItemsJson = items.Count == 0 ? null : Json.Of(items), r.ReasonCode, r.Remarks,
            IdempotencyKey = idempotencyKey, MakerId = makerId, CheckerId = checkerId
        });
        return _db.PostAsync("dbo.Usp_FEE_AdjustAdvance", p, "@AdjustmentId");
    }

    public Task<PostingResult> ReverseAdjustmentAsync(ReverseAdjustmentRequest r, string makerId, string checkerId, string idempotencyKey)
    {
        var p = new DynamicParameters(new { r.AdjustmentId, r.ReasonCode, r.Remarks, IdempotencyKey = idempotencyKey, MakerId = makerId, CheckerId = checkerId });
        return _db.PostAsync("dbo.Usp_FEE_ReverseAdjustment", p, "@ReversalId");
    }

    public Task<PostingResult> TransferAsync(int groupCode, int branchCode, string sessionFor, TransferAdvanceRequest r, string makerId, string checkerId, string idempotencyKey)
    {
        var p = new DynamicParameters(new
        {
            GroupCode = groupCode, BranchCode = branchCode, SessionFor = sessionFor, r.FromStudentNo, r.ToStudentNo, r.Amount, r.ReasonCode, r.Remarks,
            IdempotencyKey = idempotencyKey, MakerId = makerId, CheckerId = checkerId
        });
        return _db.PostAsync("dbo.Usp_FEE_TransferAdvance", p, "@TransferId");
    }
}

public sealed class RefundRepository : IRefundRepository
{
    private readonly ProcRunner _db;
    public RefundRepository(ProcRunner db) => _db = db;

    public Task<List<RefundDto>> GetRefundsAsync(TenantContext t, string? status, string? studentNo) =>
        _db.ListAsync<RefundDto>("dbo.Usp_FEE_GetRefunds", new { t.GroupCode, t.BranchCode, t.SessionFor, Status = status, StudentNo = studentNo });

    public Task<PostingResult> RequestAsync(TenantContext t, RefundRequestInput r)
    {
        var p = new DynamicParameters(new
        {
            t.GroupCode, t.BranchCode, t.SessionFor, r.StudentNo, r.Amount, r.PaymentMode, r.BeneficiaryName,
            BeneficiaryAccountRef = string.IsNullOrWhiteSpace(r.BeneficiaryAccountRef) ? null : r.BeneficiaryAccountRef,
            r.ReasonCode, r.Remarks, RequestedBy = t.UserId
        });
        return _db.PostAsync("dbo.Usp_FEE_RequestRefund", p, "@RefundId", "@RequestNo", hasEvent: false);
    }

    public Task<PostingResult> DecideAsync(TenantContext t, long refundId, DecisionRequest r)
    {
        var p = new DynamicParameters(new { RefundId = refundId, t.GroupCode, t.BranchCode, ApproverId = t.UserId, r.Approve, r.Remarks });
        return _db.PostAsync("dbo.Usp_FEE_DecideRefund", p, hasEvent: false);
    }

    public Task<PostingResult> PayAsync(TenantContext t, long refundId, PayRefundRequest r)
    {
        var p = new DynamicParameters(new { RefundId = refundId, t.GroupCode, t.BranchCode, r.PaymentRef, PaidDate = r.PaidDate?.Date, r.IdempotencyKey, MakerId = t.UserId });
        return _db.PostAsync("dbo.Usp_FEE_PayRefund", p);
    }
}

public sealed class ApprovalRepository : IApprovalRepository
{
    private readonly ProcRunner _db;
    public ApprovalRepository(ProcRunner db) => _db = db;

    public Task<List<ApprovalDto>> GetApprovalsAsync(TenantContext t, string? status) =>
        _db.ListAsync<ApprovalDto>("dbo.Usp_FEE_GetApprovals", new { t.GroupCode, t.BranchCode, Status = status });

    public Task<PostingResult> SubmitAsync(TenantContext t, string? studentNo, string requestType, string? documentRef, string summary, decimal? amount, string payloadJson, string idempotencyKey)
    {
        var p = new DynamicParameters(new
        {
            t.GroupCode, t.BranchCode, t.SessionFor, StudentNo = studentNo, RequestType = requestType, DocumentRef = documentRef,
            Summary = summary, Amount = amount, PayloadJson = payloadJson, IdempotencyKey = idempotencyKey, MakerId = t.UserId
        });
        return _db.PostAsync("dbo.Usp_FEE_SubmitApproval", p, "@RequestId", hasEvent: false);
    }

    public async Task<(PostingResult Result, ApprovalClaim? Claim)> ClaimAsync(long requestId, string checkerId)
    {
        var p = new DynamicParameters(new { RequestId = requestId, CheckerId = checkerId });
        p.Add("@ResultCode", dbType: DbType.Int32, direction: ParameterDirection.Output);
        p.Add("@Message", dbType: DbType.String, size: 1000, direction: ParameterDirection.Output);
        using var cn = _db.Open();
        var claim = await cn.QueryFirstOrDefaultAsync<ApprovalClaim>("dbo.Usp_FEE_ClaimApproval", p, commandType: CommandType.StoredProcedure);
        var result = new PostingResult { ResultCode = p.Get<int?>("@ResultCode") ?? 2, Message = p.Get<string?>("@Message") ?? string.Empty };
        return (result, result.Success ? claim : null);
    }

    public Task<PostingResult> CompleteAsync(long requestId, string checkerId, string status, string? remarks, long? financialEventId, string? resultMessage)
    {
        var p = new DynamicParameters(new
        {
            RequestId = requestId, CheckerId = checkerId, Status = status, DecisionRemarks = remarks, FinancialEventId = financialEventId,
            ResultMessage = resultMessage is { Length: > 1000 } ? resultMessage[..1000] : resultMessage
        });
        return _db.PostAsync("dbo.Usp_FEE_CompleteApproval", p, hasEvent: false);
    }
}

public sealed class LedgerRepository : ILedgerRepository
{
    private readonly ProcRunner _db;
    public LedgerRepository(ProcRunner db) => _db = db;

    public Task<List<FeeHeadLedgerRow>> GetFeeHeadLedgerAsync(TenantContext t, string? studentNo, long? challanId, DateTime? from, DateTime? to, string? transType, int pageNo, int pageSize) =>
        _db.ListAsync<FeeHeadLedgerRow>("dbo.Usp_FEE_GetFeeHeadLedger", new { t.GroupCode, t.BranchCode, t.SessionFor, StudentNo = studentNo, ChallanId = challanId, FromDate = from, ToDate = to, TransType = transType, PageNo = pageNo, PageSize = pageSize });

    public Task<List<StudentLedgerRow>> GetStudentLedgerAsync(TenantContext t, string? studentNo, int pageNo, int pageSize) =>
        _db.ListAsync<StudentLedgerRow>("dbo.Usp_FEE_GetStudentLedger", new { t.GroupCode, t.BranchCode, t.SessionFor, StudentNo = studentNo, PageNo = pageNo, PageSize = pageSize });

    public Task<List<AdvanceLedgerRow>> GetAdvanceLedgerAsync(TenantContext t, string? studentNo, int pageNo, int pageSize) =>
        _db.ListAsync<AdvanceLedgerRow>("dbo.Usp_FEE_GetAdvanceLedger", new { t.GroupCode, t.BranchCode, t.SessionFor, StudentNo = studentNo, PageNo = pageNo, PageSize = pageSize });

    public Task<List<JournalDto>> GetJournalsAsync(TenantContext t, DateTime? from, DateTime? to, string? accountCode, int pageNo, int pageSize) =>
        _db.ListAsync<JournalDto>("dbo.Usp_FEE_GetJournals", new { t.GroupCode, t.BranchCode, t.SessionFor, FromDate = from, ToDate = to, AccountCode = accountCode, PageNo = pageNo, PageSize = pageSize });

    public Task<List<JournalLineDto>> GetJournalLinesAsync(TenantContext t, long journalId) =>
        _db.ListAsync<JournalLineDto>("dbo.Usp_FEE_GetJournalLines", new { GLJournalId = journalId, t.GroupCode, t.BranchCode });

    public Task<List<TrialBalanceRow>> GetTrialBalanceAsync(TenantContext t, DateTime? asOf) =>
        _db.ListAsync<TrialBalanceRow>("dbo.Usp_FEE_GetTrialBalance", new { t.GroupCode, t.BranchCode, t.SessionFor, AsOfDate = asOf });

    public async Task<ReconciliationDto> GetReconciliationAsync(TenantContext t)
    {
        using var cn = _db.Open();
        using var g = await cn.QueryMultipleAsync("dbo.Usp_FEE_GetReconciliation", new { t.GroupCode, t.BranchCode, t.SessionFor }, commandType: CommandType.StoredProcedure);
        return new ReconciliationDto
        {
            Positions = (await g.ReadAsync<StudentPositionDto>()).AsList(),
            UnbalancedJournals = (await g.ReadAsync<UnbalancedJournalDto>()).AsList(),
            Collections = await g.ReadFirstOrDefaultAsync<CollectionSummaryDto>(),
            ReceiptBreaks = (await g.ReadAsync<ReceiptBreakDto>()).AsList(),
            EventBreaks = (await g.ReadAsync<EventBreakDto>()).AsList(),
            CancelledWithAllocation = (await g.ReadAsync<CancelledAllocatedDto>()).AsList()
        };
    }

    public Task<List<EventDto>> GetEventsAsync(TenantContext t, string? studentNo, string? eventType, DateTime? from, DateTime? to, int pageNo, int pageSize) =>
        _db.ListAsync<EventDto>("dbo.Usp_FEE_GetEvents", new { t.GroupCode, t.BranchCode, t.SessionFor, StudentNo = studentNo, EventType = eventType, FromDate = from, ToDate = to, PageNo = pageNo, PageSize = pageSize });

    public async Task<EventDetailDto> GetEventDetailAsync(long financialEventId)
    {
        using var cn = _db.Open();
        using var g = await cn.QueryMultipleAsync("dbo.Usp_FEE_GetEventDetail", new { FinancialEventId = financialEventId }, commandType: CommandType.StoredProcedure);
        return new EventDetailDto
        {
            Event = await g.ReadFirstOrDefaultAsync<EventDto>(),
            FeeHeadRows = (await g.ReadAsync<FeeHeadLedgerRow>()).AsList(),
            StudentRows = (await g.ReadAsync<StudentLedgerRow>()).AsList(),
            AdvanceRows = (await g.ReadAsync<AdvanceLedgerRow>()).AsList(),
            GLLines = (await g.ReadAsync<JournalLineDto>()).AsList()
        };
    }

    public async Task<DashboardDto> GetDashboardAsync(TenantContext t, DateTime? asOf)
    {
        using var cn = _db.Open();
        using var g = await cn.QueryMultipleAsync("dbo.Usp_FEE_GetDashboard", new { t.GroupCode, t.BranchCode, t.SessionFor, AsOfDate = asOf }, commandType: CommandType.StoredProcedure);
        return new DashboardDto
        {
            Kpi = await g.ReadFirstOrDefaultAsync<DashboardKpi>() ?? new DashboardKpi(),
            ByMode = (await g.ReadAsync<ModeAmount>()).AsList(),
            Daily = (await g.ReadAsync<DayAmount>()).AsList(),
            ByMonth = (await g.ReadAsync<MonthDemand>()).AsList(),
            TopDues = (await g.ReadAsync<TopDue>()).AsList(),
            RecentEvents = (await g.ReadAsync<EventDto>()).AsList(),
            ByHead = (await g.ReadAsync<HeadAmount>()).AsList()
        };
    }
}

public sealed class SettlementRepository : ISettlementRepository
{
    private readonly ProcRunner _db;
    public SettlementRepository(ProcRunner db) => _db = db;

    public async Task<PendingClearingDto> GetPendingAsync(TenantContext t)
    {
        using var cn = _db.Open();
        using var g = await cn.QueryMultipleAsync("dbo.Usp_FEE_GetPendingSettlement", new { t.GroupCode, t.BranchCode, t.SessionFor }, commandType: CommandType.StoredProcedure);
        return new PendingClearingDto
        {
            GatewayUnsettled = (await g.ReadAsync<PendingSettlementDto>()).AsList(),
            ChequesPending = (await g.ReadAsync<PendingSettlementDto>()).AsList()
        };
    }

    public Task<PostingResult> SettleAsync(TenantContext t, SettleGatewayRequest r)
    {
        var p = new DynamicParameters(new
        {
            t.GroupCode, t.BranchCode, t.SessionFor, ReceiptIdsJson = Json.Of(r.ReceiptIds.Distinct()), r.UTRNo, SettleDate = r.SettleDate.Date,
            r.Charges, r.IdempotencyKey, MakerId = t.UserId
        });
        return _db.PostAsync("dbo.Usp_FEE_SettleGateway", p);
    }

    public Task<PostingResult> ClearChequeAsync(TenantContext t, ClearChequeRequest r)
    {
        var p = new DynamicParameters(new { r.ReceiptId, t.GroupCode, t.BranchCode, ClearanceDate = r.ClearanceDate.Date, r.IdempotencyKey, MakerId = t.UserId });
        return _db.PostAsync("dbo.Usp_FEE_ClearCheque", p);
    }
}
