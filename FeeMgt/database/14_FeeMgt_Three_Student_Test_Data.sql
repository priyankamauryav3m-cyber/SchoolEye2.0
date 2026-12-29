/* =====================================================================
   14_FeeMgt_Three_Student_Test_Data.sql
   DEV/TEST ONLY. Purane students (S1804260001, S1804260002) ko chhedta NAHI hai.
   3 naye students jodta hai aur har ek par poora fee lifecycle chalata hai:
     S1804260003 Aman   : challan edit, paid challan cancel -> advance, naya challan + adjustment,
                          receipt + excess advance, receipt edit (head remove / naya head add), receipt cancel
     S1804260004 Sonali : part payment, paid challan ka amount kam, replacement challan, adjustment reversal,
                          cheque clear, receipt amount down / up, mode change, gateway settlement, late fee
     S1804260005 Suraj  : unpaid cancel, receipt cancel + challan reopen, cheque bounce, duplicate receipt cancel,
                          advance transfer, refund, reallocation, galat student ki receipt, challan reopen
   Sab kuch asli posting procedures se hota hai. Har step ke baad Due / Advance ko expected se milaya jata hai;
   farak aaya ya procedure ne mana kiya to POORI script rollback hoti hai.
   Pehle 05 aur 06 ka latest version chala hona chahiye (receipt edit mein naya head / fee remove usi se aata hai).
   Chalane ka tareeka: SSMS mein FeeMgt database select karke F5  (sqlcmd mein -I zaroori hai).
   ===================================================================== */
SET NOCOUNT ON; SET XACT_ABORT ON; SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO
DROP TABLE IF EXISTS #Log;
CREATE TABLE #Log (Seq INT IDENTITY(1,1), StudentNo VARCHAR(20), TransDate DATE, Step NVARCHAR(200), Due DECIMAL(12,2), Advance DECIMAL(12,2), Message NVARCHAR(1000));
DROP PROCEDURE IF EXISTS #Chk, #Challan, #Amend, #CancelCh, #Receipt, #EditR, #CancelR, #Revise, #Adjust;
GO
-- result code + balance check, har step ke baad
CREATE PROCEDURE #Chk @Std VARCHAR(20), @Date DATE, @Step NVARCHAR(200), @rc INT, @msg NVARCHAR(1000), @Due DECIMAL(12,2), @Adv DECIMAL(12,2) AS
BEGIN
    DECLARE @e NVARCHAR(2000), @d DECIMAL(12,2) = 0, @a DECIMAL(12,2) = 0;
    IF ISNULL(@rc, 9) <> 0 BEGIN SET @e = CONCAT(@Std, N' | ', @Step, N' REFUSED: ', @msg); THROW 59100, @e, 1; END;
    SELECT @d = ReceivableBalance, @a = AdvanceBalance FROM dbo.FEE_StudentBalance WHERE GroupCode = 18 AND BranchCode = 4 AND SessionFor = '2026-2027' AND StudentNo = @Std;
    IF @d <> @Due OR @a <> @Adv
    BEGIN SET @e = CONCAT(@Std, N' | ', @Step, N': expected due ', @Due, N' / advance ', @Adv, N', got ', @d, N' / ', @a); THROW 59101, @e, 1; END;
    INSERT #Log (StudentNo, TransDate, Step, Due, Advance, Message) VALUES (@Std, @Date, @Step, @d, @a, @msg);
END;
GO
CREATE PROCEDURE #Challan @Key VARCHAR(60), @Std VARCHAR(20), @Date DATE, @Step NVARCHAR(200), @Lines NVARCHAR(MAX), @Due DECIMAL(12,2), @Adv DECIMAL(12,2),
    @Type VARCHAR(10) = 'REGULAR', @Replaces BIGINT = NULL, @Related BIGINT = NULL, @Id BIGINT = NULL OUTPUT AS
BEGIN
    DECLARE @rc INT, @msg NVARCHAR(1000), @dd DATE = DATEADD(DAY, 10, @Date); SET @Id = NULL;
    EXEC dbo.Usp_FEE_CreateChallan @GroupCode=18, @BranchCode=4, @SessionFor='2026-2027', @StudentNo=@Std, @ChallanType=@Type, @ChallanDate=@Date, @DueDate=@dd,
         @ReplacesChallanId=@Replaces, @RelatedChallanId=@Related, @LinesJson=@Lines, @Remarks=@Step, @IdempotencyKey=@Key, @MakerId='clerk',
         @ChallanId=@Id OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
    EXEC #Chk @Std, @Date, @Step, @rc, @msg, @Due, @Adv;
