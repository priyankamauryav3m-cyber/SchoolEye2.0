namespace FeeMgt.DomainModel.Common;

/// <summary>Standard SchoolEye response envelope. ResultCode: 0 success, 1 business rule refused, 2 system error.</summary>
public class ApiResponse<T>
{
    public bool Success { get; set; }
    public int ResultCode { get; set; }
    public string Message { get; set; } = string.Empty;
    public T? Data { get; set; }
    public List<string>? Errors { get; set; }

    public static ApiResponse<T> Ok(T? data, string message = "OK") => new() { Success = true, ResultCode = 0, Message = message, Data = data };
    public static ApiResponse<T> Fail(string message, int resultCode = 1, List<string>? errors = null) =>
        new() { Success = false, ResultCode = resultCode, Message = message, Errors = errors };
}

/// <summary>Outcome of any posting stored procedure.</summary>
public class PostingResult
{
    public int ResultCode { get; set; }
    public string Message { get; set; } = string.Empty;
    public long? FinancialEventId { get; set; }
    public long? DocumentId { get; set; }
    public string? DocumentNo { get; set; }
    public decimal? AdvanceCreated { get; set; }
    /// <summary>True when the request went to the approval queue instead of posting.</summary>
    public bool SentForApproval { get; set; }
    public bool Success => ResultCode == 0;
}

/// <summary>Tenant and user taken from the authenticated token; never from the request body.</summary>
public class TenantContext
{
    public int GroupCode { get; set; }
    public int BranchCode { get; set; }
    public string SessionFor { get; set; } = string.Empty;
    public string UserId { get; set; } = string.Empty;
    public string DisplayName { get; set; } = string.Empty;
    public IReadOnlyCollection<string> Roles { get; set; } = Array.Empty<string>();
}

public static class FeeRoles
{
    public const string Admin = "Admin";
    public const string Approver = "Approver";
    public const string Maker = "Maker";
    public const string MakerOrAbove = "Admin,Approver,Maker";
    public const string ApproverOrAdmin = "Admin,Approver";
}

public class PagedResult<T>
{
    public List<T> Items { get; set; } = new();
    public int TotalCount { get; set; }
}
