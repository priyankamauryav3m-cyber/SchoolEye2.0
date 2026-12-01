/* ============================================================================
   WhatsApp / SMS - provider credentials of a group / branch (DefaultSettings)
   One row:
     WhatsAppProvider / WhatsAppToken / WhatsAppApiKey   (WHATSAPPPROVIDER / WHATSAPPTOKEN / WHATSAPPAPIKEY)
     SmsProvider / SmsUserName / SmsPassword / SmsSenderId (SMSProvider / SMSUserName / SMSPassword / SMSSenderId)
   A key saved more than once -> the latest row (highest DID) wins.
   KeyName match is case-insensitive (UPPER), values are trimmed.
   Used by SendSMSService.GetMessageSettingsAsync
   Rollback: 99_WhatsApp_Rollback.sql
   ============================================================================ */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

CREATE OR ALTER PROC [dbo].[Alert_Usp_GetMessageProviderSettings]
    @GroupCode  varchar(10),
    @BranchCode varchar(10)
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH S AS
    (
        SELECT UPPER(LTRIM(RTRIM(KeyName)))                     AS KeyName,
               NULLIF(LTRIM(RTRIM(KeyValue)), '')               AS KeyValue,
               ROW_NUMBER() OVER (PARTITION BY UPPER(LTRIM(RTRIM(KeyName))) ORDER BY DID DESC) AS Rn
        FROM DefaultSettings WITH (NOLOCK)
        WHERE GroupCode  = @GroupCode
          AND BranchCode = @BranchCode
          AND UPPER(LTRIM(RTRIM(KeyName))) IN ('WHATSAPPPROVIDER', 'WHATSAPPTOKEN', 'WHATSAPPAPIKEY',
                                               'SMSPROVIDER', 'SMSUSERNAME', 'SMSPASSWORD', 'SMSSENDERID')
    )
    SELECT MAX(CASE WHEN KeyName = 'WHATSAPPPROVIDER' THEN KeyValue END) AS WhatsAppProvider,
           MAX(CASE WHEN KeyName = 'WHATSAPPTOKEN'    THEN KeyValue END) AS WhatsAppToken,
           MAX(CASE WHEN KeyName = 'WHATSAPPAPIKEY'   THEN KeyValue END) AS WhatsAppApiKey,
           MAX(CASE WHEN KeyName = 'SMSPROVIDER'      THEN KeyValue END) AS SmsProvider,
           MAX(CASE WHEN KeyName = 'SMSUSERNAME'      THEN KeyValue END) AS SmsUserName,
           MAX(CASE WHEN KeyName = 'SMSPASSWORD'      THEN KeyValue END) AS SmsPassword,
           MAX(CASE WHEN KeyName = 'SMSSENDERID'      THEN KeyValue END) AS SmsSenderId
    FROM S
    WHERE Rn = 1;
END
GO
