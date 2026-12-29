/* =====================================================================
   SchoolEye 2.0 - FeeMgt posting procedures (run after 04)
   Every public Usp_FEE_* procedure:
     - is idempotent on @IdempotencyKey (replay returns the first result)
     - runs in one transaction with XACT_ABORT ON and locks the student's
       FEE_StudentBalance row first (serialises postings per student)
     - writes FeeHeadLedger, Student Ledger, Advance Ledger and GL for the
       same FinancialEventId, then posts the journal (trigger checks balance)
     - returns @ResultCode: 0 = success, 1 = business rule refused,
       2 = system error  (ASSUMPTION: SchoolEye 0/1/2 convention)
   Business-rule errors use numbers 52000-52999 (schema triggers 51000-51999).
   Internal helpers are named Usp_FEE_Int_* and are never called by the API.
   NOTE: EXEC arguments must be variables or constants, so every derived
         value is computed into a variable first.
   ===================================================================== */
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* =====================================================================
   A. Internal helpers
   ===================================================================== */

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_NewEvent
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @EventType VARCHAR(30),
    @SourceDocumentType VARCHAR(30), @SourceDocumentId BIGINT, @StudentNo VARCHAR(20),
    @TransDate DATE, @ReasonCode VARCHAR(40), @Remarks NVARCHAR(500), @IdempotencyKey VARCHAR(120),
    @MakerId VARCHAR(50), @CheckerId VARCHAR(50), @EnteredVia VARCHAR(100),
    @FinancialEventId BIGINT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF @CheckerId IS NOT NULL AND @CheckerId = @MakerId
        THROW 52001, N'The approver must be a different user from the maker.', 1;
    SET @FinancialEventId = NEXT VALUE FOR dbo.SEQ_FEE_FinancialEvent;
    INSERT dbo.FEE_FinancialEvent (FinancialEventId, GroupCode, BranchCode, SessionFor, EventType, SourceDocumentType, SourceDocumentId,
        StudentNo, TransDate, PostingDate, ReasonCode, Remarks, IdempotencyKey, MakerId, CheckerId, ApprovedAtUtc, EnteredVia)
    VALUES (@FinancialEventId, @GroupCode, @BranchCode, @SessionFor, @EventType, @SourceDocumentType, @SourceDocumentId,
        @StudentNo, @TransDate, @TransDate, @ReasonCode, @Remarks, @IdempotencyKey, @MakerId, @CheckerId,
        CASE WHEN @CheckerId IS NULL THEN NULL ELSE SYSUTCDATETIME() END, ISNULL(@EnteredVia, 'API/FeeMgt'));
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_LockStudent
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.FEE_StudentBalance WITH (UPDLOCK, HOLDLOCK)
                   WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND StudentNo = @StudentNo)
        INSERT dbo.FEE_StudentBalance (GroupCode, BranchCode, SessionFor, StudentNo, ReceivableBalance, AdvanceBalance)
        VALUES (@GroupCode, @BranchCode, @SessionFor, @StudentNo, 0, 0);
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_NewJournal
    @FinancialEventId BIGINT, @Memo NVARCHAR(200), @PostingDate DATE = NULL, @GLJournalId BIGINT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @GLJournalId = NEXT VALUE FOR dbo.SEQ_FEE_GLJournal;
    INSERT dbo.FEE_GLJournal (GLJournalId, JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status)
    SELECT @GLJournalId,
           CONCAT('JV/', RIGHT(LEFT(e.SessionFor, 4), 2), RIGHT(e.SessionFor, 2), '/', @GLJournalId),
           e.GroupCode, e.BranchCode, e.SessionFor, COALESCE(@PostingDate, e.PostingDate), e.FinancialEventId, @Memo, 'DRAFT'
    FROM dbo.FEE_FinancialEvent e WHERE e.FinancialEventId = @FinancialEventId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_JLine
    @GLJournalId BIGINT, @AccountCode VARCHAR(20), @Debit DECIMAL(12,2) = 0, @Credit DECIMAL(12,2) = 0,
    @StudentNo VARCHAR(20) = NULL, @HeadId INT = NULL, @MonthNoFor TINYINT = NULL, @Narration NVARCHAR(200) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @GLJournalId IS NULL OR (ISNULL(@Debit, 0) = 0 AND ISNULL(@Credit, 0) = 0) RETURN;
    INSERT dbo.FEE_GLJournalLine (GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration)
    SELECT @GLJournalId, ISNULL(MAX(LineNumber), 0) + 1, @AccountCode, ISNULL(@Debit, 0), ISNULL(@Credit, 0), @StudentNo, @HeadId, @MonthNoFor, @Narration
    FROM dbo.FEE_GLJournalLine WHERE GLJournalId = @GLJournalId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_PostJournal
    @GLJournalId BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    IF @GLJournalId IS NULL RETURN;
    IF NOT EXISTS (SELECT 1 FROM dbo.FEE_GLJournalLine WHERE GLJournalId = @GLJournalId)
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.FEE_FeeHeadLedger WHERE GLJournalId = @GLJournalId)
            DELETE dbo.FEE_GLJournal WHERE GLJournalId = @GLJournalId AND Status = 'DRAFT';
        RETURN;
    END;
    UPDATE dbo.FEE_GLJournal SET Status = 'POSTED', PostedAtUtc = SYSUTCDATETIME()
    WHERE GLJournalId = @GLJournalId AND Status = 'DRAFT';
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_FHL
    @FinancialEventId BIGINT, @GLJournalId BIGINT = NULL, @StudentNo VARCHAR(20) = NULL,
    @Bucket VARCHAR(4), @HeadId INT = NULL, @MonthNoFor TINYINT = NULL, @Amount DECIMAL(12,2), @CrDr CHAR(2),
    @TransType VARCHAR(30), @Narration NVARCHAR(500) = NULL, @ChallanId BIGINT = NULL, @ReceiptId BIGINT = NULL,
    @AllocationId BIGINT = NULL, @AdvanceTxnId BIGINT = NULL, @AmendmentId BIGINT = NULL, @RevisionId BIGINT = NULL,
    @ReversalOfTransId BIGINT = NULL, @TransDate DATE = NULL, @SourceLineId BIGINT = NULL, @TransId BIGINT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF ISNULL(@Amount, 0) <= 0 RETURN;
    SET @TransId = NEXT VALUE FOR dbo.SEQ_FEE_FeeHeadLedger;
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId,
        TransType, Narration, IsValid, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId,
        SourceLineId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode)
    SELECT @TransId, e.GroupCode, e.BranchCode, @Bucket, ISNULL(@HeadId, 0), ISNULL(@MonthNoFor, 0), e.SessionFor, @Amount, @CrDr, 'STUDENT',
        COALESCE(@StudentNo, e.StudentNo), @TransType, @Narration, 1, @ChallanId, COALESCE(@TransDate, e.TransDate), e.MakerId, e.EnteredVia,
        e.FinancialEventId, e.SourceDocumentType, e.SourceDocumentId, @SourceLineId, @ReceiptId, @AllocationId, @AdvanceTxnId, @AmendmentId,
        @RevisionId, @ReversalOfTransId, @GLJournalId, e.PostingDate, e.CheckerId, e.ReasonCode
    FROM dbo.FEE_FinancialEvent e WHERE e.FinancialEventId = @FinancialEventId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_SL
    @FinancialEventId BIGINT, @StudentNo VARCHAR(20) = NULL, @SubAccount CHAR(3), @CrDr CHAR(2), @Amount DECIMAL(12,2),
    @ChallanId BIGINT = NULL, @ReceiptId BIGINT = NULL, @Narration NVARCHAR(300)
AS
BEGIN
    SET NOCOUNT ON;
    IF ISNULL(@Amount, 0) <= 0 RETURN;
    DECLARE @G INT, @B INT, @S VARCHAR(9), @Std VARCHAR(20), @TransDate DATE, @PostingDate DATE, @Before DECIMAL(12,2), @After DECIMAL(12,2);
    SELECT @G = GroupCode, @B = BranchCode, @S = SessionFor, @Std = COALESCE(@StudentNo, StudentNo), @TransDate = TransDate, @PostingDate = PostingDate
    FROM dbo.FEE_FinancialEvent WHERE FinancialEventId = @FinancialEventId;

    EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @StudentNo = @Std;
    SELECT @Before = CASE WHEN @SubAccount = 'RCV' THEN ReceivableBalance ELSE AdvanceBalance END
    FROM dbo.FEE_StudentBalance WITH (UPDLOCK)
    WHERE GroupCode = @G AND BranchCode = @B AND SessionFor = @S AND StudentNo = @Std;

    SET @After = @Before + CASE WHEN (@SubAccount = 'RCV' AND @CrDr = 'DR') OR (@SubAccount = 'ADV' AND @CrDr = 'CR') THEN @Amount ELSE -@Amount END;

    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter,
        ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate)
    VALUES (@G, @B, @S, @Std, @SubAccount, @CrDr, @Amount, @Before, @After, @ChallanId, @ReceiptId, @Narration, @FinancialEventId, @TransDate, @PostingDate);

    IF @SubAccount = 'RCV'
        UPDATE dbo.FEE_StudentBalance SET ReceivableBalance = @After, LastFinancialEventId = @FinancialEventId, UpdatedAtUtc = SYSUTCDATETIME()
        WHERE GroupCode = @G AND BranchCode = @B AND SessionFor = @S AND StudentNo = @Std;
    ELSE
        UPDATE dbo.FEE_StudentBalance SET AdvanceBalance = @After, LastFinancialEventId = @FinancialEventId, UpdatedAtUtc = SYSUTCDATETIME()
        WHERE GroupCode = @G AND BranchCode = @B AND SessionFor = @S AND StudentNo = @Std;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_NewLot
    @FinancialEventId BIGINT, @StudentNo VARCHAR(20), @SourceReceiptId BIGINT, @OriginType VARCHAR(20),
    @ProvenanceChallanId BIGINT = NULL, @ProvenanceHeadId INT = NULL, @ProvenanceMonthNo TINYINT = NULL,
    @Amount DECIMAL(12,2), @LotId BIGINT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF ISNULL(@Amount, 0) <= 0 THROW 52002, N'An advance lot must have a positive amount.', 1;
    SET @LotId = NEXT VALUE FOR dbo.SEQ_FEE_AdvanceLot;
    INSERT dbo.FEE_AdvanceLot (LotId, GroupCode, BranchCode, SessionFor, StudentNo, SourceReceiptId, OriginType, ProvenanceChallanId,
        ProvenanceHeadId, ProvenanceMonthNo, OriginalAmount, RemainingAmount, CreatedFinancialEventId)
    SELECT @LotId, e.GroupCode, e.BranchCode, e.SessionFor, @StudentNo, @SourceReceiptId, @OriginType, @ProvenanceChallanId,
        @ProvenanceHeadId, @ProvenanceMonthNo, @Amount, @Amount, @FinancialEventId
    FROM dbo.FEE_FinancialEvent e WHERE e.FinancialEventId = @FinancialEventId;
END;
GO

/* Posts the CR side of a new lot: Advance Ledger, FHL ADV row, Student Ledger ADV, GL Cr 2100. */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_AdvanceCreditPost
    @FinancialEventId BIGINT, @GLJournalId BIGINT = NULL, @LotId BIGINT, @TransType VARCHAR(30),
    @ReleaseId BIGINT = NULL, @TransferId BIGINT = NULL, @Narration NVARCHAR(300) = NULL, @WithSL BIT = 1,
    @AdvanceTxnId BIGINT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @G INT, @B INT, @S VARCHAR(9), @Std VARCHAR(20), @Amt DECIMAL(12,2), @Rcpt BIGINT, @PCh BIGINT, @PHead INT, @PMon TINYINT,
            @Before DECIMAL(12,2), @After DECIMAL(12,2), @TransDate DATE;
    SELECT @G = l.GroupCode, @B = l.BranchCode, @S = l.SessionFor, @Std = l.StudentNo, @Amt = l.OriginalAmount, @Rcpt = l.SourceReceiptId,
           @PCh = l.ProvenanceChallanId, @PHead = l.ProvenanceHeadId, @PMon = l.ProvenanceMonthNo
    FROM dbo.FEE_AdvanceLot l WHERE l.LotId = @LotId;
    SELECT @TransDate = TransDate FROM dbo.FEE_FinancialEvent WHERE FinancialEventId = @FinancialEventId;

    SELECT @Before = ISNULL(SUM(RemainingAmount), 0) - @Amt FROM dbo.FEE_AdvanceLot
    WHERE GroupCode = @G AND BranchCode = @B AND SessionFor = @S AND StudentNo = @Std;
    SET @After = @Before + @Amt;

    SET @AdvanceTxnId = NEXT VALUE FOR dbo.SEQ_FEE_AdvanceLedger;
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType,
        AvailableBefore, AvailableAfter, SourceReceiptId, ReleaseId, TransferId, FinancialEventId, TransDate, Narration)
    VALUES (@AdvanceTxnId, @G, @B, @S, @Std, @LotId, 'CR', @Amt, @TransType, @Before, @After, @Rcpt, @ReleaseId, @TransferId,
        @FinancialEventId, @TransDate, @Narration);

    EXEC dbo.Usp_FEE_Int_FHL @FinancialEventId = @FinancialEventId, @GLJournalId = @GLJournalId, @StudentNo = @Std, @Bucket = 'ADV',
        @HeadId = @PHead, @MonthNoFor = @PMon, @Amount = @Amt, @CrDr = 'CR', @TransType = @TransType, @Narration = @Narration,
        @ChallanId = @PCh, @ReceiptId = @Rcpt, @AdvanceTxnId = @AdvanceTxnId;
    IF @WithSL = 1
        EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @StudentNo = @Std, @SubAccount = 'ADV', @CrDr = 'CR', @Amount = @Amt,
            @ReceiptId = @Rcpt, @Narration = @Narration;
    EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @GLJournalId, @AccountCode = '2100', @Credit = @Amt, @StudentNo = @Std, @Narration = @Narration;
END;
GO

/* Consumes part of a lot: Advance Ledger DR, lot remaining, FHL ADV DR, Student Ledger ADV DR, GL Dr 2100. */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_AdvanceDebitPost
    @FinancialEventId BIGINT, @GLJournalId BIGINT = NULL, @LotId BIGINT, @Amount DECIMAL(12,2), @TransType VARCHAR(30),
    @AllocationId BIGINT = NULL, @RefundId BIGINT = NULL, @TransferId BIGINT = NULL,
    @HeadId INT = NULL, @MonthNoFor TINYINT = NULL, @ChallanId BIGINT = NULL, @Narration NVARCHAR(300) = NULL, @WithSL BIT = 1,
    @AdvanceTxnId BIGINT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @G INT, @B INT, @S VARCHAR(9), @Std VARCHAR(20), @Rem DECIMAL(12,2), @Rcpt BIGINT, @Before DECIMAL(12,2), @TransDate DATE, @msg NVARCHAR(400);
    SELECT @G = GroupCode, @B = BranchCode, @S = SessionFor, @Std = StudentNo, @Rem = RemainingAmount, @Rcpt = SourceReceiptId
    FROM dbo.FEE_AdvanceLot WITH (UPDLOCK) WHERE LotId = @LotId;
    IF @Rem IS NULL OR @Rem < @Amount
    BEGIN
        SET @msg = CONCAT(N'Advance lot ', @LotId, N' has only ', ISNULL(@Rem, 0), N' available; ', @Amount, N' was requested.');
        THROW 52010, @msg, 1;
    END;
    SELECT @TransDate = TransDate FROM dbo.FEE_FinancialEvent WHERE FinancialEventId = @FinancialEventId;
    SELECT @Before = ISNULL(SUM(RemainingAmount), 0) FROM dbo.FEE_AdvanceLot
    WHERE GroupCode = @G AND BranchCode = @B AND SessionFor = @S AND StudentNo = @Std;

    SET @AdvanceTxnId = NEXT VALUE FOR dbo.SEQ_FEE_AdvanceLedger;
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType,
        AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, RefundId, TransferId, FinancialEventId, TransDate, Narration)
    VALUES (@AdvanceTxnId, @G, @B, @S, @Std, @LotId, 'DR', @Amount, @TransType, @Before, @Before - @Amount, @Rcpt, @AllocationId,
        @RefundId, @TransferId, @FinancialEventId, @TransDate, @Narration);
    UPDATE dbo.FEE_AdvanceLot SET RemainingAmount = RemainingAmount - @Amount WHERE LotId = @LotId;

    EXEC dbo.Usp_FEE_Int_FHL @FinancialEventId = @FinancialEventId, @GLJournalId = @GLJournalId, @StudentNo = @Std, @Bucket = 'ADV',
        @HeadId = @HeadId, @MonthNoFor = @MonthNoFor, @Amount = @Amount, @CrDr = 'DR', @TransType = @TransType, @Narration = @Narration,
        @ChallanId = @ChallanId, @ReceiptId = @Rcpt, @AllocationId = @AllocationId, @AdvanceTxnId = @AdvanceTxnId;
    IF @WithSL = 1
        EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @StudentNo = @Std, @SubAccount = 'ADV', @CrDr = 'DR', @Amount = @Amount,
            @ChallanId = @ChallanId, @ReceiptId = @Rcpt, @Narration = @Narration;
    EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @GLJournalId, @AccountCode = '2100', @Debit = @Amount, @StudentNo = @Std, @Narration = @Narration;
END;
GO

/* Creates an allocation of receipt money or advance to one challan line: allocation row, FHL HEAD CR, SL RCV CR, GL Cr 1200. */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_Allocate
    @FinancialEventId BIGINT, @GLJournalId BIGINT = NULL, @FundingType VARCHAR(8), @ReceiptId BIGINT = NULL, @LotId BIGINT = NULL,
    @AdjustmentId BIGINT = NULL, @ChallanLineId BIGINT, @Amount DECIMAL(12,2), @Kind VARCHAR(8) = 'ALLOC',
    @ReallocatedFromAllocationId BIGINT = NULL, @WithSL BIT = 1, @AllocationId BIGINT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @ChallanId BIGINT, @Status VARCHAR(12), @Std VARCHAR(20), @G INT, @B INT, @Head INT, @Mon TINYINT, @Curr DECIMAL(12,2),
            @Active DECIMAL(12,2), @TT VARCHAR(30), @Rcpt BIGINT, @ChallanNo VARCHAR(30), @Narr NVARCHAR(300), @msg NVARCHAR(400);
    SELECT @ChallanId = c.ChallanId, @Status = c.Status, @Std = c.StudentNo, @G = c.GroupCode, @B = c.BranchCode, @ChallanNo = c.ChallanNo,
           @Head = cl.HeadId, @Mon = cl.MonthNoFor, @Curr = cl.CurrentAmount
    FROM dbo.FEE_ChallanLine cl JOIN dbo.FEE_Challan c ON c.ChallanId = cl.ChallanId WHERE cl.ChallanLineId = @ChallanLineId;
    IF @ChallanId IS NULL THROW 52011, N'Challan line not found.', 1;
    IF @Status = 'CANCELLED' THROW 52011, N'Cannot allocate to a cancelled challan.', 1;
    SELECT @Active = ISNULL(SUM(ActiveAmount), 0) FROM dbo.vw_FEE_AllocationActive WHERE ChallanLineId = @ChallanLineId;
    IF ISNULL(@Amount, 0) <= 0 OR @Amount > @Curr - @Active
    BEGIN
        SET @msg = CONCAT(N'Line ', @ChallanLineId, N' of ', @ChallanNo, N' has ', @Curr - @Active, N' outstanding; cannot allocate ', @Amount, N'.');
        THROW 52012, @msg, 1;
    END;
    SET @Rcpt = @ReceiptId;
    IF @FundingType = 'ADVANCE' SELECT @Rcpt = SourceReceiptId FROM dbo.FEE_AdvanceLot WHERE LotId = @LotId;
    SET @TT = CASE WHEN @Kind = 'REALLOC' THEN 'RECV_REALLOC' WHEN @FundingType = 'RECEIPT' THEN 'RECV_ALLOC' ELSE 'ADV_ALLOC' END;
    SET @Narr = CASE WHEN @FundingType = 'RECEIPT' THEN CONCAT(N'Receipt applied to ', @ChallanNo) ELSE CONCAT(N'Advance applied to ', @ChallanNo) END;

    SET @AllocationId = NEXT VALUE FOR dbo.SEQ_FEE_Allocation;
    INSERT dbo.FEE_Allocation (AllocationId, GroupCode, BranchCode, StudentNo, FundingType, ReceiptId, SourceLotId, AdvanceAdjustmentId,
        ChallanId, ChallanLineId, HeadId, MonthNoFor, Amount, AllocationKind, ReallocatedFromAllocationId, FinancialEventId)
    VALUES (@AllocationId, @G, @B, @Std, @FundingType, CASE WHEN @FundingType = 'RECEIPT' THEN @ReceiptId END,
        CASE WHEN @FundingType = 'ADVANCE' THEN @LotId END, @AdjustmentId, @ChallanId, @ChallanLineId, @Head, @Mon, @Amount, @Kind,
        @ReallocatedFromAllocationId, @FinancialEventId);

    EXEC dbo.Usp_FEE_Int_FHL @FinancialEventId = @FinancialEventId, @GLJournalId = @GLJournalId, @StudentNo = @Std, @Bucket = 'HEAD',
        @HeadId = @Head, @MonthNoFor = @Mon, @Amount = @Amount, @CrDr = 'CR', @TransType = @TT, @Narration = @Narr, @ChallanId = @ChallanId,
        @ReceiptId = @Rcpt, @AllocationId = @AllocationId, @SourceLineId = @ChallanLineId;
    IF @WithSL = 1
        EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @StudentNo = @Std, @SubAccount = 'RCV', @CrDr = 'CR', @Amount = @Amount,
            @ChallanId = @ChallanId, @ReceiptId = @Rcpt, @Narration = @Narr;
    EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @GLJournalId, @AccountCode = '1200', @Credit = @Amount, @StudentNo = @Std, @Narration = @Narr;
END;
GO

