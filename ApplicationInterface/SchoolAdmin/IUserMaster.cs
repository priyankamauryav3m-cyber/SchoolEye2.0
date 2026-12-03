using DomainModel.SchoolAdmin;
using System.Collections.Generic;
using System.Threading.Tasks;

namespace ApplicationInterface.SchoolAdmin
{
    public interface IUserMaster
    {
        // V3M_MstUsers_GetLookups: valid roles + user types
        Task<UserMasterLookups> GetLookupsAsync();

        // V3M_MstUsers_GetList
        Task<IEnumerable<UserMasterRow>> GetUsersAsync(UserMasterSearch search);

        // V3M_MstUsers_Save: 1 added, 2 updated, 3 user name exists, 4 email exists,
        // -1 not found, -2 password required, -3 invalid role / user type, -4 password too long, -99 error
        Task<int> SaveUserAsync(UserMasterSaveModel model);

        // V3M_MstUsers_SetStatus: 1 changed, -1 not found
        Task<int> SetStatusAsync(UserMasterStatusModel model);
    }
}
