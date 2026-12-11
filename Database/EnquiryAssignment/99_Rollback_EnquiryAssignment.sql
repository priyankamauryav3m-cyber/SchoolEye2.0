/* ============================================================================
   View Master Enquiry - ROLLBACK
   1. USP_GetEnquiryListData back to the original definition (without @UserSid)
   2. drops the new procedures / functions
   3. drops the new index on ENQ_FollowUpDetails
   4. drops the three new tables (notification, assignment, log)  ** assignment history + log are LOST - take a backup first if needed **
      (step 4 is commented; un-comment only when you really want to remove the data)
   ============================================================================ */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- 1. original USP_GetEnquiryListData (local DB copy, before 04)
CREATE OR ALTER PROCEDURE [dbo].[USP_GetEnquiryListData]
(
    @GroupCode VARCHAR(20), @BranchCode   VARCHAR(20), @SessionId   Bigint, @Course  VARCHAR(20) = NULL,
    @FromDate  DATE = NULL, @ToDate  DATE = NULL,
    @DateWorkAs  VARCHAR(10) = NULL,@FollowStatus  VARCHAR(10) = NULL, @AppliedFrom   VARCHAR(10) = NULL,
    @StudentName  VARCHAR(100) = NULL,  @MobileNo VARCHAR(20) = NULL  ,@RegistrationNo varchar(10)=NULL ,
    @Source VARCHAR(MAX) = NULL
)
AS
BEGIN
    SET NOCOUNT ON;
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
    ORDER BY EnquiryDate DESC, EnquiryId DESC
END
GO

-- 2. new procedures / functions
DROP PROCEDURE IF EXISTS dbo.ENQ_UspMarkAssignmentNotificationRead;
DROP PROCEDURE IF EXISTS dbo.ENQ_UspGetAssignmentNotificationDetail;
DROP PROCEDURE IF EXISTS dbo.ENQ_UspGetMyAssignmentNotifications;
DROP PROCEDURE IF EXISTS dbo.ENQ_UspGetEnquiryAssignmentLog;
DROP PROCEDURE IF EXISTS dbo.ENQ_UspGetEnquiryAssignmentSummary;
DROP PROCEDURE IF EXISTS dbo.ENQ_UspAssignSelectedEnquiry;
DROP PROCEDURE IF EXISTS dbo.ENQ_UspGetMasterEnquiryList;
DROP PROCEDURE IF EXISTS dbo.ENQ_UspGetAssignableUsers;
DROP PROCEDURE IF EXISTS dbo.ENQ_UspCanAccessEnquiry;
DROP PROCEDURE IF EXISTS dbo.ENQ_UspGetEnquiryAccessLevel;
DROP FUNCTION IF EXISTS dbo.ENQ_FnMasterEnquiryList;
DROP FUNCTION IF EXISTS dbo.ENQ_FnAssignableUsers;
DROP FUNCTION IF EXISTS dbo.ENQ_FnEnquiryAccessLevel;
GO

-- 3. new index
IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.ENQ_FollowUpDetails') AND name = N'IX_ENQ_FollowUpDetails_Enquiry')
    DROP INDEX IX_ENQ_FollowUpDetails_Enquiry ON dbo.ENQ_FollowUpDetails;
GO

-- 4. new tables (DATA LOSS - un-comment only if required)
-- DROP TABLE IF EXISTS dbo.ENQ_EnquiryAssignmentNotification;
-- DROP TABLE IF EXISTS dbo.ENQ_EnquiryAssignment;
-- DROP TABLE IF EXISTS dbo.ENQ_EnquiryAssignmentLog;
-- GO
