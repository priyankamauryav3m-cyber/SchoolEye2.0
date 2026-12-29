/*
    10_EditReceipt_AnyReceipt_SameDate.sql - Fee reports: receipt edit the FeeMgt way (any receipt, period stays right)
    Problem : 1. Only the latest receipt of a student could be edited (EditStatus / @Result -2).
              2. An edit cancels the old receipt and issues the revised one on the receipt date, but the cancel wrote its
                 reversal rows on the day of the edit. So the old receipt's period showed the old and the revised receipt
                 (received twice) and the edit day's period showed the old receipt taken back: opening / closing of those
                 periods were wrong in the Fee Position Report until both periods were added together.
    Change  : 1. V3M_FIN_GetStudentReceiptForEdit and V3M_FIN_EditStudentReceipt: the -2 check is removed. Nothing else.
                 V3M_FIN_CancelStudentReceipt already takes back only this receipt's own effect (not "= PreviousBalance"),
                 so later receipts and the student advance they made are not touched.
              2. V3M_FIN_CancelStudentReceipt: for an edit (@CancelType = 2) every reversal row is dated on the row it
                 reverses (and the removed fee head advance on the receipt date); CreatedDate = now, so the Fee Audit Trail
                 still shows the edit on the day it was done. A real cancellation (@CancelType = 1) is dated today as before.
              No table and no fee data is changed. Old edits keep their rows.
    Order   : after FeePhase3/07_V3M_FIN_CancelStudentReceipt_CancelledInvoice.sql, ViewStudentReceipt/02_PayableAmount_NoDoubleLateFee.sql
              and FeeReports/08_V3M_FIN_EditStudentReceipt.sql (these are the versions this script starts from).
    Callers : StudentFeeReceiptService.CancelStudentReceipt / GetStudentReceiptForEdit / EditStudentReceipt, FeeApprovalService (RECEIPT_EDIT)
    Test    : 10_EditReceipt_AnyReceipt_SameDate_Verify.sql (read only) on the TEST database
    Rollback: 10_EditReceipt_AnyReceipt_SameDate_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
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

        -- 50029: an invoice of this receipt is cancelled, its amount is already student advance
        EXEC dbo.V3M_FIN_UspCheckReceiptCancel @ReceiptId, @GroupCode, @BranchCode;

        DECLARE @StudentId BIGINT, @SessionId BIGINT, @ReceiptNo VARCHAR(50), @PreviousBalance DECIMAL(18,2), @RcptDate DATETIME;
        SELECT @StudentId = StudentId, @SessionId = SessionId, @ReceiptNo = ReceiptNo, @PreviousBalance = PreviousBalance, @RcptDate = CreatedDate
        FROM dbo.V3M_FIN_StudentReceiptMaster
        WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode;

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
            mi.Ch_Status = CASE WHEN ISNULL(mi.ReceivedAmount, 0) - it.PaidSum > 0 THEN 2 ELSE 1 END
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
        -- (RECV of a removed fee head was already reversed by FIN_Usp_RemoveFeeHeadFromChallan)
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
          AND NOT (l.TransType = 'RECV' AND EXISTS (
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
        SET Balance = ISNULL(Balance, 0) - @ReceiptSBEffect + @RemovedPaid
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

SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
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

SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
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
