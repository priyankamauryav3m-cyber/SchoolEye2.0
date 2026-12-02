using DomainModel.PaymentGateway;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using System.Collections.Concurrent;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace Infrastructure.PaymentGateway.PhonePe
{
    public class PhonePeService : PaymentGatewayServiceBase<PhonePeGatewaySettings, PhonePeOptions>
    {
        private static readonly ConcurrentDictionary<string, (string Token, DateTimeOffset ExpiresAt)> Tokens = new();
        private static readonly SemaphoreSlim TokenLock = new(1, 1);

        public PhonePeService(IConfiguration configuration, IHttpClientFactory httpClientFactory, ILogger<PhonePeService> logger)
            : base(configuration, httpClientFactory, logger, PhonePeOptions.SectionName)
        {
        }

        public override string GatewayName => PhonePeOptions.GatewayName;

        protected override string SettingsProcedure => "Usp_GetPhonePeGatewaySettings";

        protected override async Task<PaymentOrderResult> CreateOrderAsync(PhonePeGatewaySettings settings, string merchantOrderId, long paise,string redirectUrl, CancellationToken ct)
        {
            var body = new PhonePePayRequest
            {
                MerchantOrderId = merchantOrderId,
                Amount = paise,
                ExpireAfter = Options.OrderExpireSeconds,
                PaymentFlow = new PhonePePayFlow { Type = "PG_CHECKOUT", MerchantUrls = new PhonePePayUrls { RedirectUrl = redirectUrl } }
            };

            var response = await SendAsync<PhonePePayResponse>(settings, HttpMethod.Post, "/checkout/v2/pay", body, ct);
            if (response == null || !IsHttpsUrl(response.RedirectUrl))
            {
                Logger.LogWarning("PhonePe order {OrderId} was not created", merchantOrderId);
                return new PaymentOrderResult();
            }

            return new PaymentOrderResult { Success = true, RedirectUrl = response.RedirectUrl, GatewayOrderId = response.OrderId };
        }

        protected override async Task<PaymentOrderStatus?> GetOrderStatusAsync(PhonePeGatewaySettings settings, string merchantOrderId, CancellationToken ct)
        {
            var response = await SendAsync<PhonePeStatusResponse>(settings, HttpMethod.Get,
                $"/checkout/v2/order/{Uri.EscapeDataString(merchantOrderId)}/status?details=false", null, ct);
            if (response == null || string.IsNullOrWhiteSpace(response.State))
                return null;

            var attempt = response.PaymentDetails?.FirstOrDefault(p => string.Equals(p.State, "COMPLETED", StringComparison.OrdinalIgnoreCase))
                          ?? response.PaymentDetails?.LastOrDefault();
            var rail = attempt?.SplitInstruments?.FirstOrDefault()?.Rail;

            return new PaymentOrderStatus
            {
                State = response.State.ToUpperInvariant(),
                Amount = FromPaise(response.Amount),
                TransactionId = attempt?.TransactionId,
                PaymentMode = attempt?.PaymentMode,
                Utr = rail?.Utr ?? rail?.UpiTransactionId
            };
        }

        public override string? ReadWebhookOrderId(string body)
        {
            try
            {
                using var doc = JsonDocument.Parse(body);
                var id = doc.RootElement.TryGetProperty("payload", out var payload)
                         && payload.TryGetProperty("merchantOrderId", out var value) && value.ValueKind == JsonValueKind.String
                    ? value.GetString()
                    : null;
                return string.IsNullOrWhiteSpace(id) || id.Length > 100 ? null : id;
            }
            catch (JsonException)
            {
                return null;
            }
        }

        protected override bool IsValidWebhook(PhonePeGatewaySettings settings, string? authorization, string body)
        {
            if (string.IsNullOrWhiteSpace(settings.WebhookCredential) || string.IsNullOrWhiteSpace(authorization))
                return false;

            var received = authorization.Trim();
            if (received.StartsWith("SHA256 ", StringComparison.OrdinalIgnoreCase))
                received = received[7..].Trim();

            var expected = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(settings.WebhookCredential.Trim())));
            return CryptographicOperations.FixedTimeEquals(
                Encoding.ASCII.GetBytes(expected.ToLowerInvariant()),
                Encoding.ASCII.GetBytes(received.ToLowerInvariant()));
        }

        private async Task<T?> SendAsync<T>(PhonePeGatewaySettings settings, HttpMethod method, string path, object? body, CancellationToken ct) where T : class
        {
            if (string.IsNullOrWhiteSpace(Options.BaseUrl))
            {
                Logger.LogError("PhonePe BaseUrl is not configured");
                return null;
            }

            try
            {
                var token = await GetTokenAsync(settings, ct);
                if (token == null)
                    return null;

                using var request = new HttpRequestMessage(method, Options.BaseUrl.TrimEnd('/') + path);
                request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
                request.Headers.TryAddWithoutValidation("Authorization", "O-Bearer " + token);
                if (body != null)
                    request.Content = new StringContent(JsonSerializer.Serialize(body, Json), Encoding.UTF8, "application/json");

                using var timeout = CreateTimeout(ct);
                var client = HttpClientFactory.CreateClient(PhonePeOptions.HttpClientName);
                using var response = await client.SendAsync(request, timeout.Token);
                var text = await response.Content.ReadAsStringAsync(timeout.Token);

                if (response.StatusCode == System.Net.HttpStatusCode.Unauthorized)
                    Tokens.TryRemove(settings.ClientId, out _);

                if (!response.IsSuccessStatusCode)
                {
                    Logger.LogWarning("PhonePe {Path} returned {Status}", path.Split('?')[0], (int)response.StatusCode);
                    return null;
                }
                return JsonSerializer.Deserialize<T>(text, Json);
            }
            catch (OperationCanceledException) when (!ct.IsCancellationRequested)
            {
                Logger.LogWarning("PhonePe {Path} timed out", path.Split('?')[0]);
                return null;
            }
            catch (Exception ex) when (ex is HttpRequestException or JsonException)
            {
                Logger.LogWarning(ex, "PhonePe {Path} failed", path.Split('?')[0]);
                return null;
            }
        }

        private async Task<string?> GetTokenAsync(PhonePeGatewaySettings settings, CancellationToken ct)
        {
            if (Tokens.TryGetValue(settings.ClientId, out var cached) && cached.ExpiresAt > DateTimeOffset.UtcNow.AddMinutes(5))
                return cached.Token;

            await TokenLock.WaitAsync(ct);
            try
            {
                if (Tokens.TryGetValue(settings.ClientId, out cached) && cached.ExpiresAt > DateTimeOffset.UtcNow.AddMinutes(5))
                    return cached.Token;

                if (string.IsNullOrWhiteSpace(Options.TokenUrl))
                {
                    Logger.LogError("PhonePe TokenUrl is not configured");
                    return null;
                }

                using var content = new FormUrlEncodedContent(new Dictionary<string, string>
                {
                    ["client_id"] = settings.ClientId,
                    ["client_version"] = settings.ClientVersion,
                    ["client_secret"] = settings.ClientSecret,
                    ["grant_type"] = "client_credentials"
                });

                using var timeout = CreateTimeout(ct);
                var client = HttpClientFactory.CreateClient(PhonePeOptions.HttpClientName);
                using var response = await client.PostAsync(Options.TokenUrl, content, timeout.Token);
                if (!response.IsSuccessStatusCode)
                {
                    Logger.LogWarning("PhonePe token request returned {Status}", (int)response.StatusCode);
                    return null;
                }

                var token = JsonSerializer.Deserialize<PhonePeTokenResponse>(await response.Content.ReadAsStringAsync(timeout.Token), Json);
                if (string.IsNullOrWhiteSpace(token?.AccessToken))
                    return null;

                var expiresAt = token.ExpiresAt > 0
                    ? DateTimeOffset.FromUnixTimeSeconds(token.ExpiresAt)
                    : DateTimeOffset.UtcNow.AddMinutes(30);
                Tokens[settings.ClientId] = (token.AccessToken, expiresAt);
                return token.AccessToken;
            }
            catch (Exception ex) when (ex is HttpRequestException or JsonException or OperationCanceledException && !ct.IsCancellationRequested)
            {
                Logger.LogWarning("PhonePe token request failed: {Error}", ex.GetType().Name);
                return null;
            }
            finally
            {
                TokenLock.Release();
            }
        }
    }
}
