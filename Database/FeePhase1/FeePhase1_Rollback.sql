/*
    Restores the procedures as they were before Fee Phase 1 (taken from the local database).
    Run together with the previous API build.
    The RequestKey column is nullable and harmless, so it is left. To remove only its index:
      DROP INDEX UX_V3M_FIN_StudentReceiptMaster_RequestKey ON dbo.V3M_FIN_StudentReceiptMaster;
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO

-- Usp_CancelGeneratedStudentChallan
-- exec Usp_CancelGeneratedStudentChallan 91 ,'V3M','By Nilesh'
CREATE OR ALTER PROC [dbo].[Usp_CancelGeneratedStudentChallan] @InvoiceId int,@Createdby varchar(30),@Narration1 varchar(120)    
AS    
DECLARE @DueToDate date,@ErrorCode  int,@FeeHeadId int, @MonthNo int, @Amount decimal(18,2)=0 ,@Concession decimal(18,2)=0,@ReceivedAmt decimal(18,2)=0,@WaiveOff decimal(18,2)=0    
declare @TotalReceivedAmount decimal(18,2)=0,@StudentBalance decimal(18,2)=0    
Begin    
BEGIN TRY    
 BEGIN TRANSACTION    

 --================================Making reverse entry for this challan===============--------------------------------    
 DECLARE @Narration VARCHAR(150),@TransDate datetime,@Result int,@tmpChallanTotal decimal(18,2)=0,@PeriodName varchar(50),    
 @PeriodId int,@SessionId bigint, @StudentId bigint,@BranchCode varchar(10),@GroupCode varchar(10),    
 @InvoiceNo varchar(20),@ChallanTotal decimal(18,2)=0,@ChallanDate datetime,@TotalConcession decimal(18,2)=0,    
 @TotalWaiveOff decimal(18,2)=0    

 ------------------------------Getting challan detail----------------------------    
 Select @GroupCode=GroupCode,@BranchCode=BranchCode,@SessionId=SessionId,@StudentId=StudentId,@InvoiceNo=InvoiceNo,@PeriodId=PeriodId,    
 --@ChallanTotal=(TotalAmount)-(isnull(TotalConcession,0)+isnull(TotalWaiveOff,0)), @TotalReceivedAmount = ReceivedAmount,    
 @ChallanTotal=(TotalAmount)-(isnull(TotalConcession,0)), @TotalReceivedAmount = ReceivedAmount,    
 @ChallanDate=CreatedDate, @TotalWaiveOff=isnull(TotalWaiveOff,0)    
 from V3M_FIN_MstInvoice where InvoiceId=@InvoiceId    

 if exists (select * from v3m_fin_StudentChequeBounce where GroupCode=@GroupCode and BranchCode=@BranchCode and InvoiceId = @InvoiceId and IsValid = 1)
 begin
  ROLLBACK TRANSACTION  
  return;
 end
 -----------------------------Changes Status of Challan------------------    
 Update V3M_FIN_MstInvoice set IsActive=0,Ch_Status=0 where InvoiceId=@InvoiceId    
 Update V3M_FIN_DetInvoice set IsValid=0 where InvoiceId=@InvoiceId    
  
 ------------------------------Getting Period Name------------------------------------------    
 select @PeriodName=PeriodName from V3M_FIN_Mst_FeeCollectionPeriodConfig where PeriodId=@PeriodId    

 Set @Narration='Cancellation of Challan No:'+@InvoiceNo+ ' for '+ISNULL(@PeriodName,'Miscellaneous Challan')+'/dated:'+convert(varchar,@ChallanDate,103) +' - '+ @Narration1

 set @TransDate=getdate()    
 set @ChallanTotal=0-@ChallanTotal    

 if(@ChallanTotal<>0)    
 BEGIN    
  exec V3M_FIN_StudentTrans @GroupCode,@BranchCode,@SessionId,@StudentId,@InvoiceNo,'CHALLAN',@Narration,@ChallanTotal,'','',@TransDate,@Createdby,@Result output    
 END    

 -----------------------------------------------------Cursor-----------------------------------------------------    
 declare Curr_ChallanDetail cursor for     
  select FeeHeadId, MonthNo, Amount, Concession, ReceivedAmt,WaiveOff from V3M_FIN_DetInvoice where InvoiceId = @InvoiceId    
 OPEN Curr_ChallanDetail    
 FETCH NEXT FROM Curr_ChallanDetail INTO @FeeHeadId, @MonthNo, @Amount, @Concession, @ReceivedAmt,@WaiveOff    
 WHILE @@FETCH_STATUS=0    
 BEGIN    
  ------------------------------------------Reverse Entry of Due----------------------------------------------------   
  --Rakesh FeeHeadLedger verification
  insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType,    
  Narration,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia,CreatedDate,SessionId)    
  values(@GroupCode, @BranchCode, @SessionId, @FeeHeadId, @MonthNo, MONTH(getdate()),@SessionId, -@Amount,'STUDENT', @StudentId, 'DUE',     
  @Narration + '-DUE', 1, @InvoiceId, GETDATE(),@CreatedBy,'DR','Pro_Usp_CancelGeneratedStudentChallan',GETDATE(),@SessionId)    

  ------------------------------------------Reverse Entry of Concession----------------------------------------------------    
  if @Concession > 0     
  begin      
  --Rakesh FeeHeadLedger verification
   insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType,    
   Narration,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia,CreatedDate,SessionId)    
   values(@GroupCode, @BranchCode, @SessionId, @FeeHeadId, @MonthNo, MONTH(getdate()),@SessionId, @Concession,'STUDENT', @StudentId, 'CON',     
   @Narration + '-CON', 1, @InvoiceId, GETDATE(),@CreatedBy,'DR','Pro_Usp_CancelGeneratedStudentChallan',GETDATE(),@SessionId)    
  end    

  --------------------------------------Reverse Entry of Received Amount----------------------------------------------------    
  if @ReceivedAmt > 0     
  begin      
  --Rakesh FeeHeadLedger verification
   insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType,    
   Narration,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia,CreatedDate,SessionId)    
   values(@GroupCode, @BranchCode, @SessionId, @FeeHeadId, @MonthNo, MONTH(getdate()),@SessionId, @ReceivedAmt,'STUDENT', @StudentId, 'RECV',     
   @Narration + '-RECV', 1, @InvoiceId, GETDATE(),@CreatedBy,'CR','Pro_Usp_CancelGeneratedStudentChallan',GETDATE(),@SessionId)    
  end    

  ------------------------------------------Reverse Entry of WaiveOff Amount----------------------------------------------------    
  if @WaiveOff > 0     
  begin      
   --insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType,    
   --Narration,IsValid,InvoiceId,TransDate,TransBy)    
   --values(@GroupCode, @BranchCode, @SessionId, @FeeHeadId, @MonthNo, MONTH(getdate()),@SessionId, @WaiveOff,'STUDENT', @StudentId, 'WO',     
   --@PeriodName, 1, @InvoiceId, GETDATE(),@CreatedBy)    

   if exists (select * from V3M_Fin_StudentWaiveOff where GroupCode=@GroupCode and BranchCode=@BranchCode  and StudentId=@StudentId and SessionId =@SessionId and isvalid=1)
   begin
    declare @totAdjustedAmt decimal(18,2)=0
    select @totAdjustedAmt = AdjustedAmount from V3M_Fin_StudentWaiveOff 
    where GroupCode=@GroupCode and BranchCode=@BranchCode  and StudentId=@StudentId and SessionId =@SessionId and isvalid=1

    if @WaiveOff < @totAdjustedAmt 
    begin 
     update V3M_Fin_StudentWaiveOff set  AdjustedAmount = AdjustedAmount - @WaiveOff
     where GroupCode=@GroupCode and BranchCode=@BranchCode  and StudentId=@StudentId and SessionId =@SessionId and isvalid=1
    
     --Rakesh FeeHeadLedger verification
     insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType, 
     Narration,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia,CreatedDate,SessionId) 
     values(@GroupCode, @BranchCode, @SessionId, @FeeHeadId, @MonthNo, MONTH(getdate()),@SessionId, (@WaiveOff),'STUDENT', @StudentId, 'WO', 
     'Cancel/Remove Adjusted from waive off for Month No. - '+ cast(@PeriodName as varchar), 1, @InvoiceId, GETDATE(),@CreatedBy,'DR','Pro_Usp_CancelGeneratedStudentChallan',GETDATE(),@SessionId) 
    end
    else
    begin
     update V3M_Fin_StudentWaiveOff set  AdjustedAmount = AdjustedAmount - @totAdjustedAmt
     where GroupCode=@GroupCode and BranchCode=@BranchCode  and StudentId=@StudentId and SessionId =@SessionId and isvalid=1
    
     --Rakesh FeeHeadLedger verification
     insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType, 
     Narration,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia,CreatedDate,SessionId) 
     values(@GroupCode, @BranchCode, @SessionId, @FeeHeadId, @MonthNo, MONTH(getdate()),@SessionId, (@totAdjustedAmt),'STUDENT', @StudentId, 'WO', 
     'Cancel/Remove all Adjusted from waive off for Month No - '+ cast(@PeriodName as varchar), 1, @InvoiceId, GETDATE(),@CreatedBy,'DR','Pro_Usp_CancelGeneratedStudentChallan',GETDATE(),@SessionId) 
    end

   end


  end    

  set @StudentBalance = @StudentBalance + @ReceivedAmt    

 FETCH NEXT FROM Curr_ChallanDetail INTO @FeeHeadId, @MonthNo, @Amount, @Concession, @ReceivedAmt,@WaiveOff    
 end    
 close Curr_ChallanDetail    
 deallocate Curr_ChallanDetail    

 --==============================================Managing Student Adavance/Received Amount==========================     
 if (@StudentBalance > 0  )   
 begin    
  --Rakesh FeeHeadLedger verification
  insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType,    
  Narration,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia,CreatedDate,SessionId)    
  values(@GroupCode, @BranchCode, @SessionId, @MonthNo, MONTH(getdate()),@SessionId, -@StudentBalance,'STUDENT', @StudentId, 'SB',     
  @PeriodName, 1, @InvoiceId, GETDATE(),@CreatedBy,'CR','Pro_Usp_CancelGeneratedStudentChallan',GETDATE(),@SessionId)    

  if exists(select * from V3M_Fin_StudentBalance where StudentId = @StudentId and GroupCode=@GroupCode and BranchCode=@BranchCode and SessionId=@SessionId and IsValid=1)    
  begin    
   update V3M_Fin_StudentBalance set Balance =Balance+ (-@StudentBalance) where StudentId = @StudentId and SessionId=@SessionId  and GroupCode=@GroupCode and BranchCode=@BranchCode  
  end    
  else    
  begin    
   insert into V3M_Fin_StudentBalance(GroupCode,BranchCode,StudentId,Balance,CreatedDate,CreatedBy,SessionId,IsValid)    
   values(@GroupCode,@BranchCode,@StudentId,-@StudentBalance,GETDATE(),@Createdby,@SessionId,1)    
  end
 
 end    

 COMMIT TRANSACTION
 
  SELECT  @ErrorCode  = 0    
  RETURN @ErrorCode                               -- =0 if success,  <>0 if failure    

 END TRY    
 BEGIN CATCH    
 ROLLBACK TRANSACTION    
 RETURN @ErrorCode                               -- =0 if success,  <>0 if failure    
 END CATCH    
END
GO

-- V3M_FIN_Usp_GenerateStudentInvoiceWithTemplat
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

        WHILE @@FETCH_STATUS = 0
        BEGIN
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
                                  AND InvType = @InvoiceTypeId AND Ch_Status > 0)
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
         BEGIN
            ROLLBACK TRANSACTION;
         END;
        INSERT INTO Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
       VALUES ( 'Finance', 'GenerateInvoice', 'Usp_GenerateStudentInvoiceWithTemplat', CONCAT( 'Error: ', @ErrorMessage, ' | Error Number: ', @ErrorNumber, ' | Line: ', @ErrorLine, ' | Procedure: ', ISNULL(@ErrorProcedure, '') ), GETDATE() );

        RETURN -1;
    END CATCH
END
GO

-- V3M_FIN_InsertCounterReceiptDetails
/*
    V3M_FIN_InsertCounterReceiptDetails  (05, 14-12-2026)  - no receipt when nothing is paid (dues adjusted from advance)

    Problem : Fee Collection with 0 cash (dues + late fee all taken from the student's advance) still made a receipt
              in V3M_FIN_StudentReceiptMaster; the late fee SP then added the late fee to it, so a receipt of only the
              late fee was made (advance 41400, dues 37000 + late fee 400 adjusted, cash 0 -> receipt of 400).
              A receipt must be made only when at least 1 rupee is paid.
    Change  : new optional parameter @SkipReceiptWhenNoCash (default 0 = old behaviour).
              Fee Collection (StudentFeeService.AdjustStudentFeeHeadWise) sends 1. When it is 1 and @PaidAmount <= 0:
                - NO row in V3M_FIN_StudentReceiptMaster / V3M_FIN_StudentReceiptDetail, no receipt number used
                - invoice lines / invoices are marked received exactly as before
                - student advance (V3M_Fin_StudentBalance) and SB ledger rows are written as the receipt SP did
                  ("Pre balance adjusted adv" / "Student Balance"), with ReceiptId NULL
                - fee head ledger rows are TransType 'ADJ' "Adjusted from advance" (same as Adjust Advance screen)
                - late fee: V3M_FIN_InsertLateFeeForReceipt in its no-receipt mode (late fee invoice + ledger, no receipt)
                - outputs: @StudentReceiptNo = '' and @ReceiptId = 0 (an early RETURN leaves them NULL = failure)
              With cash paid (or @SkipReceiptWhenNoCash = 0, e.g. V3M_FIN_EditStudentReceipt) nothing changes.
    Callers : StudentFeeService.AdjustStudentFeeHeadWise (Fee Collection), V3M_FIN_EditStudentReceipt (Edit Receipt).
    Rollback: 05_FeeCollection_NoReceiptAdjust_Rollback.sql
    Order   : run 05_V3M_FIN_InsertLateFeeForReceipt_NoReceiptAdjust.sql first, then this file, then deploy the API.
*/
CREATE OR ALTER PROCEDURE [dbo].[V3M_FIN_InsertCounterReceiptDetails]
(
    @StudentId        BIGINT,
    @GroupCode        VARCHAR(10),
    @BranchCode       VARCHAR(10),
    @SessionId        BIGINT,
    @ClassCode        VARCHAR(20),
    @SectionId        INT,
    @PaidAmount       DECIMAL(18,2),          -- sirf fee ka amount (late fee SP khud jodega)
    @Balance          DECIMAL(18,2),
    @ReceiptTotalAmount DECIMAL(18,2) = NULL,   -- receipt master TotalAmount = total dues before this receipt (NULL = fee head total)
    @PaymentMode      VARCHAR(10),
    @ChequeNo         VARCHAR(50) = '',
    @ChequeDate       DATE = NULL,
    @ChequeBank       VARCHAR(80) = '',
    @ChequeType       VARCHAR(20) = '',
    @LateFee          DECIMAL(18,2) = 0,      -- UI ki late fee (0 = SP khud calculate kare)
    @PreviousBalance  DECIMAL(18,2),
    @Remark           VARCHAR(250) = '',
    @SocietyId        INT = 0,
    @CreatedBy        VARCHAR(20),
    @ReceiptDate      DATE,
    @BankAccountId    INT,
    @BankBranch       VARCHAR(100) = '',
    @FeeHeadDetails   dbo.FeeHeadDetailType READONLY,
    @StudentReceiptNo VARCHAR(50) OUTPUT,
    @ReceiptId        BIGINT OUTPUT,
    @SkipReceiptWhenNoCash BIT = 0            -- 1 = 0 cash paid -> no receipt, only adjustment from advance
)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        IF @StudentId IS NULL OR @StudentId = 0
            RETURN;

        DECLARE @LumpsumTotal DECIMAL(18,2), @TotalAmount DECIMAL(18,2), @TotalConcession DECIMAL(18,2);

        SELECT
            @LumpsumTotal = ISNULL(SUM(CASE WHEN StatusFlag = '2' THEN LumpsumAmount ELSE 0 END), 0),
            @TotalAmount  = ISNULL(SUM(CASE
                                WHEN StatusFlag = '2' THEN 0
                                WHEN AdjustAmount > 0 THEN (FeeHeadAmount - Deduction - AdjustAmount - Concession)
                                ELSE (FeeHeadAmount - Deduction - AdjustAmount) END), 0),
            @TotalConcession = ISNULL(SUM(CASE
                                WHEN StatusFlag = '2' THEN 0
                                WHEN AdjustAmount > 0 THEN 0
                                ELSE Concession END), 0)
        FROM @FeeHeadDetails;

        DECLARE @FinalPreviousBalance DECIMAL(18,2);

        IF @PreviousBalance < 0 AND @LumpsumTotal > 0
            RETURN;
        ELSE IF @LumpsumTotal <= 0
            SET @FinalPreviousBalance = @PreviousBalance;
        ELSE
            SET @FinalPreviousBalance = @LumpsumTotal;

        -- Fee Collection sends the student's total dues before this receipt (124000 -> next receipt 84000),
        -- so the receipt shows Total, Paid and Balance (= Total - Paid). Ledger / invoice postings do not use @TotalAmount.
        IF @ReceiptTotalAmount IS NOT NULL
            SET @TotalAmount = @ReceiptTotalAmount;

        -- nothing paid in cash: dues are only adjusted from the advance, no receipt is made
        DECLARE @NoReceipt BIT = CASE WHEN ISNULL(@SkipReceiptWhenNoCash, 0) = 1 AND ISNULL(@PaidAmount, 0) <= 0 THEN 1 ELSE 0 END;

        BEGIN TRANSACTION;

        -- dues of the student before this receipt (open invoices + student balance), read inside the transaction
        DECLARE @DuesBefore DECIMAL(18,2) = ISNULL(dbo.Fn_GetStudentBalance(@GroupCode, @BranchCode, @SessionId, @StudentId), 0);

        IF @NoReceipt = 0
        BEGIN
            --=================================================================
            -- Receipt master (late fee yahan 0; late fee SP baad mein jodega)
            --=================================================================
            EXEC dbo.V3M_FIN_GeneratedStudentCounterAdjustemntReceipt
                @StudentId = @StudentId, @GroupCode = @GroupCode, @BranchCode = @BranchCode,
                @SessionId = @SessionId, @ClassCode = @ClassCode, @SectionId = @SectionId,
                @TotalAmount = @TotalAmount, @PaidAmount = @PaidAmount, @Concession = @TotalConcession,
                @Balance = @Balance, @PaymentMode = @PaymentMode, @ChequeNo = @ChequeNo,
                @ChequeDate = @ChequeDate, @ChequeBank = @ChequeBank,
                @LateFee = 0,
                @PreviousBalance = @FinalPreviousBalance, @Remark = @Remark, @ChequeType = @ChequeType,
                @SocietyId = @SocietyId, @CreatedBy = @CreatedBy, @ReceiptDate = @ReceiptDate,
                @BankAccountId = @BankAccountId, @BankBranch = @BankBranch,
                @StudentReceiptNo = @StudentReceiptNo OUTPUT, @ReceiptId = @ReceiptId OUTPUT;

            IF @StudentReceiptNo IS NULL OR LTRIM(RTRIM(@StudentReceiptNo)) = ''
            BEGIN
                ROLLBACK TRANSACTION;
                RETURN;
            END
        END
        ELSE
        BEGIN
            --=================================================================
            -- No receipt: only what V3M_FIN_GeneratedStudentCounterAdjustemntReceipt does for the advance
            -- (no receipt number, no cash ledger / journal because nothing is paid)
            --=================================================================
            SET @StudentReceiptNo = '';
            SET @ReceiptId = 0;

            -- advance used for these dues
            IF @FinalPreviousBalance < 0
                INSERT INTO V3M_FIN_FeeHeadLedger
                    (GroupCode, BranchCode, CurrentSession, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType,
                     HeadId, Narration, IsValid, TransDate, TransBy, ReceiptId, IsReceiptOnline, CrDr, EnteredVia)
                VALUES (@GroupCode, @BranchCode, @SessionId, MONTH(@ReceiptDate), MONTH(GETDATE()), @SessionId, -@FinalPreviousBalance, 'STUDENT', @StudentId, 'SB',
                        0, 'Pre balance adjusted adv (no cash, no receipt)', 1, @ReceiptDate, @CreatedBy, NULL, 0, 'CR', 'Pro_V3M_FIN_InsertCounterReceiptDetails');

            -- advance left after this adjustment (negative = advance; a positive balance is kept as 0, as the receipt SP does)
            DECLARE @AdvanceLeft DECIMAL(18,2) = CASE WHEN @Balance > 0 THEN 0 ELSE @Balance END;

            IF EXISTS (SELECT 1 FROM V3M_Fin_StudentBalance
                       WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId
                         AND SessionId = @SessionId AND IsValid = 1)
                UPDATE V3M_Fin_StudentBalance
                SET Balance = @AdvanceLeft
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId
                  AND SessionId = @SessionId AND IsValid = 1;
            ELSE
                INSERT INTO V3M_Fin_StudentBalance (GroupCode, BranchCode, StudentId, Balance, CreatedDate, CreatedBy, SessionId, IsValid)
                VALUES (@GroupCode, @BranchCode, @StudentId, @AdvanceLeft, GETDATE(), @CreatedBy, @SessionId, 1);

            IF @AdvanceLeft < 0
                INSERT INTO V3M_FIN_FeeHeadLedger
                    (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType,
                     Narration, IsValid, TransDate, TransBy, ReceiptId, IsReceiptOnline, CrDr, EnteredVia)
                VALUES (@GroupCode, @BranchCode, @SessionId, 0, MONTH(@ReceiptDate), MONTH(GETDATE()), @SessionId, @AdvanceLeft, 'STUDENT', @StudentId, 'SB',
                        'Student Balance after advance adjustment (no receipt)', 1, @ReceiptDate, @CreatedBy, NULL, 0, 'CR', 'Pro_V3M_FIN_InsertCounterReceiptDetails');
        END

        --=================================================================
        -- Month-split + invoice-match
        --=================================================================
        DECLARE @Matched TABLE
        (
            FeeHeadId     INT,
            MonthNo       INT,
            PaidAmount    DECIMAL(18,2),
            FeeHeadAmount DECIMAL(18,2),
            Concession    DECIMAL(18,2),
            IsAdjusted    INT,
            InvoiceId     BIGINT,
            DetInvoiceId  BIGINT
        );

        INSERT INTO @Matched (FeeHeadId, MonthNo, PaidAmount, FeeHeadAmount, Concession, IsAdjusted, InvoiceId, DetInvoiceId)
        SELECT
            fhd.FeeHeadId,
            e.MonthNo,
            fhd.PaidAmount,
            CASE WHEN fhd.StatusFlag = '2' OR fhd.AdjustAmount > 0 THEN fhd.LumpsumAmount ELSE (fhd.FeeHeadAmount - fhd.Deduction) END,
            CASE WHEN fhd.StatusFlag = '2' OR fhd.AdjustAmount > 0 THEN 0 ELSE fhd.Concession END,
            CASE WHEN fhd.StatusFlag = '2' THEN 1 ELSE 0 END,
            x.InvoiceId,
            x.DetInvoiceId
        FROM @FeeHeadDetails fhd
        CROSS APPLY (SELECT CAST(m.value AS INT) AS MonthNo FROM STRING_SPLIT(fhd.MonthNoCsv, ',') m) e
        CROSS APPLY (
            SELECT TOP 1 mcn.InvoiceId, dcn.DetInvoiceId
            FROM V3M_FIN_MstInvoice mcn
            INNER JOIN V3M_FIN_DetInvoice dcn ON mcn.InvoiceId = dcn.InvoiceId
            WHERE mcn.GroupCode = @GroupCode AND mcn.BranchCode = @BranchCode
              AND mcn.SessionId = @SessionId AND mcn.StudentId = @StudentId
              AND dcn.FeeHeadId = fhd.FeeHeadId
              AND ((fhd.DetInvoiceId > 0 AND dcn.DetInvoiceId = fhd.DetInvoiceId) OR (fhd.DetInvoiceId = 0 AND dcn.MonthNo = e.MonthNo))
              AND mcn.Ch_Status > 0
              AND dcn.ReceivedAmt < (dcn.Amount - dcn.Concession - ISNULL(dcn.WaiveOff, 0))
        ) x;

        --=================================================================
        -- Guard: koi bhi DetInvoice line apne due se zyada receive na ho
        --=================================================================
        IF EXISTS
        (
            SELECT 1
            FROM (SELECT DetInvoiceId, SUM(PaidAmount) AS TotalPaid FROM @Matched GROUP BY DetInvoiceId) m
            INNER JOIN V3M_FIN_DetInvoice d ON d.DetInvoiceId = m.DetInvoiceId
            WHERE ISNULL(d.ReceivedAmt, 0) + m.TotalPaid > (d.Amount - d.Concession - ISNULL(d.WaiveOff, 0))
        )
            THROW 50020, 'Receipt amount kisi fee head ke due amount se zyada hai (duplicate line?).', 1;

        -- no receipt and nothing matched: nothing to adjust
        IF @NoReceipt = 1 AND NOT EXISTS (SELECT 1 FROM @Matched WHERE PaidAmount > 0)
            THROW 50021, 'No fee due found to adjust from advance.', 1;

        --=================================================================
        -- Receipt detail (only when there is a receipt)
        --=================================================================
        IF @NoReceipt = 0
            INSERT INTO V3M_FIN_StudentReceiptDetail
                (ReceiptNo, ReceiptId, InvoiceId, FeeHeadId, MonthNo, PaidAmount, FeeHeadAmount, FeeHeadConcession,
                 Valid, CreatedBy, CreatedDate, GroupCode, BranchCode, IsAdjusted)
            SELECT @StudentReceiptNo, @ReceiptId, m.InvoiceId, m.FeeHeadId, m.MonthNo, m.PaidAmount, m.FeeHeadAmount, m.Concession,
                   1, @CreatedBy, GETDATE(), @GroupCode, @BranchCode, m.IsAdjusted
            FROM @Matched m;

        --=================================================================
        -- DetInvoice update
        --=================================================================
        UPDATE dcn
        SET dcn.ReceivedAmt  = ISNULL(dcn.ReceivedAmt, 0) + agg.TotalPaid,
            dcn.ReceivedDate = GETDATE(),
            dcn.Status       = CASE WHEN (dcn.Amount - dcn.Concession - (ISNULL(dcn.ReceivedAmt, 0) + agg.TotalPaid)) <= 0 THEN 3 ELSE 2 END
        FROM V3M_FIN_DetInvoice dcn
        INNER JOIN (SELECT DetInvoiceId, SUM(PaidAmount) AS TotalPaid FROM @Matched GROUP BY DetInvoiceId) agg
            ON dcn.DetInvoiceId = agg.DetInvoiceId;

        --=================================================================
        -- MstInvoice update + Ch_Status
        --=================================================================
        UPDATE mcn
        SET mcn.ReceivedAmount = ISNULL(mcn.ReceivedAmount, 0) + agg.TotalPaid,
            mcn.TransDate      = GETDATE(),
            mcn.Ch_Status      = CASE WHEN bal.Balance <= 0 THEN 3 ELSE 2 END
        FROM V3M_FIN_MstInvoice mcn
        INNER JOIN (SELECT InvoiceId, SUM(PaidAmount) AS TotalPaid FROM @Matched GROUP BY InvoiceId) agg
            ON mcn.InvoiceId = agg.InvoiceId
        INNER JOIN (
            SELECT InvoiceId, SUM(Amount) - (SUM(Concession) + SUM(ReceivedAmt)) AS Balance
            FROM V3M_FIN_DetInvoice
            WHERE InvoiceId IN (SELECT DISTINCT InvoiceId FROM @Matched)
            GROUP BY InvoiceId
        ) bal ON mcn.InvoiceId = bal.InvoiceId
        WHERE mcn.GroupCode = @GroupCode AND mcn.BranchCode = @BranchCode;

        --=================================================================
        -- Late fee (UI ka amount; 0 ho to SP khud calculate karega)
        --=================================================================
        DECLARE @LateFeeAmt DECIMAL(18,2) = 0;

        IF @NoReceipt = 0
            EXEC dbo.V3M_FIN_InsertLateFeeForReceipt
                 @GroupCode     = @GroupCode,
                 @BranchCode    = @BranchCode,
                 @ReceiptId     = @ReceiptId,
                 @CreatedBy     = @CreatedBy,
                 @LateFeeFromUI = @LateFee,
                 @LateFeeAmount = @LateFeeAmt OUTPUT;
        ELSE
        BEGIN
            DECLARE @PaidNowInvoiceIds VARCHAR(MAX) =
                (SELECT STRING_AGG(CAST(InvoiceId AS VARCHAR(20)), ',')
                 FROM (SELECT DISTINCT InvoiceId FROM @Matched WHERE InvoiceId IS NOT NULL) i);

            EXEC dbo.V3M_FIN_InsertLateFeeForReceipt
                 @GroupCode         = @GroupCode,
                 @BranchCode        = @BranchCode,
                 @ReceiptId         = 0,
                 @CreatedBy         = @CreatedBy,
                 @LateFeeFromUI     = @LateFee,
                 @LateFeeAmount     = @LateFeeAmt OUTPUT,
                 @AdjStudentId      = @StudentId,
                 @AdjSessionId      = @SessionId,
                 @AdjClassCode      = @ClassCode,
                 @AdjDate           = @ReceiptDate,
                 @AdjSocietyId      = @SocietyId,
                 @PaidNowInvoiceIds = @PaidNowInvoiceIds;
        END

        --=================================================================
        -- Fee head ledger (RECV with a receipt, ADJ = adjusted from advance without a receipt)
        --=================================================================
        INSERT INTO V3M_FIN_FeeHeadLedger
            (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType,
             Narration, IsValid, InvoiceId, TransDate, TransBy, CreatedDate, ReceiptId, IsReceiptOnline, CrDr, EnteredVia, SessionId)
        SELECT @GroupCode, @BranchCode, @SessionId, m.FeeHeadId, m.MonthNo, MONTH(GETDATE()), @SessionId, -m.PaidAmount, 'STUDENT', @StudentId,
               CASE WHEN @NoReceipt = 1 THEN 'ADJ' ELSE 'RECV' END,
               CASE WHEN @NoReceipt = 1 THEN 'Adjusted from advance for Month No - ' ELSE 'Receipt for Month No - ' END + CAST(m.MonthNo AS VARCHAR),
               1, m.InvoiceId, @ReceiptDate, @CreatedBy, GETDATE(), NULLIF(@ReceiptId, 0), 0, 'CR',
               'Pro_V3M_FIN_InsertCounterReceiptDetails', @SessionId
        FROM @Matched m;

        --=================================================================
        -- Refundable liabilities
        --=================================================================
        INSERT INTO V3M_FIN_StudentLibilities (StudentId, HeadId, Amount, Date, Session, ReceiptNo, PaidStatus, GroupCode, BranchCode, CreatedBy, Remarks)
        SELECT @StudentId, m.FeeHeadId, m.PaidAmount, GETDATE(), @SessionId, NULLIF(@StudentReceiptNo, ''), 1, @GroupCode, @BranchCode, @CreatedBy,
               CASE WHEN @NoReceipt = 1 THEN 'Adjusted from advance' ELSE 'Student Receipt' END
        FROM @Matched m
        WHERE EXISTS (
            SELECT 1 FROM V3M_FIN_MstFeeHead fh
            WHERE fh.GroupCode = @GroupCode AND fh.BranchCode = @BranchCode
              AND fh.FeeHeadId = m.FeeHeadId AND fh.FeeHeadType = 'Refundable'
        );

        --=================================================================
        -- Receipt Total / Balance (Total - Paid = Balance). @PaidAmount is the cash part; the late fee SP has
        -- already added the late fee to both PaidAmount and LateFee of this receipt.
        --=================================================================
        IF @NoReceipt = 0
            UPDATE V3M_FIN_StudentReceiptMaster
            SET TotalAmount = CASE WHEN @DuesBefore > 0 THEN @DuesBefore ELSE 0 END + ISNULL(@LateFeeAmt, 0),
                Balance     = @DuesBefore - ISNULL(@PaidAmount, 0)
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        INSERT INTO Det_ExceptionDetails(ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
        VALUES('Procedure','V3M_FIN_InsertCounterReceiptDetails','V3M_FIN_InsertCounterReceiptDetails',ERROR_MESSAGE(),GETDATE());

        THROW;
    END CATCH
END
GO

-- V3M_FIN_UspAdjustAdvanceAmount
CREATE OR ALTER proc [dbo].[V3M_FIN_UspAdjustAdvanceAmount] @GroupCode varchar(10), @BranchCode varchar(10), @SessionId bigint,      
@StudentId bigint, @CreatedBy varchar(50),@AdvAmount decimal(18,2),@en_DetInvoiceId varchar(max), @AdvBalance decimal(18,2) output      
as      
declare @BalanceAmount decimal(18,2)=0      
declare @ChallanBalanceAmount decimal(18,2)=0      
declare @TotalAdjustedAmount  decimal(18,2)=0      
begin      
 begin try      
 begin tran      
	select @BalanceAmount = -Balance from V3M_Fin_StudentBalance        
	where GroupCode = @GroupCode and BranchCode = @BranchCode and SessionId=@SessionId and StudentId = @StudentId  and IsValid=1    
        
	select @BalanceAmount as '@BalanceAmount'      
	if(@BalanceAmount > 0  )      
	begin      
        
		--Rakesh FeeHeadLedger verification
		insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor, MonthNoInDue, SessionFor,Amount,RefType,RefId,TransType,TransDate,Narration
		,IsValid, InvoiceId,TransBy,CrDr,EnteredVia)      
		values(@GroupCode, @BranchCode, @SessionId, 0, 0,0, @SessionId, @BalanceAmount,'Student',@StudentId,'SB',GETDATE(),'Adjest dues entry from advance'
		,1,0,@CreatedBy,'CR','Pro_V3M_FIN_UspAdjustAdvanceAmount')      
        
		if(@BalanceAmount > 0)      
		begin      
			declare @e_DetInvoiceId varchar(50) =''      
			declare @e_InvoiceId varchar(50) =''      
			declare @e_FeeHeadId varchar(50) =''      
			declare @e_MonthNo varchar(50) =''      
			declare @e_FeeHeadDueAmount decimal(18,2) = 0      
			declare @e_Concession decimal(18,2) = 0      
			declare @e_ReceivedAmt decimal(18,2)  = 0      
			set @en_DetInvoiceId=''+@en_DetInvoiceId+''      
      
			declare FeeCurr1 cursor for      
				select DetInvoiceId,InvoiceId,FeeHeadId,MonthNo,(Amount-(Concession+ReceivedAmt+isnull(waiveOff,0))),Concession,ReceivedAmt       
				from V3M_FIN_DetInvoice where DetInvoiceId in (select [Data] from [dbo].[SplitString](@en_DetInvoiceId,','))      
			open FeeCurr1      
			fetch next from FeeCurr1 into @e_DetInvoiceId, @e_InvoiceId, @e_FeeHeadId, @e_MonthNo, @e_FeeHeadDueAmount,@e_Concession,@e_ReceivedAmt      
			while @@FETCH_STATUS = 0      
			begin      
        
				if @BalanceAmount < @e_FeeHeadDueAmount      
				begin      
					update V3M_FIN_DetInvoice set ReceivedAmt=ReceivedAmt+(@BalanceAmount), ReceivedDate = GETDATE(),Status = 2 where DetInvoiceId = @e_DetInvoiceId        
					update V3M_FIN_MstInvoice set ReceivedAmount = ReceivedAmount+(@BalanceAmount) where GroupCode = @GroupCode and BranchCode = @BranchCode and InvoiceId = @e_InvoiceId           
					
					--------------------------------                   Fee Head Ledger                --------------------------------------      
					--Rakesh FeeHeadLedger verification
					insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType,      
					Narration,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia)      
					values(@GroupCode, @BranchCode, @SessionId, @e_FeeHeadId, @e_MonthNo, MONTH(getdate()),@SessionId, -(@BalanceAmount),'STUDENT', @StudentId, 'ADJ',       
					'Adjusted from advance for Month No - '+ cast(@e_MonthNo as varchar), 1, @e_InvoiceId, GETDATE(),@CreatedBy,'CR','Pro_V3M_FIN_UspAdjustAdvanceAmount')      
					
					set @BalanceAmount = 0      
					set @AdvBalance = 0      
					set @TotalAdjustedAmount=@TotalAdjustedAmount+@BalanceAmount      
					select 'Adjusted='+Cast(@BalanceAmount as varchar)      
				end      
				else      
				begin      
					--print 'If bal is > Fee Head = @BalanceAmount : '+cast(@BalanceAmount as varchar) + ',@e_FeeHeadDueAmount : '+cast(@e_FeeHeadDueAmount as varchar)      
					update V3M_FIN_DetInvoice set ReceivedAmt=ReceivedAmt+@e_FeeHeadDueAmount, ReceivedDate = GETDATE(), status = 3 where DetInvoiceId = @e_DetInvoiceId      
					update V3M_FIN_MstInvoice set ReceivedAmount = ReceivedAmount+@e_FeeHeadDueAmount where GroupCode = @GroupCode and BranchCode = @BranchCode and InvoiceId = @e_InvoiceId      
             
					--------------------------                   Fee Head Ledger                --------------------------------------     
					--Rakesh FeeHeadLedger verification
					insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType,      
					Narration,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia)      
					values(@GroupCode, @BranchCode, @SessionId, @e_FeeHeadId, @e_MonthNo, MONTH(getdate()),@SessionId, -@e_FeeHeadDueAmount,'STUDENT', @StudentId, 'ADJ',       
					'Adjusted from advance for Month No - '+ cast(@e_MonthNo as varchar), 1, @e_InvoiceId, GETDATE(),@CreatedBy,'CR','Pro_V3M_FIN_UspAdjustAdvanceAmount')      
      
      
					set @BalanceAmount = @BalanceAmount - @e_FeeHeadDueAmount      
             
					set @AdvBalance = @BalanceAmount      
					set @TotalAdjustedAmount=@TotalAdjustedAmount+@e_FeeHeadDueAmount      
					select 'Adjusted='+Cast(@e_FeeHeadDueAmount as varchar)      
					--print '@AdvBalance : '+cast(@BalanceAmount as varchar) + ',@e_FeeHeadDueAmount : '+cast(@e_FeeHeadDueAmount as varchar)      
				end      
      
           
           
				select  @ChallanBalanceAmount = sum(Amount)- (sum(Concession)+sum(ReceivedAmt)) from V3M_FIN_DetInvoice where InvoiceId = @e_InvoiceId      
				
				if(@ChallanBalanceAmount<=0)      
					update V3M_FIN_MstInvoice set Ch_Status = 3 where GroupCode = @GroupCode and BranchCode = @BranchCode and InvoiceId = @e_InvoiceId      
				else      
					update V3M_FIN_MstInvoice set Ch_Status = 2 where GroupCode = @GroupCode and BranchCode = @BranchCode and InvoiceId = @e_InvoiceId      
      
      
			fetch next from FeeCurr1 into @e_DetInvoiceId, @e_InvoiceId, @e_FeeHeadId, @e_MonthNo, @e_FeeHeadDueAmount,@e_Concession,@e_ReceivedAmt      
			end      
			close FeeCurr1      
			deallocate FeeCurr1     
     
		End  
     
		update V3M_Fin_StudentBalance set Balance = -@AdvBalance, CreatedDate = GETDATE()     
		where GroupCode = @GroupCode and BranchCode = @BranchCode and SessionId=@SessionId and StudentId = @StudentId  and IsValid=1    
        
		if @BalanceAmount > 0      
		begin      
			--Rakesh FeeHeadLedger verification
			insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor, MonthNoInDue, SessionFor,Amount,RefType,RefId,TransType,TransDate,Narration
			,IsValid, InvoiceId, TransBy,crdr,EnteredVia)      
			values(@GroupCode, @BranchCode, @SessionId, 0, 0,0, @SessionId, -@BalanceAmount,'Student',@StudentId,'SB',GETDATE(),'Student Balance after adj'
			,1,0,@CreatedBy,'CR','Pro_V3M_FIN_UspAdjustAdvanceAmount')      
		end      
		----------------------------------------Entry into Student Ledget Table--------------------------------      
   
   
		--if(@TotalAdjustedAmount>0)      
		--begin      
		-- set @TotalAdjustedAmount=0-@TotalAdjustedAmount      
		-- declare @TransDate datetime=getdate(),@Result int=0      
		-- exec V3M_FIN_StudentTrans @GroupCode,@BranchCode,@SessionId,@StudentId,0,'Advance Ajustment','Adjusted from advance',@TotalAdjustedAmount,'','',@TransDate,@CreatedBy,@Result output      
		--end      
		-------------------------------------------------------------------------------------------------------      
  end      
 commit tran      
 end try      
 begin catch      
 rollback tran      
  print Error_message()      
  INSERT INTO Det_ExceptionDetails(ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)               
  VALUES('Procedure','V3M_FIN_UspAdjustAdvanceAmount','Adjust Advance Amount',ERROR_MESSAGE(),GETDATE())       
  SET @AdvBalance = 0      
 end catch      
