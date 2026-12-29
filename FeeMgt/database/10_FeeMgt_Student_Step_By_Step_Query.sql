/* =====================================================================
   SchoolEye 2.0 - FeeMgt: one student, step by step, from FEE_FeeHeadLedger
   READ ONLY on the fee tables (only the temp table #L is written). Change @StudentNo and run.

   Result 1 : totals, one line for each kind of transaction
   Result 2 : every step in the order it was done, with running due and advance
   Result 3 : every challan - demand, cancelled, paid, due

   Received  = money taken on receipts. Cancelling a CHALLAN does not change it,
               cancelling or reducing a RECEIPT does (line "Receipt cancelled / reduced").
   ===================================================================== */
SET NOCOUNT ON;
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027',
        @StudentNo VARCHAR(20) = 'S1804260002';

DROP TABLE IF EXISTS #L;

-- Dr = DR plus, CR minus.  Cr = CR plus, DR minus.
-- OrigType = the transaction that this row reverses (if any)
SELECT l.TransId, l.FinancialEventId, l.TransDate, l.ChallanId, l.ReceiptId, l.Bucket, l.TransType, l.SourceDocumentType,
       l.ReversalOfTransId, o.TransType AS OrigType,
       CASE l.CrDr WHEN 'DR' THEN l.Amount ELSE -l.Amount END AS Dr,
       CASE l.CrDr WHEN 'CR' THEN l.Amount ELSE -l.Amount END AS Cr,
       CAST(0 AS DECIMAL(14,2)) AS MoneyIn, CAST(0 AS DECIMAL(14,2)) AS MoneyBack
INTO #L
FROM dbo.FEE_FeeHeadLedger l
LEFT JOIN dbo.FEE_FeeHeadLedger o ON o.TransId = l.ReversalOfTransId
WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = @SessionFor AND l.RefId = @StudentNo;

-- Receipt money of each step: plus = received, minus = receipt cancelled / reduced (kept on one row of the step)
;WITH m AS (
    SELECT FinancialEventId, MIN(TransId) AS TransId, SUM(Cr) AS Net
    FROM #L
    WHERE TransType NOT IN ('DEMAND','DEMAND_ADD','DEMAND_REV','ADV_REFUND','ADV_TRANSFER_IN','ADV_TRANSFER_OUT')
    GROUP BY FinancialEventId
)
UPDATE l SET MoneyIn   = CASE WHEN m.Net > 0 THEN  m.Net ELSE 0 END,
             MoneyBack = CASE WHEN m.Net < 0 THEN -m.Net ELSE 0 END
FROM #L l JOIN m ON m.TransId = l.TransId;

-- 1) Totals
;WITH t AS (
    SELECT
      ISNULL(SUM(CASE WHEN TransType IN ('DEMAND','DEMAND_ADD') THEN Dr ELSE 0 END), 0)                           AS Demand,
      ISNULL(SUM(CASE WHEN TransType = 'DEMAND_REV' THEN Cr ELSE 0 END), 0)                                       AS DemandCancel,
      ISNULL(SUM(MoneyIn), 0) AS Received,
      ISNULL(SUM(MoneyBack), 0) AS ReceiptCancel,
      ISNULL(SUM(CASE WHEN Bucket = 'HEAD' AND (TransType IN ('RECV_ALLOC','RECV_REALLOC','ALLOC_REL')
                        OR (TransType = 'RCPT_CORR_DOWN' AND ISNULL(OrigType,'') <> 'ADV_ALLOC')) THEN Cr ELSE 0 END), 0) AS PaidByReceipt,
      ISNULL(SUM(CASE WHEN Bucket = 'HEAD' AND (TransType IN ('ADV_ALLOC','ADV_ALLOC_REV')
                        OR (TransType = 'RCPT_CORR_DOWN' AND OrigType = 'ADV_ALLOC')) THEN Cr ELSE 0 END), 0)      AS PaidByAdvance,
      ISNULL(SUM(CASE WHEN TransType = 'ADV_REFUND' THEN Dr ELSE 0 END), 0)                                       AS Refund,
      ISNULL(SUM(CASE WHEN TransType IN ('ADV_TRANSFER_IN','ADV_TRANSFER_OUT') THEN Cr ELSE 0 END), 0)            AS TransferNet,
      ISNULL(SUM(CASE WHEN Bucket = 'HEAD' THEN Dr ELSE 0 END), 0)                                                AS Due,
      ISNULL(SUM(CASE WHEN Bucket = 'ADV'  THEN Cr ELSE 0 END), 0)                                                AS Advance
    FROM #L
)
SELECT v.SNo, v.Particular, v.Amount
FROM t CROSS APPLY (VALUES
      ( 1, 'Demand (challans made)',                          t.Demand),
      ( 2, 'Demand cancelled / reduced',                      t.DemandCancel),
      ( 3, 'Net demand (1 - 2)',                              t.Demand - t.DemandCancel),
      ( 4, 'Received on receipts',                            t.Received),
      ( 5, 'Receipt cancelled / reduced',                     t.ReceiptCancel),
      ( 6, 'Net received (4 - 5)',                            t.Received - t.ReceiptCancel),
      ( 7, 'Fee paid directly by receipt, now',               t.PaidByReceipt),
      ( 8, 'Fee adjusted from advance, now',                  t.PaidByAdvance),
      ( 9, 'Advance refunded',                                t.Refund),
      (10, 'Advance transferred in (+) / out (-)',            t.TransferNet),
      (11, 'DUE (3 - 7 - 8)',                                 t.Due),
      (12, 'ADVANCE BALANCE (6 - 7 - 8 - 9 + 10)',            t.Advance),
      (13, 'Difference (must be 0)',  ABS(t.Due - (t.Demand - t.DemandCancel - t.PaidByReceipt - t.PaidByAdvance))
                                    + ABS(t.Advance - (t.Received - t.ReceiptCancel - t.PaidByReceipt - t.PaidByAdvance - t.Refund + t.TransferNet)))
     ) v (SNo, Particular, Amount)
