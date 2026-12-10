using ApplicationInterface.Common;
using ApplicationInterface.GenerateFile;
using ApplicationInterface.SchoolMaster;
using ApplicationInterface.SuperAdmin;
using Dapper;
using DomainModel.Admin;
using DomainModel.SchoolMaster;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using System.Text.RegularExpressions;

namespace Infrastructure.SuperAdmin
{
    // public Online Registration Form: the school comes only from a server-made key (OREG|GroupCode|BranchCode),
    // given either by the Group / Branch dropdown (GetSchools) or by the school link. Codes never come from the browser.
    public class OnlineRegistrationLinkService : IOnlineRegistrationLink
    {
        private const string KeyTag = "OREG";
        private const int ElectiveGroups = 4;
        private const string CreatedByOnline = "Online";
        private static readonly Regex SessionStartYear = new(@"^\s*(\d{4})", RegexOptions.Compiled);
        private static readonly Regex SafeLogoPath = new(@"^/[A-Za-z0-9_\-./ ]+\.(png|jpg|jpeg|gif|webp|svg)$", RegexOptions.Compiled | RegexOptions.IgnoreCase);

        private readonly string _connectionString;
        private readonly string? _formPageUrl;
        private readonly ISecureKeyService _secureKey;
        private readonly IReportHeaderService _header;
        private readonly IRegistrationRepository _registration;
        private readonly IGenderRepository _gender;
        private readonly IOccupationRepository _occupation;
        private readonly IQualification _qualification;
        private readonly ICountryRepository _country;
        private readonly IClassSectionRepository _classSection;
        private readonly ISessionRepository _session;
        private readonly IStudentNameRepository _subjects;
        private readonly IRegistrationAgeRule _ageRule;

        public OnlineRegistrationLinkService(IConfiguration configuration, ISecureKeyService secureKey, IReportHeaderService header,
            IRegistrationRepository registration, IGenderRepository gender, IOccupationRepository occupation, IQualification qualification,
            ICountryRepository country, IClassSectionRepository classSection, ISessionRepository session, IStudentNameRepository subjects,
            IRegistrationAgeRule ageRule)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
                ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
            _formPageUrl = configuration.GetValue<string>("OnlineRegistration:FormPageUrl")?.Trim().TrimEnd('/');
            _secureKey = secureKey;
            _header = header;
            _registration = registration;
            _gender = gender;
            _occupation = occupation;
            _qualification = qualification;
            _country = country;
            _classSection = classSection;
            _session = session;
            _subjects = subjects;
            _ageRule = ageRule;
        }

        private sealed record SchoolKey(string GroupCode, string BranchCode);

        public Task<OnlineRegistrationLinkResult?> GetLinkAsync(OnlineRegistrationLinkRequest request)
        {
            if (string.IsNullOrWhiteSpace(request.GroupCode) || string.IsNullOrWhiteSpace(request.BranchCode)
                || !Uri.TryCreate(_formPageUrl, UriKind.Absolute, out var pageUri)
                || (pageUri.Scheme != Uri.UriSchemeHttps && pageUri.Scheme != Uri.UriSchemeHttp))
                return Task.FromResult<OnlineRegistrationLinkResult?>(null);

            var key = _secureKey.Protect(KeyTag, request.GroupCode.Trim(), request.BranchCode.Trim());
            return Task.FromResult<OnlineRegistrationLinkResult?>(new OnlineRegistrationLinkResult
            {
                Link = $"{_formPageUrl}?key={Uri.EscapeDataString(key)}"
            });
        }

        // active groups with their active branches; each branch carries only its key and name
        public async Task<List<OnlineRegistrationSchoolGroup>> GetSchoolsAsync()
        {
            const string sql = @"SELECT g.GroupCode, g.GroupName, b.BranchCode, b.BranchName
                                 FROM MstGroupMaster g WITH (NOLOCK)
                                 INNER JOIN MstBranchMaster b WITH (NOLOCK) ON b.GroupCode = g.GroupCode
                                 WHERE ISNULL(g.IsValid, 1) = 1 AND ISNULL(b.IsValid, 1) = 1
                                 ORDER BY g.GroupName, b.BranchId";
            using var con = new SqlConnection(_connectionString);
            var rows = await con.QueryAsync<(string? GroupCode, string? GroupName, string? BranchCode, string? BranchName)>(sql);

            return rows
                .Where(x => !string.IsNullOrWhiteSpace(x.GroupCode) && !string.IsNullOrWhiteSpace(x.BranchCode))
                .GroupBy(x => x.GroupCode!.Trim())
                .Select(g => new OnlineRegistrationSchoolGroup
                {
                    GroupName = Text(g.First().GroupName, "School Group"),
                    Branches = g.Select(b => new OnlineRegistrationSchoolBranch
                    {
                        Key = _secureKey.Protect(KeyTag, g.Key, b.BranchCode!.Trim()),
                        BranchName = Text(b.BranchName, "Branch")
                    }).ToList()
                })
                .ToList();
        }

