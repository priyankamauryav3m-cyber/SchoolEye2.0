using ApplicationInterface.SchoolAdmin;
using ApplicationInterface.User;
using Dapper;
using DomainModel.SchoolAdmin;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using System;
using System.Collections.Generic;
using System.Data;
using System.Linq;
using System.Threading.Tasks;

namespace Infrastructure.SchoolAdmin
{
    public class UserMasterService : IUserMaster
    {
        private readonly string _connectionString;
        private readonly IUser _user;

        public UserMasterService(IConfiguration configuration, IUser user)
        {
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
                ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
            _user = user;
        }

        public async Task<UserMasterLookups> GetLookupsAsync()
        {
            using var con = new SqlConnection(_connectionString);
            using var multi = await con.QueryMultipleAsync("V3M_MstUsers_GetLookups", commandType: CommandType.StoredProcedure);
            return new UserMasterLookups
            {
                Roles = (await multi.ReadAsync<UserMasterRole>()).ToList(),
                UserTypes = (await multi.ReadAsync<UserMasterUserType>()).ToList()
            };
        }

        public async Task<IEnumerable<UserMasterRow>> GetUsersAsync(UserMasterSearch search)
        {
            using var con = new SqlConnection(_connectionString);
            var param = new DynamicParameters();
            param.Add("@GroupCode", search.GroupCode, DbType.AnsiString, size: 10);
            param.Add("@BranchCode", search.BranchCode, DbType.AnsiString, size: 10);
            param.Add("@RoleId", search.RoleId);
            param.Add("@UserName", search.UserName?.Trim() ?? "", DbType.AnsiString, size: 50);
            param.Add("@Valid", search.Valid);
            return await con.QueryAsync<UserMasterRow>("V3M_MstUsers_GetList", param, commandType: CommandType.StoredProcedure);
        }

        public async Task<int> SaveUserAsync(UserMasterSaveModel model)
        {
            // same encryption as login (SP_AuthenticateUserLogin compares UserPassword)
            string? encrypted = null;
            if (!string.IsNullOrEmpty(model.Password))
            {
                encrypted = _user.EncryptPassword(model.Password, true);
                if (encrypted.Length > 50)
                    return -4;
            }

            using var con = new SqlConnection(_connectionString);
            var param = new DynamicParameters();
            param.Add("@UserSid", model.UserSid);
            param.Add("@GroupCode", model.GroupCode, DbType.AnsiString, size: 10);
            param.Add("@BranchCode", model.BranchCode, DbType.AnsiString, size: 10);
            param.Add("@UserName", model.UserName?.Trim(), DbType.AnsiString, size: 50);
            param.Add("@UserPassword", encrypted, DbType.AnsiString, size: 50);
            param.Add("@UserTypeId", model.UserTypeId);
            param.Add("@RoleId", model.RoleId);
            param.Add("@MobileNo", model.MobileNo?.Trim(), DbType.AnsiString, size: 20);
            param.Add("@EmailId", model.EmailId?.Trim(), DbType.AnsiString, size: 50);
            param.Add("@ValidFrom", model.ValidFrom?.Date, DbType.Date);
            param.Add("@ValidTo", model.ValidTo?.Date, DbType.Date);
            param.Add("@RequiresTwoFactor", model.RequiresTwoFactor);
            param.Add("@CreatedBy", model.CreatedBy, DbType.AnsiString, size: 50);
            param.Add("@Result", dbType: DbType.Int32, direction: ParameterDirection.Output);

            await con.ExecuteAsync("V3M_MstUsers_Save", param, commandType: CommandType.StoredProcedure);
            return param.Get<int?>("@Result") ?? -99;
        }

        public async Task<int> SetStatusAsync(UserMasterStatusModel model)
        {
            using var con = new SqlConnection(_connectionString);
            var param = new DynamicParameters();
            param.Add("@GroupCode", model.GroupCode, DbType.AnsiString, size: 10);
            param.Add("@BranchCode", model.BranchCode, DbType.AnsiString, size: 10);
            param.Add("@UserSid", model.UserSid);
            param.Add("@IsValid", model.IsValid);
            param.Add("@Result", dbType: DbType.Int32, direction: ParameterDirection.Output);

            await con.ExecuteAsync("V3M_MstUsers_SetStatus", param, commandType: CommandType.StoredProcedure);
            return param.Get<int?>("@Result") ?? -1;
        }
    }
}
