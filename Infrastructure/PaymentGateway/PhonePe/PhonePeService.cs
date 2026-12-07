using DomainModel.PaymentGateway;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using System.Collections.Concurrent;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace Infrastructure.PaymentGateway.PhonePe
{
    public class PhonePeService : PaymentGatewayServiceBase
    {
        private const string PayPath = "/checkout/v2/pay";
        private const string StatusPathFormat = "/checkout/v2/order/{0}/status?details=false";
        private const string SettlementPath = "/settlements/v1/range";
        private const string CompletedState = "COMPLETED";
        private const string WebhookPrefix = "SHA256 ";
        private const int MaxOrderIdLength = 100;
        private const int SettlementPageSize = 10;
        private const int SettlementMaxPages = 50;
        private const int TokenRefreshMinutes = 5;
        private const int DefaultTokenMinutes = 30;

        private static readonly ConcurrentDictionary<string, PhonePeCachedToken> Tokens = new ConcurrentDictionary<string, PhonePeCachedToken>();
        private static readonly SemaphoreSlim TokenLock = new SemaphoreSlim(1, 1);
        private static readonly TimeSpan IndiaOffset = TimeSpan.FromHours(5.5);

        public PhonePeService(IConfiguration configuration, IHttpClientFactory httpClientFactory, ILogger<PhonePeService> logger): base(configuration, httpClientFactory, logger)
        {
        }

        public override string GatewayName
        {
            get { return PaymentGatewayName.PhonePe; }
        }

        public override string DisplayName
        {
            get { return "PhonePe"; }
        }

        public override bool CanSettle
        {
            get { return false; }
        }

        public override bool IsNamed(string? gatewayName)
        {
            if (base.IsNamed(gatewayName))
            {
                return true;
            }
            if (string.IsNullOrWhiteSpace(gatewayName))
            {
                return false;
            }
            return string.Equals(PaymentGatewayName.PhonePeOld, gatewayName.Trim(), StringComparison.OrdinalIgnoreCase);
        }

        protected override async Task<PaymentOrderResult> CreateOrderCoreAsync(PaymentGatewaySettings settings, string merchantOrderId, long paise, string redirectUrl, CancellationToken ct)
        {
            try
            {
                PhonePePayRequest body = new PhonePePayRequest();
                body.MerchantOrderId = merchantOrderId;
                body.Amount = paise;
                body.ExpireAfter = Options.OrderExpireSeconds;
                body.PaymentFlow = new PhonePePayFlow();
                body.PaymentFlow.Type = "PG_CHECKOUT";
                body.PaymentFlow.MerchantUrls = new PhonePePayUrls { RedirectUrl = redirectUrl };

                PhonePeHttpResult<PhonePePayResponse> response = await SendAsync<PhonePePayResponse>(settings, HttpMethod.Post, PayPath, body, ct);
                if (response.Data == null || !IsHttpsUrl(response.Data.RedirectUrl))
                {
                    Logger.LogWarning("PhonePe order {OrderId} was not created", merchantOrderId);
                    return new PaymentOrderResult();
                }

                PaymentOrderResult result = new PaymentOrderResult();
                result.Success = true;
                result.RedirectUrl = response.Data.RedirectUrl;
                result.GatewayOrderId = response.Data.OrderId;
                return result;
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                throw;
            }
            catch (Exception ex)
            {
                Logger.LogError(ex, "PhonePe order {OrderId} could not be created", merchantOrderId);
                return new PaymentOrderResult();
            }
        }

        protected override async Task<PaymentOrderStatus?> GetOrderStatusCoreAsync(PaymentGatewaySettings settings, string merchantOrderId, CancellationToken ct)
        {
            try
            {
                string path = string.Format(StatusPathFormat, Uri.EscapeDataString(merchantOrderId));
                PhonePeHttpResult<PhonePeStatusResponse> response = await SendAsync<PhonePeStatusResponse>(settings, HttpMethod.Get, path, null, ct);
                if (response.Data == null || string.IsNullOrWhiteSpace(response.Data.State))
                {
                    return null;
                }

                PhonePeStatusResponse order = response.Data;
                PhonePeStatusAttempt? attempt = FindPaymentAttempt(order.PaymentDetails);

                PaymentOrderStatus status = new PaymentOrderStatus();
                status.State = order.State.ToUpperInvariant();
                status.Amount = FromPaise(order.Amount);
                if (attempt != null)
                {
                    status.TransactionId = attempt.TransactionId;
                    status.PaymentMode = attempt.PaymentMode;
                    status.Utr = ReadUtr(attempt);
                }
                return status;
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                throw;
            }
            catch (Exception ex)
            {
                Logger.LogError(ex, "PhonePe status of order {OrderId} could not be read", merchantOrderId);
                return null;
            }
        }

        protected override async Task<PaymentSettlementResult> GetSettlementsCoreAsync(PaymentGatewaySettings settings, DateTime transactionDate, CancellationToken ct)
        {
            string url;
            if (IsHttpsUrl(settings.SettlementUrl))
            {
                url = settings.SettlementUrl!.Split('?')[0];
            }
            else
            {
                url = Options.BaseUrl.TrimEnd('/') + SettlementPath;
            }

            DateTimeOffset from = new DateTimeOffset(transactionDate.Date, IndiaOffset);
            long fromMs = from.ToUnixTimeMilliseconds();
            long toMs = from.AddDays(1).AddMilliseconds(-1).ToUnixTimeMilliseconds();

            List<PaymentSettlement> settlements = new List<PaymentSettlement>();
            HashSet<string> addedIds = new HashSet<string>(StringComparer.Ordinal);

            for (int page = 0; page < SettlementMaxPages; page++)
            {
                int offset = page * SettlementPageSize;
                string pageUrl = url + "?from=" + fromMs + "&to=" + toMs + "&limit=" + SettlementPageSize + "&offset=" + offset;

                PhonePeHttpResult<PhonePeSettlementResponse> response = await SendAsync<PhonePeSettlementResponse>(settings, HttpMethod.Get, pageUrl, null, ct);
                if (response.Data == null)
                {
                    return PaymentSettlementResult.Fail(SettlementError(DisplayName, response.StatusCode));
                }

                List<PhonePeSettlement> rows = response.Data.Settlements ?? new List<PhonePeSettlement>();
                foreach (PhonePeSettlement row in rows)
                {
                    if (string.IsNullOrWhiteSpace(row.SettlementId))
                    {
                        continue;
                    }

                    string settlementId = row.SettlementId.Trim();
                    if (addedIds.Contains(settlementId))
                    {
                        continue;
                    }
                    addedIds.Add(settlementId);

                    PaymentSettlement settlement = new PaymentSettlement();
                    settlement.SettlementId = settlementId;
                    settlement.Utr = row.Utr?.Trim();
                    settlement.State = row.State?.Trim().ToUpperInvariant();
                    if (row.Date > 0)
                    {
                        settlement.SettledOn = DateTimeOffset.FromUnixTimeMilliseconds(row.Date).ToOffset(IndiaOffset).DateTime;
                    }
                    settlements.Add(settlement);
                }

                if (!response.Data.HasNext || rows.Count == 0)
                {
                    break;
                }
            }
            return PaymentSettlementResult.Ok(settlements);
        }

        public override string? ReadWebhookOrderId(string body)
        {
            try
            {
                using JsonDocument document = JsonDocument.Parse(body);

                JsonElement payload;
                if (!document.RootElement.TryGetProperty("payload", out payload))
                {
                    return null;
                }

                JsonElement value;
                if (!payload.TryGetProperty("merchantOrderId", out value) || value.ValueKind != JsonValueKind.String)
                {
                    return null;
                }

                string? orderId = value.GetString();
                if (string.IsNullOrWhiteSpace(orderId) || orderId.Length > MaxOrderIdLength)
                {
                    return null;
                }
                return orderId;
            }
            catch (JsonException)
            {
                return null;
            }
            catch (Exception ex)
            {
                Logger.LogWarning(ex, "PhonePe webhook order id could not be read");
                return null;
            }
        }

        protected override bool IsValidWebhookCore(PaymentGatewaySettings settings, string? authorization, string body)
        {
            if (string.IsNullOrWhiteSpace(settings.HashKey) || string.IsNullOrWhiteSpace(authorization))
            {
                return false;
            }

            string received = authorization.Trim();
            if (received.StartsWith(WebhookPrefix, StringComparison.OrdinalIgnoreCase))
            {
                received = received.Substring(WebhookPrefix.Length).Trim();
            }

            byte[] hash = SHA256.HashData(Encoding.UTF8.GetBytes(settings.HashKey.Trim()));
            string expected = Convert.ToHexString(hash).ToLowerInvariant();

            byte[] expectedBytes = Encoding.ASCII.GetBytes(expected);
            byte[] receivedBytes = Encoding.ASCII.GetBytes(received.ToLowerInvariant());
            return CryptographicOperations.FixedTimeEquals(expectedBytes, receivedBytes);
        }

        private static PhonePeStatusAttempt? FindPaymentAttempt(List<PhonePeStatusAttempt>? attempts)
        {
            if (attempts == null || attempts.Count == 0)
            {
                return null;
            }

            foreach (PhonePeStatusAttempt attempt in attempts)
            {
                if (string.Equals(attempt.State, CompletedState, StringComparison.OrdinalIgnoreCase))
                {
                    return attempt;
                }
            }
            return attempts[attempts.Count - 1];
        }

        private static string? ReadUtr(PhonePeStatusAttempt attempt)
        {
            if (attempt.SplitInstruments == null || attempt.SplitInstruments.Count == 0)
            {
                return null;
            }

            PhonePeStatusRail? rail = attempt.SplitInstruments[0].Rail;
            if (rail == null)
            {
                return null;
            }
            if (rail.Utr != null)
            {
                return rail.Utr;
            }
            return rail.UpiTransactionId;
        }

        private async Task<PhonePeHttpResult<T>> SendAsync<T>(PaymentGatewaySettings settings, HttpMethod method, string path, object? body, CancellationToken ct) where T : class
        {
            PhonePeHttpResult<T> result = new PhonePeHttpResult<T>();
            string logPath = path.Split('?')[0];

            bool isAbsolute = IsHttpsUrl(path);
            if (!isAbsolute && string.IsNullOrWhiteSpace(Options.BaseUrl))
            {
                Logger.LogError("PhonePe BaseUrl is not configured");
                return result;
            }

            try
            {
                string? token = await GetTokenAsync(settings, ct);
                if (token == null)
                {
                    return result;
                }

                string url = path;
                if (!isAbsolute)
                {
                    url = Options.BaseUrl.TrimEnd('/') + path;
                }

                using HttpRequestMessage request = new HttpRequestMessage(method, url);
                request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
                request.Headers.TryAddWithoutValidation("Authorization", "O-Bearer " + token);
                if (body != null)
                {
                    request.Content = JsonContent.Create(body, body.GetType(), options: Json);
                }

                using CancellationTokenSource timeout = CreateTimeout(ct);
                HttpClient client = CreateClient();
                using HttpResponseMessage response = await client.SendAsync(request, timeout.Token);

                result.StatusCode = (int)response.StatusCode;

                if (response.StatusCode == HttpStatusCode.Unauthorized)
                {
                    PhonePeCachedToken? removed;
                    Tokens.TryRemove(settings.MerchantKey, out removed);
                }

                if (!response.IsSuccessStatusCode)
                {
                    Logger.LogWarning("PhonePe {Path} returned {Status}", logPath, result.StatusCode);
                    return result;
                }

                result.Data = await response.Content.ReadFromJsonAsync<T>(Json, timeout.Token);
                return result;
            }
            catch (OperationCanceledException) when (!ct.IsCancellationRequested)
            {
                Logger.LogWarning("PhonePe {Path} timed out", logPath);
                return result;
            }
            catch (HttpRequestException ex)
            {
                Logger.LogWarning(ex, "PhonePe {Path} failed", logPath);
                return result;
            }
            catch (JsonException ex)
            {
                Logger.LogWarning(ex, "PhonePe {Path} response could not be read", logPath);
                return result;
            }
        }

        private async Task<string?> GetTokenAsync(PaymentGatewaySettings settings, CancellationToken ct)
        {
            string? cachedToken = ReadCachedToken(settings.MerchantKey);
            if (cachedToken != null)
            {
                return cachedToken;
            }

            await TokenLock.WaitAsync(ct);
            try
            {
                cachedToken = ReadCachedToken(settings.MerchantKey);
                if (cachedToken != null)
                {
                    return cachedToken;
                }

                if (string.IsNullOrWhiteSpace(Options.TokenUrl))
                {
                    Logger.LogError("PhonePe TokenUrl is not configured");
                    return null;
                }

                Dictionary<string, string> form = new Dictionary<string, string>();
                form.Add("client_id", settings.MerchantKey);
                form.Add("client_version", Options.ClientVersion);
                form.Add("client_secret", settings.MerchantSalt);
                form.Add("grant_type", "client_credentials");

                using FormUrlEncodedContent content = new FormUrlEncodedContent(form);
                using CancellationTokenSource timeout = CreateTimeout(ct);
                HttpClient client = CreateClient();
                using HttpResponseMessage response = await client.PostAsync(Options.TokenUrl, content, timeout.Token);

                if (!response.IsSuccessStatusCode)
                {
                    Logger.LogWarning("PhonePe token request returned {Status}", (int)response.StatusCode);
                    return null;
                }

                PhonePeTokenResponse? token = await response.Content.ReadFromJsonAsync<PhonePeTokenResponse>(Json, timeout.Token);
                if (token == null || string.IsNullOrWhiteSpace(token.AccessToken))
                {
                    return null;
                }

                DateTimeOffset expiresAt;
                if (token.ExpiresAt > 0)
                {
                    expiresAt = DateTimeOffset.FromUnixTimeSeconds(token.ExpiresAt);
                }
                else
                {
                    expiresAt = DateTimeOffset.UtcNow.AddMinutes(DefaultTokenMinutes);
                }

                Tokens[settings.MerchantKey] = new PhonePeCachedToken(token.AccessToken, expiresAt);
                return token.AccessToken;
            }
            catch (OperationCanceledException) when (!ct.IsCancellationRequested)
            {
                Logger.LogWarning("PhonePe token request timed out");
                return null;
            }
            catch (HttpRequestException ex)
            {
                Logger.LogWarning("PhonePe token request failed: {Error}", ex.GetType().Name);
                return null;
            }
            catch (JsonException ex)
            {
                Logger.LogWarning("PhonePe token response could not be read: {Error}", ex.GetType().Name);
                return null;
            }
            finally
            {
                TokenLock.Release();
            }
        }

        private static string? ReadCachedToken(string merchantKey)
        {
            PhonePeCachedToken? cached;
            if (!Tokens.TryGetValue(merchantKey, out cached))
            {
                return null;
            }
            if (cached.ExpiresAt <= DateTimeOffset.UtcNow.AddMinutes(TokenRefreshMinutes))
            {
                return null;
            }
            return cached.Token;
        }

        private sealed class PhonePeCachedToken
        {
            public PhonePeCachedToken(string token, DateTimeOffset expiresAt)
            {
                Token = token;
                ExpiresAt = expiresAt;
            }

            public string Token { get; }
            public DateTimeOffset ExpiresAt { get; }
        }

        private sealed class PhonePeHttpResult<T> where T : class
        {
            public T? Data { get; set; }
            public int StatusCode { get; set; }
        }
    }
}
