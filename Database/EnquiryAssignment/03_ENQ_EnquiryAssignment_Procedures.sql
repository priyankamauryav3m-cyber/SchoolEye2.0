/* ============================================================================
   View Master Enquiry - 03 : stored procedures (run after 02)

   ENQ_UspGetEnquiryAccessLevel      : access level of a user (see ENQ_FnEnquiryAccessLevel)
   ENQ_UspCanAccessEnquiry           : can a user open / follow-up / edit one enquiry
   ENQ_UspGetAssignableUsers         : staff users + their current load
   ENQ_UspGetMasterEnquiryList       : master grid
   ENQ_UspAssignSelectedEnquiry      : selected enquiries -> one user (assign / reassign), or @AssignToUserSid = 0 -> unassign
                                       (@AssignMode: Manual / Transfer / Return; the receiver gets a notification - see 05)
   ENQ_UspGetEnquiryAssignmentSummary: KPI cards + user-wise performance (graphs)
   ENQ_UspGetEnquiryAssignmentLog    : who gave how many to whom
   ============================================================================ */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- EXEC ENQ_UspGetEnquiryAccessLevel 1
CREATE OR ALTER PROCEDURE dbo.ENQ_UspGetEnquiryAccessLevel
    @UserSid INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT AccessLevel FROM dbo.ENQ_FnEnquiryAccessLevel(@UserSid);
END
GO

-- DECLARE @c BIT; EXEC ENQ_UspCanAccessEnquiry '01','01',1,10,@c OUTPUT; SELECT @c
CREATE OR ALTER PROCEDURE dbo.ENQ_UspCanAccessEnquiry
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @UserSid INT, @EnquiryId BIGINT,
    @CanAccess BIT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @CanAccess = 0;

    -- Enquiry Master / activity not configured yet -> old behaviour, no extra check
    IF (SELECT AccessLevel FROM dbo.ENQ_FnEnquiryAccessLevel(@UserSid)) > 0
    BEGIN
        SET @CanAccess = 1;
        RETURN;
    END

    DECLARE @UserName VARCHAR(100) = (SELECT UserName FROM dbo.MstUsers WITH (NOLOCK) WHERE UserSid = @UserSid);

    IF EXISTS (SELECT 1 FROM dbo.ENQ_EnquiryAssignment WITH (NOLOCK)
               WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND EnquiryId = @EnquiryId
                 AND IsActive = 1 AND AssignedToUserSid = @UserSid)
        SET @CanAccess = 1;
    ELSE IF NOT EXISTS (SELECT 1 FROM dbo.ENQ_EnquiryAssignment WITH (NOLOCK)
                        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND EnquiryId = @EnquiryId AND IsActive = 1)
         AND EXISTS (SELECT 1 FROM dbo.ENQ_Enquiry WITH (NOLOCK)
                     WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND EnquiryId = @EnquiryId
                       AND CreatedBy = @UserName)
        SET @CanAccess = 1;
END
GO

-- EXEC ENQ_UspGetAssignableUsers '01','01',1043
CREATE OR ALTER PROCEDURE dbo.ENQ_UspGetAssignableUsers
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT u.UserSid, u.UserName, u.RoleName,
           ISNULL(s.AssignedCount, 0) AS AssignedCount,
           ISNULL(s.OpenCount, 0) AS OpenCount
    FROM dbo.ENQ_FnAssignableUsers(@GroupCode, @BranchCode) u
    OUTER APPLY (SELECT COUNT(1) AS AssignedCount,
                        SUM(CASE WHEN ISNULL(e.RegistrationId, 0) = 0 AND ISNULL(e.IsValid, 0) = 1 THEN 1 ELSE 0 END) AS OpenCount
                 FROM dbo.ENQ_EnquiryAssignment a WITH (NOLOCK)
                 JOIN dbo.ENQ_Enquiry e WITH (NOLOCK) ON e.EnquiryId = a.EnquiryId
                 WHERE a.GroupCode = @GroupCode AND a.BranchCode = @BranchCode AND a.SessionId = @SessionId
                   AND a.AssignedToUserSid = u.UserSid AND a.IsActive = 1) s
    ORDER BY u.UserName;
END
GO

