using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using FeeMgt.ApplicationInterface;
using FeeMgt.DomainModel.Common;
using FeeMgt.DomainModel.Fee;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;

namespace FeeMgt.Infrastructure.Services;

internal static class Results
{
    public static PostingResult Refused(string message) => new() { ResultCode = 1, Message = message };
    public static string Money(decimal v) => v.ToString("N2", CultureInfo.GetCultureInfo("en-IN"));
}

/// <summary>ASSUMPTION: development login against users in configuration (section "DevUsers").
/// Replace with SchoolEye's identity provider; the API only needs the claims it issues.</summary>
public sealed class AuthService : IAuthService
{
    private readonly List<DevUser> _users;
    public AuthService(IConfiguration configuration) =>
        _users = configuration.GetSection("DevUsers").Get<List<DevUser>>() ?? new List<DevUser>();

    public LoginResponse? ValidateUser(LoginRequest request)
    {
        var user = _users.FirstOrDefault(u => string.Equals(u.UserId, request.UserId?.Trim(), StringComparison.OrdinalIgnoreCase));
        if (user is null || string.IsNullOrEmpty(request.Password)) return null;
        byte[] salt, expected;
        try { salt = Convert.FromBase64String(user.Salt); expected = Convert.FromBase64String(user.PasswordHash); }
        catch (FormatException) { return null; }
        var actual = Rfc2898DeriveBytes.Pbkdf2(Encoding.UTF8.GetBytes(request.Password), salt, 100_000, HashAlgorithmName.SHA256, expected.Length);
        if (!CryptographicOperations.FixedTimeEquals(actual, expected)) return null;
        return new LoginResponse
        {
            UserId = user.UserId, DisplayName = user.DisplayName, Roles = user.Roles.ToList(),
            GroupCode = user.GroupCode, BranchCode = user.BranchCode, SessionFor = user.SessionFor
        };
    }
}

public sealed class StudentService : IStudentService
{
    private readonly IStudentRepository _repo; private readonly ICurrentUser _user;
    public StudentService(IStudentRepository repo, ICurrentUser user) { _repo = repo; _user = user; }
    public Task<List<StudentDto>> SearchAsync(string? search) => _repo.SearchAsync(_user.Tenant, search);
    public Task<StudentAccountDto> GetAccountAsync(string studentNo) => _repo.GetAccountAsync(_user.Tenant, studentNo);
    public Task<List<OpenLineDto>> GetOpenLinesAsync(string studentNo) => _repo.GetOpenLinesAsync(_user.Tenant, studentNo);
}

public sealed class ChallanService : IChallanService
{
    private readonly IChallanRepository _repo; private readonly IApprovalService _approvals; private readonly ICurrentUser _user;
    public ChallanService(IChallanRepository repo, IApprovalService approvals, ICurrentUser user) { _repo = repo; _approvals = approvals; _user = user; }

    public Task<List<ChallanListItem>> GetChallansAsync(string? studentNo, string? status, DateTime? from, DateTime? to, string? search, int pageNo, int pageSize) =>
        _repo.GetChallansAsync(_user.Tenant, studentNo, status, from, to, search, Math.Max(1, pageNo), Math.Clamp(pageSize, 1, 1000));

    public async Task<ChallanDetailDto?> GetDetailAsync(long challanId)
    {
        var d = await _repo.GetDetailAsync(challanId);
        var t = _user.Tenant;
        return d.Header is { } h && h.GroupCode == t.GroupCode && h.BranchCode == t.BranchCode ? d : null;
    }

    public Task<PostingResult> CreateAsync(CreateChallanRequest r) => _repo.CreateAsync(_user.Tenant, r);

