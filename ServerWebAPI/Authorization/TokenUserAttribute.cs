using DomainModel.User;
using Microsoft.AspNetCore.Mvc.Filters;
using System.Collections;
using System.Reflection;

namespace ServerWebAPI.Authorization
{
    // Before the action runs, GroupCode / BranchCode and the "done by" fields of the request are replaced
    // with the logged-in user's values (HttpContext.Items["User"], set by JwtMiddleware), so the browser
    // cannot send another branch or another user's name. A blank value of the user changes nothing.
    [AttributeUsage(AttributeTargets.Class | AttributeTargets.Method)]
    public sealed class TokenUserAttribute : ActionFilterAttribute
    {
        private static readonly string[] UserNameProperties =
            { "CreatedBy", "UpdatedBy", "CancelledBy", "EditedBy", "RequestedBy", "ApproveBy" };

        public override void OnActionExecuting(ActionExecutingContext context)
        {
            if (context.HttpContext.Items["User"] is not UserModels user)
                return;

            var loginName = !string.IsNullOrWhiteSpace(user.LoginName) ? user.LoginName : user.Username;

            foreach (var argument in context.ActionArguments.Values)
            {
                if (argument is string or null)
                    continue;

                // a list request (e.g. fee head concession rows) carries the fields on each row
                if (argument is IEnumerable rows)
                {
                    foreach (var row in rows)
                        Apply(row, user, loginName);
                }
                else
                {
                    Apply(argument, user, loginName);
                }
            }
        }

        private static void Apply(object? request, UserModels user, string? loginName)
        {
            if (request == null)
                return;

            SetText(request, "GroupCode", user.GroupCode);
            SetText(request, "BranchCode", user.BranchCode);
            foreach (var name in UserNameProperties)
                SetText(request, name, loginName);
        }

        private static void SetText(object request, string name, string? value)
        {
            if (string.IsNullOrWhiteSpace(value))
                return;

            var property = request.GetType().GetProperty(name, BindingFlags.Public | BindingFlags.Instance);
            if (property is { CanWrite: true } && property.PropertyType == typeof(string))
                property.SetValue(request, value);
        }
    }
}
