/* Rollback of the PhonePe scripts (01, 02). The V3M_FIN_PaymentGateway rows are not touched. */
DROP PROCEDURE IF EXISTS dbo.Usp_GetPhonePeGatewaySettings;
DROP PROCEDURE IF EXISTS dbo.Usp_GetSummerActivityOnlineOrder;
GO
