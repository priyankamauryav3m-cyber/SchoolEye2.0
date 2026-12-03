using DomainModel.User;
namespace ApplicationInterface.User
{
    public interface IUser
    {
        AuthenticateResponse User { get; }
        Task<bool> UserExists(string username);
        Task<UserModels> AuthenticateUser(UserModels userModel);
        Task<UserModels> AuthenticateUserEmail(string request);
        Task<UserModels> GetUser(string loginId);
        // true when the (valid) user has the given (valid) role, e.g. "V3MAdmin"
        Task<bool> IsUserInRoleAsync(string userSid, string roleName);
        // the logged-in user's own profile (safe fields only)
        Task<MyProfileResponse?> GetMyProfileAsync(int userSid);
        // the logged-in student's own dashboard profile (student found from the user, never from the client)
        Task<StudentDashboardProfile?> GetStudentDashboardProfileAsync(int userSid);
        public List<UserDetails> GetUserDetails(string UserTypeId, int HospitalId, int VCID, int IsActive, string LoginName, string GroupCode);
        // Code: 1 sent, 2 user not found, 3 not the user's own email / mobile, 4 SMS not sent; Minutes = OTP validity
        Task<(int Code, int Minutes)> GenerateAndSendOtpAsync(int userId, string sendTo);
        Task<int> VerifyOtpAsync(int userId, string otpCode); 
        Task<UserModels?> GetUserByIdAsync(int userId);
        Task SaveTrustedDeviceAsync(int userId, Guid deviceToken);

         public Task<bool> IsTrustedDeviceAsync(int userId, Guid deviceToken);

        Task RemoveTrustedDeviceAsync(int userId, Guid deviceToken);

        // forgot password: reset link by email
        Task SendPasswordResetLinkAsync(string usernameOrEmail);
        Task<int> ValidatePasswordResetTokenAsync(string token);
        Task<int> ResetPasswordWithTokenAsync(string token, string newPassword);

        // same encryption as the old UserDAL.EncryptPassword (tokens read by the old pages)
        string EncryptPassword(string toEncryptPassword, bool useHashing);
        string DecryptPassword(string cipherString, bool useHashing);
    }
}
