using ApplicationInterface.FinanceMNGT.FeeMNGT;
using DomainModel.FinanceMNGT;
using Microsoft.Data.SqlClient;
using MyApp.Common;
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using System.Threading.Tasks;

namespace Infrastructure.FinanceMNGT.FeeMNGT
{
    // Fee changes that need a second user: the request is stored, and posted with the existing
    // invoice / receipt repositories only when an approver accepts it.
    public class FeeApprovalService : IFeeApprovalService
    {
        private readonly IFeeApprovalRepository _repository;
        private readonly IStudentInvoiceRepository _invoices;
        private readonly IStudentFeeReceiptRepository _receipts;
        private readonly IStudentFeeRepository _fees;

        public FeeApprovalService(IFeeApprovalRepository repository, IStudentInvoiceRepository invoices, IStudentFeeReceiptRepository receipts,
            IStudentFeeRepository fees)
        {
            _fees = fees;
            _repository = repository;
            _invoices = invoices;
            _receipts = receipts;
        }

        public async Task<ApiResponse<object>?> SubmitIfRequired(FeeApprovalSubmitRequest request)
        {
            var result = await _repository.Submit(request);
            var message = result switch
            {
                0 or 3 => null,
                1 when request.Operation == FeeApproval.Refund =>
                    "Refund sent for approval. After it is approved, open Cancel again and send the OTP to the parent.",
                1 when request.Operation == FeeApproval.AdvRefund =>
                    "Refund sent for approval. After it is approved, open the student's advance again and press Pay.",
                1 => "Sent for approval. The change will be saved after another user approves it.",
                2 => "A request for this is already waiting for approval.",
                -1 when request.RequestType == FeeApproval.ChallanReopen => "Only a cancelled invoice can be reopened.",
                -1 when request.DocumentId == 0 || request.Operation is FeeApproval.AdvTransfer or FeeApproval.AdvRefund => "Student was not found.",
                -1 => !request.RequestType.StartsWith("RECEIPT") ? "Invoice was not found or is already cancelled." : "Receipt is invalid or already cancelled.",
                -3 => "Student does not have this much advance.",
                -2 => "Approver role is not set for this branch. Please contact the administrator.",
                _ => "Request could not be sent for approval."
            };
            return message == null
                ? null
                : new ApiResponse<object> { Success = false, Message = message, Code = FeeApproval.SentCode };
        }

        public async Task<ApiResponse<object>> Decide(FeeApprovalDecideRequest request, int checkerId, string? checkerName)
        {
            var (result, claim) = await _repository.Decide(request, checkerId, checkerName);
            if (result != 1 || claim == null)
            {
                return new ApiResponse<object>
                {
                    Success = result is 2 or 3,
                    Code = result,
                    Message = result switch
                    {
                        2 => "Request rejected.",
                        3 => "Refund approved. The cashier can now complete it: receipt refund with the parent's OTP, advance refund with Pay.",
                        -1 => "Request was not found.",
                        -2 => "Request is already decided. Please refresh the list.",
                        -3 => "You cannot approve or reject your own request. Another user must do it.",
                        -4 => "You do not have permission to approve fee requests.",
                        -5 => "Document or advance was changed after the request was sent, so the request is closed. Please send it again if needed.",
                        _ => "Request could not be processed."
                    }
                };
            }

            var posted = await PostAndComplete(claim, () => Post(claim));
            return new ApiResponse<object>
            {
                Success = posted.Success,
                Code = posted.Success ? 1 : 0,
                Message = posted.Success ? $"Approved. {posted.Message}" : $"Approved, but the change was not saved: {posted.Message}"
            };
        }

        public async Task<ApiResponse<object>> PayAdvanceRefund(PayAdvanceRefundRequest request)
        {
            var (result, claim) = await _repository.ClaimRefund(request);
            if (result != 1 || claim == null)
            {
                return new ApiResponse<object>
                {
                    Success = false,
                    Code = result,
                    Message = result == -2
                        ? "Payment reference (UTR / cheque no.) is required."
                        : "This refund is not approved, or it is already paid. Please refresh."
                };
            }

            var posted = await PostAndComplete(claim, async () =>
            {
                var refund = Read<AdvanceTransactionRequest>(claim);
                refund.PaymentRef = request.PaymentRef;
                refund.CreatedBy = request.CreatedBy; // the user who pays
                return (true, $"Refund paid. Voucher No: {await PostAdvance(claim, refund)}");
            });
            return new ApiResponse<object> { Success = posted.Success, Code = posted.Success ? 1 : 0, Message = posted.Message };
        }

