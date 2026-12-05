using DomainModel.SchoolAdmin;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;

namespace ApplicationInterface.SchoolAdmin
{
    public interface IOnlineTransSummerActivity
    {
        // V3M_FIN_GetPaymentGatewayList: gateway names of a group / branch
        Task<IEnumerable<string>> GetPaymentGatewaysAsync(PaymentGatewaySearch search);

        // V3M_FIN_GetOnlineTransForSummerActivity
        Task<IEnumerable<OnlineTransSummerActivityRow>> SearchAsync(OnlineTransSummerActivitySearch search);

        // gateway status of the selected orders, saved in one go (TVP dbo.FIN_SummerActivityVerifyType)
        Task<OnlineTransVerifyResult> VerifyAsync(OnlineTransVerifyRequest request, CancellationToken ct = default);

        // settlements (UTR) of every gateway of the branch with IsSettlementProcess on, day after the last settled date .. yesterday
        Task<OnlineTransSettleResult> SettleAsync(PaymentGatewaySearch request, CancellationToken ct = default);

        // V3M_FIN_GetOnlineTrans @CallFor = 'Print' (all gateways of the branch when none is selected)
        Task<List<OnlineTransPrintRow>> GetPrintAsync(OnlineTransSummerActivitySearch search);
    }
}
