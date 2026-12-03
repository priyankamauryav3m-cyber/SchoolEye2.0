/* =====================================================================================
   User Master (/UserMaster) - list / add / update / active-deactive of MstUsers
   New procedures only. The old V3M_InsertUpdate_Users is NOT changed.
   Password: the API sends it already encrypted (same TripleDES as login, SP_AuthenticateUserLogin).
   Never selects UserPassword / PasswordHash / OTP columns.
   Rollback: DROP PROCEDURE the 4 procedures below (no table is changed).
   ===================================================================================== */

-- ---------------------------------------------------------------------------------------
-- roles + user types for the dropdowns
-- CanLogin = 0: role has no dashboard, SP_AuthenticateUserLogin (inner join MstDashboard) will not log in
-- EXEC V3M_MstUsers_GetLookups
-- ---------------------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.V3M_MstUsers_GetLookups
AS
BEGIN
    SET NOCOUNT ON;

    SELECT r.RoleId, r.RoleName,
           CAST(CASE WHEN d.DashBoardId IS NULL THEN 0 ELSE 1 END AS BIT) AS CanLogin
    FROM MstRoles r WITH (NOLOCK)
    LEFT JOIN MstDashboard d WITH (NOLOCK) ON d.DashBoardId = r.DashBoardId
    WHERE ISNULL(r.IsValid, 0) = 1
    ORDER BY r.DisplayOrder, r.RoleName;

    SELECT UserTypeId, UserType
    FROM MstUserType WITH (NOLOCK)
    WHERE ISNULL(IsValid, 0) = 1
    ORDER BY UserTypeId;
END
GO

-- ---------------------------------------------------------------------------------------
-- users of one group / branch
-- @RoleId 0 = all, @Valid -1 all / 1 active / 0 deactive, @UserName = part of the name
-- EXEC V3M_MstUsers_GetList '01','01',0,'',-1
-- ---------------------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.V3M_MstUsers_GetList
(
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @RoleId INT = 0,
    @UserName VARCHAR(50) = '', @Valid INT = -1
)
AS
BEGIN
    SET NOCOUNT ON;
    SET @UserName = LTRIM(RTRIM(ISNULL(@UserName, '')));

    SELECT u.UserSid, u.UserName, u.UserTypeId, ut.UserType, u.RoleId, r.RoleName,
           u.MobileNo, u.EmailId, u.ValidFrom, u.ValidTo,
           ISNULL(u.RequiresTwoFactor, 0) AS RequiresTwoFactor,
           ISNULL(u.IsValid, 0) AS IsValid, u.CreatedBy, u.CreatedDate
    FROM MstUsers u WITH (NOLOCK)
    LEFT JOIN MstRoles r WITH (NOLOCK) ON r.RoleId = u.RoleId
    LEFT JOIN MstUserType ut WITH (NOLOCK) ON ut.UserTypeId = u.UserTypeId
    WHERE u.GroupCode = @GroupCode AND u.BranchCode = @BranchCode
      AND (@RoleId = 0 OR u.RoleId = @RoleId)
      AND (@Valid = -1 OR ISNULL(u.IsValid, 0) = @Valid)
      AND (@UserName = '' OR u.UserName LIKE '%' + @UserName + '%')
    ORDER BY u.UserSid DESC;
END
GO