-- EXEC ENQ_UspGetMasterEnquiryList '01','01',1043,NULL,NULL,'','',-1,1,-1,0,''
CREATE OR ALTER PROCEDURE dbo.ENQ_UspGetMasterEnquiryList
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT,
    @FromDate DATE = NULL, @ToDate DATE = NULL, @Course VARCHAR(20) = NULL, @Source VARCHAR(MAX) = NULL,
    @FollowStatus INT = -1, @EnquiryState INT = 0, @AssignFilter INT = -1, @AssignedToUserSid INT = 0,
    @SearchText VARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT EnquiryId, EnquiryNo, StudentName, FatherName, MobileNo, ClassCode, ClassName, SourceOfEnquiry,
           EnquiryDate, CreatedBy, RegistrationId, EnquiryState, FollowupStatus, NextFollowupDate,
           AssignedToUserSid, AssignedToName, AssignedDate, FollowupCount, LastFollowupOn
    FROM dbo.ENQ_FnMasterEnquiryList(@GroupCode, @BranchCode, @SessionId, @FromDate, @ToDate, @Course, @Source,
                                     @FollowStatus, @EnquiryState, @AssignFilter, @AssignedToUserSid, LTRIM(RTRIM(ISNULL(@SearchText, ''))))
    ORDER BY EnquiryDate DESC, EnquiryId DESC;
END
GO

/* DECLARE @r INT, @m VARCHAR(250);
   EXEC ENQ_UspAssignSelectedEnquiry '01','01',1043,'10,11,12',15059,'', 'V3M', @r OUTPUT, @m OUTPUT;   -- assign / reassign
   EXEC ENQ_UspAssignSelectedEnquiry '01','01',1043,'10,11',0,'', 'V3M', @r OUTPUT, @m OUTPUT;          -- unassign
   SELECT @r, @m */
