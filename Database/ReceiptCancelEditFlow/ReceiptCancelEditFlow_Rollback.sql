/*
    Rollback of Database/ReceiptCancelEditFlow (run together with the old API and UI)
    Puts back the versions of FeeAutoReverse/01 + 02, FeeReports/10, EditStudentReceipt/05 and FeeReports/01, 04, 09.
    and of FeePhase1/02, FeePhase3/02 + 03 (invoice generate, reopen, advance reversal).
    It STOPS when a receipt was already edited or dues were already taken back with the new version: the old cancel / edit does not know
    these rows and would reverse them twice. Then do not roll back.
    The history tables V3M_FIN_StudentReceiptEdit / EditLine are not dropped.
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
IF OBJECT_ID('dbo.V3M_FIN_StudentReceiptEdit', 'U') IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.V3M_FIN_StudentReceiptEdit)
   OR EXISTS (SELECT 1 FROM dbo.V3M_FIN_FeeHeadLedger WHERE EnteredVia = 'V3M_FIN_UspTakeBackReceived')
   OR EXISTS (SELECT 1 FROM dbo.V3M_FIN_FeeHeadLedger WHERE EnteredVia = 'V3M_FIN_UspReopenStudentChallan' AND Narration LIKE 'Reopen as due %')
BEGIN
    RAISERROR('Rollback stopped: receipts were already edited / dues taken back / invoices reopened as due with the new version. Nothing was changed.', 16, 1);
    SET NOEXEC ON;
END
GO
/*
    @FromTransId OUTPUT : adjustments after this ledger row can have used the money of this receipt
    50029 : edit of a receipt with a cancelled invoice, or cancel when the advance is gone (other receipt / transfer / refund)
*/
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspCheckReceiptCancel
    @ReceiptId BIGINT, @GroupCode VARCHAR(10), @BranchCode VARCHAR(10),
    @ForEdit BIT = 0, @KeepAsAdvance BIT = 0, @FromTransId BIGINT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Msg NVARCHAR(400), @InvoiceNo VARCHAR(50), @StudentId BIGINT, @SessionId BIGINT, @Paid DECIMAL(18,2);
    SELECT @StudentId = StudentId, @SessionId = SessionId, @Paid = ISNULL(PaidAmount, 0)
    FROM dbo.V3M_FIN_StudentReceiptMaster
    WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode AND Valid = 1;
    IF @StudentId IS NULL RETURN;   -- the cancel SP answers "not found / already cancelled"

    -- a line without DetInvoiceId is a removed fee head or late fee, its amount is already in the advance
    DECLARE @Lines TABLE (InvoiceId BIGINT, Amount DECIMAL(18,2), IsRemoved BIT, IsCancelled BIT);
    INSERT INTO @Lines (InvoiceId, Amount, IsRemoved, IsCancelled)
    SELECT l.InvoiceId, l.PaidAmount, CASE WHEN l.DetInvoiceId IS NULL THEN 1 ELSE 0 END, CASE WHEN m.Ch_Status = 0 THEN 1 ELSE 0 END
    FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId) l
    LEFT JOIN dbo.V3M_FIN_MstInvoice m ON m.InvoiceId = l.InvoiceId
    WHERE l.PaidAmount > 0;

    IF @ForEdit = 1
    BEGIN
        SELECT TOP 1 @InvoiceNo = m.InvoiceNo
        FROM @Lines l INNER JOIN dbo.V3M_FIN_MstInvoice m ON m.InvoiceId = l.InvoiceId
        WHERE l.IsCancelled = 1 AND l.IsRemoved = 0 ORDER BY m.InvoiceId;
        IF @InvoiceNo IS NOT NULL
        BEGIN
            SET @Msg = CONCAT(N'Invoice ', @InvoiceNo, N' of this receipt is cancelled and its amount is already in the student advance. Please reopen the invoice first.');
            THROW 50029, @Msg, 1;
        END
        RETURN;
    END

    -- advance that has to go: made by this receipt itself + amount of its cancelled invoices + removed lines
    DECLARE @OwnSB DECIMAL(18,2) = ISNULL((SELECT SUM(Amount) FROM dbo.V3M_FIN_FeeHeadLedger
                WHERE ReceiptId = @ReceiptId AND TransType = 'SB' AND IsValid = 1 AND ISNULL(EnteredVia, '') <> 'Pro_V3M_FIN_CancelStudentReceipt'), 0),
            @InAdvance DECIMAL(18,2) = ISNULL((SELECT SUM(Amount) FROM @Lines WHERE IsRemoved = 1 OR IsCancelled = 1), 0), @Need DECIMAL(18,2);
    SET @Need = @InAdvance - @OwnSB - CASE WHEN @KeepAsAdvance = 1 THEN @Paid ELSE 0 END;

    SELECT @FromTransId = ISNULL(MIN(TransId), 0) FROM dbo.V3M_FIN_FeeHeadLedger WHERE ReceiptId = @ReceiptId;
    -- the money came into the advance only when the invoice / fee head / late fee was cancelled:
    -- adjustments before that used other money and are not touched
    IF @OwnSB >= 0
        SELECT @FromTransId = ISNULL(MIN(c.TransId), @FromTransId)
        FROM dbo.V3M_FIN_FeeHeadLedger c
        WHERE c.TransType = 'SB' AND c.Amount < 0 AND c.IsValid = 1 AND c.TransId > @FromTransId
          AND c.InvoiceId IN (SELECT InvoiceId FROM @Lines WHERE IsCancelled = 1 OR IsRemoved = 1);

    IF @Need <= 0 RETURN;

    DECLARE @Advance DECIMAL(18,2) = ISNULL((SELECT SUM(-Balance) FROM dbo.V3M_Fin_StudentBalance
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId AND IsValid = 1), 0);
    IF @Advance < 0 SET @Advance = 0;
    IF @Advance >= @Need RETURN;

    DECLARE @Adj TABLE (InvoiceId BIGINT, Amount DECIMAL(18,2));
    INSERT INTO @Adj (InvoiceId, Amount)
    SELECT InvoiceId, Amount FROM dbo.V3M_FIN_FnReversibleAdjustments(@GroupCode, @BranchCode, @SessionId, @StudentId, @FromTransId);

    -- late fee cleared from the advance goes with these invoices
    DECLARE @LateFee DECIMAL(18,2) = ISNULL((
        SELECT SUM(m.ReceivedAmount) FROM dbo.V3M_FIN_MstInvoice m
        WHERE m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode AND m.SessionId = @SessionId AND m.StudentId = @StudentId
          AND m.PeriodId = 0 AND m.Ch_Status > 0 AND m.Narration LIKE 'Late Fee|%'
          AND EXISTS (SELECT 1 FROM (SELECT InvoiceId FROM @Adj UNION SELECT InvoiceId FROM @Lines WHERE IsCancelled = 0) i
                      WHERE m.Narration LIKE '%|' + CAST(i.InvoiceId AS VARCHAR(20)) + '|%')
          AND NOT EXISTS (SELECT 1 FROM dbo.V3M_FIN_StudentReceiptDetail rd
                          INNER JOIN dbo.V3M_FIN_StudentReceiptMaster rm ON rm.ReceiptId = rd.ReceiptId AND rm.Valid = 1
                          WHERE rd.InvoiceId = m.InvoiceId AND rd.Valid = 1 AND rd.PaidAmount > 0)), 0);

    IF @Advance + @LateFee + ISNULL((SELECT SUM(Amount) FROM @Adj), 0) >= @Need RETURN;

    DECLARE @Receipts NVARCHAR(200) = (
        SELECT LEFT(STRING_AGG(CAST(x.ReceiptNo AS NVARCHAR(MAX)), N', '), 200)
        FROM (SELECT rm.ReceiptNo FROM dbo.V3M_FIN_FeeHeadLedger l
              INNER JOIN dbo.V3M_FIN_StudentReceiptMaster rm ON rm.ReceiptId = l.ReceiptId AND rm.Valid = 1
              WHERE rm.GroupCode = @GroupCode AND rm.BranchCode = @BranchCode AND rm.StudentId = @StudentId AND rm.SessionId = @SessionId
                AND rm.ReceiptId <> @ReceiptId AND l.TransType = 'SB' AND l.IsValid = 1 AND l.TransId > @FromTransId
              GROUP BY rm.ReceiptId, rm.ReceiptNo HAVING SUM(l.Amount) > 0) x);
    SET @Msg = CASE WHEN @Receipts IS NOT NULL
        THEN CONCAT(N'Amount of this receipt is used as advance in receipt ', @Receipts, N'. Please cancel that receipt first.')
        ELSE N'Amount of this receipt became student advance and is already transferred, refunded or used, so this receipt cannot be cancelled.' END;
    THROW 50029, @Msg, 1;
END
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_CancelStudentReceipt
    @ReceiptId      BIGINT,
    @GroupCode      VARCHAR(10),
    @BranchCode     VARCHAR(10),
    @CancelledBy    VARCHAR(50),
    @CancelReason   VARCHAR(250) = '',
    @CancelType     TINYINT = 1,   -- 1 = Cancelled, 2 = Edited (superseded)
    @Result         INT OUTPUT,
    @SettleMode     TINYINT = 0,   -- 0 = none (cheque bounce / edit), 1 = keep as student advance, 2 = refund to parent
    @RefundOtpHash  VARCHAR(64) = NULL   -- SHA-256 of ReceiptId:OTP, required for @SettleMode = 2
