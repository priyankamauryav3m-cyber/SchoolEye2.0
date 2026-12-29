using System;
using System.Collections.Generic;
using System.ComponentModel.DataAnnotations;
using System.Linq;

namespace DomainModel.FinanceMNGT
{
    // Maker-checker queue of the fee module (V3M_FIN_ApprovalRequest)
    public static class FeeApproval
    {
        // ApiResponse.Code when the change was NOT saved because it needs approval; Message tells the user what happened
        public const int SentCode = 202;

        // request types, as in DefaultSettings FeeApprovalFor
        public const string ChallanEdit = "CHALLAN_EDIT";
        public const string ChallanCancel = "CHALLAN_CANCEL";
        public const string ReceiptEdit = "RECEIPT_EDIT";
        public const string ReceiptCancel = "RECEIPT_CANCEL";
        public const string ChallanReopen = "CHALLAN_REOPEN";
        public const string AdvanceTransfer = "ADVANCE_TRANSFER";
        public const string AdvanceRefund = "ADVANCE_REFUND";
        public const string AdvanceReversal = "ADVANCE_REVERSAL";

        // operations
        public const string AddHead = "ADD_HEAD";
        public const string RemoveHead = "REMOVE_HEAD";
        public const string DueDate = "DUE_DATE";
        public const string ApplyConcession = "APPLY_CONCESSION";
        public const string RemoveConcession = "REMOVE_CONCESSION";
        public const string Cancel = "CANCEL";
        public const string Edit = "EDIT";
        public const string ChequeBounce = "CHEQUE_BOUNCE";
        public const string Refund = "REFUND";
        public const string Reopen = "REOPEN";
        public const string AdvTransfer = "ADV_TRANSFER";
        // approved first, then paid by the cashier (PayAdvanceRefund)
        public const string AdvRefund = "ADV_REFUND";
        public const string AdvReversal = "ADV_REVERSAL";

        // every request type that can be switched on / off (Fee Approval Setting page)
        public static readonly IReadOnlyList<FeeApprovalType> Types = new List<FeeApprovalType>
        {
            new(ChallanEdit, "Invoice Edit", "Add / remove fee head, due date, concession on invoice"),
            new(ChallanCancel, "Invoice Cancel", "Cancel a generated invoice (challan)"),
            new(ChallanReopen, "Invoice Reopen", "Reopen a cancelled invoice"),
            new(ReceiptEdit, "Receipt Edit", "Edit a saved receipt"),
            new(ReceiptCancel, "Receipt Cancel", "Cancel receipt, cheque bounce, refund to parent"),
            new(AdvanceTransfer, "Advance Transfer", "Transfer advance to another student"),
            new(AdvanceRefund, "Advance Refund", "Refund student advance"),
            new(AdvanceReversal, "Adjustment Reversal", "Reverse a due adjusted from advance")
        };
    }

    public record FeeApprovalType(string Code, string Name, string Description);

    // approval on / off of the branch (DefaultSettings FeeApprovalFor / FeeApprovalRoles)
    public class FeeApprovalSetting
    {
        // rights of the user's role on the Fee Approval Setting page (Role Master)
        public bool CanView { get; set; }
        public bool CanEdit { get; set; }
        // comma separated request types that need approval; blank = everything is saved directly
        public string? ApprovalFor { get; set; }
        public string? ApproverRoles { get; set; }
        // requests not finished yet
        public int OpenCount { get; set; }

        public bool IsOn(string requestType) => (ApprovalFor ?? string.Empty)
            .Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Contains(requestType, StringComparer.OrdinalIgnoreCase);
    }

    public class SaveFeeApprovalSettingRequest
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
        // null = all types
        [StringLength(20)]
        public string? RequestType { get; set; }
        public bool IsOn { get; set; }
    }

    public class FeeApprovalSubmitRequest
    {
        public string GroupCode { get; set; } = string.Empty;
        public string BranchCode { get; set; } = string.Empty;
        public string RequestType { get; set; } = string.Empty;
        public string Operation { get; set; } = string.Empty;
        // InvoiceId / ReceiptId; StudentId for advance transfer / refund
        public long DocumentId { get; set; }
        // advance requests only
        public long? SessionId { get; set; }
        public decimal? Amount { get; set; }
        // {HEAD} / {CONCESSION} / {STUDENT} is replaced with the name of RefIds by the SP
        public string Summary { get; set; } = string.Empty;
        public string? Reason { get; set; }
        public string? RefIds { get; set; }
        public string PayloadJson { get; set; } = "{}";
        public int MakerId { get; set; }
        public string? MakerName { get; set; }
    }

    // an approved request, claimed for saving
    public class FeeApprovalClaim
    {
        public long RequestId { get; set; }
        public string GroupCode { get; set; } = string.Empty;
        public string BranchCode { get; set; } = string.Empty;
        public string RequestType { get; set; } = string.Empty;
        public string Operation { get; set; } = string.Empty;
        public long DocumentId { get; set; }
        public string? DocumentNo { get; set; }
        public string PayloadJson { get; set; } = "{}";
        public int MakerId { get; set; }
        public string? MakerName { get; set; }
    }

    public class FeeApprovalListRequest
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
        // null = all, OPEN = still to be done, else one status
        [StringLength(12)]
        public string? Status { get; set; }
    }

    public class FeeApprovalDecideRequest
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
        public long RequestId { get; set; }
        public bool Approve { get; set; }
        [StringLength(250, ErrorMessage = "Remarks cannot exceed 250 characters.")]
        public string? Remarks { get; set; }
    }

    public class FeeApprovalListItem
    {
        public long RequestId { get; set; }
        public string RequestType { get; set; } = string.Empty;
        public string Operation { get; set; } = string.Empty;
        public long DocumentId { get; set; }
        public string? DocumentNo { get; set; }
        public long? StudentId { get; set; }
        public string? StudentName { get; set; }
        public string? ClassCode { get; set; }
        public decimal? Amount { get; set; }
        public decimal? ReceivedAmount { get; set; }
        public string? Summary { get; set; }
        public string? Reason { get; set; }
        public string Status { get; set; } = string.Empty;
        public string? MakerName { get; set; }
        public DateTime CreatedDate { get; set; }
        public string? CheckerName { get; set; }
        public DateTime? DecidedDate { get; set; }
        public string? CheckerRemarks { get; set; }
        public string? ResultMessage { get; set; }
        public bool IsOwn { get; set; }
        public bool CanApprove { get; set; }
        public bool CanReject { get; set; }
    }
}
