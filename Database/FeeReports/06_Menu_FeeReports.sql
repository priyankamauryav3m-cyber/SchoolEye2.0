/*
    Fee reports - run last (after the API / UI are deployed).
    Menu: "Fee Reconciliation" (/FeeReconciliation) and "Fee Audit Trail" (/FeeAuditTrail), for the roles that have Fee Position Report
    Can be run again safely. Rollback: FeeReports_Rollback.sql
*/
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
GO
INSERT INTO MstActivityList (ActivityName, DisplayName, DisplayOrder, IsValid, FeatureId, CreatedBy, CreatedDate, URL, LabelIcon)
SELECT n.Name, n.Name, n.Ord, 1, (SELECT TOP 1 FeatureId FROM MstActivityList WHERE URL = '/FeePositionReport'), 'Migration', GETDATE(), n.URL, n.Icon
FROM (VALUES ('Fee Reconciliation', 59, '/FeeReconciliation', 'bi bi-shield-check'),
             ('Fee Audit Trail', 60, '/FeeAuditTrail', 'bi bi-clock-history')) n (Name, Ord, URL, Icon)
WHERE EXISTS (SELECT 1 FROM MstActivityList WHERE URL = '/FeePositionReport')
  AND NOT EXISTS (SELECT 1 FROM MstActivityList a WHERE a.URL = n.URL);
GO
INSERT INTO MST_ACMapping (RoleId, ModuleId, FeatureId, ActivityId, IsActive, CreatedBy, CreatedDate, IsAdd, IsModifiy, IsPrint, IsExportToExcel, IsPII)
SELECT am.RoleId, am.ModuleId, am.FeatureId, n.ActivityId, am.IsActive, 'Migration', GETDATE(), am.IsAdd, am.IsModifiy, am.IsPrint, am.IsExportToExcel, am.IsPII
FROM MST_ACMapping am
INNER JOIN MstActivityList o ON o.ActivityId = am.ActivityId AND o.URL = '/FeePositionReport'
INNER JOIN MstActivityList n ON n.URL IN ('/FeeReconciliation', '/FeeAuditTrail')
WHERE NOT EXISTS (SELECT 1 FROM MST_ACMapping x WHERE x.RoleId = am.RoleId AND x.ActivityId = n.ActivityId);
GO
