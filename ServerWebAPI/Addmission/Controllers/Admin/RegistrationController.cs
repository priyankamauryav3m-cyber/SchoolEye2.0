using ApplicationInterface.SuperAdmin;
using DomainModel.Admin;
using DomainModel.Resources;
using DomainModel.Resources.Resource;
using Infrastructure.SchoolMaster;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Extensions.Localization;
using MyApp.Common;
using ServerWebAPI.Authorization;
using System.Text.Json;

namespace ServerWebAPI.Addmission.Controllers.Admin
{
    [Authorize]
    [ApiExplorerSettings(GroupName = "Admission")]
    [Route("api/[controller]")]
    [ApiController]
    public class RegistrationController : ControllerBase
    {
        private readonly IRegistrationRepository _service;
        private readonly IStringLocalizer<Resource> _localizer;
        private readonly IRegistrationAgeRule _ageRule;
        public RegistrationController(IRegistrationRepository service, IStringLocalizer<Resource> localizer, IRegistrationAgeRule ageRule)
        {
            _service = service;
            _ageRule = ageRule;
            _localizer = localizer;
        }

        [HttpPost("SearchRegistration")]
        public async Task<IActionResult> SearchRegistrationData([FromBody] RegistrationSearchDto search)
        {
            try
            {
               
                var data = await _service.SearchAsync(search);
                return Ok(new ApiResponse<IEnumerable<RegistrationDto>>
                {
                    Success = true,
                    Data = data
                });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new ApiResponse<string>
                {
                    Success = false,
                    Message = _localizer["Error"]
                });
            }   
        }

        // View Registration: registration ids of the session that were sent a message (row colour)
        [HttpPost("GetMessageSentRegistrations")]
        public async Task<IActionResult> GetMessageSentRegistrations([FromBody] RegistrationSearchDto search)
        {
            if (search == null || string.IsNullOrWhiteSpace(search.GroupCode) || string.IsNullOrWhiteSpace(search.BranchCode) || search.SessionId <= 0)
                return BadRequest(ApiResponse<List<long>>.Fail("Group / branch / session not found."));
            try
            {
                var data = (await _service.GetMessageSentRegistrationIds(search.GroupCode, search.BranchCode, search.SessionId)).ToList();
                return Ok(ApiResponse<List<long>>.Ok(data, "Data fetched successfully."));
            }
            catch (Exception)
            {
                return StatusCode(500, ApiResponse<List<long>>.Fail(_localizer["Error"]));
            }
        }

