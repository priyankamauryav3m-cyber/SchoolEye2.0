/*
    Receipt cancel takes everything back by itself (run after 01_FeeAutoReverse_Helpers.sql)
    1. Usp_CancelGeneratedStudentChallan (from FeePhase1/01)
         the late fee invoice of the cancelled invoice is deleted from MstInvoice + DetInvoice; a late fee already received
         becomes student advance like the rest of the invoice.
    2. V3M_FIN_CancelStudentReceipt (from FeeReports/10)
         - an invoice of the receipt can be cancelled already: the advance made from it is taken back and
           the invoice is reopened as due. It stays cancelled only when it cannot be reopened (e.g. a new invoice of the same period).
         - that advance is used on other invoices: those adjustments are reversed and the invoices are due again
         - late fee invoices of these invoices are deleted, the next fee collection calculates and makes them again
         - an edit (@CancelType = 2) works as before
    One transaction: when any step fails nothing is changed. Ledger rows are never deleted.
    Callers : StudentInvoiceService, StudentFeeReceiptService, FeeApprovalService, V3M_FIN_EditStudentReceipt (parameters not changed)
    Rollback: FeeAutoReverse_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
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

 -- late fee invoice of this invoice is deleted (its amount, if received, becomes advance too); the next fee collection makes a new one
 declare @LateFeeOf varchar(20)=cast(@InvoiceId as varchar(20)),@LateFeeReason varchar(120)=left('Cancellation of Challan No:'+@InvoiceNo,120)
 exec dbo.V3M_FIN_UspRemoveLateFeeInvoices @GroupCode,@BranchCode,@SessionId,@StudentId,@LateFeeOf,0,@Createdby,@LateFeeReason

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
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_CancelStudentReceipt
    @ReceiptId      BIGINT,
    @GroupCode      VARCHAR(10),
    @BranchCode     VARCHAR(10),
    @CancelledBy    VARCHAR(50),
    @CancelReason   VARCHAR(250) = '',
    @CancelType     TINYINT = 1,   -- 1 = Cancelled, 2 = Edited (superseded)
    @Result         INT OUTPUT,
    @SettleMode     TINYINT = 0,   -- 0 = none (cheque bounce / edit), 1 = keep as student advance, 2 = refund to parent
    @RefundOtpHash  VARCHAR(64) = NULL   -- SHA-256 of ReceiptId:OTP, required for @SettleMode = 2
AS
BEGIN
    ------------------------------ Affected Tables -------------------------------------
    -- V3M_FIN_StudentReceiptMaster (Valid/CancelBy/CancelDate/CancelType set)
    -- V3M_FIN_DetInvoice, V3M_FIN_MstInvoice (payment reversed)
    -- V3M_FIN_FeeHeadLedger, V3M_FIN_StudentLedger (reversal rows appended)
    -- V3M_Fin_StudentBalance (restored to PreviousBalance)
    -- Det_TransactionLog (audit, via Usp_SaveTransactionLog)
    -------------------------------------------------------------------------------------
    SET NOCOUNT ON;
    SET @Result = 0;

    ----------------------------------------------------------------------
    -- Refund: the parent's OTP (latest unused one of this receipt) must match.
    -- Checked before the transaction so a wrong attempt is counted (max 5).
    -- @Result -3 wrong OTP, -4 OTP not found / expired, -5 too many wrong attempts
    ----------------------------------------------------------------------
    DECLARE @RefundOtpId BIGINT;
    IF @SettleMode = 2
    BEGIN
        DECLARE @OtpHashDb VARCHAR(64), @OtpExpiryUtc DATETIME2(0), @OtpAttempts TINYINT;

        SELECT TOP 1 @RefundOtpId = RefundOtpId, @OtpHashDb = OtpHash, @OtpExpiryUtc = ExpiryUtc, @OtpAttempts = Attempts
        FROM dbo.V3M_FIN_ReceiptRefundOtp
        WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode AND IsUsed = 0
        ORDER BY RefundOtpId DESC;

        IF @RefundOtpId IS NULL OR @OtpExpiryUtc < SYSUTCDATETIME()
        BEGIN SET @Result = -4; RETURN -4; END

        IF @OtpAttempts >= 5
        BEGIN SET @Result = -5; RETURN -5; END

        IF ISNULL(@RefundOtpHash, '') <> @OtpHashDb
        BEGIN
            UPDATE dbo.V3M_FIN_ReceiptRefundOtp SET Attempts = Attempts + 1 WHERE RefundOtpId = @RefundOtpId;
            SET @Result = -3;
            RETURN -3;
        END
    END

    BEGIN TRY
        BEGIN TRANSACTION;

        -- same student lock as fee collection / invoice cancel, taken before the checks below
        DECLARE @FeeLock INT, @FeeLockName NVARCHAR(255) = (
            SELECT CONCAT(N'FEE|', @GroupCode, N'|', @BranchCode, N'|', StudentId) FROM dbo.V3M_FIN_StudentReceiptMaster
            WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode);
        IF @FeeLockName IS NOT NULL
        BEGIN
            EXEC @FeeLock = sp_getapplock @Resource = @FeeLockName, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
            IF @FeeLock < 0
                THROW 50024, 'Another fee entry is being saved for this student. Please try again.', 1;
        END

        IF NOT EXISTS (
            SELECT 1 FROM dbo.V3M_FIN_StudentReceiptMaster
            WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode AND Valid = 1
        )
        BEGIN
            ROLLBACK TRANSACTION;
            SET @Result = -1;   -- receipt not found, or already cancelled
            RETURN -1;
        END

        -- 50029: edit - an invoice of this receipt is cancelled; cancel - the advance made from this receipt cannot be brought back
        DECLARE @ForEdit BIT = CASE WHEN @CancelType = 2 THEN 1 ELSE 0 END, @KeepAdv BIT = CASE WHEN @SettleMode = 1 THEN 1 ELSE 0 END, @FromTransId BIGINT;
        EXEC dbo.V3M_FIN_UspCheckReceiptCancel @ReceiptId, @GroupCode, @BranchCode, @ForEdit, @KeepAdv, @FromTransId OUTPUT;

        DECLARE @StudentId BIGINT, @SessionId BIGINT, @ReceiptNo VARCHAR(50), @PreviousBalance DECIMAL(18,2), @RcptDate DATETIME;
        SELECT @StudentId = StudentId, @SessionId = SessionId, @ReceiptNo = ReceiptNo, @PreviousBalance = PreviousBalance, @RcptDate = CreatedDate
        FROM dbo.V3M_FIN_StudentReceiptMaster
        WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode;

        DECLARE @OldBalance DECIMAL(18,2) = ISNULL((SELECT SUM(Balance) FROM dbo.V3M_Fin_StudentBalance
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1), 0);

        -- invoices of this receipt (late fee invoices are found from them at the end)
        DECLARE @InvoiceIds VARCHAR(MAX) = (SELECT STRING_AGG(CAST(x.InvoiceId AS VARCHAR(MAX)), ',')
            FROM (SELECT DISTINCT InvoiceId FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId)) x);

        -- lines on an invoice that is already cancelled: their amount is student advance now
        DECLARE @Cancelled TABLE (InvoiceId BIGINT, FeeHeadId INT, MonthNo INT, PaidAmount DECIMAL(18,2));
        INSERT INTO @Cancelled (InvoiceId, FeeHeadId, MonthNo, PaidAmount)
        SELECT l.InvoiceId, l.FeeHeadId, l.MonthNo, SUM(l.PaidAmount)
        FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId) l
        INNER JOIN dbo.V3M_FIN_MstInvoice m ON m.InvoiceId = l.InvoiceId AND m.Ch_Status = 0
        WHERE l.DetInvoiceId IS NOT NULL AND l.PaidAmount > 0
        GROUP BY l.InvoiceId, l.FeeHeadId, l.MonthNo;
        DECLARE @CancelledPaid DECIMAL(18,2) = ISNULL((SELECT SUM(PaidAmount) FROM @Cancelled), 0);

        ----------------------------------------------------------------------
        -- Reverse V3M_FIN_DetInvoice for every line this receipt paid
        -- (ReceiptDetail has no DetInvoiceId column: V3M_FIN_FnReceiptInvoiceLines pairs each
        --  detail row with its invoice line, so a late fee invoice with several lines of the
        --  same head + month is reversed line by line instead of an arbitrary match)
        ----------------------------------------------------------------------
        UPDATE di
        SET di.ReceivedAmt = ISNULL(di.ReceivedAmt, 0) - m.PaidAmount,
            di.UpdatedBy   = @CancelledBy,
            di.UpdatedDate = GETDATE(),
            di.Status = CASE
                WHEN (ISNULL(di.ReceivedAmt, 0) - m.PaidAmount) <= 0 THEN 1
                WHEN (ISNULL(di.ReceivedAmt, 0) - m.PaidAmount + ISNULL(di.Concession, 0) + ISNULL(di.WaiveOff, 0)) >= di.Amount THEN 3
                ELSE 2
            END
        FROM dbo.V3M_FIN_DetInvoice di
        INNER JOIN (
            SELECT DetInvoiceId, SUM(PaidAmount) AS PaidAmount
            FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId)
            WHERE DetInvoiceId IS NOT NULL
            GROUP BY DetInvoiceId
        ) m ON m.DetInvoiceId = di.DetInvoiceId;

        ----------------------------------------------------------------------
        -- Roll back into V3M_FIN_MstInvoice
        ----------------------------------------------------------------------
        -- only lines that still have their invoice line: for a removed fee head
        -- FIN_Usp_RemoveFeeHeadFromChallan already took its amount out of ReceivedAmount
        ;WITH InvoiceTotals AS (
            SELECT InvoiceId, SUM(PaidAmount) AS PaidSum
            FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId)
            WHERE DetInvoiceId IS NOT NULL
            GROUP BY InvoiceId
        )
        UPDATE mi
        SET mi.ReceivedAmount = ISNULL(mi.ReceivedAmount, 0) - it.PaidSum,
            mi.Ch_Status = CASE WHEN mi.Ch_Status = 0 THEN 0   -- cancelled invoice: reopened as due at the end
                                WHEN ISNULL(mi.ReceivedAmount, 0) - it.PaidSum > 0 THEN 2 ELSE 1 END
        FROM dbo.V3M_FIN_MstInvoice mi
        INNER JOIN InvoiceTotals it ON it.InvoiceId = mi.InvoiceId;

        ----------------------------------------------------------------------
        -- Fee heads of this receipt already removed from their invoice
        -- (View Student Dues and Receipt -> Edit Invoice): no invoice line left
        ----------------------------------------------------------------------
        DECLARE @Removed TABLE (InvoiceId BIGINT, FeeHeadId INT, MonthNo INT, PaidAmount DECIMAL(18,2));
        INSERT INTO @Removed (InvoiceId, FeeHeadId, MonthNo, PaidAmount)
        SELECT InvoiceId, FeeHeadId, MonthNo, SUM(PaidAmount)
        FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId)
        WHERE DetInvoiceId IS NULL
        GROUP BY InvoiceId, FeeHeadId, MonthNo;

        DECLARE @RemovedPaid DECIMAL(18,2) = ISNULL((SELECT SUM(PaidAmount) FROM @Removed), 0);

        -- this receipt's own effect on the student advance (taken before the mirror rows are added)
        DECLARE @ReceiptSBEffect DECIMAL(18,2) = ISNULL((
            SELECT SUM(Amount) FROM dbo.V3M_FIN_FeeHeadLedger
            WHERE ReceiptId = @ReceiptId AND TransType = 'SB' AND IsValid = 1
              AND ISNULL(EnteredVia, '') <> 'Pro_V3M_FIN_CancelStudentReceipt'), 0);

        ----------------------------------------------------------------------
        -- Mirror-reverse every FeeHeadLedger row this receipt created
        -- (RECV of a removed fee head was already reversed by FIN_Usp_RemoveFeeHeadFromChallan,
        --  LF of a removed late fee invoice by V3M_FIN_UspRemoveLateFeeInvoices)
        ----------------------------------------------------------------------
        INSERT INTO dbo.V3M_FIN_FeeHeadLedger
            (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, ReceiptId, IsReceiptOnline, CrDr, EnteredVia, SessionId, CreatedDate)
        SELECT
            l.GroupCode, l.BranchCode, l.CurrentSession, l.HeadId, l.MonthNoFor, l.MonthNoInDue, l.SessionFor, -l.Amount, l.RefType, l.RefId, l.TransType,
            'Reversal (Cancel Receipt ' + @ReceiptNo + ') - ' + ISNULL(l.Narration, ''), 1, l.InvoiceId,
            -- edit (2): each reversal row on the date of the row it reverses, so the period of the receipt stays right (Fee Position Report)
            CASE WHEN @CancelType = 2 THEN l.TransDate ELSE GETDATE() END, @CancelledBy, l.ReceiptId, l.IsReceiptOnline, l.CrDr, 'Pro_V3M_FIN_CancelStudentReceipt', l.SessionId, GETDATE()
        FROM dbo.V3M_FIN_FeeHeadLedger l
        WHERE l.ReceiptId = @ReceiptId AND l.IsValid = 1
          AND ISNULL(l.EnteredVia, '') <> 'Pro_V3M_FIN_CancelStudentReceipt'
          AND NOT (l.TransType IN ('RECV', 'LF') AND EXISTS (
                SELECT 1 FROM @Removed r
                WHERE r.InvoiceId = l.InvoiceId AND r.FeeHeadId = l.HeadId AND r.MonthNo = l.MonthNoFor));

        -- the advance made from a removed fee head's money is taken back
        IF @RemovedPaid > 0
            INSERT INTO dbo.V3M_FIN_FeeHeadLedger
                (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, ReceiptId, IsReceiptOnline, CrDr, EnteredVia, SessionId, CreatedDate)
            SELECT @GroupCode, @BranchCode, @SessionId, 0, r.MonthNo, MONTH(GETDATE()), @SessionId, r.PaidAmount, 'STUDENT', @StudentId, 'SB',
                   'Reversal (Cancel Receipt ' + @ReceiptNo + ') - advance of removed fee head', 1, r.InvoiceId, CASE WHEN @CancelType = 2 THEN @RcptDate ELSE GETDATE() END, @CancelledBy, @ReceiptId, 0, 'CR', 'Pro_V3M_FIN_CancelStudentReceipt', @SessionId, GETDATE()
            FROM @Removed r
            WHERE r.PaidAmount > 0;

        -- cancelled invoice: its cancellation turned this money into advance. That part of the cancellation is taken back
        -- (same EnteredVia, so V3M_FIN_UspReopenStudentChallan sees an invoice cancelled with nothing received)
        IF @CancelledPaid > 0
        BEGIN
            INSERT INTO dbo.V3M_FIN_FeeHeadLedger
                (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, CrDr, EnteredVia, SessionId, CreatedDate)
            SELECT @GroupCode, @BranchCode, @SessionId, c.FeeHeadId, c.MonthNo, MONTH(GETDATE()), @SessionId, -c.PaidAmount, 'STUDENT', @StudentId, 'RECV',
                   'Receipt ' + @ReceiptNo + ' cancelled - amount of cancelled invoice', 1, c.InvoiceId, GETDATE(), @CancelledBy, 'CR', 'Pro_Usp_CancelGeneratedStudentChallan', @SessionId, GETDATE()
            FROM @Cancelled c
            UNION ALL
            SELECT @GroupCode, @BranchCode, @SessionId, 0, MONTH(GETDATE()), MONTH(GETDATE()), @SessionId, SUM(c.PaidAmount), 'STUDENT', @StudentId, 'SB',
                   'Receipt ' + @ReceiptNo + ' cancelled - advance of cancelled invoice taken back', 1, c.InvoiceId, GETDATE(), @CancelledBy, 'CR', 'Pro_Usp_CancelGeneratedStudentChallan', @SessionId, GETDATE()
            FROM @Cancelled c GROUP BY c.InvoiceId;
        END

        ----------------------------------------------------------------------
        -- Mirror-reverse the StudentLedger entry this receipt created
        ----------------------------------------------------------------------
        INSERT INTO dbo.V3M_FIN_StudentLedger
            (GroupCode, BranchCode, SessionId, StudentId, ReferenceNo, ReferenceType, Narration, Amount, TransMode, TransDetail, RunningBalance, TransactionDate, TransactionBy, CreatedDate)
        SELECT
            GroupCode, BranchCode, SessionId, StudentId, ReferenceNo, ReferenceType,
            'Reversal (Cancel Receipt ' + @ReceiptNo + ') - ' + ISNULL(Narration, ''), -Amount, TransMode, TransDetail,
            dbo.Fn_GetStudentRunningBalance(GroupCode, BranchCode, SessionId, StudentId, -Amount), GETDATE(), @CancelledBy, GETDATE()
        FROM dbo.V3M_FIN_StudentLedger
        WHERE ReferenceNo = @ReceiptNo AND StudentId = @StudentId;

        ----------------------------------------------------------------------
        -- V3M_Fin_StudentBalance: take back only this receipt's effect
        -- (not "= PreviousBalance", which wiped advances created after this receipt)
        ----------------------------------------------------------------------
        UPDATE dbo.V3M_Fin_StudentBalance
        SET Balance = ISNULL(Balance, 0) - @ReceiptSBEffect + @RemovedPaid + @CancelledPaid
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1;

        ----------------------------------------------------------------------
        -- Settlement of the money received in this receipt (dues are already back on the invoices)
        ----------------------------------------------------------------------
        DECLARE @ReceiptPaid DECIMAL(18,2), @ReceiptDate DATE;
        SELECT @ReceiptPaid = ISNULL(PaidAmount, 0), @ReceiptDate = CAST(CreatedDate AS DATE)
        FROM dbo.V3M_FIN_StudentReceiptMaster
        WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode;

        IF @SettleMode = 1 AND @ReceiptPaid > 0
        BEGIN
            -- 1. keep as advance: SB ledger row + student balance (negative = advance), adjusted in the next fee
            INSERT INTO dbo.V3M_FIN_FeeHeadLedger
                (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, ReceiptId, IsReceiptOnline, CrDr, EnteredVia, SessionId)
            VALUES (@GroupCode, @BranchCode, @SessionId, 0, MONTH(GETDATE()), MONTH(GETDATE()), @SessionId, -@ReceiptPaid, 'STUDENT', @StudentId, 'SB',
                    'Cancel Receipt ' + @ReceiptNo + ' - amount kept as student advance', 1, NULL, GETDATE(), @CancelledBy, @ReceiptId, 0, 'CR', 'Pro_V3M_FIN_CancelStudentReceipt', @SessionId);

            IF EXISTS (SELECT 1 FROM dbo.V3M_Fin_StudentBalance
                       WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1)
                UPDATE dbo.V3M_Fin_StudentBalance
                SET Balance = ISNULL(Balance, 0) - @ReceiptPaid
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1;
            ELSE
                INSERT INTO dbo.V3M_Fin_StudentBalance (GroupCode, BranchCode, StudentId, Balance, CreatedDate, CreatedBy, SessionId, IsValid)
                VALUES (@GroupCode, @BranchCode, @StudentId, -@ReceiptPaid, GETDATE(), @CancelledBy, @SessionId, 1);

            -- the payment stays in the student ledger (the reversal above brought the dues back)
            DECLARE @TransResult INT, @NegPaid DECIMAL(18,2) = -@ReceiptPaid,
                    @AdvanceNarration VARCHAR(250) = 'Receipt ' + @ReceiptNo + ' cancelled - amount kept as advance';
            EXEC dbo.V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @ReceiptNo, 'Advance',
                 @AdvanceNarration, @NegPaid, '', '', @ReceiptDate, @CancelledBy, @TransResult OUTPUT;
        END

        IF @SettleMode = 2
        BEGIN
            -- 2. refund: money goes back to the parent -> journal voucher of the receipt is not valid any more
            UPDATE jd
            SET jd.IsValid = 0, jd.UpdatedBy = @CancelledBy, jd.UpdatedDate = GETDATE()
            FROM dbo.V3M_Fin_DetJournalLedger jd
            INNER JOIN dbo.V3M_Fin_MstJournalLedger jm ON jm.JLSeedId = jd.JLID
            WHERE jm.GroupCode = @GroupCode AND jm.BranchCode = @BranchCode AND jm.TransType = 'REC'
              AND jm.BillNo = CAST(@ReceiptId AS VARCHAR(20)) AND jm.IsValid = 1;

            UPDATE dbo.V3M_Fin_MstJournalLedger
            SET IsValid = 0, IsModified = 1, UpdatedBy = @CancelledBy, UpdatedDate = GETDATE()
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND TransType = 'REC'
              AND BillNo = CAST(@ReceiptId AS VARCHAR(20)) AND IsValid = 1;

            UPDATE dbo.V3M_FIN_ReceiptRefundOtp SET IsUsed = 1, UsedDate = GETDATE() WHERE RefundOtpId = @RefundOtpId;
        END

        ----------------------------------------------------------------------
        -- Mark the receipt cancelled (activates existing, previously-unused columns)
        ----------------------------------------------------------------------
        UPDATE dbo.V3M_FIN_StudentReceiptMaster
        SET Valid = 0,
            CancelBy = @CancelledBy,
            CancelDate = GETDATE(),
            CancelType = @CancelType,
            CancelSettlement = NULLIF(@SettleMode, 0),
            Remark = ISNULL(Remark, '') + ' | Cancelled: ' + ISNULL(@CancelReason, '')
        WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode;

        UPDATE dbo.V3M_FIN_StudentReceiptDetail
        SET Valid = 0
        WHERE ReceiptId = @ReceiptId;

        ----------------------------------------------------------------------
        -- Real cancel (not edit): everything that was made from this money goes back by itself
        ----------------------------------------------------------------------
        IF @CancelType <> 2
        BEGIN
            DECLARE @AutoReason VARCHAR(120) = LEFT('Receipt ' + @ReceiptNo + ' cancelled', 120);

            -- 1. late fee invoice of these invoices is deleted, the next fee collection makes it again
            --    (stays when another valid receipt paid it)
            EXEC dbo.V3M_FIN_UspRemoveLateFeeInvoices @GroupCode, @BranchCode, @SessionId, @StudentId, @InvoiceIds, 1, @CancelledBy, @AutoReason;

            -- 2. the advance is short (balance above zero): dues that were cleared from it open again, oldest first, one voucher each
            DECLARE @AllowedBalance DECIMAL(18,2) = CASE WHEN @OldBalance > 0 THEN @OldBalance ELSE 0 END,
                    @AdjTransId BIGINT, @AdjInvoiceId VARCHAR(20), @AdjKey VARCHAR(50), @AdjVoucher VARCHAR(30);

            WHILE ISNULL((SELECT SUM(Balance) FROM dbo.V3M_Fin_StudentBalance
                          WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1), 0) > @AllowedBalance
            BEGIN
                SET @AdjTransId = NULL;
                SELECT TOP 1 @AdjTransId = TransId, @AdjInvoiceId = CAST(InvoiceId AS VARCHAR(20))
                FROM dbo.V3M_FIN_FnReversibleAdjustments(@GroupCode, @BranchCode, @SessionId, @StudentId, @FromTransId)
                ORDER BY TransId;
                IF @AdjTransId IS NULL
                    THROW 50029, 'Amount of this receipt became student advance and is already used, so this receipt cannot be cancelled.', 1;

                SET @AdjKey = CONCAT('RC-', @ReceiptId, '-', @AdjTransId);
                EXEC dbo.V3M_FIN_UspPostAdvanceTransaction @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionId = @SessionId,
                     @TransType = 'REVERSAL', @StudentId = @StudentId, @SourceLedgerId = @AdjTransId, @Reason = @AutoReason,
                     @RequestKey = @AdjKey, @CreatedBy = @CancelledBy, @VoucherNo = @AdjVoucher OUTPUT;

                EXEC dbo.V3M_FIN_UspRemoveLateFeeInvoices @GroupCode, @BranchCode, @SessionId, @StudentId, @AdjInvoiceId, 1, @CancelledBy, @AutoReason;
            END

            -- 3. cancelled invoices of this receipt are reopened, so they are due again (nothing received from this receipt).
            --    Not when V3M_FIN_FnCanReopenInvoice says no, e.g. a new invoice of the same period exists. Newest first.
            DECLARE @ReopenId BIGINT;
            WHILE 1 = 1
            BEGIN
                SET @ReopenId = NULL;
                SELECT TOP 1 @ReopenId = c.InvoiceId
                FROM @Cancelled c CROSS APPLY dbo.V3M_FIN_FnCanReopenInvoice(c.InvoiceId) x
                ORDER BY c.InvoiceId DESC;
                IF @ReopenId IS NULL BREAK;

                EXEC dbo.V3M_FIN_UspReopenStudentChallan @GroupCode, @BranchCode, @ReopenId, @CancelledBy, @AutoReason;
                DELETE FROM @Cancelled WHERE InvoiceId = @ReopenId;
            END
        END

        ----------------------------------------------------------------------
        -- Header-level audit trail
        ----------------------------------------------------------------------
        IF OBJECT_ID('dbo.Usp_SaveTransactionLog', 'P') IS NOT NULL AND TYPE_ID('dbo.ColumnChangeType') IS NOT NULL
        BEGIN
            DECLARE @AuditChanges dbo.ColumnChangeType;
            INSERT INTO @AuditChanges (ColumnName, OldValue, NewValue)
            VALUES
                ('Valid', '1', '0'),
                ('CancelType', NULL, CAST(@CancelType AS NVARCHAR(10))),
                ('CancelReason', NULL, @CancelReason),
                ('Settlement', NULL, CASE @SettleMode WHEN 1 THEN 'Advance ' WHEN 2 THEN 'Refund ' END + CAST(@ReceiptPaid AS NVARCHAR(20)));

            DECLARE @OpType VARCHAR(20) = CASE WHEN @CancelType = 2 THEN 'EDIT-CANCEL' ELSE 'CANCEL' END;
            EXEC dbo.Usp_SaveTransactionLog
                @ReferenceKey  = 'V3M_FIN_StudentReceiptMaster',
                @ReferenceId   = @ReceiptNo,
                @TableName     = 'V3M_FIN_StudentReceiptMaster',
                @OperationType = @OpType,
                @TransBy       = @CancelledBy,
                @IP            = NULL,
                @Changes       = @AuditChanges;
        END

        COMMIT TRANSACTION;
        SET @Result = 1;
        RETURN 0;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        INSERT INTO dbo.Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
        VALUES ('Finance', 'FeeCollection', 'V3M_FIN_CancelStudentReceipt', ERROR_MESSAGE() + ' Line:' + CAST(ERROR_LINE() AS VARCHAR(10)), GETDATE());

        SET @Result = 0;
        THROW;
    END CATCH
END
GO
