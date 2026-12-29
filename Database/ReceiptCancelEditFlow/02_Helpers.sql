/*
    Receipt Cancel / Edit flow - helpers (run after 01)
    Flow of every fee head + month of the receipt (Receipt Cancel_Edit Flowchart):
      A. its invoice is active                     -> reversed from that invoice                       (V3M_FIN_UspReverseReceiptPosting)
      B. its invoice is cancelled / head removed   -> the money is student advance now, or was adjusted to another invoice:
           1. active invoice, same fee head + month -> that adjustment is taken back, the invoice is due again
           2. active invoice, same fee head         -> same
              (adjusted without a receipt, or by a later receipt that used the advance)
           3. student advance                       -> taken from the advance
           4. nothing left                          -> the user selects the dues on the adjustment screen (@Picks)
                                                                                                         (V3M_FIN_UspPlaceReceiptShortage)
    Every step takes the smaller of "available" and "still needed", the rest goes to the next step.
    A cancelled invoice (Ch_Status 0, its lines IsValid 0) is never changed: ReceivedAmt / ReceivedAmount / Status stay as they were when it
    was cancelled. What was already given back of it is in the fee head ledger.
    A cancelled invoice is NOT reopened here. Reopened on the invoice screen, it is due again
    (07_InvoiceReopenAsDue.sql: nothing is received on it any more).
    Ledger rows are never changed or deleted: opposite rows are added.

    Objects : V3M_FIN_FnReceiptLineState, V3M_FIN_FnReceivedDues, V3M_FIN_UspReverseAdjustmentPart, V3M_FIN_UspTakeBackReceived,
              V3M_FIN_UspReverseReceiptPosting, V3M_FIN_UspPlaceReceiptShortage
    Callers : V3M_FIN_CancelStudentReceipt (03), V3M_FIN_EditStudentReceipt (04). All need the caller's transaction and student lock.
    Needs   : FeeAutoReverse/01 (V3M_FIN_FnReversibleAdjustments, V3M_FIN_UspRemoveLateFeeInvoices), FeePhase3/03
    Rollback: ReceiptCancelEditFlow_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/*
    Lines of one receipt and where their money is now
      LineKey   = DetInvoiceId, or -Sid of the receipt line when the invoice line does not exist any more
      LineState = A invoice active, C invoice cancelled, R fee head removed / late fee invoice deleted
      Available = still received on the invoice line; cancelled invoice: what of its received amount is not given back yet (ledger, because
                  the invoice itself is not changed). PaidAmount - Available was taken back earlier (adjustment screen), or became
                  advance when the invoice was cancelled and then reopened as due (07): only what this receipt paid after that counts
*/
CREATE OR ALTER FUNCTION dbo.V3M_FIN_FnReceiptLineState (@ReceiptId BIGINT)
RETURNS TABLE
AS
RETURN
(
    SELECT ISNULL(l.DetInvoiceId, -CAST(l.Sid AS BIGINT)) AS LineKey, CAST(l.Sid AS BIGINT) AS Sid, l.DetInvoiceId, l.InvoiceId, l.FeeHeadId,
           CAST(l.MonthNo AS INT) AS MonthNo, l.PaidAmount,
           CASE WHEN l.DetInvoiceId IS NULL THEN 'R' WHEN m.Ch_Status = 0 THEN 'C' ELSE 'A' END AS LineState,
           CAST(CASE WHEN l.DetInvoiceId IS NULL OR ISNULL(d.ReceivedAmt, 0) <= 0 THEN 0
                     ELSE (SELECT MIN(v.Amount) FROM (VALUES (d.ReceivedAmt), (l.PaidAmount), (ISNULL(p.Amount, l.PaidAmount)),
                                                         (CASE WHEN g.Amount < 0 THEN 0 ELSE ISNULL(g.Amount, d.ReceivedAmt) END)) v(Amount)) END AS DECIMAL(18,2)) AS Available,
           -- only a late fee invoice is ever deleted
           CASE WHEN m.InvoiceId IS NULL OR (m.PeriodId = 0 AND m.Narration LIKE 'Late Fee|%') THEN 1 ELSE 0 END AS IsLateFee
    FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId) l
    LEFT JOIN dbo.V3M_FIN_DetInvoice d ON d.DetInvoiceId = l.DetInvoiceId
    LEFT JOIN dbo.V3M_FIN_MstInvoice m ON m.InvoiceId = l.InvoiceId
    OUTER APPLY (SELECT MAX(z.TransId) AS TransId FROM dbo.V3M_FIN_FeeHeadLedger z
                 WHERE z.InvoiceId = l.InvoiceId AND z.HeadId = l.FeeHeadId AND z.MonthNoFor = l.MonthNo AND z.TransType = 'DUE'
                   AND z.EnteredVia = 'V3M_FIN_UspReopenStudentChallan' AND z.Narration LIKE 'Reopen as due %') ro
    -- NULL when never reopened as due. The kept part of an edit (EditStudentReceipt rows) is advance, not on the invoice
    OUTER APPLY (SELECT CASE WHEN ro.TransId IS NULL THEN NULL ELSE ISNULL((
                        SELECT SUM(-x.Amount) FROM dbo.V3M_FIN_FeeHeadLedger x
                        WHERE x.ReceiptId = @ReceiptId AND x.InvoiceId = l.InvoiceId AND x.HeadId = l.FeeHeadId AND x.MonthNoFor = l.MonthNo
                          AND x.TransType IN ('RECV', 'LF') AND x.Amount < 0 AND x.IsValid = 1 AND x.EnteredVia <> 'Pro_V3M_FIN_EditStudentReceipt'
                          AND x.TransId > ro.TransId
                          AND x.TransId > ISNULL((SELECT MAX(c.TransId) FROM dbo.V3M_FIN_FeeHeadLedger c
                                                  WHERE c.ReceiptId = @ReceiptId AND c.EnteredVia = 'Pro_V3M_FIN_CancelStudentReceipt'), 0)), 0) END AS Amount) p
    -- cancelled invoice: received amount its cancellation made advance - what receipt cancels / edits gave back since. NULL = no such rows
    OUTER APPLY (SELECT SUM(y.Amount) AS Amount FROM dbo.V3M_FIN_FeeHeadLedger y
                 WHERE m.Ch_Status = 0 AND y.InvoiceId = l.InvoiceId AND y.HeadId = l.FeeHeadId AND y.MonthNoFor = l.MonthNo
                   AND y.TransType = 'RECV' AND y.IsValid = 1 AND y.EnteredVia = 'Pro_Usp_CancelGeneratedStudentChallan'
                   AND y.TransId > ISNULL((SELECT MAX(c.TransId) FROM dbo.V3M_FIN_FeeHeadLedger c
                                           WHERE c.InvoiceId = l.InvoiceId AND c.EnteredVia = 'V3M_FIN_UspReopenStudentChallan'), 0)) g
    WHERE l.PaidAmount > 0
);
GO
-- adjustment screen: fee head + month lines of active invoices that have money received (late fee follows its invoice by itself)
CREATE OR ALTER FUNCTION dbo.V3M_FIN_FnReceivedDues (@GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @StudentId BIGINT)
RETURNS TABLE
AS
RETURN
(
    SELECT d.DetInvoiceId, d.InvoiceId, m.InvoiceNo, CAST(d.FeeHeadId AS INT) AS FeeHeadId, CAST(d.MonthNo AS INT) AS MonthNo,
           ISNULL(d.Amount, 0) AS Amount, ISNULL(d.Concession, 0) AS Concession, ISNULL(d.WaiveOff, 0) AS WaiveOff, d.ReceivedAmt,
           ISNULL(d.Amount, 0) - ISNULL(d.Concession, 0) - ISNULL(d.WaiveOff, 0) - d.ReceivedAmt AS Payable
    FROM dbo.V3M_FIN_MstInvoice m
    INNER JOIN dbo.V3M_FIN_DetInvoice d ON d.InvoiceId = m.InvoiceId
    WHERE m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode AND m.SessionId = @SessionId AND m.StudentId = @StudentId
      AND m.Ch_Status > 0 AND ISNULL(d.IsValid, 1) = 1 AND ISNULL(d.ReceivedAmt, 0) > 0
      AND NOT (m.PeriodId = 0 AND ISNULL(m.Narration, '') LIKE 'Late Fee|%')
);
GO
/*
    Takes back @Take of one advance adjustment (ADJ ledger row): the due opens again and the amount is advance again.
    The whole adjustment is reversed with the normal voucher; when only a part is needed, the rest is adjusted again on the same due.
*/
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspReverseAdjustmentPart
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @StudentId BIGINT,
    @TransId BIGINT, @Take DECIMAL(18,2), @RequestKey VARCHAR(50), @CreatedBy VARCHAR(50), @Reason VARCHAR(120)