END;
GO
CREATE PROCEDURE #Amend @Key VARCHAR(60), @Std VARCHAR(20), @Date DATE, @Step NVARCHAR(200), @Id BIGINT, @Lines NVARCHAR(MAX), @Due DECIMAL(12,2), @Adv DECIMAL(12,2) AS
BEGIN
    DECLARE @rc INT, @msg NVARCHAR(1000);
    EXEC dbo.Usp_FEE_AmendChallan @ChallanId=@Id, @LinesJson=@Lines, @ReasonCode='FEE_CORRECTION', @Remarks=@Step, @TransDate=@Date, @IdempotencyKey=@Key,
         @MakerId='clerk', @CheckerId='accounts', @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
    EXEC #Chk @Std, @Date, @Step, @rc, @msg, @Due, @Adv;
END;
GO
CREATE PROCEDURE #CancelCh @Key VARCHAR(60), @Std VARCHAR(20), @Date DATE, @Step NVARCHAR(200), @Id BIGINT, @Due DECIMAL(12,2), @Adv DECIMAL(12,2) AS
BEGIN
    DECLARE @rc INT, @msg NVARCHAR(1000);
    EXEC dbo.Usp_FEE_CancelChallan @ChallanId=@Id, @ReasonCode='WRONG_CHALLAN', @Remarks=@Step, @TransDate=@Date, @IdempotencyKey=@Key,
         @MakerId='clerk', @CheckerId='accounts', @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
    EXEC #Chk @Std, @Date, @Step, @rc, @msg, @Due, @Adv;
END;
GO
CREATE PROCEDURE #Receipt @Key VARCHAR(60), @Std VARCHAR(20), @Date DATE, @Step NVARCHAR(200), @Mode VARCHAR(10), @Amount DECIMAL(12,2), @Due DECIMAL(12,2), @Adv DECIMAL(12,2),
    @Id BIGINT = NULL OUTPUT AS
BEGIN
    DECLARE @rc INT, @msg NVARCHAR(1000), @ref VARCHAR(100) = CASE WHEN @Mode <> 'CASH' THEN CONCAT(@Mode, '-', @Key) END,
            @chn VARCHAR(10) = CASE WHEN @Mode = 'GATEWAY' THEN 'GATEWAY' WHEN @Mode = 'NEFT' THEN 'BANK' ELSE 'COUNTER' END,
            @btx VARCHAR(100) = CASE WHEN @Mode = 'GATEWAY' THEN CONCAT('PG-', @Key) END, @pg VARCHAR(30) = CASE WHEN @Mode = 'GATEWAY' THEN 'PAYTM' END;
    SET @Id = NULL;
    EXEC dbo.Usp_FEE_CreateReceipt @GroupCode=18, @BranchCode=4, @SessionFor='2026-2027', @StudentNo=@Std, @Channel=@chn, @PaymentMode=@Mode, @InstrumentRef=@ref,
         @BankTransId=@btx, @PaymentGateway=@pg, @ReceiptDate=@Date, @Amount=@Amount, @AutoAllocate=1, @Remark=@Step, @IdempotencyKey=@Key, @MakerId='clerk',
         @ReceiptId=@Id OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
    EXEC #Chk @Std, @Date, @Step, @rc, @msg, @Due, @Adv;
END;
GO
-- @Changes: [{"c":challanId,"h":head,"m":month,"new":amount,"drop":true}] ; "c" na ho to head naye challan par lagta hai
CREATE PROCEDURE #EditR @Key VARCHAR(60), @Std VARCHAR(20), @Date DATE, @Step NVARCHAR(200), @Id BIGINT, @NewAmount DECIMAL(12,2), @Changes NVARCHAR(MAX),
    @Due DECIMAL(12,2), @Adv DECIMAL(12,2) AS
BEGIN
    DECLARE @rc INT, @msg NVARCHAR(1000), @rev INT, @lines NVARCHAR(MAX);
    SELECT @rev = RevisionNo FROM dbo.FEE_Receipt WHERE ReceiptId = @Id;
    SET @lines = (SELECT cl.ChallanLineId AS challanLineId,
                         CASE WHEN j.c IS NOT NULL THEN (SELECT ISNULL(SUM(a.ActiveAmount), 0) FROM dbo.vw_FEE_AllocationActive a
                              WHERE a.ChallanLineId = cl.ChallanLineId AND (a.ReceiptId = @Id OR a.LotSourceReceiptId = @Id)) END AS oldAmount,
                         j.[new] AS newAmount, j.[drop] AS removeDemand,
                         CASE WHEN j.c IS NULL THEN j.h END AS headId, CASE WHEN j.c IS NULL THEN j.m END AS monthNoFor
                  FROM OPENJSON(@Changes) WITH (c BIGINT, h INT, m INT, [new] DECIMAL(12,2), [drop] BIT) j
                  LEFT JOIN dbo.FEE_ChallanLine cl ON cl.ChallanId = j.c AND cl.HeadId = j.h AND cl.MonthNoFor = j.m
                  FOR JSON PATH);
    EXEC dbo.Usp_FEE_EditReceipt @ReceiptId=@Id, @NewAmount=@NewAmount, @LinesJson=@lines, @ExpectedRevisionNo=@rev, @EvidenceRef=N'Cash / bank proof', @ReasonCode='WRONG_ENTRY',
         @Remarks=@Step, @TransDate=@Date, @IdempotencyKey=@Key, @MakerId='clerk', @CheckerId='accounts', @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
    EXEC #Chk @Std, @Date, @Step, @rc, @msg, @Due, @Adv;
