using ApplicationInterface.PaymentGateway;
using Dapper;
using DomainModel.PaymentGateway;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using System.Data;

namespace Infrastructure.PaymentGateway
{
    public class PaymentGatewayProviderService : IPaymentGatewayProvider
    {
        private readonly string _connectionString;
        private readonly IEnumerable<IPaymentGatewayService> _gateways;

        public PaymentGatewayProviderService(IConfiguration configuration, IEnumerable<IPaymentGatewayService> gateways)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
                ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
            _gateways = gateways;
        }

        public async Task<List<PaymentGatewayOption>> ListForFeeAsync(PaymentGatewayFeeRequest request)
        {
            var list = new List<PaymentGatewayOption>();
            foreach (var row in await GetFeeGatewaysAsync(request))
            {
                var gateway = _gateways.FindByName(row.Gateway);
                if (gateway == null || list.Any(x => x.Gateway == gateway.GatewayName))
                    continue;

                if (await gateway.GetSettingsAsync(request.GroupCode, request.BranchCode, row.PGID) != null)
                    list.Add(new PaymentGatewayOption { Gateway = gateway.GatewayName, DisplayName = gateway.DisplayName });
            }
            return list;
        }

        public async Task<(IPaymentGatewayService Gateway, PaymentGatewaySettings Settings)?> FindForFeeAsync(PaymentGatewayFeeRequest request)
        {
            var gateway = _gateways.FindByName(request.Gateway);
            if (gateway == null)
                return null;

            foreach (var row in (await GetFeeGatewaysAsync(request)).Where(r => gateway.IsNamed(r.Gateway)))
            {
                var settings = await gateway.GetSettingsAsync(request.GroupCode, request.BranchCode, row.PGID);
                if (settings != null)
                    return (gateway, settings);
            }
            return null;
        }

        public async Task<(IPaymentGatewayService Gateway, PaymentGatewaySettings Settings)?> FindByNameAsync(string? gatewayName,
            string groupCode, string branchCode)
        {
            var gateway = _gateways.FindByName(gatewayName);
            if (gateway == null)
                return null;

            var settings = await gateway.GetSettingsAsync(groupCode, branchCode);
            return settings == null ? null : (gateway, settings);
        }

        private async Task<IEnumerable<PaymentGatewayForFee>> GetFeeGatewaysAsync(PaymentGatewayFeeRequest request)
        {
            if (string.IsNullOrWhiteSpace(request.GroupCode) || string.IsNullOrWhiteSpace(request.BranchCode)
                || string.IsNullOrWhiteSpace(request.FeeType))
                return Enumerable.Empty<PaymentGatewayForFee>();

            using var con = new SqlConnection(_connectionString);
            return await con.QueryAsync<PaymentGatewayForFee>("V3M_FIN_GetPaymentGatewayForFee",
                new
                {
                    GroupCode = request.GroupCode.Trim(),
                    BranchCode = request.BranchCode.Trim(),
                    FeeType = request.FeeType.Trim().ToUpperInvariant(),
                    request.SessionId,
                    request.StudentId
                },
                commandType: CommandType.StoredProcedure);
        }
    }
}
