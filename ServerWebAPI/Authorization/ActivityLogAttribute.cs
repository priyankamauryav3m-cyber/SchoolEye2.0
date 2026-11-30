using ApplicationInterface.Admin;
using DomainModel.Admin;
using DomainModel.User;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using System.Collections;
using System.Reflection;

namespace ServerWebAPI.Authorization
{
    // Recent Activity of the admin dashboard: after the action runs, one ActivityLog row is saved.
    //   [ActivityLog("RECEIPT_CANCELLED", "Receipt Cancelled", ActivityLogEntity.Receipt, SuccessStatus = "Cancelled")]
    // Success = 2xx result whose ApiResponse.Success is true (or a result without Success).
    // A failed call is saved only when FailedTitle is set (e.g. a message that was not sent).
    // GroupCode / BranchCode and the entity id are read from the request body (then the response Data);
    // the user from the JWT (HttpContext.Items["User"]). Logging never changes the response.
    [AttributeUsage(AttributeTargets.Method)]
    public sealed class ActivityLogAttribute : Attribute, IAsyncActionFilter
    {
        public ActivityLogAttribute(string activityType, string title, string entityType = ActivityLogEntity.Student)
        {
            ActivityType = activityType;
            Title = title;
            EntityType = entityType;
        }

        public string ActivityType { get; }
        public string Title { get; }
        public string EntityType { get; }
        public string SuccessStatus { get; set; } = ActivityLogStatus.Completed;
        // title for a failed call (null = failures are not logged)
        public string? FailedTitle { get; set; }
        public string? FailedActivityType { get; set; }

        // property that holds the id of the entity, per entity type
        private static readonly Dictionary<string, string[]> IdProperties = new(StringComparer.OrdinalIgnoreCase)
        {
            [ActivityLogEntity.Student] = new[] { "StudentId" },
            [ActivityLogEntity.Registration] = new[] { "RegistrationId" },
            [ActivityLogEntity.Receipt] = new[] { "ReceiptId" },
            [ActivityLogEntity.Invoice] = new[] { "InvoiceId" }
        };

        private static readonly string[] NameProperties = { "StudentName", "ChildName", "FirstName" };

        public async Task OnActionExecutionAsync(ActionExecutingContext context, ActionExecutionDelegate next)
        {
            var executed = await next();

            try
            {
                var log = context.HttpContext.RequestServices.GetService<IActivityLog>();
                if (log == null)
                    return;

                var (success, data) = ReadResult(executed);
                if (!success && FailedTitle == null)
                    return;

                var request = context.ActionArguments.Values
                    .Select(a => a is IEnumerable list and not string ? list.Cast<object?>().FirstOrDefault(x => x != null) : a)
                    .FirstOrDefault(a => a != null && a is not CancellationToken && !a.GetType().IsPrimitive && a is not string);

                var user = context.HttpContext.Items["User"] as UserModels;
                var groupCode = ReadString(request, "GroupCode") ?? user?.GroupCode;
                var branchCode = ReadString(request, "BranchCode") ?? user?.BranchCode;

                long? entityId = null;
                if (IdProperties.TryGetValue(EntityType, out var idNames))
                    entityId = idNames.Select(n => ReadLong(request, n) ?? ReadLong(data, n)).FirstOrDefault(v => v > 0);

                // a name sent with the request / returned by the API (else the SP finds it from the id)
                var reference = NameProperties.Select(n => ReadString(request, n) ?? ReadString(data, n))
                    .FirstOrDefault(v => !string.IsNullOrWhiteSpace(v));
                if (reference == null && entityId == null)
                    reference = ReadString(data, "StudentReceiptNo") ?? ReadString(data, "ReceiptNo") ?? ReadString(request, "RegistrationNo");

                await log.LogAsync(new ActivityLogEntry
                {
                    GroupCode = groupCode,
                    BranchCode = branchCode,
                    ActivityType = success ? ActivityType : FailedActivityType ?? ActivityType + "_FAILED",
                    Title = success ? Title : FailedTitle!,
                    Reference = reference,
                    PerformedBy = FirstText(user?.DisplayName, user?.LoginName, user?.Username) ?? "System",
                    Status = success ? SuccessStatus : ActivityLogStatus.Failed,
                    EntityType = EntityType,
                    EntityId = entityId
                });
            }
            catch
            {
                // the activity row is optional; the response is already made
            }
        }

        // (success, response Data)
        private static (bool Success, object? Data) ReadResult(ActionExecutedContext executed)
        {
            if (executed.Exception != null && !executed.ExceptionHandled)
                return (false, null);
            if (executed.Result is not ObjectResult result || result.Value == null)
                return (executed.Result is StatusCodeResult { StatusCode: < 400 } or OkResult, null);
            if (result.StatusCode is >= 400)
                return (false, null);

            var value = result.Value;
            var successProperty = value.GetType().GetProperty("Success", BindingFlags.Public | BindingFlags.Instance | BindingFlags.IgnoreCase);
            var success = successProperty?.GetValue(value) is not bool ok || ok;
            var data = value.GetType().GetProperty("Data", BindingFlags.Public | BindingFlags.Instance | BindingFlags.IgnoreCase)?.GetValue(value);
            return (success, data);
        }

        private static string? FirstText(params string?[] values) => values.FirstOrDefault(v => !string.IsNullOrWhiteSpace(v));

        private static object? Read(object? item, string propertyName) =>
            item?.GetType()
                .GetProperty(propertyName, BindingFlags.Public | BindingFlags.Instance | BindingFlags.IgnoreCase)?
                .GetValue(item);

        private static string? ReadString(object? item, string propertyName)
        {
            var value = Read(item, propertyName)?.ToString();
            return string.IsNullOrWhiteSpace(value) ? null : value.Trim();
        }

        private static long? ReadLong(object? item, string propertyName) =>
            long.TryParse(Read(item, propertyName)?.ToString(), out var value) && value > 0 ? value : null;
    }
}
