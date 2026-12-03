using DomainModel.Admin;
using ApplicationInterface.FinanceMNGT.FeeMNGT;
using ApplicationInterface.GenerateFile;
using DomainModel.FinanceMNGT;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.AspNetCore.Mvc;
using MyApp.Common;

namespace ServerWebAPI.FinanceManagement.Controllers.FinanceMNGT
{
    [ApiExplorerSettings(GroupName = "FinanceManagement")]
    [Authorize]
    [Route("api/[controller]")]
    [ApiController]
    [ServerWebAPI.Authorization.ReportHeader] // PDF / Excel header from V3M_MstReportHeader
    public class StudentFeeInvoiceController : ControllerBase
    {
        private readonly IStudentInvoiceRepository _service;
        private readonly IPrintStudentRec _generateFile;

        public StudentFeeInvoiceController(IStudentInvoiceRepository service, IPrintStudentRec printStudentRec)
        {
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
                        Message = "Challan Generated Successfully",
                        Code = 1
                    });
                }
                else
                {
                    return Ok(new ApiResponse<string>
                    {
                        Success = false,
                        Message = "Challan Generation Failed"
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
                int result = await _service.CancelGeneratedStudentChallan(request);

                if (result  >0)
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
                    Message = "Challan could not be cancelled.",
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

    }
}
