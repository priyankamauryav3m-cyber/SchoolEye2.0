SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

CREATE OR ALTER PROCEDURE dbo.V3M_FIN_GetStudentDetailsForOnlinePayment
    @GroupCode   VARCHAR(10),
    @BranchCode  VARCHAR(10),
    @ControlNo   VARCHAR(50),
    @DateOfBirth DATE
AS
BEGIN
    SET NOCOUNT ON;

    SET @ControlNo = LTRIM(RTRIM(ISNULL(@ControlNo, '')));
    IF @ControlNo = '' OR @DateOfBirth IS NULL
        OR LTRIM(RTRIM(ISNULL(@GroupCode, ''))) = '' OR LTRIM(RTRIM(ISNULL(@BranchCode, ''))) = ''
        RETURN;

    DECLARE @StudentId BIGINT, @SessionId BIGINT;

    SELECT TOP (1) @StudentId = sm.StudentId
      FROM dbo.StudentMaster sm WITH (NOLOCK)
     WHERE sm.GroupCode  = @GroupCode
       AND sm.BranchCode = @BranchCode
       AND sm.ControlNo  = @ControlNo
       AND CAST(sm.DateOfBirth AS DATE) = @DateOfBirth
     ORDER BY sm.IsValid DESC, sm.SessionId DESC;

    IF @StudentId IS NULL
        RETURN;

    IF EXISTS (SELECT 1 FROM dbo.DefaultSettings WITH (NOLOCK)
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode
                  AND KeyName = 'IsWithdrawalOnlinePayment' AND LTRIM(RTRIM(KeyValue)) = N'1')
    BEGIN
        SELECT TOP (1) @SessionId = CASE WHEN ISNULL(sj.IsValid, 0) = 0 THEN sj.SessionId END
          FROM dbo.Studentjourney sj WITH (NOLOCK)
         WHERE sj.GroupCode  = @GroupCode
           AND sj.BranchCode = @BranchCode
           AND sj.StudentId  = @StudentId
         ORDER BY sj.SessionId DESC;
    END

    IF @SessionId IS NULL
        SELECT TOP (1) @SessionId = sm.SessionId
          FROM dbo.StudentMaster sm WITH (NOLOCK)
         WHERE sm.GroupCode  = @GroupCode
           AND sm.BranchCode = @BranchCode
           AND sm.ControlNo  = @ControlNo
           AND sm.IsValid    = 1;

    IF @SessionId IS NULL
        RETURN;

    DECLARE @Today VARCHAR(10) = CONVERT(VARCHAR(10), GETDATE(), 23);

    SELECT TOP (1)
           vsd.StudentId,
           vsd.StudentNo,
           vsd.SessionId,
           vsd.SessionName,
           vsd.ControlNo,
           vsd.StudentName,
           vsd.ClassCode,
           vsd.ClassName,
           vsd.SectionId,
           vsd.SectionName,
           vsd.ClassSection,
           vsd.ClassOrder,
           vsd.PeriodType,
           vsd.FatherName,
           vsd.MotherName,
           vsd.FatherContactNo,
           vsd.FatherEMail,
           vsd.SocietyId,
           vsd.StudentStatus,
           ISNULL(vfsb.Balance, 0)                                                              AS PreviousBalance,
           dbo.Fn_GetStudentSmallAddress(vsd.GroupCode, vsd.BranchCode, 'C', @StudentId)        AS StudentAddress,
           ISNULL(dbo.V3M_FIN_CalculateLateFee(vsd.GroupCode, vsd.BranchCode, vsd.SessionId, @StudentId, @Today, ''), 0) AS LateFee,
           ISNULL(dbo.Fn_GetStudentBalance(vsd.GroupCode, vsd.BranchCode, vsd.SessionId, @StudentId), 0)               AS StudentBalance,
           (SELECT COUNT(*)
              FROM dbo.StudentMaster s WITH (NOLOCK)
             WHERE s.GroupCode  = vsd.GroupCode
               AND s.BranchCode = vsd.BranchCode
               AND s.SiblingID  = vsd.SiblingID
               AND s.IsValid    = 1
               AND s.StudentId <> vsd.StudentId)                                                AS SiblingCount
      FROM dbo.vwStudentDetails vsd WITH (NOLOCK)
      LEFT JOIN dbo.V3M_Fin_StudentBalance vfsb WITH (NOLOCK)
             ON vfsb.GroupCode  = vsd.GroupCode
            AND vfsb.BranchCode = vsd.BranchCode
            AND vfsb.StudentId  = @StudentId
     WHERE vsd.GroupCode  = @GroupCode
       AND vsd.BranchCode = @BranchCode
       AND vsd.SessionId  = @SessionId
       AND vsd.StudentId  = @StudentId;
END
GO
