/*
    Run first, READ ONLY. Nothing is changed.
    1. Foreign keys to V3M_FIN_MstInvoice / V3M_FIN_DetInvoice: the late fee invoice is deleted from these tables, so a key from
       another table (except DetInvoice -> MstInvoice) would stop the delete. Expected: no such row.
    2. Triggers on these tables. Expected: none.
    3. Objects that must exist. Expected: every row 'OK'.
*/
SET NOCOUNT ON;
SELECT OBJECT_NAME(parent_object_id) AS ChildTable, name AS ForeignKeyName, OBJECT_NAME(referenced_object_id) AS ParentTable
FROM sys.foreign_keys
WHERE referenced_object_id IN (OBJECT_ID('dbo.V3M_FIN_MstInvoice'), OBJECT_ID('dbo.V3M_FIN_DetInvoice'))
  AND NOT (parent_object_id = OBJECT_ID('dbo.V3M_FIN_DetInvoice') AND referenced_object_id = OBJECT_ID('dbo.V3M_FIN_MstInvoice'));

SELECT OBJECT_NAME(parent_id) AS TableName, name AS TriggerName, is_disabled
FROM sys.triggers WHERE parent_id IN (OBJECT_ID('dbo.V3M_FIN_MstInvoice'), OBJECT_ID('dbo.V3M_FIN_DetInvoice'));

SELECT x.Name, CASE WHEN OBJECT_ID('dbo.' + x.Name) IS NULL THEN 'MISSING' ELSE 'OK' END AS Status, x.Script
FROM (VALUES ('V3M_FIN_AdvanceTransaction', 'FeePhase3/01'), ('V3M_FIN_UspPostAdvanceTransaction', 'FeePhase3/03'),
             ('V3M_FIN_UspReopenStudentChallan', 'FeePhase3/02'), ('V3M_FIN_UspCheckReceiptCancel', 'FeePhase3/07'),
             ('V3M_FIN_FnReceiptInvoiceLines', 'EditStudentReceipt/01'), ('V3M_FIN_StudentTrans', '-'),
             ('V3M_FIN_CancelStudentReceipt', 'FeeReports/10'), ('Usp_CancelGeneratedStudentChallan', 'FeePhase1/01')) x (Name, Script);
GO
