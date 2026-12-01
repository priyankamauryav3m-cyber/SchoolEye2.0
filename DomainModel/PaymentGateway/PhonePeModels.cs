namespace DomainModel.PaymentGateway
{
    // appsettings "PhonePe": only urls / timeouts. Credentials come from V3M_FIN_PaymentGateway (Usp_GetPhonePeGatewaySettings).
    public class PhonePeOptions
    {
        public const string SectionName = "PhonePe";
        public const string HttpClientName = "PhonePe";
        public const string GatewayName = "PHONEPE";

        // sandbox: https://api-preprod.phonepe.com/apis/pg-sandbox/v1/oauth/token
        // live:    https://api.phonepe.com/apis/identity-manager/v1/oauth/token
        public string TokenUrl { get; set; } = "";
        // sandbox: https://api-preprod.phonepe.com/apis/pg-sandbox   live: https://api.phonepe.com/apis/pg
        public string BaseUrl { get; set; } = "";
        public int TimeoutSeconds { get; set; } = 30;
        // PhonePe pay page is open for this long
        public int OrderExpireSeconds { get; set; } = 1200;
    }

    public class PhonePeGatewaySettings
    {
        public int PGID { get; set; }
        public string? MerchantId { get; set; }
        public string ClientId { get; set; } = "";
        public string ClientSecret { get; set; } = "";
        public string ClientVersion { get; set; } = "1";
        // "username:password" of the webhook (PhonePe sends SHA256 of it in the Authorization header)
        public string? WebhookCredential { get; set; }
    }

    public class PhonePeCreateOrderResult
    {
        public bool Success { get; set; }
        public string? RedirectUrl { get; set; }
        public string? PhonePeOrderId { get; set; }
    }

    public class PhonePeOrderStatus
    {
        // COMPLETED / FAILED / PENDING
        public string State { get; set; } = "";
        public long AmountPaise { get; set; }
        public string? TransactionId { get; set; }
        public string? PaymentMode { get; set; }
        public string? Utr { get; set; }

        public bool IsCompleted => string.Equals(State, "COMPLETED", StringComparison.OrdinalIgnoreCase);
        public bool IsFailed => string.Equals(State, "FAILED", StringComparison.OrdinalIgnoreCase);
    }
}
