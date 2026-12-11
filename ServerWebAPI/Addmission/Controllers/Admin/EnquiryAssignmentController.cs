using ApplicationInterface.Admin;
using DomainModel.Admin;
using DomainModel.User;
using Microsoft.AspNetCore.Mvc;
using MyApp.Common;
using ServerWebAPI.Authorization;

namespace ServerWebAPI.Addmission.Controllers.Admin
{
    // View Master Enquiry (/ViewMasterEnquiry): only users whose role has the /ViewMasterEnquiry activity.
    // School (GroupCode / BranchCode) and CreatedBy are always taken from the login token, never from the body.
    [Authorize]
    [ApiExplorerSettings(GroupName = "Admission")]
    [Route("api/[controller]")]
    [ApiController]
    public class EnquiryAssignmentController : ControllerBase
    {
        private const int MasterAccessLevel = 2;
        private static readonly HashSet<string> AllowedAssignModes = new(StringComparer.OrdinalIgnoreCase) { "Manual", "Transfer", "Return" };
        private readonly IEnquiryAssignmentRepository _repo;

        public EnquiryAssignmentController(IEnquiryAssignmentRepository repo)
        {
            _repo = repo;
        }

        private UserModels? CurrentUser => HttpContext.Items["User"] as UserModels;

        private async Task<IActionResult?> CheckMasterAccess()
        {
            var user = CurrentUser;
            if (user == null || string.IsNullOrWhiteSpace(user.GroupCode) || string.IsNullOrWhiteSpace(user.BranchCode))
            {
                return Unauthorized(new ApiResponse<object> { Success = false, Message = "Unauthorized", Code = -401 });
            }
            var level = await _repo.GetAccessLevel(user.UserId);
            if (level != MasterAccessLevel)
            {
                return StatusCode(StatusCodes.Status403Forbidden, new ApiResponse<object>
                {
                    Success = false,
                    Message = "You are not allowed to manage enquiry assignment.",
                    Code = -403
                });
            }
            return null;
        }

        private IActionResult InvalidRequest(string message)
        {
            return BadRequest(new ApiResponse<object> { Success = false, Message = message, Code = -1 });
        }

        private IActionResult ServerError(Exception ex, string message)
        {
            Console.WriteLine($"Exception: {ex.Message}");
            return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object>
            {
                Success = false,
                Message = message,
                Code = -99
            });
        }

        [HttpGet("GetAccessLevel")]
        public async Task<IActionResult> GetAccessLevel()
        {
            try
            {
                var user = CurrentUser;
                if (user == null)
                {
                    return Unauthorized(new ApiResponse<object> { Success = false, Message = "Unauthorized", Code = -401 });
                }
                var level = await _repo.GetAccessLevel(user.UserId);
                return Ok(new ApiResponse<int> { Success = true, Data = level, Code = 1 });
            }
            catch (Exception ex)
            {
                return ServerError(ex, "An error occurred while checking enquiry access.");
            }
        }

        [HttpGet("GetAssignableUsers/{sessionId:long}")]
        public async Task<IActionResult> GetAssignableUsers(long sessionId)
        {
            if (sessionId <= 0) return InvalidRequest("Session is required.");
            try
            {
                var denied = await CheckMasterAccess();
                if (denied != null) return denied;
                var user = CurrentUser!;
                var data = await _repo.GetAssignableUsers(user.GroupCode!, user.BranchCode!, sessionId);
                return Ok(new ApiResponse<List<AssignableUserResponse>> { Success = true, Data = data, Code = 1 });
            }
            catch (Exception ex)
            {
                return ServerError(ex, "An error occurred while fetching users.");
            }
        }

        [HttpPost("GetMasterEnquiryList")]
        public async Task<IActionResult> GetMasterEnquiryList([FromBody] MasterEnquiryFilterRequest request)
        {
            if (request == null || request.SessionId <= 0) return InvalidRequest("Session is required.");
            if (request.FromDate.HasValue && request.ToDate.HasValue && request.FromDate.Value.Date > request.ToDate.Value.Date)
                return InvalidRequest("From date cannot be after To date.");
            try
            {
                var denied = await CheckMasterAccess();
                if (denied != null) return denied;
                var user = CurrentUser!;
                var data = await _repo.GetMasterEnquiryList(user.GroupCode!, user.BranchCode!, request);
                return Ok(new ApiResponse<List<MasterEnquiryResponse>> { Success = true, Data = data, Code = 1 });
            }
            catch (Exception ex)
            {
                return ServerError(ex, "An error occurred while fetching the enquiry list.");
            }
        }

