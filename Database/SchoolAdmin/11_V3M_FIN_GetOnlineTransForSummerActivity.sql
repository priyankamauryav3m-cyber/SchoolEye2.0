/* ============================================================================
   Online Transactions - Summer Activity (/OnlineTransForSummerActivity, Super Admin)

   1) V3M_FIN_GetPaymentGatewayList          (new - gateways of a group / branch for the dropdown)
   2) V3M_FIN_GetOnlineTransForSummerActivity (new - search of V3M_FIN_Online_SummerActivities_InitiateTransDetails)

   Read only: no table or data change.

   !! If V3M_FIN_GetOnlineTransForSummerActivity already exists on the server, script it out first
      (sp_helptext 'V3M_FIN_GetOnlineTransForSummerActivity') and keep it as the rollback:
      CREATE OR ALTER replaces it.

   Status of a transaction: 0 / NULL = Initiated, 1 = Successful, anything else = Failed.
   @TransStatus filter: -2 = All, 0 = Initiated, 1 = Successful, 2 = Failed.

   Rollback:
      DROP PROCEDURE IF EXISTS dbo.V3M_FIN_GetOnlineTransForSummerActivity;
      DROP PROCEDURE IF EXISTS dbo.V3M_FIN_GetPaymentGatewayList;
      (or restore the saved script of an older version)
   ============================================================================ */

CREATE OR ALTER PROCEDURE dbo.V3M_FIN_GetPaymentGatewayList
    @GroupCode  VARCHAR(10),
    @BranchCode VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT DISTINCT LTRIM(RTRIM(pg.Gateway)) AS Gateway
      FROM dbo.V3M_FIN_PaymentGateway pg WITH (NOLOCK)
     WHERE pg.GroupCode = @GroupCode
       AND pg.BranchCode = @BranchCode
       AND ISNULL(LTRIM(RTRIM(pg.Gateway)), '') <> ''
     ORDER BY Gateway;
END
GO

/* exec V3M_FIN_GetOnlineTransForSummerActivity '01','01',1043,'','',-2,'2026-01-01','2026-12-31','SUMMERACTIVITY' */
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_GetOnlineTransForSummerActivity
    @GroupCode      VARCHAR(10),
    @BranchCode     VARCHAR(10),
    @SessionId      BIGINT       = 0,
    @PaymentGateway VARCHAR(50)  = '',
    @OrderId        VARCHAR(100) = '',
    @TransStatus    INT          = -2,
    @TransFromDate  DATE         = NULL,
    @TransToDate    DATE         = NULL,
    @TransType      VARCHAR(30)  = 'SUMMERACTIVITY'
AS
BEGIN
    SET NOCOUNT ON;

    SELECT t.RefNo                                              AS TransId,
           t.TransId                                            AS BankTransId,
           t.OAId,
           sa.SAId                                              AS ActivityId,
           sa.ActivityName,
           LTRIM(RTRIM(ISNULL(oa.StudentName, '') + ' ' + ISNULL(oa.StudentLastName, ''))) AS StudentName,
           COALESCE(NULLIF(t.ContactNo, ''), NULLIF(oa.MobileNo, ''), CAST(oa.Mobile AS VARCHAR(20)),
                    CAST(oa.ParentMobile AS VARCHAR(20)))       AS ContactNo,
           t.Amount,
           t.TransDate,
           t.TransType                                          AS FeeType,
           t.PaymentGateway,
           t.ModeOfPayment,
           ISNULL(t.Status, 0)                                  AS TransStatus,
           CASE ISNULL(t.Status, 0) WHEN 0 THEN 'Initiated'
                                    WHEN 1 THEN 'Successful'
                                    ELSE 'Failed' END           AS StatusName,
           t.SessionId
      FROM dbo.V3M_FIN_Online_SummerActivities_InitiateTransDetails t WITH (NOLOCK)
      LEFT JOIN dbo.OtherActivities oa WITH (NOLOCK)
             ON oa.OAId = t.OAId
            AND oa.GroupCode = t.GroupCode
            AND oa.BranchCode = t.BranchCode
      LEFT JOIN dbo.SummerActivities sa WITH (NOLOCK)
             ON sa.SAId = oa.Activity
            AND sa.GroupCode = oa.GroupCode
            AND sa.BranchCode = oa.BranchCode
     WHERE t.GroupCode = @GroupCode
       AND t.BranchCode = @BranchCode
       AND t.TransType = @TransType
       AND (@SessionId = 0 OR t.SessionId = @SessionId)
       AND (ISNULL(@PaymentGateway, '') = '' OR t.PaymentGateway = @PaymentGateway)
       AND (ISNULL(@OrderId, '') = '' OR t.RefNo = @OrderId)
       AND (@TransStatus = -2
            OR (@TransStatus IN (0, 1) AND ISNULL(t.Status, 0) = @TransStatus)
            OR (@TransStatus = 2 AND ISNULL(t.Status, 0) NOT IN (0, 1)))
       AND (@TransFromDate IS NULL OR t.TransDate >= @TransFromDate)
       AND (@TransToDate IS NULL OR t.TransDate < DATEADD(DAY, 1, @TransToDate))
     ORDER BY t.TransDate DESC, t.SeedId DESC;
END
GO