end      
      
/*      
 declare @AdvBalance  decimal(18,2)=0      
 exec V3M_FIN_UspAdjustAdvanceAmount '01','01',1043,'S1801170922'      
 ,'Rakesh','-500','645112',@AdvBalance output      
 select @AdvBalance      
      
 select * from det_exceptionDetails order by 1 desc      
 select Balance from V3M_Fin_StudentBalance       
  where  StudentId ='SSEB0180170'      
*/
GO

-- V3M_FIN_UspAdjustWaiveOffAmount
CREATE OR ALTER proc [dbo].[V3M_FIN_UspAdjustWaiveOffAmount] @GroupCode varchar(10), @BranchCode varchar(10), @SessionId bigint, 
@StudentId bigint,@CreatedBy varchar(50),@AdvAmount decimal(18,2),@en_DetInvoiceId varchar(max), @AdvBalance decimal(18,2) output 
as 
declare @BalanceAmount decimal(18,2)=0 
declare @ChallanBalanceAmount decimal(18,2)=0 
declare @WaiveOffAmount decimal(18,2)=0 
begin 
	begin try 
	begin tran 
	select @BalanceAmount = -(WaiveOffAmount+AdjustedAmount),@WaiveOffAmount=-(WaiveOffAmount+AdjustedAmount) from V3M_Fin_StudentWaiveOff 
	where GroupCode = @GroupCode and BranchCode = @BranchCode and SessionId=@SessionId and StudentId = @StudentId 

	--select @BalanceAmount as '@BalanceAmount' 
	if(@BalanceAmount > 0 ) 
	begin 

		--insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor, MonthNoInDue, SessionFor,Amount,RefType,RefId,TransType,TransDate,Narration,IsValid, InvoiceId,TransBy) 
		--values(@GroupCode, @BranchCode, @SessionId, 0, 0,0, @SessionId, @BalanceAmount,'Student',@StudentId,'WO',GETDATE(),'Adjest dues from waive off',1,0,@CreatedBy) 

		declare @TransDate datetime=getdate(),@Result int=0,@tmppppBalforStudLedger decimal(18,2)=0 
		set @tmppppBalforStudLedger=0-@BalanceAmount 
		-- exec V3M_FIN_StudentTrans @GroupCode,@BranchCode,@SessionId,@StudentId,0,'Waive off Ajustment','Adjusted from waive off',@tmppppBalforStudLedger,'','',@TransDate,@CreatedBy,@Result output 


		if(@BalanceAmount > 0) 
		begin 
			declare @e_DetInvoiceId varchar(50) ='' 
			declare @e_InvoiceId varchar(50) ='' 
			declare @e_FeeHeadId varchar(50) ='' 
			declare @e_MonthNo varchar(50) ='' 
			declare @e_FeeHeadDueAmount decimal(18,2) = 0 
			declare @e_Concession decimal(18,2) = 0 
			declare @e_ReceivedAmt decimal(18,2) = 0 

			set @en_DetInvoiceId=''+@en_DetInvoiceId+'' 

			declare FeeCurr1 cursor for 
				select DetInvoiceId,InvoiceId,FeeHeadId,MonthNo,(Amount-(Concession+ReceivedAmt+WaiveOff)),Concession,ReceivedAmt 
				from V3M_FIN_DetInvoice where DetInvoiceId in (select [Data] from [dbo].[SplitString](@en_DetInvoiceId,',')) 
			open FeeCurr1 
			fetch next from FeeCurr1 into @e_DetInvoiceId, @e_InvoiceId, @e_FeeHeadId, @e_MonthNo, @e_FeeHeadDueAmount,@e_Concession,@e_ReceivedAmt 
			while @@FETCH_STATUS = 0 
			begin 
				if @BalanceAmount < @e_FeeHeadDueAmount 
				begin 
					update V3M_FIN_DetInvoice set WaiveOff=WaiveOff+(@BalanceAmount), ReceivedDate = GETDATE(),Status = 2 where DetInvoiceId = @e_DetInvoiceId 
					update V3M_FIN_MstInvoice set TotalWaiveOff = TotalWaiveOff+(@BalanceAmount) where GroupCode = @GroupCode and BranchCode = @BranchCode and InvoiceId = @e_InvoiceId 
					
					-------------------------- Fee Head Ledger -------------------------------------- 
					insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType, 
					Narration,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia) 
					values(@GroupCode, @BranchCode, @SessionId, @e_FeeHeadId, @e_MonthNo, MONTH(getdate()),@SessionId, -(@BalanceAmount),'STUDENT', @StudentId, 'WO', 
					'Adjusted from waive off for Month No - '+ cast(@e_MonthNo as varchar), 1, @e_InvoiceId, GETDATE(),@CreatedBy,'Dr','Pro_V3M_FIN_UspAdjustWaiveOffAmount') 
					
					set @BalanceAmount = 0 
					set @AdvBalance = 0 
				end 
				else 
				begin 
					--print 'If bal is > Fee Head = @BalanceAmount : '+cast(@BalanceAmount as varchar) + ',@e_FeeHeadDueAmount : '+cast(@e_FeeHeadDueAmount as varchar) 
					update V3M_FIN_DetInvoice set WaiveOff=WaiveOff+@e_FeeHeadDueAmount, ReceivedDate = GETDATE(), status = 3 where DetInvoiceId = @e_DetInvoiceId 
					update V3M_FIN_MstInvoice set TotalWaiveOff = TotalWaiveOff+@e_FeeHeadDueAmount where GroupCode = @GroupCode and BranchCode = @BranchCode and InvoiceId = @e_InvoiceId 
					
					-------------------------- Fee Head Ledger -------------------------------------- 
					insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType, 
					Narration,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia)
					values(@GroupCode, @BranchCode, @SessionId, @e_FeeHeadId, @e_MonthNo, MONTH(getdate()),@SessionId, -@e_FeeHeadDueAmount,'STUDENT', @StudentId, 'WO', 
					'Adjusted from waive off for Month No - '+ cast(@e_MonthNo as varchar), 1, @e_InvoiceId, GETDATE(),@CreatedBy,'Dr','Pro_V3M_FIN_UspAdjustWaiveOffAmount') 

					set @BalanceAmount = @BalanceAmount - @e_FeeHeadDueAmount 
					set @AdvBalance = @BalanceAmount 
					--print '@AdvBalance : '+cast(@BalanceAmount as varchar) + ',@e_FeeHeadDueAmount : '+cast(@e_FeeHeadDueAmount as varchar) 
				end 

				--print 'Before = @ChallanBalanceAmount : '+cast(@ChallanBalanceAmount as varchar) 
				select @ChallanBalanceAmount = sum(Amount)- (sum(Concession)+sum(ReceivedAmt)+sum(WaiveOff)) from V3M_FIN_DetInvoice where InvoiceId = @e_InvoiceId 
				if(@ChallanBalanceAmount<=0) 
				update V3M_FIN_MstInvoice set Ch_Status = 3 where GroupCode = @GroupCode and BranchCode = @BranchCode and InvoiceId = @e_InvoiceId 
				else 
				update V3M_FIN_MstInvoice set Ch_Status = 2 where GroupCode = @GroupCode and BranchCode = @BranchCode and InvoiceId = @e_InvoiceId 
				--print 'After = @ChallanBalanceAmount : '+cast(@ChallanBalanceAmount as varchar) 

			fetch next from FeeCurr1 into @e_DetInvoiceId, @e_InvoiceId, @e_FeeHeadId, @e_MonthNo, @e_FeeHeadDueAmount,@e_Concession,@e_ReceivedAmt 
			end 

			close FeeCurr1 
			deallocate FeeCurr1 

			------------------------------------------------------Updating WaiveOff Table--------------------------------------- 
			update V3M_Fin_StudentWaiveOff set AdjustedAmount =AdjustedAmount+ (@WaiveOffAmount-@BalanceAmount) 
			where GroupCode = @GroupCode and BranchCode = @BranchCode and StudentId = @StudentId and SessionId = @SessionId

			--if @BalanceAmount > 0 
			--begin 
			-- insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor, MonthNoInDue, SessionFor,Amount,RefType,RefId,TransType,TransDate,Narration,IsValid, InvoiceId, TransBy) 
			-- values(@GroupCode, @BranchCode, @SessionId, 0, 0,0, @SessionId, -@BalanceAmount,'Student',@StudentId,'WO',GETDATE(),'Student Balance',1,0,@CreatedBy) 
			--end 
		end 
	end 
	commit tran 
	end try 
	begin catch 
		rollback tran 
		print Error_message() 
		INSERT INTO Det_ExceptionDetails(ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate) 
		VALUES('Procedure','V3M_FIN_UspAdjustWaiveOffAmount','Adjust WaiveOff Amount',ERROR_MESSAGE(),GETDATE()) 
		SET @AdvBalance = 0 
	end catch 