        // the approval id is the request key, so one approval can never make two vouchers
        private Task<string> PostAdvance(FeeApprovalClaim claim, AdvanceTransactionRequest request)
        {
            request.RequestKey = $"APPROVAL-{claim.RequestId}";
            return _fees.PostAdvanceTransaction(request);
        }

        private async Task<(bool Success, string Message)> PostAndComplete(FeeApprovalClaim claim, Func<Task<(bool Success, string Message)>> post)
        {
            (bool Success, string Message) posted;
            try
            {
                posted = await post();
            }
            catch (InvalidOperationException ex) when (ex.InnerException is SqlException)
            {
                posted = (false, ex.Message); // rule of the SP, written for the user
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                posted = (false, "An error occurred while saving the change. Please check the document before sending it again.");
            }

            try
            {
                await _repository.Complete(claim.RequestId, claim.GroupCode, claim.BranchCode, posted.Success, posted.Message);
            }
            catch (Exception ex)
            {
                // the change itself is already saved / refused; the row stays PROCESSING and cannot be posted twice
                Console.WriteLine($"Exception: {ex.Message}");
                posted.Message += " (The request status could not be updated.)";
            }
            return posted;
        }

        private async Task<(bool Success, string Message)> Post(FeeApprovalClaim claim)
        {
            switch (claim.Operation)
            {
                case FeeApproval.AddHead:
                    return await _invoices.AddFeeHeadToStudentChallanData(Read<FeeHeadToStudentChallan>(claim)) switch
                    {
                        1 => (true, "Fee head added to the invoice."),
                        -3 => (false, "Transport fee is not configured for the student's distance."),
                        -11 => (false, "Concession amount cannot be more than the fee head amount."),
                        _ => (false, "Fee head could not be added.")
                    };

                case FeeApproval.RemoveHead:
                    return await _invoices.RemoveFeeHeadToStudentChallanData(Read<FeeHeadToStudentChallan>(claim)) switch
                    {
                        1 => (true, "Fee head removed from the invoice."),
                        -2 => (false, "This fee head is already paid."),
                        _ => (false, "Fee head could not be removed.")
                    };

                case FeeApproval.DueDate:
                    return await _invoices.StudentUpdateChallanDueDate(Read<ChallanDueDateModal>(claim)) == 1
                        ? (true, "Due date updated.")
                        : (false, "Due date could not be updated.");

                case FeeApproval.ApplyConcession:
                    var concession = await _invoices.ApplyStudentConcessionOnChallanData(Read<ApplyStudentConcessionOnChallanRequest>(claim));
                    return concession.ResultValue == 10
                        ? (true, "Concession applied.")
                        : (false, string.IsNullOrWhiteSpace(concession.ResultMessage) ? "Concession could not be applied." : concession.ResultMessage);

                case FeeApproval.RemoveConcession:
                    return await _invoices.RemoveStudentConcessionFromInvoice(Read<RemoveStudentConcessionFromInvoiceRequest>(claim)) switch
                    {
                        2 => (true, "Concession removed."),
                        1 => (false, "This invoice has no concession to remove."),
                        _ => (false, "Concession could not be removed.")
                    };

                case FeeApproval.Cancel when claim.RequestType == FeeApproval.ChallanCancel:
                    return await _invoices.CancelGeneratedStudentChallan(Read<CancelGeneratedStudentChallanRequest>(claim)) switch
                    {
                        0 => (true, "Invoice cancelled."),
                        -2 => (false, "This invoice is for a bounced cheque and cannot be cancelled."),
                        -4 => (false, "Invoice is already cancelled."),
                        -5 => (false, "Another fee entry was being saved for this student. Please send the request again."),
                        _ => (false, "Invoice could not be cancelled.")
                    };

                case FeeApproval.Cancel when claim.RequestType == FeeApproval.ReceiptCancel:
                    return (await _receipts.CancelStudentReceipt(Read<CancelStudentReceiptRequest>(claim))).Result switch
                    {
                        1 => (true, "Receipt cancelled."),
                        -1 => (false, "Receipt is invalid or already cancelled."),
                        CancelStudentReceiptResponse.SelectDues => (false, SelectDuesAgain),
                        _ => (false, "Receipt could not be cancelled.")
                    };

                case FeeApproval.ChequeBounce:
                    return await _receipts.GenerateReceiptChqBounceChallan(Read<ReceiptChqBounceRequest>(claim)) switch
                    {
                        1 => (true, "Receipt cancelled."),
                        -2 => (false, "Receipt is invalid or already cancelled."),
                        -22 => (false, "Cheque bounce is already generated for this receipt."),
                        _ => (false, "Receipt could not be cancelled.")
                    };

                case FeeApproval.Edit:
                    var edited = await _receipts.EditStudentReceipt(Read<EditStudentReceiptRequest>(claim));
                    return edited.Result switch
                    {
                        1 => (true, $"Receipt {edited.NewReceiptNo} edited."),
                        2 => (true, "Receipt payment details updated."),
                        3 => (true, "Receipt cancelled. No fee head was left in it."),
                        -1 => (false, "Receipt is invalid or already cancelled."),
                        CancelStudentReceiptResponse.SelectDues => (false, SelectDuesAgain),
                        -5 => (false, "Paid amount cannot be more than the due amount of a fee head."),
                        _ => (false, "Receipt could not be edited.")
                    };

                case FeeApproval.Reopen:
                    await _invoices.ReopenStudentChallan(Read<ReopenStudentChallanRequest>(claim));
                    return (true, "Invoice reopened.");

                case FeeApproval.AdvTransfer:
                    return (true, $"Advance transferred. Voucher No: {await PostAdvance(claim, Read<AdvanceTransactionRequest>(claim))}");

                case FeeApproval.AdvReversal:
                    return (true, $"Advance adjustment reversed. Voucher No: {await PostAdvance(claim, Read<AdvanceTransactionRequest>(claim))}");

                default:
                    return (false, "Unknown request.");
            }
        }

