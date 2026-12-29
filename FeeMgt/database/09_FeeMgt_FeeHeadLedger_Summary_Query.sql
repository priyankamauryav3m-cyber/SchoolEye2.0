/* =====================================================================
   SchoolEye 2.0 - FeeMgt: student totals from FEE_FeeHeadLedger
   READ ONLY (SELECT only). Set @StudentNo; NULL = all students.

   Bucket must be used together with TransType, because the same TransType can be in both buckets.
   Example: RCPT_CORR_DOWN is in ADV when unused advance is removed, and in HEAD when a paid fee is due again.
     HEAD : DR increases the due,     CR decreases the due
     ADV  : CR increases the advance, DR decreases the advance

   Invoice  = demand less cancelled / reduced demand
   Receipt  = money received less money given back by receipt correction / cancellation
   Due      = Invoice - PaidOnFees
   Advance  = Receipt - PaidOnFees - Refund + TransferNet
   ===================================================================== */
SET NOCOUNT ON;
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027',
        @StudentNo VARCHAR(20) = 'S1804260002';

-- 1) One-line summary per student, checked against the balance table
;WITH x AS (
    SELECT RefId, Bucket, TransType,
           CASE CrDr WHEN 'DR' THEN Amount ELSE -Amount END AS Dr,      -- DR plus,  CR minus
           CASE CrDr WHEN 'CR' THEN Amount ELSE -Amount END AS Cr       -- CR plus,  DR minus
    FROM dbo.FEE_FeeHeadLedger
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor
      AND (@StudentNo IS NULL OR RefId = @StudentNo)
),
s AS (
    SELECT RefId AS StudentNo,
           SUM(CASE WHEN Bucket = 'HEAD' AND TransType IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN Dr ELSE 0 END) AS Invoice,
           SUM(CASE WHEN TransType NOT IN ('DEMAND','DEMAND_ADD','DEMAND_REV','ADV_REFUND','ADV_TRANSFER_IN','ADV_TRANSFER_OUT') THEN Cr ELSE 0 END) AS Receipt,
           SUM(CASE WHEN Bucket = 'HEAD' AND TransType NOT IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN Cr ELSE 0 END) AS PaidOnFees,
           SUM(CASE WHEN TransType = 'ADV_REFUND' THEN Dr ELSE 0 END) AS Refund,
           SUM(CASE WHEN TransType IN ('ADV_TRANSFER_IN','ADV_TRANSFER_OUT') THEN Cr ELSE 0 END) AS TransferNet,
           SUM(CASE WHEN Bucket = 'HEAD' THEN Dr ELSE 0 END) AS Due,
           SUM(CASE WHEN Bucket = 'ADV'  THEN Cr ELSE 0 END) AS Advance
    FROM x GROUP BY RefId
)
SELECT s.StudentNo, s.Invoice, s.Receipt, s.PaidOnFees, s.Refund, s.TransferNet, s.Due, s.Advance,
       CASE WHEN s.Due = b.ReceivableBalance AND s.Advance = b.AdvanceBalance
             AND s.Due = s.Invoice - s.PaidOnFees AND s.Advance = s.Receipt - s.PaidOnFees - s.Refund + s.TransferNet
            THEN 'OK' ELSE 'MISMATCH' END AS CheckStatus
FROM s LEFT JOIN dbo.FEE_StudentBalance b
       ON b.GroupCode = @GroupCode AND b.BranchCode = @BranchCode AND b.SessionFor = @SessionFor AND b.StudentNo = s.StudentNo
ORDER BY s.StudentNo;

-- 2) Due by fee head and month (Total of Due here = Due above)
SELECT RefId AS StudentNo, HeadId, MonthNoFor,
       SUM(CASE WHEN TransType IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN CASE CrDr WHEN 'DR' THEN Amount ELSE -Amount END ELSE 0 END) AS Invoice,
       SUM(CASE WHEN TransType NOT IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN CASE CrDr WHEN 'CR' THEN Amount ELSE -Amount END ELSE 0 END) AS PaidOnFees,
       SUM(CASE CrDr WHEN 'DR' THEN Amount ELSE -Amount END) AS Due
FROM dbo.FEE_FeeHeadLedger
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND Bucket = 'HEAD'
  AND (@StudentNo IS NULL OR RefId = @StudentNo)
GROUP BY RefId, HeadId, MonthNoFor
ORDER BY RefId, MonthNoFor, HeadId;

-- 3) Every transaction with the running due and advance
SELECT TransId, TransDate, RefId AS StudentNo, Bucket, TransType, CrDr, Amount, Narration,
       SUM(CASE WHEN Bucket = 'HEAD' THEN CASE CrDr WHEN 'DR' THEN Amount ELSE -Amount END ELSE 0 END)
           OVER (PARTITION BY RefId ORDER BY TransId ROWS UNBOUNDED PRECEDING) AS RunningDue,
       SUM(CASE WHEN Bucket = 'ADV' THEN CASE CrDr WHEN 'CR' THEN Amount ELSE -Amount END ELSE 0 END)
           OVER (PARTITION BY RefId ORDER BY TransId ROWS UNBOUNDED PRECEDING) AS RunningAdvance
FROM dbo.FEE_FeeHeadLedger
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor
  AND (@StudentNo IS NULL OR RefId = @StudentNo)
ORDER BY RefId, TransId;
