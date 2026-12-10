using ApplicationInterface.SchoolMaster;
using ApplicationInterface.SchoolAdmin;
using DomainModel.Admin;
using DomainModel.SchoolAdmin;
using DomainModel.SchoolMaster;
using DomainModel.User;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using MyApp.Common;

namespace ServerWebAPI.Addmission.Controllers.SchoolMaster
{
    [ApiExplorerSettings(GroupName = "Admission")]
    [Authorize]
    [Route("api/[controller]")]
    [ApiController]
    public class UserRightController : ControllerBase
    {
        private readonly IUserRightRepository _service;
        private readonly IUserMaster _userMaster;

        public UserRightController(IUserRightRepository service, IUserMaster userMaster)
        {
            _service = service;
            _userMaster = userMaster;
        }

        [HttpPost("AddOrUpdateUserRight")]
        public async Task<IActionResult> AddUpdateUserRights([FromBody] UserRightModal objright)
        {
            if (objright == null)
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = "Data not found."
                });
            try
            {
                var returnValue = await _service.AddUpdateUserRights(objright);
                return returnValue switch
                {
                    "0" => Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Message = "Subject name already exists",
                       Code=0
                    }),
                    "1" => Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Message = "Subject added successfully",
                        Code=1
                    }),
                    "2" => Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Message = "Subject updated successfully",
                        Code = 2
                    }),
                    _ => Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Unknown operation result"
                    })
                };
            }
            catch
            {
                return StatusCode(StatusCodes.Status500InternalServerError,
                    new ApiResponse<object>
                    {
                        Success = false,
                        Message = "An error occurred while adding or updating record."
                    });
            }
        }

        [HttpPost("DeleteorUserRight")]
        public async Task<IActionResult> DeleteUserRight([FromBody] int URSID)
        {
            try
            {
                if (URSID <= 0)
                    return BadRequest(
                        ApiResponse<string>.Fail("Invalid ID"));
                await _service.DeleteUserRight(URSID);
                return Ok(
                    ApiResponse<string>.Ok("Religion status changed"));
            }
            catch (Exception)
            {
                return StatusCode(500,
                    ApiResponse<string>.Fail("Something went wrong."));
            }
        }

        [HttpGet("AllUserRight")]
        public async Task<IActionResult> GetUserRight()
        {
            try
            {
                var data = await _service.GetUserRight();
                return Ok(data);
            }
            catch (Exception)
            {
                return StatusCode(500, "Something went wrong.");
            }
        }

        // user names of the logged-in user's own group / branch (school taken from the token, not from the browser)
        [HttpGet("UserNames")]
        public async Task<IActionResult> GetUserNames()
        {
            try
            {
                var current = HttpContext.Items["User"] as UserModels;
                if (string.IsNullOrWhiteSpace(current?.GroupCode) || string.IsNullOrWhiteSpace(current.BranchCode))
                    return Ok(ApiResponse<List<string>>.Ok(new List<string>(), "No users found.", code: 1));

                var users = await _userMaster.GetUsersAsync(new UserMasterSearch
                {
                    GroupCode = current.GroupCode,
                    BranchCode = current.BranchCode,
                    RoleId = 0,
                    Valid = 1
                });
                var names = users
                    .Where(x => !string.IsNullOrWhiteSpace(x.UserName))
                    .Select(x => x.UserName!.Trim())
                    .Distinct(StringComparer.OrdinalIgnoreCase)
                    .OrderBy(x => x)
                    .ToList();
                return Ok(ApiResponse<List<string>>.Ok(names, "Users loaded.", code: 1));
            }
            catch (Exception)
            {
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<List<string>>.Fail("Unable to load the users right now."));
            }
        }
    }
}
