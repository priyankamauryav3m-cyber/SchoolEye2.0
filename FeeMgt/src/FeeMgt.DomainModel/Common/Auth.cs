using System.ComponentModel.DataAnnotations;

namespace FeeMgt.DomainModel.Common;

public class LoginRequest
{
    [Required(ErrorMessage = "User id is required")] public string UserId { get; set; } = string.Empty;
    [Required(ErrorMessage = "Password is required")] public string Password { get; set; } = string.Empty;
}

public class LoginResponse
{
    public string Token { get; set; } = string.Empty;
    public DateTime ExpiresAtUtc { get; set; }
    public string UserId { get; set; } = string.Empty;
    public string DisplayName { get; set; } = string.Empty;
    public List<string> Roles { get; set; } = new();
    public int GroupCode { get; set; }
    public int BranchCode { get; set; }
    public string SessionFor { get; set; } = string.Empty;
}

/// <summary>ASSUMPTION: development stand-in for SchoolEye's user store. Passwords are PBKDF2-SHA256 hashes.</summary>
public class DevUser
{
    public string UserId { get; set; } = string.Empty;
    public string DisplayName { get; set; } = string.Empty;
    public string PasswordHash { get; set; } = string.Empty;
    public string Salt { get; set; } = string.Empty;
    public List<string> Roles { get; set; } = new();
    public int GroupCode { get; set; }
    public int BranchCode { get; set; }
    public string SessionFor { get; set; } = string.Empty;
}
