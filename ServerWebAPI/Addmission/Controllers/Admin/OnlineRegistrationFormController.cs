using ApplicationInterface.SuperAdmin;
using DomainModel.Admin;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using MyApp.Common;

namespace ServerWebAPI.Addmission.Controllers.Admin
{
    // public Online Registration Form (opened from the school link, no login).
    // Only GetLink needs a login; the other calls take the link key, which is the only input that selects the school.
    [ApiController]
    [Route("api/[controller]")]
    [ApiExplorerSettings(GroupName = "Admission")]
    public class OnlineRegistrationFormController : ControllerBase
    {
        private const string LinkError = "This registration link is not valid. Please use the link shared by the school.";
        private const string ClosedError = "Online registration is not open right now. Please contact the school.";

        private readonly IOnlineRegistrationLink _service;
        private readonly ILogger<OnlineRegistrationFormController> _logger;

        public OnlineRegistrationFormController(IOnlineRegistrationLink service, ILogger<OnlineRegistrationFormController> logger)
        {
            _service = service;
            _logger = logger;
        }

        private static string Message(int code) => code switch
        {
            -1 => LinkError,
            -2 => "Online registration is not open for the selected session. Please select another session or contact the school.",
            -3 => "Please fill the registration form.",
            _ => "Registration could not be saved. Please try again."
        };

        // link of the public form for the logged-in user's school
        [Authorize]
        [HttpPost("GetLink")]
        public async Task<IActionResult> GetLink([FromBody] OnlineRegistrationLinkRequest request)
        {
            try
            {
                var link = await _service.GetLinkAsync(request);
                return link != null
                    ? Ok(ApiResponse<OnlineRegistrationLinkResult>.Ok(link, "Registration link is ready.", code: 1))
                    : Ok(Failed<OnlineRegistrationLinkResult>(-99, 500, "Registration link is not set up. Please contact the administrator."));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OnlineRegistrationForm GetLink failed");
                return Error<OnlineRegistrationLinkResult>("Unable to create the registration link right now.");
            }
        }

        // Group / Branch dropdown of the form (each branch carries only its key)
        [AllowAnonymous]
        [EnableRateLimiting("V3MAPI_Call_Limit")]
        [HttpGet("GetSchools")]
        public async Task<IActionResult> GetSchools()
        {
            try
            {
                var schools = await _service.GetSchoolsAsync();
                return Ok(ApiResponse<List<OnlineRegistrationSchoolGroup>>.Ok(schools, "Schools loaded.", code: 1));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OnlineRegistrationForm GetSchools failed");
                return Error<List<OnlineRegistrationSchoolGroup>>("Unable to load the schools right now. Please try again.");
            }
        }

        // school header + dropdowns of the form
        [AllowAnonymous]
        [EnableRateLimiting("V3MAPI_Call_Limit")]
        [HttpPost("GetForm")]
        public async Task<IActionResult> GetForm([FromBody] OnlineRegistrationKeyRequest request)
        {
            try
            {
                var (code, form) = await _service.GetFormAsync(request.Key);
                return code == 1 && form != null
                    ? Ok(ApiResponse<OnlineRegistrationFormInfo>.Ok(form, "Form loaded.", code: 1))
                    : Ok(Failed<OnlineRegistrationFormInfo>(code, code == -1 ? 400 : 404, code == -2 ? ClosedError : Message(code)));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OnlineRegistrationForm GetForm failed");
                return Error<OnlineRegistrationFormInfo>("Unable to load the registration form right now. Please try again.");
            }
        }

        // compulsory + elective subjects of a stream
        [AllowAnonymous]
        [EnableRateLimiting("V3MAPI_Call_Limit")]
        [HttpPost("GetSubjects")]
        public async Task<IActionResult> GetSubjects([FromBody] OnlineRegistrationSubjectsRequest request)
        {
            try
            {
                var (code, subjects) = await _service.GetSubjectsAsync(request.Key, request.StreamCode);
                return code == 1 && subjects != null
                    ? Ok(ApiResponse<OnlineRegistrationSubjects>.Ok(subjects, "Subjects loaded.", code: 1))
                    : Ok(Failed<OnlineRegistrationSubjects>(code, 400, code == -1 ? LinkError : "Please select a valid stream."));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OnlineRegistrationForm GetSubjects failed");
                return Error<OnlineRegistrationSubjects>("Unable to load the subjects right now. Please try again.");
            }
        }

        // class age criteria (Registration Format) for the date of birth
        [AllowAnonymous]
        [EnableRateLimiting("V3MAPI_Call_Limit")]
        [HttpPost("CheckAge")]
        public async Task<IActionResult> CheckAge([FromBody] OnlineRegistrationAgeRequest request)
        {
            try
            {
                var (code, result) = await _service.CheckAgeAsync(request);
                return code == 1 && result != null
                    ? Ok(ApiResponse<RegistrationAgeCheckResult>.Ok(result, result.Allowed ? "Age is as per the criteria." : result.Message ?? "", code: 1))
                    : Ok(Failed<RegistrationAgeCheckResult>(code, 400, Message(code)));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OnlineRegistrationForm CheckAge failed");
                return Error<RegistrationAgeCheckResult>("Unable to check the age criteria right now. Please try again.");
            }
        }

        // saves the registration for the school of the key
        [AllowAnonymous]
        [EnableRateLimiting("V3MAPI_Call_Limit")]
        [HttpPost("Register")]
        public async Task<IActionResult> Register([FromBody] OnlineRegistrationSubmitRequest request)
        {
            try
            {
                var (code, result, message) = await _service.RegisterAsync(request);
                return code == 1 && result != null
                    ? Ok(ApiResponse<OnlineRegistrationSubmitResult>.Ok(result, "Registration saved.", code: 1))
                    : Ok(Failed<OnlineRegistrationSubmitResult>(code, code == -1 || code == -3 || code == -7 ? 400 : 500, message ?? Message(code)));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "OnlineRegistrationForm Register failed");
                return Error<OnlineRegistrationSubmitResult>("Registration could not be saved. Please try again.");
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
