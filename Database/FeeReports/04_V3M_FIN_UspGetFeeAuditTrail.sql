/*
    V3M_FIN_UspGetFeeAuditTrail - Fee reports, read only
    One row per fee entry (invoice made / edited / cancelled / reopened, receipt made / edited / cancelled, advance, concession),
    built from the rows it posted in V3M_FIN_FeeHeadLedger: ledger rows of one student that follow each other, of the same work and
    document, are one entry. FirstTransId - LastTransId gives its ledger rows (V3M_FIN_UspGetFeeTransactionList).
    ApprovedBy: approval request of the same document that was completed at that time, or the request of the advance voucher.
      DueChange     = what the entry added to (+) or took off (-) the student's dues
      AdvanceChange = what it added to (+) or took off (-) the student's advance
    The dates are the dates the entry was recorded (a back dated receipt is found on the day it was made).
    Caller  : StudentInvoiceService.GetFeeAuditTrail. Rollback: FeeReports_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetFeeAuditTrail
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @FromDate DATE, @ToDate DATE,
    @StudentNo VARCHAR(100) = NULL,   -- part of the student no. or name
    @EventType VARCHAR(30) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @StudentNo = NULLIF(LTRIM(RTRIM(@StudentNo)), ''), @EventType = NULLIF(LTRIM(RTRIM(@EventType)), '');

    CREATE TABLE #Std (StudentId BIGINT PRIMARY KEY, ControlNo VARCHAR(50) COLLATE DATABASE_DEFAULT,
                       StudentName VARCHAR(150) COLLATE DATABASE_DEFAULT, ClassSection VARCHAR(100) COLLATE DATABASE_DEFAULT);
    INSERT INTO #Std (StudentId, ControlNo, StudentName, ClassSection)
    SELECT v.StudentId, MAX(v.ControlNo), MAX(v.StudentName), MAX(v.ClassSection)
    FROM dbo.vwStudentMiniDetails v
    WHERE v.GroupCode = @GroupCode AND v.BranchCode = @BranchCode AND v.SessionId = @SessionId AND v.StudentId IS NOT NULL
      AND (@StudentNo IS NULL OR CHARINDEX(@StudentNo, v.ControlNo) > 0 OR CHARINDEX(@StudentNo, v.StudentName) > 0)
    GROUP BY v.StudentId;

    SELECT l.TransId, s.StudentId, l.Amount, l.TransType, l.Narration, l.TransBy, l.TransDate, ISNULL(l.CreatedDate, l.TransDate) AS RecordedDate,
           -- some rows have only a date, no time: they belong to the row before / after them
           CASE WHEN l.CreatedDate IS NULL AND CAST(l.TransDate AS TIME) = '00:00' THEN 0 ELSE 1 END AS HasTime,
           NULLIF(l.InvoiceId, 0) AS InvoiceId, CAST(NULLIF(l.ReceiptId, 0) AS BIGINT) AS ReceiptId, e.EventType,
           CASE WHEN e.EventType IN ('RECEIPT_CREATE', 'RECEIPT_CANCEL') THEN ISNULL(l.ReceiptId, 0)
                WHEN e.EventType LIKE 'ADVANCE%' THEN 0 ELSE ISNULL(l.InvoiceId, 0) END AS DocKey
    INTO #L
    FROM dbo.V3M_FIN_FeeHeadLedger l
    INNER JOIN #Std s ON l.RefId = CAST(s.StudentId AS VARCHAR(50))
    CROSS APPLY (SELECT CASE
            WHEN l.EnteredVia = 'V3M_FIN_UspPostAdvanceTransaction' THEN
                 CASE WHEN l.Narration LIKE 'Advance transfer %' THEN 'ADVANCE_TRANSFER' WHEN l.Narration LIKE 'Advance refund %' THEN 'ADVANCE_REFUND' ELSE 'ADVANCE_REVERSAL' END
            WHEN l.EnteredVia LIKE '%CancelStudentReceipt' THEN 'RECEIPT_CANCEL'
            WHEN l.EnteredVia LIKE '%CancelGeneratedStudentChallan' THEN 'INVOICE_CANCEL'
            WHEN l.EnteredVia LIKE '%ReopenStudentChallan' THEN 'INVOICE_REOPEN'
            WHEN l.EnteredVia LIKE '%UspAdjustAdvanceAmount' THEN 'ADVANCE_ADJUST'
            WHEN l.EnteredVia LIKE '%UspAdjustWaiveOffAmount' THEN 'WAIVE_OFF'
            WHEN l.EnteredVia LIKE '%Concession%' THEN 'CONCESSION'
            WHEN l.EnteredVia LIKE '%AddFeeHead%' OR l.EnteredVia LIKE '%RemoveFeeHead%' OR l.EnteredVia LIKE '%RecalculateChallan' THEN 'INVOICE_EDIT'
            WHEN l.ReceiptId > 0 OR l.EnteredVia LIKE '%MiscellaneousReceipt' THEN 'RECEIPT_CREATE'
            -- dues and late fee cleared from the advance on the Fee Collection page, no receipt
            WHEN l.EnteredVia LIKE '%InsertCounterReceiptDetails' OR l.EnteredVia LIKE '%InsertLateFeeForReceipt' THEN 'ADVANCE_ADJUST'
            WHEN l.EnteredVia LIKE '%Challan%' OR l.EnteredVia LIKE '%Invoice%' THEN 'INVOICE_CREATE'
            ELSE 'OTHER' END AS EventType) e
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
      AND l.RefType = 'STUDENT' AND l.IsValid = 1
      AND ISNULL(l.CreatedDate, l.TransDate) >= @FromDate AND ISNULL(l.CreatedDate, l.TransDate) < DATEADD(DAY, 1, @ToDate)
    OPTION (RECOMPILE);

    ;WITH M AS
    (
        SELECT *, CASE WHEN LAG(EventType) OVER (PARTITION BY StudentId ORDER BY TransId) = EventType
                        AND LAG(DocKey) OVER (PARTITION BY StudentId ORDER BY TransId) = DocKey
                        AND ISNULL(LAG(TransBy) OVER (PARTITION BY StudentId ORDER BY TransId), '') = ISNULL(TransBy, '')
                        -- the same work again on the same document later is another entry
                        AND (EventType IN ('RECEIPT_CREATE', 'RECEIPT_CANCEL', 'INVOICE_CREATE')
                             OR HasTime = 0 OR LAG(HasTime) OVER (PARTITION BY StudentId ORDER BY TransId) = 0
                             OR ABS(DATEDIFF(SECOND, LAG(RecordedDate) OVER (PARTITION BY StudentId ORDER BY TransId), RecordedDate)) <= 5)
                        AND (EventType NOT IN ('ADVANCE_TRANSFER', 'ADVANCE_REFUND', 'ADVANCE_REVERSAL')
                             OR LAG(Narration) OVER (PARTITION BY StudentId ORDER BY TransId) = Narration)
                       THEN 0 ELSE 1 END AS IsNew
        FROM #L
    ), G AS
    (
        SELECT *, SUM(IsNew) OVER (PARTITION BY StudentId ORDER BY TransId ROWS UNBOUNDED PRECEDING) AS Grp FROM M
    )
    SELECT StudentId, EventType, MIN(TransId) AS FirstTransId, MAX(TransId) AS LastTransId, MAX(RecordedDate) AS RecordedDate, MAX(TransDate) AS TransDate,
           MAX(InvoiceId) AS InvoiceId, COUNT(DISTINCT InvoiceId) AS Invoices, MAX(ReceiptId) AS ReceiptId, MAX(TransBy) AS TransBy,
           SUM(CASE WHEN TransType <> 'SB' THEN Amount ELSE 0 END) AS DueChange, SUM(CASE WHEN TransType = 'SB' THEN -Amount ELSE 0 END) AS AdvanceChange,
           MAX(CASE WHEN EventType LIKE 'ADVANCE[_][TR]%' OR EventType IN ('INVOICE_CANCEL', 'INVOICE_REOPEN', 'INVOICE_EDIT')
                    THEN CASE WHEN Narration LIKE '%-RECV' THEN LEFT(Narration, LEN(Narration) - 5) WHEN Narration LIKE '%-DUE' OR Narration LIKE '%-CON' THEN LEFT(Narration, LEN(Narration) - 4) ELSE Narration END END) AS Narration
    INTO #E
    FROM G GROUP BY StudentId, Grp, EventType;

    SELECT CASE WHEN e.EventType = 'RECEIPT_CREATE' AND r.OriginalReceiptId > 0 THEN 'RECEIPT_EDIT'
                WHEN e.EventType = 'RECEIPT_CANCEL' AND r.CancelType = 2 THEN 'RECEIPT_EDIT' ELSE e.EventType END AS EventType,
           e.StudentId, s.ControlNo, s.StudentName, s.ClassSection, e.FirstTransId, e.LastTransId, e.RecordedDate, e.TransDate,
           COALESCE(t.VoucherNo COLLATE DATABASE_DEFAULT, r.ReceiptNo COLLATE DATABASE_DEFAULT, i.InvoiceNo COLLATE DATABASE_DEFAULT) AS DocumentNo, e.DueChange, e.AdvanceChange, e.TransBy,
           ISNULL(av.CheckerName, ad.CheckerName) AS ApprovedBy,
           CASE WHEN e.EventType = 'RECEIPT_CANCEL' THEN r.Remark COLLATE DATABASE_DEFAULT WHEN r.OriginalReceiptId > 0 THEN r.EditReason COLLATE DATABASE_DEFAULT
                ELSE COALESCE(t.Reason COLLATE DATABASE_DEFAULT, e.Narration COLLATE DATABASE_DEFAULT) END AS Remarks
    INTO #F
    FROM #E e
    INNER JOIN #Std s ON s.StudentId = e.StudentId
    LEFT JOIN dbo.V3M_FIN_StudentReceiptMaster r ON r.ReceiptId = e.ReceiptId AND e.EventType IN ('RECEIPT_CREATE', 'RECEIPT_CANCEL')
    LEFT JOIN dbo.V3M_FIN_MstInvoice i ON i.InvoiceId = e.InvoiceId AND e.Invoices = 1
    OUTER APPLY (SELECT TOP 1 x.VoucherNo, x.Reason, x.RequestKey FROM dbo.V3M_FIN_AdvanceTransaction x
                 WHERE e.EventType IN ('ADVANCE_TRANSFER', 'ADVANCE_REFUND', 'ADVANCE_REVERSAL')
                   AND x.GroupCode = @GroupCode AND x.BranchCode = @BranchCode AND (x.StudentId = e.StudentId OR x.ToStudentId = e.StudentId)
                   AND CHARINDEX(x.VoucherNo COLLATE DATABASE_DEFAULT + ' - ', e.Narration COLLATE DATABASE_DEFAULT) > 0) t
    OUTER APPLY (SELECT q.CheckerName FROM dbo.V3M_FIN_ApprovalRequest q
                 WHERE t.RequestKey LIKE 'APPROVAL-%' AND q.RequestId = TRY_CAST(SUBSTRING(t.RequestKey, 10, 20) AS BIGINT)
                   AND q.GroupCode = @GroupCode AND q.BranchCode = @BranchCode) av
    OUTER APPLY (SELECT TOP 1 q.CheckerName FROM dbo.V3M_FIN_ApprovalRequest q
                 WHERE q.GroupCode = @GroupCode AND q.BranchCode = @BranchCode AND q.StudentId = e.StudentId AND q.Status = 'COMPLETED'
                   AND ((e.EventType = 'INVOICE_CANCEL' AND q.RequestType = 'CHALLAN_CANCEL' AND q.DocumentId = e.InvoiceId)
                     OR (e.EventType = 'INVOICE_REOPEN' AND q.RequestType = 'CHALLAN_REOPEN' AND q.DocumentId = e.InvoiceId)
                     OR (e.EventType IN ('INVOICE_EDIT', 'CONCESSION') AND q.RequestType = 'CHALLAN_EDIT' AND q.DocumentId = e.InvoiceId)
                     OR (e.EventType = 'RECEIPT_CANCEL' AND q.RequestType IN ('RECEIPT_CANCEL', 'RECEIPT_EDIT') AND q.DocumentId = e.ReceiptId)
                     OR (e.EventType = 'RECEIPT_CREATE' AND q.RequestType = 'RECEIPT_EDIT' AND q.DocumentId = r.OriginalReceiptId))
                   AND e.RecordedDate BETWEEN DATEADD(SECOND, -2, q.DecidedDate) AND DATEADD(SECOND, 2, q.CompletedDate)
                 ORDER BY q.RequestId DESC) ad;

    SELECT EventType, StudentId, ControlNo, StudentName, ClassSection, FirstTransId, LastTransId, RecordedDate, TransDate, DocumentNo,
           DueChange, AdvanceChange, TransBy, ApprovedBy, Remarks
    FROM #F
    WHERE @EventType IS NULL OR EventType = @EventType
    ORDER BY LastTransId DESC;   -- the order in which they were saved
END
GO
