/*
    Receipt Cancel / Edit flow - cancel (run after 02)
    V3M_FIN_CancelStudentReceipt (from FeeAutoReverse/02)
      - follows the flow of 02_Helpers.sql: invoice -> same fee head + month -> same fee head -> advance -> dues selected by the user
      - a cancelled invoice of the receipt is NOT reopened by itself any more. Reopened on the invoice screen, it is due
      - @Result = -10 : nothing is left to take the amount from. Nothing is saved, the OTP is not used up. @ShortAmount = the amount,
                        and one result set = dues with received money for the adjustment screen. Call again with @Picks
      - @PreviewOnly = 1 : same checks, nothing is saved, OTP is not checked
      - the refund OTP check, settlement, journal, audit log are not changed
    V3M_FIN_UspCheckReceiptCancel : now a preview of the cancel (before the OTP / approval). It stops only what can never be cancelled.
    Callers : StudentFeeReceiptService.CancelStudentReceipt / CheckReceiptCancel, FeeApprovalService. (Edit does not use it any more)
              Old callers work as before: the new parameters are optional.
    Rollback: ReceiptCancelEditFlow_Rollback.sql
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
    @CancelType     TINYINT = 1,   -- 1 = Cancelled
    @Result         INT OUTPUT,
    @SettleMode     TINYINT = 0,   -- 0 = none, 1 = keep as student advance, 2 = refund to parent
    @RefundOtpHash  VARCHAR(64) = NULL,   -- SHA-256 of ReceiptId:OTP, required for @SettleMode = 2
    @Picks          dbo.ReceiptReversePickType READONLY,
    @ShortAmount    DECIMAL(18,2) = 0 OUTPUT,
    @PreviewOnly    BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @Result = 0, @ShortAmount = 0;

    ----------------------------------------------------------------------
    -- Refund: the parent's OTP (latest unused one of this receipt) must match.
    -- Checked before the transaction so a wrong attempt is counted (max 5).
    -- @Result -3 wrong OTP, -4 OTP not found / expired, -5 too many wrong attempts
    ----------------------------------------------------------------------
    DECLARE @RefundOtpId BIGINT;
    IF @SettleMode = 2 AND @PreviewOnly = 0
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

    DECLARE @OuterTran INT = @@TRANCOUNT;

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

        DECLARE @StudentId BIGINT, @SessionId BIGINT, @ReceiptNo VARCHAR(50), @ReceiptPaid DECIMAL(18,2), @ReceiptDate DATE;
        SELECT @StudentId = StudentId, @SessionId = SessionId, @ReceiptNo = ReceiptNo, @ReceiptPaid = ISNULL(PaidAmount, 0), @ReceiptDate = CAST(CreatedDate AS DATE)
        FROM dbo.V3M_FIN_StudentReceiptMaster
        WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode AND Valid = 1;

        IF @StudentId IS NULL
        BEGIN
            ROLLBACK TRANSACTION;
            SET @Result = -1;   -- receipt not found, or already cancelled
            RETURN -1;
        END

        DECLARE @OldBalance DECIMAL(18,2) = ISNULL((SELECT SUM(Balance) FROM dbo.V3M_Fin_StudentBalance
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1), 0);

        -- invoices of this receipt (their late fee invoices are found from them)
        DECLARE @InvoiceIds VARCHAR(MAX) = (SELECT STRING_AGG(CAST(x.InvoiceId AS VARCHAR(MAX)), ',')
            FROM (SELECT DISTINCT InvoiceId FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId)) x);

        ----------------------------------------------------------------------
        -- take back what the receipt has posted
        ----------------------------------------------------------------------
        CREATE TABLE #ReceiptNeed (FeeHeadId INT, MonthNo INT, Amount DECIMAL(18,2));
        DECLARE @Keep dbo.EditReceiptLineType, @OwnAdvance DECIMAL(18,2), @FromTransId BIGINT;
        EXEC dbo.V3M_FIN_UspReverseReceiptPosting @GroupCode, @BranchCode, @ReceiptId, @CancelledBy, 0, @Keep, @OwnAdvance OUTPUT, @FromTransId OUTPUT;

        ----------------------------------------------------------------------
        -- Settlement of the money received in this receipt (dues are already back on the invoices)
        ----------------------------------------------------------------------
        IF @SettleMode = 1 AND @ReceiptPaid > 0
        BEGIN
            -- 1. keep as advance: SB ledger row + student balance (negative = advance), adjusted in the next fee
            INSERT INTO dbo.V3M_FIN_FeeHeadLedger
                (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, ReceiptId, IsReceiptOnline, CrDr, EnteredVia, SessionId)
            VALUES (@GroupCode, @BranchCode, @SessionId, 0, MONTH(GETDATE()), MONTH(GETDATE()), @SessionId, -@ReceiptPaid, 'STUDENT', @StudentId, 'SB',
                    'Cancel Receipt ' + @ReceiptNo + ' - amount kept as student advance', 1, NULL, GETDATE(), @CancelledBy, @ReceiptId, 0, 'CR', 'Pro_V3M_FIN_CancelStudentReceipt', @SessionId);

            UPDATE dbo.V3M_Fin_StudentBalance
            SET Balance = ISNULL(Balance, 0) - @ReceiptPaid
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1;
            IF @@ROWCOUNT = 0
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
        -- receipt status
        ----------------------------------------------------------------------
        UPDATE dbo.V3M_FIN_StudentReceiptMaster
        SET Valid = 0,
            CancelBy = @CancelledBy,
            CancelDate = GETDATE(),
            CancelType = @CancelType,
            CancelSettlement = NULLIF(@SettleMode, 0),
            Remark = LEFT(ISNULL(Remark, '') + ' | Cancelled: ' + ISNULL(@CancelReason, ''), CASE WHEN COL_LENGTH('dbo.V3M_FIN_StudentReceiptMaster', 'Remark') > 0
                          THEN COL_LENGTH('dbo.V3M_FIN_StudentReceiptMaster', 'Remark') ELSE 4000 END)
        WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode;

        UPDATE dbo.V3M_FIN_StudentReceiptDetail SET Valid = 0 WHERE ReceiptId = @ReceiptId;

        ----------------------------------------------------------------------
        -- late fee invoice of these invoices is deleted (the next fee collection makes it again; it stays when another valid receipt
        -- paid it), then the money that became advance is taken back step by step
        ----------------------------------------------------------------------
        DECLARE @AutoReason VARCHAR(120) = LEFT('Receipt ' + @ReceiptNo + ' cancelled', 120),
                @AllowedBalance DECIMAL(18,2) = CASE WHEN @OldBalance > 0 THEN @OldBalance ELSE 0 END,
                @MoneyGoesOut BIT = CASE WHEN @SettleMode = 1 THEN 0 ELSE 1 END;
        EXEC dbo.V3M_FIN_UspRemoveLateFeeInvoices @GroupCode, @BranchCode, @SessionId, @StudentId, @InvoiceIds, 1, @CancelledBy, @AutoReason;
        EXEC dbo.V3M_FIN_UspPlaceReceiptShortage @GroupCode, @BranchCode, @SessionId, @StudentId, @ReceiptId, @AllowedBalance, @OwnAdvance, @FromTransId,
             @MoneyGoesOut, @CancelledBy, @AutoReason, @Picks, @ShortAmount OUTPUT;

        IF @ShortAmount > 0
        BEGIN
            -- as it is after the steps above: only what can still be selected
            DECLARE @Dues TABLE (DetInvoiceId BIGINT, InvoiceId BIGINT, InvoiceNo VARCHAR(50), FeeHeadId INT, MonthNo INT, Amount DECIMAL(18,2),
                                 Concession DECIMAL(18,2), WaiveOff DECIMAL(18,2), ReceivedAmt DECIMAL(18,2), Payable DECIMAL(18,2));
            INSERT INTO @Dues SELECT DetInvoiceId, InvoiceId, InvoiceNo, FeeHeadId, MonthNo, Amount, Concession, WaiveOff, ReceivedAmt, Payable
            FROM dbo.V3M_FIN_FnReceivedDues(@GroupCode, @BranchCode, @SessionId, @StudentId);

            IF @OuterTran > 0 OR ISNULL((SELECT SUM(ReceivedAmt) FROM @Dues), 0) < @ShortAmount
            BEGIN
                DECLARE @Msg NVARCHAR(400) = CONCAT(N'Amount ', @ShortAmount, N' of this receipt became student advance and is already used, transferred or refunded, ',
                    N'and the student has no other received dues to take it from. This receipt cannot be cancelled.');
                THROW 50029, @Msg, 1;
            END

            ROLLBACK TRANSACTION;
            SET @Result = -10;
            SELECT x.DetInvoiceId, x.InvoiceId, x.InvoiceNo, x.FeeHeadId, ISNULL(h.FeeHeadName, 'Fee') AS FeeHeadName, x.MonthNo, ISNULL(LEFT(md.[MonthName], 3), '') AS MonthDisplay,
                   x.Amount, x.Concession, x.WaiveOff, x.ReceivedAmt, x.Payable
            FROM @Dues x
            LEFT JOIN dbo.V3M_FIN_MstFeeHead h ON h.FeeHeadId = x.FeeHeadId AND h.GroupCode = @GroupCode AND h.BranchCode = @BranchCode
            LEFT JOIN dbo.V3M_FIN_Mst_MonthDisplayOrder md ON md.MonthNo = x.MonthNo AND md.GroupCode = @GroupCode AND md.BranchCode = @BranchCode
            ORDER BY ISNULL(md.DisplayOrder, x.MonthNo), ISNULL(h.DisplayOrder, 0), x.DetInvoiceId;
            RETURN -10;
        END

        IF @PreviewOnly = 1
        BEGIN
            ROLLBACK TRANSACTION;
            SET @Result = 1;
            RETURN 0;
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

            EXEC dbo.Usp_SaveTransactionLog
                @ReferenceKey  = 'V3M_FIN_StudentReceiptMaster',
                @ReferenceId   = @ReceiptNo,
                @TableName     = 'V3M_FIN_StudentReceiptMaster',
                @OperationType = 'CANCEL',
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
/*
    Before the approval / OTP: can this receipt be cancelled at all? (50029 = no, the text is for the user)
    When dues have to be selected (-10) it is not stopped here; the cancel opens the adjustment screen after the OTP.
*/
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspCheckReceiptCancel
    @ReceiptId BIGINT, @GroupCode VARCHAR(10), @BranchCode VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @R INT, @Short DECIMAL(18,2), @NoPicks dbo.ReceiptReversePickType;
    EXEC dbo.V3M_FIN_CancelStudentReceipt @ReceiptId = @ReceiptId, @GroupCode = @GroupCode, @BranchCode = @BranchCode, @CancelledBy = 'CHECK',
         @CancelReason = 'Check', @CancelType = 1, @Result = @R OUTPUT, @SettleMode = 0, @Picks = @NoPicks, @ShortAmount = @Short OUTPUT, @PreviewOnly = 1;
END
GO
