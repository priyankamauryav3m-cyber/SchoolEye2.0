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

        protected readonly IHttpClientFactory HttpClientFactory;
        protected readonly ILogger Logger;
        private readonly IConfiguration _configuration;
        private readonly string _connectionString;
        private PaymentGatewayOptions? _options;

        protected PaymentGatewayOptions Options =>_options ??= ReadOptions(_configuration, GatewayName);

        protected static readonly JsonSerializerOptions Json = new()
        {
            PropertyNameCaseInsensitive = true,
            DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull
        };

        protected PaymentGatewayServiceBase(IConfiguration configuration, IHttpClientFactory httpClientFactory, ILogger logger)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString") ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
            _configuration = configuration;
            HttpClientFactory = httpClientFactory;
            Logger = logger;
        }

        public static PaymentGatewayOptions ReadOptions(IConfiguration configuration, string gatewayName) =>
            configuration.GetSection($"{ConfigSection}:{gatewayName}").Get<PaymentGatewayOptions>() ?? new PaymentGatewayOptions();

        public abstract string GatewayName { get; }

        public abstract string DisplayName { get; }

        protected abstract Task<PaymentOrderResult> CreateOrderAsync(PaymentGatewaySettings settings, string merchantOrderId, long paise,
            string redirectUrl, CancellationToken ct);

        protected abstract Task<PaymentOrderStatus?> GetOrderStatusCoreAsync(PaymentGatewaySettings settings, string merchantOrderId, CancellationToken ct);

        protected abstract bool IsValidWebhookCore(PaymentGatewaySettings settings, string? authorization, string body);

        public abstract string? ReadWebhookOrderId(string body);

        public virtual bool IsNamed(string? gatewayName) =>
            string.Equals(GatewayName, gatewayName?.Trim(), StringComparison.OrdinalIgnoreCase);

        public async Task<PaymentGatewaySettings?> GetSettingsAsync(string groupCode, string branchCode, int pgid = 0)
        {
            if (string.IsNullOrWhiteSpace(groupCode) || string.IsNullOrWhiteSpace(branchCode))
                return null;

            using var con = new SqlConnection(_connectionString);
            var settings = await con.QueryFirstOrDefaultAsync<PaymentGatewaySettings>(SettingsProcedure,
                new { GroupCode = groupCode.Trim(), BranchCode = branchCode.Trim(), Gateway = GatewayName, PGID = Math.Max(pgid, 0) },
                commandType: CommandType.StoredProcedure);
            if (settings != null)
                settings.Gateway = GatewayName;
            return settings;
        }

        public Task<PaymentOrderResult> CreateOrderAsync(PaymentGatewaySettings settings, string merchantOrderId, decimal amount, string redirectUrl, CancellationToken ct = default)
        {
            var paise = ToPaise(amount);
            if (!IsOwn(settings) || paise < 100 || string.IsNullOrWhiteSpace(merchantOrderId))
                return Task.FromResult(new PaymentOrderResult());
            return CreateOrderAsync(settings, merchantOrderId, paise, redirectUrl, ct);
        }

        public Task<PaymentOrderStatus?> GetOrderStatusAsync(PaymentGatewaySettings settings, string merchantOrderId, CancellationToken ct = default)
        {
            if (!IsOwn(settings) || string.IsNullOrWhiteSpace(merchantOrderId))
                return Task.FromResult<PaymentOrderStatus?>(null);
            return GetOrderStatusCoreAsync(settings, merchantOrderId, ct);
        }

        public bool IsValidWebhook(PaymentGatewaySettings settings, string? authorization, string body) =>
            IsOwn(settings) && IsValidWebhookCore(settings, authorization, body);

        public virtual bool CanSettle => false;

        public Task<PaymentSettlementResult> GetSettlementsAsync(PaymentGatewaySettings settings, DateTime transactionDate, CancellationToken ct = default)
        {
            if (!CanSettle || !IsOwn(settings))
                return Task.FromResult(PaymentSettlementResult.Fail("Settlement is not supported for this gateway."));
            if (!settings.IsSettlementProcess)
                return Task.FromResult(PaymentSettlementResult.Fail("Settlement is not enabled for this gateway."));
            return GetSettlementsCoreAsync(settings, transactionDate.Date, ct);
        }

        protected static string SettlementError(string gatewayName, int httpStatus) => httpStatus switch
        {
            0 => $"{gatewayName} did not respond. Please try again.",
            401 or 403 => $"{gatewayName} refused the settlement request (HTTP {httpStatus}). Settlement access for this merchant / server IP is not enabled.",
            _ => $"{gatewayName} returned HTTP {httpStatus} for the settlement request."
        };

        protected virtual Task<PaymentSettlementResult> GetSettlementsCoreAsync(PaymentGatewaySettings settings, DateTime transactionDate, CancellationToken ct) =>
            Task.FromResult(PaymentSettlementResult.Fail("Settlement is not supported for this gateway."));

        protected HttpClient CreateClient() => HttpClientFactory.CreateClient(PaymentGatewayName.HttpClientName);

        protected static long ToPaise(decimal amount) => (long)Math.Round(amount * 100m, MidpointRounding.AwayFromZero);

        protected static decimal FromPaise(long paise) => paise / 100m;

        protected static bool IsHttpsUrl(string? url) =>
            Uri.TryCreate(url, UriKind.Absolute, out var uri) && uri.Scheme == Uri.UriSchemeHttps;

        protected static bool IsWebUrl(string? url) =>
            Uri.TryCreate(url, UriKind.Absolute, out var uri) && (uri.Scheme == Uri.UriSchemeHttps || uri.Scheme == Uri.UriSchemeHttp);

        protected CancellationTokenSource CreateTimeout(CancellationToken ct)
        {
            var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
            timeout.CancelAfter(TimeSpan.FromSeconds(Math.Clamp(Options.TimeoutSeconds, 5, 120)));
            return timeout;
        }

        private bool IsOwn(PaymentGatewaySettings? settings) => settings != null && IsNamed(settings.Gateway);
    }
}
