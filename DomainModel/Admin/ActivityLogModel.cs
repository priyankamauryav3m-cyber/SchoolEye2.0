using System;

namespace DomainModel.Admin
{
    // Recent Activity of the admin dashboard (table ActivityLog)

    public static class ActivityLogStatus
    {
        public const string Completed = "Completed";
        public const string InProgress = "InProgress";
        public const string Rejected = "Rejected";
        public const string Failed = "Failed";
        public const string Cancelled = "Cancelled";
    }

    public static class ActivityLogEntity
    {
        public const string Student = "Student";
        public const string Registration = "Registration";
        public const string Receipt = "Receipt";
        public const string Invoice = "Invoice";
        public const string SummerActivity = "SummerActivity";
    }

    // one action to save (usp_ActivityLog_Insert)
    public class ActivityLogEntry
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
        public string ActivityType { get; set; } = "";
        public string Title { get; set; } = "";
        // student name / document; filled by the SP from EntityType + EntityId when empty
        public string? Reference { get; set; }
        public string? ClassName { get; set; }
        public string? PerformedBy { get; set; }
        public string Status { get; set; } = ActivityLogStatus.Completed;
        public string? EntityType { get; set; }
        public long? EntityId { get; set; }
    }

    // one row of the dashboard card (usp_ActivityLog_Recent)
    public class ActivityLogItem
    {
        public long ActivityId { get; set; }
        public string? ActivityType { get; set; }
        public string? Title { get; set; }
        public string? Reference { get; set; }
        public string? ClassName { get; set; }
        public string? PerformedBy { get; set; }
        public string? Status { get; set; }
        public string? EntityType { get; set; }
        public long? EntityId { get; set; }
        public DateTime CreatedOn { get; set; }
    }

    public class ActivityLogRecentRequest
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
        public int Top { get; set; } = 10;
    }
}
