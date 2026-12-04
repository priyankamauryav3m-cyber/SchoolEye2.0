using DomainModel.PaymentGateway;
using System.Collections.Generic;
using System.Threading.Tasks;

namespace ApplicationInterface.PaymentGateway
{
    public interface IPaymentGatewayProvider
    {
        Task<List<PaymentGatewayOption>> ListForFeeAsync(PaymentGatewayFeeRequest request);

        Task<(IPaymentGatewayService Gateway, PaymentGatewaySettings Settings)?> FindForFeeAsync(PaymentGatewayFeeRequest request);

        Task<(IPaymentGatewayService Gateway, PaymentGatewaySettings Settings)?> FindByNameAsync(string? gatewayName, string groupCode, string branchCode);
    }
}
