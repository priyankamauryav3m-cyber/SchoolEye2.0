using ApplicationInterface.Admin;
using DomainModel.Admin;
using Microsoft.AspNetCore.Mvc;
using MyApp.Common;
using ServerWebAPI.Authorization;

namespace ServerWebAPI.Addmission.Controllers.Admin
{
    // Recent Activity card of the admin dashboard
    [ApiExplorerSettings(GroupName = "Admission")]
    [Authorize]
    [Route("api/[controller]")]
    [ApiController]
    public class ActivityLogController : ControllerBase
    {
        private readonly IActivityLog _service;
        private readonly ILogger<ActivityLogController> _logger;

        public ActivityLogController(IActivityLog service, ILogger<ActivityLogController> logger)
        {
            _service = service;
            _logger = logger;
        }

        // latest actions of the school (Top 1..50, default 10)
        [HttpPost("GetRecent")]
        public async Task<IActionResult> GetRecent([FromBody] ActivityLogRecentRequest request)
        {
            if (request == null || string.IsNullOrWhiteSpace(request.GroupCode) || string.IsNullOrWhiteSpace(request.BranchCode))
                return BadRequest(ApiResponse<List<ActivityLogItem>>.Fail("Group / branch not found."));

            try
            {
                var data = (await _service.GetRecentAsync(request.GroupCode, request.BranchCode, request.Top)).ToList();
                return Ok(ApiResponse<List<ActivityLogItem>>.Ok(data, "Data fetched successfully."));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "ActivityLog GetRecent failed");
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<List<ActivityLogItem>>.Fail("Unable to load the recent activity."));
            }
        }
    }
}
