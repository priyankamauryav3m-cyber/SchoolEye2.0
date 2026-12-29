/*
    Receipt cancel takes everything back by itself - helper objects (run before 02)
      V3M_FIN_FnReversibleAdjustments      dues cleared from the student advance (ADJ rows, no receipt) that can still be reversed
      V3M_FIN_FnCanReopenInvoice           one row when V3M_FIN_UspReopenStudentChallan will accept the cancelled invoice, else no row
      V3M_FIN_UspRemoveLateFeeInvoices     deletes the automatic late fee invoice (MstInvoice + DetInvoice) of the given invoices
      V3M_FIN_UspCheckReceiptCancel        (changed) can this receipt be cancelled? called before the approval / OTP and by the cancel SP
                                           before: 50029 "reopen the invoice first" for every receipt with a cancelled invoice
                                           now   : only for an edit; a cancel is refused only when the advance cannot be brought back
    Callers : 02_FeeAutoReverse_CancelProcedures.sql, StudentFeeReceiptService.CheckReceiptCancel (same parameters, API not changed)
    Rollback: FeeAutoReverse_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- same rules as REVERSAL of V3M_FIN_UspPostAdvanceTransaction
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
-- same checks as V3M_FIN_UspReopenStudentChallan (50031 - 50035), so an automatic reopen never stops the receipt cancel
CREATE OR ALTER FUNCTION dbo.V3M_FIN_FnCanReopenInvoice (@InvoiceId BIGINT)
RETURNS TABLE
AS
RETURN
(
    SELECT m.InvoiceId
    FROM dbo.V3M_FIN_MstInvoice m
    CROSS APPLY (SELECT COUNT(*) AS Cnt,
                        -ISNULL(SUM(CASE WHEN l.TransType = 'DUE'  THEN l.Amount END), 0) AS Due,
                         ISNULL(SUM(CASE WHEN l.TransType = 'CON'  THEN l.Amount END), 0) AS Con,
                         ISNULL(SUM(CASE WHEN l.TransType = 'RECV' THEN l.Amount END), 0) AS Recv,
                         ISNULL(SUM(CASE WHEN l.TransType = 'WO'   THEN l.Amount END), 0) AS WO,
                        -ISNULL(SUM(CASE WHEN l.TransType = 'SB'   THEN l.Amount END), 0) AS SB
                 FROM dbo.V3M_FIN_FeeHeadLedger l
                 WHERE l.InvoiceId = m.InvoiceId AND l.EnteredVia = 'Pro_Usp_CancelGeneratedStudentChallan' AND l.IsValid = 1
                   AND l.TransId > ISNULL((SELECT MAX(o.TransId) FROM dbo.V3M_FIN_FeeHeadLedger o
                                           WHERE o.InvoiceId = m.InvoiceId AND o.EnteredVia = 'V3M_FIN_UspReopenStudentChallan'), 0)) c
    CROSS APPLY (SELECT ISNULL(SUM(Amount), 0) A, ISNULL(SUM(Concession), 0) C, ISNULL(SUM(ReceivedAmt), 0) R, ISNULL(SUM(WaiveOff), 0) W
                 FROM dbo.V3M_FIN_DetInvoice WHERE InvoiceId = m.InvoiceId) d
    WHERE m.InvoiceId = @InvoiceId AND m.Ch_Status = 0
      AND c.Cnt > 0 AND c.SB = c.Recv AND d.A = c.Due AND d.C = c.Con AND d.R = c.Recv AND d.W = c.WO
      -- a new invoice of the same period is there: opening the old one would make the due twice
      AND NOT (m.InvType IN ('1', '2', '3') AND EXISTS (
            SELECT 1 FROM dbo.V3M_FIN_MstInvoice n
            WHERE n.GroupCode = m.GroupCode AND n.BranchCode = m.BranchCode AND n.SessionId = m.SessionId AND n.StudentId = m.StudentId
              AND n.PeriodId = m.PeriodId AND n.InvoiceId <> m.InvoiceId AND n.Ch_Status > 0
              AND (n.InvType = m.InvType OR (m.InvType = '3' AND n.InvType IN ('1', '2')) OR (n.InvType = '3' AND m.InvType IN ('1', '2')))))
      -- amount of another receipt on it goes back from the advance to the invoice
      AND (c.Recv <= 0 OR c.Recv <= ISNULL((SELECT SUM(-b.Balance) FROM dbo.V3M_Fin_StudentBalance b
            WHERE b.GroupCode = m.GroupCode AND b.BranchCode = m.BranchCode AND b.SessionId = m.SessionId AND b.StudentId = m.StudentId AND b.IsValid = 1), 0))
      AND (c.WO <= 0 OR (SELECT COUNT(*) FROM dbo.V3M_Fin_StudentWaiveOff w
            WHERE w.GroupCode = m.GroupCode AND w.BranchCode = m.BranchCode AND w.SessionId = CAST(m.SessionId AS VARCHAR(50))
              AND w.StudentId = CAST(m.StudentId AS VARCHAR(50)) AND w.IsValid = 1 AND -(w.WaiveOffAmount + w.AdjustedAmount) >= c.WO) = 1)
);
GO
/*
    Late fee invoice = PeriodId 0, Narration 'Late Fee|<InvoiceId>|<InvoiceId>|' (V3M_FIN_InsertLateFeeForReceipt).
    @InvoiceIds : fee invoices whose late fee goes, or late fee invoices themselves (comma separated)
    @KeepIfReceipt = 1 : a late fee that is still paid by a valid receipt stays (its money is really received)
    Amount still received on it comes back as student advance. The ledger is never deleted: opposite rows are added.
    After the delete V3M_FIN_CalculateLateFee counts the late fee again, and the next fee collection makes a new late fee invoice.
    Must run inside the caller's transaction and student lock.
*/
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspRemoveLateFeeInvoices
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @StudentId BIGINT,
    @InvoiceIds VARCHAR(MAX), @KeepIfReceipt BIT, @CreatedBy VARCHAR(50), @Reason VARCHAR(120)
