/*
    Fee Phase 3 - student advance (V3M_Fin_StudentBalance, negative = advance)
      V3M_FIN_UspPostAdvanceTransaction   TRANSFER : advance to another student of the same branch and session
                                          REFUND   : advance paid back to the parent (no receipt is cancelled)
                                          REVERSAL : one ADJ row (dues cleared from advance) taken back: due opens again, advance comes back
      V3M_FIN_UspGetAdvanceAdjustment     one adjustment (invoice + amount), read before a reversal is sent
      V3M_FIN_UspGetStudentAdvanceAccount advance, adjustments, vouchers and open approval requests of one student

    Everything of one voucher is saved in one transaction, under the same student lock as fee collection.
    Errors 50024, 50036 - 50039 can be shown to the user.
    Caller  : StudentFeeService. Rollback: FeePhase3_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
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
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetAdvanceAdjustment
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @StudentId BIGINT, @TransId BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT TransId, InvoiceId, -Amount AS Amount FROM dbo.V3M_FIN_FeeHeadLedger
    WHERE TransId = @TransId AND GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = CAST(@SessionId AS VARCHAR(20))
      AND RefId = CAST(@StudentId AS VARCHAR(50)) AND TransType = 'ADJ' AND Amount < 0 AND IsValid = 1 AND ISNULL(ReceiptId, 0) = 0;
END
GO
-- result sets: student + advance, adjustments from advance, vouchers, open approval requests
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
