/*
    Receipt Cancel / Edit flow - Collection Report as on its own date (run after 01; from FeeReports/05)
      A receipt edited later (V3M_FIN_StudentReceiptEdit) is shown as it was at the end of @ToDate: amount, payment mode, cheque, receipt date.
      New section EDIT (status RECEIPT_EDIT): receipt of an earlier day edited in the period, PaidAmount = change of the amount (- reduced).
        Edited on 29 from 38000 to 33000: report of 28 = 38000, report of 29 = -5000, report of 28 - 29 = 33000.
        Payment mode changed: one row per mode (- old mode, + new mode).
      The bank account of the old receipt is not in the history: the Bank Account filter uses the current one.
      Parameters, the other rows and the second result set (advance refunds) are not changed.
    Deploy together with the API (StudentCollectionReport.EditRows).
    Caller  : StudentFeeReceiptService.GetStudentCollectionReport
    Rollback: run FeeReports/05_V3M_FIN_GetStudentCollectionReport.sql again
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_GetStudentCollectionReport
    @GroupCode      VARCHAR(10),
    @BranchCode     VARCHAR(10),
    @SessionId      BIGINT       = 0,
    @GroupClassCode VARCHAR(20)  = '',
    @ClassCode      VARCHAR(20)  = '',
    @PaymentMode    VARCHAR(10)  = '',
    @ReceiptMode    INT          = -1,     -- IsAdmissionReceipt: -1 = all
    @FromDate       DATE,
    @ToDate         DATE,
    @SocietyId      INT          = 0,
    @BankAccountId  INT          = 0,
    @FeeReceivedBy  VARCHAR(50)  = ''      -- CreatedBy
AS
BEGIN
    SET NOCOUNT ON;

    SET @GroupClassCode = NULLIF(NULLIF(LTRIM(RTRIM(@GroupClassCode)), ''), '0');
    SET @ClassCode      = NULLIF(NULLIF(LTRIM(RTRIM(@ClassCode)), ''), '0');
    SET @PaymentMode    = NULLIF(NULLIF(LTRIM(RTRIM(@PaymentMode)), ''), '0');
    SET @FeeReceivedBy  = NULLIF(NULLIF(LTRIM(RTRIM(@FeeReceivedBy)), ''), '0');

    DECLARE @NextDay DATE = DATEADD(DAY, 1, @ToDate);

    -- E = the receipt at the end of @ToDate, B = the receipt before @FromDate (only when it was edited since then).
    -- The history has the values before each edit: the first edit after a day has the values of that day
    SELECT rm.ReceiptId,
           rm.ReceiptNo,
           vs.StudentNo,
           vs.StudentName,
           ISNULL(NULLIF(vs.ClassSection, ''), vs.ClassName) AS ClassSection,
           e.PaymentMode,
           e.ChequeNo,
           e.ChequeBank,
           e.ChequeDate,
           e.ReceiptDate,
           e.PaidAmount,
           rm.CreatedBy,
           rm.CancelBy,
           CASE WHEN ea.EditId IS NULL THEN rm.Remark COLLATE DATABASE_DEFAULT ELSE ea.OldRemark COLLATE DATABASE_DEFAULT END AS Remark,
           orig.ReceiptNo AS OriginalReceiptNo,
           CASE WHEN ISNULL(rm.CancelType, 0) = 2 AND ea.EditId IS NULL THEN 'EDITED'
                WHEN ISNULL(rm.CancelType, 0) = 2           THEN 'ACTIVE'      -- all fee heads removed after @ToDate
                WHEN cb.BounceDate IS NOT NULL              THEN 'BOUNCED'
                WHEN rm.Valid = 1                           THEN 'ACTIVE'
                WHEN rm.CancelSettlement = 1                THEN 'ADVANCE'
                WHEN rm.CancelSettlement = 2                THEN 'REFUND'
                ELSE 'CANCELLED' END AS [Status],
           CASE WHEN ISNULL(rm.CancelType, 0) = 2 AND ea.EditId IS NULL THEN rm.CancelDate
                WHEN ISNULL(rm.CancelType, 0) = 2           THEN NULL
                WHEN cb.BounceDate IS NOT NULL              THEN cb.BounceDate
                WHEN rm.Valid = 1                           THEN NULL
                ELSE rm.CancelDate END AS EventDate,
           eb.EditId AS BeforeEditId,
           CAST(ISNULL(eb.OldReceiptDate, rm.CreatedDate) AS DATE) AS BeforeDate,
           ISNULL(NULLIF(LTRIM(RTRIM(eb.OldPaymentMode)), ''), 'Other') COLLATE DATABASE_DEFAULT AS BeforeMode,
           ISNULL(eb.OldPaidAmount, 0) AS BeforePaid
    INTO #R
    FROM dbo.V3M_FIN_StudentReceiptMaster rm WITH (NOLOCK)
    INNER JOIN dbo.vwStudentDetails vs WITH (NOLOCK)
            ON vs.GroupCode  COLLATE DATABASE_DEFAULT = rm.GroupCode  COLLATE DATABASE_DEFAULT
           AND vs.BranchCode COLLATE DATABASE_DEFAULT = rm.BranchCode COLLATE DATABASE_DEFAULT
           AND vs.SessionId  = rm.SessionId
           AND vs.StudentId  = rm.StudentId
    OUTER APPLY (SELECT TOP 1 h.EditId, h.OldReceiptDate, h.OldPaidAmount, h.OldPaymentMode, h.OldChequeNo, h.OldChequeBank, h.OldChequeDate, h.OldRemark
                 FROM dbo.V3M_FIN_StudentReceiptEdit h WITH (NOLOCK)
                 WHERE h.ReceiptId = rm.ReceiptId AND h.EditedDate >= @NextDay ORDER BY h.EditId) ea
    OUTER APPLY (SELECT TOP 1 h.EditId, h.OldReceiptDate, h.OldPaidAmount, h.OldPaymentMode
                 FROM dbo.V3M_FIN_StudentReceiptEdit h WITH (NOLOCK)
                 WHERE h.ReceiptId = rm.ReceiptId AND h.EditedDate >= @FromDate AND h.EditedDate < @NextDay ORDER BY h.EditId) eb
    CROSS APPLY (SELECT CASE WHEN ea.EditId IS NULL THEN rm.CreatedDate ELSE ISNULL(ea.OldReceiptDate, rm.CreatedDate) END AS ReceiptDate,
                        ISNULL(CASE WHEN ea.EditId IS NULL THEN rm.PaidAmount ELSE ea.OldPaidAmount END, 0) AS PaidAmount,
                        ISNULL(NULLIF(LTRIM(RTRIM(CASE WHEN ea.EditId IS NULL THEN rm.PaymentMode COLLATE DATABASE_DEFAULT ELSE ea.OldPaymentMode COLLATE DATABASE_DEFAULT END)), ''), 'Other') AS PaymentMode,
                        CASE WHEN ea.EditId IS NULL THEN rm.ChequeNo COLLATE DATABASE_DEFAULT ELSE ea.OldChequeNo COLLATE DATABASE_DEFAULT END AS ChequeNo,
                        CASE WHEN ea.EditId IS NULL THEN rm.ChequeBank COLLATE DATABASE_DEFAULT ELSE ea.OldChequeBank COLLATE DATABASE_DEFAULT END AS ChequeBank,
                        CASE WHEN ea.EditId IS NULL THEN rm.ChequeDate ELSE ea.OldChequeDate END AS ChequeDate) e
    OUTER APPLY
    (
        SELECT TOP 1 b.CreatedDate AS BounceDate
        FROM dbo.V3M_FIN_StudentChequeBounce b WITH (NOLOCK)
        WHERE b.ReceiptId = rm.ReceiptId AND b.IsValid = 1
          AND b.GroupCode  COLLATE DATABASE_DEFAULT = rm.GroupCode  COLLATE DATABASE_DEFAULT
          AND b.BranchCode COLLATE DATABASE_DEFAULT = rm.BranchCode COLLATE DATABASE_DEFAULT
        ORDER BY b.CreatedDate
    ) cb
    OUTER APPLY
    (
        SELECT TOP 1 o.ReceiptNo
        FROM dbo.V3M_FIN_StudentReceiptMaster o WITH (NOLOCK)
        WHERE o.ReceiptId = rm.OriginalReceiptId
    ) orig
    WHERE rm.GroupCode  = @GroupCode
      AND rm.BranchCode = @BranchCode
      AND CAST(e.ReceiptDate AS DATE) <= @ToDate
      AND (@SessionId     = 0     OR rm.SessionId = @SessionId)
      AND (@BankAccountId = 0     OR rm.BankAccountId = @BankAccountId)
      AND (@FeeReceivedBy IS NULL OR rm.CreatedBy = @FeeReceivedBy)
      AND (@SocietyId     = 0     OR rm.SocietyId = @SocietyId)
      AND (@ClassCode     IS NULL OR rm.ClassCode = @ClassCode)
      AND (@ReceiptMode   = -1    OR rm.IsAdmissionReceipt = @ReceiptMode)
      AND (@GroupClassCode IS NULL
           OR EXISTS (SELECT 1
                      FROM dbo.V3M_DetClassGroup cg WITH (NOLOCK)
                      WHERE cg.IsValid = 1
                        AND cg.GroupCode  = @GroupCode
                        AND cg.BranchCode = @BranchCode
                        AND cg.CGID       = @GroupClassCode
                        AND cg.ClassCode COLLATE DATABASE_DEFAULT = vs.ClassCode COLLATE DATABASE_DEFAULT))
      -- made in the period, or made earlier and its status or amount changed in the period
      AND (CAST(e.ReceiptDate AS DATE) >= @FromDate
           OR CAST(rm.CancelDate AS DATE) BETWEEN @FromDate AND @ToDate
           OR cb.BounceDate IS NOT NULL
           OR eb.EditId IS NOT NULL)
    OPTION (RECOMPILE);

    SELECT x.Section, x.ReceiptId, x.ReceiptNo, x.StudentNo, x.StudentName, x.ClassSection, x.PaymentMode,
           x.ChequeNo, x.ChequeBank, x.ChequeDate, x.ReceiptDate, x.PaidAmount, x.CreatedBy,
           x.[Status], x.EventDate, x.CancelBy, x.Remark, x.OriginalReceiptNo
    FROM (SELECT CASE WHEN CAST(R.ReceiptDate AS DATE) >= @FromDate THEN 'PERIOD' ELSE 'EARLIER' END AS Section,
                 R.ReceiptId, R.ReceiptNo, R.StudentNo, R.StudentName, R.ClassSection, R.PaymentMode,
                 R.ChequeNo, R.ChequeBank, R.ChequeDate, R.ReceiptDate, R.PaidAmount, R.CreatedBy COLLATE DATABASE_DEFAULT AS CreatedBy,
                 R.[Status], R.EventDate, R.CancelBy COLLATE DATABASE_DEFAULT AS CancelBy, R.Remark, R.OriginalReceiptNo COLLATE DATABASE_DEFAULT AS OriginalReceiptNo
          FROM #R R
          WHERE CAST(R.ReceiptDate AS DATE) >= @FromDate
             OR (R.[Status] IN ('BOUNCED', 'ADVANCE', 'REFUND', 'CANCELLED')
                 AND CAST(R.EventDate AS DATE) BETWEEN @FromDate AND @ToDate)
          UNION ALL
          -- counted on an earlier day and edited in the period: only the change belongs to this period
          SELECT 'EDIT', R.ReceiptId, R.ReceiptNo, R.StudentNo, R.StudentName, R.ClassSection, d.Mode,
                 NULL, NULL, NULL, R.BeforeDate, d.Amount, R.CreatedBy COLLATE DATABASE_DEFAULT,
                 'RECEIPT_EDIT', l.EditedDate, l.EditedBy COLLATE DATABASE_DEFAULT, l.EditReason COLLATE DATABASE_DEFAULT, NULL
          FROM #R R
          CROSS APPLY (SELECT v.Mode, SUM(v.Amount) AS Amount
                       FROM (SELECT R.BeforeMode AS Mode, -R.BeforePaid AS Amount
                             UNION ALL
                             -- a receipt whose date was moved into the period is a receipt of the period (above); EDITED = nothing is left in it
                             SELECT R.PaymentMode, R.PaidAmount WHERE CAST(R.ReceiptDate AS DATE) < @FromDate AND R.[Status] <> 'EDITED') v
                       GROUP BY v.Mode
                       HAVING SUM(v.Amount) <> 0) d
          OUTER APPLY (SELECT TOP 1 h.EditedDate, h.EditedBy, h.EditReason FROM dbo.V3M_FIN_StudentReceiptEdit h WITH (NOLOCK)
                       WHERE h.ReceiptId = R.ReceiptId AND h.EditedDate >= @FromDate AND h.EditedDate < @NextDay ORDER BY h.EditId DESC) l
          WHERE R.BeforeEditId IS NOT NULL AND R.BeforeDate < @FromDate) x
    WHERE @PaymentMode IS NULL OR x.PaymentMode = @PaymentMode
    ORDER BY x.Section DESC, x.ReceiptDate, x.ReceiptId;

    -- advance paid back to the parent (Student Advance page, no receipt is cancelled): deducted from cash in hand.
    -- It has no bank account or receipt mode, so it is left out when the report is only for one of them.
    SELECT a.VoucherNo, a.CreatedDate AS RefundDate, v.StudentNo, v.StudentName, ISNULL(NULLIF(v.ClassSection, ''), v.ClassName) AS ClassSection,
           a.PaymentMode, a.PaymentRef, a.PayeeName, a.Amount, a.CreatedBy, a.Reason
    FROM dbo.V3M_FIN_AdvanceTransaction a
    CROSS APPLY (SELECT TOP 1 s.StudentNo, s.StudentName, s.ClassSection, s.ClassName, s.ClassCode, s.SocietyId
                 FROM dbo.vwStudentMiniDetails s
                 WHERE s.StudentId = a.StudentId AND s.SessionId = a.SessionId AND s.GroupCode = @GroupCode AND s.BranchCode = @BranchCode) v
    WHERE a.TransType = 'REFUND' AND a.GroupCode = @GroupCode AND a.BranchCode = @BranchCode
      AND a.CreatedDate >= @FromDate AND a.CreatedDate < DATEADD(DAY, 1, @ToDate)
      AND @BankAccountId = 0 AND @ReceiptMode = -1
      AND (@SessionId     = 0     OR a.SessionId = @SessionId)
      AND (@FeeReceivedBy IS NULL OR a.CreatedBy = @FeeReceivedBy)
      AND (@SocietyId     = 0     OR ISNULL(v.SocietyId, 0) IN (0, @SocietyId))
      AND (@ClassCode     IS NULL OR v.ClassCode = @ClassCode)
      AND (@PaymentMode   IS NULL OR a.PaymentMode = @PaymentMode)
      AND (@GroupClassCode IS NULL
           OR EXISTS (SELECT 1 FROM dbo.V3M_DetClassGroup cg
                      WHERE cg.IsValid = 1 AND cg.GroupCode = @GroupCode AND cg.BranchCode = @BranchCode AND cg.CGID = @GroupClassCode
                        AND cg.ClassCode COLLATE DATABASE_DEFAULT = v.ClassCode COLLATE DATABASE_DEFAULT))
    ORDER BY a.AdvanceTransId
    OPTION (RECOMPILE);
END
GO
