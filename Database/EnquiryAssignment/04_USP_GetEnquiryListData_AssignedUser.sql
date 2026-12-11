/* ============================================================================
   View Master Enquiry - 04 : View Enquiry (/enquiry) list shows only assigned enquiries to staff users
   (run after 02)

   Change: new optional LAST parameter @UserSid (default NULL -> old behaviour, nothing changes for a
   caller that does not pass it) + one extra filter before ORDER BY. Rest of the procedure is unchanged.

   Rule (ENQ_FnEnquiryAccessLevel):
     - /ViewMasterEnquiry activity not created yet           -> everybody sees all (old behaviour)
     - user's role has /ViewMasterEnquiry activity           -> sees all
     - any other staff user                                  -> only enquiries assigned to him / her,
                                                                plus own entered enquiries not assigned to anybody

   NOTE: built from the LOCAL DB copy of USP_GetEnquiryListData. Compare with live before running.
   Rollback: 99_Rollback_EnquiryAssignment.sql restores the original definition.
   ============================================================================ */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

--  EXEC USP_GetEnquiryListData '01','01',1043,'',null,null, '1', NULL,null,null,null,null,'Google', 15059
CREATE OR ALTER PROCEDURE [dbo].[USP_GetEnquiryListData]
(
    @GroupCode VARCHAR(20), @BranchCode   VARCHAR(20), @SessionId   Bigint, @Course  VARCHAR(20) = NULL,
    @FromDate  DATE = NULL, @ToDate  DATE = NULL,
    @DateWorkAs  VARCHAR(10) = NULL,@FollowStatus  VARCHAR(10) = NULL, @AppliedFrom   VARCHAR(10) = NULL,
    @StudentName  VARCHAR(100) = NULL,  @MobileNo VARCHAR(20) = NULL  ,@RegistrationNo varchar(10)=NULL ,
    @Source VARCHAR(MAX) = NULL,
    @UserSid INT = NULL
)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @RestrictToUser BIT = 0, @LoginUserName VARCHAR(100) = NULL;
    IF ISNULL(@UserSid, 0) > 0 AND (SELECT AccessLevel FROM dbo.ENQ_FnEnquiryAccessLevel(@UserSid)) = 0
    BEGIN
        SET @RestrictToUser = 1;
        SELECT @LoginUserName = UserName FROM dbo.MstUsers WITH (NOLOCK) WHERE UserSid = @UserSid;
    END

   SELECT
    EnquiryId,
    Sessionid,
    EnquiryNo,
    ISNULL(StudentFirstName, '') AS StudentFirstName,
    ISNULL(StudentMiddleName, '') AS StudentMiddleName,
    ISNULL(StudentLastName, '') AS StudentLastName,
    ISNULL(FatherName, '') AS FatherName,
    ISNULL(MobileNo, '') AS MobileNo,
    ISNULL(ContactNo, '') AS ContactNo,
    ISNULL(Area, '') AS Area,
    ISNULL(EnquiryType, '') AS EnquiryType,
    ISNULL(LastSchool, '') AS LastSchool,
    ReminderDateTime,
    ISNULL(NextFollowupAction, '') AS NextFollowupAction,
    ISNULL(Gender, '') AS Gender,
    ISNULL(Address, '') AS Address,
    ISNULL(Email, '') AS Email,
    ISNULL(Remarks, '') AS Remarks,
    ISNULL(ClassCode, '') AS ClassCode,
    ISNULL(SourceofEnquiry, '') AS SourceofEnquiry,
    ISNULL(MotherName, '') AS MotherName,
    TRY_CONVERT(DATE, DOB, 103) AS DateOfBirth,
    ISNULL(ClassName, '') AS ClassName,
    TRY_CONVERT(DATETIME, AppliedDate, 103) AS EnquiryDate,

    ISNULL(CreatedBy, '') AS CreatedBy,
    EnquiryStatus,
    ISNULL(IsOnline, 0) AS IsOnline,
    ISNULL(RegistrationNo, '') AS RegistrationNo,
    ISNULL(LastFollowUpId, '') AS LastFollowUpId,
    ISNULL(NextFollowupDate, '') AS NextFollowupDate,
    ISNULL(FollowUpRemark, '') AS FollowUpRemark,
    FollowupStatus,
    ISNULL(FollowupStatusName, '') AS FollowupStatusName  ,
    vw.SourceOfEnquiry
FROM vwEnquiryDetails  vw
  WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId
      AND ( ISNULL(LTRIM(RTRIM(@RegistrationNo)), '') = '' OR ( @RegistrationNo = '0' AND TRY_CONVERT(BIGINT, RegistrationNo) > 0 ) OR ( @RegistrationNo <> '0' AND RegistrationNo = @RegistrationNo ) )
       --AND (RegistrationNo IS NULL OR RegistrationNo = '' OR RegistrationNo = @RegistrationNo)
      AND (@Course IS NULL OR @Course = '' OR ClassCode = @Course)
      AND ( NULLIF(@Source, '') IS NULL OR SourceOfEnquiry IN ( SELECT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@Source, ',') WHERE LTRIM(RTRIM(value)) <> '' ) )
      AND (@MobileNo IS NULL OR @MobileNo = '' OR MobileNo = @MobileNo)
      and IsValid=1
      AND (@StudentName IS NULL OR @StudentName = '' OR StudentFirstName LIKE '%' + @StudentName + '%')
      AND (    @FromDate IS NULL OR @ToDate IS NULL
      OR ( (@DateWorkAs = '1' AND NextDate >= @FromDate AND NextDate < DATEADD(DAY, 1, @ToDate) )
      OR
    (ISNULL(@DateWorkAs,'0') <> '1'
     AND TRY_CONVERT(DATE, AppliedDate, 103) >= @FromDate
     AND TRY_CONVERT(DATE, AppliedDate, 103) < DATEADD(DAY, 1, @ToDate)
    )
   )
)
      AND (@FollowStatus IS NULL OR @FollowStatus = '-1' OR FollowupStatus = @FollowStatus)
      AND (@AppliedFrom IS NULL OR @AppliedFrom = '-1' OR ISNULL(IsOnline,0) = @AppliedFrom)
      AND ( @RestrictToUser = 0
            OR EXISTS (SELECT 1 FROM dbo.ENQ_EnquiryAssignment ea WITH (NOLOCK)
                       WHERE ea.GroupCode COLLATE DATABASE_DEFAULT = vw.GroupCode COLLATE DATABASE_DEFAULT AND ea.BranchCode COLLATE DATABASE_DEFAULT = vw.BranchCode COLLATE DATABASE_DEFAULT AND ea.EnquiryId = vw.EnquiryId
                         AND ea.IsActive = 1 AND ea.AssignedToUserSid = @UserSid)
            OR ( vw.CreatedBy = @LoginUserName
                 AND NOT EXISTS (SELECT 1 FROM dbo.ENQ_EnquiryAssignment ea WITH (NOLOCK)
                                 WHERE ea.GroupCode COLLATE DATABASE_DEFAULT = vw.GroupCode COLLATE DATABASE_DEFAULT AND ea.BranchCode COLLATE DATABASE_DEFAULT = vw.BranchCode COLLATE DATABASE_DEFAULT AND ea.EnquiryId = vw.EnquiryId
                                   AND ea.IsActive = 1) ) )
    ORDER BY EnquiryDate DESC, EnquiryId DESC
END
GO
