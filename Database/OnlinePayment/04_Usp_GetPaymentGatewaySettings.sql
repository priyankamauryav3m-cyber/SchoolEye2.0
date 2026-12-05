/* =====================================================================================
   One settings procedure for every payment gateway (PHONEPE, PAYTM, ...).
   Columns of V3M_FIN_PaymentGateway -> PaymentGatewaySettings:
       MerchantId    -> MerchantId    (PhonePe merchant id / Paytm MID)
       EncryptionKey -> MerchantKey   (PhonePe client id   / Paytm merchant key)
       Salt          -> MerchantSalt  (PhonePe client secret / Paytm website name)
       HashSequence  -> HashKey       (PhonePe webhook credential)
       SettlementURL / IsSettlementProcess -> SettlementUrl / IsSettlementProcess (Settle Transaction)
   @PGID 0 = latest valid row of the gateway. PHONEPE also matches the old name PHONEPAY.
   EXEC Usp_GetPaymentGatewaySettings '01','01','PAYTM'
   EXEC Usp_GetPaymentGatewaySettings '01','01','PHONEPE',2
   Rollback: 99_OnlinePayment_Rollback.sql
   ===================================================================================== */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

CREATE OR ALTER PROCEDURE dbo.Usp_GetPaymentGatewaySettings
    @GroupCode  VARCHAR(10),
    @BranchCode VARCHAR(10),
    @Gateway    VARCHAR(20),
    @PGID       INT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET @Gateway = UPPER(LTRIM(RTRIM(ISNULL(@Gateway, ''))));

    SELECT TOP (1)
           pg.PGID,
           @Gateway                         AS Gateway,
           LTRIM(RTRIM(pg.GatewayTye))      AS GatewayType,
           LTRIM(RTRIM(pg.GatewayURL))      AS GatewayUrl,
           LTRIM(RTRIM(pg.VerifyURL))       AS VerifyUrl,
           LTRIM(RTRIM(pg.MerchantId))      AS MerchantId,
           LTRIM(RTRIM(pg.EncryptionKey))   AS MerchantKey,
           LTRIM(RTRIM(pg.Salt))            AS MerchantSalt,
           LTRIM(RTRIM(pg.HashSequence))    AS HashKey,
           LTRIM(RTRIM(pg.ProductId))       AS ProductId,
           LTRIM(RTRIM(pg.SettlementURL))   AS SettlementUrl,
           ISNULL(pg.IsSettlementProcess, 0) AS IsSettlementProcess
    FROM dbo.V3M_FIN_PaymentGateway pg WITH (NOLOCK)
    WHERE pg.GroupCode = @GroupCode
      AND pg.BranchCode = @BranchCode
      AND pg.IsValid = 1
      AND (ISNULL(@PGID, 0) = 0 OR pg.PGID = @PGID)
      AND (UPPER(LTRIM(RTRIM(pg.Gateway))) = @Gateway
           OR (@Gateway = 'PHONEPE' AND UPPER(LTRIM(RTRIM(pg.Gateway))) = 'PHONEPAY'))
      AND ISNULL(LTRIM(RTRIM(pg.EncryptionKey)), N'') <> N''
      AND ISNULL(LTRIM(RTRIM(pg.Salt)), '') <> ''
    ORDER BY pg.PGID DESC;
END
GO