-- ---------------------------------------------------------------------------------------
-- add (@UserSid 0) / update (@UserSid > 0)
-- @UserPassword: encrypted; required on add, NULL / '' on update = keep the old password
-- update does not change IsValid (use V3M_MstUsers_SetStatus)
-- @Result: 1 added, 2 updated, 3 user name exists, 4 email exists, -1 user not found in this group/branch,
--          -2 password required, -3 invalid role / user type, -99 error
-- ---------------------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.V3M_MstUsers_Save
(
    @UserSid INT, @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @UserName VARCHAR(50),
    @UserPassword VARCHAR(50) = NULL, @UserTypeId INT, @RoleId INT,
    @MobileNo VARCHAR(20) = NULL, @EmailId VARCHAR(50) = NULL,
    @ValidFrom DATE, @ValidTo DATE, @RequiresTwoFactor BIT = 0,
    @CreatedBy VARCHAR(50), @Result INT OUTPUT
)
AS
BEGIN
    SET NOCOUNT ON;
    SET @Result = -99;
    SET @UserName = LTRIM(RTRIM(@UserName));
    SET @EmailId = NULLIF(LTRIM(RTRIM(ISNULL(@EmailId, ''))), '');
    SET @MobileNo = NULLIF(LTRIM(RTRIM(ISNULL(@MobileNo, ''))), '');
    SET @UserPassword = NULLIF(@UserPassword, '');

    BEGIN TRY
        IF @UserSid > 0 AND NOT EXISTS (SELECT 1 FROM MstUsers WHERE UserSid = @UserSid AND GroupCode = @GroupCode AND BranchCode = @BranchCode)
        BEGIN
            SET @Result = -1; RETURN;
        END

        IF @UserSid = 0 AND @UserPassword IS NULL
        BEGIN
            SET @Result = -2; RETURN;
        END

        IF NOT EXISTS (SELECT 1 FROM MstRoles WHERE RoleId = @RoleId AND ISNULL(IsValid, 0) = 1)
           OR NOT EXISTS (SELECT 1 FROM MstUserType WHERE UserTypeId = @UserTypeId AND ISNULL(IsValid, 0) = 1)
        BEGIN
            -- an old user may keep its current (now deactive) role
            IF NOT EXISTS (SELECT 1 FROM MstUsers WHERE UserSid = @UserSid AND RoleId = @RoleId AND UserTypeId = @UserTypeId)
            BEGIN
                SET @Result = -3; RETURN;
            END
        END

        -- login is by user name (all groups) or email, so both must be unique in the whole table
        IF EXISTS (SELECT 1 FROM MstUsers WHERE UserName = @UserName AND UserSid <> @UserSid)
        BEGIN
            SET @Result = 3; RETURN;
        END
        IF @EmailId IS NOT NULL AND EXISTS (SELECT 1 FROM MstUsers WHERE EmailId = @EmailId AND UserSid <> @UserSid)
        BEGIN
            SET @Result = 4; RETURN;
        END

        IF @UserSid = 0
        BEGIN
            INSERT INTO MstUsers (GroupCode, BranchCode, UserName, UserPassword, ValidFrom, ValidTo, UserTypeId, IsValid,
                                  CreatedDate, CreatedBy, MobileNo, RoleId, EmailId, EmailConfirmed, LockOutEnabled,
                                  AccessFailedCount, RequiresTwoFactor)
            VALUES (@GroupCode, @BranchCode, @UserName, @UserPassword, @ValidFrom, @ValidTo, @UserTypeId, 1,
                    GETDATE(), @CreatedBy, @MobileNo, @RoleId, @EmailId, 0, 0, 0, ISNULL(@RequiresTwoFactor, 0));
            SET @Result = 1;
        END
        ELSE
        BEGIN
            UPDATE MstUsers
               SET UserName = @UserName,
                   UserPassword = ISNULL(@UserPassword, UserPassword),
                   ValidFrom = @ValidFrom, ValidTo = @ValidTo, UserTypeId = @UserTypeId, RoleId = @RoleId,
                   MobileNo = @MobileNo,
                   -- a changed email is not confirmed any more
                   EmailConfirmed = CASE WHEN ISNULL(EmailId, '') = ISNULL(@EmailId, '') THEN EmailConfirmed ELSE 0 END,
                   EmailId = @EmailId,
                   RequiresTwoFactor = ISNULL(@RequiresTwoFactor, 0),
                   -- new password = unlock the account
                   AccessFailedCount = CASE WHEN @UserPassword IS NULL THEN AccessFailedCount ELSE 0 END,
                   LockoutEnd = CASE WHEN @UserPassword IS NULL THEN LockoutEnd ELSE NULL END
             WHERE UserSid = @UserSid AND GroupCode = @GroupCode AND BranchCode = @BranchCode;
            SET @Result = 2;
        END
    END TRY
    BEGIN CATCH
        SET @Result = -99;
    END CATCH
END
GO

-- ---------------------------------------------------------------------------------------
-- active / deactive one user of the group / branch
-- @Result: 1 changed, -1 not found
-- ---------------------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.V3M_MstUsers_SetStatus
(
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @UserSid INT, @IsValid BIT, @Result INT OUTPUT
)
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE MstUsers SET IsValid = @IsValid
    WHERE UserSid = @UserSid AND GroupCode = @GroupCode AND BranchCode = @BranchCode;
    SET @Result = CASE WHEN @@ROWCOUNT > 0 THEN 1 ELSE -1 END;
END
GO
