/*
    V3M_FIN_UspGetFeePositionReport - Fee Phase 3, read only
    Per student and fee head, from V3M_FIN_FeeHeadLedger (every posting is signed: + due, - received):
      Opening    = all rows before @FromDate
      Dues       = invoices raised, fee heads added / removed, invoices cancelled / reopened, late fee  (in the period)
      Concession = concession and waive off                                                             (in the period)
      Received   = receipts, advance adjusted, late fee paid, less cancelled receipts                   (in the period)
      Closing    = Opening + Dues - Concession - Received
    SB rows are the student advance: OpeningAdvance / ClosingAdvance on the student.

    Result sets: 1 student + fee head, 2 student advance.
    Caller  : StudentInvoiceService.GetFeePositionReport. Rollback: FeePhase3_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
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

    SELECT s.StudentId, ISNULL(l.HeadId, 0) AS HeadId, l.Amount,
           CASE WHEN l.TransDate >= @FromDate THEN 1 ELSE 0 END AS InRange,
           CASE WHEN l.TransType = 'SB' THEN 'A' WHEN l.TransType IN ('CON', 'WO') THEN 'C'
                WHEN l.TransType IN ('RECV', 'ADJ') OR (l.TransType = 'LF' AND l.CrDr = 'CR') THEN 'R' ELSE 'D' END AS Kind
    INTO #L
    FROM dbo.V3M_FIN_FeeHeadLedger l
    INNER JOIN #Std s ON l.RefId = CAST(s.StudentId AS VARCHAR(50))
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
      AND l.RefType = 'STUDENT' AND l.IsValid = 1 AND l.TransDate < DATEADD(DAY, 1, @ToDate);

    SELECT s.StudentId, s.ControlNo, s.StudentName, s.ClassSection, x.HeadId, ISNULL(h.FeeHeadName, CONCAT('Fee Head ', x.HeadId)) AS FeeHeadName,
           x.Opening, x.Dues, x.Concession, x.Received, x.Closing
    FROM (SELECT StudentId, HeadId,
                 SUM(CASE WHEN InRange = 0 THEN Amount ELSE 0 END) AS Opening,
                 SUM(CASE WHEN InRange = 1 AND Kind = 'D' THEN Amount ELSE 0 END) AS Dues,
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
END
GO
