/* =====================================================================
   13_FeeMgt_Report_Select_Queries.sql
   Har report ki alag SELECT query. READ ONLY: kuch insert / update nahi hota.

   Kaise chalayein (SSMS): jo report chahiye uska block DECLARE se GO ke upar tak select karein aur F5 dabayein.
   Badalne wali cheezein har block ke DECLARE mein hain:
     @StudentNo = NULL matlab sab students, ya 'S1804260001'
     @FromDate / @ToDate = report ka period

   A. SUMMARY
     01 SUMMARY - sab ek line mein
   B. DUE (kitna lena baaki hai)
     02 DUE - student wise
     03 DUE - class wise
     04 DUE - fee head wise
     05 DUE - student + fee head + month
     06 DUE - challan wise (aaj ki sthiti)
     07 DUES RAISED - period mein kitni fee lagi
   C. RECEIVING (kitna paisa aaya). Amount = receipt ki abhi ki rakam, edit / cancel ke baad
     08 RECEIVING - receipt wise list
     09 RECEIVING - payment mode wise
     10 RECEIVING - date wise (day book)
     11 RECEIVING - month wise
     12 RECEIVING - fee head wise
     13 RECEIVING - kis receipt ka paisa kahan laga
   D. ADVANCE
     14 ADVANCE - student wise balance
     15 ADVANCE - kis receipt se bana, kitna bacha (aaj ki sthiti)
     16 ADVANCE ADJUSTMENT - advance se fees kab bhari
   E. EDIT / CANCEL / REFUND
     17 CHALLAN CANCEL / AMEND
     18 RECEIPT EDIT / CANCEL
     19 REFUND
     20 BANK PENDING - cheque clear nahi hua / gateway ka paisa nahi aaya (aaj ki sthiti)
   F. LEDGER AUR CHECK
     21 STUDENT LEDGER - har entry, running due aur advance ke saath
     22 TRIAL BALANCE - GL account wise (@ToDate tak)
     23 CHECK - sab ledger match hain ya nahi (aaj ki sthiti)
   ===================================================================== */
USE FeeMgt;
GO

/* #################### A. SUMMARY #################### */