AS
BEGIN
    ------------------------------ Affected Tables -------------------------------------
    -- V3M_FIN_StudentReceiptMaster (Valid/CancelBy/CancelDate/CancelType set)
    -- V3M_FIN_DetInvoice, V3M_FIN_MstInvoice (payment reversed)
    -- V3M_FIN_FeeHeadLedger, V3M_FIN_StudentLedger (reversal rows appended)
    -- V3M_Fin_StudentBalance (restored to PreviousBalance)
    -- Det_TransactionLog (audit, via Usp_SaveTransactionLog)
    -------------------------------------------------------------------------------------
    SET NOCOUNT ON;
    SET @Result = 0;

    ----------------------------------------------------------------------
    -- Refund: the parent's OTP (latest unused one of this receipt) must match.
    -- Checked before the transaction so a wrong attempt is counted (max 5).
    -- @Result -3 wrong OTP, -4 OTP not found / expired, -5 too many wrong attempts
    ----------------------------------------------------------------------
    DECLARE @RefundOtpId BIGINT;
    IF @SettleMode = 2
    BEGIN
        DECLARE @OtpHashDb VARCHAR(64), @OtpExpiryUtc DATETIME2(0), @OtpAttempts TINYINT;

        SELECT TOP 1 @RefundOtpId = RefundOtpId, @OtpHashDb = OtpHash, @OtpExpiryUtc = ExpiryUtc, @OtpAttempts = Attempts
        FROM dbo.V3M_FIN_ReceiptRefundOtp
        WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode AND IsUsed = 0
        ORDER BY RefundOtpId DESC;

        IF @RefundOtpId IS NULL OR @OtpExpiryUtc < SYSUTCDATETIME()
        BEGIN SET @Result = -4; RETURN -4; END

        IF @OtpAttempts >= 5
        BEGIN SET @Result = -5; RETURN -5; END

        IF ISNULL(@RefundOtpHash, '') <> @OtpHashDb
        BEGIN
            UPDATE dbo.V3M_FIN_ReceiptRefundOtp SET Attempts = Attempts + 1 WHERE RefundOtpId = @RefundOtpId;
            SET @Result = -3;
            RETURN -3;
        END
    END

    BEGIN TRY
        BEGIN TRANSACTION;

        -- same student lock as fee collection / invoice cancel, taken before the checks below
        DECLARE @FeeLock INT, @FeeLockName NVARCHAR(255) = (
            SELECT CONCAT(N'FEE|', @GroupCode, N'|', @BranchCode, N'|', StudentId) FROM dbo.V3M_FIN_StudentReceiptMaster
            WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode);
        IF @FeeLockName IS NOT NULL
        BEGIN
            EXEC @FeeLock = sp_getapplock @Resource = @FeeLockName, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
            IF @FeeLock < 0
                THROW 50024, 'Another fee entry is being saved for this student. Please try again.', 1;
        END

        IF NOT EXISTS (
            SELECT 1 FROM dbo.V3M_FIN_StudentReceiptMaster
            WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode AND Valid = 1
        )
        BEGIN
            ROLLBACK TRANSACTION;
            SET @Result = -1;   -- receipt not found, or already cancelled
            RETURN -1;
        END

        -- 50029: edit - an invoice of this receipt is cancelled; cancel - the advance made from this receipt cannot be brought back
        DECLARE @ForEdit BIT = CASE WHEN @CancelType = 2 THEN 1 ELSE 0 END, @KeepAdv BIT = CASE WHEN @SettleMode = 1 THEN 1 ELSE 0 END, @FromTransId BIGINT;
        EXEC dbo.V3M_FIN_UspCheckReceiptCancel @ReceiptId, @GroupCode, @BranchCode, @ForEdit, @KeepAdv, @FromTransId OUTPUT;

        DECLARE @StudentId BIGINT, @SessionId BIGINT, @ReceiptNo VARCHAR(50), @PreviousBalance DECIMAL(18,2), @RcptDate DATETIME;
        SELECT @StudentId = StudentId, @SessionId = SessionId, @ReceiptNo = ReceiptNo, @PreviousBalance = PreviousBalance, @RcptDate = CreatedDate
        FROM dbo.V3M_FIN_StudentReceiptMaster
        WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode;

        DECLARE @OldBalance DECIMAL(18,2) = ISNULL((SELECT SUM(Balance) FROM dbo.V3M_Fin_StudentBalance
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1), 0);

        -- invoices of this receipt (late fee invoices are found from them at the end)
        DECLARE @InvoiceIds VARCHAR(MAX) = (SELECT STRING_AGG(CAST(x.InvoiceId AS VARCHAR(MAX)), ',')
            FROM (SELECT DISTINCT InvoiceId FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId)) x);

        -- lines on an invoice that is already cancelled: their amount is student advance now
        DECLARE @Cancelled TABLE (InvoiceId BIGINT, FeeHeadId INT, MonthNo INT, PaidAmount DECIMAL(18,2));
        INSERT INTO @Cancelled (InvoiceId, FeeHeadId, MonthNo, PaidAmount)
        SELECT l.InvoiceId, l.FeeHeadId, l.MonthNo, SUM(l.PaidAmount)
        FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId) l
        INNER JOIN dbo.V3M_FIN_MstInvoice m ON m.InvoiceId = l.InvoiceId AND m.Ch_Status = 0
        WHERE l.DetInvoiceId IS NOT NULL AND l.PaidAmount > 0
        GROUP BY l.InvoiceId, l.FeeHeadId, l.MonthNo;
        DECLARE @CancelledPaid DECIMAL(18,2) = ISNULL((SELECT SUM(PaidAmount) FROM @Cancelled), 0);

        ----------------------------------------------------------------------
        -- Reverse V3M_FIN_DetInvoice for every line this receipt paid
        -- (ReceiptDetail has no DetInvoiceId column: V3M_FIN_FnReceiptInvoiceLines pairs each
        --  detail row with its invoice line, so a late fee invoice with several lines of the
        --  same head + month is reversed line by line instead of an arbitrary match)
        ----------------------------------------------------------------------
        UPDATE di
        SET di.ReceivedAmt = ISNULL(di.ReceivedAmt, 0) - m.PaidAmount,
            di.UpdatedBy   = @CancelledBy,
            di.UpdatedDate = GETDATE(),
            di.Status = CASE
                WHEN (ISNULL(di.ReceivedAmt, 0) - m.PaidAmount) <= 0 THEN 1
                WHEN (ISNULL(di.ReceivedAmt, 0) - m.PaidAmount + ISNULL(di.Concession, 0) + ISNULL(di.WaiveOff, 0)) >= di.Amount THEN 3
                ELSE 2
            END
        FROM dbo.V3M_FIN_DetInvoice di
        INNER JOIN (
            SELECT DetInvoiceId, SUM(PaidAmount) AS PaidAmount
            FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId)
            WHERE DetInvoiceId IS NOT NULL
            GROUP BY DetInvoiceId
        ) m ON m.DetInvoiceId = di.DetInvoiceId;

        ----------------------------------------------------------------------
        -- Roll back into V3M_FIN_MstInvoice
        ----------------------------------------------------------------------
        -- only lines that still have their invoice line: for a removed fee head
        -- FIN_Usp_RemoveFeeHeadFromChallan already took its amount out of ReceivedAmount
        ;WITH InvoiceTotals AS (
            SELECT InvoiceId, SUM(PaidAmount) AS PaidSum
            FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId)
            WHERE DetInvoiceId IS NOT NULL
            GROUP BY InvoiceId
        )
        UPDATE mi
        SET mi.ReceivedAmount = ISNULL(mi.ReceivedAmount, 0) - it.PaidSum,
            mi.Ch_Status = CASE WHEN mi.Ch_Status = 0 THEN 0   -- cancelled invoice: reopened as due at the end
                                WHEN ISNULL(mi.ReceivedAmount, 0) - it.PaidSum > 0 THEN 2 ELSE 1 END
        FROM dbo.V3M_FIN_MstInvoice mi
        INNER JOIN InvoiceTotals it ON it.InvoiceId = mi.InvoiceId;

        ----------------------------------------------------------------------
        -- Fee heads of this receipt already removed from their invoice
        -- (View Student Dues and Receipt -> Edit Invoice): no invoice line left
        ----------------------------------------------------------------------
        DECLARE @Removed TABLE (InvoiceId BIGINT, FeeHeadId INT, MonthNo INT, PaidAmount DECIMAL(18,2));
        INSERT INTO @Removed (InvoiceId, FeeHeadId, MonthNo, PaidAmount)
        SELECT InvoiceId, FeeHeadId, MonthNo, SUM(PaidAmount)
        FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId)
        WHERE DetInvoiceId IS NULL
        GROUP BY InvoiceId, FeeHeadId, MonthNo;

        DECLARE @RemovedPaid DECIMAL(18,2) = ISNULL((SELECT SUM(PaidAmount) FROM @Removed), 0);

        -- this receipt's own effect on the student advance (taken before the mirror rows are added)
        DECLARE @ReceiptSBEffect DECIMAL(18,2) = ISNULL((
            SELECT SUM(Amount) FROM dbo.V3M_FIN_FeeHeadLedger
            WHERE ReceiptId = @ReceiptId AND TransType = 'SB' AND IsValid = 1
              AND ISNULL(EnteredVia, '') <> 'Pro_V3M_FIN_CancelStudentReceipt'), 0);

        ----------------------------------------------------------------------
        -- Mirror-reverse every FeeHeadLedger row this receipt created
        -- (RECV of a removed fee head was already reversed by FIN_Usp_RemoveFeeHeadFromChallan,
        --  LF of a removed late fee invoice by V3M_FIN_UspRemoveLateFeeInvoices)
        ----------------------------------------------------------------------
        INSERT INTO dbo.V3M_FIN_FeeHeadLedger
            (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, ReceiptId, IsReceiptOnline, CrDr, EnteredVia, SessionId, CreatedDate)
        SELECT
            l.GroupCode, l.BranchCode, l.CurrentSession, l.HeadId, l.MonthNoFor, l.MonthNoInDue, l.SessionFor, -l.Amount, l.RefType, l.RefId, l.TransType,
            'Reversal (Cancel Receipt ' + @ReceiptNo + ') - ' + ISNULL(l.Narration, ''), 1, l.InvoiceId,
            -- edit (2): each reversal row on the date of the row it reverses, so the period of the receipt stays right (Fee Position Report)
            CASE WHEN @CancelType = 2 THEN l.TransDate ELSE GETDATE() END, @CancelledBy, l.ReceiptId, l.IsReceiptOnline, l.CrDr, 'Pro_V3M_FIN_CancelStudentReceipt', l.SessionId, GETDATE()
        FROM dbo.V3M_FIN_FeeHeadLedger l
        WHERE l.ReceiptId = @ReceiptId AND l.IsValid = 1
          AND ISNULL(l.EnteredVia, '') <> 'Pro_V3M_FIN_CancelStudentReceipt'
          AND NOT (l.TransType IN ('RECV', 'LF') AND EXISTS (
                SELECT 1 FROM @Removed r
                WHERE r.InvoiceId = l.InvoiceId AND r.FeeHeadId = l.HeadId AND r.MonthNo = l.MonthNoFor));

        -- the advance made from a removed fee head's money is taken back
        IF @RemovedPaid > 0
            INSERT INTO dbo.V3M_FIN_FeeHeadLedger
                (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, ReceiptId, IsReceiptOnline, CrDr, EnteredVia, SessionId, CreatedDate)
            SELECT @GroupCode, @BranchCode, @SessionId, 0, r.MonthNo, MONTH(GETDATE()), @SessionId, r.PaidAmount, 'STUDENT', @StudentId, 'SB',
                   'Reversal (Cancel Receipt ' + @ReceiptNo + ') - advance of removed fee head', 1, r.InvoiceId, CASE WHEN @CancelType = 2 THEN @RcptDate ELSE GETDATE() END, @CancelledBy, @ReceiptId, 0, 'CR', 'Pro_V3M_FIN_CancelStudentReceipt', @SessionId, GETDATE()
            FROM @Removed r
            WHERE r.PaidAmount > 0;

        -- cancelled invoice: its cancellation turned this money into advance. That part of the cancellation is taken back
        -- (same EnteredVia, so V3M_FIN_UspReopenStudentChallan sees an invoice cancelled with nothing received)
        IF @CancelledPaid > 0
        BEGIN
            INSERT INTO dbo.V3M_FIN_FeeHeadLedger
                (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, CrDr, EnteredVia, SessionId, CreatedDate)
            SELECT @GroupCode, @BranchCode, @SessionId, c.FeeHeadId, c.MonthNo, MONTH(GETDATE()), @SessionId, -c.PaidAmount, 'STUDENT', @StudentId, 'RECV',
                   'Receipt ' + @ReceiptNo + ' cancelled - amount of cancelled invoice', 1, c.InvoiceId, GETDATE(), @CancelledBy, 'CR', 'Pro_Usp_CancelGeneratedStudentChallan', @SessionId, GETDATE()
            FROM @Cancelled c
            UNION ALL
            SELECT @GroupCode, @BranchCode, @SessionId, 0, MONTH(GETDATE()), MONTH(GETDATE()), @SessionId, SUM(c.PaidAmount), 'STUDENT', @StudentId, 'SB',
                   'Receipt ' + @ReceiptNo + ' cancelled - advance of cancelled invoice taken back', 1, c.InvoiceId, GETDATE(), @CancelledBy, 'CR', 'Pro_Usp_CancelGeneratedStudentChallan', @SessionId, GETDATE()
            FROM @Cancelled c GROUP BY c.InvoiceId;
        END

        ----------------------------------------------------------------------
        -- Mirror-reverse the StudentLedger entry this receipt created
        ----------------------------------------------------------------------
        INSERT INTO dbo.V3M_FIN_StudentLedger
            (GroupCode, BranchCode, SessionId, StudentId, ReferenceNo, ReferenceType, Narration, Amount, TransMode, TransDetail, RunningBalance, TransactionDate, TransactionBy, CreatedDate)
        SELECT
            GroupCode, BranchCode, SessionId, StudentId, ReferenceNo, ReferenceType,
            'Reversal (Cancel Receipt ' + @ReceiptNo + ') - ' + ISNULL(Narration, ''), -Amount, TransMode, TransDetail,
            dbo.Fn_GetStudentRunningBalance(GroupCode, BranchCode, SessionId, StudentId, -Amount), GETDATE(), @CancelledBy, GETDATE()
        FROM dbo.V3M_FIN_StudentLedger
        WHERE ReferenceNo = @ReceiptNo AND StudentId = @StudentId;

        ----------------------------------------------------------------------
        -- V3M_Fin_StudentBalance: take back only this receipt's effect
        -- (not "= PreviousBalance", which wiped advances created after this receipt)
        ----------------------------------------------------------------------
        UPDATE dbo.V3M_Fin_StudentBalance
        SET Balance = ISNULL(Balance, 0) - @ReceiptSBEffect + @RemovedPaid + @CancelledPaid
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1;

        ----------------------------------------------------------------------
        -- Settlement of the money received in this receipt (dues are already back on the invoices)
        ----------------------------------------------------------------------
        DECLARE @ReceiptPaid DECIMAL(18,2), @ReceiptDate DATE;
        SELECT @ReceiptPaid = ISNULL(PaidAmount, 0), @ReceiptDate = CAST(CreatedDate AS DATE)
        FROM dbo.V3M_FIN_StudentReceiptMaster
        WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode;

        IF @SettleMode = 1 AND @ReceiptPaid > 0
        BEGIN
            -- 1. keep as advance: SB ledger row + student balance (negative = advance), adjusted in the next fee
            INSERT INTO dbo.V3M_FIN_FeeHeadLedger
                (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, ReceiptId, IsReceiptOnline, CrDr, EnteredVia, SessionId)
            VALUES (@GroupCode, @BranchCode, @SessionId, 0, MONTH(GETDATE()), MONTH(GETDATE()), @SessionId, -@ReceiptPaid, 'STUDENT', @StudentId, 'SB',
                    'Cancel Receipt ' + @ReceiptNo + ' - amount kept as student advance', 1, NULL, GETDATE(), @CancelledBy, @ReceiptId, 0, 'CR', 'Pro_V3M_FIN_CancelStudentReceipt', @SessionId);

            IF EXISTS (SELECT 1 FROM dbo.V3M_Fin_StudentBalance
                       WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1)
                UPDATE dbo.V3M_Fin_StudentBalance
                SET Balance = ISNULL(Balance, 0) - @ReceiptPaid
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1;
            ELSE
                INSERT INTO dbo.V3M_Fin_StudentBalance (GroupCode, BranchCode, StudentId, Balance, CreatedDate, CreatedBy, SessionId, IsValid)
                VALUES (@GroupCode, @BranchCode, @StudentId, -@ReceiptPaid, GETDATE(), @CancelledBy, @SessionId, 1);

            -- the payment stays in the student ledger (the reversal above brought the dues back)
            DECLARE @TransResult INT, @NegPaid DECIMAL(18,2) = -@ReceiptPaid,
                    @AdvanceNarration VARCHAR(250) = 'Receipt ' + @ReceiptNo + ' cancelled - amount kept as advance';
            EXEC dbo.V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @ReceiptNo, 'Advance',
                 @AdvanceNarration, @NegPaid, '', '', @ReceiptDate, @CancelledBy, @TransResult OUTPUT;
        END

        IF @SettleMode = 2
        BEGIN
            -- 2. refund: money goes back to the parent -> journal voucher of the receipt is not valid any more
            UPDATE jd
            SET jd.IsValid = 0, jd.UpdatedBy = @CancelledBy, jd.UpdatedDate = GETDATE()
            FROM dbo.V3M_Fin_DetJournalLedger jd
            INNER JOIN dbo.V3M_Fin_MstJournalLedger jm ON jm.JLSeedId = jd.JLID
            WHERE jm.GroupCode = @GroupCode AND jm.BranchCode = @BranchCode AND jm.TransType = 'REC'
              AND jm.BillNo = CAST(@ReceiptId AS VARCHAR(20)) AND jm.IsValid = 1;

            UPDATE dbo.V3M_Fin_MstJournalLedger
            SET IsValid = 0, IsModified = 1, UpdatedBy = @CancelledBy, UpdatedDate = GETDATE()
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND TransType = 'REC'
              AND BillNo = CAST(@ReceiptId AS VARCHAR(20)) AND IsValid = 1;

            UPDATE dbo.V3M_FIN_ReceiptRefundOtp SET IsUsed = 1, UsedDate = GETDATE() WHERE RefundOtpId = @RefundOtpId;
        END

        ----------------------------------------------------------------------
        -- Mark the receipt cancelled (activates existing, previously-unused columns)
        ----------------------------------------------------------------------
        UPDATE dbo.V3M_FIN_StudentReceiptMaster
        SET Valid = 0,
            CancelBy = @CancelledBy,
            CancelDate = GETDATE(),
            CancelType = @CancelType,
            CancelSettlement = NULLIF(@SettleMode, 0),
            Remark = ISNULL(Remark, '') + ' | Cancelled: ' + ISNULL(@CancelReason, '')
        WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode;

        UPDATE dbo.V3M_FIN_StudentReceiptDetail
        SET Valid = 0
        WHERE ReceiptId = @ReceiptId;

        ----------------------------------------------------------------------
        -- Real cancel (not edit): everything that was made from this money goes back by itself
        ----------------------------------------------------------------------
        IF @CancelType <> 2
        BEGIN
            DECLARE @AutoReason VARCHAR(120) = LEFT('Receipt ' + @ReceiptNo + ' cancelled', 120);

            -- 1. late fee invoice of these invoices is deleted, the next fee collection makes it again
            --    (stays when another valid receipt paid it)
            EXEC dbo.V3M_FIN_UspRemoveLateFeeInvoices @GroupCode, @BranchCode, @SessionId, @StudentId, @InvoiceIds, 1, @CancelledBy, @AutoReason;

            -- 2. the advance is short (balance above zero): dues that were cleared from it open again, oldest first, one voucher each
            DECLARE @AllowedBalance DECIMAL(18,2) = CASE WHEN @OldBalance > 0 THEN @OldBalance ELSE 0 END,
                    @AdjTransId BIGINT, @AdjInvoiceId VARCHAR(20), @AdjKey VARCHAR(50), @AdjVoucher VARCHAR(30);

            WHILE ISNULL((SELECT SUM(Balance) FROM dbo.V3M_Fin_StudentBalance
                          WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1), 0) > @AllowedBalance
            BEGIN
                SET @AdjTransId = NULL;
                SELECT TOP 1 @AdjTransId = TransId, @AdjInvoiceId = CAST(InvoiceId AS VARCHAR(20))
                FROM dbo.V3M_FIN_FnReversibleAdjustments(@GroupCode, @BranchCode, @SessionId, @StudentId, @FromTransId)
                ORDER BY TransId;
                IF @AdjTransId IS NULL
                    THROW 50029, 'Amount of this receipt became student advance and is already used, so this receipt cannot be cancelled.', 1;

                SET @AdjKey = CONCAT('RC-', @ReceiptId, '-', @AdjTransId);
                EXEC dbo.V3M_FIN_UspPostAdvanceTransaction @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionId = @SessionId,
                     @TransType = 'REVERSAL', @StudentId = @StudentId, @SourceLedgerId = @AdjTransId, @Reason = @AutoReason,
                     @RequestKey = @AdjKey, @CreatedBy = @CancelledBy, @VoucherNo = @AdjVoucher OUTPUT;

                EXEC dbo.V3M_FIN_UspRemoveLateFeeInvoices @GroupCode, @BranchCode, @SessionId, @StudentId, @AdjInvoiceId, 1, @CancelledBy, @AutoReason;
            END

            -- 3. cancelled invoices of this receipt are reopened, so they are due again (nothing received from this receipt).
            --    Not when V3M_FIN_FnCanReopenInvoice says no, e.g. a new invoice of the same period exists. Newest first.
            DECLARE @ReopenId BIGINT;
            WHILE 1 = 1
            BEGIN
                SET @ReopenId = NULL;
                SELECT TOP 1 @ReopenId = c.InvoiceId
                FROM @Cancelled c CROSS APPLY dbo.V3M_FIN_FnCanReopenInvoice(c.InvoiceId) x
                ORDER BY c.InvoiceId DESC;
                IF @ReopenId IS NULL BREAK;

                EXEC dbo.V3M_FIN_UspReopenStudentChallan @GroupCode, @BranchCode, @ReopenId, @CancelledBy, @AutoReason;
                DELETE FROM @Cancelled WHERE InvoiceId = @ReopenId;
            END
        END

        ----------------------------------------------------------------------
        -- Header-level audit trail
        ----------------------------------------------------------------------
        IF OBJECT_ID('dbo.Usp_SaveTransactionLog', 'P') IS NOT NULL AND TYPE_ID('dbo.ColumnChangeType') IS NOT NULL
        BEGIN
            DECLARE @AuditChanges dbo.ColumnChangeType;
            INSERT INTO @AuditChanges (ColumnName, OldValue, NewValue)
            VALUES
                ('Valid', '1', '0'),
                ('CancelType', NULL, CAST(@CancelType AS NVARCHAR(10))),
                ('CancelReason', NULL, @CancelReason),
                ('Settlement', NULL, CASE @SettleMode WHEN 1 THEN 'Advance ' WHEN 2 THEN 'Refund ' END + CAST(@ReceiptPaid AS NVARCHAR(20)));

            DECLARE @OpType VARCHAR(20) = CASE WHEN @CancelType = 2 THEN 'EDIT-CANCEL' ELSE 'CANCEL' END;
            EXEC dbo.Usp_SaveTransactionLog
                @ReferenceKey  = 'V3M_FIN_StudentReceiptMaster',
                @ReferenceId   = @ReceiptNo,
                @TableName     = 'V3M_FIN_StudentReceiptMaster',
                @OperationType = @OpType,
                @TransBy       = @CancelledBy,
                @IP            = NULL,
                @Changes       = @AuditChanges;
        END

        COMMIT TRANSACTION;
        SET @Result = 1;
        RETURN 0;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        INSERT INTO dbo.Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
        VALUES ('Finance', 'FeeCollection', 'V3M_FIN_CancelStudentReceipt', ERROR_MESSAGE() + ' Line:' + CAST(ERROR_LINE() AS VARCHAR(10)), GETDATE());

        SET @Result = 0;
        THROW;
    END CATCH