/* Releases part or all of one allocation. @ToAdvance = 1 credits a new advance lot (keeps fee-head provenance);
   @ToAdvance = 0 is used for reallocation and for money that was never received (amount correction / dishonour). */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_Release
    @FinancialEventId BIGINT, @GLJournalId BIGINT = NULL, @AllocationId BIGINT, @Amount DECIMAL(12,2), @ReleaseType VARCHAR(20),
    @ToAdvance BIT, @WithSL BIT = 1, @ReleaseId BIGINT = NULL OUTPUT, @LotId BIGINT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Std VARCHAR(20), @Fund VARCHAR(8), @Rcpt BIGINT, @SrcLot BIGINT, @ChallanId BIGINT, @Head INT, @Mon TINYINT, @Active DECIMAL(12,2),
            @TT VARCHAR(30), @AdvTT VARCHAR(30), @Origin VARCHAR(20), @OrigTrans BIGINT, @ChallanNo VARCHAR(30), @Narr NVARCHAR(300), @msg NVARCHAR(400);
    SELECT @Std = a.StudentNo, @Fund = a.FundingType, @Rcpt = COALESCE(a.ReceiptId, a.LotSourceReceiptId), @SrcLot = a.SourceLotId,
           @ChallanId = a.ChallanId, @Head = a.HeadId, @Mon = a.MonthNoFor, @Active = a.ActiveAmount
    FROM dbo.vw_FEE_AllocationActive a WHERE a.AllocationId = @AllocationId;
    IF @Active IS NULL OR ISNULL(@Amount, 0) <= 0 OR @Amount > @Active
    BEGIN
        SET @msg = CONCAT(N'Allocation ', @AllocationId, N' has ', ISNULL(@Active, 0), N' active; cannot release ', @Amount, N'.');
        THROW 52013, @msg, 1;
    END;
    SELECT @ChallanNo = ChallanNo FROM dbo.FEE_Challan WHERE ChallanId = @ChallanId;

    SET @TT = CASE WHEN @ToAdvance = 0 AND @ReleaseType IN ('RECEIPT_CORRECTION','DISHONOUR','RECEIPT_CANCEL') THEN 'RCPT_CORR_DOWN'
                   WHEN @Fund = 'ADVANCE' THEN 'ADV_ALLOC_REV' ELSE 'ALLOC_REL' END;
    SET @AdvTT  = CASE WHEN @Fund = 'ADVANCE' THEN 'ADV_APPLY_REV' ELSE 'ADV_CR_RELEASE' END;
    SET @Origin = CASE WHEN @Fund = 'ADVANCE' THEN 'APPLY_REVERSAL' ELSE 'RELEASE' END;
    SET @Narr = CONCAT(LOWER(REPLACE(@ReleaseType, '_', ' ')), N': allocation ', @AllocationId, N' on ', @ChallanNo);

    SET @LotId = NULL;
    IF @ToAdvance = 1
        EXEC dbo.Usp_FEE_Int_NewLot @FinancialEventId = @FinancialEventId, @StudentNo = @Std, @SourceReceiptId = @Rcpt, @OriginType = @Origin,
            @ProvenanceChallanId = @ChallanId, @ProvenanceHeadId = @Head, @ProvenanceMonthNo = @Mon, @Amount = @Amount, @LotId = @LotId OUTPUT;

    SET @ReleaseId = NEXT VALUE FOR dbo.SEQ_FEE_AllocationRelease;
    INSERT dbo.FEE_AllocationRelease (ReleaseId, AllocationId, Amount, ReleaseType, ToAdvanceLotId, FinancialEventId)
    VALUES (@ReleaseId, @AllocationId, @Amount, @ReleaseType, @LotId, @FinancialEventId);

    SELECT TOP (1) @OrigTrans = TransId FROM dbo.FEE_FeeHeadLedger
    WHERE AllocationId = @AllocationId AND TransType IN ('RECV_ALLOC','RECV_REALLOC','ADV_ALLOC') ORDER BY TransId;

    EXEC dbo.Usp_FEE_Int_FHL @FinancialEventId = @FinancialEventId, @GLJournalId = @GLJournalId, @StudentNo = @Std, @Bucket = 'HEAD',
        @HeadId = @Head, @MonthNoFor = @Mon, @Amount = @Amount, @CrDr = 'DR', @TransType = @TT, @Narration = @Narr, @ChallanId = @ChallanId,
        @ReceiptId = @Rcpt, @AllocationId = @AllocationId, @ReversalOfTransId = @OrigTrans;
    IF @WithSL = 1
        EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @StudentNo = @Std, @SubAccount = 'RCV', @CrDr = 'DR', @Amount = @Amount,
            @ChallanId = @ChallanId, @ReceiptId = @Rcpt, @Narration = @Narr;
    EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @GLJournalId, @AccountCode = '1200', @Debit = @Amount, @StudentNo = @Std, @Narration = @Narr;

    IF @ToAdvance = 1
        EXEC dbo.Usp_FEE_Int_AdvanceCreditPost @FinancialEventId = @FinancialEventId, @GLJournalId = @GLJournalId, @LotId = @LotId,
            @TransType = @AdvTT, @ReleaseId = @ReleaseId, @Narration = @Narr, @WithSL = @WithSL;
END;
GO

/* Releases up to @Amount from a challan line, newest allocation first. */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_ReleaseLine
    @FinancialEventId BIGINT, @GLJournalId BIGINT = NULL, @ChallanLineId BIGINT, @Amount DECIMAL(12,2), @ReleaseType VARCHAR(20),
    @ToAdvance BIT, @WithSL BIT = 1, @Released DECIMAL(12,2) = 0 OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Left DECIMAL(12,2) = ISNULL(@Amount, 0), @Aid BIGINT, @Act DECIMAL(12,2), @Take DECIMAL(12,2), @Rid BIGINT, @Lid BIGINT;
    SET @Released = 0;
    WHILE @Left > 0
    BEGIN
        SET @Aid = NULL;
        SELECT TOP (1) @Aid = AllocationId, @Act = ActiveAmount FROM dbo.vw_FEE_AllocationActive
        WHERE ChallanLineId = @ChallanLineId AND ActiveAmount > 0 ORDER BY AllocationId DESC;
        IF @Aid IS NULL BREAK;
        SET @Take = CASE WHEN @Act < @Left THEN @Act ELSE @Left END;
        EXEC dbo.Usp_FEE_Int_Release @FinancialEventId = @FinancialEventId, @GLJournalId = @GLJournalId, @AllocationId = @Aid, @Amount = @Take,
            @ReleaseType = @ReleaseType, @ToAdvance = @ToAdvance, @WithSL = @WithSL, @ReleaseId = @Rid OUTPUT, @LotId = @Lid OUTPUT;
        SET @Left = @Left - @Take;
        SET @Released = @Released + @Take;
    END;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_RefreshChallanStatus
    @ChallanId BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Demand DECIMAL(12,2), @Paid DECIMAL(12,2), @Status VARCHAR(12), @New VARCHAR(12);
    SELECT @Status = Status FROM dbo.FEE_Challan WHERE ChallanId = @ChallanId;
    IF @Status IS NULL OR @Status = 'CANCELLED' RETURN;
    SELECT @Demand = ISNULL(SUM(CurrentAmount), 0) FROM dbo.FEE_ChallanLine WHERE ChallanId = @ChallanId;
    SELECT @Paid = ISNULL(SUM(ActiveAmount), 0) FROM dbo.vw_FEE_AllocationActive WHERE ChallanId = @ChallanId;
    SET @New = CASE WHEN @Paid >= @Demand THEN 'PAID' WHEN @Paid = 0 THEN 'OPEN' ELSE 'PARTLY_PAID' END;
    IF @New <> @Status UPDATE dbo.FEE_Challan SET Status = @New WHERE ChallanId = @ChallanId;
END;
GO

/* Locks every student who holds any of this receipt's money (its own student, plus students who got part of it by advance transfer). */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_LockReceiptStudents
    @ReceiptId BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @G INT, @B INT, @S VARCHAR(9), @Std VARCHAR(20) = '';
    SELECT @G = GroupCode, @B = BranchCode, @S = SessionFor FROM dbo.FEE_Receipt WHERE ReceiptId = @ReceiptId;
    WHILE 1 = 1
    BEGIN
        SELECT @Std = MIN(x.StudentNo)      -- fixed order avoids deadlocks
        FROM (SELECT StudentNo FROM dbo.FEE_Receipt WHERE ReceiptId = @ReceiptId
              UNION SELECT StudentNo FROM dbo.FEE_AdvanceLot WHERE SourceReceiptId = @ReceiptId) x
        WHERE x.StudentNo > @Std;
        IF @Std IS NULL BREAK;
        EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @StudentNo = @Std;
    END;
END;
GO

/* Takes @Amount of a receipt's money back out of wherever it is now:
     1) advance still unused, 2) challan lines it pays, directly or through an advance adjustment (newest challan first; those dues reopen).
   The receipt's own student comes first, then students who received part of it by advance transfer.
   Money already refunded cannot be taken back, so that case is refused. The caller posts the cash-side credit. */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_WithdrawReceipt
    @FinancialEventId BIGINT, @GLJournalId BIGINT, @ReceiptId BIGINT, @Amount DECIMAL(12,2), @ReleaseType VARCHAR(20), @Narration NVARCHAR(300),
    @FromAdvance DECIMAL(12,2) = 0 OUTPUT, @DuesReopened DECIMAL(12,2) = 0 OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Left DECIMAL(12,2) = @Amount, @Take DECIMAL(12,2), @IsLot BIT, @Id BIGINT, @Avail DECIMAL(12,2), @Ch BIGINT, @Std VARCHAR(20),
            @Tx BIGINT, @Rid BIGINT, @Lid BIGINT, @msg NVARCHAR(400);
    SELECT @FromAdvance = 0, @DuesReopened = 0;
    SELECT @Std = StudentNo FROM dbo.FEE_Receipt WHERE ReceiptId = @ReceiptId;
    WHILE @Left > 0
    BEGIN
        SET @Id = NULL;
        SELECT TOP (1) @IsLot = s.IsLot, @Id = s.Id, @Avail = s.Avail, @Ch = s.ChallanId
        FROM (SELECT 1 AS IsLot, l.LotId AS Id, l.RemainingAmount AS Avail, CAST(NULL AS BIGINT) AS ChallanId, l.StudentNo, CAST(NULL AS DATE) AS ChallanDate, 0 AS DisplayOrder
              FROM dbo.FEE_AdvanceLot l WHERE l.SourceReceiptId = @ReceiptId AND l.RemainingAmount > 0
              UNION ALL
              SELECT 0, a.AllocationId, a.ActiveAmount, a.ChallanId, a.StudentNo, c.ChallanDate, cl.DisplayOrder
              FROM dbo.vw_FEE_AllocationActive a JOIN dbo.FEE_Challan c ON c.ChallanId = a.ChallanId JOIN dbo.FEE_ChallanLine cl ON cl.ChallanLineId = a.ChallanLineId
              WHERE (a.ReceiptId = @ReceiptId OR a.LotSourceReceiptId = @ReceiptId) AND a.ActiveAmount > 0) s
        ORDER BY CASE WHEN s.StudentNo = @Std THEN 0 ELSE 1 END, s.IsLot DESC, s.ChallanDate DESC, s.ChallanId DESC, s.DisplayOrder DESC, s.Id DESC;
        IF @Id IS NULL
        BEGIN
            SET @msg = CONCAT(@Left, N' of this receipt was already refunded to the payer, so it cannot be taken back. At most ', @Amount - @Left, N' can be reduced.');
            THROW 52051, @msg, 1;
        END;
        SET @Take = CASE WHEN @Avail < @Left THEN @Avail ELSE @Left END;
        IF @IsLot = 1
        BEGIN
            EXEC dbo.Usp_FEE_Int_AdvanceDebitPost @FinancialEventId = @FinancialEventId, @GLJournalId = @GLJournalId, @LotId = @Id, @Amount = @Take,
                @TransType = 'RCPT_CORR_DOWN', @Narration = @Narration, @AdvanceTxnId = @Tx OUTPUT;
            SET @FromAdvance = @FromAdvance + @Take;
        END
        ELSE
        BEGIN
            EXEC dbo.Usp_FEE_Int_Release @FinancialEventId = @FinancialEventId, @GLJournalId = @GLJournalId, @AllocationId = @Id, @Amount = @Take,
                @ReleaseType = @ReleaseType, @ToAdvance = 0, @WithSL = 1, @ReleaseId = @Rid OUTPUT, @LotId = @Lid OUTPUT;
            EXEC dbo.Usp_FEE_Int_RefreshChallanStatus @ChallanId = @Ch;
            SET @DuesReopened = @DuesReopened + @Take;
        END;
        SET @Left = @Left - @Take;
    END;
END;
GO

/* Puts back the demand that a challan's cancellation reversed, line by line, and opens the challan again.
   Payments are not put back: the challan comes back unpaid. The caller owns the event, journal and student lock. */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_Int_ReopenChallan
    @FinancialEventId BIGINT, @GLJournalId BIGINT, @ChallanId BIGINT, @Amount DECIMAL(12,2) = 0 OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @CanId BIGINT, @CanEvent BIGINT, @Std VARCHAR(20), @No VARCHAR(30), @G INT, @B INT;
    SELECT @CanId = CancellationId, @CanEvent = CancelFinancialEventId, @Std = StudentNo, @No = ChallanNo, @Amount = Demand, @G = GroupCode, @B = BranchCode
    FROM dbo.vw_FEE_ReopenableChallan WHERE ChallanId = @ChallanId;
    IF @CanId IS NULL THROW 52120, N'Only a cancelled challan can be reopened.', 1;
    DECLARE @Narr NVARCHAR(300) = CONCAT(N'reopen ', @No);

    DECLARE @R TABLE (Seq INT IDENTITY(1,1), TransId BIGINT, LineId BIGINT, HeadId INT, MonthNoFor TINYINT, Amount DECIMAL(12,2), Acc VARCHAR(20));
    INSERT @R (TransId, LineId, HeadId, MonthNoFor, Amount, Acc)
    SELECT f.TransId, f.SourceLineId, f.HeadId, f.MonthNoFor, f.Amount, m.IncomeAccountCode
    FROM dbo.FEE_FeeHeadLedger f LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = @G AND m.BranchCode = @B AND m.HeadId = f.HeadId
    WHERE f.FinancialEventId = @CanEvent AND f.ChallanId = @ChallanId AND f.TransType = 'DEMAND_REV' ORDER BY f.TransId;

    EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @GLJournalId, @AccountCode = '1200', @Debit = @Amount, @StudentNo = @Std, @Narration = @Narr;
    DECLARE @i INT = 1, @n INT, @Rev BIGINT, @Lid BIGINT, @H INT, @M TINYINT, @A DECIMAL(12,2), @Acc VARCHAR(20);
    SELECT @n = COUNT(*) FROM @R;
    WHILE @i <= @n
    BEGIN
        SELECT @Rev = TransId, @Lid = LineId, @H = HeadId, @M = MonthNoFor, @A = Amount, @Acc = Acc FROM @R WHERE Seq = @i;
        EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @GLJournalId, @AccountCode = @Acc, @Credit = @A, @HeadId = @H, @MonthNoFor = @M, @Narration = @Narr;
        EXEC dbo.Usp_FEE_Int_FHL @FinancialEventId = @FinancialEventId, @GLJournalId = @GLJournalId, @StudentNo = @Std, @Bucket = 'HEAD', @HeadId = @H,
            @MonthNoFor = @M, @Amount = @A, @CrDr = 'DR', @TransType = 'DEMAND', @Narration = @Narr, @ChallanId = @ChallanId, @SourceLineId = @Lid,
            @ReversalOfTransId = @Rev;
        UPDATE dbo.FEE_ChallanLine SET CurrentAmount = CurrentAmount + @A WHERE ChallanLineId = @Lid;
        SET @i += 1;
    END;
    SET @Narr = CONCAT(@No, N' reopened: demand restored');
    EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @StudentNo = @Std, @SubAccount = 'RCV', @CrDr = 'DR', @Amount = @Amount,
        @ChallanId = @ChallanId, @Narration = @Narr;
    UPDATE dbo.FEE_ChallanCancellation SET ReopenedFinancialEventId = @FinancialEventId WHERE CancellationId = @CanId;
    UPDATE dbo.FEE_Challan SET Status = 'OPEN' WHERE ChallanId = @ChallanId;
END;
GO

/* Account that currently holds a receipt's money (changes after settlement / clearance). */
CREATE OR ALTER FUNCTION dbo.Fn_FEE_ReceiptHoldingAccount (@ReceiptId BIGINT)
RETURNS VARCHAR(20)
AS
BEGIN
    DECLARE @a VARCHAR(20);
    SELECT @a = CASE WHEN ClearanceStatus = 'CLEARED' OR SettleDate IS NOT NULL THEN '1110' ELSE CashAccountCode END
    FROM dbo.FEE_Receipt WHERE ReceiptId = @ReceiptId;
    RETURN @a;
END;
GO

CREATE OR ALTER FUNCTION dbo.Fn_FEE_ModeAccount (@PaymentMode VARCHAR(10))
RETURNS VARCHAR(20)
AS
BEGIN
    RETURN CASE @PaymentMode WHEN 'CASH' THEN '1101' WHEN 'UPI' THEN '1120' WHEN 'GATEWAY' THEN '1120' WHEN 'CARD' THEN '1120'
                             WHEN 'CHEQUE' THEN '1130' WHEN 'DD' THEN '1130' ELSE '1110' END;
END;
GO

CREATE OR ALTER FUNCTION dbo.Fn_FEE_SessionShort (@SessionFor VARCHAR(9))
RETURNS VARCHAR(4)
AS
BEGIN
    RETURN RIGHT(LEFT(@SessionFor, 4), 2) + RIGHT(@SessionFor, 2);
END;
GO

