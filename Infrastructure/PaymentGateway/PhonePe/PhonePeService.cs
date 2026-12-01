using ApplicationInterface.PaymentGateway;
using Dapper;
using DomainModel.PaymentGateway;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using System.Collections.Concurrent;
using System.Data;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Infrastructure.PaymentGateway.PhonePe
{
    
    public class PhonePeService : IPhonePeService
    {
        private readonly string _connectionString;
        private readonly IHttpClientFactory _httpClientFactory;
        private readonly PhonePeOptions _options;
        private readonly ILogger<PhonePeService> _logger;

        // access token per client id, reused till 5 minutes before it expires
        private static readonly ConcurrentDictionary<string, (string Token, DateTimeOffset ExpiresAt)> Tokens = new();
        private static readonly SemaphoreSlim TokenLock = new(1, 1);

        private static readonly JsonSerializerOptions Json = new()
        {
            PropertyNameCaseInsensitive = true,
            DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull
        };

        public PhonePeService(IConfiguration configuration, IHttpClientFactory httpClientFactory, ILogger<PhonePeService> logger)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
                ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
            _httpClientFactory = httpClientFactory;
            _logger = logger;
            _options = configuration.GetSection(PhonePeOptions.SectionName).Get<PhonePeOptions>() ?? new PhonePeOptions();
        }

        public async Task<PhonePeGatewaySettings?> GetSettingsAsync(string groupCode, string branchCode)
        {
            if (string.IsNullOrWhiteSpace(groupCode) || string.IsNullOrWhiteSpace(branchCode))
                return null;

            using var con = new SqlConnection(_connectionString);
            return await con.QueryFirstOrDefaultAsync<PhonePeGatewaySettings>("Usp_GetPhonePeGatewaySettings",
                new { GroupCode = groupCode.Trim(), BranchCode = branchCode.Trim() },
                commandType: CommandType.StoredProcedure);
        }

        public async Task<PhonePeCreateOrderResult> CreateOrderAsync(PhonePeGatewaySettings settings, string merchantOrderId, decimal amount,
            string redirectUrl, CancellationToken ct = default)
        {
            var paise = (long)Math.Round(amount * 100m, MidpointRounding.AwayFromZero);
            if (paise < 100 || string.IsNullOrWhiteSpace(merchantOrderId))
                return new PhonePeCreateOrderResult();

            var body = new PayRequest
            {
                MerchantOrderId = merchantOrderId,
                Amount = paise,
                ExpireAfter = _options.OrderExpireSeconds,
                PaymentFlow = new PayFlow { Type = "PG_CHECKOUT", MerchantUrls = new PayUrls { RedirectUrl = redirectUrl } }
            };

            var response = await SendAsync<PayResponse>(settings, HttpMethod.Post, "/checkout/v2/pay", body, ct);
            if (response == null || string.IsNullOrWhiteSpace(response.RedirectUrl)
                || !Uri.TryCreate(response.RedirectUrl, UriKind.Absolute, out var payPage) || payPage.Scheme != Uri.UriSchemeHttps)
            {
                _logger.LogWarning("PhonePe order {OrderId} was not created", merchantOrderId);
                return new PhonePeCreateOrderResult();
            }

            return new PhonePeCreateOrderResult { Success = true, RedirectUrl = response.RedirectUrl, PhonePeOrderId = response.OrderId };
        }

        public async Task<PhonePeOrderStatus?> GetOrderStatusAsync(PhonePeGatewaySettings settings, string merchantOrderId, CancellationToken ct = default)
        {
            if (string.IsNullOrWhiteSpace(merchantOrderId))
                return null;

            var response = await SendAsync<StatusResponse>(settings, HttpMethod.Get,
                $"/checkout/v2/order/{Uri.EscapeDataString(merchantOrderId)}/status?details=false", null, ct);
            if (response == null || string.IsNullOrWhiteSpace(response.State))
                return null;

            // the attempt that completed the order (else the latest attempt)
            var attempt = response.PaymentDetails?.FirstOrDefault(p => string.Equals(p.State, "COMPLETED", StringComparison.OrdinalIgnoreCase))
                          ?? response.PaymentDetails?.LastOrDefault();
            var rail = attempt?.SplitInstruments?.FirstOrDefault()?.Rail;

            return new PhonePeOrderStatus
            {
                State = response.State.ToUpperInvariant(),
                AmountPaise = response.Amount,
                TransactionId = attempt?.TransactionId,
                PaymentMode = attempt?.PaymentMode,
                Utr = rail?.Utr ?? rail?.UpiTransactionId
            };
        }

        public bool IsValidWebhook(PhonePeGatewaySettings settings, string? authorization)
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

        // ---------------- http ----------------

        private async Task<T?> SendAsync<T>(PhonePeGatewaySettings settings, HttpMethod method, string path, object? body, CancellationToken ct) where T : class
        {
            if (string.IsNullOrWhiteSpace(_options.BaseUrl))
            {
                _logger.LogError("PhonePe BaseUrl is not configured");
                return null;
            }

            try
            {
                var token = await GetTokenAsync(settings, ct);
                if (token == null)
                    return null;

                using var request = new HttpRequestMessage(method, _options.BaseUrl.TrimEnd('/') + path);
                request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
                request.Headers.TryAddWithoutValidation("Authorization", "O-Bearer " + token);
                if (body != null)
                    request.Content = new StringContent(JsonSerializer.Serialize(body, Json), Encoding.UTF8, "application/json");

                using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
                timeout.CancelAfter(TimeSpan.FromSeconds(Math.Clamp(_options.TimeoutSeconds, 5, 120)));

                var client = _httpClientFactory.CreateClient(PhonePeOptions.HttpClientName);
                using var response = await client.SendAsync(request, timeout.Token);
                var text = await response.Content.ReadAsStringAsync(timeout.Token);

                if (response.StatusCode == System.Net.HttpStatusCode.Unauthorized)
                    Tokens.TryRemove(settings.ClientId, out _);

                if (!response.IsSuccessStatusCode)
                {
                    // body is not logged: it can carry order details
                    _logger.LogWarning("PhonePe {Path} returned {Status}", path.Split('?')[0], (int)response.StatusCode);
                    return null;
                }
                return JsonSerializer.Deserialize<T>(text, Json);
            }
            catch (OperationCanceledException) when (!ct.IsCancellationRequested)
            {
                _logger.LogWarning("PhonePe {Path} timed out", path.Split('?')[0]);
                return null;
            }
            catch (Exception ex) when (ex is HttpRequestException or JsonException)
            {
                _logger.LogWarning(ex, "PhonePe {Path} failed", path.Split('?')[0]);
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

                if (string.IsNullOrWhiteSpace(_options.TokenUrl))
                {
                    _logger.LogError("PhonePe TokenUrl is not configured");
                    return null;
                }

                using var content = new FormUrlEncodedContent(new Dictionary<string, string>
                {
                    ["client_id"] = settings.ClientId,
                    ["client_version"] = settings.ClientVersion,
                    ["client_secret"] = settings.ClientSecret,
                    ["grant_type"] = "client_credentials"
                });

                using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
                timeout.CancelAfter(TimeSpan.FromSeconds(Math.Clamp(_options.TimeoutSeconds, 5, 120)));

                var client = _httpClientFactory.CreateClient(PhonePeOptions.HttpClientName);
                using var response = await client.PostAsync(_options.TokenUrl, content, timeout.Token);
                if (!response.IsSuccessStatusCode)
                {
                    _logger.LogWarning("PhonePe token request returned {Status}", (int)response.StatusCode);
                    return null;
                }

                var token = JsonSerializer.Deserialize<TokenResponse>(await response.Content.ReadAsStringAsync(timeout.Token), Json);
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
                _logger.LogWarning("PhonePe token request failed: {Error}", ex.GetType().Name);
                return null;
            }
            finally
            {
                TokenLock.Release();
            }
        }

        // ---------------- PhonePe json ----------------

        private sealed class TokenResponse
        {
            [JsonPropertyName("access_token")] public string? AccessToken { get; set; }
            [JsonPropertyName("expires_at")] public long ExpiresAt { get; set; }
        }

        private sealed class PayRequest
        {
            [JsonPropertyName("merchantOrderId")] public string MerchantOrderId { get; set; } = "";
            [JsonPropertyName("amount")] public long Amount { get; set; }
            [JsonPropertyName("expireAfter")] public int ExpireAfter { get; set; }
            [JsonPropertyName("paymentFlow")] public PayFlow PaymentFlow { get; set; } = new();
        }

        private sealed class PayFlow
        {
            [JsonPropertyName("type")] public string Type { get; set; } = "PG_CHECKOUT";
            [JsonPropertyName("merchantUrls")] public PayUrls MerchantUrls { get; set; } = new();
        }

        private sealed class PayUrls
        {
            [JsonPropertyName("redirectUrl")] public string RedirectUrl { get; set; } = "";
        }

        private sealed class PayResponse
        {
            public string? OrderId { get; set; }
            public string? State { get; set; }
            public string? RedirectUrl { get; set; }
        }

        private sealed class StatusResponse
        {
            public string? OrderId { get; set; }
            public string? State { get; set; }
            public long Amount { get; set; }
            public List<StatusAttempt>? PaymentDetails { get; set; }
        }

        private sealed class StatusAttempt
        {
            public string? PaymentMode { get; set; }
            public string? TransactionId { get; set; }
            public string? State { get; set; }
            public List<StatusSplit>? SplitInstruments { get; set; }
        }

        private sealed class StatusSplit
        {
            public StatusRail? Rail { get; set; }
        }

        private sealed class StatusRail
        {
            public string? Utr { get; set; }
            public string? UpiTransactionId { get; set; }
        }
    }
}
