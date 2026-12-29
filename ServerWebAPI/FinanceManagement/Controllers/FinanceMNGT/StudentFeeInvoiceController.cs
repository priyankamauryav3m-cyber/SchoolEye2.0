using DomainModel.Admin;
using ApplicationInterface.FinanceMNGT.FeeMNGT;
using ApplicationInterface.GenerateFile;
using DomainModel.FinanceMNGT;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.AspNetCore.Mvc;
using MyApp.Common;
using ServerWebAPI.Authorization;

namespace ServerWebAPI.FinanceManagement.Controllers.FinanceMNGT
{
    [ApiExplorerSettings(GroupName = "FinanceManagement")]
    [Microsoft.AspNetCore.Authorization.Authorize]
    [ServerWebAPI.Authorization.TokenUser] // group / branch / user name from the login token
    [Route("api/[controller]")]
    [ApiController]
    [ServerWebAPI.Authorization.ReportHeader] // PDF / Excel header from V3M_MstReportHeader
    public class StudentFeeInvoiceController : ControllerBase
    {
        private readonly IStudentInvoiceRepository _service;
        private readonly IPrintStudentRec _generateFile;
        private readonly IFeeApprovalService _approval;

        public StudentFeeInvoiceController(IStudentInvoiceRepository service, IPrintStudentRec printStudentRec, IFeeApprovalService approval)
        {
            _approval = approval;
            _service = service;
            _generateFile = printStudentRec;
        }

        [HttpPost]
        [Route("GetForStudentGenerateInvoice")]
        public async Task<IActionResult> GetPromotionConcessionStudent(StudentForInvoiceRequestModel requestModel)
        {

            try
            {

                var resultlist = await _service.GetStudentForInvoiceGenerate(requestModel);
                if (resultlist == null || !resultlist.Any())
                {
                    return Ok(new ApiResponse<IEnumerable<StudentFeeInvoiceResponseModel>>
                    {
                        Code = 0,
                        Success = true,
                        Message = "No Promote List Found",
                        Data = Enumerable.Empty<StudentFeeInvoiceResponseModel>()
                    });
                }

                return Ok(new ApiResponse<IEnumerable<StudentFeeInvoiceResponseModel>>
                {
                    Success = true,
                    Data = resultlist,

                });

            }
            catch (Exception ex)
            {

                return StatusCode(500, ApiResponse<string>.Fail($"An error occurred: {ex.Message}"));

            }
        }
        [global::ServerWebAPI.Authorization.ActivityLog("INVOICE_GENERATED", "Invoice Generated", ActivityLogEntity.Student)]
        [HttpPost("StudentChallanGenerate")]
        public async Task<IActionResult> SaveStudentChallanGenerate([FromBody] StudentInvoice request)
        {
            try
            {
                var result = await _service.SaveStudentChallanGenerateData(request);
                if (result > 0)
                {
                    return Ok(new ApiResponse<string>
                    {
                        Success = true,
                        Message = result == 1 ? "1 invoice generated successfully." : $"{result} invoices generated successfully.",
                        Code = 1
                    });
                }
                else
                {
                    return Ok(new ApiResponse<string>
                    {
                        Success = false,
                        Message = "No invoice was generated. It may already be generated, or the period type does not match the student's period type (Monthly / Quarterly)."
                    });
                }
            }
            catch (Exception)
            {
                return Ok(new ApiResponse<string>
                {
                    Success = false,
                    Message = "Challan generation could not be completed. Please check the generated invoices and try again."
                });
            }
        }