/* =====================================================================
   B. Operation 1 - Challan creation
   @LinesJson: [{"headId":43,"monthNoFor":10,"amount":1518.00}, ...]
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_CreateChallan
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20),
    @ChallanType VARCHAR(10) = 'REGULAR', @ChallanDate DATE, @DueDate DATE,
    @ReplacesChallanId BIGINT = NULL, @RelatedChallanId BIGINT = NULL, @LinesJson NVARCHAR(MAX), @Remarks NVARCHAR(500) = NULL,
    @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50), @EnteredVia VARCHAR(100) = 'API/FeeMgt',
    @ChallanId BIGINT = NULL OUTPUT, @ChallanNo VARCHAR(30) = NULL OUTPUT, @FinancialEventId BIGINT = NULL OUTPUT,
    @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    SELECT @FinancialEventId = FinancialEventId, @ChallanId = SourceDocumentId FROM dbo.FEE_FinancialEvent
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND IdempotencyKey = @IdempotencyKey;
    IF @FinancialEventId IS NOT NULL
    BEGIN
        SELECT @ChallanNo = ChallanNo FROM dbo.FEE_Challan WHERE ChallanId = @ChallanId;
        SELECT @ResultCode = 0, @Message = N'Already processed; original challan returned.'; RETURN 0;
    END;
    BEGIN TRY
        DECLARE @L TABLE (Seq INT IDENTITY(1,1), HeadId INT, MonthNoFor INT, Amount DECIMAL(12,2), DisplayOrder INT, IncomeAccount VARCHAR(20), LineId BIGINT);
        INSERT @L (HeadId, MonthNoFor, Amount)
        SELECT HeadId, MonthNoFor, Amount FROM OPENJSON(@LinesJson) WITH (HeadId INT '$.headId', MonthNoFor INT '$.monthNoFor', Amount DECIMAL(12,2) '$.amount');
        UPDATE l SET DisplayOrder = m.DisplayOrder, IncomeAccount = m.IncomeAccountCode
        FROM @L l JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode AND m.HeadId = l.HeadId AND m.IsActive = 1;

        IF NOT EXISTS (SELECT 1 FROM @L) THROW 52020, N'A challan needs at least one fee line.', 1;
        IF EXISTS (SELECT 1 FROM @L WHERE ISNULL(Amount, 0) <= 0) THROW 52021, N'Every fee line amount must be greater than zero.', 1;
        IF EXISTS (SELECT 1 FROM @L WHERE MonthNoFor NOT BETWEEN 1 AND 12 OR MonthNoFor IS NULL) THROW 52022, N'Month must be 1 to 12.', 1;
        IF EXISTS (SELECT HeadId, MonthNoFor FROM @L GROUP BY HeadId, MonthNoFor HAVING COUNT(*) > 1) THROW 52023, N'The same fee head and month appears twice.', 1;
        IF EXISTS (SELECT 1 FROM @L WHERE IncomeAccount IS NULL) THROW 52024, N'Unknown or inactive fee head (no GL income account mapped).', 1;
        IF @ChallanType NOT IN ('REGULAR','LATE_FEE','MISC') THROW 52025, N'Invalid challan type.', 1;
        IF @DueDate < @ChallanDate THROW 52026, N'Due date cannot be before the challan date.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.FEE_StudentDirectory WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND StudentNo = @StudentNo AND IsActive = 1)
            THROW 52027, N'Student not found in this branch and session.', 1;
        IF @ReplacesChallanId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.FEE_Challan WHERE ChallanId = @ReplacesChallanId AND StudentNo = @StudentNo AND Status = 'CANCELLED')
            THROW 52028, N'A replacement can only point to a cancelled challan of the same student.', 1;

        BEGIN TRANSACTION;
        EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionFor = @SessionFor, @StudentNo = @StudentNo;
        SET @ChallanId = NEXT VALUE FOR dbo.SEQ_FEE_Challan;
        SET @ChallanNo = CONCAT('FC/', dbo.Fn_FEE_SessionShort(@SessionFor), '/', @ChallanId);
        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionFor = @SessionFor, @EventType = 'CHALLAN_CREATE',
            @SourceDocumentType = 'CHALLAN', @SourceDocumentId = @ChallanId, @StudentNo = @StudentNo, @TransDate = @ChallanDate, @ReasonCode = NULL,
            @Remarks = @Remarks, @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = NULL, @EnteredVia = @EnteredVia,
            @FinancialEventId = @FinancialEventId OUTPUT;

        INSERT dbo.FEE_Challan (ChallanId, GroupCode, BranchCode, SessionFor, StudentNo, ClassCode, ChallanNo, ChallanType, ChallanDate, DueDate, Status,
            ReplacesChallanId, RelatedChallanId, CreatedFinancialEventId, CreatedBy)
        SELECT @ChallanId, @GroupCode, @BranchCode, @SessionFor, @StudentNo, d.ClassCode, @ChallanNo, @ChallanType, @ChallanDate, @DueDate, 'OPEN',
            @ReplacesChallanId, @RelatedChallanId, @FinancialEventId, @MakerId
        FROM dbo.FEE_StudentDirectory d WHERE d.GroupCode = @GroupCode AND d.BranchCode = @BranchCode AND d.SessionFor = @SessionFor AND d.StudentNo = @StudentNo;

        UPDATE @L SET LineId = NEXT VALUE FOR dbo.SEQ_FEE_ChallanLine;
        INSERT dbo.FEE_ChallanLine (ChallanLineId, ChallanId, HeadId, MonthNoFor, SessionFor, DisplayOrder, OriginalAmount, CurrentAmount)
        SELECT LineId, @ChallanId, HeadId, MonthNoFor, @SessionFor, DisplayOrder, Amount, Amount FROM @L;

        DECLARE @J BIGINT, @Total DECIMAL(12,2), @Memo NVARCHAR(200) = CONCAT(N'Demand ', @ChallanNo);
        SELECT @Total = SUM(Amount) FROM @L;
        EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;
        EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = '1200', @Debit = @Total, @StudentNo = @StudentNo, @Narration = @Memo;

        DECLARE @i INT = 1, @n INT, @H INT, @M TINYINT, @A DECIMAL(12,2), @Acc VARCHAR(20), @Lid BIGINT, @Narr NVARCHAR(300);
        SELECT @n = COUNT(*) FROM @L;
        WHILE @i <= @n
        BEGIN
            SELECT @H = HeadId, @M = MonthNoFor, @A = Amount, @Acc = IncomeAccount, @Lid = LineId FROM @L WHERE Seq = @i;
            SET @Narr = CONCAT(N'Demand ', @ChallanNo);
            EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @Acc, @Credit = @A, @HeadId = @H, @MonthNoFor = @M, @Narration = @Narr;
            EXEC dbo.Usp_FEE_Int_FHL @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @Bucket = 'HEAD', @HeadId = @H, @MonthNoFor = @M,
                @Amount = @A, @CrDr = 'DR', @TransType = 'DEMAND', @Narration = @Narr, @ChallanId = @ChallanId, @SourceLineId = @Lid;
            SET @i += 1;
        END;
        SET @Narr = CONCAT(N'Challan ', @ChallanNo, N' raised');
        EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @SubAccount = 'RCV', @CrDr = 'DR', @Amount = @Total, @ChallanId = @ChallanId, @Narration = @Narr;
        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J;
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(N'Challan ', @ChallanNo, N' created for ', @Total, N'.');
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(),
               @ChallanId = NULL, @ChallanNo = NULL, @FinancialEventId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

/* =====================================================================
   C. Operation 2 - Challan amendment (new version; releases paid excess to advance)
   @LinesJson: [{"headId":43,"monthNoFor":10,"newAmount":1018.00}, ...]  (only lines that change; new head/month adds a line)
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_AmendChallan
    @ChallanId BIGINT, @LinesJson NVARCHAR(MAX), @ReasonCode VARCHAR(40), @Remarks NVARCHAR(500) = NULL, @TransDate DATE = NULL,
    @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50), @CheckerId VARCHAR(50), @EnteredVia VARCHAR(100) = 'API/FeeMgt',
    @AmendmentId BIGINT = NULL OUTPUT, @FinancialEventId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @G INT, @B INT, @S VARCHAR(9), @Std VARCHAR(20), @Status VARCHAR(12), @Ver INT, @ChallanNo VARCHAR(30);
    SELECT @G = GroupCode, @B = BranchCode, @S = SessionFor, @Std = StudentNo, @Status = Status, @Ver = CurrentVersion, @ChallanNo = ChallanNo
    FROM dbo.FEE_Challan WHERE ChallanId = @ChallanId;
    SELECT @FinancialEventId = FinancialEventId, @AmendmentId = SourceDocumentId FROM dbo.FEE_FinancialEvent
    WHERE GroupCode = @G AND BranchCode = @B AND IdempotencyKey = @IdempotencyKey;
    IF @FinancialEventId IS NOT NULL BEGIN SELECT @ResultCode = 0, @Message = N'Already processed; original amendment returned.'; RETURN 0; END;
    SET @TransDate = ISNULL(@TransDate, CAST(SYSDATETIME() AS DATE));
    BEGIN TRY
        IF @Status IS NULL THROW 52030, N'Challan not found.', 1;
        IF @Status = 'CANCELLED' THROW 52030, N'A cancelled challan cannot be amended; raise a replacement challan.', 1;
        IF @CheckerId IS NULL THROW 52031, N'Challan amendment needs an approver.', 1;
        IF ISNULL(@ReasonCode, '') = '' THROW 52031, N'A reason is required.', 1;

        DECLARE @L TABLE (Seq INT IDENTITY(1,1), HeadId INT, MonthNoFor INT, NewAmount DECIMAL(12,2), LineId BIGINT, OldAmount DECIMAL(12,2),
                          IncomeAccount VARCHAR(20), DisplayOrder INT);
        INSERT @L (HeadId, MonthNoFor, NewAmount)
        SELECT HeadId, MonthNoFor, NewAmount FROM OPENJSON(@LinesJson) WITH (HeadId INT '$.headId', MonthNoFor INT '$.monthNoFor', NewAmount DECIMAL(12,2) '$.newAmount');
        UPDATE l SET LineId = cl.ChallanLineId, OldAmount = cl.CurrentAmount
        FROM @L l JOIN dbo.FEE_ChallanLine cl ON cl.ChallanId = @ChallanId AND cl.HeadId = l.HeadId AND cl.MonthNoFor = l.MonthNoFor;
        UPDATE l SET IncomeAccount = m.IncomeAccountCode, DisplayOrder = m.DisplayOrder
        FROM @L l JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = @G AND m.BranchCode = @B AND m.HeadId = l.HeadId;
        UPDATE @L SET OldAmount = 0 WHERE OldAmount IS NULL;
        DELETE @L WHERE NewAmount = OldAmount;

        IF NOT EXISTS (SELECT 1 FROM @L) THROW 52032, N'Nothing changes in this amendment.', 1;
        IF EXISTS (SELECT 1 FROM @L WHERE NewAmount IS NULL OR NewAmount < 0) THROW 52033, N'New amounts must be zero or more.', 1;
        IF EXISTS (SELECT 1 FROM @L WHERE IncomeAccount IS NULL) THROW 52024, N'Unknown fee head in amendment.', 1;
        IF EXISTS (SELECT 1 FROM @L WHERE MonthNoFor NOT BETWEEN 1 AND 12) THROW 52022, N'Month must be 1 to 12.', 1;

        BEGIN TRANSACTION;
        EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @StudentNo = @Std;
        SET @AmendmentId = NEXT VALUE FOR dbo.SEQ_FEE_ChallanAmendment;
        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @EventType = 'CHALLAN_AMEND',
            @SourceDocumentType = 'CHALLAN_AMENDMENT', @SourceDocumentId = @AmendmentId, @StudentNo = @Std, @TransDate = @TransDate,
            @ReasonCode = @ReasonCode, @Remarks = @Remarks, @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = @CheckerId,
            @EnteredVia = @EnteredVia, @FinancialEventId = @FinancialEventId OUTPUT;
        DECLARE @AmendNo VARCHAR(30) = CONCAT('AMD/', dbo.Fn_FEE_SessionShort(@S), '/', @AmendmentId), @ToVer INT = @Ver + 1;
        INSERT dbo.FEE_ChallanAmendment (AmendmentId, ChallanId, AmendmentNo, FromVersion, ToVersion, ReasonCode, Remarks, MakerId, CheckerId, Status, FinancialEventId)
        VALUES (@AmendmentId, @ChallanId, @AmendNo, @Ver, @ToVer, @ReasonCode, @Remarks, @MakerId, @CheckerId, 'POSTED', @FinancialEventId);

        DECLARE @J BIGINT, @Memo NVARCHAR(200) = CONCAT(N'Amend ', @ChallanNo, N' (', @AmendNo, N')');
        EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;

        DECLARE @i INT = 1, @n INT, @H INT, @M TINYINT, @New DECIMAL(12,2), @Old DECIMAL(12,2), @Lid BIGINT, @Acc VARCHAR(20), @Ord INT,
                @Delta DECIMAL(12,2), @Active DECIMAL(12,2), @Excess DECIMAL(12,2), @Rel DECIMAL(12,2), @Narr NVARCHAR(300), @AbsDelta DECIMAL(12,2);
        SELECT @n = MAX(Seq) FROM @L;
        WHILE @i <= @n
        BEGIN
            SET @Lid = NULL;
            SELECT @H = HeadId, @M = MonthNoFor, @New = NewAmount, @Old = OldAmount, @Lid = LineId, @Acc = IncomeAccount, @Ord = DisplayOrder FROM @L WHERE Seq = @i;
            IF @@ROWCOUNT = 0 BEGIN SET @i += 1; CONTINUE; END;
            SET @Rel = 0;
            IF @Lid IS NULL
            BEGIN
                SET @Lid = NEXT VALUE FOR dbo.SEQ_FEE_ChallanLine;
                INSERT dbo.FEE_ChallanLine (ChallanLineId, ChallanId, HeadId, MonthNoFor, SessionFor, DisplayOrder, OriginalAmount, CurrentAmount, CreatedByAmendmentId)
                VALUES (@Lid, @ChallanId, @H, @M, @S, @Ord, 0, 0, @AmendmentId);
            END;
            SET @Delta = @New - @Old;
            IF @Delta < 0
            BEGIN
                SET @AbsDelta = -@Delta;
                SELECT @Active = ISNULL(SUM(ActiveAmount), 0) FROM dbo.vw_FEE_AllocationActive WHERE ChallanLineId = @Lid;
                SET @Excess = @Active - @New;
                IF @Excess > 0
                    EXEC dbo.Usp_FEE_Int_ReleaseLine @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @ChallanLineId = @Lid, @Amount = @Excess,
                        @ReleaseType = 'AMENDMENT', @ToAdvance = 1, @WithSL = 1, @Released = @Rel OUTPUT;
                UPDATE dbo.FEE_ChallanLine SET CurrentAmount = @New WHERE ChallanLineId = @Lid;
                SET @Narr = CONCAT(@AmendNo, N': demand reduced');
                EXEC dbo.Usp_FEE_Int_FHL @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @Bucket = 'HEAD', @HeadId = @H, @MonthNoFor = @M,
                    @Amount = @AbsDelta, @CrDr = 'CR', @TransType = 'DEMAND_REV', @Narration = @Narr, @ChallanId = @ChallanId, @AmendmentId = @AmendmentId, @SourceLineId = @Lid;
                EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @SubAccount = 'RCV', @CrDr = 'CR', @Amount = @AbsDelta, @ChallanId = @ChallanId, @Narration = @Narr;
                EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @Acc, @Debit = @AbsDelta, @HeadId = @H, @MonthNoFor = @M, @Narration = @Narr;
                EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = '1200', @Credit = @AbsDelta, @StudentNo = @Std, @Narration = @Narr;
            END
            ELSE
            BEGIN
                UPDATE dbo.FEE_ChallanLine SET CurrentAmount = @New WHERE ChallanLineId = @Lid;
                SET @Narr = CONCAT(@AmendNo, N': demand added');
                EXEC dbo.Usp_FEE_Int_FHL @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @Bucket = 'HEAD', @HeadId = @H, @MonthNoFor = @M,
                    @Amount = @Delta, @CrDr = 'DR', @TransType = 'DEMAND_ADD', @Narration = @Narr, @ChallanId = @ChallanId, @AmendmentId = @AmendmentId, @SourceLineId = @Lid;
                EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @SubAccount = 'RCV', @CrDr = 'DR', @Amount = @Delta, @ChallanId = @ChallanId, @Narration = @Narr;
                EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = '1200', @Debit = @Delta, @StudentNo = @Std, @Narration = @Narr;
                EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @Acc, @Credit = @Delta, @HeadId = @H, @MonthNoFor = @M, @Narration = @Narr;
            END;
            INSERT dbo.FEE_ChallanAmendmentLine (AmendmentId, ChallanLineId, HeadId, MonthNoFor, OldAmount, NewAmount, ReleasedToAdvance)
            VALUES (@AmendmentId, @Lid, @H, @M, @Old, @New, ISNULL(@Rel, 0));
            SET @i += 1;
        END;
        UPDATE dbo.FEE_Challan SET CurrentVersion = @ToVer WHERE ChallanId = @ChallanId;
        EXEC dbo.Usp_FEE_Int_RefreshChallanStatus @ChallanId = @ChallanId;
        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J;
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(N'Amendment ', @AmendNo, N' posted on ', @ChallanNo, N'.');
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(),
               @AmendmentId = NULL, @FinancialEventId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

/* =====================================================================
   D. Operation 3 - Challan cancellation (receipts untouched; allocations -> advance)
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_CancelChallan
    @ChallanId BIGINT, @ReasonCode VARCHAR(40), @Remarks NVARCHAR(500) = NULL, @TransDate DATE = NULL,
    @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50), @CheckerId VARCHAR(50), @EnteredVia VARCHAR(100) = 'API/FeeMgt',
    @CancellationId BIGINT = NULL OUTPUT, @FinancialEventId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @G INT, @B INT, @S VARCHAR(9), @Std VARCHAR(20), @Status VARCHAR(12), @ChallanNo VARCHAR(30);
    SELECT @G = GroupCode, @B = BranchCode, @S = SessionFor, @Std = StudentNo, @Status = Status, @ChallanNo = ChallanNo
    FROM dbo.FEE_Challan WHERE ChallanId = @ChallanId;
    SELECT @FinancialEventId = FinancialEventId, @CancellationId = SourceDocumentId FROM dbo.FEE_FinancialEvent
    WHERE GroupCode = @G AND BranchCode = @B AND IdempotencyKey = @IdempotencyKey;
    IF @FinancialEventId IS NOT NULL BEGIN SELECT @ResultCode = 0, @Message = N'Already processed; original cancellation returned.'; RETURN 0; END;
    SET @TransDate = ISNULL(@TransDate, CAST(SYSDATETIME() AS DATE));
    BEGIN TRY
        IF @Status IS NULL THROW 52035, N'Challan not found.', 1;
        IF @Status = 'CANCELLED' THROW 52035, N'Challan is already cancelled.', 1;
        IF @CheckerId IS NULL THROW 52036, N'Challan cancellation needs an approver.', 1;
        IF ISNULL(@ReasonCode, '') = '' THROW 52036, N'A reason is required.', 1;

        BEGIN TRANSACTION;
        EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @StudentNo = @Std;
        SET @CancellationId = NEXT VALUE FOR dbo.SEQ_FEE_ChallanCancellation;
        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @EventType = 'CHALLAN_CANCEL',
            @SourceDocumentType = 'CHALLAN_CANCEL', @SourceDocumentId = @CancellationId, @StudentNo = @Std, @TransDate = @TransDate,
            @ReasonCode = @ReasonCode, @Remarks = @Remarks, @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = @CheckerId,
            @EnteredVia = @EnteredVia, @FinancialEventId = @FinancialEventId OUTPUT;
        DECLARE @CanNo VARCHAR(30) = CONCAT('CAN/', dbo.Fn_FEE_SessionShort(@S), '/', @CancellationId);
        DECLARE @J BIGINT, @Memo NVARCHAR(200) = CONCAT(N'Cancel ', @ChallanNo, N' (', @CanNo, N')');
        EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;

        DECLARE @Lines TABLE (Seq INT IDENTITY(1,1), LineId BIGINT, HeadId INT, MonthNoFor TINYINT, Amount DECIMAL(12,2), Acc VARCHAR(20));
        INSERT @Lines (LineId, HeadId, MonthNoFor, Amount, Acc)
        SELECT cl.ChallanLineId, cl.HeadId, cl.MonthNoFor, cl.CurrentAmount, m.IncomeAccountCode
        FROM dbo.FEE_ChallanLine cl JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = @G AND m.BranchCode = @B AND m.HeadId = cl.HeadId
        WHERE cl.ChallanId = @ChallanId ORDER BY cl.DisplayOrder;

        DECLARE @i INT = 1, @n INT, @Lid BIGINT, @H INT, @M TINYINT, @A DECIMAL(12,2), @Acc VARCHAR(20), @Active DECIMAL(12,2), @Rel DECIMAL(12,2),
                @RelTotal DECIMAL(12,2) = 0, @DemTotal DECIMAL(12,2) = 0, @Narr NVARCHAR(300) = CONCAT(N'cancel ', @ChallanNo);
        SELECT @n = COUNT(*) FROM @Lines;
        WHILE @i <= @n
        BEGIN
            SELECT @Lid = LineId, @H = HeadId, @M = MonthNoFor, @A = Amount, @Acc = Acc FROM @Lines WHERE Seq = @i;
            SELECT @Active = ISNULL(SUM(ActiveAmount), 0) FROM dbo.vw_FEE_AllocationActive WHERE ChallanLineId = @Lid;
            SET @Rel = 0;
            IF @Active > 0
                EXEC dbo.Usp_FEE_Int_ReleaseLine @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @ChallanLineId = @Lid, @Amount = @Active,
                    @ReleaseType = 'CANCELLATION', @ToAdvance = 1, @WithSL = 0, @Released = @Rel OUTPUT;
            IF @A > 0
            BEGIN
                EXEC dbo.Usp_FEE_Int_FHL @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @Bucket = 'HEAD', @HeadId = @H, @MonthNoFor = @M,
                    @Amount = @A, @CrDr = 'CR', @TransType = 'DEMAND_REV', @Narration = @Narr, @ChallanId = @ChallanId, @SourceLineId = @Lid;
                EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @Acc, @Debit = @A, @HeadId = @H, @MonthNoFor = @M, @Narration = @Narr;
                UPDATE dbo.FEE_ChallanLine SET CurrentAmount = 0 WHERE ChallanLineId = @Lid;
            END;
            SET @RelTotal += ISNULL(@Rel, 0); SET @DemTotal += @A;
            SET @i += 1;
        END;
        EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = '1200', @Credit = @DemTotal, @StudentNo = @Std, @Narration = @Narr;

        DECLARE @N1 NVARCHAR(300) = CONCAT(@ChallanNo, N': allocations released on cancellation'),
                @N2 NVARCHAR(300) = CONCAT(@ChallanNo, N': released amount credited to advance'),
                @N3 NVARCHAR(300) = CONCAT(@ChallanNo, N' cancelled: demand reversed');
        EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @SubAccount = 'RCV', @CrDr = 'DR', @Amount = @RelTotal, @ChallanId = @ChallanId, @Narration = @N1;
        EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @SubAccount = 'ADV', @CrDr = 'CR', @Amount = @RelTotal, @ChallanId = @ChallanId, @Narration = @N2;
        EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @SubAccount = 'RCV', @CrDr = 'CR', @Amount = @DemTotal, @ChallanId = @ChallanId, @Narration = @N3;

        INSERT dbo.FEE_ChallanCancellation (CancellationId, ChallanId, CancellationNo, ReasonCode, Remarks, MakerId, CheckerId, Status, ReleasedToAdvance, FinancialEventId)
        VALUES (@CancellationId, @ChallanId, @CanNo, @ReasonCode, @Remarks, @MakerId, @CheckerId, 'POSTED', @RelTotal, @FinancialEventId);
        UPDATE dbo.FEE_Challan SET Status = 'CANCELLED' WHERE ChallanId = @ChallanId;
        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J;
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(@ChallanNo, N' cancelled. ', @RelTotal, N' moved to student advance; receipts unchanged.');
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(),
               @CancellationId = NULL, @FinancialEventId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

/* =====================================================================
   E. Operation 4 - Receipt creation
   @AllocationsJson: [{"challanLineId":3001,"amount":1518.00}, ...]  or NULL with @AutoAllocate = 1
   (oldest challan first, then DisplayOrder). Anything not allocated becomes an advance lot of this receipt.
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_CreateReceipt
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20), @Channel VARCHAR(10) = 'COUNTER',
    @PaymentMode VARCHAR(10), @InstrumentRef VARCHAR(100) = NULL, @BankTransId VARCHAR(100) = NULL, @PaymentGateway VARCHAR(30) = NULL,
    @ReceiptDate DATE, @Amount DECIMAL(12,2), @AllocationsJson NVARCHAR(MAX) = NULL, @AutoAllocate BIT = 1, @Remark NVARCHAR(500) = NULL,
    @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50), @EnteredVia VARCHAR(100) = 'API/FeeMgt',
    @ReceiptId BIGINT = NULL OUTPUT, @ReceiptNo VARCHAR(30) = NULL OUTPUT, @AdvanceCreated DECIMAL(12,2) = NULL OUTPUT,
    @FinancialEventId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    SELECT @FinancialEventId = FinancialEventId, @ReceiptId = SourceDocumentId FROM dbo.FEE_FinancialEvent
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND IdempotencyKey = @IdempotencyKey;
    IF @FinancialEventId IS NULL AND @BankTransId IS NOT NULL
    BEGIN
        DECLARE @OldStatus VARCHAR(12);
        SELECT @ReceiptId = ReceiptId, @FinancialEventId = FinancialEventId, @OldStatus = Status, @ReceiptNo = ReceiptNo FROM dbo.FEE_Receipt
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND BankTransId = @BankTransId;
        IF @OldStatus = 'CANCELLED'
        BEGIN
            SELECT @ResultCode = 1, @Message = CONCAT(N'Gateway transaction ', @BankTransId, N' was already used on cancelled receipt ', @ReceiptNo, N'.');
            SELECT @ReceiptId = NULL, @ReceiptNo = NULL, @FinancialEventId = NULL;
            RETURN 1;
        END;
    END;
    IF @FinancialEventId IS NOT NULL
    BEGIN
        SELECT @ReceiptNo = ReceiptNo FROM dbo.FEE_Receipt WHERE ReceiptId = @ReceiptId;
        SELECT @ResultCode = 0, @Message = N'Already processed (same idempotency key or gateway transaction); original receipt returned.'; RETURN 0;
    END;
    BEGIN TRY
        IF ISNULL(@Amount, 0) <= 0 THROW 52040, N'Receipt amount must be greater than zero.', 1;
        IF @PaymentMode NOT IN ('CASH','UPI','GATEWAY','CHEQUE','NEFT','RTGS','IMPS','DD','CARD') THROW 52040, N'Invalid payment mode.', 1;
        IF @Channel NOT IN ('COUNTER','BANK','GATEWAY') THROW 52040, N'Invalid channel.', 1;
        IF @PaymentMode IN ('CHEQUE','DD','NEFT','RTGS','IMPS') AND ISNULL(@InstrumentRef, '') = '' THROW 52040, N'Instrument / UTR reference is required for this mode.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.FEE_StudentDirectory WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND StudentNo = @StudentNo)
            THROW 52027, N'Student not found in this branch and session.', 1;

        BEGIN TRANSACTION;
        EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionFor = @SessionFor, @StudentNo = @StudentNo;

        DECLARE @A TABLE (Seq INT IDENTITY(1,1), ChallanLineId BIGINT, Amount DECIMAL(12,2));
        IF @AllocationsJson IS NOT NULL AND ISJSON(@AllocationsJson) = 1 AND LEN(@AllocationsJson) > 2
            INSERT @A (ChallanLineId, Amount)
            SELECT ChallanLineId, Amount FROM OPENJSON(@AllocationsJson) WITH (ChallanLineId BIGINT '$.challanLineId', Amount DECIMAL(12,2) '$.amount')
            WHERE ISNULL(Amount, 0) > 0;
        ELSE IF @AutoAllocate = 1
        BEGIN
            ;WITH o AS (
                SELECT v.ChallanLineId, v.Outstanding,
                       SUM(v.Outstanding) OVER (ORDER BY c.ChallanDate, c.ChallanId, v.DisplayOrder, v.MonthNoFor, v.ChallanLineId ROWS UNBOUNDED PRECEDING) AS Cum,
                       ROW_NUMBER() OVER (ORDER BY c.ChallanDate, c.ChallanId, v.DisplayOrder, v.MonthNoFor, v.ChallanLineId) AS Rn
                FROM dbo.vw_FEE_ChallanLineOutstanding v JOIN dbo.FEE_Challan c ON c.ChallanId = v.ChallanId
                WHERE v.GroupCode = @GroupCode AND v.BranchCode = @BranchCode AND v.SessionFor = @SessionFor AND v.StudentNo = @StudentNo
                  AND v.ChallanStatus <> 'CANCELLED' AND v.Outstanding > 0)
            INSERT @A (ChallanLineId, Amount)
            SELECT ChallanLineId, CASE WHEN Cum <= @Amount THEN Outstanding ELSE @Amount - (Cum - Outstanding) END
            FROM o WHERE Cum - Outstanding < @Amount ORDER BY Rn;
        END;

        IF EXISTS (SELECT 1 FROM @A a JOIN dbo.FEE_ChallanLine cl ON cl.ChallanLineId = a.ChallanLineId JOIN dbo.FEE_Challan c ON c.ChallanId = cl.ChallanId
                   WHERE c.StudentNo <> @StudentNo OR c.GroupCode <> @GroupCode OR c.BranchCode <> @BranchCode)
            THROW 52041, N'An allocation line does not belong to this student.', 1;
        IF (SELECT ISNULL(SUM(Amount), 0) FROM @A) > @Amount THROW 52041, N'Allocations exceed the receipt amount.', 1;

        SET @ReceiptId = NEXT VALUE FOR dbo.SEQ_FEE_Receipt;
        SET @ReceiptNo = CONCAT('RC/', dbo.Fn_FEE_SessionShort(@SessionFor), '/', @ReceiptId);
        DECLARE @Acc VARCHAR(20) = dbo.Fn_FEE_ModeAccount(@PaymentMode),
                @Clear VARCHAR(12) = CASE WHEN @PaymentMode IN ('CHEQUE','DD') THEN 'PENDING' ELSE 'NA' END;
        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionFor = @SessionFor, @EventType = 'RECEIPT_CREATE',
            @SourceDocumentType = 'RECEIPT', @SourceDocumentId = @ReceiptId, @StudentNo = @StudentNo, @TransDate = @ReceiptDate, @ReasonCode = NULL,
            @Remarks = @Remark, @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = NULL, @EnteredVia = @EnteredVia,
            @FinancialEventId = @FinancialEventId OUTPUT;
        INSERT dbo.FEE_Receipt (ReceiptId, GroupCode, BranchCode, SessionFor, ReceiptNo, Channel, StudentNo, PaymentMode, CashAccountCode, InstrumentRef,
            BankTransId, PaymentGateway, ReceiptDate, OriginalAmount, CurrentAmount, Status, RevisionNo, ClearanceStatus, Remark, FinancialEventId, CreatedBy)
        VALUES (@ReceiptId, @GroupCode, @BranchCode, @SessionFor, @ReceiptNo, @Channel, @StudentNo, @PaymentMode, @Acc, @InstrumentRef,
            @BankTransId, @PaymentGateway, @ReceiptDate, @Amount, @Amount, 'POSTED', 1, @Clear, @Remark, @FinancialEventId, @MakerId);

        DECLARE @J BIGINT, @Memo NVARCHAR(200) = CONCAT(N'Receipt ', @ReceiptNo, N' (', @PaymentMode, N')');
        EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;
        EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @Acc, @Debit = @Amount, @Narration = @Memo;

        DECLARE @i INT = 1, @n INT, @Lid BIGINT, @Amt DECIMAL(12,2), @Aid BIGINT, @Allocated DECIMAL(12,2) = 0;
        SELECT @n = COUNT(*) FROM @A;
        WHILE @i <= @n
        BEGIN
            SELECT @Lid = ChallanLineId, @Amt = Amount FROM @A WHERE Seq = @i;
            EXEC dbo.Usp_FEE_Int_Allocate @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @FundingType = 'RECEIPT', @ReceiptId = @ReceiptId,
                @ChallanLineId = @Lid, @Amount = @Amt, @WithSL = 0, @AllocationId = @Aid OUTPUT;
            SET @Allocated += @Amt;
            SET @i += 1;
        END;
        DECLARE @Narr NVARCHAR(300) = CONCAT(N'Receipt ', @ReceiptNo, N' allocated');
        EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @SubAccount = 'RCV', @CrDr = 'CR', @Amount = @Allocated, @ReceiptId = @ReceiptId, @Narration = @Narr;

        SET @AdvanceCreated = @Amount - @Allocated;
        IF @AdvanceCreated > 0
        BEGIN
            DECLARE @Lot BIGINT, @AdvTxn BIGINT, @Origin VARCHAR(20) = CASE WHEN @Allocated > 0 THEN 'EXCESS' ELSE 'UNALLOCATED' END;
            SET @Narr = CONCAT(N'Receipt ', @ReceiptNo, N': ', LOWER(@Origin), N' amount held as advance');
            EXEC dbo.Usp_FEE_Int_NewLot @FinancialEventId = @FinancialEventId, @StudentNo = @StudentNo, @SourceReceiptId = @ReceiptId,
                @OriginType = @Origin, @Amount = @AdvanceCreated, @LotId = @Lot OUTPUT;
            EXEC dbo.Usp_FEE_Int_AdvanceCreditPost @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @LotId = @Lot,
                @TransType = 'ADV_CR_RECEIPT', @Narration = @Narr, @WithSL = 1, @AdvanceTxnId = @AdvTxn OUTPUT;
        END;

        DECLARE @Ch BIGINT;
        DECLARE ch CURSOR LOCAL FAST_FORWARD FOR
            SELECT DISTINCT cl.ChallanId FROM @A a JOIN dbo.FEE_ChallanLine cl ON cl.ChallanLineId = a.ChallanLineId;
        OPEN ch; FETCH NEXT FROM ch INTO @Ch;
        WHILE @@FETCH_STATUS = 0
        BEGIN
            EXEC dbo.Usp_FEE_Int_RefreshChallanStatus @ChallanId = @Ch;
            FETCH NEXT FROM ch INTO @Ch;
        END;
        CLOSE ch; DEALLOCATE ch;

        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J;
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(N'Receipt ', @ReceiptNo, N' for ', @Amount, N' posted; ', @Allocated, N' allocated, ', @AdvanceCreated, N' to advance.');
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(),
               @ReceiptId = NULL, @ReceiptNo = NULL, @FinancialEventId = NULL, @AdvanceCreated = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

/* =====================================================================
   F. Operation 5 - Receipt revision (controlled correction; receipt never rewritten)
   @RevisionType: METADATA (@FieldName Remark|InstrumentRef|UTRNo, @NewValue)
                  MODE (@NewValue = new payment mode)
                  DATE (@NewValue = 'yyyy-MM-dd', both dates in open periods)
                  PARTY (@NewValue = correct StudentNo; allocations released and advance moved)
                  AMOUNT_UP / AMOUNT_DOWN (@Amount = positive difference, @EvidenceRef required)
                  DISHONOUR (cheque / DD returned unpaid, @EvidenceRef required)
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_ReviseReceipt
    @ReceiptId BIGINT, @RevisionType VARCHAR(14), @FieldName VARCHAR(50) = NULL, @NewValue NVARCHAR(200) = NULL, @Amount DECIMAL(12,2) = NULL,
    @EvidenceRef NVARCHAR(200) = NULL, @ReasonCode VARCHAR(40), @Remarks NVARCHAR(500) = NULL, @TransDate DATE = NULL,
    @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50), @CheckerId VARCHAR(50) = NULL, @EnteredVia VARCHAR(100) = 'API/FeeMgt',
    @RevisionId BIGINT = NULL OUTPUT, @FinancialEventId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @G INT, @B INT, @S VARCHAR(9), @Std VARCHAR(20), @RStatus VARCHAR(12), @Mode VARCHAR(10), @Curr DECIMAL(12,2), @RDate DATE,
            @Clear VARCHAR(12), @RNo VARCHAR(30), @RevNo INT, @Old NVARCHAR(200), @Hold VARCHAR(20), @Settled DATE, @CashAcc VARCHAR(20), @Moved BIT;
    SELECT @G = GroupCode, @B = BranchCode, @S = SessionFor, @Std = StudentNo, @RStatus = Status, @Mode = PaymentMode, @Curr = CurrentAmount,
           @RDate = ReceiptDate, @Clear = ClearanceStatus, @RNo = ReceiptNo, @Settled = SettleDate, @CashAcc = CashAccountCode,
           @Moved = CASE WHEN ClearanceStatus = 'CLEARED' OR SettleDate IS NOT NULL THEN 1 ELSE 0 END
    FROM dbo.FEE_Receipt WHERE ReceiptId = @ReceiptId;
    IF EXISTS (SELECT 1 FROM dbo.FEE_ReceiptRevision rr JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = rr.FinancialEventId
               WHERE e.GroupCode = @G AND e.BranchCode = @B AND e.IdempotencyKey = @IdempotencyKey)
       OR EXISTS (SELECT 1 FROM dbo.FEE_ReceiptRevision WHERE ReceiptId = @ReceiptId AND EvidenceRef = CONCAT('IDEM:', @IdempotencyKey))
    BEGIN
        SELECT @ResultCode = 0, @Message = N'Already processed; original revision kept.'; RETURN 0;
    END;
    SET @TransDate = ISNULL(@TransDate, CAST(SYSDATETIME() AS DATE));
    BEGIN TRY
        IF @RStatus IS NULL THROW 52045, N'Receipt not found.', 1;
        IF @RevisionType NOT IN ('METADATA','MODE','DATE','PARTY','AMOUNT_UP','AMOUNT_DOWN','DISHONOUR') THROW 52045, N'Unknown revision type.', 1;
        IF @RStatus <> 'POSTED' AND @RevisionType <> 'METADATA' THROW 52045, N'A cancelled or dishonoured receipt can only receive metadata corrections.', 1;
        IF @RevisionType <> 'METADATA' AND @CheckerId IS NULL THROW 52046, N'This correction changes money and needs an approver.', 1;
        IF @RevisionType IN ('AMOUNT_UP','AMOUNT_DOWN','DISHONOUR') AND ISNULL(@EvidenceRef, '') = '' THROW 52047, N'Evidence (bank statement, cash count, return memo) is required.', 1;
        IF ISNULL(@ReasonCode, '') = '' THROW 52046, N'A reason is required.', 1;

        SELECT @RevNo = ISNULL(MAX(RevisionNo), 1) + 1 FROM dbo.FEE_ReceiptRevision WHERE ReceiptId = @ReceiptId;
        SET @Hold = dbo.Fn_FEE_ReceiptHoldingAccount(@ReceiptId);
        SET @RevisionId = NEXT VALUE FOR dbo.SEQ_FEE_ReceiptRevision;

        /* ---------- METADATA: no financial event ---------- */
        IF @RevisionType = 'METADATA'
        BEGIN
            IF @FieldName NOT IN ('Remark','InstrumentRef','UTRNo') THROW 52048, N'Only Remark, InstrumentRef or UTRNo can be corrected as metadata.', 1;
            SELECT @Old = CASE @FieldName WHEN 'Remark' THEN Remark WHEN 'InstrumentRef' THEN InstrumentRef ELSE UTRNo END FROM dbo.FEE_Receipt WHERE ReceiptId = @ReceiptId;
            BEGIN TRANSACTION;
            INSERT dbo.FEE_ReceiptRevision (RevisionId, ReceiptId, RevisionNo, RevisionType, FieldName, OldValue, NewValue, AmountDelta, EvidenceRef,
                ReasonCode, Remarks, MakerId, CheckerId, Status, FinancialEventId)
            VALUES (@RevisionId, @ReceiptId, @RevNo, 'METADATA', @FieldName, @Old, @NewValue, 0, CONCAT('IDEM:', @IdempotencyKey),
                @ReasonCode, @Remarks, @MakerId, @CheckerId, 'POSTED', NULL);
            UPDATE dbo.FEE_Receipt SET Remark = CASE WHEN @FieldName = 'Remark' THEN @NewValue ELSE Remark END,
                InstrumentRef = CASE WHEN @FieldName = 'InstrumentRef' THEN CAST(@NewValue AS VARCHAR(100)) ELSE InstrumentRef END,
                UTRNo = CASE WHEN @FieldName = 'UTRNo' THEN CAST(@NewValue AS VARCHAR(60)) ELSE UTRNo END, RevisionNo = @RevNo
            WHERE ReceiptId = @ReceiptId;
            COMMIT TRANSACTION;
            SELECT @ResultCode = 0, @Message = CONCAT(N'Receipt ', @RNo, N' revision ', @RevNo, N': ', @FieldName, N' corrected (no ledger impact).');
            RETURN 0;
        END;

        DECLARE @NewStd VARCHAR(20), @NewMode VARCHAR(10), @NewDate DATE, @NewAcc VARCHAR(20);
        IF @RevisionType = 'MODE'
        BEGIN
            SET @NewMode = UPPER(CAST(@NewValue AS VARCHAR(10)));
            IF @NewMode NOT IN ('CASH','UPI','GATEWAY','CHEQUE','NEFT','RTGS','IMPS','DD','CARD') OR @NewMode = @Mode THROW 52049, N'Choose a different valid payment mode.', 1;
            SET @NewAcc = dbo.Fn_FEE_ModeAccount(@NewMode);
        END;
        IF @RevisionType = 'DATE'
        BEGIN
            SET @NewDate = TRY_CONVERT(DATE, @NewValue);
            IF @NewDate IS NULL OR @NewDate = @RDate THROW 52049, N'Enter a different valid date (yyyy-MM-dd).', 1;
        END;
        IF @RevisionType = 'PARTY'
        BEGIN
            SET @NewStd = CAST(@NewValue AS VARCHAR(20));
            IF @NewStd = @Std OR NOT EXISTS (SELECT 1 FROM dbo.FEE_StudentDirectory WHERE GroupCode = @G AND BranchCode = @B AND SessionFor = @S AND StudentNo = @NewStd)
                THROW 52049, N'Choose a different existing student in the same branch and session.', 1;
        END;
        IF @RevisionType IN ('AMOUNT_UP','AMOUNT_DOWN') AND ISNULL(@Amount, 0) <= 0 THROW 52049, N'Enter the positive difference amount.', 1;
        IF @RevisionType = 'AMOUNT_DOWN' AND @Amount >= @Curr THROW 52049, N'A reduction to zero is a receipt cancellation, not an amount correction.', 1;
        IF @RevisionType = 'DISHONOUR' AND (@Mode NOT IN ('CHEQUE','DD') OR @Clear <> 'PENDING')
            THROW 52049, N'Only an uncleared cheque or DD can be dishonoured; use AMOUNT_DOWN or a refund otherwise.', 1;

        BEGIN TRANSACTION;
        DECLARE @First VARCHAR(20) = CASE WHEN @NewStd IS NOT NULL AND @NewStd < @Std THEN @NewStd ELSE @Std END,
                @Second VARCHAR(20) = CASE WHEN @NewStd IS NOT NULL AND @NewStd < @Std THEN @Std ELSE @NewStd END;
        EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @StudentNo = @First;
        IF @Second IS NOT NULL EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @StudentNo = @Second;
        IF @RevisionType IN ('AMOUNT_DOWN','DISHONOUR') EXEC dbo.Usp_FEE_Int_LockReceiptStudents @ReceiptId = @ReceiptId;

        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @EventType = 'RECEIPT_REVISION',
            @SourceDocumentType = 'RECEIPT_REVISION', @SourceDocumentId = @RevisionId, @StudentNo = @Std, @TransDate = @TransDate,
            @ReasonCode = @ReasonCode, @Remarks = @Remarks, @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = @CheckerId,
            @EnteredVia = @EnteredVia, @FinancialEventId = @FinancialEventId OUTPUT;

        DECLARE @J BIGINT, @J2 BIGINT, @Memo NVARCHAR(200) = CONCAT(@RNo, N' rev', @RevNo, N' ', LOWER(@RevisionType)), @Narr NVARCHAR(300),
                @Delta DECIMAL(12,2) = 0, @NewCurr DECIMAL(12,2) = @Curr, @NewStatus VARCHAR(12) = @RStatus, @NewClear VARCHAR(12) = @Clear,
                @FieldOut VARCHAR(50), @OldOut NVARCHAR(200), @NewOut NVARCHAR(200);
        SET @Narr = @Memo;

        IF @RevisionType = 'MODE'
        BEGIN
            SELECT @FieldOut = 'PaymentMode', @OldOut = @Mode, @NewOut = @NewMode;
            SET @NewClear = CASE WHEN @Clear = 'CLEARED' THEN 'CLEARED' WHEN @NewMode IN ('CHEQUE','DD') THEN 'PENDING' ELSE 'NA' END;
            -- money already settled / cleared into the bank stays there: no GL movement needed
            IF @Moved = 0 AND @CashAcc <> @NewAcc
            BEGIN
                EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;
                EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @NewAcc, @Debit = @Curr, @Narration = @Memo;
                EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @CashAcc, @Credit = @Curr, @Narration = @Memo;
            END;
            IF @Moved = 1 SET @NewAcc = NULL;   -- keep the account that now holds the money
        END
        ELSE IF @RevisionType = 'DATE'
        BEGIN
            SELECT @FieldOut = 'ReceiptDate', @OldOut = CONVERT(NVARCHAR(10), @RDate, 23), @NewOut = CONVERT(NVARCHAR(10), @NewDate, 23);
            DECLARE @Direct DECIMAL(12,2), @AdvPart DECIMAL(12,2);
            SELECT @Direct = ISNULL(SUM(ActiveAmount), 0) FROM dbo.vw_FEE_AllocationActive WHERE ReceiptId = @ReceiptId;
            SET @AdvPart = @Curr - @Direct;
            DECLARE @MemoRev NVARCHAR(200) = CONCAT(@Memo, N': reverse at ', @OldOut), @MemoNew NVARCHAR(200) = CONCAT(@Memo, N': repost at ', @NewOut);
            EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @MemoRev, @PostingDate = @RDate, @GLJournalId = @J OUTPUT;
            EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = '1200', @Debit = @Direct, @StudentNo = @Std, @Narration = @MemoRev;
            EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = '2100', @Debit = @AdvPart, @StudentNo = @Std, @Narration = @MemoRev;
            EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @CashAcc, @Credit = @Curr, @Narration = @MemoRev;
            EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @MemoNew, @PostingDate = @NewDate, @GLJournalId = @J2 OUTPUT;
            EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J2, @AccountCode = @CashAcc, @Debit = @Curr, @Narration = @MemoNew;
            EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J2, @AccountCode = '1200', @Credit = @Direct, @StudentNo = @Std, @Narration = @MemoNew;
            EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J2, @AccountCode = '2100', @Credit = @AdvPart, @StudentNo = @Std, @Narration = @MemoNew;
            -- FHL: reverse each active allocation at the old date and repost it at the new date (allocations themselves unchanged)
            DECLARE @Aid BIGINT, @H INT, @M TINYINT, @Act DECIMAL(12,2), @ChId BIGINT, @OrigT BIGINT, @NewT BIGINT;
            DECLARE da CURSOR LOCAL FAST_FORWARD FOR
                SELECT AllocationId, HeadId, MonthNoFor, ActiveAmount, ChallanId FROM dbo.vw_FEE_AllocationActive WHERE ReceiptId = @ReceiptId AND ActiveAmount > 0;
            OPEN da; FETCH NEXT FROM da INTO @Aid, @H, @M, @Act, @ChId;
            WHILE @@FETCH_STATUS = 0
            BEGIN
                SELECT TOP (1) @OrigT = TransId FROM dbo.FEE_FeeHeadLedger WHERE AllocationId = @Aid AND CrDr = 'CR' AND Bucket = 'HEAD' ORDER BY TransId DESC;
                EXEC dbo.Usp_FEE_Int_FHL @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @Bucket = 'HEAD', @HeadId = @H, @MonthNoFor = @M, @Amount = @Act,
                    @CrDr = 'DR', @TransType = 'ALLOC_REL', @Narration = @MemoRev, @ChallanId = @ChId, @ReceiptId = @ReceiptId, @AllocationId = @Aid,
                    @RevisionId = @RevisionId, @ReversalOfTransId = @OrigT, @TransDate = @RDate;
                EXEC dbo.Usp_FEE_Int_FHL @FinancialEventId = @FinancialEventId, @GLJournalId = @J2, @Bucket = 'HEAD', @HeadId = @H, @MonthNoFor = @M, @Amount = @Act,
                    @CrDr = 'CR', @TransType = 'RECV_ALLOC', @Narration = @MemoNew, @ChallanId = @ChId, @ReceiptId = @ReceiptId, @AllocationId = @Aid,
                    @RevisionId = @RevisionId, @TransDate = @NewDate, @TransId = @NewT OUTPUT;
                FETCH NEXT FROM da INTO @Aid, @H, @M, @Act, @ChId;
            END;
            CLOSE da; DEALLOCATE da;
            EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @SubAccount = 'RCV', @CrDr = 'DR', @Amount = @Direct, @ReceiptId = @ReceiptId, @Narration = @MemoRev;
            EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @SubAccount = 'RCV', @CrDr = 'CR', @Amount = @Direct, @ReceiptId = @ReceiptId, @Narration = @MemoNew;
        END
        ELSE IF @RevisionType = 'PARTY'
        BEGIN
            SELECT @FieldOut = 'StudentNo', @OldOut = @Std, @NewOut = @NewStd;
            DECLARE @DirectP DECIMAL(12,2), @LotsP DECIMAL(12,2);
            SELECT @DirectP = ISNULL(SUM(ActiveAmount), 0) FROM dbo.vw_FEE_AllocationActive WHERE ReceiptId = @ReceiptId;
            SELECT @LotsP = ISNULL(SUM(RemainingAmount), 0) FROM dbo.FEE_AdvanceLot WHERE SourceReceiptId = @ReceiptId AND StudentNo = @Std;
            IF @DirectP + @LotsP <> @Curr
                THROW 52050, N'Part of this receipt was already applied from advance or refunded. Reverse those first, then correct the student.', 1;
            EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;
            DECLARE @Rid BIGINT, @RLot BIGINT, @Ch2 BIGINT;
            DECLARE pa CURSOR LOCAL STATIC FOR
                SELECT AllocationId, ActiveAmount, ChallanId FROM dbo.vw_FEE_AllocationActive WHERE ReceiptId = @ReceiptId AND ActiveAmount > 0;
            OPEN pa; FETCH NEXT FROM pa INTO @Aid, @Act, @Ch2;
            WHILE @@FETCH_STATUS = 0
            BEGIN
                EXEC dbo.Usp_FEE_Int_Release @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @AllocationId = @Aid, @Amount = @Act,
                    @ReleaseType = 'RECEIPT_CORRECTION', @ToAdvance = 1, @WithSL = 1, @ReleaseId = @Rid OUTPUT, @LotId = @RLot OUTPUT;
                EXEC dbo.Usp_FEE_Int_RefreshChallanStatus @ChallanId = @Ch2;
                FETCH NEXT FROM pa INTO @Aid, @Act, @Ch2;
            END;
            CLOSE pa; DEALLOCATE pa;
            DECLARE @TrId BIGINT = NEXT VALUE FOR dbo.SEQ_FEE_AdvanceTransfer, @TrNo VARCHAR(30);
            SET @TrNo = CONCAT('TRF/', dbo.Fn_FEE_SessionShort(@S), '/', @TrId);
            INSERT dbo.FEE_AdvanceTransfer (TransferId, TransferNo, GroupCode, FromBranchCode, FromSessionFor, FromStudentNo, ToBranchCode, ToSessionFor,
                ToStudentNo, Amount, ReasonCode, MakerId, CheckerId, Status, FinancialEventId)
            VALUES (@TrId, @TrNo, @G, @B, @S, @Std, @B, @S, @NewStd, @Curr, @ReasonCode, @MakerId, @CheckerId, 'POSTED', @FinancialEventId);
            DECLARE @OldLot BIGINT, @Rem DECIMAL(12,2), @PCh BIGINT, @PH INT, @PM TINYINT, @NLot BIGINT, @Tx BIGINT, @NarrOut NVARCHAR(300), @NarrIn NVARCHAR(300);
            SET @NarrOut = CONCAT(@TrNo, N': receipt ', @RNo, N' moved to ', @NewStd);
            SET @NarrIn = CONCAT(@TrNo, N': receipt ', @RNo, N' moved from ', @Std);
            DECLARE pl CURSOR LOCAL STATIC FOR
                SELECT LotId, RemainingAmount, ProvenanceChallanId, ProvenanceHeadId, ProvenanceMonthNo FROM dbo.FEE_AdvanceLot
                WHERE SourceReceiptId = @ReceiptId AND StudentNo = @Std AND RemainingAmount > 0 ORDER BY LotId;
            OPEN pl; FETCH NEXT FROM pl INTO @OldLot, @Rem, @PCh, @PH, @PM;
            WHILE @@FETCH_STATUS = 0
            BEGIN
                EXEC dbo.Usp_FEE_Int_AdvanceDebitPost @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @LotId = @OldLot, @Amount = @Rem,
                    @TransType = 'ADV_TRANSFER_OUT', @TransferId = @TrId, @Narration = @NarrOut, @AdvanceTxnId = @Tx OUTPUT;
                EXEC dbo.Usp_FEE_Int_NewLot @FinancialEventId = @FinancialEventId, @StudentNo = @NewStd, @SourceReceiptId = @ReceiptId, @OriginType = 'TRANSFER_IN',
                    @ProvenanceChallanId = @PCh, @ProvenanceHeadId = @PH, @ProvenanceMonthNo = @PM, @Amount = @Rem, @LotId = @NLot OUTPUT;
                EXEC dbo.Usp_FEE_Int_AdvanceCreditPost @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @LotId = @NLot, @TransType = 'ADV_TRANSFER_IN',
                    @TransferId = @TrId, @Narration = @NarrIn, @AdvanceTxnId = @Tx OUTPUT;
                FETCH NEXT FROM pl INTO @OldLot, @Rem, @PCh, @PH, @PM;
            END;
            CLOSE pl; DEALLOCATE pl;
        END
        ELSE IF @RevisionType = 'AMOUNT_UP'
        BEGIN
            SELECT @FieldOut = 'Amount', @OldOut = CAST(@Curr AS NVARCHAR(30)), @NewOut = CAST(@Curr + @Amount AS NVARCHAR(30));
            SET @Delta = @Amount; SET @NewCurr = @Curr + @Amount;
        END
        ELSE /* AMOUNT_DOWN or DISHONOUR */
        BEGIN
            DECLARE @Cut DECIMAL(12,2) = CASE WHEN @RevisionType = 'DISHONOUR' THEN @Curr ELSE @Amount END;
            SELECT @FieldOut = CASE WHEN @RevisionType = 'DISHONOUR' THEN 'Status' ELSE 'Amount' END,
                   @OldOut = CASE WHEN @RevisionType = 'DISHONOUR' THEN N'POSTED' ELSE CAST(@Curr AS NVARCHAR(30)) END,
                   @NewOut = CASE WHEN @RevisionType = 'DISHONOUR' THEN N'DISHONOURED' ELSE CAST(@Curr - @Cut AS NVARCHAR(30)) END;
            SET @Delta = -@Cut; SET @NewCurr = @Curr - @Cut;
            IF @RevisionType = 'DISHONOUR' SELECT @NewStatus = 'DISHONOURED', @NewClear = 'DISHONOURED';
        END;

        INSERT dbo.FEE_ReceiptRevision (RevisionId, ReceiptId, RevisionNo, RevisionType, FieldName, OldValue, NewValue, AmountDelta, EvidenceRef,
            ReasonCode, Remarks, MakerId, CheckerId, Status, FinancialEventId)
        VALUES (@RevisionId, @ReceiptId, @RevNo, @RevisionType, @FieldOut, @OldOut, @NewOut, @Delta, @EvidenceRef,
            @ReasonCode, @Remarks, @MakerId, @CheckerId, 'POSTED', @FinancialEventId);

        IF @RevisionType = 'AMOUNT_UP'
        BEGIN
            DECLARE @ULot BIGINT, @UTx BIGINT;
            EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;
            EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @Hold, @Debit = @Amount, @Narration = @Memo;
            EXEC dbo.Usp_FEE_Int_NewLot @FinancialEventId = @FinancialEventId, @StudentNo = @Std, @SourceReceiptId = @ReceiptId,
                @OriginType = 'RECEIPT_CORRECTION', @Amount = @Amount, @LotId = @ULot OUTPUT;
            EXEC dbo.Usp_FEE_Int_AdvanceCreditPost @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @LotId = @ULot,
                @TransType = 'ADV_CR_RCPT_CORR', @Narration = @Memo, @AdvanceTxnId = @UTx OUTPUT;
        END
        ELSE IF @RevisionType IN ('AMOUNT_DOWN','DISHONOUR')
        BEGIN
            DECLARE @RelType VARCHAR(20) = CASE WHEN @RevisionType = 'DISHONOUR' THEN 'DISHONOUR' ELSE 'RECEIPT_CORRECTION' END;
            EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;
            DECLARE @CutAmt DECIMAL(12,2) = -@Delta;
            -- unused advance of this receipt first, then the challan lines it pays (directly or through an advance adjustment)
            EXEC dbo.Usp_FEE_Int_WithdrawReceipt @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @ReceiptId = @ReceiptId, @Amount = @CutAmt,
                @ReleaseType = @RelType, @Narration = @Memo;
            EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @Hold, @Credit = @CutAmt, @Narration = @Memo;
        END;

        UPDATE dbo.FEE_Receipt
        SET PaymentMode = ISNULL(@NewMode, PaymentMode), CashAccountCode = ISNULL(@NewAcc, CashAccountCode), ClearanceStatus = @NewClear,
            ReceiptDate = ISNULL(@NewDate, ReceiptDate), StudentNo = ISNULL(@NewStd, StudentNo), CurrentAmount = @NewCurr, Status = @NewStatus,
            RevisionNo = @RevNo
        WHERE ReceiptId = @ReceiptId;

        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J;
        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J2;
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(N'Receipt ', @RNo, N' revision ', @RevNo, N' (', @RevisionType, N') posted.');
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        IF CURSOR_STATUS('local', 'da') >= -1 DEALLOCATE da;
        IF CURSOR_STATUS('local', 'pa') >= -1 DEALLOCATE pa;
        IF CURSOR_STATUS('local', 'pl') >= -1 DEALLOCATE pl;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(),
               @RevisionId = NULL, @FinancialEventId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