end 

/* 
declare @AdvBalance decimal(18,2) 
exec V3M_FIN_UspAdjustAdvanceAmount '01','01',1043,130303 
,'Vijay','-5100','148,149',@AdvBalance output 
select @AdvBalance 
select * from det_exceptionDetails order by 1 desc 
*/
GO

-- USP_ManageConcessionApproval
CREATE OR ALTER PROCEDURE [dbo].[USP_ManageConcessionApproval]       
 ( @GroupCode  VARCHAR(10),@BranchCode  VARCHAR(10),@SessionId  Bigint,@StudentId   Bigint,@ConcStudId  int, @ApproveRemarks varchar(50),@ApproveBy varchar(30),@CreatedBy  VARCHAR(50) = NULL  )      
 AS       
 BEGIN       
 DECLARE @Count INT = 0;      
       SELECT @Count = COUNT(ConcStudId) FROM V3M_FIN_DetConcessionMapToStudent      
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode  AND SessionId = @SessionId AND StudentId = @StudentId        
    IF (@ConcStudId !=0   AND       
    @CreatedBy IS NOT NULL and @CreatedBy !='')       
    BEGIN          
    UPDATE V3M_FIN_DetConcessionMapToStudent SET Status = 1, ApproveRemarks=@ApproveRemarks,ApproveBy=@ApproveBy,CreatedDate = GETDATE(), CreatedBy = @CreatedBy WHERE ConcStudId = @ConcStudId;    
 SET @Count = 2;     
 END     
 SELECT @Count AS Result;      
 END
