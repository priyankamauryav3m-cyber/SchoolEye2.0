/*
    ROLLBACK of 05 (14-12-2026): puts back V3M_FIN_InsertLateFeeForReceipt and V3M_FIN_InsertCounterReceiptDetails
    exactly as they were before 05 (taken from the database copy synced from live; same as 03_..._DuesFromServer.sql).
    Run the API rollback first (old API does not send @SkipReceiptWhenNoCash), or this together with it.
    Order: InsertCounterReceiptDetails first (it calls the late fee SP), then InsertLateFeeForReceipt.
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
    @ReceiptId        BIGINT OUTPUT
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

        BEGIN TRANSACTION;

        -- dues of the student before this receipt (open invoices + student balance), read inside the transaction
        DECLARE @DuesBefore DECIMAL(18,2) = ISNULL(dbo.Fn_GetStudentBalance(@GroupCode, @BranchCode, @SessionId, @StudentId), 0);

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

        --=================================================================
        -- Receipt detail
        --=================================================================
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

        EXEC dbo.V3M_FIN_InsertLateFeeForReceipt
             @GroupCode     = @GroupCode,
             @BranchCode    = @BranchCode,
             @ReceiptId     = @ReceiptId,
             @CreatedBy     = @CreatedBy,
             @LateFeeFromUI = @LateFee,
             @LateFeeAmount = @LateFeeAmt OUTPUT;

        --=================================================================
        -- Fee head ledger (RECV)
        --=================================================================
        INSERT INTO V3M_FIN_FeeHeadLedger
            (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType,
             Narration, IsValid, InvoiceId, TransDate, TransBy, CreatedDate, ReceiptId, IsReceiptOnline, CrDr, EnteredVia, SessionId)
        SELECT @GroupCode, @BranchCode, @SessionId, m.FeeHeadId, m.MonthNo, MONTH(GETDATE()), @SessionId, -m.PaidAmount, 'STUDENT', @StudentId, 'RECV',
               'Receipt for Month No - ' + CAST(m.MonthNo AS VARCHAR), 1, m.InvoiceId, @ReceiptDate, @CreatedBy, GETDATE(), @ReceiptId, 0, 'CR',
               'Pro_V3M_FIN_InsertCounterReceiptDetails', @SessionId
        FROM @Matched m;

        --=================================================================
        -- Refundable liabilities
        --=================================================================
        INSERT INTO V3M_FIN_StudentLibilities (StudentId, HeadId, Amount, Date, Session, ReceiptNo, PaidStatus, GroupCode, BranchCode, CreatedBy, Remarks)
        SELECT @StudentId, m.FeeHeadId, m.PaidAmount, GETDATE(), @SessionId, @StudentReceiptNo, 1, @GroupCode, @BranchCode, @CreatedBy, 'Student Receipt'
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


CREATE OR ALTER PROCEDURE [dbo].[V3M_FIN_InsertLateFeeForReceipt]
    @GroupCode        VARCHAR(10),
    @BranchCode       VARCHAR(10),
    @ReceiptId        BIGINT,
    @CreatedBy        VARCHAR(20),
    @LateFeeFromUI    DECIMAL(18,2) = 0,         -- > 0: yahi amount lagega; 0: SP khud calculate karega
    @LateFeeHeadId    INT = NULL,                -- fallback: template mein head na mile to
    @LateFeeAmount    DECIMAL(18,2) = 0 OUTPUT,  -- kitni late fee lagi
    @LateFeeInvoiceId BIGINT = 0 OUTPUT          -- late fee ka naya invoice
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @LateFeeAmount = 0;
    SET @LateFeeInvoiceId = 0;
    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;

    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION;

        ------------------------------------------------------------------
        -- 1. Receipt ki details
        ------------------------------------------------------------------
        DECLARE @StudentId BIGINT, @SessionId BIGINT, @ClassCode VARCHAR(20), @ReceiptNo VARCHAR(50),
                @ReceiptDate DATE, @PaymentMode VARCHAR(10), @ChequeNo VARCHAR(50), @SocietyId INT;

        SELECT @StudentId   = StudentId,   @SessionId   = SessionId,  @ClassCode = ClassCode,
               @ReceiptNo   = ReceiptNo,   @ReceiptDate = CAST(CreatedDate AS DATE),
               @PaymentMode = PaymentMode, @ChequeNo    = ISNULL(ChequeNo, ''), @SocietyId = ISNULL(SocietyId, 0)
        FROM V3M_FIN_StudentReceiptMaster
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;

        IF @StudentId IS NULL
        BEGIN
            IF @OwnTran = 1 COMMIT TRANSACTION;
            RETURN 0;
        END

        ------------------------------------------------------------------
        -- 2. GATE: student ka koi bhi invoice unpaid (1) ya partial (2) hai to late fee abhi nahi
        ------------------------------------------------------------------
        IF EXISTS (SELECT 1 FROM V3M_FIN_MstInvoice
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
                   CAST(mi.DueDate AS DATE) AS DueDate, lp.LastPaidDate
            FROM V3M_FIN_MstInvoice mi
            CROSS APPLY
            (
                SELECT MAX(CAST(rm.CreatedDate AS DATE)) AS LastPaidDate
                FROM V3M_FIN_StudentReceiptDetail rd
                INNER JOIN V3M_FIN_StudentReceiptMaster rm
                    ON rm.ReceiptId = rd.ReceiptId AND rm.Valid = 1
                WHERE rd.InvoiceId = mi.InvoiceId AND rd.Valid = 1
                  AND rd.GroupCode = @GroupCode AND rd.BranchCode = @BranchCode
            ) lp
            WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode
              AND mi.StudentId = @StudentId AND mi.SessionId = @SessionId
              AND mi.Ch_Status = 3
              AND mi.PeriodId <> 0
              AND lp.LastPaidDate IS NOT NULL
              AND CAST(mi.DueDate AS DATE) < lp.LastPaidDate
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
        -- 7. Receipt detail + receipt master
        ------------------------------------------------------------------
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

        ------------------------------------------------------------------
        -- 8. Student ledger: charge (+) aur received (-), net 0
        ------------------------------------------------------------------
        DECLARE @NegLateFee DECIMAL(18,2) = -@LateFeeAmount;

        EXEC V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @InvoiceNo,
             'Late Fee', 'Late Fee Fine', @LateFeeAmount, '', '', @ReceiptDate, @CreatedBy, @Result OUTPUT;

        EXEC V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @ReceiptNo,
             'Late Fee Received', 'Late Fee received in receipt', @NegLateFee, @PaymentMode, @ChequeNo,
             @ReceiptDate, @CreatedBy, @Result OUTPUT;

        ------------------------------------------------------------------
        -- 9. Fee head ledger: LF DR (+) aur LF CR (-)
        ------------------------------------------------------------------
        INSERT INTO V3M_FIN_FeeHeadLedger
            (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount,
             RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, ReceiptId,
             IsReceiptOnline, CrDr, EnteredVia, CreatedDate, SessionId)
        SELECT @GroupCode, @BranchCode, @SessionId, lf.LateFeeHeadId, @MonthNo, MONTH(@Now), @SessionId, lf.LateFee,
               'STUDENT', @StudentId, 'LF', 'Late Fee for Invoice ' + lf.ParentInvoiceNo, 1, @LateFeeInvoiceId,
               @ReceiptDate, @CreatedBy, @ReceiptId, 0, 'DR', 'Pro_V3M_FIN_InsertLateFeeForReceipt', @Now, @SessionId
        FROM #LF lf
        UNION ALL
        SELECT @GroupCode, @BranchCode, @SessionId, lf.LateFeeHeadId, @MonthNo, MONTH(@Now), @SessionId, -lf.LateFee,
               'STUDENT', @StudentId, 'LF', 'Late Fee received - Receipt ' + @ReceiptNo, 1, @LateFeeInvoiceId,
               @ReceiptDate, @CreatedBy, @ReceiptId, 0, 'CR', 'Pro_V3M_FIN_InsertLateFeeForReceipt', @Now, @SessionId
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