/* Operation 5 - move part of a receipt's allocation to another challan line of the same student (no new receipt, no GL). */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_ReallocateReceipt
    @FromAllocationId BIGINT, @ToChallanLineId BIGINT, @Amount DECIMAL(12,2), @ReasonCode VARCHAR(40), @Remarks NVARCHAR(500) = NULL,
    @TransDate DATE = NULL, @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50), @CheckerId VARCHAR(50), @EnteredVia VARCHAR(100) = 'API/FeeMgt',
    @RevisionId BIGINT = NULL OUTPUT, @FinancialEventId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @G INT, @B INT, @S VARCHAR(9), @Std VARCHAR(20), @Rcpt BIGINT, @Fund VARCHAR(8), @Act DECIMAL(12,2), @FromLine BIGINT, @FromCh BIGINT,
            @ToCh BIGINT, @ToStd VARCHAR(20), @RNo VARCHAR(30), @RevNo INT;
    SELECT @Std = a.StudentNo, @Rcpt = a.ReceiptId, @Fund = a.FundingType, @Act = a.ActiveAmount, @FromLine = a.ChallanLineId, @FromCh = a.ChallanId,
           @G = a.GroupCode, @B = a.BranchCode
    FROM dbo.vw_FEE_AllocationActive a WHERE a.AllocationId = @FromAllocationId;
    SELECT @S = SessionFor, @RNo = ReceiptNo FROM dbo.FEE_Receipt WHERE ReceiptId = @Rcpt;
    SELECT @FinancialEventId = FinancialEventId, @RevisionId = SourceDocumentId FROM dbo.FEE_FinancialEvent
    WHERE GroupCode = @G AND BranchCode = @B AND IdempotencyKey = @IdempotencyKey;
    IF @FinancialEventId IS NOT NULL BEGIN SELECT @ResultCode = 0, @Message = N'Already processed.'; RETURN 0; END;
    SET @TransDate = ISNULL(@TransDate, CAST(SYSDATETIME() AS DATE));
    BEGIN TRY
        SELECT @ToCh = c.ChallanId, @ToStd = c.StudentNo FROM dbo.FEE_ChallanLine cl JOIN dbo.FEE_Challan c ON c.ChallanId = cl.ChallanId
        WHERE cl.ChallanLineId = @ToChallanLineId;
        IF @Fund IS NULL OR @Fund <> 'RECEIPT' THROW 52055, N'Only a receipt allocation can be reallocated (advance applications are reversed instead).', 1;
        IF @ToCh IS NULL OR @ToStd <> @Std THROW 52055, N'Target line must belong to the same student; use a student correction otherwise.', 1;
        IF @ToChallanLineId = @FromLine THROW 52055, N'Choose a different target line.', 1;
        IF ISNULL(@Amount, 0) <= 0 OR @Amount > @Act THROW 52055, N'Amount must be positive and not more than the active allocation.', 1;
        IF @CheckerId IS NULL THROW 52046, N'Reallocation needs an approver.', 1;

        BEGIN TRANSACTION;
        EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @StudentNo = @Std;
        SET @RevisionId = NEXT VALUE FOR dbo.SEQ_FEE_ReceiptRevision;
        SELECT @RevNo = ISNULL(MAX(RevisionNo), 1) + 1 FROM dbo.FEE_ReceiptRevision WHERE ReceiptId = @Rcpt;
        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @EventType = 'RECEIPT_REVISION',
            @SourceDocumentType = 'REALLOCATION', @SourceDocumentId = @RevisionId, @StudentNo = @Std, @TransDate = @TransDate,
            @ReasonCode = @ReasonCode, @Remarks = @Remarks, @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = @CheckerId,
            @EnteredVia = @EnteredVia, @FinancialEventId = @FinancialEventId OUTPUT;
        DECLARE @OldV NVARCHAR(200) = CONCAT(N'allocation ', @FromAllocationId, N' line ', @FromLine), @NewV NVARCHAR(200) = CONCAT(N'line ', @ToChallanLineId, N' amount ', @Amount);
        INSERT dbo.FEE_ReceiptRevision (RevisionId, ReceiptId, RevisionNo, RevisionType, FieldName, OldValue, NewValue, AmountDelta, ReasonCode, Remarks,
            MakerId, CheckerId, Status, FinancialEventId)
        VALUES (@RevisionId, @Rcpt, @RevNo, 'REALLOCATION', 'Allocation', @OldV, @NewV, 0, @ReasonCode, @Remarks, @MakerId, @CheckerId, 'POSTED', @FinancialEventId);
        DECLARE @Rid BIGINT, @Lot BIGINT, @NewAid BIGINT;
        EXEC dbo.Usp_FEE_Int_Release @FinancialEventId = @FinancialEventId, @GLJournalId = NULL, @AllocationId = @FromAllocationId, @Amount = @Amount,
            @ReleaseType = 'REALLOCATION', @ToAdvance = 0, @WithSL = 1, @ReleaseId = @Rid OUTPUT, @LotId = @Lot OUTPUT;
        EXEC dbo.Usp_FEE_Int_Allocate @FinancialEventId = @FinancialEventId, @GLJournalId = NULL, @FundingType = 'RECEIPT', @ReceiptId = @Rcpt,
            @ChallanLineId = @ToChallanLineId, @Amount = @Amount, @Kind = 'REALLOC', @ReallocatedFromAllocationId = @FromAllocationId, @WithSL = 1,
            @AllocationId = @NewAid OUTPUT;
        UPDATE dbo.FEE_Receipt SET RevisionNo = @RevNo WHERE ReceiptId = @Rcpt;
        EXEC dbo.Usp_FEE_Int_RefreshChallanStatus @ChallanId = @FromCh;
        EXEC dbo.Usp_FEE_Int_RefreshChallanStatus @ChallanId = @ToCh;
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(@Amount, N' of receipt ', @RNo, N' moved to line ', @ToChallanLineId, N'.');
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(),
               @RevisionId = NULL, @FinancialEventId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

