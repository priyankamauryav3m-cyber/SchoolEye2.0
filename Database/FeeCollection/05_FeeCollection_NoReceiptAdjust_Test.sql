/*
    TEST of 05 (no receipt when the dues are adjusted from advance).
    Everything runs inside ONE transaction and is ROLLED BACK at the end: nothing is saved.
    Run it on a test / local database AFTER the two 05 procedure scripts.

    Test 1: student with open dues + advance >= dues, cash 0  -> no receipt row, invoice paid, advance reduced
    Test 2: same student set up again, cash > 0               -> receipt row is made as before
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;

-- optional: an open, overdue invoice that has a late fee config (0 = any open invoice)
DECLARE @TestInvoiceId BIGINT = 0;
-- late fee sent by the screen (like 400 in the reported case); 0 = no late fee
DECLARE @UiLateFee DECIMAL(18,2) = 400;

DECLARE @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @StudentId BIGINT, @ClassCode VARCHAR(20), @SectionId INT;

-- a student with one open invoice (no partial payment) in any branch
SELECT TOP 1 @GroupCode = mi.GroupCode, @BranchCode = mi.BranchCode, @SessionId = mi.SessionId, @StudentId = mi.StudentId,
             @ClassCode = mi.ClassCode
FROM V3M_FIN_MstInvoice mi
WHERE mi.Ch_Status = 1 AND mi.PeriodId <> 0 AND ISNULL(mi.ReceivedAmount, 0) = 0
  AND (@TestInvoiceId = 0 OR mi.InvoiceId = @TestInvoiceId)
  AND EXISTS (SELECT 1 FROM V3M_FIN_DetInvoice d WHERE d.InvoiceId = mi.InvoiceId AND d.Amount - d.Concession - ISNULL(d.WaiveOff, 0) > 0)
ORDER BY mi.InvoiceId DESC;

SELECT TOP 1 @SectionId = ISNULL(SectionId, 0) FROM StudentMaster
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId;

IF @StudentId IS NULL
BEGIN
    PRINT 'No student with an open invoice found - nothing to test.';
    RETURN;
END

BEGIN TRANSACTION;

-- open lines of ONE invoice of this student
DECLARE @InvoiceId BIGINT =
    (SELECT TOP 1 InvoiceId FROM V3M_FIN_MstInvoice
     WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId
       AND Ch_Status = 1 AND PeriodId <> 0 AND (@TestInvoiceId = 0 OR InvoiceId = @TestInvoiceId)
     ORDER BY InvoiceId DESC);

-- other open invoices of the student are closed for the test only (so the late fee gate does not stop it)
UPDATE V3M_FIN_MstInvoice SET Ch_Status = 0
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId
  AND Ch_Status IN (1, 2) AND InvoiceId <> @InvoiceId;

DECLARE @Due DECIMAL(18,2) =
    (SELECT SUM(Amount - Concession - ISNULL(WaiveOff, 0) - ISNULL(ReceivedAmt, 0)) FROM V3M_FIN_DetInvoice WHERE InvoiceId = @InvoiceId);
DECLARE @Advance DECIMAL(18,2) = @Due + @UiLateFee + 4000;
DECLARE @PrevBal DECIMAL(18,2) = -@Advance;

-- student has an advance bigger than the due
IF EXISTS (SELECT 1 FROM V3M_Fin_StudentBalance WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1)
    UPDATE V3M_Fin_StudentBalance SET Balance = -@Advance
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1;
ELSE
    INSERT INTO V3M_Fin_StudentBalance (GroupCode, BranchCode, StudentId, Balance, CreatedDate, CreatedBy, SessionId, IsValid)
    VALUES (@GroupCode, @BranchCode, @StudentId, -@Advance, GETDATE(), 'TEST', @SessionId, 1);

DECLARE @Heads dbo.FeeHeadDetailType;
INSERT INTO @Heads (FeeHeadId, PaidAmount, LumpsumAmount, MonthNoCsv, FeeHeadAmount, Concession, Deduction, StatusFlag, DetInvoiceId, AdjustAmount)
SELECT FeeHeadId, Amount - Concession - ISNULL(WaiveOff, 0) - ISNULL(ReceivedAmt, 0), Amount, CAST(MonthNo AS VARCHAR(10)), Amount,
       Concession, ISNULL(WaiveOff, 0), '1', CAST(DetInvoiceId AS INT), Amount - Concession - ISNULL(WaiveOff, 0) - ISNULL(ReceivedAmt, 0)
FROM V3M_FIN_DetInvoice
WHERE InvoiceId = @InvoiceId AND Amount - Concession - ISNULL(WaiveOff, 0) - ISNULL(ReceivedAmt, 0) > 0;

DECLARE @ReceiptsBefore INT =
    (SELECT COUNT(*) FROM V3M_FIN_StudentReceiptMaster WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId);
DECLARE @Today DATE = CAST(GETDATE() AS DATE);
DECLARE @RNo VARCHAR(50), @RId BIGINT;

------------------------------------------------------------------
-- Test 1: cash 0, all from advance, Fee Collection mode
------------------------------------------------------------------
EXEC dbo.V3M_FIN_InsertCounterReceiptDetails
    @StudentId = @StudentId, @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionId = @SessionId,
    @ClassCode = @ClassCode, @SectionId = @SectionId,
    @PaidAmount = 0, @Balance = -4000, @ReceiptTotalAmount = 0, @PaymentMode = 'Cash',
    @LateFee = @UiLateFee, @PreviousBalance = @PrevBal, @CreatedBy = 'TEST', @ReceiptDate = @Today, @BankAccountId = 1,
    @FeeHeadDetails = @Heads, @StudentReceiptNo = @RNo OUTPUT, @ReceiptId = @RId OUTPUT,
    @SkipReceiptWhenNoCash = 1;

-- late fee made without a receipt (only when the invoice was overdue and has a late fee config)
SELECT 'Test 1 late fee' AS Test,
       mi.InvoiceNo AS LateFeeInvoice, mi.TotalAmount AS LateFee, mi.Ch_Status AS Status_ShouldBe3,
       (SELECT COUNT(*) FROM V3M_FIN_FeeHeadLedger fl WHERE fl.InvoiceId = mi.InvoiceId AND fl.TransType = 'LF' AND fl.ReceiptId IS NULL) AS LfLedgerRows_NoReceipt,
       (SELECT COUNT(*) FROM V3M_FIN_StudentReceiptDetail rd WHERE rd.InvoiceId = mi.InvoiceId) AS ReceiptLines_ShouldBe0
FROM V3M_FIN_MstInvoice mi
WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode AND mi.StudentId = @StudentId AND mi.SessionId = @SessionId
  AND mi.PeriodId = 0 AND mi.CretaedBy = 'TEST'
  AND mi.Narration LIKE '%|' + CAST(@InvoiceId AS VARCHAR(20)) + '|%';

SELECT 'Test 1 (cash 0)' AS Test,
       @RNo AS ReceiptNo_ShouldBeEmpty, @RId AS ReceiptId_ShouldBe0,
       (SELECT COUNT(*) FROM V3M_FIN_StudentReceiptMaster WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId) - @ReceiptsBefore AS NewReceipts_ShouldBe0,
       (SELECT Ch_Status FROM V3M_FIN_MstInvoice WHERE InvoiceId = @InvoiceId) AS InvoiceStatus_ShouldBe3,
       (SELECT Balance FROM V3M_Fin_StudentBalance WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1) AS Advance_ShouldBeMinus4000,
       (SELECT COUNT(*) FROM V3M_FIN_FeeHeadLedger WHERE RefId = @StudentId AND TransType = 'ADJ' AND EnteredVia = 'Pro_V3M_FIN_InsertCounterReceiptDetails' AND TransBy = 'TEST') AS AdjLedgerRows,
       CASE WHEN (SELECT Ch_Status FROM V3M_FIN_MstInvoice WHERE InvoiceId = @InvoiceId) = 3
             AND ISNULL(@RNo, 'x') = '' AND ISNULL(@RId, -1) = 0
             AND (SELECT COUNT(*) FROM V3M_FIN_StudentReceiptMaster WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId) = @ReceiptsBefore
            THEN 'PASS' ELSE 'FAIL' END AS Result;

------------------------------------------------------------------
-- Test 2: same invoice opened again, cash paid -> receipt as before
------------------------------------------------------------------
UPDATE V3M_FIN_DetInvoice SET ReceivedAmt = 0, Status = 1 WHERE InvoiceId = @InvoiceId;
UPDATE V3M_FIN_MstInvoice SET ReceivedAmount = 0, Ch_Status = 1 WHERE InvoiceId = @InvoiceId;
UPDATE V3M_Fin_StudentBalance SET Balance = 0
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1;

SET @RNo = NULL; SET @RId = NULL;
EXEC dbo.V3M_FIN_InsertCounterReceiptDetails
    @StudentId = @StudentId, @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionId = @SessionId,
    @ClassCode = @ClassCode, @SectionId = @SectionId,
    @PaidAmount = @Due, @Balance = 0, @ReceiptTotalAmount = @Due, @PaymentMode = 'Cash',
    @LateFee = 0, @PreviousBalance = 0, @CreatedBy = 'TEST', @ReceiptDate = @Today, @BankAccountId = 1,
    @FeeHeadDetails = @Heads, @StudentReceiptNo = @RNo OUTPUT, @ReceiptId = @RId OUTPUT,
    @SkipReceiptWhenNoCash = 1;

SELECT 'Test 2 (cash paid)' AS Test, @RNo AS ReceiptNo_ShouldHaveValue, @RId AS ReceiptId,
       (SELECT PaidAmount FROM V3M_FIN_StudentReceiptMaster WHERE ReceiptId = @RId) AS ReceiptPaid,
       (SELECT Ch_Status FROM V3M_FIN_MstInvoice WHERE InvoiceId = @InvoiceId) AS InvoiceStatus_ShouldBe3,
       CASE WHEN ISNULL(@RNo, '') <> '' AND @RId > 0 AND (SELECT Ch_Status FROM V3M_FIN_MstInvoice WHERE InvoiceId = @InvoiceId) = 3
            THEN 'PASS' ELSE 'FAIL' END AS Result;

ROLLBACK TRANSACTION;
PRINT 'Rolled back - nothing saved.';
