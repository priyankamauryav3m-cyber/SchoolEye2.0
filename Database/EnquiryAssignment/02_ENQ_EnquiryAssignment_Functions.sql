/* ============================================================================
   View Master Enquiry - 02 : functions (run after 01)

   ENQ_FnEnquiryAccessLevel  : 2 = Enquiry Master (a role of the user has the /ViewMasterEnquiry activity)
                                   -> sees all enquiries, can assign
                               1 = /ViewMasterEnquiry activity not created yet in Activity master
                                   -> old behaviour, everybody sees all enquiries (safe rollout)
                               0 = staff user -> sees only the enquiries assigned to him / her
                                   (plus own entered enquiries that are not assigned to anybody)
   ENQ_FnAssignableUsers     : active staff users of the school (every role except Student)
   ENQ_FnMasterEnquiryList   : enquiry rows of a session with current owner, follow-up count after
                               assignment, state and all filters of the master page
                               EnquiryState : 1 Open, 2 Converted to registration, 3 Closed (never call)
   ============================================================================ */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

CREATE OR ALTER FUNCTION dbo.ENQ_FnEnquiryAccessLevel (@UserSid INT)
RETURNS TABLE
AS
RETURN
SELECT CASE
           WHEN NOT EXISTS (SELECT 1 FROM dbo.MstActivityList a WITH (NOLOCK)
                            WHERE ISNULL(a.IsValid, 0) = 1
                              AND LOWER(LTRIM(RTRIM(ISNULL(a.URL, '')))) = '/viewmasterenquiry')
               THEN 1
           WHEN EXISTS (SELECT 1
                        FROM dbo.Mst_ACMapping m WITH (NOLOCK)
                        JOIN dbo.MstActivityList a WITH (NOLOCK) ON a.ActivityId = m.ActivityId
                        WHERE ISNULL(a.IsValid, 0) = 1
                          AND ISNULL(m.IsActive, 0) = 1
                          AND LOWER(LTRIM(RTRIM(ISNULL(a.URL, '')))) = '/viewmasterenquiry'
                          AND m.RoleId IN (SELECT u.RoleId FROM dbo.MstUsers u WITH (NOLOCK)
                                           WHERE u.UserSid = @UserSid AND u.RoleId IS NOT NULL
                                           UNION
                                           SELECT r.RoleId FROM dbo.MstUsersRights r WITH (NOLOCK)
                                           JOIN dbo.MstUsers u WITH (NOLOCK) ON u.UserName COLLATE DATABASE_DEFAULT = r.UserName COLLATE DATABASE_DEFAULT
                                           WHERE u.UserSid = @UserSid AND ISNULL(r.IsValid, 0) = 1))
               THEN 2
           ELSE 0
       END AS AccessLevel;
GO

CREATE OR ALTER FUNCTION dbo.ENQ_FnAssignableUsers (@GroupCode VARCHAR(10), @BranchCode VARCHAR(10))
RETURNS TABLE
AS
RETURN
SELECT u.UserSid, u.UserName, r.RoleName
FROM dbo.MstUsers u WITH (NOLOCK)
JOIN dbo.MstRoles r WITH (NOLOCK) ON r.RoleId = u.RoleId
WHERE u.GroupCode = @GroupCode
  AND u.BranchCode = @BranchCode
  AND u.IsValid = 1
  AND ISNULL(r.IsValid, 0) = 1
  AND r.RoleName <> 'Student';
GO