/* =====================================================================
   F1. Operation 3b - Reopen a cancelled challan
   The demand reversed by the cancellation is restored on the same challan, so the fee is due again.
   Money that moved to advance stays in advance; use "Apply advance" if it should pay this challan.
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_ReopenChallan
    @ChallanId BIGINT, @ReasonCode VARCHAR(40), @Remarks NVARCHAR(500) = NULL,
    @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50), @CheckerId VARCHAR(50), @EnteredVia VARCHAR(100) = 'API/FeeMgt',
    @CancellationId BIGINT = NULL OUTPUT, @FinancialEventId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @G INT, @B INT, @S VARCHAR(9), @Std VARCHAR(20), @ChallanNo VARCHAR(30), @TransDate DATE = CAST(SYSDATETIME() AS DATE);
    SELECT @G = GroupCode, @B = BranchCode, @S = SessionFor, @Std = StudentNo, @ChallanNo = ChallanNo FROM dbo.FEE_Challan WHERE ChallanId = @ChallanId;
    SELECT @FinancialEventId = FinancialEventId, @CancellationId = SourceDocumentId FROM dbo.FEE_FinancialEvent
    WHERE GroupCode = @G AND BranchCode = @B AND IdempotencyKey = @IdempotencyKey;
    IF @FinancialEventId IS NOT NULL BEGIN SELECT @ResultCode = 0, @Message = N'Already processed; original reopening returned.'; RETURN 0; END;
    BEGIN TRY
        IF @ChallanNo IS NULL THROW 52121, N'Challan not found.', 1;
        IF @CheckerId IS NULL THROW 52121, N'Reopening a challan needs an approver.', 1;
        IF ISNULL(@ReasonCode, '') = '' THROW 52121, N'A reason is required.', 1;

        BEGIN TRANSACTION;
        EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @StudentNo = @Std;
        SELECT @CancellationId = CancellationId FROM dbo.vw_FEE_ReopenableChallan WHERE ChallanId = @ChallanId;
        IF @CancellationId IS NULL THROW 52120, N'Only a cancelled challan can be reopened.', 1;
        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @EventType = 'CHALLAN_REOPEN',
            @SourceDocumentType = 'CHALLAN_REOPEN', @SourceDocumentId = @CancellationId, @StudentNo = @Std, @TransDate = @TransDate,
            @ReasonCode = @ReasonCode, @Remarks = @Remarks, @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = @CheckerId,
            @EnteredVia = @EnteredVia, @FinancialEventId = @FinancialEventId OUTPUT;
        DECLARE @J BIGINT, @Amt DECIMAL(12,2), @Memo NVARCHAR(200) = CONCAT(N'Reopen ', @ChallanNo);
        EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;
        EXEC dbo.Usp_FEE_Int_ReopenChallan @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @ChallanId = @ChallanId, @Amount = @Amt OUTPUT;
        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J;
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(@ChallanNo, N' reopened. ', @Amt, N' is due again.');
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(),
               @CancellationId = NULL, @FinancialEventId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

/* =====================================================================
   F2. Operation 5b - Receipt cancellation
   The full current amount goes back to the payer. Wherever that money is now, it is taken back:
     - advance not used yet           -> removed from the advance balance
     - challans it pays directly      -> due again
     - challans it pays via advance   -> that part of the adjustment is reversed, due again
     - cancelled challans in @ReopenChallanIds (JSON array, e.g. [3,7]) -> reopened, their full demand is due again.
       Allowed only for challans this receipt had paid when they were cancelled.
   Cash side: credited to the account that holds the money now (cash, bank, gateway or cheque clearing).
   The receipt stays on record with amount 0 and status CANCELLED. Refused if part was already refunded.
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_CancelReceipt
    @ReceiptId BIGINT, @EvidenceRef NVARCHAR(200), @ReasonCode VARCHAR(40), @Remarks NVARCHAR(500) = NULL, @TransDate DATE = NULL,
    @ReopenChallanIds NVARCHAR(MAX) = NULL,
    @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50), @CheckerId VARCHAR(50), @EnteredVia VARCHAR(100) = 'API/FeeMgt',
    @RevisionId BIGINT = NULL OUTPUT, @FinancialEventId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @G INT, @B INT, @S VARCHAR(9), @Std VARCHAR(20), @Status VARCHAR(12), @Curr DECIMAL(12,2), @RDate DATE, @RNo VARCHAR(30), @RevNo INT, @Delta DECIMAL(12,2);
    SELECT @G = GroupCode, @B = BranchCode, @S = SessionFor, @RDate = ReceiptDate, @RNo = ReceiptNo FROM dbo.FEE_Receipt WHERE ReceiptId = @ReceiptId;
    SELECT @FinancialEventId = FinancialEventId, @RevisionId = SourceDocumentId FROM dbo.FEE_FinancialEvent
    WHERE GroupCode = @G AND BranchCode = @B AND IdempotencyKey = @IdempotencyKey;
    IF @FinancialEventId IS NOT NULL BEGIN SELECT @ResultCode = 0, @Message = N'Already processed; original cancellation returned.'; RETURN 0; END;
    BEGIN TRY
        IF @RNo IS NULL THROW 52100, N'Receipt not found.', 1;
        IF @CheckerId IS NULL THROW 52100, N'Receipt cancellation needs an approver.', 1;
        IF ISNULL(@ReasonCode, '') = '' THROW 52100, N'A reason is required.', 1;
        IF ISNULL(@EvidenceRef, '') = '' THROW 52047, N'Evidence of the money returned (voucher no., UTR, returned cheque) is required.', 1;
        IF @TransDate < @RDate THROW 52100, N'The cancellation date cannot be before the receipt date.', 1;
        IF @TransDate IS NULL
        BEGIN
            SET @TransDate = CAST(SYSDATETIME() AS DATE);
            IF @TransDate < @RDate SET @TransDate = @RDate;
        END;

        BEGIN TRANSACTION;
        EXEC dbo.Usp_FEE_Int_LockReceiptStudents @ReceiptId = @ReceiptId;
        -- read the receipt again under the lock: another approval may have changed it
        SELECT @Std = StudentNo, @Status = Status, @Curr = CurrentAmount FROM dbo.FEE_Receipt WITH (UPDLOCK) WHERE ReceiptId = @ReceiptId;
        IF @Status = 'CANCELLED' THROW 52100, N'Receipt is already cancelled.', 1;
        IF @Status <> 'POSTED' THROW 52100, N'A dishonoured receipt has no money left to cancel.', 1;

        SELECT @RevNo = ISNULL(MAX(RevisionNo), 1) + 1 FROM dbo.FEE_ReceiptRevision WHERE ReceiptId = @ReceiptId;
        SET @RevisionId = NEXT VALUE FOR dbo.SEQ_FEE_ReceiptRevision;
        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @EventType = 'RECEIPT_CANCEL',
            @SourceDocumentType = 'RECEIPT_CANCEL', @SourceDocumentId = @RevisionId, @StudentNo = @Std, @TransDate = @TransDate,
            @ReasonCode = @ReasonCode, @Remarks = @Remarks, @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = @CheckerId,
            @EnteredVia = @EnteredVia, @FinancialEventId = @FinancialEventId OUTPUT;

        DECLARE @J BIGINT, @Hold VARCHAR(20) = dbo.Fn_FEE_ReceiptHoldingAccount(@ReceiptId), @FromAdv DECIMAL(12,2), @Dues DECIMAL(12,2),
                @CanNo VARCHAR(30) = CONCAT('RCN/', dbo.Fn_FEE_SessionShort(@S), '/', @RevisionId);
        DECLARE @Memo NVARCHAR(200) = CONCAT(N'Cancel receipt ', @RNo, N' (', @CanNo, N')');
        EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;
        EXEC dbo.Usp_FEE_Int_WithdrawReceipt @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @ReceiptId = @ReceiptId, @Amount = @Curr,
            @ReleaseType = 'RECEIPT_CANCEL', @Narration = @Memo, @FromAdvance = @FromAdv OUTPUT, @DuesReopened = @Dues OUTPUT;

        -- cancelled challans this receipt had paid: put their demand back
        DECLARE @Ch BIGINT = 0, @ChAmt DECIMAL(12,2), @Reopened DECIMAL(12,2) = 0, @ReNos NVARCHAR(400);
        DECLARE @Re TABLE (ChallanId BIGINT PRIMARY KEY);
        IF @ReopenChallanIds IS NOT NULL INSERT @Re (ChallanId) SELECT DISTINCT CAST(value AS BIGINT) FROM OPENJSON(@ReopenChallanIds);
        IF EXISTS (SELECT 1 FROM @Re x WHERE NOT EXISTS
                     (SELECT 1 FROM dbo.FEE_ChallanCancellation cc JOIN dbo.FEE_AllocationRelease rel ON rel.FinancialEventId = cc.FinancialEventId
                      JOIN dbo.FEE_Allocation a ON a.AllocationId = rel.AllocationId AND a.ChallanId = cc.ChallanId
                      LEFT JOIN dbo.FEE_AdvanceLot lot ON lot.LotId = a.SourceLotId
                      WHERE cc.ChallanId = x.ChallanId AND (a.ReceiptId = @ReceiptId OR lot.SourceReceiptId = @ReceiptId)))
            THROW 52122, N'A challan to reopen was not paid by this receipt.', 1;
        DELETE x FROM @Re x JOIN dbo.FEE_Challan c ON c.ChallanId = x.ChallanId WHERE c.Status <> 'CANCELLED';   -- already open again meanwhile
        SELECT @ReNos = LEFT(STRING_AGG(CAST(c.ChallanNo AS NVARCHAR(MAX)), N', ') WITHIN GROUP (ORDER BY c.ChallanId), 400)
        FROM @Re x JOIN dbo.FEE_Challan c ON c.ChallanId = x.ChallanId;
        WHILE 1 = 1
        BEGIN
            SELECT @Ch = MIN(ChallanId) FROM @Re WHERE ChallanId > @Ch;
            IF @Ch IS NULL BREAK;
            EXEC dbo.Usp_FEE_Int_ReopenChallan @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @ChallanId = @Ch, @Amount = @ChAmt OUTPUT;
            SET @Reopened = @Reopened + @ChAmt;
        END;
        EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @Hold, @Credit = @Curr, @Narration = @Memo;

        SET @Delta = -@Curr;
        INSERT dbo.FEE_ReceiptRevision (RevisionId, ReceiptId, RevisionNo, RevisionType, FieldName, OldValue, NewValue, AmountDelta, EvidenceRef,
            ReasonCode, Remarks, MakerId, CheckerId, Status, FinancialEventId)
        VALUES (@RevisionId, @ReceiptId, @RevNo, 'CANCEL', 'Status', N'POSTED', CONCAT(N'CANCELLED ', @CanNo), @Delta, @EvidenceRef,
            @ReasonCode, @Remarks, @MakerId, @CheckerId, 'POSTED', @FinancialEventId);
        UPDATE dbo.FEE_Receipt
        SET Status = 'CANCELLED', CurrentAmount = 0, RevisionNo = @RevNo, ClearanceStatus = CASE WHEN ClearanceStatus = 'PENDING' THEN 'NA' ELSE ClearanceStatus END
        WHERE ReceiptId = @ReceiptId;
        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J;
        COMMIT TRANSACTION;

        SET @Message = CONCAT(@RNo, N' cancelled (', @CanNo, N'). ', @Curr, N' returned to the payer: ', @Dues, N' is due again, ', @FromAdv, N' removed from advance.',
            CASE WHEN @Reopened > 0 THEN CONCAT(N' Cancelled challan ', @ReNos, N' reopened: ', @Reopened, N' more is due.') END);
        -- an open refund request may no longer be covered; paying it would be refused, so tell the approver now
        IF EXISTS (SELECT 1 FROM dbo.FEE_StudentBalance b
                   WHERE b.GroupCode = @G AND b.BranchCode = @B AND b.SessionFor = @S
                     AND (b.StudentNo = @Std OR EXISTS (SELECT 1 FROM dbo.FEE_AdvanceLot l WHERE l.SourceReceiptId = @ReceiptId AND l.StudentNo = b.StudentNo))
                     AND b.AdvanceBalance < (SELECT SUM(f.Amount) FROM dbo.FEE_Refund f WHERE f.GroupCode = b.GroupCode AND f.BranchCode = b.BranchCode
                                             AND f.SessionFor = b.SessionFor AND f.StudentNo = b.StudentNo AND f.Status IN ('REQUESTED','APPROVED')))
            SET @Message = CONCAT(@Message, N' Note: an open refund request is now more than the advance left.');
        SET @ResultCode = 0;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(),
               @RevisionId = NULL, @FinancialEventId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

/* =====================================================================
   F3. Operation 5c - Receipt edit: add / remove / change fee heads and raise or lower the amount, in one posting
   @NewAmount : corrected receipt total (must stay above zero; use cancellation otherwise)
   @LinesJson : only the lines that change, with what this receipt pays on them before and after:
                [{"challanLineId":3001,"oldAmount":500,"newAmount":300}, ...]   newAmount 0 removes the head, oldAmount 0 adds it
                "removeDemand":true on a reduced or removed line also takes the part nobody has paid off the challan, so it is not due again
                {"headId":54,"monthNoFor":1,"newAmount":700} (no challanLineId) adds a head that is on no challan:
                its demand is raised on a new MISC challan in the same posting and paid by this receipt
   Money freed by a removed head pays the added heads first; whatever is left becomes the student's advance.
   Added heads can also use advance that this same receipt still holds.
   @ExpectedRevisionNo / oldAmount stop an approval from posting on top of a receipt that changed after the request.
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_EditReceipt
    @ReceiptId BIGINT, @NewAmount DECIMAL(12,2), @LinesJson NVARCHAR(MAX) = NULL, @ExpectedRevisionNo INT, @EvidenceRef NVARCHAR(200) = NULL,
    @ReasonCode VARCHAR(40), @Remarks NVARCHAR(500) = NULL, @TransDate DATE = NULL,
    @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50), @CheckerId VARCHAR(50), @EnteredVia VARCHAR(100) = 'API/FeeMgt',
    @RevisionId BIGINT = NULL OUTPUT, @FinancialEventId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @G INT, @B INT, @S VARCHAR(9), @Std VARCHAR(20), @Status VARCHAR(12), @Curr DECIMAL(12,2), @RDate DATE, @RNo VARCHAR(30), @CurRev INT, @RevNo INT;
    SELECT @G = GroupCode, @B = BranchCode, @S = SessionFor, @RDate = ReceiptDate, @RNo = ReceiptNo FROM dbo.FEE_Receipt WHERE ReceiptId = @ReceiptId;
    SELECT @FinancialEventId = FinancialEventId, @RevisionId = SourceDocumentId FROM dbo.FEE_FinancialEvent
    WHERE GroupCode = @G AND BranchCode = @B AND IdempotencyKey = @IdempotencyKey;
    IF @FinancialEventId IS NOT NULL BEGIN SELECT @ResultCode = 0, @Message = N'Already processed; original edit returned.'; RETURN 0; END;
    BEGIN TRY
        IF @RNo IS NULL THROW 52110, N'Receipt not found.', 1;
        IF @CheckerId IS NULL THROW 52110, N'A receipt edit needs an approver.', 1;
        IF ISNULL(@ReasonCode, '') = '' THROW 52110, N'A reason is required.', 1;
        IF ISNULL(@NewAmount, 0) <= 0 THROW 52110, N'The receipt amount must stay above zero; cancel the receipt instead.', 1;
        IF @TransDate < @RDate THROW 52110, N'The edit date cannot be before the receipt date.', 1;
        IF @TransDate IS NULL
        BEGIN
            SET @TransDate = CAST(SYSDATETIME() AS DATE);
            IF @TransDate < @RDate SET @TransDate = @RDate;
        END;

        DECLARE @L TABLE (Seq INT IDENTITY(1,1), LineId BIGINT, OldAmount DECIMAL(12,2), NewAmount DECIMAL(12,2), DropDemand BIT,
                          NewHeadId INT, NewMonth INT, Acc VARCHAR(20), Ord INT);      -- NewHeadId: head that is on no challan yet
        IF @LinesJson IS NOT NULL
            INSERT @L (LineId, OldAmount, NewAmount, DropDemand, NewHeadId, NewMonth)
            SELECT NULLIF(LineId, 0), ISNULL(OldAmount, 0), NewAmount, ISNULL(DropDemand, 0),
                   CASE WHEN ISNULL(LineId, 0) = 0 THEN HeadId END, CASE WHEN ISNULL(LineId, 0) = 0 THEN MonthNoFor END
            FROM OPENJSON(@LinesJson) WITH (LineId BIGINT '$.challanLineId', OldAmount DECIMAL(12,2) '$.oldAmount', NewAmount DECIMAL(12,2) '$.newAmount',
                DropDemand BIT '$.removeDemand', HeadId INT '$.headId', MonthNoFor INT '$.monthNoFor');
        IF EXISTS (SELECT 1 FROM @L WHERE (LineId IS NULL AND NewHeadId IS NULL) OR NewAmount IS NULL OR NewAmount < 0) THROW 52111, N'Fee head amounts must be zero or more.', 1;
        IF EXISTS (SELECT 1 FROM @L WHERE LineId IS NOT NULL GROUP BY LineId HAVING COUNT(*) > 1) THROW 52111, N'The same fee line appears twice.', 1;
        UPDATE l SET Acc = m.IncomeAccountCode, Ord = m.DisplayOrder
        FROM @L l JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = @G AND m.BranchCode = @B AND m.HeadId = l.NewHeadId AND m.IsActive = 1;
        IF EXISTS (SELECT 1 FROM @L WHERE LineId IS NULL AND (NewAmount = 0 OR OldAmount <> 0)) THROW 52111, N'A new fee head needs an amount greater than zero.', 1;
        IF EXISTS (SELECT 1 FROM @L WHERE LineId IS NULL AND (NewMonth IS NULL OR NewMonth NOT BETWEEN 1 AND 12)) THROW 52022, N'Month must be 1 to 12.', 1;
        IF EXISTS (SELECT 1 FROM @L WHERE LineId IS NULL AND Acc IS NULL) THROW 52024, N'Unknown or inactive fee head (no GL income account mapped).', 1;
        IF EXISTS (SELECT 1 FROM @L WHERE LineId IS NULL GROUP BY NewHeadId, NewMonth HAVING COUNT(*) > 1) THROW 52023, N'The same fee head and month appears twice.', 1;

        BEGIN TRANSACTION;
        EXEC dbo.Usp_FEE_Int_LockReceiptStudents @ReceiptId = @ReceiptId;
        SELECT @Std = StudentNo, @Status = Status, @Curr = CurrentAmount, @CurRev = RevisionNo FROM dbo.FEE_Receipt WITH (UPDLOCK) WHERE ReceiptId = @ReceiptId;
        IF @Status <> 'POSTED' THROW 52110, N'A cancelled or dishonoured receipt cannot be edited.', 1;
        IF @ExpectedRevisionNo IS NULL OR @CurRev <> @ExpectedRevisionNo
            THROW 52112, N'This receipt changed after the edit was prepared. Open it again and repeat the edit.', 1;
        IF EXISTS (SELECT 1 FROM @L l LEFT JOIN dbo.FEE_ChallanLine cl ON cl.ChallanLineId = l.LineId LEFT JOIN dbo.FEE_Challan c ON c.ChallanId = cl.ChallanId
                   WHERE l.LineId IS NOT NULL AND (c.ChallanId IS NULL OR c.StudentNo <> @Std OR c.GroupCode <> @G OR c.BranchCode <> @B OR c.SessionFor <> @S OR c.Status = 'CANCELLED'))
            THROW 52113, N'A fee line is not on an active challan of this student.', 1;
        IF EXISTS (SELECT 1 FROM @L l WHERE l.LineId IS NOT NULL AND l.OldAmount <> (SELECT ISNULL(SUM(a.ActiveAmount), 0) FROM dbo.vw_FEE_AllocationActive a
                                                             WHERE a.ChallanLineId = l.LineId AND (a.ReceiptId = @ReceiptId OR a.LotSourceReceiptId = @ReceiptId)))
            THROW 52112, N'What this receipt pays changed after the edit was prepared. Open it again and repeat the edit.', 1;
        DELETE @L WHERE OldAmount = NewAmount;
        -- a new head must not bill again what is still unpaid (after this edit) on an existing challan
        IF EXISTS (SELECT 1 FROM @L n
                   JOIN dbo.vw_FEE_ChallanLineOutstanding o ON o.GroupCode = @G AND o.BranchCode = @B AND o.SessionFor = @S AND o.StudentNo = @Std
                        AND o.HeadId = n.NewHeadId AND o.MonthNoFor = n.NewMonth AND o.ChallanStatus <> 'CANCELLED'
                   LEFT JOIN @L x ON x.LineId = o.ChallanLineId
                   WHERE n.LineId IS NULL AND ISNULL(x.DropDemand, 0) = 0 AND o.Outstanding + ISNULL(x.OldAmount - x.NewAmount, 0) > 0)
            THROW 52115, N'A new fee head is already due on a challan for the same month. Use that challan line instead of a new one.', 1;

        DECLARE @Delta DECIMAL(12,2) = @NewAmount - @Curr, @Freed DECIMAL(12,2), @Wanted DECIMAL(12,2), @OwnAdv DECIMAL(12,2), @Short DECIMAL(12,2), @msg NVARCHAR(400);
        IF @Delta = 0 AND NOT EXISTS (SELECT 1 FROM @L) THROW 52110, N'Nothing changes in this edit.', 1;
        IF @Delta <> 0 AND ISNULL(@EvidenceRef, '') = '' THROW 52047, N'Evidence (bank statement, cash count, voucher) is required when the amount changes.', 1;
        SELECT @Freed = ISNULL(SUM(CASE WHEN NewAmount < OldAmount THEN OldAmount - NewAmount ELSE 0 END), 0),
               @Wanted = ISNULL(SUM(CASE WHEN NewAmount > OldAmount THEN NewAmount - OldAmount ELSE 0 END), 0) FROM @L;
        SELECT @OwnAdv = ISNULL(SUM(RemainingAmount), 0) FROM dbo.FEE_AdvanceLot WHERE SourceReceiptId = @ReceiptId AND StudentNo = @Std;
        SET @Short = @Wanted - @Freed - @Delta - @OwnAdv;
        IF @Short > 0
        BEGIN
            SET @msg = CONCAT(N'The fee heads need ', @Short, N' more than this receipt has. Reduce a fee head or raise the receipt amount.');
            THROW 52114, @msg, 1;
        END;

        SELECT @RevNo = ISNULL(MAX(RevisionNo), 1) + 1 FROM dbo.FEE_ReceiptRevision WHERE ReceiptId = @ReceiptId;
        SET @RevisionId = NEXT VALUE FOR dbo.SEQ_FEE_ReceiptRevision;
        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @EventType = 'RECEIPT_EDIT',
            @SourceDocumentType = 'RECEIPT_EDIT', @SourceDocumentId = @RevisionId, @StudentNo = @Std, @TransDate = @TransDate,
            @ReasonCode = @ReasonCode, @Remarks = @Remarks, @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = @CheckerId,
            @EnteredVia = @EnteredVia, @FinancialEventId = @FinancialEventId OUTPUT;
        DECLARE @J BIGINT, @Memo NVARCHAR(200) = CONCAT(N'Edit receipt ', @RNo, N' rev', @RevNo), @Hold VARCHAR(20) = dbo.Fn_FEE_ReceiptHoldingAccount(@ReceiptId);
        EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;

        -- @Pool = money in hand during the edit: freed heads + extra cash, then spent on the cash cut, the added heads and finally advance.
        -- The @Short check above guarantees every loop below finds the money it looks for.
        DECLARE @Pool DECIMAL(12,2) = 0, @Left DECIMAL(12,2), @Take DECIMAL(12,2), @k INT = 1, @n INT, @Line BIGINT, @Old DECIMAL(12,2), @New DECIMAL(12,2),
                @Id BIGINT, @Avail DECIMAL(12,2), @Ch BIGINT, @H INT, @M TINYINT, @Rid BIGINT, @Lot BIGINT, @Aid BIGINT, @Tx BIGINT, @Cut DECIMAL(12,2),
                @Acc VARCHAR(20), @Narr NVARCHAR(300), @NewCh BIGINT, @NewNo VARCHAR(30), @NewTotal DECIMAL(12,2), @Dropped DECIMAL(12,2) = 0;
        SELECT @n = ISNULL(MAX(Seq), 0) FROM @L;

        -- 0) heads that are on no challan: raise their demand on a new MISC challan; step 3 pays it like any other added head
        SELECT @NewTotal = SUM(NewAmount) FROM @L WHERE LineId IS NULL;
        IF @NewTotal > 0
        BEGIN
            SET @NewCh = NEXT VALUE FOR dbo.SEQ_FEE_Challan;
            SET @NewNo = CONCAT('FC/', dbo.Fn_FEE_SessionShort(@S), '/', @NewCh);
            INSERT dbo.FEE_Challan (ChallanId, GroupCode, BranchCode, SessionFor, StudentNo, ClassCode, ChallanNo, ChallanType, ChallanDate, DueDate, Status, CreatedFinancialEventId, CreatedBy)
            VALUES (@NewCh, @G, @B, @S, @Std, (SELECT d.ClassCode FROM dbo.FEE_StudentDirectory d WHERE d.GroupCode = @G AND d.BranchCode = @B AND d.SessionFor = @S AND d.StudentNo = @Std),
                @NewNo, 'MISC', @TransDate, @TransDate, 'OPEN', @FinancialEventId, @MakerId);
            UPDATE @L SET LineId = NEXT VALUE FOR dbo.SEQ_FEE_ChallanLine WHERE LineId IS NULL;
            INSERT dbo.FEE_ChallanLine (ChallanLineId, ChallanId, HeadId, MonthNoFor, SessionFor, DisplayOrder, OriginalAmount, CurrentAmount)
            SELECT LineId, @NewCh, NewHeadId, NewMonth, @S, Ord, NewAmount, NewAmount FROM @L WHERE NewHeadId IS NOT NULL;
            SET @Narr = CONCAT(N'Demand ', @NewNo, N' (added on receipt ', @RNo, N')');
            EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = '1200', @Debit = @NewTotal, @StudentNo = @Std, @Narration = @Narr;
            WHILE @k <= @n
            BEGIN
                SET @Line = NULL;
                SELECT @Line = LineId, @H = NewHeadId, @M = NewMonth, @New = NewAmount, @Acc = Acc FROM @L WHERE Seq = @k AND NewHeadId IS NOT NULL;
                SET @k += 1;
                IF @Line IS NULL CONTINUE;
                EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @Acc, @Credit = @New, @HeadId = @H, @MonthNoFor = @M, @Narration = @Narr;
                EXEC dbo.Usp_FEE_Int_FHL @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @Bucket = 'HEAD', @HeadId = @H, @MonthNoFor = @M,
                    @Amount = @New, @CrDr = 'DR', @TransType = 'DEMAND', @Narration = @Narr, @ChallanId = @NewCh, @SourceLineId = @Line;
            END;
            EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @SubAccount = 'RCV', @CrDr = 'DR', @Amount = @NewTotal, @ChallanId = @NewCh, @Narration = @Narr;
            SET @k = 1;
        END;

        -- 1) removed or reduced heads
        WHILE @k <= @n
        BEGIN
            SET @Line = NULL;
            SELECT @Line = LineId, @Old = OldAmount, @New = NewAmount FROM @L WHERE Seq = @k AND NewAmount < OldAmount;
            SET @k += 1;
            IF @Line IS NULL CONTINUE;
            SET @Left = @Old - @New;
            WHILE @Left > 0
            BEGIN
                SELECT TOP (1) @Id = AllocationId, @Avail = ActiveAmount, @Ch = ChallanId FROM dbo.vw_FEE_AllocationActive
                WHERE ChallanLineId = @Line AND (ReceiptId = @ReceiptId OR LotSourceReceiptId = @ReceiptId) AND ActiveAmount > 0 ORDER BY AllocationId DESC;
                SET @Take = CASE WHEN @Avail < @Left THEN @Avail ELSE @Left END;
                EXEC dbo.Usp_FEE_Int_Release @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @AllocationId = @Id, @Amount = @Take,
                    @ReleaseType = 'RECEIPT_EDIT', @ToAdvance = 0, @WithSL = 1, @ReleaseId = @Rid OUTPUT, @LotId = @Lot OUTPUT;
                SELECT @Pool = @Pool + @Take, @Left = @Left - @Take;
            END;
            EXEC dbo.Usp_FEE_Int_RefreshChallanStatus @ChallanId = @Ch;
        END;

        -- 1b) removeDemand: the part of those lines that nobody pays now comes off the challan.
        --     A challan left with no demand at all is cancelled; otherwise it gets a normal amendment.
        DECLARE @Drops TABLE (Seq INT IDENTITY(1,1), ChallanId BIGINT, LineId BIGINT, HeadId INT, MonthNoFor TINYINT, OldDemand DECIMAL(12,2), Drp DECIMAL(12,2), Acc VARCHAR(20));
        INSERT @Drops (ChallanId, LineId, HeadId, MonthNoFor, OldDemand, Drp, Acc)
        SELECT o.ChallanId, o.ChallanLineId, o.HeadId, o.MonthNoFor, o.Demand, o.Outstanding, m.IncomeAccountCode
        FROM @L l JOIN dbo.vw_FEE_ChallanLineOutstanding o ON o.ChallanLineId = l.LineId
        LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = @G AND m.BranchCode = @B AND m.HeadId = o.HeadId
        WHERE l.DropDemand = 1 AND l.NewAmount < l.OldAmount AND o.Outstanding > 0 ORDER BY o.ChallanId, l.Seq;
        DECLARE @di INT, @DCh BIGINT = 0, @DNo VARCHAR(30), @DVer INT, @DAmt DECIMAL(12,2), @AmdId BIGINT, @AmdNo VARCHAR(30), @CanId BIGINT, @DNew DECIMAL(12,2);
        WHILE 1 = 1
        BEGIN
            SELECT @DCh = MIN(ChallanId) FROM @Drops WHERE ChallanId > @DCh;
            IF @DCh IS NULL BREAK;
            SELECT @DNo = ChallanNo, @DVer = CurrentVersion FROM dbo.FEE_Challan WHERE ChallanId = @DCh;
            SELECT @DAmt = SUM(Drp) FROM @Drops WHERE ChallanId = @DCh;
            SELECT @AmdId = NULL, @CanId = NULL;
            IF @DAmt = (SELECT SUM(CurrentAmount) FROM dbo.FEE_ChallanLine WHERE ChallanId = @DCh)
            BEGIN
                SET @CanId = NEXT VALUE FOR dbo.SEQ_FEE_ChallanCancellation;
                SET @AmdNo = CONCAT('CAN/', dbo.Fn_FEE_SessionShort(@S), '/', @CanId);
            END
            ELSE
            BEGIN
                SET @AmdId = NEXT VALUE FOR dbo.SEQ_FEE_ChallanAmendment;
                SET @AmdNo = CONCAT('AMD/', dbo.Fn_FEE_SessionShort(@S), '/', @AmdId);
                INSERT dbo.FEE_ChallanAmendment (AmendmentId, ChallanId, AmendmentNo, FromVersion, ToVersion, ReasonCode, Remarks, MakerId, CheckerId, Status, FinancialEventId)
                VALUES (@AmdId, @DCh, @AmdNo, @DVer, @DVer + 1, @ReasonCode, @Memo, @MakerId, @CheckerId, 'POSTED', @FinancialEventId);
            END;
            SET @Narr = CONCAT(@AmdNo, N': fee removed on receipt ', @RNo);
            SET @di = 0;
            WHILE 1 = 1
            BEGIN
                SELECT @di = MIN(Seq) FROM @Drops WHERE ChallanId = @DCh AND Seq > @di;
                IF @di IS NULL BREAK;
                SELECT @Line = LineId, @H = HeadId, @M = MonthNoFor, @Old = OldDemand, @Take = Drp, @DNew = OldDemand - Drp, @Acc = Acc FROM @Drops WHERE Seq = @di;
                UPDATE dbo.FEE_ChallanLine SET CurrentAmount = @DNew WHERE ChallanLineId = @Line;
                EXEC dbo.Usp_FEE_Int_FHL @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @Bucket = 'HEAD', @HeadId = @H, @MonthNoFor = @M,
                    @Amount = @Take, @CrDr = 'CR', @TransType = 'DEMAND_REV', @Narration = @Narr, @ChallanId = @DCh, @AmendmentId = @AmdId, @SourceLineId = @Line;
                EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @Acc, @Debit = @Take, @HeadId = @H, @MonthNoFor = @M, @Narration = @Narr;
                IF @AmdId IS NOT NULL
                    INSERT dbo.FEE_ChallanAmendmentLine (AmendmentId, ChallanLineId, HeadId, MonthNoFor, OldAmount, NewAmount, ReleasedToAdvance)
                    VALUES (@AmdId, @Line, @H, @M, @Old, @DNew, 0);
            END;
            EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = '1200', @Credit = @DAmt, @StudentNo = @Std, @Narration = @Narr;
            EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @SubAccount = 'RCV', @CrDr = 'CR', @Amount = @DAmt, @ChallanId = @DCh, @Narration = @Narr;
            IF @CanId IS NOT NULL
            BEGIN
                INSERT dbo.FEE_ChallanCancellation (CancellationId, ChallanId, CancellationNo, ReasonCode, Remarks, MakerId, CheckerId, Status, ReleasedToAdvance, FinancialEventId)
                VALUES (@CanId, @DCh, @AmdNo, @ReasonCode, @Memo, @MakerId, @CheckerId, 'POSTED', 0, @FinancialEventId);
                UPDATE dbo.FEE_Challan SET Status = 'CANCELLED' WHERE ChallanId = @DCh;
            END
            ELSE
            BEGIN
                UPDATE dbo.FEE_Challan SET CurrentVersion = @DVer + 1 WHERE ChallanId = @DCh;
                EXEC dbo.Usp_FEE_Int_RefreshChallanStatus @ChallanId = @DCh;
            END;
            SET @Dropped += @DAmt;
        END;

        -- 2) amount up: extra money in; amount down: money out, from the freed heads first and then from this receipt's unused advance
        IF @Delta > 0
        BEGIN
            EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @Hold, @Debit = @Delta, @Narration = @Memo;
            SET @Pool = @Pool + @Delta;
        END
        ELSE IF @Delta < 0
        BEGIN
            SET @Cut = -@Delta;
            SET @Take = CASE WHEN @Pool < @Cut THEN @Pool ELSE @Cut END;
            SELECT @Pool = @Pool - @Take, @Left = @Cut - @Take;
            WHILE @Left > 0
            BEGIN
                SELECT TOP (1) @Lot = LotId, @Avail = RemainingAmount FROM dbo.FEE_AdvanceLot
                WHERE SourceReceiptId = @ReceiptId AND StudentNo = @Std AND RemainingAmount > 0 ORDER BY LotId DESC;
                SET @Take = CASE WHEN @Avail < @Left THEN @Avail ELSE @Left END;
                EXEC dbo.Usp_FEE_Int_AdvanceDebitPost @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @LotId = @Lot, @Amount = @Take,
                    @TransType = 'RCPT_CORR_DOWN', @Narration = @Memo, @AdvanceTxnId = @Tx OUTPUT;
                SET @Left = @Left - @Take;
            END;
            EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @Hold, @Credit = @Cut, @Narration = @Memo;
        END;

        -- 3) added or raised heads: money in hand first, then advance this receipt still holds
        SET @k = 1;
        WHILE @k <= @n
        BEGIN
            SET @Line = NULL;
            SELECT @Line = l.LineId, @Old = l.OldAmount, @New = l.NewAmount, @H = cl.HeadId, @M = cl.MonthNoFor, @Ch = cl.ChallanId
            FROM @L l JOIN dbo.FEE_ChallanLine cl ON cl.ChallanLineId = l.LineId WHERE l.Seq = @k AND l.NewAmount > l.OldAmount;
            SET @k += 1;
            IF @Line IS NULL CONTINUE;
            SET @Left = @New - @Old;
            SET @Take = CASE WHEN @Pool < @Left THEN @Pool ELSE @Left END;
            IF @Take > 0
            BEGIN
                EXEC dbo.Usp_FEE_Int_Allocate @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @FundingType = 'RECEIPT', @ReceiptId = @ReceiptId,
                    @ChallanLineId = @Line, @Amount = @Take, @WithSL = 1, @AllocationId = @Aid OUTPUT;
                SELECT @Pool = @Pool - @Take, @Left = @Left - @Take;
            END;
            WHILE @Left > 0
            BEGIN
                SELECT TOP (1) @Lot = LotId, @Avail = RemainingAmount FROM dbo.FEE_AdvanceLot
                WHERE SourceReceiptId = @ReceiptId AND StudentNo = @Std AND RemainingAmount > 0 ORDER BY LotId;
                SET @Take = CASE WHEN @Avail < @Left THEN @Avail ELSE @Left END;
                EXEC dbo.Usp_FEE_Int_Allocate @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @FundingType = 'ADVANCE', @LotId = @Lot,
                    @ChallanLineId = @Line, @Amount = @Take, @WithSL = 1, @AllocationId = @Aid OUTPUT;
                EXEC dbo.Usp_FEE_Int_AdvanceDebitPost @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @LotId = @Lot, @Amount = @Take,
                    @TransType = 'ADV_APPLY', @AllocationId = @Aid, @HeadId = @H, @MonthNoFor = @M, @ChallanId = @Ch, @Narration = @Memo, @AdvanceTxnId = @Tx OUTPUT;
                SET @Left = @Left - @Take;
            END;
            EXEC dbo.Usp_FEE_Int_RefreshChallanStatus @ChallanId = @Ch;
        END;

        -- 4) whatever is left is the student's advance
        IF @Pool > 0
        BEGIN
            EXEC dbo.Usp_FEE_Int_NewLot @FinancialEventId = @FinancialEventId, @StudentNo = @Std, @SourceReceiptId = @ReceiptId,
                @OriginType = 'RECEIPT_CORRECTION', @Amount = @Pool, @LotId = @Lot OUTPUT;
            EXEC dbo.Usp_FEE_Int_AdvanceCreditPost @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @LotId = @Lot,
                @TransType = 'ADV_CR_RCPT_CORR', @Narration = @Memo, @AdvanceTxnId = @Tx OUTPUT;
        END;

        DECLARE @Heads NVARCHAR(MAX) = (SELECT STRING_AGG(CAST(CONCAT(ISNULL(m.HeadName, CONCAT(N'Head ', cl.HeadId)), N' ',
                LEFT(DATENAME(MONTH, DATEFROMPARTS(2000, cl.MonthNoFor, 1)), 3), N': ', l.OldAmount, N' -> ', l.NewAmount,
                CASE WHEN l.NewHeadId IS NOT NULL THEN N' (new fee)' WHEN l.DropDemand = 1 AND l.NewAmount < l.OldAmount THEN N' (fee removed)' END) AS NVARCHAR(MAX)), N'; ') WITHIN GROUP (ORDER BY l.Seq)
            FROM @L l JOIN dbo.FEE_ChallanLine cl ON cl.ChallanLineId = l.LineId
            LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = @G AND m.BranchCode = @B AND m.HeadId = cl.HeadId);
        INSERT dbo.FEE_ReceiptRevision (RevisionId, ReceiptId, RevisionNo, RevisionType, FieldName, OldValue, NewValue, AmountDelta, EvidenceRef,
            ReasonCode, Remarks, MakerId, CheckerId, Status, FinancialEventId)
        VALUES (@RevisionId, @ReceiptId, @RevNo, 'EDIT', 'Amount / fee heads', CAST(@Curr AS NVARCHAR(30)),
            LEFT(CONCAT(@NewAmount, CASE WHEN @Heads IS NULL THEN N'' ELSE CONCAT(N' | ', @Heads) END), 200), @Delta, NULLIF(@EvidenceRef, ''),
            @ReasonCode, @Remarks, @MakerId, @CheckerId, 'POSTED', @FinancialEventId);
        UPDATE dbo.FEE_Receipt SET CurrentAmount = @NewAmount, RevisionNo = @RevNo WHERE ReceiptId = @ReceiptId;
        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J;
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(N'Receipt ', @RNo, N' edited (revision ', @RevNo, N'): amount ', @Curr, N' -> ', @NewAmount,
            N', fee heads reduced by ', @Freed, N', added ', @Wanted, N'.',
            CASE WHEN @NewNo IS NOT NULL THEN CONCAT(N' New fee of ', @NewTotal, N' is on challan ', @NewNo, N'.') END,
            CASE WHEN @Dropped > 0 THEN CONCAT(N' ', @Dropped, N' of demand removed, so it is not due.') END);
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(),
               @RevisionId = NULL, @FinancialEventId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

/* =====================================================================
   G. Operation 7 - Advance adjustment and its reversal
   @ItemsJson: [{"challanLineId":3001,"amount":500}] or NULL to fill @ChallanId lines by DisplayOrder
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_AdjustAdvance
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20), @ChallanId BIGINT = NULL, @Amount DECIMAL(12,2) = NULL,
    @ItemsJson NVARCHAR(MAX) = NULL, @ReasonCode VARCHAR(40) = 'ADVANCE_APPLIED', @Remarks NVARCHAR(500) = NULL, @TransDate DATE = NULL,
    @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50), @CheckerId VARCHAR(50), @EnteredVia VARCHAR(100) = 'API/FeeMgt',
    @AdjustmentId BIGINT = NULL OUTPUT, @FinancialEventId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    SELECT @FinancialEventId = FinancialEventId, @AdjustmentId = SourceDocumentId FROM dbo.FEE_FinancialEvent
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND IdempotencyKey = @IdempotencyKey;
    IF @FinancialEventId IS NOT NULL BEGIN SELECT @ResultCode = 0, @Message = N'Already processed.'; RETURN 0; END;
    SET @TransDate = ISNULL(@TransDate, CAST(SYSDATETIME() AS DATE));
    BEGIN TRY
        IF @CheckerId IS NULL THROW 52060, N'Advance adjustment needs an approver.', 1;
        BEGIN TRANSACTION;
        EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionFor = @SessionFor, @StudentNo = @StudentNo;

        DECLARE @Avail DECIMAL(12,2);
        SELECT @Avail = ISNULL(SUM(RemainingAmount), 0) FROM dbo.FEE_AdvanceLot
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND StudentNo = @StudentNo;

        DECLARE @Items TABLE (Seq INT IDENTITY(1,1), ChallanLineId BIGINT, Amount DECIMAL(12,2));
        IF @ItemsJson IS NOT NULL AND ISJSON(@ItemsJson) = 1 AND LEN(@ItemsJson) > 2
            INSERT @Items (ChallanLineId, Amount)
            SELECT ChallanLineId, Amount FROM OPENJSON(@ItemsJson) WITH (ChallanLineId BIGINT '$.challanLineId', Amount DECIMAL(12,2) '$.amount') WHERE Amount > 0;
        ELSE
        BEGIN
            DECLARE @Cap DECIMAL(12,2) = CASE WHEN @Amount IS NULL OR @Amount > @Avail THEN @Avail ELSE @Amount END;
            IF @Amount IS NOT NULL AND @Amount > @Avail
            BEGIN
                DECLARE @m1 NVARCHAR(400) = CONCAT(N'Requested ', @Amount, N' but only ', @Avail, N' advance is available.');
                THROW 52061, @m1, 1;
            END;
            ;WITH o AS (
                SELECT v.ChallanLineId, v.Outstanding,
                       SUM(v.Outstanding) OVER (ORDER BY c.ChallanDate, c.ChallanId, v.DisplayOrder, v.MonthNoFor, v.ChallanLineId ROWS UNBOUNDED PRECEDING) AS Cum,
                       ROW_NUMBER() OVER (ORDER BY c.ChallanDate, c.ChallanId, v.DisplayOrder, v.MonthNoFor, v.ChallanLineId) AS Rn
                FROM dbo.vw_FEE_ChallanLineOutstanding v JOIN dbo.FEE_Challan c ON c.ChallanId = v.ChallanId
                WHERE v.GroupCode = @GroupCode AND v.BranchCode = @BranchCode AND v.SessionFor = @SessionFor AND v.StudentNo = @StudentNo
                  AND v.ChallanStatus <> 'CANCELLED' AND v.Outstanding > 0 AND (@ChallanId IS NULL OR v.ChallanId = @ChallanId))
            INSERT @Items (ChallanLineId, Amount)
            SELECT ChallanLineId, CASE WHEN Cum <= @Cap THEN Outstanding ELSE @Cap - (Cum - Outstanding) END
            FROM o WHERE Cum - Outstanding < @Cap ORDER BY Rn;
        END;

        DECLARE @Total DECIMAL(12,2) = (SELECT ISNULL(SUM(Amount), 0) FROM @Items);
        IF @Total = 0 THROW 52062, N'Nothing to adjust: no outstanding demand or no advance available.', 1;
        IF @Total > @Avail
        BEGIN
            DECLARE @m2 NVARCHAR(400) = CONCAT(N'ADV_INSUFFICIENT: requested ', @Total, N', available ', @Avail, N'.');
            THROW 52061, @m2, 1;
        END;
        IF EXISTS (SELECT 1 FROM @Items i JOIN dbo.FEE_ChallanLine cl ON cl.ChallanLineId = i.ChallanLineId JOIN dbo.FEE_Challan c ON c.ChallanId = cl.ChallanId
                   WHERE c.StudentNo <> @StudentNo OR c.SessionFor <> @SessionFor OR c.BranchCode <> @BranchCode)
            THROW 52063, N'Advance can be applied only to this student''s challans in the same branch and session (Q-11).', 1;

        SET @AdjustmentId = NEXT VALUE FOR dbo.SEQ_FEE_AdvanceAdjustment;
        DECLARE @AdjNo VARCHAR(30) = CONCAT('AAD/', dbo.Fn_FEE_SessionShort(@SessionFor), '/', @AdjustmentId);
        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionFor = @SessionFor, @EventType = 'ADVANCE_ADJUST',
            @SourceDocumentType = 'ADVANCE_ADJUSTMENT', @SourceDocumentId = @AdjustmentId, @StudentNo = @StudentNo, @TransDate = @TransDate,
            @ReasonCode = @ReasonCode, @Remarks = @Remarks, @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = @CheckerId,
            @EnteredVia = @EnteredVia, @FinancialEventId = @FinancialEventId OUTPUT;
        INSERT dbo.FEE_AdvanceAdjustment (AdjustmentId, GroupCode, BranchCode, SessionFor, StudentNo, AdjustmentNo, Amount, ReasonCode, MakerId, CheckerId, Status, FinancialEventId)
        VALUES (@AdjustmentId, @GroupCode, @BranchCode, @SessionFor, @StudentNo, @AdjNo, @Total, @ReasonCode, @MakerId, @CheckerId, 'POSTED', @FinancialEventId);

        DECLARE @J BIGINT, @Memo NVARCHAR(200) = CONCAT(N'Advance adjustment ', @AdjNo);
        EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;

        DECLARE @i INT = 1, @n INT, @Lid BIGINT, @Amt DECIMAL(12,2), @Left DECIMAL(12,2), @Lot BIGINT, @LRem DECIMAL(12,2), @Take DECIMAL(12,2),
                @Aid BIGINT, @Tx BIGINT, @H INT, @M TINYINT, @Ch BIGINT, @Narr NVARCHAR(300);
        SELECT @n = COUNT(*) FROM @Items;
        WHILE @i <= @n
        BEGIN
            SELECT @Lid = i.ChallanLineId, @Amt = i.Amount, @H = cl.HeadId, @M = cl.MonthNoFor, @Ch = cl.ChallanId
            FROM @Items i JOIN dbo.FEE_ChallanLine cl ON cl.ChallanLineId = i.ChallanLineId WHERE i.Seq = @i;
            SET @Left = @Amt;
            WHILE @Left > 0
            BEGIN
                SET @Lot = NULL;
                SELECT TOP (1) @Lot = LotId, @LRem = RemainingAmount FROM dbo.FEE_AdvanceLot
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND StudentNo = @StudentNo AND RemainingAmount > 0
                ORDER BY LotId;
                IF @Lot IS NULL THROW 52061, N'ADV_INSUFFICIENT: advance ran out during adjustment.', 1;
                SET @Take = CASE WHEN @LRem < @Left THEN @LRem ELSE @Left END;
                SET @Narr = CONCAT(@AdjNo, N': lot ', @Lot, N' applied');
                EXEC dbo.Usp_FEE_Int_Allocate @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @FundingType = 'ADVANCE', @LotId = @Lot,
                    @AdjustmentId = @AdjustmentId, @ChallanLineId = @Lid, @Amount = @Take, @WithSL = 0, @AllocationId = @Aid OUTPUT;
                EXEC dbo.Usp_FEE_Int_AdvanceDebitPost @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @LotId = @Lot, @Amount = @Take,
                    @TransType = 'ADV_APPLY', @AllocationId = @Aid, @HeadId = @H, @MonthNoFor = @M, @ChallanId = @Ch, @Narration = @Narr, @WithSL = 0,
                    @AdvanceTxnId = @Tx OUTPUT;
                SET @Left -= @Take;
            END;
            EXEC dbo.Usp_FEE_Int_RefreshChallanStatus @ChallanId = @Ch;
            SET @i += 1;
        END;
        DECLARE @N1 NVARCHAR(300) = CONCAT(@AdjNo, N': advance applied'), @N2 NVARCHAR(300) = CONCAT(@AdjNo, N': challan settled from advance');
        EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @SubAccount = 'ADV', @CrDr = 'DR', @Amount = @Total, @Narration = @N1;
        EXEC dbo.Usp_FEE_Int_SL @FinancialEventId = @FinancialEventId, @SubAccount = 'RCV', @CrDr = 'CR', @Amount = @Total, @Narration = @N2;
        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J;
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(@AdjNo, N': ', @Total, N' applied from advance. No receipt created.');
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(),
               @AdjustmentId = NULL, @FinancialEventId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_ReverseAdjustment
    @AdjustmentId BIGINT, @ReasonCode VARCHAR(40), @Remarks NVARCHAR(500) = NULL, @TransDate DATE = NULL,
    @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50), @CheckerId VARCHAR(50), @EnteredVia VARCHAR(100) = 'API/FeeMgt',
    @ReversalId BIGINT = NULL OUTPUT, @FinancialEventId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @G INT, @B INT, @S VARCHAR(9), @Std VARCHAR(20), @IsRev BIT, @AdjNo VARCHAR(30);
    SELECT @G = GroupCode, @B = BranchCode, @S = SessionFor, @Std = StudentNo, @IsRev = IsReversal, @AdjNo = AdjustmentNo
    FROM dbo.FEE_AdvanceAdjustment WHERE AdjustmentId = @AdjustmentId AND Status = 'POSTED';
    SELECT @FinancialEventId = FinancialEventId, @ReversalId = SourceDocumentId FROM dbo.FEE_FinancialEvent
    WHERE GroupCode = @G AND BranchCode = @B AND IdempotencyKey = @IdempotencyKey;
    IF @FinancialEventId IS NOT NULL BEGIN SELECT @ResultCode = 0, @Message = N'Already processed.'; RETURN 0; END;
    SET @TransDate = ISNULL(@TransDate, CAST(SYSDATETIME() AS DATE));
    BEGIN TRY
        IF @Std IS NULL OR @IsRev = 1 THROW 52065, N'Posted advance adjustment not found (a reversal cannot be reversed).', 1;
        IF @CheckerId IS NULL THROW 52065, N'Reversal needs an approver.', 1;
        DECLARE @Total DECIMAL(12,2) = (SELECT ISNULL(SUM(a.ActiveAmount), 0) FROM dbo.vw_FEE_AllocationActive a
                                        JOIN dbo.FEE_Allocation x ON x.AllocationId = a.AllocationId WHERE x.AdvanceAdjustmentId = @AdjustmentId);
        IF @Total = 0 THROW 52066, N'Nothing left to reverse on this adjustment.', 1;

        BEGIN TRANSACTION;
        EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @StudentNo = @Std;
        SET @ReversalId = NEXT VALUE FOR dbo.SEQ_FEE_AdvanceAdjustment;
        DECLARE @RevNo VARCHAR(30) = CONCAT('AAR/', dbo.Fn_FEE_SessionShort(@S), '/', @ReversalId);
        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @EventType = 'ADVANCE_ADJUST_REVERSAL',
            @SourceDocumentType = 'ADVANCE_ADJ_REVERSAL', @SourceDocumentId = @ReversalId, @StudentNo = @Std, @TransDate = @TransDate,
            @ReasonCode = @ReasonCode, @Remarks = @Remarks, @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = @CheckerId,
            @EnteredVia = @EnteredVia, @FinancialEventId = @FinancialEventId OUTPUT;
        INSERT dbo.FEE_AdvanceAdjustment (AdjustmentId, GroupCode, BranchCode, SessionFor, StudentNo, AdjustmentNo, Amount, IsReversal, ReversalOfAdjustmentId,
            ReasonCode, MakerId, CheckerId, Status, FinancialEventId)
        VALUES (@ReversalId, @G, @B, @S, @Std, @RevNo, @Total, 1, @AdjustmentId, @ReasonCode, @MakerId, @CheckerId, 'POSTED', @FinancialEventId);
        DECLARE @J BIGINT, @Memo NVARCHAR(200) = CONCAT(N'Reverse ', @AdjNo, N' (', @RevNo, N')');
        EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;
        DECLARE @Aid BIGINT, @Act DECIMAL(12,2), @Ch BIGINT, @Rid BIGINT, @Lot BIGINT;
        DECLARE ra CURSOR LOCAL STATIC FOR
            SELECT a.AllocationId, a.ActiveAmount, a.ChallanId FROM dbo.vw_FEE_AllocationActive a
            JOIN dbo.FEE_Allocation x ON x.AllocationId = a.AllocationId WHERE x.AdvanceAdjustmentId = @AdjustmentId AND a.ActiveAmount > 0;
        OPEN ra; FETCH NEXT FROM ra INTO @Aid, @Act, @Ch;
        WHILE @@FETCH_STATUS = 0
        BEGIN
            EXEC dbo.Usp_FEE_Int_Release @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @AllocationId = @Aid, @Amount = @Act,
                @ReleaseType = 'ADJUSTMENT_REVERSAL', @ToAdvance = 1, @WithSL = 1, @ReleaseId = @Rid OUTPUT, @LotId = @Lot OUTPUT;
            EXEC dbo.Usp_FEE_Int_RefreshChallanStatus @ChallanId = @Ch;
            FETCH NEXT FROM ra INTO @Aid, @Act, @Ch;
        END;
        CLOSE ra; DEALLOCATE ra;
        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J;
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(@RevNo, N': ', @Total, N' returned to advance.');
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        IF CURSOR_STATUS('local', 'ra') >= -1 DEALLOCATE ra;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(),
               @ReversalId = NULL, @FinancialEventId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

/* Advance transfer between two students of the same branch and session (cross-session/branch blocked, Q-11). */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_TransferAdvance
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @FromStudentNo VARCHAR(20), @ToStudentNo VARCHAR(20), @Amount DECIMAL(12,2),
    @ReasonCode VARCHAR(40), @Remarks NVARCHAR(500) = NULL, @TransDate DATE = NULL,
    @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50), @CheckerId VARCHAR(50), @EnteredVia VARCHAR(100) = 'API/FeeMgt',
    @TransferId BIGINT = NULL OUTPUT, @FinancialEventId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    SELECT @FinancialEventId = FinancialEventId, @TransferId = SourceDocumentId FROM dbo.FEE_FinancialEvent
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND IdempotencyKey = @IdempotencyKey;
    IF @FinancialEventId IS NOT NULL BEGIN SELECT @ResultCode = 0, @Message = N'Already processed.'; RETURN 0; END;
    SET @TransDate = ISNULL(@TransDate, CAST(SYSDATETIME() AS DATE));
    BEGIN TRY
        IF @FromStudentNo = @ToStudentNo THROW 52070, N'Choose two different students.', 1;
        IF ISNULL(@Amount, 0) <= 0 THROW 52070, N'Amount must be greater than zero.', 1;
        IF @CheckerId IS NULL THROW 52070, N'Advance transfer needs an approver.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.FEE_StudentDirectory WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND StudentNo = @ToStudentNo)
            THROW 52027, N'Target student not found in this branch and session.', 1;
        BEGIN TRANSACTION;
        DECLARE @First VARCHAR(20) = CASE WHEN @FromStudentNo < @ToStudentNo THEN @FromStudentNo ELSE @ToStudentNo END,
                @Second VARCHAR(20) = CASE WHEN @FromStudentNo < @ToStudentNo THEN @ToStudentNo ELSE @FromStudentNo END;
        EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionFor = @SessionFor, @StudentNo = @First;
        EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionFor = @SessionFor, @StudentNo = @Second;
        DECLARE @Avail DECIMAL(12,2) = (SELECT ISNULL(SUM(RemainingAmount), 0) FROM dbo.FEE_AdvanceLot
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND StudentNo = @FromStudentNo);
        IF @Amount > @Avail
        BEGIN
            DECLARE @m NVARCHAR(400) = CONCAT(N'Only ', @Avail, N' advance is available to transfer.');
            THROW 52071, @m, 1;
        END;
        SET @TransferId = NEXT VALUE FOR dbo.SEQ_FEE_AdvanceTransfer;
        DECLARE @TrNo VARCHAR(30) = CONCAT('TRF/', dbo.Fn_FEE_SessionShort(@SessionFor), '/', @TransferId);
        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionFor = @SessionFor, @EventType = 'ADVANCE_TRANSFER',
            @SourceDocumentType = 'ADVANCE_TRANSFER', @SourceDocumentId = @TransferId, @StudentNo = @FromStudentNo, @TransDate = @TransDate,
            @ReasonCode = @ReasonCode, @Remarks = @Remarks, @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = @CheckerId,
            @EnteredVia = @EnteredVia, @FinancialEventId = @FinancialEventId OUTPUT;
        INSERT dbo.FEE_AdvanceTransfer (TransferId, TransferNo, GroupCode, FromBranchCode, FromSessionFor, FromStudentNo, ToBranchCode, ToSessionFor,
            ToStudentNo, Amount, ReasonCode, MakerId, CheckerId, Status, FinancialEventId)
        VALUES (@TransferId, @TrNo, @GroupCode, @BranchCode, @SessionFor, @FromStudentNo, @BranchCode, @SessionFor, @ToStudentNo, @Amount,
            @ReasonCode, @MakerId, @CheckerId, 'POSTED', @FinancialEventId);
        DECLARE @J BIGINT, @Memo NVARCHAR(200) = CONCAT(N'Advance transfer ', @TrNo, N' ', @FromStudentNo, N' -> ', @ToStudentNo);
        EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;
        DECLARE @Left DECIMAL(12,2) = @Amount, @Lot BIGINT, @Rem DECIMAL(12,2), @Rcpt BIGINT, @PCh BIGINT, @PH INT, @PM TINYINT, @Take DECIMAL(12,2),
                @NLot BIGINT, @Tx BIGINT;
        WHILE @Left > 0
        BEGIN
            SET @Lot = NULL;
            SELECT TOP (1) @Lot = LotId, @Rem = RemainingAmount, @Rcpt = SourceReceiptId, @PCh = ProvenanceChallanId, @PH = ProvenanceHeadId, @PM = ProvenanceMonthNo
            FROM dbo.FEE_AdvanceLot
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND StudentNo = @FromStudentNo AND RemainingAmount > 0
            ORDER BY LotId;
            IF @Lot IS NULL BREAK;
            SET @Take = CASE WHEN @Rem < @Left THEN @Rem ELSE @Left END;
            EXEC dbo.Usp_FEE_Int_AdvanceDebitPost @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @LotId = @Lot, @Amount = @Take,
                @TransType = 'ADV_TRANSFER_OUT', @TransferId = @TransferId, @Narration = @Memo, @AdvanceTxnId = @Tx OUTPUT;
            EXEC dbo.Usp_FEE_Int_NewLot @FinancialEventId = @FinancialEventId, @StudentNo = @ToStudentNo, @SourceReceiptId = @Rcpt, @OriginType = 'TRANSFER_IN',
                @ProvenanceChallanId = @PCh, @ProvenanceHeadId = @PH, @ProvenanceMonthNo = @PM, @Amount = @Take, @LotId = @NLot OUTPUT;
            EXEC dbo.Usp_FEE_Int_AdvanceCreditPost @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @LotId = @NLot, @TransType = 'ADV_TRANSFER_IN',
                @TransferId = @TransferId, @Narration = @Memo, @AdvanceTxnId = @Tx OUTPUT;
            SET @Left -= @Take;
        END;
        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J;
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(@TrNo, N': ', @Amount, N' moved from ', @FromStudentNo, N' to ', @ToStudentNo, N'.');
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(),
               @TransferId = NULL, @FinancialEventId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

