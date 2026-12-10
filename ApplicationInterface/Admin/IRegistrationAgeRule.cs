using DomainModel.Admin;

namespace ApplicationInterface.SuperAdmin
{
    // Min / Max age of a class (Registration Format > Map Class) checked against a date of birth
    public interface IRegistrationAgeRule
    {
        Task<RegistrationAgeCheckResult> CheckAsync(string groupCode, string branchCode, long sessionId, string? classCode, DateTime? dateOfBirth);
    }
}
