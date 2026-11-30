using DomainModel.Admin;
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using static DomainModel.Admin.SuperAdminDomain;

namespace ApplicationInterface.SuperAdmin
{
    public interface ISuperAdmin
    {
        public Task<List<ControlAccess>> GetControlAccessByRole(int roleId);
        public Task<(int insertCount, int updateCount)> AccessControlMappingData(List<ControlAccess> control);
        public Task<int> AddActivityData(SuperAdminActivity activity);
        public Task<int> AddFeaturesData(SuperAdminFeatures features);
        public Task<int> AddFeaturesDeleteData(int features);
        public Task<int> AddFeaturesEditData(SuperAdminFeatures features);
        public Task<int> AddModuleData(SuperAdminModule module);
        public Task<int> AddModuleDeleteData(int moduleId);
        public Task<int> AddModuleEditData(SuperAdminModule module);
        public Task<IEnumerable<RoleaBase>> GetRoleBasedShowRecord(int roleId);
        public Task<IEnumerable<SuperAdminActivity>> GetAddActivityData(int featureId);
        public Task<IEnumerable<SuperAdminFeatures>> GetAddFeaturesData(int moduleId);
        public Task<IEnumerable<SuperAdminModule>> GetAddModuleData();
        public Task<List<SuperAdminModule>> GetModuleTreeData();
        public Task<IEnumerable<RolebaseActivity>> GetRoleBasedActivity(int roleId);
        public Task DeleteAccessMappings(List<int> accessIds);
        public Task<IEnumerable<DashboardModel>> GetDashboardData();
        public Task<IEnumerable<RoleMenuOrderRow>> GetRoleMenuOrder(int roleId);
        public Task<int> SaveRoleMenuOrder(int roleId, List<RoleMenuOrderItem> items, string createdBy);
        public Task<int> ResetRoleMenuOrder(int roleId);
        // 1 = inserted, 0 = duplicate name, -1 = DB error, -2 = feature not found
        public Task<int> InsertMstActivityListNew(ActivityCreateRequest activity, string createdBy);
        // Activity page grid (Usp_GetMstActivityList)
        public Task<IEnumerable<ActivityListItem>> GetMstActivityList(ActivityListSearch search);
        // 2 = updated, 0 = same name already active in this feature, -1 = not found, -2 = feature not found, -99 = error
        public Task<int> UpdateMstActivityList(ActivityCreateRequest activity);
        // 1 = changed, -1 = not found, -4 = same name already active in this feature
        public Task<int> ActiveDeactiveMstActivity(ActivityStatusRequest request);
    }
}
