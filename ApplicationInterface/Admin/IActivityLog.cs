using DomainModel.Admin;
using System.Collections.Generic;
using System.Threading.Tasks;

namespace ApplicationInterface.Admin
{
    // Recent Activity of the admin dashboard
    public interface IActivityLog
    {
        // saves one action; never throws (a log failure must not fail the real work)
        Task LogAsync(ActivityLogEntry entry);

        // latest actions of the school (usp_ActivityLog_Recent)
        Task<IEnumerable<ActivityLogItem>> GetRecentAsync(string groupCode, string branchCode, int top);
    }
}
