using DomainModel.PaymentGateway;
using System.Threading;
using System.Threading.Tasks;

namespace ApplicationInterface.PaymentGateway
{
    // PhonePe Standard Checkout v2 (token -> pay -> order status, webhook check)
    public interface IPhonePeService
    {
        // credentials of the branch; null = PhonePe is not set up for the branch
        Task<PhonePeGatewaySettings?> GetSettingsAsync(string groupCode, string branchCode);

        // creates the PhonePe order; RedirectUrl = PhonePe pay page
        Task<PhonePeCreateOrderResult> CreateOrderAsync(PhonePeGatewaySettings settings, string merchantOrderId, decimal amount,
            string redirectUrl, CancellationToken ct = default);

        // status of the order from PhonePe (server to server); null = PhonePe could not be reached
        Task<PhonePeOrderStatus?> GetOrderStatusAsync(PhonePeGatewaySettings settings, string merchantOrderId, CancellationToken ct = default);

        // webhook Authorization header = SHA256("username:password")
        bool IsValidWebhook(PhonePeGatewaySettings settings, string? authorization);
    }
}