        public async Task<(int Code, OnlineRegistrationFormInfo? Form)> GetFormAsync(string? key)
        {
            var school = ReadKey(key);
            if (school == null)
                return (-1, null);

            var sessions = await GetOpenSessionsAsync(school);
            if (sessions.Count == 0)
                return (-2, null);
            var defaultSession = sessions.FirstOrDefault(x => x.AdmissionSession) ?? sessions[0];

            var header = await _header.GetReportHeaderAsync(school.GroupCode, school.BranchCode);
            var form = new OnlineRegistrationFormInfo
            {
                SchoolName = Text(header.SchoolName, "School"),
                Address = header.Address?.Trim(),
                Phone = header.Phone?.Trim(),
                Email = header.Email?.Trim(),
                LogoPath = await GetLogoPathAsync(school),
                SessionName = defaultSession.SessionName,
                DefaultSessionId = defaultSession.SessionId,
                Sessions = sessions.Select(x => Item(x.SessionId.ToString(), x.SessionName)).ToList(),
                Classes = await GetClassesAsync(school),
                Genders = (await _gender.GetAllAsync())
                    .Where(x => !string.IsNullOrWhiteSpace(x.GenderName))
                    .Select(x => Item(x.GenderName, x.GenderName)).ToList(),
                MotherTongues = (await _classSection.GetMotherTongueData())
                    .Select(x => Item(x.TongueId.ToString(), x.TongueName)).ToList(),
                Countries = (await _country.GetAllAsync())
                    .Select(x => Item(x.CountryId.ToString(), x.CountryName)).ToList(),
                Qualifications = (await _qualification.GetAllQualification())
                    .Select(x => Item(x.QualificationId.ToString(), x.QualificationName)).ToList(),
                Occupations = (await _occupation.GetOccupation())
                    .Select(x => Item(x.OccupationId.ToString(), x.OccupationName)).ToList()
            };
            return (1, form);
        }

        public async Task<(int Code, OnlineRegistrationSubjects? Subjects)> GetSubjectsAsync(string? key, string? streamCode)
        {
            var school = ReadKey(key);
            if (school == null)
                return (-1, null);
            if (string.IsNullOrWhiteSpace(streamCode))
                return (-3, null);

            var stream = streamCode.Trim();
            var subjects = new OnlineRegistrationSubjects
            {
                Compulsory = await _subjects.GetCompulsorySubjects(school.GroupCode, school.BranchCode, stream) ?? new()
            };
            for (var groupId = 1; groupId <= ElectiveGroups; groupId++)
            {
                subjects.Electives.Add(await _subjects.ElectiveSubjectsData(school.GroupCode, school.BranchCode, stream,
                    groupId.ToString(), "-- Select --") ?? new());
            }
            return (1, subjects);
        }


        // class age criteria of the Registration Format for the school of the key and one of its open sessions
        public async Task<(int Code, RegistrationAgeCheckResult? Result)> CheckAgeAsync(OnlineRegistrationAgeRequest request)
        {
            var school = ReadKey(request.Key);
            if (school == null)
                return (-1, null);

            var session = (await GetOpenSessionsAsync(school)).FirstOrDefault(x => x.SessionId == request.SessionId);
            if (session == null)
                return (-2, null);

            return (1, OnlineAgeResult(await _ageRule.CheckAsync(school.GroupCode, school.BranchCode, session.SessionId, request.ClassCode, request.DateOfBirth)));
        }