AS
BEGIN
    SET NOCOUNT ON;
    IF @@TRANCOUNT = 0
        THROW 50029, 'An adjustment can be taken back only together with a receipt change.', 1;

    DECLARE @InvoiceId BIGINT, @HeadId INT, @MonthNo INT, @Full DECIMAL(18,2), @Rest DECIMAL(18,2), @Voucher VARCHAR(30), @DetInvoiceId BIGINT;
    SELECT @InvoiceId = InvoiceId, @HeadId = HeadId, @MonthNo = MonthNoFor, @Full = -Amount
    FROM dbo.V3M_FIN_FeeHeadLedger WHERE TransId = @TransId;

    EXEC dbo.V3M_FIN_UspPostAdvanceTransaction @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionId = @SessionId,
         @TransType = 'REVERSAL', @StudentId = @StudentId, @SourceLedgerId = @TransId, @Reason = @Reason,
         @RequestKey = @RequestKey, @CreatedBy = @CreatedBy, @VoucherNo = @Voucher OUTPUT;

    SET @Rest = @Full - @Take;
    IF @Rest <= 0 RETURN;

    SELECT TOP 1 @DetInvoiceId = DetInvoiceId
    FROM dbo.V3M_FIN_DetInvoice
    WHERE InvoiceId = @InvoiceId AND FeeHeadId = @HeadId AND MonthNo = @MonthNo
      AND ISNULL(Amount, 0) - ISNULL(Concession, 0) - ISNULL(WaiveOff, 0) - ISNULL(ReceivedAmt, 0) >= @Rest
    ORDER BY DetInvoiceId;
    IF @DetInvoiceId IS NULL
        THROW 50029, 'The invoice of an advance adjustment was changed. Please try again.', 1;

    UPDATE dbo.V3M_FIN_DetInvoice
    SET ReceivedAmt = ISNULL(ReceivedAmt, 0) + @Rest, Status = 2, UpdatedBy = @CreatedBy, UpdatedDate = GETDATE()
    WHERE DetInvoiceId = @DetInvoiceId;
    UPDATE dbo.V3M_FIN_MstInvoice SET ReceivedAmount = ISNULL(ReceivedAmount, 0) + @Rest, Ch_Status = 2 WHERE InvoiceId = @InvoiceId;

    INSERT INTO dbo.V3M_FIN_FeeHeadLedger
        (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType,
         Narration, IsValid, InvoiceId, TransDate, TransBy, CrDr, EnteredVia, CreatedDate, SessionId)
    VALUES
        (@GroupCode, @BranchCode, @SessionId, 0, MONTH(GETDATE()), MONTH(GETDATE()), @SessionId, @Rest, 'STUDENT', @StudentId, 'SB',
         LEFT('Adjest dues entry from advance - ' + @Reason, 250), 1, @InvoiceId, GETDATE(), @CreatedBy, 'CR', 'Pro_V3M_FIN_UspAdjustAdvanceAmount', GETDATE(), @SessionId),
        (@GroupCode, @BranchCode, @SessionId, @HeadId, @MonthNo, MONTH(GETDATE()), @SessionId, -@Rest, 'STUDENT', @StudentId, 'ADJ',
         'Adjusted from advance for Month No - ' + CAST(@MonthNo AS VARCHAR(5)), 1, @InvoiceId, GETDATE(), @CreatedBy, 'CR', 'Pro_V3M_FIN_UspAdjustAdvanceAmount', GETDATE(), @SessionId);

    UPDATE dbo.V3M_Fin_StudentBalance SET Balance = ISNULL(Balance, 0) + @Rest
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId AND IsValid = 1;
END
GO
/*
    Adjustment screen: @Amount received on one due (from any receipt or adjustment) becomes advance again, the due opens again.
    The receipt that paid it is not changed; when it is cancelled / edited later, this part is not reversed twice (LineState / Available above).
*/
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspTakeBackReceived
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @StudentId BIGINT,
    @DetInvoiceId BIGINT, @Amount DECIMAL(18,2), @CreatedBy VARCHAR(50), @Reason VARCHAR(120)
