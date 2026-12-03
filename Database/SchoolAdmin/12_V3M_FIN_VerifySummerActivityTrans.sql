/* ============================================================================
   Online Transactions - Summer Activity: Verify Transaction (/OnlineTransForSummerActivity)

   Order details come from the existing GetOnlineSummerActivityDetailsByRefNo (not changed here).

   1) TVP  dbo.FIN_SummerActivityVerifyType      (new - RefNo + gateway result of each verified order)
   2) V3M_FIN_SaveSummerActivityVerifyResult      (new - saves all gateway results in one transaction)
   3) drops V3M_FIN_GetSummerActivityOrdersForVerify if an earlier version of this script created it

   Save rules (only orders of @GroupCode / @BranchCode / @PaymentGateway):
     Status 1 (gateway COMPLETED): order -> Status 1 / PaymentStatus 1 + TransId / mode,
                                   registration (OtherActivities) -> IsFeePaid 1 + bank details
     Status 2 (gateway FAILED)   : order -> Status 2 / PaymentStatus 2, only while it is still Initiated (0)
     an order that is already Successful is never changed.
   Returns the RefNo / new Status of every order that was actually changed.

   Rollback:
      DROP PROCEDURE IF EXISTS dbo.V3M_FIN_SaveSummerActivityVerifyResult;
      DROP TYPE IF EXISTS dbo.FIN_SummerActivityVerifyType;
   ============================================================================ */

DROP PROCEDURE IF EXISTS dbo.V3M_FIN_GetSummerActivityOrdersForVerify;
GO

IF TYPE_ID(N'dbo.FIN_SummerActivityVerifyType') IS NULL
    CREATE TYPE dbo.FIN_SummerActivityVerifyType AS TABLE
    (
        RefNo         NVARCHAR(100) NOT NULL PRIMARY KEY,
        Status        INT           NULL,
        TransId       NVARCHAR(200) NULL,
        ModeOfPayment VARCHAR(20)   NULL,
        UTRNo         VARCHAR(50)   NULL
    );
GO

CREATE OR ALTER PROCEDURE dbo.V3M_FIN_SaveSummerActivityVerifyResult
    @GroupCode      VARCHAR(10),
    @BranchCode     VARCHAR(10),
    @PaymentGateway VARCHAR(50),
    @Results        dbo.FIN_SummerActivityVerifyType READONLY,
    @Updated        INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Updated = 0;

    DECLARE @Changed TABLE (RefNo NVARCHAR(100), Status INT);

    BEGIN TRY
        BEGIN TRAN;

        UPDATE oa
           SET IsFeePaid     = 1,
               BankTransacId = LEFT(r.TransId, 50),
               RefNo         = LEFT(t.RefNo, 50),
               TransacDate   = GETDATE(),
               UTRNo         = r.UTRNo,
               PaymentMode   = r.ModeOfPayment
          FROM dbo.OtherActivities oa
          INNER JOIN dbo.V3M_FIN_Online_SummerActivities_InitiateTransDetails t WITH (UPDLOCK)
                  ON t.OAId = oa.OAId AND t.GroupCode = oa.GroupCode AND t.BranchCode = oa.BranchCode
          INNER JOIN @Results r ON r.RefNo COLLATE DATABASE_DEFAULT = t.RefNo COLLATE DATABASE_DEFAULT
         WHERE t.GroupCode = @GroupCode
           AND t.BranchCode = @BranchCode
           AND t.PaymentGateway = @PaymentGateway
           AND t.TransType = 'SummerActivity'
           AND r.Status = 1
           AND ISNULL(t.Status, 0) <> 1
           AND ISNULL(oa.IsFeePaid, 0) = 0;

        UPDATE t
           SET Status        = 1,
               PaymentStatus = 1,
               TransId       = r.TransId,
               ModeOfPayment = r.ModeOfPayment
        OUTPUT inserted.RefNo, 1 INTO @Changed (RefNo, Status)
          FROM dbo.V3M_FIN_Online_SummerActivities_InitiateTransDetails t
          INNER JOIN @Results r ON r.RefNo COLLATE DATABASE_DEFAULT = t.RefNo COLLATE DATABASE_DEFAULT
         WHERE t.GroupCode = @GroupCode
           AND t.BranchCode = @BranchCode
           AND t.PaymentGateway = @PaymentGateway
           AND t.TransType = 'SummerActivity'
           AND r.Status = 1
           AND ISNULL(t.Status, 0) <> 1;

        UPDATE t
           SET Status        = 2,
               PaymentStatus = 2
        OUTPUT inserted.RefNo, 2 INTO @Changed (RefNo, Status)
          FROM dbo.V3M_FIN_Online_SummerActivities_InitiateTransDetails t
          INNER JOIN @Results r ON r.RefNo COLLATE DATABASE_DEFAULT = t.RefNo COLLATE DATABASE_DEFAULT
         WHERE t.GroupCode = @GroupCode
           AND t.BranchCode = @BranchCode
           AND t.PaymentGateway = @PaymentGateway
           AND t.TransType = 'SummerActivity'
           AND r.Status = 2
           AND ISNULL(t.Status, 0) = 0;

        COMMIT TRAN;
        SELECT @Updated = COUNT(1) FROM @Changed;
        SELECT RefNo, Status FROM @Changed;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRAN;
        SET @Updated = -99;
    END CATCH
END
GO