AS
BEGIN
    SET NOCOUNT ON;
    IF @@TRANCOUNT = 0
        THROW 50029, 'Late fee invoice can be removed only together with an invoice or receipt cancellation.', 1;

    DECLARE @Ids TABLE (InvoiceId BIGINT PRIMARY KEY);
    INSERT INTO @Ids (InvoiceId)
    SELECT DISTINCT TRY_CAST(s.value AS BIGINT) FROM STRING_SPLIT(ISNULL(@InvoiceIds, ''), ',') s WHERE TRY_CAST(s.value AS BIGINT) > 0;

    DECLARE @LF TABLE (InvoiceId BIGINT PRIMARY KEY, InvoiceNo VARCHAR(50), Net DECIMAL(18,2), Received DECIMAL(18,2), Narration VARCHAR(500));
    INSERT INTO @LF (InvoiceId, InvoiceNo, Net, Received, Narration)
    SELECT m.InvoiceId, m.InvoiceNo, ISNULL(m.TotalAmount, 0) - ISNULL(m.TotalConcession, 0), ISNULL(m.ReceivedAmount, 0), m.Narration
    FROM dbo.V3M_FIN_MstInvoice m
    WHERE m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode AND m.SessionId = @SessionId AND m.StudentId = @StudentId
      AND m.PeriodId = 0 AND m.Ch_Status > 0 AND m.Narration LIKE 'Late Fee|%'
      AND EXISTS (SELECT 1 FROM @Ids i WHERE i.InvoiceId = m.InvoiceId OR m.Narration LIKE '%|' + CAST(i.InvoiceId AS VARCHAR(20)) + '|%')
      AND (@KeepIfReceipt = 0 OR NOT EXISTS (
            SELECT 1 FROM dbo.V3M_FIN_StudentReceiptDetail rd
            INNER JOIN dbo.V3M_FIN_StudentReceiptMaster rm ON rm.ReceiptId = rd.ReceiptId AND rm.Valid = 1
            WHERE rd.InvoiceId = m.InvoiceId AND rd.Valid = 1 AND rd.PaidAmount > 0));

    DECLARE @Id BIGINT, @No VARCHAR(50), @Net DECIMAL(18,2), @Received DECIMAL(18,2), @OldNarration VARCHAR(500),
            @Narration VARCHAR(250), @Neg DECIMAL(18,2), @Today DATE = GETDATE(), @R INT;

    WHILE EXISTS (SELECT 1 FROM @LF)
    BEGIN
        SELECT TOP 1 @Id = InvoiceId, @No = InvoiceNo, @Net = Net, @Received = Received, @OldNarration = Narration FROM @LF ORDER BY InvoiceId;
        SET @Narration = LEFT(CONCAT('Late fee invoice removed No:', @No, ' - ', @Reason), 250);

        -- whatever is still open in the ledger for this invoice gets one opposite row, so its total is zero.
        -- late fee that came in a receipt is taken back as RECV (reports: from receipt, not from advance)
        INSERT INTO dbo.V3M_FIN_FeeHeadLedger
            (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType,
             Narration, IsValid, InvoiceId, TransDate, TransBy, CrDr, EnteredVia, CreatedDate, SessionId)
        SELECT @GroupCode, @BranchCode, @SessionId, l.HeadId, l.MonthNoFor, MONTH(GETDATE()), @SessionId, -SUM(l.Amount), 'STUDENT', @StudentId,
               CASE WHEN l.TransType = 'LF' AND l.CrDr = 'CR' AND MAX(ISNULL(l.ReceiptId, 0)) > 0 THEN 'RECV' ELSE l.TransType END,
               @Narration, 1, @Id, GETDATE(), @CreatedBy, l.CrDr, 'Pro_Usp_CancelGeneratedStudentChallan', GETDATE(), @SessionId
        FROM dbo.V3M_FIN_FeeHeadLedger l
        WHERE l.InvoiceId = @Id AND l.IsValid = 1 AND l.TransType <> 'SB'
        GROUP BY l.HeadId, l.MonthNoFor, l.TransType, l.CrDr
        HAVING SUM(l.Amount) <> 0;

        IF @Received > 0
        BEGIN
            INSERT INTO dbo.V3M_FIN_FeeHeadLedger
                (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType,
                 Narration, IsValid, InvoiceId, TransDate, TransBy, CrDr, EnteredVia, CreatedDate, SessionId)
            VALUES (@GroupCode, @BranchCode, @SessionId, 0, MONTH(GETDATE()), MONTH(GETDATE()), @SessionId, -@Received, 'STUDENT', @StudentId, 'SB',
                    @Narration, 1, @Id, GETDATE(), @CreatedBy, 'CR', 'Pro_Usp_CancelGeneratedStudentChallan', GETDATE(), @SessionId);

            UPDATE dbo.V3M_Fin_StudentBalance SET Balance = ISNULL(Balance, 0) - @Received
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId AND IsValid = 1;
            IF @@ROWCOUNT = 0
                INSERT INTO dbo.V3M_Fin_StudentBalance (GroupCode, BranchCode, StudentId, Balance, CreatedDate, CreatedBy, SessionId, IsValid)
                VALUES (@GroupCode, @BranchCode, @StudentId, -@Received, GETDATE(), @CreatedBy, @SessionId, 1);
        END

        -- student ledger: the late fee charge is taken back
        IF @Net <> 0
        BEGIN
            SET @Neg = -@Net;
            EXEC dbo.V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @No, 'Late Fee', @Narration, @Neg, '', '', @Today, @CreatedBy, @R OUTPUT;
        END

        DELETE FROM dbo.V3M_FIN_DetInvoice WHERE InvoiceId = @Id;
        DELETE FROM dbo.V3M_FIN_MstInvoice WHERE InvoiceId = @Id;

        -- the deleted invoice stays readable in the audit log
        IF OBJECT_ID('dbo.Usp_SaveTransactionLog', 'P') IS NOT NULL AND TYPE_ID('dbo.ColumnChangeType') IS NOT NULL
        BEGIN
            DECLARE @Changes dbo.ColumnChangeType;
            DELETE FROM @Changes;
            INSERT INTO @Changes (ColumnName, OldValue, NewValue)
            VALUES ('InvoiceId', CAST(@Id AS NVARCHAR(20)), NULL), ('TotalAmount', CAST(@Net AS NVARCHAR(20)), NULL),
                   ('ReceivedAmount', CAST(@Received AS NVARCHAR(20)), NULL), ('Narration', @OldNarration, NULL), ('Reason', NULL, @Reason);
            EXEC dbo.Usp_SaveTransactionLog @ReferenceKey = 'V3M_FIN_MstInvoice', @ReferenceId = @No, @TableName = 'V3M_FIN_MstInvoice',
                 @OperationType = 'DELETE', @TransBy = @CreatedBy, @IP = NULL, @Changes = @Changes;
        END

        DELETE FROM @LF WHERE InvoiceId = @Id;
    END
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
