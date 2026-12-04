/* =====================================================================================
   Optional fee online payment (optional-fee-login -> pay-optional-fee -> PhonePe)
   + one common gateway lookup for every fee type.

   Uses the OLD online tables (same as the old application):
       V3M_FIN_Online_InitiateFeeDetails   one row per selected fee head (InitiateRefNo = RefNo,
                                           ChallanId = V3M_FIN_DetOptionalGroupFeeHeadMapping.SeedId,
                                           because one fee head can be in two optional groups; old rows have 0)
       V3M_FIN_Online_InitiateTransDetails one row per payment attempt (TransType = 'OPTFee')
       Status: 0 initiated, 1 success, -1 failed
   No table is created or changed.

   Objects:
     1. V3M_FIN_GetPaymentGatewayForFee        (new)   gateway of a fee type (old GetPaymentGateWaysDetails)
     2. Usp_GetPhonePeGatewaySettings          (alter) optional @PGID, PHONEPE / PHONEPAY name
     3. USP_Online_InitiateOPTFeeDetails       (new)   old SP corrected for SessionId; amount from the DB
     4. V3M_FIN_GetOptionalFeeOnlineOrder      (new)
     5. V3M_FIN_CompleteOptionalFeePayment     (new)
     6. V3M_FIN_FailOptionalFeePayment         (new)
     7. V3M_FIN_GetOptionalFeePaymentReceipt   (new)
     8. Usp_GetDefaultSettingValue             (same as before)
     9. Gateway flags of the existing PHONEPE rows (data, see the note there)
   Run 03_V3M_FIN_UspGetOPTFeeHeadDetailForOnlinePayment.sql after this one.
   Rollback: 99_OnlinePayment_Rollback.sql
   ===================================================================================== */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