END
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_GetStudentReceiptForEdit
    @GroupCode  VARCHAR(10),
    @BranchCode VARCHAR(10),
    @ReceiptId  BIGINT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @StudentId BIGINT, @SessionId BIGINT, @Valid BIT;

    SELECT @StudentId = StudentId, @SessionId = SessionId, @Valid = Valid
    FROM dbo.V3M_FIN_StudentReceiptMaster WITH (NOLOCK)
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;

    ----------------------------------------------------------------------
    -- lines of this receipt paired with their invoice line (V3M_FIN_FnReceiptInvoiceLines)
    ----------------------------------------------------------------------
    DECLARE @Lines TABLE
    (
        DetInvoiceId BIGINT NULL, InvoiceId BIGINT, FeeHeadId INT, MonthNo INT, PaidInReceipt DECIMAL(18,2)
    );

    INSERT INTO @Lines (DetInvoiceId, InvoiceId, FeeHeadId, MonthNo, PaidInReceipt)
    SELECT f.DetInvoiceId, f.InvoiceId, f.FeeHeadId, f.MonthNo, SUM(f.PaidAmount)
    FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId) f
    WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode
    GROUP BY f.DetInvoiceId, f.InvoiceId, f.FeeHeadId, f.MonthNo;

    DECLARE @EditStatus INT =
        CASE
            WHEN ISNULL(@Valid, 0) = 0 THEN -1
            -- (-2 "a later receipt exists" removed: an older receipt can be edited too, FeeMgt way; the cancel takes back only its own effect)
            WHEN EXISTS (SELECT 1 FROM @Lines WHERE DetInvoiceId IS NULL) THEN -3
            ELSE 1
        END;

    ----------------------------------------------------------------------
    -- Result 1 : header
    ----------------------------------------------------------------------
    SELECT rm.ReceiptId,
           rm.ReceiptNo,
           rm.SessionId,
           rm.StudentId,
           rm.ClassCode,
           rm.SectionId,
           vs.StudentNo,
           vs.ControlNo,
           vs.RollNo,
           vs.StudentName,
           vs.ClassName,
           vs.ClassSection,
           vs.FatherName,
           vs.NextToKinContactNo,
           rm.PreviousBalance,
           rm.TotalAmount,
           rm.Concession,
           rm.LateFee,
           rm.PaidAmount,
           rm.Balance,
           (ISNULL(rm.PreviousBalance, 0) + ISNULL(rm.TotalAmount, 0)) - ISNULL(rm.Concession, 0) AS PayableAmount,
           rm.PaymentMode,
           rm.ChequeNo,
           rm.ChequeDate,
           rm.ChequeBank,
           rm.ChequeBankBranch,
           rm.ChequeType,
           rm.BankAccountId,
           rm.Remark,
           rm.Valid,
           rm.CreatedDate,
           rm.CreatedBy,
           rm.OriginalReceiptId,
           orm.ReceiptNo AS OriginalReceiptNo,
           ISNULL(sb.Balance, 0) AS CurrentAdvance,
           @EditStatus AS EditStatus
    FROM dbo.V3M_FIN_StudentReceiptMaster rm WITH (NOLOCK)
    INNER JOIN dbo.vwStudentDetails vs WITH (NOLOCK)
        ON vs.GroupCode COLLATE DATABASE_DEFAULT = rm.GroupCode COLLATE DATABASE_DEFAULT
       AND vs.BranchCode COLLATE DATABASE_DEFAULT = rm.BranchCode COLLATE DATABASE_DEFAULT
       AND vs.SessionId = rm.SessionId
       AND vs.StudentId = rm.StudentId
    LEFT JOIN dbo.V3M_FIN_StudentReceiptMaster orm WITH (NOLOCK)
        ON orm.ReceiptId = rm.OriginalReceiptId
    LEFT JOIN dbo.V3M_Fin_StudentBalance sb WITH (NOLOCK)
        ON sb.GroupCode = rm.GroupCode AND sb.BranchCode = rm.BranchCode
       AND sb.StudentId = rm.StudentId AND sb.SessionId = rm.SessionId AND sb.IsValid = 1
    WHERE rm.GroupCode = @GroupCode AND rm.BranchCode = @BranchCode AND rm.ReceiptId = @ReceiptId;

    ----------------------------------------------------------------------
    -- Result 2 : lines of this receipt
    --   PaidElsewhere = received on the same invoice line through other receipts
    ----------------------------------------------------------------------
    SELECT l.DetInvoiceId,
           l.InvoiceId,
           mi.InvoiceNo,
           l.FeeHeadId,
           fh.FeeHeadName,
           l.MonthNo,
           ISNULL(LEFT(md.[MonthName], 3), '') AS [MonthName],
           ISNULL(di.Amount, 0)       AS Amount,
           ISNULL(di.Concession, 0)   AS Concession,
           ISNULL(di.WaiveOff, 0)     AS WaiveOff,
           ISNULL(di.ReceivedAmt, 0)  AS ReceivedAmt,
           l.PaidInReceipt,
           ISNULL(di.ReceivedAmt, 0) - l.PaidInReceipt AS PaidElsewhere,
           CAST(1 AS BIT) AS IsInReceipt,
           ISNULL(fh.DisplayOrder, 0) AS DisplayOrder
    FROM @Lines l
    LEFT JOIN dbo.V3M_FIN_DetInvoice di WITH (NOLOCK) ON di.DetInvoiceId = l.DetInvoiceId
    LEFT JOIN dbo.V3M_FIN_MstInvoice mi WITH (NOLOCK) ON mi.InvoiceId = l.InvoiceId
    LEFT JOIN dbo.V3M_FIN_MstFeeHead fh WITH (NOLOCK)
        ON fh.FeeHeadId = l.FeeHeadId AND fh.GroupCode = @GroupCode AND fh.BranchCode = @BranchCode
    LEFT JOIN dbo.V3M_FIN_Mst_MonthDisplayOrder md WITH (NOLOCK)
        ON md.MonthNo = l.MonthNo AND md.GroupCode = @GroupCode AND md.BranchCode = @BranchCode
    ORDER BY ISNULL(fh.DisplayOrder, 0), ISNULL(md.DisplayOrder, l.MonthNo);

    ----------------------------------------------------------------------
    -- Result 3 : other pending dues of the student (Add Fee Head)
    ----------------------------------------------------------------------
    SELECT di.DetInvoiceId,
           di.InvoiceId,
           mi.InvoiceNo,
           di.FeeHeadId,
           fh.FeeHeadName,
           CAST(di.MonthNo AS INT) AS MonthNo,
           ISNULL(LEFT(md.[MonthName], 3), '') AS [MonthName],
           di.Amount,
           ISNULL(di.Concession, 0)  AS Concession,
           ISNULL(di.WaiveOff, 0)    AS WaiveOff,
           ISNULL(di.ReceivedAmt, 0) AS ReceivedAmt,
           CAST(0 AS DECIMAL(18,2))  AS PaidInReceipt,
           ISNULL(di.ReceivedAmt, 0) AS PaidElsewhere,
           CAST(0 AS BIT) AS IsInReceipt,
           ISNULL(fh.DisplayOrder, 0) AS DisplayOrder
    FROM dbo.V3M_FIN_MstInvoice mi WITH (NOLOCK)
    INNER JOIN dbo.V3M_FIN_DetInvoice di WITH (NOLOCK) ON di.InvoiceId = mi.InvoiceId
    LEFT JOIN dbo.V3M_FIN_MstFeeHead fh WITH (NOLOCK)
        ON fh.FeeHeadId = di.FeeHeadId AND fh.GroupCode = @GroupCode AND fh.BranchCode = @BranchCode
    LEFT JOIN dbo.V3M_FIN_Mst_MonthDisplayOrder md WITH (NOLOCK)
        ON md.MonthNo = di.MonthNo AND md.GroupCode = @GroupCode AND md.BranchCode = @BranchCode
    WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode
      AND mi.StudentId = @StudentId AND mi.SessionId = @SessionId
      AND mi.Ch_Status > 0
      AND di.Amount - ISNULL(di.Concession, 0) - ISNULL(di.WaiveOff, 0) - ISNULL(di.ReceivedAmt, 0) > 0
      AND NOT EXISTS (SELECT 1 FROM @Lines l WHERE l.DetInvoiceId = di.DetInvoiceId)
    ORDER BY mi.InvoiceId, ISNULL(fh.DisplayOrder, 0), ISNULL(md.DisplayOrder, di.MonthNo);
