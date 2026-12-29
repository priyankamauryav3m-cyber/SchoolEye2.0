using ApplicationInterface.FinanceMNGT.FeeMNGT;
using DomainModel.FinanceMNGT;
using MyApp.Common;
using DomainModel.User;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace ServerWebAPI.FinanceManagement.Controllers.FinanceMNGT
{
    // Fee approval queue. Who can approve is checked in the SP (DefaultSettings FeeApprovalRoles, never the maker).
    [ApiExplorerSettings(GroupName = "FinanceManagement")]
    [Authorize]
    [ServerWebAPI.Authorization.TokenUser] // group / branch / user name from the login token
    [Route("api/[controller]")]
    [ApiController]
    public class FeeApprovalController : ControllerBase
    {
        private readonly IFeeApprovalService _service;

        public FeeApprovalController(IFeeApprovalService service)
        {
            _service = service;
        }

        [HttpPost("GetFeeApprovalList")]
        public async Task<IActionResult> GetFeeApprovalList([FromBody] FeeApprovalListRequest request)
        {
            if (HttpContext.Items["User"] is not UserModels user)
                return Unauthorized(ApiResponse<string>.Fail("Unable to identify the current user."));
            try
            {
                var data = await _service.GetList(request, user.UserId);
                return Ok(new ApiResponse<IEnumerable<FeeApprovalListItem>> { Success = true, Code = 1, Data = data });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<string>.Fail("An error occurred while loading the requests."));
            }
        }

        [HttpPost("DecideFeeApproval")]
        public async Task<IActionResult> DecideFeeApproval([FromBody] FeeApprovalDecideRequest request)
        {
            if (HttpContext.Items["User"] is not UserModels user)
                return Unauthorized(ApiResponse<string>.Fail("Unable to identify the current user."));
            if (request.RequestId <= 0)
                return BadRequest(ApiResponse<string>.Fail("Please select a request."));

            request.Remarks = request.Remarks?.Trim();
            if (!request.Approve && string.IsNullOrWhiteSpace(request.Remarks))
                return BadRequest(ApiResponse<string>.Fail("Please enter the reason for rejecting."));
            try
            {
                var response = await _service.Decide(request, user.UserId, user.LoginName);
                return response.Code == -4 ? StatusCode(StatusCodes.Status403Forbidden, response) : Ok(response);
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<string>.Fail("An error occurred while processing the request. Please refresh the list."));
            }
        }

        // Approval on / off. The SP checks the user's role: page mapped = view, IsModifiy = change.
        [HttpGet("GetFeeApprovalSetting")]
        public async Task<IActionResult> GetFeeApprovalSetting()
        {
            if (HttpContext.Items["User"] is not UserModels user || string.IsNullOrWhiteSpace(user.GroupCode) || string.IsNullOrWhiteSpace(user.BranchCode))
                return Unauthorized(ApiResponse<string>.Fail("Unable to identify the current user."));
            try
            {
                var response = await _service.GetSetting(user.GroupCode, user.BranchCode, user.UserId);
                return response.Code == -4 ? StatusCode(StatusCodes.Status403Forbidden, response) : Ok(response);
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<string>.Fail("An error occurred while loading the setting."));
            }
        }

        [HttpPost("SaveFeeApprovalSetting")]
        public async Task<IActionResult> SaveFeeApprovalSetting([FromBody] SaveFeeApprovalSettingRequest request)
        {
            if (HttpContext.Items["User"] is not UserModels user || string.IsNullOrWhiteSpace(user.GroupCode) || string.IsNullOrWhiteSpace(user.BranchCode))
                return Unauthorized(ApiResponse<string>.Fail("Unable to identify the current user."));
            try
            {
                var response = await _service.SaveSetting(request, user.UserId, user.LoginName);
                return response.Code switch
                {
                    -4 => StatusCode(StatusCodes.Status403Forbidden, response),
                    0 => BadRequest(response),
                    _ => Ok(response)
                };
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError,
                    ApiResponse<string>.Fail("An error occurred while saving the setting."));
            }
        }
    }
}
