using System.Security.Claims;
using FeeMgt.ApplicationInterface;
using FeeMgt.DomainModel.Common;

namespace FeeMgt.ServerWebAPI.Infrastructure;

public static class FeeClaims
{
    public const string GroupCode = "grp";
    public const string BranchCode = "brn";
    public const string SessionFor = "ses";
}

/// <summary>Builds the tenant from the authenticated principal. Tenant values never come from request bodies.</summary>
public sealed class HttpCurrentUser : ICurrentUser
{
    private readonly IHttpContextAccessor _http;
    private TenantContext? _tenant;
    public HttpCurrentUser(IHttpContextAccessor http) => _http = http;

    public TenantContext Tenant => _tenant ??= Build();

    private TenantContext Build()
    {
        var user = _http.HttpContext?.User;
        if (user?.Identity?.IsAuthenticated != true) throw new UnauthorizedAccessException("Not signed in.");
        int Int(string type) => int.TryParse(user.FindFirstValue(type), out var v) ? v : throw new UnauthorizedAccessException($"Claim {type} missing.");
        return new TenantContext
        {
            GroupCode = Int(FeeClaims.GroupCode),
            BranchCode = Int(FeeClaims.BranchCode),
            SessionFor = user.FindFirstValue(FeeClaims.SessionFor) ?? throw new UnauthorizedAccessException("Claim ses missing."),
            UserId = user.FindFirstValue(ClaimTypes.NameIdentifier) ?? throw new UnauthorizedAccessException("User id missing."),
            DisplayName = user.FindFirstValue(ClaimTypes.Name) ?? string.Empty,
            Roles = user.FindAll(ClaimTypes.Role).Select(c => c.Value).ToArray()
        };
    }
}
