using System.Text.Json.Serialization;

namespace DomainModel.PaymentGateway
{
    public class PaytmInitiateBody
    {
        [JsonPropertyName("requestType")] public string RequestType { get; set; } = "Payment";
        [JsonPropertyName("mid")] public string Mid { get; set; } = "";
        [JsonPropertyName("websiteName")] public string WebsiteName { get; set; } = "";
        [JsonPropertyName("orderId")] public string OrderId { get; set; } = "";
        [JsonPropertyName("callbackUrl")] public string CallbackUrl { get; set; } = "";
        [JsonPropertyName("txnAmount")] public PaytmAmount TxnAmount { get; set; } = new();
        [JsonPropertyName("userInfo")] public PaytmUserInfo UserInfo { get; set; } = new();
    }

    public class PaytmAmount
    {
        [JsonPropertyName("value")] public string Value { get; set; } = "";
        [JsonPropertyName("currency")] public string Currency { get; set; } = "INR";
    }

    public class PaytmUserInfo
    {
        [JsonPropertyName("custId")] public string CustId { get; set; } = "";
    }

    public class PaytmStatusBody
    {
        [JsonPropertyName("mid")] public string Mid { get; set; } = "";
        [JsonPropertyName("orderId")] public string OrderId { get; set; } = "";
    }

    public class PaytmResponse<T>
    {
        [JsonPropertyName("body")] public T? Body { get; set; }
    }

    public class PaytmResultInfo
    {
        [JsonPropertyName("resultStatus")] public string? ResultStatus { get; set; }
        [JsonPropertyName("resultCode")] public string? ResultCode { get; set; }
        [JsonPropertyName("resultMsg")] public string? ResultMsg { get; set; }
    }

    public class PaytmInitiateResult
    {
        [JsonPropertyName("resultInfo")] public PaytmResultInfo? ResultInfo { get; set; }
        [JsonPropertyName("txnToken")] public string? TxnToken { get; set; }
    }

    public class PaytmStatusResult
    {
        [JsonPropertyName("resultInfo")] public PaytmResultInfo? ResultInfo { get; set; }
        [JsonPropertyName("txnId")] public string? TxnId { get; set; }
        [JsonPropertyName("bankTxnId")] public string? BankTxnId { get; set; }
        [JsonPropertyName("orderId")] public string? OrderId { get; set; }
        [JsonPropertyName("txnAmount")] public string? TxnAmount { get; set; }
        [JsonPropertyName("paymentMode")] public string? PaymentMode { get; set; }
    }
}
