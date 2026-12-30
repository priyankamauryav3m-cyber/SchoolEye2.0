/*
    Receipt Cancel / Edit flow - edit (run after 03)
    V3M_FIN_EditStudentReceipt (from FeeReports/10)
      before : the receipt was cancelled as "Edited" and a new receipt with a new number was made
      now    : the SAME receipt is corrected: same ReceiptId, same ReceiptNo
               1. the old lines and amounts are kept in V3M_FIN_StudentReceiptEdit / EditLine
               2. everything the receipt has posted is taken back (02: V3M_FIN_UspReverseReceiptPosting)
               3. the corrected lines are posted with the normal save procedure (V3M_FIN_InsertCounterReceiptDetails), so invoices, ledger,
                  late fee, student ledger and journal follow the same rules as Fee Collection. All its rows are then moved to this
                  receipt and the working receipt row and its number are given back, in the same transaction
               4. a reduced / removed fee head NEVER becomes student advance: the receipt amount gets less. When its invoice is cancelled the
                  amount is taken back like in the cancel: same fee head + month of an active invoice -> same fee head -> advance -> selected dues
                  (02: V3M_FIN_UspPlaceReceiptShortage)
      Ledger date : the reversal and the corrected rows are posted on the day of the edit (TransDate), the receipt keeps its own date.
                    So the ledger reports of an earlier day do not change after an edit
      Lines whose invoice is cancelled / removed can stay in the receipt or be reduced, they cannot be increased.
      @Result : 1 receipt updated, 2 only payment details updated, 3 nothing left (receipt cancelled), 0 error
                -1 not found / cancelled, -4 line is not a due of this student, -5 more than the due amount, -6 paid fee head cannot be
                removed from the invoice, -7 reduced by more than the money received in it (the rest was paid from advance), -8 no change
                -10 dues have to be selected: nothing is saved, @ShortAmount + one result set (as in the cancel). Call again with @Picks
      @PreviewOnly = 1 : same checks, nothing is saved
    V3M_FIN_GetStudentReceiptForEdit : new column LineState (A / C / R), DetInvoiceId = line key, EditStatus -3 is not used any more
    Callers : StudentFeeReceiptService.GetStudentReceiptForEdit / EditStudentReceipt, FeeApprovalService
    Rollback: ReceiptCancelEditFlow_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_GetStudentReceiptForEdit
    @GroupCode  VARCHAR(10),
    @BranchCode VARCHAR(10),
    @ReceiptId  BIGINT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @StudentId BIGINT, @SessionId BIGINT, @Valid BIT;

    SELECT @StudentId = StudentId, @SessionId = SessionId, @Valid = Valid
    FROM dbo.V3M_FIN_StudentReceiptMaster WITH (NOLOCK)
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;

    ----------------------------------------------------------------------
    -- lines of this receipt and where their money is now (V3M_FIN_FnReceiptLineState)
    -- DetInvoiceId = line key: the invoice line, or -Sid of the receipt line when the fee head was removed from the invoice
    ----------------------------------------------------------------------
    DECLARE @Lines TABLE
    (
        DetInvoiceId BIGINT PRIMARY KEY, InvoiceId BIGINT, FeeHeadId INT, MonthNo INT, PaidInReceipt DECIMAL(18,2), LineState CHAR(1), Available DECIMAL(18,2)
    );

    INSERT INTO @Lines (DetInvoiceId, InvoiceId, FeeHeadId, MonthNo, PaidInReceipt, LineState, Available)
    SELECT LineKey, InvoiceId, FeeHeadId, MonthNo, PaidAmount, LineState, Available
    FROM dbo.V3M_FIN_FnReceiptLineState(@ReceiptId)
    WHERE @StudentId IS NOT NULL;   -- receipt of this branch

    DECLARE @EditStatus INT =
        CASE
            WHEN ISNULL(@Valid, 0) = 0 THEN -1
            -- (-2 "a later receipt exists" removed: an older receipt can be edited too, FeeMgt way; the cancel takes back only its own effect)
            -- (-3 "a fee head was removed" removed: such a line can stay or be reduced)
            ELSE 1
        END;

    ----------------------------------------------------------------------
    -- Result 1 : header
    ----------------------------------------------------------------------
    SELECT rm.ReceiptId,
           rm.ReceiptNo,
           rm.SessionId,
           rm.StudentId,
           rm.ClassCode,
           rm.SectionId,
           vs.StudentNo,
           vs.ControlNo,
           vs.RollNo,
           vs.StudentName,
           vs.ClassName,
           vs.ClassSection,
           vs.FatherName,
           vs.NextToKinContactNo,
           rm.PreviousBalance,
           rm.TotalAmount,
           rm.Concession,
           rm.LateFee,
           rm.PaidAmount,
           rm.Balance,
           (ISNULL(rm.PreviousBalance, 0) + ISNULL(rm.TotalAmount, 0)) - ISNULL(rm.Concession, 0) AS PayableAmount,
           rm.PaymentMode,
           rm.ChequeNo,
           rm.ChequeDate,
           rm.ChequeBank,
           rm.ChequeBankBranch,
           rm.ChequeType,
           rm.BankAccountId,
           rm.Remark,
           rm.Valid,
           rm.CreatedDate,
           rm.CreatedBy,
           rm.OriginalReceiptId,
           orm.ReceiptNo AS OriginalReceiptNo,
           ISNULL(sb.Balance, 0) AS CurrentAdvance,
           @EditStatus AS EditStatus
    FROM dbo.V3M_FIN_StudentReceiptMaster rm WITH (NOLOCK)
    INNER JOIN dbo.vwStudentDetails vs WITH (NOLOCK)
        ON vs.GroupCode COLLATE DATABASE_DEFAULT = rm.GroupCode COLLATE DATABASE_DEFAULT
       AND vs.BranchCode COLLATE DATABASE_DEFAULT = rm.BranchCode COLLATE DATABASE_DEFAULT
       AND vs.SessionId = rm.SessionId
       AND vs.StudentId = rm.StudentId
    LEFT JOIN dbo.V3M_FIN_StudentReceiptMaster orm WITH (NOLOCK)
        ON orm.ReceiptId = rm.OriginalReceiptId
    LEFT JOIN dbo.V3M_Fin_StudentBalance sb WITH (NOLOCK)
        ON sb.GroupCode = rm.GroupCode AND sb.BranchCode = rm.BranchCode
       AND sb.StudentId = rm.StudentId AND sb.SessionId = rm.SessionId AND sb.IsValid = 1
    WHERE rm.GroupCode = @GroupCode AND rm.BranchCode = @BranchCode AND rm.ReceiptId = @ReceiptId;

    ----------------------------------------------------------------------
    -- Result 2 : lines of this receipt
    --   PaidElsewhere = received on the same invoice line through other receipts
    ----------------------------------------------------------------------
    SELECT l.DetInvoiceId,
           l.InvoiceId,
           mi.InvoiceNo,
           l.FeeHeadId,
           fh.FeeHeadName,
           l.MonthNo,
           ISNULL(LEFT(md.[MonthName], 3), '') AS [MonthName],
           CASE WHEN l.LineState = 'R' THEN l.PaidInReceipt ELSE ISNULL(di.Amount, 0) END AS Amount,
           ISNULL(di.Concession, 0)   AS Concession,
           ISNULL(di.WaiveOff, 0)     AS WaiveOff,
           ISNULL(di.ReceivedAmt, 0)  AS ReceivedAmt,
           l.PaidInReceipt,
           CASE WHEN l.LineState = 'A' THEN ISNULL(di.ReceivedAmt, 0) - l.Available ELSE 0 END AS PaidElsewhere,
           l.LineState,
           -- same rule as V3M_FIN_EditStudentReceipt
           CASE WHEN l.LineState = 'A' THEN ISNULL(di.Amount, 0) - ISNULL(di.Concession, 0) - ISNULL(di.WaiveOff, 0)
                     - (ISNULL(di.ReceivedAmt, 0) - l.Available) + (l.PaidInReceipt - l.Available)
                ELSE l.PaidInReceipt END AS MaxPaid,
           CAST(1 AS BIT) AS IsInReceipt,
           ISNULL(fh.DisplayOrder, 0) AS DisplayOrder
    FROM @Lines l
    LEFT JOIN dbo.V3M_FIN_DetInvoice di WITH (NOLOCK) ON di.DetInvoiceId = l.DetInvoiceId
    LEFT JOIN dbo.V3M_FIN_MstInvoice mi WITH (NOLOCK) ON mi.InvoiceId = l.InvoiceId
    LEFT JOIN dbo.V3M_FIN_MstFeeHead fh WITH (NOLOCK)
        ON fh.FeeHeadId = l.FeeHeadId AND fh.GroupCode = @GroupCode AND fh.BranchCode = @BranchCode
    LEFT JOIN dbo.V3M_FIN_Mst_MonthDisplayOrder md WITH (NOLOCK)
        ON md.MonthNo = l.MonthNo AND md.GroupCode = @GroupCode AND md.BranchCode = @BranchCode
    ORDER BY ISNULL(fh.DisplayOrder, 0), ISNULL(md.DisplayOrder, l.MonthNo);

    ----------------------------------------------------------------------
    -- Result 3 : other pending dues of the student (Add Fee Head)
    ----------------------------------------------------------------------
    SELECT di.DetInvoiceId,
           di.InvoiceId,
           mi.InvoiceNo,
           di.FeeHeadId,
           fh.FeeHeadName,
           CAST(di.MonthNo AS INT) AS MonthNo,
           ISNULL(LEFT(md.[MonthName], 3), '') AS [MonthName],
           di.Amount,
           ISNULL(di.Concession, 0)  AS Concession,
           ISNULL(di.WaiveOff, 0)    AS WaiveOff,
           ISNULL(di.ReceivedAmt, 0) AS ReceivedAmt,
           CAST(0 AS DECIMAL(18,2))  AS PaidInReceipt,
           ISNULL(di.ReceivedAmt, 0) AS PaidElsewhere,
           'A' AS LineState,
           di.Amount - ISNULL(di.Concession, 0) - ISNULL(di.WaiveOff, 0) - ISNULL(di.ReceivedAmt, 0) AS MaxPaid,
           CAST(0 AS BIT) AS IsInReceipt,
           ISNULL(fh.DisplayOrder, 0) AS DisplayOrder
    FROM dbo.V3M_FIN_MstInvoice mi WITH (NOLOCK)
    INNER JOIN dbo.V3M_FIN_DetInvoice di WITH (NOLOCK) ON di.InvoiceId = mi.InvoiceId
    LEFT JOIN dbo.V3M_FIN_MstFeeHead fh WITH (NOLOCK)
        ON fh.FeeHeadId = di.FeeHeadId AND fh.GroupCode = @GroupCode AND fh.BranchCode = @BranchCode
    LEFT JOIN dbo.V3M_FIN_Mst_MonthDisplayOrder md WITH (NOLOCK)
        ON md.MonthNo = di.MonthNo AND md.GroupCode = @GroupCode AND md.BranchCode = @BranchCode
    WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode
      AND mi.StudentId = @StudentId AND mi.SessionId = @SessionId
      AND mi.Ch_Status > 0
      AND di.Amount - ISNULL(di.Concession, 0) - ISNULL(di.WaiveOff, 0) - ISNULL(di.ReceivedAmt, 0) > 0
      AND NOT EXISTS (SELECT 1 FROM @Lines l WHERE l.DetInvoiceId = di.DetInvoiceId)
    ORDER BY mi.InvoiceId, ISNULL(fh.DisplayOrder, 0), ISNULL(md.DisplayOrder, di.MonthNo);
END
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_EditStudentReceipt
    @GroupCode      VARCHAR(10),
    @BranchCode     VARCHAR(10),
    @ReceiptId      BIGINT,
    @PaymentMode    VARCHAR(10),
    @ChequeNo       VARCHAR(50)  = '',
    @ChequeDate     DATE         = NULL,
    @ChequeBank     VARCHAR(50)  = '',
    @ChequeType     VARCHAR(20)  = '',
    @BankBranch     VARCHAR(100) = '',
    @BankAccountId  INT          = 0,
    @ReceiptDate    DATE,
    @Remark         VARCHAR(200) = '',
    @EditReason     VARCHAR(250),
    @DifferenceMode TINYINT      = 2,      -- not used any more (1 was: keep the reduced amount as student advance)
    @EditedBy       VARCHAR(20),
    @Lines          dbo.EditReceiptLineType READONLY,   -- DetInvoiceId = line key of V3M_FIN_GetStudentReceiptForEdit
    @NewReceiptId   BIGINT       OUTPUT,   -- the same receipt
    @NewReceiptNo   VARCHAR(50)  OUTPUT,
    @Result         INT          OUTPUT,
    @Picks          dbo.ReceiptReversePickType READONLY,
    @ShortAmount    DECIMAL(18,2) = 0 OUTPUT,
    @PreviewOnly    BIT          = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT @NewReceiptId = 0, @NewReceiptNo = '', @Result = 0, @ShortAmount = 0;
    SET @DifferenceMode = 2;   -- also for an old approval request with 1

    DECLARE @StudentId BIGINT, @SessionId BIGINT, @ClassCode VARCHAR(20), @SectionId INT, @SocietyId INT,
            @ReceiptNo VARCHAR(50), @PreviousBalance DECIMAL(18,2), @OldPaid DECIMAL(18,2),
            @OldPaymentMode VARCHAR(50), @OldBankAccountId INT, @OldReceiptDate DATE, @OldRemark VARCHAR(500),
            @OldChequeNo VARCHAR(50), @OldChequeDate DATE, @OldChequeBank VARCHAR(100), @OldChequeType VARCHAR(50), @OldBankBranch VARCHAR(100);
    DECLARE @Audit dbo.ColumnChangeType;
    DECLARE @Dues TABLE (DetInvoiceId BIGINT, InvoiceId BIGINT, InvoiceNo VARCHAR(50), FeeHeadId INT, MonthNo INT, Amount DECIMAL(18,2),
                         Concession DECIMAL(18,2), WaiveOff DECIMAL(18,2), ReceivedAmt DECIMAL(18,2), Payable DECIMAL(18,2));

    SELECT @StudentId = StudentId FROM dbo.V3M_FIN_StudentReceiptMaster
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId AND Valid = 1;
    IF @StudentId IS NULL
    BEGIN SET @Result = -1; RETURN; END

    BEGIN TRY
        BEGIN TRANSACTION;

        -- same student lock as fee collection / cancel; everything below is read after it
        DECLARE @FeeLock INT, @FeeLockName NVARCHAR(255) = CONCAT(N'FEE|', @GroupCode, N'|', @BranchCode, N'|', @StudentId);
        EXEC @FeeLock = sp_getapplock @Resource = @FeeLockName, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
        IF @FeeLock < 0
            THROW 50024, 'Another fee entry is being saved for this student. Please try again.', 1;

        SELECT @SessionId = SessionId, @ClassCode = ClassCode, @SectionId = SectionId,
               @SocietyId = ISNULL(SocietyId, 0), @ReceiptNo = ReceiptNo,
               @PreviousBalance = ISNULL(PreviousBalance, 0), @OldPaid = ISNULL(PaidAmount, 0),
               @OldPaymentMode = PaymentMode, @OldBankAccountId = ISNULL(BankAccountId, 0), @OldReceiptDate = CAST(CreatedDate AS DATE),
               @OldRemark = Remark, @OldChequeNo = ChequeNo, @OldChequeDate = CAST(ChequeDate AS DATE), @OldChequeBank = ChequeBank,
               @OldChequeType = ChequeType, @OldBankBranch = ChequeBankBranch
        FROM dbo.V3M_FIN_StudentReceiptMaster WITH (UPDLOCK, HOLDLOCK)
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId AND Valid = 1;
        IF @SessionId IS NULL
        BEGIN SET @Result = -1; GOTO Refused; END

        ----------------------------------------------------------------------
        -- old lines. Frozen = part of the line that is not on an active invoice any more
        ----------------------------------------------------------------------
        DECLARE @Old TABLE (LineKey BIGINT PRIMARY KEY, Sid BIGINT, DetInvoiceId BIGINT, InvoiceId BIGINT, FeeHeadId INT, MonthNo INT, LineState CHAR(1),
                            PaidAmount DECIMAL(18,2), Frozen DECIMAL(18,2), IsLateFee BIT);
        INSERT INTO @Old (LineKey, Sid, DetInvoiceId, InvoiceId, FeeHeadId, MonthNo, LineState, PaidAmount, Frozen, IsLateFee)
        SELECT LineKey, Sid, DetInvoiceId, InvoiceId, FeeHeadId, MonthNo, LineState, PaidAmount,
               CASE WHEN LineState = 'A' THEN PaidAmount - Available ELSE PaidAmount END, IsLateFee
        FROM dbo.V3M_FIN_FnReceiptLineState(@ReceiptId);

        ----------------------------------------------------------------------
        -- new lines. Kept = stays as it is (frozen part), Posted = PaidAmount - Kept goes to the invoice again
        ----------------------------------------------------------------------
        DECLARE @New TABLE
        (
            LineKey BIGINT PRIMARY KEY, DetInvoiceId BIGINT, InvoiceId BIGINT, FeeHeadId INT, MonthNo INT, LineState CHAR(1),
            Amount DECIMAL(18,2), Concession DECIMAL(18,2), WaiveOff DECIMAL(18,2), PaidElsewhere DECIMAL(18,2), MaxPaid DECIMAL(18,2),
            PaidAmount DECIMAL(18,2), Kept DECIMAL(18,2), RemoveFromInvoice BIT, IsLateFee BIT
        );

        INSERT INTO @New (LineKey, DetInvoiceId, InvoiceId, FeeHeadId, MonthNo, LineState, Amount, Concession, WaiveOff, PaidElsewhere, MaxPaid,
                          PaidAmount, Kept, RemoveFromInvoice, IsLateFee)
        SELECT l.DetInvoiceId, di.DetInvoiceId, di.InvoiceId, di.FeeHeadId, di.MonthNo, 'A',
               ISNULL(di.Amount, 0), ISNULL(di.Concession, 0), ISNULL(di.WaiveOff, 0), e.PaidElsewhere,
               ISNULL(di.Amount, 0) - ISNULL(di.Concession, 0) - ISNULL(di.WaiveOff, 0) - e.PaidElsewhere + ISNULL(o.Frozen, 0),
               l.PaidAmount, CASE WHEN l.PaidAmount < ISNULL(o.Frozen, 0) THEN l.PaidAmount ELSE ISNULL(o.Frozen, 0) END, l.RemoveFromInvoice,
               -- late fee invoices are created by V3M_FIN_InsertLateFeeForReceipt (PeriodId 0, Narration 'Late Fee|...')
               CASE WHEN mi.PeriodId = 0 AND mi.Narration LIKE 'Late Fee|%' THEN 1 ELSE 0 END
        FROM @Lines l
        INNER JOIN dbo.V3M_FIN_DetInvoice di ON di.DetInvoiceId = l.DetInvoiceId
        INNER JOIN dbo.V3M_FIN_MstInvoice mi
            ON mi.InvoiceId = di.InvoiceId AND mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode
           AND mi.StudentId = @StudentId AND mi.SessionId = @SessionId AND mi.Ch_Status > 0
        LEFT JOIN @Old o ON o.LineKey = l.DetInvoiceId
        CROSS APPLY (SELECT ISNULL(di.ReceivedAmt, 0) - ISNULL(o.PaidAmount - o.Frozen, 0) AS PaidElsewhere) e
        UNION ALL
        SELECT o.LineKey, o.DetInvoiceId, o.InvoiceId, o.FeeHeadId, o.MonthNo, o.LineState, 0, 0, 0, 0, o.PaidAmount,
               l.PaidAmount, l.PaidAmount, l.RemoveFromInvoice, o.IsLateFee
        FROM @Lines l
        INNER JOIN @Old o ON o.LineKey = l.DetInvoiceId AND o.LineState <> 'A';

        IF (SELECT COUNT(*) FROM @New) <> (SELECT COUNT(*) FROM @Lines) OR EXISTS (SELECT 1 FROM @Lines WHERE PaidAmount < 0)
        BEGIN SET @Result = -4; GOTO Refused; END
        IF EXISTS (SELECT 1 FROM @New WHERE PaidAmount > MaxPaid)
        BEGIN SET @Result = -5; GOTO Refused; END
        IF EXISTS (SELECT 1 FROM @New WHERE RemoveFromInvoice = 1 AND (PaidAmount > 0 OR PaidElsewhere > 0 OR LineState <> 'A'))
        BEGIN SET @Result = -6; GOTO Refused; END

        ----------------------------------------------------------------------
        -- amounts of the corrected receipt
        ----------------------------------------------------------------------
        DECLARE @OldLinesTotal DECIMAL(18,2) = ISNULL((SELECT SUM(PaidAmount) FROM @Old), 0);
        DECLARE @NewLinesTotal DECIMAL(18,2) = ISNULL((SELECT SUM(PaidAmount) FROM @New), 0);
        DECLARE @KeptTotal     DECIMAL(18,2) = ISNULL((SELECT SUM(Kept) FROM @New), 0);
        DECLARE @Reduced       DECIMAL(18,2) = @OldLinesTotal - @NewLinesTotal;   -- > 0 heads reduced, < 0 heads increased
        DECLARE @NewPaid DECIMAL(18,2), @NewBalance DECIMAL(18,2);

        -- advance (negative) the receipt had made, from its own ledger rows of its last save
        DECLARE @LastRev BIGINT = ISNULL((SELECT MAX(TransId) FROM dbo.V3M_FIN_FeeHeadLedger
                                          WHERE ReceiptId = @ReceiptId AND EnteredVia = 'Pro_V3M_FIN_CancelStudentReceipt'), 0);
        DECLARE @OldBalance DECIMAL(18,2) = ISNULL((SELECT SUM(Amount) FROM dbo.V3M_FIN_FeeHeadLedger
                                                    WHERE ReceiptId = @ReceiptId AND TransType = 'SB' AND Amount < 0 AND IsValid = 1 AND TransId > @LastRev), 0);

        -- the receipt holds only what is in its fee heads now (+ the advance it had made itself); the reduced part is not made advance
        SELECT @NewPaid = @OldPaid - @Reduced, @NewBalance = @OldBalance;

        IF @NewPaid < 0
        BEGIN SET @Result = -7; GOTO Refused; END

        DECLARE @PostingChanged BIT =
            CASE WHEN EXISTS (SELECT 1 FROM @New n FULL JOIN @Old o ON o.LineKey = n.LineKey
                              WHERE ISNULL(n.PaidAmount, 0) <> ISNULL(o.PaidAmount, 0) OR ISNULL(n.RemoveFromInvoice, 0) = 1)
                   OR @NewPaid <> @OldPaid
                   OR ISNULL(@PaymentMode, '') <> ISNULL(@OldPaymentMode, '')
                   OR ISNULL(@BankAccountId, 0) <> @OldBankAccountId
                   OR @ReceiptDate <> @OldReceiptDate
                 THEN 1 ELSE 0 END;

        IF @PostingChanged = 0
           AND ISNULL(@ChequeNo, '')   = ISNULL(@OldChequeNo, '')
           AND ISNULL(@ChequeDate, '19000101') = ISNULL(@OldChequeDate, '19000101')
           AND ISNULL(@ChequeBank, '') = ISNULL(@OldChequeBank, '')
           AND ISNULL(@ChequeType, '') = ISNULL(@OldChequeType, '')
           AND ISNULL(@BankBranch, '') = ISNULL(@OldBankBranch, '')
           AND ISNULL(@Remark, '')     = ISNULL(@OldRemark, '')
        BEGIN SET @Result = -8; GOTO Refused; END

        ------------------------------------------------------------------
        -- only payment details changed: nothing is posted again
        ------------------------------------------------------------------
        IF @PostingChanged = 0
        BEGIN
            INSERT INTO @Audit (ColumnName, OldValue, NewValue)
            VALUES ('ChequeNo', @OldChequeNo, @ChequeNo),
                   ('ChequeDate', CONVERT(VARCHAR(10), @OldChequeDate, 103), CONVERT(VARCHAR(10), @ChequeDate, 103)),
                   ('ChequeBank', @OldChequeBank, @ChequeBank),
                   ('ChequeType', @OldChequeType, @ChequeType),
                   ('ChequeBankBranch', @OldBankBranch, @BankBranch),
                   ('Remark', @OldRemark, @Remark),
                   ('EditReason', NULL, @EditReason);

            UPDATE dbo.V3M_FIN_StudentReceiptMaster
            SET ChequeNo = @ChequeNo, ChequeDate = @ChequeDate, ChequeBank = @ChequeBank, ChequeType = @ChequeType,
                ChequeBankBranch = @BankBranch, Remark = @Remark, EditReason = @EditReason
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;

            SET @Result = 2;
            GOTO SaveEdit;
        END

        ------------------------------------------------------------------
        -- 1. history: the receipt as it was
        ------------------------------------------------------------------
        DECLARE @EditId BIGINT;
        INSERT INTO dbo.V3M_FIN_StudentReceiptEdit
            (GroupCode, BranchCode, SessionId, StudentId, ReceiptId, ReceiptNo, OldReceiptDate, OldPreviousBalance, OldTotalAmount, OldConcession, OldLateFee,
             OldPaidAmount, OldBalance, OldPaymentMode, OldChequeNo, OldChequeDate, OldChequeBank, OldRemark, DifferenceMode, EditReason, EditedBy)
        SELECT GroupCode, BranchCode, SessionId, StudentId, ReceiptId, ReceiptNo, CreatedDate, PreviousBalance, TotalAmount, Concession, LateFee,
               PaidAmount, Balance, PaymentMode, ChequeNo, ChequeDate, ChequeBank, Remark, @DifferenceMode, @EditReason, @EditedBy
        FROM dbo.V3M_FIN_StudentReceiptMaster
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;
        SET @EditId = SCOPE_IDENTITY();

        INSERT INTO dbo.V3M_FIN_StudentReceiptEditLine
            (EditId, ReceiptDetailSid, InvoiceId, FeeHeadId, MonthNo, FeeHeadAmount, FeeHeadConcession, PaidAmount, CreatedBy, CreatedDate)
        SELECT @EditId, Sid, InvoiceId, FeeHeadId, MonthNo, FeeHeadAmount, FeeHeadConcession, PaidAmount, CreatedBy, CreatedDate
        FROM dbo.V3M_FIN_StudentReceiptDetail
        WHERE ReceiptId = @ReceiptId AND Valid = 1;

        ------------------------------------------------------------------
        -- 2. take back what the receipt has posted (the kept part stays)
        ------------------------------------------------------------------
        DECLARE @StudentBalance DECIMAL(18,2) = ISNULL((SELECT SUM(Balance) FROM dbo.V3M_Fin_StudentBalance
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1), 0);
        DECLARE @Keep dbo.EditReceiptLineType, @OwnAdvance DECIMAL(18,2), @FromTransId BIGINT;
        INSERT INTO @Keep (DetInvoiceId, PaidAmount, RemoveFromInvoice) SELECT LineKey, Kept, 0 FROM @New WHERE Kept > 0;

        CREATE TABLE #ReceiptNeed (FeeHeadId INT, MonthNo INT, Amount DECIMAL(18,2));
        EXEC dbo.V3M_FIN_UspReverseReceiptPosting @GroupCode, @BranchCode, @ReceiptId, @EditedBy, 1, @Keep, @OwnAdvance OUTPUT, @FromTransId OUTPUT;

        DECLARE @BalanceAfterReverse DECIMAL(18,2) = ISNULL((SELECT SUM(Balance) FROM dbo.V3M_Fin_StudentBalance
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1), 0);

        -- journal voucher of the old amounts
        UPDATE jd
        SET jd.IsValid = 0, jd.UpdatedBy = @EditedBy, jd.UpdatedDate = GETDATE()
        FROM dbo.V3M_Fin_DetJournalLedger jd
        INNER JOIN dbo.V3M_Fin_MstJournalLedger jm ON jm.JLSeedId = jd.JLID
        WHERE jm.GroupCode = @GroupCode AND jm.BranchCode = @BranchCode AND jm.TransType = 'REC'
          AND jm.BillNo = CAST(@ReceiptId AS VARCHAR(20)) AND jm.IsValid = 1;
        UPDATE dbo.V3M_Fin_MstJournalLedger
        SET IsValid = 0, IsModified = 1, UpdatedBy = @EditedBy, UpdatedDate = GETDATE()
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND TransType = 'REC'
          AND BillNo = CAST(@ReceiptId AS VARCHAR(20)) AND IsValid = 1;

        DECLARE @IsLeft BIT = CASE WHEN @NewLinesTotal > 0 OR @NewPaid > 0 THEN 1 ELSE 0 END;

        IF @IsLeft = 0
            UPDATE dbo.V3M_FIN_StudentReceiptDetail SET Valid = 0 WHERE ReceiptId = @ReceiptId;
        ELSE
        BEGIN
            -- the old lines are in the history now; a line whose invoice is cancelled / removed stays with its kept amount
            UPDATE rd SET rd.PaidAmount = n.Kept
            FROM dbo.V3M_FIN_StudentReceiptDetail rd
            INNER JOIN @Old o ON o.Sid = rd.Sid
            INNER JOIN @New n ON n.LineKey = o.LineKey AND n.LineState <> 'A' AND n.Kept > 0
            WHERE rd.ReceiptId = @ReceiptId;

            DELETE rd
            FROM dbo.V3M_FIN_StudentReceiptDetail rd
            WHERE rd.ReceiptId = @ReceiptId
              AND EXISTS (SELECT 1 FROM dbo.V3M_FIN_StudentReceiptEditLine h WHERE h.EditId = @EditId AND h.ReceiptDetailSid = rd.Sid)
              AND NOT EXISTS (SELECT 1 FROM @Old o INNER JOIN @New n ON n.LineKey = o.LineKey AND n.LineState <> 'A' AND n.Kept > 0 WHERE o.Sid = rd.Sid);
        END

        ------------------------------------------------------------------
        -- 3. fee heads removed from the invoice as well
        ------------------------------------------------------------------
        DECLARE @RmKey BIGINT = 0, @RmInvoiceId BIGINT, @RmHeadId INT, @RmMonthNo INT, @RmResult INT;
        DECLARE @RmNarration VARCHAR(200) = LEFT('Edit receipt ' + @ReceiptNo + ': ' + @EditReason, 200);
        WHILE 1 = 1
        BEGIN
            SELECT TOP 1 @RmKey = LineKey, @RmInvoiceId = InvoiceId, @RmHeadId = FeeHeadId, @RmMonthNo = MonthNo
            FROM @New WHERE RemoveFromInvoice = 1 AND LineKey > @RmKey ORDER BY LineKey;
            IF @@ROWCOUNT = 0 BREAK;

            SET @RmResult = 0;
            EXEC dbo.FIN_Usp_RemoveFeeHeadFromChallan
                @StudentId = @StudentId, @InvoiceId = @RmInvoiceId, @HeadId = @RmHeadId, @MonthNo = @RmMonthNo,
                @CreatedBy = @EditedBy, @Narration1 = @RmNarration, @Result = @RmResult OUTPUT;
            IF ISNULL(@RmResult, 0) <> 1
                THROW 50102, 'Fee head could not be removed from the invoice.', 1;
        END

        -- invoices that lost lines: status from what is left on them
        UPDATE mi
        SET mi.Ch_Status = CASE WHEN ISNULL(b.Due, 0) <= 0 THEN 3 WHEN ISNULL(b.Received, 0) > 0 THEN 2 ELSE 1 END
        FROM dbo.V3M_FIN_MstInvoice mi
        INNER JOIN (SELECT DISTINCT InvoiceId FROM @New WHERE RemoveFromInvoice = 1) r ON r.InvoiceId = mi.InvoiceId
        OUTER APPLY (
            SELECT SUM(di.Amount - ISNULL(di.Concession, 0) - ISNULL(di.WaiveOff, 0) - ISNULL(di.ReceivedAmt, 0)) AS Due,
                   SUM(ISNULL(di.ReceivedAmt, 0)) AS Received
            FROM dbo.V3M_FIN_DetInvoice di
            WHERE di.InvoiceId = mi.InvoiceId
        ) b
        WHERE mi.Ch_Status > 0;

        ------------------------------------------------------------------
        -- 4. corrected lines are posted, then moved to this receipt
        ------------------------------------------------------------------
        DECLARE @TempId BIGINT, @TempNo VARCHAR(50);
        IF @IsLeft = 1
        BEGIN
            DECLARE @FeeHeads dbo.FeeHeadDetailType, @NewLateFee DECIMAL(18,2), @PostedTotal DECIMAL(18,2) = @NewLinesTotal - @KeptTotal;

            -- normal lines (StatusFlag 1, no adjustment)
            INSERT INTO @FeeHeads (FeeHeadId, PaidAmount, LumpsumAmount, MonthNoCsv, FeeHeadAmount, Concession, Deduction, StatusFlag, DetInvoiceId, AdjustAmount)
            SELECT FeeHeadId, PaidAmount - Kept, Amount, CAST(MonthNo AS VARCHAR(10)), Amount, Concession, WaiveOff, '1', CAST(DetInvoiceId AS INT), 0
            FROM @New WHERE PaidAmount - Kept > 0;

            -- the working number is given back below, so an edit does not use up a receipt number (locked until commit, so nobody takes the next number in between)
            DECLARE @Counter TABLE (Sid BIGINT PRIMARY KEY, KeyValue BIGINT);
            INSERT INTO @Counter (Sid, KeyValue)
            SELECT Sid, KeyValue FROM dbo.MstIdGeneration WITH (TABLOCKX, HOLDLOCK)
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND KeyWord = 'StudentReceipt';

            EXEC dbo.V3M_FIN_InsertCounterReceiptDetails
                @StudentId = @StudentId, @GroupCode = @GroupCode, @BranchCode = @BranchCode,
                @SessionId = @SessionId, @ClassCode = @ClassCode, @SectionId = @SectionId,
                @PaidAmount = @NewPaid, @Balance = @NewBalance, @PaymentMode = @PaymentMode,
                @ChequeNo = @ChequeNo, @ChequeDate = @ChequeDate, @ChequeBank = @ChequeBank, @ChequeType = @ChequeType,
                @LateFee = 0, @PreviousBalance = @PreviousBalance, @Remark = @Remark, @SocietyId = @SocietyId,
                @CreatedBy = @EditedBy, @ReceiptDate = @ReceiptDate, @BankAccountId = @BankAccountId, @BankBranch = @BankBranch,
                @FeeHeadDetails = @FeeHeads, @StudentReceiptNo = @TempNo OUTPUT, @ReceiptId = @TempId OUTPUT;

            IF ISNULL(@TempNo, '') = '' OR ISNULL(@TempId, 0) = 0 OR @TempId = @ReceiptId
                THROW 50103, 'Receipt could not be updated.', 1;

            -- every line must have reached its invoice line (the save SP skips lines it cannot match)
            IF ISNULL((SELECT SUM(PaidAmount) FROM dbo.V3M_FIN_StudentReceiptDetail
                       WHERE ReceiptId = @TempId AND GroupCode = @GroupCode AND BranchCode = @BranchCode
                         AND InvoiceId IN (SELECT InvoiceId FROM @New WHERE LineState = 'A')), 0) < @PostedTotal
                THROW 50104, 'Receipt lines do not match the selected fee heads.', 1;

            UPDATE g SET g.KeyValue = c.KeyValue
            FROM dbo.MstIdGeneration g INNER JOIN @Counter c ON c.Sid = g.Sid
            WHERE g.KeyValue <> c.KeyValue;

            -- the save SP writes the balance as an absolute value; keep every other advance of the student:
            -- balance after the reversal + the advance rows just posted
            UPDATE dbo.V3M_Fin_StudentBalance
            SET Balance = @BalanceAfterReverse + ISNULL((SELECT SUM(Amount) FROM dbo.V3M_FIN_FeeHeadLedger
                    WHERE ReceiptId = @TempId AND TransType = 'SB' AND IsValid = 1), 0)
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND SessionId = @SessionId AND IsValid = 1;

            SET @NewLateFee = ISNULL((SELECT SUM(PaidAmount) FROM @New WHERE IsLateFee = 1), 0);

            UPDATE r
            SET r.PreviousBalance = t.PreviousBalance, r.TotalAmount = ISNULL(t.TotalAmount, 0) + @KeptTotal, r.Concession = t.Concession,
                r.PaidAmount = t.PaidAmount, r.Balance = ISNULL(t.Balance, 0) + @KeptTotal, r.LateFee = ISNULL(t.LateFee, 0) + @NewLateFee,
                r.PaymentMode = t.PaymentMode, r.ChequeNo = t.ChequeNo, r.ChequeDate = t.ChequeDate, r.ChequeBank = t.ChequeBank,
                r.ChequeType = t.ChequeType, r.ChequeBankBranch = t.ChequeBankBranch, r.BankAccountId = t.BankAccountId,
                r.Remark = t.Remark, r.CreatedDate = t.CreatedDate, r.IsEdited = 1, r.EditReason = @EditReason
            FROM dbo.V3M_FIN_StudentReceiptMaster r
            INNER JOIN dbo.V3M_FIN_StudentReceiptMaster t ON t.ReceiptId = @TempId
            WHERE r.ReceiptId = @ReceiptId AND r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode;
            IF @@ROWCOUNT <> 1
                THROW 50103, 'Receipt could not be updated.', 1;

            UPDATE dbo.V3M_FIN_StudentReceiptDetail SET ReceiptId = @ReceiptId, ReceiptNo = @ReceiptNo WHERE ReceiptId = @TempId;

            -- the save SP posted these rows on the receipt date: they belong to the day of the edit, like the reversal
            UPDATE dbo.V3M_FIN_FeeHeadLedger
            SET ReceiptId = @ReceiptId, TransDate = GETDATE(), Narration = REPLACE(Narration, @TempNo, @ReceiptNo), CreatedDate = ISNULL(CreatedDate, GETDATE())
            WHERE ReceiptId = @TempId;

            UPDATE dbo.V3M_FIN_StudentLedger
            SET ReferenceNo = @ReceiptNo, TransactionDate = GETDATE(), Narration = REPLACE(Narration, @TempNo, @ReceiptNo)
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId AND ReferenceNo = @TempNo;

            -- refundable fee heads: the amounts of the old lines are replaced by the new ones
            ;WITH X AS (SELECT Amount, Remarks, HeadId, ROW_NUMBER() OVER (PARTITION BY HeadId ORDER BY (SELECT 1)) AS rn
                        FROM dbo.V3M_FIN_StudentLibilities
                        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND ReceiptNo = @ReceiptNo)
            UPDATE X SET Amount = CASE WHEN rn = 1 THEN ISNULL((SELECT SUM(n.Kept) FROM @New n WHERE n.FeeHeadId = X.HeadId), 0) ELSE 0 END, Remarks = 'Receipt edited';
            UPDATE dbo.V3M_FIN_StudentLibilities SET ReceiptNo = @ReceiptNo
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId AND ReceiptNo = @TempNo;

            UPDATE dbo.V3M_Fin_MstJournalLedger SET BillNo = CAST(@ReceiptId AS VARCHAR(20))
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND TransType = 'REC' AND BillNo = CAST(@TempId AS VARCHAR(20)) AND IsValid = 1;
            -- the voucher text has the working number in it (column names of the journal tables are checked first)
            DECLARE @Sql NVARCHAR(MAX) = N'';
            IF COL_LENGTH('dbo.V3M_Fin_MstJournalLedger', 'Narration') IS NOT NULL
                SET @Sql += N'UPDATE dbo.V3M_Fin_MstJournalLedger SET Narration = REPLACE(Narration, @T, @R)
                              WHERE GroupCode = @G AND BranchCode = @B AND TransType = ''REC'' AND BillNo = @Bill AND IsValid = 1;';
            IF COL_LENGTH('dbo.V3M_Fin_DetJournalLedger', 'Narration') IS NOT NULL
                SET @Sql += N'UPDATE jd SET Narration = REPLACE(jd.Narration, @T, @R)
                              FROM dbo.V3M_Fin_DetJournalLedger jd INNER JOIN dbo.V3M_Fin_MstJournalLedger jm ON jm.JLSeedId = jd.JLID
                              WHERE jm.GroupCode = @G AND jm.BranchCode = @B AND jm.TransType = ''REC'' AND jm.BillNo = @Bill AND jm.IsValid = 1;';
            IF @Sql <> N''
            BEGIN
                DECLARE @Bill VARCHAR(20) = CAST(@ReceiptId AS VARCHAR(20));
                EXEC sys.sp_executesql @Sql, N'@G VARCHAR(10), @B VARCHAR(10), @T VARCHAR(50), @R VARCHAR(50), @Bill VARCHAR(20)',
                     @G = @GroupCode, @B = @BranchCode, @T = @TempNo, @R = @ReceiptNo, @Bill = @Bill;
            END

            -- the working row made above in this transaction; all its rows are on the real receipt now
            DELETE FROM dbo.V3M_FIN_StudentReceiptMaster WHERE ReceiptId = @TempId AND ReceiptId <> @ReceiptId;

            -- kept part of a cancelled invoice / taken back amount: still received with this receipt (a removed fee head was never reversed)
            INSERT INTO dbo.V3M_FIN_FeeHeadLedger
                (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount, RefType, RefId, TransType, Narration,
                 IsValid, InvoiceId, TransDate, TransBy, ReceiptId, IsReceiptOnline, CrDr, EnteredVia, SessionId, CreatedDate)
            SELECT @GroupCode, @BranchCode, @SessionId, FeeHeadId, MonthNo, MONTH(GETDATE()), @SessionId, -Kept, 'STUDENT', @StudentId, 'RECV',
                   'Receipt for Month No - ' + CAST(MonthNo AS VARCHAR(5)), 1, InvoiceId, GETDATE(), @EditedBy, @ReceiptId, 0, 'CR',
                   'Pro_V3M_FIN_EditStudentReceipt', @SessionId, GETDATE()
            FROM @New WHERE Kept > 0 AND LineState <> 'R';

            -- active invoice with a kept part: one receipt line per invoice line
            DECLARE @KeyA BIGINT = 0, @KInv BIGINT, @KHead INT, @KMonth INT, @KAmt DECIMAL(18,2);
            WHILE 1 = 1
            BEGIN
                SELECT TOP 1 @KeyA = LineKey, @KInv = InvoiceId, @KHead = FeeHeadId, @KMonth = MonthNo, @KAmt = Kept
                FROM @New WHERE Kept > 0 AND LineState = 'A' AND LineKey > @KeyA ORDER BY LineKey;
                IF @@ROWCOUNT = 0 BREAK;
                UPDATE TOP (1) dbo.V3M_FIN_StudentReceiptDetail SET PaidAmount = PaidAmount + @KAmt
                WHERE ReceiptId = @ReceiptId AND InvoiceId = @KInv AND FeeHeadId = @KHead AND MonthNo = @KMonth AND Valid = 1;
                IF @@ROWCOUNT = 0
                    INSERT INTO dbo.V3M_FIN_StudentReceiptDetail
                        (ReceiptNo, ReceiptId, InvoiceId, FeeHeadId, MonthNo, PaidAmount, FeeHeadAmount, FeeHeadConcession, Valid, CreatedBy, CreatedDate, GroupCode, BranchCode, IsAdjusted)
                    SELECT @ReceiptNo, @ReceiptId, InvoiceId, FeeHeadId, MonthNo, Kept, Amount, Concession, 1, @EditedBy, GETDATE(), @GroupCode, @BranchCode, 0
                    FROM @New WHERE LineKey = @KeyA;
            END

            SET @Result = 1;
        END
        ELSE
        BEGIN
            -- nothing left in the receipt: it is cancelled as "Edited"
            UPDATE dbo.V3M_FIN_StudentReceiptMaster
            SET Valid = 0, CancelBy = @EditedBy, CancelDate = GETDATE(), CancelType = 2, IsEdited = 1, EditReason = @EditReason
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;
            SET @Result = 3;
        END

        ------------------------------------------------------------------
        -- 5. reduced amount that had become advance with its invoice: taken back with the same steps as the cancel
        ------------------------------------------------------------------
        DECLARE @AutoReason VARCHAR(120) = LEFT('Receipt ' + @ReceiptNo + ' edited', 120), @WouldBe INT = @Result,
                @AllowedBalance DECIMAL(18,2) = CASE WHEN @StudentBalance > 0 THEN @StudentBalance ELSE 0 END;
        EXEC dbo.V3M_FIN_UspPlaceReceiptShortage @GroupCode, @BranchCode, @SessionId, @StudentId, @ReceiptId, @AllowedBalance, @OwnAdvance, @FromTransId,
             1, @EditedBy, @AutoReason, @Picks, @ShortAmount OUTPUT;

        IF @ShortAmount > 0
        BEGIN
            INSERT INTO @Dues SELECT DetInvoiceId, InvoiceId, InvoiceNo, FeeHeadId, MonthNo, Amount, Concession, WaiveOff, ReceivedAmt, Payable
            FROM dbo.V3M_FIN_FnReceivedDues(@GroupCode, @BranchCode, @SessionId, @StudentId);
            IF ISNULL((SELECT SUM(ReceivedAmt) FROM @Dues), 0) < @ShortAmount
            BEGIN
                DECLARE @Msg NVARCHAR(400) = CONCAT(N'Amount ', @ShortAmount, N' of this receipt became student advance and is already used, transferred or refunded, ',
                    N'and the student has no other received dues to take it from. This fee head cannot be reduced.');
                THROW 50029, @Msg, 1;
            END
            SET @Result = -10;
            GOTO Refused;
        END

        UPDATE h SET h.NewReceiptDate = r.CreatedDate, h.NewPaidAmount = CASE WHEN @IsLeft = 1 THEN r.PaidAmount ELSE 0 END, h.NewPaymentMode = r.PaymentMode
        FROM dbo.V3M_FIN_StudentReceiptEdit h
        INNER JOIN dbo.V3M_FIN_StudentReceiptMaster r ON r.ReceiptId = h.ReceiptId
        WHERE h.EditId = @EditId;

        INSERT INTO @Audit (ColumnName, OldValue, NewValue)
        VALUES ('PaidAmount', CAST(@OldPaid AS VARCHAR(20)), CAST(@NewPaid AS VARCHAR(20))),
               ('FeeHeadTotal', CAST(@OldLinesTotal AS VARCHAR(20)), CAST(@NewLinesTotal AS VARCHAR(20))),
               ('PaymentMode', @OldPaymentMode, @PaymentMode),
               ('ReceiptDate', CONVERT(VARCHAR(10), @OldReceiptDate, 103), CONVERT(VARCHAR(10), @ReceiptDate, 103)),
               ('Remark', @OldRemark, @Remark),
               ('Difference', NULL, CASE WHEN @Reduced > 0 THEN 'Reduced ' + CAST(@Reduced AS VARCHAR(20)) END),
               ('EditReason', NULL, @EditReason);

SaveEdit:
        IF @PreviewOnly = 1 GOTO Refused;   -- @Result = what the save would give

        EXEC dbo.Usp_SaveTransactionLog
            @ReferenceKey = 'V3M_FIN_StudentReceiptMaster', @ReferenceId = @ReceiptNo,
            @TableName = 'V3M_FIN_StudentReceiptMaster', @OperationType = 'EDIT',
            @TransBy = @EditedBy, @IP = NULL, @Changes = @Audit;

        COMMIT TRANSACTION;
        SELECT @NewReceiptId = @ReceiptId, @NewReceiptNo = @ReceiptNo;
        RETURN;

Refused:
        ROLLBACK TRANSACTION;
        IF @Result = -10
            SELECT x.DetInvoiceId, x.InvoiceId, x.InvoiceNo, x.FeeHeadId, ISNULL(h.FeeHeadName, 'Fee') AS FeeHeadName, x.MonthNo, ISNULL(LEFT(md.[MonthName], 3), '') AS MonthDisplay,
                   x.Amount, x.Concession, x.WaiveOff, x.ReceivedAmt, x.Payable
            FROM @Dues x
            LEFT JOIN dbo.V3M_FIN_MstFeeHead h ON h.FeeHeadId = x.FeeHeadId AND h.GroupCode = @GroupCode AND h.BranchCode = @BranchCode
            LEFT JOIN dbo.V3M_FIN_Mst_MonthDisplayOrder md ON md.MonthNo = x.MonthNo AND md.GroupCode = @GroupCode AND md.BranchCode = @BranchCode
            ORDER BY ISNULL(md.DisplayOrder, x.MonthNo), ISNULL(h.DisplayOrder, 0), x.DetInvoiceId;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        INSERT INTO dbo.Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
        VALUES ('Finance', 'ViewStudentReceipt', 'V3M_FIN_EditStudentReceipt', ERROR_MESSAGE() + ' Line:' + CAST(ERROR_LINE() AS VARCHAR(10)), GETDATE());

        SELECT @NewReceiptId = 0, @NewReceiptNo = '', @Result = 0;
        THROW;
    END CATCH
END
GO
