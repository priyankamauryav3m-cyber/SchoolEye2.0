using ApplicationInterface.FinanceMNGT.FeeMNGT;
using DomainModel.Admin;
using DomainModel.FinanceMNGT;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using MyApp.Common;
using static DomainModel.FinanceMNGT.FeeCollectionDuesNew;

namespace ServerWebAPI.FinanceManagement.Controllers.FinanceMNGT
{
    [ApiExplorerSettings(GroupName = "FinanceManagement")]
    [Authorize]
    [ServerWebAPI.Authorization.TokenUser] // group / branch / user name from the login token
    [ApiController]
    [Route("api/[controller]")]
    public class StudentFeeController : ControllerBase
    {
        private readonly IStudentFeeRepository _studentFeeRepository;
        private readonly IFeeApprovalService _approval;

        public StudentFeeController(IStudentFeeRepository studentFeeRepository, IFeeApprovalService approval)
        {
            _approval = approval;
            _studentFeeRepository = studentFeeRepository;
        }

        [HttpPost("GetStudentDetailsForFee")]
        public async Task<IActionResult> GetStudentDetailsForFee([FromBody] StudentDetailsForFeeRequest request)
        {
         
            try
            {
                if (request == null)
                {
                    return BadRequest(new ApiResponse<List<StudentDetailsForFee>>
                    {
                        Code = 0,
                        Message = "Invalid request.",   
                        Data = null
                    });
                }

                var response = await _studentFeeRepository.GetStudentDetailsForFeeAsync(request);

                if (response == null)

                    return NotFound(ApiResponse<string>.Fail("No student List  found"));
                return Ok(new ApiResponse<IEnumerable<StudentDetailsForFee>>
                {
                    Success = true,
                    Data = response
                });

            }
            catch (Exception ex)
            {

                return StatusCode(500, ApiResponse<string>.Fail($"An error occurred: {ex.Message}"));

            }
        }

        [HttpPost("GetStudentFeeCollectionDues")]
        public async Task<IActionResult> GetStudentDetailsForFeeCollection([FromBody] GetStudentFeeHeadDuesForAdjustmentRequest request)
        {

            try
            {
                if (request == null)
                {
                    return BadRequest(new ApiResponse<List<FeeCollectionDuesNew>>
                    {
                        Code = 0,
                        Message = "Invalid request.",
                        Data = null
                    });
                }
                var response = await _studentFeeRepository.GetStudentDetailsForFeeDue(request);
                if (response == null)
                    return NotFound(ApiResponse<string>.Fail("No  List  found"));
                return Ok(new ApiResponse<IEnumerable<FeeCollectionDuesNew>>
                {
                    Success = true,
                    Data = response
                });

            }
            catch (Exception ex)
            {

                return StatusCode(500, ApiResponse<string>.Fail($"An error occurred: {ex.Message}"));

            }
        }
        // partly paid months of a student with every fee head line (paid in full too) - Fee Collection month summary
        [HttpPost("GetStudentPartPaidMonths")]
        public async Task<IActionResult> GetStudentPartPaidMonths([FromBody] GetStudentFeeHeadDuesForAdjustmentRequest request)
        {
            try
            {
                if (request == null || request.StudentId <= 0)
                {
                    return BadRequest(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Invalid request."
                    });
                }

                var response = await _studentFeeRepository.GetStudentPartPaidMonths(request);
                return Ok(new ApiResponse<IEnumerable<StudentPartPaidMonthLine>>
                {
                    Success = true,
                    Data = response
                });
            }
            catch (Exception)
            {
                return StatusCode(500, ApiResponse<string>.Fail("Unable to load the partly paid months."));
            }
        }

