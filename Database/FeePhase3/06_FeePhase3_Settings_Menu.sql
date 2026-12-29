/*
    Fee Phase 3 - run last (after the API / UI are deployed).
    1. FeeApprovalFor: adds the new work to branches that use the approval queue (blank or missing = left alone)
    2. Menu: "Student Advance" (/StudentAdvance) and "Fee Position Report" (/FeePositionReport), for the roles that have View Student Receipt
    Can be run again safely. Rollback: FeePhase3_Rollback.sql
*/
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
GO
UPDATE dbo.DefaultSettings SET KeyValue = CONCAT(KeyValue, N',CHALLAN_REOPEN,ADVANCE_TRANSFER,ADVANCE_REFUND,ADVANCE_REVERSAL')
WHERE KeyName = 'FeeApprovalFor' AND LTRIM(ISNULL(KeyValue, '')) <> ''
  AND KeyValue NOT LIKE '%CHALLAN[_]REOPEN%' AND KeyValue NOT LIKE '%ADVANCE[_]%';
GO
INSERT INTO MstActivityList (ActivityName, DisplayName, DisplayOrder, IsValid, FeatureId, CreatedBy, CreatedDate, URL, LabelIcon)
SELECT n.Name, n.Name, n.Ord, 1, (SELECT TOP 1 FeatureId FROM MstActivityList WHERE URL = '/ViewStudentReceipt'), 'Migration', GETDATE(), n.URL, n.Icon
FROM (VALUES ('Student Advance', 57, '/StudentAdvance', 'bi bi-piggy-bank'),
             ('Fee Position Report', 58, '/FeePositionReport', 'bi bi-file-earmark-spreadsheet')) n (Name, Ord, URL, Icon)
WHERE EXISTS (SELECT 1 FROM MstActivityList WHERE URL = '/ViewStudentReceipt')
  AND NOT EXISTS (SELECT 1 FROM MstActivityList a WHERE a.URL = n.URL);
GO
INSERT INTO MST_ACMapping (RoleId, ModuleId, FeatureId, ActivityId, IsActive, CreatedBy, CreatedDate, IsAdd, IsModifiy, IsPrint, IsExportToExcel, IsPII)
SELECT am.RoleId, am.ModuleId, am.FeatureId, n.ActivityId, am.IsActive, 'Migration', GETDATE(), am.IsAdd, am.IsModifiy, am.IsPrint, am.IsExportToExcel, am.IsPII
FROM MST_ACMapping am
INNER JOIN MstActivityList o ON o.ActivityId = am.ActivityId AND o.URL = '/ViewStudentReceipt'
INNER JOIN MstActivityList n ON n.URL IN ('/StudentAdvance', '/FeePositionReport')
WHERE NOT EXISTS (SELECT 1 FROM MST_ACMapping x WHERE x.RoleId = am.RoleId AND x.ActivityId = n.ActivityId);
GO
