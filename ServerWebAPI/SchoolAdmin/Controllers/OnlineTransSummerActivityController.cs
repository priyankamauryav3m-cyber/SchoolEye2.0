using ApplicationInterface.SchoolAdmin;
using DomainModel.SchoolAdmin;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using MyApp.Common;

namespace ServerWebAPI.SchoolAdmin.Controllers
{
    [ApiController]
    [Route("api/[controller]")]
    [ApiExplorerSettings(GroupName = "Admission")]
    [Authorize]
    public class OnlineTransSummerActivityController : ControllerBase
    {
        private readonly IOnlineTransSummerActivity _service;
        private readonly ILogger<OnlineTransSummerActivityController> _logger;

        public OnlineTransSummerActivityController(IOnlineTransSummerActivity service, ILogger<OnlineTransSummerActivityController> logger)
        {
            _service = service;
            _logger = logger;
        }

        [HttpPost("GetPaymentGateways")]
        public async Task<IActionResult> GetPaymentGateways([FromBody] PaymentGatewaySearch search)
        {
            if (search == null || !ModelState.IsValid)
                return BadRequest(ApiResponse<List<string>>.Fail("Group / branch not found."));

            try
            {
                var data = (await _service.GetPaymentGatewaysAsync(search)).ToList();
                return Ok(new ApiResponse<List<string>> { Success = true, Code = 1, Status = 200, Message = "Success", Data = data });
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "GetPaymentGateways failed");
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<List<string>>.Fail("An error occurred while fetching the payment gateways."));
            }
        }

        [HttpPost("VerifyTransactions")]
        public async Task<IActionResult> VerifyTransactions([FromBody] OnlineTransVerifyRequest request, CancellationToken ct)
        {
            if (request == null)
                return BadRequest(ApiResponse<OnlineTransVerifyResult>.Fail("Invalid verify request."));
            if (!ModelState.IsValid)
            {
                var message = ModelState.Values.SelectMany(v => v.Errors).Select(e => e.ErrorMessage)
                    .FirstOrDefault(m => !string.IsNullOrWhiteSpace(m)) ?? "Invalid verify request.";
                return BadRequest(ApiResponse<OnlineTransVerifyResult>.Fail(message));
            }
            if (request.RefNos.Any(x => string.IsNullOrWhiteSpace(x) || x.Trim().Length > 100))
                return BadRequest(ApiResponse<OnlineTransVerifyResult>.Fail("Invalid transaction id."));

            try
            {
                var data = await _service.VerifyAsync(request, ct);
                return Ok(new ApiResponse<OnlineTransVerifyResult>
                {
                    Success = true,
                    Code = 1,
                    Status = 200,
                    Message = $"Verified: {data.Successful} successful, {data.Failed} failed, {data.Pending} pending, {data.Skipped} skipped.",
                    Data = data
                });
            }
            catch (OperationCanceledException)
            {
                return StatusCode(499, ApiResponse<OnlineTransVerifyResult>.Fail("Verify was cancelled."));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OnlineTransSummerActivity VerifyTransactions failed");
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<OnlineTransVerifyResult>.Fail("An error occurred while verifying the transactions."));
            }
        }

        [HttpPost("SettleTransactions")]
        public async Task<IActionResult> SettleTransactions([FromBody] PaymentGatewaySearch request, CancellationToken ct)
        {
            if (request == null || !ModelState.IsValid)
                return BadRequest(ApiResponse<OnlineTransSettleResult>.Fail("Group / branch not found."));

            try
            {
                var data = await _service.SettleAsync(request, ct);
                return Ok(new ApiResponse<OnlineTransSettleResult>
                {
                    Success = true,
                    Code = 1,
                    Status = 200,
                    Message = data.Rows.Count == 0 ? "No payment gateway is configured for settlement in this branch." : "Success",
                    Data = data
                });
            }
            catch (OperationCanceledException)
            {
                return StatusCode(499, ApiResponse<OnlineTransSettleResult>.Fail("Settlement was cancelled."));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OnlineTransSummerActivity SettleTransactions failed");
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<OnlineTransSettleResult>.Fail("An error occurred while settling the transactions."));
            }
        }

        [HttpPost("Search")]
        public async Task<IActionResult> Search([FromBody] OnlineTransSummerActivitySearch search)
        {
            if (search == null || !ModelState.IsValid)
                return BadRequest(ApiResponse<List<OnlineTransSummerActivityRow>>.Fail("Invalid search request."));
            if (search.TransFromDate.HasValue && search.TransToDate.HasValue && search.TransFromDate.Value.Date > search.TransToDate.Value.Date)
                return BadRequest(ApiResponse<List<OnlineTransSummerActivityRow>>.Fail("Trans. date from cannot be after trans. date to."));
            if (!string.IsNullOrWhiteSpace(search.TransType)
                && !string.Equals(search.TransType.Trim(), OnlineTransSummerActivityRow.SummerActivityFeeType, StringComparison.OrdinalIgnoreCase))
                return BadRequest(ApiResponse<List<OnlineTransSummerActivityRow>>.Fail("Invalid fee type."));

            try
            {
                var data = (await _service.SearchAsync(search)).ToList();
                return Ok(new ApiResponse<List<OnlineTransSummerActivityRow>>
                {
                    Success = true,
                    Code = 1,
                    Status = 200,
                    Message = data.Count > 0 ? "Success" : "No transaction found.",
                    Data = data
                });
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OnlineTransSummerActivity Search failed");
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<List<OnlineTransSummerActivityRow>>.Fail("An error occurred while fetching the transactions."));
            }
        }
    }
}