END;
GO
CREATE PROCEDURE #CancelR @Key VARCHAR(60), @Std VARCHAR(20), @Date DATE, @Step NVARCHAR(200), @Id BIGINT, @Due DECIMAL(12,2), @Adv DECIMAL(12,2), @Reopen NVARCHAR(MAX) = NULL AS
BEGIN
    DECLARE @rc INT, @msg NVARCHAR(1000);
    EXEC dbo.Usp_FEE_CancelReceipt @ReceiptId=@Id, @EvidenceRef=N'Return voucher', @ReasonCode='WRONG_ENTRY', @Remarks=@Step, @TransDate=@Date, @ReopenChallanIds=@Reopen,
         @IdempotencyKey=@Key, @MakerId='clerk', @CheckerId='accounts', @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
    EXEC #Chk @Std, @Date, @Step, @rc, @msg, @Due, @Adv;
END;
GO
CREATE PROCEDURE #Revise @Key VARCHAR(60), @Std VARCHAR(20), @Date DATE, @Step NVARCHAR(200), @Id BIGINT, @Type VARCHAR(14), @Value NVARCHAR(200), @Amount DECIMAL(12,2),
    @Due DECIMAL(12,2), @Adv DECIMAL(12,2) AS
BEGIN
    DECLARE @rc INT, @msg NVARCHAR(1000);
    EXEC dbo.Usp_FEE_ReviseReceipt @ReceiptId=@Id, @RevisionType=@Type, @NewValue=@Value, @Amount=@Amount, @EvidenceRef=N'Bank memo / cash count', @ReasonCode='WRONG_ENTRY',
         @Remarks=@Step, @TransDate=@Date, @IdempotencyKey=@Key, @MakerId='clerk', @CheckerId='accounts', @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
    EXEC #Chk @Std, @Date, @Step, @rc, @msg, @Due, @Adv;
END;
GO
CREATE PROCEDURE #Adjust @Key VARCHAR(60), @Std VARCHAR(20), @Date DATE, @Step NVARCHAR(200), @Ch BIGINT, @Amount DECIMAL(12,2), @Due DECIMAL(12,2), @Adv DECIMAL(12,2),
    @Id BIGINT = NULL OUTPUT AS
BEGIN
    DECLARE @rc INT, @msg NVARCHAR(1000); SET @Id = NULL;
    EXEC dbo.Usp_FEE_AdjustAdvance @GroupCode=18, @BranchCode=4, @SessionFor='2026-2027', @StudentNo=@Std, @ChallanId=@Ch, @Amount=@Amount, @Remarks=@Step, @TransDate=@Date,
         @IdempotencyKey=@Key, @MakerId='clerk', @CheckerId='accounts', @AdjustmentId=@Id OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
    EXEC #Chk @Std, @Date, @Step, @rc, @msg, @Due, @Adv;
END;
GO

/* ============================ MAIN ============================
   Har EXEC ke do number: is step ke baad Due aur Advance kitna hona chahiye. */
DECLARE @A VARCHAR(20) = 'S1804260003', @N VARCHAR(20) = 'S1804260004', @U VARCHAR(20) = 'S1804260005';
DECLARE @C1 BIGINT, @C2 BIGINT, @C3 BIGINT, @C4 BIGINT, @C5 BIGINT, @C6 BIGINT, @R1 BIGINT, @R2 BIGINT, @R3 BIGINT, @R4 BIGINT, @R5 BIGINT, @R6 BIGINT,
        @SonaliC4 BIGINT, @Adj BIGINT, @Rf BIGINT, @rc INT, @msg NVARCHAR(1000), @j NVARCHAR(MAX), @al BIGINT, @ln BIGINT, @today DATE = CAST(SYSDATETIME() AS DATE);

IF EXISTS (SELECT 1 FROM dbo.FEE_FinancialEvent WHERE GroupCode = 18 AND BranchCode = 4 AND StudentNo IN (@A, @N, @U))
    THROW 59000, N'Aman / Sonali / Suraj par entries pehle se hain. Script dobara nahi chalegi (duplicate na bane).', 1;
