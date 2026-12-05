namespace DomainModel.PaymentGateway
{
    public static class PaymentGatewayName
    {
        public const string HttpClientName = "PaymentGateway";
        public const string PhonePe = "PHONEPE";
        public const string PhonePeOld = "PHONEPAY";
        public const string Paytm = "PAYTM";
        public const string PaytmReturnKeyTag = "PTMR";
    }

    public class PaymentGatewayOptions
    {
        public string BaseUrl { get; set; } = "";
        public string TokenUrl { get; set; } = "";
        public string CheckoutUrl { get; set; } = "";
        public string CallbackUrl { get; set; } = "";
        public string ClientVersion { get; set; } = "1";
        public int TimeoutSeconds { get; set; } = 30;
        public int OrderExpireSeconds { get; set; } = 1200;
    }

    public class PaymentGatewaySettings
    {
        public int PGID { get; set; }
        public string Gateway { get; set; } = "";
        public string? GatewayType { get; set; }
        public string? GatewayUrl { get; set; }
        public string? VerifyUrl { get; set; }
        public string? MerchantId { get; set; }
        public string MerchantKey { get; set; } = "";
        public string MerchantSalt { get; set; } = "";
        public string? HashKey { get; set; }
        public string? ProductId { get; set; }
        public string? SettlementUrl { get; set; }
        public bool IsSettlementProcess { get; set; }
    }

    public class PaymentSettlement
    {
        public string SettlementId { get; set; } = "";
        public string? Utr { get; set; }
        public string? State { get; set; }
        public DateTime? SettledOn { get; set; }
        public string? OrderId { get; set; }
        public string? PaymentMode { get; set; }
    }

    public class PaymentSettlementResult
    {
        public bool Success { get; set; }
        public string? Error { get; set; }
        public List<PaymentSettlement> Items { get; set; } = new();

        public static PaymentSettlementResult Fail(string error) => new() { Error = error };
        public static PaymentSettlementResult Ok(List<PaymentSettlement> items) => new() { Success = true, Items = items };
    }

    public static class PaymentFeeType
    {
        public const string RegistrationFee = "REGFEE";
        public const string AdmissionFee = "ADMFEE";
        public const string AlumniFee = "ALUMNIFEE";
        public const string OptionalFee = "OPTFEE";
        public const string TuitionFee = "TUTIONFEE";
        public const string SummerActivity = "SUMMERACTIVITY";
    }

    public class PaymentGatewayFeeRequest
    {
        public string GroupCode { get; set; } = "";
        public string BranchCode { get; set; } = "";
        public string FeeType { get; set; } = "";
        public long SessionId { get; set; }
        public long StudentId { get; set; }
        public string? Gateway { get; set; }
    }

    public class PaymentGatewayOption
    {
        public string Gateway { get; set; } = "";
        public string DisplayName { get; set; } = "";
    }

    public static class PaymentGatewayInput
    {
        public const string Pattern = "^[A-Za-z0-9_]{1,20}$";
        public const string Message = "Please select a payment method.";
    }

    public class PaymentGatewayForFee
    {
        public int PGID { get; set; }
        public string Gateway { get; set; } = "";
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
