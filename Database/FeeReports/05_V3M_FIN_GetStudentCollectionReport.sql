/*
    V3M_FIN_GetStudentCollectionReport - Fee reports: second result set with the advance refunds of the period.
    The first result set (receipts) and the parameters are not changed.
    Caller  : StudentFeeReceiptService.GetStudentCollectionReport. Rollback: FeeReports_Rollback.sql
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

    ;WITH R AS
    (
        SELECT rm.ReceiptId,
               rm.ReceiptNo,
               vs.StudentNo,
               vs.StudentName,
               ISNULL(NULLIF(vs.ClassSection, ''), vs.ClassName) AS ClassSection,
               ISNULL(NULLIF(LTRIM(RTRIM(rm.PaymentMode)), ''), 'Other') AS PaymentMode,
               rm.ChequeNo,
               rm.ChequeBank,
               rm.ChequeDate,
               rm.CreatedDate AS ReceiptDate,
               ISNULL(rm.PaidAmount, 0) AS PaidAmount,
               rm.CreatedBy,
               rm.CancelDate,
               rm.CancelBy,
               rm.Remark,
               orig.ReceiptNo AS OriginalReceiptNo,
               cb.BounceDate,
               CASE WHEN ISNULL(rm.CancelType, 0) = 2           THEN 'EDITED'
                    WHEN cb.BounceDate IS NOT NULL              THEN 'BOUNCED'
                    WHEN rm.Valid = 1                           THEN 'ACTIVE'
                    WHEN rm.CancelSettlement = 1                THEN 'ADVANCE'
                    WHEN rm.CancelSettlement = 2                THEN 'REFUND'
                    ELSE 'CANCELLED' END AS [Status],
               CASE WHEN ISNULL(rm.CancelType, 0) = 2           THEN rm.CancelDate
                    WHEN cb.BounceDate IS NOT NULL              THEN cb.BounceDate
                    WHEN rm.Valid = 1                           THEN NULL
                    ELSE rm.CancelDate END AS EventDate
        FROM dbo.V3M_FIN_StudentReceiptMaster rm WITH (NOLOCK)
        INNER JOIN dbo.vwStudentDetails vs WITH (NOLOCK)
                ON vs.GroupCode  COLLATE DATABASE_DEFAULT = rm.GroupCode  COLLATE DATABASE_DEFAULT
               AND vs.BranchCode COLLATE DATABASE_DEFAULT = rm.BranchCode COLLATE DATABASE_DEFAULT
               AND vs.SessionId  = rm.SessionId
               AND vs.StudentId  = rm.StudentId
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
          AND CAST(rm.CreatedDate AS DATE) <= @ToDate
          AND (@SessionId     = 0     OR rm.SessionId = @SessionId)
          AND (@BankAccountId = 0     OR rm.BankAccountId = @BankAccountId)
          AND (@FeeReceivedBy IS NULL OR rm.CreatedBy = @FeeReceivedBy)
          AND (@SocietyId     = 0     OR rm.SocietyId = @SocietyId)
          AND (@ClassCode     IS NULL OR rm.ClassCode = @ClassCode)
          AND (@PaymentMode   IS NULL OR rm.PaymentMode = @PaymentMode)
          AND (@ReceiptMode   = -1    OR rm.IsAdmissionReceipt = @ReceiptMode)
          AND (@GroupClassCode IS NULL
               OR EXISTS (SELECT 1
                          FROM dbo.V3M_DetClassGroup cg WITH (NOLOCK)
                          WHERE cg.IsValid = 1
                            AND cg.GroupCode  = @GroupCode
                            AND cg.BranchCode = @BranchCode
                            AND cg.CGID       = @GroupClassCode
                            AND cg.ClassCode COLLATE DATABASE_DEFAULT = vs.ClassCode COLLATE DATABASE_DEFAULT))
          -- made in the period, or made earlier and its status changed in the period
          AND (CAST(rm.CreatedDate AS DATE) >= @FromDate
               OR CAST(rm.CancelDate AS DATE) BETWEEN @FromDate AND @ToDate
               OR cb.BounceDate IS NOT NULL)
    )
    SELECT CASE WHEN CAST(R.ReceiptDate AS DATE) >= @FromDate THEN 'PERIOD' ELSE 'EARLIER' END AS Section,
           R.ReceiptId, R.ReceiptNo, R.StudentNo, R.StudentName, R.ClassSection, R.PaymentMode,
           R.ChequeNo, R.ChequeBank, R.ChequeDate, R.ReceiptDate, R.PaidAmount, R.CreatedBy,
           R.[Status], R.EventDate, R.CancelBy, R.Remark, R.OriginalReceiptNo
    FROM R
    WHERE CAST(R.ReceiptDate AS DATE) >= @FromDate
       OR (R.[Status] IN ('BOUNCED', 'ADVANCE', 'REFUND', 'CANCELLED')
           AND CAST(R.EventDate AS DATE) BETWEEN @FromDate AND @ToDate)
    ORDER BY Section DESC, R.ReceiptDate, R.ReceiptId
    OPTION (RECOMPILE);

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
