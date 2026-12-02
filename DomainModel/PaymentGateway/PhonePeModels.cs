using System.Text.Json.Serialization;

namespace DomainModel.PaymentGateway
{
    public class PhonePeOptions : PaymentGatewayOptions
    {
        public const string SectionName = "PhonePe";
        public const string HttpClientName = "PhonePe";
        public const string GatewayName = "PHONEPE";

        public string TokenUrl { get; set; } = "";
    }

    public class PhonePeGatewaySettings : PaymentGatewaySettings
    {
        public string ClientId { get; set; } = "";
        public string ClientSecret { get; set; } = "";
        public string ClientVersion { get; set; } = "1";
        public string? WebhookCredential { get; set; }
    }

    public class PhonePeTokenResponse
    {
        [JsonPropertyName("access_token")] public string? AccessToken { get; set; }
        [JsonPropertyName("expires_at")] public long ExpiresAt { get; set; }
    }

    public class PhonePePayRequest
    {
        [JsonPropertyName("merchantOrderId")] public string MerchantOrderId { get; set; } = "";
        [JsonPropertyName("amount")] public long Amount { get; set; }
        [JsonPropertyName("expireAfter")] public int ExpireAfter { get; set; }
        [JsonPropertyName("paymentFlow")] public PhonePePayFlow PaymentFlow { get; set; } = new();
    }

    public class PhonePePayFlow
    {
        [JsonPropertyName("type")] public string Type { get; set; } = "PG_CHECKOUT";
        [JsonPropertyName("merchantUrls")] public PhonePePayUrls MerchantUrls { get; set; } = new();
    }

    public class PhonePePayUrls
    {
        [JsonPropertyName("redirectUrl")] public string RedirectUrl { get; set; } = "";
    }

    public class PhonePePayResponse
    {
        public string? OrderId { get; set; }
        public string? State { get; set; }
        public string? RedirectUrl { get; set; }
    }

    public class PhonePeStatusResponse
    {
        public string? OrderId { get; set; }
        public string? State { get; set; }
        public long Amount { get; set; }
        public List<PhonePeStatusAttempt>? PaymentDetails { get; set; }
    }

    public class PhonePeStatusAttempt
    {
        public string? PaymentMode { get; set; }
        public string? TransactionId { get; set; }
        public string? State { get; set; }
        public List<PhonePeStatusSplit>? SplitInstruments { get; set; }
    }

    public class PhonePeStatusSplit
    {
        public PhonePeStatusRail? Rail { get; set; }
    }

    public class PhonePeStatusRail
    {
        public string? Utr { get; set; }
        public string? UpiTransactionId { get; set; }
    }
}
