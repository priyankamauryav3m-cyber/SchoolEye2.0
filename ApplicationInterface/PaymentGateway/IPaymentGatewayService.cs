using DomainModel.PaymentGateway;
using System.Threading;
using System.Threading.Tasks;

namespace ApplicationInterface.PaymentGateway
{
    public interface IPaymentGatewayService
    {
        string GatewayName { get; }

        Task<PaymentGatewaySettings?> GetSettingsAsync(string groupCode, string branchCode);

        Task<PaymentOrderResult> CreateOrderAsync(PaymentGatewaySettings settings, string merchantOrderId, decimal amount,
            string redirectUrl, CancellationToken ct = default);

        Task<PaymentOrderStatus?> GetOrderStatusAsync(PaymentGatewaySettings settings, string merchantOrderId, CancellationToken ct = default);

        string? ReadWebhookOrderId(string body);

        bool IsValidWebhook(PaymentGatewaySettings settings, string? authorization, string body);
    }
}
