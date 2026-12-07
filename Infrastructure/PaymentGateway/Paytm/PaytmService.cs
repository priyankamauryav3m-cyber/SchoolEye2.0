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
    public class PaytmService : PaymentGatewayServiceBase
    {
        private const string InitiatePath = "/theia/api/v1/initiateTransaction";
        private const string StatusPath = "/v3/order/status";
        private const string SuccessStatus = "TXN_SUCCESS";
        private const string FailureStatus = "TXN_FAILURE";
        private const int MaxFormFields = 50;
        private const int SettlementPageSize = 20;
        private const int SettlementMaxPages = 50;

        private static readonly Regex OrderIdPattern = new Regex("^[A-Za-z0-9@._-]{1,50}$", RegexOptions.Compiled);
        private readonly ISecureKeyService _secureKey;
        public PaytmService(IConfiguration configuration, IHttpClientFactory httpClientFactory, ILogger<PaytmService> logger, ISecureKeyService secureKey): base(configuration, httpClientFactory, logger)
        {
            _secureKey = secureKey;
        }

        public override string GatewayName
        {
            get { return PaymentGatewayName.Paytm; }
        }

        public override string DisplayName
        {
            get { return "Paytm"; }
        }

        public override bool CanSettle
        {
            get { return true; }
        }

        protected override async Task<PaymentOrderResult> CreateOrderCoreAsync(PaymentGatewaySettings settings, string merchantOrderId, long paise, string redirectUrl, CancellationToken ct)
        {
            if (!IsValidOrderId(merchantOrderId) || !IsWebUrl(Options.CheckoutUrl) || !IsWebUrl(Options.CallbackUrl) || !IsWebUrl(redirectUrl))
            {
                Logger.LogError("Paytm CheckoutUrl / CallbackUrl is not configured or the order id is not valid");
                return new PaymentOrderResult();
            }

            try
            {
                string returnKey = _secureKey.Protect(PaymentGatewayName.PaytmReturnKeyTag, redirectUrl);
                string amount = FromPaise(paise).ToString("0.00", CultureInfo.InvariantCulture);

                PaytmInitiateBody body = new PaytmInitiateBody();
                body.Mid = settings.MerchantId ?? "";
                body.WebsiteName = settings.MerchantSalt;
                body.OrderId = merchantOrderId;
                body.CallbackUrl = Options.CallbackUrl + "?r=" + Uri.EscapeDataString(returnKey);
                body.TxnAmount = new PaytmAmount { Value = amount };
                body.UserInfo = new PaytmUserInfo { CustId = "CUST_" + merchantOrderId };

                PaytmInitiateResult? response = await SendAsync<PaytmInitiateResult>(settings, InitiatePath, merchantOrderId, body, ct);
                if (response == null || response.ResultInfo == null)
                {
                    Logger.LogWarning("Paytm order {OrderId} was not created: no response", merchantOrderId);
                    return new PaymentOrderResult();
                }

                PaytmResultInfo resultInfo = response.ResultInfo;
                if (resultInfo.ResultStatus != "S" || string.IsNullOrWhiteSpace(response.TxnToken))
                {
                    Logger.LogWarning("Paytm order {OrderId} was not created: {Code} {Message}", merchantOrderId, resultInfo.ResultCode, resultInfo.ResultMsg);
                    return new PaymentOrderResult();
                }

                string checkoutUrl = Options.CheckoutUrl
                    + "?mid=" + Uri.EscapeDataString(body.Mid)
                    + "&orderId=" + Uri.EscapeDataString(merchantOrderId)
                    + "#t=" + Uri.EscapeDataString(response.TxnToken);

                PaymentOrderResult result = new PaymentOrderResult();
                result.Success = true;
                result.RedirectUrl = checkoutUrl;
                result.GatewayOrderId = merchantOrderId;
                return result;
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                throw;
            }
            catch (Exception ex)
            {
                Logger.LogError(ex, "Paytm order {OrderId} could not be created", merchantOrderId);
                return new PaymentOrderResult();
            }
        }

        protected override async Task<PaymentOrderStatus?> GetOrderStatusCoreAsync(PaymentGatewaySettings settings, string merchantOrderId, CancellationToken ct)
        {
            if (!IsValidOrderId(merchantOrderId))
            {
                return null;
            }

            try
            {
                PaytmStatusBody body = new PaytmStatusBody();
                body.Mid = settings.MerchantId ?? "";
                body.OrderId = merchantOrderId;

                PaytmStatusResult? response = await SendAsync<PaytmStatusResult>(settings, StatusPath, null, body, ct);
                if (response == null || response.ResultInfo == null || string.IsNullOrWhiteSpace(response.ResultInfo.ResultStatus))
                {
                    return null;
                }

                if (!string.IsNullOrWhiteSpace(response.OrderId) && !string.Equals(response.OrderId, merchantOrderId, StringComparison.Ordinal))
                {
                    Logger.LogWarning("Paytm status returned another order for {OrderId}", merchantOrderId);
                    return null;
                }

                string paytmStatus = response.ResultInfo.ResultStatus.Trim().ToUpperInvariant();

                decimal amount;
                decimal.TryParse(response.TxnAmount, NumberStyles.Number, CultureInfo.InvariantCulture, out amount);

                PaymentOrderStatus status = new PaymentOrderStatus();
                status.State = ToOrderState(paytmStatus);
                status.Amount = amount;
                status.TransactionId = response.TxnId;
                status.PaymentMode = response.PaymentMode;
                status.Utr = response.BankTxnId;
                return status;
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                throw;
            }
            catch (Exception ex)
            {
                Logger.LogError(ex, "Paytm status of order {OrderId} could not be read", merchantOrderId);
                return null;
            }
        }

        protected override async Task<PaymentSettlementResult> GetSettlementsCoreAsync(PaymentGatewaySettings settings, DateTime transactionDate, CancellationToken ct)
        {
            if (!IsHttpsUrl(settings.SettlementUrl) || string.IsNullOrWhiteSpace(settings.MerchantId) || string.IsNullOrWhiteSpace(settings.MerchantKey))
            {
                Logger.LogError("Paytm SettlementURL or merchant settings are not configured");
                return PaymentSettlementResult.Fail("Paytm settlement URL / merchant details are not configured.");
            }

            string url = settings.SettlementUrl!.Trim();
            string dateText = transactionDate.ToString("dd-MM-yyyy", CultureInfo.InvariantCulture);
            List<PaymentSettlement> settlements = new List<PaymentSettlement>();
            HashSet<string> addedIds = new HashSet<string>(StringComparer.Ordinal);
            int totalPages = 1;

            for (int page = 1; page <= totalPages && page <= SettlementMaxPages; page++)
            {
                Dictionary<string, string?> parameters = new Dictionary<string, string?>(StringComparer.Ordinal);
                parameters.Add("MID", settings.MerchantId.Trim());
                parameters.Add("utrProcessedStartTime", transactionDate.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture));
                parameters.Add("pageNum", page.ToString(CultureInfo.InvariantCulture));
                parameters.Add("pageSize", SettlementPageSize.ToString(CultureInfo.InvariantCulture));
                parameters.Add("checksumHash", PaytmChecksum.Generate(parameters, settings.MerchantKey));

                string requestJson = JsonSerializer.Serialize(parameters);
                HttpTextResponse response = await PostSettlementAsync(url, requestJson, ct);
                if (response.Text == null)
                {
                    return PaymentSettlementResult.Fail(SettlementError(DisplayName, response.StatusCode));
                }

                try
                {
                    using JsonDocument document = JsonDocument.Parse(response.Text);
                    JsonElement root = document.RootElement;

                    string? state = ReadText(root, "status");
                    if (!string.Equals(state, "SUCCESS", StringComparison.OrdinalIgnoreCase))
                    {
                        string message = ReadErrorMessage(root, state);
                        Logger.LogWarning("Paytm settlement for {Date:yyyy-MM-dd} returned {Status}: {Message}", transactionDate, state, message);
                        return PaymentSettlementResult.Fail("Paytm settlement for " + dateText + ": " + message);
                    }

                    JsonElement? container = Find(root, "settlementListResponse");
                    if (container == null)
                    {
                        container = Find(root, "settlementSearchResponseVO");
                    }
                    if (container == null)
                    {
                        break;
                    }

                    int pages;
                    if (int.TryParse(ReadText(container.Value, "paginatorTotalPage"), out pages) && pages > 0)
                    {
                        totalPages = pages;
                    }

                    JsonElement? rows = Find(container.Value, "settlementTransactionList");
                    if (rows == null)
                    {
                        rows = Find(container.Value, "settlementDetailList");
                    }
                    if (rows == null || rows.Value.ValueKind != JsonValueKind.Array || rows.Value.GetArrayLength() == 0)
                    {
                        break;
                    }

                    foreach (JsonElement row in rows.Value.EnumerateArray())
                    {
                        PaymentSettlement? settlement = ReadSettlementRow(row);
                        if (settlement == null || addedIds.Contains(settlement.SettlementId))
                        {
                            continue;
                        }
                        addedIds.Add(settlement.SettlementId);
                        settlements.Add(settlement);
                    }
                }
                catch (JsonException ex)
                {
                    Logger.LogWarning(ex, "Paytm settlement response for {Date:yyyy-MM-dd} could not be read", transactionDate);
                    return PaymentSettlementResult.Fail("Paytm settlement response for " + dateText + " could not be read.");
                }
            }
            return PaymentSettlementResult.Ok(settlements);
        }

        public override string? ReadWebhookOrderId(string body)
        {
            try
            {
                Dictionary<string, string?>? form = ParseForm(body);
                if (form == null)
                {
                    return null;
                }

                string? orderId;
                if (form.TryGetValue("ORDERID", out orderId) && IsValidOrderId(orderId))
                {
                    return orderId;
                }
                return null;
            }
            catch (Exception ex)
            {
                Logger.LogWarning(ex, "Paytm callback order id could not be read");
                return null;
            }
        }

        protected override bool IsValidWebhookCore(PaymentGatewaySettings settings, string? authorization, string body)
        {
            Dictionary<string, string?>? form = ParseForm(body);
            if (form == null)
            {
                return false;
            }

            string? checksum;
            if (!form.TryGetValue("CHECKSUMHASH", out checksum))
            {
                return false;
            }

            string? mid;
            if (!form.TryGetValue("MID", out mid) || !string.Equals(mid, settings.MerchantId, StringComparison.Ordinal))
            {
                return false;
            }

            return PaytmChecksum.Verify(form, settings.MerchantKey, checksum);
        }

        public static Dictionary<string, string?>? ParseForm(string? body)
        {
            if (string.IsNullOrWhiteSpace(body) || body.TrimStart().StartsWith('{'))
            {
                return null;
            }

            string[] pairs = body.Split('&', StringSplitOptions.RemoveEmptyEntries);
            if (pairs.Length > MaxFormFields)
            {
                return null;
            }

            Dictionary<string, string?> form = new Dictionary<string, string?>(StringComparer.Ordinal);
            foreach (string pair in pairs)
            {
                string key;
                string value;
                int index = pair.IndexOf('=');
                if (index < 0)
                {
                    key = Decode(pair);
                    value = "";
                }
                else
                {
                    key = Decode(pair.Substring(0, index));
                    value = Decode(pair.Substring(index + 1));
                }

                if (key.Length == 0 || form.ContainsKey(key))
                {
                    return null;
                }
                form.Add(key, value);
            }
            return form;
        }

        public static bool IsValidOrderId(string? orderId)
        {
            if (orderId == null)
            {
                return false;
            }
            return OrderIdPattern.IsMatch(orderId);
        }

        private static string ToOrderState(string paytmStatus)
        {
            if (paytmStatus == SuccessStatus)
            {
                return PaymentOrderStatus.Completed;
            }
            if (paytmStatus == FailureStatus)
            {
                return PaymentOrderStatus.Failed;
            }
            return PaymentOrderStatus.Pending;
        }

        private static PaymentSettlement? ReadSettlementRow(JsonElement row)
        {
            string? txnId = ReadText(row, "TXNID");
            string? settledOn = ReadText(row, "SETTLED DATE");
            if (string.IsNullOrWhiteSpace(txnId) || string.IsNullOrWhiteSpace(settledOn) || settledOn == "0")
            {
                return null;
            }

            PaymentSettlement settlement = new PaymentSettlement();
            settlement.SettlementId = txnId;
            settlement.OrderId = ReadText(row, "ORDERID");
            settlement.Utr = ReadText(row, "UTR");
            settlement.State = "SETTLED";
            settlement.PaymentMode = ReadText(row, "PAYMENTMODE");

            DateTime settledDate;
            if (DateTime.TryParse(settledOn, CultureInfo.InvariantCulture, DateTimeStyles.None, out settledDate))
            {
                settlement.SettledOn = settledDate;
            }
            return settlement;
        }

        private static string ReadErrorMessage(JsonElement root, string? state)
        {
            string? message = ReadText(root, "statusMessage");
            if (message == null)
            {
                message = ReadText(root, "message");
            }
            if (message == null)
            {
                message = ReadText(root, "statusCode");
            }
            if (message == null)
            {
                message = state;
            }
            if (message == null)
            {
                message = "no status";
            }
            return message;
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
                string bodyJson = JsonSerializer.Serialize(body, body.GetType(), Json);
                string signature = PaytmChecksum.Generate(bodyJson, settings.MerchantKey);
                string payload = "{\"body\":" + bodyJson + ",\"head\":{\"signature\":" + JsonSerializer.Serialize(signature) + "}}";

                string url = Options.BaseUrl.TrimEnd('/') + path;
                if (orderIdQuery != null)
                {
                    url = url + "?mid=" + Uri.EscapeDataString(settings.MerchantId) + "&orderId=" + Uri.EscapeDataString(orderIdQuery);
                }

                using HttpRequestMessage request = new HttpRequestMessage(HttpMethod.Post, url);
                request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
                request.Content = new StringContent(payload, Encoding.UTF8, "application/json");

                using CancellationTokenSource timeout = CreateTimeout(ct);
                HttpClient client = CreateClient();
                using HttpResponseMessage response = await client.SendAsync(request, timeout.Token);
                string text = await response.Content.ReadAsStringAsync(timeout.Token);

                if (!response.IsSuccessStatusCode)
                {
                    Logger.LogWarning("Paytm {Path} returned {Status}", path, (int)response.StatusCode);
                    return null;
                }

                PaytmResponse<T>? result = JsonSerializer.Deserialize<PaytmResponse<T>>(text, Json);
                if (result == null)
                {
                    return null;
                }
                return result.Body;
            }
            catch (OperationCanceledException) when (!ct.IsCancellationRequested)
            {
                Logger.LogWarning("Paytm {Path} timed out", path);
                return null;
            }
            catch (HttpRequestException ex)
            {
                Logger.LogWarning(ex, "Paytm {Path} failed", path);
                return null;
            }
            catch (JsonException ex)
            {
                Logger.LogWarning(ex, "Paytm {Path} response could not be read", path);
                return null;
            }
        }

        private async Task<HttpTextResponse> PostSettlementAsync(string url, string json, CancellationToken ct)
        {
            HttpTextResponse result = new HttpTextResponse();
            try
            {
                using HttpRequestMessage request = new HttpRequestMessage(HttpMethod.Post, url);
                request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
                request.Content = new StringContent(json, Encoding.UTF8, "application/json");

                using CancellationTokenSource timeout = CreateTimeout(ct);
                HttpClient client = CreateClient();
                using HttpResponseMessage response = await client.SendAsync(request, timeout.Token);
                string text = await response.Content.ReadAsStringAsync(timeout.Token);

                result.StatusCode = (int)response.StatusCode;
                if (!response.IsSuccessStatusCode)
                {
                    Logger.LogWarning("Paytm settlement returned {Status}", result.StatusCode);
                    return result;
                }

                result.Text = text;
                return result;
            }
            catch (OperationCanceledException) when (!ct.IsCancellationRequested)
            {
                Logger.LogWarning("Paytm settlement timed out");
                return result;
            }
            catch (HttpRequestException ex)
            {
                Logger.LogWarning(ex, "Paytm settlement failed");
                return result;
            }
        }

        private static JsonElement? Find(JsonElement element, string name)
        {
            if (element.ValueKind != JsonValueKind.Object)
            {
                return null;
            }

            foreach (JsonProperty property in element.EnumerateObject())
            {
                if (string.Equals(property.Name, name, StringComparison.OrdinalIgnoreCase))
                {
                    return property.Value;
                }
            }
            return null;
        }

        private static string? ReadText(JsonElement element, string name)
        {
            JsonElement? value = Find(element, name);
            if (value == null)
            {
                return null;
            }

            string? text = null;
            if (value.Value.ValueKind == JsonValueKind.String)
            {
                text = value.Value.GetString();
            }
            else if (value.Value.ValueKind == JsonValueKind.Number)
            {
                text = value.Value.GetRawText();
            }

            if (string.IsNullOrWhiteSpace(text))
            {
                return null;
            }
            return text.Trim();
        }

        private static string Decode(string value)
        {
            string withSpaces = value.Replace('+', ' ');
            return Uri.UnescapeDataString(withSpaces);
        }

        private sealed class HttpTextResponse
        {
            public string? Text { get; set; }
            public int StatusCode { get; set; }
        }
    }
}