CREATE OR ALTER PROCEDURE dbo.ENQ_UspAssignSelectedEnquiry
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT,
    @EnquiryIds VARCHAR(MAX),              -- comma separated EnquiryId
    @AssignToUserSid INT,                  -- 0 = unassign
    @Remarks NVARCHAR(250) = NULL,
    @CreatedBy VARCHAR(50),
    @Result INT OUTPUT,                    -- 1 ok, -1 invalid input, -2 invalid user, -4 nothing to change, -99 error
    @Message VARCHAR(250) OUTPUT,
    @AssignMode VARCHAR(20) = 'Manual'     -- Manual (assign tab) / Transfer (user to user) / Return (back to unassigned)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Result = 0;
    SET @Message = '';
    IF ISNULL(@AssignMode, '') NOT IN ('Manual', 'Transfer', 'Return') SET @AssignMode = 'Manual';

    DECLARE @Ids TABLE (EnquiryId BIGINT PRIMARY KEY);
    DECLARE @Work TABLE (EnquiryId BIGINT PRIMARY KEY, IsOpen BIT NOT NULL, CurrentUserSid INT NULL);
    DECLARE @LogId BIGINT, @NewCount INT, @ReassignCount INT, @SkippedCount INT, @Selected INT, @UserName VARCHAR(100);

    BEGIN TRY
        INSERT INTO @Ids (EnquiryId)
        SELECT DISTINCT TRY_CONVERT(BIGINT, LTRIM(RTRIM(value)))
        FROM STRING_SPLIT(ISNULL(@EnquiryIds, ''), ',')
        WHERE TRY_CONVERT(BIGINT, LTRIM(RTRIM(value))) > 0;

        SET @Selected = (SELECT COUNT(1) FROM @Ids);
        IF @Selected = 0
        BEGIN
            SET @Result = -1; SET @Message = 'Select at least one enquiry.'; RETURN;
        END

        IF @AssignToUserSid > 0
        BEGIN
            SELECT @UserName = UserName FROM dbo.ENQ_FnAssignableUsers(@GroupCode, @BranchCode) WHERE UserSid = @AssignToUserSid;
            IF @UserName IS NULL
            BEGIN
                SET @Result = -2; SET @Message = 'Selected user is not an active staff user.'; RETURN;
            END
        END

        BEGIN TRANSACTION;

        DECLARE @LockName NVARCHAR(255) = N'ENQ_Assign_' + @GroupCode + N'_' + @BranchCode;
        DECLARE @LockStatus INT;
        EXEC @LockStatus = sp_getapplock @Resource = @LockName, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
        IF @LockStatus < 0
        BEGIN
            ROLLBACK TRANSACTION;
            SET @Result = -5; SET @Message = 'Another assignment is in progress. Please try again.'; RETURN;
        END

        -- only enquiries of this school + session
        INSERT INTO @Work (EnquiryId, IsOpen, CurrentUserSid)
        SELECT e.EnquiryId,
               CASE WHEN ISNULL(e.RegistrationId, 0) = 0 AND ISNULL(e.IsValid, 0) = 1 THEN 1 ELSE 0 END,
               a.AssignedToUserSid
        FROM @Ids i
        JOIN dbo.ENQ_Enquiry e ON e.EnquiryId = i.EnquiryId
                              AND e.GroupCode = @GroupCode AND e.BranchCode = @BranchCode AND e.SessionId = @SessionId
        LEFT JOIN dbo.ENQ_EnquiryAssignment a ON a.GroupCode COLLATE DATABASE_DEFAULT = e.GroupCode COLLATE DATABASE_DEFAULT AND a.BranchCode COLLATE DATABASE_DEFAULT = e.BranchCode COLLATE DATABASE_DEFAULT
                                             AND a.EnquiryId = e.EnquiryId AND a.IsActive = 1;

        IF @AssignToUserSid > 0
        BEGIN
            -- converted / closed enquiries and enquiries already with this user are skipped
            SELECT @NewCount = COUNT(1),
                   @ReassignCount = SUM(CASE WHEN CurrentUserSid IS NOT NULL THEN 1 ELSE 0 END)
            FROM @Work
            WHERE IsOpen = 1 AND ISNULL(CurrentUserSid, 0) <> @AssignToUserSid;

            SET @SkippedCount = @Selected - ISNULL(@NewCount, 0);

            IF ISNULL(@NewCount, 0) = 0
            BEGIN
                ROLLBACK TRANSACTION;
                SET @Result = -4;
                SET @Message = 'Selected enquiries are already with this user, or are converted / closed.';
                RETURN;
            END

            INSERT INTO dbo.ENQ_EnquiryAssignmentLog
                   (GroupCode, BranchCode, SessionId, ActionType, AssignMode, AssignedToUserSid, EnquiryCount, ReassignedCount, Remarks, CreatedBy, CreatedDate)
            VALUES (@GroupCode, @BranchCode, @SessionId, 'Assign', CASE WHEN @AssignMode = 'Return' THEN 'Manual' ELSE @AssignMode END,
                    @AssignToUserSid, @NewCount, ISNULL(@ReassignCount, 0),
                    NULLIF(LTRIM(RTRIM(@Remarks)), ''), @CreatedBy, GETDATE());
            SET @LogId = SCOPE_IDENTITY();

            -- "task assigned" notification for the receiver (table from 05)
            IF OBJECT_ID(N'dbo.ENQ_EnquiryAssignmentNotification', N'U') IS NOT NULL
                INSERT INTO dbo.ENQ_EnquiryAssignmentNotification (GroupCode, BranchCode, SessionId, LogId, UserSid, IsRead, CreatedDate)
                VALUES (@GroupCode, @BranchCode, @SessionId, @LogId, @AssignToUserSid, 0, GETDATE());

            UPDATE a
               SET a.IsActive = 0, a.RemovedBy = @CreatedBy, a.RemovedDate = GETDATE(), a.RemovedLogId = @LogId
            FROM dbo.ENQ_EnquiryAssignment a
            JOIN @Work w ON w.EnquiryId = a.EnquiryId
            WHERE a.GroupCode = @GroupCode AND a.BranchCode = @BranchCode AND a.IsActive = 1
              AND w.IsOpen = 1 AND a.AssignedToUserSid <> @AssignToUserSid;

            INSERT INTO dbo.ENQ_EnquiryAssignment
                   (GroupCode, BranchCode, SessionId, EnquiryId, AssignedToUserSid, LogId, AssignedBy, AssignedDate, IsActive)
            SELECT @GroupCode, @BranchCode, @SessionId, w.EnquiryId, @AssignToUserSid, @LogId, @CreatedBy, GETDATE(), 1
            FROM @Work w
            WHERE w.IsOpen = 1 AND ISNULL(w.CurrentUserSid, 0) <> @AssignToUserSid;

            COMMIT TRANSACTION;

            SET @Result = 1;
            SET @Message = CONCAT(@NewCount, ' enquiries assigned to ', @UserName, '.',
                                  CASE WHEN @SkippedCount > 0 THEN CONCAT(' ', @SkippedCount, ' skipped (already with this user / converted / closed).') ELSE '' END);
        END
        ELSE
        BEGIN
            SET @NewCount = (SELECT COUNT(1) FROM @Work WHERE CurrentUserSid IS NOT NULL);

            IF @NewCount = 0
            BEGIN
                ROLLBACK TRANSACTION;
                SET @Result = -4;
                SET @Message = 'Selected enquiries are not assigned to any user.';
                RETURN;
            END

            INSERT INTO dbo.ENQ_EnquiryAssignmentLog
                   (GroupCode, BranchCode, SessionId, ActionType, AssignMode, AssignedToUserSid, EnquiryCount, ReassignedCount, Remarks, CreatedBy, CreatedDate)
            VALUES (@GroupCode, @BranchCode, @SessionId, 'Unassign', CASE WHEN @AssignMode = 'Transfer' THEN 'Manual' ELSE @AssignMode END, NULL, @NewCount, 0,
                    NULLIF(LTRIM(RTRIM(@Remarks)), ''), @CreatedBy, GETDATE());
            SET @LogId = SCOPE_IDENTITY();

            UPDATE a
               SET a.IsActive = 0, a.RemovedBy = @CreatedBy, a.RemovedDate = GETDATE(), a.RemovedLogId = @LogId
            FROM dbo.ENQ_EnquiryAssignment a
            JOIN @Work w ON w.EnquiryId = a.EnquiryId
            WHERE a.GroupCode = @GroupCode AND a.BranchCode = @BranchCode AND a.IsActive = 1;

            COMMIT TRANSACTION;

            SET @Result = 1;
            SET @Message = CONCAT(@NewCount, CASE WHEN @AssignMode = 'Return' THEN ' enquiries returned to unassigned.' ELSE ' enquiries unassigned.' END);
        END
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        INSERT INTO Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
        VALUES ('Procedure', 'ENQ_UspAssignSelectedEnquiry', 'Assign Selected Enquiry', ERROR_MESSAGE(), GETDATE());
        SET @Result = -99;
        SET @Message = 'Enquiries could not be updated. Please try again.';
    END CATCH