/* =====================================================================
   H. Operation 8 - Refunds: request -> approve/reject -> pay (always from advance)
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_RequestRefund
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20), @Amount DECIMAL(12,2), @PaymentMode VARCHAR(10),
    @BeneficiaryName NVARCHAR(100), @BeneficiaryAccountRef NVARCHAR(100) = NULL, @ReasonCode VARCHAR(40), @Remarks NVARCHAR(500) = NULL,
    @RequestedBy VARCHAR(50), @RefundId BIGINT = NULL OUTPUT, @RequestNo VARCHAR(30) = NULL OUTPUT,
    @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        IF ISNULL(@Amount, 0) <= 0 THROW 52080, N'Refund amount must be greater than zero.', 1;
        IF @PaymentMode NOT IN ('CASH','NEFT','RTGS','IMPS','UPI','GATEWAY','CHEQUE') THROW 52080, N'Invalid refund mode.', 1;
        IF ISNULL(@ReasonCode, '') = '' THROW 52080, N'A reason is required.', 1;
        BEGIN TRANSACTION;
        EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionFor = @SessionFor, @StudentNo = @StudentNo;
        DECLARE @Avail DECIMAL(12,2) = (SELECT ISNULL(SUM(RemainingAmount), 0) FROM dbo.FEE_AdvanceLot
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND StudentNo = @StudentNo),
                @Pending DECIMAL(12,2) = (SELECT ISNULL(SUM(Amount), 0) FROM dbo.FEE_Refund
                WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND StudentNo = @StudentNo AND Status IN ('REQUESTED','APPROVED'));
        IF @Amount > @Avail - @Pending
        BEGIN
            DECLARE @m NVARCHAR(400) = CONCAT(N'REFUND_EXCEEDS_REFUNDABLE: advance ', @Avail, N', already requested ', @Pending, N', asked ', @Amount, N'.');
            THROW 52081, @m, 1;
        END;
        SET @RefundId = NEXT VALUE FOR dbo.SEQ_FEE_Refund;
        SET @RequestNo = CONCAT('RFQ/', dbo.Fn_FEE_SessionShort(@SessionFor), '/', @RefundId);
        INSERT dbo.FEE_Refund (RefundId, GroupCode, BranchCode, SessionFor, StudentNo, RequestNo, Amount, PaymentMode, PayoutAccountCode, BeneficiaryName,
            BeneficiaryAccountRef, Status, ReasonCode, Remarks, RequestedBy)
        VALUES (@RefundId, @GroupCode, @BranchCode, @SessionFor, @StudentNo, @RequestNo, @Amount, @PaymentMode,
            CASE WHEN @PaymentMode = 'CASH' THEN '1101' WHEN @PaymentMode IN ('UPI','GATEWAY') THEN '1120' ELSE '1110' END,
            @BeneficiaryName, @BeneficiaryAccountRef, 'REQUESTED', @ReasonCode, @Remarks, @RequestedBy);
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(N'Refund request ', @RequestNo, N' for ', @Amount, N' submitted for approval.');
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(), @RefundId = NULL, @RequestNo = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_DecideRefund
    @RefundId BIGINT, @GroupCode INT, @BranchCode INT, @ApproverId VARCHAR(50), @Approve BIT, @Remarks NVARCHAR(500) = NULL,
    @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        DECLARE @Status VARCHAR(10), @Req VARCHAR(50), @S VARCHAR(9), @No VARCHAR(30);
        SELECT @Status = Status, @Req = RequestedBy, @S = SessionFor FROM dbo.FEE_Refund
        WHERE RefundId = @RefundId AND GroupCode = @GroupCode AND BranchCode = @BranchCode;
        IF @Status IS NULL OR @Status <> 'REQUESTED' THROW 52082, N'Only a requested refund can be approved or rejected.', 1;
        IF @Req = @ApproverId THROW 52001, N'The approver must be a different user from the requester.', 1;
        SET @No = CONCAT('RF/', dbo.Fn_FEE_SessionShort(@S), '/', @RefundId);
        UPDATE dbo.FEE_Refund
        SET Status = CASE WHEN @Approve = 1 THEN 'APPROVED' ELSE 'REJECTED' END, RefundNo = CASE WHEN @Approve = 1 THEN @No END,
            ApprovedBy = @ApproverId, ApprovedAtUtc = SYSUTCDATETIME(), Remarks = CONCAT(Remarks, CASE WHEN @Remarks IS NULL THEN N'' ELSE CONCAT(N' | ', @Remarks) END)
        WHERE RefundId = @RefundId AND Status = 'REQUESTED';
        SELECT @ResultCode = 0, @Message = CASE WHEN @Approve = 1 THEN CONCAT(N'Refund approved as ', @No, N'.') ELSE N'Refund request rejected.' END;
    END TRY
    BEGIN CATCH
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE();
    END CATCH;
    RETURN @ResultCode;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_PayRefund
    @RefundId BIGINT, @GroupCode INT, @BranchCode INT, @PaymentRef VARCHAR(100), @PaidDate DATE = NULL, @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50),
    @EnteredVia VARCHAR(100) = 'API/FeeMgt', @FinancialEventId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @G INT, @B INT, @S VARCHAR(9), @Std VARCHAR(20), @Status VARCHAR(10), @Amt DECIMAL(12,2), @Acc VARCHAR(20), @Appr VARCHAR(50),
            @No VARCHAR(30), @Reason VARCHAR(40), @Mode VARCHAR(10);
    SELECT @G = GroupCode, @B = BranchCode, @S = SessionFor, @Std = StudentNo, @Status = Status, @Amt = Amount, @Acc = PayoutAccountCode,
           @Appr = ApprovedBy, @No = RefundNo, @Reason = ReasonCode, @Mode = PaymentMode
    FROM dbo.FEE_Refund WHERE RefundId = @RefundId AND GroupCode = @GroupCode AND BranchCode = @BranchCode;
    SELECT @FinancialEventId = FinancialEventId FROM dbo.FEE_FinancialEvent WHERE GroupCode = @G AND BranchCode = @B AND IdempotencyKey = @IdempotencyKey;
    IF @FinancialEventId IS NOT NULL OR @Status = 'PAID' BEGIN SELECT @ResultCode = 0, @Message = N'Refund already paid.'; RETURN 0; END;
    SET @PaidDate = ISNULL(@PaidDate, CAST(SYSDATETIME() AS DATE));
    BEGIN TRY
        IF @Status IS NULL OR @Status <> 'APPROVED' THROW 52083, N'Only an approved refund can be paid.', 1;
        IF ISNULL(@PaymentRef, '') = '' THROW 52083, N'Payment reference (UTR / cheque / gateway refund id) is required.', 1;
        BEGIN TRANSACTION;
        EXEC dbo.Usp_FEE_Int_LockStudent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @StudentNo = @Std;
        DECLARE @Avail DECIMAL(12,2) = (SELECT ISNULL(SUM(RemainingAmount), 0) FROM dbo.FEE_AdvanceLot
                WHERE GroupCode = @G AND BranchCode = @B AND SessionFor = @S AND StudentNo = @Std);
        IF @Amt > @Avail
        BEGIN
            DECLARE @m NVARCHAR(400) = CONCAT(N'REFUND_EXCEEDS_REFUNDABLE: only ', @Avail, N' advance is available now.');
            THROW 52084, @m, 1;
        END;
        DECLARE @Chk VARCHAR(50) = CASE WHEN @Appr <> @MakerId THEN @Appr END;
        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @EventType = 'REFUND', @SourceDocumentType = 'REFUND',
            @SourceDocumentId = @RefundId, @StudentNo = @Std, @TransDate = @PaidDate, @ReasonCode = @Reason, @Remarks = NULL,
            @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = @Chk, @EnteredVia = @EnteredVia, @FinancialEventId = @FinancialEventId OUTPUT;
        DECLARE @J BIGINT, @Memo NVARCHAR(200) = CONCAT(N'Refund ', @No, N' (', @Mode, N' ', @PaymentRef, N')');
        EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;
        DECLARE @Left DECIMAL(12,2) = @Amt, @Lot BIGINT, @Rem DECIMAL(12,2), @Take DECIMAL(12,2), @Tx BIGINT;
        WHILE @Left > 0
        BEGIN
            SET @Lot = NULL;
            SELECT TOP (1) @Lot = LotId, @Rem = RemainingAmount FROM dbo.FEE_AdvanceLot
            WHERE GroupCode = @G AND BranchCode = @B AND SessionFor = @S AND StudentNo = @Std AND RemainingAmount > 0 ORDER BY LotId;
            IF @Lot IS NULL THROW 52084, N'Advance ran out while paying the refund.', 1;
            SET @Take = CASE WHEN @Rem < @Left THEN @Rem ELSE @Left END;
            EXEC dbo.Usp_FEE_Int_AdvanceDebitPost @FinancialEventId = @FinancialEventId, @GLJournalId = @J, @LotId = @Lot, @Amount = @Take,
                @TransType = 'ADV_REFUND', @RefundId = @RefundId, @Narration = @Memo, @AdvanceTxnId = @Tx OUTPUT;
            INSERT dbo.FEE_RefundLine (RefundId, LotId, Amount) VALUES (@RefundId, @Lot, @Take);
            SET @Left -= @Take;
        END;
        EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = @Acc, @Credit = @Amt, @Narration = @Memo;
        UPDATE dbo.FEE_Refund SET Status = 'PAID', PaymentRef = @PaymentRef, PaidAtUtc = SYSUTCDATETIME(), FinancialEventId = @FinancialEventId
        WHERE RefundId = @RefundId;
        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J;
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(N'Refund ', @No, N' paid: ', @Amt, N'. Original receipts unchanged.');
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(), @FinancialEventId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

/* =====================================================================
   I. Settlement (gateway payout) and cheque clearance - GL only
   @ReceiptIdsJson: [101, 102, ...]
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_SettleGateway
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @ReceiptIdsJson NVARCHAR(MAX), @UTRNo VARCHAR(60), @SettleDate DATE,
    @Charges DECIMAL(12,2) = 0, @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50), @EnteredVia VARCHAR(100) = 'API/FeeMgt',
    @FinancialEventId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    SELECT @FinancialEventId = FinancialEventId FROM dbo.FEE_FinancialEvent WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND IdempotencyKey = @IdempotencyKey;
    IF @FinancialEventId IS NOT NULL BEGIN SELECT @ResultCode = 0, @Message = N'Already settled.'; RETURN 0; END;
    BEGIN TRY
        DECLARE @R TABLE (ReceiptId BIGINT PRIMARY KEY);
        INSERT @R SELECT DISTINCT CAST([value] AS BIGINT) FROM OPENJSON(@ReceiptIdsJson);
        IF NOT EXISTS (SELECT 1 FROM @R) THROW 52090, N'Select at least one receipt.', 1;
        IF EXISTS (SELECT 1 FROM @R r LEFT JOIN dbo.FEE_Receipt x ON x.ReceiptId = r.ReceiptId
                   WHERE x.ReceiptId IS NULL OR x.GroupCode <> @GroupCode OR x.BranchCode <> @BranchCode OR x.SessionFor <> @SessionFor
                      OR x.CashAccountCode <> '1120' OR x.SettleDate IS NOT NULL OR x.Status <> 'POSTED')
            THROW 52090, N'Every receipt must be an unsettled gateway/UPI receipt of this branch and session.', 1;
        IF ISNULL(@UTRNo, '') = '' THROW 52090, N'Settlement UTR is required.', 1;
        DECLARE @Total DECIMAL(12,2) = (SELECT SUM(x.CurrentAmount) FROM @R r JOIN dbo.FEE_Receipt x ON x.ReceiptId = r.ReceiptId);
        SET @Charges = ISNULL(@Charges, 0);
        IF @Charges < 0 OR @Charges >= @Total THROW 52090, N'Charges must be zero or more and less than the settled total.', 1;
        DECLARE @First BIGINT = (SELECT MIN(ReceiptId) FROM @R), @Net DECIMAL(12,2) = @Total - @Charges;
        BEGIN TRANSACTION;
        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionFor = @SessionFor, @EventType = 'SETTLEMENT',
            @SourceDocumentType = 'SETTLEMENT', @SourceDocumentId = @First, @StudentNo = NULL, @TransDate = @SettleDate, @ReasonCode = NULL,
            @Remarks = @UTRNo, @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = NULL, @EnteredVia = @EnteredVia,
            @FinancialEventId = @FinancialEventId OUTPUT;
        DECLARE @J BIGINT, @Memo NVARCHAR(200) = CONCAT(N'Gateway settlement UTR ', @UTRNo);
        EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;
        EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = '1110', @Debit = @Net, @Narration = @Memo;
        EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = '5200', @Debit = @Charges, @Narration = @Memo;
        EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = '1120', @Credit = @Total, @Narration = @Memo;
        UPDATE x SET SettleDate = @SettleDate, UTRNo = @UTRNo FROM dbo.FEE_Receipt x JOIN @R r ON r.ReceiptId = x.ReceiptId;
        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J;
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(N'Settled ', @Total, N' (net ', @Net, N', charges ', @Charges, N').');
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(), @FinancialEventId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_ClearCheque
    @ReceiptId BIGINT, @GroupCode INT, @BranchCode INT, @ClearanceDate DATE, @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50), @EnteredVia VARCHAR(100) = 'API/FeeMgt',
    @FinancialEventId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @G INT, @B INT, @S VARCHAR(9), @Std VARCHAR(20), @Clear VARCHAR(12), @Amt DECIMAL(12,2), @No VARCHAR(30), @St VARCHAR(12);
    SELECT @G = GroupCode, @B = BranchCode, @S = SessionFor, @Std = StudentNo, @Clear = ClearanceStatus, @Amt = CurrentAmount, @No = ReceiptNo, @St = Status
    FROM dbo.FEE_Receipt WHERE ReceiptId = @ReceiptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode;
    SELECT @FinancialEventId = FinancialEventId FROM dbo.FEE_FinancialEvent WHERE GroupCode = @G AND BranchCode = @B AND IdempotencyKey = @IdempotencyKey;
    IF @FinancialEventId IS NOT NULL BEGIN SELECT @ResultCode = 0, @Message = N'Already cleared.'; RETURN 0; END;
    BEGIN TRY
        IF @Clear IS NULL OR @Clear <> 'PENDING' OR @St <> 'POSTED' THROW 52091, N'Only a pending cheque / DD receipt can be cleared.', 1;
        BEGIN TRANSACTION;
        EXEC dbo.Usp_FEE_Int_NewEvent @GroupCode = @G, @BranchCode = @B, @SessionFor = @S, @EventType = 'CLEARANCE', @SourceDocumentType = 'CLEARANCE',
            @SourceDocumentId = @ReceiptId, @StudentNo = @Std, @TransDate = @ClearanceDate, @ReasonCode = NULL, @Remarks = NULL,
            @IdempotencyKey = @IdempotencyKey, @MakerId = @MakerId, @CheckerId = NULL, @EnteredVia = @EnteredVia, @FinancialEventId = @FinancialEventId OUTPUT;
        DECLARE @J BIGINT, @Memo NVARCHAR(200) = CONCAT(N'Cheque cleared ', @No);
        EXEC dbo.Usp_FEE_Int_NewJournal @FinancialEventId = @FinancialEventId, @Memo = @Memo, @GLJournalId = @J OUTPUT;
        EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = '1110', @Debit = @Amt, @Narration = @Memo;
        EXEC dbo.Usp_FEE_Int_JLine @GLJournalId = @J, @AccountCode = '1130', @Credit = @Amt, @Narration = @Memo;
        UPDATE dbo.FEE_Receipt SET ClearanceStatus = 'CLEARED', ClearanceDate = @ClearanceDate WHERE ReceiptId = @ReceiptId;
        EXEC dbo.Usp_FEE_Int_PostJournal @GLJournalId = @J;
        COMMIT TRANSACTION;
        SELECT @ResultCode = 0, @Message = CONCAT(@No, N' cleared.');
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(), @FinancialEventId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

/* =====================================================================
   J. Posting periods and maker-checker queue
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_SetPeriodStatus
    @GroupCode INT, @BranchCode INT, @PeriodStart DATE, @Status VARCHAR(10), @UserId VARCHAR(50),
    @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        IF @Status NOT IN ('OPEN','CLOSED') THROW 52095, N'Status must be OPEN or CLOSED.', 1;
        SET @PeriodStart = DATEFROMPARTS(YEAR(@PeriodStart), MONTH(@PeriodStart), 1);
        IF EXISTS (SELECT 1 FROM dbo.FEE_PostingPeriod WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND PeriodStart = @PeriodStart)
            UPDATE dbo.FEE_PostingPeriod SET Status = @Status, ClosedBy = CASE WHEN @Status = 'CLOSED' THEN @UserId END,
                   ClosedAtUtc = CASE WHEN @Status = 'CLOSED' THEN SYSUTCDATETIME() END
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND PeriodStart = @PeriodStart;
        ELSE
            INSERT dbo.FEE_PostingPeriod (GroupCode, BranchCode, PeriodStart, PeriodEnd, Status, ClosedBy, ClosedAtUtc)
            VALUES (@GroupCode, @BranchCode, @PeriodStart, EOMONTH(@PeriodStart), @Status,
                    CASE WHEN @Status = 'CLOSED' THEN @UserId END, CASE WHEN @Status = 'CLOSED' THEN SYSUTCDATETIME() END);
        SELECT @ResultCode = 0, @Message = CONCAT(N'Period ', FORMAT(@PeriodStart, 'MMM yyyy'), N' is now ', @Status, N'.');
    END TRY
    BEGIN CATCH
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE();
    END CATCH;
    RETURN @ResultCode;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_SubmitApproval
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20) = NULL, @RequestType VARCHAR(30), @DocumentRef VARCHAR(40) = NULL,
    @Summary NVARCHAR(500), @Amount DECIMAL(12,2) = NULL, @PayloadJson NVARCHAR(MAX), @IdempotencyKey VARCHAR(120), @MakerId VARCHAR(50),
    @RequestId BIGINT = NULL OUTPUT, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @RequestId = RequestId FROM dbo.FEE_ApprovalRequest WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND IdempotencyKey = @IdempotencyKey;
    IF @RequestId IS NOT NULL BEGIN SELECT @ResultCode = 0, @Message = N'Request already submitted.'; RETURN 0; END;
    BEGIN TRY
        INSERT dbo.FEE_ApprovalRequest (GroupCode, BranchCode, SessionFor, StudentNo, RequestType, DocumentRef, Summary, Amount, PayloadJson, IdempotencyKey, MakerId)
        VALUES (@GroupCode, @BranchCode, @SessionFor, @StudentNo, @RequestType, @DocumentRef, @Summary, @Amount, @PayloadJson, @IdempotencyKey, @MakerId);
        SET @RequestId = SCOPE_IDENTITY();
        SELECT @ResultCode = 0, @Message = CONCAT(N'Sent for approval (request ', @RequestId, N').');
    END TRY
    BEGIN CATCH
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 OR ERROR_NUMBER() = 547 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE(), @RequestId = NULL;
    END CATCH;
    RETURN @ResultCode;
END;
GO

/* Locks a pending request for the approver; the API then posts it and records the outcome with Usp_FEE_CompleteApproval. */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_ClaimApproval
    @RequestId BIGINT, @CheckerId VARCHAR(50), @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Maker VARCHAR(50), @Status VARCHAR(10);
    SELECT @Maker = MakerId, @Status = Status FROM dbo.FEE_ApprovalRequest WITH (UPDLOCK, HOLDLOCK) WHERE RequestId = @RequestId;
    IF @Status IS NULL OR @Status <> 'PENDING' BEGIN SELECT @ResultCode = 1, @Message = N'Request is not pending.'; RETURN 1; END;
    IF @Maker = @CheckerId BEGIN SELECT @ResultCode = 1, @Message = N'You cannot approve your own request.'; RETURN 1; END;
    SELECT RequestId, GroupCode, BranchCode, SessionFor, StudentNo, RequestType, DocumentRef, Summary, Amount, PayloadJson, IdempotencyKey, MakerId
    FROM dbo.FEE_ApprovalRequest WHERE RequestId = @RequestId;
    SELECT @ResultCode = 0, @Message = N'OK';
    RETURN 0;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_CompleteApproval
    @RequestId BIGINT, @CheckerId VARCHAR(50), @Status VARCHAR(10), @DecisionRemarks NVARCHAR(500) = NULL, @FinancialEventId BIGINT = NULL,
    @ResultMessage NVARCHAR(1000) = NULL, @ResultCode INT = NULL OUTPUT, @Message NVARCHAR(1000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        IF @Status NOT IN ('APPROVED','REJECTED','FAILED') THROW 52096, N'Invalid decision.', 1;
        UPDATE dbo.FEE_ApprovalRequest
        SET Status = @Status, CheckerId = CASE WHEN @Status = 'FAILED' THEN CheckerId ELSE @CheckerId END, DecidedAtUtc = SYSUTCDATETIME(),
            DecisionRemarks = @DecisionRemarks, FinancialEventId = @FinancialEventId, ResultMessage = @ResultMessage
        WHERE RequestId = @RequestId AND Status = 'PENDING';
        IF @@ROWCOUNT = 0 THROW 52096, N'Request is no longer pending.', 1;
        SELECT @ResultCode = 0, @Message = CONCAT(N'Request ', @RequestId, N' ', LOWER(@Status), N'.');
    END TRY
    BEGIN CATCH
        SELECT @ResultCode = CASE WHEN ERROR_NUMBER() BETWEEN 51000 AND 52999 OR ERROR_NUMBER() = 547 THEN 1 ELSE 2 END, @Message = ERROR_MESSAGE();
    END CATCH;
    RETURN @ResultCode;
END;
GO