        private const string SelectDuesAgain =
            "The amount of this receipt is not available any more: no matching fee head or advance was found to take it back from. Please send the request again and select the paid fee heads.";

        private static T Read<T>(FeeApprovalClaim claim) =>
            JsonSerializer.Deserialize<T>(claim.PayloadJson) ?? throw new InvalidOperationException("Approval payload is empty.");

        public Task CompleteRefund(long receiptId, string groupCode, string branchCode, string? message) =>
            _repository.CompleteRefund(receiptId, groupCode, branchCode, message);

        public Task<IEnumerable<FeeApprovalListItem>> GetList(FeeApprovalListRequest request, int userId) =>
            _repository.GetList(request, userId);

        public async Task<ApiResponse<FeeApprovalSetting>> GetSetting(string groupCode, string branchCode, int userId)
        {
            var setting = await _repository.GetSetting(groupCode, branchCode, userId);
            return setting.CanView
                ? new ApiResponse<FeeApprovalSetting> { Success = true, Code = 1, Message = "Setting fetched successfully.", Data = setting }
                : new ApiResponse<FeeApprovalSetting> { Success = false, Code = -4, Message = "You do not have permission to view the fee approval setting." };
        }

        public async Task<ApiResponse<object>> SaveSetting(SaveFeeApprovalSettingRequest request, int userId, string? userName)
        {
            var types = FeeApproval.Types.Where(x => request.RequestType == null || x.Code == request.RequestType).ToList();
            if (types.Count == 0)
                return new ApiResponse<object> { Success = false, Code = 0, Message = "Invalid request type." };

            var result = await _repository.SaveSetting(request.GroupCode ?? string.Empty, request.BranchCode ?? string.Empty,
                userId, userName, string.Join(",", types.Select(x => x.Code)), request.IsOn);
            if (result != 1)
            {
                return new ApiResponse<object>
                {
                    Success = false,
                    Code = result,
                    Message = result == -4 ? "You do not have permission to change the fee approval setting." : "Setting could not be saved."
                };
            }

            var name = request.RequestType == null ? "Fee approval" : $"{types[0].Name} approval";
            return new ApiResponse<object> { Success = true, Code = 1, Message = $"{name} is {(request.IsOn ? "ON" : "OFF")} now." };
        }
    }
}
