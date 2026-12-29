/*
    Fee Phase 2 - switches the approval queue ON for every branch in DefaultSettings, and adds the menu entry.
    Run this last (after the API / UI are deployed).

    FeeApprovalFor   : remove a type from the list, or blank the value, to save that work without approval again
    FeeApprovalRoles : MstRoles.RoleName, comma separated. At least one user OTHER than the cashier must have such a role.

    Menu: "Fee Approvals" (/FeeApprovals) for the roles that already have View Student Receipt; other roles from Role Master.
    Existing values / rows are not changed. Rollback: FeePhase2_Rollback.sql
*/
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
GO
INSERT INTO dbo.DefaultSettings (GroupCode, BranchCode, KeyName, KeyValue, Description)
SELECT b.GroupCode, b.BranchCode, k.KeyName, k.KeyValue, k.Description
FROM (SELECT DISTINCT GroupCode, BranchCode FROM dbo.DefaultSettings) b
CROSS JOIN (VALUES
    ('FeeApprovalFor',   N'CHALLAN_EDIT,CHALLAN_CANCEL,RECEIPT_EDIT,RECEIPT_CANCEL', 'Fee work that needs approval of another user (blank = none)'),
    ('FeeApprovalRoles', N'School Admin,Principal,GroupAdmin', 'Roles that can approve fee requests')) k (KeyName, KeyValue, Description)
WHERE NOT EXISTS (SELECT 1 FROM dbo.DefaultSettings d
                  WHERE d.GroupCode = b.GroupCode AND d.BranchCode = b.BranchCode AND d.KeyName = k.KeyName);
GO
IF NOT EXISTS (SELECT 1 FROM MstActivityList WHERE URL = '/FeeApprovals')
    INSERT INTO MstActivityList (ActivityName, DisplayName, DisplayOrder, IsValid, FeatureId, CreatedBy, CreatedDate, URL, LabelIcon)
    SELECT TOP 1 'Fee Approvals', 'Fee Approvals', 56, 1, FeatureId, 'Migration', GETDATE(), '/FeeApprovals', 'bi bi-check2-square'
    FROM MstActivityList WHERE URL = '/ViewStudentReceipt';
GO
INSERT INTO MST_ACMapping (RoleId, ModuleId, FeatureId, ActivityId, IsActive, CreatedBy, CreatedDate, IsAdd, IsModifiy, IsPrint, IsExportToExcel, IsPII)
SELECT am.RoleId, am.ModuleId, am.FeatureId, n.ActivityId, am.IsActive, 'Migration', GETDATE(), am.IsAdd, am.IsModifiy, am.IsPrint, am.IsExportToExcel, am.IsPII
FROM MST_ACMapping am
INNER JOIN MstActivityList o ON o.ActivityId = am.ActivityId AND o.URL = '/ViewStudentReceipt'
CROSS JOIN (SELECT ActivityId FROM MstActivityList WHERE URL = '/FeeApprovals') n
WHERE NOT EXISTS (SELECT 1 FROM MST_ACMapping x WHERE x.RoleId = am.RoleId AND x.ActivityId = n.ActivityId);
GO
