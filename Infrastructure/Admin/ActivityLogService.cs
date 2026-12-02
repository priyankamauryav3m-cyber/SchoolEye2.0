using ApplicationInterface.Admin;
using Dapper;
using DomainModel.Admin;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using System;
using System.Collections.Generic;
using System.Data;
using System.Threading.Tasks;

namespace Infrastructure.Admin
{
    public class ActivityLogService : IActivityLog
    {
        private readonly string _connectionString;
        private readonly ILogger<ActivityLogService> _logger;

        public ActivityLogService(IConfiguration configuration, ILogger<ActivityLogService> logger)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
                ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
            _logger = logger;
        }

        public async Task LogAsync(ActivityLogEntry entry)
        {
            if (entry == null || string.IsNullOrWhiteSpace(entry.GroupCode) || string.IsNullOrWhiteSpace(entry.BranchCode)
                || string.IsNullOrWhiteSpace(entry.ActivityType) || string.IsNullOrWhiteSpace(entry.Title))
                return;
            try
            {
                using var con = new SqlConnection(_connectionString);
                await con.ExecuteAsync("usp_ActivityLog_Insert", new
                {
                    entry.GroupCode,
                    entry.BranchCode,
                    entry.ActivityType,
                    entry.Title,
                    entry.Reference,
                    entry.ClassName,
                    PerformedBy = string.IsNullOrWhiteSpace(entry.PerformedBy) ? "System" : entry.PerformedBy,
                    entry.Status,
                    entry.EntityType,
                    entry.EntityId
                }, commandType: CommandType.StoredProcedure);
            }
            catch (Exception ex)
            {
                // only the activity row is lost; the action itself is already done
                _logger.LogWarning(ex, "Activity log could not be saved ({ActivityType}).", entry.ActivityType);
            }
        }

        public async Task<IEnumerable<ActivityLogItem>> GetRecentAsync(string groupCode, string branchCode, int top)
        {
            using var con = new SqlConnection(_connectionString);
            return await con.QueryAsync<ActivityLogItem>("usp_ActivityLog_Recent",
                new { GroupCode = groupCode, BranchCode = branchCode, Top = Math.Clamp(top, 1, 50) },
                commandType: CommandType.StoredProcedure);
        }
    }
}
