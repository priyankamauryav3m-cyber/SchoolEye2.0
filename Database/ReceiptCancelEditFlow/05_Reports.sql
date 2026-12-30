/*
    Receipt Cancel / Edit flow - reports (run after 04). Read only objects: no fee data is changed
      V3M_FIN_vwStudentReceiptEditTrail : also the edits made in the same receipt (V3M_FIN_StudentReceiptEdit)
      V3M_FIN_UspGetFeePositionReport   : "advance used" is found per save of a receipt: an edit is posted on its own day
      V3M_FIN_UspGetFeeAuditTrail       : an edit of the same receipt is one RECEIPT_EDIT entry
      V3M_FIN_UspGetFeeEventDetail      : "Receipt edited (same receipt)"
    Text columns use the database collation: some old tables have another one (Msg 457 / 468).
    Everything else is the same as in EditStudentReceipt/05, FeeReports/01, 04, 09.
    Rollback: ReceiptCancelEditFlow_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
--SELECT * FROM dbo.V3M_FIN_vwStudentReceiptEditTrail WHERE GroupCode = '01' AND BranchCode = '01';
CREATE OR ALTER VIEW dbo.V3M_FIN_vwStudentReceiptEditTrail
AS
SELECT old.GroupCode COLLATE DATABASE_DEFAULT AS GroupCode,
       old.BranchCode COLLATE DATABASE_DEFAULT AS BranchCode,
       old.SessionId,
       old.StudentId,
       old.ReceiptId          AS OldReceiptId,
       old.ReceiptNo COLLATE DATABASE_DEFAULT AS OldReceiptNo,
       old.CreatedDate        AS OldReceiptDate,
       old.PaidAmount         AS OldPaidAmount,
       old.PaymentMode COLLATE DATABASE_DEFAULT AS OldPaymentMode,
       old.CancelBy COLLATE DATABASE_DEFAULT AS EditedBy,
       old.CancelDate         AS EditedDate,
       old.EditReason COLLATE DATABASE_DEFAULT AS EditReason,
       rev.ReceiptId          AS NewReceiptId,
       rev.ReceiptNo COLLATE DATABASE_DEFAULT AS NewReceiptNo,
       rev.CreatedDate        AS NewReceiptDate,
       rev.PaidAmount         AS NewPaidAmount,
       rev.PaymentMode COLLATE DATABASE_DEFAULT AS NewPaymentMode,
       ISNULL(rev.PaidAmount, 0) - ISNULL(old.PaidAmount, 0) AS PaidDifference
FROM dbo.V3M_FIN_StudentReceiptMaster old
LEFT JOIN dbo.V3M_FIN_StudentReceiptMaster rev
    ON rev.OriginalReceiptId = old.ReceiptId
   AND rev.GroupCode = old.GroupCode
   AND rev.BranchCode = old.BranchCode
WHERE old.CancelType = 2   -- 2 = Edited: before this change an edit made a new receipt
  AND NOT EXISTS (SELECT 1 FROM dbo.V3M_FIN_StudentReceiptEdit h WHERE h.ReceiptId = old.ReceiptId)
UNION ALL
-- edited in the same receipt: one row per edit
SELECT h.GroupCode COLLATE DATABASE_DEFAULT, h.BranchCode COLLATE DATABASE_DEFAULT, h.SessionId, h.StudentId, h.ReceiptId, h.ReceiptNo COLLATE DATABASE_DEFAULT, h.OldReceiptDate, h.OldPaidAmount, h.OldPaymentMode COLLATE DATABASE_DEFAULT,
       h.EditedBy COLLATE DATABASE_DEFAULT, h.EditedDate, h.EditReason COLLATE DATABASE_DEFAULT, h.ReceiptId, h.ReceiptNo COLLATE DATABASE_DEFAULT, h.NewReceiptDate, h.NewPaidAmount, h.NewPaymentMode COLLATE DATABASE_DEFAULT,
       ISNULL(h.NewPaidAmount, 0) - ISNULL(h.OldPaidAmount, 0)
FROM dbo.V3M_FIN_StudentReceiptEdit h;
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetFeePositionReport
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @FromDate DATE, @ToDate DATE,
    @ClassCode VARCHAR(20) = NULL, @StudentNo VARCHAR(100) = NULL,   -- part of the student no. or name
    @FeeHeadId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @ClassCode = NULLIF(LTRIM(RTRIM(@ClassCode)), ''), @StudentNo = NULLIF(LTRIM(RTRIM(@StudentNo)), ''), @FeeHeadId = NULLIF(@FeeHeadId, 0);

    CREATE TABLE #Std (StudentId BIGINT PRIMARY KEY, ControlNo VARCHAR(50) COLLATE DATABASE_DEFAULT,
                       StudentName VARCHAR(150) COLLATE DATABASE_DEFAULT, ClassSection VARCHAR(100) COLLATE DATABASE_DEFAULT, ClassOrder INT);
    INSERT INTO #Std (StudentId, ControlNo, StudentName, ClassSection, ClassOrder)
    SELECT v.StudentId, MAX(v.ControlNo), MAX(v.StudentName), MAX(v.ClassSection), MAX(v.ClassOrder)
    FROM dbo.vwStudentMiniDetails v
    WHERE v.GroupCode = @GroupCode AND v.BranchCode = @BranchCode AND v.SessionId = @SessionId AND v.StudentId IS NOT NULL
      AND (@ClassCode IS NULL OR v.ClassCode = @ClassCode)
      AND (@StudentNo IS NULL OR CHARINDEX(@StudentNo, v.ControlNo) > 0 OR CHARINDEX(@StudentNo, v.StudentName) > 0)
    GROUP BY v.StudentId;

    SELECT l.TransId, s.StudentId, ISNULL(l.HeadId, 0) AS HeadId, l.Amount, l.TransType, l.MonthNoFor, l.InvoiceId, ISNULL(l.ReceiptId, 0) AS ReceiptId, l.EnteredVia, l.Narration,
           -- dues or late fee cleared from the advance, without a receipt
           CASE WHEN l.TransType = 'ADJ' OR (l.TransType = 'LF' AND l.CrDr = 'CR' AND ISNULL(l.ReceiptId, 0) = 0) THEN 1 ELSE 0 END AS IsAdj,
           CASE WHEN l.TransDate >= @FromDate THEN 1 ELSE 0 END AS InRange,
           CASE WHEN l.TransType = 'SB' THEN 'A' WHEN l.TransType IN ('CON', 'WO') THEN 'C'
                WHEN l.TransType IN ('RECV', 'ADJ') OR (l.TransType = 'LF' AND l.CrDr = 'CR') THEN 'R' ELSE 'D' END AS Kind
    INTO #L
    FROM dbo.V3M_FIN_FeeHeadLedger l
    INNER JOIN #Std s ON l.RefId = CAST(s.StudentId AS VARCHAR(50))
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
      AND l.RefType = 'STUDENT' AND l.IsValid = 1 AND l.TransDate < DATEADD(DAY, 1, @ToDate);

    SELECT s.StudentId, s.ControlNo, s.StudentName, s.ClassSection, x.HeadId, ISNULL(h.FeeHeadName, CONCAT('Fee Head ', x.HeadId)) AS FeeHeadName,
           x.Opening, x.Dues, x.LateFee, x.Concession, x.Received, x.Closing
    FROM (SELECT StudentId, HeadId,
                 SUM(CASE WHEN InRange = 0 THEN Amount ELSE 0 END) AS Opening,
                 SUM(CASE WHEN InRange = 1 AND Kind = 'D' THEN Amount ELSE 0 END) AS Dues,
                 SUM(CASE WHEN InRange = 1 AND Kind = 'D' AND TransType = 'LF' THEN Amount ELSE 0 END) AS LateFee,
                 SUM(CASE WHEN InRange = 1 AND Kind = 'C' THEN -Amount ELSE 0 END) AS Concession,
                 SUM(CASE WHEN InRange = 1 AND Kind = 'R' THEN -Amount ELSE 0 END) AS Received,
                 SUM(Amount) AS Closing
          FROM #L
          WHERE Kind <> 'A' AND (@FeeHeadId IS NULL OR HeadId = @FeeHeadId)
          GROUP BY StudentId, HeadId) x
    INNER JOIN #Std s ON s.StudentId = x.StudentId
    LEFT JOIN dbo.V3M_FIN_MstFeeHead h ON h.FeeHeadId = x.HeadId
    WHERE x.Opening <> 0 OR x.Dues <> 0 OR x.Concession <> 0 OR x.Received <> 0 OR x.Closing <> 0
    ORDER BY s.ClassOrder, s.ClassSection, s.StudentName, s.StudentId, h.FeeHeadName;

    SELECT s.StudentId, s.ControlNo, s.StudentName, s.ClassSection,
           SUM(CASE WHEN l.InRange = 0 THEN -l.Amount ELSE 0 END) AS OpeningAdvance, SUM(-l.Amount) AS ClosingAdvance
    FROM #L l INNER JOIN #Std s ON s.StudentId = l.StudentId
    WHERE l.Kind = 'A'
    GROUP BY s.StudentId, s.ControlNo, s.StudentName, s.ClassSection
    HAVING SUM(CASE WHEN l.InRange = 0 THEN -l.Amount ELSE 0 END) <> 0 OR SUM(-l.Amount) <> 0;

    -- advance rows of a receipt that took money out of the advance (the same receipt can also be cancelled later)
    -- RoundNo: an edit reverses the rows of the receipt and posts it again. A reversal is in the round of the rows it reverses, so a
    -- report that has only the day of the edit takes back the same "advance used" as the day of the receipt had
    SELECT x.TransId
    INTO #Used
    FROM (SELECT r.TransId, r.Kind, SUM(CASE WHEN r.Kind = 'A' AND r.IsRev = 0 THEN r.Amount ELSE 0 END) OVER (PARTITION BY r.ReceiptId, r.RoundNo) AS Used
          FROM (SELECT p.TransId, p.ReceiptId, p.Kind, p.Amount, p.IsRev,
                       SUM(CASE WHEN p.IsRev = 0 AND p.PrevRev = 1 THEN 1 ELSE 0 END) OVER (PARTITION BY p.ReceiptId ORDER BY p.TransId ROWS UNBOUNDED PRECEDING) AS RoundNo
                FROM (SELECT l.TransId, l.ReceiptId, l.Kind, l.Amount, v.IsRev, LAG(v.IsRev, 1, 0) OVER (PARTITION BY l.ReceiptId ORDER BY l.TransId) AS PrevRev
                      FROM #L l
                      CROSS APPLY (SELECT CASE WHEN l.EnteredVia LIKE '%CancelStudentReceipt' THEN 1 ELSE 0 END AS IsRev) v
                      WHERE l.ReceiptId > 0) p) r) x
    WHERE x.Kind = 'A' AND x.Used > 0;

    SELECT s.StudentId, s.ControlNo, s.StudentName, s.ClassSection, -SUM(x.Recv) - SUM(x.AdvUsed) - SUM(x.AdjBack) AS FromReceipts, SUM(x.AdvUsed) + SUM(x.AdjBack) - SUM(x.Adj) AS FromAdvance,
           -SUM(x.Cash) AS CashReceived, SUM(x.Refund) AS Refunded, -SUM(x.Transfer) AS TransferNet
    FROM (SELECT l.StudentId,
                 CASE WHEN l.Kind = 'R' AND l.IsAdj = 0 THEN l.Amount ELSE 0 END AS Recv,
                 CASE WHEN l.IsAdj = 1 THEN l.Amount ELSE 0 END AS Adj,
                 CASE WHEN l.Kind IN ('R', 'A') AND l.ReceiptId > 0 THEN l.Amount ELSE 0 END AS Cash,
                 CASE WHEN l.Kind = 'A' AND u.TransId IS NOT NULL AND l.Narration NOT LIKE 'Cancel Receipt %'
                           AND l.Narration NOT LIKE '%advance of removed fee head' THEN l.Amount ELSE 0 END AS AdvUsed,
                 -- invoice cancelled / reopened / fee head removed: the part that was cleared from the advance
                 CASE WHEN l.TransType = 'RECV' AND l.ReceiptId = 0 THEN -SIGN(l.Amount) * CASE WHEN ABS(l.Amount) < ISNULL(a.Adjusted, 0) THEN ABS(l.Amount) ELSE ISNULL(a.Adjusted, 0) END ELSE 0 END AS AdjBack,
                 CASE WHEN l.Kind = 'A' AND l.EnteredVia = 'V3M_FIN_UspPostAdvanceTransaction' AND l.Narration LIKE 'Advance refund %' THEN l.Amount ELSE 0 END AS Refund,
                 CASE WHEN l.Kind = 'A' AND l.EnteredVia = 'V3M_FIN_UspPostAdvanceTransaction' AND l.Narration LIKE 'Advance transfer %' THEN l.Amount ELSE 0 END AS Transfer
          FROM #L l
          LEFT JOIN #Used u ON u.TransId = l.TransId
          OUTER APPLY (SELECT CASE WHEN SUM(-j.Amount) > 0 THEN SUM(-j.Amount) ELSE 0 END AS Adjusted FROM #L j
                       WHERE l.TransType = 'RECV' AND l.ReceiptId = 0 AND j.IsAdj = 1 AND j.InvoiceId = l.InvoiceId
                         AND j.HeadId = l.HeadId AND j.MonthNoFor = l.MonthNoFor AND j.TransId < l.TransId
                         -- adjusted before the invoice was cancelled and reopened as due: counted with that cancellation
                         AND NOT EXISTS (SELECT 1 FROM #L z WHERE z.InvoiceId = j.InvoiceId AND z.HeadId = j.HeadId AND z.MonthNoFor = j.MonthNoFor AND z.TransType = 'DUE'
                                         AND z.TransId > j.TransId AND z.TransId < l.TransId AND z.Narration LIKE 'Reopen as due %')) a
          WHERE l.InRange = 1 AND @FeeHeadId IS NULL) x
    INNER JOIN #Std s ON s.StudentId = x.StudentId
    GROUP BY s.StudentId, s.ControlNo, s.StudentName, s.ClassSection
    HAVING SUM(x.Recv) <> 0 OR SUM(x.Adj) <> 0 OR SUM(x.Cash) <> 0 OR SUM(x.Refund) <> 0 OR SUM(x.Transfer) <> 0;
END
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
           NULLIF(l.InvoiceId, 0) AS InvoiceId, CAST(ISNULL(NULLIF(l.ReceiptId, 0), n.ReceiptId) AS BIGINT) AS ReceiptId, e.EventType,
           CASE WHEN e.EventType IN ('RECEIPT_CREATE', 'RECEIPT_CANCEL', 'RECEIPT_EDIT') THEN ISNULL(NULLIF(l.ReceiptId, 0), ISNULL(n.ReceiptId, 0))
                WHEN e.EventType LIKE 'ADVANCE%' THEN 0 ELSE ISNULL(l.InvoiceId, 0) END AS DocKey
    INTO #L
    FROM dbo.V3M_FIN_FeeHeadLedger l
    INNER JOIN #Std s ON l.RefId = CAST(s.StudentId AS VARCHAR(50))
    -- rows of a receipt cancel / edit that are on the invoice only ("Edit Receipt SR0001 - amount of cancelled invoice")
    OUTER APPLY (SELECT TOP 1 rm.ReceiptId FROM dbo.V3M_FIN_StudentReceiptMaster rm
                 WHERE ISNULL(l.ReceiptId, 0) = 0 AND l.EnteredVia IN ('Pro_Usp_CancelGeneratedStudentChallan', 'V3M_FIN_UspTakeBackReceived')
                   AND (l.Narration LIKE 'Edit Receipt %' OR l.Narration LIKE 'Cancel Receipt %')
                   AND rm.GroupCode = @GroupCode AND rm.BranchCode = @BranchCode AND rm.StudentId = s.StudentId AND rm.SessionId = @SessionId
                   AND CHARINDEX(' Receipt ' + rm.ReceiptNo COLLATE DATABASE_DEFAULT + ' - ', l.Narration COLLATE DATABASE_DEFAULT) > 0) n
    CROSS APPLY (SELECT CASE
            WHEN n.ReceiptId IS NOT NULL THEN CASE WHEN l.Narration LIKE 'Edit Receipt %' THEN 'RECEIPT_EDIT' ELSE 'RECEIPT_CANCEL' END
            WHEN l.EnteredVia = 'V3M_FIN_UspTakeBackReceived' THEN 'ADVANCE_REVERSAL'
            WHEN l.Narration LIKE 'Reversal (Edit Receipt %' OR l.EnteredVia = 'Pro_V3M_FIN_EditStudentReceipt' THEN 'RECEIPT_EDIT'
            -- posted again by an edit of the same receipt
            WHEN l.ReceiptId > 0 AND l.EnteredVia NOT LIKE '%CancelStudentReceipt'
                 AND EXISTS (SELECT 1 FROM dbo.V3M_FIN_FeeHeadLedger x WHERE x.ReceiptId = l.ReceiptId AND x.TransId < l.TransId
                             AND x.Narration LIKE 'Reversal (Edit Receipt %') THEN 'RECEIPT_EDIT'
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
           CASE WHEN e.EventType = 'RECEIPT_CANCEL' THEN r.Remark COLLATE DATABASE_DEFAULT WHEN e.EventType = 'RECEIPT_EDIT' THEN ISNULL(eh.EditReason COLLATE DATABASE_DEFAULT, r.EditReason COLLATE DATABASE_DEFAULT)
                WHEN r.OriginalReceiptId > 0 THEN r.EditReason COLLATE DATABASE_DEFAULT
                ELSE COALESCE(t.Reason COLLATE DATABASE_DEFAULT, e.Narration COLLATE DATABASE_DEFAULT) END AS Remarks
    INTO #F
    FROM #E e
    INNER JOIN #Std s ON s.StudentId = e.StudentId
    LEFT JOIN dbo.V3M_FIN_StudentReceiptMaster r ON r.ReceiptId = e.ReceiptId AND e.EventType IN ('RECEIPT_CREATE', 'RECEIPT_CANCEL', 'RECEIPT_EDIT')
    -- reason of this edit (a receipt can be edited more than once)
    OUTER APPLY (SELECT TOP 1 x.EditReason FROM dbo.V3M_FIN_StudentReceiptEdit x
                 WHERE e.EventType = 'RECEIPT_EDIT' AND x.ReceiptId = e.ReceiptId
                 ORDER BY ABS(DATEDIFF(SECOND, x.EditedDate, e.RecordedDate))) eh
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
                     OR (e.EventType IN ('RECEIPT_CANCEL', 'RECEIPT_EDIT') AND q.RequestType IN ('RECEIPT_CANCEL', 'RECEIPT_EDIT') AND q.DocumentId = e.ReceiptId)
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
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetFeeEventDetail
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT,
    @StudentId BIGINT, @FromTransId BIGINT, @ToTransId BIGINT
AS
BEGIN
    SET NOCOUNT ON;

    CREATE TABLE #T (Seq INT, TableName VARCHAR(50) COLLATE DATABASE_DEFAULT, Action NVARCHAR(150) COLLATE DATABASE_DEFAULT,
                     DocumentNo VARCHAR(50) COLLATE DATABASE_DEFAULT, Detail NVARCHAR(1000) COLLATE DATABASE_DEFAULT,
                     Debit DECIMAL(18,2), Credit DECIMAL(18,2), RecordedOn DATETIME, DoneBy VARCHAR(100) COLLATE DATABASE_DEFAULT);

    SELECT l.TransId, l.Amount, l.TransType, l.CrDr, NULLIF(l.InvoiceId, 0) AS InvoiceId, CAST(NULLIF(l.ReceiptId, 0) AS BIGINT) AS ReceiptId,
           l.EnteredVia, l.Narration, l.TransBy, ISNULL(l.CreatedDate, l.TransDate) AS RecordedDate
    INTO #L
    FROM dbo.V3M_FIN_FeeHeadLedger l
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
      AND l.RefType = 'STUDENT' AND l.RefId = CAST(@StudentId AS VARCHAR(50)) AND l.IsValid = 1
      AND l.TransId BETWEEN @FromTransId AND @ToTransId;

    IF NOT EXISTS (SELECT 1 FROM #L)
    BEGIN
        SELECT Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy FROM #T;
        RETURN;
    END

    DECLARE @From DATETIME, @To DATETIME;
    SELECT @From = MIN(RecordedDate), @To = MAX(RecordedDate) FROM #L;

    -- 1 fee head ledger, per procedure that posted the rows
    INSERT INTO #T (Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy)
    SELECT 1, 'V3M_FIN_FeeHeadLedger', CONCAT(COUNT(*), ' row(s) posted'), NULL,
           CONCAT('Procedure ', ISNULL(NULLIF(EnteredVia, ''), '-'), ' | TransId ', MIN(TransId), ' - ', MAX(TransId)),
           SUM(CASE WHEN Amount > 0 THEN Amount ELSE 0 END), SUM(CASE WHEN Amount < 0 THEN -Amount ELSE 0 END), MIN(RecordedDate), MAX(TransBy)
    FROM #L
    GROUP BY EnteredVia;

    -- 2 invoices of the rows: dues change of this entry, and the invoice now
    INSERT INTO #T (Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy)
    SELECT 2, 'V3M_FIN_MstInvoice',
           CASE WHEN x.DueChange > 0 THEN 'Dues added' WHEN x.DueChange < 0 THEN 'Dues reduced' ELSE 'No change in dues' END,
           m.InvoiceNo,
           CONCAT('Now ', CASE WHEN m.Ch_Status = 0 THEN 'cancelled' ELSE 'active' END,
                  ' | amount ', CONVERT(VARCHAR(30), CAST(ISNULL(d.Amount, 0) AS MONEY), 1),
                  ' | concession ', CONVERT(VARCHAR(30), CAST(ISNULL(d.Concession, 0) AS MONEY), 1),
                  ' | received ', CONVERT(VARCHAR(30), CAST(ISNULL(d.Received, 0) AS MONEY), 1),
                  ' | due ', CONVERT(VARCHAR(30), CAST(CASE WHEN m.Ch_Status = 0 THEN 0 ELSE ISNULL(d.Due, 0) END AS MONEY), 1)),
           CASE WHEN x.DueChange > 0 THEN x.DueChange ELSE 0 END, CASE WHEN x.DueChange < 0 THEN -x.DueChange ELSE 0 END, x.RecordedOn, x.DoneBy
    FROM (SELECT InvoiceId, SUM(CASE WHEN TransType <> 'SB' THEN Amount ELSE 0 END) AS DueChange, MIN(RecordedDate) AS RecordedOn, MAX(TransBy) AS DoneBy
          FROM #L WHERE InvoiceId IS NOT NULL GROUP BY InvoiceId) x
    INNER JOIN dbo.V3M_FIN_MstInvoice m ON m.InvoiceId = x.InvoiceId AND m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode
    OUTER APPLY (SELECT SUM(i.Amount) AS Amount, SUM(ISNULL(i.Concession, 0) + ISNULL(i.WaiveOff, 0)) AS Concession, SUM(ISNULL(i.ReceivedAmt, 0)) AS Received,
                        SUM(i.Amount - ISNULL(i.Concession, 0) - ISNULL(i.WaiveOff, 0) - ISNULL(i.ReceivedAmt, 0)) AS Due
                 FROM dbo.V3M_FIN_DetInvoice i WHERE i.InvoiceId = m.InvoiceId) d;

    -- 3 receipts of the rows: money of this entry (credit = received / kept as advance), and the receipt now
    INSERT INTO #T (Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy)
    SELECT 3, 'V3M_FIN_StudentReceiptMaster',
           CASE WHEN x.IsEditEntry = 1 THEN CASE WHEN r.Valid = 1 THEN 'Receipt edited (same receipt)' ELSE 'Receipt edited, cancelled now' END
                WHEN r.Valid = 1 THEN CASE WHEN r.OriginalReceiptId > 0 THEN 'Receipt issued by edit' ELSE 'Receipt active' END
                WHEN r.CancelType = 2 THEN 'Receipt replaced by edit'
                WHEN r.CancelSettlement = 1 THEN 'Receipt cancelled, amount kept as advance'
                ELSE 'Receipt cancelled' END,
           r.ReceiptNo,
           CONCAT('Paid ', CONVERT(VARCHAR(30), CAST(ISNULL(r.PaidAmount, 0) AS MONEY), 1), ' on ', CONVERT(VARCHAR(10), r.CreatedDate, 105),
                  CASE WHEN r.OriginalReceiptId > 0 THEN CONCAT(' | edit of ', o.ReceiptNo COLLATE DATABASE_DEFAULT) END,
                  CASE WHEN NULLIF(LTRIM(RTRIM(r.EditReason)), '') IS NOT NULL THEN CONCAT(' | reason: ', r.EditReason COLLATE DATABASE_DEFAULT) END,
                  CASE WHEN r.Valid <> 1 AND NULLIF(LTRIM(RTRIM(r.Remark)), '') IS NOT NULL THEN CONCAT(' | remark: ', r.Remark COLLATE DATABASE_DEFAULT) END),
           CASE WHEN x.Money < 0 THEN -x.Money ELSE 0 END, CASE WHEN x.Money > 0 THEN x.Money ELSE 0 END, x.RecordedOn, x.DoneBy
    FROM (SELECT ReceiptId, SUM(CASE WHEN TransType IN ('RECV', 'ADJ', 'SB') OR (TransType = 'LF' AND CrDr = 'CR') THEN -Amount ELSE 0 END) AS Money,
                 MIN(RecordedDate) AS RecordedOn, MAX(TransBy) AS DoneBy, MAX(CASE WHEN Narration LIKE 'Reversal (Edit Receipt %' THEN 1 ELSE 0 END) AS IsEditEntry
          FROM #L WHERE ReceiptId IS NOT NULL GROUP BY ReceiptId) x
    INNER JOIN dbo.V3M_FIN_StudentReceiptMaster r ON r.ReceiptId = x.ReceiptId AND r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode
    LEFT JOIN dbo.V3M_FIN_StudentReceiptMaster o ON o.ReceiptId = r.OriginalReceiptId AND r.OriginalReceiptId > 0;

    -- 4 student advance: change of this entry, after it (ledger) and now (balance table)
    IF EXISTS (SELECT 1 FROM #L WHERE TransType = 'SB')
    BEGIN
        DECLARE @Change DECIMAL(18,2), @After DECIMAL(18,2), @Now DECIMAL(18,2);
        SELECT @Change = SUM(-Amount) FROM #L WHERE TransType = 'SB';
        SELECT @After = ISNULL(SUM(-l.Amount), 0)
        FROM dbo.V3M_FIN_FeeHeadLedger l
        WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
          AND l.RefType = 'STUDENT' AND l.RefId = CAST(@StudentId AS VARCHAR(50)) AND l.IsValid = 1 AND l.TransType = 'SB' AND l.TransId <= @ToTransId;
        SELECT @Now = ISNULL(SUM(-b.Balance), 0)
        FROM dbo.V3M_Fin_StudentBalance b
        WHERE b.GroupCode = @GroupCode AND b.BranchCode = @BranchCode AND b.SessionId = @SessionId AND b.StudentId = @StudentId AND b.IsValid = 1;

        INSERT INTO #T (Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy)
        SELECT 4, 'V3M_Fin_StudentBalance', CASE WHEN @Change >= 0 THEN 'Advance added' ELSE 'Advance used' END, NULL,
               CONCAT('Advance after this entry ', CONVERT(VARCHAR(30), CAST(@After AS MONEY), 1), ' | advance now ', CONVERT(VARCHAR(30), CAST(@Now AS MONEY), 1)),
               CASE WHEN @Change < 0 THEN -@Change ELSE 0 END, CASE WHEN @Change > 0 THEN @Change ELSE 0 END, @From,
               (SELECT MAX(TransBy) FROM #L WHERE TransType = 'SB');
    END

    -- 5 advance voucher named in the rows ("ATR00012 - ...")
    SELECT t.AdvanceTransId, t.VoucherNo, t.TransType, t.StudentId, t.ToStudentId, t.Amount, t.PaymentMode, t.PaymentRef, t.Reason, t.RequestKey,
           t.CreatedBy, t.CreatedDate
    INTO #V
    FROM dbo.V3M_FIN_AdvanceTransaction t
    WHERE t.GroupCode = @GroupCode AND t.BranchCode = @BranchCode AND (t.StudentId = @StudentId OR t.ToStudentId = @StudentId)
      AND EXISTS (SELECT 1 FROM #L l WHERE CHARINDEX(t.VoucherNo COLLATE DATABASE_DEFAULT + ' - ', l.Narration COLLATE DATABASE_DEFAULT) > 0);

    INSERT INTO #T (Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy)
    SELECT 5, 'V3M_FIN_AdvanceTransaction',
           CASE v.TransType WHEN 'TRANSFER' THEN CASE WHEN v.StudentId = @StudentId THEN 'Advance transferred out' ELSE 'Advance transferred in' END
                            WHEN 'REFUND' THEN 'Advance refunded' ELSE 'Advance adjustment reversed' END,
           v.VoucherNo,
           CONCAT(v.Reason COLLATE DATABASE_DEFAULT,
                  CASE WHEN v.TransType = 'TRANSFER' THEN CONCAT(' | ', CASE WHEN v.StudentId = @StudentId THEN 'to ' ELSE 'from ' END,
                       ISNULL((SELECT TOP 1 CONCAT(s.ControlNo COLLATE DATABASE_DEFAULT, ' ', s.StudentName COLLATE DATABASE_DEFAULT) FROM dbo.vwStudentMiniDetails s
                               WHERE s.StudentId = CASE WHEN v.StudentId = @StudentId THEN v.ToStudentId ELSE v.StudentId END
                                 AND s.GroupCode = @GroupCode AND s.BranchCode = @BranchCode AND s.SessionId = @SessionId), '-')) END,
                  CASE WHEN NULLIF(v.PaymentMode, '') IS NOT NULL THEN CONCAT(' | ', v.PaymentMode, CASE WHEN NULLIF(v.PaymentRef, '') IS NOT NULL THEN CONCAT(' ', v.PaymentRef) END) END),
           CASE WHEN v.StudentId = @StudentId THEN v.Amount ELSE 0 END, CASE WHEN v.StudentId = @StudentId THEN 0 ELSE v.Amount END, v.CreatedDate, v.CreatedBy
    FROM #V v;

    -- 6 approval request completed with this entry: the documents of the rows (or the original receipt of an edit), or the voucher's request
    INSERT INTO #T (Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy)
    SELECT 6, 'V3M_FIN_ApprovalRequest', CONCAT(REPLACE(q.RequestType, '_', ' '), ' - ', q.Status), q.DocumentNo,
           CONCAT('Request ', q.RequestId, ' by ', ISNULL(q.MakerName, '-'), ' on ', CONVERT(VARCHAR(16), q.CreatedDate, 120),
                  ' | checked by ', ISNULL(q.CheckerName, '-'), ' on ', ISNULL(CONVERT(VARCHAR(16), q.DecidedDate, 120), '-'),
                  CASE WHEN NULLIF(q.Reason, '') IS NOT NULL THEN CONCAT(' | reason: ', q.Reason) END,
                  CASE WHEN NULLIF(q.CheckerRemarks, '') IS NOT NULL THEN CONCAT(' | remarks: ', q.CheckerRemarks) END),
           0, 0, ISNULL(q.CompletedDate, q.DecidedDate), q.CheckerName
    FROM dbo.V3M_FIN_ApprovalRequest q
    WHERE q.GroupCode = @GroupCode AND q.BranchCode = @BranchCode
      AND (q.RequestId IN (SELECT TRY_CAST(SUBSTRING(v.RequestKey, 10, 20) AS BIGINT) FROM #V v WHERE v.RequestKey LIKE 'APPROVAL-%')
           OR (q.StudentId = @StudentId AND q.Status = 'COMPLETED'
               AND (q.DocumentId IN (SELECT InvoiceId FROM #L WHERE InvoiceId IS NOT NULL)
                    OR q.DocumentId IN (SELECT ReceiptId FROM #L WHERE ReceiptId IS NOT NULL)
                    OR q.DocumentId IN (SELECT r.OriginalReceiptId FROM dbo.V3M_FIN_StudentReceiptMaster r
                                        WHERE r.ReceiptId IN (SELECT ReceiptId FROM #L WHERE ReceiptId IS NOT NULL) AND r.OriginalReceiptId > 0))
               AND @From <= DATEADD(SECOND, 2, ISNULL(q.CompletedDate, q.DecidedDate)) AND @To >= DATEADD(SECOND, -2, q.DecidedDate)));

    SELECT Seq, TableName, Action, DocumentNo, Detail, Debit, Credit, RecordedOn, DoneBy
    FROM #T
    ORDER BY Seq, RecordedOn, DocumentNo;
END
GO
