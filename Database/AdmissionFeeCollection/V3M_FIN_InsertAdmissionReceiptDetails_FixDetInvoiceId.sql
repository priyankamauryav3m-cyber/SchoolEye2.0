-- ===================================================================================================
-- Fix : Violation of PRIMARY KEY constraint 'PK_V3M_FIN_DetInvoice' (Admit Child from /admissionfeecollection)
-- Cause: DetInvoiceId came from dbo.Seq_V3M_FIN_DetInvoiceId, while most other procedures insert
--        DetInvoice rows with MAX(DetInvoiceId)+1. The sequence fell behind MAX, so NEXT VALUE returned
--        an id that already exists.
-- Fix  : DetInvoiceId = MAX(DetInvoiceId) + ROW_NUMBER, read under UPDLOCK/HOLDLOCK inside the
--        caller's transaction (same allocation as the other DetInvoice procedures).
-- Only step 2 (DetInvoiceId allocation) changes; everything else is unchanged.
-- Rollback: V3M_FIN_InsertAdmissionReceiptDetails_FixDetInvoiceId_Rollback.sql
-- ===================================================================================================

ALTER PROCEDURE [dbo].[V3M_FIN_InsertAdmissionReceiptDetails]
    @GroupCode        VARCHAR(10),
    @BranchCode       VARCHAR(10),
    @StudentId        BIGINT,
    @SessionId        BIGINT,
    @AdmissionSession VARCHAR(50),
    @IsBankProcess    INT = 0,
    @ClassCode        VARCHAR(20),
    @ReceiptNo        VARCHAR(50),
    @ReceiptId        BIGINT,
    @TotalPaidAmount  DECIMAL(18,2),
    @CreatedBy        VARCHAR(20),
    @FeeHeads         dbo.TVP_AdmissionReceiptFeeHead READONLY
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @InvoiceId       BIGINT = 0,
            @Now             DATETIME = GETDATE(),
            @MonthNow        INT = MONTH(GETDATE()),
            @TotalPaid       DECIMAL(18,2) = 0,
            @MaxDetInvoiceId BIGINT = 0;
    IF NOT EXISTS (SELECT 1 FROM @FeeHeads)
        RETURN 0;

    ------------------------------------------------------------------
    -- 1. Invoice
    ------------------------------------------------------------------
    SELECT @InvoiceId = InvoiceId
    FROM V3M_FIN_StudentReceiptMaster
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;

    IF ISNULL(@InvoiceId, 0) = 0
        SELECT TOP 1 @InvoiceId = InvoiceId
        FROM V3M_FIN_MstInvoice
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode
          AND StudentId = @StudentId AND ClassCode = @ClassCode AND Ch_Status > 0
        ORDER BY InvoiceId DESC;

    IF ISNULL(@InvoiceId, 0) = 0
        THROW 50001, 'Admission invoice not found for this receipt.', 1;

    ------------------------------------------------------------------
    -- 2. Paid amount allocation
    ------------------------------------------------------------------
    CREATE TABLE #Rows
    (
        RowNo         INT PRIMARY KEY,
        FeeHeadId     INT,
        MonthNo       INT,
        FeeHeadAmount DECIMAL(18,2),
        ConcessionAmt DECIMAL(18,2),
        PaidAmount    DECIMAL(18,2),
        DetInvoiceId  BIGINT NULL
    );

    INSERT INTO #Rows (RowNo, FeeHeadId, MonthNo, FeeHeadAmount, ConcessionAmt, PaidAmount)
    SELECT x.RowNo, x.FeeHeadId, x.MonthNo, x.FeeHeadAmount, x.ConcessionAmt,
           CASE WHEN x.Remaining <= 0              THEN 0
                WHEN x.Remaining > x.PayableAmount THEN x.PayableAmount
                ELSE x.Remaining END
    FROM
    (
        SELECT f.RowNo, f.FeeHeadId, f.MonthNo, f.PayableAmount, f.FeeHeadAmount,
               ISNULL(f.ConcessionAmt, 0) AS ConcessionAmt,
               @TotalPaidAmount
               - ISNULL(SUM(f.PayableAmount) OVER (ORDER BY f.RowNo
                         ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0) AS Remaining
        FROM @FeeHeads f
    ) x;

    -- DetInvoiceId: MAX + row number, key range locked until the caller's transaction ends
    SELECT @MaxDetInvoiceId = ISNULL(MAX(DetInvoiceId), 0)
    FROM V3M_FIN_DetInvoice WITH (UPDLOCK, HOLDLOCK);

    ;WITH r AS
    (
        SELECT DetInvoiceId, ROW_NUMBER() OVER (ORDER BY RowNo) AS Rn
        FROM #Rows
    )
    UPDATE r SET DetInvoiceId = @MaxDetInvoiceId + Rn;

    ------------------------------------------------------------------
    -- 3. Receipt detail
    ------------------------------------------------------------------
    INSERT INTO V3M_FIN_StudentReceiptDetail
        (ReceiptNo, ReceiptId, InvoiceId, FeeHeadId, MonthNo, PaidAmount, FeeHeadConcession,
         FeeHeadAmount, Valid, CreatedBy, CreatedDate, GroupCode, BranchCode)
    SELECT @ReceiptNo, @ReceiptId, @InvoiceId, r.FeeHeadId, r.MonthNo, r.PaidAmount, r.ConcessionAmt,
           r.FeeHeadAmount, 1, @CreatedBy, @Now, @GroupCode, @BranchCode
    FROM #Rows r;

    ------------------------------------------------------------------
    -- 4. Invoice detail (3 = full, 2 = partial, 1 = pending)
    ------------------------------------------------------------------
    INSERT INTO V3M_FIN_DetInvoice
        (DetInvoiceId, InvoiceId, FeeHeadId, DisplayOrder, MonthNo, Amount, Concession,
         ReceivedAmt, WaiveOff, IsValid, [Status])
    SELECT r.DetInvoiceId, @InvoiceId, r.FeeHeadId, 0, r.MonthNo, r.FeeHeadAmount, r.ConcessionAmt,
           r.PaidAmount, 0, 1,
           CASE WHEN r.ConcessionAmt + r.PaidAmount = r.FeeHeadAmount THEN 3
                WHEN r.ConcessionAmt + r.PaidAmount > 0
                 AND r.ConcessionAmt + r.PaidAmount < r.FeeHeadAmount THEN 2
                ELSE 1 END
    FROM #Rows r;

    ------------------------------------------------------------------
    -- 5. Fee head ledger: DUE, CON, RECV
    ------------------------------------------------------------------
    INSERT INTO V3M_FIN_FeeHeadLedger
        (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount,
         RefType, RefId, TransType, TransDate, Narration, IsValid, InvoiceId, TransBy, ReceiptId,
         IsReceiptOnline, CrDr, EnteredVia, CreatedDate, SessionId)
    SELECT @GroupCode, @BranchCode, @SessionId, r.FeeHeadId, r.MonthNo, @MonthNow, @AdmissionSession,
           r.FeeHeadAmount, 'STUDENT', @StudentId, 'DUE', @Now, 'Admission Challan', 1, @InvoiceId,
           @CreatedBy, @ReceiptId, 0, 'DR', 'Pro_V3M_FIN_InsertAdmissionReceiptDetails', @Now, @SessionId
    FROM #Rows r

    UNION ALL

    SELECT @GroupCode, @BranchCode, @SessionId, r.FeeHeadId, r.MonthNo, @MonthNow, @AdmissionSession,
           -r.ConcessionAmt, 'STUDENT', @StudentId, 'CON', @Now, 'Admission Challan Concession', 1, @InvoiceId,
           @CreatedBy, @ReceiptId, 0, 'CR', 'Pro_V3M_FIN_InsertAdmissionReceiptDetails', @Now, @SessionId
    FROM #Rows r
    WHERE r.ConcessionAmt > 0

    UNION ALL

    SELECT @GroupCode, @BranchCode, @SessionId, r.FeeHeadId, r.MonthNo, @MonthNow, @AdmissionSession,
           -r.PaidAmount, 'STUDENT', @StudentId, 'RECV', @Now, 'Offline Received', 1, @InvoiceId,
           @CreatedBy, @ReceiptId, 0, 'CR', 'Pro_V3M_FIN_InsertAdmissionReceiptDetails', @Now, @SessionId
    FROM #Rows r
    WHERE r.PaidAmount > 0;

    ------------------------------------------------------------------
    -- 6. Master invoice: received amount and status
    ------------------------------------------------------------------
    SELECT @TotalPaid = ISNULL(SUM(PaidAmount), 0) FROM #Rows;

    IF @TotalPaid > 0
        UPDATE V3M_FIN_MstInvoice
        SET ReceivedAmount = ISNULL(ReceivedAmount, 0) + @TotalPaid
        WHERE InvoiceId = @InvoiceId;

    UPDATE V3M_FIN_MstInvoice
    SET Ch_Status = CASE
            WHEN (ISNULL(TotalAmount,0))
               - (ISNULL(TotalConcession,0) + ISNULL(ReceivedAmount,0) + ISNULL(TotalWaiveOff,0)) <= 0
            THEN 3 ELSE 2 END
    WHERE InvoiceId = @InvoiceId;

    ------------------------------------------------------------------
    -- 7. Student-specific fee heads
    ------------------------------------------------------------------
    SELECT DISTINCT r.FeeHeadId
    INTO #SpecificHeads
    FROM #Rows r
    INNER JOIN V3M_FIN_DetFeeHeadMappedToClass c
        ON c.FeeHeadId = r.FeeHeadId AND c.SessionId = @AdmissionSession
       AND c.ClassCode = @ClassCode AND c.IsValid = 1 AND ISNULL(c.IsStudentSpecific, 0) = 1;

    UPDATE s SET s.IsValid = 1
    FROM V3M_FIN_DetFeeHeadMappedToStudent s
    INNER JOIN #SpecificHeads h ON h.FeeHeadId = s.FeeHeadId
    WHERE s.GroupCode = @GroupCode AND s.BranchCode = @BranchCode
      AND s.StudentId = @StudentId AND s.SessionId = @AdmissionSession;

    INSERT INTO V3M_FIN_DetFeeHeadMappedToStudent
        (GroupCode, BranchCode, StudentId, FeeHeadId, SessionId, CreatedDate, CreatedBy, IsValid, ApplicableFrom)
    SELECT @GroupCode, @BranchCode, @StudentId, h.FeeHeadId, @AdmissionSession, @Now, @CreatedBy, 1, @Now
    FROM #SpecificHeads h
    WHERE NOT EXISTS (SELECT 1 FROM V3M_FIN_DetFeeHeadMappedToStudent s
                      WHERE s.GroupCode = @GroupCode AND s.BranchCode = @BranchCode
                        AND s.StudentId = @StudentId AND s.FeeHeadId = h.FeeHeadId
                        AND s.SessionId = @AdmissionSession);

    ------------------------------------------------------------------
    -- 8. Refundable fee heads -> student liabilities
    ------------------------------------------------------------------
    IF EXISTS (SELECT 1 FROM #Rows r
               INNER JOIN V3M_FIN_MstFeeHead fh
                   ON fh.GroupCode = @GroupCode AND fh.BranchCode = @BranchCode
                  AND fh.FeeHeadId = r.FeeHeadId AND fh.FeeHeadType = 'Refundable')
    BEGIN
        DECLARE @LibSessionId BIGINT = @SessionId;
        IF @LibSessionId = 0
            SELECT @LibSessionId = SessionId FROM V3M_FIN_StudentReceiptMaster
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;

        INSERT INTO V3M_FIN_StudentLibilities
            (StudentId, HeadId, Amount, [Date], [Session], ReceiptNo, PaidStatus, GroupCode, BranchCode, CreatedBy, Remarks)
        SELECT @StudentId, r.FeeHeadId, r.PaidAmount, @Now, @LibSessionId, @ReceiptNo, 1,
               @GroupCode, @BranchCode, @CreatedBy, 'Student Receipt'
        FROM #Rows r
        INNER JOIN V3M_FIN_MstFeeHead fh
            ON fh.GroupCode = @GroupCode AND fh.BranchCode = @BranchCode
           AND fh.FeeHeadId = r.FeeHeadId AND fh.FeeHeadType = 'Refundable';
    END

    RETURN 0;
END
GO