-- ===== 01. SUMMARY - sab ek line mein =====
-- Opening + Dues - Received = Closing. Aakhri line TOTAL hai.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT CASE WHEN GROUPING(f.RefId) = 1 THEN 'TOTAL' ELSE f.RefId END AS StudentNo, d.StudentName, d.ClassCode, d.Section,
       SUM(CASE WHEN f.Bucket = 'HEAD' AND f.TransDate < @FromDate THEN CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS OpeningDue,
       SUM(CASE WHEN f.Bucket = 'HEAD' AND f.TransDate >= @FromDate AND f.TransType IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS DuesInPeriod,
       SUM(CASE WHEN f.Bucket = 'HEAD' AND f.TransDate >= @FromDate AND f.TransType NOT IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN CASE f.CrDr WHEN 'CR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS ReceivedOnFees,
       SUM(CASE WHEN f.Bucket = 'HEAD' THEN CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS ClosingDue,
       SUM(CASE WHEN f.Bucket = 'ADV' THEN CASE f.CrDr WHEN 'CR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS ClosingAdvance
FROM dbo.FEE_FeeHeadLedger f
LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = f.GroupCode AND d.BranchCode = f.BranchCode AND d.SessionFor = f.SessionFor AND d.StudentNo = f.RefId
WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode AND f.SessionFor = @SessionFor AND (@StudentNo IS NULL OR f.RefId = @StudentNo)
  AND f.TransDate <= @ToDate
GROUP BY GROUPING SETS ((f.RefId, d.StudentName, d.ClassCode, d.Section), ())
ORDER BY GROUPING(f.RefId), d.ClassCode, d.Section, d.StudentName;
GO

/* #################### B. DUE (kitna lena baaki hai) #################### */

-- ===== 02. DUE - student wise =====
-- @ToDate tak ka baaki. Jinka due 0 hai woh nahi aate.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT f.RefId AS StudentNo, d.StudentName, d.ClassCode, d.Section, d.Mobile,
       SUM(CASE WHEN f.TransType IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS Demand,
       SUM(CASE WHEN f.TransType NOT IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN CASE f.CrDr WHEN 'CR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS Received,
       SUM(CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END) AS Due
FROM dbo.FEE_FeeHeadLedger f
LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = f.GroupCode AND d.BranchCode = f.BranchCode AND d.SessionFor = f.SessionFor AND d.StudentNo = f.RefId
LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = f.GroupCode AND m.BranchCode = f.BranchCode AND m.HeadId = f.HeadId
WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode AND f.SessionFor = @SessionFor AND (@StudentNo IS NULL OR f.RefId = @StudentNo)
  AND f.Bucket = 'HEAD' AND f.TransDate <= @ToDate
GROUP BY f.RefId, d.StudentName, d.ClassCode, d.Section, d.Mobile
HAVING SUM(CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END) <> 0
ORDER BY Due DESC;
GO

-- ===== 03. DUE - class wise =====
-- @ToDate tak ka baaki.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT d.ClassCode, d.Section, COUNT(DISTINCT f.RefId) AS Students,
       SUM(CASE WHEN f.TransType IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS Demand,
       SUM(CASE WHEN f.TransType NOT IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN CASE f.CrDr WHEN 'CR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS Received,
       SUM(CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END) AS Due
FROM dbo.FEE_FeeHeadLedger f
LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = f.GroupCode AND d.BranchCode = f.BranchCode AND d.SessionFor = f.SessionFor AND d.StudentNo = f.RefId
LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = f.GroupCode AND m.BranchCode = f.BranchCode AND m.HeadId = f.HeadId
WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode AND f.SessionFor = @SessionFor AND (@StudentNo IS NULL OR f.RefId = @StudentNo)
  AND f.Bucket = 'HEAD' AND f.TransDate <= @ToDate
GROUP BY d.ClassCode, d.Section
HAVING SUM(CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END) <> 0
ORDER BY d.ClassCode, d.Section;
GO

-- ===== 04. DUE - fee head wise =====
-- @ToDate tak ka baaki.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT f.HeadId, ISNULL(m.HeadName, CONCAT('Head ', f.HeadId)) AS HeadName,
       SUM(CASE WHEN f.TransType IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS Demand,
       SUM(CASE WHEN f.TransType NOT IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN CASE f.CrDr WHEN 'CR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS Received,
       SUM(CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END) AS Due
FROM dbo.FEE_FeeHeadLedger f
LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = f.GroupCode AND d.BranchCode = f.BranchCode AND d.SessionFor = f.SessionFor AND d.StudentNo = f.RefId
LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = f.GroupCode AND m.BranchCode = f.BranchCode AND m.HeadId = f.HeadId
WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode AND f.SessionFor = @SessionFor AND (@StudentNo IS NULL OR f.RefId = @StudentNo)
  AND f.Bucket = 'HEAD' AND f.TransDate <= @ToDate
GROUP BY f.HeadId, m.HeadName
HAVING SUM(CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END) <> 0
ORDER BY f.HeadId;
GO

-- ===== 05. DUE - student + fee head + month =====
-- Sabse detail wala due.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT f.RefId AS StudentNo, d.StudentName, ISNULL(m.HeadName, CONCAT('Head ', f.HeadId)) AS HeadName, CHOOSE(f.MonthNoFor, 'Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec') AS FeeMonth,
       SUM(CASE WHEN f.TransType IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS Demand,
       SUM(CASE WHEN f.TransType NOT IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN CASE f.CrDr WHEN 'CR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS Received,
       SUM(CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END) AS Due
FROM dbo.FEE_FeeHeadLedger f
LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = f.GroupCode AND d.BranchCode = f.BranchCode AND d.SessionFor = f.SessionFor AND d.StudentNo = f.RefId
LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = f.GroupCode AND m.BranchCode = f.BranchCode AND m.HeadId = f.HeadId
WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode AND f.SessionFor = @SessionFor AND (@StudentNo IS NULL OR f.RefId = @StudentNo)
  AND f.Bucket = 'HEAD' AND f.TransDate <= @ToDate
GROUP BY f.RefId, d.StudentName, f.HeadId, m.HeadName, f.MonthNoFor
HAVING SUM(CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END) <> 0
ORDER BY f.RefId, (f.MonthNoFor + 8) % 12, f.HeadId;
GO

-- ===== 06. DUE - challan wise (aaj ki sthiti) =====
-- Challan ki date @FromDate se @ToDate. OverdueDays = due date ke baad kitne din.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT c.ChallanNo, c.ChallanDate, c.DueDate, c.StudentNo, d.StudentName, c.Status,
       SUM(o.Demand) AS Demand, SUM(o.PaidFromReceipts) AS PaidByReceipt, SUM(o.PaidFromAdvance) AS PaidByAdvance, SUM(o.Outstanding) AS Due,
       CASE WHEN SUM(o.Outstanding) > 0 AND c.DueDate < CAST(GETDATE() AS DATE) THEN DATEDIFF(DAY, c.DueDate, GETDATE()) ELSE 0 END AS OverdueDays
FROM dbo.FEE_Challan c
JOIN dbo.vw_FEE_ChallanLineOutstanding o ON o.ChallanId = c.ChallanId
LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = c.GroupCode AND d.BranchCode = c.BranchCode AND d.SessionFor = c.SessionFor AND d.StudentNo = c.StudentNo
WHERE c.GroupCode = @GroupCode AND c.BranchCode = @BranchCode AND c.SessionFor = @SessionFor AND (@StudentNo IS NULL OR c.StudentNo = @StudentNo)
  AND c.ChallanDate BETWEEN @FromDate AND @ToDate
GROUP BY c.ChallanId, c.ChallanNo, c.ChallanDate, c.DueDate, c.StudentNo, d.StudentName, c.Status
ORDER BY c.ChallanId;
GO

-- ===== 07. DUES RAISED - period mein kitni fee lagi =====
-- Raised = nayi demand, Reduced = challan cancel / amend se kam hui.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT f.RefId AS StudentNo, d.StudentName, ISNULL(m.HeadName, CONCAT('Head ', f.HeadId)) AS HeadName,
       SUM(CASE WHEN f.TransType IN ('DEMAND','DEMAND_ADD') THEN CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS Raised,
       SUM(CASE WHEN f.TransType = 'DEMAND_REV' THEN CASE f.CrDr WHEN 'CR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS Reduced,
       SUM(CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END) AS NetDues
FROM dbo.FEE_FeeHeadLedger f
LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = f.GroupCode AND d.BranchCode = f.BranchCode AND d.SessionFor = f.SessionFor AND d.StudentNo = f.RefId
LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = f.GroupCode AND m.BranchCode = f.BranchCode AND m.HeadId = f.HeadId
WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode AND f.SessionFor = @SessionFor AND (@StudentNo IS NULL OR f.RefId = @StudentNo)
  AND f.Bucket = 'HEAD' AND f.TransType IN ('DEMAND','DEMAND_ADD','DEMAND_REV') AND f.TransDate BETWEEN @FromDate AND @ToDate
GROUP BY f.RefId, d.StudentName, f.HeadId, m.HeadName
ORDER BY f.RefId, f.HeadId;
GO

/* #################### C. RECEIVING (kitna paisa aaya). Amount = receipt ki abhi ki rakam, edit / cancel ke baad #################### */

-- ===== 08. RECEIVING - receipt wise list =====
-- Cancel receipt bhi dikhegi, NetAmount 0 ke saath.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT r.ReceiptNo, r.ReceiptDate, r.StudentNo, d.StudentName, d.ClassCode, r.PaymentMode, r.InstrumentRef, r.Status, r.ClearanceStatus,
       r.OriginalAmount, r.CurrentAmount - r.OriginalAmount AS EditOrCancel, r.CurrentAmount AS NetAmount, r.CreatedBy
FROM dbo.FEE_Receipt r
LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = r.GroupCode AND d.BranchCode = r.BranchCode AND d.SessionFor = r.SessionFor AND d.StudentNo = r.StudentNo
WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionFor = @SessionFor AND (@StudentNo IS NULL OR r.StudentNo = @StudentNo)
  AND r.ReceiptDate BETWEEN @FromDate AND @ToDate
ORDER BY r.ReceiptDate, r.ReceiptId;
GO

-- ===== 09. RECEIVING - payment mode wise =====
-- Cash / UPI / Cheque / NEFT ... aakhri line TOTAL.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT ISNULL(r.PaymentMode, 'TOTAL') AS PaymentMode, COUNT(*) AS Receipts, SUM(r.CurrentAmount) AS NetAmount
FROM dbo.FEE_Receipt r
WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionFor = @SessionFor AND (@StudentNo IS NULL OR r.StudentNo = @StudentNo)
  AND r.ReceiptDate BETWEEN @FromDate AND @ToDate AND r.Status = 'POSTED'
GROUP BY GROUPING SETS ((r.PaymentMode), ())
ORDER BY GROUPING(r.PaymentMode), NetAmount DESC;
GO

-- ===== 10. RECEIVING - date wise (day book) =====
-- Har din ka collection, mode ke column mein.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT r.ReceiptDate, COUNT(*) AS Receipts,
       SUM(CASE WHEN r.PaymentMode = 'CASH' THEN r.CurrentAmount ELSE 0 END) AS Cash,
       SUM(CASE WHEN r.PaymentMode = 'CHEQUE' THEN r.CurrentAmount ELSE 0 END) AS Cheque,
       SUM(CASE WHEN r.PaymentMode = 'UPI' THEN r.CurrentAmount ELSE 0 END) AS Upi,
       SUM(CASE WHEN r.PaymentMode = 'NEFT' THEN r.CurrentAmount ELSE 0 END) AS Neft,
       SUM(CASE WHEN r.PaymentMode NOT IN ('CASH','CHEQUE','UPI','NEFT') THEN r.CurrentAmount ELSE 0 END) AS Other,
       SUM(r.CurrentAmount) AS NetAmount
FROM dbo.FEE_Receipt r
WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionFor = @SessionFor AND (@StudentNo IS NULL OR r.StudentNo = @StudentNo)
  AND r.ReceiptDate BETWEEN @FromDate AND @ToDate AND r.Status = 'POSTED'
GROUP BY r.ReceiptDate
ORDER BY r.ReceiptDate;
GO

-- ===== 11. RECEIVING - month wise =====
-- Jis mahine paisa aaya.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT FORMAT(r.ReceiptDate, 'yyyy-MM') AS ReceiptMonth, COUNT(*) AS Receipts, SUM(r.CurrentAmount) AS NetAmount
FROM dbo.FEE_Receipt r
WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionFor = @SessionFor AND (@StudentNo IS NULL OR r.StudentNo = @StudentNo)
  AND r.ReceiptDate BETWEEN @FromDate AND @ToDate AND r.Status = 'POSTED'
GROUP BY FORMAT(r.ReceiptDate, 'yyyy-MM')
ORDER BY ReceiptMonth;
GO

-- ===== 12. RECEIVING - fee head wise =====
-- Fees par kitna laga. Jo paisa advance mein pada hai woh yahan nahi aata.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT f.HeadId, ISNULL(m.HeadName, CONCAT('Head ', f.HeadId)) AS HeadName,
       SUM(CASE WHEN f.TransType NOT IN ('ADV_ALLOC','ADV_ALLOC_REV') THEN CASE f.CrDr WHEN 'CR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS FromReceipts,
       SUM(CASE WHEN f.TransType IN ('ADV_ALLOC','ADV_ALLOC_REV') THEN CASE f.CrDr WHEN 'CR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS FromAdvance,
       SUM(CASE f.CrDr WHEN 'CR' THEN f.Amount ELSE -f.Amount END) AS TotalReceived
FROM dbo.FEE_FeeHeadLedger f
LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = f.GroupCode AND d.BranchCode = f.BranchCode AND d.SessionFor = f.SessionFor AND d.StudentNo = f.RefId
LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = f.GroupCode AND m.BranchCode = f.BranchCode AND m.HeadId = f.HeadId
WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode AND f.SessionFor = @SessionFor AND (@StudentNo IS NULL OR f.RefId = @StudentNo)
  AND f.Bucket = 'HEAD' AND f.TransType NOT IN ('DEMAND','DEMAND_ADD','DEMAND_REV') AND f.TransDate BETWEEN @FromDate AND @ToDate
GROUP BY f.HeadId, m.HeadName
ORDER BY f.HeadId;
GO

-- ===== 13. RECEIVING - kis receipt ka paisa kahan laga =====
-- Receipt > challan > fee head > month.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT r.ReceiptNo, r.ReceiptDate, r.StudentNo, c.ChallanNo, ISNULL(m.HeadName, CONCAT('Head ', a.HeadId)) AS HeadName, CHOOSE(a.MonthNoFor, 'Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec') AS FeeMonth,
       CASE a.FundingType WHEN 'ADVANCE' THEN 'Advance se' ELSE 'Receipt se' END AS PaidBy, a.ActiveAmount AS Amount
FROM dbo.vw_FEE_AllocationActive a
JOIN dbo.FEE_Receipt r ON r.ReceiptId = ISNULL(a.ReceiptId, a.LotSourceReceiptId)
JOIN dbo.FEE_Challan c ON c.ChallanId = a.ChallanId
LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = a.GroupCode AND m.BranchCode = a.BranchCode AND m.HeadId = a.HeadId
WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionFor = @SessionFor AND (@StudentNo IS NULL OR r.StudentNo = @StudentNo)
  AND r.ReceiptDate BETWEEN @FromDate AND @ToDate AND a.ActiveAmount > 0
ORDER BY r.ReceiptId, a.AllocationId;
GO

/* #################### D. ADVANCE #################### */

-- ===== 14. ADVANCE - student wise balance =====
-- Created - Used - Refund + Transfer = Balance (@ToDate tak).
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT f.RefId AS StudentNo, d.StudentName, d.ClassCode,
       SUM(CASE WHEN f.TransType NOT IN ('ADV_APPLY','ADV_APPLY_REV','ADV_REFUND','ADV_TRANSFER_IN','ADV_TRANSFER_OUT') THEN CASE f.CrDr WHEN 'CR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS AdvanceCreated,
       SUM(CASE WHEN f.TransType IN ('ADV_APPLY','ADV_APPLY_REV') THEN CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS UsedOnFees,
       SUM(CASE WHEN f.TransType = 'ADV_REFUND' THEN CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS Refunded,
       SUM(CASE WHEN f.TransType IN ('ADV_TRANSFER_IN','ADV_TRANSFER_OUT') THEN CASE f.CrDr WHEN 'CR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) AS TransferNet,
       SUM(CASE f.CrDr WHEN 'CR' THEN f.Amount ELSE -f.Amount END) AS AdvanceBalance
FROM dbo.FEE_FeeHeadLedger f
LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = f.GroupCode AND d.BranchCode = f.BranchCode AND d.SessionFor = f.SessionFor AND d.StudentNo = f.RefId
WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode AND f.SessionFor = @SessionFor AND (@StudentNo IS NULL OR f.RefId = @StudentNo)
  AND f.Bucket = 'ADV' AND f.TransDate <= @ToDate
GROUP BY f.RefId, d.StudentName, d.ClassCode
ORDER BY f.RefId;
GO

-- ===== 15. ADVANCE - kis receipt se bana, kitna bacha (aaj ki sthiti) =====
-- Har advance lot alag line.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT l.LotId, l.StudentNo, d.StudentName, r.ReceiptNo, r.ReceiptDate, l.OriginType, l.OriginalAmount, l.OriginalAmount - l.RemainingAmount AS UsedOrRemoved, l.RemainingAmount
FROM dbo.FEE_AdvanceLot l
LEFT JOIN dbo.FEE_Receipt r ON r.ReceiptId = l.SourceReceiptId
LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = l.GroupCode AND d.BranchCode = l.BranchCode AND d.SessionFor = l.SessionFor AND d.StudentNo = l.StudentNo
WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = @SessionFor AND (@StudentNo IS NULL OR l.StudentNo = @StudentNo)
ORDER BY l.LotId;
GO

-- ===== 16. ADVANCE ADJUSTMENT - advance se fees kab bhari =====
-- Reversal ho to alag line.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT a.AdjustmentNo, e.TransDate, a.StudentNo, d.StudentName, CASE WHEN a.IsReversal = 1 THEN 'Reversal' ELSE 'Applied' END AS Kind, a.Amount, a.Status, a.MakerId, a.CheckerId
FROM dbo.FEE_AdvanceAdjustment a
JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = a.FinancialEventId
LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = a.GroupCode AND d.BranchCode = a.BranchCode AND d.SessionFor = a.SessionFor AND d.StudentNo = a.StudentNo
WHERE a.GroupCode = @GroupCode AND a.BranchCode = @BranchCode AND a.SessionFor = @SessionFor AND (@StudentNo IS NULL OR a.StudentNo = @StudentNo)
  AND e.TransDate BETWEEN @FromDate AND @ToDate
ORDER BY a.AdjustmentId;
GO

/* #################### E. EDIT / CANCEL / REFUND #################### */

-- ===== 17. CHALLAN CANCEL / AMEND =====
-- Kis challan ki demand kitni kam / zyada hui.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT e.TransDate, c.ChallanNo, c.StudentNo, x.Kind, x.DocNo, x.DemandChange, x.ReasonCode, x.MakerId, x.CheckerId
FROM (
    SELECT n.ChallanId, n.FinancialEventId, CASE WHEN n.ReopenedFinancialEventId IS NULL THEN 'Cancel' ELSE 'Cancel (baad mein reopen)' END AS Kind, n.CancellationNo AS DocNo,
           (SELECT SUM(CASE l.CrDr WHEN 'DR' THEN l.Amount ELSE -l.Amount END) FROM dbo.FEE_FeeHeadLedger l
            WHERE l.FinancialEventId = n.FinancialEventId AND l.ChallanId = n.ChallanId AND l.TransType = 'DEMAND_REV') AS DemandChange, n.ReasonCode, n.MakerId, n.CheckerId
    FROM dbo.FEE_ChallanCancellation n
    UNION ALL
    SELECT b.ChallanId, b.FinancialEventId, 'Amend', b.AmendmentNo,
           (SELECT SUM(al.DeltaAmount) FROM dbo.FEE_ChallanAmendmentLine al WHERE al.AmendmentId = b.AmendmentId), b.ReasonCode, b.MakerId, b.CheckerId
    FROM dbo.FEE_ChallanAmendment b
) x
JOIN dbo.FEE_Challan c ON c.ChallanId = x.ChallanId
JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = x.FinancialEventId
WHERE c.GroupCode = @GroupCode AND c.BranchCode = @BranchCode AND c.SessionFor = @SessionFor AND (@StudentNo IS NULL OR c.StudentNo = @StudentNo)
  AND e.TransDate BETWEEN @FromDate AND @ToDate
ORDER BY e.TransDate, c.ChallanId;
GO

-- ===== 18. RECEIPT EDIT / CANCEL =====
-- AmountChange minus = paisa wapas / kam hua.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT e.TransDate, r.ReceiptNo, r.StudentNo, v.RevisionNo, v.RevisionType, v.AmountDelta AS AmountChange, v.ReasonCode, v.Remarks, v.MakerId, v.CheckerId
FROM dbo.FEE_ReceiptRevision v
JOIN dbo.FEE_Receipt r ON r.ReceiptId = v.ReceiptId
JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = v.FinancialEventId
WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionFor = @SessionFor AND (@StudentNo IS NULL OR r.StudentNo = @StudentNo)
  AND e.TransDate BETWEEN @FromDate AND @ToDate
ORDER BY e.TransDate, v.RevisionId;
GO

-- ===== 19. REFUND =====
-- Request date ke hisaab se.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT r.RequestNo, r.RefundNo, r.StudentNo, d.StudentName, r.Amount, r.PaymentMode, r.Status, r.RequestedBy, r.RequestedAtUtc, r.ApprovedBy, r.PaidAtUtc, r.PaymentRef
FROM dbo.FEE_Refund r
LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = r.GroupCode AND d.BranchCode = r.BranchCode AND d.SessionFor = r.SessionFor AND d.StudentNo = r.StudentNo
WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionFor = @SessionFor AND (@StudentNo IS NULL OR r.StudentNo = @StudentNo)
  AND CAST(r.RequestedAtUtc AS DATE) BETWEEN @FromDate AND @ToDate
ORDER BY r.RefundId;
GO

-- ===== 20. BANK PENDING - cheque clear nahi hua / gateway ka paisa nahi aaya (aaj ki sthiti) =====
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT CASE WHEN r.ClearanceStatus = 'PENDING' THEN 'Cheque pending' ELSE 'Gateway pending' END AS PendingType,
       r.ReceiptNo, r.ReceiptDate, r.StudentNo, r.PaymentMode, r.InstrumentRef, r.CurrentAmount
FROM dbo.FEE_Receipt r
WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionFor = @SessionFor AND (@StudentNo IS NULL OR r.StudentNo = @StudentNo)
  AND r.Status = 'POSTED' AND (r.ClearanceStatus = 'PENDING' OR (r.CashAccountCode = '1120' AND r.SettleDate IS NULL))
ORDER BY PendingType, r.ReceiptDate;
GO

/* #################### F. LEDGER AUR CHECK #################### */

-- ===== 21. STUDENT LEDGER - har entry, running due aur advance ke saath =====
-- Running balance shuru se banta hai, list sirf period ki dikhti hai.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT t.TransDate, t.StudentNo, t.TransType, t.ChallanNo, t.ReceiptNo, t.HeadName, t.Debit, t.Credit, t.RunningDue, t.RunningAdvance, t.Narration
FROM (
    SELECT f.TransId, f.TransDate, f.RefId AS StudentNo, f.TransType, c.ChallanNo, r.ReceiptNo, m.HeadName, f.Narration,
           CASE WHEN f.CrDr = 'DR' THEN f.Amount END AS Debit, CASE WHEN f.CrDr = 'CR' THEN f.Amount END AS Credit,
           SUM(CASE WHEN f.Bucket = 'HEAD' THEN CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) OVER (PARTITION BY f.RefId ORDER BY f.TransDate, f.TransId ROWS UNBOUNDED PRECEDING) AS RunningDue,
           SUM(CASE WHEN f.Bucket = 'ADV' THEN CASE f.CrDr WHEN 'CR' THEN f.Amount ELSE -f.Amount END ELSE 0 END) OVER (PARTITION BY f.RefId ORDER BY f.TransDate, f.TransId ROWS UNBOUNDED PRECEDING) AS RunningAdvance
    FROM dbo.FEE_FeeHeadLedger f
    LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = f.GroupCode AND m.BranchCode = f.BranchCode AND m.HeadId = f.HeadId
    LEFT JOIN dbo.FEE_Challan c ON c.ChallanId = f.ChallanId
    LEFT JOIN dbo.FEE_Receipt r ON r.ReceiptId = f.ReceiptId
    WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode AND f.SessionFor = @SessionFor AND (@StudentNo IS NULL OR f.RefId = @StudentNo)
) t
WHERE t.TransDate BETWEEN @FromDate AND @ToDate
ORDER BY t.StudentNo, t.TransDate, t.TransId;
GO

-- ===== 22. TRIAL BALANCE - GL account wise (@ToDate tak) =====
-- Aakhri line mein Debit = Credit hona chahiye. @StudentNo yahan lagta nahi.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT ISNULL(a.AccountCode, 'TOTAL') AS AccountCode, a.AccountName, a.AccountType, SUM(l.Debit) AS Debit, SUM(l.Credit) AS Credit, SUM(l.Debit - l.Credit) AS Balance
FROM dbo.FEE_GLJournalLine l
JOIN dbo.FEE_GLJournal j ON j.GLJournalId = l.GLJournalId
JOIN dbo.FEE_GLAccount a ON a.AccountCode = l.AccountCode
WHERE j.GroupCode = @GroupCode AND j.BranchCode = @BranchCode AND j.SessionFor = @SessionFor AND j.PostingDate <= @ToDate
GROUP BY GROUPING SETS ((a.AccountCode, a.AccountName, a.AccountType), ())
ORDER BY GROUPING(a.AccountCode), a.AccountCode;
GO

-- ===== 23. CHECK - sab ledger match hain ya nahi (aaj ki sthiti) =====
-- ReconStatus OK = sab sahi.
DECLARE @GroupCode INT = 18, @BranchCode INT = 4, @SessionFor VARCHAR(9) = '2026-2027', @StudentNo VARCHAR(20) = NULL,
        @FromDate DATE = '2026-04-01', @ToDate DATE = '2027-03-31';
SELECT p.StudentNo, p.FHL_Receivable AS DueFeeHeadLedger, p.SL_Receivable AS DueStudentLedger, p.GL_Receivable AS DueGL,
       p.FHL_Advance AS AdvFeeHeadLedger, p.AL_Available AS AdvLedger, p.GL_Advance AS AdvGL, p.ReconStatus
FROM dbo.vw_FEE_StudentPosition p
WHERE p.GroupCode = @GroupCode AND p.BranchCode = @BranchCode AND p.SessionFor = @SessionFor AND (@StudentNo IS NULL OR p.StudentNo = @StudentNo)
ORDER BY p.StudentNo;
GO

