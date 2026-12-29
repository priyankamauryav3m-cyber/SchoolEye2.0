/*
    Rollback of 08_GenerateInvoice_StudentSociety.sql: the procedure as it was before (deploy the previous API build first,
    the new one passes @GeneratedCount).
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- Class-wise:   EXEC Usp_GenerateStudentChallanForAllClassWithTemplate '01','01',1043,'Quarterly','1,2,3,4','V3M',0,'Class2','',1,NULL;
-- Student-wise: EXEC Usp_GenerateStudentChallanForAllClassWithTemplate '01','01',1043,'Quarterly','1,2,3,4','V3M',0,'','130303',1,NULL;

CREATE OR ALTER PROC [dbo].[Usp_GenerateStudentChallanForAllClassWithTemplate]
(
    @GroupCode       VARCHAR(20),
    @BranchCode      VARCHAR(20),
    @SessionId       BIGINT,
    @PeriodType      VARCHAR(20),
    @PeriodIds       VARCHAR(MAX),
    @CreatedBy       VARCHAR(50),
    @SocietyId       INT = 0,
    @SelectedClasses VARCHAR(MAX),
    @StudentIds      VARCHAR(MAX) = NULL,
    @InvoiceTypeId   INT,
    @InvoiceFor      VARCHAR(50) = NULL
)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @PeriodId INT, @StudentId BIGINT, @ClassCode VARCHAR(50), @FeeTemplateId INT;

    -- 1 = Class-wise (StudentIds blank), 0 = Student-wise
    DECLARE @IsClassWise BIT = CASE WHEN ISNULL(LTRIM(RTRIM(@StudentIds)), '') = '' THEN 1 ELSE 0 END;

    DECLARE CUR_PERIOD CURSOR LOCAL FAST_FORWARD FOR
        SELECT TRY_CAST(LTRIM(RTRIM(value)) AS INT)
        FROM STRING_SPLIT(@PeriodIds, ',')
        WHERE TRY_CAST(LTRIM(RTRIM(value)) AS INT) IS NOT NULL;

    OPEN CUR_PERIOD;
    FETCH NEXT FROM CUR_PERIOD INTO @PeriodId;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        PRINT 'Processing Period : ' + CAST(@PeriodId AS VARCHAR(10));

        DECLARE CUR_STUDENT CURSOR LOCAL FAST_FORWARD FOR
        SELECT VT.StudentId,
               VT.ClassCode,
               -- Class-wise: class ka default template (mapping nahi mili to 0 -> error -11)
               -- Student-wise: NULL -> inner SP StudentJourney se lega
               CASE WHEN @IsClassWise = 1 THEN ISNULL(CT.DefaultFeeTemplateId, 0) ELSE NULL END
               FROM vwStudentMiniDetails VT
        INNER JOIN V3M_FIN_Mst_FeeCollectionPeriodConfig PD
                ON PD.GroupCode  COLLATE DATABASE_DEFAULT = VT.GroupCode  COLLATE DATABASE_DEFAULT
               AND PD.BranchCode COLLATE DATABASE_DEFAULT = VT.BranchCode COLLATE DATABASE_DEFAULT
               AND PD.SessionId  = VT.SessionId
               AND PD.PeriodID   = @PeriodId
               AND PD.IsValid    = 1
               AND PD.PeriodType COLLATE DATABASE_DEFAULT = VT.PeriodType COLLATE DATABASE_DEFAULT
        LEFT JOIN V3M_FIN_ClassDefaultFeeTemplate CT
                ON CT.GroupCode  COLLATE DATABASE_DEFAULT = VT.GroupCode  COLLATE DATABASE_DEFAULT
               AND CT.BranchCode COLLATE DATABASE_DEFAULT = VT.BranchCode COLLATE DATABASE_DEFAULT
               AND CT.SessionId  = VT.SessionId
               AND CT.ClassCode  COLLATE DATABASE_DEFAULT = VT.ClassCode  COLLATE DATABASE_DEFAULT
               AND CT.IsValid    = 1
        WHERE VT.IsValid = 1
          AND VT.GroupCode  = @GroupCode
          AND VT.BranchCode = @BranchCode
          AND VT.SessionId  = @SessionId
          AND VT.SocietyId  = @SocietyId
          AND VT.PeriodType = @PeriodType
          AND VT.AdmissionDate <= GETDATE()
          AND (ISNULL(@SelectedClasses, '') = ''
               OR VT.ClassCode IN (SELECT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@SelectedClasses, ',')))
          AND (ISNULL(@StudentIds, '') = ''
               OR VT.StudentId IN (SELECT TRY_CAST(value AS BIGINT) FROM STRING_SPLIT(@StudentIds, ',')));

        OPEN CUR_STUDENT;
        FETCH NEXT FROM CUR_STUDENT INTO @StudentId, @ClassCode, @FeeTemplateId;

        WHILE @@FETCH_STATUS = 0
        BEGIN
            PRINT 'Generating Challan For StudentId=' + CAST(@StudentId AS VARCHAR(20))
                + ' Period=' + CAST(@PeriodId AS VARCHAR(10))
                + ' Template=' + ISNULL(CAST(@FeeTemplateId AS VARCHAR(10)), 'StudentJourney');

            EXEC dbo.V3M_FIN_Usp_GenerateStudentInvoiceWithTemplat
                 @GroupCode     = @GroupCode,
                 @BranchCode    = @BranchCode,
                 @SessionId     = @SessionId,
                 @ClassCode     = @ClassCode,
                 @PeriodType    = @PeriodType,
                 @PeriodId      = @PeriodId,
                 @StudentId     = @StudentId,
                 @CreatedBy     = @CreatedBy,
                 @InvoiceTypeId = @InvoiceTypeId,
                 @SocietyId     = @SocietyId,
                 @FeeTemplateId = @FeeTemplateId;

            FETCH NEXT FROM CUR_STUDENT INTO @StudentId, @ClassCode, @FeeTemplateId;
        END

        CLOSE CUR_STUDENT;
        DEALLOCATE CUR_STUDENT;

        FETCH NEXT FROM CUR_PERIOD INTO @PeriodId;
    END

    CLOSE CUR_PERIOD;
    DEALLOCATE CUR_PERIOD;
END
GO
