/* ============================================================================
   WhatsApp / SMS - student + parent numbers of one registration
   FatherWhatsAppNo : WhatsApp goes here
   SMSMobileNo      : SMS goes here
   Used by SendSMSService.GetRegistrationWhatsAppContactAsync
   Rollback: 99_WhatsApp_Rollback.sql
   ============================================================================ */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

CREATE OR ALTER PROC [dbo].[Alert_Usp_GetRegistrationMessageContact]
    @RegistrationId bigint,
    @GroupCode      varchar(10),
    @BranchCode     varchar(10)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TOP (1)
           R.RegistrationId,
           R.GroupCode,
           R.BranchCode,
           R.RegistrationNo,
           R.ChildFirstName,
           R.ChildMiddleName,
           R.ChildLastName,
           R.DateOfBirth,
           R.ClassCode,
           P.FatherName,
           P.FatherWhatsAppNo,
           P.FatherContactNo,
           P.SMSMobileNo
    FROM Adm_Registration R WITH (NOLOCK)
    INNER JOIN ADM_ParentDetails P WITH (NOLOCK) ON P.RegistrationId = R.RegistrationId
    WHERE R.RegistrationId = @RegistrationId
      AND R.GroupCode      = @GroupCode
      AND R.BranchCode     = @BranchCode;
END
GO
