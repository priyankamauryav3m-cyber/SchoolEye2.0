using DomainModel.SchoolAdmin;
using System.Threading.Tasks;

namespace ApplicationInterface.SchoolAdmin
{
    // public registration page of a summer activity (tiny link ?key=)
    public interface ISummerActivityRegistration
    {
        // Code: 1 ok (Form set), -6 invalid link, -1 activity not found / not active, -2 registration closed
        Task<(int Code, SummerActivityFormInfo? Form)> GetFormAsync(string key);

        // validates every value against the activity's active fields and saves one row in OtherActivities
        Task<SummerActivityRegistrationResult> RegisterAsync(SummerActivityRegistrationRequest request);

        // payment review of a saved registration (PaymentKey: G|B|Session|OAId); null = invalid key / not found
        Task<SummerActivityPaymentInfo?> GetPaymentAsync(string key);

        // 1 ready (Gateways = PhonePe / Paytm configured for the school), 2 already paid (Receipt set),
        // -1 not found / invalid key, -3 no fee
        Task<(int Code, SummerActivityCheckoutInfo? Info)> InitiatePaymentAsync(string key);

        Task<(int Code, string? Key)> GetPaymentKeyAsync(SummerActivityPaymentLinkRequest request);

        Task<(int Code, SummerActivityGatewayStart? Start)> StartGatewayPaymentAsync(SummerActivityGatewayRequest request);

        Task<(int Code, SummerActivityGatewayResult? Result)> VerifyGatewayPaymentAsync(SummerActivityGatewayRequest request);

        Task<bool> HandleGatewayWebhookAsync(string gatewayName, string? authorization, string body);
    }
}
