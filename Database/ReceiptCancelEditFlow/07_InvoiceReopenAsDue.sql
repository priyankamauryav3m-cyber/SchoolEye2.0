/*
    Reopen of a cancelled invoice = the invoice is DUE again (run after 02)
    V3M_FIN_UspReopenStudentChallan (from FeePhase3/02)
      before: the amount received before the cancellation was taken out of the student advance again; refused when that advance was used
      now   : received amount 0, full amount due. The money stays in the advance, wherever it is used now. No advance is needed.
              A late fee invoice cannot be reopened: the next fee collection calculates and makes it again.
      same  : refused when a new invoice of the same period is active, waive off, approval, ledger rows are never changed
      Its ledger narration starts with 'Reopen as due ': rows before it do not belong to the invoice any more
    V3M_FIN_FnReversibleAdjustments (FeeAutoReverse/01), V3M_FIN_UspPostAdvanceTransaction, V3M_FIN_UspGetStudentAdvanceAccount (FeePhase3/03)
      only change: an adjustment made before such a reopen cannot be reversed (its amount went back to the advance with the cancellation)
    Callers : StudentInvoiceService, StudentFeeService, FeeApprovalService, 02_Helpers.sql (parameters not changed)
    Rollback: ReceiptCancelEditFlow_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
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
                        AND r.TransType = 'DUE'
                        -- fee head removed, or invoice cancelled and reopened as due: this money is advance already
                        AND ((r.Amount < 0 AND r.EnteredVia LIKE '%RemoveFeeHead%')
                             OR (r.EnteredVia = 'V3M_FIN_UspReopenStudentChallan' AND r.Narration LIKE 'Reopen as due %')))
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
                                AND r.TransType = 'DUE'
                                -- or the invoice was cancelled and reopened as due after the adjustment
                                AND ((r.Amount < 0 AND r.EnteredVia LIKE '%RemoveFeeHead%')
                                     OR (r.EnteredVia = 'V3M_FIN_UspReopenStudentChallan' AND r.Narration LIKE 'Reopen as due %')))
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
           t.VoucherNo AS ReversalNo, CAST(CASE WHEN t.AdvanceTransId IS NULL AND m.Ch_Status > 0
                     -- invoice cancelled and reopened as due after this adjustment: the amount is advance already
                     AND NOT EXISTS (SELECT 1 FROM dbo.V3M_FIN_FeeHeadLedger z WHERE z.InvoiceId = l.InvoiceId AND z.HeadId = l.HeadId AND z.MonthNoFor = l.MonthNoFor
                                     AND z.TransId > l.TransId AND z.TransType = 'DUE' AND z.EnteredVia = 'V3M_FIN_UspReopenStudentChallan' AND z.Narration LIKE 'Reopen as due %') THEN 1 ELSE 0 END AS BIT) AS CanReverse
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

        IF EXISTS (SELECT 1 FROM dbo.V3M_FIN_MstInvoice WHERE InvoiceId = @InvoiceId AND PeriodId = 0 AND Narration LIKE 'Late Fee|%')
            THROW 50031, 'A late fee invoice cannot be reopened. The late fee is calculated and made again when the fee is collected.', 1;

        -- same overlap rule as V3M_FIN_Usp_GenerateStudentInvoiceWithTemplat (1 without transport, 2 transport, 3 both)
        IF @InvType IN ('1', '2', '3') AND EXISTS (
            SELECT 1 FROM dbo.V3M_FIN_MstInvoice
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId
              AND PeriodId = @PeriodId AND InvoiceId <> @InvoiceId AND Ch_Status > 0
              AND (InvType = @InvType OR (@InvType = '3' AND InvType IN ('1', '2')) OR (InvType = '3' AND @InvType IN ('1', '2'))))
            THROW 50032, 'A new invoice of the same period is already generated for this student. Cancel it first.', 1;

        -- a fee head + month of this invoice was added to another active invoice (Edit Invoice -> Add Fee Head): it would be due twice
        DECLARE @OtherInvoice VARCHAR(20), @OtherHead VARCHAR(100), @Msg NVARCHAR(400);
        SELECT TOP 1 @OtherInvoice = o.InvoiceNo, @OtherHead = fh.FeeHeadName
        FROM dbo.V3M_FIN_DetInvoice d
        INNER JOIN dbo.V3M_FIN_DetInvoice od ON od.FeeHeadId = d.FeeHeadId AND od.MonthNo = d.MonthNo AND od.InvoiceId <> d.InvoiceId AND od.IsValid = 1
        INNER JOIN dbo.V3M_FIN_MstInvoice o ON o.InvoiceId = od.InvoiceId AND o.Ch_Status > 0 AND o.PeriodId <> 0
               AND o.GroupCode = @GroupCode AND o.BranchCode = @BranchCode AND o.SessionId = @SessionId AND o.StudentId = @StudentId
        LEFT JOIN dbo.V3M_FIN_MstFeeHead fh ON fh.FeeHeadId = d.FeeHeadId AND fh.GroupCode = @GroupCode AND fh.BranchCode = @BranchCode
        WHERE d.InvoiceId = @InvoiceId AND @PeriodId <> 0
        ORDER BY d.DetInvoiceId;
        IF @OtherInvoice IS NOT NULL
        BEGIN
            SET @Msg = CONCAT(N'Fee head ', @OtherHead, N' of this invoice is already in active invoice ', @OtherInvoice, N' for the same month. Remove it from that invoice first.');
            THROW 50032, @Msg, 1;
        END

        -- ledger rows of the last cancellation
        DECLARE @LastReopen BIGINT = ISNULL((SELECT MAX(TransId) FROM dbo.V3M_FIN_FeeHeadLedger WHERE InvoiceId = @InvoiceId AND EnteredVia = @Via), 0);
        DECLARE @C TABLE (TransId BIGINT PRIMARY KEY, TransType VARCHAR(20), Amount DECIMAL(18,2));
        INSERT INTO @C (TransId, TransType, Amount)
        SELECT TransId, TransType, Amount FROM dbo.V3M_FIN_FeeHeadLedger
        WHERE InvoiceId = @InvoiceId AND EnteredVia = @CancelVia AND TransId > @LastReopen AND IsValid = 1;

        DECLARE @Due DECIMAL(18,2), @Con DECIMAL(18,2), @WO DECIMAL(18,2);
        SELECT @Due  = -ISNULL(SUM(CASE WHEN TransType = 'DUE'  THEN Amount END), 0),
               @Con  =  ISNULL(SUM(CASE WHEN TransType = 'CON'  THEN Amount END), 0),
               @WO   =  ISNULL(SUM(CASE WHEN TransType = 'WO'   THEN Amount END), 0)
        FROM @C;

        -- the lines must still be what was cancelled. The received amount is not looked at: it is student advance now
        IF NOT EXISTS (SELECT 1 FROM @C) OR EXISTS (
            SELECT 1 FROM (SELECT ISNULL(SUM(Amount), 0) A, ISNULL(SUM(Concession), 0) C, ISNULL(SUM(WaiveOff), 0) W
                           FROM dbo.V3M_FIN_DetInvoice WHERE InvoiceId = @InvoiceId) d
            WHERE d.A <> @Due OR d.C <> @Con OR d.W <> @WO)
            THROW 50033, 'The fee heads of this invoice were changed after its cancellation, so it cannot be reopened. Please generate a new invoice.', 1;

        IF @WO > 0
        BEGIN
            UPDATE dbo.V3M_Fin_StudentWaiveOff SET AdjustedAmount = AdjustedAmount + @WO
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = CAST(@SessionId AS VARCHAR(50))
              AND StudentId = CAST(@StudentId AS VARCHAR(50)) AND IsValid = 1 AND -(WaiveOffAmount + AdjustedAmount) >= @WO;
            IF @@ROWCOUNT <> 1
                THROW 50035, 'The waive off of this invoice is already used on another invoice, so it cannot be reopened.', 1;
        END

        DECLARE @Narration VARCHAR(250) = LEFT(CONCAT('Reopen as due of Invoice No:', @InvoiceNo, ' - ', @Reason), 250);

        -- only the due (and its concession / waive off) comes back. RECV and SB of the cancellation stay: the money stays advance
        INSERT INTO dbo.V3M_FIN_FeeHeadLedger
            (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration,
             IsValid, InvoiceId, TransDate, TransBy, CrDr, EnteredVia, CreatedDate, SessionId)
        SELECT l.GroupCode, l.BranchCode, l.CurrentSession, l.HeadId, l.MonthNoFor, MONTH(GETDATE()), l.SessionFor, -l.Amount, l.RefType, l.RefId,
               l.TransType, @Narration, 1, @InvoiceId, GETDATE(), @CreatedBy, l.CrDr, @Via, GETDATE(), l.SessionId
        FROM dbo.V3M_FIN_FeeHeadLedger l INNER JOIN @C c ON c.TransId = l.TransId
        WHERE l.TransType IN ('DUE', 'CON', 'WO')
        ORDER BY l.TransId;

        IF @Net <> 0
        BEGIN
            DECLARE @Today DATE = GETDATE(), @R INT;
            EXEC dbo.V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @InvoiceNo, 'CHALLAN', @Narration, @Net, '', '', @Today, @CreatedBy, @R OUTPUT;
        END

        UPDATE dbo.V3M_FIN_DetInvoice
        SET IsValid = 1, ReceivedAmt = 0, ReceivedDate = NULL,
            Status = CASE WHEN ISNULL(Amount, 0) - ISNULL(Concession, 0) - ISNULL(WaiveOff, 0) <= 0 THEN 3 ELSE 1 END,
            UpdatedBy = @CreatedBy, UpdatedDate = GETDATE()
        WHERE InvoiceId = @InvoiceId;

        UPDATE dbo.V3M_FIN_MstInvoice
        SET ReceivedAmount = 0, Ch_Status = CASE WHEN @Due - @Con - @WO <= 0 THEN 3 ELSE 1 END,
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
