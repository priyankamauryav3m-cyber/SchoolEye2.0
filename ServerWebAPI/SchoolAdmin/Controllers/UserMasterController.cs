using ApplicationInterface.SchoolAdmin;
using DomainModel.SchoolAdmin;
using DomainModel.User;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using MyApp.Common;
using System.Security.Claims;
using V3MAdminOnlyAttribute = ServerWebAPI.Authorization.V3MAdminOnlyAttribute;

namespace ServerWebAPI.SchoolAdmin.Controllers
{
    // creating users / giving roles is a V3M Admin job (same as the Role master)
    [ApiController]
    [Route("api/[controller]")]
    [ApiExplorerSettings(GroupName = "Admission")]
    [Authorize]
    [V3MAdminOnly]
    public class UserMasterController : ControllerBase
    {
        private readonly IUserMaster _service;
        private readonly ILogger<UserMasterController> _logger;

        public UserMasterController(IUserMaster service, ILogger<UserMasterController> logger)
        {
            _service = service;
            _logger = logger;
        }

        [HttpGet("GetLookups")]
        public async Task<IActionResult> GetLookups()
        {
            try
            {
                return Ok(ApiResponse<UserMasterLookups>.Ok(await _service.GetLookupsAsync(), "Data fetched successfully."));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "UserMaster GetLookups failed");
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<UserMasterLookups>.Fail("An error occurred while loading the roles."));
            }
        }

        [HttpPost("GetUsers")]
        public async Task<IActionResult> GetUsers([FromBody] UserMasterSearch search)
        {
            if (search == null || !ModelState.IsValid)
                return BadRequest(ApiResponse<List<UserMasterRow>>.Fail("Invalid search request."));

            try
            {
                var data = (await _service.GetUsersAsync(search)).ToList();
                return Ok(ApiResponse<List<UserMasterRow>>.Ok(data, "Data fetched successfully."));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "UserMaster GetUsers failed");
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<List<UserMasterRow>>.Fail("An error occurred while loading the users."));
            }
        }

        // add (UserSid 0) / update (UserSid > 0)
        [HttpPost("SaveUser")]
        public async Task<IActionResult> SaveUser([FromBody] UserMasterSaveModel model)
        {
            // data annotations are checked by [ApiController] (400) and by the page's EditForm first
            if (model == null)
                return Ok(Fail(-5, "User data not found."));

            var error = Validate(model);
            if (error != null)
                return Ok(Fail(-5, error));

            try
            {
                var user = HttpContext.Items["User"] as UserModels;
                var loginName = !string.IsNullOrWhiteSpace(user?.LoginName) ? user.LoginName : user?.Username;
                model.CreatedBy = string.IsNullOrWhiteSpace(loginName) ? "V3MAdmin" : loginName;

                var result = await _service.SaveUserAsync(model);
                return result switch
                {
                    1 => Ok(new ApiResponse<object> { Success = true, Code = 1, Status = 200, Message = "User created successfully." }),
                    2 => Ok(new ApiResponse<object> { Success = true, Code = 2, Status = 200, Message = "User updated successfully." }),
                    3 => Ok(Fail(3, "User name already exists. Please choose another user name.")),
                    4 => Ok(Fail(4, "This email is already used by another user.")),
                    -1 => Ok(Fail(-1, "User was not found in the selected group / branch.")),
                    -2 => Ok(Fail(-2, "Password is required for a new user.")),
                    -3 => Ok(Fail(-3, "Please select a valid role and user type.")),
                    -4 => Ok(Fail(-4, "Password is too long. Please use up to 30 characters.")),
                    _ => Ok(Fail(-99, "User could not be saved. Please try again."))
                };
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "UserMaster SaveUser failed");
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<object>.Fail("An error occurred while saving the user."));
            }
        }

        // IsValid true = activate, false = deactivate
        [HttpPost("ChangeStatus")]
        public async Task<IActionResult> ChangeStatus([FromBody] UserMasterStatusModel model)
        {
            if (model == null || !ModelState.IsValid)
                return Ok(Fail(-5, "Invalid user."));

            // the admin cannot lock himself out
            if (!model.IsValid && User.FindFirstValue(ClaimTypes.NameIdentifier) == model.UserSid.ToString())
                return Ok(Fail(-6, "You cannot deactivate your own user."));

            try
            {
                var result = await _service.SetStatusAsync(model);
                if (result == 1)
                    return Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Code = 1,
                        Status = 200,
                        Message = model.IsValid ? "User activated successfully." : "User deactivated successfully."
                    });

                return Ok(Fail(-1, "User was not found in the selected group / branch."));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "UserMaster ChangeStatus failed");
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<object>.Fail("An error occurred while changing the status."));
            }
        }

        private static ApiResponse<object> Fail(int code, string message) =>
            new() { Success = false, Code = code, Status = 400, Message = message };

        // null = ok
        private static string? Validate(UserMasterSaveModel model)
        {
            if (model.UserSid == 0 && string.IsNullOrEmpty(model.Password))
                return "Password is required for a new user.";
            if (!string.IsNullOrEmpty(model.Password))
            {
                if (model.Password != model.ConfirmPassword)
                    return "Password and confirm password do not match.";
                if (model.Password.Any(char.IsWhiteSpace))
                    return "Password cannot contain spaces.";
                if (!model.Password.Any(char.IsLetter) || !model.Password.Any(char.IsDigit))
                    return "Password must contain at least one letter and one digit.";
            }
            if (model.ValidFrom!.Value.Date > model.ValidTo!.Value.Date)
                return "Valid from cannot be after valid to.";
            return null;
        }
    }
}
