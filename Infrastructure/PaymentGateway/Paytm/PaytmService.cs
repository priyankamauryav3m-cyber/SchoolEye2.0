using ApplicationInterface.Common;
using DomainModel.PaymentGateway;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using System.Globalization;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Infrastructure.PaymentGateway.Paytm
{
    public partial class PaytmService : PaymentGatewayServiceBase
    {
        private const int MaxFormFields = 50;

        private readonly ISecureKeyService _secureKey;

        public PaytmService(IConfiguration configuration, IHttpClientFactory httpClientFactory, ILogger<PaytmService> logger, ISecureKeyService secureKey)
            : base(configuration, httpClientFactory, logger)
        {
            _secureKey = secureKey;
        }

        public override string GatewayName => PaymentGatewayName.Paytm;

        public override string DisplayName => "Paytm";

        protected override async Task<PaymentOrderResult> CreateOrderAsync(PaymentGatewaySettings settings, string merchantOrderId, long paise,
            string redirectUrl, CancellationToken ct)
        {
            if (!IsValidOrderId(merchantOrderId) || !IsWebUrl(Options.CheckoutUrl) || !IsWebUrl(Options.CallbackUrl) || !IsWebUrl(redirectUrl))
            {
                Logger.LogError("Paytm CheckoutUrl / CallbackUrl is not configured or the order id is not valid");
                return new PaymentOrderResult();
            }

            var returnKey = _secureKey.Protect(PaymentGatewayName.PaytmReturnKeyTag, redirectUrl);
            var body = new PaytmInitiateBody
            {
                Mid = settings.MerchantId ?? "",
                WebsiteName = settings.MerchantSalt,
                OrderId = merchantOrderId,
                CallbackUrl = $"{Options.CallbackUrl}?r={Uri.EscapeDataString(returnKey)}",
                TxnAmount = new PaytmAmount { Value = FromPaise(paise).ToString("0.00", CultureInfo.InvariantCulture) },
                UserInfo = new PaytmUserInfo { CustId = "CUST_" + merchantOrderId }
            };

            var response = await SendAsync<PaytmInitiateResult>(settings, "/theia/api/v1/initiateTransaction", merchantOrderId, body, ct);
            var result = response?.ResultInfo;
            if (result?.ResultStatus != "S" || string.IsNullOrWhiteSpace(response?.TxnToken))
            {
                Logger.LogWarning("Paytm order {OrderId} was not created: {Code} {Message}", merchantOrderId, result?.ResultCode, result?.ResultMsg);
                return new PaymentOrderResult();
            }

            var checkout = $"{Options.CheckoutUrl}?mid={Uri.EscapeDataString(body.Mid)}&orderId={Uri.EscapeDataString(merchantOrderId)}" +
                           $"#t={Uri.EscapeDataString(response.TxnToken)}";
            return new PaymentOrderResult { Success = true, RedirectUrl = checkout, GatewayOrderId = merchantOrderId };
        }

        protected override async Task<PaymentOrderStatus?> GetOrderStatusCoreAsync(PaymentGatewaySettings settings, string merchantOrderId, CancellationToken ct)
        {
            if (!IsValidOrderId(merchantOrderId))
                return null;

            var body = new PaytmStatusBody { Mid = settings.MerchantId ?? "", OrderId = merchantOrderId };
            var response = await SendAsync<PaytmStatusResult>(settings, "/v3/order/status", null, body, ct);
            var status = response?.ResultInfo?.ResultStatus?.Trim().ToUpperInvariant();
            if (string.IsNullOrWhiteSpace(status))
                return null;

            if (!string.IsNullOrWhiteSpace(response!.OrderId) && !string.Equals(response.OrderId, merchantOrderId, StringComparison.Ordinal))
            {
                Logger.LogWarning("Paytm status returned another order for {OrderId}", merchantOrderId);
                return null;
            }

            decimal.TryParse(response.TxnAmount, NumberStyles.Number, CultureInfo.InvariantCulture, out var amount);
            return new PaymentOrderStatus
            {
                State = status switch
                {
                    "TXN_SUCCESS" => PaymentOrderStatus.Completed,
                    "TXN_FAILURE" => PaymentOrderStatus.Failed,
                    _ => PaymentOrderStatus.Pending
                },
                Amount = amount,
                TransactionId = response.TxnId,
                PaymentMode = response.PaymentMode,
                Utr = response.BankTxnId
            };
        }

        public override string? ReadWebhookOrderId(string body)
        {
            var form = ParseForm(body);
            return form != null && form.TryGetValue("ORDERID", out var id) && IsValidOrderId(id) ? id : null;
        }

        protected override bool IsValidWebhookCore(PaymentGatewaySettings settings, string? authorization, string body)
        {
            var form = ParseForm(body);
            if (form == null || !form.TryGetValue("CHECKSUMHASH", out var checksum)
                || !form.TryGetValue("MID", out var mid) || !string.Equals(mid, settings.MerchantId, StringComparison.Ordinal))
                return false;

            return PaytmChecksum.Verify(form, settings.MerchantKey, checksum);
        }

        private async Task<T?> SendAsync<T>(PaymentGatewaySettings settings, string path, string? orderIdQuery, object body, CancellationToken ct) where T : class
        {
            if (!IsWebUrl(Options.BaseUrl) || string.IsNullOrWhiteSpace(settings.MerchantId) || string.IsNullOrWhiteSpace(settings.MerchantKey))
            {
                Logger.LogError("Paytm BaseUrl or merchant settings are not configured");
                return null;
            }

            try
            {
                var bodyJson = JsonSerializer.Serialize(body, body.GetType(), Json);
                var signature = PaytmChecksum.Generate(bodyJson, settings.MerchantKey);
                var payload = $"{{\"body\":{bodyJson},\"head\":{{\"signature\":{JsonSerializer.Serialize(signature)}}}}}";

                var url = Options.BaseUrl.TrimEnd('/') + path;
                if (orderIdQuery != null)
                    url += $"?mid={Uri.EscapeDataString(settings.MerchantId)}&orderId={Uri.EscapeDataString(orderIdQuery)}";

                using var request = new HttpRequestMessage(HttpMethod.Post, url);
                request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
                request.Content = new StringContent(payload, Encoding.UTF8, "application/json");

                using var timeout = CreateTimeout(ct);
                var client = CreateClient();
                using var response = await client.SendAsync(request, timeout.Token);
                var text = await response.Content.ReadAsStringAsync(timeout.Token);

                if (!response.IsSuccessStatusCode)
                {
                    Logger.LogWarning("Paytm {Path} returned {Status}", path, (int)response.StatusCode);
                    return null;
                }
                return JsonSerializer.Deserialize<PaytmResponse<T>>(text, Json)?.Body;
            }
            catch (OperationCanceledException) when (!ct.IsCancellationRequested)
            {
                Logger.LogWarning("Paytm {Path} timed out", path);
                return null;
            }
            catch (Exception ex) when (ex is HttpRequestException or JsonException)
            {
                Logger.LogWarning(ex, "Paytm {Path} failed", path);
                return null;
            }
        }

        public static Dictionary<string, string?>? ParseForm(string? body)
        {
            if (string.IsNullOrWhiteSpace(body) || body.TrimStart().StartsWith('{'))
                return null;

            var pairs = body.Split('&', StringSplitOptions.RemoveEmptyEntries);
            if (pairs.Length > MaxFormFields)
                return null;

            var form = new Dictionary<string, string?>(StringComparer.Ordinal);
            foreach (var pair in pairs)
            {
                var index = pair.IndexOf('=');
                var key = Decode(index < 0 ? pair : pair[..index]);
                if (key.Length == 0 || form.ContainsKey(key))
                    return null;
                form[key] = index < 0 ? "" : Decode(pair[(index + 1)..]);
            }
            return form;
        }

        public static bool IsValidOrderId(string? orderId) => orderId != null && OrderIdPattern().IsMatch(orderId);

        private static string Decode(string value) => Uri.UnescapeDataString(value.Replace('+', ' '));


        [GeneratedRegex("^[A-Za-z0-9@._-]{1,50}$")]
        private static partial Regex OrderIdPattern();
    }
}