IF EXISTS (SELECT 1 FROM dbo.FEE_StudentDirectory d JOIN (VALUES (@A, N'Aman'), (@N, N'Sonali'), (@U, N'Suraj')) v(No, Nm) ON v.No = d.StudentNo AND v.Nm <> d.StudentName
           WHERE d.GroupCode = 18 AND d.BranchCode = 4 AND d.SessionFor = '2026-2027')
    THROW 59000, N'S1804260003-05 mein se koi number kisi aur student ka hai.', 1;

BEGIN TRANSACTION;
INSERT dbo.FEE_StudentDirectory (GroupCode, BranchCode, SessionFor, StudentNo, StudentName, ClassCode, Section, GuardianName, Mobile, UsesTransport, IsActive)
SELECT 18, 4, '2026-2027', v.No, v.Nm, v.Cls, 'A', CONCAT(N'Guardian of ', v.Nm), v.Mob, 1, 1
FROM (VALUES (@A, N'Aman', 'Class5', '9000000003'), (@N, N'Sonali', 'Class6', '9000000004'), (@U, N'Suraj', 'Class8', '9000000005')) v(No, Nm, Cls, Mob)
WHERE NOT EXISTS (SELECT 1 FROM dbo.FEE_StudentDirectory d WHERE d.GroupCode = 18 AND d.BranchCode = 4 AND d.SessionFor = '2026-2027' AND d.StudentNo = v.No);

/* ---------------- AMAN ---------------- */
EXEC #Challan  'T14-A01', @A, '2026-04-05', N'Challan 1 banaya', N'[{"headId":55,"monthNoFor":4,"amount":3000},{"headId":43,"monthNoFor":4,"amount":5000},{"headId":44,"monthNoFor":4,"amount":1200}]', 9200, 0, @Id=@C1 OUTPUT;
EXEC #Amend    'T14-A02', @A, '2026-04-08', N'Challan 1 edit: Head 44 kam, Head 42 add', @C1, N'[{"headId":44,"monthNoFor":4,"newAmount":1000},{"headId":42,"monthNoFor":4,"newAmount":500}]', 9500, 0;
EXEC #Receipt  'T14-A03', @A, '2026-04-10', N'Receipt 1 CASH 9500: challan 1 poora paid', 'CASH', 9500, 0, 0, @Id=@R1 OUTPUT;
EXEC #CancelCh 'T14-A04', @A, '2026-04-20', N'Paid challan 1 cancel: 9500 advance mein', @C1, 0, 9500;
EXEC #Challan  'T14-A05', @A, '2026-05-05', N'Challan 2 banaya (challan 1 ki jagah)', N'[{"headId":55,"monthNoFor":4,"amount":3000},{"headId":55,"monthNoFor":5,"amount":3000},{"headId":55,"monthNoFor":6,"amount":3000},{"headId":43,"monthNoFor":4,"amount":5000}]', 14000, 9500, @Replaces=@C1, @Id=@C2 OUTPUT;
EXEC #Adjust   'T14-A06', @A, '2026-05-06', N'Advance 9500 challan 2 mein adjust', @C2, 9500, 4500, 0;
EXEC #Receipt  'T14-A07', @A, '2026-05-10', N'Receipt 2 UPI 6000: 4500 due + 1500 advance', 'UPI', 6000, 0, 1500, @Id=@R2 OUTPUT;
EXEC #Challan  'T14-A08', @A, '2026-07-05', N'Challan 3 banaya (Q2)', N'[{"headId":55,"monthNoFor":7,"amount":3000},{"headId":55,"monthNoFor":8,"amount":3000},{"headId":55,"monthNoFor":9,"amount":3000},{"headId":51,"monthNoFor":7,"amount":1500}]', 10500, 1500, @Id=@C3 OUTPUT;
EXEC #Adjust   'T14-A09', @A, '2026-07-06', N'Advance 1500 challan 3 mein adjust', @C3, 1500, 9000, 0;
EXEC #Receipt  'T14-A10', @A, '2026-07-10', N'Receipt 3 CASH 9000: challan 3 baaki poora', 'CASH', 9000, 0, 0, @Id=@R3 OUTPUT;
SET @j = CONCAT(N'[{"c":', @C3, N',"h":51,"m":7,"new":0,"drop":true},{"h":2298,"m":7,"new":1000}]');
EXEC #EditR    'T14-A11', @A, '2026-07-20', N'Receipt 3 edit: Bus fee remove, Skating fee add, 500 advance', @R3, 9000, @j, 0, 500;
EXEC #Challan  'T14-A12', @A, '2026-10-05', N'Challan 4 banaya (Q3)', N'[{"headId":55,"monthNoFor":10,"amount":3000},{"headId":55,"monthNoFor":11,"amount":3000},{"headId":55,"monthNoFor":12,"amount":3000},{"headId":52,"monthNoFor":10,"amount":1500}]', 10500, 500, @Id=@C4 OUTPUT;
EXEC #Receipt  'T14-A13', @A, '2026-10-10', N'Receipt 4 CASH 4000 part payment', 'CASH', 4000, 6500, 500, @Id=@R4 OUTPUT;
EXEC #CancelR  'T14-A14', @A, '2026-10-12', N'Receipt 4 cancel: 4000 phir se due', @R4, 10500, 500;
EXEC #Receipt  'T14-A15', @A, '2026-10-15', N'Receipt 5 NEFT 10000', 'NEFT', 10000, 500, 500, @Id=@R5 OUTPUT;
EXEC #Adjust   'T14-A16', @A, '2026-10-16', N'Advance 500 challan 4 mein adjust', @C4, 500, 0, 0;
EXEC #Receipt  'T14-A17', @A, '2026-11-10', N'Receipt 6 CASH 2000 sirf advance', 'CASH', 2000, 0, 2000, @Id=@R6 OUTPUT;
EXEC #Revise   'T14-A18', @A, '2026-11-12', N'Receipt 6 amount 2000 -> 2500', @R6, 'AMOUNT_UP', NULL, 500, 0, 2500;
EXEC #Revise   'T14-A19', @A, '2026-11-13', N'Receipt 6 amount 2500 -> 2000', @R6, 'AMOUNT_DOWN', NULL, 500, 0, 2000;

