/*
    Fee Approval Setting rollback: removes the page's menu and procedures.
    DefaultSettings (FeeApprovalFor / FeeApprovalRoles) is not touched: the approval stays on / off as it was last set.
*/
DELETE AM FROM dbo.MST_ACMapping AM INNER JOIN dbo.MstActivityList MA ON MA.ActivityId = AM.ActivityId WHERE MA.URL = '/FeeApprovalSetting';
DELETE FROM dbo.MstActivityList WHERE URL = '/FeeApprovalSetting';
GO
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspSaveFeeApprovalSetting;
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspGetFeeApprovalSetting;
GO
