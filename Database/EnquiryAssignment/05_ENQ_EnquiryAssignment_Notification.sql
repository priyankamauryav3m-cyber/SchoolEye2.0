/* ============================================================================
   View Master Enquiry - 05 : "task assigned" notification for the user who gets enquiries
   (run after 01-04, then re-run 03 so ENQ_UspAssignSelectedEnquiry writes the notification)

   ENQ_EnquiryAssignmentNotification         : one row per (assign log, user) - shown in the header bell
                                                 and as a pop-up when that user logs in; IsRead = 1 once opened
   ENQ_UspGetMyAssignmentNotifications       : unread + last 7 days for the logged-in user
   ENQ_UspGetAssignmentNotificationDetail    : header + enquiries of one notification (only the owner's)
   ENQ_UspMarkAssignmentNotificationRead     : one (@NotificationId > 0) or all (@NotificationId = 0)

   Only new objects are created. Nothing existing is altered or dropped.
   Rollback: 99_Rollback_EnquiryAssignment.sql
   ============================================================================ */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

IF OBJECT_ID(N'dbo.ENQ_EnquiryAssignmentNotification', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.ENQ_EnquiryAssignmentNotification
    (
        NotificationId BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ENQ_EnquiryAssignmentNotification PRIMARY KEY,
        GroupCode      VARCHAR(10) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
        BranchCode     VARCHAR(10) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
        SessionId      BIGINT   NOT NULL,
        LogId          BIGINT   NOT NULL CONSTRAINT FK_ENQ_EnquiryAssignmentNotification_Log REFERENCES dbo.ENQ_EnquiryAssignmentLog (LogId),
        UserSid        INT      NOT NULL,
        IsRead         BIT      NOT NULL CONSTRAINT DF_ENQ_EnquiryAssignmentNotification_IsRead DEFAULT 0,
        ReadDate       DATETIME NULL,
        CreatedDate    DATETIME NOT NULL CONSTRAINT DF_ENQ_EnquiryAssignmentNotification_CreatedDate DEFAULT GETDATE()
    );

    CREATE UNIQUE INDEX UX_ENQ_EnquiryAssignmentNotification_LogUser
        ON dbo.ENQ_EnquiryAssignmentNotification (LogId, UserSid);

    -- header bell polls this for the logged-in user
    CREATE INDEX IX_ENQ_EnquiryAssignmentNotification_User
        ON dbo.ENQ_EnquiryAssignmentNotification (GroupCode, BranchCode, UserSid, IsRead, CreatedDate DESC)
        INCLUDE (LogId, SessionId);
END
GO

-- EXEC ENQ_UspGetMyAssignmentNotifications '01','01',15059
CREATE OR ALTER PROCEDURE dbo.ENQ_UspGetMyAssignmentNotifications
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @UserSid INT, @Top INT = 20
AS
BEGIN
    SET NOCOUNT ON;

    IF ISNULL(@Top, 0) <= 0 OR @Top > 50 SET @Top = 20;

    SELECT TOP (@Top)
           n.NotificationId, n.LogId, n.SessionId, n.IsRead, n.CreatedDate,
           l.AssignMode, l.EnquiryCount, ISNULL(l.Remarks, '') AS Remarks, l.CreatedBy AS AssignedBy
    FROM dbo.ENQ_EnquiryAssignmentNotification n WITH (NOLOCK)
    JOIN dbo.ENQ_EnquiryAssignmentLog l WITH (NOLOCK) ON l.LogId = n.LogId
    WHERE n.GroupCode = @GroupCode AND n.BranchCode = @BranchCode AND n.UserSid = @UserSid
      AND (n.IsRead = 0 OR n.CreatedDate >= DATEADD(DAY, -7, GETDATE()))
    ORDER BY n.IsRead, n.CreatedDate DESC, n.NotificationId DESC;
END
GO

-- EXEC ENQ_UspGetAssignmentNotificationDetail '01','01',15059,1
CREATE OR ALTER PROCEDURE dbo.ENQ_UspGetAssignmentNotificationDetail
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @UserSid INT, @NotificationId BIGINT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @LogId BIGINT, @SessionId BIGINT;

    -- only the user's own notification
    SELECT @LogId = n.LogId, @SessionId = n.SessionId
    FROM dbo.ENQ_EnquiryAssignmentNotification n WITH (NOLOCK)
    WHERE n.NotificationId = @NotificationId AND n.GroupCode = @GroupCode AND n.BranchCode = @BranchCode AND n.UserSid = @UserSid;

    -- 1. header
    SELECT n.NotificationId, n.LogId, n.SessionId, n.IsRead, n.CreatedDate,
           l.AssignMode, l.EnquiryCount, ISNULL(l.Remarks, '') AS Remarks, l.CreatedBy AS AssignedBy
    FROM dbo.ENQ_EnquiryAssignmentNotification n WITH (NOLOCK)
    JOIN dbo.ENQ_EnquiryAssignmentLog l WITH (NOLOCK) ON l.LogId = n.LogId
    WHERE n.NotificationId = @NotificationId AND n.GroupCode = @GroupCode AND n.BranchCode = @BranchCode AND n.UserSid = @UserSid;

    -- 2. enquiries given in that assignment (IsWithMe = 0 when later moved to someone else / returned)
    SELECT f.EnquiryId, f.EnquiryNo, f.StudentName, f.FatherName, f.MobileNo, f.ClassName, f.SourceOfEnquiry,
           f.EnquiryDate, f.EnquiryState, f.FollowupCount, f.NextFollowupDate,
           CAST(CASE WHEN f.AssignedToUserSid = @UserSid THEN 1 ELSE 0 END AS BIT) AS IsWithMe
    FROM dbo.ENQ_EnquiryAssignment a WITH (NOLOCK)
    JOIN dbo.ENQ_FnMasterEnquiryList(@GroupCode, @BranchCode, @SessionId, NULL, NULL, '', '', -1, 0, -1, 0, '') f
         ON f.EnquiryId = a.EnquiryId
    WHERE @LogId IS NOT NULL
      AND a.LogId = @LogId AND a.AssignedToUserSid = @UserSid
      AND a.GroupCode = @GroupCode AND a.BranchCode = @BranchCode
    ORDER BY f.EnquiryDate DESC, f.EnquiryId DESC;
END
GO

-- EXEC ENQ_UspMarkAssignmentNotificationRead '01','01',15059,0
CREATE OR ALTER PROCEDURE dbo.ENQ_UspMarkAssignmentNotificationRead
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @UserSid INT, @NotificationId BIGINT = 0
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE dbo.ENQ_EnquiryAssignmentNotification
       SET IsRead = 1, ReadDate = GETDATE()
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND UserSid = @UserSid AND IsRead = 0
      AND (ISNULL(@NotificationId, 0) = 0 OR NotificationId = @NotificationId);

    SELECT @@ROWCOUNT;
END
GO