AS
BEGIN
    SET NOCOUNT ON;
    IF @@TRANCOUNT = 0
        THROW 50029, 'A received amount can be taken back only together with a receipt change.', 1;

    DECLARE @InvoiceId BIGINT, @HeadId INT, @MonthNo INT, @Received DECIMAL(18,2);
    SELECT @InvoiceId = InvoiceId, @HeadId = FeeHeadId, @MonthNo = MonthNo, @Received = ReceivedAmt
    FROM dbo.V3M_FIN_FnReceivedDues(@GroupCode, @BranchCode, @SessionId, @StudentId) WHERE DetInvoiceId = @DetInvoiceId;
    IF @InvoiceId IS NULL OR ISNULL(@Amount, 0) <= 0 OR @Amount > @Received
        THROW 50029, 'A selected due has less received amount now. Please select the dues again.', 1;

    UPDATE dbo.V3M_FIN_DetInvoice
    SET ReceivedAmt = ReceivedAmt - @Amount, Status = CASE WHEN ReceivedAmt - @Amount > 0 THEN 2 ELSE 1 END, UpdatedBy = @CreatedBy, UpdatedDate = GETDATE()
    WHERE DetInvoiceId = @DetInvoiceId;
    UPDATE dbo.V3M_FIN_MstInvoice
    SET ReceivedAmount = ISNULL(ReceivedAmount, 0) - @Amount, Ch_Status = CASE WHEN ISNULL(ReceivedAmount, 0) - @Amount > 0 THEN 2 ELSE 1 END
    WHERE InvoiceId = @InvoiceId;

    INSERT INTO dbo.V3M_FIN_FeeHeadLedger
        (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType,
         Narration, IsValid, InvoiceId, TransDate, TransBy, CrDr, EnteredVia, CreatedDate, SessionId)
    VALUES
        (@GroupCode, @BranchCode, @SessionId, @HeadId, @MonthNo, MONTH(GETDATE()), @SessionId, @Amount, 'STUDENT', @StudentId, 'RECV',
         LEFT(@Reason + ' - received amount taken back, due again', 250), 1, @InvoiceId, GETDATE(), @CreatedBy, 'CR', 'V3M_FIN_UspTakeBackReceived', GETDATE(), @SessionId),
        (@GroupCode, @BranchCode, @SessionId, 0, MONTH(GETDATE()), MONTH(GETDATE()), @SessionId, -@Amount, 'STUDENT', @StudentId, 'SB',
         LEFT(@Reason + ' - received amount taken back, due again', 250), 1, @InvoiceId, GETDATE(), @CreatedBy, 'CR', 'V3M_FIN_UspTakeBackReceived', GETDATE(), @SessionId);

    UPDATE dbo.V3M_Fin_StudentBalance SET Balance = ISNULL(Balance, 0) - @Amount
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId AND IsValid = 1;
    IF @@ROWCOUNT = 0
        INSERT INTO dbo.V3M_Fin_StudentBalance (GroupCode, BranchCode, StudentId, Balance, CreatedDate, CreatedBy, SessionId, IsValid)
        VALUES (@GroupCode, @BranchCode, @StudentId, -@Amount, GETDATE(), @CreatedBy, @SessionId, 1);

    DECLARE @LateFeeOf VARCHAR(20) = CAST(@InvoiceId AS VARCHAR(20));
    EXEC dbo.V3M_FIN_UspRemoveLateFeeInvoices @GroupCode, @BranchCode, @SessionId, @StudentId, @LateFeeOf, 1, @CreatedBy, @Reason;