END
GO
CREATE OR ALTER PROCEDURE [dbo].[V3M_FIN_EditStudentReceipt]
    @GroupCode      VARCHAR(10),
    @BranchCode     VARCHAR(10),
    @ReceiptId      BIGINT,
    @PaymentMode    VARCHAR(10),
    @ChequeNo       VARCHAR(50)  = '',
    @ChequeDate     DATE         = NULL,
    @ChequeBank     VARCHAR(50)  = '',
    @ChequeType     VARCHAR(20)  = '',
    @BankBranch     VARCHAR(100) = '',
    @BankAccountId  INT          = 0,
    @ReceiptDate    DATE,
    @Remark         VARCHAR(200) = '',
    @EditReason     VARCHAR(250),
    @DifferenceMode TINYINT      = 1,
    @EditedBy       VARCHAR(20),
    @Lines          dbo.EditReceiptLineType READONLY,
    @NewReceiptId   BIGINT       OUTPUT,
    @NewReceiptNo   VARCHAR(50)  OUTPUT,
    @Result         INT          OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SELECT @NewReceiptId = 0, @NewReceiptNo = '', @Result = 0;

    DECLARE @StudentId BIGINT, @SessionId BIGINT, @ClassCode VARCHAR(20), @SectionId INT, @SocietyId INT,
            @ReceiptNo VARCHAR(50), @PreviousBalance DECIMAL(18,2), @OldPaid DECIMAL(18,2), @OldBalance DECIMAL(18,2),
            @OldPaymentMode VARCHAR(50), @OldBankAccountId INT, @OldReceiptDate DATE, @OldRemark VARCHAR(250),
            @OldChequeNo VARCHAR(50), @OldChequeDate DATE, @OldChequeBank VARCHAR(50), @OldChequeType VARCHAR(50), @OldBankBranch VARCHAR(100);

    SELECT @StudentId = StudentId, @SessionId = SessionId, @ClassCode = ClassCode, @SectionId = SectionId,
           @SocietyId = ISNULL(SocietyId, 0), @ReceiptNo = ReceiptNo,
           @PreviousBalance = ISNULL(PreviousBalance, 0), @OldPaid = ISNULL(PaidAmount, 0), @OldBalance = ISNULL(Balance, 0),
           @OldPaymentMode = PaymentMode, @OldBankAccountId = ISNULL(BankAccountId, 0), @OldReceiptDate = CAST(CreatedDate AS DATE),
           @OldRemark = Remark, @OldChequeNo = ChequeNo, @OldChequeDate = CAST(ChequeDate AS DATE), @OldChequeBank = ChequeBank,
           @OldChequeType = ChequeType, @OldBankBranch = ChequeBankBranch
    FROM dbo.V3M_FIN_StudentReceiptMaster
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId AND Valid = 1;

    IF @StudentId IS NULL
    BEGIN SET @Result = -1; RETURN; END

    -- (-2 "a later receipt exists" removed: an older receipt can be edited too; V3M_FIN_CancelStudentReceipt takes back only
    --  this receipt's own effect on the invoices and the student advance, so later receipts are not touched)

    ----------------------------------------------------------------------
    -- old lines paired with their invoice line (same pairing the cancel SP uses)
    ----------------------------------------------------------------------
    DECLARE @Old TABLE (DetInvoiceId BIGINT NULL, PaidAmount DECIMAL(18,2));

    INSERT INTO @Old (DetInvoiceId, PaidAmount)
    SELECT f.DetInvoiceId, SUM(f.PaidAmount)
    FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId) f
    WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode
    GROUP BY f.DetInvoiceId, f.InvoiceId, f.FeeHeadId, f.MonthNo;

    IF EXISTS (SELECT 1 FROM @Old WHERE DetInvoiceId IS NULL)
    BEGIN SET @Result = -3; RETURN; END

    ----------------------------------------------------------------------
    -- new lines: only dues of this student / session on a live invoice
    ----------------------------------------------------------------------
    DECLARE @New TABLE
    (
        DetInvoiceId BIGINT PRIMARY KEY, InvoiceId BIGINT, FeeHeadId INT, MonthNo INT,
        Amount DECIMAL(18,2), Concession DECIMAL(18,2), WaiveOff DECIMAL(18,2),
        PaidElsewhere DECIMAL(18,2), OldPaid DECIMAL(18,2), PaidAmount DECIMAL(18,2),
        RemoveFromInvoice BIT, IsLateFee BIT
    );

    INSERT INTO @New (DetInvoiceId, InvoiceId, FeeHeadId, MonthNo, Amount, Concession, WaiveOff, PaidElsewhere, OldPaid, PaidAmount, RemoveFromInvoice, IsLateFee)
    SELECT l.DetInvoiceId, di.InvoiceId, di.FeeHeadId, di.MonthNo,
           ISNULL(di.Amount, 0), ISNULL(di.Concession, 0), ISNULL(di.WaiveOff, 0),
           ISNULL(di.ReceivedAmt, 0) - ISNULL(o.PaidAmount, 0), ISNULL(o.PaidAmount, 0),
           l.PaidAmount, l.RemoveFromInvoice,
           -- late fee invoices are created by V3M_FIN_InsertLateFeeForReceipt (PeriodId 0, Narration 'Late Fee|...')
           CASE WHEN mi.PeriodId = 0 AND mi.Narration LIKE 'Late Fee|%' THEN 1 ELSE 0 END
    FROM @Lines l
    INNER JOIN dbo.V3M_FIN_DetInvoice di ON di.DetInvoiceId = l.DetInvoiceId
    INNER JOIN dbo.V3M_FIN_MstInvoice mi
        ON mi.InvoiceId = di.InvoiceId AND mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode
       AND mi.StudentId = @StudentId AND mi.SessionId = @SessionId AND mi.Ch_Status > 0
    LEFT JOIN @Old o ON o.DetInvoiceId = l.DetInvoiceId;

    IF (SELECT COUNT(*) FROM @New) <> (SELECT COUNT(*) FROM @Lines)
       OR EXISTS (SELECT 1 FROM @Lines WHERE PaidAmount < 0)
    BEGIN SET @Result = -4; RETURN; END

    IF EXISTS (SELECT 1 FROM @New WHERE PaidAmount > Amount - Concession - WaiveOff - PaidElsewhere)
    BEGIN SET @Result = -5; RETURN; END

    IF EXISTS (SELECT 1 FROM @New WHERE RemoveFromInvoice = 1 AND (PaidAmount > 0 OR PaidElsewhere > 0))
    BEGIN SET @Result = -6; RETURN; END

    ----------------------------------------------------------------------
    -- amounts of the revised receipt
    ----------------------------------------------------------------------
    DECLARE @OldLinesTotal DECIMAL(18,2) = ISNULL((SELECT SUM(PaidAmount) FROM @Old), 0);
    DECLARE @NewLinesTotal DECIMAL(18,2) = ISNULL((SELECT SUM(PaidAmount) FROM @New), 0);
    DECLARE @Reduced       DECIMAL(18,2) = @OldLinesTotal - @NewLinesTotal;   -- > 0 heads reduced, < 0 heads increased
    DECLARE @NewPaid DECIMAL(18,2), @NewBalance DECIMAL(18,2);

    -- advance (negative) that was left after the old receipt, from its own ledger rows: the Balance of the receipt is
    -- all dues of the student - advance, so with other dues open the student's advance was lost in the edit
    SET @OldBalance = ISNULL((SELECT SUM(Amount) FROM dbo.V3M_FIN_FeeHeadLedger
                              WHERE ReceiptId = @ReceiptId AND TransType = 'SB' AND Amount < 0 AND IsValid = 1), 0);

    IF @DifferenceMode = 2
    BEGIN
        -- refund: the revised receipt holds only what is kept
        SET @NewPaid    = @OldPaid - @Reduced;
        SET @NewBalance = @OldBalance;
    END
    ELSE
    BEGIN
        -- advance: the money received stays in the receipt, the reduced part becomes student advance (negative balance)
        SET @NewPaid    = @OldPaid + CASE WHEN @Reduced < 0 THEN -@Reduced ELSE 0 END;
        SET @NewBalance = CASE WHEN @Reduced > 0
                               THEN (CASE WHEN @OldBalance > 0 THEN 0 ELSE @OldBalance END) - @Reduced
                               ELSE @OldBalance END;
    END

    IF @NewPaid < 0
    BEGIN SET @Result = -7; RETURN; END

    DECLARE @AmountChanged BIT =
        CASE WHEN EXISTS (SELECT 1 FROM @New n FULL JOIN @Old o ON o.DetInvoiceId = n.DetInvoiceId
                          WHERE ISNULL(n.PaidAmount, 0) <> ISNULL(o.PaidAmount, 0) OR ISNULL(n.RemoveFromInvoice, 0) = 1)
             THEN 1 ELSE 0 END;

    DECLARE @PostingChanged BIT =
        CASE WHEN @AmountChanged = 1
               OR @NewPaid <> @OldPaid
               OR ISNULL(@PaymentMode, '') <> ISNULL(@OldPaymentMode, '')
               OR ISNULL(@BankAccountId, 0) <> @OldBankAccountId
               OR @ReceiptDate <> @OldReceiptDate
             THEN 1 ELSE 0 END;

    DECLARE @DetailsChanged BIT =
        CASE WHEN ISNULL(@ChequeNo, '')   <> ISNULL(@OldChequeNo, '')
               OR ISNULL(@ChequeDate, '19000101') <> ISNULL(@OldChequeDate, '19000101')
               OR ISNULL(@ChequeBank, '') <> ISNULL(@OldChequeBank, '')
               OR ISNULL(@ChequeType, '') <> ISNULL(@OldChequeType, '')
               OR ISNULL(@BankBranch, '') <> ISNULL(@OldBankBranch, '')
               OR ISNULL(@Remark, '')     <> ISNULL(@OldRemark, '')
             THEN 1 ELSE 0 END;

    IF @PostingChanged = 0 AND @DetailsChanged = 0
    BEGIN SET @Result = -8; RETURN; END

    BEGIN TRY
        BEGIN TRANSACTION;

        -- lock the receipt row and re-check inside the transaction (two users editing at once)
        IF NOT EXISTS (SELECT 1 FROM dbo.V3M_FIN_StudentReceiptMaster WITH (UPDLOCK, HOLDLOCK)
                       WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId AND Valid = 1)
        BEGIN
            ROLLBACK TRANSACTION;
            SET @Result = -1;
            RETURN;
        END

        DECLARE @Audit dbo.ColumnChangeType;

        ------------------------------------------------------------------
        -- only payment details changed -> same receipt, audit only
        ------------------------------------------------------------------
        IF @PostingChanged = 0
        BEGIN
            INSERT INTO @Audit (ColumnName, OldValue, NewValue)
            VALUES ('ChequeNo', @OldChequeNo, @ChequeNo),
                   ('ChequeDate', CONVERT(VARCHAR(10), @OldChequeDate, 103), CONVERT(VARCHAR(10), @ChequeDate, 103)),
                   ('ChequeBank', @OldChequeBank, @ChequeBank),
                   ('ChequeType', @OldChequeType, @ChequeType),
                   ('ChequeBankBranch', @OldBankBranch, @BankBranch),
                   ('Remark', @OldRemark, @Remark),
                   ('EditReason', NULL, @EditReason);

            UPDATE dbo.V3M_FIN_StudentReceiptMaster
            SET ChequeNo = @ChequeNo, ChequeDate = @ChequeDate, ChequeBank = @ChequeBank, ChequeType = @ChequeType,
                ChequeBankBranch = @BankBranch, Remark = @Remark, EditReason = @EditReason
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;

            EXEC dbo.Usp_SaveTransactionLog
                @ReferenceKey = 'V3M_FIN_StudentReceiptMaster', @ReferenceId = @ReceiptNo,
                @TableName = 'V3M_FIN_StudentReceiptMaster', @OperationType = 'EDIT',
                @TransBy = @EditedBy, @IP = NULL, @Changes = @Audit;

            COMMIT TRANSACTION;
            SELECT @NewReceiptId = @ReceiptId, @NewReceiptNo = @ReceiptNo, @Result = 2;
            RETURN;
        END

        ------------------------------------------------------------------
        -- 1. cancel the old receipt as "Edited"
        --    (the cancel SP appends ' | Cancelled: <reason>' to Remark, VARCHAR(250);
        --     the full old remark is kept in the audit log below)
        ------------------------------------------------------------------
        DECLARE @CancelNote VARCHAR(30) = 'Edited';
        IF LEN(ISNULL(@OldRemark, '')) > 250 - LEN(' | Cancelled: ' + @CancelNote)
            UPDATE dbo.V3M_FIN_StudentReceiptMaster
            SET Remark = LEFT(Remark, 250 - LEN(' | Cancelled: ' + @CancelNote))
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;

        DECLARE @CancelResult INT = 0;
        EXEC dbo.V3M_FIN_CancelStudentReceipt
            @ReceiptId = @ReceiptId, @GroupCode = @GroupCode, @BranchCode = @BranchCode,
            @CancelledBy = @EditedBy, @CancelReason = @CancelNote, @CancelType = 2,
            @Result = @CancelResult OUTPUT;

        IF ISNULL(@CancelResult, 0) <> 1
            THROW 50101, 'Receipt could not be cancelled for edit.', 1;

        -- student advance after the cancel took back the old receipt's own effect; the revised receipt's
        -- save SP overwrites the balance, so it is set again below from this value + the new receipt's SB rows
        DECLARE @BalanceAfterCancel DECIMAL(18,2) = ISNULL((
            SELECT TOP 1 Balance FROM dbo.V3M_Fin_StudentBalance
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId
              AND SessionId = @SessionId AND IsValid = 1), 0);

        ------------------------------------------------------------------
        -- 2. fee heads removed from the invoice as well
        ------------------------------------------------------------------
        DECLARE @RmInvoiceId BIGINT, @RmHeadId INT, @RmMonthNo INT, @RmResult INT;
        DECLARE @RmNarration VARCHAR(200) = LEFT('Edit receipt ' + @ReceiptNo + ': ' + @EditReason, 200);

        DECLARE curRemove CURSOR LOCAL FAST_FORWARD FOR
            SELECT InvoiceId, FeeHeadId, MonthNo FROM @New WHERE RemoveFromInvoice = 1;
        OPEN curRemove;
        FETCH NEXT FROM curRemove INTO @RmInvoiceId, @RmHeadId, @RmMonthNo;
        WHILE @@FETCH_STATUS = 0
        BEGIN
            SET @RmResult = 0;
            EXEC dbo.FIN_Usp_RemoveFeeHeadFromChallan
                @StudentId = @StudentId, @InvoiceId = @RmInvoiceId, @HeadId = @RmHeadId, @MonthNo = @RmMonthNo,
                @CreatedBy = @EditedBy, @Narration1 = @RmNarration, @Result = @RmResult OUTPUT;

            IF ISNULL(@RmResult, 0) <> 1
                THROW 50102, 'Fee head could not be removed from the invoice.', 1;

            FETCH NEXT FROM curRemove INTO @RmInvoiceId, @RmHeadId, @RmMonthNo;
        END
        CLOSE curRemove;
        DEALLOCATE curRemove;

        -- invoices that lost lines: status from what is left on them
        UPDATE mi
        SET mi.Ch_Status = CASE WHEN ISNULL(b.Due, 0) <= 0 THEN 3 WHEN ISNULL(b.Received, 0) > 0 THEN 2 ELSE 1 END
        FROM dbo.V3M_FIN_MstInvoice mi
        INNER JOIN (SELECT DISTINCT InvoiceId FROM @New WHERE RemoveFromInvoice = 1) r ON r.InvoiceId = mi.InvoiceId
        OUTER APPLY (
            SELECT SUM(di.Amount - ISNULL(di.Concession, 0) - ISNULL(di.WaiveOff, 0) - ISNULL(di.ReceivedAmt, 0)) AS Due,
                   SUM(ISNULL(di.ReceivedAmt, 0)) AS Received
            FROM dbo.V3M_FIN_DetInvoice di
            WHERE di.InvoiceId = mi.InvoiceId
        ) b
        WHERE mi.Ch_Status > 0;

        ------------------------------------------------------------------
        -- 3. revised receipt (new receipt number)
        ------------------------------------------------------------------
        IF @NewLinesTotal > 0 OR @NewPaid > 0
        BEGIN
            DECLARE @FeeHeads dbo.FeeHeadDetailType;

            -- normal lines (StatusFlag 1, no adjustment): receipt TotalAmount = head amount, Concession = head concession
            INSERT INTO @FeeHeads (FeeHeadId, PaidAmount, LumpsumAmount, MonthNoCsv, FeeHeadAmount, Concession, Deduction, StatusFlag, DetInvoiceId, AdjustAmount)
            SELECT FeeHeadId, PaidAmount, Amount, CAST(MonthNo AS VARCHAR(10)), Amount, Concession, WaiveOff, '1', CAST(DetInvoiceId AS INT), 0
            FROM @New
            WHERE PaidAmount > 0;

            DECLARE @RcptNo VARCHAR(50), @RcptId BIGINT;

            EXEC dbo.V3M_FIN_InsertCounterReceiptDetails
                @StudentId = @StudentId, @GroupCode = @GroupCode, @BranchCode = @BranchCode,
                @SessionId = @SessionId, @ClassCode = @ClassCode, @SectionId = @SectionId,
                @PaidAmount = @NewPaid, @Balance = @NewBalance, @PaymentMode = @PaymentMode,
                @ChequeNo = @ChequeNo, @ChequeDate = @ChequeDate, @ChequeBank = @ChequeBank, @ChequeType = @ChequeType,
                @LateFee = 0, @PreviousBalance = @PreviousBalance, @Remark = @Remark, @SocietyId = @SocietyId,
                @CreatedBy = @EditedBy, @ReceiptDate = @ReceiptDate, @BankAccountId = @BankAccountId, @BankBranch = @BankBranch,
                @FeeHeadDetails = @FeeHeads, @StudentReceiptNo = @RcptNo OUTPUT, @ReceiptId = @RcptId OUTPUT;

            IF ISNULL(@RcptNo, '') = '' OR ISNULL(@RcptId, 0) = 0
                THROW 50103, 'Revised receipt could not be generated.', 1;

            -- every line must have reached its invoice line (the save SP skips lines it cannot match)
            IF ISNULL((SELECT SUM(PaidAmount) FROM dbo.V3M_FIN_StudentReceiptDetail
                       WHERE ReceiptId = @RcptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode
                         AND InvoiceId IN (SELECT InvoiceId FROM @New)), 0) < @NewLinesTotal
                THROW 50104, 'Revised receipt lines do not match the selected fee heads.', 1;

            -- link to the old receipt; late fee lines shown as late fee, the same as the receipt they replace
            DECLARE @NewLateFee DECIMAL(18,2) = ISNULL((SELECT SUM(PaidAmount) FROM @New WHERE IsLateFee = 1 AND PaidAmount > 0), 0);

            UPDATE dbo.V3M_FIN_StudentReceiptMaster
            SET OriginalReceiptId = @ReceiptId,
                EditReason        = @EditReason,
                LateFee           = ISNULL(LateFee, 0) + @NewLateFee
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @RcptId;

            -- V3M_FIN_GeneratedStudentCounterAdjustemntReceipt sets Balance = @NewBalance (absolute);
            -- keep every other advance of the student: balance after cancel + this receipt's SB rows
            UPDATE dbo.V3M_Fin_StudentBalance
            SET Balance = @BalanceAfterCancel + ISNULL((
                    SELECT SUM(Amount) FROM dbo.V3M_FIN_FeeHeadLedger
                    WHERE ReceiptId = @RcptId AND TransType = 'SB' AND IsValid = 1), 0)
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId
              AND SessionId = @SessionId AND IsValid = 1;

            SELECT @NewReceiptId = @RcptId, @NewReceiptNo = @RcptNo;
        END

        UPDATE dbo.V3M_FIN_StudentReceiptMaster
        SET IsEdited = 1, EditReason = @EditReason
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;

        ------------------------------------------------------------------
        -- 4. journal voucher of the old receipt (V3M_Fin_ReceiptJournalEntry, BillNo = ReceiptId)
        ------------------------------------------------------------------
        UPDATE jd
        SET jd.IsValid = 0, jd.UpdatedBy = @EditedBy, jd.UpdatedDate = GETDATE()
        FROM dbo.V3M_Fin_DetJournalLedger jd
        INNER JOIN dbo.V3M_Fin_MstJournalLedger jm ON jm.JLSeedId = jd.JLID
        WHERE jm.GroupCode = @GroupCode AND jm.BranchCode = @BranchCode AND jm.TransType = 'REC'
          AND jm.BillNo = CAST(@ReceiptId AS VARCHAR(20)) AND jm.IsValid = 1;

        UPDATE dbo.V3M_Fin_MstJournalLedger
        SET IsValid = 0, IsModified = 1, UpdatedBy = @EditedBy, UpdatedDate = GETDATE()
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND TransType = 'REC'
          AND BillNo = CAST(@ReceiptId AS VARCHAR(20)) AND IsValid = 1;

        ------------------------------------------------------------------
        -- 5. audit
        ------------------------------------------------------------------
        INSERT INTO @Audit (ColumnName, OldValue, NewValue)
        VALUES ('ReceiptNo', @ReceiptNo, NULLIF(@NewReceiptNo, '')),
               ('PaidAmount', CAST(@OldPaid AS VARCHAR(20)), CAST(@NewPaid AS VARCHAR(20))),
               ('FeeHeadTotal', CAST(@OldLinesTotal AS VARCHAR(20)), CAST(@NewLinesTotal AS VARCHAR(20))),
               ('PaymentMode', @OldPaymentMode, @PaymentMode),
               ('ReceiptDate', CONVERT(VARCHAR(10), @OldReceiptDate, 103), CONVERT(VARCHAR(10), @ReceiptDate, 103)),
               ('Remark', @OldRemark, @Remark),
               ('Difference', NULL, CASE WHEN @Reduced > 0 THEN CASE WHEN @DifferenceMode = 2 THEN 'Refund ' ELSE 'Advance ' END + CAST(@Reduced AS VARCHAR(20)) END),
               ('EditReason', NULL, @EditReason);

        EXEC dbo.Usp_SaveTransactionLog
            @ReferenceKey = 'V3M_FIN_StudentReceiptMaster', @ReferenceId = @ReceiptNo,
            @TableName = 'V3M_FIN_StudentReceiptMaster', @OperationType = 'EDIT',
            @TransBy = @EditedBy, @IP = NULL, @Changes = @Audit;

        COMMIT TRANSACTION;
        SET @Result = CASE WHEN @NewReceiptId > 0 THEN 1 ELSE 3 END;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        INSERT INTO dbo.Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
        VALUES ('Finance', 'ViewStudentReceipt', 'V3M_FIN_EditStudentReceipt', ERROR_MESSAGE() + ' Line:' + CAST(ERROR_LINE() AS VARCHAR(10)), GETDATE());

        SELECT @NewReceiptId = 0, @NewReceiptNo = '', @Result = 0;
        THROW;
    END CATCH
END
GO
--SELECT * FROM dbo.V3M_FIN_vwStudentReceiptEditTrail WHERE GroupCode = '01' AND BranchCode = '01';
CREATE OR ALTER VIEW dbo.V3M_FIN_vwStudentReceiptEditTrail
AS
SELECT old.GroupCode,
       old.BranchCode,
       old.SessionId,
       old.StudentId,
       old.ReceiptId          AS OldReceiptId,
       old.ReceiptNo          AS OldReceiptNo,
       old.CreatedDate        AS OldReceiptDate,
       old.PaidAmount         AS OldPaidAmount,
       old.PaymentMode        AS OldPaymentMode,
       old.CancelBy           AS EditedBy,
       old.CancelDate         AS EditedDate,
       old.EditReason,
       rev.ReceiptId          AS NewReceiptId,
       rev.ReceiptNo          AS NewReceiptNo,
       rev.CreatedDate        AS NewReceiptDate,
       rev.PaidAmount         AS NewPaidAmount,
       rev.PaymentMode        AS NewPaymentMode,
       ISNULL(rev.PaidAmount, 0) - ISNULL(old.PaidAmount, 0) AS PaidDifference
FROM dbo.V3M_FIN_StudentReceiptMaster old
LEFT JOIN dbo.V3M_FIN_StudentReceiptMaster rev
    ON rev.OriginalReceiptId = old.ReceiptId
   AND rev.GroupCode = old.GroupCode
   AND rev.BranchCode = old.BranchCode
WHERE old.CancelType = 2;   -- 2 = Edited (V3M_FIN_CancelStudentReceipt)
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetFeePositionReport
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @FromDate DATE, @ToDate DATE,
    @ClassCode VARCHAR(20) = NULL, @StudentNo VARCHAR(100) = NULL,   -- part of the student no. or name
    @FeeHeadId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @ClassCode = NULLIF(LTRIM(RTRIM(@ClassCode)), ''), @StudentNo = NULLIF(LTRIM(RTRIM(@StudentNo)), ''), @FeeHeadId = NULLIF(@FeeHeadId, 0);

    CREATE TABLE #Std (StudentId BIGINT PRIMARY KEY, ControlNo VARCHAR(50) COLLATE DATABASE_DEFAULT,
                       StudentName VARCHAR(150) COLLATE DATABASE_DEFAULT, ClassSection VARCHAR(100) COLLATE DATABASE_DEFAULT, ClassOrder INT);
    INSERT INTO #Std (StudentId, ControlNo, StudentName, ClassSection, ClassOrder)
    SELECT v.StudentId, MAX(v.ControlNo), MAX(v.StudentName), MAX(v.ClassSection), MAX(v.ClassOrder)
    FROM dbo.vwStudentMiniDetails v
    WHERE v.GroupCode = @GroupCode AND v.BranchCode = @BranchCode AND v.SessionId = @SessionId AND v.StudentId IS NOT NULL
      AND (@ClassCode IS NULL OR v.ClassCode = @ClassCode)
      AND (@StudentNo IS NULL OR CHARINDEX(@StudentNo, v.ControlNo) > 0 OR CHARINDEX(@StudentNo, v.StudentName) > 0)
    GROUP BY v.StudentId;

    SELECT l.TransId, s.StudentId, ISNULL(l.HeadId, 0) AS HeadId, l.Amount, l.TransType, l.MonthNoFor, l.InvoiceId, ISNULL(l.ReceiptId, 0) AS ReceiptId, l.EnteredVia, l.Narration,
           -- dues or late fee cleared from the advance, without a receipt
           CASE WHEN l.TransType = 'ADJ' OR (l.TransType = 'LF' AND l.CrDr = 'CR' AND ISNULL(l.ReceiptId, 0) = 0) THEN 1 ELSE 0 END AS IsAdj,
           CASE WHEN l.TransDate >= @FromDate THEN 1 ELSE 0 END AS InRange,
           CASE WHEN l.TransType = 'SB' THEN 'A' WHEN l.TransType IN ('CON', 'WO') THEN 'C'
                WHEN l.TransType IN ('RECV', 'ADJ') OR (l.TransType = 'LF' AND l.CrDr = 'CR') THEN 'R' ELSE 'D' END AS Kind
    INTO #L
    FROM dbo.V3M_FIN_FeeHeadLedger l
    INNER JOIN #Std s ON l.RefId = CAST(s.StudentId AS VARCHAR(50))
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
      AND l.RefType = 'STUDENT' AND l.IsValid = 1 AND l.TransDate < DATEADD(DAY, 1, @ToDate);

    SELECT s.StudentId, s.ControlNo, s.StudentName, s.ClassSection, x.HeadId, ISNULL(h.FeeHeadName, CONCAT('Fee Head ', x.HeadId)) AS FeeHeadName,
           x.Opening, x.Dues, x.LateFee, x.Concession, x.Received, x.Closing
    FROM (SELECT StudentId, HeadId,
                 SUM(CASE WHEN InRange = 0 THEN Amount ELSE 0 END) AS Opening,
                 SUM(CASE WHEN InRange = 1 AND Kind = 'D' THEN Amount ELSE 0 END) AS Dues,
                 SUM(CASE WHEN InRange = 1 AND Kind = 'D' AND TransType = 'LF' THEN Amount ELSE 0 END) AS LateFee,
                 SUM(CASE WHEN InRange = 1 AND Kind = 'C' THEN -Amount ELSE 0 END) AS Concession,
                 SUM(CASE WHEN InRange = 1 AND Kind = 'R' THEN -Amount ELSE 0 END) AS Received,
                 SUM(Amount) AS Closing
          FROM #L
          WHERE Kind <> 'A' AND (@FeeHeadId IS NULL OR HeadId = @FeeHeadId)
          GROUP BY StudentId, HeadId) x
    INNER JOIN #Std s ON s.StudentId = x.StudentId
    LEFT JOIN dbo.V3M_FIN_MstFeeHead h ON h.FeeHeadId = x.HeadId
    WHERE x.Opening <> 0 OR x.Dues <> 0 OR x.Concession <> 0 OR x.Received <> 0 OR x.Closing <> 0
    ORDER BY s.ClassOrder, s.ClassSection, s.StudentName, s.StudentId, h.FeeHeadName;

    SELECT s.StudentId, s.ControlNo, s.StudentName, s.ClassSection,
           SUM(CASE WHEN l.InRange = 0 THEN -l.Amount ELSE 0 END) AS OpeningAdvance, SUM(-l.Amount) AS ClosingAdvance
    FROM #L l INNER JOIN #Std s ON s.StudentId = l.StudentId
    WHERE l.Kind = 'A'
    GROUP BY s.StudentId, s.ControlNo, s.StudentName, s.ClassSection
    HAVING SUM(CASE WHEN l.InRange = 0 THEN -l.Amount ELSE 0 END) <> 0 OR SUM(-l.Amount) <> 0;

    -- advance rows of a receipt that took money out of the advance (the same receipt can also be cancelled later)
    SELECT l.ReceiptId
    INTO #Used
    FROM #L l
    WHERE l.Kind = 'A' AND l.ReceiptId > 0 AND ISNULL(l.EnteredVia, '') NOT LIKE '%CancelStudentReceipt'
    GROUP BY l.ReceiptId
    HAVING SUM(l.Amount) > 0;

    SELECT s.StudentId, s.ControlNo, s.StudentName, s.ClassSection, -SUM(x.Recv) - SUM(x.AdvUsed) - SUM(x.AdjBack) AS FromReceipts, SUM(x.AdvUsed) + SUM(x.AdjBack) - SUM(x.Adj) AS FromAdvance,
           -SUM(x.Cash) AS CashReceived, SUM(x.Refund) AS Refunded, -SUM(x.Transfer) AS TransferNet
    FROM (SELECT l.StudentId,
                 CASE WHEN l.Kind = 'R' AND l.IsAdj = 0 THEN l.Amount ELSE 0 END AS Recv,
                 CASE WHEN l.IsAdj = 1 THEN l.Amount ELSE 0 END AS Adj,
                 CASE WHEN l.Kind IN ('R', 'A') AND l.ReceiptId > 0 THEN l.Amount ELSE 0 END AS Cash,
                 CASE WHEN l.Kind = 'A' AND u.ReceiptId IS NOT NULL AND l.Narration NOT LIKE 'Cancel Receipt %'
                           AND l.Narration NOT LIKE '%advance of removed fee head' THEN l.Amount ELSE 0 END AS AdvUsed,
                 -- invoice cancelled / reopened / fee head removed: the part that was cleared from the advance
                 CASE WHEN l.TransType = 'RECV' AND l.ReceiptId = 0 THEN -SIGN(l.Amount) * CASE WHEN ABS(l.Amount) < ISNULL(a.Adjusted, 0) THEN ABS(l.Amount) ELSE ISNULL(a.Adjusted, 0) END ELSE 0 END AS AdjBack,
                 CASE WHEN l.Kind = 'A' AND l.EnteredVia = 'V3M_FIN_UspPostAdvanceTransaction' AND l.Narration LIKE 'Advance refund %' THEN l.Amount ELSE 0 END AS Refund,
                 CASE WHEN l.Kind = 'A' AND l.EnteredVia = 'V3M_FIN_UspPostAdvanceTransaction' AND l.Narration LIKE 'Advance transfer %' THEN l.Amount ELSE 0 END AS Transfer
          FROM #L l
          LEFT JOIN #Used u ON u.ReceiptId = l.ReceiptId
          OUTER APPLY (SELECT CASE WHEN SUM(-j.Amount) > 0 THEN SUM(-j.Amount) ELSE 0 END AS Adjusted FROM #L j
                       WHERE l.TransType = 'RECV' AND l.ReceiptId = 0 AND j.IsAdj = 1 AND j.InvoiceId = l.InvoiceId
                         AND j.HeadId = l.HeadId AND j.MonthNoFor = l.MonthNoFor AND j.TransId < l.TransId) a
          WHERE l.InRange = 1 AND @FeeHeadId IS NULL) x
    INNER JOIN #Std s ON s.StudentId = x.StudentId
    GROUP BY s.StudentId, s.ControlNo, s.StudentName, s.ClassSection
    HAVING SUM(x.Recv) <> 0 OR SUM(x.Adj) <> 0 OR SUM(x.Cash) <> 0 OR SUM(x.Refund) <> 0 OR SUM(x.Transfer) <> 0;
