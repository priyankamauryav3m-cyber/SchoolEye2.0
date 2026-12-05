using System.Text.Json.Serialization;

namespace DomainModel.PaymentGateway
{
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

    public class PhonePeSettlementResponse
    {
        public List<PhonePeSettlement>? Settlements { get; set; }
        public bool HasNext { get; set; }
    }

    public class PhonePeSettlement
    {
        public string? State { get; set; }
        public string? SettlementId { get; set; }
        public string? Utr { get; set; }
        public long Date { get; set; }
    }
}
