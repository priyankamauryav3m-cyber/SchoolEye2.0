using ApplicationInterface.Admin;
using ApplicationInterface.SuperAdmin;
using DomainModel.Admin;
using DomainModel.FinanceMNGT;
using Microsoft.AspNetCore.Mvc;
using MyApp.Common;
using ServerWebAPI.Authorization;

namespace ServerWebAPI.Addmission.Controllers.Admin
{
    [Authorize]
    [ApiExplorerSettings(GroupName = "Admission")]
    [Route("api/[controller]")]
    [ApiController]
  

    public class EnquiryController : ControllerBase
    {
        private readonly IEnquiryRepository _repo;
        private readonly IRegistrationAgeRule _ageRule;
        private readonly IEnquiryAssignmentRepository _assignmentRepo;

        public EnquiryController(IEnquiryRepository repo, IRegistrationAgeRule ageRule, IEnquiryAssignmentRepository assignmentRepo)
        {
            _repo = repo;
            _ageRule = ageRule;
            _assignmentRepo = assignmentRepo;
        }

        // staff users (not Enquiry Master) may work only on the enquiries assigned to them
        private async Task<bool> CanAccessEnquiry(long enquiryId)
        {
            var user = HttpContext.Items["User"] as DomainModel.User.UserModels;
            if (user == null) return false;
            return await _assignmentRepo.CanAccessEnquiry(user.GroupCode ?? "", user.BranchCode ?? "", user.UserId, enquiryId);
        }

        private IActionResult EnquiryAccessDenied()
        {
            return StatusCode(StatusCodes.Status403Forbidden, new ApiResponse<object>
            {
                Success = false,
                Message = "This enquiry is not assigned to you.",
                Code = -403
            });
        }

        [HttpPost("AddOrUpdateEnquiry")]
        public async Task<IActionResult> SubmitEnquiry([FromBody] EnquiryListResponse model)
        {
            if (model == null)
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = "Data not found."
                });
            try
            {
                // a new enquiry must be as per the class age criteria of the Registration Format
                if (model.EnquiryId == 0)
                {
                    // DOB is optional on an enquiry: today (the blank default) or later means not entered
                    DateTime? dob = model.DateOfBirth.Date < DateTime.Today ? model.DateOfBirth.Date : null;
                    var age = await _ageRule.CheckAsync(model.GroupCode ?? "", model.BranchCode ?? "", model.SessionId, model.ClassCode, dob);
                    if (!age.Allowed)
                        return Ok(new ApiResponse<object> { Success = false, Code = -7, Message = age.Message });
                }
                else if (!await CanAccessEnquiry(model.EnquiryId))
                {
                    return EnquiryAccessDenied();
                }

                var returnValue = await _repo.SubmitEnquiryData(model);
                // returnValue is the new EnquiryNo; negative values are failure codes, never an enquiry number
                if (!string.IsNullOrEmpty(returnValue) && !returnValue.StartsWith("-") && returnValue != "2" && returnValue != "0")
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Message = "Enquiry saved successfully",
                        Data = returnValue,
                        Code = 1
                    });
                }
                if (returnValue == "-2")
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Enquiry Data Not Found",
                        Code = -2
                    });
                }
                if (returnValue == "2")
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Message = "Enquiry updated successfully",
                        Code = 2
                    });
                }
                return Ok(new ApiResponse<object>
                {
                    Success = false,
                    Message = "Unknown operation result",
                    Code = 0
                });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(500, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while saving the enquiry."
                });
            }
        }


        [HttpPost("GetEnquiryList")]
        public async Task<IActionResult> GetEnquiryListofData([FromBody] EnquiryRequestDto request)
        {
            if (request == null)
            {
                return BadRequest(new ApiResponse<object> { Success = false, Message = "Data not found." });
            }
            try
            {
                // never trusted from the client: staff users get only their assigned enquiries
                request.UserSid = (HttpContext.Items["User"] as DomainModel.User.UserModels)?.UserId;
                var data = await _repo.GetEnquiryListofData(request);

                return Ok(new ApiResponse<IEnumerable<EnquiryListResponse>>
                {
                    Success = true,
                    Data = data
                });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(500, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while fetching the enquiry list."
                });
            }
        }

        [HttpPost("GetFollowupDetails")]

        public async Task<IActionResult> GetFollowupDetails(SearchAnyRequestModel searchAnyRequest)
        {

            try
            {
                if (searchAnyRequest == null)
                {
                    return BadRequest("Invalid parameters");
                }
                if (long.TryParse(searchAnyRequest.RequestName, out var followupEnquiryId) && followupEnquiryId > 0 && !await CanAccessEnquiry(followupEnquiryId))
                {
                    return EnquiryAccessDenied();
                }
                var data = await _repo.GetFollowupDetails(searchAnyRequest);
                return Ok(new ApiResponse<IEnumerable<FollowupDetailsResponse>>
                {
                    Success = true,
                    Data = data

                });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(500, new ApiResponse<string>
                {
                    Success = false,
                    Message = "An error occurred while fetching followup details."
                });
            }

        }

        [HttpPost("AddFollowup")]

        public async Task<IActionResult> AddFollowupData([FromBody] AddFollowupRequest request)
            {
            if (request == null)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = "Data not found."
                });
            }

            try
            {
                if (long.TryParse(request.EnquiryId, out var followupEnquiryId) && followupEnquiryId > 0 && !await CanAccessEnquiry(followupEnquiryId))
                {
                    return EnquiryAccessDenied();
                }
                var returnValue = await _repo.AddFollowupDetails(request);

                return returnValue switch
                {

                    "2" => Ok(new ApiResponse<string>
                    {
                        Success = true,
                        Message = "Followup inserted and updated successfully",
                        Code = 2
                    }),

                    "-1" => Ok(new ApiResponse<string>
                    {
                        Success = false,
                        Message = "Enquiry data not found",
                        Code = -1
                    }),

                    _ => Ok(new ApiResponse<string>
                    {
                        Success = false,
                        Message = "Unknown operation result",
                        Code = 0
                    })
                };
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(500, new ApiResponse<string>
                {
                    Success = false,
                    Message = "An error occurred while saving the followup."
                });
            }

        }

        [HttpPost("GetEnquirySummaryData")]
        public async Task<IActionResult> GetEnquirySummaryData([FromBody] EnquirySummaryTableRequest request)
        {
            if (request == null)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = "Data not found.",
                    Code = 0
                });
            }
            try
            {
                var data = await _repo.GetEnquirySummaryData(request);
                if (data == null || !data.Any())
                {
                    return Ok(new ApiResponse<IEnumerable<EnquirySummaryTableResponse>>
                    {
                        Success = true,
                        Message = "No records found.",
                        Code = 0,
                        Data = Enumerable.Empty<EnquirySummaryTableResponse>()
                    });
                }
                return Ok(new ApiResponse<IEnumerable<EnquirySummaryTableResponse>>
                {
                    Success = true,
                    Message = "Enquiry summary retrieved successfully.",
                    Code = 1,
                    Data = data
                });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while fetching the enquiry summary.",
                    Code = -1
                });
            }
        }

    }
}