GO

-- FIN_Usp_RemoveFeeHeadFromChallan

/*
DECLARE @Result INT = 0;
EXEC dbo.FIN_Usp_RemoveFeeHeadFromChallan 80050, 3, 12234, 8, 'V3M', 'Priynka', @Result OUTPUT;
SELECT @Result AS Result;
*/
CREATE OR ALTER PROC [dbo].[FIN_Usp_RemoveFeeHeadFromChallan] @StudentId bigint,@InvoiceId int,@HeadId int,@MonthNo int,
@CreatedBy varchar(50),@Narration1 varchar(200)='',@Result int output,
@AllowPaidHead bit=0   -- 1 only from View Student Dues and Receipt -> Edit Invoice
AS
DECLARE @ErrorCode int=0
DECLARE @InvoiceNo varchar(20)
DECLARE @HeadAmount decimal(18,2)=0
DECLARE @Concession decimal(18,2)=0
DECLARE @WaiveOffAmt decimal(18,2)=0
DECLARE @ReceivedAmt decimal(18,2)=0
DECLARE @ReceivedDate datetime,@ChllanGeneratedDate datetime
DECLARE @GroupCode varchar(50)='',@BranchCode varchar(50)='',@SessionId bigint,@Narration varchar(150)  =''
DECLARE @DiffereceAmount decimal(18,2)=0
DECLARE @StudentBalance decimal(18,2)=0
DECLARE @FeeHeadName varchar(50)=''
Begin
 ------------------------------Paid fee head guard--------------------------------
 -- money already received on this line: removed only when the caller allows it
 -- (View Student Dues and Receipt -> Edit Invoice: the paid amount goes to student advance below,
 --  the parent's receipt is not changed); otherwise use View Student Receipt -> Edit
 IF ISNULL(@AllowPaidHead,0) = 0
    AND EXISTS (SELECT 1 FROM V3M_FIN_DetInvoice
            WHERE InvoiceId=@InvoiceId AND MonthNo=@MonthNo AND FeeHeadId=@HeadId AND ISNULL(ReceivedAmt,0) > 0)
 BEGIN
  SET @Result=-2
  RETURN -2
 END
 ---------------------------------------------------------------------------------

 ------------------------------Affected Tables-------------------------------------
 --------V3M_FIN_MstInvoice
 --------V3M_FIN_DetInvoiceNo
 --------V3M_FIN_StudentLedger
 --------V3M_FIN_FeeHeadLedger
 ---------------------------------------------------------------
 BEGIN TRY
    BEGIN TRANSACTION
    -------------------------------Getting Challan Id----------------------------------
    Select @InvoiceNo=InvoiceNo,@GroupCode=GroupCode,@BranchCode=BranchCode,@SessionId=SessionId,@ChllanGeneratedDate=CreatedDate from V3M_FIN_MstInvoice where InvoiceId=@InvoiceId
    --------------------------------Getting FeeHead-----------------------------------
    Select @HeadAmount=Amount,@Concession=Concession,@ReceivedAmt=ReceivedAmt,@ReceivedDate=ReceivedDate ,@WaiveOffAmt =WaiveOff
    from V3M_FIN_DetInvoice where InvoiceId=@InvoiceId and MonthNo=@MonthNo and FeeHeadId=@HeadId
    ---------------------------------Getting Fee Head Name-------------------------------
    Select @FeeHeadName=FeeHeadName from V3M_FIN_MstFeeHead where FeeHeadId=@HeadId and GroupCode=@GroupCode and BranchCode=@BranchCode

    --------------------------------Updating V3M_FIN_MstInvoice -----------------------
    Update V3M_FIN_MstInvoice Set TotalAmount=TotalAmount-@HeadAmount,TotalConcession=TotalConcession-@Concession,ReceivedAmount=ReceivedAmount-@ReceivedAmt
    where InvoiceId=@InvoiceId and GroupCode=@GroupCode and BranchCode=@BranchCode
	--remove waiveoff amt
	if(@WaiveOffAmt > 0)
	begin
		if exists (select * from V3M_Fin_StudentWaiveOff where GroupCode=@GroupCode and BranchCode=@BranchCode  and StudentId=@StudentId and SessionId =@SessionId and isvalid=1)
		begin
			declare @totAdjustedAmt decimal(18,2)=0
			select @totAdjustedAmt = AdjustedAmount from V3M_Fin_StudentWaiveOff
			where GroupCode=@GroupCode and BranchCode=@BranchCode  and StudentId=@StudentId and SessionId =@SessionId and isvalid=1
			if @WaiveOffAmt < @totAdjustedAmt
			begin
				update V3M_Fin_StudentWaiveOff set  AdjustedAmount = AdjustedAmount - @WaiveOffAmt
				where GroupCode=@GroupCode and BranchCode=@BranchCode  and StudentId=@StudentId and SessionId =@SessionId and isvalid=1

				Update V3M_FIN_MstInvoice Set TotalWaiveOff=TotalWaiveOff-@WaiveOffAmt
				where InvoiceId=@InvoiceId and GroupCode=@GroupCode and BranchCode=@BranchCode

				--Rakesh FeeHeadLedger verification
				insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType,
				Narration,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia,SessionId)
				values(@GroupCode, @BranchCode, @SessionId, @HeadId, @MonthNo, MONTH(getdate()),@SessionId, (@WaiveOffAmt),'STUDENT', @StudentId, 'WO',
				'Remove Adjusted from waive off for Month No - '+ cast(@MonthNo as varchar), 1, @InvoiceId, GETDATE(),@CreatedBy,'DR','Pro_FIN_Usp_RemoveFeeHeadFromChallan',@SessionId)

			end
			else
			begin
				update V3M_Fin_StudentWaiveOff set  AdjustedAmount = AdjustedAmount - @totAdjustedAmt
				where GroupCode=@GroupCode and BranchCode=@BranchCode  and StudentId=@StudentId and SessionId =@SessionId and isvalid=1

				Update V3M_FIN_MstInvoice Set TotalWaiveOff=TotalWaiveOff-@totAdjustedAmt
				where InvoiceId=@InvoiceId and GroupCode=@GroupCode and BranchCode=@BranchCode

				--Rakesh FeeHeadLedger verification
				insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType,
				Narration,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia,SessionId)
				values(@GroupCode, @BranchCode, @SessionId, @HeadId, @MonthNo, MONTH(getdate()),@SessionId, (@totAdjustedAmt),'STUDENT', @StudentId, 'WO',
				'Remove all Adjusted from waive off for Month No - '+ cast(@MonthNo as varchar), 1, @InvoiceId, GETDATE(),@CreatedBy,'DR','Pro_FIN_Usp_RemoveFeeHeadFromChallan',@SessionId)

			end
		end
	end

    --select * from V3M_FIN_MstInvoice where InvoiceId=@InvoiceId and GroupCode=@GroupCode and BranchCode=@BranchCode
    --------------------------------Updating V3M_FIN_DetInvoiceNo -----------------------
    --Update V3M_FIN_DetInvoiceNo Set [Status]=0 where InvoiceId=@InvoiceId And FeeHeadId=@HeadId and MonthNo=@MonthNo

    delete from V3M_FIN_DetInvoice where InvoiceId=@InvoiceId And FeeHeadId=@HeadId and MonthNo=@MonthNo
    ------------------------------------------------------------------------------------------------------------------------------
    set @DiffereceAmount=@HeadAmount-@Concession

   set @Narration='Removed fee head='+@FeeHeadName+',  Month='
   set @Narration=@Narration+ DateName(mm,DATEADD(mm,@MonthNo-1,0))+', session='+Cast(@SessionId as varchar)+' Challan No='+Cast(@InvoiceNo as varchar)+'. '+@Narration1
    ---------------------------------Reverse Entry into V3M_FIN_StudentLedger-------------
    insert into V3M_FIN_StudentLedger(GroupCode,BranchCode,SessionId,StudentId,ReferenceNo,ReferenceType,Narration,Amount,TransMode,TransDetail
	,RunningBalance,TransactionDate,TransactionBy)
    Values(@GroupCode,@BranchCode,@SessionId,@StudentId,@InvoiceNo,'CHALLAN',@Narration,0-@DiffereceAmount,'',''
	,dbo.Fn_GetStudentRunningBalance(@GroupCode,@BranchCode,@SessionId,@StudentId,0-@DiffereceAmount),getdate(),@CreatedBy)

    ---------------------------------Reverse Entry into V3M_FIN_FeeHeadLedger-------------
	--Rakesh FeeHeadLedger verification
    insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType,Narration
	,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia,SessionId)
    Values(@GroupCode,@BranchCode,@SessionId,@HeadId,@MonthNo,Month(getdate()),@SessionId,0-@HeadAmount,'STUDENT',@StudentId,'DUE',@Narration
	,1,@InvoiceId,getdate(),@CreatedBy,'DR','Pro_FIN_Usp_RemoveFeeHeadFromChallan',@SessionId)

    --if(@Concession=@HeadAmount or @ReceivedAmt>0)
    --Begin

      if(@Concession>0)
      begin
		  ---------------------------------Reverse Entry into V3M_FIN_FeeHeadLedger-------------
		  --Rakesh FeeHeadLedger verification
		   insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType,Narration
		   ,IsValid,InvoiceId,TransDate,TransBy,CRDr,EnteredVia,SessionId)
		   Values(@GroupCode,@BranchCode,@SessionId,@HeadId,@MonthNo,Month(getdate()),@SessionId,@Concession,'STUDENT',@StudentId,'CON',@Narration
		   ,1,@InvoiceId,getdate(),@CreatedBy,'DR','Pro_FIN_Usp_RemoveFeeHeadFromChallan',@SessionId)
      end
      --========================================================FeeHead Amount Reverse Entry=================================================================
      if(@ReceivedAmt>0)
      begin
		   ---------------------------------Reverse Entry into V3M_FIN_FeeHeadLedger-------------
			--Rakesh FeeHeadLedger verification
		   insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType,Narration
		   ,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia,SessionId)
		   Values(@GroupCode,@BranchCode,@SessionId,@HeadId,@MonthNo,Month(getdate()),@SessionId,@ReceivedAmt,'STUDENT',@StudentId,'RECV',@Narration
		   ,1,@InvoiceId,getdate(),@CreatedBy,'CR','Pro_FIN_Usp_RemoveFeeHeadFromChallan',@SessionId)
		   --========================================================FeeHead Amount Reverse Entry=================================================================

			---------------------------------------------------------Managing Balance Amount---------------------------------------------------------------------
			if not exists(select * from V3M_Fin_StudentBalance where GroupCode=@GroupCode and BranchCode=@BranchCode and StudentId=@StudentId and SessionId = @SessionId and IsValid=1)
			begin
				insert into V3M_Fin_StudentBalance(GroupCode,BranchCode,StudentId,Balance,CreatedDate,CreatedBy,SessionId,IsValid)
				values(@GroupCode,@BranchCode,@StudentId,0-@ReceivedAmt,GETDATE(),@CreatedBy,@SessionId,1)

				---------------------------------Reverse Entry into V3M_FIN_FeeHeadLedger-------------
				--Rakesh FeeHeadLedger verification
				insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType,Narration
				,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia,SessionId)
				Values(@GroupCode,@BranchCode,@SessionId,0,@MonthNo,Month(getdate()),@SessionId,0-@ReceivedAmt,'STUDENT',@StudentId,'SB',@Narration
				,1,@InvoiceId,getdate(),@CreatedBy,'CR','Pro_FIN_Usp_RemoveFeeHeadFromChallan',@SessionId)

			end
			else
			begin

				Update V3M_Fin_StudentBalance set Balance=Balance-@ReceivedAmt where GroupCode=@GroupCode and BranchCode=@BranchCode and StudentId=@StudentId
				and SessionId = @SessionId and IsValid=1

				---------------------------------Reverse Entry into V3M_FIN_FeeHeadLedger-------------
				--Rakesh FeeHeadLedger verification
				insert into V3M_FIN_FeeHeadLedger(GroupCode,BranchCode,CurrentSession,HeadId,MonthNoFor,MonthNoInDue,SessionFor,Amount,RefType,RefId,TransType,Narration
				,IsValid,InvoiceId,TransDate,TransBy,CrDr,EnteredVia,SessionId)
				Values(@GroupCode,@BranchCode,@SessionId,0,@MonthNo,Month(getdate()),@SessionId,0-@ReceivedAmt,'STUDENT',@StudentId,'SB',@Narration
				,1,@InvoiceId,getdate(),@CreatedBy,'CR','Pro_FIN_Usp_RemoveFeeHeadFromChallan',@SessionId)
			End
       --------------------------------------------------------------------------------------------------------------------------------------------------------
      end
   -- End
 COMMIT TRANSACTION
 set @Result=1
 SELECT  @ErrorCode  = 0
 RETURN @ErrorCode                               -- =0 if success,  <>0 if failure
 END TRY
 BEGIN CATCH
  ROLLBACK TRANSACTION
  RETURN @ErrorCode
  set @Result=0                       -- =0 if success,  <>0 if failure
  insert into Det_ExceptionDetails(ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
  values('Finance','EditChall_RemoveFeeHead','FIN_Usp_RemoveFeeHeadFromChallan',@@ERROR, GETDATE())
 END CATCH
End
/*
DECLARE @Result int=0
exec FIN_Usp_RemoveFeeHeadFromChallan 60048,7,8,6,'V3M',@Result output
select @Result

Select * from Det_ExceptionDetails order by 1 desc
*/
GO