    public async Task<PostingResult> SubmitAmendmentAsync(AmendChallanRequest r)
    {
        var d = await GetDetailAsync(r.ChallanId);
        if (d?.Header is null) return Results.Refused("Challan not found in your branch.");
        if (d.Header.Status == "CANCELLED") return Results.Refused("A cancelled challan cannot be amended; raise a replacement challan.");
        var changes = r.Lines.Select(l =>
        {
            var old = d.Lines.FirstOrDefault(x => x.HeadId == l.HeadId && x.MonthNoFor == l.MonthNoFor)?.Demand ?? 0m;
            return (l, old);
        }).Where(x => x.old != x.l.NewAmount).ToList();
        if (changes.Count == 0) return Results.Refused("Nothing changes in this amendment.");
        var delta = changes.Sum(x => x.l.NewAmount - x.old);
        var summary = $"Amend {d.Header.ChallanNo}: {changes.Count} line(s), net change {Results.Money(delta)} ({r.ReasonCode})";
        return await _approvals.SubmitAsync(ApprovalTypes.ChallanAmend, d.Header.StudentNo, d.Header.ChallanNo, summary, delta, r, r.IdempotencyKey);
    }

    public async Task<PostingResult> SubmitCancellationAsync(CancelChallanRequest r)
    {
        var d = await GetDetailAsync(r.ChallanId);
        if (d?.Header is null) return Results.Refused("Challan not found in your branch.");
        if (d.Header.Status == "CANCELLED") return Results.Refused("Challan is already cancelled.");
        var paid = d.Lines.Sum(l => l.PaidFromReceipts + l.PaidFromAdvance);
        var summary = $"Cancel {d.Header.ChallanNo} (demand {Results.Money(d.Lines.Sum(l => l.Demand))}; {Results.Money(paid)} paid moves to advance) - {r.ReasonCode}";
        return await _approvals.SubmitAsync(ApprovalTypes.ChallanCancel, d.Header.StudentNo, d.Header.ChallanNo, summary, d.Lines.Sum(l => l.Demand), r, r.IdempotencyKey);
    }

    public async Task<PostingResult> SubmitReopeningAsync(ReopenChallanRequest r)
    {
        var d = await GetDetailAsync(r.ChallanId);
        if (d?.Header is not { } h) return Results.Refused("Challan not found in your branch.");
        if (h.Status != "CANCELLED" || d.Cancellation?.Demand is not { } demand) return Results.Refused("Only a cancelled challan can be reopened.");
        var warning = d.Cancellation.DuplicateOf is { } dup ? $" WARNING: {dup} already charges the same head and month." : "";
        return await _approvals.SubmitAsync(ApprovalTypes.ChallanReopen, h.StudentNo, h.ChallanNo,
            $"Reopen {h.ChallanNo}: {Results.Money(demand)} due again ({r.ReasonCode}).{warning}", demand, r, r.IdempotencyKey);
    }
}

public sealed class ReceiptService : IReceiptService
{
    private readonly IReceiptRepository _repo; private readonly IMasterRepository _masters; private readonly IApprovalService _approvals; private readonly ICurrentUser _user;
    public ReceiptService(IReceiptRepository repo, IMasterRepository masters, IApprovalService approvals, ICurrentUser user) { _repo = repo; _masters = masters; _approvals = approvals; _user = user; }

    public Task<List<ReceiptListItem>> GetReceiptsAsync(string? studentNo, string? mode, string? status, DateTime? from, DateTime? to, string? search, int pageNo, int pageSize) =>
        _repo.GetReceiptsAsync(_user.Tenant, studentNo, mode, status, from, to, search, Math.Max(1, pageNo), Math.Clamp(pageSize, 1, 1000));

    public async Task<ReceiptDetailDto?> GetDetailAsync(long receiptId)
    {
        var d = await _repo.GetDetailAsync(receiptId);
        var t = _user.Tenant;
        return d.Header is { } h && h.GroupCode == t.GroupCode && h.BranchCode == t.BranchCode ? d : null;
    }

    public Task<PostingResult> CreateAsync(CreateReceiptRequest r)
    {
        if (r.Allocations.Sum(a => a.Amount) > r.Amount) return Task.FromResult(Results.Refused("Allocations exceed the receipt amount."));
        return _repo.CreateAsync(_user.Tenant, r);
    }