END
GO
/*
    Takes back everything the receipt has posted: invoices, fee head ledger, student ledger, student advance.
    @Keep (edit only) : LineKey + amount that stays in the receipt on a line whose invoice is cancelled / removed or already taken back.
                        That money is not on the invoice any more, so it is not touched. V3M_FIN_EditStudentReceipt posts it again.
    The student balance can be above zero after this (advance is short): V3M_FIN_UspPlaceReceiptShortage settles it.
    An edited receipt has more than one round of rows: only the rows after its last reversal are reversed.
    Output  : #ReceiptNeed (FeeHeadId, MonthNo, Amount), made by the caller = amounts of step B
*/
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspReverseReceiptPosting
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @ReceiptId BIGINT, @CreatedBy VARCHAR(50), @IsEdit BIT,
    @Keep dbo.EditReceiptLineType READONLY,
    @OwnAdvance DECIMAL(18,2) OUTPUT,      -- advance this receipt itself had made
    @FromTransId BIGINT OUTPUT             -- adjustments after this ledger row can have used the money
AS
BEGIN
    SET NOCOUNT ON;
    IF @@TRANCOUNT = 0
        THROW 50029, 'Receipt can be reversed only inside a receipt cancel or edit.', 1;

    DECLARE @StudentId BIGINT, @SessionId BIGINT, @ReceiptNo VARCHAR(50), @RcptDate DATETIME, @Prefix VARCHAR(100),
            @Via VARCHAR(60) = 'Pro_V3M_FIN_CancelStudentReceipt', @InvVia VARCHAR(60) = 'Pro_Usp_CancelGeneratedStudentChallan';
    SELECT @StudentId = StudentId, @SessionId = SessionId, @ReceiptNo = ReceiptNo, @RcptDate = CreatedDate
    FROM dbo.V3M_FIN_StudentReceiptMaster
    WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode;
    SET @Prefix = CASE WHEN @IsEdit = 1 THEN 'Edit Receipt ' ELSE 'Cancel Receipt ' END + @ReceiptNo;

    -- Direct    : taken from the active invoice
    -- RelInv    : was received on an invoice that is cancelled now
    -- RelTaken  : was taken back earlier on the adjustment screen
    -- RelRemoved: fee head / late fee removed from the invoice
    DECLARE @L TABLE (LineKey BIGINT PRIMARY KEY, DetInvoiceId BIGINT, InvoiceId BIGINT, FeeHeadId INT, MonthNo INT, LineState CHAR(1),
                      Paid DECIMAL(18,2), Available DECIMAL(18,2), Kept DECIMAL(18,2),
                      Direct DECIMAL(18,2) DEFAULT 0, RelInv DECIMAL(18,2) DEFAULT 0, RelTaken DECIMAL(18,2) DEFAULT 0, RelRemoved DECIMAL(18,2) DEFAULT 0);
    INSERT INTO @L (LineKey, DetInvoiceId, InvoiceId, FeeHeadId, MonthNo, LineState, Paid, Available, Kept)
    SELECT s.LineKey, s.DetInvoiceId, s.InvoiceId, s.FeeHeadId, s.MonthNo, s.LineState, s.PaidAmount, s.Available, ISNULL(k.PaidAmount, 0)
    FROM dbo.V3M_FIN_FnReceiptLineState(@ReceiptId) s
    LEFT JOIN @Keep k ON k.DetInvoiceId = s.LineKey;

    IF EXISTS (SELECT 1 FROM @L WHERE Kept < 0 OR Kept > CASE WHEN LineState = 'A' THEN Paid - Available ELSE Paid END)
        THROW 50029, 'The receipt was changed meanwhile. Please open it again.', 1;

    UPDATE @L SET Direct = Available, RelTaken = Paid - Available - Kept WHERE LineState = 'A';
    UPDATE @L SET RelInv = CASE WHEN Paid - Kept < Available THEN Paid - Kept ELSE Available END WHERE LineState = 'C';
    UPDATE @L SET RelTaken = Paid - Kept - RelInv WHERE LineState = 'C';
    UPDATE @L SET RelRemoved = Paid - Kept WHERE LineState = 'R';

    ------------------------------------------------------------------ invoices
    -- active invoices only (Direct). A cancelled invoice keeps its received amount and status: RelInv is posted in the ledger below
    UPDATE di
    SET di.ReceivedAmt = ISNULL(di.ReceivedAmt, 0) - l.Direct, di.UpdatedBy = @CreatedBy, di.UpdatedDate = GETDATE(),
        di.Status = CASE WHEN ISNULL(di.ReceivedAmt, 0) - l.Direct <= 0 THEN 1
                         WHEN ISNULL(di.ReceivedAmt, 0) - l.Direct + ISNULL(di.Concession, 0) + ISNULL(di.WaiveOff, 0) >= di.Amount THEN 3
                         ELSE 2 END
    FROM dbo.V3M_FIN_DetInvoice di
    INNER JOIN @L l ON l.DetInvoiceId = di.DetInvoiceId
    WHERE l.Direct > 0;

    -- a removed fee head was already taken out of ReceivedAmount when it was removed
    UPDATE mi
    SET mi.ReceivedAmount = ISNULL(mi.ReceivedAmount, 0) - t.Amount,
        mi.Ch_Status = CASE WHEN ISNULL(mi.ReceivedAmount, 0) - t.Amount > 0 THEN 2 ELSE 1 END
    FROM dbo.V3M_FIN_MstInvoice mi
    INNER JOIN (SELECT InvoiceId, SUM(Direct) AS Amount FROM @L GROUP BY InvoiceId) t ON t.InvoiceId = mi.InvoiceId
    WHERE t.Amount > 0 AND mi.Ch_Status > 0;

    ------------------------------------------------------------------ fee head ledger
    DECLARE @LastRev BIGINT = ISNULL((SELECT MAX(TransId) FROM dbo.V3M_FIN_FeeHeadLedger WHERE ReceiptId = @ReceiptId AND EnteredVia = @Via), 0);
    DECLARE @SBEffect DECIMAL(18,2) = ISNULL((SELECT SUM(Amount) FROM dbo.V3M_FIN_FeeHeadLedger
        WHERE ReceiptId = @ReceiptId AND TransType = 'SB' AND IsValid = 1 AND TransId > @LastRev), 0);

    SELECT @OwnAdvance = CASE WHEN @SBEffect < 0 THEN -@SBEffect ELSE 0 END,
           @FromTransId = ISNULL((SELECT MIN(TransId) FROM dbo.V3M_FIN_FeeHeadLedger WHERE ReceiptId = @ReceiptId), 0);
    -- no advance of its own: the money became advance only when the invoice / fee head was cancelled or taken back,
    -- adjustments before that used other money and are not touched
    IF @SBEffect >= 0
        SELECT @FromTransId = ISNULL(MIN(c.TransId), @FromTransId)
        FROM dbo.V3M_FIN_FeeHeadLedger c
        WHERE c.TransType = 'SB' AND c.Amount < 0 AND c.IsValid = 1 AND c.TransId > @FromTransId
          AND c.InvoiceId IN (SELECT InvoiceId FROM @L WHERE RelInv + RelTaken + RelRemoved > 0);

    -- one opposite row for every open row of this receipt. Edit: on the date of the row it reverses, so the period reports stay right.
    -- Rows of a removed fee head were already reversed when it was removed.
    -- The late fee charge (LF +) belongs to the late fee invoice, only its payment (LF -) is taken back: the late fee is due again,
    -- or V3M_FIN_UspRemoveLateFeeInvoices takes the charge back together with the invoice.
    INSERT INTO dbo.V3M_FIN_FeeHeadLedger
        (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration,
         IsValid, InvoiceId, TransDate, TransBy, ReceiptId, IsReceiptOnline, CrDr, EnteredVia, SessionId, CreatedDate)
    SELECT l.GroupCode, l.BranchCode, l.CurrentSession, l.HeadId, l.MonthNoFor, l.MonthNoInDue, l.SessionFor, -l.Amount, l.RefType, l.RefId, l.TransType,
           'Reversal (' + @Prefix + ') - ' + ISNULL(l.Narration, ''), 1, l.InvoiceId,
           CASE WHEN @IsEdit = 1 THEN l.TransDate ELSE GETDATE() END, @CreatedBy, l.ReceiptId, l.IsReceiptOnline, l.CrDr, @Via, l.SessionId, GETDATE()
    FROM dbo.V3M_FIN_FeeHeadLedger l
    WHERE l.ReceiptId = @ReceiptId AND l.IsValid = 1 AND l.TransId > @LastRev
      AND NOT (l.TransType = 'LF' AND l.Amount > 0)
      AND NOT (l.TransType IN ('RECV', 'LF') AND EXISTS (SELECT 1 FROM @L r WHERE r.LineState = 'R' AND r.InvoiceId = l.InvoiceId
                                                          AND r.FeeHeadId = l.HeadId AND r.MonthNo = l.MonthNoFor))
    ORDER BY l.TransId;

    -- removed fee head: the advance made from its money is taken back
    INSERT INTO dbo.V3M_FIN_FeeHeadLedger
        (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration,
         IsValid, InvoiceId, TransDate, TransBy, ReceiptId, IsReceiptOnline, CrDr, EnteredVia, SessionId, CreatedDate)
    SELECT @GroupCode, @BranchCode, @SessionId, 0, MonthNo, MONTH(GETDATE()), @SessionId, SUM(RelRemoved), 'STUDENT', @StudentId, 'SB',
           'Reversal (' + @Prefix + ') - advance of removed fee head', 1, InvoiceId, CASE WHEN @IsEdit = 1 THEN @RcptDate ELSE GETDATE() END,
           @CreatedBy, @ReceiptId, 0, 'CR', @Via, @SessionId, GETDATE()
    FROM @L WHERE RelRemoved > 0
    GROUP BY InvoiceId, FeeHeadId, MonthNo;

    -- cancelled invoice / taken back: that entry had turned this money into advance, this part of it is taken back.
    -- RelInv uses the EnteredVia of the invoice cancel, so V3M_FIN_UspReopenStudentChallan sees an invoice without this money.
    INSERT INTO dbo.V3M_FIN_FeeHeadLedger
        (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration,
         IsValid, InvoiceId, TransDate, TransBy, CrDr, EnteredVia, SessionId, CreatedDate)
    SELECT @GroupCode, @BranchCode, @SessionId, x.HeadId, x.MonthNo, MONTH(GETDATE()), @SessionId, x.Amount, 'STUDENT', @StudentId, x.TransType,
           x.Narration, 1, x.InvoiceId, GETDATE(), @CreatedBy, 'CR', x.Via, @SessionId, GETDATE()
    FROM (SELECT FeeHeadId AS HeadId, MonthNo, InvoiceId, -SUM(RelInv) AS Amount, 'RECV' AS TransType, @InvVia AS Via,
                 @Prefix + ' - amount of cancelled invoice' AS Narration
          FROM @L WHERE RelInv > 0 GROUP BY InvoiceId, FeeHeadId, MonthNo
          UNION ALL
          SELECT 0, MONTH(GETDATE()), InvoiceId, SUM(RelInv), 'SB', @InvVia, @Prefix + ' - advance of cancelled invoice taken back'
          FROM @L WHERE RelInv > 0 GROUP BY InvoiceId
          UNION ALL
          SELECT FeeHeadId, MonthNo, InvoiceId, -SUM(RelTaken), 'RECV', 'V3M_FIN_UspTakeBackReceived', @Prefix + ' - amount taken back earlier'
          FROM @L WHERE RelTaken > 0 GROUP BY InvoiceId, FeeHeadId, MonthNo
          UNION ALL
          SELECT 0, MONTH(GETDATE()), InvoiceId, SUM(RelTaken), 'SB', 'V3M_FIN_UspTakeBackReceived', @Prefix + ' - amount taken back earlier'
          FROM @L WHERE RelTaken > 0 GROUP BY InvoiceId) x;

    ------------------------------------------------------------------ student ledger: what is still open for this receipt no., one row per type
    INSERT INTO dbo.V3M_FIN_StudentLedger
        (GroupCode, BranchCode, SessionId, StudentId, ReferenceNo, ReferenceType, Narration, Amount, TransMode, TransDetail, RunningBalance, TransactionDate, TransactionBy, CreatedDate)
    SELECT @GroupCode, @BranchCode, @SessionId, @StudentId, @ReceiptNo, x.ReferenceType,
           'Reversal (' + @Prefix + ') - ' + ISNULL(x.ReferenceType, ''), -x.Amount, x.TransMode, x.TransDetail,
           dbo.Fn_GetStudentRunningBalance(@GroupCode, @BranchCode, @SessionId, @StudentId, -x.Amount), GETDATE(), @CreatedBy, GETDATE()
    FROM (SELECT ReferenceType, SUM(Amount) AS Amount, MAX(TransMode) AS TransMode, MAX(TransDetail) AS TransDetail
          FROM dbo.V3M_FIN_StudentLedger
          WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId AND ReferenceNo = @ReceiptNo
          GROUP BY ReferenceType
          HAVING SUM(Amount) <> 0) x;

    ------------------------------------------------------------------ student advance: only this receipt's own effect
    DECLARE @Delta DECIMAL(18,2) = -@SBEffect + ISNULL((SELECT SUM(RelInv + RelTaken + RelRemoved) FROM @L), 0);
    IF @Delta <> 0
    BEGIN
        UPDATE dbo.V3M_Fin_StudentBalance SET Balance = ISNULL(Balance, 0) + @Delta
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1;
        IF @@ROWCOUNT = 0
            INSERT INTO dbo.V3M_Fin_StudentBalance (GroupCode, BranchCode, StudentId, Balance, CreatedDate, CreatedBy, SessionId, IsValid)
            VALUES (@GroupCode, @BranchCode, @StudentId, @Delta, GETDATE(), @CreatedBy, @SessionId, 1);
    END

    INSERT INTO #ReceiptNeed (FeeHeadId, MonthNo, Amount)
    SELECT FeeHeadId, MonthNo, SUM(RelInv + RelTaken + RelRemoved) FROM @L
    GROUP BY FeeHeadId, MonthNo HAVING SUM(RelInv + RelTaken + RelRemoved) > 0;