/* ---------------- SONALI ---------------- */
EXEC #Challan  'T14-N01', @N, '2026-04-05', N'Challan 1 banaya', N'[{"headId":55,"monthNoFor":4,"amount":2500},{"headId":55,"monthNoFor":5,"amount":2500},{"headId":55,"monthNoFor":6,"amount":2500},{"headId":43,"monthNoFor":4,"amount":4000}]', 11500, 0, @Id=@C1 OUTPUT;
EXEC #Receipt  'T14-N02', @N, '2026-04-10', N'Receipt 1 CASH 5000 part payment', 'CASH', 5000, 6500, 0, @Id=@R1 OUTPUT;
EXEC #Amend    'T14-N03', @N, '2026-05-05', N'Challan 1 edit: Jun kam, Head 44 add', @C1, N'[{"headId":55,"monthNoFor":6,"newAmount":2000},{"headId":44,"monthNoFor":4,"newAmount":1000}]', 7000, 0;
EXEC #Amend    'T14-N04', @N, '2026-05-10', N'Challan 1 edit: PAID Apr fee 2500 -> 1500, 1000 advance mein', @C1, N'[{"headId":55,"monthNoFor":4,"newAmount":1500}]', 7000, 1000;
EXEC #CancelCh 'T14-N05', @N, '2026-05-20', N'Part-paid challan 1 cancel: total 5000 advance', @C1, 0, 5000;
EXEC #Challan  'T14-N06', @N, '2026-06-05', N'Challan 2 banaya (challan 1 ki jagah)', N'[{"headId":55,"monthNoFor":4,"amount":2500},{"headId":55,"monthNoFor":5,"amount":2500},{"headId":55,"monthNoFor":6,"amount":2500},{"headId":43,"monthNoFor":4,"amount":4000}]', 11500, 5000, @Replaces=@C1, @Id=@C2 OUTPUT;
EXEC #Adjust   'T14-N07', @N, '2026-06-06', N'Advance 5000 adjust (galti se zyada)', @C2, 5000, 6500, 0, @Id=@Adj OUTPUT;
EXEC dbo.Usp_FEE_ReverseAdjustment @AdjustmentId=@Adj, @ReasonCode='WRONG_ENTRY', @TransDate='2026-06-07', @IdempotencyKey='T14-N08', @MakerId='clerk', @CheckerId='accounts', @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
EXEC #Chk @N, '2026-06-07', N'Adjustment reverse: 5000 wapas advance', @rc, @msg, 11500, 5000;
EXEC #Adjust   'T14-N09', @N, '2026-06-08', N'Advance mein se sirf 3000 adjust', @C2, 3000, 8500, 2000;
EXEC #Receipt  'T14-N10', @N, '2026-06-10', N'Receipt 2 CHEQUE 10000: 8500 due + 1500 advance', 'CHEQUE', 10000, 0, 3500, @Id=@R2 OUTPUT;
EXEC dbo.Usp_FEE_ClearCheque @ReceiptId=@R2, @GroupCode=18, @BranchCode=4, @ClearanceDate='2026-06-20', @IdempotencyKey='T14-N11', @MakerId='accounts', @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
EXEC #Chk @N, '2026-06-20', N'Receipt 2 cheque clear', @rc, @msg, 0, 3500;
EXEC #Challan  'T14-N12', @N, '2026-07-05', N'Challan 3 banaya (Q2)', N'[{"headId":55,"monthNoFor":7,"amount":2500},{"headId":55,"monthNoFor":8,"amount":2500},{"headId":55,"monthNoFor":9,"amount":2500},{"headId":51,"monthNoFor":7,"amount":1200},{"headId":51,"monthNoFor":8,"amount":1200},{"headId":51,"monthNoFor":9,"amount":1200}]', 11100, 3500, @Id=@C3 OUTPUT;
EXEC #Adjust   'T14-N13', @N, '2026-07-06', N'Advance 3500 challan 3 mein adjust', @C3, 3500, 7600, 0;
EXEC #Receipt  'T14-N14', @N, '2026-08-10', N'Receipt 3 UPI 8000: 7600 due + 400 advance', 'UPI', 8000, 0, 400, @Id=@R3 OUTPUT;
SET @j = CONCAT(N'[{"c":', @C3, N',"h":51,"m":9,"new":600}]');
EXEC #EditR    'T14-N15', @N, '2026-08-15', N'Receipt 3 edit: 8000 -> 7000, Bus Sep 1200 -> 600', @R3, 7000, @j, 600, 0;
SET @j = CONCAT(N'[{"c":', @C3, N',"h":51,"m":9,"new":1200}]');
EXEC #EditR    'T14-N16', @N, '2026-08-25', N'Receipt 3 edit: 7000 -> 7600, Bus Sep 600 -> 1200', @R3, 7600, @j, 0, 0;
EXEC #Revise   'T14-N17', @N, '2026-08-26', N'Receipt 3 mode UPI -> CASH', @R3, 'MODE', N'CASH', NULL, 0, 0;
EXEC #Challan  'T14-N18', @N, '2026-10-05', N'Challan 4 banaya (Q3)', N'[{"headId":55,"monthNoFor":10,"amount":2500},{"headId":55,"monthNoFor":11,"amount":2500},{"headId":55,"monthNoFor":12,"amount":2500},{"headId":52,"monthNoFor":10,"amount":1000}]', 8500, 0, @Id=@C4 OUTPUT;
SET @SonaliC4 = @C4;
EXEC #Receipt  'T14-N19', @N, '2026-10-10', N'Receipt 4 CARD 8500 full payment', 'CARD', 8500, 0, 0, @Id=@R4 OUTPUT;
EXEC #CancelR  'T14-N20', @N, '2026-10-20', N'Receipt 4 poori cancel', @R4, 8500, 0;
EXEC #Amend    'T14-N21', @N, '2026-11-05', N'Challan 4 edit: unpaid Dec 2500 -> 2000', @C4, N'[{"headId":55,"monthNoFor":12,"newAmount":2000}]', 8000, 0;
EXEC #Receipt  'T14-N22', @N, '2026-11-10', N'Receipt 5 GATEWAY 5000', 'GATEWAY', 5000, 3000, 0, @Id=@R5 OUTPUT;
SET @j = CONCAT(N'[', @R5, N']');
EXEC dbo.Usp_FEE_SettleGateway @GroupCode=18, @BranchCode=4, @SessionFor='2026-2027', @ReceiptIdsJson=@j, @UTRNo='UTR-T14-N23', @SettleDate='2026-11-12', @Charges=50, @IdempotencyKey='T14-N23', @MakerId='accounts', @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
EXEC #Chk @N, '2026-11-12', N'Gateway settlement (charges 50)', @rc, @msg, 3000, 0;

