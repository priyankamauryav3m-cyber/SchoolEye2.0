using System.Security.Claims;
using FeeMgt.ApplicationInterface;
using FeeMgt.DomainModel.Common;
using FeeMgt.DomainModel.Fee;
using FeeMgt.ServerWebAPI.Infrastructure;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.BearerToken;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Options;

namespace FeeMgt.ServerWebAPI.Controllers;

public sealed class AuthController : FeeControllerBase
{
    private readonly IAuthService _auth;
    private readonly IOptionsMonitor<BearerTokenOptions> _bearer;
    private readonly IConfiguration _config;

    public AuthController(IAuthService auth, IOptionsMonitor<BearerTokenOptions> bearer, IConfiguration config)
    { _auth = auth; _bearer = bearer; _config = config; }

    /// <summary>Issues a bearer token carrying the user's tenant (group, branch, session) and roles.</summary>
    [AllowAnonymous, HttpPost("login")]
    public ActionResult<ApiResponse<LoginResponse>> Login([FromBody] LoginRequest request)
    {
        var user = _auth.ValidateUser(request);
        if (user is null) return Unauthorized(ApiResponse<LoginResponse>.Fail("Invalid user id or password."));

        var claims = new List<Claim>
        {
            new(ClaimTypes.NameIdentifier, user.UserId),
            new(ClaimTypes.Name, user.DisplayName),
            new(FeeClaims.GroupCode, user.GroupCode.ToString()),
            new(FeeClaims.BranchCode, user.BranchCode.ToString()),
            new(FeeClaims.SessionFor, user.SessionFor)
        };
        claims.AddRange(user.Roles.Select(r => new Claim(ClaimTypes.Role, r)));
        var principal = new ClaimsPrincipal(new ClaimsIdentity(claims, BearerTokenDefaults.AuthenticationScheme));

        var expires = DateTimeOffset.UtcNow.AddMinutes(_config.GetValue("Auth:TokenLifetimeMinutes", 480));
        var props = new AuthenticationProperties { IssuedUtc = DateTimeOffset.UtcNow, ExpiresUtc = expires };
        var protector = _bearer.Get(BearerTokenDefaults.AuthenticationScheme).BearerTokenProtector;
        user.Token = protector.Protect(new AuthenticationTicket(principal, props, BearerTokenDefaults.AuthenticationScheme));
        user.ExpiresAtUtc = expires.UtcDateTime;
        return OkData(user, "Signed in.");
    }
}

public sealed class MastersController : FeeControllerBase
{
    private readonly IReportService _svc;
    public MastersController(IReportService svc) => _svc = svc;
    [HttpGet] public async Task<ActionResult<ApiResponse<MastersDto>>> Get() => OkData(await _svc.GetMastersAsync());
}

public sealed class DashboardController : FeeControllerBase
{
    private readonly IReportService _svc;
    public DashboardController(IReportService svc) => _svc = svc;
    [HttpGet] public async Task<ActionResult<ApiResponse<DashboardDto>>> Get([FromQuery] DateTime? asOf) => OkData(await _svc.GetDashboardAsync(asOf));
}

public sealed class StudentsController : FeeControllerBase
{
    private readonly IStudentService _svc;
    public StudentsController(IStudentService svc) => _svc = svc;

    [HttpGet] public async Task<ActionResult<ApiResponse<List<StudentDto>>>> Search([FromQuery] string? q) => OkData(await _svc.SearchAsync(q));

    [HttpGet("{studentNo}/account")]
    public async Task<ActionResult<ApiResponse<StudentAccountDto>>> Account(string studentNo)
    {
        var a = await _svc.GetAccountAsync(studentNo);
        return a.Profile is null ? NotFoundData<StudentAccountDto>("Student not found in this branch and session.") : OkData(a);
    }

    [HttpGet("{studentNo}/open-lines")]
    public async Task<ActionResult<ApiResponse<List<OpenLineDto>>>> OpenLines(string studentNo) => OkData(await _svc.GetOpenLinesAsync(studentNo));
}