CREATE OR ALTER FUNCTION dbo.ENQ_FnMasterEnquiryList
(
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT,
    @FromDate DATE, @ToDate DATE, @Course VARCHAR(20), @Source VARCHAR(MAX),
    @FollowStatus INT,          -- -1 all
    @EnquiryState INT,          -- 0 all, 1 open, 2 converted, 3 closed
    @AssignFilter INT,          -- -1 all, 0 unassigned, 1 assigned
    @AssignedToUserSid INT,     -- 0 all
    @SearchText VARCHAR(100)    -- student name / mobile / enquiry no
)
RETURNS TABLE
AS
RETURN
SELECT x.*
FROM
(
    SELECT e.EnquiryId, e.EnquiryNo, e.SessionId,
           LTRIM(RTRIM(ISNULL(e.StudentFirstName, '') + ' ' + ISNULL(e.StudentMiddleName, '') + ' ' + ISNULL(e.StudentLastName, ''))) AS StudentName,
           ISNULL(e.FatherName, '') AS FatherName,
           ISNULL(e.MobileNo, '') AS MobileNo,
           ISNULL(e.ClassCode, '') AS ClassCode,
           ISNULL(mbc.ClassName, '') AS ClassName,
           ISNULL(e.SourceOfEnquiry, '') AS SourceOfEnquiry,
           e.EnquiryDate,
           ISNULL(e.CreatedBy, '') AS CreatedBy,
           ISNULL(e.RegistrationId, 0) AS RegistrationId,
           CASE WHEN ISNULL(e.RegistrationId, 0) > 0 THEN 2
                WHEN ISNULL(e.IsValid, 0) = 0 THEN 3
                ELSE 1 END AS EnquiryState,
           ISNULL(fl.FollowupStatus, 1) AS FollowupStatus,
           fl.NextDate AS NextFollowupDate,
           a.AssignmentId,
           ISNULL(a.AssignedToUserSid, 0) AS AssignedToUserSid,
           ISNULL(au.UserName, '') AS AssignedToName,
           a.AssignedDate,
           ISNULL(fc.FollowupCount, 0) AS FollowupCount,
           fc.LastFollowupOn
    FROM dbo.ENQ_Enquiry e WITH (NOLOCK)
    LEFT JOIN dbo.MstBranchClass mbc WITH (NOLOCK)
           ON mbc.GroupCode = e.GroupCode AND mbc.BranchCode = e.BranchCode AND mbc.ClassCode = e.ClassCode
    LEFT JOIN dbo.ENQ_FollowUpDetails fl WITH (NOLOCK)
           ON fl.GroupCode = e.GroupCode AND fl.BranchCode = e.BranchCode
          AND fl.EnquiryId = e.EnquiryId AND fl.FollowUpId = e.LastFollowUpId
    LEFT JOIN dbo.ENQ_EnquiryAssignment a WITH (NOLOCK)
           ON a.GroupCode COLLATE DATABASE_DEFAULT = e.GroupCode COLLATE DATABASE_DEFAULT AND a.BranchCode COLLATE DATABASE_DEFAULT = e.BranchCode COLLATE DATABASE_DEFAULT
          AND a.EnquiryId = e.EnquiryId AND a.IsActive = 1
    LEFT JOIN dbo.MstUsers au WITH (NOLOCK) ON au.UserSid = a.AssignedToUserSid
    OUTER APPLY (SELECT COUNT(1) AS FollowupCount, MAX(f.CreatedDate) AS LastFollowupOn
                 FROM dbo.ENQ_FollowUpDetails f WITH (NOLOCK)
                 WHERE a.AssignmentId IS NOT NULL
                   AND f.GroupCode = e.GroupCode AND f.BranchCode = e.BranchCode
                   AND f.EnquiryId = e.EnquiryId
                   AND f.CreatedDate >= a.AssignedDate) fc
    WHERE e.GroupCode = @GroupCode
      AND e.BranchCode = @BranchCode
      AND e.SessionId = @SessionId
      AND (@FromDate IS NULL OR e.EnquiryDate >= @FromDate)
      AND (@ToDate IS NULL OR e.EnquiryDate < DATEADD(DAY, 1, @ToDate))
      AND (NULLIF(@Course, '') IS NULL OR e.ClassCode = @Course)
      AND (NULLIF(@Source, '') IS NULL
           OR e.SourceOfEnquiry IN (SELECT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@Source, ',') WHERE LTRIM(RTRIM(value)) <> ''))
      AND (NULLIF(@SearchText, '') IS NULL
           OR e.StudentFirstName LIKE '%' + @SearchText + '%'
           OR e.MobileNo LIKE '%' + @SearchText + '%'
           OR e.EnquiryNo LIKE '%' + @SearchText + '%')
) x
WHERE (ISNULL(@FollowStatus, -1) = -1 OR x.FollowupStatus = @FollowStatus)
  AND (ISNULL(@EnquiryState, 0) = 0 OR x.EnquiryState = @EnquiryState)
  AND (ISNULL(@AssignFilter, -1) = -1
       OR (@AssignFilter = 0 AND x.AssignmentId IS NULL)
       OR (@AssignFilter = 1 AND x.AssignmentId IS NOT NULL))
  AND (ISNULL(@AssignedToUserSid, 0) = 0 OR x.AssignedToUserSid = @AssignedToUserSid);
GO