        [ActivityLog("REGISTRATION_ADDED", "New Registration", ActivityLogEntity.Registration)]
        [HttpPost("AddRegistration")]
        public async Task<IActionResult> StudentRegistration([FromBody] RegistrationModal res)
        {
            if (res == null)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = _localizer["InvalidData", "registration"]
                });
            }
            try
            {
                // date of birth must be as per the class age criteria of the Registration Format
                var age = await _ageRule.CheckAsync(res.GroupCode ?? "", res.BranchCode ?? "", res.SessionId, res.ClassCode, res.DateOfBirth);
                if (!age.Allowed)
                    return Ok(new ApiResponse<object> { Success = false, Code = -7, Message = age.Message });

                var registrationNo = await _service.AddStudentRegistration(res);
                if (string.IsNullOrWhiteSpace(registrationNo))
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Registration failed.",
                        Code = 0
                    });
                }
                return StatusCode(StatusCodes.Status201Created, new ApiResponse<object>
                {
                    Success = true,
                    Message = _localizer["Submit"],
                    Code = 1,
                    Data = registrationNo

                });
            }
            catch
            {
                return StatusCode(StatusCodes.Status500InternalServerError,
                    new ApiResponse<object>
                    {
                        Success = false,
                        Message = "An error occurred while processing registration."
                    });
            }
        }
        // View Registration > Enter Registration Fee: online registration (TMP no., status 0) gets the real RegistrationNo
        [HttpPost("ConfirmOnlineRegistration")]
        public async Task<IActionResult> ConfirmOnlineRegistration([FromBody] RegistrationModal res)
        {
            var user = HttpContext.Items["User"] as DomainModel.User.UserModels;
            if (res == null || res.RegistrationId <= 0 || res.SessionId <= 0)
                return BadRequest(new ApiResponse<object> { Success = false, Message = _localizer["InvalidData", "registration"] });
            if (user == null || string.IsNullOrWhiteSpace(user.GroupCode) || string.IsNullOrWhiteSpace(user.BranchCode))
                return Unauthorized(new ApiResponse<object> { Success = false, Message = "Please login again." });
            if (res.RegistrationFee <= 0)
                return BadRequest(new ApiResponse<object> { Success = false, Code = -4, Message = "Please enter the registration fee." });
            try
            {
                // school and user always from the login, never from the request
                res.GroupCode = user.GroupCode;
                res.BranchCode = user.BranchCode;
                res.CreatedBy = string.IsNullOrWhiteSpace(user.LoginName) ? user.Username : user.LoginName;

                var age = await _ageRule.CheckAsync(res.GroupCode, res.BranchCode, res.SessionId, res.ClassCode, res.DateOfBirth);
                if (!age.Allowed)
                    return Ok(new ApiResponse<object> { Success = false, Code = -7, Message = age.Message });

                var (result, registrationNo) = await _service.ConfirmOnlineRegistration(res);
                return result switch
                {
                    1 => Ok(new ApiResponse<object> { Success = true, Code = 1, Message = _localizer["Submit"], Data = registrationNo }),
                    -1 => NotFound(new ApiResponse<object> { Success = false, Code = -1, Message = "Registration record was not found." }),
                    -2 => Ok(new ApiResponse<object> { Success = false, Code = -2, Message = "Registration fee is already entered for this student." }),
                    -3 => Ok(new ApiResponse<object> { Success = false, Code = -3, Message = "Registration number could not be generated. Please check the Generation Id Configuration." }),
                    _ => StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object> { Success = false, Code = 0, Message = "An error occurred while processing registration." })
                };
            }
            catch
            {
                return StatusCode(StatusCodes.Status500InternalServerError,
                    new ApiResponse<object> { Success = false, Message = "An error occurred while processing registration." });
            }
        }
        [HttpPost("registrationchildupdate")]
        public async Task<IActionResult> RegistrationChildDetails([FromBody] ChildDetails res)
        {
            if (res == null)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = _localizer["InvalidData", "Child"]
                });
            }

            try
            {
                string result = await _service.RegistrationChildDetails(res);

                if (result == "No Record Updated")
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = result,
                        Code = 0
                    });
                }

                return Ok(new ApiResponse<object>
                {
                    Success = true,
                    Message = _localizer["Updated"],
                    Code = 1
                });
            }
            catch (Exception)
            {
                return StatusCode(StatusCodes.Status500InternalServerError,
                    new ApiResponse<object>
                    {
                        Success = false,
                        Message = _localizer["Error"]
                    });
            }
        }

        [HttpGet("get-registration-childParent")]
        public async Task<IActionResult> GetRegistrationParentsChildData([FromQuery] string groupCode, [FromQuery] string branchCode, [FromQuery] long sessionId, [FromQuery] long registrationId)
        {
            try
            {
                if (registrationId <= 0)
                    return BadRequest(new { message = _localizer["RequiredField", "RegistrationNo"] });

                var data = await _service.GetRegistrationParentsChildById(groupCode, branchCode, sessionId,  registrationId);
                if (data == null)
                    return NotFound(new { message = _localizer["NoData"] });
                return Ok(data);
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { message = _localizer["Error"] });
            }
        }

        [HttpPost("registrationInformation")]
        public async Task<IActionResult> RegistrationAdditionalInformation([FromBody] PointsCriteria Cre)
        {
            if (Cre == null)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = _localizer["InvalidData", "information"]
                });
            }
            try
            {
                string result = await _service.RegistrationAdditionalInformation(Cre);

                // the procedure did not save (invalid registration / database error)
                if (result == "No Record Updated")
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Points criteria could not be saved. Please try again.",
                        Code = 0
                    });
                }
                return Ok(new ApiResponse<object>
                {
                    Success = true,
                    Message = result,
                    Code = 1
                });
            }
            catch (Exception)
            {
                return StatusCode(StatusCodes.Status500InternalServerError,
                    new ApiResponse<object>
                    {
                        Success = false,
                        Message = _localizer["Error"]
                    });
            }
        }

        [HttpGet("get-registration-otherInformation")]
        public async Task<IActionResult> GetRegistrationChildotherInformation([FromQuery] string groupCode, [FromQuery] string branchCode, [FromQuery] long sessionId, [FromQuery] long registrationId)
        {
            try
            {
                if (registrationId <= 0)
                    return BadRequest(new { message = _localizer["RequiredField", "RegistrationNo"] });
                var data = await _service.GetRegistrationChildotherInformation(groupCode, branchCode, sessionId, registrationId);
                if (data == null)
                    return NotFound(new
                    {
                        message = _localizer["RecordNotFound", "Record"]
                    });
                return Ok(data);
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { message = _localizer["Error"] });
            }
        }

        [HttpPost("registrationAddressInfo")]
        public async Task<IActionResult> RegistrationAddressInformation([FromBody] AddressDetails Add)
        {
            if (Add == null)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = _localizer["InvalidData", "information"]
                });
            }
            try
            {
                string result = await _service.RegistrationAddressInformation(Add);

                if (result == "No Record Updated")
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = result,
                        Code = 0
                    });
                }
                return Ok(new ApiResponse<object>
                {
                    Success = true,
                    Message = _localizer["Updated"],
                    Code = 1
                });
            }
            catch (Exception)
            {
                return StatusCode(StatusCodes.Status500InternalServerError,
                    new ApiResponse<object>
                    {
                        Success = false,
                        Message = _localizer["Error"]
                    });
            }
        }

        [HttpGet("get-registration-AddressInformation")]
        public async Task<IActionResult> GetRegistrationChildAddressInformation([FromQuery] string groupCode, [FromQuery] string branchCode, [FromQuery] long sessionId, [FromQuery] long registrationId, [FromQuery] string AddressType)
        {
            try
            {
                if (registrationId <= 0)
                    return BadRequest(new { message = _localizer["RequiredField", "RegistrationNo"] });
                var data = await _service.GetRegistrationChildAddressInformation(groupCode, branchCode, sessionId, registrationId, AddressType);
                if (data == null)
                {
                    return NotFound(new ApiResponse<AddressDetails>
                    {
                        Success = false,
                        Message = _localizer["RecordNotFound", "Record"],
                        Data = null
                    });
                }
                return Ok(new ApiResponse<AddressDetails>
                {
                    Success = true,
                    Message = "Registration  get Success",
                    Data = data
                });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new ApiResponse<string>
                {
                    Success = false,
                    Message = _localizer["Error"]
                });
            }
        }

        [HttpGet("get-registration-child")]
        public async Task<IActionResult> GetRegistrationChildData([FromQuery] string groupCode, [FromQuery] string branchCode, [FromQuery] long sessionId, [FromQuery] long registrationId)
        {
            try
            {
                if (registrationId <= 0)
                    return BadRequest(new { message = _localizer["RequiredField", "RegistrationNo"] });
                var data = await _service.GetRegistrationChildData(groupCode, branchCode, sessionId, registrationId);
                if (data == null)
                    return NotFound(new { message = _localizer["RecordNotFound", "Record"] });
                return Ok(data);
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { message = _localizer["Error"] });
            }
        }

        [HttpPost("InsertFamilyDetails")]
        public async Task<IActionResult> SubmitFamilyInfoDetails([FromBody] FamilyDetails res)
        {

            if (res == null)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = _localizer["InvalidData", "registration"]

                });
            }
            try
            {
                var registrationNo = await _service.SubmitFamilyInfoDetails(res);
                if (string.IsNullOrWhiteSpace(registrationNo))
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "failed.",
                        Code = 0
                    });
                }
                return StatusCode(StatusCodes.Status201Created, new ApiResponse<object>
                {
                    Success = true,
                    Message = _localizer["Inserted"],
                    Code = 1,
                    Data = registrationNo
                });
            }
            catch
            {
                return StatusCode(StatusCodes.Status500InternalServerError,
                    new ApiResponse<object>
                    {
                        Success = false,
                        Message = "An error occurred while processing registration."
                    });
            }
        }
        [HttpPost("registration-parent-detail")]
        public async Task<IActionResult> RegistrationParentDetails([FromBody] ParentsDetails pd)
        {
            try
            {
                if (pd == null)
                    return BadRequest("Invalid request body.");
                if (!ModelState.IsValid)
                    return BadRequest(ModelState);
                string result = await _service.RegistrationParentDetails(pd);
                if (result == "No Record Updated")
                    return NotFound(result);
                return Ok(new { message = _localizer["Updated"], });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { message = _localizer["Error"] });
            }
        }
        [HttpGet("get-registration-FamilyDetails")]
        public async Task<IActionResult> GetRegistrationFamilyDetails([FromQuery] string groupCode, [FromQuery] string branchCode, [FromQuery] long sessionId, [FromQuery] long registrationId)
        {
            try
            {
                if (registrationId <= 0)
                    return BadRequest(new { message = _localizer["RequiredField", "RegistrationNo"] });
                var data = await _service.GetRegistrationFamilyDetails(groupCode, branchCode, sessionId, registrationId);
                if (data == null)
                    return NotFound(new { message = _localizer["RecordNotFound", "Record"] });
                return Ok(data);
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { message = _localizer["Error"] });
            }
        }

        [HttpPost("StudentDirectAdmission")]
        public async Task<IActionResult> StudentDirectAdmission([FromBody] StudentDirectAdmissionModel model)
        {
            try
            {
                if (model == null)
                    return BadRequest("Invalid Data");
                var result = await _service.StudentDirectAdmissionData(model);
                if (result == "-1")
                    return BadRequest("Admission Failed");
                return Ok(new ApiResponse<object>
                {
                    Success = true,
                    Message = "Admission Successful",
                    Code = 1,
                    Data = result
                });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(500, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while processing admission."
                });
            }
        }

        [HttpGet("GetStudentDetails")]
        public async Task<IActionResult> GetStudentDetailsData(string groupCode, string branchCode, long SessionId, string RegistrationId, string AddressType)
        {
            if (string.IsNullOrWhiteSpace(groupCode) ||string.IsNullOrWhiteSpace(branchCode))
            {
                return BadRequest("GroupCode and BranchCode are required.");
            }
            try
            {
                var data = await _service.GetStudentDetailsData(groupCode, branchCode, SessionId, RegistrationId, AddressType);
                if (data == null)
                    return NotFound(_localizer["RecordNotFound", "student"]);
                return Ok(data);
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(500, new { message = _localizer["Error"] });
            }
        }

        [HttpPost("StudentList")]
        public async Task<IActionResult> AdmintStudentListData([FromBody] StudentListRequest request)
        {
            try
            {
                var result = await _service.AdmintStudentListData(request);
                var response = new ApiResponse<IEnumerable<StudentListResponse>>
                {
                    Success = true,
                    Message = "Student list fetched successfully.",
                    Data = result
                };

                return Ok(response);
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                var response = new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while fetching the student list.",
                    Data = null
                };

                return StatusCode(500, response);
            }
        }

        [HttpGet("SiblingDetail")]
        public async Task<IActionResult> GetSiblingDetail(string groupCode, string branchCode, int SessionId, string siblingID = null)
        {
            try
            {
                var result = await _service.GetSiblingDetail(groupCode, branchCode, SessionId, siblingID);
                if (result == null)
                {
                    return NotFound(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "No sibling found.",
                        Data = null
                    });
                }
                return Ok(new ApiResponse<object>
                {
                    Success = true,
                    Message = "Sibling detail fetched successfully.",
                    Data = result
                });
            }
            catch (Exception)
            {
                return StatusCode(500, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while processing your request.",
                    Data = null
                });
            }
        }

        [HttpGet("FeeHeadConcession")]
        public async Task<IActionResult> GetFeeHeadConcession(string groupCode, string branchCode, int SessionId, string concessionId, int isMappedOnly)
        {
            try
            {
                var result = await _service.GetFeeHeadConcession(
                    groupCode, branchCode, SessionId, concessionId, isMappedOnly);
                return Ok(result);
            }
            catch (Exception)
            {
                return StatusCode(500, "An error occurred while processing your request.");
            }
        }

        [AllowAnonymous]
        [EnableRateLimiting("V3MAPI_Call_Limit")]
        [HttpPost("OnlineRegistration")]
        public async Task<IActionResult> OnlineRegistrationData([FromBody] OnlineRegistration online)
        {
            try
            {
                if (online == null)
                    return BadRequest("Invalid request");
                var result = await _service.InsertOnlineRegistration(online);
                // blank @RegistrationNo means the procedure did not create the registration
                if (string.IsNullOrWhiteSpace(result))
                {
                    return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Registration could not be saved. Please try again.",
                        Code = 0
                    });
                }
                return StatusCode(StatusCodes.Status201Created, new ApiResponse<object>
                {
                    Success = true,
                    Message = _localizer["Submit"],
                    Code = 1,
                    Data = result

                });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(500, new ApiResponse<object>
                {
                    Success = false,
                    Message = _localizer["Error"]
                });
            }
        }
        [ActivityLog("REGISTRATION_CANCELLED", "Registration Cancelled", ActivityLogEntity.Registration, SuccessStatus = ActivityLogStatus.Rejected)]
        [HttpPost("RegistrationCancel")]
        public async Task<IActionResult> Registratiocancel([FromBody] RegistrationStatus online)
        {
            try
            {
                int count = 0;
                if (online == null)
                {
                    return BadRequest("Invalid request");
                }
                var result = await _service.RegistrationCancel(online);
                // service returns rows affected; "0" means nothing was cancelled
                if (int.TryParse(result, out var rows) && rows > 0)
                {
                    count = 1;
                }
                return StatusCode(StatusCodes.Status200OK, new ApiResponse<object>
                {
                    Success = count == 1,
                    Message = "",
                    Code = count,
                    Data = result

                });

            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(500, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while cancelling the registration.",
                    Code = -1
                });
            }
        }
        [HttpPost("RegistratioFormateType")]
        public async Task<IActionResult> RegistrationFormateType([FromBody] FormateType formate)
        {
            try
            {

                if (formate == null)
                    return BadRequest("Invalid request");
                var result = await _service.RFM_GetRegFormatTypeDate(formate);
                if (result != null)
                {
                    return StatusCode(StatusCodes.Status200OK, new ApiResponse<object>
                    {
                        Success = true,
                        Message = "",
                        Code = 1,
                        Data = result

                    });
                }

                return StatusCode(StatusCodes.Status404NotFound, new ApiResponse<object>
                {
                    Success = false,
                    Message = "",
                    Code = 0,
                    Data = result

                });

            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(500, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while fetching registration formats.",
                    Code = -1
                });
            }
        }
        [HttpPost("AddOrUpdateFormateType")]
        public async Task<IActionResult> AddUpdateRegFormat([FromBody] CommonDomainLarge online)
        {
            try
            {
                if (online == null)
                    return BadRequest("Invalid request");
                var result = await _service.RFM_AddUpdateRegFormat(online);
                return result switch
                {
                    "-1" => Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Regformate type already exists",
                        Code = -1

                    }),
                    "-2" => Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "This class is already assigned to another format",
                        Code = -2
                    }),
                    "1" => Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Message = "Regformate type saved successfully",
                        Code = 1
                    }),
                    "2" => Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Message = "Regformate type updated successfully",
                        Code = 2
                    }),
                    _ => Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Unexpected error occurred"
                    })
                };
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(500, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while saving the registration format.",
                    Code = 0
                });
            }
        }

        [HttpPost("ActiveFormate")]
        public async Task<IActionResult> ActiveFormateType([FromBody] int countryId)
        {
            try
            {
                if (countryId <= 0)
                    return BadRequest(
                        ApiResponse<string>.Fail("Invalid ID"));

                var rows = await _service.RFM_Active(countryId);
                if (rows <= 0)
                    return NotFound(
                        ApiResponse<string>.Fail("Formate type not found."));

                return Ok(
                    ApiResponse<string>.Ok("Formate type status changed"));
            }
            catch (Exception)
            {
                return StatusCode(500,
                    ApiResponse<string>.Fail("Something went wrong."));
            }
        }
        [HttpPost("GetRegistrationDetails")]
        public async Task<IActionResult> GetRegistrationDetails(RegistrationSearchDto model)
        {
           
            try
            {
                var result = await _service.GetRegistrationDetails(model);
                if (result == null)
                {
                    return NotFound(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "No registration found.",
                        Data = null
                    });
                }
                return Ok(new ApiResponse<object>
                {
                    Success = true,
                    Message = "registration detail fetched successfully.",
                    Data = result
                });
            }
            catch (Exception)
            {
                return StatusCode(500, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while processing your request.",
                    Data = null
                });
            }
        }
        [HttpPost("UpdateStudentStatus")]
        public async Task<IActionResult> updateStatusData(UpdateRegistrationStatusModel model)
        {
            try
            {
                var result = await _service.UpdateRegistrationStatus(model);
                if (result == 0)
                {
                    return NotFound(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "No registration found.",
                        Data = null
                    });
                }
                if (result == 2)
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Message = "Registration status updated successfully.",
                        Code = 2
                    });
                }
                else
                {
                    return StatusCode(500, new ApiResponse<object>
                    {
                        Success = false,
                        Message = "An error occurred while processing your request.",
                        Data = null
                    });
                }
          
            }
            catch (Exception)
            {
                return StatusCode(500, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while processing your request.",
                    Data = null
                });
            }
        }
        [HttpPost("DirectAdmissionStatus")]
        public async Task<IActionResult> DirectAdmissionStatusData([FromBody] RegistrationStatus online)
        {
            if (online == null)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = "Invalid request.",
                    Code = 0
                });
            }

            try
            {
                var result = await _service.DirectAdmissionStatusData(online);

                return Ok(new ApiResponse<object>
                {
                    Success = true,
                    Message = "Data retrieved successfully.",
                    Code = 1,
                    Data = result
                });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");

                return StatusCode(
                    StatusCodes.Status500InternalServerError,
                    new ApiResponse<object>
                    {
                        Success = false,
                        Message = "An error occurred while getting the data.",
                        Code = -1
                    });
            }
        }
        [ActivityLog("ADMISSION_CONFIRMED", "New Admission Confirmed", ActivityLogEntity.Registration)]
        [HttpPost("AdmitChild")]
        public async Task<IActionResult> AdmitChild( [FromBody] AdmitChildRequest request)
        {
            if (request == null)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = "Invalid request.",
                    Code = 0
                });
            }

            try
            {
                var result = await _service.AdmitChildAsync(request);
                if (result == null )
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Student admission failed.",
                        Code = 0
                    });
                }

                return Ok(new ApiResponse<StudentListResponse>
                {
                    Success = true,
                    Message = "Student admitted successfully.",
                    Code = 1,
                    Data = result
                });
            }
            catch (Exception)
            {
                return StatusCode(500, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while admitting student.",
                    Code = -1
                });
            }
        }
        [HttpPost("VerifyAndTakeDocument")]
        public async Task<IActionResult> VerifyAndTakeDocument([FromBody] StudentDocumentModel model)
        {
            if (model == null)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = "Data not found."
                });
            }
            try
            {
                var result = await _service.VerifyAndTakeDocument(model);
                return result switch
                {
                    "1" => Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Message = "Document verified and saved successfully.",
                        Code = 1
                    }),
                    "2" => Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Message = "Document record updated successfully.",
                        Code = 2
                    }),
                    _ => Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Unknown operation result"
                    })
                };
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while verifying the document."
                });
            }
        }


        [HttpPost("DeActivateDocument")]
        public async Task<IActionResult> DeActivateDocumentData([FromBody] StudentDocumentModel model)
        {
            if (model == null)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = "Data not found."
                });
            }
            try
            {
                var result = await _service.DeActivateDocumentData(model);
                return result switch
                {
                    "1" => Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Message = "Document record Deactivated successfully.",
                        Code = 1
                    }),
                    _ => Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Unknown operation result"
                    })
                };
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while verifying the document."
                });
            }
        }

        [HttpPost("GetClassRegistrationDocuments")]
        public async Task<IActionResult> GetClassRegistrationDocuments([FromBody] ClassRegistrationDocumentsRequest request)
        {
            try
            {
                var data = await _service.GetClassRegistrationDocumentsAsync(request);
                //foreach (var item in data)
                //{
                //    Console.WriteLine(JsonSerializer.Serialize(item));
                //}
                if (data == null || !data.Any())
                {
                    return NotFound(new ApiResponse<IEnumerable<ClassRegistrationDocumentsResponse>>
                    {
                        Success = false,
                        Message = "No registration documents found.",
                        Code = 0,
                        Data = null
                    });
                }

                return Ok(new ApiResponse<IEnumerable<ClassRegistrationDocumentsResponse>>
                {
                    Success = true,
                    Message = "Registration documents retrieved successfully.",
                    Code = 1,
                    Data = data
                });
            }
            catch (Exception ex)
            {
                Console.WriteLine(
                    $"GetClassRegistrationDocuments Error: {ex.Message}");

                return StatusCode(
                    StatusCodes.Status500InternalServerError,
                    new ApiResponse<object>
                    {
                        Success = false,
                        Message =
                            "An error occurred while fetching registration documents.",
                        Code = 0,
                        Data = null
                    });
            }
        }
        [HttpGet("GetAdmissionNoConfiguration")]
        public async Task<IActionResult> GetAdmissionNoConfiguration(string groupCode, string branchCode, long sessionId)
        {
            if (string.IsNullOrWhiteSpace(groupCode) || string.IsNullOrWhiteSpace(branchCode) || sessionId <= 0)
            {
                return BadRequest(ApiResponse<object>.Fail("GroupCode, BranchCode and SessionId are required."));
            }
            try
            {
                var admissionNo = await _service.GetAdmissionNoConfiguration(groupCode, branchCode, sessionId);
                if (string.IsNullOrWhiteSpace(admissionNo))
                {
                    return NotFound(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Admission no configuration was not found.",
                        Code = 0,
                        Data = null
                    });
                }
                return Ok(new ApiResponse<string>
                {
                    Success = true,
                    Message = "Admission no configuration retrieved successfully.",
                    Code = 1,
                    Data = admissionNo
                });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"GetAdmissionNoConfiguration Error: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while fetching admission no configuration.",
                    Code = 0,
                    Data = null
                });
            }
        }

        [HttpPost("GetRegistrationStatus")]
        public async Task<IActionResult> GetRegistrationStatusData([FromBody] RegistrationRequest request)
        {
            try
            {
                var data =
                    await _service.GetRegistrationStatusData(request);
                if (data == null || !data.Any())
                {
                    return NotFound(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "No registration documents found.",
                        Code = 0,
                        Data = null
                    });
                }
                return Ok(new ApiResponse<object>
                {
                    Success = true,
                    Message = "Registration documents retrieved successfully.",
                    Code = 1,
                    Data = data
                });
            }
            catch (Exception ex)
            {
                Console.WriteLine(
                    $"GetClassRegistrationDocuments Error: {ex.Message}");

                return StatusCode(
                    StatusCodes.Status500InternalServerError,
                    new ApiResponse<object>
                    {
                        Success = false,
                        Message =
                            "An error occurred while fetching registration documents.",
                        Code = 0,
                        Data = null
                    });
            }
        }

    }
}
