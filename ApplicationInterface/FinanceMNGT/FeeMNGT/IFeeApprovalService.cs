using DomainModel.FinanceMNGT;
using MyApp.Common;
using System.Collections.Generic;
using System.Threading.Tasks;

namespace ApplicationInterface.FinanceMNGT.FeeMNGT
{
    public interface IFeeApprovalService
    {
        // null = go on and save now (approval is not needed, or the refund is already approved);
        // otherwise nothing must be saved and this response goes to the user
        Task<ApiResponse<object>?> SubmitIfRequired(FeeApprovalSubmitRequest request);

        // approve = the saved change is posted here, with the maker as the user
        Task<ApiResponse<object>> Decide(FeeApprovalDecideRequest request, int checkerId, string? checkerName);

        // approved advance refund: posts the voucher with the payment reference
        Task<ApiResponse<object>> PayAdvanceRefund(PayAdvanceRefundRequest request);

        // the approved refund was done with the parent's OTP
        Task CompleteRefund(long receiptId, string groupCode, string branchCode, string? message);

        Task<IEnumerable<FeeApprovalListItem>> GetList(FeeApprovalListRequest request, int userId);

        // approval on / off of the branch; Code -4 = no permission
        Task<ApiResponse<FeeApprovalSetting>> GetSetting(string groupCode, string branchCode, int userId);
        Task<ApiResponse<object>> SaveSetting(SaveFeeApprovalSettingRequest request, int userId, string? userName);
    }
}