    public async Task<PostingResult> ReviseAsync(ReviseReceiptRequest r)
    {
        var d = await GetDetailAsync(r.ReceiptId);
        if (d?.Header is null) return Results.Refused("Receipt not found in your branch.");
        r.RevisionType = r.RevisionType.Trim().ToUpperInvariant();
        if (r.RevisionType == "METADATA")
            return await _repo.ReviseAsync(r, _user.Tenant.UserId, null, r.IdempotencyKey);
        if (r.RevisionType is "AMOUNT_UP" or "AMOUNT_DOWN" && (r.Amount is null or <= 0))
            return Results.Refused("Enter the positive difference amount.");
        var detail = r.RevisionType switch
        {
            "MODE" => $"mode {d.Header.PaymentMode} -> {r.NewValue}",
            "DATE" => $"date {d.Header.ReceiptDate:dd-MMM-yyyy} -> {r.NewValue}",
            "PARTY" => $"student {d.Header.StudentNo} -> {r.NewValue}",
            "AMOUNT_UP" => $"amount +{Results.Money(r.Amount ?? 0)}",
            "AMOUNT_DOWN" => $"amount -{Results.Money(r.Amount ?? 0)}",
            "DISHONOUR" => $"cheque dishonoured ({Results.Money(d.Header.CurrentAmount)})",
            _ => r.RevisionType
        };
        var amount = r.RevisionType switch { "AMOUNT_UP" => r.Amount, "AMOUNT_DOWN" => -r.Amount, "DISHONOUR" => -d.Header.CurrentAmount, _ => (decimal?)null };
        return await _approvals.SubmitAsync(ApprovalTypes.ReceiptRevision, d.Header.StudentNo, d.Header.ReceiptNo,
            $"Correct {d.Header.ReceiptNo}: {detail} ({r.ReasonCode})", amount, r, r.IdempotencyKey);
    }

    public async Task<PostingResult> SubmitReallocationAsync(ReallocateRequest r)
    {
        var d = await GetDetailAsync(r.ReceiptId);
        if (d?.Header is null) return Results.Refused("Receipt not found in your branch.");
        var from = d.Allocations.FirstOrDefault(a => a.AllocationId == r.FromAllocationId && a.ReceiptId == r.ReceiptId && a.FundingType == "RECEIPT");
        if (from is null) return Results.Refused("That allocation does not belong to this receipt.");
        if (r.Amount > from.ActiveAmount) return Results.Refused($"Only {Results.Money(from.ActiveAmount)} is active on that allocation.");
        return await _approvals.SubmitAsync(ApprovalTypes.ReceiptReallocation, d.Header.StudentNo, d.Header.ReceiptNo,
            $"Move {Results.Money(r.Amount)} of {d.Header.ReceiptNo} from {from.ChallanNo} head {from.HeadId}/{FeeLookups.Month(from.MonthNoFor)} to line {r.ToChallanLineId} ({r.ReasonCode})",
            r.Amount, r, r.IdempotencyKey);
    }

    public Task<List<ReceiptEditLineDto>> GetEditLinesAsync(long receiptId) => _repo.GetEditLinesAsync(_user.Tenant, receiptId);