/* ---------------- SURAJ ---------------- */
EXEC #Challan  'T14-U01', @U, '2026-04-05', N'Challan 1 banaya (galat amount)', N'[{"headId":55,"monthNoFor":4,"amount":2000},{"headId":55,"monthNoFor":5,"amount":2000},{"headId":55,"monthNoFor":6,"amount":2000},{"headId":51,"monthNoFor":4,"amount":1000},{"headId":51,"monthNoFor":5,"amount":1000},{"headId":51,"monthNoFor":6,"amount":1000}]', 9000, 0, @Id=@C1 OUTPUT;
EXEC #CancelCh 'T14-U02', @U, '2026-04-06', N'UNPAID challan 1 cancel: advance nahi banta', @C1, 0, 0;
EXEC #Challan  'T14-U03', @U, '2026-04-07', N'Challan 2 banaya (sahi amount)', N'[{"headId":55,"monthNoFor":4,"amount":2200},{"headId":55,"monthNoFor":5,"amount":2200},{"headId":55,"monthNoFor":6,"amount":2200},{"headId":51,"monthNoFor":4,"amount":1000},{"headId":51,"monthNoFor":5,"amount":1000},{"headId":51,"monthNoFor":6,"amount":1000}]', 9600, 0, @Replaces=@C1, @Id=@C2 OUTPUT;
EXEC #Receipt  'T14-U04', @U, '2026-04-15', N'Receipt 1 CASH 12000: 9600 due + 2400 advance', 'CASH', 12000, 0, 2400, @Id=@R1 OUTPUT;
EXEC #CancelCh 'T14-U05', @U, '2026-05-15', N'Paid challan 2 cancel: total 12000 advance', @C2, 0, 12000;
EXEC #Challan  'T14-U06', @U, '2026-07-05', N'Challan 3 banaya (Q2)', N'[{"headId":55,"monthNoFor":7,"amount":2200},{"headId":55,"monthNoFor":8,"amount":2200},{"headId":55,"monthNoFor":9,"amount":2200},{"headId":43,"monthNoFor":7,"amount":4500}]', 11100, 12000, @Id=@C3 OUTPUT;
EXEC #Adjust   'T14-U07', @U, '2026-07-06', N'Advance 11100 se challan 3 poora', @C3, 11100, 0, 900;
SET @j = CONCAT(N'[', @C2, N']');
EXEC #CancelR  'T14-U08', @U, '2026-07-20', N'Receipt 1 cancel (advance use ho chuka tha) + challan 2 reopen', @R1, 20700, 0, @Reopen=@j;
EXEC #Receipt  'T14-U09', @U, '2026-08-01', N'Receipt 2 CHEQUE 5000', 'CHEQUE', 5000, 15700, 0, @Id=@R2 OUTPUT;
EXEC #Revise   'T14-U10', @U, '2026-08-05', N'Receipt 2 cheque BOUNCE', @R2, 'DISHONOUR', NULL, NULL, 20700, 0;
EXEC #Receipt  'T14-U11', @U, '2026-08-12', N'Receipt 3 CASH 20700: sab due paid', 'CASH', 20700, 0, 0, @Id=@R3 OUTPUT;
EXEC #Receipt  'T14-U13', @U, '2026-09-10', N'Receipt 4 CASH 1000 duplicate entry', 'CASH', 1000, 0, 1000, @Id=@R4 OUTPUT;
EXEC #CancelR  'T14-U14', @U, '2026-09-11', N'Receipt 4 duplicate cancel', @R4, 0, 0;
EXEC #Challan  'T14-U15', @U, '2026-10-05', N'Challan 4 banaya (Q3)', N'[{"headId":55,"monthNoFor":10,"amount":2200},{"headId":55,"monthNoFor":11,"amount":2200},{"headId":55,"monthNoFor":12,"amount":2200}]', 6600, 0, @Id=@C4 OUTPUT;
EXEC #Receipt  'T14-U16', @U, '2026-10-12', N'Receipt 5 NEFT 10000: 6600 due + 3400 advance', 'NEFT', 10000, 0, 3400, @Id=@R5 OUTPUT;
EXEC dbo.Usp_FEE_TransferAdvance @GroupCode=18, @BranchCode=4, @SessionFor='2026-2027', @FromStudentNo=@U, @ToStudentNo=@A, @Amount=1000, @ReasonCode='SIBLING', @TransDate='2026-11-15', @IdempotencyKey='T14-U17', @MakerId='clerk', @CheckerId='accounts', @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
EXEC #Chk @U, '2026-11-15', N'Advance 1000 Aman ko transfer (OUT)', @rc, @msg, 0, 2400;
EXEC #Chk @A, '2026-11-15', N'Advance 1000 Suraj se mila (IN)', @rc, @msg, 0, 3000;
EXEC dbo.Usp_FEE_RequestRefund @GroupCode=18, @BranchCode=4, @SessionFor='2026-2027', @StudentNo=@U, @Amount=500, @PaymentMode='CASH', @BeneficiaryName=N'Guardian of Suraj', @ReasonCode='EXCESS_PAID', @RequestedBy='clerk', @RefundId=@Rf OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
EXEC #Chk @U, '2026-11-18', N'Refund 500 request', @rc, @msg, 0, 2400;
EXEC dbo.Usp_FEE_DecideRefund @RefundId=@Rf, @GroupCode=18, @BranchCode=4, @ApproverId='accounts', @Approve=1, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
EXEC #Chk @U, '2026-11-18', N'Refund approve', @rc, @msg, 0, 2400;
EXEC dbo.Usp_FEE_PayRefund @RefundId=@Rf, @GroupCode=18, @BranchCode=4, @PaymentRef='VCH-T14-U18', @PaidDate='2026-11-18', @IdempotencyKey='T14-U18', @MakerId='accounts', @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
EXEC #Chk @U, '2026-11-18', N'Refund 500 cash diya', @rc, @msg, 0, 1900;
EXEC #Challan  'T14-U19', @U, '2026-11-20', N'Challan 5 Skating fee', N'[{"headId":2298,"monthNoFor":11,"amount":800}]', 800, 1900, @Type='MISC', @Id=@C5 OUTPUT;
SELECT @al = a.AllocationId FROM dbo.vw_FEE_AllocationActive a WHERE a.ReceiptId = @R5 AND a.ChallanId = @C4 AND a.HeadId = 55 AND a.MonthNoFor = 12 AND a.ActiveAmount > 0;
SELECT @ln = ChallanLineId FROM dbo.FEE_ChallanLine WHERE ChallanId = @C5;
EXEC dbo.Usp_FEE_ReallocateReceipt @FromAllocationId=@al, @ToChallanLineId=@ln, @Amount=800, @ReasonCode='WRONG_HEAD', @TransDate='2026-11-22', @IdempotencyKey='T14-U20', @MakerId='clerk', @CheckerId='accounts', @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
EXEC #Chk @U, '2026-11-22', N'Receipt 5 reallocate: 800 Dec fee se Skating par', @rc, @msg, 800, 1900;
EXEC #Receipt  'T14-U21', @U, '2026-12-01', N'Receipt 6 CASH 700 (asal mein Sonali ki thi)', 'CASH', 700, 100, 1900, @Id=@R6 OUTPUT;
EXEC #Revise   'T14-U22', @U, '2026-12-03', N'Receipt 6 student Suraj -> Sonali', @R6, 'PARTY', N'S1804260004', NULL, 800, 1900;
EXEC #Chk @N, '2026-12-03', N'Suraj ki galat receipt se 700 advance mila', 0, N'Party correction', 3000, 700;
EXEC #Adjust   'T14-U23', @U, '2026-12-05', N'Advance 800 challan 4 mein adjust', @C4, 800, 0, 1100;
EXEC #Challan  'T14-U24', @U, '2026-12-08', N'Challan 6 Head 57', N'[{"headId":57,"monthNoFor":12,"amount":500}]', 500, 1100, @Type='MISC', @Id=@C6 OUTPUT;
EXEC #CancelCh 'T14-U25', @U, '2026-12-10', N'Challan 6 cancel', @C6, 0, 1100;
EXEC dbo.Usp_FEE_ReopenChallan @ChallanId=@C6, @ReasonCode='WRONG_CANCEL', @IdempotencyKey='T14-U26', @MakerId='clerk', @CheckerId='accounts', @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
EXEC #Chk @U, @today, N'Challan 6 reopen (hamesha aaj ki date par): 500 phir due', @rc, @msg, 500, 1100;

