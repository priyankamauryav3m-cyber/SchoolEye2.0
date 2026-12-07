using ApplicationInterface.PaymentGateway;
using Dapper;
using DomainModel.PaymentGateway;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using System.Data;

namespace Infrastructure.PaymentGateway
{
    public class PaymentGatewayProviderService : IPaymentGatewayProvider
    {
        private const string FeeGatewayProcedure = "V3M_FIN_GetPaymentGatewayForFee";

        private readonly string _connectionString;
        private readonly IEnumerable<IPaymentGatewayService> _gateways;
        private readonly ILogger<PaymentGatewayProviderService> _logger;

        public PaymentGatewayProviderService(IConfiguration configuration, IEnumerable<IPaymentGatewayService> gateways, ILogger<PaymentGatewayProviderService> logger)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
                ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
            _gateways = gateways;
            _logger = logger;
        }

        public async Task<List<PaymentGatewayOption>> ListForFeeAsync(PaymentGatewayFeeRequest request)
        {
            try
            {
                List<PaymentGatewayOption> options = new List<PaymentGatewayOption>();
                HashSet<string> addedGateways = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

                IEnumerable<PaymentGatewayForFee> rows = await GetFeeGatewaysAsync(request);
                foreach (PaymentGatewayForFee row in rows)
                {
                    IPaymentGatewayService? gateway = _gateways.FindByName(row.Gateway);
                    if (gateway == null || addedGateways.Contains(gateway.GatewayName))
                    {
                        continue;
                    }

                    PaymentGatewaySettings? settings = await gateway.GetSettingsAsync(request.GroupCode, request.BranchCode, row.PGID);
                    if (settings == null)
                    {
                        continue;
                    }

                    PaymentGatewayOption option = new PaymentGatewayOption();
                    option.Gateway = gateway.GatewayName;
                    option.DisplayName = gateway.DisplayName;
                    options.Add(option);
                    addedGateways.Add(gateway.GatewayName);
                }
                return options;
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Payment gateways for fee {FeeType} could not be read", request.FeeType);
                throw;
            }
        }

        public async Task<(IPaymentGatewayService Gateway, PaymentGatewaySettings Settings)?> FindForFeeAsync(PaymentGatewayFeeRequest request)
        {
            try
            {
                IPaymentGatewayService? gateway = _gateways.FindByName(request.Gateway);
                if (gateway == null)
                {
                    return null;
                }

                IEnumerable<PaymentGatewayForFee> rows = await GetFeeGatewaysAsync(request);
                foreach (PaymentGatewayForFee row in rows)
                {
                    if (!gateway.IsNamed(row.Gateway))
                    {
                        continue;
                    }

                    PaymentGatewaySettings? settings = await gateway.GetSettingsAsync(request.GroupCode, request.BranchCode, row.PGID);
                    if (settings != null)
                    {
                        return (gateway, settings);
                    }
                }
                return null;
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Payment gateway {Gateway} for fee {FeeType} could not be read", request.Gateway, request.FeeType);
                throw;
            }
        }

        public async Task<(IPaymentGatewayService Gateway, PaymentGatewaySettings Settings)?> FindByNameAsync(string? gatewayName, string groupCode, string branchCode)
        {
            try
            {
                IPaymentGatewayService? gateway = _gateways.FindByName(gatewayName);
                if (gateway == null)
                {
                    return null;
                }

                PaymentGatewaySettings? settings = await gateway.GetSettingsAsync(groupCode, branchCode);
                if (settings == null)
                {
                    return null;
                }
                return (gateway, settings);
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Payment gateway {Gateway} could not be read", gatewayName);
                throw;
            }
        }

        private async Task<IEnumerable<PaymentGatewayForFee>> GetFeeGatewaysAsync(PaymentGatewayFeeRequest request)
        {
            if (string.IsNullOrWhiteSpace(request.GroupCode) || string.IsNullOrWhiteSpace(request.BranchCode) || string.IsNullOrWhiteSpace(request.FeeType))
            {
                return new List<PaymentGatewayForFee>();
            }

            using var con = new SqlConnection(_connectionString);
            var param = new DynamicParameters();
            param.Add("@GroupCode", request.GroupCode.Trim());
            param.Add("@BranchCode", request.BranchCode.Trim());
            param.Add("@FeeType", request.FeeType.Trim().ToUpperInvariant());
            param.Add("@SessionId", request.SessionId);
            param.Add("@StudentId", request.StudentId);

            return await con.QueryAsync<PaymentGatewayForFee>(
                FeeGatewayProcedure,
                param,
                commandType: CommandType.StoredProcedure);
        }
    }
}
