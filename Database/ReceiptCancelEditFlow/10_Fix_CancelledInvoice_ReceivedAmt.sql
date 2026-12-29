/*
    Cancelled invoices whose received amount was reduced by an earlier version of 02 (receipt cancel / edit): put back (run after 02)
      @Mode 0 = only show (default), 1 = put back, 2 = undo what 1 did
    Received amount of a cancelled invoice line = what its cancellation posted in the fee head ledger after its last reopen.
    Only invoices with Ch_Status 0 are changed. Advance, ledger, receipts and active invoices are not touched.
    Old values are kept in dbo.V3M_FIN_BakCancelledReceived (needed for 2).
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;
DECLARE @Mode TINYINT = 0,                                             -- <-- 0 show, 1 put back, 2 undo
        @GroupCode VARCHAR(10) = '01', @BranchCode VARCHAR(10) = '01';  -- <-- branch

IF OBJECT_ID('dbo.V3M_FIN_BakCancelledReceived') IS NULL AND @Mode = 1
    CREATE TABLE dbo.V3M_FIN_BakCancelledReceived
        (BakId BIGINT IDENTITY(1,1) PRIMARY KEY, DetInvoiceId BIGINT NOT NULL, InvoiceId BIGINT NOT NULL, OldReceivedAmt DECIMAL(18,2) NOT NULL,
         NewReceivedAmt DECIMAL(18,2) NOT NULL, OldStatus INT NULL, SavedDate DATETIME NOT NULL DEFAULT GETDATE(), IsUndone BIT NOT NULL DEFAULT 0);

IF @Mode = 2
BEGIN
    IF OBJECT_ID('dbo.V3M_FIN_BakCancelledReceived') IS NULL
        THROW 50036, 'Nothing to undo.', 1;

    BEGIN TRANSACTION;
    DECLARE @U TABLE (BakId BIGINT, InvoiceId BIGINT, Diff DECIMAL(18,2));
    UPDATE d SET d.ReceivedAmt = b.OldReceivedAmt, d.Status = b.OldStatus
    OUTPUT b.BakId, b.InvoiceId, b.NewReceivedAmt - b.OldReceivedAmt INTO @U (BakId, InvoiceId, Diff)
    FROM dbo.V3M_FIN_DetInvoice d
    INNER JOIN dbo.V3M_FIN_BakCancelledReceived b ON b.DetInvoiceId = d.DetInvoiceId AND b.IsUndone = 0 AND b.NewReceivedAmt = d.ReceivedAmt
    INNER JOIN dbo.V3M_FIN_MstInvoice m ON m.InvoiceId = d.InvoiceId AND m.Ch_Status = 0 AND m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode;
    UPDATE m SET m.ReceivedAmount = ISNULL(m.ReceivedAmount, 0) - u.Diff
    FROM dbo.V3M_FIN_MstInvoice m INNER JOIN (SELECT InvoiceId, SUM(Diff) AS Diff FROM @U GROUP BY InvoiceId) u ON u.InvoiceId = m.InvoiceId;
    UPDATE b SET b.IsUndone = 1 FROM dbo.V3M_FIN_BakCancelledReceived b INNER JOIN @U u ON u.BakId = b.BakId;
    COMMIT TRANSACTION;
    SELECT COUNT(*) AS LinesUndone FROM @U;
    RETURN;
END

BEGIN TRANSACTION;
DECLARE @F TABLE (DetInvoiceId BIGINT PRIMARY KEY, InvoiceId BIGINT, InvoiceNo VARCHAR(50), StudentId BIGINT, FeeHeadId INT, MonthNo INT, Amount DECIMAL(18,2),
                  ReceivedNow DECIMAL(18,2), ReceivedShouldBe DECIMAL(18,2), StatusNow INT, Note VARCHAR(60));
INSERT INTO @F (DetInvoiceId, InvoiceId, InvoiceNo, StudentId, FeeHeadId, MonthNo, Amount, ReceivedNow, ReceivedShouldBe, StatusNow, Note)
SELECT d.DetInvoiceId, d.InvoiceId, m.InvoiceNo, m.StudentId, d.FeeHeadId, d.MonthNo, d.Amount, ISNULL(d.ReceivedAmt, 0), c.Received, d.Status,
       -- not clear which line it belongs to, or more than the line can have: only shown
       CASE WHEN x.Lines > 1 THEN 'Same fee head + month twice, not changed'
            WHEN c.Received + ISNULL(d.Concession, 0) + ISNULL(d.WaiveOff, 0) > d.Amount THEN 'More than the fee amount, not changed' ELSE '' END
FROM dbo.V3M_FIN_MstInvoice m
INNER JOIN dbo.V3M_FIN_DetInvoice d WITH (UPDLOCK) ON d.InvoiceId = m.InvoiceId
CROSS APPLY (SELECT COUNT(*) AS Lines FROM dbo.V3M_FIN_DetInvoice o WHERE o.InvoiceId = d.InvoiceId AND o.FeeHeadId = d.FeeHeadId AND o.MonthNo = d.MonthNo) x
CROSS APPLY (SELECT ISNULL(MAX(r.TransId), 0) AS TransId FROM dbo.V3M_FIN_FeeHeadLedger r
             WHERE r.InvoiceId = m.InvoiceId AND r.EnteredVia = 'V3M_FIN_UspReopenStudentChallan') ro
CROSS APPLY (SELECT SUM(CASE WHEN l.Amount > 0 THEN l.Amount ELSE 0 END) AS Received, SUM(CASE WHEN l.Amount < 0 THEN 1 ELSE 0 END) AS GivenBackRows
             FROM dbo.V3M_FIN_FeeHeadLedger l
             WHERE l.InvoiceId = m.InvoiceId AND l.HeadId = d.FeeHeadId AND l.MonthNoFor = d.MonthNo AND l.TransType = 'RECV' AND l.IsValid = 1
               AND l.EnteredVia = 'Pro_Usp_CancelGeneratedStudentChallan' AND l.TransId > ro.TransId) c
WHERE m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode AND m.Ch_Status = 0
  AND c.GivenBackRows > 0 AND c.Received > ISNULL(d.ReceivedAmt, 0);

IF @Mode = 1
BEGIN
    INSERT INTO dbo.V3M_FIN_BakCancelledReceived (DetInvoiceId, InvoiceId, OldReceivedAmt, NewReceivedAmt, OldStatus)
    SELECT DetInvoiceId, InvoiceId, ReceivedNow, ReceivedShouldBe, StatusNow FROM @F WHERE Note = '';

    UPDATE d SET d.ReceivedAmt = f.ReceivedShouldBe,
        d.Status = CASE WHEN f.ReceivedShouldBe + ISNULL(d.Concession, 0) + ISNULL(d.WaiveOff, 0) >= d.Amount THEN 3 ELSE 2 END
    FROM dbo.V3M_FIN_DetInvoice d INNER JOIN @F f ON f.DetInvoiceId = d.DetInvoiceId AND f.Note = '';

    UPDATE m SET m.ReceivedAmount = ISNULL(m.ReceivedAmount, 0) + f.Diff
    FROM dbo.V3M_FIN_MstInvoice m
    INNER JOIN (SELECT InvoiceId, SUM(ReceivedShouldBe - ReceivedNow) AS Diff FROM @F WHERE Note = '' GROUP BY InvoiceId) f ON f.InvoiceId = m.InvoiceId;
END
COMMIT TRANSACTION;

SELECT CASE WHEN @Mode = 1 AND Note = '' THEN 'Put back' WHEN Note = '' THEN 'Will be put back with @Mode = 1' ELSE Note END AS Result,
       InvoiceNo, InvoiceId, DetInvoiceId, StudentId, FeeHeadId, MonthNo, Amount, ReceivedNow AS ReceivedBefore, ReceivedShouldBe
FROM @F ORDER BY InvoiceId, DetInvoiceId;