public sealed class ChallansController : FeeControllerBase
{
    private readonly IChallanService _svc;
    public ChallansController(IChallanService svc) => _svc = svc;

    [HttpGet]
    public async Task<ActionResult<ApiResponse<List<ChallanListItem>>>> List([FromQuery] string? studentNo, [FromQuery] string? status, [FromQuery] DateTime? from,
        [FromQuery] DateTime? to, [FromQuery] string? search, [FromQuery] int pageNo = 1, [FromQuery] int pageSize = 500) =>
        OkData(await _svc.GetChallansAsync(studentNo, status, from, to, search, pageNo, pageSize));

    [HttpGet("{id:long}")]
    public async Task<ActionResult<ApiResponse<ChallanDetailDto>>> Detail(long id) =>
        await _svc.GetDetailAsync(id) is { } d ? OkData(d) : NotFoundData<ChallanDetailDto>("Challan not found.");

    [HttpPost, Authorize(Roles = FeeRoles.MakerOrAbove)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Create([FromBody] CreateChallanRequest r) => Posted(await _svc.CreateAsync(r));

    [HttpPost("{id:long}/amend"), Authorize(Roles = FeeRoles.MakerOrAbove)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Amend(long id, [FromBody] AmendChallanRequest r)
    { r.ChallanId = id; return Posted(await _svc.SubmitAmendmentAsync(r)); }

    [HttpPost("{id:long}/cancel"), Authorize(Roles = FeeRoles.MakerOrAbove)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Cancel(long id, [FromBody] CancelChallanRequest r)
    { r.ChallanId = id; return Posted(await _svc.SubmitCancellationAsync(r)); }

    [HttpPost("{id:long}/reopen"), Authorize(Roles = FeeRoles.MakerOrAbove)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Reopen(long id, [FromBody] ReopenChallanRequest r)
    { r.ChallanId = id; return Posted(await _svc.SubmitReopeningAsync(r)); }
}

public sealed class ReceiptsController : FeeControllerBase
{
    private readonly IReceiptService _svc;
    public ReceiptsController(IReceiptService svc) => _svc = svc;

    [HttpGet]
    public async Task<ActionResult<ApiResponse<List<ReceiptListItem>>>> List([FromQuery] string? studentNo, [FromQuery] string? mode, [FromQuery] string? status,
        [FromQuery] DateTime? from, [FromQuery] DateTime? to, [FromQuery] string? search, [FromQuery] int pageNo = 1, [FromQuery] int pageSize = 500) =>
        OkData(await _svc.GetReceiptsAsync(studentNo, mode, status, from, to, search, pageNo, pageSize));

    [HttpGet("{id:long}")]
    public async Task<ActionResult<ApiResponse<ReceiptDetailDto>>> Detail(long id) =>
        await _svc.GetDetailAsync(id) is { } d ? OkData(d) : NotFoundData<ReceiptDetailDto>("Receipt not found.");

    [HttpPost, Authorize(Roles = FeeRoles.MakerOrAbove)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Create([FromBody] CreateReceiptRequest r) => Posted(await _svc.CreateAsync(r));

    [HttpPost("{id:long}/revise"), Authorize(Roles = FeeRoles.MakerOrAbove)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Revise(long id, [FromBody] ReviseReceiptRequest r)
    { r.ReceiptId = id; return Posted(await _svc.ReviseAsync(r)); }

    [HttpPost("{id:long}/reallocate"), Authorize(Roles = FeeRoles.MakerOrAbove)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Reallocate(long id, [FromBody] ReallocateRequest r)
    { r.ReceiptId = id; return Posted(await _svc.SubmitReallocationAsync(r)); }

    [HttpGet("{id:long}/edit-lines")]
    public async Task<ActionResult<ApiResponse<List<ReceiptEditLineDto>>>> EditLines(long id) => OkData(await _svc.GetEditLinesAsync(id));

    [HttpPost("{id:long}/edit"), Authorize(Roles = FeeRoles.MakerOrAbove)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Edit(long id, [FromBody] EditReceiptRequest r)
    { r.ReceiptId = id; return Posted(await _svc.SubmitEditAsync(r)); }

    [HttpPost("{id:long}/cancel"), Authorize(Roles = FeeRoles.MakerOrAbove)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Cancel(long id, [FromBody] CancelReceiptRequest r)
    { r.ReceiptId = id; return Posted(await _svc.SubmitCancellationAsync(r)); }
}

public sealed class AdvanceController : FeeControllerBase
{
    private readonly IAdvanceService _svc;
    public AdvanceController(IAdvanceService svc) => _svc = svc;

    [HttpGet("lots")]
    public async Task<ActionResult<ApiResponse<List<AdvanceLotDto>>>> Lots([FromQuery] string? studentNo, [FromQuery] bool onlyOpen = true) => OkData(await _svc.GetLotsAsync(studentNo, onlyOpen));

    [HttpGet("adjustments")]
    public async Task<ActionResult<ApiResponse<List<AdjustmentDto>>>> Adjustments([FromQuery] string? studentNo) => OkData(await _svc.GetAdjustmentsAsync(studentNo));

    [HttpGet("transfers")]
    public async Task<ActionResult<ApiResponse<List<TransferDto>>>> Transfers() => OkData(await _svc.GetTransfersAsync());

    [HttpPost("adjust"), Authorize(Roles = FeeRoles.MakerOrAbove)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Adjust([FromBody] AdjustAdvanceRequest r) => Posted(await _svc.SubmitAdjustmentAsync(r));

    [HttpPost("adjustments/{id:long}/reverse"), Authorize(Roles = FeeRoles.MakerOrAbove)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Reverse(long id, [FromBody] ReverseAdjustmentRequest r)
    { r.AdjustmentId = id; return Posted(await _svc.SubmitReversalAsync(r)); }

    [HttpPost("transfer"), Authorize(Roles = FeeRoles.MakerOrAbove)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Transfer([FromBody] TransferAdvanceRequest r) => Posted(await _svc.SubmitTransferAsync(r));
}

public sealed class RefundsController : FeeControllerBase
{
    private readonly IRefundService _svc;
    public RefundsController(IRefundService svc) => _svc = svc;

    [HttpGet]
    public async Task<ActionResult<ApiResponse<List<RefundDto>>>> List([FromQuery] string? status, [FromQuery] string? studentNo) => OkData(await _svc.GetRefundsAsync(status, studentNo));

    [HttpPost, Authorize(Roles = FeeRoles.MakerOrAbove)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Create([FromBody] RefundRequestInput r) => Posted(await _svc.RequestAsync(r));

    [HttpPost("{id:long}/decide"), Authorize(Roles = FeeRoles.ApproverOrAdmin)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Decide(long id, [FromBody] DecisionRequest r) => Posted(await _svc.DecideAsync(id, r));

    [HttpPost("{id:long}/pay"), Authorize(Roles = FeeRoles.ApproverOrAdmin)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Pay(long id, [FromBody] PayRefundRequest r) => Posted(await _svc.PayAsync(id, r));
}

public sealed class ApprovalsController : FeeControllerBase
{
    private readonly IApprovalService _svc;
    public ApprovalsController(IApprovalService svc) => _svc = svc;

    [HttpGet]
    public async Task<ActionResult<ApiResponse<List<ApprovalDto>>>> List([FromQuery] string? status) => OkData(await _svc.GetApprovalsAsync(status));

    [HttpPost("{id:long}/decide"), Authorize(Roles = FeeRoles.ApproverOrAdmin)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Decide(long id, [FromBody] DecisionRequest r) => Posted(await _svc.DecideAsync(id, r));
}

public sealed class LedgersController : FeeControllerBase
{
    private readonly IReportService _svc;
    public LedgersController(IReportService svc) => _svc = svc;

    [HttpGet("fee-head")]
    public async Task<ActionResult<ApiResponse<List<FeeHeadLedgerRow>>>> FeeHead([FromQuery] string? studentNo, [FromQuery] long? challanId, [FromQuery] DateTime? from,
        [FromQuery] DateTime? to, [FromQuery] string? transType, [FromQuery] int pageNo = 1, [FromQuery] int pageSize = 500) =>
        OkData(await _svc.GetFeeHeadLedgerAsync(studentNo, challanId, from, to, transType, pageNo, pageSize));

    [HttpGet("student")]
    public async Task<ActionResult<ApiResponse<List<StudentLedgerRow>>>> Student([FromQuery] string? studentNo, [FromQuery] int pageNo = 1, [FromQuery] int pageSize = 500) =>
        OkData(await _svc.GetStudentLedgerAsync(studentNo, pageNo, pageSize));

    [HttpGet("advance")]
    public async Task<ActionResult<ApiResponse<List<AdvanceLedgerRow>>>> Advance([FromQuery] string? studentNo, [FromQuery] int pageNo = 1, [FromQuery] int pageSize = 500) =>
        OkData(await _svc.GetAdvanceLedgerAsync(studentNo, pageNo, pageSize));

    [HttpGet("journals")]
    public async Task<ActionResult<ApiResponse<List<JournalDto>>>> Journals([FromQuery] DateTime? from, [FromQuery] DateTime? to, [FromQuery] string? accountCode,
        [FromQuery] int pageNo = 1, [FromQuery] int pageSize = 500) => OkData(await _svc.GetJournalsAsync(from, to, accountCode, pageNo, pageSize));

    [HttpGet("journals/{id:long}/lines")]
    public async Task<ActionResult<ApiResponse<List<JournalLineDto>>>> JournalLines(long id) => OkData(await _svc.GetJournalLinesAsync(id));

    [HttpGet("trial-balance")]
    public async Task<ActionResult<ApiResponse<List<TrialBalanceRow>>>> TrialBalance([FromQuery] DateTime? asOf) => OkData(await _svc.GetTrialBalanceAsync(asOf));

    [HttpGet("reconciliation")]
    public async Task<ActionResult<ApiResponse<ReconciliationDto>>> Reconciliation() => OkData(await _svc.GetReconciliationAsync());

    [HttpGet("events")]
    public async Task<ActionResult<ApiResponse<List<EventDto>>>> Events([FromQuery] string? studentNo, [FromQuery] string? eventType, [FromQuery] DateTime? from,
        [FromQuery] DateTime? to, [FromQuery] int pageNo = 1, [FromQuery] int pageSize = 500) =>
        OkData(await _svc.GetEventsAsync(studentNo, eventType, from, to, pageNo, pageSize));

    [HttpGet("events/{id:long}")]
    public async Task<ActionResult<ApiResponse<EventDetailDto>>> EventDetail(long id) =>
        await _svc.GetEventDetailAsync(id) is { Event: not null } d ? OkData(d) : NotFoundData<EventDetailDto>("Event not found.");
}

public sealed class SettlementController : FeeControllerBase
{
    private readonly ISettlementService _svc;
    public SettlementController(ISettlementService svc) => _svc = svc;

    [HttpGet("pending")]
    public async Task<ActionResult<ApiResponse<PendingClearingDto>>> Pending() => OkData(await _svc.GetPendingAsync());

    [HttpPost("gateway"), Authorize(Roles = FeeRoles.ApproverOrAdmin)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Settle([FromBody] SettleGatewayRequest r) => Posted(await _svc.SettleAsync(r));

    [HttpPost("cheque"), Authorize(Roles = FeeRoles.ApproverOrAdmin)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Clear([FromBody] ClearChequeRequest r) => Posted(await _svc.ClearChequeAsync(r));

    [HttpPost("periods"), Authorize(Roles = FeeRoles.Admin)]
    public async Task<ActionResult<ApiResponse<PostingResult>>> Period([FromBody] PeriodStatusRequest r) => Posted(await _svc.SetPeriodStatusAsync(r));
}
