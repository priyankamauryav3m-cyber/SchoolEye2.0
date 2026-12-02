/* ============================================================================
   Activity master page (/activity, V3M admin): grid, edit, active / deactive
   Save of a new activity stays on Usp_InsertMstActivityList (unchanged).

   1) Usp_GetMstActivityList
      @ModuleId 0 = all, @FeatureId 0 = all, @ActivityName '' = all (contains), @Valid 1 / 0 / -1 all

   2) Usp_UpdateMstActivityList   (RETURN value like the insert SP)
      2 updated, 0 the same activity name is already active in this feature, -1 not found, -99 error
      (many old activities share a name across features, so the duplicate check is per feature)

   3) Usp_ActiveDeactiveMstActivityList
      @Result 1 changed, -1 not found, -4 activate refused: same name already active in this feature

   Rollback: DROP PROCEDURE dbo.Usp_GetMstActivityList, dbo.Usp_UpdateMstActivityList,
             dbo.Usp_ActiveDeactiveMstActivityList;
   ============================================================================ */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

CREATE OR ALTER PROCEDURE dbo.Usp_GetMstActivityList
    @ModuleId     INT = 0,
    @FeatureId    INT = 0,
    @ActivityName NVARCHAR(50) = '',
    @Valid        INT = -1
AS
BEGIN
    SET NOCOUNT ON;

    SELECT a.ActivityId, a.ActivityName, a.DisplayName, ISNULL(a.DisplayOrder, 0) AS DisplayOrder,
           CAST(ISNULL(a.IsValid, 0) AS BIT) AS IsValid,
           ISNULL(a.FeatureId, 0) AS FeatureId, f.FeaturesName,
           ISNULL(f.ModuleId, 0) AS ModuleId, m.MName AS ModuleName,
           CAST(ISNULL(a.IsAdd, 0) AS BIT) AS IsAdd, CAST(ISNULL(a.IsModifiy, 0) AS BIT) AS IsModifiy,
           CAST(ISNULL(a.IsPrint, 0) AS BIT) AS IsPrint, CAST(ISNULL(a.IsExportToExcel, 0) AS BIT) AS IsExportToExcel,
           CAST(ISNULL(a.IsPII, 0) AS BIT) AS IsPII,
           CAST(ISNULL(a.Action1, 0) AS BIT) AS Action1, a.Action1Desc,
           CAST(ISNULL(a.Action2, 0) AS BIT) AS Action2, a.Action2Desc,
           CAST(ISNULL(a.Action3, 0) AS BIT) AS Action3, a.Action3Desc,
           a.URL, a.ModuleLebal, a.LabelIcon, a.CreatedDate
    FROM dbo.MstActivityList a
    LEFT JOIN dbo.MstFeaturesList f ON f.FeatureId = a.FeatureId
    LEFT JOIN dbo.MstModule m ON m.ModuleId = f.ModuleId
    WHERE (@ModuleId = 0 OR f.ModuleId = @ModuleId)
      AND (@FeatureId = 0 OR a.FeatureId = @FeatureId)
      AND (ISNULL(@ActivityName, '') = '' OR a.ActivityName LIKE '%' + @ActivityName + '%' OR a.DisplayName LIKE '%' + @ActivityName + '%')
      AND (@Valid = -1 OR ISNULL(a.IsValid, 0) = @Valid)
    ORDER BY m.MName, f.FeaturesName, a.DisplayOrder, a.ActivityName;
END
GO

CREATE OR ALTER PROCEDURE dbo.Usp_UpdateMstActivityList
(
    @ActivityId INT, @ActivityName NVARCHAR(50), @DisplayName NVARCHAR(50), @DisplayOrder INT, @IsValid INT, @FeatureId INT,
    @IsAdd INT, @IsModifiy INT, @IsPrint INT, @IsExportToExcel INT, @IsPII INT,
    @Action1 INT, @Action1Desc NVARCHAR(50) = NULL, @Action2 INT, @Action2Desc NVARCHAR(50) = NULL,
    @Action3 INT, @Action3Desc NVARCHAR(50) = NULL,
    @URL NVARCHAR(200), @ModuleLebal NVARCHAR(30) = NULL, @LabelIcon NVARCHAR(100) = NULL
)
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM dbo.MstActivityList WHERE ActivityId = @ActivityId)
            RETURN -1;

        IF @IsValid = 1 AND EXISTS (SELECT 1 FROM dbo.MstActivityList
                                    WHERE ActivityName = @ActivityName AND FeatureId = @FeatureId
                                      AND IsValid = 1 AND ActivityId <> @ActivityId)
            RETURN 0;

        UPDATE dbo.MstActivityList
           SET ActivityName = @ActivityName, DisplayName = @DisplayName, DisplayOrder = @DisplayOrder, IsValid = @IsValid,
               FeatureId = @FeatureId, IsAdd = @IsAdd, IsModifiy = @IsModifiy, IsPrint = @IsPrint,
               IsExportToExcel = @IsExportToExcel, IsPII = @IsPII,
               Action1 = @Action1, Action1Desc = @Action1Desc, Action2 = @Action2, Action2Desc = @Action2Desc,
               Action3 = @Action3, Action3Desc = @Action3Desc,
               URL = @URL, ModuleLebal = @ModuleLebal, LabelIcon = @LabelIcon
         WHERE ActivityId = @ActivityId;

        RETURN 2;
    END TRY
    BEGIN CATCH
        RETURN -99;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE dbo.Usp_ActiveDeactiveMstActivityList
    @ActivityId INT,
    @IsValid    BIT,
    @Result     INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    IF @IsValid = 1 AND EXISTS (
        SELECT 1
        FROM dbo.MstActivityList other
        INNER JOIN dbo.MstActivityList me ON me.ActivityId = @ActivityId
        WHERE other.ActivityId <> @ActivityId AND other.IsValid = 1
          AND other.ActivityName = me.ActivityName AND other.FeatureId = me.FeatureId)
    BEGIN
        SET @Result = -4;
        RETURN;
    END

    UPDATE dbo.MstActivityList SET IsValid = @IsValid WHERE ActivityId = @ActivityId;
    SET @Result = CASE WHEN @@ROWCOUNT > 0 THEN 1 ELSE -1 END;
END
GO
