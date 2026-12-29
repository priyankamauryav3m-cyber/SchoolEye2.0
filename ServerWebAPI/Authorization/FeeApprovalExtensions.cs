using ApplicationInterface.FinanceMNGT.FeeMNGT;
using DomainModel.FinanceMNGT;
using MyApp.Common;
using DomainModel.User;
using System.Text.Json;

namespace ServerWebAPI.Authorization
{
    public static class FeeApprovalExtensions
    {
        // Used by the fee controllers just before a change is saved:
        //   var approval = await _approval.CheckAsync(HttpContext, type, operation, id, summary, reason, request);
        //   if (approval != null) return Ok(approval);   // nothing saved, the user is told why
        // Maker, group and branch come from the login token, not from the request.
        public static Task<ApiResponse<object>?> CheckAsync<T>(this IFeeApprovalService service, HttpContext context,
            string requestType, string operation, long documentId, string summary, string? reason, T payload, string? refIds = null,
            long? sessionId = null, decimal? amount = null)
        {
            var user = context.Items["User"] as UserModels
                ?? throw new UnauthorizedAccessException("User is not logged in.");

            return service.SubmitIfRequired(new FeeApprovalSubmitRequest
            {
                GroupCode = user.GroupCode ?? string.Empty,
                BranchCode = user.BranchCode ?? string.Empty,
                RequestType = requestType,
                Operation = operation,
                DocumentId = documentId,
                SessionId = sessionId,
                Amount = amount,
                Summary = summary,
                Reason = string.IsNullOrWhiteSpace(reason) ? null : reason.Trim(),
                RefIds = refIds,
                PayloadJson = JsonSerializer.Serialize(payload),
                MakerId = user.UserId,
                MakerName = !string.IsNullOrWhiteSpace(user.LoginName) ? user.LoginName : user.Username
            });
        }
    }
}
