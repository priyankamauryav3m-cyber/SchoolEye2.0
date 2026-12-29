/* =====================================================================
   11_FeeMgt_Report_Test_Data.sql
   DEV/TEST ONLY. Run on an EMPTY transaction set (after 07_Reset).
   Posts a full fee lifecycle for ONE student (S1804260001) through the
   real posting procedures, so every ledger stays consistent:
     challan create, receipt (auto allocation), excess -> advance,
     advance adjustment, challan amendment, challan cancellation,
     receipt edit (amount down / amount up with heads), receipt cancel,
     late-fee challan.
   Dates run April - December 2026 so the date-range report can be
   checked quarter by quarter (Q1 Apr-Jun, Q2 Jul-Sep, Q3 Oct-Dec).
   Every step stops the script if the procedure refuses it.
   ===================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @G INT = 18, @B INT = 4, @S VARCHAR(9) = '2026-2027', @Std VARCHAR(20) = 'S1804260001',
        @Maker VARCHAR(50) = 'clerk', @Checker VARCHAR(50) = 'accounts';
DECLARE @rc INT, @msg NVARCHAR(1000), @fe BIGINT, @id BIGINT, @no VARCHAR(30), @adv DECIMAL(12,2), @rev INT, @lines NVARCHAR(MAX);
DECLARE @C1 BIGINT, @C2 BIGINT, @C3 BIGINT, @C4 BIGINT, @C5 BIGINT, @C6 BIGINT,
        @R1 BIGINT, @R2 BIGINT, @R3 BIGINT, @R4 BIGINT, @R5 BIGINT, @R6 BIGINT;

IF EXISTS (SELECT 1 FROM dbo.FEE_FinancialEvent WHERE GroupCode = @G AND BranchCode = @B AND StudentNo = @Std)
    THROW 59000, N'Student already has transactions. Run 07_FeeMgt_Reset_Transactions.sql first.', 1;

/* ============================ Q1 : Apr - Jun ============================ */
-- 1) 05-Apr  Challan C1: Head 55 Apr/May/Jun 3000 each, Head 43 5000, Head 44 1200  = 15,200
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_CreateChallan @GroupCode=@G, @BranchCode=@B, @SessionFor=@S, @StudentNo=@Std, @ChallanType='REGULAR',
     @ChallanDate='2026-04-05', @DueDate='2026-04-15',
     @LinesJson=N'[{"headId":55,"monthNoFor":4,"amount":3000},{"headId":55,"monthNoFor":5,"amount":3000},{"headId":55,"monthNoFor":6,"amount":3000},
                  {"headId":43,"monthNoFor":4,"amount":5000},{"headId":44,"monthNoFor":4,"amount":1200}]',
     @Remarks=N'Q1 fees', @IdempotencyKey='T11-C1', @MakerId=@Maker,
     @ChallanId=@C1 OUTPUT, @ChallanNo=@no OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59001, @msg, 1; PRINT CONCAT('1  C1 ', @no, ' : ', @msg);

-- 2) 10-Apr  Receipt R1 CASH 10,000 (auto allocation, oldest first)
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_CreateReceipt @GroupCode=@G, @BranchCode=@B, @SessionFor=@S, @StudentNo=@Std, @Channel='COUNTER', @PaymentMode='CASH',
     @ReceiptDate='2026-04-10', @Amount=10000, @AutoAllocate=1, @Remark=N'Part payment Q1', @IdempotencyKey='T11-R1', @MakerId=@Maker,
     @ReceiptId=@R1 OUTPUT, @ReceiptNo=@no OUTPUT, @AdvanceCreated=@adv OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59002, @msg, 1; PRINT CONCAT('2  R1 ', @no, ' adv ', @adv, ' : ', @msg);

-- 3) 20-May  Receipt R2 UPI 7,000 -> clears C1 (5,200) and 1,800 becomes advance
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_CreateReceipt @GroupCode=@G, @BranchCode=@B, @SessionFor=@S, @StudentNo=@Std, @Channel='COUNTER', @PaymentMode='UPI',
     @InstrumentRef='UPI-T11-0520', @ReceiptDate='2026-05-20', @Amount=7000, @AutoAllocate=1, @Remark=N'Balance Q1 + excess', @IdempotencyKey='T11-R2', @MakerId=@Maker,
     @ReceiptId=@R2 OUTPUT, @ReceiptNo=@no OUTPUT, @AdvanceCreated=@adv OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59003, @msg, 1; PRINT CONCAT('3  R2 ', @no, ' adv ', @adv, ' : ', @msg);

