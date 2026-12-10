namespace ServerWebUI.Components.CommonClass
{
    // MainLayout opens every app page only when it is mapped in the logged-in role's menu
    // (Role -> Feature -> Activity). Put [SkipRoleMenuCheck] on a page that is not a menu page
    // (dashboards, my profile, pages opened from another page) so the check is not applied to it.
    [AttributeUsage(AttributeTargets.Class, Inherited = false)]
    public sealed class SkipRoleMenuCheckAttribute : Attribute
    {
    }
}
