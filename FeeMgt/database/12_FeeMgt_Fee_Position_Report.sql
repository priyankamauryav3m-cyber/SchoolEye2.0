/* =====================================================================
   12_FeeMgt_Fee_Position_Report.sql
   Date-range fee position report (layout of "Q2 Fee Details" workbook):
     Opening Dues | Dues in duration | Received in duration | Closing Balance | Advance Adjustment
   Source: FEE_FeeHeadLedger only (TransDate = business date). READ ONLY.

   Per student and fee head:
     Opening  = HEAD (DR - CR)                           TransDate <  @FromDate
     Dues     = HEAD DEMAND + DEMAND_ADD - DEMAND_REV    TransDate in range   (amend / cancel reduce it)
     Received = HEAD other types (CR - DR)               TransDate in range   (receipt, reallocation, advance
                                                                               adjustment, releases, corrections)
     Closing  = HEAD (DR - CR)                           TransDate <= @ToDate
   "Student Balance" column (advance, shown negative like the workbook):
     Opening  = -(ADV CR - DR) before @FromDate
     Received =   ADV CR - DR in range   (advance created +, advance used / refunded / removed -)
     Closing  = -(ADV CR - DR) up to @ToDate
   So for every column: Closing = Opening + Dues - Received.

   Result sets: 1 students, 2 head cells, 3 student summary, 4 transactions in range,
                5 classes/sections, 6 fee heads (filter lists).
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetFeePositionReport
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9),
    @FromDate DATE, @ToDate DATE,
    @StudentNo NVARCHAR(100) = NULL,   -- student no, or any part of the no / name
    @ClassCode VARCHAR(20) = NULL, @Section VARCHAR(10) = NULL,
    @StudentStatus VARCHAR(10) = NULL,      -- NULL/ALL, ACTIVE, INACTIVE
    @HeadId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET ANSI_WARNINGS OFF;   -- SUM over NULLs is expected here
    IF @FromDate IS NULL OR @ToDate IS NULL OR @ToDate < @FromDate
    BEGIN
        RAISERROR (N'A valid date range is required (To must be on or after From).', 16, 1);
        RETURN;
    END;
    SET @StudentNo = NULLIF(LTRIM(RTRIM(@StudentNo)), '');
    SET @ClassCode = NULLIF(LTRIM(RTRIM(@ClassCode)), '');
    SET @Section   = NULLIF(LTRIM(RTRIM(@Section)), '');
    SET @StudentStatus = NULLIF(NULLIF(UPPER(@StudentStatus), ''), 'ALL');

    /* ---- students in scope: directory + any party that has ledger rows ---- */
    CREATE TABLE #Std (StudentNo VARCHAR(20) PRIMARY KEY, StudentName NVARCHAR(100), ClassCode VARCHAR(20), Section VARCHAR(10), IsActive BIT);
    INSERT #Std
    SELECT d.StudentNo, d.StudentName, d.ClassCode, d.Section, d.IsActive
    FROM dbo.FEE_StudentDirectory d
    WHERE d.GroupCode = @GroupCode AND d.BranchCode = @BranchCode AND d.SessionFor = @SessionFor;
    INSERT #Std
    SELECT DISTINCT f.RefId, N'(not in student directory)', NULL, NULL, 1
    FROM dbo.FEE_FeeHeadLedger f
    WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode AND f.SessionFor = @SessionFor
      AND NOT EXISTS (SELECT 1 FROM #Std s WHERE s.StudentNo = f.RefId);

    -- exact student no wins; otherwise match any part of the number or name
    DECLARE @ExactNo BIT = CASE WHEN @StudentNo IS NULL THEN NULL WHEN EXISTS (SELECT 1 FROM #Std WHERE StudentNo = @StudentNo) THEN 1 ELSE 0 END;
    DELETE #Std
    WHERE (@ExactNo = 1 AND StudentNo <> @StudentNo)
       OR (@ExactNo = 0 AND CHARINDEX(@StudentNo, StudentNo) = 0 AND CHARINDEX(@StudentNo, ISNULL(StudentName, N'')) = 0)
       OR (@ClassCode IS NOT NULL AND ISNULL(ClassCode, '') <> @ClassCode)
       OR (@Section   IS NOT NULL AND ISNULL(Section, '')   <> @Section)
       OR (@StudentStatus = 'ACTIVE' AND IsActive = 0)
       OR (@StudentStatus = 'INACTIVE' AND IsActive = 1);

    /* ---- ledger rows up to @ToDate, with the session of the fee line ---- */
    CREATE TABLE #F (StudentNo VARCHAR(20), Bucket VARCHAR(4), HeadId INT, HeadSession VARCHAR(9), TransType VARCHAR(30),
                     Signed DECIMAL(14,2), InRange BIT);   -- Signed: DR + / CR -
    INSERT #F
    SELECT f.RefId, f.Bucket, f.HeadId,
           CASE WHEN f.Bucket = 'HEAD' THEN ISNULL(ls.SessionFor, f.SessionFor) END,
           f.TransType, CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END,
           CASE WHEN f.TransDate >= @FromDate THEN 1 ELSE 0 END
    FROM dbo.FEE_FeeHeadLedger f
    JOIN #Std s ON s.StudentNo = f.RefId
    OUTER APPLY (SELECT TOP (1) cl.SessionFor FROM dbo.FEE_ChallanLine cl
                 WHERE f.Bucket = 'HEAD' AND cl.ChallanId = f.ChallanId AND cl.HeadId = f.HeadId AND cl.MonthNoFor = f.MonthNoFor
                 ORDER BY CASE WHEN cl.SessionFor = f.SessionFor THEN 0 ELSE 1 END) ls
    WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode AND f.SessionFor = @SessionFor
      AND f.TransDate <= @ToDate
      AND (@HeadId IS NULL OR f.Bucket = 'ADV' OR f.HeadId = @HeadId);

    /* 1) students */
    SELECT StudentNo, StudentName, ClassCode, Section, IsActive FROM #Std ORDER BY ClassCode, Section, StudentName, StudentNo;

    /* 2) fee-head cells */
    SELECT x.StudentNo, x.HeadId, x.HeadSession, ISNULL(m.HeadName, CONCAT('Head ', x.HeadId)) AS HeadName, ISNULL(m.DisplayOrder, 999) AS DisplayOrder,
           x.Opening, x.Dues, x.Received, x.Closing
    FROM (
        SELECT StudentNo, HeadId, HeadSession,
               SUM(CASE WHEN InRange = 0 THEN Signed ELSE 0 END) AS Opening,
               SUM(CASE WHEN InRange = 1 AND TransType IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN Signed ELSE 0 END) AS Dues,
               SUM(CASE WHEN InRange = 1 AND TransType NOT IN ('DEMAND','DEMAND_ADD','DEMAND_REV') THEN -Signed ELSE 0 END) AS Received,
               SUM(Signed) AS Closing
        FROM #F WHERE Bucket = 'HEAD'
        GROUP BY StudentNo, HeadId, HeadSession
    ) x
    LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode AND m.HeadId = x.HeadId
    WHERE x.Opening <> 0 OR x.Dues <> 0 OR x.Received <> 0 OR x.Closing <> 0;

    /* 3) per-student summary (dues, collection, adjustments, advance) */
    SELECT s.StudentNo,
           ISNULL(SUM(CASE WHEN f.Bucket = 'HEAD' AND f.InRange = 0 THEN f.Signed END), 0)                                                  AS OpeningDue,
           ISNULL(SUM(CASE WHEN f.Bucket = 'ADV'  AND f.InRange = 0 THEN -f.Signed END), 0)                                                 AS OpeningAdvance,
           ISNULL(SUM(CASE WHEN f.InRange = 1 AND f.Bucket = 'HEAD' AND f.TransType IN ('DEMAND','DEMAND_ADD') THEN f.Signed END), 0)        AS DuesRaised,
           ISNULL(SUM(CASE WHEN f.InRange = 1 AND f.Bucket = 'HEAD' AND f.TransType = 'DEMAND_REV' THEN -f.Signed END), 0)                 AS DuesReduced,
           ISNULL(SUM(CASE WHEN f.InRange = 1 AND f.Bucket = 'HEAD' AND f.TransType IN ('RECV_ALLOC','RECV_REALLOC','ALLOC_REL','RCPT_CORR_DOWN') THEN -f.Signed END), 0) AS PaidFromReceipts,
           ISNULL(SUM(CASE WHEN f.InRange = 1 AND f.Bucket = 'HEAD' AND f.TransType IN ('ADV_ALLOC','ADV_ALLOC_REV') THEN -f.Signed END), 0) AS PaidFromAdvance,
           ISNULL(SUM(CASE WHEN f.InRange = 1 AND f.Bucket = 'ADV'  AND f.TransType IN ('ADV_CR_RECEIPT','ADV_CR_RCPT_CORR','ADV_CR_RELEASE','RCPT_CORR_DOWN') THEN -f.Signed END), 0) AS AdvanceFromReceipts,
           ISNULL(SUM(CASE WHEN f.InRange = 1 AND f.TransType = 'RCPT_CORR_DOWN' THEN f.Signed END), 0)                                    AS ReceiptReductions,
           ISNULL(SUM(CASE WHEN f.InRange = 1 AND f.Bucket = 'ADV'  AND f.TransType IN ('ADV_APPLY','ADV_APPLY_REV') THEN f.Signed END), 0)  AS AdvanceAdjusted,
           ISNULL(SUM(CASE WHEN f.InRange = 1 AND f.Bucket = 'ADV'  AND f.TransType = 'ADV_REFUND' THEN f.Signed END), 0)                   AS Refunded,
           ISNULL(SUM(CASE WHEN f.InRange = 1 AND f.Bucket = 'ADV'  AND f.TransType IN ('ADV_TRANSFER_IN','ADV_TRANSFER_OUT') THEN -f.Signed END), 0) AS TransferNet,
           ISNULL(SUM(CASE WHEN f.Bucket = 'HEAD' THEN f.Signed END), 0)                                                                    AS ClosingDue,
           ISNULL(SUM(CASE WHEN f.Bucket = 'ADV'  THEN -f.Signed END), 0)                                                                   AS ClosingAdvance
    FROM #Std s
    LEFT JOIN #F f ON f.StudentNo = s.StudentNo
    GROUP BY s.StudentNo;

    /* 4) every ledger row in the range (detail sheet) */
    SELECT f.TransId, f.TransDate, f.RefId AS StudentNo, f.Bucket, f.HeadId, m.HeadName, f.MonthNoFor, f.TransType, f.CrDr, f.Amount,
           c.ChallanNo, r.ReceiptNo, e.EventType, f.Narration, f.TransBy, f.ApprovedBy
    FROM dbo.FEE_FeeHeadLedger f
    JOIN #Std s ON s.StudentNo = f.RefId
    JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = f.FinancialEventId
    LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = f.GroupCode AND m.BranchCode = f.BranchCode AND m.HeadId = f.HeadId
    LEFT JOIN dbo.FEE_Challan c ON c.ChallanId = f.ChallanId
    LEFT JOIN dbo.FEE_Receipt r ON r.ReceiptId = f.ReceiptId
    WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode AND f.SessionFor = @SessionFor
      AND f.TransDate BETWEEN @FromDate AND @ToDate
      AND (@HeadId IS NULL OR f.Bucket = 'ADV' OR f.HeadId = @HeadId)
    ORDER BY f.TransDate, f.TransId;

    /* 5) filter lists: classes / sections of the session, fee heads */
    SELECT DISTINCT ClassCode, ISNULL(Section, '') AS Section
    FROM dbo.FEE_StudentDirectory WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor
    ORDER BY ClassCode, Section;
    SELECT HeadId, HeadName, DisplayOrder FROM dbo.FEE_FeeHeadGLMap
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode ORDER BY DisplayOrder, HeadId;
END;
GO
