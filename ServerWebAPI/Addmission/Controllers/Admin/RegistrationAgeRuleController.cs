using ApplicationInterface.SuperAdmin;
using DomainModel.Admin;
using DomainModel.User;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using MyApp.Common;

namespace ServerWebAPI.Addmission.Controllers.Admin
{
    // date of birth check against the class Min / Max age of the Registration Format.
    // The school is taken from the logged-in user's token, never from the request.
    [ApiController]
    [Route("api/[controller]")]
    [ApiExplorerSettings(GroupName = "Admission")]
    [Authorize]
    public class RegistrationAgeRuleController : ControllerBase
    {
        private readonly IRegistrationAgeRule _ageRule;
        private readonly ILogger<RegistrationAgeRuleController> _logger;

        public RegistrationAgeRuleController(IRegistrationAgeRule ageRule, ILogger<RegistrationAgeRuleController> logger)
        {
            _ageRule = ageRule;
            _logger = logger;
        }

        [HttpPost("Check")]
        public async Task<IActionResult> Check([FromBody] RegistrationAgeCheckRequest request)
        {
            var user = HttpContext.Items["User"] as UserModels;
            if (string.IsNullOrWhiteSpace(user?.GroupCode) || string.IsNullOrWhiteSpace(user.BranchCode))
                return Ok(ApiResponse<RegistrationAgeCheckResult>.Ok(new RegistrationAgeCheckResult(), "No age rule.", code: 1));

            try
            {
                var result = await _ageRule.CheckAsync(user.GroupCode, user.BranchCode, request.SessionId, request.ClassCode, request.DateOfBirth);
                return Ok(ApiResponse<RegistrationAgeCheckResult>.Ok(result, result.Allowed ? "Age is as per the criteria." : result.Message ?? "", code: 1));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "RegistrationAgeRule Check failed");
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<RegistrationAgeCheckResult>.Fail("Unable to check the age criteria right now. Please try again."));
            }
        }
    }
}
