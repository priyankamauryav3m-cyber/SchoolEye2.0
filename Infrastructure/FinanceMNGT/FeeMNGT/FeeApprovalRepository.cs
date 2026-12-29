using ApplicationInterface.FinanceMNGT.FeeMNGT;
using Dapper;
using DomainModel.FinanceMNGT;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using System;
using System.Collections.Generic;
using System.Data;
using System.Threading.Tasks;

namespace Infrastructure.FinanceMNGT.FeeMNGT
{
    public class FeeApprovalRepository : IFeeApprovalRepository
    {
        private readonly string _connectionString;

        public FeeApprovalRepository(IConfiguration configuration)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
                ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
        }

        public async Task<int> Submit(FeeApprovalSubmitRequest request)
        {
            using var con = new SqlConnection(_connectionString);
            var param = new DynamicParameters();
            param.Add("@GroupCode", request.GroupCode);
            param.Add("@BranchCode", request.BranchCode);
            param.Add("@RequestType", request.RequestType);
            param.Add("@Operation", request.Operation);
            param.Add("@DocumentId", request.DocumentId);
            param.Add("@Summary", request.Summary);
            param.Add("@Reason", request.Reason);
            param.Add("@RefIds", request.RefIds);
            param.Add("@PayloadJson", request.PayloadJson);
            param.Add("@MakerId", request.MakerId);
            param.Add("@MakerName", request.MakerName);
            param.Add("@ForSessionId", request.SessionId);
            param.Add("@ForAmount", request.Amount);
            param.Add("@Result", dbType: DbType.Int32, direction: ParameterDirection.Output);
            param.Add("@RequestId", dbType: DbType.Int64, direction: ParameterDirection.Output);

            await con.ExecuteAsync("V3M_FIN_UspSubmitApprovalRequest", param, commandType: CommandType.StoredProcedure);
            return param.Get<int>("@Result");
        }

        public async Task<(int Result, FeeApprovalClaim? Claim)> Decide(FeeApprovalDecideRequest request, int checkerId, string? checkerName)
        {
            using var con = new SqlConnection(_connectionString);
            var param = new DynamicParameters();
            param.Add("@RequestId", request.RequestId);
            param.Add("@GroupCode", request.GroupCode);
            param.Add("@BranchCode", request.BranchCode);
            param.Add("@CheckerId", checkerId);
            param.Add("@CheckerName", checkerName);
            param.Add("@Approve", request.Approve);
            param.Add("@Remarks", request.Remarks);
            param.Add("@Result", dbType: DbType.Int32, direction: ParameterDirection.Output);

            var claim = await con.QueryFirstOrDefaultAsync<FeeApprovalClaim>(
                "V3M_FIN_UspDecideApprovalRequest", param, commandType: CommandType.StoredProcedure);
            return (param.Get<int>("@Result"), claim);
        }

        public async Task<(int Result, FeeApprovalClaim? Claim)> ClaimRefund(PayAdvanceRefundRequest request)
        {
            using var con = new SqlConnection(_connectionString);
            var param = new DynamicParameters();
            param.Add("@RequestId", request.RequestId);
            param.Add("@GroupCode", request.GroupCode);
            param.Add("@BranchCode", request.BranchCode);
            param.Add("@PaymentRef", request.PaymentRef);
            param.Add("@Result", dbType: DbType.Int32, direction: ParameterDirection.Output);

            var claim = await con.QueryFirstOrDefaultAsync<FeeApprovalClaim>(
                "V3M_FIN_UspClaimApprovedRefund", param, commandType: CommandType.StoredProcedure);
            return (param.Get<int>("@Result"), claim);
        }

        public Task Complete(long requestId, string groupCode, string branchCode, bool success, string? message) =>
            ExecuteComplete(requestId, 0, groupCode, branchCode, success, message);

        public Task CompleteRefund(long receiptId, string groupCode, string branchCode, string? message) =>
            ExecuteComplete(0, receiptId, groupCode, branchCode, true, message);

        private async Task ExecuteComplete(long requestId, long documentId, string groupCode, string branchCode, bool success, string? message)
        {
            using var con = new SqlConnection(_connectionString);
            await con.ExecuteAsync("V3M_FIN_UspCompleteApprovalRequest", new
            {
                RequestId = requestId,
                DocumentId = documentId,
                GroupCode = groupCode,
                BranchCode = branchCode,
                Success = success,
                ResultMessage = message
            }, commandType: CommandType.StoredProcedure);
        }

        public async Task<IEnumerable<FeeApprovalListItem>> GetList(FeeApprovalListRequest request, int userId)
        {
            using var con = new SqlConnection(_connectionString);
            return await con.QueryAsync<FeeApprovalListItem>("V3M_FIN_UspGetApprovalRequestList", new
            {
                request.GroupCode,
                request.BranchCode,
                UserId = userId,
                Status = string.IsNullOrWhiteSpace(request.Status) ? null : request.Status
            }, commandType: CommandType.StoredProcedure);
        }

        public async Task<FeeApprovalSetting> GetSetting(string groupCode, string branchCode, int userId)
        {
            using var con = new SqlConnection(_connectionString);
            return await con.QueryFirstAsync<FeeApprovalSetting>("V3M_FIN_UspGetFeeApprovalSetting", new
            {
                GroupCode = groupCode,
                BranchCode = branchCode,
                UserId = userId
            }, commandType: CommandType.StoredProcedure);
        }

        public async Task<int> SaveSetting(string groupCode, string branchCode, int userId, string? userName, string requestTypes, bool isOn)
        {
            using var con = new SqlConnection(_connectionString);
            var param = new DynamicParameters();
            param.Add("@GroupCode", groupCode);
            param.Add("@BranchCode", branchCode);
            param.Add("@UserId", userId);
            param.Add("@UserName", userName);
            param.Add("@RequestTypes", requestTypes);
            param.Add("@IsOn", isOn);
            param.Add("@Result", dbType: DbType.Int32, direction: ParameterDirection.Output);

            await con.ExecuteAsync("V3M_FIN_UspSaveFeeApprovalSetting", param, commandType: CommandType.StoredProcedure);
            return param.Get<int>("@Result");
        }
    }
}
