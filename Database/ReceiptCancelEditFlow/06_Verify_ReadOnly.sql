/*
    Receipt Cancel / Edit flow - verify (READ ONLY). Set the three values, run after a test cancel / edit.
    Every "problem" result must be empty for entries made after the scripts were run (old data can have older differences:
    run it once before the test and compare).
*/
SET NOCOUNT ON;
DECLARE @GroupCode VARCHAR(10) = '01', @BranchCode VARCHAR(10) = '01', @StudentId BIGINT = 0;   -- <-- student of the test

-- 1. objects are there (all must be 1)
SELECT o.Name, CASE WHEN OBJECT_ID('dbo.' + o.Name) IS NOT NULL OR TYPE_ID('dbo.' + o.Name) IS NOT NULL THEN 1 ELSE 0 END AS IsThere
FROM (VALUES ('V3M_FIN_StudentReceiptEdit'), ('V3M_FIN_StudentReceiptEditLine'), ('ReceiptReversePickType'), ('V3M_FIN_FnReceiptLineState'), ('V3M_FIN_FnReceivedDues'),
             ('V3M_FIN_UspReverseAdjustmentPart'), ('V3M_FIN_UspTakeBackReceived'), ('V3M_FIN_UspReverseReceiptPosting'), ('V3M_FIN_UspPlaceReceiptShortage')) o(Name);

-- 2. problem: due of an active invoice line in the ledger is not the due on the invoice
SELECT m.SessionId, m.InvoiceNo, d.FeeHeadId, d.MonthNo, SUM(d.Due) AS InvoiceDue, MAX(l.Due) AS LedgerDue
FROM dbo.V3M_FIN_MstInvoice m
CROSS APPLY (SELECT i.FeeHeadId, i.MonthNo, i.Amount - ISNULL(i.Concession, 0) - ISNULL(i.WaiveOff, 0) - ISNULL(i.ReceivedAmt, 0) AS Due
             FROM dbo.V3M_FIN_DetInvoice i WHERE i.InvoiceId = m.InvoiceId) d
OUTER APPLY (SELECT ISNULL(SUM(x.Amount), 0) AS Due FROM dbo.V3M_FIN_FeeHeadLedger x
             WHERE x.InvoiceId = m.InvoiceId AND x.HeadId = d.FeeHeadId AND x.MonthNoFor = d.MonthNo AND x.TransType <> 'SB' AND x.IsValid = 1) l
WHERE m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode AND m.StudentId = @StudentId AND m.Ch_Status > 0
GROUP BY m.SessionId, m.InvoiceNo, d.FeeHeadId, d.MonthNo
HAVING SUM(d.Due) <> MAX(l.Due);

-- 3. problem: advance in the ledger is not the advance in the balance table
SELECT b.SessionId, b.Balance, l.Balance AS LedgerBalance
FROM (SELECT SessionId, SUM(Balance) AS Balance FROM dbo.V3M_Fin_StudentBalance
      WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND IsValid = 1 GROUP BY SessionId) b
OUTER APPLY (SELECT ISNULL(SUM(x.Amount), 0) AS Balance FROM dbo.V3M_FIN_FeeHeadLedger x
             WHERE x.GroupCode = @GroupCode AND x.BranchCode = @BranchCode AND x.RefType = 'STUDENT' AND x.RefId = CAST(@StudentId AS VARCHAR(50))
               AND x.SessionFor = CAST(b.SessionId AS VARCHAR(20)) AND x.TransType = 'SB' AND x.IsValid = 1) l
WHERE b.Balance <> l.Balance;

-- 4. problem: ledger rows left on a receipt that does not exist (working receipt of an edit)
SELECT l.ReceiptId, COUNT(*) AS LedgerRows
FROM dbo.V3M_FIN_FeeHeadLedger l
WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.RefId = CAST(@StudentId AS VARCHAR(50)) AND l.ReceiptId > 0
  AND NOT EXISTS (SELECT 1 FROM dbo.V3M_FIN_StudentReceiptMaster r WHERE r.ReceiptId = l.ReceiptId)
