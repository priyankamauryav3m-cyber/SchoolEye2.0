using DomainModel.Admin;
using ServerWebUI.Components.CommonClass;

namespace ServerWebUI.Components.Common
{

    public class PermissionState
    {
        private readonly SecureUrlService _secureUrl;
        public PermissionState(SecureUrlService secureUrl) => _secureUrl = secureUrl;


        public List<SuperAdminModule> Features { get; set; } = new();
        public event Action? OnChange;
        public string RoleId { get; set; }
        public bool isAdd { get; set; }
        public bool isModifiy { get; set; }
        public bool isPrint { get; set; }
        public bool isPII { get; set; }
        public bool isExportToExcel { get; set; }
        public bool Action1 { get; set; }
        public bool Action2 { get; set; }
        public bool Action3 { get; set; }
        public List<RolebaseActivity> Activities { get; set; } = new();
        public string DashboardUrl { get; set; } = "";
        public bool HasPermission(string activityName, Func<RolebaseActivity, bool> selector)
        {
            // page urls may be encrypted (/p/...) -> compare with the real page path
            activityName = _secureUrl.ToRealPath(activityName);
            var activity = Activities.FirstOrDefault(x => x.URL != null && activityName.Contains(x.URL.Trim(), StringComparison.OrdinalIgnoreCase));
            return activity != null && selector(activity);
        }
       
        private readonly TaskCompletionSource _activitiesLoaded = new(TaskCreationOptions.RunContinuationsAsynchronously);

        // true when the role's menu (activities) has been loaded by the NavMenu
        public bool IsLoaded => _activitiesLoaded.Task.IsCompleted;

        // pages wait here until the NavMenu has loaded the role's activities (false = not loaded in time)
        public async Task<bool> WaitForActivitiesAsync(TimeSpan timeout)
        {
            var finished = await Task.WhenAny(_activitiesLoaded.Task, Task.Delay(timeout));
            return finished == _activitiesLoaded.Task;
        }

        // is this page (url) mapped in the logged-in role's menu
        // exact path match (query string ignored), so "/" or a blank activity url never opens every page
        public bool IsPageMapped(string url)
        {
            var path = NormalizePath(_secureUrl.ToRealPath(url));
            if (path.Length == 0)
                return false;

            return Activities.Any(x => !string.IsNullOrWhiteSpace(x.URL)
                && string.Equals(NormalizePath(x.URL), path, StringComparison.OrdinalIgnoreCase));
        }

        private static string NormalizePath(string? url)
        {
            if (string.IsNullOrWhiteSpace(url))
                return string.Empty;

            var path = url.Trim();
            var cut = path.IndexOfAny(new[] { '?', '#' });
            if (cut >= 0)
                path = path.Substring(0, cut);

            return path.Trim('/');
        }

        public void SetFromRoleActivities(string roleId, List<RolebaseActivity> activities)
        {
            RoleId = roleId;
            Activities = activities ?? new();
            _activitiesLoaded.TrySetResult();
            NotifyStateChanged();

        }
      
        private void NotifyStateChanged()=> OnChange?.Invoke();

        public void SetMenus(string roleId, List<RolebaseActivity> activities, List<SuperAdminModule> features)
        {
            
            RoleId = roleId;
            Activities = activities;
            Features = features;
            OnChange?.Invoke();
        }
        public List<BreadcrumbItem> GetBreadcrumb(string currentUrl)
        {
            currentUrl = _secureUrl.ToRealPath(currentUrl);
            var result = new List<BreadcrumbItem>();

            result.Add(new BreadcrumbItem
            {
                Text = "Home",
                Url = DashboardUrl
            });

            foreach (var module in Features)
            {
                foreach (var feat in module.Features)
                {
                    var activity = feat.Activites
                        .FirstOrDefault(x =>
                            !string.IsNullOrEmpty(x.URL) &&
                            currentUrl.Contains(x.URL,
                            StringComparison.OrdinalIgnoreCase));

                    if (activity != null)
                    {
                        result.Add(new BreadcrumbItem
                        {
                            Text = module.MName
                        });

                        result.Add(new BreadcrumbItem
                        {
                            Text = feat.FeaturesName
                        });

                        result.Add(new BreadcrumbItem
                        {
                            Text = activity.DisplayName,
                            Url = activity.URL,
                            IsCurrent = true
                        });

                        return result;
                    }
                }
            }

            return result;
        }
    }


}