END
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetFeeAuditTrail
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @FromDate DATE, @ToDate DATE,
    @StudentNo VARCHAR(100) = NULL,   -- part of the student no. or name
    @EventType VARCHAR(30) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @StudentNo = NULLIF(LTRIM(RTRIM(@StudentNo)), ''), @EventType = NULLIF(LTRIM(RTRIM(@EventType)), '');

    CREATE TABLE #Std (StudentId BIGINT PRIMARY KEY, ControlNo VARCHAR(50) COLLATE DATABASE_DEFAULT,
                       StudentName VARCHAR(150) COLLATE DATABASE_DEFAULT, ClassSection VARCHAR(100) COLLATE DATABASE_DEFAULT);
    INSERT INTO #Std (StudentId, ControlNo, StudentName, ClassSection)
    SELECT v.StudentId, MAX(v.ControlNo), MAX(v.StudentName), MAX(v.ClassSection)
    FROM dbo.vwStudentMiniDetails v
    WHERE v.GroupCode = @GroupCode AND v.BranchCode = @BranchCode AND v.SessionId = @SessionId AND v.StudentId IS NOT NULL
      AND (@StudentNo IS NULL OR CHARINDEX(@StudentNo, v.ControlNo) > 0 OR CHARINDEX(@StudentNo, v.StudentName) > 0)
    GROUP BY v.StudentId;

    SELECT l.TransId, s.StudentId, l.Amount, l.TransType, l.Narration, l.TransBy, l.TransDate, ISNULL(l.CreatedDate, l.TransDate) AS RecordedDate,
           -- some rows have only a date, no time: they belong to the row before / after them
           CASE WHEN l.CreatedDate IS NULL AND CAST(l.TransDate AS TIME) = '00:00' THEN 0 ELSE 1 END AS HasTime,
           NULLIF(l.InvoiceId, 0) AS InvoiceId, CAST(NULLIF(l.ReceiptId, 0) AS BIGINT) AS ReceiptId, e.EventType,
           CASE WHEN e.EventType IN ('RECEIPT_CREATE', 'RECEIPT_CANCEL') THEN ISNULL(l.ReceiptId, 0)
                WHEN e.EventType LIKE 'ADVANCE%' THEN 0 ELSE ISNULL(l.InvoiceId, 0) END AS DocKey
    INTO #L
    FROM dbo.V3M_FIN_FeeHeadLedger l
    INNER JOIN #Std s ON l.RefId = CAST(s.StudentId AS VARCHAR(50))
    CROSS APPLY (SELECT CASE
            WHEN l.EnteredVia = 'V3M_FIN_UspPostAdvanceTransaction' THEN
                 CASE WHEN l.Narration LIKE 'Advance transfer %' THEN 'ADVANCE_TRANSFER' WHEN l.Narration LIKE 'Advance refund %' THEN 'ADVANCE_REFUND' ELSE 'ADVANCE_REVERSAL' END
            WHEN l.EnteredVia LIKE '%CancelStudentReceipt' THEN 'RECEIPT_CANCEL'
            WHEN l.EnteredVia LIKE '%CancelGeneratedStudentChallan' THEN 'INVOICE_CANCEL'
            WHEN l.EnteredVia LIKE '%ReopenStudentChallan' THEN 'INVOICE_REOPEN'
            WHEN l.EnteredVia LIKE '%UspAdjustAdvanceAmount' THEN 'ADVANCE_ADJUST'
            WHEN l.EnteredVia LIKE '%UspAdjustWaiveOffAmount' THEN 'WAIVE_OFF'
            WHEN l.EnteredVia LIKE '%Concession%' THEN 'CONCESSION'
            WHEN l.EnteredVia LIKE '%AddFeeHead%' OR l.EnteredVia LIKE '%RemoveFeeHead%' OR l.EnteredVia LIKE '%RecalculateChallan' THEN 'INVOICE_EDIT'
            WHEN l.ReceiptId > 0 OR l.EnteredVia LIKE '%MiscellaneousReceipt' THEN 'RECEIPT_CREATE'
            -- dues and late fee cleared from the advance on the Fee Collection page, no receipt
            WHEN l.EnteredVia LIKE '%InsertCounterReceiptDetails' OR l.EnteredVia LIKE '%InsertLateFeeForReceipt' THEN 'ADVANCE_ADJUST'
            WHEN l.EnteredVia LIKE '%Challan%' OR l.EnteredVia LIKE '%Invoice%' THEN 'INVOICE_CREATE'
            ELSE 'OTHER' END AS EventType) e
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
      AND l.RefType = 'STUDENT' AND l.IsValid = 1
      AND ISNULL(l.CreatedDate, l.TransDate) >= @FromDate AND ISNULL(l.CreatedDate, l.TransDate) < DATEADD(DAY, 1, @ToDate)
    OPTION (RECOMPILE);

    ;WITH M AS
    (
        SELECT *, CASE WHEN LAG(EventType) OVER (PARTITION BY StudentId ORDER BY TransId) = EventType
                        AND LAG(DocKey) OVER (PARTITION BY StudentId ORDER BY TransId) = DocKey
                        AND ISNULL(LAG(TransBy) OVER (PARTITION BY StudentId ORDER BY TransId), '') = ISNULL(TransBy, '')
                        -- the same work again on the same document later is another entry
                        AND (EventType IN ('RECEIPT_CREATE', 'RECEIPT_CANCEL', 'INVOICE_CREATE')
                             OR HasTime = 0 OR LAG(HasTime) OVER (PARTITION BY StudentId ORDER BY TransId) = 0
                             OR ABS(DATEDIFF(SECOND, LAG(RecordedDate) OVER (PARTITION BY StudentId ORDER BY TransId), RecordedDate)) <= 5)
                        AND (EventType NOT IN ('ADVANCE_TRANSFER', 'ADVANCE_REFUND', 'ADVANCE_REVERSAL')
                             OR LAG(Narration) OVER (PARTITION BY StudentId ORDER BY TransId) = Narration)
                       THEN 0 ELSE 1 END AS IsNew
        FROM #L
    ), G AS
    (
        SELECT *, SUM(IsNew) OVER (PARTITION BY StudentId ORDER BY TransId ROWS UNBOUNDED PRECEDING) AS Grp FROM M
    )
    SELECT StudentId, EventType, MIN(TransId) AS FirstTransId, MAX(TransId) AS LastTransId, MAX(RecordedDate) AS RecordedDate, MAX(TransDate) AS TransDate,
           MAX(InvoiceId) AS InvoiceId, COUNT(DISTINCT InvoiceId) AS Invoices, MAX(ReceiptId) AS ReceiptId, MAX(TransBy) AS TransBy,
           SUM(CASE WHEN TransType <> 'SB' THEN Amount ELSE 0 END) AS DueChange, SUM(CASE WHEN TransType = 'SB' THEN -Amount ELSE 0 END) AS AdvanceChange,
           MAX(CASE WHEN EventType LIKE 'ADVANCE[_][TR]%' OR EventType IN ('INVOICE_CANCEL', 'INVOICE_REOPEN', 'INVOICE_EDIT')
                    THEN CASE WHEN Narration LIKE '%-RECV' THEN LEFT(Narration, LEN(Narration) - 5) WHEN Narration LIKE '%-DUE' OR Narration LIKE '%-CON' THEN LEFT(Narration, LEN(Narration) - 4) ELSE Narration END END) AS Narration
    INTO #E
    FROM G GROUP BY StudentId, Grp, EventType;

    SELECT CASE WHEN e.EventType = 'RECEIPT_CREATE' AND r.OriginalReceiptId > 0 THEN 'RECEIPT_EDIT'
                WHEN e.EventType = 'RECEIPT_CANCEL' AND r.CancelType = 2 THEN 'RECEIPT_EDIT' ELSE e.EventType END AS EventType,
           e.StudentId, s.ControlNo, s.StudentName, s.ClassSection, e.FirstTransId, e.LastTransId, e.RecordedDate, e.TransDate,
           COALESCE(t.VoucherNo COLLATE DATABASE_DEFAULT, r.ReceiptNo COLLATE DATABASE_DEFAULT, i.InvoiceNo COLLATE DATABASE_DEFAULT) AS DocumentNo, e.DueChange, e.AdvanceChange, e.TransBy,
           ISNULL(av.CheckerName, ad.CheckerName) AS ApprovedBy,
           CASE WHEN e.EventType = 'RECEIPT_CANCEL' THEN r.Remark COLLATE DATABASE_DEFAULT WHEN r.OriginalReceiptId > 0 THEN r.EditReason COLLATE DATABASE_DEFAULT
                ELSE COALESCE(t.Reason COLLATE DATABASE_DEFAULT, e.Narration COLLATE DATABASE_DEFAULT) END AS Remarks
    INTO #F
    FROM #E e
    INNER JOIN #Std s ON s.StudentId = e.StudentId
    LEFT JOIN dbo.V3M_FIN_StudentReceiptMaster r ON r.ReceiptId = e.ReceiptId AND e.EventType IN ('RECEIPT_CREATE', 'RECEIPT_CANCEL')
    LEFT JOIN dbo.V3M_FIN_MstInvoice i ON i.InvoiceId = e.InvoiceId AND e.Invoices = 1
    OUTER APPLY (SELECT TOP 1 x.VoucherNo, x.Reason, x.RequestKey FROM dbo.V3M_FIN_AdvanceTransaction x
                 WHERE e.EventType IN ('ADVANCE_TRANSFER', 'ADVANCE_REFUND', 'ADVANCE_REVERSAL')
                   AND x.GroupCode = @GroupCode AND x.BranchCode = @BranchCode AND (x.StudentId = e.StudentId OR x.ToStudentId = e.StudentId)
                   AND CHARINDEX(x.VoucherNo COLLATE DATABASE_DEFAULT + ' - ', e.Narration COLLATE DATABASE_DEFAULT) > 0) t
    OUTER APPLY (SELECT q.CheckerName FROM dbo.V3M_FIN_ApprovalRequest q
                 WHERE t.RequestKey LIKE 'APPROVAL-%' AND q.RequestId = TRY_CAST(SUBSTRING(t.RequestKey, 10, 20) AS BIGINT)
                   AND q.GroupCode = @GroupCode AND q.BranchCode = @BranchCode) av
    OUTER APPLY (SELECT TOP 1 q.CheckerName FROM dbo.V3M_FIN_ApprovalRequest q
                 WHERE q.GroupCode = @GroupCode AND q.BranchCode = @BranchCode AND q.StudentId = e.StudentId AND q.Status = 'COMPLETED'
                   AND ((e.EventType = 'INVOICE_CANCEL' AND q.RequestType = 'CHALLAN_CANCEL' AND q.DocumentId = e.InvoiceId)
                     OR (e.EventType = 'INVOICE_REOPEN' AND q.RequestType = 'CHALLAN_REOPEN' AND q.DocumentId = e.InvoiceId)
                     OR (e.EventType IN ('INVOICE_EDIT', 'CONCESSION') AND q.RequestType = 'CHALLAN_EDIT' AND q.DocumentId = e.InvoiceId)
                     OR (e.EventType = 'RECEIPT_CANCEL' AND q.RequestType IN ('RECEIPT_CANCEL', 'RECEIPT_EDIT') AND q.DocumentId = e.ReceiptId)
                     OR (e.EventType = 'RECEIPT_CREATE' AND q.RequestType = 'RECEIPT_EDIT' AND q.DocumentId = r.OriginalReceiptId))
                   AND e.RecordedDate BETWEEN DATEADD(SECOND, -2, q.DecidedDate) AND DATEADD(SECOND, 2, q.CompletedDate)
                 ORDER BY q.RequestId DESC) ad;

    SELECT EventType, StudentId, ControlNo, StudentName, ClassSection, FirstTransId, LastTransId, RecordedDate, TransDate, DocumentNo,
           DueChange, AdvanceChange, TransBy, ApprovedBy, Remarks
    FROM #F
    WHERE @EventType IS NULL OR EventType = @EventType
    ORDER BY LastTransId DESC;   -- the order in which they were saved
END
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetFeeEventDetail
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT,
    @StudentId BIGINT, @FromTransId BIGINT, @ToTransId BIGINT