        [HttpGet("GetInvoiceTypeList")]
        public async Task<IActionResult> GetInvoiceTypeList()
        {
            try
            {
                var data = await _service.GetInvoiceTypeList();
                return Ok(data);

            }
            catch (Exception ex)
            {
                return BadRequest(new
                {
                    Status = false,
                    Message = ex.Message
                });
            }
        }
        [HttpPost("ClassBasedStudent")]
        public async Task<IActionResult> GetClassBasedStudent(SearchAnyRequestModel searchAnyRequest)
        {
            try
            {
                var result = await _service.GetStudentsByClassAsync(searchAnyRequest);
                if (result == null || !result.Any())
                    return NotFound("No students found.");
                return Ok(result);
            }
            catch (Exception ex)
            {
                return StatusCode(500, ex.Message);
            }
        }
        [HttpPost("GetStudentInvoiceDues")]
        public async Task<IActionResult> GetStudentInvoiceDuesData(StudentInvoiceDuesRequest request)
        {
            try
            {
                var resultlist = await _service.GetStudentInvoiceDuesData(request);
                if (resultlist == null || !resultlist.Any())
                {
                    return Ok(new ApiResponse<IEnumerable<StudentDuesModel>>
                    {
                        Code = 0,
                        Success = true,
                        Message = "No Student List Found",
                        Data = Enumerable.Empty<StudentDuesModel>()
                    });
                }
                return Ok(new ApiResponse<IEnumerable<StudentDuesModel>>
                {
                    Success = true,
                    Data = resultlist,

                });
            }
            catch (Exception ex)
            {
                return StatusCode(500, ApiResponse<string>.Fail($"An error occurred: {ex.Message}"));
            }
        }
        [HttpPost("GetStudentInvoiceDetails")]
        public async Task<IActionResult> GetInvoiceDetails(SearchAnyRequestModel requestModel)
        {
            var result = await _service.GetInvoiceDetailsAsync(requestModel);
            if (result == null)
            {
                return Ok(new ApiResponse<IEnumerable<InvoiceDetailsResponse>>
                {
                    Code = 0,
                    Success = true,
                    Message = "No  List Found",
                    Data = Enumerable.Empty<InvoiceDetailsResponse>()
                });
            }
            var pdfBytes = await _generateFile.GenerateStudentInvoicePrintPdf(result.ToList());
            var base64Pdf = Convert.ToBase64String(pdfBytes);
            return Ok(new ApiResponse<object>
            {
                Success = true,
                Data = base64Pdf,
                Message = "List generated successfully"
            });
        }

