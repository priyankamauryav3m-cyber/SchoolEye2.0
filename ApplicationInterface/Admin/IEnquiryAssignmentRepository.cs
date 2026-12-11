using DomainModel.Admin;
using System.Collections.Generic;
using System.Threading.Tasks;

namespace ApplicationInterface.Admin
{
    public interface IEnquiryAssignmentRepository
    {
        Task<int> GetAccessLevel(int userSid);
        Task<bool> CanAccessEnquiry(string groupCode, string branchCode, int userSid, long enquiryId);
        Task<List<AssignableUserResponse>> GetAssignableUsers(string groupCode, string branchCode, long sessionId);
        Task<List<MasterEnquiryResponse>> GetMasterEnquiryList(string groupCode, string branchCode, MasterEnquiryFilterRequest request);
        Task<EnquiryAssignmentResult> AssignSelected(string groupCode, string branchCode, string createdBy, AssignSelectedEnquiryRequest request);
        Task<EnquiryAssignmentSummaryResponse> GetSummary(string groupCode, string branchCode, long sessionId);
        Task<List<EnquiryAssignmentLogResponse>> GetAssignmentLog(string groupCode, string branchCode, EnquiryAssignmentLogRequest request);
        Task<List<EnquiryTaskNotificationResponse>> GetMyNotifications(string groupCode, string branchCode, int userSid);
        Task<EnquiryTaskNotificationDetailResponse> GetNotificationDetail(string groupCode, string branchCode, int userSid, long notificationId);
        Task<int> MarkNotificationRead(string groupCode, string branchCode, int userSid, long notificationId);
    }
}
