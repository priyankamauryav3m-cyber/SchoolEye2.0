using ApplicationInterface.PaymentGateway;
using Dapper;
using DomainModel.PaymentGateway;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using System.Data;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Infrastructure.PaymentGateway
{
    public abstract class PaymentGatewayServiceBase : IPaymentGatewayService
    {
        private const string SettingsProcedure = "Usp_GetPaymentGatewaySettings";
        private const string ConfigSection = "PaymentGateway";
        private const int MinTimeoutSeconds = 5;
        private const int MaxTimeoutSeconds = 120;

        protected static readonly JsonSerializerOptions Json = new JsonSerializerOptions
        {
            PropertyNameCaseInsensitive = true,
            DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull
        };

        protected readonly IHttpClientFactory HttpClientFactory;
        protected readonly ILogger Logger;
        private readonly IConfiguration _configuration;
        private readonly string _connectionString;
        private PaymentGatewayOptions? _options;

        protected PaymentGatewayServiceBase(IConfiguration configuration, IHttpClientFactory httpClientFactory, ILogger logger)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
                ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
            _configuration = configuration;
            HttpClientFactory = httpClientFactory;
            Logger = logger;
        }

        public abstract string GatewayName { get; }

        public abstract string DisplayName { get; }

        public virtual bool CanSettle
        {
            get { return false; }
        }

        protected PaymentGatewayOptions Options
        {
            get
            {
                if (_options == null)
                {
                    _options = ReadOptions(_configuration, GatewayName);
                }
                return _options;
            }
        }

        protected abstract Task<PaymentOrderResult> CreateOrderCoreAsync(PaymentGatewaySettings settings, string merchantOrderId, long paise, string redirectUrl, CancellationToken ct);

        protected abstract Task<PaymentOrderStatus?> GetOrderStatusCoreAsync(PaymentGatewaySettings settings, string merchantOrderId, CancellationToken ct);

        protected abstract bool IsValidWebhookCore(PaymentGatewaySettings settings, string? authorization, string body);

        public abstract string? ReadWebhookOrderId(string body);

        protected virtual Task<PaymentSettlementResult> GetSettlementsCoreAsync(PaymentGatewaySettings settings, DateTime transactionDate, CancellationToken ct)
        {
            PaymentSettlementResult result = PaymentSettlementResult.Fail("Settlement is not supported for this gateway.");
            return Task.FromResult(result);
        }

        public static PaymentGatewayOptions ReadOptions(IConfiguration configuration, string gatewayName)
        {
            string sectionName = ConfigSection + ":" + gatewayName;
            PaymentGatewayOptions? options = configuration.GetSection(sectionName).Get<PaymentGatewayOptions>();
            if (options == null)
            {
                options = new PaymentGatewayOptions();
            }
            return options;
        }

        public virtual bool IsNamed(string? gatewayName)
        {
            if (string.IsNullOrWhiteSpace(gatewayName))
            {
                return false;
            }
            return string.Equals(GatewayName, gatewayName.Trim(), StringComparison.OrdinalIgnoreCase);
        }

        public async Task<PaymentGatewaySettings?> GetSettingsAsync(string groupCode, string branchCode, int pgid = 0)
        {
            if (string.IsNullOrWhiteSpace(groupCode) || string.IsNullOrWhiteSpace(branchCode))
            {
                return null;
            }

            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", groupCode.Trim());
                param.Add("@BranchCode", branchCode.Trim());
                param.Add("@Gateway", GatewayName);
                param.Add("@PGID", Math.Max(pgid, 0));

                PaymentGatewaySettings? settings = await con.QueryFirstOrDefaultAsync<PaymentGatewaySettings>(
                    SettingsProcedure,
                    param,
                    commandType: CommandType.StoredProcedure);

                if (settings != null)
                {
                    settings.Gateway = GatewayName;
                }
                return settings;
            }
            catch (Exception ex)
            {
                Logger.LogError(ex, "{Gateway} settings could not be read", GatewayName);
                throw;
            }
        }

        public async Task<PaymentOrderResult> CreateOrderAsync(PaymentGatewaySettings settings, string merchantOrderId, decimal amount, string redirectUrl, CancellationToken ct = default)
        {
            long paise = ToPaise(amount);
            if (!IsOwn(settings) || paise < 100 || string.IsNullOrWhiteSpace(merchantOrderId))
            {
                return new PaymentOrderResult();
            }

            try
            {
                return await CreateOrderCoreAsync(settings, merchantOrderId, paise, redirectUrl, ct);
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                throw;
            }
            catch (Exception ex)
            {
                Logger.LogError(ex, "{Gateway} order {OrderId} could not be created", GatewayName, merchantOrderId);
                return new PaymentOrderResult();
            }
        }

        public async Task<PaymentOrderStatus?> GetOrderStatusAsync(PaymentGatewaySettings settings, string merchantOrderId, CancellationToken ct = default)
        {
            if (!IsOwn(settings) || string.IsNullOrWhiteSpace(merchantOrderId))
            {
                return null;
            }

            try
            {
                return await GetOrderStatusCoreAsync(settings, merchantOrderId, ct);
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                throw;
            }
            catch (Exception ex)
            {
                Logger.LogError(ex, "{Gateway} status of order {OrderId} could not be read", GatewayName, merchantOrderId);
                return null;
            }
        }

        public bool IsValidWebhook(PaymentGatewaySettings settings, string? authorization, string body)
        {
            if (!IsOwn(settings))
            {
                return false;
            }

            try
            {
                return IsValidWebhookCore(settings, authorization, body);
            }
            catch (Exception ex)
            {
                Logger.LogError(ex, "{Gateway} webhook could not be checked", GatewayName);
                return false;
            }
        }

        public async Task<PaymentSettlementResult> GetSettlementsAsync(PaymentGatewaySettings settings, DateTime transactionDate, CancellationToken ct = default)
        {
            if (!CanSettle || !IsOwn(settings))
            {
                return PaymentSettlementResult.Fail("Settlement is not supported for this gateway.");
            }
            if (!settings.IsSettlementProcess)
            {
                return PaymentSettlementResult.Fail("Settlement is not enabled for this gateway.");
            }

            try
            {
                return await GetSettlementsCoreAsync(settings, transactionDate.Date, ct);
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                throw;
            }
            catch (Exception ex)
            {
                Logger.LogError(ex, "{Gateway} settlement for {Date:yyyy-MM-dd} failed", GatewayName, transactionDate);
                return PaymentSettlementResult.Fail(DisplayName + " settlement could not be read. Please try again.");
            }
        }

        protected static string SettlementError(string gatewayName, int httpStatus)
        {
            if (httpStatus == 0)
            {
                return gatewayName + " did not respond. Please try again.";
            }
            if (httpStatus == 401 || httpStatus == 403)
            {
                return gatewayName + " refused the settlement request (HTTP " + httpStatus + "). Settlement access for this merchant / server IP is not enabled.";
            }
            return gatewayName + " returned HTTP " + httpStatus + " for the settlement request.";
        }

        protected HttpClient CreateClient()
        {
            return HttpClientFactory.CreateClient(PaymentGatewayName.HttpClientName);
        }

        protected CancellationTokenSource CreateTimeout(CancellationToken ct)
        {
            int seconds = Math.Clamp(Options.TimeoutSeconds, MinTimeoutSeconds, MaxTimeoutSeconds);
            CancellationTokenSource timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
            timeout.CancelAfter(TimeSpan.FromSeconds(seconds));
            return timeout;
        }

        protected static long ToPaise(decimal amount)
        {
            decimal paise = Math.Round(amount * 100m, MidpointRounding.AwayFromZero);
            return (long)paise;
        }

        protected static decimal FromPaise(long paise)
        {
            return paise / 100m;
        }

        protected static bool IsHttpsUrl(string? url)
        {
            Uri? uri;
            if (!Uri.TryCreate(url, UriKind.Absolute, out uri))
            {
                return false;
            }
            return uri.Scheme == Uri.UriSchemeHttps;
        }

        protected static bool IsWebUrl(string? url)
        {
            Uri? uri;
            if (!Uri.TryCreate(url, UriKind.Absolute, out uri))
            {
                return false;
            }
            return uri.Scheme == Uri.UriSchemeHttps || uri.Scheme == Uri.UriSchemeHttp;
        }

        private bool IsOwn(PaymentGatewaySettings? settings)
        {
            if (settings == null)
            {
                return false;
            }
            return IsNamed(settings.Gateway);
        }
    }
}
