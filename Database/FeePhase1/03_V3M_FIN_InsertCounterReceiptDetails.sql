/*
    V3M_FIN_InsertCounterReceiptDetails - Fee Phase 1
    Problem : no lock, so two cashiers could collect the same due (the second cash went on a receipt without
              invoice lines) and the advance was overwritten with the value the browser sent. Invoice status ignored waive off.
    Change  : student lock, changed-advance check (Fee Collection only), already-paid check, waive off in the status.
    Callers : StudentFeeService.AdjustStudentFeeHeadWise, V3M_FIN_EditStudentReceipt. New optional last parameter @RequestKey.
    Order   : 00_ReceiptRequestKey_Schema.sql first.
    Rollback: FeePhase1_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/*
    V3M_FIN_InsertCounterReceiptDetails  (05, 14-12-2026)  - no receipt when nothing is paid (dues adjusted from advance)

    Problem : Fee Collection with 0 cash (dues + late fee all taken from the student's advance) still made a receipt
              in V3M_FIN_StudentReceiptMaster; the late fee SP then added the late fee to it, so a receipt of only the
              late fee was made (advance 41400, dues 37000 + late fee 400 adjusted, cash 0 -> receipt of 400).
              A receipt must be made only when at least 1 rupee is paid.
    Change  : new optional parameter @SkipReceiptWhenNoCash (default 0 = old behaviour).
              Fee Collection (StudentFeeService.AdjustStudentFeeHeadWise) sends 1. When it is 1 and @PaidAmount <= 0:
                - NO row in V3M_FIN_StudentReceiptMaster / V3M_FIN_StudentReceiptDetail, no receipt number used
                - invoice lines / invoices are marked received exactly as before
                - student advance (V3M_Fin_StudentBalance) and SB ledger rows are written as the receipt SP did
                  ("Pre balance adjusted adv" / "Student Balance"), with ReceiptId NULL
                - fee head ledger rows are TransType 'ADJ' "Adjusted from advance" (same as Adjust Advance screen)
                - late fee: V3M_FIN_InsertLateFeeForReceipt in its no-receipt mode (late fee invoice + ledger, no receipt)
                - outputs: @StudentReceiptNo = '' and @ReceiptId = 0 (an early RETURN leaves them NULL = failure)
              With cash paid (or @SkipReceiptWhenNoCash = 0, e.g. V3M_FIN_EditStudentReceipt) nothing changes.
    Callers : StudentFeeService.AdjustStudentFeeHeadWise (Fee Collection), V3M_FIN_EditStudentReceipt (Edit Receipt).
    Rollback: 05_FeeCollection_NoReceiptAdjust_Rollback.sql
    Order   : run 05_V3M_FIN_InsertLateFeeForReceipt_NoReceiptAdjust.sql first, then this file, then deploy the API.
*/
CREATE OR ALTER PROCEDURE [dbo].[V3M_FIN_InsertCounterReceiptDetails]
(
    @StudentId        BIGINT,
    @GroupCode        VARCHAR(10),
    @BranchCode       VARCHAR(10),
    @SessionId        BIGINT,
    @ClassCode        VARCHAR(20),
    @SectionId        INT,
    @PaidAmount       DECIMAL(18,2),          -- sirf fee ka amount (late fee SP khud jodega)
    @Balance          DECIMAL(18,2),
    @ReceiptTotalAmount DECIMAL(18,2) = NULL,   -- receipt master TotalAmount = total dues before this receipt (NULL = fee head total)
    @PaymentMode      VARCHAR(10),
    @ChequeNo         VARCHAR(50) = '',
    @ChequeDate       DATE = NULL,
    @ChequeBank       VARCHAR(80) = '',
    @ChequeType       VARCHAR(20) = '',
    @LateFee          DECIMAL(18,2) = 0,      -- UI ki late fee (0 = SP khud calculate kare)
    @PreviousBalance  DECIMAL(18,2),
    @Remark           VARCHAR(250) = '',
    @SocietyId        INT = 0,
    @CreatedBy        VARCHAR(20),
    @ReceiptDate      DATE,
    @BankAccountId    INT,
    @BankBranch       VARCHAR(100) = '',
    @FeeHeadDetails   dbo.FeeHeadDetailType READONLY,
    @StudentReceiptNo VARCHAR(50) OUTPUT,
    @ReceiptId        BIGINT OUTPUT,
    @SkipReceiptWhenNoCash BIT = 0,           -- 1 = 0 cash paid -> no receipt, only adjustment from advance
    @RequestKey       VARCHAR(50) = NULL      -- same key again (double click / retry) -> the first receipt is returned
)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        IF @StudentId IS NULL OR @StudentId = 0
            RETURN;

        DECLARE @LumpsumTotal DECIMAL(18,2), @TotalAmount DECIMAL(18,2), @TotalConcession DECIMAL(18,2);

        SELECT
            @LumpsumTotal = ISNULL(SUM(CASE WHEN StatusFlag = '2' THEN LumpsumAmount ELSE 0 END), 0),
            @TotalAmount  = ISNULL(SUM(CASE
                                WHEN StatusFlag = '2' THEN 0
                                WHEN AdjustAmount > 0 THEN (FeeHeadAmount - Deduction - AdjustAmount - Concession)
                                ELSE (FeeHeadAmount - Deduction - AdjustAmount) END), 0),
            @TotalConcession = ISNULL(SUM(CASE
                                WHEN StatusFlag = '2' THEN 0
                                WHEN AdjustAmount > 0 THEN 0
                                ELSE Concession END), 0)
        FROM @FeeHeadDetails;

        DECLARE @FinalPreviousBalance DECIMAL(18,2);

        IF @PreviousBalance < 0 AND @LumpsumTotal > 0
            RETURN;
        ELSE IF @LumpsumTotal <= 0
            SET @FinalPreviousBalance = @PreviousBalance;
        ELSE
            SET @FinalPreviousBalance = @LumpsumTotal;

        -- Fee Collection sends the student's total dues before this receipt (124000 -> next receipt 84000),
        -- so the receipt shows Total, Paid and Balance (= Total - Paid). Ledger / invoice postings do not use @TotalAmount.
        IF @ReceiptTotalAmount IS NOT NULL
            SET @TotalAmount = @ReceiptTotalAmount;

        -- nothing paid in cash: dues are only adjusted from the advance, no receipt is made
        DECLARE @NoReceipt BIT = CASE WHEN ISNULL(@SkipReceiptWhenNoCash, 0) = 1 AND ISNULL(@PaidAmount, 0) <= 0 THEN 1 ELSE 0 END;

        BEGIN TRANSACTION;

        -- one fee change per student at a time (released with the transaction)
        DECLARE @FeeLock INT, @FeeLockName NVARCHAR(255) = CONCAT(N'FEE|', @GroupCode, N'|', @BranchCode, N'|', @StudentId);
        EXEC @FeeLock = sp_getapplock @Resource = @FeeLockName, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
        IF @FeeLock < 0
            THROW 50024, 'Another fee entry is being saved for this student. Please try again.', 1;

        -- already saved with this key: give the same receipt back, nothing is posted again
        SET @RequestKey = NULLIF(LTRIM(RTRIM(@RequestKey)), '');
        IF @RequestKey IS NOT NULL
        BEGIN
            DECLARE @KeyStudentId BIGINT, @KeyPaid DECIMAL(18,2), @KeyReceiptNo VARCHAR(50), @KeyReceiptId BIGINT;
            SELECT @KeyStudentId = StudentId, @KeyPaid = ISNULL(PaidAmount, 0) - ISNULL(LateFee, 0),
                   @KeyReceiptNo = ReceiptNo, @KeyReceiptId = ReceiptId
            FROM V3M_FIN_StudentReceiptMaster
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND RequestKey = @RequestKey;

            IF @KeyReceiptId IS NOT NULL
            BEGIN
                IF @KeyStudentId <> @StudentId OR @KeyPaid <> ISNULL(@PaidAmount, 0)
                    THROW 50028, 'This request was already used for another receipt. Please search the student again and retry.', 1;
                SELECT @StudentReceiptNo = @KeyReceiptNo, @ReceiptId = @KeyReceiptId;
                COMMIT TRANSACTION;
                RETURN;
            END
        END

        -- Fee Collection sends the advance it saw on screen. If it changed meanwhile (another cashier), stop:
        -- the balance below would overwrite the new advance. (Edit Receipt sets the balance itself.)
        DECLARE @AdvanceNow DECIMAL(18,2) = 0;
        IF ISNULL(@SkipReceiptWhenNoCash, 0) = 1
        BEGIN
            SELECT @AdvanceNow = CASE WHEN Balance < 0 THEN -Balance ELSE 0 END
            FROM V3M_Fin_StudentBalance
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId
              AND SessionId = @SessionId AND IsValid = 1;

            IF @AdvanceNow <> CASE WHEN @PreviousBalance < 0 THEN -@PreviousBalance ELSE 0 END
                THROW 50023, 'Student advance has changed. Please search the student again and retry.', 1;

            -- advance left cannot be more than old advance + cash - what the fee heads take
            IF @Balance < 0 AND -@Balance > @AdvanceNow + ISNULL(@PaidAmount, 0)
                - ISNULL((SELECT SUM(f.PaidAmount * k.MonthCount) FROM @FeeHeadDetails f
                          CROSS APPLY (SELECT COUNT(*) AS MonthCount FROM STRING_SPLIT(f.MonthNoCsv, ',')) k), 0)
                THROW 50025, 'Student advance does not match the receipt amount. Please search the student again and retry.', 1;
        END

        -- dues of the student before this receipt (open invoices + student balance), read inside the transaction
        DECLARE @DuesBefore DECIMAL(18,2) = ISNULL(dbo.Fn_GetStudentBalance(@GroupCode, @BranchCode, @SessionId, @StudentId), 0);

        IF @NoReceipt = 0
        BEGIN
            --=================================================================
            -- Receipt master (late fee yahan 0; late fee SP baad mein jodega)
            --=================================================================
            EXEC dbo.V3M_FIN_GeneratedStudentCounterAdjustemntReceipt
                @StudentId = @StudentId, @GroupCode = @GroupCode, @BranchCode = @BranchCode,
                @SessionId = @SessionId, @ClassCode = @ClassCode, @SectionId = @SectionId,
                @TotalAmount = @TotalAmount, @PaidAmount = @PaidAmount, @Concession = @TotalConcession,
                @Balance = @Balance, @PaymentMode = @PaymentMode, @ChequeNo = @ChequeNo,
                @ChequeDate = @ChequeDate, @ChequeBank = @ChequeBank,
                @LateFee = 0,
                @PreviousBalance = @FinalPreviousBalance, @Remark = @Remark, @ChequeType = @ChequeType,
                @SocietyId = @SocietyId, @CreatedBy = @CreatedBy, @ReceiptDate = @ReceiptDate,
                @BankAccountId = @BankAccountId, @BankBranch = @BankBranch,
                @StudentReceiptNo = @StudentReceiptNo OUTPUT, @ReceiptId = @ReceiptId OUTPUT;

            IF @StudentReceiptNo IS NULL OR LTRIM(RTRIM(@StudentReceiptNo)) = ''
            BEGIN
                ROLLBACK TRANSACTION;
                RETURN;
            END

            IF @RequestKey IS NOT NULL
                UPDATE V3M_FIN_StudentReceiptMaster SET RequestKey = @RequestKey
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;
        END
        ELSE
        BEGIN
            --=================================================================
            -- No receipt: only what V3M_FIN_GeneratedStudentCounterAdjustemntReceipt does for the advance
            -- (no receipt number, no cash ledger / journal because nothing is paid)
            --=================================================================
            SET @StudentReceiptNo = '';
            SET @ReceiptId = 0;

            -- advance used for these dues
            IF @FinalPreviousBalance < 0
                INSERT INTO V3M_FIN_FeeHeadLedger
                    (GroupCode, BranchCode, CurrentSession, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType,
                     HeadId, Narration, IsValid, TransDate, TransBy, ReceiptId, IsReceiptOnline, CrDr, EnteredVia)
                VALUES (@GroupCode, @BranchCode, @SessionId, MONTH(@ReceiptDate), MONTH(GETDATE()), @SessionId, -@FinalPreviousBalance, 'STUDENT', @StudentId, 'SB',
                        0, 'Pre balance adjusted adv (no cash, no receipt)', 1, @ReceiptDate, @CreatedBy, NULL, 0, 'CR', 'Pro_V3M_FIN_InsertCounterReceiptDetails');

            -- advance left after this adjustment (negative = advance; a positive balance is kept as 0, as the receipt SP does)
            DECLARE @AdvanceLeft DECIMAL(18,2) = CASE WHEN @Balance > 0 THEN 0 ELSE @Balance END;

            IF EXISTS (SELECT 1 FROM V3M_Fin_StudentBalance
                       WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId
                         AND SessionId = @SessionId AND IsValid = 1)
                UPDATE V3M_Fin_StudentBalance
                SET Balance = @AdvanceLeft
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId
                  AND SessionId = @SessionId AND IsValid = 1;
            ELSE
                INSERT INTO V3M_Fin_StudentBalance (GroupCode, BranchCode, StudentId, Balance, CreatedDate, CreatedBy, SessionId, IsValid)
                VALUES (@GroupCode, @BranchCode, @StudentId, @AdvanceLeft, GETDATE(), @CreatedBy, @SessionId, 1);

            IF @AdvanceLeft < 0
                INSERT INTO V3M_FIN_FeeHeadLedger
                    (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType,
                     Narration, IsValid, TransDate, TransBy, ReceiptId, IsReceiptOnline, CrDr, EnteredVia)
                VALUES (@GroupCode, @BranchCode, @SessionId, 0, MONTH(@ReceiptDate), MONTH(GETDATE()), @SessionId, @AdvanceLeft, 'STUDENT', @StudentId, 'SB',
                        'Student Balance after advance adjustment (no receipt)', 1, @ReceiptDate, @CreatedBy, NULL, 0, 'CR', 'Pro_V3M_FIN_InsertCounterReceiptDetails');
        END

        --=================================================================
        -- Month-split + invoice-match
        --=================================================================
        DECLARE @Matched TABLE
        (
            FeeHeadId     INT,
            MonthNo       INT,
            PaidAmount    DECIMAL(18,2),
            FeeHeadAmount DECIMAL(18,2),
            Concession    DECIMAL(18,2),
            IsAdjusted    INT,
            InvoiceId     BIGINT,
            DetInvoiceId  BIGINT
        );

        INSERT INTO @Matched (FeeHeadId, MonthNo, PaidAmount, FeeHeadAmount, Concession, IsAdjusted, InvoiceId, DetInvoiceId)
        SELECT
            fhd.FeeHeadId,
            e.MonthNo,
            fhd.PaidAmount,
            CASE WHEN fhd.StatusFlag = '2' OR fhd.AdjustAmount > 0 THEN fhd.LumpsumAmount ELSE (fhd.FeeHeadAmount - fhd.Deduction) END,
            CASE WHEN fhd.StatusFlag = '2' OR fhd.AdjustAmount > 0 THEN 0 ELSE fhd.Concession END,
            CASE WHEN fhd.StatusFlag = '2' THEN 1 ELSE 0 END,
            x.InvoiceId,
            x.DetInvoiceId
        FROM @FeeHeadDetails fhd
        CROSS APPLY (SELECT CAST(m.value AS INT) AS MonthNo FROM STRING_SPLIT(fhd.MonthNoCsv, ',') m) e
        CROSS APPLY (
            SELECT TOP 1 mcn.InvoiceId, dcn.DetInvoiceId
            FROM V3M_FIN_MstInvoice mcn
            INNER JOIN V3M_FIN_DetInvoice dcn ON mcn.InvoiceId = dcn.InvoiceId
            WHERE mcn.GroupCode = @GroupCode AND mcn.BranchCode = @BranchCode
              AND mcn.SessionId = @SessionId AND mcn.StudentId = @StudentId
              AND dcn.FeeHeadId = fhd.FeeHeadId
              AND ((fhd.DetInvoiceId > 0 AND dcn.DetInvoiceId = fhd.DetInvoiceId) OR (fhd.DetInvoiceId = 0 AND dcn.MonthNo = e.MonthNo))
              AND mcn.Ch_Status > 0
              AND dcn.ReceivedAmt < (dcn.Amount - dcn.Concession - ISNULL(dcn.WaiveOff, 0))
        ) x;

        --=================================================================
        -- Guard: a line already paid by someone else is not matched above; without this the cash
        -- would be saved on a receipt but on no invoice
        --=================================================================
        IF (SELECT COUNT(*) FROM @FeeHeadDetails f CROSS APPLY STRING_SPLIT(f.MonthNoCsv, ',') s WHERE f.PaidAmount > 0)
           <> (SELECT COUNT(*) FROM @Matched WHERE PaidAmount > 0)
            THROW 50022, 'One or more selected dues are already paid or changed. Please search the student again and retry.', 1;

        --=================================================================
        -- Guard: koi bhi DetInvoice line apne due se zyada receive na ho
        --=================================================================
        IF EXISTS
        (
            SELECT 1
            FROM (SELECT DetInvoiceId, SUM(PaidAmount) AS TotalPaid FROM @Matched GROUP BY DetInvoiceId) m
            INNER JOIN V3M_FIN_DetInvoice d ON d.DetInvoiceId = m.DetInvoiceId
            WHERE ISNULL(d.ReceivedAmt, 0) + m.TotalPaid > (d.Amount - d.Concession - ISNULL(d.WaiveOff, 0))
        )
            THROW 50020, 'Paying amount is more than the due amount of a fee head. Please search the student again and retry.', 1;

        -- no receipt and nothing matched: nothing to adjust
        IF @NoReceipt = 1 AND NOT EXISTS (SELECT 1 FROM @Matched WHERE PaidAmount > 0)
            THROW 50021, 'No fee due found to adjust from advance.', 1;

        --=================================================================
        -- Receipt detail (only when there is a receipt)
        --=================================================================
        IF @NoReceipt = 0
            INSERT INTO V3M_FIN_StudentReceiptDetail
                (ReceiptNo, ReceiptId, InvoiceId, FeeHeadId, MonthNo, PaidAmount, FeeHeadAmount, FeeHeadConcession,
                 Valid, CreatedBy, CreatedDate, GroupCode, BranchCode, IsAdjusted)
            SELECT @StudentReceiptNo, @ReceiptId, m.InvoiceId, m.FeeHeadId, m.MonthNo, m.PaidAmount, m.FeeHeadAmount, m.Concession,
                   1, @CreatedBy, GETDATE(), @GroupCode, @BranchCode, m.IsAdjusted
            FROM @Matched m;

        --=================================================================
        -- DetInvoice update
        --=================================================================
        UPDATE dcn
        SET dcn.ReceivedAmt  = ISNULL(dcn.ReceivedAmt, 0) + agg.TotalPaid,
            dcn.ReceivedDate = GETDATE(),
            dcn.Status       = CASE WHEN (dcn.Amount - dcn.Concession - ISNULL(dcn.WaiveOff, 0) - (ISNULL(dcn.ReceivedAmt, 0) + agg.TotalPaid)) <= 0 THEN 3 ELSE 2 END
        FROM V3M_FIN_DetInvoice dcn
        INNER JOIN (SELECT DetInvoiceId, SUM(PaidAmount) AS TotalPaid FROM @Matched GROUP BY DetInvoiceId) agg
            ON dcn.DetInvoiceId = agg.DetInvoiceId;

        --=================================================================
        -- MstInvoice update + Ch_Status
        --=================================================================
        UPDATE mcn
        SET mcn.ReceivedAmount = ISNULL(mcn.ReceivedAmount, 0) + agg.TotalPaid,
            mcn.TransDate      = GETDATE(),
            mcn.Ch_Status      = CASE WHEN bal.Balance <= 0 THEN 3 ELSE 2 END
        FROM V3M_FIN_MstInvoice mcn
        INNER JOIN (SELECT InvoiceId, SUM(PaidAmount) AS TotalPaid FROM @Matched GROUP BY InvoiceId) agg
            ON mcn.InvoiceId = agg.InvoiceId
        INNER JOIN (
            SELECT InvoiceId, SUM(Amount) - (SUM(Concession) + SUM(ReceivedAmt) + SUM(ISNULL(WaiveOff, 0))) AS Balance
            FROM V3M_FIN_DetInvoice
            WHERE InvoiceId IN (SELECT DISTINCT InvoiceId FROM @Matched)
            GROUP BY InvoiceId
        ) bal ON mcn.InvoiceId = bal.InvoiceId
        WHERE mcn.GroupCode = @GroupCode AND mcn.BranchCode = @BranchCode;

        --=================================================================
        -- Late fee (UI ka amount; 0 ho to SP khud calculate karega)
        --=================================================================
        DECLARE @LateFeeAmt DECIMAL(18,2) = 0;

        IF @NoReceipt = 0
            EXEC dbo.V3M_FIN_InsertLateFeeForReceipt
                 @GroupCode     = @GroupCode,
                 @BranchCode    = @BranchCode,
                 @ReceiptId     = @ReceiptId,
                 @CreatedBy     = @CreatedBy,
                 @LateFeeFromUI = @LateFee,
                 @LateFeeAmount = @LateFeeAmt OUTPUT;
        ELSE
        BEGIN
            DECLARE @PaidNowInvoiceIds VARCHAR(MAX) =
                (SELECT STRING_AGG(CAST(InvoiceId AS VARCHAR(20)), ',')
                 FROM (SELECT DISTINCT InvoiceId FROM @Matched WHERE InvoiceId IS NOT NULL) i);

            EXEC dbo.V3M_FIN_InsertLateFeeForReceipt
                 @GroupCode         = @GroupCode,
                 @BranchCode        = @BranchCode,
                 @ReceiptId         = 0,
                 @CreatedBy         = @CreatedBy,
                 @LateFeeFromUI     = @LateFee,
                 @LateFeeAmount     = @LateFeeAmt OUTPUT,
                 @AdjStudentId      = @StudentId,
                 @AdjSessionId      = @SessionId,
                 @AdjClassCode      = @ClassCode,
                 @AdjDate           = @ReceiptDate,
                 @AdjSocietyId      = @SocietyId,
                 @PaidNowInvoiceIds = @PaidNowInvoiceIds;
        END

        --=================================================================
        -- Fee head ledger (RECV with a receipt, ADJ = adjusted from advance without a receipt)
        --=================================================================
        INSERT INTO V3M_FIN_FeeHeadLedger
            (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType,
             Narration, IsValid, InvoiceId, TransDate, TransBy, CreatedDate, ReceiptId, IsReceiptOnline, CrDr, EnteredVia, SessionId)
        SELECT @GroupCode, @BranchCode, @SessionId, m.FeeHeadId, m.MonthNo, MONTH(GETDATE()), @SessionId, -m.PaidAmount, 'STUDENT', @StudentId,
               CASE WHEN @NoReceipt = 1 THEN 'ADJ' ELSE 'RECV' END,
               CASE WHEN @NoReceipt = 1 THEN 'Adjusted from advance for Month No - ' ELSE 'Receipt for Month No - ' END + CAST(m.MonthNo AS VARCHAR),
               1, m.InvoiceId, @ReceiptDate, @CreatedBy, GETDATE(), NULLIF(@ReceiptId, 0), 0, 'CR',
               'Pro_V3M_FIN_InsertCounterReceiptDetails', @SessionId
        FROM @Matched m;

        --=================================================================
        -- Refundable liabilities
        --=================================================================
        INSERT INTO V3M_FIN_StudentLibilities (StudentId, HeadId, Amount, Date, Session, ReceiptNo, PaidStatus, GroupCode, BranchCode, CreatedBy, Remarks)
        SELECT @StudentId, m.FeeHeadId, m.PaidAmount, GETDATE(), @SessionId, NULLIF(@StudentReceiptNo, ''), 1, @GroupCode, @BranchCode, @CreatedBy,
               CASE WHEN @NoReceipt = 1 THEN 'Adjusted from advance' ELSE 'Student Receipt' END
        FROM @Matched m
        WHERE EXISTS (
            SELECT 1 FROM V3M_FIN_MstFeeHead fh
            WHERE fh.GroupCode = @GroupCode AND fh.BranchCode = @BranchCode
              AND fh.FeeHeadId = m.FeeHeadId AND fh.FeeHeadType = 'Refundable'
        );

        --=================================================================
        -- Receipt Total / Balance (Total - Paid = Balance). @PaidAmount is the cash part; the late fee SP has
        -- already added the late fee to both PaidAmount and LateFee of this receipt.
        --=================================================================
        IF @NoReceipt = 0
            UPDATE V3M_FIN_StudentReceiptMaster
            SET TotalAmount = CASE WHEN @DuesBefore > 0 THEN @DuesBefore ELSE 0 END + ISNULL(@LateFeeAmt, 0),
                Balance     = @DuesBefore - ISNULL(@PaidAmount, 0)
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        INSERT INTO Det_ExceptionDetails(ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
        VALUES('Procedure','V3M_FIN_InsertCounterReceiptDetails','V3M_FIN_InsertCounterReceiptDetails',ERROR_MESSAGE(),GETDATE());

        THROW;
    END CATCH
END
GO