        [HttpPost("AssignSelected")]
        public async Task<IActionResult> AssignSelected([FromBody] AssignSelectedEnquiryRequest request)
        {
            if (request == null || request.SessionId <= 0) return InvalidRequest("Session is required.");
            if (request.EnquiryIds == null || !request.EnquiryIds.Any(x => x > 0)) return InvalidRequest("Select at least one enquiry.");
            if (request.AssignToUserSid < 0) return InvalidRequest("Select a valid user.");
            if (!string.IsNullOrWhiteSpace(request.AssignMode) && !AllowedAssignModes.Contains(request.AssignMode.Trim()))
                return InvalidRequest("Invalid assignment mode.");
            if (string.Equals(request.AssignMode?.Trim(), "Transfer", StringComparison.OrdinalIgnoreCase) && request.AssignToUserSid == 0)
                return InvalidRequest("Select the user to transfer the enquiries to.");
            try
            {
                var denied = await CheckMasterAccess();
                if (denied != null) return denied;
                var user = CurrentUser!;
                var result = await _repo.AssignSelected(user.GroupCode!, user.BranchCode!, user.LoginName ?? "", request);
                return Ok(new ApiResponse<object>
                {
                    Success = result.Result == 1,
                    Message = result.Message,
                    Code = result.Result
                });
            }
            catch (Exception ex)
            {
                return ServerError(ex, "An error occurred while updating the enquiry assignment.");
            }
        }

        [HttpGet("GetSummary/{sessionId:long}")]
        public async Task<IActionResult> GetSummary(long sessionId)
        {
            if (sessionId <= 0) return InvalidRequest("Session is required.");
            try
            {
                var denied = await CheckMasterAccess();
                if (denied != null) return denied;
                var user = CurrentUser!;
                var data = await _repo.GetSummary(user.GroupCode!, user.BranchCode!, sessionId);
                return Ok(new ApiResponse<EnquiryAssignmentSummaryResponse> { Success = true, Data = data, Code = 1 });
            }
            catch (Exception ex)
            {
                return ServerError(ex, "An error occurred while fetching the assignment summary.");
            }
        }

        [HttpPost("GetAssignmentLog")]
        public async Task<IActionResult> GetAssignmentLog([FromBody] EnquiryAssignmentLogRequest request)
        {
            if (request == null || request.SessionId <= 0) return InvalidRequest("Session is required.");
            try
            {
                var denied = await CheckMasterAccess();
                if (denied != null) return denied;
                var user = CurrentUser!;
                var data = await _repo.GetAssignmentLog(user.GroupCode!, user.BranchCode!, request);
                return Ok(new ApiResponse<List<EnquiryAssignmentLogResponse>> { Success = true, Data = data, Code = 1 });
            }
            catch (Exception ex)
            {
                return ServerError(ex, "An error occurred while fetching the assignment log.");
            }
        }

        // ---------- "task assigned" notifications: any logged-in user, only his / her own ----------

        private IActionResult? CheckLoggedInUser()
        {
            var user = CurrentUser;
            if (user == null || user.UserId <= 0 || string.IsNullOrWhiteSpace(user.GroupCode) || string.IsNullOrWhiteSpace(user.BranchCode))
            {
                return Unauthorized(new ApiResponse<object> { Success = false, Message = "Unauthorized", Code = -401 });
            }
            return null;
        }

        [HttpGet("GetMyNotifications")]
        public async Task<IActionResult> GetMyNotifications()
        {
            try
            {
                var denied = CheckLoggedInUser();
                if (denied != null) return denied;
                var user = CurrentUser!;
                var data = await _repo.GetMyNotifications(user.GroupCode!, user.BranchCode!, user.UserId);
                return Ok(new ApiResponse<List<EnquiryTaskNotificationResponse>> { Success = true, Data = data, Code = 1 });
            }
            catch (Exception ex)
            {
                return ServerError(ex, "An error occurred while fetching notifications.");
            }
        }

        [HttpGet("GetNotificationDetail/{notificationId:long}")]
        public async Task<IActionResult> GetNotificationDetail(long notificationId)
        {
            if (notificationId <= 0) return InvalidRequest("Invalid notification.");
            try
            {
                var denied = CheckLoggedInUser();
                if (denied != null) return denied;
                var user = CurrentUser!;
                var data = await _repo.GetNotificationDetail(user.GroupCode!, user.BranchCode!, user.UserId, notificationId);
                if (data.Notification == null)
                {
                    return NotFound(new ApiResponse<object> { Success = false, Message = "Notification was not found.", Code = -404 });
                }
                return Ok(new ApiResponse<EnquiryTaskNotificationDetailResponse> { Success = true, Data = data, Code = 1 });
            }
            catch (Exception ex)
            {
                return ServerError(ex, "An error occurred while fetching the notification detail.");
            }
        }

        // notificationId = 0 marks all of the user's notifications as read
        [HttpPost("MarkNotificationRead/{notificationId:long}")]
        public async Task<IActionResult> MarkNotificationRead(long notificationId)
        {
            if (notificationId < 0) return InvalidRequest("Invalid notification.");
            try
            {
                var denied = CheckLoggedInUser();
                if (denied != null) return denied;
                var user = CurrentUser!;
                var count = await _repo.MarkNotificationRead(user.GroupCode!, user.BranchCode!, user.UserId, notificationId);
                return Ok(new ApiResponse<int> { Success = true, Data = count, Code = 1 });
            }
            catch (Exception ex)
            {
                return ServerError(ex, "An error occurred while updating the notification.");
            }
        }
    }
}
