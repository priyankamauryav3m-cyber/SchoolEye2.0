/*
    V3M_FIN_UspGetFeeReconciliation - Fee reports, read only
    The fee head ledger, the invoices, the receipts, the student advance and the student ledger must give the same amounts.
    Result sets:
      1 totals   : students, invoices and receipts checked
      2 students : LedgerDue / InvoiceDue, LedgerAdvance / BalanceAdvance, LedgerNet / StudentLedgerNet (only the rows that differ)
      3 invoices : ledger or header does not match the lines, or a cancelled invoice still has an amount in the ledger
      4 receipts : PaidAmount does not match the ledger rows of the receipt
    LedgerNet leaves the waive off out: it is not written to V3M_FIN_StudentLedger.
    Caller  : StudentInvoiceService.GetFeeReconciliation. Rollback: FeeReports_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetFeeReconciliation
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TRY_CAST(l.RefId AS BIGINT) AS StudentId, l.TransType, l.CrDr, l.Amount, NULLIF(l.InvoiceId, 0) AS InvoiceId,
           CAST(NULLIF(l.ReceiptId, 0) AS BIGINT) AS ReceiptId
    INTO #L
    FROM dbo.V3M_FIN_FeeHeadLedger l
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
      AND l.RefType = 'STUDENT' AND l.IsValid = 1;

    SELECT m.InvoiceId, m.InvoiceNo, m.StudentId, m.Ch_Status, ISNULL(m.ReceivedAmount, 0) AS HeaderReceived,
           ISNULL(d.Received, 0) AS LinesReceived, CASE WHEN m.Ch_Status = 0 THEN 0 ELSE ISNULL(d.Due, 0) END AS Due
    INTO #I
    FROM dbo.V3M_FIN_MstInvoice m
    OUTER APPLY (SELECT SUM(ISNULL(x.ReceivedAmt, 0)) AS Received,
                        SUM(x.Amount - ISNULL(x.Concession, 0) - ISNULL(x.WaiveOff, 0) - ISNULL(x.ReceivedAmt, 0)) AS Due
                 FROM dbo.V3M_FIN_DetInvoice x WHERE x.InvoiceId = m.InvoiceId) d
    WHERE m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode AND m.SessionId = @SessionId;

    SELECT r.ReceiptId, r.ReceiptNo, r.StudentId, r.Valid, r.CreatedDate, ISNULL(r.PaidAmount, 0) AS PaidAmount,
           -- a cancelled receipt leaves only the amount that was kept as advance
           CASE WHEN r.Valid = 1 OR r.CancelSettlement = 1 THEN ISNULL(r.PaidAmount, 0) ELSE 0 END AS Expected
    INTO #R
    FROM dbo.V3M_FIN_StudentReceiptMaster r
    WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionId = @SessionId;

    ;WITH A AS
    (
        SELECT StudentId, SUM(CASE WHEN TransType <> 'SB' THEN Amount ELSE 0 END) AS LedgerDue, SUM(CASE WHEN TransType = 'SB' THEN -Amount ELSE 0 END) AS LedgerAdvance,
               SUM(CASE WHEN TransType <> 'WO' THEN Amount ELSE 0 END) AS LedgerNet,
               CAST(0 AS DECIMAL(18,2)) AS InvoiceDue, CAST(0 AS DECIMAL(18,2)) AS BalanceAdvance, CAST(0 AS DECIMAL(18,2)) AS StudentLedgerNet
        FROM #L GROUP BY StudentId
        UNION ALL
        SELECT StudentId, 0, 0, 0, SUM(Due), 0, 0 FROM #I GROUP BY StudentId
        UNION ALL
        SELECT StudentId, 0, 0, 0, 0, SUM(-Balance), 0
        FROM dbo.V3M_Fin_StudentBalance
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND IsValid = 1 GROUP BY StudentId
        UNION ALL
        SELECT StudentId, 0, 0, 0, 0, 0, SUM(Amount)
        FROM dbo.V3M_FIN_StudentLedger
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId GROUP BY StudentId
    )
    SELECT StudentId, SUM(LedgerDue) AS LedgerDue, SUM(InvoiceDue) AS InvoiceDue, SUM(LedgerAdvance) AS LedgerAdvance, SUM(BalanceAdvance) AS BalanceAdvance,
           SUM(LedgerNet) AS LedgerNet, SUM(StudentLedgerNet) AS StudentLedgerNet
    INTO #P
    FROM A GROUP BY StudentId;

    SELECT (SELECT COUNT(*) FROM #P) AS Students, (SELECT COUNT(*) FROM #I) AS Invoices, (SELECT COUNT(*) FROM #R) AS Receipts,
           ISNULL(SUM(LedgerDue), 0) AS LedgerDue, ISNULL(SUM(InvoiceDue), 0) AS InvoiceDue,
           ISNULL(SUM(LedgerAdvance), 0) AS LedgerAdvance, ISNULL(SUM(BalanceAdvance), 0) AS BalanceAdvance,
           ISNULL(SUM(LedgerNet), 0) AS LedgerNet, ISNULL(SUM(StudentLedgerNet), 0) AS StudentLedgerNet
    FROM #P;

    SELECT p.StudentId, v.ControlNo, v.StudentName, v.ClassSection, p.LedgerDue, p.InvoiceDue, p.LedgerAdvance, p.BalanceAdvance, p.LedgerNet, p.StudentLedgerNet
    FROM #P p
    OUTER APPLY (SELECT TOP 1 s.ControlNo, s.StudentName, s.ClassSection FROM dbo.vwStudentMiniDetails s
                 WHERE s.StudentId = p.StudentId AND s.GroupCode = @GroupCode AND s.BranchCode = @BranchCode AND s.SessionId = @SessionId) v
    WHERE p.LedgerDue <> p.InvoiceDue OR p.LedgerAdvance <> p.BalanceAdvance OR p.LedgerNet <> p.StudentLedgerNet
    ORDER BY v.ClassSection, v.StudentName, p.StudentId;

    SELECT i.InvoiceId, i.InvoiceNo, v.ControlNo, v.StudentName, CAST(CASE WHEN i.Ch_Status = 0 THEN 1 ELSE 0 END AS BIT) AS IsCancelled,
           ISNULL(l.Amount, 0) AS LedgerDue, i.Due AS InvoiceDue, i.HeaderReceived, i.LinesReceived
    FROM #I i
    LEFT JOIN (SELECT InvoiceId, SUM(Amount) AS Amount FROM #L WHERE TransType <> 'SB' AND InvoiceId IS NOT NULL GROUP BY InvoiceId) l ON l.InvoiceId = i.InvoiceId
    OUTER APPLY (SELECT TOP 1 s.ControlNo, s.StudentName FROM dbo.vwStudentMiniDetails s
                 WHERE s.StudentId = i.StudentId AND s.GroupCode = @GroupCode AND s.BranchCode = @BranchCode AND s.SessionId = @SessionId) v
    WHERE ISNULL(l.Amount, 0) <> i.Due OR (i.Ch_Status > 0 AND i.HeaderReceived <> i.LinesReceived)
    ORDER BY i.InvoiceId;

    SELECT r.ReceiptId, r.ReceiptNo, r.CreatedDate AS ReceiptDate, v.ControlNo, v.StudentName, CAST(CASE WHEN r.Valid = 1 THEN 0 ELSE 1 END AS BIT) AS IsCancelled,
           r.PaidAmount, r.Expected AS ExpectedAmount, ISNULL(l.Amount, 0) AS LedgerAmount
    FROM #R r
    LEFT JOIN (SELECT ReceiptId, SUM(-Amount) AS Amount FROM #L
               WHERE ReceiptId IS NOT NULL AND (TransType IN ('RECV', 'ADJ', 'SB') OR (TransType = 'LF' AND CrDr = 'CR')) GROUP BY ReceiptId) l ON l.ReceiptId = r.ReceiptId
    OUTER APPLY (SELECT TOP 1 s.ControlNo, s.StudentName FROM dbo.vwStudentMiniDetails s
                 WHERE s.StudentId = r.StudentId AND s.GroupCode = @GroupCode AND s.BranchCode = @BranchCode AND s.SessionId = @SessionId) v
    WHERE ISNULL(l.Amount, 0) <> r.Expected
    ORDER BY r.ReceiptId;
END
GO
