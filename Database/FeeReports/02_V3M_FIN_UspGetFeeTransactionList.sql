/*
    V3M_FIN_UspGetFeeTransactionList - Fee reports, read only
    Every row of V3M_FIN_FeeHeadLedger behind the reports (+ due / advance used, - received / advance added):
      Fee Position Report : rows of the period (Excel sheet "Transactions", and one student in the popup)
      Fee Audit Trail     : rows of one entry (@StudentId with @FromTransId - @ToTransId, dates empty)
    Caller  : StudentInvoiceService. Rollback: FeeReports_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetFeeTransactionList
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @FromDate DATE = NULL, @ToDate DATE = NULL,
    @ClassCode VARCHAR(20) = NULL, @StudentNo VARCHAR(100) = NULL, @FeeHeadId INT = NULL,
    @StudentId BIGINT = NULL, @FromTransId BIGINT = NULL, @ToTransId BIGINT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @ClassCode = NULLIF(LTRIM(RTRIM(@ClassCode)), ''), @StudentNo = NULLIF(LTRIM(RTRIM(@StudentNo)), ''),
           @FeeHeadId = NULLIF(@FeeHeadId, 0), @StudentId = NULLIF(@StudentId, 0);

    CREATE TABLE #Std (StudentId BIGINT PRIMARY KEY, ControlNo VARCHAR(50) COLLATE DATABASE_DEFAULT,
                       StudentName VARCHAR(150) COLLATE DATABASE_DEFAULT, ClassSection VARCHAR(100) COLLATE DATABASE_DEFAULT);
    INSERT INTO #Std (StudentId, ControlNo, StudentName, ClassSection)
    SELECT v.StudentId, MAX(v.ControlNo), MAX(v.StudentName), MAX(v.ClassSection)
    FROM dbo.vwStudentMiniDetails v
    WHERE v.GroupCode = @GroupCode AND v.BranchCode = @BranchCode AND v.SessionId = @SessionId AND v.StudentId IS NOT NULL
      AND (@StudentId IS NULL OR v.StudentId = @StudentId)
      AND (@ClassCode IS NULL OR v.ClassCode = @ClassCode)
      AND (@StudentNo IS NULL OR CHARINDEX(@StudentNo, v.ControlNo) > 0 OR CHARINDEX(@StudentNo, v.StudentName) > 0)
    GROUP BY v.StudentId;

    SELECT l.TransId, l.TransDate, s.StudentId, s.ControlNo, s.StudentName, s.ClassSection, i.InvoiceNo, r.ReceiptNo,
           CASE WHEN l.TransType = 'SB' THEN 'Student Advance' ELSE ISNULL(h.FeeHeadName, CONCAT('Fee Head ', ISNULL(l.HeadId, 0))) END AS FeeHeadName,
           CAST(l.MonthNoFor AS INT) AS MonthNo, l.TransType,
           CASE WHEN l.Amount > 0 THEN l.Amount ELSE 0 END AS Debit, CASE WHEN l.Amount < 0 THEN -l.Amount ELSE 0 END AS Credit,
           l.Narration, l.TransBy
    FROM dbo.V3M_FIN_FeeHeadLedger l
    INNER JOIN #Std s ON l.RefId = CAST(s.StudentId AS VARCHAR(50))
    LEFT JOIN dbo.V3M_FIN_MstFeeHead h ON h.FeeHeadId = l.HeadId
    LEFT JOIN dbo.V3M_FIN_MstInvoice i ON i.InvoiceId = l.InvoiceId
    LEFT JOIN dbo.V3M_FIN_StudentReceiptMaster r ON r.ReceiptId = l.ReceiptId
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
      AND l.RefType = 'STUDENT' AND l.IsValid = 1 AND l.Amount <> 0
      AND (@FromDate IS NULL OR l.TransDate >= @FromDate)
      AND (@ToDate IS NULL OR l.TransDate < DATEADD(DAY, 1, @ToDate))
      AND (@FeeHeadId IS NULL OR l.TransType = 'SB' OR l.HeadId = @FeeHeadId)
      AND (@FromTransId IS NULL OR l.TransId >= @FromTransId)
      AND (@ToTransId IS NULL OR l.TransId <= @ToTransId)
    ORDER BY CAST(l.TransDate AS DATE), l.TransId
    OPTION (RECOMPILE);
END
GO
