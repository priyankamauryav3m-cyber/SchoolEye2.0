/*
    Fee Phase 3 rollback (needs the previous API build). After it, run Database/FeePhase2/02_ApprovalRequest_Procedures.sql
    and 07_V3M_FIN_CancelStudentReceipt_Rollback.sql (receipt cancel without the "reopen first" check),
    to put the Phase 2 approval procedures back.
    V3M_FIN_AdvanceTransaction and the approval rows are kept: they are the record of money already moved. Because old rows
    can have the new request types, the wider check constraint is kept as well (harmless).
*/
UPDATE dbo.DefaultSettings SET KeyValue = REPLACE(KeyValue, N',CHALLAN_REOPEN,ADVANCE_TRANSFER,ADVANCE_REFUND,ADVANCE_REVERSAL', N'')
WHERE KeyName = 'FeeApprovalFor';
GO
DELETE AM FROM MST_ACMapping AM INNER JOIN MstActivityList MA ON MA.ActivityId = AM.ActivityId WHERE MA.URL IN ('/StudentAdvance', '/FeePositionReport');
DELETE FROM MstActivityList WHERE URL IN ('/StudentAdvance', '/FeePositionReport');
GO
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspGetFeePositionReport;
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspClaimApprovedRefund;
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspGetStudentAdvanceAccount;
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspGetAdvanceAdjustment;
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspPostAdvanceTransaction;
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspReopenStudentChallan;
GO