        [HttpPost("GetStudentGenerateInvoiceFee")]
        public async Task<IActionResult> GetStudentAdvanceDuesData(SearchStudentBalanceDto request)
        {
            try
            {
                var resultlist = await _service.GetStudentGenerateInvoiceFee(request);
                if (resultlist == null || !resultlist.Any())
                {
                    return Ok(new ApiResponse<IEnumerable<SearchStudentBalanceDto>>
                    {
                        Code = 0,
                        Success = true,
                        Message = "No Student List Found",
                        Data = Enumerable.Empty<SearchStudentBalanceDto>()
                    });
                }
                return Ok(new ApiResponse<IEnumerable<SearchStudentBalanceDto>>
                {
                    Success = true,
                    Data = resultlist,

                });
            }
            catch (Exception ex)
            {
                return StatusCode(500, ApiResponse<string>.Fail($"An error occurred: {ex.Message}"));
            }
        }
        [HttpPost("GetStudentInvoicePreview")]
        public async Task<IActionResult> GetInvoiceDetailsPreview(SearchAnyRequestModel requestModel)
        {
            var result = await _service.GetInvoiceDetailsAsync(requestModel);
            if (result == null)
            {
                return Ok(new ApiResponse<IEnumerable<InvoiceDetailsResponse>>
                {
                    Code = 0,
                    Success = true,
                    Message = "No  List Found",
                    Data = Enumerable.Empty<InvoiceDetailsResponse>()
                });
            }
            return Ok(new ApiResponse<IEnumerable<InvoiceDetailsResponse>>
            {
                Success = true,
                Data = result,
                Message = "PDFList generated successfully"
            });
        }
        [HttpPost("StudentUpdateInvoiceDue")]
        public async Task<IActionResult> StudentUpdateChallanDueDate([FromBody] ChallanDueDateModal request)
        {

            try
            {
                if (request == null)
                    return BadRequest(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Data not found."
                    });
                var approval = await _approval.CheckAsync(HttpContext, FeeApproval.ChallanEdit, FeeApproval.DueDate, request.InvoiceId,
                    $"Change due date to {request.DueDate:dd-MM-yyyy}", null, request);
                if (approval != null)
                    return Ok(approval);

                var result = await _service.StudentUpdateChallanDueDate(request);
                if (result == 1)
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Message = "Challan Due Date Updated Successfully.",
                        Code = 1,
                        Data = result
                    });
                }
                else
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Challan Due Date could not be updated.",
                        Code = 0,
                        Data = result
                    });
                }
            }
            catch (Exception)
            {
                return StatusCode(StatusCodes.Status500InternalServerError,
                    new ApiResponse<object>
                    {
                        Success = false,
                        Message = "An error occurred while updating the Challan Due Date."
                    });
            }
        }
        [HttpPost]
        [Route("GetFeeHeadWithAmount")]
        public async Task<IActionResult> GetFeeHeadAmountData(SearchAnyRequestModel requestModel)
        {

            try
            {

                var resultlist = await _service.GetFeeHeadDropdown(requestModel);

                if (resultlist == null || !resultlist.Any())
                {
                    return Ok(new ApiResponse<IEnumerable<FeeHeadDropdownModel>>
                    {
                        Code = 0,
                        Success = true,
                        Message = "No  List Found",
                        Data = Enumerable.Empty<FeeHeadDropdownModel>()
                    });
                }

                return Ok(new ApiResponse<IEnumerable<FeeHeadDropdownModel>>
                {
                    Success = true,
                    Data = resultlist,

                });

            }
            catch (Exception ex)
            {

                return StatusCode(500, ApiResponse<string>.Fail($"An error occurred: {ex.Message}"));

            }


        }
        [HttpPost("GetTransportMonthWithStudent")]
        public async Task<IActionResult> GetDistanceData(SearchAnyRequestModel searchAnyRequest)
        {
            try
            {
                var data = await _service.GetMonthWithTranspoet(searchAnyRequest);
                if (data == null || !data.Any())
                {
                    return Ok(new ApiResponse<IEnumerable<TransportSelectMonthModel>>
                    {
                        Code = 0,
                        Success = true,
                        Message = "No  List Found",
                        Data = Enumerable.Empty<TransportSelectMonthModel>()
                    });
                }

                return Ok(new ApiResponse<IEnumerable<TransportSelectMonthModel>>
                {
                    Success = true,
                    Data = data,

                });
            }
            catch (Exception ex)
            {
                return StatusCode(
                    StatusCodes.Status500InternalServerError,
                    new { message = ex.Message }
                );
            }
        }
        [HttpPost("AddFeeHeadToStudentChallan")]
        public async Task<IActionResult> AddFeeHeadToStudentChallanData([FromBody] FeeHeadToStudentChallan request)
        {
            if (request == null)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = "Request data is required."
                });
            }
            if (request.MonthNo == null || !request.MonthNo.Any(m => m >= 1 && m <= 12))
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Code = 0,
                    Message = "Please select atleast one month."
                });
            }
            try
            {
                var approval = await _approval.CheckAsync(HttpContext, FeeApproval.ChallanEdit, FeeApproval.AddHead, request.InvoiceId,
                    $"Add fee head {{HEAD}}, amount {request.HeadAmount:N2}, month(s) {string.Join(", ", request.MonthNo)}", request.Narration1, request, request.HeadId.ToString());
                if (approval != null)
                    return Ok(approval);

                var result = await _service.AddFeeHeadToStudentChallanData(request);
                if (result == -3)
                {
                    return BadRequest(new ApiResponse<object>
                    {
                        Success = false,
                        Code = -3,
                        Message = "Transport fee is not configured for the student's distance. Please check transport mapping and transport fee."
                    });
                }
                if (result == -11)
                {
                    return BadRequest(new ApiResponse<object>
                    {
                        Success = false,
                        Code = -11,
                        Message = "Concession amount cannot be more than the fee head amount."
                    });
                }
                if (result == 1)
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Code = 1,
                        Message = "Fee Head added to student challan successfully."
                    });
                }
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Code = 0,
                    Message = "Unable to add Fee Head to student challan."
                });
            }
            catch (Exception ex)
            {
                return StatusCode(StatusCodes.Status500InternalServerError,
                    new ApiResponse<object>
                    {
                        Success = false,
                        Code = 500,
                        Message = ex.Message
                    });
            }
        }
        [HttpPost("RemoveFeeHeadToStudentChallan")]
        public async Task<IActionResult> RemoveFeeHeadToStudentChallan([FromBody] FeeHeadToStudentChallan request)
        {
            if (request == null)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = "Request data is required."
                });
            }
            try
            {
                var approval = await _approval.CheckAsync(HttpContext, FeeApproval.ChallanEdit, FeeApproval.RemoveHead, request.InvoiceId,
                    $"Remove fee head {{HEAD}}, month {request.SelectMonthNo}{(request.AllowPaidHead ? " (paid: the paid amount is kept as advance)" : "")}", request.Narration1, request, request.HeadId.ToString());
                if (approval != null)
                    return Ok(approval);

                var result = await _service.RemoveFeeHeadToStudentChallanData(request);
                if (result == 1)
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Code = 1,
                        Message = "Fee Head added to student challan successfully."
                    });
                }
                // FIN_Usp_RemoveFeeHeadFromChallan: money already received on this fee head
                if (result == -2)
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Code = -2,
                        Message = "This fee head is already paid. Remove it from View Student Dues and Receipt -> Edit Invoice, or from View Student Receipt -> Edit."
                    });
                }
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Code = 0,
                    Message = "Unable to add Fee Head to student challan."
                });
            }
            catch (Exception ex)
            {
                return StatusCode(StatusCodes.Status500InternalServerError,
                    new ApiResponse<object>
                    {
                        Success = false,
                        Code = 500,
                        Message = ex.Message
                    }
                );

            }
        }
        [HttpPost("GetInvoiceFeeheadMonthNo")]
        public async Task<IActionResult> GetInvoiceFeeheadMonthNo([FromBody] InvoiceFeeheadMonthNoRequest request)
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
                var data = await _service.GetInvoiceFeeheadMonthNo(request);

                if (data == null || !data.Any())
                {
                    return Ok(new ApiResponse<IEnumerable<InvoiceFeeheadMonthNoResponse>>
                    {
                        Success = true,
                        Message = "No records found.",
                        Code = 0,
                        Data = Enumerable.Empty<InvoiceFeeheadMonthNoResponse>()
                    });
                }

                return Ok(new ApiResponse<IEnumerable<InvoiceFeeheadMonthNoResponse>>
                {
                    Success = true,
                    Message = "Invoice fee head month details retrieved successfully.",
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
                    Message = "An error occurred while fetching the invoice fee head month details.",
                    Code = -1
                });
            }
        }
        [HttpPost("ApplyStudentConcessionOnChallan")]
        public async Task<ApiResponse<object>> ApplyStudentConcessionOnChallan([FromBody] ApplyStudentConcessionOnChallanRequest request)
        {
            try
            {
                var approval = await _approval.CheckAsync(HttpContext, FeeApproval.ChallanEdit, FeeApproval.ApplyConcession, request.InvoiceId,
                    "Apply concession {CONCESSION}", request.Narration, request, request.ConcessionId);
                if (approval != null)
                    return approval;

                var result = await _service.ApplyStudentConcessionOnChallanData(request);

                var isSuccess = result.ResultValue == 10;

                return new ApiResponse<object>
                {
                    Success = isSuccess,
                    Message = result.ResultMessage ?? (isSuccess ? "Concession applied." : "Concession could not be applied."),
                    Data = result
                };
            }
            catch (Exception ex)
            {
                return new ApiResponse<object> { Success = false, Message = ex.Message };
            }
        }
        [HttpPost("RemoveStudentConcessionFromInvoice")]
        public async Task<IActionResult> RemoveStudentConcessionFromInvoice([FromBody] RemoveStudentConcessionFromInvoiceRequest request)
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
                var approval = await _approval.CheckAsync(HttpContext, FeeApproval.ChallanEdit, FeeApproval.RemoveConcession, request.InvoiceId,
                    "Remove concession from the invoice", request.Narration, request);
                if (approval != null)
                    return Ok(approval);

                int result = await _service.RemoveStudentConcessionFromInvoice(request);

                return result switch
                {
                    2 => Ok(new ApiResponse<object>
                    {
                        Success = true,
                        Message = "Concession removed successfully.",
                        Code = 2
                    }),
                    1 => Ok(new ApiResponse<object> { Success = false, Message = "This invoice has no concession to remove.", Code = 1 }),
                    -1 => Ok(new ApiResponse<object> { Success = false, Message = "An error occurred while removing the concession.", Code = -1 }),
                    _ => Ok(new ApiResponse<object> { Success = false, Message = "No action was taken.", Code = result })
                };
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while removing the concession.",
                    Code = -1
                });
            }
        }
        //[HttpPost("ApplyStudentConcessionOnChallan")]
        //public async Task<IActionResult> ApplyStudentConcessionOnChallanData([FromBody] ApplyStudentConcessionOnChallanRequest request)
        //{
        //    if (request == null)
        //    {
        //        return BadRequest(new ApiResponse<object>
        //        {
        //            Success = false,
        //            Message = "Data not found.",
        //            Code = 0
        //        }); 
        //    }
        //    try
        //    {
        //        int result = await _service.ApplyStudentConcessionOnChallanData(request);

        //        return result switch
        //        {
        //            1 => Ok(new ApiResponse<object>
        //            {
        //                Success = false,
        //                Message = "Invoice not found.",
        //                Code = result
        //            }),

        //            2 => Ok(new ApiResponse<object>
        //            {
        //                Success = false,
        //                Message = "Invoice is not in an active status.",
        //                Code = result
        //            }),

        //            5 => Ok(new ApiResponse<object>
        //            {
        //                Success = false,
        //                Message = "A concession has already been applied to this invoice.",
        //                Code = result
        //            }),

        //            6 => Ok(new ApiResponse<object>
        //            {
        //                Success = false,
        //                Message = "Invoice is not eligible for concession.",
        //                Code = result
        //            }),

        //            -1 => Ok(new ApiResponse<object>
        //            {
        //                Success = false,
        //                Message = "Concession could not be applied: computed amount is invalid.",
        //                Code = result
        //            }),

        //            -11 => Ok(new ApiResponse<object>
        //            {
        //                Success = false,
        //                Message = "Concession amount exceeds the fee head amount.",
        //                Code = result
        //            }),

        //            10 => Ok(new ApiResponse<object>
        //            {
        //                Success = true,
        //                Message = "Concession applied successfully.",
        //                Code = result
        //            }),

        //            _ => Ok(new ApiResponse<object>
        //            {
        //                Success = false,
        //                Message = "Challan recalculation failed.",
        //                Code = result
        //            })
        //        };
        //    }
        //    catch (Exception ex)
        //    {
        //        Console.WriteLine($"Exception: {ex.Message}");

        //        return StatusCode(StatusCodes.Status500InternalServerError,
        //            new ApiResponse<object>
        //            {
        //                Success = false,
        //                Message = "An error occurred while recalculating the student challans.",
        //                Code = -500
        //            });
        //    }
        //}
        [HttpPost("GetStudentMappedConcession")]
        public async Task<IActionResult> GetStudentMapConStudent([FromBody] SearchAnyRequestModel searchAny)
        {

            try
            {
                var result = await _service.GetStudentMappedConcession(searchAny);
                return Ok(new ApiResponse<IEnumerable<StudentMappedConcessionDto>>
                {
                    Success = true,
                    Data = result
                });

            }
            catch (Exception ex)
            {
                return StatusCode(500, new
                {
                    Message = "An error occurred while fetching data.",
                    Error = ex.Message
                });
            }
        }

            [HttpPost("GetStudentLedgerNew")]
            public async Task<IActionResult> GetStudentLedgerNewData([FromBody] StudentLedgerRequest request)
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
                    var data = await _service.GetStudentLedgerNewData(request);
                    if (data == null || !data.Any())
                    {
                        return Ok(new ApiResponse<IEnumerable<StudentLedgerResponse>>
                        {
                            Success = true,
                            Message = "No records found.",
                            Code = 0,
                            Data = Enumerable.Empty<StudentLedgerResponse>()
                        });
                    }
                    return Ok(new ApiResponse<IEnumerable<StudentLedgerResponse>>
                    {
                        Success = true,
                        Message = "Student ledger retrieved successfully.",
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
                        Message = "An error occurred while fetching the student ledger.",
                        Code = -1
                    });
                }
            }

        [HttpPost("GetFeeHeadLedger")]
        public async Task<IActionResult> GetFeeHeadLedger([FromBody] FeeHeadLedgerRequest request)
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
                var data = await _service.GetFeeHeadLedger(request);
                if (data == null || !data.Any())
                {
                    return Ok(new ApiResponse<IEnumerable<FeeHeadLedgerResponse>>
                    {
                        Success = true,
                        Message = "No records found.",
                        Code = 0,
                        Data = Enumerable.Empty<FeeHeadLedgerResponse>()
                    });
                }
                return Ok(new ApiResponse<IEnumerable<FeeHeadLedgerResponse>>
                {
                    Success = true,
                    Message = "Fee head ledger retrieved successfully.",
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
                    Message = "An error occurred while fetching the fee head ledger.",
                    Code = -1
                });
            }
        }

        [global::ServerWebAPI.Authorization.ActivityLog("INVOICE_CANCELLED", "Invoice Cancelled", ActivityLogEntity.Invoice, SuccessStatus = ActivityLogStatus.Cancelled)]
        [HttpPost("CancelGeneratedStudentChallan")]
        public async Task<IActionResult> CancelGeneratedStudentChallan([FromBody] CancelGeneratedStudentChallanRequest request)
        {
            if (request == null)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = "Data not found.",
                    Code = 0,
                    Data = null
                });
            }

            try
            {
                var approval = await _approval.CheckAsync(HttpContext, FeeApproval.ChallanCancel, FeeApproval.Cancel, request.InvoiceId,
                    "Cancel invoice (received amount, if any, goes to student advance)", request.Narration1, request);
                if (approval != null)
                    return Ok(approval);

                int result = await _service.CancelGeneratedStudentChallan(request);

                // Usp_CancelGeneratedStudentChallan return value: 0 = cancelled
                if (result == 0)
                {
                    return Ok(new ApiResponse<int>
                    {
                        Success = true,
                        Message = "Challan cancelled successfully.",
                        Code = 1,
                        Data = result
                    });
                }
                return BadRequest(new ApiResponse<int>
                {
                    Success = false,
                    Message = result switch
                    {
                        -2 => "This challan is for a bounced cheque and cannot be cancelled.",
                        -3 => "Challan was not found.",
                        -4 => "Challan is already cancelled.",
                        -5 => "Another fee entry is being saved for this student. Please try again.",
                        _ => "Challan could not be cancelled."
                    },
                    Code = 0,
                    Data = result
                });
            }
            catch (Exception ex)
            {
                Console.WriteLine(
                    $"Exception in CancelGeneratedStudentChallan: {ex.Message}");

                return StatusCode(
                    StatusCodes.Status500InternalServerError,
                    new ApiResponse<object>
                    {
                        Success = false,
                        Message = "An error occurred while cancelling the challan.",
                        Code = -1,
                        Data = null
                    });
            }
        }

        [global::ServerWebAPI.Authorization.ActivityLog("INVOICE_REOPENED", "Invoice Reopened", ActivityLogEntity.Invoice)]
        [HttpPost("ReopenStudentChallan")]
        public async Task<IActionResult> ReopenStudentChallan([FromBody] ReopenStudentChallanRequest request)
        {
            request.Reason = request.Reason?.Trim();
            if (request.InvoiceId <= 0)
                return BadRequest(new ApiResponse<object> { Success = false, Message = "Please select an invoice.", Code = 0 });
            if (string.IsNullOrEmpty(request.Reason))
                return BadRequest(new ApiResponse<object> { Success = false, Message = "Reason is required.", Code = 0 });
            try
            {
                var approval = await _approval.CheckAsync(HttpContext, FeeApproval.ChallanReopen, FeeApproval.Reopen, request.InvoiceId,
                    "Reopen cancelled invoice as due (amount received on it stays in student advance)", request.Reason, request);
                if (approval != null)
                    return Ok(approval);

                await _service.ReopenStudentChallan(request);
                return Ok(new ApiResponse<object> { Success = true, Message = "Invoice reopened successfully.", Code = 1 });
            }
            catch (InvalidOperationException ex)
            {
                return Ok(new ApiResponse<object> { Success = false, Message = ex.Message, Code = 0 });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object> { Success = false, Message = "An error occurred while reopening the invoice.", Code = -1 });
            }
        }

        [HttpPost("GetFeePositionReport")]
        public async Task<IActionResult> GetFeePositionReport([FromBody] FeePositionReportRequest request)
        {
            var error = ValidatePositionReport(request);
            if (error != null)
                return BadRequest(new ApiResponse<object> { Success = false, Message = error, Code = 0 });
            try
            {
                var data = await _service.GetFeePositionReport(request);
                return Ok(new ApiResponse<FeePositionReportData> { Success = true, Message = "Report fetched successfully.", Code = 1, Data = data });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object> { Success = false, Message = "An error occurred while fetching the fee position report.", Code = -1 });
            }
        }

        [HttpPost("ExportFeeHeadLedger")]
        public async Task<IActionResult> ExportFeeHeadLedger([FromBody] FeeHeadLedgerRequest request)
        {
            var error = ValidatePeriod(request.SessionId, request.DateFrom, request.DateTo);
            if (error != null)
                return BadRequest(new ApiResponse<object> { Success = false, Message = error, Code = 0 });
            try
            {
                var bytes = await _service.ExportFeeHeadLedger(request);
                return Ok(ApiResponse<string>.Ok(Convert.ToBase64String(bytes), "Excel generated successfully."));
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object> { Success = false, Message = "An error occurred while exporting the fee head ledger.", Code = -1 });
            }
        }

        [HttpPost("ExportFeePositionReport")]
        public async Task<IActionResult> ExportFeePositionReport([FromBody] FeePositionReportRequest request)
        {
            var error = ValidatePositionReport(request);
            if (error != null)
                return BadRequest(new ApiResponse<object> { Success = false, Message = error, Code = 0 });
            try
            {
                var bytes = await _service.ExportFeePositionReport(request);
                return Ok(ApiResponse<string>.Ok(Convert.ToBase64String(bytes), "Excel generated successfully."));
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object> { Success = false, Message = "An error occurred while exporting the fee position report.", Code = -1 });
            }
        }

        // ledger rows of one student (period), or of one audit trail entry (FromTransId - ToTransId)
        [HttpPost("GetFeeTransactions")]
        public async Task<IActionResult> GetFeeTransactions([FromBody] FeeTransactionRequest request)
        {
            var error = request.StudentId <= 0 ? "Please select a student."
                : request.FromTransId > 0 && request.ToTransId >= request.FromTransId ? (request.SessionId <= 0 ? "Please select a session." : null)
                : ValidatePeriod(request.SessionId, request.FromDate, request.ToDate);
            if (error != null)
                return BadRequest(new ApiResponse<object> { Success = false, Message = error, Code = 0 });
            try
            {
                var data = await _service.GetFeeTransactions(request);
                return Ok(new ApiResponse<List<FeeTransactionRow>> { Success = true, Message = "Transactions fetched successfully.", Code = 1, Data = data });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object> { Success = false, Message = "An error occurred while fetching the fee transactions.", Code = -1 });
            }
        }

        // fee head ledger = invoices = receipts = student advance = student ledger
        [HttpPost("GetFeeReconciliation")]
        public async Task<IActionResult> GetFeeReconciliation([FromBody] FeeReconciliationRequest request)
        {
            var error = request.SessionId <= 0 ? "Please select a session." : null;
            if (error != null)
                return BadRequest(new ApiResponse<object> { Success = false, Message = error, Code = 0 });
            try
            {
                var data = await _service.GetFeeReconciliation(request);
                return Ok(new ApiResponse<FeeReconciliationData> { Success = true, Message = "Reconciliation completed.", Code = 1, Data = data });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object> { Success = false, Message = "An error occurred while checking the fee accounts.", Code = -1 });
            }
        }

        [HttpPost("GetFeeAuditTrail")]
        public async Task<IActionResult> GetFeeAuditTrail([FromBody] FeeAuditTrailRequest request)
        {
            var error = ValidatePeriod(request.SessionId, request.FromDate, request.ToDate);
            if (error != null)
                return BadRequest(new ApiResponse<object> { Success = false, Message = error, Code = 0 });
            try
            {
                var data = await _service.GetFeeAuditTrail(request);
                return Ok(new ApiResponse<List<FeeAuditTrailRow>> { Success = true, Message = "Audit trail fetched successfully.", Code = 1, Data = data });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object> { Success = false, Message = "An error occurred while fetching the fee audit trail.", Code = -1 });
            }
        }

        // one audit trail entry, table by table
        [HttpPost("GetFeeEventDetail")]
        public async Task<IActionResult> GetFeeEventDetail([FromBody] FeeEventDetailRequest request)
        {
            var error = request.SessionId <= 0 ? "Please select a session."
                : request.StudentId <= 0 ? "Please select a student."
                : request.FromTransId <= 0 || request.ToTransId < request.FromTransId ? "Please select an entry." : null;
            if (error != null)
                return BadRequest(new ApiResponse<object> { Success = false, Message = error, Code = 0 });
            try
            {
                var data = await _service.GetFeeEventDetail(request);
                return Ok(new ApiResponse<List<FeeEventTableRow>> { Success = true, Message = "Entry detail fetched successfully.", Code = 1, Data = data });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object> { Success = false, Message = "An error occurred while fetching the entry detail.", Code = -1 });
            }
        }

        private static string? ValidatePositionReport(FeePositionReportRequest request) =>
            ValidatePeriod(request.SessionId, request.FromDate, request.ToDate);

        private static string? ValidatePeriod(long sessionId, DateTime? fromDate, DateTime? toDate)
        {
            if (sessionId <= 0)
                return "Please select a session.";
            if (fromDate == null || toDate == null)
                return "Please select from date and to date.";
            return fromDate > toDate ? "From date cannot be greater than to date." : null;
        }
    }
}
