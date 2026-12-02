using ApplicationInterface.Common;
using Dapper;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using System.Data;

namespace Infrastructure.Common
{
    public class DefaultSettingService : IDefaultSettingService
    {
        private readonly string _connectionString;

        public DefaultSettingService(IConfiguration configuration)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
                ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
        }

        public async Task<string> GetValueAsync(string groupCode, string branchCode, string keyName)
        {
            if (string.IsNullOrWhiteSpace(groupCode) || string.IsNullOrWhiteSpace(branchCode) || string.IsNullOrWhiteSpace(keyName))
                return "";

            using var con = new SqlConnection(_connectionString);
            var value = await con.ExecuteScalarAsync<string?>("Usp_GetDefaultSettingValue",
                new { GroupCode = groupCode.Trim(), BranchCode = branchCode.Trim(), KeyName = keyName.Trim() },
                commandType: CommandType.StoredProcedure);
            return value?.Trim() ?? "";
        }

        public async Task<bool> IsEnabledAsync(string groupCode, string branchCode, string keyName)
        {
            var value = await GetValueAsync(groupCode, branchCode, keyName);
            return value == "1" || value.Equals("true", StringComparison.OrdinalIgnoreCase)
                   || value.Equals("yes", StringComparison.OrdinalIgnoreCase);
        }
    }
}