END
GO

-- EXEC ENQ_UspGetEnquiryAssignmentSummary '01','01',1043
CREATE OR ALTER PROCEDURE dbo.ENQ_UspGetEnquiryAssignmentSummary
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT EnquiryId, EnquiryState, AssignmentId, AssignedToUserSid, AssignedDate, FollowupCount
    INTO #Enq
    FROM dbo.ENQ_FnMasterEnquiryList(@GroupCode, @BranchCode, @SessionId, NULL, NULL, '', '', -1, 0, -1, 0, '');

    -- 1. KPI cards
    SELECT COUNT(1) AS TotalEnquiry,
           ISNULL(SUM(CASE WHEN AssignmentId IS NULL AND EnquiryState = 1 THEN 1 ELSE 0 END), 0) AS Unassigned,
           ISNULL(SUM(CASE WHEN AssignmentId IS NOT NULL THEN 1 ELSE 0 END), 0) AS Assigned,
           ISNULL(SUM(CASE WHEN AssignmentId IS NOT NULL AND FollowupCount > 0 THEN 1 ELSE 0 END), 0) AS FollowedUp,
           ISNULL(SUM(CASE WHEN AssignmentId IS NOT NULL AND EnquiryState = 2 THEN 1 ELSE 0 END), 0) AS Converted,
           ISNULL(SUM(CASE WHEN AssignmentId IS NOT NULL AND EnquiryState = 3 THEN 1 ELSE 0 END), 0) AS Closed,
           ISNULL(SUM(CASE WHEN AssignmentId IS NOT NULL AND EnquiryState = 1 THEN 1 ELSE 0 END), 0) AS Pending
    FROM #Enq;

    -- 2. user wise
    ;WITH x AS
    (
        SELECT AssignedToUserSid AS UserSid,
               COUNT(1) AS Assigned,
               SUM(CASE WHEN FollowupCount > 0 THEN 1 ELSE 0 END) AS FollowedUp,
               SUM(FollowupCount) AS TotalFollowups,
               SUM(CASE WHEN EnquiryState = 2 THEN 1 ELSE 0 END) AS Converted,
               SUM(CASE WHEN EnquiryState = 3 THEN 1 ELSE 0 END) AS Closed,
               MAX(AssignedDate) AS LastAssignedOn
        FROM #Enq
        WHERE AssignmentId IS NOT NULL
        GROUP BY AssignedToUserSid
    ),
    g AS
    (
        SELECT AssignedToUserSid AS UserSid, SUM(EnquiryCount) AS TotalGiven
        FROM dbo.ENQ_EnquiryAssignmentLog WITH (NOLOCK)
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId
          AND ActionType = 'Assign' AND AssignedToUserSid IS NOT NULL
        GROUP BY AssignedToUserSid
    ),
    us AS
    (
        SELECT UserSid FROM dbo.ENQ_FnAssignableUsers(@GroupCode, @BranchCode)
        UNION SELECT UserSid FROM x
        UNION SELECT UserSid FROM g
    )
    SELECT us.UserSid, ISNULL(u.UserName, '') AS UserName, ISNULL(r.RoleName, '') AS RoleName,
           ISNULL(g.TotalGiven, 0) AS TotalGiven,
           ISNULL(x.Assigned, 0) AS Assigned,
           ISNULL(x.FollowedUp, 0) AS FollowedUp,
           ISNULL(x.TotalFollowups, 0) AS TotalFollowups,
           ISNULL(x.Converted, 0) AS Converted,
           ISNULL(x.Closed, 0) AS Closed,
           ISNULL(x.Converted, 0) + ISNULL(x.Closed, 0) AS Completed,
           ISNULL(x.Assigned, 0) - ISNULL(x.Converted, 0) - ISNULL(x.Closed, 0) AS Pending,
           x.LastAssignedOn
    FROM us
    LEFT JOIN dbo.MstUsers u WITH (NOLOCK) ON u.UserSid = us.UserSid
    LEFT JOIN dbo.MstRoles r WITH (NOLOCK) ON r.RoleId = u.RoleId
    LEFT JOIN x ON x.UserSid = us.UserSid
    LEFT JOIN g ON g.UserSid = us.UserSid
    ORDER BY ISNULL(x.Assigned, 0) DESC, u.UserName;

    DROP TABLE #Enq;
