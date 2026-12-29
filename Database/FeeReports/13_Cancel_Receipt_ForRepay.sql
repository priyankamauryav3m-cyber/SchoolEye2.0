/*
    13 - Cancel one receipt so it can be paid again (no rows are deleted)
    Uses V3M_FIN_CancelStudentReceipt: invoices / late fee invoice / fee head ledger / student balance are reversed,
    the receipt stays with Valid = 0 for the audit trail.
    @SettleMode = 0: the cash is NOT kept as advance and NOT refunded (receipt was wrong, it is paid again).

    Step 1: run only the SELECT, check that the receipt is the one of 18420.
    Step 2: put its ReceiptId in @ReceiptId and run the whole file.
*/
SET NOCOUNT ON;

DECLARE @GroupCode VARCHAR(10) = '01',
        @BranchCode VARCHAR(10) = '01',
        @SessionId BIGINT = 1043,
        @StudentId BIGINT = 71,
        @ReceiptId BIGINT = 0,                  -- fill from step 1
        @CancelledBy VARCHAR(50) = 'admin',     -- your user name
        @Result INT;

-- Step 1: valid receipts of the student
SELECT rm.ReceiptId, rm.ReceiptNo, rm.CreatedDate, rm.TotalAmount, rm.PaidAmount, rm.LateFee, rm.Balance, rm.Valid
FROM V3M_FIN_StudentReceiptMaster rm
WHERE rm.GroupCode = @GroupCode AND rm.BranchCode = @BranchCode
  AND rm.SessionId = @SessionId AND rm.StudentId = @StudentId AND rm.Valid = 1
ORDER BY rm.ReceiptId;

-- Step 2: cancel
IF @ReceiptId > 0
BEGIN
    EXEC dbo.V3M_FIN_CancelStudentReceipt
         @ReceiptId    = @ReceiptId,
         @GroupCode    = @GroupCode,
         @BranchCode   = @BranchCode,
         @CancelledBy  = @CancelledBy,
         @CancelReason = 'Wrong entry, paid again',
         @CancelType   = 1,
         @Result       = @Result OUTPUT,
         @SettleMode   = 0;

    SELECT @Result AS Result;   -- 1 = cancelled

    -- check: receipt Valid = 0, invoices back to due
    SELECT rm.ReceiptId, rm.ReceiptNo, rm.PaidAmount, rm.Valid
    FROM V3M_FIN_StudentReceiptMaster rm
    WHERE rm.GroupCode = @GroupCode AND rm.BranchCode = @BranchCode AND rm.ReceiptId = @ReceiptId;

    SELECT mi.InvoiceId, mi.InvoiceNo, mi.PeriodId, mi.TotalAmount, mi.ReceivedAmount, mi.Ch_Status, mi.Narration
    FROM V3M_FIN_MstInvoice mi
    WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode
      AND mi.SessionId = @SessionId AND mi.StudentId = @StudentId
    ORDER BY mi.InvoiceId;

    SELECT Balance AS StudentBalance
    FROM V3M_Fin_StudentBalance
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId
      AND StudentId = @StudentId AND IsValid = 1;
END
