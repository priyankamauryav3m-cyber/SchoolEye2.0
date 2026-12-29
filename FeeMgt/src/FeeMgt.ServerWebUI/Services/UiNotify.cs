using FeeMgt.DomainModel.Common;
using Microsoft.JSInterop;

namespace FeeMgt.ServerWebUI.Services;

/// <summary>SweetAlert2 wrappers (see wwwroot/js/feeui.js).</summary>
public sealed class UiNotify
{
    private readonly IJSRuntime _js;
    public UiNotify(IJSRuntime js) => _js = js;

    public ValueTask Success(string message) => _js.InvokeVoidAsync("feeUi.toast", "success", message);
    public ValueTask Error(string message) => _js.InvokeVoidAsync("feeUi.alert", "error", "Not saved", message);
    public ValueTask Info(string title, string message) => _js.InvokeVoidAsync("feeUi.alert", "info", title, message);
    public ValueTask<bool> Confirm(string title, string message, string confirmText = "Yes, continue") =>
        _js.InvokeAsync<bool>("feeUi.confirm", title, message, confirmText);

    /// <summary>Shows the outcome of a posting and returns true when it succeeded or was queued.</summary>
    public async Task<bool> Result<T>(ApiResponse<T> r)
    {
        if (r.Success)
        {
            if (r.Data is PostingResult { SentForApproval: true }) await Info("Sent for approval", r.Message + " An approver must post it.");
            else await Success(r.Message);
            return true;
        }
        var msg = r.Errors is { Count: > 0 } ? r.Message + "\n• " + string.Join("\n• ", r.Errors) : r.Message;
        await Error(msg);
        return false;
    }
}