    public async Task<PostingResult> SubmitEditAsync(EditReceiptRequest r)
    {
        var d = await GetDetailAsync(r.ReceiptId);
        if (d?.Header is not { } h) return Results.Refused("Receipt not found in your branch.");
        if (h.Status != "POSTED") return Results.Refused("A cancelled or dishonoured receipt cannot be edited.");
        if (h.RevisionNo != r.ExpectedRevisionNo) return Results.Refused("This receipt changed after you opened it. Open it again and repeat the edit.");
        r.Lines = r.Lines.Where(l => l.OldAmount != l.NewAmount).ToList();
        var delta = r.NewAmount - h.CurrentAmount;
        if (delta == 0 && r.Lines.Count == 0) return Results.Refused("Nothing changes in this edit.");
        if (delta != 0 && string.IsNullOrWhiteSpace(r.EvidenceRef)) return Results.Refused("Evidence is required when the amount changes.");
        var lines = (await GetEditLinesAsync(r.ReceiptId)).ToDictionary(l => l.ChallanLineId);
        var parts = new List<string>();
        var added = r.Lines.Where(l => l.ChallanLineId == 0).ToList();
        if (added.GroupBy(l => (l.HeadId, l.MonthNoFor)).Any(g => g.Count() > 1)) return Results.Refused("The same new fee head and month appears twice.");
        var heads = added.Count == 0 ? new() : (await _masters.GetMastersAsync(_user.Tenant.GroupCode, _user.Tenant.BranchCode)).Heads.Where(x => x.IsActive).ToDictionary(x => x.HeadId, x => x.HeadName);
        foreach (var l in added)
        {
            if (l.HeadId is not { } headId || l.MonthNoFor is not { } month || !heads.TryGetValue(headId, out var name)) return Results.Refused("Choose an active fee head and a month for every new fee.");
            if (l.OldAmount != 0) return Results.Refused("A new fee head cannot have an old amount.");
            // what this edit leaves unpaid on an existing challan must be used first, or the fee would be billed twice
            var due = lines.Values.FirstOrDefault(x => x.HeadId == headId && x.MonthNoFor == month
                && r.Lines.FirstOrDefault(e => e.ChallanLineId == x.ChallanLineId) is var c
                && c?.RemoveDemand != true && x.Outstanding + (c is null ? 0 : c.OldAmount - c.NewAmount) > 0);
            if (due is not null) return Results.Refused($"{name} {FeeLookups.Month(month)} is already due on {due.ChallanNo}. Enter the amount on that line instead.");
            parts.Add($"add new fee {name} {FeeLookups.Month(month)} {Results.Money(l.NewAmount)}");
        }
        foreach (var l in r.Lines.Where(l => l.ChallanLineId != 0))
        {
            if (!lines.TryGetValue(l.ChallanLineId, out var line)) return Results.Refused("A fee line is not on an active challan of this student.");
            var head = $"{line.HeadName ?? $"Head {line.HeadId}"} {FeeLookups.Month(line.MonthNoFor)}";
            if (line.PaidByThisReceipt != l.OldAmount) return Results.Refused("What this receipt pays changed after you opened it. Open it again and repeat the edit.");
            if (l.NewAmount > line.PaidByThisReceipt + line.Outstanding)
                return Results.Refused($"{head} on {line.ChallanNo} can take at most {Results.Money(line.PaidByThisReceipt + line.Outstanding)}.");
            parts.Add(l.NewAmount == 0 ? $"remove {head}" : l.OldAmount == 0 ? $"add {head} {Results.Money(l.NewAmount)}" : $"{head} {Results.Money(l.OldAmount)} -> {Results.Money(l.NewAmount)}");
            if (l.NewAmount < l.OldAmount) parts[^1] += l.RemoveDemand ? " (fee taken off the challan)" : " (due again)";
        }
        var ownAdvance = d.Lots.Where(x => x.StudentNo == h.StudentNo).Sum(x => x.RemainingAmount);
        var shortBy = r.Lines.Sum(l => l.NewAmount - l.OldAmount) - delta - ownAdvance;
        if (shortBy > 0) return Results.Refused($"The fee heads need {Results.Money(shortBy)} more than this receipt has. Reduce a fee head or raise the receipt amount.");
        if (delta != 0) parts.Insert(0, $"amount {Results.Money(h.CurrentAmount)} -> {Results.Money(r.NewAmount)}");
        return await _approvals.SubmitAsync(ApprovalTypes.ReceiptEdit, h.StudentNo, h.ReceiptNo, $"Edit {h.ReceiptNo} ({r.ReasonCode}): {string.Join("; ", parts)}", delta, r, r.IdempotencyKey);
    }

