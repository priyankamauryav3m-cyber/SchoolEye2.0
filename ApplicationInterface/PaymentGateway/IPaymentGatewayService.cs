using DomainModel.PaymentGateway;
using System;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;

namespace ApplicationInterface.PaymentGateway
{
    public interface IPaymentGatewayService
    {
        string GatewayName { get; }

        string DisplayName { get; }

        bool IsNamed(string? gatewayName);

        Task<PaymentGatewaySettings?> GetSettingsAsync(string groupCode, string branchCode, int pgid = 0);

        Task<PaymentOrderResult> CreateOrderAsync(PaymentGatewaySettings settings, string merchantOrderId, decimal amount,
            string redirectUrl, CancellationToken ct = default);

        Task<PaymentOrderStatus?> GetOrderStatusAsync(PaymentGatewaySettings settings, string merchantOrderId, CancellationToken ct = default);

        string? ReadWebhookOrderId(string body);

        bool IsValidWebhook(PaymentGatewaySettings settings, string? authorization, string body);

        bool CanSettle { get; }

        Task<PaymentSettlementResult> GetSettlementsAsync(PaymentGatewaySettings settings, DateTime transactionDate, CancellationToken ct = default);
    }
}
