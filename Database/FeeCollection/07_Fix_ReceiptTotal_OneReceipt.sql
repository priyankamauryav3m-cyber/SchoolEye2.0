/*
    Corrects TotalAmount / Balance of ONE receipt saved before 06 (e.g. 55000 -> 43000). Paid amount, invoices,
    ledger and student advance are not changed. Run once with @Commit = 0, check the result, then with @Commit = 1.
    Undo: the first result shows the old values.
*/
DECLARE @GroupCode VARCHAR(10) = '01', @BranchCode VARCHAR(10) = '01',
        @ReceiptNo VARCHAR(50) = '',           -- receipt to correct
        @NewTotal  DECIMAL(18,2) = 0,          -- dues of the months on the receipt + its late fee, e.g. 43000
        @Commit    BIT = 0;

SET XACT_ABORT ON;
IF @ReceiptNo = '' OR @NewTotal <= 0
    THROW 50001, 'Enter @ReceiptNo and @NewTotal first.', 1;

BEGIN TRANSACTION;

SELECT 'Before' AS Part, ReceiptId, ReceiptNo, PreviousBalance, TotalAmount, Concession, LateFee, PaidAmount, Balance
FROM dbo.V3M_FIN_StudentReceiptMaster
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptNo = @ReceiptNo AND Valid = 1;

UPDATE dbo.V3M_FIN_StudentReceiptMaster
SET TotalAmount = @NewTotal,
    Balance     = ISNULL(PreviousBalance, 0) + @NewTotal - ISNULL(Concession, 0) - ISNULL(PaidAmount, 0)
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptNo = @ReceiptNo AND Valid = 1;

IF @@ROWCOUNT <> 1
    THROW 50002, 'Exactly one valid receipt was not found. Nothing is changed.', 1;

SELECT 'After' AS Part, ReceiptId, ReceiptNo, PreviousBalance, TotalAmount, Concession, LateFee, PaidAmount, Balance
FROM dbo.V3M_FIN_StudentReceiptMaster
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptNo = @ReceiptNo AND Valid = 1;

IF @Commit = 1 COMMIT TRANSACTION; ELSE ROLLBACK TRANSACTION;
