/*
    10_EditReceipt_AnyReceipt_SameDate_Verify.sql - READ ONLY check, run on the TEST database after script 10
    (and after editing / cancelling a few receipts from the screens: an older receipt, a latest receipt, a cancel with advance).
    Fill in the three values below. Nothing is written.

    Expected:
      1 edits made after script 10: no row (every reversal of an edit is on the date of the row it reverses).
        Edits made before script 10 are listed with their CancelDate - they are the old way and stay as they are.
      2 fee head ledger = invoices = receipts = student advance = student ledger: result sets 2, 3 and 4 empty.
      3 Fee Position Report: Received in the month of each edited receipt = the revised receipt only (old one netted off).
*/
SET NOCOUNT ON;
DECLARE @GroupCode VARCHAR(10) = '01', @BranchCode VARCHAR(10) = '01', @SessionId BIGINT = 0;   -- <- fill in

-- 1 reversal rows of an edit (CancelType 2) that are not on the date of the row they reverse
SELECT r.ReceiptId, r.ReceiptNo, CAST(r.CreatedDate AS DATE) AS ReceiptDate, r.CancelDate,
       COUNT(*) AS RowsOnOtherDate, MIN(CAST(x.TransDate AS DATE)) AS ReversalDate
FROM dbo.V3M_FIN_StudentReceiptMaster r
INNER JOIN dbo.V3M_FIN_FeeHeadLedger x
    ON x.ReceiptId = r.ReceiptId AND x.IsValid = 1 AND x.EnteredVia = 'Pro_V3M_FIN_CancelStudentReceipt' AND x.Narration LIKE 'Reversal (Cancel Receipt %'
WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionId = @SessionId AND r.CancelType = 2
  AND CAST(x.TransDate AS DATE) <> CAST(r.CreatedDate AS DATE)
GROUP BY r.ReceiptId, r.ReceiptNo, r.CreatedDate, r.CancelDate
ORDER BY r.CancelDate DESC;

-- 2-4 reconciliation (students, invoices, receipts that do not match)
EXEC dbo.V3M_FIN_UspGetFeeReconciliation @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionId = @SessionId;

-- 5 money of each month (receipts less reversals) - compare with the Fee Position Report "Received in duration" per month
SELECT YEAR(l.TransDate) AS Yr, MONTH(l.TransDate) AS Mn,
       SUM(CASE WHEN l.TransType IN ('RECV', 'ADJ') OR (l.TransType = 'LF' AND l.CrDr = 'CR') THEN -l.Amount ELSE 0 END) AS ReceivedOnFees,
       SUM(CASE WHEN l.TransType = 'SB' THEN -l.Amount ELSE 0 END) AS AdvanceChange
FROM dbo.V3M_FIN_FeeHeadLedger l
WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
  AND l.RefType = 'STUDENT' AND l.IsValid = 1
GROUP BY YEAR(l.TransDate), MONTH(l.TransDate)
ORDER BY Yr, Mn;
