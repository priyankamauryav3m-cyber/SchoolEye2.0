/*
    READ ONLY: which template an invoice was saved with and which template its amounts really came from.
    Set @StudentId for one student, NULL = all students of the session.
*/
SET NOCOUNT ON;
DECLARE @GroupCode VARCHAR(20) = '01', @BranchCode VARCHAR(20) = '01', @SessionId BIGINT = 1043, @StudentId BIGINT = NULL;

SELECT m.InvoiceId, m.InvoiceNo, m.StudentId, m.PeriodId, m.InvType, m.Ch_Status, m.CreatedDate, m.TotalAmount,
       m.FeeTemplateId AS SavedTemplate, j.FeeTemplateId AS StudentTemplateNow, d.FeeHeadId, h.FeeHeadName, d.MonthNo,
       d.Amount AS InvoiceAmount, s.Amount AS SavedTemplateAmount, t.Amount AS StudentTemplateAmount
INTO #L
FROM dbo.V3M_FIN_MstInvoice m
INNER JOIN dbo.V3M_FIN_DetInvoice d ON d.InvoiceId = m.InvoiceId
LEFT JOIN dbo.V3M_FIN_MstFeeHead h ON h.FeeHeadId = d.FeeHeadId
OUTER APPLY (SELECT TOP 1 sj.FeeTemplateId FROM dbo.StudentJourney sj
             WHERE sj.GroupCode = m.GroupCode COLLATE DATABASE_DEFAULT AND sj.BranchCode = m.BranchCode COLLATE DATABASE_DEFAULT
               AND sj.SessionId = m.SessionId AND sj.StudentId = m.StudentId) j
OUTER APPLY (SELECT MAX(c.Amount) AS Amount FROM dbo.V3M_FIN_Det_FeeCollectionConfig c
             WHERE c.SessionId = m.SessionId AND c.FeeTemplateId = m.FeeTemplateId AND c.FeeHeadId = d.FeeHeadId AND c.MonthNo = d.MonthNo AND c.IsValid = 1) s
OUTER APPLY (SELECT MAX(c.Amount) AS Amount FROM dbo.V3M_FIN_Det_FeeCollectionConfig c
             WHERE c.SessionId = m.SessionId AND c.FeeTemplateId = j.FeeTemplateId AND c.FeeHeadId = d.FeeHeadId AND c.MonthNo = d.MonthNo AND c.IsValid = 1) t
WHERE m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode AND m.SessionId = @SessionId AND m.PeriodId <> 0
  AND (@StudentId IS NULL OR m.StudentId = @StudentId) AND ISNULL(h.FeeHeadType, '') <> 'Transport';

-- 1. fee heads whose amount is not the amount of the saved template
SELECT * FROM #L WHERE InvoiceAmount <> ISNULL(SavedTemplateAmount, 0) ORDER BY StudentId, InvoiceId, FeeHeadId, MonthNo;

-- 2. the same per invoice (Ch_Status 0 = cancelled, 1 = unpaid, 2 = part paid, 3 = paid)
SELECT InvoiceId, InvoiceNo, StudentId, PeriodId, Ch_Status, CreatedDate, TotalAmount, SavedTemplate, StudentTemplateNow,
       SUM(InvoiceAmount) AS InvoiceHeads, SUM(ISNULL(SavedTemplateAmount, 0)) AS SavedTemplateHeads, SUM(ISNULL(StudentTemplateAmount, 0)) AS StudentTemplateHeads
FROM #L
GROUP BY InvoiceId, InvoiceNo, StudentId, PeriodId, Ch_Status, CreatedDate, TotalAmount, SavedTemplate, StudentTemplateNow
HAVING @StudentId IS NOT NULL OR SUM(InvoiceAmount) <> SUM(ISNULL(SavedTemplateAmount, 0))
ORDER BY StudentId, InvoiceId;

DROP TABLE #L;
