using System;
using System.Collections.Generic;
using System.ComponentModel.DataAnnotations;
using System.Linq;
using System.Text.Json.Serialization;

namespace DomainModel.SchoolAdmin
{
    // search of V3M_FIN_GetOnlineTransForSummerActivity
    public class OnlineTransSummerActivitySearch
    {
        [Required(ErrorMessage = "Group is required.")]
        [StringLength(10)]
        public string? GroupCode { get; set; }

        [Required(ErrorMessage = "Branch is required.")]
        [StringLength(10)]
        public string? BranchCode { get; set; }

        // 0 = all sessions
        [Range(0, long.MaxValue)]
        public long SessionId { get; set; }

        // empty = all gateways
        [StringLength(50)]
        public string? PaymentGateway { get; set; }

        [StringLength(100)]
        public string? OrderId { get; set; }

        // -2 all, 0 initiated, 1 successful, 2 failed
        [Range(-2, 2)]
        public int TransStatus { get; set; } = -2;

        public DateTime? TransFromDate { get; set; }
        public DateTime? TransToDate { get; set; }

        [StringLength(30)]
        public string? TransType { get; set; } = OnlineTransSummerActivityRow.SummerActivityFeeType;
    }

    public class OnlineTransSummerActivityRow
    {
        public const string SummerActivityFeeType = "SUMMERACTIVITY";

        public string? TransId { get; set; }
        public string? BankTransId { get; set; }
        public int? OAId { get; set; }
        public int? ActivityId { get; set; }
        public string? ActivityName { get; set; }
        public string? StudentName { get; set; }
        public string? ContactNo { get; set; }
        public decimal? Amount { get; set; }
        public DateTime? TransDate { get; set; }
        public string? FeeType { get; set; }
        public string? PaymentGateway { get; set; }
        public string? ModeOfPayment { get; set; }
        public int TransStatus { get; set; }
        public string? StatusName { get; set; }
        public long? SessionId { get; set; }
    }

    public class OnlineTransVerifyRequest
    {
        public const int MaxRefNos = 50;

        [Required(ErrorMessage = "Group is required.")]
        [StringLength(10)]
        public string? GroupCode { get; set; }

        [Required(ErrorMessage = "Branch is required.")]
        [StringLength(10)]
        public string? BranchCode { get; set; }

        [Required(ErrorMessage = "Please select at least one transaction.")]
        [MinLength(1, ErrorMessage = "Please select at least one transaction.")]
        [MaxLength(MaxRefNos, ErrorMessage = "You can verify up to 50 transactions at a time.")]
        public List<string> RefNos { get; set; } = new();
    }

    // GetOnlineSummerActivityDetailsByRefNo (transaction columns only)
    public class OnlineTransVerifyOrder
    {
        public const string SummerActivityTransType = "SummerActivity";

        public string GroupCode { get; set; } = "";
        public string BranchCode { get; set; } = "";
        public long SessionId { get; set; }
        public int StudentId { get; set; }
        public string RefNo { get; set; } = "";
        public decimal Amount { get; set; }
    }

    public class OnlineTransVerifyRow
    {
        public const string Successful = "Successful";
        public const string Failed = "Failed";
        public const string Pending = "Pending";
        public const string Skipped = "Skipped";

        public string? RefNo { get; set; }
        public string Result { get; set; } = Skipped;
        public string? Message { get; set; }

        [JsonIgnore]
        public int SaveStatus { get; set; }
        [JsonIgnore]
        public string? TransId { get; set; }
        [JsonIgnore]
        public string? ModeOfPayment { get; set; }
        [JsonIgnore]
        public string? UTRNo { get; set; }
    }

    public class OnlineTransVerifyResult
    {
        public List<OnlineTransVerifyRow> Rows { get; set; } = new();
        public int Successful => Rows.Count(x => x.Result == OnlineTransVerifyRow.Successful);
        public int Failed => Rows.Count(x => x.Result == OnlineTransVerifyRow.Failed);
        public int Pending => Rows.Count(x => x.Result == OnlineTransVerifyRow.Pending);
        public int Skipped => Rows.Count(x => x.Result == OnlineTransVerifyRow.Skipped);
    }

    public class OnlineTransSettleRow
    {
        public string Gateway { get; set; } = "";
        public bool Success { get; set; }
        public int DaysSettled { get; set; }
        public int SettlementsSaved { get; set; }
        public string? Message { get; set; }
    }

    public class OnlineTransSettleResult
    {
        public List<OnlineTransSettleRow> Rows { get; set; } = new();
    }

    // V3M_FIN_GetOnlineTrans @CallFor = 'Print'
    public class OnlineTransPrintRow
    {
        public string? TransId { get; set; }
        public string? StudentNo { get; set; }
        public string? StudentName { get; set; }
        public decimal? Amount { get; set; }
        public string? TransDate { get; set; }
        public string? FeeType { get; set; }
        public string? Status { get; set; }
        public string? IsSettled { get; set; }
    }

    public class PaymentGatewaySearch
    {
        [Required(ErrorMessage = "Group is required.")]
        [StringLength(10)]
        public string? GroupCode { get; set; }

        [Required(ErrorMessage = "Branch is required.")]
        [StringLength(10)]
        public string? BranchCode { get; set; }
    }
}
