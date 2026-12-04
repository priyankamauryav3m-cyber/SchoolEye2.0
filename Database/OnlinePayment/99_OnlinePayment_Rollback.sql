/* Rollback of 02_OptionalFeeOnlinePayment.sql (no table was created; rows written to the old online tables stay).
   Deploy the previous API first: the new API passes @PGID to Usp_GetPhonePeGatewaySettings. */

/* 04: common gateway settings. Deploy the previous API first (it calls Usp_GetPhonePeGatewaySettings).
   Rows with Gateway = 'PAYTM' stay (disable with IsValid = 0 if needed). */
IF OBJECT_ID('dbo.Usp_GetPaymentGatewaySettings', 'P') IS NOT NULL
    DROP PROCEDURE dbo.Usp_GetPaymentGatewaySettings;
GO

IF OBJECT_ID('dbo.V3M_FIN_GetOptionalFeePaymentReceipt', 'P') IS NOT NULL
    DROP PROCEDURE dbo.V3M_FIN_GetOptionalFeePaymentReceipt;
GO
IF OBJECT_ID('dbo.V3M_FIN_FailOptionalFeePayment', 'P') IS NOT NULL
    DROP PROCEDURE dbo.V3M_FIN_FailOptionalFeePayment;
GO
IF OBJECT_ID('dbo.V3M_FIN_CompleteOptionalFeePayment', 'P') IS NOT NULL
    DROP PROCEDURE dbo.V3M_FIN_CompleteOptionalFeePayment;
GO
IF OBJECT_ID('dbo.V3M_FIN_GetOptionalFeeOnlineOrder', 'P') IS NOT NULL
    DROP PROCEDURE dbo.V3M_FIN_GetOptionalFeeOnlineOrder;
GO
IF OBJECT_ID('dbo.USP_Online_InitiateOPTFeeDetails', 'P') IS NOT NULL
    DROP PROCEDURE dbo.USP_Online_InitiateOPTFeeDetails;
GO
IF OBJECT_ID('dbo.V3M_FIN_GetPaymentGatewayForFee', 'P') IS NOT NULL
    DROP PROCEDURE dbo.V3M_FIN_GetPaymentGatewayForFee;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_GetPhonePeGatewaySettings
    @GroupCode  VARCHAR(10),
    @BranchCode VARCHAR(10)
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
      AND UPPER(LTRIM(RTRIM(pg.Gateway))) = 'PHONEPE'
      AND ISNULL(LTRIM(RTRIM(pg.EncryptionKey)), N'') <> N''
      AND ISNULL(LTRIM(RTRIM(pg.Salt)), '') <> ''
    ORDER BY pg.PGID DESC;
END
GO

/* Gateway flags set by step 9 of 02 (only if you want them back to NULL):
   UPDATE dbo.V3M_FIN_PaymentGateway SET IsSummerActivity = NULL, IsOptionalFee = NULL WHERE PGID IN (<PGID list shown by 02>); */

/* 03 (V3M_FIN_UspGetOPTFeeHeadDetailForOnlinePayment): re-run the earlier version of
   03_V3M_FIN_UspGetOPTFeeHeadDetailForOnlinePayment.sql from git (paid only from V3M_FIN_MstStudentBankReceived). */