AS
BEGIN
    SET NOCOUNT ON;

    CREATE TABLE #T (Seq INT, TableName VARCHAR(50) COLLATE DATABASE_DEFAULT, Action NVARCHAR(150) COLLATE DATABASE_DEFAULT,
                     DocumentNo VARCHAR(50) COLLATE DATABASE_DEFAULT, Detail NVARCHAR(1000) COLLATE DATABASE_DEFAULT,
                     Debit DECIMAL(18,2), Credit DECIMAL(18,2), RecordedOn DATETIME, DoneBy VARCHAR(100) COLLATE DATABASE_DEFAULT);

    SELECT l.TransId, l.Amount, l.TransType, l.CrDr, NULLIF(l.InvoiceId, 0) AS InvoiceId, CAST(NULLIF(l.ReceiptId, 0) AS BIGINT) AS ReceiptId,
           l.EnteredVia, l.Narration, l.TransBy, ISNULL(l.CreatedDate, l.TransDate) AS RecordedDate
    INTO #L
    FROM dbo.V3M_FIN_FeeHeadLedger l
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
      AND l.RefType = 'STUDENT' AND l.RefId = CAST(@StudentId AS VARCHAR(50)) AND l.IsValid = 1
      AND l.TransId BETWEEN @FromTransId AND @ToTransId;

    IF NOT EXISTS (SELECT 1 FROM #L)
    BEGIN
        SELECT Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy FROM #T;
        RETURN;
    END

    DECLARE @From DATETIME, @To DATETIME;
    SELECT @From = MIN(RecordedDate), @To = MAX(RecordedDate) FROM #L;

    -- 1 fee head ledger, per procedure that posted the rows
    INSERT INTO #T (Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy)
    SELECT 1, 'V3M_FIN_FeeHeadLedger', CONCAT(COUNT(*), ' row(s) posted'), NULL,
           CONCAT('Procedure ', ISNULL(NULLIF(EnteredVia, ''), '-'), ' | TransId ', MIN(TransId), ' - ', MAX(TransId)),
           SUM(CASE WHEN Amount > 0 THEN Amount ELSE 0 END), SUM(CASE WHEN Amount < 0 THEN -Amount ELSE 0 END), MIN(RecordedDate), MAX(TransBy)
    FROM #L
    GROUP BY EnteredVia;

    -- 2 invoices of the rows: dues change of this entry, and the invoice now
    INSERT INTO #T (Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy)
    SELECT 2, 'V3M_FIN_MstInvoice',
           CASE WHEN x.DueChange > 0 THEN 'Dues added' WHEN x.DueChange < 0 THEN 'Dues reduced' ELSE 'No change in dues' END,
           m.InvoiceNo,
           CONCAT('Now ', CASE WHEN m.Ch_Status = 0 THEN 'cancelled' ELSE 'active' END,
                  ' | amount ', CONVERT(VARCHAR(30), CAST(ISNULL(d.Amount, 0) AS MONEY), 1),
                  ' | concession ', CONVERT(VARCHAR(30), CAST(ISNULL(d.Concession, 0) AS MONEY), 1),
                  ' | received ', CONVERT(VARCHAR(30), CAST(ISNULL(d.Received, 0) AS MONEY), 1),
                  ' | due ', CONVERT(VARCHAR(30), CAST(CASE WHEN m.Ch_Status = 0 THEN 0 ELSE ISNULL(d.Due, 0) END AS MONEY), 1)),
           CASE WHEN x.DueChange > 0 THEN x.DueChange ELSE 0 END, CASE WHEN x.DueChange < 0 THEN -x.DueChange ELSE 0 END, x.RecordedOn, x.DoneBy
    FROM (SELECT InvoiceId, SUM(CASE WHEN TransType <> 'SB' THEN Amount ELSE 0 END) AS DueChange, MIN(RecordedDate) AS RecordedOn, MAX(TransBy) AS DoneBy
          FROM #L WHERE InvoiceId IS NOT NULL GROUP BY InvoiceId) x
    INNER JOIN dbo.V3M_FIN_MstInvoice m ON m.InvoiceId = x.InvoiceId AND m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode
    OUTER APPLY (SELECT SUM(i.Amount) AS Amount, SUM(ISNULL(i.Concession, 0) + ISNULL(i.WaiveOff, 0)) AS Concession, SUM(ISNULL(i.ReceivedAmt, 0)) AS Received,
                        SUM(i.Amount - ISNULL(i.Concession, 0) - ISNULL(i.WaiveOff, 0) - ISNULL(i.ReceivedAmt, 0)) AS Due
                 FROM dbo.V3M_FIN_DetInvoice i WHERE i.InvoiceId = m.InvoiceId) d;

    -- 3 receipts of the rows: money of this entry (credit = received / kept as advance), and the receipt now
    INSERT INTO #T (Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy)
    SELECT 3, 'V3M_FIN_StudentReceiptMaster',
           CASE WHEN r.Valid = 1 THEN CASE WHEN r.OriginalReceiptId > 0 THEN 'Receipt issued by edit' ELSE 'Receipt active' END
                WHEN r.CancelType = 2 THEN 'Receipt replaced by edit'
                WHEN r.CancelSettlement = 1 THEN 'Receipt cancelled, amount kept as advance'
                ELSE 'Receipt cancelled' END,
           r.ReceiptNo,
           CONCAT('Paid ', CONVERT(VARCHAR(30), CAST(ISNULL(r.PaidAmount, 0) AS MONEY), 1), ' on ', CONVERT(VARCHAR(10), r.CreatedDate, 105),
                  CASE WHEN r.OriginalReceiptId > 0 THEN CONCAT(' | edit of ', o.ReceiptNo) END,
                  CASE WHEN NULLIF(LTRIM(RTRIM(r.EditReason)), '') IS NOT NULL THEN CONCAT(' | reason: ', r.EditReason) END,
                  CASE WHEN r.Valid <> 1 AND NULLIF(LTRIM(RTRIM(r.Remark)), '') IS NOT NULL THEN CONCAT(' | remark: ', r.Remark) END),
           CASE WHEN x.Money < 0 THEN -x.Money ELSE 0 END, CASE WHEN x.Money > 0 THEN x.Money ELSE 0 END, x.RecordedOn, x.DoneBy
    FROM (SELECT ReceiptId, SUM(CASE WHEN TransType IN ('RECV', 'ADJ', 'SB') OR (TransType = 'LF' AND CrDr = 'CR') THEN -Amount ELSE 0 END) AS Money,
                 MIN(RecordedDate) AS RecordedOn, MAX(TransBy) AS DoneBy
          FROM #L WHERE ReceiptId IS NOT NULL GROUP BY ReceiptId) x
    INNER JOIN dbo.V3M_FIN_StudentReceiptMaster r ON r.ReceiptId = x.ReceiptId AND r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode
    LEFT JOIN dbo.V3M_FIN_StudentReceiptMaster o ON o.ReceiptId = r.OriginalReceiptId AND r.OriginalReceiptId > 0;

    -- 4 student advance: change of this entry, after it (ledger) and now (balance table)
    IF EXISTS (SELECT 1 FROM #L WHERE TransType = 'SB')
    BEGIN
        DECLARE @Change DECIMAL(18,2), @After DECIMAL(18,2), @Now DECIMAL(18,2);
        SELECT @Change = SUM(-Amount) FROM #L WHERE TransType = 'SB';
        SELECT @After = ISNULL(SUM(-l.Amount), 0)
        FROM dbo.V3M_FIN_FeeHeadLedger l
        WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
          AND l.RefType = 'STUDENT' AND l.RefId = CAST(@StudentId AS VARCHAR(50)) AND l.IsValid = 1 AND l.TransType = 'SB' AND l.TransId <= @ToTransId;
        SELECT @Now = ISNULL(SUM(-b.Balance), 0)
        FROM dbo.V3M_Fin_StudentBalance b
        WHERE b.GroupCode = @GroupCode AND b.BranchCode = @BranchCode AND b.SessionId = @SessionId AND b.StudentId = @StudentId AND b.IsValid = 1;

        INSERT INTO #T (Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy)
        SELECT 4, 'V3M_Fin_StudentBalance', CASE WHEN @Change >= 0 THEN 'Advance added' ELSE 'Advance used' END, NULL,
               CONCAT('Advance after this entry ', CONVERT(VARCHAR(30), CAST(@After AS MONEY), 1), ' | advance now ', CONVERT(VARCHAR(30), CAST(@Now AS MONEY), 1)),
               CASE WHEN @Change < 0 THEN -@Change ELSE 0 END, CASE WHEN @Change > 0 THEN @Change ELSE 0 END, @From,
               (SELECT MAX(TransBy) FROM #L WHERE TransType = 'SB');
    END

    -- 5 advance voucher named in the rows ("ATR00012 - ...")
    SELECT t.AdvanceTransId, t.VoucherNo, t.TransType, t.StudentId, t.ToStudentId, t.Amount, t.PaymentMode, t.PaymentRef, t.Reason, t.RequestKey,
           t.CreatedBy, t.CreatedDate
    INTO #V
    FROM dbo.V3M_FIN_AdvanceTransaction t
    WHERE t.GroupCode = @GroupCode AND t.BranchCode = @BranchCode AND (t.StudentId = @StudentId OR t.ToStudentId = @StudentId)
      AND EXISTS (SELECT 1 FROM #L l WHERE CHARINDEX(t.VoucherNo COLLATE DATABASE_DEFAULT + ' - ', l.Narration COLLATE DATABASE_DEFAULT) > 0);

    INSERT INTO #T (Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy)
    SELECT 5, 'V3M_FIN_AdvanceTransaction',
           CASE v.TransType WHEN 'TRANSFER' THEN CASE WHEN v.StudentId = @StudentId THEN 'Advance transferred out' ELSE 'Advance transferred in' END
                            WHEN 'REFUND' THEN 'Advance refunded' ELSE 'Advance adjustment reversed' END,
           v.VoucherNo,
           CONCAT(v.Reason,
                  CASE WHEN v.TransType = 'TRANSFER' THEN CONCAT(' | ', CASE WHEN v.StudentId = @StudentId THEN 'to ' ELSE 'from ' END,
                       ISNULL((SELECT TOP 1 CONCAT(s.ControlNo, ' ', s.StudentName) FROM dbo.vwStudentMiniDetails s
                               WHERE s.StudentId = CASE WHEN v.StudentId = @StudentId THEN v.ToStudentId ELSE v.StudentId END
                                 AND s.GroupCode = @GroupCode AND s.BranchCode = @BranchCode AND s.SessionId = @SessionId), '-')) END,
                  CASE WHEN NULLIF(v.PaymentMode, '') IS NOT NULL THEN CONCAT(' | ', v.PaymentMode, CASE WHEN NULLIF(v.PaymentRef, '') IS NOT NULL THEN CONCAT(' ', v.PaymentRef) END) END),
           CASE WHEN v.StudentId = @StudentId THEN v.Amount ELSE 0 END, CASE WHEN v.StudentId = @StudentId THEN 0 ELSE v.Amount END, v.CreatedDate, v.CreatedBy
    FROM #V v;

    -- 6 approval request completed with this entry: the documents of the rows (or the original receipt of an edit), or the voucher's request
    INSERT INTO #T (Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy)
    SELECT 6, 'V3M_FIN_ApprovalRequest', CONCAT(REPLACE(q.RequestType, '_', ' '), ' - ', q.Status), q.DocumentNo,
           CONCAT('Request ', q.RequestId, ' by ', ISNULL(q.MakerName, '-'), ' on ', CONVERT(VARCHAR(16), q.CreatedDate, 120),
                  ' | checked by ', ISNULL(q.CheckerName, '-'), ' on ', ISNULL(CONVERT(VARCHAR(16), q.DecidedDate, 120), '-'),
                  CASE WHEN NULLIF(q.Reason, '') IS NOT NULL THEN CONCAT(' | reason: ', q.Reason) END,
                  CASE WHEN NULLIF(q.CheckerRemarks, '') IS NOT NULL THEN CONCAT(' | remarks: ', q.CheckerRemarks) END),
           0, 0, ISNULL(q.CompletedDate, q.DecidedDate), q.CheckerName
    FROM dbo.V3M_FIN_ApprovalRequest q
    WHERE q.GroupCode = @GroupCode AND q.BranchCode = @BranchCode
      AND (q.RequestId IN (SELECT TRY_CAST(SUBSTRING(v.RequestKey, 10, 20) AS BIGINT) FROM #V v WHERE v.RequestKey LIKE 'APPROVAL-%')
           OR (q.StudentId = @StudentId AND q.Status = 'COMPLETED'
               AND (q.DocumentId IN (SELECT InvoiceId FROM #L WHERE InvoiceId IS NOT NULL)
                    OR q.DocumentId IN (SELECT ReceiptId FROM #L WHERE ReceiptId IS NOT NULL)
                    OR q.DocumentId IN (SELECT r.OriginalReceiptId FROM dbo.V3M_FIN_StudentReceiptMaster r
                                        WHERE r.ReceiptId IN (SELECT ReceiptId FROM #L WHERE ReceiptId IS NOT NULL) AND r.OriginalReceiptId > 0))
               AND @From <= DATEADD(SECOND, 2, ISNULL(q.CompletedDate, q.DecidedDate)) AND @To >= DATEADD(SECOND, -2, q.DecidedDate)));

    SELECT Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy
    FROM #T
    ORDER BY Seq, RecordedOn, DocumentNo;
END
GO
CREATE OR ALTER FUNCTION dbo.V3M_FIN_FnReversibleAdjustments
    (@GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @StudentId BIGINT, @FromTransId BIGINT)
RETURNS TABLE
AS
RETURN
(
    SELECT l.TransId, CAST(l.InvoiceId AS BIGINT) AS InvoiceId, -l.Amount AS Amount
    FROM dbo.V3M_FIN_FeeHeadLedger l
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
      AND l.RefId = CAST(@StudentId AS VARCHAR(50)) AND l.TransType = 'ADJ' AND l.Amount < 0 AND l.IsValid = 1
      AND ISNULL(l.ReceiptId, 0) = 0 AND l.TransId > @FromTransId
      AND NOT EXISTS (SELECT 1 FROM dbo.V3M_FIN_AdvanceTransaction t WHERE t.SourceLedgerId = l.TransId)
      AND EXISTS (SELECT 1 FROM dbo.V3M_FIN_DetInvoice d
                  INNER JOIN dbo.V3M_FIN_MstInvoice m ON m.InvoiceId = d.InvoiceId AND m.Ch_Status > 0
                  WHERE d.InvoiceId = l.InvoiceId AND d.FeeHeadId = l.HeadId AND d.MonthNo = l.MonthNoFor AND ISNULL(d.ReceivedAmt, 0) >= -l.Amount)
      AND NOT EXISTS (SELECT 1 FROM dbo.V3M_FIN_FeeHeadLedger r
                      WHERE r.InvoiceId = l.InvoiceId AND r.HeadId = l.HeadId AND r.MonthNoFor = l.MonthNoFor AND r.TransId > l.TransId
                        AND r.TransType = 'DUE' AND r.Amount < 0 AND r.EnteredVia LIKE '%RemoveFeeHead%')
);
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspPostAdvanceTransaction
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @TransType VARCHAR(10), @StudentId BIGINT,
    @Amount DECIMAL(18,2) = NULL,          -- REVERSAL: taken from the ledger row
    @ToStudentId BIGINT = NULL, @SourceLedgerId BIGINT = NULL,
    @PaymentMode VARCHAR(30) = NULL, @PaymentRef VARCHAR(100) = NULL, @PayeeName NVARCHAR(100) = NULL,
    @Reason NVARCHAR(250), @RequestKey VARCHAR(50), @CreatedBy VARCHAR(50), @VoucherNo VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @VoucherNo = NULL;
    DECLARE @Via NVARCHAR(100) = N'V3M_FIN_UspPostAdvanceTransaction', @Msg NVARCHAR(300);

    BEGIN TRY
        IF @TransType NOT IN ('TRANSFER', 'REFUND', 'REVERSAL') OR ISNULL(@RequestKey, '') = '' OR ISNULL(LTRIM(@Reason), '') = ''
            THROW 50036, 'Request is not complete. Reason is required.', 1;
        IF @TransType <> 'REVERSAL' AND ISNULL(@Amount, 0) <= 0
            THROW 50036, 'Amount must be more than zero.', 1;
        IF @TransType = 'REFUND' AND ISNULL(@PaymentMode, '') = ''
            THROW 50036, 'Please select the payment mode.', 1;
        IF @TransType = 'REFUND' AND @PaymentMode <> 'Cash' AND ISNULL(LTRIM(@PaymentRef), '') = ''
            THROW 50036, 'Payment reference (UTR / cheque no.) is required.', 1;
        IF @TransType = 'TRANSFER' AND (@ToStudentId IS NULL OR @ToStudentId = @StudentId)
            THROW 50036, 'Please select another student for the transfer.', 1;

        BEGIN TRANSACTION;

        -- lower student id first, so two opposite transfers cannot block each other
        DECLARE @FeeLock INT, @FeeLockName NVARCHAR(255), @L1 BIGINT = @StudentId, @L2 BIGINT = NULL;
        IF @TransType = 'TRANSFER'
            SELECT @L1 = CASE WHEN @StudentId < @ToStudentId THEN @StudentId ELSE @ToStudentId END,
                   @L2 = CASE WHEN @StudentId < @ToStudentId THEN @ToStudentId ELSE @StudentId END;
        SET @FeeLockName = CONCAT(N'FEE|', @GroupCode, N'|', @BranchCode, N'|', @L1);
        EXEC @FeeLock = sp_getapplock @Resource = @FeeLockName, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
        IF @FeeLock >= 0 AND @L2 IS NOT NULL
        BEGIN
            SET @FeeLockName = CONCAT(N'FEE|', @GroupCode, N'|', @BranchCode, N'|', @L2);
            EXEC @FeeLock = sp_getapplock @Resource = @FeeLockName, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
        END
        IF @FeeLock < 0
            THROW 50024, 'Another fee entry is being saved for this student. Please try again.', 1;

        -- same request again: give back the first voucher
        DECLARE @OldType VARCHAR(10), @OldStudent BIGINT, @OldAmount DECIMAL(18,2);
        SELECT @VoucherNo = VoucherNo, @OldType = TransType, @OldStudent = StudentId, @OldAmount = Amount
        FROM dbo.V3M_FIN_AdvanceTransaction
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND RequestKey = @RequestKey;
        IF @VoucherNo IS NOT NULL
        BEGIN
            IF @OldType <> @TransType OR @OldStudent <> @StudentId OR (@TransType <> 'REVERSAL' AND @OldAmount <> @Amount)
                THROW 50036, 'This request was already used for another entry. Please open the page again.', 1;
            COMMIT TRANSACTION;
            RETURN;
        END

        DECLARE @InvoiceId BIGINT, @HeadId INT, @MonthNo INT, @DetInvoiceId BIGINT;

        IF @TransType = 'REVERSAL'
        BEGIN
            SELECT @InvoiceId = l.InvoiceId, @HeadId = l.HeadId, @MonthNo = l.MonthNoFor, @Amount = -l.Amount
            FROM dbo.V3M_FIN_FeeHeadLedger l
            WHERE l.TransId = @SourceLedgerId AND l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode
              AND l.SessionFor = CAST(@SessionId AS VARCHAR(20)) AND l.RefId = CAST(@StudentId AS VARCHAR(50))
              AND l.TransType = 'ADJ' AND l.Amount < 0 AND l.IsValid = 1 AND ISNULL(l.ReceiptId, 0) = 0;
            IF @InvoiceId IS NULL
                THROW 50037, 'Advance adjustment was not found.', 1;
            IF EXISTS (SELECT 1 FROM dbo.V3M_FIN_AdvanceTransaction WHERE SourceLedgerId = @SourceLedgerId)
                THROW 50037, 'This adjustment is already reversed.', 1;

            SELECT TOP 1 @DetInvoiceId = d.DetInvoiceId
            FROM dbo.V3M_FIN_DetInvoice d
            INNER JOIN dbo.V3M_FIN_MstInvoice m ON m.InvoiceId = d.InvoiceId AND m.Ch_Status > 0
            WHERE d.InvoiceId = @InvoiceId AND d.FeeHeadId = @HeadId AND d.MonthNo = @MonthNo AND ISNULL(d.ReceivedAmt, 0) >= @Amount
              -- fee head was removed after the adjustment: its amount is already back in the advance
              AND NOT EXISTS (SELECT 1 FROM dbo.V3M_FIN_FeeHeadLedger r
                              WHERE r.InvoiceId = @InvoiceId AND r.HeadId = @HeadId AND r.MonthNoFor = @MonthNo AND r.TransId > @SourceLedgerId
                                AND r.TransType = 'DUE' AND r.Amount < 0 AND r.EnteredVia LIKE '%RemoveFeeHead%')
            ORDER BY d.DetInvoiceId;
            IF @DetInvoiceId IS NULL
                THROW 50037, 'The invoice or fee head of this adjustment is cancelled or changed, so it cannot be reversed.', 1;
        END
        ELSE
        BEGIN
            DECLARE @Advance DECIMAL(18,2) = ISNULL((SELECT SUM(-Balance) FROM dbo.V3M_Fin_StudentBalance
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId AND IsValid = 1), 0);
            IF @Amount > @Advance
            BEGIN
                SET @Msg = CONCAT(N'Only ', CASE WHEN @Advance > 0 THEN @Advance ELSE 0 END, N' advance is available for this student.');
                THROW 50038, @Msg, 1;
            END
            IF @TransType = 'TRANSFER' AND NOT EXISTS (SELECT 1 FROM dbo.vwStudentMiniDetails
                WHERE StudentId = @ToStudentId AND GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND IsValid = 1)
                THROW 50039, 'The other student was not found in this branch and session.', 1;
        END

        INSERT INTO dbo.V3M_FIN_AdvanceTransaction
            (GroupCode, BranchCode, SessionId, TransType, StudentId, ToStudentId, InvoiceId, SourceLedgerId, Amount,
             PaymentMode, PaymentRef, PayeeName, Reason, RequestKey, CreatedBy)
        VALUES (@GroupCode, @BranchCode, @SessionId, @TransType, @StudentId, CASE WHEN @TransType = 'TRANSFER' THEN @ToStudentId END, @InvoiceId,
                CASE WHEN @TransType = 'REVERSAL' THEN @SourceLedgerId END, @Amount, CASE WHEN @TransType = 'REFUND' THEN @PaymentMode END,
                CASE WHEN @TransType = 'REFUND' THEN @PaymentRef END, CASE WHEN @TransType = 'REFUND' THEN @PayeeName END, @Reason, @RequestKey, @CreatedBy);
        SELECT @VoucherNo = VoucherNo FROM dbo.V3M_FIN_AdvanceTransaction WHERE AdvanceTransId = SCOPE_IDENTITY();

        DECLARE @Narration VARCHAR(250) = LEFT(CONCAT(
            CASE @TransType WHEN 'TRANSFER' THEN 'Advance transfer ' WHEN 'REFUND' THEN 'Advance refund ' ELSE 'Reversal of advance adjustment ' END,
            @VoucherNo, ' - ', @Reason), 250);

        IF @TransType = 'REVERSAL'
        BEGIN
            UPDATE dbo.V3M_FIN_DetInvoice
            SET ReceivedAmt = ReceivedAmt - @Amount, Status = CASE WHEN ReceivedAmt - @Amount > 0 THEN 2 ELSE 1 END, UpdatedBy = @CreatedBy, UpdatedDate = GETDATE()
            WHERE DetInvoiceId = @DetInvoiceId;

            UPDATE dbo.V3M_FIN_MstInvoice
            SET ReceivedAmount = ReceivedAmount - @Amount, Ch_Status = CASE WHEN ReceivedAmount - @Amount > 0 THEN 2 ELSE 1 END
            WHERE InvoiceId = @InvoiceId;

            INSERT INTO dbo.V3M_FIN_FeeHeadLedger
                (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType,
                 Narration, IsValid, InvoiceId, TransDate, TransBy, CrDr, EnteredVia, CreatedDate, SessionId)
            VALUES (@GroupCode, @BranchCode, @SessionId, @HeadId, @MonthNo, MONTH(GETDATE()), @SessionId, @Amount, 'STUDENT', @StudentId, 'ADJ',
                    @Narration, 1, @InvoiceId, GETDATE(), @CreatedBy, 'CR', @Via, GETDATE(), @SessionId);
        END

        -- advance rows: + takes advance out, - puts it in
        DECLARE @S TABLE (StudentId BIGINT PRIMARY KEY, Amount DECIMAL(18,2));
        INSERT INTO @S VALUES (@StudentId, CASE WHEN @TransType = 'REVERSAL' THEN -@Amount ELSE @Amount END);
        IF @TransType = 'TRANSFER'
            INSERT INTO @S VALUES (@ToStudentId, -@Amount);

        INSERT INTO dbo.V3M_FIN_FeeHeadLedger
            (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType,
             Narration, IsValid, InvoiceId, TransDate, TransBy, CrDr, EnteredVia, CreatedDate, SessionId)
        SELECT @GroupCode, @BranchCode, @SessionId, 0, MONTH(GETDATE()), MONTH(GETDATE()), @SessionId, s.Amount, 'STUDENT', s.StudentId, 'SB',
               @Narration, 1, @InvoiceId, GETDATE(), @CreatedBy, 'CR', @Via, GETDATE(), @SessionId
        FROM @S s;

        UPDATE b SET Balance = ISNULL(b.Balance, 0) + s.Amount
        FROM dbo.V3M_Fin_StudentBalance b INNER JOIN @S s ON s.StudentId = b.StudentId
        WHERE b.GroupCode = @GroupCode AND b.BranchCode = @BranchCode AND b.SessionId = @SessionId AND b.IsValid = 1;

        INSERT INTO dbo.V3M_Fin_StudentBalance (GroupCode, BranchCode, StudentId, Balance, CreatedDate, CreatedBy, SessionId, IsValid)
        SELECT @GroupCode, @BranchCode, s.StudentId, s.Amount, GETDATE(), @CreatedBy, @SessionId, 1
        FROM @S s
        WHERE NOT EXISTS (SELECT 1 FROM dbo.V3M_Fin_StudentBalance b WHERE b.GroupCode = @GroupCode AND b.BranchCode = @BranchCode
                          AND b.SessionId = @SessionId AND b.StudentId = s.StudentId AND b.IsValid = 1);

        -- student ledger: an adjustment is not written there, so its reversal is not either
        IF @TransType <> 'REVERSAL'
        BEGIN
            DECLARE @Today DATE = GETDATE(), @R INT, @RefType VARCHAR(20) = CASE @TransType WHEN 'TRANSFER' THEN 'Advance Transfer' ELSE 'Advance Refund' END,
                    @Mode VARCHAR(20) = CASE WHEN @TransType = 'REFUND' THEN LEFT(@PaymentMode, 20) ELSE '' END,
                    @Ref VARCHAR(50) = CASE WHEN @TransType = 'REFUND' THEN LEFT(ISNULL(@PaymentRef, ''), 50) ELSE '' END, @Neg DECIMAL(18,2) = -@Amount;
            EXEC dbo.V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @VoucherNo, @RefType, @Narration, @Amount, @Mode, @Ref, @Today, @CreatedBy, @R OUTPUT;
            IF @TransType = 'TRANSFER'
                EXEC dbo.V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @ToStudentId, @VoucherNo, @RefType, @Narration, @Neg, '', '', @Today, @CreatedBy, @R OUTPUT;
        END

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @VoucherNo = NULL;
        INSERT INTO Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
        VALUES ('Finance', 'StudentAdvance', 'V3M_FIN_UspPostAdvanceTransaction', ERROR_MESSAGE(), GETDATE());
        THROW;
    END CATCH
END
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetStudentAdvanceAccount
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @StudentNo VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @StudentId BIGINT = (SELECT TOP 1 StudentId FROM dbo.vwStudentMiniDetails
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND @StudentNo IN (ControlNo, StudentNo, AdmissionNo)
        ORDER BY CASE @StudentNo WHEN ControlNo THEN 0 WHEN StudentNo THEN 1 ELSE 2 END);

    SELECT TOP 1 v.StudentId, v.ControlNo, v.StudentName, v.FatherName, v.ClassSection, v.IsValid AS IsActive,
           ISNULL((SELECT SUM(-b.Balance) FROM dbo.V3M_Fin_StudentBalance b WHERE b.GroupCode = @GroupCode AND b.BranchCode = @BranchCode
                   AND b.SessionId = @SessionId AND b.StudentId = v.StudentId AND b.IsValid = 1), 0) AS Advance
    FROM dbo.vwStudentMiniDetails v
    WHERE v.GroupCode = @GroupCode AND v.BranchCode = @BranchCode AND v.SessionId = @SessionId AND v.StudentId = @StudentId;

    SELECT l.TransId, l.TransDate, l.InvoiceId, m.InvoiceNo, h.FeeHeadName, l.MonthNoFor AS MonthNo, -l.Amount AS Amount, l.TransBy,
           t.VoucherNo AS ReversalNo, CAST(CASE WHEN t.AdvanceTransId IS NULL AND m.Ch_Status > 0 THEN 1 ELSE 0 END AS BIT) AS CanReverse
    FROM dbo.V3M_FIN_FeeHeadLedger l
    LEFT JOIN dbo.V3M_FIN_MstInvoice m ON m.InvoiceId = l.InvoiceId
    LEFT JOIN dbo.V3M_FIN_MstFeeHead h ON h.FeeHeadId = l.HeadId
    LEFT JOIN dbo.V3M_FIN_AdvanceTransaction t ON t.SourceLedgerId = l.TransId
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
      AND l.RefId = CAST(@StudentId AS VARCHAR(50)) AND l.TransType = 'ADJ' AND l.Amount < 0 AND l.IsValid = 1 AND ISNULL(l.ReceiptId, 0) = 0
    ORDER BY l.TransId DESC;

    SELECT t.VoucherNo, t.TransType, t.Amount, t.CreatedDate, t.CreatedBy, t.PaymentMode, t.PaymentRef, t.PayeeName, t.Reason,
           CAST(CASE WHEN t.TransType = 'TRANSFER' AND t.ToStudentId = @StudentId THEN 1 ELSE 0 END AS BIT) AS IsIncoming,
           o.StudentName AS OtherStudent, o.ControlNo AS OtherControlNo
    FROM dbo.V3M_FIN_AdvanceTransaction t
    OUTER APPLY (SELECT TOP 1 v.StudentName, v.ControlNo FROM dbo.vwStudentMiniDetails v
                 WHERE v.SessionId = t.SessionId AND t.TransType = 'TRANSFER'
                   AND v.StudentId = CASE WHEN t.StudentId = @StudentId THEN t.ToStudentId ELSE t.StudentId END) o
    WHERE t.GroupCode = @GroupCode AND t.BranchCode = @BranchCode AND t.SessionId = @SessionId AND (t.StudentId = @StudentId OR t.ToStudentId = @StudentId)
    ORDER BY t.AdvanceTransId DESC;

    SELECT RequestId, RequestType, Status, Amount, Summary, MakerName, CreatedDate, CheckerName, JSON_VALUE(PayloadJson, '$.PaymentMode') AS PaymentMode
    FROM dbo.V3M_FIN_ApprovalRequest
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId
      AND RequestType LIKE 'ADVANCE%' AND Status IN ('PENDING', 'APPROVED', 'PROCESSING')
    ORDER BY RequestId DESC;
END
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspReopenStudentChallan
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @InvoiceId BIGINT, @CreatedBy VARCHAR(50), @Reason VARCHAR(120)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Via NVARCHAR(100) = N'V3M_FIN_UspReopenStudentChallan', @CancelVia NVARCHAR(100) = N'Pro_Usp_CancelGeneratedStudentChallan';

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @StudentId BIGINT = (SELECT StudentId FROM dbo.V3M_FIN_MstInvoice
                                     WHERE InvoiceId = @InvoiceId AND GroupCode = @GroupCode AND BranchCode = @BranchCode);
        IF @StudentId IS NULL
            THROW 50030, 'Invoice was not found.', 1;

        DECLARE @FeeLock INT, @FeeLockName NVARCHAR(255) = CONCAT(N'FEE|', @GroupCode, N'|', @BranchCode, N'|', @StudentId);
        EXEC @FeeLock = sp_getapplock @Resource = @FeeLockName, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
        IF @FeeLock < 0
            THROW 50024, 'Another fee entry is being saved for this student. Please try again.', 1;

        DECLARE @SessionId BIGINT, @InvoiceNo VARCHAR(20), @PeriodId INT, @InvType VARCHAR(20), @Status INT, @Net DECIMAL(18,2);
        SELECT @SessionId = SessionId, @InvoiceNo = InvoiceNo, @PeriodId = PeriodId, @InvType = InvType, @Status = Ch_Status,
               @Net = ISNULL(TotalAmount, 0) - ISNULL(TotalConcession, 0)
        FROM dbo.V3M_FIN_MstInvoice WHERE InvoiceId = @InvoiceId;

        IF ISNULL(@Status, 1) <> 0
            THROW 50031, 'Only a cancelled invoice can be reopened.', 1;

        -- same overlap rule as V3M_FIN_Usp_GenerateStudentInvoiceWithTemplat (1 without transport, 2 transport, 3 both)
        IF @InvType IN ('1', '2', '3') AND EXISTS (
            SELECT 1 FROM dbo.V3M_FIN_MstInvoice
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId
              AND PeriodId = @PeriodId AND InvoiceId <> @InvoiceId AND Ch_Status > 0
              AND (InvType = @InvType OR (@InvType = '3' AND InvType IN ('1', '2')) OR (InvType = '3' AND @InvType IN ('1', '2'))))
            THROW 50032, 'A new invoice of the same period is already generated for this student. Cancel it first.', 1;

        -- ledger rows of the last cancellation
        DECLARE @LastReopen BIGINT = ISNULL((SELECT MAX(TransId) FROM dbo.V3M_FIN_FeeHeadLedger WHERE InvoiceId = @InvoiceId AND EnteredVia = @Via), 0);
        DECLARE @C TABLE (TransId BIGINT PRIMARY KEY, TransType VARCHAR(20), Amount DECIMAL(18,2));
        INSERT INTO @C (TransId, TransType, Amount)
        SELECT TransId, TransType, Amount FROM dbo.V3M_FIN_FeeHeadLedger
        WHERE InvoiceId = @InvoiceId AND EnteredVia = @CancelVia AND TransId > @LastReopen AND IsValid = 1;

        DECLARE @Due DECIMAL(18,2), @Con DECIMAL(18,2), @Recv DECIMAL(18,2), @WO DECIMAL(18,2), @SB DECIMAL(18,2);
        SELECT @Due  = -ISNULL(SUM(CASE WHEN TransType = 'DUE'  THEN Amount END), 0),
               @Con  =  ISNULL(SUM(CASE WHEN TransType = 'CON'  THEN Amount END), 0),
               @Recv =  ISNULL(SUM(CASE WHEN TransType = 'RECV' THEN Amount END), 0),
               @WO   =  ISNULL(SUM(CASE WHEN TransType = 'WO'   THEN Amount END), 0),
               @SB   = -ISNULL(SUM(CASE WHEN TransType = 'SB'   THEN Amount END), 0)
        FROM @C;

        -- the lines must still be what was cancelled
        IF NOT EXISTS (SELECT 1 FROM @C) OR @SB <> @Recv OR EXISTS (
            SELECT 1 FROM (SELECT ISNULL(SUM(Amount), 0) A, ISNULL(SUM(Concession), 0) C, ISNULL(SUM(ReceivedAmt), 0) R, ISNULL(SUM(WaiveOff), 0) W
                           FROM dbo.V3M_FIN_DetInvoice WHERE InvoiceId = @InvoiceId) d
            WHERE d.A <> @Due OR d.C <> @Con OR d.R <> @Recv OR d.W <> @WO)
            THROW 50033, 'This invoice was changed after its cancellation (for example its receipt was cancelled), so it cannot be reopened. Please generate a new invoice.', 1;

        IF @Recv > 0
        BEGIN
            DECLARE @Advance DECIMAL(18,2) = ISNULL((SELECT SUM(-Balance) FROM dbo.V3M_Fin_StudentBalance
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId AND IsValid = 1), 0);
            IF @Advance < @Recv
            BEGIN
                DECLARE @Msg NVARCHAR(300) = CONCAT(N'Amount received on this invoice (', @Recv, N') became student advance when it was cancelled, and only ',
                    @Advance, N' of advance is left. Reverse the advance adjustment first.');
                THROW 50034, @Msg, 1;
            END
            UPDATE dbo.V3M_Fin_StudentBalance SET Balance = Balance + @Recv
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId AND IsValid = 1;
        END

        IF @WO > 0
        BEGIN
            UPDATE dbo.V3M_Fin_StudentWaiveOff SET AdjustedAmount = AdjustedAmount + @WO
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = CAST(@SessionId AS VARCHAR(50))
              AND StudentId = CAST(@StudentId AS VARCHAR(50)) AND IsValid = 1 AND -(WaiveOffAmount + AdjustedAmount) >= @WO;
            IF @@ROWCOUNT <> 1
                THROW 50035, 'The waive off of this invoice is already used on another invoice, so it cannot be reopened.', 1;
        END

        DECLARE @Narration VARCHAR(250) = LEFT(CONCAT('Reopen of Invoice No:', @InvoiceNo, ' - ', @Reason), 250);

        INSERT INTO dbo.V3M_FIN_FeeHeadLedger
            (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration,
             IsValid, InvoiceId, TransDate, TransBy, CrDr, EnteredVia, CreatedDate, SessionId)
        SELECT l.GroupCode, l.BranchCode, l.CurrentSession, l.HeadId, l.MonthNoFor, MONTH(GETDATE()), l.SessionFor, -l.Amount, l.RefType, l.RefId,
               l.TransType, @Narration, 1, @InvoiceId, GETDATE(), @CreatedBy, l.CrDr, @Via, GETDATE(), l.SessionId
        FROM dbo.V3M_FIN_FeeHeadLedger l INNER JOIN @C c ON c.TransId = l.TransId
        ORDER BY l.TransId;

        IF @Net <> 0
        BEGIN
            DECLARE @Today DATE = GETDATE(), @R INT;
            EXEC dbo.V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @InvoiceNo, 'CHALLAN', @Narration, @Net, '', '', @Today, @CreatedBy, @R OUTPUT;
        END

        UPDATE dbo.V3M_FIN_DetInvoice SET IsValid = 1, UpdatedBy = @CreatedBy, UpdatedDate = GETDATE() WHERE InvoiceId = @InvoiceId;

        UPDATE dbo.V3M_FIN_MstInvoice
        SET Ch_Status = CASE WHEN @Due - @Con - @Recv - @WO <= 0 THEN 3 WHEN @Recv > 0 THEN 2 ELSE 1 END,
            -- IsActive = the student's latest invoice
            IsActive = CASE WHEN EXISTS (SELECT 1 FROM dbo.V3M_FIN_MstInvoice n WHERE n.GroupCode = @GroupCode AND n.BranchCode = @BranchCode
                                         AND n.StudentId = @StudentId AND n.IsActive = 1 AND n.InvoiceId > @InvoiceId) THEN 0 ELSE 1 END
        WHERE InvoiceId = @InvoiceId;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        INSERT INTO Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
        VALUES ('Finance', 'ReopenInvoice', 'V3M_FIN_UspReopenStudentChallan', ERROR_MESSAGE(), GETDATE());
        THROW;
    END CATCH
END
GO
CREATE OR ALTER PROC [dbo].[V3M_FIN_Usp_GenerateStudentInvoiceWithTemplat]
    @GroupCode     VARCHAR(20),
    @BranchCode    VARCHAR(20),
    @SessionId     BIGINT,
    @ClassCode     VARCHAR(50),
    @PeriodType    VARCHAR(20),
    @PeriodId      INT,
    @StudentId     BIGINT,
    @CreatedBy     VARCHAR(50),
    @InvoiceTypeId INT,
    @SocietyId     INT = 0,
    @FeeTemplateId INT = NULL        -- NULL = StudentJourney se, value = class default template
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @ErrorCode INT = 0,
            @BankId INT = 0, @AccountNo VARCHAR(50) = '',
            @FeeDueDate DATETIME, @AdmDate DATETIME,
            @BoardingPointId INT, @RouteId INT, @RouteDistance INT,
            @StudentFeeTemplate INT = 0, @JourneyTemplate INT = 0;

    BEGIN TRY
        BEGIN TRANSACTION;

        ------------------------------------------------------------------
        -- Bank details
        ------------------------------------------------------------------
        SELECT @BankId = BA.BankId, @AccountNo = BA.AccountNo
        FROM V3M_FIN_MstBank AS MB
        INNER JOIN V3M_FIN_MstBankAccount BA
                ON MB.BankId = BA.BankId
               AND MB.GroupCode COLLATE DATABASE_DEFAULT = BA.GroupCode COLLATE DATABASE_DEFAULT
        WHERE BA.IsValid = 1 AND BA.GroupCode = @GroupCode AND BA.BranchCode = @BranchCode
          AND BA.ForFee = 1 AND BA.SocietyId = @SocietyId;

        SELECT @FeeDueDate = FeeDueDate
        FROM V3M_FIN_Mst_FeeCollectionPeriodConfig
        WHERE PeriodId = @PeriodId;

        ------------------------------------------------------------------
        -- Transport (InvType 2, 3)
        ------------------------------------------------------------------
        IF @InvoiceTypeId IN (2, 3)
        BEGIN
            SELECT @BoardingPointId = TPT.BoardingPointId, @RouteId = TPT.RouteId, @RouteDistance = SM.RouteDistance
            FROM StudentMaster SM WITH (NOLOCK)
            INNER JOIN TPT_PassengersOnBoardingPoint TPT WITH (NOLOCK)
                    ON SM.StudentId = TPT.PassengerId AND SM.GroupCode = TPT.GroupCode AND SM.BranchCode = TPT.BranchCode
            WHERE SM.GroupCode = @GroupCode AND SM.BranchCode = @BranchCode
              AND SM.StudentId = @StudentId AND SM.IsTransportRequired = 1 AND SM.TransportAppliedFrom IS NOT NULL;
        END

        ------------------------------------------------------------------
        -- Admission date + template
        ------------------------------------------------------------------
        SELECT TOP 1 @AdmDate = CAST(sm.AdmissionDate AS DATE),
                     @JourneyTemplate = ISNULL(sj.FeeTemplateId, 0)
        FROM StudentMaster sm
        LEFT JOIN StudentJourney sj
               ON sj.GroupCode  COLLATE DATABASE_DEFAULT = sm.GroupCode  COLLATE DATABASE_DEFAULT
              AND sj.BranchCode COLLATE DATABASE_DEFAULT = sm.BranchCode COLLATE DATABASE_DEFAULT
              AND sj.SessionId = sm.SessionId AND sj.StudentId = sm.StudentId
        WHERE sm.GroupCode = @GroupCode AND sm.BranchCode = @BranchCode
          AND sm.StudentId = @StudentId AND sm.SessionId = @SessionId;

        SET @StudentFeeTemplate = CASE WHEN @FeeTemplateId IS NULL THEN @JourneyTemplate ELSE @FeeTemplateId END;

        IF CAST(@AdmDate AS DATE) > CAST(@FeeDueDate AS DATE)
            SET @FeeDueDate = @AdmDate;

        ------------------------------------------------------------------
        -- Temp table (ek baar; har student par TRUNCATE)
        ------------------------------------------------------------------
        CREATE TABLE #tblChallanDetails
        (
            FeeHeadId INT, HeadName VARCHAR(50), HeadAmount DECIMAL(18,2), ConcessionAmount DECIMAL(18,2),
            AllMonthsDisplay VARCHAR(100), AllMonths VARCHAR(50), TotalConcession DECIMAL(18,2),
            TotalAmount DECIMAL(18,2), DisplayOrder INT, HeadType VARCHAR(50), FeeType VARCHAR(50), NoMonth INT DEFAULT 0
        );

        DECLARE @InvoiceId BIGINT, @InvoiceNo VARCHAR(20), @ChallanTotal DECIMAL(18,2), @TotalConcession DECIMAL(18,2),
                @Narration VARCHAR(150), @TransDate DATETIME, @Result INT, @TmpChallanTotal DECIMAL(18,2), @PeriodName VARCHAR(50),
                @CH_FeeHeadId INT, @CH_HeadAmount DECIMAL(18,2), @AllMonths INT, @DisplayOrder INT, @ConcessionAmt DECIMAL(18,2),
                @DetInvoiceId BIGINT;

        DECLARE CUR_STUDENT CURSOR LOCAL FAST_FORWARD FOR
            SELECT StudentId FROM StudentMaster
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId
              AND ClassCode = @ClassCode AND PeriodType = @PeriodType AND IsValid = 1
              AND (StudentId = @StudentId OR @StudentId = 0);

        OPEN CUR_STUDENT;
        FETCH NEXT FROM CUR_STUDENT INTO @StudentId;

        DECLARE @FeeLock INT, @FeeLockName NVARCHAR(255);

        WHILE @@FETCH_STATUS = 0
        BEGIN
            -- one fee change per student at a time (released with the transaction)
            SET @FeeLockName = CONCAT(N'FEE|', @GroupCode, N'|', @BranchCode, N'|', @StudentId);
            EXEC @FeeLock = sp_getapplock @Resource = @FeeLockName, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
            IF @FeeLock < 0
                THROW 50024, 'Another fee entry is being saved for this student. Please try again.', 1;

            IF @StudentFeeTemplate = 0
            BEGIN
                SET @ErrorCode = -11;      -- Fee template mapped nahi
                INSERT INTO Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
                VALUES ('Finance', 'GenerateInvoice', 'Usp_GenerateStudentInvoiceWithTemplat',
                        'Fee Template Not Mapped - ' + CAST(@StudentId AS VARCHAR(20)), GETDATE());
            END
            ELSE IF NOT EXISTS (SELECT 1 FROM V3M_FIN_MstInvoice
                                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId
                                  AND StudentId = @StudentId AND PeriodId = @PeriodId
                                  -- With Transport (3) = all fee heads + transport, so it overlaps
                                  -- Without Transport (1) and Transport Only (2); 1 and 2 may exist together
                                  AND (InvType = @InvoiceTypeId
                                       OR (@InvoiceTypeId = 3 AND InvType IN (1, 2))
                                       OR (InvType = 3 AND @InvoiceTypeId IN (1, 2)))
                                  AND Ch_Status > 0)
            BEGIN
                TRUNCATE TABLE #tblChallanDetails;

                INSERT INTO #tblChallanDetails
                EXEC V3M_FIN_UspGetFeeDetailsForInvoiceWithTemplate
                     @GroupCode, @BranchCode, @SessionId, @ClassCode, @StudentId, @PeriodId, @InvoiceTypeId;

                SELECT @ChallanTotal    = ISNULL(SUM(TotalAmount), 0),
                       @TotalConcession = ISNULL(SUM(TotalConcession), 0)
                FROM #tblChallanDetails;

                -- Aage ke period ka invoice pehle se ho to skip
                IF NOT EXISTS (SELECT 1
                               FROM V3M_FIN_MstInvoice MC
                               INNER JOIN V3M_FIN_Mst_FeeCollectionPeriodConfig FCP ON MC.PeriodId = FCP.PeriodId
                               WHERE MC.Ch_Status > 0 AND MC.GroupCode = @GroupCode AND MC.BranchCode = @BranchCode
                                 AND MC.SessionId = @SessionId AND MC.StudentId = @StudentId
                                 AND MC.PeriodId >= @PeriodId AND FCP.PeriodType = @PeriodType
                                 AND MC.InvType = @InvoiceTypeId)
                BEGIN
                    EXEC UspGenerateID @GroupCode, @BranchCode, '', @SessionId, 'StudentChallan', @InvoiceNo OUTPUT;

                    SELECT @InvoiceId = ISNULL(MAX(InvoiceId), 0) + 1
                    FROM V3M_FIN_MstInvoice WITH (UPDLOCK, HOLDLOCK);

                    UPDATE V3M_FIN_MstInvoice SET IsActive = 0
                    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode
                      AND StudentId = @StudentId AND IsActive = 1;

                    INSERT INTO V3M_FIN_MstInvoice
                        (InvoiceId, GroupCode, BranchCode, SessionId, StudentId, ClassCode, InvoiceNo, PeriodId,
                         TotalAmount, TotalConcession, ReceivedAmount, IsActive, Ch_Status, BankId, AccountNo,
                         CretaedBy, CreatedDate, DueDate, FeeTemplateId, SocietyId, InvType, RouteId, BoardingPointId, DistanceId)
                    VALUES
                        (@InvoiceId, @GroupCode, @BranchCode, @SessionId, @StudentId, @ClassCode, @InvoiceNo, @PeriodId,
                         @ChallanTotal, @TotalConcession, 0, 1, 1, @BankId, @AccountNo,
                         @CreatedBy, GETDATE(), @FeeDueDate, @StudentFeeTemplate, @SocietyId, @InvoiceTypeId,
                         @RouteId, @BoardingPointId, @RouteDistance);

                    -- Student ledger
                    SELECT @PeriodName = PeriodName + CAST(YEAR(GETDATE()) AS VARCHAR(4))
                    FROM V3M_FIN_Mst_FeeCollectionPeriodConfig WHERE PeriodId = @PeriodId;

                    SET @Narration = 'Challan for ' + @PeriodName + '/dated:' + CONVERT(VARCHAR(10), GETDATE(), 103);
                    SET @TransDate = GETDATE();
                    SET @TmpChallanTotal = @ChallanTotal - @TotalConcession;

                    EXEC V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @InvoiceNo,
                         'CHALLAN', @Narration, @TmpChallanTotal, '', '', @TransDate, @CreatedBy, @Result OUTPUT;

                    -- Fee head lines
                    DECLARE CURR_CHALLAN CURSOR LOCAL FAST_FORWARD FOR
                        SELECT FeeHeadId, HeadAmount, AllMonths, DisplayOrder, TotalConcession FROM #tblChallanDetails;

                    OPEN CURR_CHALLAN;
                    FETCH NEXT FROM CURR_CHALLAN INTO @CH_FeeHeadId, @CH_HeadAmount, @AllMonths, @DisplayOrder, @ConcessionAmt;

                    WHILE @@FETCH_STATUS = 0
                    BEGIN
                        SELECT @DetInvoiceId = ISNULL(MAX(DetInvoiceId), 0) + 1
                        FROM V3M_FIN_DetInvoice WITH (UPDLOCK, HOLDLOCK);

                        INSERT INTO V3M_FIN_DetInvoice
                            (DetInvoiceId, InvoiceId, FeeHeadId, DisplayOrder, MonthNo, Amount, Concession,
                             ReceivedAmt, Adjusted, WaiveOff, IsValid, [Status], ReceivedDate)
                        VALUES
                            (@DetInvoiceId, @InvoiceId, @CH_FeeHeadId, @DisplayOrder, @AllMonths, @CH_HeadAmount, @ConcessionAmt,
                             0, 0, 0, 1,
                             CASE WHEN @CH_HeadAmount = @ConcessionAmt THEN 3 ELSE 1 END,
                             CASE WHEN @CH_HeadAmount = @ConcessionAmt THEN GETDATE() END);

                        INSERT INTO V3M_FIN_FeeHeadLedger
                            (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount,
                             RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, CrDr,
                             EnteredVia, SessionId, CreatedDate)
                        VALUES
                            (@GroupCode, @BranchCode, @SessionId, @CH_FeeHeadId, @AllMonths, MONTH(GETDATE()), @SessionId, @CH_HeadAmount,
                             'STUDENT', @StudentId, 'DUE', @PeriodName, 1, @InvoiceId, GETDATE(), @CreatedBy, 'DR',
                             'Pro_Usp_GenerateStudentInvoiceWithTemplat', @SessionId, GETDATE());

                        IF @ConcessionAmt > 0
                            INSERT INTO V3M_FIN_FeeHeadLedger
                                (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount,
                                 RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, CrDr,
                                 EnteredVia, SessionId, CreatedDate)
                            VALUES
                                (@GroupCode, @BranchCode, @SessionId, @CH_FeeHeadId, @AllMonths, MONTH(GETDATE()), @SessionId, -@ConcessionAmt,
                                 'STUDENT', @StudentId, 'CON', @PeriodName, 1, @InvoiceId, GETDATE(), @CreatedBy, 'DR',
                                 'Pro_Usp_GenerateStudentInvoiceWithTemplat', @SessionId, GETDATE());

                        FETCH NEXT FROM CURR_CHALLAN INTO @CH_FeeHeadId, @CH_HeadAmount, @AllMonths, @DisplayOrder, @ConcessionAmt;
                    END

                    CLOSE CURR_CHALLAN;
                    DEALLOCATE CURR_CHALLAN;
                END
            END

            FETCH NEXT FROM CUR_STUDENT INTO @StudentId;
        END

        CLOSE CUR_STUDENT;
        DEALLOCATE CUR_STUDENT;

        DROP TABLE #tblChallanDetails;

        EXEC Usp_UpdateStudentKeyValues @GroupCode, @BranchCode, @SessionId, 'StudentChallan';

        COMMIT TRANSACTION;
        RETURN @ErrorCode;          -- 0 = success, -11 = template mapped nahi
    END TRY
    BEGIN CATCH
       DECLARE @ErrorMessage NVARCHAR(MAX); DECLARE @ErrorNumber INT; DECLARE @ErrorLine INT; DECLARE @ErrorProcedure NVARCHAR(256);
       SELECT @ErrorMessage = ERROR_MESSAGE(), @ErrorNumber = ERROR_NUMBER(), @ErrorLine = ERROR_LINE(), @ErrorProcedure = ERROR_PROCEDURE();

        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        INSERT INTO Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
       VALUES ( 'Finance', 'GenerateInvoice', 'Usp_GenerateStudentInvoiceWithTemplat', CONCAT( 'Error: ', @ErrorMessage, ' | Error Number: ', @ErrorNumber, ' | Line: ', @ErrorLine, ' | Procedure: ', ISNULL(@ErrorProcedure, '') ), GETDATE() );

        -- tell the caller (API) as before; RAISERROR lets a class-wise run go on with the next student
        RAISERROR('Invoice could not be generated for one or more students.', 16, 1);
        RETURN -1;
    END CATCH
END
GO
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspPlaceReceiptShortage;
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspReverseReceiptPosting;
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspTakeBackReceived;
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspReverseAdjustmentPart;
DROP FUNCTION IF EXISTS dbo.V3M_FIN_FnReceivedDues;
DROP FUNCTION IF EXISTS dbo.V3M_FIN_FnReceiptLineState;
DROP TYPE IF EXISTS dbo.ReceiptReversePickType;
GO
SET NOEXEC OFF;
GO