    public async Task<PostingResult> SubmitCancellationAsync(CancelReceiptRequest r)
    {
        var d = await GetDetailAsync(r.ReceiptId);
        if (d?.Header is not { } h) return Results.Refused("Receipt not found in your branch.");
        if (h.Status != "POSTED") return Results.Refused("Receipt is already cancelled or dishonoured.");
        if (d.Conservation?.Refunded is > 0 and var refunded)
            return Results.Refused($"{Results.Money(refunded)} of this receipt was already refunded, so it cannot be cancelled. Edit the amount down to {Results.Money(refunded)} instead.");
        var dues = d.Allocations.Sum(a => a.ActiveAmount);
        // fix the list now, so the approver sees exactly which cancelled challans will be reopened
        r.ReopenChallanIds ??= d.ReopenableChallans.Where(c => c.DuplicateOf is null).Select(c => c.ChallanId).ToList();
        var reopen = d.ReopenableChallans.Where(c => r.ReopenChallanIds.Contains(c.ChallanId)).ToList();
        if (reopen.Count != r.ReopenChallanIds.Distinct().Count()) return Results.Refused("A challan to reopen was not paid by this receipt or is no longer cancelled. Open the receipt again.");
        var reopenText = reopen.Count == 0 ? "" : "; reopen cancelled " + string.Join(", ", reopen.Take(5).Select(c => $"{c.ChallanNo} ({Results.Money(c.Demand)} due)"))
            + (reopen.Count > 5 ? $" and {reopen.Count - 5} more" : "");
        return await _approvals.SubmitAsync(ApprovalTypes.ReceiptCancel, h.StudentNo, h.ReceiptNo,
            $"Cancel {h.ReceiptNo}: return {Results.Money(h.CurrentAmount)}; {Results.Money(dues)} due again, {Results.Money(d.Lots.Sum(l => l.RemainingAmount))} removed from advance{reopenText} ({r.ReasonCode})",
            -h.CurrentAmount, r, r.IdempotencyKey);
    }
}

public sealed class AdvanceService : IAdvanceService
{
    private readonly IAdvanceRepository _repo; private readonly IApprovalService _approvals; private readonly ICurrentUser _user;
    public AdvanceService(IAdvanceRepository repo, IApprovalService approvals, ICurrentUser user) { _repo = repo; _approvals = approvals; _user = user; }

    public Task<List<AdvanceLotDto>> GetLotsAsync(string? studentNo, bool onlyOpen) => _repo.GetLotsAsync(_user.Tenant, studentNo, onlyOpen);
    public Task<List<AdjustmentDto>> GetAdjustmentsAsync(string? studentNo) => _repo.GetAdjustmentsAsync(_user.Tenant, studentNo);
    public Task<List<TransferDto>> GetTransfersAsync() => _repo.GetTransfersAsync(_user.Tenant);

    public async Task<PostingResult> SubmitAdjustmentAsync(AdjustAdvanceRequest r)
    {
        var lots = await _repo.GetLotsAsync(_user.Tenant, r.StudentNo, true);
        var available = lots.Sum(l => l.RemainingAmount);
        var asked = r.Items.Count > 0 ? r.Items.Sum(i => i.Amount) : r.Amount ?? available;
        if (available <= 0) return Results.Refused("This student has no advance available.");
        if (asked > available) return Results.Refused($"Only {Results.Money(available)} advance is available.");
        return await _approvals.SubmitAsync(ApprovalTypes.AdvanceAdjust, r.StudentNo, r.ChallanId?.ToString(CultureInfo.InvariantCulture),
            $"Apply up to {Results.Money(asked)} advance for {r.StudentNo}{(r.ChallanId is null ? " (oldest dues first)" : $" to challan id {r.ChallanId}")}",
            asked, r, r.IdempotencyKey);
    }