END
GO

-- EXEC ENQ_UspGetEnquiryAssignmentLog '01','01',1043,NULL,NULL,0
CREATE OR ALTER PROCEDURE dbo.ENQ_UspGetEnquiryAssignmentLog
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT,
    @FromDate DATE = NULL, @ToDate DATE = NULL, @UserSid INT = 0
AS
BEGIN
    SET NOCOUNT ON;

    SELECT l.LogId, l.CreatedDate, l.ActionType, l.AssignMode,
           ISNULL(l.AssignedToUserSid, 0) AS AssignedToUserSid,
           ISNULL(u.UserName, '') AS AssignedToName,
           l.EnquiryCount, l.ReassignedCount, ISNULL(l.Remarks, '') AS Remarks, l.CreatedBy
    FROM dbo.ENQ_EnquiryAssignmentLog l WITH (NOLOCK)
    LEFT JOIN dbo.MstUsers u WITH (NOLOCK) ON u.UserSid = l.AssignedToUserSid
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionId = @SessionId
      AND (@FromDate IS NULL OR l.CreatedDate >= @FromDate)
      AND (@ToDate IS NULL OR l.CreatedDate < DATEADD(DAY, 1, @ToDate))
      AND (ISNULL(@UserSid, 0) = 0 OR l.AssignedToUserSid = @UserSid)
    ORDER BY l.CreatedDate DESC, l.LogId DESC;
END
GO
