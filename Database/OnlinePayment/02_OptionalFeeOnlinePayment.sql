SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

CREATE OR ALTER PROCEDURE dbo.Usp_GetDefaultSettingValue
    @GroupCode  VARCHAR(10),
    @BranchCode VARCHAR(10),
    @KeyName    VARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TOP (1) LTRIM(RTRIM(ds.KeyValue)) AS KeyValue
      FROM dbo.DefaultSettings ds WITH (NOLOCK)
     WHERE ds.GroupCode  = @GroupCode
       AND ds.BranchCode = @BranchCode
       AND ds.KeyName    = @KeyName
     ORDER BY ds.DID DESC;
END
GO


IF OBJECT_ID('dbo.V3M_FIN_Online_OptionalFee_InitiateTransDetails', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.V3M_FIN_Online_OptionalFee_InitiateTransDetails
    (
        SeedId         BIGINT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_FIN_Online_OptFee_Trans PRIMARY KEY,
        GroupCode      VARCHAR(10)    NOT NULL,
        BranchCode     VARCHAR(10)    NOT NULL,
        SessionId      BIGINT         NOT NULL,
        StudentId      BIGINT         NOT NULL,
        RefNo          VARCHAR(50)    NOT NULL CONSTRAINT UQ_FIN_Online_OptFee_Trans_RefNo UNIQUE,
        Amount         DECIMAL(18, 2) NOT NULL,
        PaymentGateway VARCHAR(50)    NOT NULL,
        Status         TINYINT        NOT NULL CONSTRAINT DF_FIN_Online_OptFee_Trans_Status DEFAULT (0),
        TransId        NVARCHAR(200)  NULL,
        UTRNo          NVARCHAR(50)   NULL,
        ModeOfPayment  VARCHAR(20)    NULL,
        TransDate      DATETIME       NOT NULL CONSTRAINT DF_FIN_Online_OptFee_Trans_TransDate DEFAULT (GETDATE()),
        PaidDate       DATETIME       NULL
    );

    CREATE NONCLUSTERED INDEX IX_FIN_Online_OptFee_Trans_Student
        ON dbo.V3M_FIN_Online_OptionalFee_InitiateTransDetails (GroupCode, BranchCode, SessionId, StudentId, Status);
END
GO

IF OBJECT_ID('dbo.V3M_FIN_Online_OptionalFee_InitiateHeadDetails', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.V3M_FIN_Online_OptionalFee_InitiateHeadDetails
    (
        SeedId            BIGINT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_FIN_Online_OptFee_Head PRIMARY KEY,
        TransSeedId       BIGINT         NOT NULL
            CONSTRAINT FK_FIN_Online_OptFee_Head_Trans REFERENCES dbo.V3M_FIN_Online_OptionalFee_InitiateTransDetails (SeedId),
        ActGroupFeeHeadID INT            NOT NULL,
        OptFeeGroupId     INT            NOT NULL,
        ActivityGroupName NVARCHAR(200)  NOT NULL,
        FeeHeadId         INT            NOT NULL,
        FeeHeadName       NVARCHAR(200)  NOT NULL,
        Amount            DECIMAL(18, 2) NOT NULL
    );

    CREATE NONCLUSTERED INDEX IX_FIN_Online_OptFee_Head_Trans
        ON dbo.V3M_FIN_Online_OptionalFee_InitiateHeadDetails (TransSeedId)
        INCLUDE (ActGroupFeeHeadID, FeeHeadId, Amount);
END
GO

CREATE OR ALTER PROCEDURE dbo.V3M_FIN_InitiateOptionalFeePayment
    @GroupCode      VARCHAR(10),
    @BranchCode     VARCHAR(10),
    @SessionId      BIGINT,
    @StudentId      BIGINT,
    @HeadIds        VARCHAR(2000),
    @PaymentGateway VARCHAR(50),
    @RefNo          VARCHAR(50)    OUTPUT,
    @Amount         DECIMAL(18, 2) OUTPUT,
    @Result         INT            OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT @Result = -99, @RefNo = NULL, @Amount = 0;

    DECLARE @ClassCode VARCHAR(20) =
        (SELECT TOP (1) vsd.ClassCode
           FROM dbo.vwStudentDetails vsd WITH (NOLOCK)
          WHERE vsd.GroupCode = @GroupCode AND vsd.BranchCode = @BranchCode
            AND vsd.SessionId = @SessionId AND vsd.StudentId = @StudentId);

    IF @ClassCode IS NULL
    BEGIN
        SET @Result = -1; RETURN;
    END

    DECLARE @Selected TABLE (ActGroupFeeHeadID INT PRIMARY KEY);
    INSERT INTO @Selected (ActGroupFeeHeadID)
    SELECT DISTINCT TRY_CAST(LTRIM(RTRIM(s.value)) AS INT)
      FROM STRING_SPLIT(ISNULL(@HeadIds, ''), ',') s
     WHERE TRY_CAST(LTRIM(RTRIM(s.value)) AS INT) > 0;

    IF NOT EXISTS (SELECT 1 FROM @Selected)
    BEGIN
        SET @Result = -2; RETURN;
    END

    DECLARE @Head TABLE
    (
        ActGroupFeeHeadID INT PRIMARY KEY,
        OptFeeGroupId     INT,
        ActivityGroupName NVARCHAR(200),
        FeeHeadId         INT,
        FeeHeadName       NVARCHAR(200),
        Amount            DECIMAL(18, 2)
    );

    INSERT INTO @Head (ActGroupFeeHeadID, OptFeeGroupId, ActivityGroupName, FeeHeadId, FeeHeadName, Amount)
    SELECT m.SeedId, g.SeedId, g.ActivityGroupName, m.FeeHeadId, fh.FeeHeadName, m.Amount
      FROM @Selected s
      INNER JOIN dbo.V3M_FIN_DetOptionalGroupFeeHeadMapping m
              ON m.SeedId = s.ActGroupFeeHeadID
             AND m.ClassCode COLLATE DATABASE_DEFAULT = @ClassCode COLLATE DATABASE_DEFAULT
             AND m.IsValid = 1
             AND m.Amount  > 0
             AND (m.TillDate IS NULL OR m.TillDate >= CAST(GETDATE() AS DATE))
      INNER JOIN dbo.V3M_FIN_MstOptionalFeeGroup g
              ON g.SeedId = m.OptFeeGroupId AND g.GroupCode = @GroupCode AND g.BranchCode = @BranchCode AND g.IsValid = 1
      INNER JOIN dbo.V3M_FIN_MstFeeHead fh
              ON fh.FeeHeadId = m.FeeHeadId
             AND fh.GroupCode  COLLATE DATABASE_DEFAULT = g.GroupCode  COLLATE DATABASE_DEFAULT
             AND fh.BranchCode COLLATE DATABASE_DEFAULT = g.BranchCode COLLATE DATABASE_DEFAULT;

    IF (SELECT COUNT(*) FROM @Head) <> (SELECT COUNT(*) FROM @Selected)
    BEGIN
        SET @Result = -3; RETURN;
    END

    IF EXISTS (SELECT 1
                 FROM dbo.V3M_FIN_Online_OptionalFee_InitiateTransDetails t
                 INNER JOIN dbo.V3M_FIN_Online_OptionalFee_InitiateHeadDetails d ON d.TransSeedId = t.SeedId
                 INNER JOIN @Head h ON h.ActGroupFeeHeadID = d.ActGroupFeeHeadID
                WHERE t.GroupCode = @GroupCode AND t.BranchCode = @BranchCode
                  AND t.SessionId = @SessionId AND t.StudentId = @StudentId AND t.Status = 1)
    BEGIN
        SET @Result = -4; RETURN;
    END

    SELECT @Amount = SUM(Amount) FROM @Head;
    SET @RefNo = 'OPF' + FORMAT(GETDATE(), 'yyMMddHHmmssfff') + RIGHT('0000' + CAST(ABS(CHECKSUM(NEWID())) % 10000 AS VARCHAR(4)), 4);

    BEGIN TRY
        BEGIN TRAN;

        INSERT INTO dbo.V3M_FIN_Online_OptionalFee_InitiateTransDetails
               (GroupCode, BranchCode, SessionId, StudentId, RefNo, Amount, PaymentGateway, Status, TransDate)
        VALUES (@GroupCode, @BranchCode, @SessionId, @StudentId, @RefNo, @Amount, @PaymentGateway, 0, GETDATE());

        DECLARE @TransSeedId BIGINT = SCOPE_IDENTITY();

        INSERT INTO dbo.V3M_FIN_Online_OptionalFee_InitiateHeadDetails
               (TransSeedId, ActGroupFeeHeadID, OptFeeGroupId, ActivityGroupName, FeeHeadId, FeeHeadName, Amount)
        SELECT @TransSeedId, h.ActGroupFeeHeadID, h.OptFeeGroupId, h.ActivityGroupName, h.FeeHeadId, h.FeeHeadName, h.Amount
          FROM @Head h;

        COMMIT TRAN;
        SET @Result = 1;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        SELECT @Result = -99, @RefNo = NULL, @Amount = 0;
        THROW;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE dbo.V3M_FIN_GetOptionalFeeOnlineOrder
    @RefNo          VARCHAR(50),
    @PaymentGateway VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TOP (1)
           t.GroupCode,
           t.BranchCode,
           t.SessionId,
           t.StudentId,
           t.RefNo,
           t.Amount,
           t.Status
      FROM dbo.V3M_FIN_Online_OptionalFee_InitiateTransDetails t WITH (NOLOCK)
     WHERE t.RefNo = @RefNo
       AND t.PaymentGateway = @PaymentGateway;
END
GO

CREATE OR ALTER PROCEDURE dbo.V3M_FIN_CompleteOptionalFeePayment
    @RefNo         VARCHAR(50),
    @TransId       NVARCHAR(200),
    @UTRNo         NVARCHAR(50),
    @ModeOfPayment VARCHAR(20),
    @Result        INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @Result = -99;

    UPDATE dbo.V3M_FIN_Online_OptionalFee_InitiateTransDetails
       SET Status        = 1,
           TransId       = @TransId,
           UTRNo         = @UTRNo,
           ModeOfPayment = @ModeOfPayment,
           PaidDate      = GETDATE()
     WHERE RefNo  = @RefNo
       AND Status <> 1;

    IF @@ROWCOUNT = 1
        SET @Result = 1;
    ELSE IF EXISTS (SELECT 1 FROM dbo.V3M_FIN_Online_OptionalFee_InitiateTransDetails WHERE RefNo = @RefNo)
        SET @Result = -2;
    ELSE
        SET @Result = -1;
END
GO

CREATE OR ALTER PROCEDURE dbo.V3M_FIN_FailOptionalFeePayment
    @RefNo VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE dbo.V3M_FIN_Online_OptionalFee_InitiateTransDetails
       SET Status = 2
     WHERE RefNo = @RefNo
       AND Status = 0;
END
GO

CREATE OR ALTER PROCEDURE dbo.V3M_FIN_GetOptionalFeePaymentReceipt
    @RefNo VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TOP (1)
           t.RefNo         AS OrderId,
           t.TransId       AS TransactionId,
           t.UTRNo         AS UtrNo,
           t.ModeOfPayment AS PaymentMode,
           t.PaidDate      AS PaidOn,
           t.Amount
      FROM dbo.V3M_FIN_Online_OptionalFee_InitiateTransDetails t WITH (NOLOCK)
     WHERE t.RefNo = @RefNo
       AND t.Status = 1;

    SELECT d.OptFeeGroupId,
           d.ActivityGroupName,
           d.FeeHeadName,
           d.Amount
      FROM dbo.V3M_FIN_Online_OptionalFee_InitiateTransDetails t WITH (NOLOCK)
      INNER JOIN dbo.V3M_FIN_Online_OptionalFee_InitiateHeadDetails d WITH (NOLOCK) ON d.TransSeedId = t.SeedId
     WHERE t.RefNo = @RefNo
       AND t.Status = 1
     ORDER BY d.ActivityGroupName, d.FeeHeadName;
END
GO
