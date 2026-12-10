using DomainModel.Admin;
using MyApp.Common;
using ServerWebUI.Shared;

namespace ServerWebUI.Components.CommonClass
{
    // Checks a date of birth against the Min / Max age of the selected class (Registration Format > Map Class),
    // counted in years + months as on 1 April of the session. Used by every page where a child's DOB is added / updated.
    public class RegistrationAgeChecker
    {
        private readonly IHttpService _http;

        public RegistrationAgeChecker(IHttpService http)
        {
            _http = http;
        }

        // null = nothing to check yet (no session / class / DOB) or the check could not run
        public async Task<RegistrationAgeCheckResult?> CheckAsync(long sessionId, string? classCode, DateTime? dateOfBirth)
        {
            if (sessionId <= 0 || string.IsNullOrWhiteSpace(classCode) || !dateOfBirth.HasValue
                || classCode.Trim() == "0" || classCode.TrimStart().StartsWith("--"))
                return null;

            try
            {
                var response = await _http.Post<ApiResponse<RegistrationAgeCheckResult>>("RegistrationAgeRule/Check",
                    new RegistrationAgeCheckRequest { SessionId = sessionId, ClassCode = classCode.Trim(), DateOfBirth = dateOfBirth.Value.Date });
                return response?.Success == true ? response.Data : null;
            }
            catch (Exception)
            {
                return null;
            }
        }

        // the message to show when the age is outside the class criteria, else null
        public async Task<string?> GetErrorAsync(long sessionId, string? classCode, DateTime? dateOfBirth)
        {
            var result = await CheckAsync(sessionId, classCode, dateOfBirth);
            return result != null && !result.Allowed ? result.Message : null;
        }

        // on save: Error = age outside the class criteria (block), Warning = no age criteria set for the class (alert, still save)
        public async Task<(string? Error, string? Warning)> CheckForSaveAsync(long sessionId, string? classCode, DateTime? dateOfBirth)
        {
            var result = await CheckAsync(sessionId, classCode, dateOfBirth);
            if (result == null)
                return (null, null);
            if (!result.Allowed)
                return (result.Message, null);
            return (null, result.HasRule ? null : result.Message);
        }
    }
}
