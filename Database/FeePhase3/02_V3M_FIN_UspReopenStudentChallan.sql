/*
    V3M_FIN_UspReopenStudentChallan - Fee Phase 3
    Takes back the last cancellation of an invoice (Usp_CancelGeneratedStudentChallan): the invoice comes back exactly as it was.
      - amount already received on it had become student advance, so the same amount is taken out of the advance again
        (the receipts stay linked to the invoice, a later receipt cancel / edit works as before)
      - every fee head ledger row of the cancellation gets one opposite row, and the student ledger gets the invoice amount back
    Refused when: the advance is already used, a new invoice of the same period exists, or the invoice lines do not
    match the cancellation any more (e.g. its receipt was cancelled afterwards).

    Errors 50024, 50030 - 50035 can be shown to the user.
    Caller  : StudentInvoiceService.ReopenStudentChallan
    Rollback: FeePhase3_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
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
