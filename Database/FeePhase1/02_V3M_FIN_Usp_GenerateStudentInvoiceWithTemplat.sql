/*
    V3M_FIN_Usp_GenerateStudentInvoiceWithTemplat - Fee Phase 1
    Problem : the duplicate check looked at the same invoice type only, so one period could be billed twice
              (Without Transport + With Transport). CATCH rolled back twice, so the real error was never logged.
    Change  : overlapping invoice types are treated as duplicate (skipped like today), student lock, CATCH fixed.
    Callers : Usp_GenerateStudentChallanForAllClassWithTemplate (and its DemoForStudent copy), V3M_FIN_AdjustStudentFeeHeadWise.
    Rollback: FeePhase1_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
--- EXEC V3M_FIN_Usp_GenerateStudentInvoiceWithTemplat '01','01',1043,'Class2','Quarterly',1,200,'V3M',3,0,1003
CREATE OR ALTER PROC [dbo].[V3M_FIN_Usp_GenerateStudentInvoiceWithTemplat]
    @GroupCode     VARCHAR(20),
    @BranchCode    VARCHAR(20),
    @SessionId     BIGINT,
    @ClassCode     VARCHAR(50),
    @PeriodType    VARCHAR(20),
    @PeriodId      INT,
    @StudentId     BIGINT,
    @CreatedBy     VARCHAR(50),
    @InvoiceTypeId INT,
    @SocietyId     INT = 0,
    @FeeTemplateId INT = NULL        -- NULL = StudentJourney se, value = class default template
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @ErrorCode INT = 0,
            @BankId INT = 0, @AccountNo VARCHAR(50) = '',
            @FeeDueDate DATETIME, @AdmDate DATETIME,
            @BoardingPointId INT, @RouteId INT, @RouteDistance INT,
            @StudentFeeTemplate INT = 0, @JourneyTemplate INT = 0;

    BEGIN TRY
        BEGIN TRANSACTION;

        ------------------------------------------------------------------
        -- Bank details
        ------------------------------------------------------------------
        SELECT @BankId = BA.BankId, @AccountNo = BA.AccountNo
        FROM V3M_FIN_MstBank AS MB
        INNER JOIN V3M_FIN_MstBankAccount BA
                ON MB.BankId = BA.BankId
               AND MB.GroupCode COLLATE DATABASE_DEFAULT = BA.GroupCode COLLATE DATABASE_DEFAULT
        WHERE BA.IsValid = 1 AND BA.GroupCode = @GroupCode AND BA.BranchCode = @BranchCode
          AND BA.ForFee = 1 AND BA.SocietyId = @SocietyId;

        SELECT @FeeDueDate = FeeDueDate
        FROM V3M_FIN_Mst_FeeCollectionPeriodConfig
        WHERE PeriodId = @PeriodId;

        ------------------------------------------------------------------
        -- Transport (InvType 2, 3)
        ------------------------------------------------------------------
        IF @InvoiceTypeId IN (2, 3)
        BEGIN
            SELECT @BoardingPointId = TPT.BoardingPointId, @RouteId = TPT.RouteId, @RouteDistance = SM.RouteDistance
            FROM StudentMaster SM WITH (NOLOCK)
            INNER JOIN TPT_PassengersOnBoardingPoint TPT WITH (NOLOCK)
                    ON SM.StudentId = TPT.PassengerId AND SM.GroupCode = TPT.GroupCode AND SM.BranchCode = TPT.BranchCode
            WHERE SM.GroupCode = @GroupCode AND SM.BranchCode = @BranchCode
              AND SM.StudentId = @StudentId AND SM.IsTransportRequired = 1 AND SM.TransportAppliedFrom IS NOT NULL;
        END

        ------------------------------------------------------------------
        -- Admission date + template
        ------------------------------------------------------------------
        SELECT TOP 1 @AdmDate = CAST(sm.AdmissionDate AS DATE),
                     @JourneyTemplate = ISNULL(sj.FeeTemplateId, 0)
        FROM StudentMaster sm
        LEFT JOIN StudentJourney sj
               ON sj.GroupCode  COLLATE DATABASE_DEFAULT = sm.GroupCode  COLLATE DATABASE_DEFAULT
              AND sj.BranchCode COLLATE DATABASE_DEFAULT = sm.BranchCode COLLATE DATABASE_DEFAULT
              AND sj.SessionId = sm.SessionId AND sj.StudentId = sm.StudentId
        WHERE sm.GroupCode = @GroupCode AND sm.BranchCode = @BranchCode
          AND sm.StudentId = @StudentId AND sm.SessionId = @SessionId;

        SET @StudentFeeTemplate = CASE WHEN @FeeTemplateId IS NULL THEN @JourneyTemplate ELSE @FeeTemplateId END;

        IF CAST(@AdmDate AS DATE) > CAST(@FeeDueDate AS DATE)
            SET @FeeDueDate = @AdmDate;

        ------------------------------------------------------------------
        -- Temp table (ek baar; har student par TRUNCATE)
        ------------------------------------------------------------------
        CREATE TABLE #tblChallanDetails
        (
            FeeHeadId INT, HeadName VARCHAR(50), HeadAmount DECIMAL(18,2), ConcessionAmount DECIMAL(18,2),
            AllMonthsDisplay VARCHAR(100), AllMonths VARCHAR(50), TotalConcession DECIMAL(18,2),
            TotalAmount DECIMAL(18,2), DisplayOrder INT, HeadType VARCHAR(50), FeeType VARCHAR(50), NoMonth INT DEFAULT 0
        );

        DECLARE @InvoiceId BIGINT, @InvoiceNo VARCHAR(20), @ChallanTotal DECIMAL(18,2), @TotalConcession DECIMAL(18,2),
                @Narration VARCHAR(150), @TransDate DATETIME, @Result INT, @TmpChallanTotal DECIMAL(18,2), @PeriodName VARCHAR(50),
                @CH_FeeHeadId INT, @CH_HeadAmount DECIMAL(18,2), @AllMonths INT, @DisplayOrder INT, @ConcessionAmt DECIMAL(18,2),
                @DetInvoiceId BIGINT;

        DECLARE CUR_STUDENT CURSOR LOCAL FAST_FORWARD FOR
            SELECT StudentId FROM StudentMaster
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId
              AND ClassCode = @ClassCode AND PeriodType = @PeriodType AND IsValid = 1
              AND (StudentId = @StudentId OR @StudentId = 0);

        OPEN CUR_STUDENT;
        FETCH NEXT FROM CUR_STUDENT INTO @StudentId;

        DECLARE @FeeLock INT, @FeeLockName NVARCHAR(255);

        WHILE @@FETCH_STATUS = 0
        BEGIN
            -- one fee change per student at a time (released with the transaction)
            SET @FeeLockName = CONCAT(N'FEE|', @GroupCode, N'|', @BranchCode, N'|', @StudentId);
            EXEC @FeeLock = sp_getapplock @Resource = @FeeLockName, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
            IF @FeeLock < 0
                THROW 50024, 'Another fee entry is being saved for this student. Please try again.', 1;

            IF @StudentFeeTemplate = 0
            BEGIN
                SET @ErrorCode = -11;      -- Fee template mapped nahi
                INSERT INTO Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
                VALUES ('Finance', 'GenerateInvoice', 'Usp_GenerateStudentInvoiceWithTemplat',
                        'Fee Template Not Mapped - ' + CAST(@StudentId AS VARCHAR(20)), GETDATE());
            END
            ELSE IF NOT EXISTS (SELECT 1 FROM V3M_FIN_MstInvoice
                                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId
                                  AND StudentId = @StudentId AND PeriodId = @PeriodId
                                  -- With Transport (3) = all fee heads + transport, so it overlaps
                                  -- Without Transport (1) and Transport Only (2); 1 and 2 may exist together
                                  AND (InvType = @InvoiceTypeId
                                       OR (@InvoiceTypeId = 3 AND InvType IN (1, 2))
                                       OR (InvType = 3 AND @InvoiceTypeId IN (1, 2)))
                                  AND Ch_Status > 0)
            BEGIN
                TRUNCATE TABLE #tblChallanDetails;

                INSERT INTO #tblChallanDetails
                EXEC V3M_FIN_UspGetFeeDetailsForInvoiceWithTemplate
                     @GroupCode, @BranchCode, @SessionId, @ClassCode, @StudentId, @PeriodId, @InvoiceTypeId;

                SELECT @ChallanTotal    = ISNULL(SUM(TotalAmount), 0),
                       @TotalConcession = ISNULL(SUM(TotalConcession), 0)
                FROM #tblChallanDetails;

                -- Aage ke period ka invoice pehle se ho to skip
                IF NOT EXISTS (SELECT 1
                               FROM V3M_FIN_MstInvoice MC
                               INNER JOIN V3M_FIN_Mst_FeeCollectionPeriodConfig FCP ON MC.PeriodId = FCP.PeriodId
                               WHERE MC.Ch_Status > 0 AND MC.GroupCode = @GroupCode AND MC.BranchCode = @BranchCode
                                 AND MC.SessionId = @SessionId AND MC.StudentId = @StudentId
                                 AND MC.PeriodId >= @PeriodId AND FCP.PeriodType = @PeriodType
                                 AND MC.InvType = @InvoiceTypeId)
                BEGIN
                    EXEC UspGenerateID @GroupCode, @BranchCode, '', @SessionId, 'StudentChallan', @InvoiceNo OUTPUT;

                    SELECT @InvoiceId = ISNULL(MAX(InvoiceId), 0) + 1
                    FROM V3M_FIN_MstInvoice WITH (UPDLOCK, HOLDLOCK);

                    UPDATE V3M_FIN_MstInvoice SET IsActive = 0
                    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode
                      AND StudentId = @StudentId AND IsActive = 1;

                    INSERT INTO V3M_FIN_MstInvoice
                        (InvoiceId, GroupCode, BranchCode, SessionId, StudentId, ClassCode, InvoiceNo, PeriodId,
                         TotalAmount, TotalConcession, ReceivedAmount, IsActive, Ch_Status, BankId, AccountNo,
                         CretaedBy, CreatedDate, DueDate, FeeTemplateId, SocietyId, InvType, RouteId, BoardingPointId, DistanceId)
                    VALUES
                        (@InvoiceId, @GroupCode, @BranchCode, @SessionId, @StudentId, @ClassCode, @InvoiceNo, @PeriodId,
                         @ChallanTotal, @TotalConcession, 0, 1, 1, @BankId, @AccountNo,
                         @CreatedBy, GETDATE(), @FeeDueDate, @StudentFeeTemplate, @SocietyId, @InvoiceTypeId,
                         @RouteId, @BoardingPointId, @RouteDistance);

                    -- Student ledger
                    SELECT @PeriodName = PeriodName + CAST(YEAR(GETDATE()) AS VARCHAR(4))
                    FROM V3M_FIN_Mst_FeeCollectionPeriodConfig WHERE PeriodId = @PeriodId;

                    SET @Narration = 'Challan for ' + @PeriodName + '/dated:' + CONVERT(VARCHAR(10), GETDATE(), 103);
                    SET @TransDate = GETDATE();
                    SET @TmpChallanTotal = @ChallanTotal - @TotalConcession;

                    EXEC V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @InvoiceNo,
                         'CHALLAN', @Narration, @TmpChallanTotal, '', '', @TransDate, @CreatedBy, @Result OUTPUT;

                    -- Fee head lines
                    DECLARE CURR_CHALLAN CURSOR LOCAL FAST_FORWARD FOR
                        SELECT FeeHeadId, HeadAmount, AllMonths, DisplayOrder, TotalConcession FROM #tblChallanDetails;

                    OPEN CURR_CHALLAN;
                    FETCH NEXT FROM CURR_CHALLAN INTO @CH_FeeHeadId, @CH_HeadAmount, @AllMonths, @DisplayOrder, @ConcessionAmt;

                    WHILE @@FETCH_STATUS = 0
                    BEGIN
                        SELECT @DetInvoiceId = ISNULL(MAX(DetInvoiceId), 0) + 1
                        FROM V3M_FIN_DetInvoice WITH (UPDLOCK, HOLDLOCK);

                        INSERT INTO V3M_FIN_DetInvoice
                            (DetInvoiceId, InvoiceId, FeeHeadId, DisplayOrder, MonthNo, Amount, Concession,
                             ReceivedAmt, Adjusted, WaiveOff, IsValid, [Status], ReceivedDate)
                        VALUES
                            (@DetInvoiceId, @InvoiceId, @CH_FeeHeadId, @DisplayOrder, @AllMonths, @CH_HeadAmount, @ConcessionAmt,
                             0, 0, 0, 1,
                             CASE WHEN @CH_HeadAmount = @ConcessionAmt THEN 3 ELSE 1 END,
                             CASE WHEN @CH_HeadAmount = @ConcessionAmt THEN GETDATE() END);

                        INSERT INTO V3M_FIN_FeeHeadLedger
                            (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount,
                             RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, CrDr,
                             EnteredVia, SessionId, CreatedDate)
                        VALUES
                            (@GroupCode, @BranchCode, @SessionId, @CH_FeeHeadId, @AllMonths, MONTH(GETDATE()), @SessionId, @CH_HeadAmount,
                             'STUDENT', @StudentId, 'DUE', @PeriodName, 1, @InvoiceId, GETDATE(), @CreatedBy, 'DR',
                             'Pro_Usp_GenerateStudentInvoiceWithTemplat', @SessionId, GETDATE());

                        IF @ConcessionAmt > 0
                            INSERT INTO V3M_FIN_FeeHeadLedger
                                (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount,
                                 RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, CrDr,
                                 EnteredVia, SessionId, CreatedDate)
                            VALUES
                                (@GroupCode, @BranchCode, @SessionId, @CH_FeeHeadId, @AllMonths, MONTH(GETDATE()), @SessionId, -@ConcessionAmt,
                                 'STUDENT', @StudentId, 'CON', @PeriodName, 1, @InvoiceId, GETDATE(), @CreatedBy, 'DR',
                                 'Pro_Usp_GenerateStudentInvoiceWithTemplat', @SessionId, GETDATE());

                        FETCH NEXT FROM CURR_CHALLAN INTO @CH_FeeHeadId, @CH_HeadAmount, @AllMonths, @DisplayOrder, @ConcessionAmt;
                    END

                    CLOSE CURR_CHALLAN;
                    DEALLOCATE CURR_CHALLAN;
                END
            END

            FETCH NEXT FROM CUR_STUDENT INTO @StudentId;
        END

        CLOSE CUR_STUDENT;
        DEALLOCATE CUR_STUDENT;

        DROP TABLE #tblChallanDetails;

        EXEC Usp_UpdateStudentKeyValues @GroupCode, @BranchCode, @SessionId, 'StudentChallan';

        COMMIT TRANSACTION;
        RETURN @ErrorCode;          -- 0 = success, -11 = template mapped nahi
    END TRY
    BEGIN CATCH
       DECLARE @ErrorMessage NVARCHAR(MAX); DECLARE @ErrorNumber INT; DECLARE @ErrorLine INT; DECLARE @ErrorProcedure NVARCHAR(256);
       SELECT @ErrorMessage = ERROR_MESSAGE(), @ErrorNumber = ERROR_NUMBER(), @ErrorLine = ERROR_LINE(), @ErrorProcedure = ERROR_PROCEDURE();

        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        INSERT INTO Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
       VALUES ( 'Finance', 'GenerateInvoice', 'Usp_GenerateStudentInvoiceWithTemplat', CONCAT( 'Error: ', @ErrorMessage, ' | Error Number: ', @ErrorNumber, ' | Line: ', @ErrorLine, ' | Procedure: ', ISNULL(@ErrorProcedure, '') ), GETDATE() );

        -- tell the caller (API) as before; RAISERROR lets a class-wise run go on with the next student
        RAISERROR('Invoice could not be generated for one or more students.', 16, 1);
        RETURN -1;
    END CATCH
END
GO
