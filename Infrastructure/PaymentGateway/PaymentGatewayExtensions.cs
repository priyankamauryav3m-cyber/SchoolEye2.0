using ApplicationInterface.PaymentGateway;
using DomainModel.PaymentGateway;

namespace Infrastructure.PaymentGateway
{
    public static class PaymentGatewayExtensions
    {
        public static async Task<(IPaymentGatewayService Gateway, PaymentGatewaySettings Settings)?> FindForBranchAsync(this IEnumerable<IPaymentGatewayService> gateways, string groupCode, string branchCode)
        {
            foreach (IPaymentGatewayService gateway in gateways)
            {
                PaymentGatewaySettings? settings = await gateway.GetSettingsAsync(groupCode, branchCode);
                if (settings != null)
                {
                    return (gateway, settings);
                }
            }
            return null;
        }

        public static IPaymentGatewayService? FindByName(this IEnumerable<IPaymentGatewayService> gateways, string? gatewayName)
        {
            foreach (IPaymentGatewayService gateway in gateways)
            {
                if (gateway.IsNamed(gatewayName))
                {
                    return gateway;
                }
            }
            return null;
        }

        public static bool IsAmountMatched(this PaymentOrderStatus status, decimal orderAmount)
        {
            decimal paidAmount = Math.Round(status.Amount, 2);
            decimal expectedAmount = Math.Round(orderAmount, 2);
            return paidAmount == expectedAmount;
        }
    }
}
