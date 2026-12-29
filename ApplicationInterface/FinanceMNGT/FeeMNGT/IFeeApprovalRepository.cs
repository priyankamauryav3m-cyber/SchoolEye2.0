using DomainModel.FinanceMNGT;
using System.Collections.Generic;
using System.Threading.Tasks;

namespace ApplicationInterface.FinanceMNGT.FeeMNGT
{
    public interface IFeeApprovalRepository
    {
        // see @Result of V3M_FIN_UspSubmitApprovalRequest
        Task<int> Submit(FeeApprovalSubmitRequest request);

        // see @Result of V3M_FIN_UspDecideApprovalRequest; Claim is set only for Result 1
        Task<(int Result, FeeApprovalClaim? Claim)> Decide(FeeApprovalDecideRequest request, int checkerId, string? checkerName);

        // approved advance refund -> being paid, only once. 1 = claimed, -1 not found / not approved, -2 payment reference missing
        Task<(int Result, FeeApprovalClaim? Claim)> ClaimRefund(PayAdvanceRefundRequest request);

        Task Complete(long requestId, string groupCode, string branchCode, bool success, string? message);

        Task CompleteRefund(long receiptId, string groupCode, string branchCode, string? message);

        Task<IEnumerable<FeeApprovalListItem>> GetList(FeeApprovalListRequest request, int userId);

        Task<FeeApprovalSetting> GetSetting(string groupCode, string branchCode, int userId);

        // 1 = saved, -4 = the user's role cannot modify this page
        Task<int> SaveSetting(string groupCode, string branchCode, int userId, string? userName, string requestTypes, bool isOn);
    }
}