GROUP BY l.ReceiptId;

-- 5. problem: an edited receipt must have exactly one valid journal voucher
SELECT r.ReceiptNo, COUNT(j.JLSeedId) AS ValidVouchers
FROM dbo.V3M_FIN_StudentReceiptMaster r
LEFT JOIN dbo.V3M_Fin_MstJournalLedger j ON j.GroupCode COLLATE DATABASE_DEFAULT = r.GroupCode COLLATE DATABASE_DEFAULT AND j.BranchCode COLLATE DATABASE_DEFAULT = r.BranchCode COLLATE DATABASE_DEFAULT AND j.TransType = 'REC' AND j.BillNo = CAST(r.ReceiptId AS VARCHAR(20)) AND j.IsValid = 1
WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.StudentId = @StudentId AND r.Valid = 1
  AND EXISTS (SELECT 1 FROM dbo.V3M_FIN_StudentReceiptEdit h WHERE h.ReceiptId = r.ReceiptId)
GROUP BY r.ReceiptNo HAVING COUNT(j.JLSeedId) <> 1;

-- 6. problem: two active invoices of the same period (With Transport = 3 overlaps 1 and 2)
SELECT a.SessionId, a.PeriodId, a.InvoiceNo, b.InvoiceNo AS OtherInvoiceNo
FROM dbo.V3M_FIN_MstInvoice a
INNER JOIN dbo.V3M_FIN_MstInvoice b ON b.StudentId = a.StudentId AND b.SessionId = a.SessionId AND b.PeriodId = a.PeriodId AND b.InvoiceId > a.InvoiceId AND b.Ch_Status > 0
    AND b.InvType IN (1, 2, 3) AND (b.InvType = a.InvType OR a.InvType = 3 OR b.InvType = 3)
WHERE a.GroupCode = @GroupCode AND a.BranchCode = @BranchCode AND a.StudentId = @StudentId AND a.Ch_Status > 0 AND a.PeriodId > 0 AND a.InvType IN (1, 2, 3);

-- 7. to look at: invoices, and every change of the advance (LedgerAdvance = advance after that row)
SELECT InvoiceId, InvoiceNo, PeriodId, InvType, TotalAmount, TotalConcession, ReceivedAmount, Ch_Status, Narration, CreatedDate FROM dbo.V3M_FIN_MstInvoice
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId ORDER BY InvoiceId;
SELECT TransId, TransDate, -Amount AS AdvanceChange, -SUM(Amount) OVER (PARTITION BY SessionFor ORDER BY TransId ROWS UNBOUNDED PRECEDING) AS LedgerAdvance, InvoiceId, ReceiptId, EnteredVia, Narration
FROM dbo.V3M_FIN_FeeHeadLedger
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND RefType = 'STUDENT' AND RefId = CAST(@StudentId AS VARCHAR(50)) AND TransType = 'SB' AND IsValid = 1 ORDER BY TransId;

-- 8. to look at: receipts, history and ledger of the student
SELECT ReceiptId, ReceiptNo, CreatedDate, TotalAmount, PaidAmount, Balance, Valid, CancelType, IsEdited, EditReason FROM dbo.V3M_FIN_StudentReceiptMaster
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId ORDER BY ReceiptId;
SELECT EditId, ReceiptNo, OldPaidAmount, NewPaidAmount, OldPaymentMode, NewPaymentMode, EditReason, EditedBy, EditedDate FROM dbo.V3M_FIN_StudentReceiptEdit
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId ORDER BY EditId;
SELECT TransId, TransDate, TransType, HeadId, MonthNoFor, Amount, InvoiceId, ReceiptId, EnteredVia, Narration FROM dbo.V3M_FIN_FeeHeadLedger
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND RefId = CAST(@StudentId AS VARCHAR(50)) ORDER BY TransId;