-- 4) 15-Jun  Challan C2: Bus fee (51) Apr/May/Jun 1500 each = 4,500
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_CreateChallan @GroupCode=@G, @BranchCode=@B, @SessionFor=@S, @StudentNo=@Std, @ChallanType='REGULAR',
     @ChallanDate='2026-06-15', @DueDate='2026-06-25',
     @LinesJson=N'[{"headId":51,"monthNoFor":4,"amount":1500},{"headId":51,"monthNoFor":5,"amount":1500},{"headId":51,"monthNoFor":6,"amount":1500}]',
     @Remarks=N'Bus fee Q1', @IdempotencyKey='T11-C2', @MakerId=@Maker,
     @ChallanId=@C2 OUTPUT, @ChallanNo=@no OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59004, @msg, 1; PRINT CONCAT('4  C2 ', @no, ' : ', @msg);

-- 5) 20-Jun  Advance adjustment: 1,800 advance applied to C2
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_AdjustAdvance @GroupCode=@G, @BranchCode=@B, @SessionFor=@S, @StudentNo=@Std, @ChallanId=@C2, @Amount=1800,
     @ReasonCode='ADVANCE_APPLIED', @Remarks=N'Advance to bus fee', @TransDate='2026-06-20', @IdempotencyKey='T11-ADJ1', @MakerId=@Maker, @CheckerId=@Checker,
     @AdjustmentId=@id OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59005, @msg, 1; PRINT CONCAT('5  ADJ1 : ', @msg);
-- Q1 close: due 2,700 (bus), advance 0

/* ============================ Q2 : Jul - Sep ============================ */
-- 6) 05-Jul  Challan C3: Head 55 Jul/Aug/Sep 3000 each + Bus Jul/Aug/Sep 1500 each = 13,500
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_CreateChallan @GroupCode=@G, @BranchCode=@B, @SessionFor=@S, @StudentNo=@Std, @ChallanType='REGULAR',
     @ChallanDate='2026-07-05', @DueDate='2026-07-15',
     @LinesJson=N'[{"headId":55,"monthNoFor":7,"amount":3000},{"headId":55,"monthNoFor":8,"amount":3000},{"headId":55,"monthNoFor":9,"amount":3000},
                  {"headId":51,"monthNoFor":7,"amount":1500},{"headId":51,"monthNoFor":8,"amount":1500},{"headId":51,"monthNoFor":9,"amount":1500}]',
     @Remarks=N'Q2 fees', @IdempotencyKey='T11-C3', @MakerId=@Maker,
     @ChallanId=@C3 OUTPUT, @ChallanNo=@no OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59006, @msg, 1; PRINT CONCAT('6  C3 ', @no, ' : ', @msg);

-- 7) 10-Jul  Receipt R3 CASH 12,000 -> C2 old due 2,700 + C3 9,300
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_CreateReceipt @GroupCode=@G, @BranchCode=@B, @SessionFor=@S, @StudentNo=@Std, @Channel='COUNTER', @PaymentMode='CASH',
     @ReceiptDate='2026-07-10', @Amount=12000, @AutoAllocate=1, @Remark=N'Q1 balance + Q2', @IdempotencyKey='T11-R3', @MakerId=@Maker,
     @ReceiptId=@R3 OUTPUT, @ReceiptNo=@no OUTPUT, @AdvanceCreated=@adv OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59007, @msg, 1; PRINT CONCAT('7  R3 ', @no, ' adv ', @adv, ' : ', @msg);

-- 8) 25-Jul  Amend C3: transport stopped from September -> Bus Sep 1500 -> 0
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_AmendChallan @ChallanId=@C3, @LinesJson=N'[{"headId":51,"monthNoFor":9,"newAmount":0}]', @ReasonCode='TRANSPORT_STOPPED',
     @Remarks=N'Bus stopped from Sep', @TransDate='2026-07-25', @IdempotencyKey='T11-AMD1', @MakerId=@Maker, @CheckerId=@Checker,
     @AmendmentId=@id OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59008, @msg, 1; PRINT CONCAT('8  AMD C3 : ', @msg);

-- 9) 05-Aug  Challan C4 (MISC): Skating fee 2298 = 2,000   -> 10) cancelled 10-Aug (wrong head)
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_CreateChallan @GroupCode=@G, @BranchCode=@B, @SessionFor=@S, @StudentNo=@Std, @ChallanType='MISC',
     @ChallanDate='2026-08-05', @DueDate='2026-08-15', @LinesJson=N'[{"headId":2298,"monthNoFor":8,"amount":2000}]',
     @Remarks=N'Skating fee', @IdempotencyKey='T11-C4', @MakerId=@Maker,
     @ChallanId=@C4 OUTPUT, @ChallanNo=@no OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59009, @msg, 1; PRINT CONCAT('9  C4 ', @no, ' : ', @msg);

SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_CancelChallan @ChallanId=@C4, @ReasonCode='WRONG_HEAD', @Remarks=N'Student not in skating', @TransDate='2026-08-10',
     @IdempotencyKey='T11-CAN-C4', @MakerId=@Maker, @CheckerId=@Checker,
     @CancellationId=@id OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59010, @msg, 1; PRINT CONCAT('10 CANCEL C4 : ', @msg);

-- 11) 20-Aug  Receipt R4 NEFT 5,000 -> Bus Jul/Aug 2,700, 2,300 advance
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_CreateReceipt @GroupCode=@G, @BranchCode=@B, @SessionFor=@S, @StudentNo=@Std, @Channel='BANK', @PaymentMode='NEFT',
     @InstrumentRef='NEFT-T11-0820', @ReceiptDate='2026-08-20', @Amount=5000, @AutoAllocate=1, @Remark=N'Bus balance', @IdempotencyKey='T11-R4', @MakerId=@Maker,
     @ReceiptId=@R4 OUTPUT, @ReceiptNo=@no OUTPUT, @AdvanceCreated=@adv OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59011, @msg, 1; PRINT CONCAT('11 R4 ', @no, ' adv ', @adv, ' : ', @msg);

-- 12) 02-Sep  Edit receipt R4: amount 5,000 -> 4,000 (bank credited 4,000). Advance 2,300 -> 1,300
SELECT @rev = RevisionNo FROM dbo.FEE_Receipt WHERE ReceiptId = @R4;
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_EditReceipt @ReceiptId=@R4, @NewAmount=4000, @LinesJson=NULL, @ExpectedRevisionNo=@rev, @EvidenceRef=N'Bank statement 02-Sep',
     @ReasonCode='WRONG_AMOUNT', @Remarks=N'Bank credit was 4000', @TransDate='2026-09-02', @IdempotencyKey='T11-EDIT-R4', @MakerId=@Maker, @CheckerId=@Checker,
     @RevisionId=@id OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59012, @msg, 1; PRINT CONCAT('12 EDIT R4 : ', @msg);

-- 13) 15-Sep  Receipt R5 CASH 3,000 entered twice by mistake -> cancelled 16-Sep
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_CreateReceipt @GroupCode=@G, @BranchCode=@B, @SessionFor=@S, @StudentNo=@Std, @Channel='COUNTER', @PaymentMode='CASH',
     @ReceiptDate='2026-09-15', @Amount=3000, @AutoAllocate=1, @Remark=N'Duplicate entry', @IdempotencyKey='T11-R5', @MakerId=@Maker,
     @ReceiptId=@R5 OUTPUT, @ReceiptNo=@no OUTPUT, @AdvanceCreated=@adv OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59013, @msg, 1; PRINT CONCAT('13 R5 ', @no, ' adv ', @adv, ' : ', @msg);

SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_CancelReceipt @ReceiptId=@R5, @EvidenceRef=N'Cash returned, voucher 16-Sep', @ReasonCode='DUPLICATE', @Remarks=N'Duplicate receipt',
     @TransDate='2026-09-16', @IdempotencyKey='T11-CAN-R5', @MakerId=@Maker, @CheckerId=@Checker,
     @RevisionId=@id OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59014, @msg, 1; PRINT CONCAT('14 CANCEL R5 : ', @msg);
-- Q2 close: due 0, advance 1,300

/* ============================ Q3 : Oct - Dec ============================ */
-- 15) 05-Oct  Challan C5: Head 55 Oct/Nov/Dec 3000 each + Head 52 1500 = 10,500
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_CreateChallan @GroupCode=@G, @BranchCode=@B, @SessionFor=@S, @StudentNo=@Std, @ChallanType='REGULAR',
     @ChallanDate='2026-10-05', @DueDate='2026-10-15',
     @LinesJson=N'[{"headId":55,"monthNoFor":10,"amount":3000},{"headId":55,"monthNoFor":11,"amount":3000},{"headId":55,"monthNoFor":12,"amount":3000},
                  {"headId":52,"monthNoFor":10,"amount":1500}]',
     @Remarks=N'Q3 fees', @IdempotencyKey='T11-C5', @MakerId=@Maker,
     @ChallanId=@C5 OUTPUT, @ChallanNo=@no OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59015, @msg, 1; PRINT CONCAT('15 C5 ', @no, ' : ', @msg);

