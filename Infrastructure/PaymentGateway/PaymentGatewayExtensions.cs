using ApplicationInterface.PaymentGateway;
using DomainModel.PaymentGateway;

namespace Infrastructure.PaymentGateway
{
    public static class PaymentGatewayExtensions
    {
        public static async Task<(IPaymentGatewayService Gateway, PaymentGatewaySettings Settings)?> FindForBranchAsync(
            this IEnumerable<IPaymentGatewayService> gateways, string groupCode, string branchCode)
        {
            foreach (var gateway in gateways)
            {
                var settings = await gateway.GetSettingsAsync(groupCode, branchCode);
                if (settings != null)
                    return (gateway, settings);
            }
            return null;
        }

        public static IPaymentGatewayService? FindByName(this IEnumerable<IPaymentGatewayService> gateways, string? gatewayName) =>
            gateways.FirstOrDefault(g => string.Equals(g.GatewayName, gatewayName, StringComparison.OrdinalIgnoreCase));

        public static bool IsAmountMatched(this PaymentOrderStatus status, decimal orderAmount) =>
            Math.Round(status.Amount, 2) == Math.Round(orderAmount, 2);
    }
}
