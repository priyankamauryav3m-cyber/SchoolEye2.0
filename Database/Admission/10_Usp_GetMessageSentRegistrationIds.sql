/* ============================================================================
   View Registration (/ViewRegistration): registrations that were sent a message
   A message of the Send Message popup is saved per student in Alert_SmsEmailToBeSend
   (RecipientType 'Student', RecipientId = RegistrationId, Status 1 = sent).
   The page colours these rows.
   Rollback: DROP PROCEDURE dbo.Usp_GetMessageSentRegistrationIds;
   ============================================================================ */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

CREATE OR ALTER PROCEDURE dbo.Usp_GetMessageSentRegistrationIds
    @GroupCode  VARCHAR(50),
    @BranchCode VARCHAR(50),
    @SessionId  BIGINT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT DISTINCT TRY_CAST(a.RecipientId AS BIGINT) AS RegistrationId
    FROM dbo.Alert_SmsEmailToBeSend a WITH (NOLOCK)
    WHERE a.GroupCode = @GroupCode
      AND a.BranchCode = @BranchCode
      AND a.SessionId = @SessionId
      AND a.RecipientType = 'Student'
      AND a.Status = 1
      AND TRY_CAST(a.RecipientId AS BIGINT) IS NOT NULL;
END
GO
