using DomainModel.Admin;
using DomainModel.SchoolMaster;
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace ApplicationInterface.SuperAdmin
{
    public interface ISendSMS
    {
        public  Task<string> SaveSMSSentDetails(SMSSentModel model);
        Task<bool> SendSmsAsync(string mobileNo, string message);

        // ---------------- WhatsApp / SMS (Pinnacle) ----------------

        // student + father's WhatsApp / SMS number of a registration (Alert_Usp_GetRegistrationMessageContact)
        Task<WhatsAppRegistrationContact?> GetRegistrationWhatsAppContactAsync(long registrationId, string groupCode, string branchCode);

        // WhatsApp + SMS credentials of the group / branch (DefaultSettings, Alert_Usp_GetMessageProviderSettings)
        Task<MessageProviderSettings> GetMessageSettingsAsync(string groupCode, string branchCode);

        Task<WhatsAppSendResult> SendRegistrationWhatsAppAsync(WhatsAppRegistrationMessageRequest request, string? sentBy, CancellationToken cancellationToken = default);
        Task<WhatsAppSendResult> SendRegistrationSmsAsync(WhatsAppRegistrationMessageRequest request, string? sentBy, CancellationToken cancellationToken = default);

        Task<List<MessageHistoryRow>> GetMessageHistoryAsync(MessageHistoryRequest request);

        Task<SmsBalanceResult> GetSmsBalanceAsync(string groupCode, string branchCode, CancellationToken cancellationToken = default);

        // DefaultSettings LoginOTPMessage / LoginOTPMins of the group / branch
        Task<LoginOtpSettings> GetLoginOtpSettingsAsync(string groupCode, string branchCode);

        // login OTP by SMS with the branch's SMS settings and its LoginOTPMessage text
        Task<WhatsAppSendResult> SendLoginOtpSmsAsync(string groupCode, string branchCode, string mobileNo, string otp,
            int validMinutes, CancellationToken cancellationToken = default);
    }
}