/* ---------------- SONALI: party correction ke baad ---------------- */
EXEC #Challan  'T14-N24', @N, '2026-12-05', N'Challan 5 Late fee', N'[{"headId":9001,"monthNoFor":12,"amount":200}]', 3200, 700, @Type='LATE_FEE', @Related=@SonaliC4, @Id=@C5 OUTPUT;
EXEC #Adjust   'T14-N25', @N, '2026-12-08', N'Advance 700 challan 4 mein adjust', @SonaliC4, 700, 2500, 0;

/* ---------------- FINAL CHECK: sab ledger match hone chahiye, warna rollback ---------------- */
IF EXISTS (SELECT 1 FROM dbo.vw_FEE_StudentPosition WHERE ReconStatus <> 'OK') THROW 59102, N'Student position mismatch', 1;
IF EXISTS (SELECT 1 FROM dbo.vw_FEE_EventCrossCheck WHERE ReconStatus <> 'OK') THROW 59103, N'Event cross check mismatch', 1;
IF EXISTS (SELECT 1 FROM dbo.vw_FEE_UnbalancedJournals) THROW 59104, N'Unbalanced journal', 1;
IF EXISTS (SELECT 1 FROM dbo.vw_FEE_ReceiptConservation WHERE Difference <> 0) THROW 59105, N'Receipt conservation mismatch', 1;
COMMIT TRANSACTION;

SELECT l.StudentNo, d.StudentName, l.TransDate, l.Step, l.Due, l.Advance, l.Message
FROM #Log l JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = 18 AND d.BranchCode = 4 AND d.SessionFor = '2026-2027' AND d.StudentNo = l.StudentNo ORDER BY l.StudentNo, l.Seq;
SELECT d.StudentNo, d.StudentName, ISNULL(b.ReceivableBalance, 0) AS Due, ISNULL(b.AdvanceBalance, 0) AS Advance
FROM dbo.FEE_StudentDirectory d LEFT JOIN dbo.FEE_StudentBalance b ON b.GroupCode = d.GroupCode AND b.BranchCode = d.BranchCode AND b.SessionFor = d.SessionFor AND b.StudentNo = d.StudentNo
WHERE d.GroupCode = 18 AND d.BranchCode = 4 AND d.SessionFor = '2026-2027' ORDER BY d.StudentNo;
GO
