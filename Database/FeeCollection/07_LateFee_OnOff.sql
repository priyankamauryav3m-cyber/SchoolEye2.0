/*
    07 (31-12-2026) - Fee Collection: late fee ON / OFF

    Problem : the late fee invoice was made only when every due was cleared, and then always.
    Change  : @LateFee of V3M_FIN_InsertCounterReceiptDetails now decides it:
                > 0 (ON)  late fee is charged with this receipt and its invoice is made, also with a part payment
                          (due 10000, paid 2000 + late fee 400 -> receipt 2400, late fee invoice 400, due 8000)
                0   (OFF) no late fee and no late fee invoice, also when every due is cleared
              V3M_FIN_InsertLateFeeForReceipt: with an amount (ON) it does not wait for all dues to be cleared and also takes
              the late invoices that are still open, the same ones V3M_FIN_CalculateLateFee shows on the page.
              50026 : ON, but there is no late fee to charge any more -> nothing is saved.
    Note    : an invoice is charged late fee once; later days on its remaining due are not charged again.
              OFF does not remove the late fee: it is shown again next time.
              V3M_FIN_EditStudentReceipt sends @LateFee = 0, so an edit no longer adds a new late fee by itself;
              late fee already on the receipt stays.
    Tables  : no change. No data is changed by this file.
    Based on: FeeCollection/06 and FeeReports/07.
    Rollback: 07_LateFee_OnOff_Rollback.sql
    Order   : run this file first, then deploy the UI.
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE [dbo].[V3M_FIN_InsertLateFeeForReceipt]
    @GroupCode        VARCHAR(10),
    @BranchCode       VARCHAR(10),
    @ReceiptId        BIGINT,
    @CreatedBy        VARCHAR(20),
    @LateFeeFromUI    DECIMAL(18,2) = 0,         -- > 0: late fee ON, yahi amount abhi lagega (dues baaki hon tab bhi); 0: purana rule, sab clear hone par SP khud calculate karega
    @LateFeeHeadId    INT = NULL,                -- fallback: template mein head na mile to
    @LateFeeAmount    DECIMAL(18,2) = 0 OUTPUT,  -- kitni late fee lagi
    @LateFeeInvoiceId BIGINT = 0 OUTPUT,         -- late fee ka naya invoice
    -- no-receipt mode (@ReceiptId = 0): dues adjusted from advance, nothing goes to the receipt tables
    @AdjStudentId      BIGINT = 0,
    @AdjSessionId      BIGINT = 0,
    @AdjClassCode      VARCHAR(20) = '',
    @AdjDate           DATE = NULL,
    @AdjSocietyId      INT = 0,
    @PaidNowInvoiceIds VARCHAR(MAX) = ''         -- invoices settled now by the adjustment (comma separated)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @LateFeeAmount = 0;
    SET @LateFeeInvoiceId = 0;
    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    DECLARE @NoReceipt BIT = CASE WHEN ISNULL(@ReceiptId, 0) = 0 AND ISNULL(@AdjStudentId, 0) > 0 THEN 1 ELSE 0 END;

    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION;

        ------------------------------------------------------------------
        -- 1. Receipt ki details (no-receipt mode: parameters se)
        ------------------------------------------------------------------
        DECLARE @StudentId BIGINT, @SessionId BIGINT, @ClassCode VARCHAR(20), @ReceiptNo VARCHAR(50),
                @ReceiptDate DATE, @PaymentMode VARCHAR(10), @ChequeNo VARCHAR(50), @SocietyId INT;

        IF @NoReceipt = 1
        BEGIN
            SELECT @StudentId   = @AdjStudentId, @SessionId = @AdjSessionId, @ClassCode = @AdjClassCode,
                   @ReceiptNo   = '', @ReceiptDate = ISNULL(@AdjDate, CAST(GETDATE() AS DATE)),
                   @PaymentMode = '', @ChequeNo = '', @SocietyId = ISNULL(@AdjSocietyId, 0);
        END
        ELSE
        BEGIN
            SELECT @StudentId   = StudentId,   @SessionId   = SessionId,  @ClassCode = ClassCode,
                   @ReceiptNo   = ReceiptNo,   @ReceiptDate = CAST(CreatedDate AS DATE),
                   @PaymentMode = PaymentMode, @ChequeNo    = ISNULL(ChequeNo, ''), @SocietyId = ISNULL(SocietyId, 0)
            FROM V3M_FIN_StudentReceiptMaster
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;
        END

        IF @StudentId IS NULL
        BEGIN
            IF @OwnTran = 1 COMMIT TRANSACTION;
            RETURN 0;
        END

        -- invoices settled now without a receipt: their last payment date is the adjustment date
        DECLARE @PaidNow TABLE (InvoiceId BIGINT PRIMARY KEY);
        IF @NoReceipt = 1 AND ISNULL(@PaidNowInvoiceIds, '') <> ''
            INSERT INTO @PaidNow (InvoiceId)
            SELECT DISTINCT TRY_CAST(LTRIM(RTRIM(value)) AS BIGINT)
            FROM STRING_SPLIT(@PaidNowInvoiceIds, ',')
            WHERE TRY_CAST(LTRIM(RTRIM(value)) AS BIGINT) IS NOT NULL;

        ------------------------------------------------------------------
        -- 2. GATE: student ka koi bhi invoice unpaid (1) ya partial (2) hai to late fee abhi nahi
        ------------------------------------------------------------------
        --    (late fee ON = amount UI se aaya hai: dues baaki hon tab bhi lagegi)
        IF ISNULL(@LateFeeFromUI, 0) <= 0
           AND EXISTS (SELECT 1 FROM V3M_FIN_MstInvoice
                   WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode
                     AND SessionId = @SessionId AND StudentId = @StudentId
                     AND Ch_Status IN (1, 2) AND PeriodId <> 0)
        BEGIN
            IF @OwnTran = 1 COMMIT TRANSACTION;
            RETURN 0;
        END

        ------------------------------------------------------------------
        -- 3. Saare paid late invoices jinki late fee abhi tak nahi lagi
        --    Din: due date se us invoice ki aakhri payment ki date tak
        --    (receipt ki date, ya abhi advance se adjust hua ho to aaj ki adjustment date)
        ------------------------------------------------------------------
        CREATE TABLE #LF
        (
            ParentInvoiceId BIGINT PRIMARY KEY,
            ParentInvoiceNo VARCHAR(50),
            FeeTemplateId   INT,
            InvType         INT,
            LateFee         DECIMAL(18,2),
            LateFeeHeadId   INT NULL
        );

        ;WITH Inv AS
        (
            SELECT mi.InvoiceId, mi.InvoiceNo, mi.PeriodId, mi.ClassCode, mi.FeeTemplateId, mi.InvType,
                   CAST(mi.DueDate AS DATE) AS DueDate,
                   -- still open invoice (late fee ON with a part payment): days up to this receipt, same as V3M_FIN_CalculateLateFee
                   CASE WHEN mi.Ch_Status = 3 THEN lp.LastPaidDate ELSE @ReceiptDate END AS LastPaidDate
            FROM V3M_FIN_MstInvoice mi
            CROSS APPLY
            (
                SELECT MAX(d) AS LastPaidDate
                FROM
                (
                    SELECT CAST(rm.CreatedDate AS DATE) AS d
                    FROM V3M_FIN_StudentReceiptDetail rd
                    INNER JOIN V3M_FIN_StudentReceiptMaster rm
                        ON rm.ReceiptId = rd.ReceiptId AND rm.Valid = 1
                    WHERE rd.InvoiceId = mi.InvoiceId AND rd.Valid = 1
                      AND rd.GroupCode = @GroupCode AND rd.BranchCode = @BranchCode
                    UNION ALL
                    SELECT @ReceiptDate
                    FROM @PaidNow pn
                    WHERE pn.InvoiceId = mi.InvoiceId
                ) x
            ) lp
            WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode
              AND mi.StudentId = @StudentId AND mi.SessionId = @SessionId
              AND mi.PeriodId <> 0
              AND (
                    (mi.Ch_Status = 3 AND lp.LastPaidDate IS NOT NULL AND CAST(mi.DueDate AS DATE) < lp.LastPaidDate)
                    OR
                    (ISNULL(@LateFeeFromUI, 0) > 0 AND mi.Ch_Status IN (1, 2)
                     AND (mi.TotalAmount - mi.TotalConcession - ISNULL(mi.TotalWaiveOff, 0) - mi.ReceivedAmount) > 0
                     AND CAST(mi.DueDate AS DATE) < @ReceiptDate)
                  )
              AND NOT EXISTS
              (
                  SELECT 1 FROM V3M_FIN_MstInvoice x
                  WHERE x.GroupCode = @GroupCode AND x.BranchCode = @BranchCode
                    AND x.StudentId = @StudentId AND x.SessionId = @SessionId
                    AND x.PeriodId = 0 AND x.Ch_Status > 0
                    AND x.Narration LIKE 'Late Fee|%'
                    AND x.Narration LIKE '%|' + CAST(mi.InvoiceId AS VARCHAR(20)) + '|%'
              )
        ),
        Calc AS
        (
            SELECT i.InvoiceId, i.InvoiceNo, i.FeeTemplateId, i.InvType,
                   ISNULL(TRY_CAST(l.PenaltyType AS INT), 0) AS PType,
                   ISNULL(l.MaxLimit, 0) AS MaxLimit,
                   CASE WHEN ISNULL(TRY_CAST(l.PenaltyType AS INT), 0) = 0
                        THEN l.Amount
                        ELSE l.Amount * (DATEDIFF(DAY,
                                 CASE WHEN i.DueDate > CAST(l.StartDate AS DATE) THEN i.DueDate ELSE CAST(l.StartDate AS DATE) END,
                                 CASE WHEN CAST(l.EndDate AS DATE) < i.LastPaidDate THEN CAST(l.EndDate AS DATE) ELSE i.LastPaidDate END) + 1)
                   END AS RowFee
            FROM Inv i
            INNER JOIN V3M_FIN_LateFeeConfigDetail l
                ON l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionId = @SessionId
               AND l.PeriodId = i.PeriodId AND l.ClassCode = i.ClassCode AND l.IsValid = 1
               AND CAST(l.StartDate AS DATE) <= i.LastPaidDate
               AND CAST(l.EndDate   AS DATE) >= i.DueDate
        )
        INSERT INTO #LF (ParentInvoiceId, ParentInvoiceNo, FeeTemplateId, InvType, LateFee)
        SELECT InvoiceId, InvoiceNo, FeeTemplateId, InvType,
               CASE WHEN MaxLimit > 0 AND Fee > MaxLimit THEN MaxLimit ELSE Fee END
        FROM
        (
            SELECT InvoiceId, InvoiceNo, FeeTemplateId, InvType, MAX(MaxLimit) AS MaxLimit,
                   CASE WHEN MAX(PType) = 0 THEN MAX(RowFee)
                        ELSE SUM(CASE WHEN RowFee > 0 THEN RowFee ELSE 0 END) END AS Fee
            FROM Calc
            GROUP BY InvoiceId, InvoiceNo, FeeTemplateId, InvType
        ) a
        WHERE (CASE WHEN MaxLimit > 0 AND Fee > MaxLimit THEN MaxLimit ELSE Fee END) > 0;

        SELECT @LateFeeAmount = ISNULL(SUM(LateFee), 0) FROM #LF;

        IF @LateFeeAmount <= 0
        BEGIN
            IF @OwnTran = 1 COMMIT TRANSACTION;
            RETURN 0;
        END

        ------------------------------------------------------------------
        -- 3b. UI se amount aaya hai to wahi lagao (calculate hue ratio mein baant kar)
        ------------------------------------------------------------------
        IF ISNULL(@LateFeeFromUI, 0) > 0
        BEGIN
            DECLARE @CalcTotal DECIMAL(18,2) = @LateFeeAmount, @Diff DECIMAL(18,2);

            UPDATE #LF SET LateFee = ROUND(LateFee * @LateFeeFromUI / @CalcTotal, 2);

            SELECT @Diff = @LateFeeFromUI - SUM(LateFee) FROM #LF;

            ;WITH Top1 AS (SELECT TOP 1 LateFee FROM #LF ORDER BY LateFee DESC, ParentInvoiceId)
            UPDATE Top1 SET LateFee = LateFee + @Diff;

            SET @LateFeeAmount = @LateFeeFromUI;
        END

        ------------------------------------------------------------------
        -- 4. Late Fee head: invoice ke FeeTemplateId ki mapping se
        ------------------------------------------------------------------
        UPDATE lf
        SET lf.LateFeeHeadId = th.FeeHeadId
        FROM #LF lf
        CROSS APPLY
        (
            SELECT TOP 1 t.FeeHeadId
            FROM V3M_FIN_DetFeeHeadMappedWithTemplate t
            INNER JOIN V3M_FIN_MstFeeHead fh
                ON fh.FeeHeadId = t.FeeHeadId
               AND fh.GroupCode = @GroupCode AND fh.BranchCode = @BranchCode
               AND fh.IsValid = 1 AND fh.FeeHeadType = 'Fine'
               AND (fh.FeeHeadName LIKE 'Late Fee%' OR LTRIM(RTRIM(fh.FeeHeadAbbr)) = 'LATF')
            WHERE t.FeeTemplateId = lf.FeeTemplateId
              AND t.SessionId = @SessionId AND t.IsValid = 1
            ORDER BY t.TemplateFeeId DESC
        ) th;

        IF ISNULL(@LateFeeHeadId, 0) = 0
            SELECT TOP 1 @LateFeeHeadId = FeeHeadId
            FROM V3M_FIN_MstFeeHead
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND IsValid = 1
              AND FeeHeadType = 'Fine'
              AND (FeeHeadName LIKE 'Late Fee%' OR LTRIM(RTRIM(FeeHeadAbbr)) = 'LATF')
            ORDER BY FeeHeadId;

        UPDATE #LF SET LateFeeHeadId = @LateFeeHeadId WHERE LateFeeHeadId IS NULL;

        IF EXISTS (SELECT 1 FROM #LF WHERE ISNULL(LateFeeHeadId, 0) = 0)
            THROW 50010, 'Late Fee head na template mein mila na V3M_FIN_MstFeeHead mein.', 1;

        ------------------------------------------------------------------
        -- 5. MstInvoice: late fee ka naya invoice (total = received, Ch_Status 3)
        ------------------------------------------------------------------
        DECLARE @InvoiceNo VARCHAR(20), @Narration VARCHAR(500), @Now DATETIME = GETDATE(),
                @MonthNo INT = MONTH(@ReceiptDate), @Result INT,
                @MaxId BIGINT, @Sql NVARCHAR(300), @Lock INT,
                @DetCnt INT, @FirstDet SQL_VARIANT, @FirstDetId BIGINT;

        -- Ek time par sirf ek receipt sequence sync/ID generate kare (transaction khatam hote hi lock chhut jata hai)
        EXEC @Lock = sys.sp_getapplock @Resource = 'V3M_FIN_LateFeeIdSync', @LockMode = 'Exclusive',
                                       @LockOwner = 'Transaction', @LockTimeout = 15000;
        IF @Lock < 0
            THROW 50030, 'ID generate karne ke liye lock nahi mila, dobara try karein.', 1;

        EXEC UspGenerateID @GroupCode, @BranchCode, '', @SessionId, 'StudentChallan', @InvoiceNo OUTPUT;

        -- Invoice ID: sequence table ke max se piche ho to sync karo
        SELECT @MaxId = ISNULL(MAX(InvoiceId), 0) FROM V3M_FIN_MstInvoice;
        SET @LateFeeInvoiceId = NEXT VALUE FOR dbo.Seq_V3M_FIN_InvoiceId;

        IF @LateFeeInvoiceId <= @MaxId
        BEGIN
            SET @Sql = N'ALTER SEQUENCE dbo.Seq_V3M_FIN_InvoiceId RESTART WITH ' + CAST(@MaxId + 1 AS NVARCHAR(20));
            EXEC sys.sp_executesql @Sql;
            SET @LateFeeInvoiceId = NEXT VALUE FOR dbo.Seq_V3M_FIN_InvoiceId;
        END

        -- DetInvoice IDs: ek saath range reserve karo (har #LF row ke liye ek), wahi sync check
        SELECT @DetCnt = COUNT(*) FROM #LF;
        SELECT @MaxId = ISNULL(MAX(DetInvoiceId), 0) FROM V3M_FIN_DetInvoice;

        EXEC sys.sp_sequence_get_range @sequence_name = N'dbo.Seq_V3M_FIN_DetInvoiceId',
                                       @range_size = @DetCnt, @range_first_value = @FirstDet OUTPUT;
        SET @FirstDetId = CAST(@FirstDet AS BIGINT);

        IF @FirstDetId <= @MaxId
        BEGIN
            SET @Sql = N'ALTER SEQUENCE dbo.Seq_V3M_FIN_DetInvoiceId RESTART WITH ' + CAST(@MaxId + 1 AS NVARCHAR(20));
            EXEC sys.sp_executesql @Sql;
            EXEC sys.sp_sequence_get_range @sequence_name = N'dbo.Seq_V3M_FIN_DetInvoiceId',
                                           @range_size = @DetCnt, @range_first_value = @FirstDet OUTPUT;
            SET @FirstDetId = CAST(@FirstDet AS BIGINT);
        END

        SELECT @Narration = 'Late Fee|' + STRING_AGG(CAST(ParentInvoiceId AS VARCHAR(20)), '|') + '|'
        FROM #LF;

        INSERT INTO V3M_FIN_MstInvoice
            (InvoiceId, GroupCode, BranchCode, SessionId, StudentId, ClassCode, InvoiceNo, PeriodId,
             TotalAmount, TotalConcession, TotalWaiveOff, ReceivedAmount,
             IsActive, Ch_Status, BankId, AccountNo, CretaedBy, CreatedDate, DueDate,
             FeeTemplateId, SocietyId, InvType, Narration, TransDate)
        SELECT TOP 1
             @LateFeeInvoiceId, @GroupCode, @BranchCode, @SessionId, @StudentId, @ClassCode, @InvoiceNo, 0,
             @LateFeeAmount, 0, 0, @LateFeeAmount,
             0, 3, 0, '', @CreatedBy, @Now, @ReceiptDate,
             FeeTemplateId, @SocietyId, 5, @Narration, @Now
        FROM #LF
        ORDER BY ParentInvoiceId;

        ------------------------------------------------------------------
        -- 6. DetInvoice: Late Fee head ki line (har parent ke liye)
        ------------------------------------------------------------------
        INSERT INTO V3M_FIN_DetInvoice
            (DetInvoiceId, InvoiceId, FeeHeadId, DisplayOrder, MonthNo, Amount, Concession,
             ReceivedAmt, Adjusted, WaiveOff, IsValid, [Status], ReceivedDate)
        SELECT @FirstDetId + ROW_NUMBER() OVER (ORDER BY lf.ParentInvoiceId) - 1,
               @LateFeeInvoiceId, lf.LateFeeHeadId, 0, @MonthNo,
               lf.LateFee, 0, lf.LateFee, 0, 0, 1, 3, @Now
        FROM #LF lf;

        ------------------------------------------------------------------
        -- 7. Receipt detail + receipt master (only when there is a receipt)
        ------------------------------------------------------------------
        IF @NoReceipt = 0
        BEGIN
            INSERT INTO V3M_FIN_StudentReceiptDetail
                (ReceiptNo, ReceiptId, InvoiceId, FeeHeadId, MonthNo, PaidAmount, FeeHeadAmount,
                 FeeHeadConcession, Valid, CreatedBy, CreatedDate, GroupCode, BranchCode, IsAdjusted)
            SELECT @ReceiptNo, @ReceiptId, @LateFeeInvoiceId, lf.LateFeeHeadId, @MonthNo, lf.LateFee, lf.LateFee,
                   0, 1, @CreatedBy, @Now, @GroupCode, @BranchCode, 0
            FROM #LF lf;

            UPDATE V3M_FIN_StudentReceiptMaster
            SET LateFee    = ISNULL(LateFee, 0)    + @LateFeeAmount,
                PaidAmount = ISNULL(PaidAmount, 0) + @LateFeeAmount
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;
        END

        ------------------------------------------------------------------
        -- 8. Student ledger: charge (+) aur received / adjusted (-), net 0
        ------------------------------------------------------------------
        DECLARE @NegLateFee DECIMAL(18,2) = -@LateFeeAmount;

        EXEC V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @InvoiceNo,
             'Late Fee', 'Late Fee Fine', @LateFeeAmount, '', '', @ReceiptDate, @CreatedBy, @Result OUTPUT;

        IF @NoReceipt = 0
            EXEC V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @ReceiptNo,
                 'Late Fee Received', 'Late Fee received in receipt', @NegLateFee, @PaymentMode, @ChequeNo,
                 @ReceiptDate, @CreatedBy, @Result OUTPUT;
        -- cleared from the advance: nothing more to write, the advance is already in the student ledger (as for the other fee heads)

        ------------------------------------------------------------------
        -- 9. Fee head ledger: LF DR (+) aur LF CR (-)
        ------------------------------------------------------------------
        INSERT INTO V3M_FIN_FeeHeadLedger
            (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount,
             RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, ReceiptId,
             IsReceiptOnline, CrDr, EnteredVia, CreatedDate, SessionId)
        SELECT @GroupCode, @BranchCode, @SessionId, lf.LateFeeHeadId, @MonthNo, MONTH(@Now), @SessionId, lf.LateFee,
               'STUDENT', @StudentId, 'LF', 'Late Fee for Invoice ' + lf.ParentInvoiceNo, 1, @LateFeeInvoiceId,
               @ReceiptDate, @CreatedBy, NULLIF(@ReceiptId, 0), 0, 'DR', 'Pro_V3M_FIN_InsertLateFeeForReceipt', @Now, @SessionId
        FROM #LF lf
        UNION ALL
        SELECT @GroupCode, @BranchCode, @SessionId, lf.LateFeeHeadId, @MonthNo, MONTH(@Now), @SessionId, -lf.LateFee,
               'STUDENT', @StudentId, 'LF',
               CASE WHEN @NoReceipt = 1 THEN 'Late Fee adjusted from advance - Invoice ' + lf.ParentInvoiceNo
                    ELSE 'Late Fee received - Receipt ' + @ReceiptNo END,
               1, @LateFeeInvoiceId,
               @ReceiptDate, @CreatedBy, NULLIF(@ReceiptId, 0), 0, 'CR', 'Pro_V3M_FIN_InsertLateFeeForReceipt', @Now, @SessionId
        FROM #LF lf;

        EXEC Usp_UpdateStudentKeyValues @GroupCode, @BranchCode, @SessionId, 'StudentChallan';

        IF @OwnTran = 1 COMMIT TRANSACTION;
        RETURN 0;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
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
    @LateFee          DECIMAL(18,2) = 0,      -- late fee ON = amount (invoice banegi), 0 = OFF (late fee nahi lagegi)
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
    @SkipReceiptWhenNoCash BIT = 0,           -- 1 = 0 cash paid -> no receipt, only adjustment from advance
    @RequestKey       VARCHAR(50) = NULL      -- same key again (double click / retry) -> the first receipt is returned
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

        -- one fee change per student at a time (released with the transaction)
        DECLARE @FeeLock INT, @FeeLockName NVARCHAR(255) = CONCAT(N'FEE|', @GroupCode, N'|', @BranchCode, N'|', @StudentId);
        EXEC @FeeLock = sp_getapplock @Resource = @FeeLockName, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
        IF @FeeLock < 0
            THROW 50024, 'Another fee entry is being saved for this student. Please try again.', 1;

        -- already saved with this key: give the same receipt back, nothing is posted again
        SET @RequestKey = NULLIF(LTRIM(RTRIM(@RequestKey)), '');
        IF @RequestKey IS NOT NULL
        BEGIN
            DECLARE @KeyStudentId BIGINT, @KeyPaid DECIMAL(18,2), @KeyReceiptNo VARCHAR(50), @KeyReceiptId BIGINT;
            SELECT @KeyStudentId = StudentId, @KeyPaid = ISNULL(PaidAmount, 0) - ISNULL(LateFee, 0),
                   @KeyReceiptNo = ReceiptNo, @KeyReceiptId = ReceiptId
            FROM V3M_FIN_StudentReceiptMaster
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND RequestKey = @RequestKey;

            IF @KeyReceiptId IS NOT NULL
            BEGIN
                IF @KeyStudentId <> @StudentId OR @KeyPaid <> ISNULL(@PaidAmount, 0)
                    THROW 50028, 'This request was already used for another receipt. Please search the student again and retry.', 1;
                SELECT @StudentReceiptNo = @KeyReceiptNo, @ReceiptId = @KeyReceiptId;
                COMMIT TRANSACTION;
                RETURN;
            END
        END

        -- Fee Collection sends the advance it saw on screen. If it changed meanwhile (another cashier), stop:
        -- the balance below would overwrite the new advance. (Edit Receipt sets the balance itself.)
        DECLARE @AdvanceNow DECIMAL(18,2) = 0;
        IF ISNULL(@SkipReceiptWhenNoCash, 0) = 1
        BEGIN
            SELECT @AdvanceNow = CASE WHEN Balance < 0 THEN -Balance ELSE 0 END
            FROM V3M_Fin_StudentBalance
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId
              AND SessionId = @SessionId AND IsValid = 1;

            IF @AdvanceNow <> CASE WHEN @PreviousBalance < 0 THEN -@PreviousBalance ELSE 0 END
                THROW 50023, 'Student advance has changed. Please search the student again and retry.', 1;

            -- advance left cannot be more than old advance + cash - what the fee heads take
            IF @Balance < 0 AND -@Balance > @AdvanceNow + ISNULL(@PaidAmount, 0)
                - ISNULL((SELECT SUM(f.PaidAmount * k.MonthCount) FROM @FeeHeadDetails f
                          CROSS APPLY (SELECT COUNT(*) AS MonthCount FROM STRING_SPLIT(f.MonthNoCsv, ',')) k), 0)
                THROW 50025, 'Student advance does not match the receipt amount. Please search the student again and retry.', 1;
        END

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

            IF @RequestKey IS NOT NULL
                UPDATE V3M_FIN_StudentReceiptMaster SET RequestKey = @RequestKey
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;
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
        -- Guard: a line already paid by someone else is not matched above; without this the cash
        -- would be saved on a receipt but on no invoice
        --=================================================================
        IF (SELECT COUNT(*) FROM @FeeHeadDetails f CROSS APPLY STRING_SPLIT(f.MonthNoCsv, ',') s WHERE f.PaidAmount > 0)
           <> (SELECT COUNT(*) FROM @Matched WHERE PaidAmount > 0)
            THROW 50022, 'One or more selected dues are already paid or changed. Please search the student again and retry.', 1;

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
            THROW 50020, 'Paying amount is more than the due amount of a fee head. Please search the student again and retry.', 1;

        -- no receipt and nothing matched: nothing to adjust
        IF @NoReceipt = 1 AND NOT EXISTS (SELECT 1 FROM @Matched WHERE PaidAmount > 0)
            THROW 50021, 'No fee due found to adjust from advance.', 1;

        --=================================================================
        -- Receipt total: open dues (before this payment) of every month up to the last month paid now.
        -- Session order April -> March; month 0 = one-time heads, before April (same as Fee Collection)
        --=================================================================
        DECLARE @LastPaidMonthOrder INT, @ReceiptDues DECIMAL(18,2) = 0;

        SELECT @LastPaidMonthOrder = MAX(CASE WHEN d.MonthNo = 0 THEN -1 ELSE (d.MonthNo + 8) % 12 END)
        FROM @Matched m
        INNER JOIN V3M_FIN_DetInvoice d ON d.DetInvoiceId = m.DetInvoiceId
        WHERE m.PaidAmount > 0;

        SELECT @ReceiptDues = ISNULL(SUM(d.Amount - ISNULL(d.Concession, 0) - ISNULL(d.WaiveOff, 0) - ISNULL(d.ReceivedAmt, 0)), 0)
        FROM V3M_FIN_MstInvoice mi
        INNER JOIN V3M_FIN_DetInvoice d ON d.InvoiceId = mi.InvoiceId
        WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode
          AND mi.SessionId = @SessionId AND mi.StudentId = @StudentId
          AND mi.Ch_Status > 0
          AND d.Amount - ISNULL(d.Concession, 0) - ISNULL(d.WaiveOff, 0) - ISNULL(d.ReceivedAmt, 0) > 0
          AND CASE WHEN d.MonthNo = 0 THEN -1 ELSE (d.MonthNo + 8) % 12 END <= @LastPaidMonthOrder;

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
            dcn.Status       = CASE WHEN (dcn.Amount - dcn.Concession - ISNULL(dcn.WaiveOff, 0) - (ISNULL(dcn.ReceivedAmt, 0) + agg.TotalPaid)) <= 0 THEN 3 ELSE 2 END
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
            SELECT InvoiceId, SUM(Amount) - (SUM(Concession) + SUM(ReceivedAmt) + SUM(ISNULL(WaiveOff, 0))) AS Balance
            FROM V3M_FIN_DetInvoice
            WHERE InvoiceId IN (SELECT DISTINCT InvoiceId FROM @Matched)
            GROUP BY InvoiceId
        ) bal ON mcn.InvoiceId = bal.InvoiceId
        WHERE mcn.GroupCode = @GroupCode AND mcn.BranchCode = @BranchCode;

        --=================================================================
        -- Late fee: only when it is switched ON on Fee Collection (@LateFee > 0), also with a part payment
        --=================================================================
        DECLARE @LateFeeAmt DECIMAL(18,2) = 0;

        IF ISNULL(@LateFee, 0) > 0
        BEGIN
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

            -- the cash includes the late fee: it must not be saved without its invoice
            IF ISNULL(@LateFeeAmt, 0) <= 0
                THROW 50026, 'Late fee has changed or is already charged. Please search the student again and retry.', 1;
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
        -- Receipt Total / Balance (PreviousBalance + Total - Paid = Balance). @PaidAmount is the cash part; the late
        -- fee SP has already added the late fee to both PaidAmount and LateFee of this receipt.
        --=================================================================
        IF @NoReceipt = 0
            UPDATE V3M_FIN_StudentReceiptMaster
            SET PreviousBalance = ISNULL(@PreviousBalance, 0),
                TotalAmount     = @ReceiptDues + ISNULL(@LateFeeAmt, 0),
                Concession      = 0,   -- TotalAmount is already after concession
                Balance         = ISNULL(@PreviousBalance, 0) + @ReceiptDues - ISNULL(@PaidAmount, 0)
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