    public async Task<PostingResult> SubmitReversalAsync(ReverseAdjustmentRequest r)
    {
        var adj = (await _repo.GetAdjustmentsAsync(_user.Tenant, null)).FirstOrDefault(a => a.AdjustmentId == r.AdjustmentId);
        if (adj is null) return Results.Refused("Adjustment not found in your branch and session.");
        if (adj.IsReversal) return Results.Refused("A reversal cannot be reversed.");
        if (adj.ActiveAmount <= 0) return Results.Refused("Nothing left to reverse on this adjustment.");
        return await _approvals.SubmitAsync(ApprovalTypes.AdvanceAdjustReversal, adj.StudentNo, adj.AdjustmentNo,
            $"Reverse {adj.AdjustmentNo}: {Results.Money(adj.ActiveAmount)} back to advance ({r.ReasonCode})", adj.ActiveAmount, r, r.IdempotencyKey);
    }

    public async Task<PostingResult> SubmitTransferAsync(TransferAdvanceRequest r)
    {
        if (string.Equals(r.FromStudentNo, r.ToStudentNo, StringComparison.OrdinalIgnoreCase)) return Results.Refused("Choose two different students.");
        var available = (await _repo.GetLotsAsync(_user.Tenant, r.FromStudentNo, true)).Sum(l => l.RemainingAmount);
        if (r.Amount > available) return Results.Refused($"Only {Results.Money(available)} advance is available to transfer.");
        return await _approvals.SubmitAsync(ApprovalTypes.AdvanceTransfer, r.FromStudentNo, r.ToStudentNo,
            $"Transfer {Results.Money(r.Amount)} advance {r.FromStudentNo} -> {r.ToStudentNo} ({r.ReasonCode})", r.Amount, r, r.IdempotencyKey);
    }
}

public sealed class RefundService : IRefundService
{
    private readonly IRefundRepository _repo; private readonly ICurrentUser _user;
    public RefundService(IRefundRepository repo, ICurrentUser user) { _repo = repo; _user = user; }
    public Task<List<RefundDto>> GetRefundsAsync(string? status, string? studentNo) => _repo.GetRefundsAsync(_user.Tenant, status, studentNo);
    public Task<PostingResult> RequestAsync(RefundRequestInput r) => _repo.RequestAsync(_user.Tenant, r);
    public Task<PostingResult> DecideAsync(long refundId, DecisionRequest r) => _repo.DecideAsync(_user.Tenant, refundId, r);
    public Task<PostingResult> PayAsync(long refundId, PayRefundRequest r) => _repo.PayAsync(_user.Tenant, refundId, r);
}

/// <summary>Maker-checker queue. The maker's request is stored as JSON; the approver's decision posts it with
/// MakerId = requester and CheckerId = approver. The original idempotency key makes a repeated approval harmless.</summary>
public sealed class ApprovalService : IApprovalService
{
    private static readonly JsonSerializerOptions JsonOpts = new(JsonSerializerDefaults.Web);
    private readonly IApprovalRepository _repo; private readonly IChallanRepository _challans; private readonly IReceiptRepository _receipts;
    private readonly IAdvanceRepository _advance; private readonly ICurrentUser _user; private readonly ILogger<ApprovalService> _log;

    public ApprovalService(IApprovalRepository repo, IChallanRepository challans, IReceiptRepository receipts, IAdvanceRepository advance,
        ICurrentUser user, ILogger<ApprovalService> log)
    { _repo = repo; _challans = challans; _receipts = receipts; _advance = advance; _user = user; _log = log; }

    public Task<List<ApprovalDto>> GetApprovalsAsync(string? status) => _repo.GetApprovalsAsync(_user.Tenant, status);