ORDER BY v.SNo;

-- 2) Step by step
;WITH e AS (
    SELECT FinancialEventId, MIN(TransDate) AS TransDate, MIN(SourceDocumentType) AS Step,
           ISNULL(SUM(CASE WHEN TransType IN ('DEMAND','DEMAND_ADD') THEN Dr ELSE 0 END), 0)              AS Demand,
           ISNULL(SUM(CASE WHEN TransType = 'DEMAND_REV' THEN Cr ELSE 0 END), 0)                          AS DemandCancelled,
           ISNULL(SUM(MoneyIn), 0) AS Received,
           ISNULL(SUM(MoneyBack), 0) AS ReceiptCancelled,
           ISNULL(SUM(CASE WHEN TransType IN ('ADV_ALLOC','ADV_ALLOC_REV') THEN Cr ELSE 0 END), 0)        AS AdjustedFromAdvance,
           ISNULL(SUM(CASE WHEN TransType = 'ADV_REFUND' THEN Dr ELSE 0 END), 0)                          AS Refund,
           ISNULL(SUM(CASE WHEN Bucket = 'HEAD' THEN Dr ELSE 0 END), 0)                                   AS DueChange,
           ISNULL(SUM(CASE WHEN Bucket = 'ADV'  THEN Cr ELSE 0 END), 0)                                   AS AdvanceChange
    FROM #L GROUP BY FinancialEventId
)
SELECT ROW_NUMBER() OVER (ORDER BY FinancialEventId) AS StepNo, TransDate, Step,
       Demand, DemandCancelled, Received, ReceiptCancelled, AdjustedFromAdvance, Refund, DueChange, AdvanceChange,
       SUM(DueChange)     OVER (ORDER BY FinancialEventId ROWS UNBOUNDED PRECEDING) AS RunningDue,
       SUM(AdvanceChange) OVER (ORDER BY FinancialEventId ROWS UNBOUNDED PRECEDING) AS RunningAdvance
FROM e ORDER BY FinancialEventId;

-- 3) Challan wise
SELECT c.ChallanNo, c.Status,
       ISNULL(SUM(CASE WHEN l.TransType IN ('DEMAND','DEMAND_ADD') THEN l.Dr ELSE 0 END), 0)                  AS Demand,
       ISNULL(SUM(CASE WHEN l.TransType = 'DEMAND_REV' THEN l.Cr ELSE 0 END), 0)                              AS DemandCancelled,
       ISNULL(SUM(CASE WHEN l.TransType NOT IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN l.Cr ELSE 0 END), 0) AS PaidNow,
       ISNULL(SUM(l.Dr), 0)                                                                            AS Due
FROM #L l
JOIN dbo.FEE_Challan c ON c.ChallanId = l.ChallanId
WHERE l.Bucket = 'HEAD'
GROUP BY c.ChallanId, c.ChallanNo, c.Status
ORDER BY c.ChallanId;

DROP TABLE #L;
