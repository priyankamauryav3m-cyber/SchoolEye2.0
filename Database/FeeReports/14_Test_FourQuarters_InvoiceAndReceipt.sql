/*
    14 - TEST DATA: 4 quarters, invoice + receipt day by day, same entries as the screens make
    -------------------------------------------------------------------------------------------
      22-12-2026  Q1 invoice generated, paid (all dues - 1000)  -> outstanding 1000
      23-12-2026  Q2 invoice generated, paid (all dues - 1000)  -> outstanding 1000
      24-12-2026  Q3 invoice generated, paid (all dues - 1000)  -> outstanding 1000
      25-12-2026  Q4 invoice generated, everything paid + late fee -> outstanding 0

    How     : invoice  = Usp_GenerateStudentChallanForAllClassWithTemplate (Generate Invoice page, student-wise)
              receipt  = V3M_FIN_InsertCounterReceiptDetails (Fee Collection page; same values the page sends:
                         PaidAmount without late fee, Balance, ReceiptTotalAmount, PreviousBalance, oldest due first)
              late fee = only on the last day (all dues cleared), amount = dbo.V3M_FIN_CalculateLateFee on that date,
                         the save SP charges it, as on Fee Collection.
    Dates   : the SPs stamp GETDATE(). After every step the rows written in that step (invoice, invoice lines,
              fee head ledger, student ledger, receipt lines, liabilities, late fee invoice) are moved to that
              step's date; the time of day is kept. Receipt date / ledger TransDate already come from @ReceiptDate.
              Not moved: tables written inside V3M_FIN_GeneratedStudentCounterAdjustemntReceipt other than the
              receipt itself (cash book / journal), because that SP is not in the repo.
    Safety  : one transaction. @Commit = 0 (default) = dry run: everything is done, results are shown,
              then ROLLBACK. Set @Commit = 1 to keep the data. Any error -> ROLLBACK, nothing is kept.
    Needs   : no advance for the student (StudentBalance < 0 stops the script), Q1-Q4 not generated yet.
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @GroupCode     VARCHAR(10) = '01',
        @BranchCode    VARCHAR(10) = '01',
        @SessionId     BIGINT      = 1043,
        @StudentId     BIGINT      = 71,
        @PeriodType    VARCHAR(20) = 'Quarterly',
        @InvoiceTypeId INT         = 1,         -- 1 = Without Transport, 2 = Transport Only, 3 = With Transport
        @CreatedBy     VARCHAR(20) = 'V3M',     -- your user name
        @LeaveDue      DECIMAL(18,2) = 1000,    -- outstanding left after day 1-3
        @Commit        BIT = 0;                 -- 0 = dry run (rollback), 1 = keep

DECLARE @Steps TABLE (StepNo INT PRIMARY KEY, PeriodId INT, StepDate DATE, IsLast BIT);
INSERT INTO @Steps (StepNo, PeriodId, StepDate, IsLast) VALUES
    (1, 1, '2026-12-22', 0),
    (2, 2, '2026-12-23', 0),
    (3, 3, '2026-12-24', 0),
    (4, 4, '2026-12-25', 1);

CREATE TABLE #Log
(
    StepNo INT, StepDate DATE, InvoiceNo VARCHAR(50), InvoiceAmount DECIMAL(18,2),
    DuesBefore DECIMAL(18,2), LateFee DECIMAL(18,2), CashPaid DECIMAL(18,2),
    ReceiptNo VARCHAR(50), OutstandingAfter DECIMAL(18,2)
);

DECLARE @Heads dbo.FeeHeadDetailType;
DECLARE @StepNo INT = 1, @PeriodId INT, @StepDate DATE, @IsLast BIT, @T0 DATETIME, @T1 DATETIME,
        @ReceiptBalance DECIMAL(18,2), @ReceiptTotal DECIMAL(18,2),
        @Generated INT, @NewInvoiceId BIGINT, @NewInvoiceNo VARCHAR(50), @InvoiceAmount DECIMAL(18,2),
        @ClassCode VARCHAR(20), @SectionId INT, @PreviousBalance DECIMAL(18,2), @OpenDues DECIMAL(18,2),
        @DuesBefore DECIMAL(18,2), @LateFee DECIMAL(18,2), @PayDues DECIMAL(18,2),
        @ReceiptNo VARCHAR(50), @ReceiptId BIGINT, @RequestKey VARCHAR(50), @Shift INT, @Outstanding DECIMAL(18,2),
        @StudentIds VARCHAR(20) = CAST(@StudentId AS VARCHAR(20)), @DateText VARCHAR(10);

BEGIN TRY
    BEGIN TRANSACTION;

    SELECT @ClassCode = ClassCode, @SectionId = SectionId
    FROM vwStudentMiniDetails
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId;

    IF @ClassCode IS NULL
        THROW 50101, 'Student not found in this session.', 1;

    WHILE @StepNo <= 4
    BEGIN
        SELECT @PeriodId = PeriodId, @StepDate = StepDate, @IsLast = IsLast FROM @Steps WHERE StepNo = @StepNo;
        SET @T0 = DATEADD(MILLISECOND, -10, GETDATE());
        SET @Shift = DATEDIFF(DAY, CAST(GETDATE() AS DATE), @StepDate);
        SET @DateText = CONVERT(VARCHAR(10), @StepDate, 103);

        ------------------------------------------------------------------
        -- 1. invoice of the quarter (student-wise, as the Generate Invoice page)
        ------------------------------------------------------------------
        SET @Generated = 0;
        EXEC dbo.Usp_GenerateStudentChallanForAllClassWithTemplate
             @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionId = @SessionId,
             @PeriodType = @PeriodType, @PeriodIds = @PeriodId, @CreatedBy = @CreatedBy, @SocietyId = 0,
             @SelectedClasses = '', @StudentIds = @StudentIds, @InvoiceTypeId = @InvoiceTypeId,
             @InvoiceFor = NULL, @GeneratedCount = @Generated OUTPUT;

        IF @@TRANCOUNT = 0
            THROW 50102, 'Invoice generation rolled back (see Det_ExceptionDetails).', 1;

        SELECT TOP 1 @NewInvoiceId = InvoiceId, @NewInvoiceNo = InvoiceNo,
                     @InvoiceAmount = TotalAmount - TotalConcession
        FROM V3M_FIN_MstInvoice
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId
          AND StudentId = @StudentId AND PeriodId = @PeriodId AND InvType = @InvoiceTypeId
          AND Ch_Status > 0 AND CreatedDate >= @T0
        ORDER BY InvoiceId DESC;

        IF @Generated = 0 OR @NewInvoiceId IS NULL
            THROW 50103, 'Invoice was not generated (already generated, template not mapped or period type differs).', 1;

        ------------------------------------------------------------------
        -- 2. what Fee Collection shows for the student on that date
        ------------------------------------------------------------------
        SELECT @PreviousBalance = ISNULL((SELECT Balance FROM V3M_Fin_StudentBalance
                                          WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode
                                            AND SessionId = @SessionId AND StudentId = @StudentId AND IsValid = 1), 0);
        IF @PreviousBalance < 0
            THROW 50104, 'Student has an advance; this test script is for a student without advance.', 1;

        SELECT @OpenDues = ISNULL(SUM(d.Amount - d.Concession - ISNULL(d.WaiveOff, 0) - ISNULL(d.ReceivedAmt, 0)), 0)
        FROM V3M_FIN_DetInvoice d
        INNER JOIN V3M_FIN_MstInvoice mi ON mi.InvoiceId = d.InvoiceId
        WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode AND mi.SessionId = @SessionId
          AND mi.StudentId = @StudentId AND mi.Ch_Status IN (1, 2) AND mi.PeriodId <> 0
          AND (d.Amount - d.Concession - ISNULL(d.WaiveOff, 0) - ISNULL(d.ReceivedAmt, 0)) > 0;

        SET @DuesBefore = ISNULL(dbo.Fn_GetStudentBalance(@GroupCode, @BranchCode, @SessionId, @StudentId), 0);
        IF @DuesBefore < 0 SET @DuesBefore = 0;

        -- day 1-3: leave @LeaveDue, no late fee (it is charged only when every due is cleared)
        -- last day: everything + late fee of that date
        SET @LateFee = CASE WHEN @IsLast = 1
                            THEN dbo.V3M_FIN_CalculateLateFee(@GroupCode, @BranchCode, @SessionId, @StudentId,
                                                              CONVERT(VARCHAR(10), @StepDate, 120), '')
                            ELSE 0 END;
        SET @PayDues = CASE WHEN @IsLast = 1 THEN @OpenDues ELSE @OpenDues - @LeaveDue END;

        IF @PayDues <= 0
            THROW 50105, 'Nothing to pay on this step (dues are not more than the amount to leave).', 1;

        ------------------------------------------------------------------
        -- 3. fee head lines paid: oldest invoice / month first, fee head order inside (as Fee Collection)
        ------------------------------------------------------------------
        DELETE FROM @Heads;

        ;WITH Lines AS
        (
            SELECT d.DetInvoiceId, d.FeeHeadId, d.MonthNo, d.Amount, d.Concession, ISNULL(d.WaiveOff, 0) AS WaiveOff, d.[Status],
                   d.Amount - d.Concession - ISNULL(d.WaiveOff, 0) - ISNULL(d.ReceivedAmt, 0) AS OpenAmt,
                   ROW_NUMBER() OVER (ORDER BY mi.DueDate, mi.PeriodId, (d.MonthNo + 8) % 12, d.DisplayOrder, d.DetInvoiceId) AS Rn
            FROM V3M_FIN_DetInvoice d
            INNER JOIN V3M_FIN_MstInvoice mi ON mi.InvoiceId = d.InvoiceId
            WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode AND mi.SessionId = @SessionId
              AND mi.StudentId = @StudentId AND mi.Ch_Status IN (1, 2) AND mi.PeriodId <> 0
              AND (d.Amount - d.Concession - ISNULL(d.WaiveOff, 0) - ISNULL(d.ReceivedAmt, 0)) > 0
        ),
        Run AS
        (
            SELECT l.DetInvoiceId, l.FeeHeadId, l.MonthNo, l.Amount, l.Concession, l.WaiveOff, l.[Status], l.OpenAmt, l.Rn,
                   SUM(l.OpenAmt) OVER (ORDER BY l.Rn ROWS UNBOUNDED PRECEDING) - l.OpenAmt AS PaidBefore
            FROM Lines l
        )
        INSERT INTO @Heads (FeeHeadId, PaidAmount, LumpsumAmount, MonthNoCsv, FeeHeadAmount, Concession, Deduction,
                            StatusFlag, DetInvoiceId, AdjustAmount)
        SELECT r.FeeHeadId,
               CASE WHEN @PayDues - r.PaidBefore >= r.OpenAmt THEN r.OpenAmt ELSE @PayDues - r.PaidBefore END,
               r.Amount, CAST(r.MonthNo AS VARCHAR(10)), r.Amount, r.Concession, r.WaiveOff,
               CAST(r.[Status] AS VARCHAR(10)), r.DetInvoiceId, r.OpenAmt
        FROM Run r
        WHERE @PayDues - r.PaidBefore > 0;

        ------------------------------------------------------------------
        -- 4. receipt (cash), same values as Fee Collection sends
        ------------------------------------------------------------------
        SET @ReceiptNo = NULL; SET @ReceiptId = NULL;
        SET @RequestKey = CAST(NEWID() AS VARCHAR(36));
        -- receipt Balance = dues before - cash for the fee heads; Total = dues before + late fee charged now
        SET @ReceiptBalance = CASE WHEN @DuesBefore - @PayDues > 0 THEN @DuesBefore - @PayDues ELSE 0 END;
        SET @ReceiptTotal = @DuesBefore + @LateFee;

        EXEC dbo.V3M_FIN_InsertCounterReceiptDetails
             @StudentId = @StudentId, @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionId = @SessionId,
             @ClassCode = @ClassCode, @SectionId = @SectionId,
             @PaidAmount = @PayDues,                    -- fee heads only; the late fee SP adds the late fee
             @Balance = @ReceiptBalance,
             @ReceiptTotalAmount = @ReceiptTotal,
             @PaymentMode = 'Cash', @ChequeNo = '', @ChequeDate = NULL, @ChequeBank = '', @ChequeType = '',
             @LateFee = @LateFee,
             @PreviousBalance = @PreviousBalance,
             @Remark = 'Test entry', @SocietyId = 0, @CreatedBy = @CreatedBy,
             @ReceiptDate = @StepDate, @BankAccountId = 1, @BankBranch = '',
             @FeeHeadDetails = @Heads,
             @StudentReceiptNo = @ReceiptNo OUTPUT, @ReceiptId = @ReceiptId OUTPUT,
             @SkipReceiptWhenNoCash = 1, @RequestKey = @RequestKey;

        IF @@TRANCOUNT = 0 OR ISNULL(@ReceiptId, 0) = 0
            THROW 50106, 'Receipt was not saved.', 1;

        ------------------------------------------------------------------
        -- 5. rows written in this step get the step date (time of day kept)
        ------------------------------------------------------------------
        -- rows of this step only: written between @T0 and now (rows already moved to a later date are left alone)
        SET @T1 = DATEADD(MILLISECOND, 10, GETDATE());

        IF @Shift <> 0
        BEGIN
            UPDATE V3M_FIN_MstInvoice
            SET CreatedDate = CASE WHEN CreatedDate BETWEEN @T0 AND @T1 THEN DATEADD(DAY, @Shift, CreatedDate) ELSE CreatedDate END,
                TransDate   = CASE WHEN TransDate   BETWEEN @T0 AND @T1 THEN DATEADD(DAY, @Shift, TransDate)   ELSE TransDate END
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId
              AND StudentId = @StudentId AND (CreatedDate BETWEEN @T0 AND @T1 OR TransDate BETWEEN @T0 AND @T1);

            UPDATE d
            SET d.ReceivedDate = DATEADD(DAY, @Shift, d.ReceivedDate)
            FROM V3M_FIN_DetInvoice d
            INNER JOIN V3M_FIN_MstInvoice mi ON mi.InvoiceId = d.InvoiceId
            WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode AND mi.SessionId = @SessionId
              AND mi.StudentId = @StudentId AND d.ReceivedDate BETWEEN @T0 AND @T1;

            -- receipt rows already have TransDate = @ReceiptDate (step date, 00:00) and are left as they are
            UPDATE V3M_FIN_FeeHeadLedger
            SET TransDate    = CASE WHEN TransDate BETWEEN @T0 AND @T1 AND CAST(TransDate AS DATE) <> @StepDate
                                    THEN DATEADD(DAY, @Shift, TransDate) ELSE TransDate END,
                CreatedDate  = DATEADD(DAY, @Shift, CreatedDate),
                MonthNoInDue = MONTH(@StepDate)
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId
              AND RefType = 'STUDENT' AND RefId = @StudentId AND CreatedDate BETWEEN @T0 AND @T1;

            UPDATE V3M_FIN_StudentLedger
            SET TransactionDate = CASE WHEN TransactionDate BETWEEN @T0 AND @T1 AND CAST(TransactionDate AS DATE) <> @StepDate
                                       THEN DATEADD(DAY, @Shift, TransactionDate) ELSE TransactionDate END,
                CreatedDate     = CASE WHEN CreatedDate BETWEEN @T0 AND @T1 THEN DATEADD(DAY, @Shift, CreatedDate) ELSE CreatedDate END,
                Narration       = REPLACE(Narration, '/dated:' + CONVERT(VARCHAR(10), GETDATE(), 103), '/dated:' + @DateText)
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId
              AND StudentId = @StudentId AND (CreatedDate BETWEEN @T0 AND @T1 OR TransactionDate BETWEEN @T0 AND @T1);

            UPDATE rd
            SET rd.CreatedDate = DATEADD(DAY, @Shift, rd.CreatedDate)
            FROM V3M_FIN_StudentReceiptDetail rd
            WHERE rd.GroupCode = @GroupCode AND rd.BranchCode = @BranchCode
              AND rd.ReceiptId = @ReceiptId AND rd.CreatedDate BETWEEN @T0 AND @T1;

            UPDATE V3M_FIN_StudentLibilities
            SET [Date] = DATEADD(DAY, @Shift, [Date])
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode
              AND StudentId = @StudentId AND [Date] BETWEEN @T0 AND @T1;
        END

        ------------------------------------------------------------------
        -- 6. log
        ------------------------------------------------------------------
        SELECT @Outstanding = ISNULL(SUM(d.Amount - d.Concession - ISNULL(d.WaiveOff, 0) - ISNULL(d.ReceivedAmt, 0)), 0)
        FROM V3M_FIN_DetInvoice d
        INNER JOIN V3M_FIN_MstInvoice mi ON mi.InvoiceId = d.InvoiceId
        WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode AND mi.SessionId = @SessionId
          AND mi.StudentId = @StudentId AND mi.Ch_Status > 0;

        INSERT INTO #Log (StepNo, StepDate, InvoiceNo, InvoiceAmount, DuesBefore, LateFee, CashPaid, ReceiptNo, OutstandingAfter)
        VALUES (@StepNo, @StepDate, @NewInvoiceNo, @InvoiceAmount, @OpenDues, @LateFee, @PayDues + @LateFee, @ReceiptNo, @Outstanding);

        SET @NewInvoiceId = NULL;
        SET @StepNo = @StepNo + 1;
    END

    ------------------------------------------------------------------
    -- results
    ------------------------------------------------------------------
    SELECT StepNo, StepDate, InvoiceNo, InvoiceAmount, DuesBefore, LateFee, CashPaid, ReceiptNo, OutstandingAfter
    FROM #Log ORDER BY StepNo;

    SELECT mi.InvoiceId, mi.InvoiceNo, mi.PeriodId, mi.DueDate, mi.CreatedDate, mi.TotalAmount, mi.TotalConcession,
           mi.ReceivedAmount, mi.Ch_Status, mi.Narration
    FROM V3M_FIN_MstInvoice mi
    WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode AND mi.SessionId = @SessionId AND mi.StudentId = @StudentId
    ORDER BY mi.InvoiceId;

    SELECT rm.ReceiptId, rm.ReceiptNo, rm.CreatedDate, rm.TotalAmount, rm.PaidAmount, rm.LateFee, rm.Balance, rm.Valid
    FROM V3M_FIN_StudentReceiptMaster rm
    WHERE rm.GroupCode = @GroupCode AND rm.BranchCode = @BranchCode AND rm.SessionId = @SessionId AND rm.StudentId = @StudentId
    ORDER BY rm.ReceiptId;

    SELECT l.TransDate, l.CreatedDate, l.TransType, l.HeadId, l.Amount, l.InvoiceId, l.ReceiptId, l.Narration
    FROM V3M_FIN_FeeHeadLedger l
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionId = @SessionId
      AND l.RefType = 'STUDENT' AND l.RefId = @StudentId
    ORDER BY l.TransDate, l.CreatedDate;

    IF @Commit = 1
    BEGIN
        COMMIT TRANSACTION;
        PRINT 'Saved (COMMIT).';
    END
    ELSE
    BEGIN
        ROLLBACK TRANSACTION;
        PRINT 'Dry run: nothing saved (ROLLBACK). Set @Commit = 1 to keep.';
    END
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;
    SELECT StepNo, StepDate, InvoiceNo, InvoiceAmount, DuesBefore, LateFee, CashPaid, ReceiptNo, OutstandingAfter
    FROM #Log ORDER BY StepNo;
    PRINT 'Stopped at step ' + CAST(@StepNo AS VARCHAR(5)) + ': ' + ERROR_MESSAGE() + ' - nothing saved.';
END CATCH

DROP TABLE IF EXISTS #Log;