    public async Task<PostingResult> SubmitAsync(string requestType, string? studentNo, string? documentRef, string summary, decimal? amount, object payload, string idempotencyKey)
    {
        var result = await _repo.SubmitAsync(_user.Tenant, studentNo, requestType, documentRef, summary.Length > 500 ? summary[..500] : summary,
            amount, JsonSerializer.Serialize(payload, payload.GetType(), JsonOpts), idempotencyKey);
        result.SentForApproval = result.Success;
        return result;
    }

    public async Task<PostingResult> DecideAsync(long requestId, DecisionRequest r)
    {
        var t = _user.Tenant;
        var (claimResult, claim) = await _repo.ClaimAsync(requestId, t.UserId);
        if (!claimResult.Success || claim is null) return claimResult;
        if (claim.GroupCode != t.GroupCode || claim.BranchCode != t.BranchCode) return Results.Refused("Request belongs to another branch.");

        if (!r.Approve)
            return await _repo.CompleteAsync(requestId, t.UserId, "REJECTED", r.Remarks, null, "Rejected by approver.");

        PostingResult posted;
        try
        {
            posted = await DispatchAsync(claim, t.UserId);
        }
        catch (JsonException ex)
        {
            _log.LogError(ex, "Approval {RequestId} payload could not be read", requestId);
            posted = new PostingResult { ResultCode = 2, Message = "Stored request could not be read." };
        }

        var complete = await _repo.CompleteAsync(requestId, t.UserId, posted.Success ? "APPROVED" : "FAILED", r.Remarks, posted.FinancialEventId, posted.Message);
        if (!complete.Success) _log.LogWarning("Approval {RequestId} posted ({Code}) but the queue row was not updated: {Msg}", requestId, posted.ResultCode, complete.Message);
        return posted;
    }

    private async Task<PostingResult> DispatchAsync(ApprovalClaim c, string checkerId)
    {
        T Read<T>() => JsonSerializer.Deserialize<T>(c.PayloadJson, JsonOpts) ?? throw new JsonException("Empty payload");
        return c.RequestType switch
        {
            ApprovalTypes.ChallanAmend => await _challans.AmendAsync(Read<AmendChallanRequest>(), c.MakerId, checkerId, c.IdempotencyKey),
            ApprovalTypes.ChallanCancel => await _challans.CancelAsync(Read<CancelChallanRequest>(), c.MakerId, checkerId, c.IdempotencyKey),
            ApprovalTypes.ChallanReopen => await _challans.ReopenAsync(Read<ReopenChallanRequest>(), c.MakerId, checkerId, c.IdempotencyKey),
            ApprovalTypes.ReceiptRevision => await _receipts.ReviseAsync(Read<ReviseReceiptRequest>(), c.MakerId, checkerId, c.IdempotencyKey),
            ApprovalTypes.ReceiptReallocation => await _receipts.ReallocateAsync(Read<ReallocateRequest>(), c.MakerId, checkerId, c.IdempotencyKey),
            ApprovalTypes.ReceiptEdit => await _receipts.EditAsync(Read<EditReceiptRequest>(), c.MakerId, checkerId, c.IdempotencyKey),
            ApprovalTypes.ReceiptCancel => await _receipts.CancelAsync(Read<CancelReceiptRequest>(), c.MakerId, checkerId, c.IdempotencyKey),
            ApprovalTypes.AdvanceAdjust => await _advance.AdjustAsync(c.GroupCode, c.BranchCode, c.SessionFor, Read<AdjustAdvanceRequest>(), c.MakerId, checkerId, c.IdempotencyKey),
            ApprovalTypes.AdvanceAdjustReversal => await _advance.ReverseAdjustmentAsync(Read<ReverseAdjustmentRequest>(), c.MakerId, checkerId, c.IdempotencyKey),
            ApprovalTypes.AdvanceTransfer => await _advance.TransferAsync(c.GroupCode, c.BranchCode, c.SessionFor, Read<TransferAdvanceRequest>(), c.MakerId, checkerId, c.IdempotencyKey),
            _ => Results.Refused($"Unknown request type {c.RequestType}.")
        };
    }
}