-- 16) 08-Oct  Advance adjustment: 1,300 to C5
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_AdjustAdvance @GroupCode=@G, @BranchCode=@B, @SessionFor=@S, @StudentNo=@Std, @ChallanId=@C5, @Amount=1300,
     @ReasonCode='ADVANCE_APPLIED', @Remarks=N'Advance to Q3', @TransDate='2026-10-08', @IdempotencyKey='T11-ADJ2', @MakerId=@Maker, @CheckerId=@Checker,
     @AdjustmentId=@id OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59016, @msg, 1; PRINT CONCAT('16 ADJ2 : ', @msg);

-- 17) 20-Oct  Receipt R6 CHEQUE 6,000
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_CreateReceipt @GroupCode=@G, @BranchCode=@B, @SessionFor=@S, @StudentNo=@Std, @Channel='COUNTER', @PaymentMode='CHEQUE',
     @InstrumentRef='CHQ-445566', @ReceiptDate='2026-10-20', @Amount=6000, @AutoAllocate=1, @Remark=N'Q3 part', @IdempotencyKey='T11-R6', @MakerId=@Maker,
     @ReceiptId=@R6 OUTPUT, @ReceiptNo=@no OUTPUT, @AdvanceCreated=@adv OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59017, @msg, 1; PRINT CONCAT('17 R6 ', @no, ' adv ', @adv, ' : ', @msg);

-- 18) 12-Nov  Edit receipt R6 (fee heads + amount): 6,000 -> 7,500; the extra 1,500 pays Head 52 (exam fee) in full
SELECT @rev = RevisionNo FROM dbo.FEE_Receipt WHERE ReceiptId = @R6;
SELECT @lines = (
    SELECT o.ChallanLineId AS challanLineId, p.Paid AS oldAmount,
           CASE WHEN o.HeadId = 52 THEN o.Demand - ISNULL(adv.Paid, 0) ELSE p.Paid END AS newAmount
    FROM dbo.vw_FEE_ChallanLineOutstanding o
    CROSS APPLY (SELECT ISNULL(SUM(a.ActiveAmount), 0) AS Paid FROM dbo.vw_FEE_AllocationActive a
                 WHERE a.ChallanLineId = o.ChallanLineId AND (a.ReceiptId = @R6 OR a.LotSourceReceiptId = @R6)) p
    OUTER APPLY (SELECT ISNULL(SUM(a.ActiveAmount), 0) AS Paid FROM dbo.vw_FEE_AllocationActive a
                 WHERE a.ChallanLineId = o.ChallanLineId AND ISNULL(a.ReceiptId, 0) <> @R6 AND ISNULL(a.LotSourceReceiptId, 0) <> @R6) adv
    WHERE o.ChallanId = @C5 AND (p.Paid > 0 OR o.HeadId = 52)
    FOR JSON PATH);
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_EditReceipt @ReceiptId=@R6, @NewAmount=7500, @LinesJson=@lines, @ExpectedRevisionNo=@rev, @EvidenceRef=N'Cheque re-issued 7500',
     @ReasonCode='WRONG_AMOUNT', @Remarks=N'Parent paid exam fee also', @TransDate='2026-11-12', @IdempotencyKey='T11-EDIT-R6', @MakerId=@Maker, @CheckerId=@Checker,
     @RevisionId=@id OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59018, @msg, 1; PRINT CONCAT('18 EDIT R6 : ', @msg);

-- 19) 10-Dec  Late-fee challan C6: Head 9001 Dec = 200 (linked to C5)
SELECT @fe = NULL, @id = NULL, @no = NULL, @adv = NULL, @rc = NULL, @msg = NULL;  -- OUTPUT params are also read as input
EXEC dbo.Usp_FEE_CreateChallan @GroupCode=@G, @BranchCode=@B, @SessionFor=@S, @StudentNo=@Std, @ChallanType='LATE_FEE',
     @ChallanDate='2026-12-10', @DueDate='2026-12-20', @RelatedChallanId=@C5, @LinesJson=N'[{"headId":9001,"monthNoFor":12,"amount":200}]',
     @Remarks=N'Late fee on Q3', @IdempotencyKey='T11-C6', @MakerId=@Maker,
     @ChallanId=@C6 OUTPUT, @ChallanNo=@no OUTPUT, @FinancialEventId=@fe OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
IF @rc <> 0 THROW 59019, @msg, 1; PRINT CONCAT('19 C6 ', @no, ' : ', @msg);

-- Final position
SELECT StudentNo, ReceivableBalance, AdvanceBalance FROM dbo.FEE_StudentBalance WHERE GroupCode = @G AND BranchCode = @B AND SessionFor = @S AND StudentNo = @Std;
