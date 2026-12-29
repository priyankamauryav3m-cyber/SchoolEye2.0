/*
    READ ONLY. Set the student and run before and after the test (invoice cancel -> adjust -> receipt cancel).
    After the receipt cancel: adjusted invoices are due, no late fee invoice is left for them, and the last result has equal amounts.
*/
SET NOCOUNT ON;
DECLARE @GroupCode VARCHAR(10) = '01', @BranchCode VARCHAR(10) = '01', @SessionId BIGINT = 1043, @StudentId BIGINT = 0;

SELECT InvoiceId, InvoiceNo, PeriodId, Ch_Status, TotalAmount, TotalConcession, TotalWaiveOff, ReceivedAmount, DueDate, Narration   -- Ch_Status 0 cancelled, 1 due, 2 part, 3 paid
FROM dbo.V3M_FIN_MstInvoice
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId ORDER BY InvoiceId;

SELECT ReceiptId, ReceiptNo, PaidAmount, LateFee, Valid, CancelSettlement, CancelDate
FROM dbo.V3M_FIN_StudentReceiptMaster
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId ORDER BY ReceiptId;

SELECT VoucherNo, TransType, InvoiceId, Amount, Reason, CreatedBy, CreatedDate
FROM dbo.V3M_FIN_AdvanceTransaction
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId ORDER BY AdvanceTransId;

SELECT dbo.V3M_FIN_CalculateLateFee(@GroupCode, @BranchCode, @SessionId, @StudentId, '', '') AS LateFeeNow;

-- ledger and tables must agree: LedgerDue = InvoiceDue, LedgerAdvance = BalanceAdvance, LedgerNet = StudentLedgerNet
;WITH L AS (SELECT TransType, Amount FROM dbo.V3M_FIN_FeeHeadLedger
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = CAST(@SessionId AS VARCHAR(20))
              AND RefId = CAST(@StudentId AS VARCHAR(50)) AND RefType = 'STUDENT' AND IsValid = 1)
SELECT (SELECT ISNULL(SUM(Amount), 0) FROM L WHERE TransType <> 'SB') AS LedgerDue,
       (SELECT ISNULL(SUM(d.Amount - ISNULL(d.Concession, 0) - ISNULL(d.WaiveOff, 0) - ISNULL(d.ReceivedAmt, 0)), 0)
        FROM dbo.V3M_FIN_DetInvoice d INNER JOIN dbo.V3M_FIN_MstInvoice m ON m.InvoiceId = d.InvoiceId
        WHERE m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode AND m.SessionId = @SessionId AND m.StudentId = @StudentId AND m.Ch_Status > 0) AS InvoiceDue,
       (SELECT ISNULL(SUM(-Amount), 0) FROM L WHERE TransType = 'SB') AS LedgerAdvance,
       (SELECT ISNULL(SUM(-Balance), 0) FROM dbo.V3M_Fin_StudentBalance
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId AND IsValid = 1) AS BalanceAdvance,
       (SELECT ISNULL(SUM(Amount), 0) FROM L WHERE TransType <> 'WO') AS LedgerNet,
       (SELECT ISNULL(SUM(Amount), 0) FROM dbo.V3M_FIN_StudentLedger
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId) AS StudentLedgerNet;
GO