public sealed class ReportService : IReportService
{
    private readonly ILedgerRepository _ledger; private readonly IMasterRepository _masters; private readonly ICurrentUser _user;
    public ReportService(ILedgerRepository ledger, IMasterRepository masters, ICurrentUser user) { _ledger = ledger; _masters = masters; _user = user; }
    private static int Size(int s) => Math.Clamp(s, 1, 1000);

    public Task<MastersDto> GetMastersAsync() => _masters.GetMastersAsync(_user.Tenant.GroupCode, _user.Tenant.BranchCode);
    public Task<DashboardDto> GetDashboardAsync(DateTime? asOf) => _ledger.GetDashboardAsync(_user.Tenant, asOf);
    public Task<List<FeeHeadLedgerRow>> GetFeeHeadLedgerAsync(string? studentNo, long? challanId, DateTime? from, DateTime? to, string? transType, int pageNo, int pageSize) =>
        _ledger.GetFeeHeadLedgerAsync(_user.Tenant, studentNo, challanId, from, to, transType, Math.Max(1, pageNo), Size(pageSize));
    public Task<List<StudentLedgerRow>> GetStudentLedgerAsync(string? studentNo, int pageNo, int pageSize) => _ledger.GetStudentLedgerAsync(_user.Tenant, studentNo, Math.Max(1, pageNo), Size(pageSize));
    public Task<List<AdvanceLedgerRow>> GetAdvanceLedgerAsync(string? studentNo, int pageNo, int pageSize) => _ledger.GetAdvanceLedgerAsync(_user.Tenant, studentNo, Math.Max(1, pageNo), Size(pageSize));
    public Task<List<JournalDto>> GetJournalsAsync(DateTime? from, DateTime? to, string? accountCode, int pageNo, int pageSize) => _ledger.GetJournalsAsync(_user.Tenant, from, to, accountCode, Math.Max(1, pageNo), Size(pageSize));
    public Task<List<JournalLineDto>> GetJournalLinesAsync(long journalId) => _ledger.GetJournalLinesAsync(_user.Tenant, journalId);
    public Task<List<TrialBalanceRow>> GetTrialBalanceAsync(DateTime? asOf) => _ledger.GetTrialBalanceAsync(_user.Tenant, asOf);
    public Task<ReconciliationDto> GetReconciliationAsync() => _ledger.GetReconciliationAsync(_user.Tenant);
    public Task<List<EventDto>> GetEventsAsync(string? studentNo, string? eventType, DateTime? from, DateTime? to, int pageNo, int pageSize) =>
        _ledger.GetEventsAsync(_user.Tenant, studentNo, eventType, from, to, Math.Max(1, pageNo), Size(pageSize));

    public async Task<EventDetailDto> GetEventDetailAsync(long financialEventId)
    {
        var d = await _ledger.GetEventDetailAsync(financialEventId);
        var t = _user.Tenant;
        return d.Event is { } e && e.GroupCode == t.GroupCode && e.BranchCode == t.BranchCode ? d : new EventDetailDto();
    }
}

public sealed class SettlementService : ISettlementService
{
    private readonly ISettlementRepository _repo; private readonly IMasterRepository _masters; private readonly ICurrentUser _user;
    public SettlementService(ISettlementRepository repo, IMasterRepository masters, ICurrentUser user) { _repo = repo; _masters = masters; _user = user; }
    public Task<PendingClearingDto> GetPendingAsync() => _repo.GetPendingAsync(_user.Tenant);
    public Task<PostingResult> SettleAsync(SettleGatewayRequest r) => _repo.SettleAsync(_user.Tenant, r);
    public Task<PostingResult> ClearChequeAsync(ClearChequeRequest r) => _repo.ClearChequeAsync(_user.Tenant, r);
    public Task<PostingResult> SetPeriodStatusAsync(PeriodStatusRequest r) => _masters.SetPeriodStatusAsync(_user.Tenant, r);
}
