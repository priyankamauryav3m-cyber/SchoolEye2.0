/* 15_FeeMgt_Sonali_3Day_Test_Data.sql  -  DEV/TEST ONLY (14 ke baad chalayein)
   Sonali (S1804260004): 19, 20, 21 Dec 2026 - har din 1000 ka ek challan aur usi challan par 500 CASH receipt.
   Har step ke baad balance check; koi bhi farak ya refusal aaya to poora rollback. Dobara nahi chalegi. */
SET NOCOUNT ON; SET XACT_ABORT ON; SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
DECLARE @Std VARCHAR(20) = 'S1804260004', @i INT = 0, @D DATE, @Due DATE, @Head INT, @Ch BIGINT, @R BIGINT, @rc INT, @msg NVARCHAR(1000),
        @j NVARCHAR(MAX), @k VARCHAR(60), @due0 DECIMAL(12,2), @adv0 DECIMAL(12,2), @d1 DECIMAL(12,2), @a1 DECIMAL(12,2);
IF EXISTS (SELECT 1 FROM dbo.FEE_FinancialEvent WHERE GroupCode = 18 AND BranchCode = 4 AND IdempotencyKey LIKE 'T15-%')
    THROW 59000, N'Script 15 pehle chal chuki hai.', 1;
BEGIN TRANSACTION;
SELECT @due0 = ReceivableBalance, @adv0 = AdvanceBalance FROM dbo.FEE_StudentBalance WITH (UPDLOCK)
WHERE GroupCode = 18 AND BranchCode = 4 AND SessionFor = '2026-2027' AND StudentNo = @Std;
IF @due0 IS NULL THROW 59001, N'Sonali nahi mili. Pehle script 14 chalayein.', 1;
WHILE @i < 3
BEGIN
    SELECT @D = DATEADD(DAY, @i, '2026-12-19'), @Head = CHOOSE(@i + 1, 2298, 51, 57);   -- Skating, Bus, Head 57 (sab December)
    SELECT @Due = DATEADD(DAY, 10, @D), @Ch = NULL, @R = NULL, @k = CONCAT('T15-C', @i + 1),
           @j = CONCAT(N'[{"headId":', @Head, N',"monthNoFor":12,"amount":1000}]');
    EXEC dbo.Usp_FEE_CreateChallan @GroupCode=18, @BranchCode=4, @SessionFor='2026-2027', @StudentNo=@Std, @ChallanType='MISC', @ChallanDate=@D, @DueDate=@Due,
         @LinesJson=@j, @Remarks=N'Challan 1000', @IdempotencyKey=@k, @MakerId='clerk', @ChallanId=@Ch OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
    IF ISNULL(@rc, 9) <> 0 THROW 59100, @msg, 1;
    SELECT @k = CONCAT('T15-R', @i + 1), @j = CONCAT(N'[{"challanLineId":', ChallanLineId, N',"amount":500}]') FROM dbo.FEE_ChallanLine WHERE ChallanId = @Ch;
    EXEC dbo.Usp_FEE_CreateReceipt @GroupCode=18, @BranchCode=4, @SessionFor='2026-2027', @StudentNo=@Std, @PaymentMode='CASH', @ReceiptDate=@D, @Amount=500,
         @AllocationsJson=@j, @AutoAllocate=0, @Remark=N'1000 mein se 500 mila', @IdempotencyKey=@k, @MakerId='clerk', @ReceiptId=@R OUTPUT, @ResultCode=@rc OUTPUT, @Message=@msg OUTPUT;
    IF ISNULL(@rc, 9) <> 0 THROW 59100, @msg, 1;
    SET @i += 1;
    SELECT @d1 = ReceivableBalance, @a1 = AdvanceBalance FROM dbo.FEE_StudentBalance WHERE GroupCode = 18 AND BranchCode = 4 AND SessionFor = '2026-2027' AND StudentNo = @Std;
    IF @d1 <> @due0 + 500 * @i OR @a1 <> @adv0 THROW 59101, N'Balance expected se alag hai.', 1;
END;
IF EXISTS (SELECT 1 FROM dbo.vw_FEE_StudentPosition WHERE ReconStatus <> 'OK') THROW 59102, N'Student position mismatch', 1;
IF EXISTS (SELECT 1 FROM dbo.vw_FEE_EventCrossCheck WHERE ReconStatus <> 'OK') THROW 59103, N'Event cross check mismatch', 1;
IF EXISTS (SELECT 1 FROM dbo.vw_FEE_UnbalancedJournals) THROW 59104, N'Unbalanced journal', 1;
IF EXISTS (SELECT 1 FROM dbo.vw_FEE_ReceiptConservation WHERE Difference <> 0) THROW 59105, N'Receipt conservation mismatch', 1;
COMMIT TRANSACTION;

SELECT c.ChallanNo, c.ChallanDate, c.Status, l.HeadId, l.CurrentAmount AS Challan, a.ActiveAmount AS Received, l.CurrentAmount - a.ActiveAmount AS Baaki, r.ReceiptNo, r.ReceiptDate, r.CurrentAmount AS ReceiptAmount
FROM dbo.FEE_FinancialEvent e JOIN dbo.FEE_Challan c ON c.CreatedFinancialEventId = e.FinancialEventId JOIN dbo.FEE_ChallanLine l ON l.ChallanId = c.ChallanId
JOIN dbo.vw_FEE_AllocationActive a ON a.ChallanLineId = l.ChallanLineId JOIN dbo.FEE_Receipt r ON r.ReceiptId = a.ReceiptId
WHERE e.IdempotencyKey LIKE 'T15-C%' ORDER BY c.ChallanDate;
SELECT StudentNo, ReceivableBalance AS Due, AdvanceBalance AS Advance FROM dbo.FEE_StudentBalance WHERE GroupCode = 18 AND BranchCode = 4 AND StudentNo = @Std;
