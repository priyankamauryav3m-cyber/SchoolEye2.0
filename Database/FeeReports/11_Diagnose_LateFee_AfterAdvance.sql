/*
    11 - READ ONLY check: late fee charged on a part payment after advance adjust
    Case    : advance 3000, Q2 invoice 18000, late fee 400, cash 14400 -> 1000 should stay due,
              but the invoice shows 17400 received AND a late fee invoice shows 400 received.
    Fill    : @GroupCode, @BranchCode, @SessionId, @ControlNo below. Nothing is changed (SELECT only).
    Send    : all result grids + the two definitions at the end (V3M_FIN_CalculateLateFee, Fn_GetStudentBalance).
*/
SET NOCOUNT ON;

DECLARE @GroupCode VARCHAR(20) = '01',
        @BranchCode VARCHAR(20) = '01',
        @SessionId BIGINT = 0,              -- fill
        @ControlNo VARCHAR(50) = '';        -- fill: student's control no.

DECLARE @StudentId BIGINT =
    (SELECT TOP 1 StudentId FROM vwStudentMiniDetails
     WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND ControlNo = @ControlNo);

SELECT 'Student' AS Part, @StudentId AS StudentId,
       dbo.Fn_GetStudentBalance(@GroupCode, @BranchCode, @SessionId, @StudentId) AS StudentBalance_Fn,
       dbo.V3M_FIN_CalculateLateFee(@GroupCode, @BranchCode, @SessionId, @StudentId, CAST(GETDATE() AS DATE), NULL) AS LateFee_Fn_Today,
       (SELECT Balance FROM V3M_Fin_StudentBalance
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId
          AND StudentId = @StudentId AND IsValid = 1) AS StudentBalance_Table;

-- 1. invoices (PeriodId 0 = late fee invoice, Narration 'Late Fee|<parent invoice ids>|')
SELECT 'Invoices' AS Part, mi.InvoiceId, mi.InvoiceNo, mi.PeriodId, mi.DueDate, mi.CreatedDate,
       mi.TotalAmount, mi.TotalConcession, mi.TotalWaiveOff, mi.ReceivedAmount, mi.Ch_Status, mi.Narration
FROM V3M_FIN_MstInvoice mi
WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode
  AND mi.SessionId = @SessionId AND mi.StudentId = @StudentId
ORDER BY mi.InvoiceId;

SELECT 'Invoice lines' AS Part, d.InvoiceId, d.DetInvoiceId, d.FeeHeadId, d.MonthNo,
       d.Amount, d.Concession, d.WaiveOff, d.ReceivedAmt, d.Status
FROM V3M_FIN_DetInvoice d
INNER JOIN V3M_FIN_MstInvoice mi ON mi.InvoiceId = d.InvoiceId
WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode
  AND mi.SessionId = @SessionId AND mi.StudentId = @StudentId
ORDER BY d.InvoiceId, d.DetInvoiceId;

-- 2. receipts (PaidAmount already includes LateFee)
SELECT 'Receipts' AS Part, rm.ReceiptId, rm.ReceiptNo, rm.CreatedDate, rm.TotalAmount, rm.PaidAmount,
       rm.LateFee, rm.Balance, rm.PaymentMode, rm.Valid
FROM V3M_FIN_StudentReceiptMaster rm
WHERE rm.GroupCode = @GroupCode AND rm.BranchCode = @BranchCode
  AND rm.SessionId = @SessionId AND rm.StudentId = @StudentId
ORDER BY rm.ReceiptId;

SELECT 'Receipt lines' AS Part, rd.ReceiptId, rd.InvoiceId, rd.FeeHeadId, rd.MonthNo, rd.PaidAmount, rd.Valid
FROM V3M_FIN_StudentReceiptDetail rd
INNER JOIN V3M_FIN_StudentReceiptMaster rm ON rm.ReceiptId = rd.ReceiptId
WHERE rm.GroupCode = @GroupCode AND rm.BranchCode = @BranchCode
  AND rm.SessionId = @SessionId AND rm.StudentId = @StudentId
ORDER BY rd.ReceiptId, rd.InvoiceId;

-- 3. fee head ledger (+ due, - received)
SELECT 'Ledger' AS Part, l.CreatedDate, l.TransDate, l.TransType, l.HeadId, l.MonthNoFor, l.Amount,
       l.InvoiceId, l.ReceiptId, l.Narration, l.EnteredVia, l.IsValid
FROM V3M_FIN_FeeHeadLedger l
WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode
  AND l.SessionId = @SessionId AND l.RefType = 'STUDENT' AND l.RefId = @StudentId
ORDER BY l.CreatedDate, l.TransType;

-- 4. which versions are deployed (gate = no late fee while an invoice is unpaid / part paid)
SELECT 'Deployed' AS Part, o.name, o.modify_date,
       CASE WHEN o.name = 'V3M_FIN_InsertLateFeeForReceipt'
            THEN CASE WHEN OBJECT_DEFINITION(o.object_id) LIKE '%Ch_Status IN (1, 2) AND PeriodId <> 0%' THEN 'gate present' ELSE 'GATE MISSING' END
            WHEN o.name = 'V3M_FIN_InsertCounterReceiptDetails'
            THEN CASE WHEN OBJECT_DEFINITION(o.object_id) LIKE '%@SkipReceiptWhenNoCash%' THEN 'FeePhase1 version' ELSE 'OLD VERSION' END
            ELSE '' END AS VersionCheck
FROM sys.objects o
WHERE o.name IN ('V3M_FIN_InsertLateFeeForReceipt', 'V3M_FIN_InsertCounterReceiptDetails',
                 'V3M_FIN_CalculateLateFee', 'Fn_GetStudentBalance', 'V3M_FIN_GeneratedStudentCounterAdjustemntReceipt');

-- 5. definitions not in the repo: copy the text of both and send
EXEC sp_helptext 'dbo.V3M_FIN_CalculateLateFee';
EXEC sp_helptext 'dbo.Fn_GetStudentBalance';
