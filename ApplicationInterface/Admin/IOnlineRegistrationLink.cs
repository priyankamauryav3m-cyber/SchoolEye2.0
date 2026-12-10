using DomainModel.Admin;

namespace ApplicationInterface.SuperAdmin
{
    // public Online Registration Form (no login)
    public interface IOnlineRegistrationLink
    {
        Task<OnlineRegistrationLinkResult?> GetLinkAsync(OnlineRegistrationLinkRequest request);

        Task<List<OnlineRegistrationSchoolGroup>> GetSchoolsAsync();

        Task<(int Code, OnlineRegistrationFormInfo? Form)> GetFormAsync(string? key);

        Task<(int Code, OnlineRegistrationSubjects? Subjects)> GetSubjectsAsync(string? key, string? streamCode);

        Task<(int Code, RegistrationAgeCheckResult? Result)> CheckAgeAsync(OnlineRegistrationAgeRequest request);

        Task<(int Code, OnlineRegistrationSubmitResult? Result, string? Message)> RegisterAsync(OnlineRegistrationSubmitRequest request);
    }
}
