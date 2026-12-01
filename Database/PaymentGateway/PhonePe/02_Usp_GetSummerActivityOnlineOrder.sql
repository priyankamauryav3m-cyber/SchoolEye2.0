/* ============================================================================
   Order (RefNo) of a summer activity online payment, used by the PhonePe return page and webhook
   to find the registration of the order before the payment is verified with PhonePe.

   Rollback: DROP PROCEDURE dbo.Usp_GetSummerActivityOnlineOrder;
   ============================================================================ */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

CREATE OR ALTER PROCEDURE dbo.Usp_GetSummerActivityOnlineOrder
    @RefNo          NVARCHAR(100),
    @PaymentGateway VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TOP (1)
           t.GroupCode,
           t.BranchCode,
           t.SessionId,
           t.OAId,
           t.RefNo,
           ISNULL(t.Amount, 0) AS Amount,
           ISNULL(t.Status, 0) AS Status
    FROM V3M_FIN_Online_SummerActivities_InitiateTransDetails t WITH (NOLOCK)
    WHERE t.RefNo = @RefNo
      AND t.PaymentGateway = @PaymentGateway
    ORDER BY t.SeedId DESC;
END
GO