/* ---------------------------------------------------------------------------------------
   1. Gateways a fee type may use (Is... flags). OPTFEE / TUTIONFEE: only the gateway of the
      student's society (as the old GetPaymentGateWaysDetails did). First row = used.
   EXEC V3M_FIN_GetPaymentGatewayForFee '01','01','OPTFEE',1043,130303
   EXEC V3M_FIN_GetPaymentGatewayForFee '01','01','SUMMERACTIVITY'
   --------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_GetPaymentGatewayForFee
    @GroupCode  VARCHAR(10),
    @BranchCode VARCHAR(10),
    @FeeType    VARCHAR(30),
    @SessionId  BIGINT = 0,
    @StudentId  BIGINT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET @FeeType = UPPER(LTRIM(RTRIM(ISNULL(@FeeType, ''))));

    DECLARE @BySociety BIT = CASE WHEN @FeeType IN ('OPTFEE', 'TUTIONFEE') THEN 1 ELSE 0 END;
    DECLARE @SocietyId INT = NULL;

    IF @BySociety = 1
    BEGIN
        SELECT TOP (1) @SocietyId = ISNULL(sm.SocietyId, 0)
          FROM dbo.StudentMaster sm WITH (NOLOCK)
         WHERE sm.GroupCode = @GroupCode AND sm.BranchCode = @BranchCode
           AND sm.StudentId = @StudentId
           AND (@SessionId = 0 OR sm.SessionId = @SessionId)
         ORDER BY sm.SessionId DESC;

        IF @SocietyId IS NULL
            RETURN;
    END

    SELECT pg.PGID, UPPER(LTRIM(RTRIM(pg.Gateway))) AS Gateway
      FROM dbo.V3M_FIN_PaymentGateway pg WITH (NOLOCK)
     WHERE pg.GroupCode = @GroupCode AND pg.BranchCode = @BranchCode AND pg.IsValid = 1
       AND ISNULL(LTRIM(RTRIM(pg.Gateway)), '') <> ''
       AND 1 = CASE @FeeType
                   WHEN 'REGFEE'         THEN ISNULL(pg.IsRegFee, 0)
                   WHEN 'ADMFEE'         THEN ISNULL(pg.IsAdmFee, 0)
                   WHEN 'ALUMNIFEE'      THEN ISNULL(pg.IsAlumniFee, 0)
                   WHEN 'OPTFEE'         THEN ISNULL(pg.IsOptionalFee, 0)
                   WHEN 'TUTIONFEE'      THEN ISNULL(pg.IsTutionFee, 0)
                   WHEN 'SUMMERACTIVITY' THEN ISNULL(pg.IsSummerActivity, 0)
                   ELSE 0
               END
       AND (@BySociety = 0 OR ISNULL(pg.SocietyId, 0) = @SocietyId)
     ORDER BY pg.PGID;
END
GO

/* ---------------------------------------------------------------------------------------
   2. PhonePe settings. @PGID 0 = latest PhonePe row of the branch (old behaviour).
   --------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.Usp_GetPhonePeGatewaySettings
    @GroupCode  VARCHAR(10),
    @BranchCode VARCHAR(10),
    @PGID       INT = 0
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TOP (1)
           pg.PGID,
           LTRIM(RTRIM(pg.MerchantId))    AS MerchantId,
           LTRIM(RTRIM(pg.EncryptionKey)) AS ClientId,
           LTRIM(RTRIM(pg.Salt))          AS ClientSecret,
           N'1'                           AS ClientVersion,
           LTRIM(RTRIM(pg.HashSequence))  AS WebhookCredential
    FROM V3M_FIN_PaymentGateway pg WITH (NOLOCK)
    WHERE pg.GroupCode = @GroupCode
      AND pg.BranchCode = @BranchCode
      AND pg.IsValid = 1
      AND (ISNULL(@PGID, 0) = 0 OR pg.PGID = @PGID)
      AND UPPER(LTRIM(RTRIM(pg.Gateway))) IN ('PHONEPE', 'PHONEPAY')
      AND ISNULL(LTRIM(RTRIM(pg.EncryptionKey)), N'') <> N''
      AND ISNULL(LTRIM(RTRIM(pg.Salt)), '') <> ''
    ORDER BY pg.PGID DESC;
END
GO

/* ---------------------------------------------------------------------------------------
   3. Start of an optional fee payment (old USP_Online_InitiateOPTFeeDetails, SessionId version)
   @DetChallanIds = selected V3M_FIN_DetOptionalGroupFeeHeadMapping.SeedId list ("2,4")
                    (old page: hidden field hchid filled by the ticked check boxes)
   Amount is taken from the mapping, never from the browser.
   @Result: 1 ok, -1 student not found, -2 nothing selected, -3 a head is not valid / expired / not of the class,
            -4 a head is already paid, -99 error
   --------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.USP_Online_InitiateOPTFeeDetails
    @GroupCode      VARCHAR(10),
    @BranchCode     VARCHAR(10),
    @SessionId      BIGINT,
    @StudentId      BIGINT,
    @DetChallanIds  VARCHAR(1000),
    @PaymentGateway VARCHAR(50),
    @CreatedBy      VARCHAR(50),
    @RefNo          VARCHAR(50)    OUTPUT,
    @Amount         DECIMAL(18, 2) OUTPUT,
    @Result         INT            OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT @Result = -99, @RefNo = '0', @Amount = 0;

    DECLARE @ClassCode VARCHAR(20), @ContactNo VARCHAR(20), @Email NVARCHAR(100);
    SELECT TOP (1) @ClassCode = vsd.ClassCode, @ContactNo = vsd.SMSMobileNo, @Email = vsd.FatherEMail
      FROM dbo.vwStudentDetails vsd WITH (NOLOCK)
     WHERE vsd.GroupCode = @GroupCode AND vsd.BranchCode = @BranchCode
       AND vsd.SessionId = @SessionId AND vsd.StudentId = @StudentId;

    IF @ClassCode IS NULL
    BEGIN
        SET @Result = -1; RETURN;
    END

    DECLARE @Selected TABLE (SeedId INT PRIMARY KEY);
    INSERT INTO @Selected (SeedId)
    SELECT DISTINCT TRY_CAST(LTRIM(RTRIM(s.value)) AS INT)
      FROM STRING_SPLIT(ISNULL(@DetChallanIds, ''), ',') s
     WHERE TRY_CAST(LTRIM(RTRIM(s.value)) AS INT) > 0;

    IF NOT EXISTS (SELECT 1 FROM @Selected)
    BEGIN
        SET @Result = -2; RETURN;
    END

    DECLARE @Head TABLE (SeedId INT PRIMARY KEY, FeeHeadId INT, Amount DECIMAL(18, 2));
    INSERT INTO @Head (SeedId, FeeHeadId, Amount)
    SELECT m.SeedId, m.FeeHeadId, m.Amount
      FROM @Selected s
      INNER JOIN dbo.V3M_FIN_DetOptionalGroupFeeHeadMapping m
              ON m.SeedId = s.SeedId
             AND m.ClassCode COLLATE DATABASE_DEFAULT = @ClassCode COLLATE DATABASE_DEFAULT
             AND m.IsValid = 1
             AND m.Amount > 0
             AND (m.TillDate IS NULL OR m.TillDate >= CAST(GETDATE() AS DATE))
      INNER JOIN dbo.V3M_FIN_MstOptionalFeeGroup g
              ON g.SeedId = m.OptFeeGroupId AND g.GroupCode = @GroupCode AND g.BranchCode = @BranchCode AND g.IsValid = 1;

    IF (SELECT COUNT(*) FROM @Head) <> (SELECT COUNT(*) FROM @Selected)
    BEGIN
        SET @Result = -3; RETURN;
    END

    IF EXISTS (SELECT 1
                 FROM dbo.V3M_FIN_Online_InitiateTransDetails t WITH (NOLOCK)
                 INNER JOIN dbo.V3M_FIN_Online_InitiateFeeDetails d WITH (NOLOCK)
                         ON d.InitiateRefNo = t.RefNo
                 INNER JOIN @Head h
                         ON (d.ChallanId > 0 AND d.ChallanId = h.SeedId)
                         OR (d.ChallanId = 0 AND d.FeeHeadId = CAST(h.FeeHeadId AS VARCHAR(50)))
                WHERE t.GroupCode = @GroupCode AND t.BranchCode = @BranchCode
                  AND t.SessionId = @SessionId AND t.StudentId = CAST(@StudentId AS VARCHAR(50))
                  AND t.TransType = 'OPTFee' AND t.Status = 1)
    BEGIN
        SET @Result = -4; RETURN;
    END

    DECLARE @Try INT = 0;
    WHILE @Try < 5
    BEGIN
        SET @RefNo = UPPER(LEFT(CAST(NEWID() AS VARCHAR(36)), 5) + RIGHT(CAST(NEWID() AS VARCHAR(36)), 5));
        IF NOT EXISTS (SELECT 1 FROM dbo.V3M_FIN_Online_InitiateFeeDetails WHERE InitiateRefNo = @RefNo)
           AND NOT EXISTS (SELECT 1 FROM dbo.V3M_FIN_Online_InitiateTransDetails WHERE RefNo = @RefNo)
            BREAK;
        SELECT @Try += 1, @RefNo = '0';
    END
    IF @RefNo = '0'
        RETURN;

    SELECT @Amount = SUM(Amount) FROM @Head;

    BEGIN TRY
        BEGIN TRAN;

        INSERT INTO dbo.V3M_FIN_Online_InitiateFeeDetails
               (DetChallanId, ChallanId, FeeHeadId, DisplayOrder, MonthNo, OnlineCollection, InitiateRefNo, CreatedDate, CreatedBy, Advance, LateFee)
        SELECT 0, h.SeedId, CAST(h.FeeHeadId AS VARCHAR(50)), 1, 0, h.Amount, @RefNo, GETDATE(), @CreatedBy, 0, 0
          FROM @Head h;

        INSERT INTO dbo.V3M_FIN_Online_InitiateTransDetails
               (GroupCode, BranchCode, RefNo, StudentId, Amount, TransDate, PaymentGateway, PaymentStatus,
                Email, ContactNo, TransType, Status, FeeDue, LateFee, SessionId)
        VALUES (@GroupCode, @BranchCode, @RefNo, CAST(@StudentId AS VARCHAR(50)), @Amount, GETDATE(), @PaymentGateway, 0,
                LEFT(@Email, 100), LEFT(@ContactNo, 10), 'OPTFee', 0, 0, 0, @SessionId);

        COMMIT TRAN;
        SET @Result = 1;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        SELECT @Result = -99, @RefNo = '0', @Amount = 0;
    END CATCH
END
GO

/* ---------------------------------------------------------------------------------------
   4. One optional fee order (attempt). Status: 0 initiated, 1 paid, -1 failed
   --------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_GetOptionalFeeOnlineOrder
    @RefNo          VARCHAR(50),
    @PaymentGateway VARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TOP (1)
           t.GroupCode,
           t.BranchCode,
           ISNULL(t.SessionId, 0)                    AS SessionId,
           ISNULL(TRY_CAST(t.StudentId AS BIGINT), 0) AS StudentId,
           CAST(t.RefNo AS VARCHAR(50))              AS RefNo,
           ISNULL(t.Amount, 0)                       AS Amount,
           ISNULL(t.Status, 0)                       AS Status,
           UPPER(LTRIM(RTRIM(t.PaymentGateway)))     AS PaymentGateway
      FROM dbo.V3M_FIN_Online_InitiateTransDetails t WITH (NOLOCK)
     WHERE t.RefNo = @RefNo
       AND t.TransType = 'OPTFee'
       AND (ISNULL(@PaymentGateway, '') = '' OR UPPER(LTRIM(RTRIM(t.PaymentGateway))) = UPPER(@PaymentGateway))
     ORDER BY t.SeedId DESC;
END
GO

/* ---------------------------------------------------------------------------------------
   5. Gateway said COMPLETED. @Result: 1 marked paid, -2 was already paid, -1 not found
   --------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_CompleteOptionalFeePayment
    @RefNo         VARCHAR(50),
    @TransId       NVARCHAR(200),
    @ModeOfPayment VARCHAR(20),
    @Result        INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Result = -99;

    BEGIN TRAN;

    UPDATE dbo.V3M_FIN_Online_InitiateTransDetails
       SET Status        = 1,
           PaymentStatus = 1,
           TransId       = @TransId,
           ModeOfPayment = @ModeOfPayment
     WHERE RefNo = @RefNo
       AND TransType = 'OPTFee'
       AND ISNULL(Status, 0) <> 1;

    IF @@ROWCOUNT > 0
    BEGIN
        UPDATE dbo.V3M_FIN_Online_InitiateFeeDetails
           SET TransRefNo = @TransId
         WHERE InitiateRefNo = @RefNo;
        SET @Result = 1;
    END
    ELSE IF EXISTS (SELECT 1 FROM dbo.V3M_FIN_Online_InitiateTransDetails WHERE RefNo = @RefNo AND TransType = 'OPTFee')
        SET @Result = -2;
    ELSE
        SET @Result = -1;

    COMMIT TRAN;
END
GO

/* ---------------------------------------------------------------------------------------
   6. Gateway said FAILED (only an initiated attempt; a paid one is never changed)
   --------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_FailOptionalFeePayment
    @RefNo VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE dbo.V3M_FIN_Online_InitiateTransDetails
       SET Status = -1, PaymentStatus = -1
     WHERE RefNo = @RefNo
       AND TransType = 'OPTFee'
       AND ISNULL(Status, 0) = 0;
END
GO

/* ---------------------------------------------------------------------------------------
   7. Receipt of a paid order: 1st result = payment, 2nd = fee heads
   --------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_GetOptionalFeePaymentReceipt
    @RefNo VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @GroupCode VARCHAR(50), @BranchCode VARCHAR(50), @SessionId BIGINT, @StudentId BIGINT, @ClassCode VARCHAR(20);

    SELECT TOP (1) @GroupCode = t.GroupCode, @BranchCode = t.BranchCode, @SessionId = t.SessionId,
                   @StudentId = TRY_CAST(t.StudentId AS BIGINT)
      FROM dbo.V3M_FIN_Online_InitiateTransDetails t WITH (NOLOCK)
     WHERE t.RefNo = @RefNo AND t.TransType = 'OPTFee' AND t.Status = 1;

    SELECT TOP (1) @ClassCode = vsd.ClassCode
      FROM dbo.vwStudentDetails vsd WITH (NOLOCK)
     WHERE vsd.GroupCode = @GroupCode AND vsd.BranchCode = @BranchCode
       AND vsd.SessionId = @SessionId AND vsd.StudentId = @StudentId;

    SELECT TOP (1)
           CAST(t.RefNo AS VARCHAR(50)) AS OrderId,
           t.TransId                    AS TransactionId,
           CAST(NULL AS NVARCHAR(50))   AS UtrNo,
           t.ModeOfPayment              AS PaymentMode,
           t.TransDate                  AS PaidOn,
           t.Amount
      FROM dbo.V3M_FIN_Online_InitiateTransDetails t WITH (NOLOCK)
     WHERE t.RefNo = @RefNo AND t.TransType = 'OPTFee' AND t.Status = 1;

    SELECT ISNULL(grp.OptFeeGroupId, 0) AS OptFeeGroupId,
           grp.ActivityGroupName,
           fh.FeeHeadName,
           d.OnlineCollection AS Amount
      FROM dbo.V3M_FIN_Online_InitiateFeeDetails d WITH (NOLOCK)
      INNER JOIN dbo.V3M_FIN_Online_InitiateTransDetails t WITH (NOLOCK)
              ON t.RefNo = d.InitiateRefNo AND t.TransType = 'OPTFee' AND t.Status = 1
      LEFT JOIN dbo.V3M_FIN_MstFeeHead fh WITH (NOLOCK)
             ON CAST(fh.FeeHeadId AS VARCHAR(50)) = d.FeeHeadId
            AND fh.GroupCode  COLLATE DATABASE_DEFAULT = t.GroupCode  COLLATE DATABASE_DEFAULT
            AND fh.BranchCode COLLATE DATABASE_DEFAULT = t.BranchCode COLLATE DATABASE_DEFAULT
      OUTER APPLY (SELECT TOP (1) g.SeedId AS OptFeeGroupId, g.ActivityGroupName
                     FROM dbo.V3M_FIN_DetOptionalGroupFeeHeadMapping m WITH (NOLOCK)
                     INNER JOIN dbo.V3M_FIN_MstOptionalFeeGroup g WITH (NOLOCK)
                             ON g.SeedId = m.OptFeeGroupId AND g.GroupCode = t.GroupCode AND g.BranchCode = t.BranchCode
                    WHERE (d.ChallanId > 0 AND m.SeedId = d.ChallanId)
                       OR (d.ChallanId = 0 AND CAST(m.FeeHeadId AS VARCHAR(50)) = d.FeeHeadId
                           AND m.ClassCode COLLATE DATABASE_DEFAULT = @ClassCode COLLATE DATABASE_DEFAULT)
                    ORDER BY CASE WHEN m.SeedId = d.ChallanId THEN 0 ELSE 1 END, m.IsValid DESC, m.SeedId DESC) grp
     WHERE d.InitiateRefNo = @RefNo
     ORDER BY grp.ActivityGroupName, fh.FeeHeadName;
END
GO

/* ---------------------------------------------------------------------------------------
   8. (unchanged) one DefaultSettings value
   --------------------------------------------------------------------------------------- */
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

