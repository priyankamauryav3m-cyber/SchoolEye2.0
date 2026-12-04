using DomainModel.PaymentGateway;
using System.ComponentModel.DataAnnotations;

namespace DomainModel.OnlinePayment
{
    public class OptionalFeeSchoolRequest
    {
        [Required(ErrorMessage = "This payment link is not valid.")]
        [StringLength(500, ErrorMessage = "This payment link is not valid.")]
        public string? SchoolKey { get; set; }
    }

    public class OptionalFeeSchoolInfo
    {
        public string SchoolName { get; set; } = "";
        public string? Address { get; set; }
        public string? Phone { get; set; }
        public string? Email { get; set; }
    }

    public class OptionalFeeLoginRequest : OptionalFeeSchoolRequest
    {
        [Required(ErrorMessage = "Please enter the admission number.")]
        [StringLength(50, ErrorMessage = "Please enter a valid admission number.")]
        [RegularExpression(@"^[A-Za-z0-9/\-_]+$", ErrorMessage = "Please enter a valid admission number.")]
        public string? AdmissionNo { get; set; }

        [Required(ErrorMessage = "Please enter the date of birth.")]
        public DateTime? DateOfBirth { get; set; }
    }

    public class OptionalFeeLoginResult
    {
        public string Key { get; set; } = "";
    }

    public class OptionalFeeKeyRequest
    {
        [Required(ErrorMessage = "Your session has expired. Please login again.")]
        [StringLength(1000, ErrorMessage = "Your session has expired. Please login again.")]
        public string? Key { get; set; }
    }

    public class OptionalFeePayRequest : OptionalFeeKeyRequest
    {
        [Required(ErrorMessage = "Please select at least one fee head.")]
        [MinLength(1, ErrorMessage = "Please select at least one fee head.")]
        [MaxLength(100, ErrorMessage = "Too many fee heads selected.")]
        public List<int> HeadIds { get; set; } = new();

        [Required(ErrorMessage = PaymentGatewayInput.Message)]
        [RegularExpression(PaymentGatewayInput.Pattern, ErrorMessage = PaymentGatewayInput.Message)]
        public string? Gateway { get; set; }
    }

    public class OptionalFeeVerifyRequest : OptionalFeeKeyRequest
    {
        [Required(ErrorMessage = "Order was not found.")]
        [StringLength(50, ErrorMessage = "Order was not found.")]
        [RegularExpression(@"^[A-Za-z0-9_\-]+$", ErrorMessage = "Order was not found.")]
        public string? OrderId { get; set; }
    }

    public class OnlinePaymentStudent
    {
        public long StudentId { get; set; }
        public string? StudentNo { get; set; }
        public long SessionId { get; set; }
        public string? SessionName { get; set; }
        public string? ControlNo { get; set; }
        public string? StudentName { get; set; }
        public string? ClassCode { get; set; }
        public string? ClassName { get; set; }
        public int? SectionId { get; set; }
        public string? SectionName { get; set; }
        public string? ClassSection { get; set; }
        public int? ClassOrder { get; set; }
        public string? PeriodType { get; set; }
        public string? FatherName { get; set; }
        public string? MotherName { get; set; }
        public string? FatherContactNo { get; set; }
        public string? FatherEMail { get; set; }
        public int? SocietyId { get; set; }
        public string? StudentStatus { get; set; }
        public decimal PreviousBalance { get; set; }
        public string? StudentAddress { get; set; }
        public decimal LateFee { get; set; }
        public decimal StudentBalance { get; set; }
        public int SiblingCount { get; set; }
    }

    public class OptionalFeeStudent
    {
        public string? AdmissionNo { get; set; }
        public string? StudentName { get; set; }
        public string? FatherName { get; set; }
        public string? Email { get; set; }
        public string? ContactNo { get; set; }
        public string? ClassSection { get; set; }
        public string? SessionName { get; set; }
    }

    public class OptionalFeeHead
    {
        public int ActGroupFeeHeadID { get; set; }
        public int OptFeeGroupId { get; set; }
        public string? ActivityGroupName { get; set; }
        public int FeeHeadId { get; set; }
        public string? FeeHeadName { get; set; }
        public decimal Amount { get; set; }
        public DateTime? TillDate { get; set; }
        public bool IsFeePaid { get; set; }
        public bool IsExpired { get; set; }
    }

    public class OptionalFeeInfo
    {
        public OptionalFeeSchoolInfo School { get; set; } = new();
        public OptionalFeeStudent Student { get; set; } = new();
        public List<OptionalFeeHead> Heads { get; set; } = new();
        public List<PaymentGatewayOption> Gateways { get; set; } = new();
        public bool IsOnlinePaymentAvailable => Gateways.Count > 0;
    }

    public class OptionalFeeGatewayStart
    {
        public string? RedirectUrl { get; set; }
    }

    public class OptionalFeeOnlineOrder
    {
        public string GroupCode { get; set; } = "";
        public string BranchCode { get; set; } = "";
        public long SessionId { get; set; }
        public long StudentId { get; set; }
        public string RefNo { get; set; } = "";
        public decimal Amount { get; set; }
        public int Status { get; set; }
        public string? PaymentGateway { get; set; }
    }

    public class OptionalFeeReceiptItem
    {
        public int OptFeeGroupId { get; set; }
        public string? ActivityGroupName { get; set; }
        public string? FeeHeadName { get; set; }
        public decimal Amount { get; set; }
    }

    public class OptionalFeeReceipt
    {
        public string? SchoolName { get; set; }
        public string? StudentName { get; set; }
        public string? AdmissionNo { get; set; }
        public string? ClassSection { get; set; }
        public string? OrderId { get; set; }
        public string? TransactionId { get; set; }
        public string? UtrNo { get; set; }
        public string? PaymentMode { get; set; }
        public DateTime? PaidOn { get; set; }
        public decimal Amount { get; set; }
        public List<OptionalFeeReceiptItem> Items { get; set; } = new();
    }

    public class OptionalFeeVerifyResult
    {
        public string Status { get; set; } = "PENDING";
        public OptionalFeeReceipt? Receipt { get; set; }
    }

    public class OptionalFeeLinkRequest
    {
        [Required(ErrorMessage = "Group / branch not found.")]
        [StringLength(10)]
        public string? GroupCode { get; set; }

        [Required(ErrorMessage = "Group / branch not found.")]
        [StringLength(10)]
        public string? BranchCode { get; set; }
    }

    public class OptionalFeeLinkResult
    {
        public string Link { get; set; } = "";
    }
}
