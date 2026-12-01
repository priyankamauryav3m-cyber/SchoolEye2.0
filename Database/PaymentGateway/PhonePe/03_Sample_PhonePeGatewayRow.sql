/* ============================================================================
   SAMPLE ONLY: PhonePe credentials of one branch. Fill your own values and run it manually.
   Never commit real credentials in this file (real ones go in a *.local.sql file, git ignored).

   MerchantId    = Merchant ID        (reference only)
   EncryptionKey = Client ID          (PhonePe dashboard -> Developer Settings)
   Salt          = Client Secret
   HashSequence  = webhook "username:password" (the same username / password given in the
                   PhonePe dashboard webhook setup; webhook url = <API>/api/PhonePe/Webhook)
   ============================================================================ */
/*
INSERT INTO V3M_FIN_PaymentGateway
    (GroupCode, BranchCode, Gateway, GatewayURL, MerchantId, EncryptionKey, Salt, HashSequence,
     GatewayTye, VerifyURL, SuccessURL, IsSettlementProcess, IsValid, CreatedDate, CreatedBy)
VALUES
    ('<GroupCode>', '<BranchCode>', 'PHONEPE', N'https://api.phonepe.com/apis/pg', N'<MerchantId>', N'<ClientId>', '<ClientSecret>', NULL,
     'PRODUCTION', N'https://api.phonepe.com/apis/pg/checkout/v2/order', N'https://seapp.schooleye.in/summer-activity-checkout', 0, 1, GETDATE(), 'admin');
*/
