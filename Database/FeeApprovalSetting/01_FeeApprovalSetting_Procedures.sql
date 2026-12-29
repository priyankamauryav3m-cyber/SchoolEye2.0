/*
    Fee Approval Setting (/FeeApprovalSetting) - approval of the fee module on / off, per branch.
      V3M_FIN_UspGetFeeApprovalSetting    current setting + rights of the user
      V3M_FIN_UspSaveFeeApprovalSetting   switches the given request types on / off

    No new table: the same DefaultSettings keys are used that V3M_FIN_UspSubmitApprovalRequest already reads
      FeeApprovalFor    type in the list = goes for approval, not in the list = saved directly
      FeeApprovalRoles  roles that can approve
    Rights: the user's role must have the page in MST_ACMapping (Role Master); IsModifiy = 1 to change the setting.
    Every change is written to ActivityLog.

    Needs   : Database/FeePhase2 and Database/FeePhase3
    Caller  : FeeApprovalRepository
    Rollback: FeeApprovalSetting_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetFeeApprovalSetting
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @UserId INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @CanView BIT = 0, @CanEdit BIT = 0;
    SELECT @CanView = 1, @CanEdit = MAX(CASE WHEN m.IsModifiy = 1 THEN 1 ELSE 0 END)
    FROM dbo.MstUsers u
    INNER JOIN dbo.MstRoles r ON r.RoleId = u.RoleId AND ISNULL(r.IsValid, 0) = 1
    INNER JOIN dbo.MST_ACMapping m ON m.RoleId = u.RoleId
    INNER JOIN dbo.MstActivityList a ON a.ActivityId = m.ActivityId AND a.URL = '/FeeApprovalSetting'
    WHERE u.UserSid = @UserId AND ISNULL(u.IsValid, 1) = 1
    HAVING COUNT(*) > 0;

    SELECT @CanView AS CanView, @CanEdit AS CanEdit,
           CASE WHEN @CanView = 1 THEN (SELECT MAX(KeyValue) FROM dbo.DefaultSettings
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND KeyName = 'FeeApprovalFor') END AS ApprovalFor,
           CASE WHEN @CanView = 1 THEN (SELECT MAX(KeyValue) FROM dbo.DefaultSettings
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND KeyName = 'FeeApprovalRoles') END AS ApproverRoles,
           CASE WHEN @CanView = 1 THEN (SELECT COUNT(*) FROM dbo.V3M_FIN_ApprovalRequest
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND Status IN ('PENDING', 'APPROVED', 'PROCESSING')) ELSE 0 END AS OpenCount;
END
GO
-- @RequestTypes: comma separated types to switch, the other types stay as they are. @Result: 1 saved, -4 no permission
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspSaveFeeApprovalSetting
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @UserId INT, @UserName VARCHAR(50) = NULL,
    @RequestTypes VARCHAR(400), @IsOn BIT, @Result INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Result = -4;

    IF NOT EXISTS (
        SELECT 1 FROM dbo.MstUsers u
        INNER JOIN dbo.MstRoles r ON r.RoleId = u.RoleId AND ISNULL(r.IsValid, 0) = 1
        INNER JOIN dbo.MST_ACMapping m ON m.RoleId = u.RoleId AND m.IsModifiy = 1
        INNER JOIN dbo.MstActivityList a ON a.ActivityId = m.ActivityId AND a.URL = '/FeeApprovalSetting'
        WHERE u.UserSid = @UserId AND ISNULL(u.IsValid, 1) = 1)
        RETURN;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @Old NVARCHAR(1000), @New NVARCHAR(1000);
        SELECT @Old = MAX(KeyValue) FROM dbo.DefaultSettings WITH (UPDLOCK, HOLDLOCK)
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND KeyName = 'FeeApprovalFor';

        SELECT @New = STRING_AGG(t.RequestType, N',')
        FROM (
            SELECT LTRIM(RTRIM(o.value)) AS RequestType FROM STRING_SPLIT(ISNULL(@Old, N''), N',') o
            WHERE LTRIM(RTRIM(o.value)) <> N''
              AND LTRIM(RTRIM(o.value)) NOT IN (SELECT LTRIM(RTRIM(n.value)) FROM STRING_SPLIT(CAST(@RequestTypes AS NVARCHAR(400)), N',') n)
            UNION
            SELECT LTRIM(RTRIM(n.value)) FROM STRING_SPLIT(CAST(@RequestTypes AS NVARCHAR(400)), N',') n
            WHERE @IsOn = 1 AND LTRIM(RTRIM(n.value)) <> N''
        ) t;
        SET @New = ISNULL(@New, N'');

        -- all off keeps the row with a blank value, so running the FeePhase2 script again does not switch it on
        UPDATE dbo.DefaultSettings SET KeyValue = @New
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND KeyName = 'FeeApprovalFor';
        IF @@ROWCOUNT = 0
            INSERT INTO dbo.DefaultSettings (GroupCode, BranchCode, KeyName, KeyValue, Description)
            VALUES (@GroupCode, @BranchCode, 'FeeApprovalFor', @New, 'Fee work that needs approval of another user (blank = none)');

        -- without an approver role nothing could be saved or approved: same default roles as FeePhase2
        IF @IsOn = 1
        BEGIN
            UPDATE dbo.DefaultSettings SET KeyValue = N'School Admin,Principal,GroupAdmin'
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND KeyName = 'FeeApprovalRoles' AND LTRIM(RTRIM(ISNULL(KeyValue, ''))) = '';

            INSERT INTO dbo.DefaultSettings (GroupCode, BranchCode, KeyName, KeyValue, Description)
            SELECT @GroupCode, @BranchCode, 'FeeApprovalRoles', N'School Admin,Principal,GroupAdmin', 'Roles that can approve fee requests'
            WHERE NOT EXISTS (SELECT 1 FROM dbo.DefaultSettings
                              WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND KeyName = 'FeeApprovalRoles');
        END

        -- who switched it, and what
        IF OBJECT_ID(N'dbo.usp_ActivityLog_Insert', N'P') IS NOT NULL
        BEGIN
            DECLARE @Title NVARCHAR(150) = CONCAT(N'Fee Approval ', CASE WHEN @IsOn = 1 THEN N'ON' ELSE N'OFF' END),
                    @Reference NVARCHAR(200) = LEFT(@RequestTypes, 200), @By NVARCHAR(100) = ISNULL(@UserName, '');
            EXEC dbo.usp_ActivityLog_Insert @GroupCode = @GroupCode, @BranchCode = @BranchCode, @ActivityType = 'FEE_APPROVAL_SETTING',
                 @Title = @Title, @Reference = @Reference, @PerformedBy = @By, @Status = 'Completed';
        END

        COMMIT TRANSACTION;
        SET @Result = 1;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        INSERT INTO Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
        VALUES ('Finance', 'FeeApprovalSetting', 'V3M_FIN_UspSaveFeeApprovalSetting', ERROR_MESSAGE(), GETDATE());
        THROW;
    END CATCH
END
GO
