/*
    Fee Phase 2 rollback.
    To only switch the approvals off, run just step 1 (the API then saves everything directly, as before).
    Steps 2 and 3 need the previous API build.
    The table V3M_FIN_ApprovalRequest is kept: it is the record of who approved what.
*/
-- 1. switch off
DELETE FROM dbo.DefaultSettings WHERE KeyName IN ('FeeApprovalFor', 'FeeApprovalRoles');
GO
-- 2. menu
DELETE AM FROM MST_ACMapping AM INNER JOIN MstActivityList MA ON MA.ActivityId = AM.ActivityId WHERE MA.URL = '/FeeApprovals';
DELETE FROM MstActivityList WHERE URL = '/FeeApprovals';
GO
-- 3. procedures
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspGetApprovalRequestList;
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspCompleteApprovalRequest;
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspDecideApprovalRequest;
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspSubmitApprovalRequest;
GO