END
GO
/*
    Step B of the flow. @AllowedBalance = the balance the student may have at the end (above zero only when it was so before).
    @MoneyGoesOut = 0 : the amount stays with the school as advance, so no adjustment has to be taken back for its fee heads
    @Short OUTPUT > 0 : nothing left, the user has to select dues for this amount. The caller undoes everything and opens the screen.
*/
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspPlaceReceiptShortage
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @StudentId BIGINT, @ReceiptId BIGINT,
    @AllowedBalance DECIMAL(18,2), @OwnAdvance DECIMAL(18,2), @FromTransId BIGINT, @MoneyGoesOut BIT,
    @CreatedBy VARCHAR(50), @Reason VARCHAR(120), @Picks dbo.ReceiptReversePickType READONLY, @Short DECIMAL(18,2) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Need TABLE (Id INT IDENTITY PRIMARY KEY, FeeHeadId INT, MonthNo INT, Amount DECIMAL(18,2));
    INSERT INTO @Need (FeeHeadId, MonthNo, Amount) SELECT FeeHeadId, MonthNo, Amount FROM #ReceiptNeed ORDER BY FeeHeadId, MonthNo;

    DECLARE @Stage INT = CASE WHEN @MoneyGoesOut = 1 THEN 1 ELSE 3 END, @TransId BIGINT, @NeedId INT, @Take DECIMAL(18,2),
            @InvoiceId VARCHAR(20), @Key VARCHAR(50), @Budget DECIMAL(18,2);

    DECLARE @PickLine BIGINT, @PickReceipt BIGINT;
    DECLARE @Taken TABLE (ReceiptId BIGINT, Amount DECIMAL(18,2));

    -- 1 same fee head + month, 2 same fee head. Oldest adjustment first
    WHILE @Stage <= 2
    BEGIN
        SELECT @TransId = NULL, @PickLine = NULL;
        SELECT TOP 1 @TransId = a.TransId, @InvoiceId = CAST(a.InvoiceId AS VARCHAR(20)), @NeedId = n.Id,
               @Take = CASE WHEN a.Amount < n.Amount THEN a.Amount ELSE n.Amount END
        FROM dbo.V3M_FIN_FnReversibleAdjustments(@GroupCode, @BranchCode, @SessionId, @StudentId, @FromTransId) a
        INNER JOIN dbo.V3M_FIN_FeeHeadLedger l ON l.TransId = a.TransId
        INNER JOIN @Need n ON n.Amount > 0 AND n.FeeHeadId = l.HeadId AND (@Stage = 2 OR n.MonthNo = l.MonthNoFor)
        ORDER BY n.Id, a.TransId;

        IF @TransId IS NULL
        BEGIN
            -- paid by another receipt that used the advance: not more than the advance that receipt had used
            SELECT TOP 1 @PickLine = s.DetInvoiceId, @PickReceipt = rm.ReceiptId, @NeedId = n.Id,
                   @Take = (SELECT MIN(v.Amount) FROM (VALUES (n.Amount), (s.Available), (u.Used - t.Taken)) v(Amount))
            FROM dbo.V3M_FIN_StudentReceiptMaster rm
            CROSS APPLY (SELECT ISNULL(SUM(l.Amount), 0) AS Used FROM dbo.V3M_FIN_FeeHeadLedger l
                         WHERE l.ReceiptId = rm.ReceiptId AND l.TransType = 'SB' AND l.IsValid = 1 AND l.TransId > @FromTransId
                           AND l.TransId > ISNULL((SELECT MAX(c.TransId) FROM dbo.V3M_FIN_FeeHeadLedger c
                                                   WHERE c.ReceiptId = rm.ReceiptId AND c.EnteredVia = 'Pro_V3M_FIN_CancelStudentReceipt'), 0)) u
            CROSS APPLY (SELECT ISNULL(SUM(x.Amount), 0) AS Taken FROM @Taken x WHERE x.ReceiptId = rm.ReceiptId) t
            CROSS APPLY dbo.V3M_FIN_FnReceiptLineState(rm.ReceiptId) s
            INNER JOIN @Need n ON n.Amount > 0 AND n.FeeHeadId = s.FeeHeadId AND (@Stage = 2 OR n.MonthNo = s.MonthNo)
            WHERE rm.GroupCode = @GroupCode AND rm.BranchCode = @BranchCode AND rm.StudentId = @StudentId AND rm.SessionId = @SessionId
              AND rm.Valid = 1 AND rm.ReceiptId <> @ReceiptId AND u.Used - t.Taken > 0
              AND s.LineState = 'A' AND s.IsLateFee = 0 AND s.Available > 0
            ORDER BY n.Id, rm.ReceiptId, s.DetInvoiceId;

            IF @PickLine IS NULL
            BEGIN
                SET @Stage += 1;
                CONTINUE;
            END

            EXEC dbo.V3M_FIN_UspTakeBackReceived @GroupCode, @BranchCode, @SessionId, @StudentId, @PickLine, @Take, @CreatedBy, @Reason;
            INSERT INTO @Taken (ReceiptId, Amount) VALUES (@PickReceipt, @Take);
            UPDATE @Need SET Amount = Amount - @Take WHERE Id = @NeedId;
            CONTINUE;
        END

        SET @Key = CONCAT('RC-', @ReceiptId, '-', @TransId);
        EXEC dbo.V3M_FIN_UspReverseAdjustmentPart @GroupCode, @BranchCode, @SessionId, @StudentId, @TransId, @Take, @Key, @CreatedBy, @Reason;
        EXEC dbo.V3M_FIN_UspRemoveLateFeeInvoices @GroupCode, @BranchCode, @SessionId, @StudentId, @InvoiceId, 1, @CreatedBy, @Reason;
        UPDATE @Need SET Amount = Amount - @Take WHERE Id = @NeedId;
    END

    -- 3 student advance: the balance already has it. What is above the allowed balance is still short
    SET @Short = ISNULL((SELECT SUM(Balance) FROM dbo.V3M_Fin_StudentBalance WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode
                         AND SessionId = @SessionId AND StudentId = @StudentId AND IsValid = 1), 0) - @AllowedBalance;

    -- the receipt's own advance has no fee head: dues that were cleared with it afterwards open again, oldest first
    SET @Budget = CASE WHEN @OwnAdvance < @Short THEN @OwnAdvance ELSE @Short END;
    WHILE @Budget > 0
    BEGIN
        SET @TransId = NULL;
        SELECT TOP 1 @TransId = TransId, @InvoiceId = CAST(InvoiceId AS VARCHAR(20)), @Take = CASE WHEN Amount < @Budget THEN Amount ELSE @Budget END
        FROM dbo.V3M_FIN_FnReversibleAdjustments(@GroupCode, @BranchCode, @SessionId, @StudentId, @FromTransId) ORDER BY TransId;
        IF @TransId IS NULL BREAK;

        SET @Key = CONCAT('RC-', @ReceiptId, '-', @TransId);
        EXEC dbo.V3M_FIN_UspReverseAdjustmentPart @GroupCode, @BranchCode, @SessionId, @StudentId, @TransId, @Take, @Key, @CreatedBy, @Reason;
        EXEC dbo.V3M_FIN_UspRemoveLateFeeInvoices @GroupCode, @BranchCode, @SessionId, @StudentId, @InvoiceId, 1, @CreatedBy, @Reason;

        SET @Short = ISNULL((SELECT SUM(Balance) FROM dbo.V3M_Fin_StudentBalance WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode
                             AND SessionId = @SessionId AND StudentId = @StudentId AND IsValid = 1), 0) - @AllowedBalance;
        SET @Budget = CASE WHEN @Budget - @Take < @Short THEN @Budget - @Take ELSE @Short END;
    END

    -- 4 dues selected on the adjustment screen: used only when they are exactly the amount that is short
    IF @Short > 0 AND @Short = ISNULL((SELECT SUM(Amount) FROM @Picks), 0)
    BEGIN
        DECLARE @PickId BIGINT = 0;
        WHILE 1 = 1
        BEGIN
            SELECT TOP 1 @PickId = DetInvoiceId, @Take = Amount FROM @Picks WHERE DetInvoiceId > @PickId ORDER BY DetInvoiceId;
            IF @@ROWCOUNT = 0 BREAK;
            EXEC dbo.V3M_FIN_UspTakeBackReceived @GroupCode, @BranchCode, @SessionId, @StudentId, @PickId, @Take, @CreatedBy, @Reason;
        END
        SET @Short = 0;
    END

    IF @Short < 0 SET @Short = 0;
END
GO