        // online form: a class without age criteria in the Registration Format cannot be registered
        private static RegistrationAgeCheckResult OnlineAgeResult(RegistrationAgeCheckResult age)
        {
            if (age.Allowed && !age.HasRule)
            {
                age.Allowed = false;
                age.Message = $"Online registration is not available for class {age.ClassName} right now. Please contact the school.";
            }
            return age;
        }
        public async Task<(int Code, OnlineRegistrationSubmitResult? Result, string? Message)> RegisterAsync(OnlineRegistrationSubmitRequest request)
        {
            var school = ReadKey(request.Key);
            if (school == null)
                return (-1, null, null);
            if (request.Registration == null)
                return (-3, null, null);

            // the session must be one of the sessions this form offers
            var session = (await GetOpenSessionsAsync(school)).FirstOrDefault(x => x.SessionId == request.SessionId);
            if (session == null)
                return (-2, null, null);

            // date of birth must be as per the class age criteria of the Registration Format
            var age = OnlineAgeResult(await _ageRule.CheckAsync(school.GroupCode, school.BranchCode, session.SessionId,
                request.Registration.ClassCode, request.Registration.DateOfBirth));
            if (!age.Allowed)
                return (-7, null, age.Message);

            var online = request.Registration;
            online.GroupCode = school.GroupCode;
            online.BranchCode = school.BranchCode;
            online.SessionId = session.SessionId;
            online.CreatedBy = CreatedByOnline;
            online.IsCBSE = string.Equals(online.IsCBSEDetails, "CBSE", StringComparison.OrdinalIgnoreCase);

            var registrationNo = await _registration.InsertOnlineRegistration(online);
            if (string.IsNullOrWhiteSpace(registrationNo))
                return (0, null, null);

            return (1, new OnlineRegistrationSubmitResult { RegistrationNo = registrationNo }, null);
        }

        private SchoolKey? ReadKey(string? key)
        {
            var parts = _secureKey.Unprotect(key, 3);
            if (parts == null || parts[0] != KeyTag || parts[1].Length == 0 || parts[2].Length == 0)
                return null;
            return new SchoolKey(parts[1], parts[2]);
        }

        // sessions open for registration: the current academic year (April to March) and the next one;
        // if no session name matches, the session marked current
        private async Task<List<SessionModel>> GetOpenSessionsAsync(SchoolKey school)
        {
            var sessions = (await _session.GetSessionData())
                .Where(x => x.SessionId > 0 && x.IsValid
                    && (string.IsNullOrWhiteSpace(x.GroupCode) || x.GroupCode == school.GroupCode)
                    && (string.IsNullOrWhiteSpace(x.BranchCode) || x.BranchCode == school.BranchCode))
                .ToList();

            var today = DateTime.Today;
            var currentStart = today.Month >= 4 ? today.Year : today.Year - 1;

            var open = sessions
                .Select(x => (Session: x, Start: StartYear(x.SessionName)))
                .Where(x => x.Start == currentStart || x.Start == currentStart + 1)
                .OrderBy(x => x.Start)
                .Select(x => x.Session)
                .ToList();

            if (open.Count == 0)
            {
                var current = sessions.FirstOrDefault(x => x.CurrentSession);
                if (current != null)
                    open.Add(current);
            }
            return open;
        }

        private static int? StartYear(string? sessionName)
        {
            var match = SessionStartYear.Match(sessionName ?? "");
            return match.Success ? int.Parse(match.Groups[1].Value) : null;
        }

        // branch logo, else group logo; only a plain site-relative image path is returned
        private async Task<string?> GetLogoPathAsync(SchoolKey school)
        {
            const string sql = @"SELECT TOP 1 COALESCE(NULLIF(LTRIM(RTRIM(b.LogoPath)), ''), NULLIF(LTRIM(RTRIM(g.LogoPath)), ''))
                                 FROM MstBranchMaster b WITH (NOLOCK)
                                 LEFT JOIN MstGroupMaster g WITH (NOLOCK) ON g.GroupCode = b.GroupCode
                                 WHERE b.GroupCode = @GroupCode AND b.BranchCode = @BranchCode";
            using var con = new SqlConnection(_connectionString);
            var path = (await con.ExecuteScalarAsync<string?>(sql, new { school.GroupCode, school.BranchCode }))?.Replace('\\', '/');
            return path != null && SafeLogoPath.IsMatch(path) && !path.Contains("..") && !path.StartsWith("//") ? path : null;
        }

        private async Task<List<ShareDomain>> GetClassesAsync(SchoolKey school)
        {
            const string sql = "SELECT ClassCode, ClassName FROM MstBranchClass WITH (NOLOCK) WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode ORDER BY ClassId";
            using var con = new SqlConnection(_connectionString);
            var classes = await con.QueryAsync<(string? ClassCode, string? ClassName)>(sql,
                new { school.GroupCode, school.BranchCode });
            return classes
                .Where(x => !string.IsNullOrWhiteSpace(x.ClassCode))
                .Select(x => Item(x.ClassCode, x.ClassName))
                .ToList();
        }

        private static string Text(string? value, string fallback) =>
            string.IsNullOrWhiteSpace(value) ? fallback : value.Trim();

        private static ShareDomain Item(string? value, string? text) => new() { ValueField = value, TextField = text };
    }
}
