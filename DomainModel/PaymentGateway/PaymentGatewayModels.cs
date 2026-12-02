namespace DomainModel.PaymentGateway
{
    public class PaymentGatewayOptions
    {
        public string BaseUrl { get; set; } = "";
        public int TimeoutSeconds { get; set; } = 30;
        public int OrderExpireSeconds { get; set; } = 1200;
    }

    public class PaymentGatewaySettings
    {
        public int PGID { get; set; }
        public string Gateway { get; set; } = "";
        public string? MerchantId { get; set; }
    }

    public class PaymentOrderResult
    {
        public bool Success { get; set; }
        public string? RedirectUrl { get; set; }
        public string? GatewayOrderId { get; set; }
    }

    public class PaymentOrderStatus
    {
        public const string Completed = "COMPLETED";
        public const string Failed = "FAILED";
        public const string Pending = "PENDING";

        public string State { get; set; } = Pending;
        public decimal Amount { get; set; }
        public string? TransactionId { get; set; }
        public string? PaymentMode { get; set; }
        public string? Utr { get; set; }

        public bool IsCompleted => string.Equals(State, Completed, StringComparison.OrdinalIgnoreCase);
        public bool IsFailed => string.Equals(State, Failed, StringComparison.OrdinalIgnoreCase);
    }
}
