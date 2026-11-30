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

        // ---------------- WhatsApp (Pinnacle) ----------------

        // student + father's WhatsApp number of a registration (Adm_Registration + ADM_ParentDetails)
        Task<WhatsAppRegistrationContact?> GetRegistrationWhatsAppContactAsync(long registrationId, string groupCode, string branchCode);
        Task<WhatsAppProviderSettings> GetWhatsAppSettingsAsync(string groupCode, string branchCode);
        Task<WhatsAppSendResult> SendRegistrationWhatsAppAsync(WhatsAppRegistrationMessageRequest request, string? sentBy, CancellationToken cancellationToken = default);

        // ---------------- SMS (Pinnacle) ----------------
        // SMSProvider / SMSUserName / SMSPassword / SMSSenderId of the group / branch (DefaultSettings)
        Task<SmsProviderSettings> GetSmsSettingsAsync(string groupCode, string branchCode);

        Task<WhatsAppSendResult> SendRegistrationSmsAsync(WhatsAppRegistrationMessageRequest request, string? sentBy, CancellationToken cancellationToken = default);

        Task<List<MessageHistoryRow>> GetMessageHistoryAsync(MessageHistoryRequest request);

        Task<SmsBalanceResult> GetSmsBalanceAsync(CancellationToken cancellationToken = default);
    }
}