/* ---------------------------------------------------------------------------------------
   9. DATA: the gateway is now picked by fee type (Is... flags), like the old application.
      The existing PHONEPE rows have every flag NULL, so summer activity would stop finding
      its gateway. This turns on Summer Activity + Optional Fee ONLY on PHONEPE rows whose
      flags were never set (all NULL). Rows already configured are not touched.
      Undo: UPDATE V3M_FIN_PaymentGateway SET IsSummerActivity = NULL, IsOptionalFee = NULL WHERE PGID IN (...)
   --------------------------------------------------------------------------------------- */
SELECT PGID, GroupCode, BranchCode, Gateway, IsSummerActivity, IsOptionalFee, SocietyId AS BeforeUpdate
  FROM dbo.V3M_FIN_PaymentGateway
 WHERE UPPER(LTRIM(RTRIM(Gateway))) IN ('PHONEPE', 'PHONEPAY') AND IsValid = 1;

UPDATE dbo.V3M_FIN_PaymentGateway
   SET IsSummerActivity = 1, IsOptionalFee = 1
 WHERE UPPER(LTRIM(RTRIM(Gateway))) IN ('PHONEPE', 'PHONEPAY')
   AND IsValid = 1
   AND IsRegFee IS NULL AND IsAdmFee IS NULL AND IsTutionFee IS NULL
   AND IsOptionalFee IS NULL AND IsAlumniFee IS NULL AND IsSummerActivity IS NULL;
GO
