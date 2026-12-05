/* ============================================================================
   Online Transactions - Settle Transaction (Paytm / PhonePe) (/OnlineTransForSummerActivity)

   Run 04_Usp_GetPaymentGatewaySettings.sql (OnlinePayment folder) also: it now returns
   SettlementUrl / IsSettlementProcess of V3M_FIN_PaymentGateway.

   1) Table V3M_FIN_ONLINE_MstTransSettlementDate   (same columns as the old SchoolEye table)
        one row per settlement: SettelementDate = settled day, UTRNo, SocietyId = PGID of V3M_FIN_PaymentGateway
        a day with no settlement gets one row with UTRNo NULL, so that day is not asked again
   2) V3M_FIN_ONLINE_GetAllDaysBetweenTwoDate       (old SP) days still to settle: day after the last SettelementDate .. yesterday
   3) V3M_FIN_ONLINE_SaveTransSettlement            saves the settlements (UTR) of one day

   Rollback:
      DROP PROCEDURE IF EXISTS dbo.V3M_FIN_ONLINE_SaveTransSettlement;
      DROP PROCEDURE IF EXISTS dbo.V3M_FIN_ONLINE_GetAllDaysBetweenTwoDate;
      DROP TABLE IF EXISTS dbo.V3M_FIN_ONLINE_MstTransSettlementDate;   -- only if this script created it
   ============================================================================ */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

IF OBJECT_ID(N'dbo.V3M_FIN_ONLINE_MstTransSettlementDate', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.V3M_FIN_ONLINE_MstTransSettlementDate
    (
        SeedId          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_V3M_FIN_ONLINE_MstTransSettlementDate PRIMARY KEY,
        GroupCode       VARCHAR(10)  NULL,
        BranchCode      VARCHAR(10)  NULL,
        Gateway         VARCHAR(20)  NULL,
        SettelementDate DATE         NULL,
        IsValid         BIT          NULL,
        CreatedDate     DATETIME     NULL,
        CreatedBy       VARCHAR(50)  NULL,
        UTRNo           VARCHAR(50)  NULL,
        SocietyId       INT          NULL,
        IsReconcile     BIT          NULL,
        ReconcileBy     VARCHAR(50)  NULL,
        ReconcileDate   DATETIME     NULL
    );
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_V3M_FIN_ONLINE_MstTransSettlementDate_Gateway'
                AND object_id = OBJECT_ID(N'dbo.V3M_FIN_ONLINE_MstTransSettlementDate'))
    CREATE NONCLUSTERED INDEX IX_V3M_FIN_ONLINE_MstTransSettlementDate_Gateway
        ON dbo.V3M_FIN_ONLINE_MstTransSettlementDate (GroupCode, BranchCode, Gateway, SettelementDate)
        INCLUDE (UTRNo);
GO

/* EXEC dbo.V3M_FIN_ONLINE_GetAllDaysBetweenTwoDate '01','01','PHONEPE' */
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_ONLINE_GetAllDaysBetweenTwoDate
    @GroupCode  VARCHAR(10),
    @BranchCode VARCHAR(10),
    @Gateway    VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.V3M_FIN_ONLINE_MstTransSettlementDate
                    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND Gateway = @Gateway)
    BEGIN
        INSERT INTO dbo.V3M_FIN_ONLINE_MstTransSettlementDate (GroupCode, BranchCode, Gateway, SettelementDate, IsValid, CreatedDate, CreatedBy)
        VALUES (@GroupCode, @BranchCode, @Gateway, CAST(DATEADD(DAY, -2, GETDATE()) AS DATE), 1, GETDATE(), 'system');
    END

    DECLARE @FromDate DATE, @TotalCount INT;

    SELECT TOP (1) @FromDate = SettelementDate
      FROM dbo.V3M_FIN_ONLINE_MstTransSettlementDate
     WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND Gateway = @Gateway
     ORDER BY SettelementDate DESC;

    SET @TotalCount = DATEDIFF(DAY, @FromDate, CAST(DATEADD(DAY, -1, GETDATE()) AS DATE));
    IF @TotalCount IS NULL OR @TotalCount < 0 SET @TotalCount = 0;

    WITH d AS
    (
        SELECT TOP (@TotalCount) DATEADD(DAY, ROW_NUMBER() OVER (ORDER BY object_id), @FromDate) AS AllDays
          FROM sys.all_objects
    )
    SELECT CAST(AllDays AS DATE) AS Dates
      FROM d
     ORDER BY AllDays;
