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
    public abstract class PaymentGatewayServiceBase<TSettings, TOptions> : IPaymentGatewayService where TSettings : PaymentGatewaySettings where TOptions : PaymentGatewayOptions, new()
    {
        protected readonly IHttpClientFactory HttpClientFactory;
        protected readonly ILogger Logger;
        protected readonly TOptions Options;
        private readonly string _connectionString;

        protected static readonly JsonSerializerOptions Json = new()
        {
            PropertyNameCaseInsensitive = true,
            DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull
        };

        protected PaymentGatewayServiceBase(IConfiguration configuration, IHttpClientFactory httpClientFactory, ILogger logger, string sectionName)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString") ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
            HttpClientFactory = httpClientFactory;
            Logger = logger;
            Options = configuration.GetSection(sectionName).Get<TOptions>() ?? new TOptions();
        }

        public abstract string GatewayName { get; }

        protected abstract string SettingsProcedure { get; }

        protected abstract Task<PaymentOrderResult> CreateOrderAsync(TSettings settings, string merchantOrderId, long paise,
            string redirectUrl, CancellationToken ct);

        protected abstract Task<PaymentOrderStatus?> GetOrderStatusAsync(TSettings settings, string merchantOrderId, CancellationToken ct);

        protected abstract bool IsValidWebhook(TSettings settings, string? authorization, string body);

        public abstract string? ReadWebhookOrderId(string body);

        public async Task<PaymentGatewaySettings?> GetSettingsAsync(string groupCode, string branchCode)
        {
            if (string.IsNullOrWhiteSpace(groupCode) || string.IsNullOrWhiteSpace(branchCode))
                return null;

            using var con = new SqlConnection(_connectionString);
            var settings = await con.QueryFirstOrDefaultAsync<TSettings>(SettingsProcedure,
                new { GroupCode = groupCode.Trim(), BranchCode = branchCode.Trim() },
                commandType: CommandType.StoredProcedure);
            if (settings != null)
                settings.Gateway = GatewayName;
            return settings;
        }

        public Task<PaymentOrderResult> CreateOrderAsync(PaymentGatewaySettings settings, string merchantOrderId, decimal amount,string redirectUrl, CancellationToken ct = default)
        {
            var paise = ToPaise(amount);
            if (settings is not TSettings own || paise < 100 || string.IsNullOrWhiteSpace(merchantOrderId))
                return Task.FromResult(new PaymentOrderResult());
            return CreateOrderAsync(own, merchantOrderId, paise, redirectUrl, ct);
        }

        public Task<PaymentOrderStatus?> GetOrderStatusAsync(PaymentGatewaySettings settings, string merchantOrderId, CancellationToken ct = default)
        {
            if (settings is not TSettings own || string.IsNullOrWhiteSpace(merchantOrderId))
                return Task.FromResult<PaymentOrderStatus?>(null);
            return GetOrderStatusAsync(own, merchantOrderId, ct);
        }

        public bool IsValidWebhook(PaymentGatewaySettings settings, string? authorization, string body) =>
            settings is TSettings own && IsValidWebhook(own, authorization, body);

        protected static long ToPaise(decimal amount) => (long)Math.Round(amount * 100m, MidpointRounding.AwayFromZero);

        protected static decimal FromPaise(long paise) => paise / 100m;

        protected static bool IsHttpsUrl(string? url) =>
            Uri.TryCreate(url, UriKind.Absolute, out var uri) && uri.Scheme == Uri.UriSchemeHttps;

        protected CancellationTokenSource CreateTimeout(CancellationToken ct)
        {
            var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
            timeout.CancelAfter(TimeSpan.FromSeconds(Math.Clamp(Options.TimeoutSeconds, 5, 120)));
            return timeout;
        }
    }
}
