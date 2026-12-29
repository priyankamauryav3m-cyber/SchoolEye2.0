/*
    V3M_FIN_UspGetInvoicedFeeHeadMonths  (Edit Invoice -> Add Fee Head: months that come ticked + disabled)

    Problem : Usp_EditInvoiceFeeheadMonthNoUpdate also returned the months of cancelled invoices, so a fee head of a cancelled
              Apr - Jun invoice could not be added to the active invoice.
    Change  : new procedure, only months of ACTIVE invoices (Ch_Status > 0) and valid fee head rows.
              The old procedure is not changed and not dropped.
    Caller  : StudentInvoiceService.GetInvoiceFeeheadMonthNo
    Rollback: deploy the old API, then
              DROP PROCEDURE dbo.V3M_FIN_UspGetInvoicedFeeHeadMonths;
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetInvoicedFeeHeadMonths
    @GroupCode VARCHAR(20), @BranchCode VARCHAR(20), @SessionId BIGINT, @StudentId BIGINT, @FeeHeadId INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT DISTINCT m.StudentId, d.FeeHeadId, d.MonthNo
    FROM dbo.V3M_FIN_MstInvoice m
    INNER JOIN dbo.V3M_FIN_DetInvoice d ON d.InvoiceId = m.InvoiceId
    WHERE m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode AND m.SessionId = @SessionId AND m.StudentId = @StudentId
      AND m.Ch_Status > 0 AND d.IsValid = 1 AND d.FeeHeadId = @FeeHeadId
    ORDER BY d.MonthNo;
END
GO