END
GO

/* @UTRNos = comma separated UTR numbers of the day (empty = no settlement that day)
   @RefNos = comma separated order ids (RefNo) settled that day (Paytm) -> V3M_FIN_Online_InitiateTransDetails.IsSettled = 1 */
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_ONLINE_SaveTransSettlement
    @GroupCode       VARCHAR(10),
    @BranchCode      VARCHAR(10),
    @Gateway         VARCHAR(20),
    @SocietyId       INT,
    @SettelementDate DATE,
    @UTRNos          VARCHAR(MAX),
    @CreatedBy       VARCHAR(50),
    @Saved           INT OUTPUT,
    @RefNos          NVARCHAR(MAX) = N''
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Saved = 0;

    DECLARE @Utr TABLE (UTRNo VARCHAR(50) PRIMARY KEY);
    INSERT INTO @Utr (UTRNo)
    SELECT DISTINCT LEFT(LTRIM(RTRIM(value)), 50)
      FROM STRING_SPLIT(ISNULL(@UTRNos, ''), ',')
     WHERE LTRIM(RTRIM(value)) <> '';

    BEGIN TRY
        BEGIN TRAN;

        INSERT INTO dbo.V3M_FIN_ONLINE_MstTransSettlementDate
               (GroupCode, BranchCode, Gateway, SettelementDate, IsValid, CreatedDate, CreatedBy, UTRNo, SocietyId, IsReconcile)
        SELECT @GroupCode, @BranchCode, @Gateway, @SettelementDate, 1, GETDATE(), @CreatedBy, u.UTRNo, @SocietyId, 0
          FROM @Utr u
         WHERE NOT EXISTS (SELECT 1 FROM dbo.V3M_FIN_ONLINE_MstTransSettlementDate m
                            WHERE m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode
                              AND m.Gateway = @Gateway AND m.UTRNo = u.UTRNo);

        SET @Saved = @@ROWCOUNT;

        UPDATE t
           SET IsSettled = 1
          FROM dbo.V3M_FIN_Online_InitiateTransDetails t
          INNER JOIN (SELECT DISTINCT LTRIM(RTRIM(value)) AS RefNo
                        FROM STRING_SPLIT(ISNULL(@RefNos, N''), N',')
                       WHERE LTRIM(RTRIM(value)) <> N'') r
                  ON r.RefNo COLLATE DATABASE_DEFAULT = t.RefNo COLLATE DATABASE_DEFAULT
         WHERE t.GroupCode = @GroupCode
           AND t.BranchCode = @BranchCode
           AND UPPER(t.PaymentGateway) = UPPER(@Gateway)
           AND t.Status = 1
           AND ISNULL(t.IsSettled, 0) = 0;

        IF NOT EXISTS (SELECT 1 FROM dbo.V3M_FIN_ONLINE_MstTransSettlementDate
                        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode
                          AND Gateway = @Gateway AND SettelementDate >= @SettelementDate)
        BEGIN
            INSERT INTO dbo.V3M_FIN_ONLINE_MstTransSettlementDate
                   (GroupCode, BranchCode, Gateway, SettelementDate, IsValid, CreatedDate, CreatedBy, UTRNo, SocietyId, IsReconcile)
            VALUES (@GroupCode, @BranchCode, @Gateway, @SettelementDate, 1, GETDATE(), @CreatedBy, NULL, @SocietyId, 0);
        END

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRAN;
        SET @Saved = -99;
    END CATCH
END
GO
