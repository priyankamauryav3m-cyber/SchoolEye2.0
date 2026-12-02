using DomainModel.OnlinePayment;
using System.Threading.Tasks;

namespace ApplicationInterface.OnlinePayment
{
    public interface IOptionalFeePayment
    {
        Task<OptionalFeeLinkResult?> GetLoginLinkAsync(OptionalFeeLinkRequest request);

        Task<OptionalFeeSchoolInfo?> GetSchoolAsync(string? schoolKey);

        Task<(int Code, OptionalFeeLoginResult? Result)> LoginAsync(OptionalFeeLoginRequest request);

        Task<(int Code, OptionalFeeInfo? Info)> GetOptionalFeesAsync(string? key);

        Task<(int Code, OptionalFeeGatewayStart? Start)> StartPaymentAsync(OptionalFeePayRequest request);

        Task<(int Code, OptionalFeeVerifyResult? Result)> VerifyPaymentAsync(OptionalFeeVerifyRequest request);

        Task<bool> HandleGatewayWebhookAsync(string gatewayName, string? authorization, string body);
    }
}
