/*
    V3M_FIN_UspGetFeeEventDetail - Fee reports, read only (new procedure, nothing is changed)
    One Fee Audit Trail entry (a student and its ledger rows @FromTransId - @ToTransId): which table it wrote to and what happened there.
    One row per table / document:
      1 V3M_FIN_FeeHeadLedger        : rows posted, per procedure (EnteredVia), debit (+ due / advance used) and credit (- received / advance added)
      2 V3M_FIN_MstInvoice           : each invoice of the rows - dues change of this entry, and the invoice now (status, amount, concession, received, due)
      3 V3M_FIN_StudentReceiptMaster : each receipt of the rows - money of this entry, and the receipt now (active / cancelled / replaced by edit)
      4 V3M_Fin_StudentBalance       : student advance - change of this entry, advance after it (ledger) and now (balance table)
      5 V3M_FIN_AdvanceTransaction   : advance transfer / refund / reversal voucher named in the rows
      6 V3M_FIN_ApprovalRequest      : approval request completed with this entry (maker, checker)
    The invoice / receipt / balance columns show the record as it is now; the ledger rows show exactly what this entry posted.
    Caller  : StudentInvoiceService.GetFeeEventDetail (Fee Audit Trail popup). Rollback: 09_V3M_FIN_UspGetFeeEventDetail_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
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
           CASE WHEN r.Valid = 1 THEN CASE WHEN r.OriginalReceiptId > 0 THEN 'Receipt issued by edit' ELSE 'Receipt active' END
                WHEN r.CancelType = 2 THEN 'Receipt replaced by edit'
                WHEN r.CancelSettlement = 1 THEN 'Receipt cancelled, amount kept as advance'
                ELSE 'Receipt cancelled' END,
           r.ReceiptNo,
           CONCAT('Paid ', CONVERT(VARCHAR(30), CAST(ISNULL(r.PaidAmount, 0) AS MONEY), 1), ' on ', CONVERT(VARCHAR(10), r.CreatedDate, 105),
                  CASE WHEN r.OriginalReceiptId > 0 THEN CONCAT(' | edit of ', o.ReceiptNo) END,
                  CASE WHEN NULLIF(LTRIM(RTRIM(r.EditReason)), '') IS NOT NULL THEN CONCAT(' | reason: ', r.EditReason) END,
                  CASE WHEN r.Valid <> 1 AND NULLIF(LTRIM(RTRIM(r.Remark)), '') IS NOT NULL THEN CONCAT(' | remark: ', r.Remark) END),
           CASE WHEN x.Money < 0 THEN -x.Money ELSE 0 END, CASE WHEN x.Money > 0 THEN x.Money ELSE 0 END, x.RecordedOn, x.DoneBy
    FROM (SELECT ReceiptId, SUM(CASE WHEN TransType IN ('RECV', 'ADJ', 'SB') OR (TransType = 'LF' AND CrDr = 'CR') THEN -Amount ELSE 0 END) AS Money,
                 MIN(RecordedDate) AS RecordedOn, MAX(TransBy) AS DoneBy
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
           CONCAT(v.Reason,
                  CASE WHEN v.TransType = 'TRANSFER' THEN CONCAT(' | ', CASE WHEN v.StudentId = @StudentId THEN 'to ' ELSE 'from ' END,
                       ISNULL((SELECT TOP 1 CONCAT(s.ControlNo, ' ', s.StudentName) FROM dbo.vwStudentMiniDetails s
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
