/*
    V3M_FIN_UspAdjustWaiveOffAmount - Fee Phase 1
    Problem : same as V3M_FIN_UspAdjustAdvanceAmount; also TotalWaiveOff is NULL on generated invoices, so the
              waive off never reached the invoice total and the student balance did not go down.
    Change  : student lock, only open dues of this student, entered amount respected, NULL handled, error is raised.
    Callers : StudentFeeService.AdjustWaiveOffAmount. Parameters unchanged.
    Rollback: FeePhase1_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER proc [dbo].[V3M_FIN_UspAdjustWaiveOffAmount] @GroupCode varchar(10), @BranchCode varchar(10), @SessionId bigint, 
@StudentId bigint,@CreatedBy varchar(50),@AdvAmount decimal(18,2),@en_DetInvoiceId varchar(max), @AdvBalance decimal(18,2) output 
as 
declare @BalanceAmount decimal(18,2)=0 
declare @ChallanBalanceAmount decimal(18,2)=0 
declare @WaiveOffAmount decimal(18,2)=0 
begin 
	begin try 
	begin tran 
        -- one fee change per student at a time (released with the transaction)
        DECLARE @FeeLock INT, @FeeLockName NVARCHAR(255) = CONCAT(N'FEE|', @GroupCode, N'|', @BranchCode, N'|', @StudentId);
        EXEC @FeeLock = sp_getapplock @Resource = @FeeLockName, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
        IF @FeeLock < 0
            THROW 50024, 'Another fee entry is being saved for this student. Please try again.', 1;

	select @BalanceAmount = -(WaiveOffAmount+AdjustedAmount),@WaiveOffAmount=-(WaiveOffAmount+AdjustedAmount) from V3M_Fin_StudentWaiveOff 
	where GroupCode = @GroupCode and BranchCode = @BranchCode and SessionId=@SessionId and StudentId = @StudentId 

	-- use only what the user asked for; the rest stays as waive off balance
	declare @WaiveOffNow decimal(18,2)=isnull(@BalanceAmount,0)
	if(@AdvAmount > 0 and @AdvAmount < @BalanceAmount) select @BalanceAmount = @AdvAmount, @WaiveOffAmount = @AdvAmount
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

			declare FeeCurr1 cursor local for 
				select DetInvoiceId,InvoiceId,FeeHeadId,MonthNo,(Amount-(Concession+ReceivedAmt+isnull(WaiveOff,0))),Concession,ReceivedAmt 
				from V3M_FIN_DetInvoice where DetInvoiceId in (select [Data] from [dbo].[SplitString](@en_DetInvoiceId,','))
				-- only open dues of this student
				and InvoiceId in (select InvoiceId from V3M_FIN_MstInvoice where GroupCode=@GroupCode and BranchCode=@BranchCode
					and SessionId=@SessionId and StudentId=@StudentId and Ch_Status>0)
				and (Amount-(Concession+ReceivedAmt+isnull(WaiveOff,0))) > 0 
			open FeeCurr1 
			fetch next from FeeCurr1 into @e_DetInvoiceId, @e_InvoiceId, @e_FeeHeadId, @e_MonthNo, @e_FeeHeadDueAmount,@e_Concession,@e_ReceivedAmt 
			while @@FETCH_STATUS = 0 and @BalanceAmount > 0 
			begin 
				if @BalanceAmount < @e_FeeHeadDueAmount 
				begin 
					update V3M_FIN_DetInvoice set WaiveOff=isnull(WaiveOff,0)+(@BalanceAmount), ReceivedDate = GETDATE(),Status = 2 where DetInvoiceId = @e_DetInvoiceId 
					update V3M_FIN_MstInvoice set TotalWaiveOff = isnull(TotalWaiveOff,0)+(@BalanceAmount) where GroupCode = @GroupCode and BranchCode = @BranchCode and InvoiceId = @e_InvoiceId 
					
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
					update V3M_FIN_DetInvoice set WaiveOff=isnull(WaiveOff,0)+@e_FeeHeadDueAmount, ReceivedDate = GETDATE(), status = 3 where DetInvoiceId = @e_DetInvoiceId 
					update V3M_FIN_MstInvoice set TotalWaiveOff = isnull(TotalWaiveOff,0)+@e_FeeHeadDueAmount where GroupCode = @GroupCode and BranchCode = @BranchCode and InvoiceId = @e_InvoiceId 
					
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
				select @ChallanBalanceAmount = sum(Amount)- (sum(Concession)+sum(ReceivedAmt)+sum(isnull(WaiveOff,0))) from V3M_FIN_DetInvoice where InvoiceId = @e_InvoiceId 
				if(@ChallanBalanceAmount<=0) 
				update V3M_FIN_MstInvoice set Ch_Status = 3 where GroupCode = @GroupCode and BranchCode = @BranchCode and InvoiceId = @e_InvoiceId 
				else 
				update V3M_FIN_MstInvoice set Ch_Status = 2 where GroupCode = @GroupCode and BranchCode = @BranchCode and InvoiceId = @e_InvoiceId 
				--print 'After = @ChallanBalanceAmount : '+cast(@ChallanBalanceAmount as varchar) 

			fetch next from FeeCurr1 into @e_DetInvoiceId, @e_InvoiceId, @e_FeeHeadId, @e_MonthNo, @e_FeeHeadDueAmount,@e_Concession,@e_ReceivedAmt 
			end 

			close FeeCurr1 
			deallocate FeeCurr1 

			if (@WaiveOffAmount-@BalanceAmount) <= 0
			begin
				;throw 50026, 'No open due found to adjust.', 1;
			end
			set @AdvBalance = @WaiveOffNow - (@WaiveOffAmount-@BalanceAmount)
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
	else
	begin
		;throw 50027, 'Student has no waive off to adjust.', 1;
	end
	commit tran 
	end try 
	begin catch 
		if xact_state()<>0 rollback tran
		print Error_message() 
		INSERT INTO Det_ExceptionDetails(ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate) 
		VALUES('Procedure','V3M_FIN_UspAdjustWaiveOffAmount','Adjust WaiveOff Amount',ERROR_MESSAGE(),GETDATE()) 
		SET @AdvBalance = 0 
		;throw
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
