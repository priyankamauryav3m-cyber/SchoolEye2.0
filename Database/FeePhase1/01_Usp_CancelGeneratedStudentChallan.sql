/*
    Usp_CancelGeneratedStudentChallan - Fee Phase 1
    Problem : always returned 0 / NULL, so a failed or refused cancel (cheque bounce) could look successful.
              A second cancel of the same invoice reversed the ledger again and gave the paid amount as advance twice.
    Change  : real return codes, already-cancelled check, branch check, student lock, error is logged.
    Callers : StudentInvoiceService.CancelGeneratedStudentChallan (deploy the API together with this script).
    Rollback: FeePhase1_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- exec Usp_CancelGeneratedStudentChallan 91 ,'V3M','By Nilesh'
CREATE OR ALTER PROC [dbo].[Usp_CancelGeneratedStudentChallan] @InvoiceId int,@Createdby varchar(30),@Narration1 varchar(120),
@UserGroupCode varchar(10)=NULL,@UserBranchCode varchar(10)=NULL   -- branch of the logged-in user (NULL = not checked)    
AS    
DECLARE @DueToDate date,@ErrorCode  int,@FeeHeadId int, @MonthNo int, @Amount decimal(18,2)=0 ,@Concession decimal(18,2)=0,@ReceivedAmt decimal(18,2)=0,@WaiveOff decimal(18,2)=0    
declare @TotalReceivedAmount decimal(18,2)=0,@StudentBalance decimal(18,2)=0    
Begin
SET NOCOUNT ON
BEGIN TRY
 BEGIN TRANSACTION
 -- Return: 0 cancelled, -1 error, -2 cheque bounce invoice, -3 not found in this branch, -4 already cancelled, -5 busy
 DECLARE @FeeLock int,@FeeLockName nvarchar(255)
 Select @FeeLockName=CONCAT(N'FEE|',GroupCode,N'|',BranchCode,N'|',StudentId) from V3M_FIN_MstInvoice where InvoiceId=@InvoiceId
  and (@UserGroupCode is null or GroupCode=@UserGroupCode) and (@UserBranchCode is null or BranchCode=@UserBranchCode)
 if @FeeLockName is null
 begin
  ROLLBACK TRANSACTION
  return -3
 end
 EXEC @FeeLock = sp_getapplock @Resource=@FeeLockName,@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=15000
 if @FeeLock < 0
 begin
  ROLLBACK TRANSACTION
  return -5
 end
 -- a second cancel would reverse the ledger and give the received amount as advance again
 if exists (select 1 from V3M_FIN_MstInvoice where InvoiceId=@InvoiceId and Ch_Status=0)
 begin
  ROLLBACK TRANSACTION
  return -4
 end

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
  return -2;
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
 declare Curr_ChallanDetail cursor local for     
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
 DECLARE @ErrMsg nvarchar(2000)=ERROR_MESSAGE()
 IF XACT_STATE()<>0 ROLLBACK TRANSACTION
 INSERT INTO Det_ExceptionDetails(ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
 VALUES('Finance','CancelChallan','Usp_CancelGeneratedStudentChallan',@ErrMsg,GETDATE())
 RETURN -1
 END CATCH    
END
GO
