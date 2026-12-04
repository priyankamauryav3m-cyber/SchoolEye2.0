SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetOPTFeeHeadDetailForOnlinePayment
    @GroupCode  VARCHAR(10),
    @BranchCode VARCHAR(10),
    @SessionId  BIGINT,
    @StudentId  BIGINT
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH stu AS
    (
        SELECT TOP (1)
               vsd.StudentId,
               vsd.SessionId,
               vsd.SessionName,
               vsd.ControlNo,
               vsd.StudentName,
               vsd.ClassCode,
               vsd.ClassSection,
               vsd.FatherName
          FROM dbo.vwStudentDetails vsd WITH (NOLOCK)
         WHERE vsd.GroupCode  = @GroupCode
           AND vsd.BranchCode = @BranchCode
           AND vsd.SessionId  = @SessionId
           AND vsd.StudentId  = @StudentId
    ),
    paid AS
    (
        SELECT CAST(NULL AS INT) AS SeedId, di.FeeHeadId
          FROM dbo.V3M_FIN_MstStudentBankReceived br WITH (NOLOCK)
          INNER JOIN dbo.V3M_FIN_DetInvoice di WITH (NOLOCK)
                  ON di.InvoiceId = br.InvoiceId
                 AND di.IsValid   = 1
         WHERE br.GroupCode   = @GroupCode
           AND br.BranchCode  = @BranchCode
           AND br.SessionId   = @SessionId
           AND br.StudentId   = @StudentId
           AND br.Valid       = 1
           AND br.ReceiptType = 'OPTFee'
        UNION
        SELECT CASE WHEN d.ChallanId > 0 THEN CAST(d.ChallanId AS INT) END,
               CASE WHEN d.ChallanId > 0 THEN NULL ELSE TRY_CAST(d.FeeHeadId AS INT) END
          FROM dbo.V3M_FIN_Online_InitiateTransDetails t WITH (NOLOCK)
          INNER JOIN dbo.V3M_FIN_Online_InitiateFeeDetails d WITH (NOLOCK)
                  ON d.InitiateRefNo = t.RefNo
         WHERE t.GroupCode  = @GroupCode
           AND t.BranchCode = @BranchCode
           AND t.SessionId  = @SessionId
           AND t.StudentId  = CAST(@StudentId AS VARCHAR(50))
           AND t.TransType  = 'OPTFee'
           AND t.Status     = 1
    )
    SELECT s.StudentId,
           s.SessionId,
           s.SessionName,
           s.ControlNo,
           s.StudentName,
           s.ClassCode,
           s.ClassSection,
           s.FatherName,
           m.SeedId                                                       AS ActGroupFeeHeadID,
           g.SeedId                                                       AS OptFeeGroupId,
           g.ActivityGroupName,
           m.FeeHeadId,
           fh.FeeHeadName,
           m.Amount,
           m.TillDate,
           COUNT(*) OVER (PARTITION BY g.SeedId)                          AS FeeheadCount,
           ISNULL(p.IsPaid, 0)                                            AS IsFeePaid,
           CASE WHEN p.IsPaid IS NULL THEN 'Unpaid' ELSE 'Paid' END       AS PaymentStatus,
           CASE WHEN m.TillDate IS NOT NULL AND m.TillDate < CAST(GETDATE() AS DATE) THEN 1 ELSE 0 END AS IsExpired,
           CASE WHEN p.IsPaid IS NOT NULL
                  OR (m.TillDate IS NOT NULL AND m.TillDate < CAST(GETDATE() AS DATE)) THEN 1 ELSE 0 END AS IsDisabled,
           ISNULL(p.IsPaid, 0)                                            AS IsCheck
      FROM stu s
      INNER JOIN dbo.V3M_FIN_DetOptionalGroupFeeHeadMapping m WITH (NOLOCK)
              ON m.ClassCode COLLATE DATABASE_DEFAULT = s.ClassCode COLLATE DATABASE_DEFAULT
             AND m.IsValid   = 1
             AND m.Amount    > 0
      INNER JOIN dbo.V3M_FIN_MstOptionalFeeGroup g WITH (NOLOCK)
              ON g.SeedId     = m.OptFeeGroupId
             AND g.GroupCode  = @GroupCode
             AND g.BranchCode = @BranchCode
             AND g.IsValid    = 1
      INNER JOIN dbo.V3M_FIN_MstFeeHead fh WITH (NOLOCK)
              ON fh.FeeHeadId = m.FeeHeadId
             AND fh.GroupCode  COLLATE DATABASE_DEFAULT = g.GroupCode  COLLATE DATABASE_DEFAULT
             AND fh.BranchCode COLLATE DATABASE_DEFAULT = g.BranchCode COLLATE DATABASE_DEFAULT
      OUTER APPLY (SELECT TOP (1) 1 AS IsPaid
                     FROM paid x
                    WHERE x.SeedId = m.SeedId
                       OR (x.SeedId IS NULL AND x.FeeHeadId = m.FeeHeadId)) p
     ORDER BY g.ActivityGroupName, g.SeedId, fh.DisplayOrder, fh.FeeHeadName;
END
GO