        [global::ServerWebAPI.Authorization.ActivityLog("FEE_PAID", "Fee Paid", ActivityLogEntity.Student)]
        [HttpPost("AdjustStudentFeeCollection")]
        public async Task<IActionResult> AdjustStudentFeeHeadWiseData([FromBody] AdjustStudentFeeHeadWiseRequest request)
        {
            try
            {
                if (request == null)
                {
                    return BadRequest(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Invalid request."
                    });
                }

                // paying more than the due makes a negative balance on the receipt (due 20000, paid 40000 -> -20000)
                var overPayMessage = ValidateFeeCollectionAmounts(request);
                if (overPayMessage != null)
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = overPayMessage
                    });
                }

                var result = await _studentFeeRepository.AdjustStudentFeeHeadWise(request);

                if (result == null)
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Fee adjustment failed."
                    });
                }

                // nothing paid in cash: dues adjusted from advance, no receipt is made
                if (result.AdjustedFromAdvanceOnly)
                {
                    return Ok(new ApiResponse<AdjustStudentFeeHeadWiseResponse>
                    {
                        Success = true,
                        Message = "Fee adjusted from advance. No receipt is generated because no amount was paid.",
                        Data = result
                    });
                }

                if (string.IsNullOrWhiteSpace(result.StudentReceiptNo))
                {
                    return Ok(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Receipt could not be generated."
                    });
                }

                return Ok(new ApiResponse<AdjustStudentFeeHeadWiseResponse>
                {
                    Success = true,
                    Message = "Fee adjusted successfully.",
                    Data = result
                });
            }
            catch (InvalidOperationException ex)
            {
                // stopped by a check in the SP (already paid, advance changed ...): message is made for the user
                return Ok(new ApiResponse<object>
                {
                    Success = false,
                    Message = ex.Message
                });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(500, new ApiResponse<object>
                {
                    Success = false,
                    Message = "An error occurred while saving the fee. Please check the student's receipts before trying again."
                });
            }
        }

        // null = amounts are fine; otherwise the message for the user
        private static string? ValidateFeeCollectionAmounts(AdjustStudentFeeHeadWiseRequest request)
        {
            var details = request.FeeHeadDetails;
            if (details == null || details.Count == 0)
                return "No fee dues selected to collect.";

            if (request.PaidAmount < 0 || details.Any(d => d.PaidAmount < 0))
                return "Paying amount cannot be negative.";

            // each fee head row: paid now cannot be more than what is still due on it
            if (details.Any(d => d.PaidAmount > d.AdjustAmount))
                return "Paying amount cannot be more than the due amount.";

            // cash over what the fee heads take is allowed only as advance: the request must carry it as a
            // negative balance of at least that much (due 20000, paid 40000 -> Balance -20000)
            var extra = request.PaidAmount - details.Sum(d => d.PaidAmount);
            if (extra > 0 && request.Balance > -extra)
                return "Extra amount over the due must be kept as advance.";

            return null;
        }

        [HttpPost("GetStudentLedgerChallanMiniDetails")]
        public async Task<IActionResult> GetStudentLedgerChallanMiniDetails([FromBody] StudentLedgerChallanMiniDetailsRequest request)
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
                var data = await _studentFeeRepository.GetStudentLedgerChallanMiniDetails(request);
                if (data == null || !data.Any())
                {
                    return Ok(new ApiResponse<IEnumerable<StudentLedgerChallanMiniDetailsResponse>>
                    {
                        Success = true,
                        Message = "No records found.",
                        Code = 0,
                        Data = Enumerable.Empty<StudentLedgerChallanMiniDetailsResponse>()
                    });
                }
                return Ok(new ApiResponse<IEnumerable<StudentLedgerChallanMiniDetailsResponse>>
                {
                    Success = true,
                    Message = "Student details retrieved successfully.",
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
                    Message = "An error occurred while fetching the student details.",
                    Code = -1
                });
            }
        }
        [HttpPost("GetStudentChallan")]
        public async Task<IActionResult> GetStudentChallanDetails([FromBody] StudentChallanRequest request)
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
                var data = await _studentFeeRepository.GetStudentChallanDetails(request);

                if (data == null || !data.Any())
                {
                    return Ok(new ApiResponse<IEnumerable<StudentChallanResponse>>
                    {
                        Success = true,
                        Message = "No records found.",
                        Code = 0,
                        Data = Enumerable.Empty<StudentChallanResponse>()
                    });
                }

                return Ok(new ApiResponse<IEnumerable<StudentChallanResponse>>
                {
                    Success = true,
                    Message = "Student challan retrieved successfully.",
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
                    Message = "An error occurred while fetching the student challan.",
                    Code = -1
                });
            }
        }
        [HttpPost("GetStudentReceipts")]
        public async Task<IActionResult> GetStudentReceipts([FromBody] StudentReceiptsRequest request)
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
                var data = await _studentFeeRepository.GetStudentReceipts(request);
                if (data == null || !data.Any())
                {
                    return Ok(new ApiResponse<IEnumerable<StudentReceiptsResponse>>
                    {
                        Success = true,
                        Message = "No records found.",
                        Code = 0,
                        Data = Enumerable.Empty<StudentReceiptsResponse>()
                    });
                }
                return Ok(new ApiResponse<IEnumerable<StudentReceiptsResponse>>
                {
                    Success = true,
                    Message = "Student receipts retrieved successfully.",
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
                    Message = "An error occurred while fetching the student receipts.",
                    Code = -1
                });
            }
        }
        [HttpPost("GetStudentListForBalanceAdjustmentData")]
        public async Task<IActionResult> GetStudentListForBalanceAdjustment([FromBody] StudentListForBalanceAdjustmentRequest request)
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
                var data = await _studentFeeRepository.GetStudentListForBalanceAdjustment(request);

                if (data == null)
                {
                    return BadRequest(new ApiResponse<object>
                    {
                        Success = false,
                        Message = "Invalid TransType. Use Advance, Adjustment or Waive Off.",
                        Code = 0
                    });
                }

                if (!data.Any())
                {
                    return Ok(new ApiResponse<IEnumerable<StudentListForBalanceAdjustmentResponse>>
                    {
                        Success = true,
                        Message = "No records found.",
                        Code = 0,
                        Data = Enumerable.Empty<StudentListForBalanceAdjustmentResponse>()
                    });
                }

                return Ok(new ApiResponse<IEnumerable<StudentListForBalanceAdjustmentResponse>>
                {
                    Success = true,
                    Message = "Student list retrieved successfully.",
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
                    Message = "An error occurred while fetching the student list.",
                    Code = -1
                });
            }
        }

        // Adjust advance -> Apply. TransType ADVANCE / ADJUSTMENT: advance is adjusted against the selected
        // dues by V3M_FIN_UspAdjustAdvanceAmount; WAIVE OFF: the waive off amount by V3M_FIN_UspAdjustWaiveOffAmount.
        [HttpPost("AdjustAdvanceAmount")]
        public async Task<IActionResult> AdjustAdvanceAmount([FromBody] AdjustAdvanceAmountRequest request)
        {
            if (request == null)
                return BadRequest(new ApiResponse<object> { Success = false, Message = "Invalid request.", Code = 0 });

            if (string.IsNullOrWhiteSpace(request.GroupCode) || string.IsNullOrWhiteSpace(request.BranchCode) ||
                request.SessionId <= 0 || request.StudentId <= 0)
                return BadRequest(new ApiResponse<object> { Success = false, Message = "Student details are missing.", Code = 0 });

            var detInvoiceIds = (request.DetInvoiceIds ?? new()).Where(x => x > 0).Distinct().ToList();
            if (detInvoiceIds.Count == 0)
                return BadRequest(new ApiResponse<object> { Success = false, Message = "Please select the dues to adjust.", Code = 0 });

            if (request.AdvAmount <= 0)
                return BadRequest(new ApiResponse<object> { Success = false, Message = "Adjustment amount must be more than zero.", Code = 0 });

            var transType = (request.TransType ?? string.Empty).Trim().ToUpperInvariant();
            var isAdvance = transType == "ADVANCE" || transType == "ADJUSTMENT";
            var isWaiveOff = transType == "WAIVE OFF" || transType == "WAIVEOFF";
            if (!isAdvance && !isWaiveOff)
                return BadRequest(new ApiResponse<object> { Success = false, Message = "Invalid TransType. Use Advance, Adjustment or Waive Off.", Code = 0 });

            var label = isAdvance ? "advance" : "waive off";
            try
            {
                request.DetInvoiceIds = detInvoiceIds;
                AdjustAdvanceAmountResponse result;
                if (isAdvance)
                {
                    // ADVANCE / ADJUSTMENT -> V3M_FIN_UspAdjustAdvanceAmount
                    result = await _studentFeeRepository.AdjustAdvanceAmount(request);
                }
                else
                {
                    // WAIVE OFF -> V3M_FIN_UspAdjustWaiveOffAmount
                    result = await _studentFeeRepository.AdjustWaiveOffAmount(request);
                }

                return Ok(new ApiResponse<AdjustAdvanceAmountResponse>
                {
                    Success = true,
                    Message = isAdvance ? "Advance adjusted successfully." : "Waive off adjusted successfully.",
                    Code = 1,
                    Data = result
                });
            }
            catch (InvalidOperationException ex)
            {
                return Ok(new ApiResponse<object> { Success = false, Message = ex.Message, Code = 0 });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object>
                {
                    Success = false,
                    Message = $"An error occurred while adjusting the {label}.",
                    Code = -1
                });
            }
        }

        // ---------------- student advance: account, transfer, refund, reversal of an adjustment ----------------

        [HttpPost("GetStudentAdvanceAccount")]
        public async Task<IActionResult> GetStudentAdvanceAccount([FromBody] StudentAdvanceAccountRequest request)
        {
            request.StudentNo = request.StudentNo?.Trim();
            if (request.SessionId <= 0 || string.IsNullOrEmpty(request.StudentNo))
                return BadRequest(new ApiResponse<object> { Success = false, Message = "Please enter the student no.", Code = 0 });
            try
            {
                var data = await _studentFeeRepository.GetStudentAdvanceAccount(request);
                return Ok(new ApiResponse<StudentAdvanceAccount>
                {
                    Success = data != null,
                    Message = data != null ? "Student advance fetched successfully." : "Student was not found in this session.",
                    Code = data != null ? 1 : 0,
                    Data = data
                });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object> { Success = false, Message = "An error occurred while fetching the student advance.", Code = -1 });
            }
        }

        [HttpPost("SaveAdvanceTransaction")]
        public async Task<IActionResult> SaveAdvanceTransaction([FromBody] AdvanceTransactionRequest request)
        {
            request.TransType = request.TransType?.Trim().ToUpperInvariant();
            request.Reason = request.Reason?.Trim();
            request.PaymentRef = request.PaymentRef?.Trim();
            request.PayeeName = request.PayeeName?.Trim();

            var error = ValidateAdvanceTransaction(request);
            if (error != null)
                return BadRequest(new ApiResponse<object> { Success = false, Message = error, Code = 0 });
            try
            {
                // amount and invoice of the adjustment come from the ledger, not from the browser
                if (request.TransType == AdvanceTransType.Reversal && !await _studentFeeRepository.FillAdvanceAdjustment(request))
                    return Ok(new ApiResponse<object> { Success = false, Message = "Advance adjustment was not found.", Code = 0 });

                var (type, operation, documentId, summary, refIds) = request.TransType switch
                {
                    AdvanceTransType.Transfer => (FeeApproval.AdvanceTransfer, FeeApproval.AdvTransfer, request.StudentId,
                        $"Transfer advance {request.Amount:N2} to {{STUDENT}}", request.ToStudentId.ToString()),
                    AdvanceTransType.Refund => (FeeApproval.AdvanceRefund, FeeApproval.AdvRefund, request.StudentId,
                        $"Refund advance {request.Amount:N2} by {request.PaymentMode}{(string.IsNullOrEmpty(request.PayeeName) ? "" : $" to {request.PayeeName}")}", null),
                    _ => (FeeApproval.AdvanceReversal, FeeApproval.AdvReversal, request.InvoiceId ?? 0,
                        $"Reverse advance adjustment {request.Amount:N2} (ledger no. {request.SourceLedgerId}): the due opens again and the advance comes back", null)
                };

                var approval = await ServerWebAPI.Authorization.FeeApprovalExtensions.CheckAsync(_approval, HttpContext, type, operation, documentId,
                    summary, request.Reason, request, refIds, request.SessionId, request.Amount);
                if (approval != null)
                    return Ok(approval);

                var voucherNo = await _studentFeeRepository.PostAdvanceTransaction(request);
                return Ok(new ApiResponse<string>
                {
                    Success = true,
                    Message = $"Saved successfully. Voucher No: {voucherNo}",
                    Code = 1,
                    Data = voucherNo
                });
            }
            catch (InvalidOperationException ex)
            {
                return Ok(new ApiResponse<object> { Success = false, Message = ex.Message, Code = 0 });
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object> { Success = false, Message = "An error occurred while saving the advance entry.", Code = -1 });
            }
        }

        [HttpPost("PayAdvanceRefund")]
        public async Task<IActionResult> PayAdvanceRefund([FromBody] PayAdvanceRefundRequest request)
        {
            if (request.RequestId <= 0)
                return BadRequest(new ApiResponse<object> { Success = false, Message = "Please select a refund.", Code = 0 });
            request.PaymentRef = request.PaymentRef?.Trim();
            try
            {
                return Ok(await _approval.PayAdvanceRefund(request));
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                return StatusCode(StatusCodes.Status500InternalServerError, new ApiResponse<object> { Success = false, Message = "An error occurred while paying the refund. Please refresh and check the vouchers.", Code = -1 });
            }
        }

        private static string? ValidateAdvanceTransaction(AdvanceTransactionRequest request)
        {
            if (request.SessionId <= 0 || request.StudentId <= 0)
                return "Please select a student.";
            if (string.IsNullOrEmpty(request.Reason))
                return "Reason is required.";
            if (string.IsNullOrWhiteSpace(request.RequestKey))
                return "Request key is missing. Please open the page again.";
            // reserved for approved requests (FeeApprovalService)
            if (request.RequestKey.StartsWith("APPROVAL-", StringComparison.OrdinalIgnoreCase))
                return "Invalid request key.";

            switch (request.TransType)
            {
                case AdvanceTransType.Transfer:
                    if (request.ToStudentId is null or <= 0 || request.ToStudentId == request.StudentId)
                        return "Please select another student for the transfer.";
                    break;
                case AdvanceTransType.Refund:
                    if (string.IsNullOrWhiteSpace(request.PaymentMode))
                        return "Please select the payment mode.";
                    break;
                case AdvanceTransType.Reversal:
                    return request.SourceLedgerId is null or <= 0 ? "Please select the adjustment to reverse." : null;
                default:
                    return "Invalid transaction type.";
            }

            if (request.Amount <= 0 || decimal.Round(request.Amount, 2) != request.Amount)
                return "Please enter a valid amount.";
            return null;
        }

        [HttpPost("GetStudentFeeHeadRemovePaidAmount")]
        public async Task<IActionResult> GetStudentFeeHeadRemovePaidAmount([FromBody] StudentFeeHeadRemovePaidAmountRequest request)
        {
            if (request == null || string.IsNullOrWhiteSpace(request.GroupCode) || string.IsNullOrWhiteSpace(request.BranchCode) ||
                request.SessionId <= 0 || request.StudentId <= 0)
            {
                return BadRequest(new ApiResponse<object>
                {
                    Success = false,
                    Message = "Group, branch, session and student are required.",
                    Code = 0
                });
            }

            try
            {
                var data = await _studentFeeRepository.GetStudentFeeHeadRemovePaidAmount(request);
                if (data == null || !data.Any())
                {
                    return Ok(new ApiResponse<IEnumerable<StudentFeeHeadRemovePaidAmountResponse>>
                    {
                        Success = true,
                        Message = "No records found.",
                        Code = 0,
                        Data = Enumerable.Empty<StudentFeeHeadRemovePaidAmountResponse>()
                    });
                }

                return Ok(new ApiResponse<IEnumerable<StudentFeeHeadRemovePaidAmountResponse>>
                {
                    Success = true,
                    Message = "Student fee head paid details retrieved successfully.",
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
                    Message = "An error occurred while fetching the student fee head paid details.",
                    Code = -1
                });
            }
        }
    }
}
