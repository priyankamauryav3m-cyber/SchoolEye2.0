using System;
using System.Collections.Generic;
using System.ComponentModel.DataAnnotations;

namespace DomainModel.Admin
{
    #region---------------View Master Enquiry (Enquiry Assignment)---------------------

    // GroupCode / BranchCode / CreatedBy are always taken from the login token by the API
    public class MasterEnquiryFilterRequest
    {
        [Range(1, long.MaxValue, ErrorMessage = "Session is required.")]
        public long SessionId { get; set; }
        public DateTime? FromDate { get; set; }
        public DateTime? ToDate { get; set; }
        [StringLength(20)]
        public string? Course { get; set; }
        public string? Source { get; set; }
        public int FollowStatus { get; set; } = -1;
        public int EnquiryState { get; set; } = 1;      // 0 all, 1 open, 2 converted, 3 closed
        public int AssignFilter { get; set; } = -1;     // -1 all, 0 unassigned, 1 assigned
        public int AssignedToUserSid { get; set; }
        [StringLength(100)]
        public string? SearchText { get; set; }
    }

    public class MasterEnquiryResponse
    {
        public long EnquiryId { get; set; }
        public string? EnquiryNo { get; set; }
        public string? StudentName { get; set; }
        public string? FatherName { get; set; }
        public string? MobileNo { get; set; }
        public string? ClassCode { get; set; }
        public string? ClassName { get; set; }
        public string? SourceOfEnquiry { get; set; }
        public DateTime EnquiryDate { get; set; }
        public string? CreatedBy { get; set; }
        public long RegistrationId { get; set; }
        public int EnquiryState { get; set; }
        public int FollowupStatus { get; set; }
        public DateTime? NextFollowupDate { get; set; }
        public int AssignedToUserSid { get; set; }
        public string? AssignedToName { get; set; }
        public DateTime? AssignedDate { get; set; }
        public int FollowupCount { get; set; }
        public DateTime? LastFollowupOn { get; set; }
        public bool IsSelected { get; set; }
    }

    public class AssignableUserResponse
    {
        public int UserSid { get; set; }
        public string? UserName { get; set; }
        public string? RoleName { get; set; }
        public int AssignedCount { get; set; }
        public int OpenCount { get; set; }
    }

    public class AssignSelectedEnquiryRequest
    {
        [Range(1, long.MaxValue, ErrorMessage = "Session is required.")]
        public long SessionId { get; set; }
        public List<long> EnquiryIds { get; set; } = new();
        public int AssignToUserSid { get; set; }        // 0 = unassign
        [StringLength(250)]
        public string? Remarks { get; set; }
        [StringLength(20)]
        public string? AssignMode { get; set; }         // Manual (default) / Transfer / Return
    }

    public class EnquiryAssignmentResult
    {
        public int Result { get; set; }
        public string? Message { get; set; }
    }

    public class EnquiryAssignmentKpi
    {
        public int TotalEnquiry { get; set; }
        public int Unassigned { get; set; }
        public int Assigned { get; set; }
        public int FollowedUp { get; set; }
        public int Converted { get; set; }
        public int Closed { get; set; }
        public int Pending { get; set; }
    }

    public class EnquiryAssignmentUserSummary
    {
        public int UserSid { get; set; }
        public string? UserName { get; set; }
        public string? RoleName { get; set; }
        public int TotalGiven { get; set; }
        public int Assigned { get; set; }
        public int FollowedUp { get; set; }
        public int TotalFollowups { get; set; }
        public int Converted { get; set; }
        public int Closed { get; set; }
        public int Completed { get; set; }
        public int Pending { get; set; }
        public DateTime? LastAssignedOn { get; set; }
    }

    public class EnquiryAssignmentSummaryResponse
    {
        public EnquiryAssignmentKpi Kpi { get; set; } = new();
        public List<EnquiryAssignmentUserSummary> Users { get; set; } = new();
    }

    public class EnquiryAssignmentLogRequest
    {
        [Range(1, long.MaxValue, ErrorMessage = "Session is required.")]
        public long SessionId { get; set; }
        public DateTime? FromDate { get; set; }
        public DateTime? ToDate { get; set; }
        public int UserSid { get; set; }
    }

    public class EnquiryAssignmentLogResponse
    {
        public long LogId { get; set; }
        public DateTime CreatedDate { get; set; }
        public string? ActionType { get; set; }
        public string? AssignMode { get; set; }
        public int AssignedToUserSid { get; set; }
        public string? AssignedToName { get; set; }
        public int EnquiryCount { get; set; }
        public int ReassignedCount { get; set; }
        public string? Remarks { get; set; }
        public string? CreatedBy { get; set; }
    }

    // "task assigned" notification of the logged-in user (header bell + login pop-up)
    public class EnquiryTaskNotificationResponse
    {
        public long NotificationId { get; set; }
        public long LogId { get; set; }
        public long SessionId { get; set; }
        public bool IsRead { get; set; }
        public DateTime CreatedDate { get; set; }
        public string? AssignMode { get; set; }
        public int EnquiryCount { get; set; }
        public string? Remarks { get; set; }
        public string? AssignedBy { get; set; }
    }

    public class EnquiryTaskItemResponse
    {
        public long EnquiryId { get; set; }
        public string? EnquiryNo { get; set; }
        public string? StudentName { get; set; }
        public string? FatherName { get; set; }
        public string? MobileNo { get; set; }
        public string? ClassName { get; set; }
        public string? SourceOfEnquiry { get; set; }
        public DateTime EnquiryDate { get; set; }
        public int EnquiryState { get; set; }
        public int FollowupCount { get; set; }
        public DateTime? NextFollowupDate { get; set; }
        public bool IsWithMe { get; set; }
    }

    public class EnquiryTaskNotificationDetailResponse
    {
        public EnquiryTaskNotificationResponse? Notification { get; set; }
        public List<EnquiryTaskItemResponse> Enquiries { get; set; } = new();
    }

    #endregion
}
