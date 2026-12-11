using ApplicationInterface.Admin;
using Dapper;
using DomainModel.Admin;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using System;
using System.Collections.Generic;
using System.Data;
using System.Linq;
using System.Threading.Tasks;

namespace Infrastructure.Admin
{
    public class EnquiryAssignmentService : IEnquiryAssignmentRepository
    {
        private readonly string _connectionString;

        public EnquiryAssignmentService(IConfiguration configuration)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
                ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
        }

        public async Task<int> GetAccessLevel(int userSid)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                return await con.ExecuteScalarAsync<int>(
                    "ENQ_UspGetEnquiryAccessLevel",
                    new { UserSid = userSid },
                    commandType: CommandType.StoredProcedure);
            }
            catch (Exception ex)
            {
                throw new Exception("Error fetching enquiry access level", ex);
            }
        }

        public async Task<bool> CanAccessEnquiry(string groupCode, string branchCode, int userSid, long enquiryId)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", groupCode);
                param.Add("@BranchCode", branchCode);
                param.Add("@UserSid", userSid);
                param.Add("@EnquiryId", enquiryId);
                param.Add("@CanAccess", dbType: DbType.Boolean, direction: ParameterDirection.Output);
                await con.ExecuteAsync("ENQ_UspCanAccessEnquiry", param, commandType: CommandType.StoredProcedure);
                return param.Get<bool?>("@CanAccess") ?? false;
            }
            catch (Exception ex)
            {
                throw new Exception("Error checking enquiry access", ex);
            }
        }

        public async Task<List<AssignableUserResponse>> GetAssignableUsers(string groupCode, string branchCode, long sessionId)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var result = await con.QueryAsync<AssignableUserResponse>(
                    "ENQ_UspGetAssignableUsers",
                    new { GroupCode = groupCode, BranchCode = branchCode, SessionId = sessionId },
                    commandType: CommandType.StoredProcedure);
                return result.ToList();
            }
            catch (Exception ex)
            {
                throw new Exception("Error fetching assignable users", ex);
            }
        }

        public async Task<List<MasterEnquiryResponse>> GetMasterEnquiryList(string groupCode, string branchCode, MasterEnquiryFilterRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", groupCode);
                param.Add("@BranchCode", branchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@FromDate", request.FromDate?.Date, DbType.Date);
                param.Add("@ToDate", request.ToDate?.Date, DbType.Date);
                param.Add("@Course", request.Course ?? "");
                param.Add("@Source", request.Source ?? "");
                param.Add("@FollowStatus", request.FollowStatus);
                param.Add("@EnquiryState", request.EnquiryState);
                param.Add("@AssignFilter", request.AssignFilter);
                param.Add("@AssignedToUserSid", request.AssignedToUserSid);
                param.Add("@SearchText", request.SearchText?.Trim() ?? "");
                var result = await con.QueryAsync<MasterEnquiryResponse>(
                    "ENQ_UspGetMasterEnquiryList",
                    param,
                    commandType: CommandType.StoredProcedure);
                return result.ToList();
            }
            catch (Exception ex)
            {
                throw new Exception("Error fetching master enquiry list", ex);
            }
        }

        public async Task<EnquiryAssignmentResult> AssignSelected(string groupCode, string branchCode, string createdBy, AssignSelectedEnquiryRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", groupCode);
                param.Add("@BranchCode", branchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@EnquiryIds", string.Join(",", request.EnquiryIds.Where(x => x > 0).Distinct()));
                param.Add("@AssignToUserSid", request.AssignToUserSid);
                param.Add("@Remarks", request.Remarks);
                param.Add("@CreatedBy", createdBy);
                param.Add("@Result", dbType: DbType.Int32, direction: ParameterDirection.Output);
                param.Add("@Message", dbType: DbType.String, size: 250, direction: ParameterDirection.Output);
                param.Add("@AssignMode", string.IsNullOrWhiteSpace(request.AssignMode) ? "Manual" : request.AssignMode.Trim());
                await con.ExecuteAsync("ENQ_UspAssignSelectedEnquiry", param, commandType: CommandType.StoredProcedure);
                return new EnquiryAssignmentResult
                {
                    Result = param.Get<int?>("@Result") ?? 0,
                    Message = param.Get<string?>("@Message")
                };
            }
            catch (Exception ex)
            {
                throw new Exception("Error in selected enquiry assignment", ex);
            }
        }

        public async Task<EnquiryAssignmentSummaryResponse> GetSummary(string groupCode, string branchCode, long sessionId)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                using var multi = await con.QueryMultipleAsync(
                    "ENQ_UspGetEnquiryAssignmentSummary",
                    new { GroupCode = groupCode, BranchCode = branchCode, SessionId = sessionId },
                    commandType: CommandType.StoredProcedure);
                var response = new EnquiryAssignmentSummaryResponse
                {
                    Kpi = await multi.ReadFirstOrDefaultAsync<EnquiryAssignmentKpi>() ?? new EnquiryAssignmentKpi(),
                    Users = (await multi.ReadAsync<EnquiryAssignmentUserSummary>()).ToList()
                };
                return response;
            }
            catch (Exception ex)
            {
                throw new Exception("Error fetching enquiry assignment summary", ex);
            }
        }

        public async Task<List<EnquiryAssignmentLogResponse>> GetAssignmentLog(string groupCode, string branchCode, EnquiryAssignmentLogRequest request)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var param = new DynamicParameters();
                param.Add("@GroupCode", groupCode);
                param.Add("@BranchCode", branchCode);
                param.Add("@SessionId", request.SessionId);
                param.Add("@FromDate", request.FromDate?.Date, DbType.Date);
                param.Add("@ToDate", request.ToDate?.Date, DbType.Date);
                param.Add("@UserSid", request.UserSid);
                var result = await con.QueryAsync<EnquiryAssignmentLogResponse>(
                    "ENQ_UspGetEnquiryAssignmentLog",
                    param,
                    commandType: CommandType.StoredProcedure);
                return result.ToList();
            }
            catch (Exception ex)
            {
                throw new Exception("Error fetching enquiry assignment log", ex);
            }
        }

        public async Task<List<EnquiryTaskNotificationResponse>> GetMyNotifications(string groupCode, string branchCode, int userSid)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                var result = await con.QueryAsync<EnquiryTaskNotificationResponse>(
                    "ENQ_UspGetMyAssignmentNotifications",
                    new { GroupCode = groupCode, BranchCode = branchCode, UserSid = userSid, Top = 20 },
                    commandType: CommandType.StoredProcedure);
                return result.ToList();
            }
            catch (Exception ex)
            {
                throw new Exception("Error fetching enquiry task notifications", ex);
            }
        }

        public async Task<EnquiryTaskNotificationDetailResponse> GetNotificationDetail(string groupCode, string branchCode, int userSid, long notificationId)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                using var multi = await con.QueryMultipleAsync(
                    "ENQ_UspGetAssignmentNotificationDetail",
                    new { GroupCode = groupCode, BranchCode = branchCode, UserSid = userSid, NotificationId = notificationId },
                    commandType: CommandType.StoredProcedure);
                var response = new EnquiryTaskNotificationDetailResponse
                {
                    Notification = await multi.ReadFirstOrDefaultAsync<EnquiryTaskNotificationResponse>(),
                    Enquiries = (await multi.ReadAsync<EnquiryTaskItemResponse>()).ToList()
                };
                return response;
            }
            catch (Exception ex)
            {
                throw new Exception("Error fetching enquiry task notification detail", ex);
            }
        }

        public async Task<int> MarkNotificationRead(string groupCode, string branchCode, int userSid, long notificationId)
        {
            try
            {
                using var con = new SqlConnection(_connectionString);
                return await con.ExecuteScalarAsync<int>(
                    "ENQ_UspMarkAssignmentNotificationRead",
                    new { GroupCode = groupCode, BranchCode = branchCode, UserSid = userSid, NotificationId = notificationId },
                    commandType: CommandType.StoredProcedure);
            }
            catch (Exception ex)
            {
                throw new Exception("Error updating enquiry task notification", ex);
            }
        }
    }
}
