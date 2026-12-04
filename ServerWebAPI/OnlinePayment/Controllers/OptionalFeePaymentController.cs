using ApplicationInterface.OnlinePayment;
using DomainModel.OnlinePayment;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using MyApp.Common;

namespace ServerWebAPI.OnlinePayment.Controllers
{
    [ApiController]
    [Route("api/[controller]")]
    [ApiExplorerSettings(GroupName = "FinanceManagement")]
    public class OptionalFeePaymentController : ControllerBase
    {
        private const string LinkError = "This payment link is not valid. Please use the link shared by the school.";
        private const string SessionError = "Your session has expired. Please login again.";

        private readonly IOptionalFeePayment _service;
        private readonly ILogger<OptionalFeePaymentController> _logger;

        public OptionalFeePaymentController(IOptionalFeePayment service, ILogger<OptionalFeePaymentController> logger)
        {
            _service = service;
            _logger = logger;
        }

        [Authorize]
        [HttpPost("GetLoginLink")]
        public async Task<IActionResult> GetLoginLink([FromBody] OptionalFeeLinkRequest request)
        {
            try
            {
                var link = await _service.GetLoginLinkAsync(request);
                return link != null
                    ? Ok(ApiResponse<OptionalFeeLinkResult>.Ok(link, "Payment link is ready.", code: 1))
                    : Ok(Failed<OptionalFeeLinkResult>(-99, 500, "Payment link is not set up. Please contact the administrator."));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OptionalFeePayment GetLoginLink failed");
                return Error<OptionalFeeLinkResult>("Unable to create the payment link right now.");
            }
        }

        [AllowAnonymous]
        [HttpPost("GetSchool")]
        public async Task<IActionResult> GetSchool([FromBody] OptionalFeeSchoolRequest request)
        {
            try
            {
                var school = await _service.GetSchoolAsync(request.SchoolKey);
                return school != null
                    ? Ok(ApiResponse<OptionalFeeSchoolInfo>.Ok(school, "School loaded.", code: 1))
                    : Ok(Failed<OptionalFeeSchoolInfo>(-1, 404, LinkError));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OptionalFeePayment GetSchool failed");
                return Error<OptionalFeeSchoolInfo>("Unable to load the payment page right now. Please try again.");
            }
        }

        [EnableRateLimiting("V3MAPI_Call_Limit")]
        [AllowAnonymous]
        [HttpPost("Login")]
        public async Task<IActionResult> Login([FromBody] OptionalFeeLoginRequest request)
        {
            try
            {
                var (code, result) = await _service.LoginAsync(request);
                if (code == 1 && result != null)
                    return Ok(ApiResponse<OptionalFeeLoginResult>.Ok(result, "Student verified.", code: 1));

                return Ok(code == -1
                    ? Failed<OptionalFeeLoginResult>(code, 404, LinkError)
                    : Failed<OptionalFeeLoginResult>(code, 401, "Admission number or date of birth is not correct. Please check and try again."));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OptionalFeePayment Login failed");
                return Error<OptionalFeeLoginResult>("Unable to verify the student right now. Please try again.");
            }
        }

        [AllowAnonymous]
        [HttpPost("GetOptionalFees")]
        public async Task<IActionResult> GetOptionalFees([FromBody] OptionalFeeKeyRequest request)
        {
            try
            {
                var (code, info) = await _service.GetOptionalFeesAsync(request.Key);
                if (code == 1 && info != null)
                    return Ok(ApiResponse<OptionalFeeInfo>.Ok(info, "Data fetched successfully.", code: 1));

                return Ok(code == -1
                    ? Failed<OptionalFeeInfo>(code, 401, SessionError)
                    : Failed<OptionalFeeInfo>(code, 404, "Student record was not found."));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OptionalFeePayment GetOptionalFees failed");
                return Error<OptionalFeeInfo>("Unable to load the fee details right now. Please try again.");
            }
        }

        [EnableRateLimiting("V3MAPI_Call_Limit")]
        [AllowAnonymous]
        [HttpPost("StartPayment")]
        public async Task<IActionResult> StartPayment([FromBody] OptionalFeePayRequest request)
        {
            try
            {
                var (code, start) = await _service.StartPaymentAsync(request);
                if (code == 1 && start != null)
                    return Ok(ApiResponse<OptionalFeeGatewayStart>.Ok(start, "Redirecting to the payment page.", code: 1));

                return Ok(code switch
                {
                    -1 => Failed<OptionalFeeGatewayStart>(code, 401, SessionError),
                    -2 => Failed<OptionalFeeGatewayStart>(code, 404, "Student record was not found."),
                    -3 => Failed<OptionalFeeGatewayStart>(code, 422, "Selected fee head is not available now. Please refresh and select again."),
                    -4 => Failed<OptionalFeeGatewayStart>(code, 409, "A selected fee head is already paid. Please refresh the page."),
                    -5 => Failed<OptionalFeeGatewayStart>(code, 403, "The selected payment method is not available. Please choose another one."),
                    -6 => Failed<OptionalFeeGatewayStart>(code, 502, "Payment gateway is not responding right now. Please try again after some time."),
                    _ => Failed<OptionalFeeGatewayStart>(code, 500, "Unable to start the payment right now. Please try again.")
                });
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OptionalFeePayment StartPayment failed");
                return Error<OptionalFeeGatewayStart>("Unable to start the payment right now. Please try again.");
            }
        }

        [EnableRateLimiting("V3MAPI_Call_Limit")]
        [AllowAnonymous]
        [HttpPost("VerifyPayment")]
        public async Task<IActionResult> VerifyPayment([FromBody] OptionalFeeVerifyRequest request)
        {
            try
            {
                var (code, result) = await _service.VerifyPaymentAsync(request);
                if (code == 1 && result != null)
                    return Ok(ApiResponse<OptionalFeeVerifyResult>.Ok(result, result.Status == "FAILED"
                        ? "Payment failed. Please try again."
                        : "Payment status checked.", code: 1));

                return Ok(code switch
                {
                    -1 => Failed<OptionalFeeVerifyResult>(code, 404, "Payment order was not found."),
                    -5 => Failed<OptionalFeeVerifyResult>(code, 403, "Online payment is not available yet. Please contact the school."),
                    _ => Failed<OptionalFeeVerifyResult>(code, 502, "Payment status could not be checked right now. If money is deducted, it will be updated automatically.")
                });
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OptionalFeePayment VerifyPayment failed");
                return Error<OptionalFeeVerifyResult>("Payment status could not be checked right now. Please try again.");
            }
        }

        private static ApiResponse<T> Failed<T>(int code, int status, string message) => new()
        {
            Success = false,
            Code = code,
            Status = status,
            Message = message
        };

        private ObjectResult Error<T>(string message) =>
            StatusCode(StatusCodes.Status500InternalServerError, ApiResponse<T>.Fail(message));
    }
}
