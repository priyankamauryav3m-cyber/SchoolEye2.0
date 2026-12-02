using System.Threading.Tasks;

namespace ApplicationInterface.Common
{
    public interface IDefaultSettingService
    {
        Task<string> GetValueAsync(string groupCode, string branchCode, string keyName);

        Task<bool> IsEnabledAsync(string groupCode, string branchCode, string keyName);
    }
}
