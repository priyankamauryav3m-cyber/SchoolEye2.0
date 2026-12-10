using ApplicationInterface.SchoolMaster;
using ApplicationInterface.SuperAdmin;
using Dapper;
using DomainModel.Admin;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using System.Text.RegularExpressions;

namespace Infrastructure.SuperAdmin
{
    // Reads the active Registration Formats of the session (Usp_GetRegFormatType) and checks the child's age
    // (years + months, as on 1 April of the session) against the Min / Max age of the class.
    // A class with no format or with Min / Max 0 has no rule, so every date of birth is allowed.
    public class RegistrationAgeRuleService : IRegistrationAgeRule
    {
        private const int ActiveFormats = 1;
        private static readonly Regex SessionStartYear = new(@"^\s*(\d{4})", RegexOptions.Compiled);

        private readonly string _connectionString;
        private readonly IRegistrationRepository _registration;
        private readonly ISessionRepository _session;

        public RegistrationAgeRuleService(IConfiguration configuration, IRegistrationRepository registration, ISessionRepository session)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
                ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
            _registration = registration;
            _session = session;
        }

        public async Task<RegistrationAgeCheckResult> CheckAsync(string groupCode, string branchCode, long sessionId, string? classCode, DateTime? dateOfBirth)
        {
            var result = new RegistrationAgeCheckResult();
            if (sessionId <= 0 || string.IsNullOrWhiteSpace(classCode) || !dateOfBirth.HasValue)
                return result;

            var code = classCode.Trim();
            var (minAge, maxAge) = await GetClassRuleAsync(groupCode, branchCode, sessionId, code);
            if (minAge <= 0 && maxAge <= 0)
            {
                // no Min / Max age mapped for the class: Allowed stays true, HasRule false (online form refuses it, staff pages only warn)
                result.ClassName = await GetClassNameAsync(groupCode, branchCode, code) ?? code;
                result.Message = $"Age criteria (Min / Max age) is not set for class {result.ClassName} in the Registration Format.";
                return result;
            }

            var asOn = await GetAsOnDateAsync(sessionId);
            var months = AgeInMonths(dateOfBirth.Value.Date, asOn);

            result.HasRule = true;
            result.AsOnDate = asOn;
            result.ClassName = await GetClassNameAsync(groupCode, branchCode, code) ?? code;
            result.AgeText = months < 0 ? "not born yet" : AgeText(months);
            result.RangeText = RangeText(minAge, maxAge);

            var tooYoung = minAge > 0 && months < minAge * 12;
            var tooOld = maxAge > 0 && months > maxAge * 12;
            result.Allowed = !tooYoung && !tooOld;
            if (!result.Allowed)
            {
                result.Message = $"Age is not as per the criteria of class {result.ClassName}. " +
                                 $"On {asOn:dd-MMM-yyyy} the age must be {result.RangeText}, " +
                                 $"but the child's age is {result.AgeText}.";
            }
            return result;
        }

        // Min / Max of the class in the active format of the session that maps it (ClassCode / MinAge / MaxAge are parallel lists)
        private async Task<(int Min, int Max)> GetClassRuleAsync(string groupCode, string branchCode, long sessionId, string classCode)
        {
            var formats = await _registration.RFM_GetRegFormatTypeDate(new FormateType
            {
                GroupCode = groupCode,
                BranchCode = branchCode,
                SessionId = sessionId,
                Mode = ActiveFormats,
                formateType = ""
            });

            foreach (var format in formats ?? Enumerable.Empty<CommonDomainLarge>())
            {
                var codes = Split(format.ClassCode);
                var index = codes.FindIndex(x => string.Equals(x, classCode, StringComparison.OrdinalIgnoreCase));
                if (index < 0)
                    continue;

                return (Number(Split(format.MinAge), index), Number(Split(format.MaxAge), index));
            }
            return (0, 0);
        }

        // 1 April of the session's start year (from the session name, e.g. 2026-2027); else of the current academic year
        private async Task<DateTime> GetAsOnDateAsync(long sessionId)
        {
            var session = (await _session.GetSessionData()).FirstOrDefault(x => x.SessionId == sessionId);
            var match = SessionStartYear.Match(session?.SessionName ?? "");
            if (match.Success && int.TryParse(match.Groups[1].Value, out var year) && year > 1900)
                return new DateTime(year, 4, 1);

            var today = DateTime.Today;
            return new DateTime(today.Month >= 4 ? today.Year : today.Year - 1, 4, 1);
        }

        private async Task<string?> GetClassNameAsync(string groupCode, string branchCode, string classCode)
        {
            const string sql = "SELECT TOP 1 ClassName FROM MstBranchClass WITH (NOLOCK) WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ClassCode = @ClassCode";
            using var con = new SqlConnection(_connectionString);
            var name = await con.ExecuteScalarAsync<string?>(sql, new { GroupCode = groupCode, BranchCode = branchCode, ClassCode = classCode });
            return string.IsNullOrWhiteSpace(name) ? null : name.Trim();
        }

        // completed months between the date of birth and the as-on date (negative when born after it)
        private static int AgeInMonths(DateTime dateOfBirth, DateTime asOn)
        {
            var months = (asOn.Year - dateOfBirth.Year) * 12 + asOn.Month - dateOfBirth.Month;
            if (asOn.Day < dateOfBirth.Day)
                months--;
            return months;
        }

        private static string AgeText(int months) => $"{months / 12} Y {months % 12} M";

        private static string RangeText(int min, int max) =>
            min > 0 && max > 0 ? $"between {min} Y 0 M and {max} Y 0 M"
            : min > 0 ? $"at least {min} Y 0 M"
            : $"not more than {max} Y 0 M";

        private static List<string> Split(string? value) =>
            (value ?? "").Split(',').Select(x => x.Trim()).ToList();

        private static int Number(List<string> values, int index) =>
            index < values.Count && int.TryParse(values[index], out var number) && number > 0 ? number : 0;
    }
}
