/*
    Menu: "Fee Approval Setting" (/FeeApprovalSetting) under Fee Management -> Configuration.
    Run after 01_FeeApprovalSetting_Procedures.sql.

    Given to School Admin, GroupAdmin and V3MAdmin only (view + modify), because this page can switch the approval off.
    Other roles: Role Master -> Menu Activity (Modify right is needed to change the setting).
    Can be run again safely. Rollback: FeeApprovalSetting_Rollback.sql
*/
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
GO
DECLARE @FeatureId INT, @ModuleId INT, @FeatureName NVARCHAR(200);

-- both spellings are used in the project (Configuration / Configration)
SELECT TOP 1 @FeatureId = f.FeatureId, @ModuleId = f.ModuleId, @FeatureName = f.FeaturesName
FROM dbo.MstFeaturesList f
INNER JOIN dbo.MstModule m ON m.ModuleId = f.ModuleId
WHERE m.MName LIKE 'Fee%' AND f.FeaturesName LIKE '%Config%'
ORDER BY CASE WHEN m.MName = 'Fee Management' THEN 0 ELSE 1 END, CASE WHEN f.IsValid = 1 THEN 0 ELSE 1 END, f.FeatureId;

IF @FeatureId IS NULL
BEGIN
    RAISERROR('Configuration menu was not found under Fee Management. Nothing was added. Features of the fee module are listed below.', 16, 1);
    SELECT m.ModuleId, m.MName, f.FeatureId, f.FeaturesName
    FROM dbo.MstModule m INNER JOIN dbo.MstFeaturesList f ON f.ModuleId = m.ModuleId WHERE m.MName LIKE '%Fee%';
    RETURN;
END

IF NOT EXISTS (SELECT 1 FROM dbo.MstActivityList WHERE URL = '/FeeApprovalSetting')
    INSERT INTO dbo.MstActivityList (ActivityName, DisplayName, DisplayOrder, IsValid, FeatureId, CreatedBy, CreatedDate, URL, LabelIcon)
    SELECT 'Fee Approval Setting', 'Fee Approval Setting', ISNULL(MAX(DisplayOrder), 0) + 1, 1, @FeatureId, 'Migration', GETDATE(),
           '/FeeApprovalSetting', 'bi bi-toggle-on'
    FROM dbo.MstActivityList WHERE FeatureId = @FeatureId;

INSERT INTO dbo.MST_ACMapping (RoleId, ModuleId, FeatureId, ActivityId, IsActive, CreatedBy, CreatedDate, IsAdd, IsModifiy, IsPrint, IsExportToExcel, IsPII)
SELECT r.RoleId, @ModuleId, @FeatureId, a.ActivityId, 1, 'Migration', GETDATE(), 1, 1, 0, 0, 0
FROM dbo.MstRoles r
INNER JOIN dbo.MstActivityList a ON a.URL = '/FeeApprovalSetting'
WHERE ISNULL(r.IsValid, 0) = 1 AND r.RoleName IN ('School Admin', 'GroupAdmin', 'V3MAdmin')
  AND NOT EXISTS (SELECT 1 FROM dbo.MST_ACMapping x WHERE x.RoleId = r.RoleId AND x.ActivityId = a.ActivityId);

PRINT CONCAT('Menu is under: ', @FeatureName);

-- check: roles that have the page now
SELECT r.RoleName, a.DisplayName, a.URL, m.IsModifiy
FROM dbo.MST_ACMapping m
INNER JOIN dbo.MstActivityList a ON a.ActivityId = m.ActivityId AND a.URL = '/FeeApprovalSetting'
INNER JOIN dbo.MstRoles r ON r.RoleId = m.RoleId;
GO
