using Blazored.SessionStorage;
using FeeMgt.DomainModel.Common;

namespace FeeMgt.ServerWebUI.Services;

/// <summary>Per-circuit sign-in state. The token lives in browser session storage so a page refresh keeps the user signed in.</summary>
public sealed class AuthSession
{
    private const string Key = "feemgt.auth";
    private readonly ISessionStorageService _storage;
    private bool _loaded;
    public AuthSession(ISessionStorageService storage) => _storage = storage;

    public LoginResponse? User { get; private set; }
    public bool IsSignedIn => User is not null && User.ExpiresAtUtc > DateTime.UtcNow;
    public event Action? Changed;

    public async Task<bool> EnsureLoadedAsync()
    {
        if (!_loaded)
        {
            try { User = await _storage.GetItemAsync<LoginResponse>(Key); }
            catch (Exception) { User = null; }
            _loaded = true;
        }
        return IsSignedIn;
    }

    public async Task SignInAsync(LoginResponse user)
    {
        User = user; _loaded = true;
        await _storage.SetItemAsync(Key, user);
        Changed?.Invoke();
    }

    public async Task SignOutAsync()
    {
        User = null; _loaded = true;
        try { await _storage.RemoveItemAsync(Key); } catch (Exception) { /* circuit may be closing */ }
        Changed?.Invoke();
    }

    public bool IsInRole(params string[] roles) => User?.Roles.Any(r => roles.Contains(r, StringComparer.OrdinalIgnoreCase)) == true;
    public bool CanApprove => IsInRole(FeeRoles.Admin, FeeRoles.Approver);
    public bool CanPost => IsInRole(FeeRoles.Admin, FeeRoles.Approver, FeeRoles.Maker);
    public bool IsAdmin => IsInRole(FeeRoles.Admin);
}
