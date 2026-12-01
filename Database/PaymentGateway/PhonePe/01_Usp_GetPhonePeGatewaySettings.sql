/* ============================================================================
   PhonePe (Standard Checkout v2): credentials of a branch from V3M_FIN_PaymentGateway

   One row per branch with Gateway = 'PHONEPE' and IsValid = 1:
     MerchantId     = PhonePe Merchant ID (reference only, e.g. M235...)
     EncryptionKey  = PhonePe Client ID
     Salt           = PhonePe Client Secret
     HashSequence   = webhook credential "username:password" (same as set in the PhonePe dashboard)
   Client Version is 1 (PhonePe gives 1 with the credentials).
   The API urls (sandbox / production) are in appsettings (PhonePe section), not here.

   Rollback: DROP PROCEDURE dbo.Usp_GetPhonePeGatewaySettings;
   ============================================================================ */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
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
