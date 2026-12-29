/* =====================================================================
   SchoolEye 2.0 - FeeMgt sample data: one student, full lifecycle
   Student S1804250155 (Class7, GroupCode 18, BranchCode 4, 2026-2027)
   Replays the document's end-to-end lifecycle L1..L9b event by event,
   in posting order, so every trigger and constraint is exercised.
   Generated from the same posting model that produced the document.
   Run after 01_FeeMgt_Ledger_Schema.sql on an EMPTY set of FEE_ ledger tables.
   ===================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;   -- required for filtered indexes
GO
IF EXISTS (SELECT 1 FROM dbo.FEE_FinancialEvent WHERE GroupCode = 18 AND BranchCode = 4 AND IdempotencyKey LIKE 'SAMPLE-%')
BEGIN
    RAISERROR('Sample data already loaded - skipping.', 10, 1);
    SET NOEXEC ON;
END
GO
BEGIN TRY
    BEGIN TRANSACTION;

    /* ---- reference data for the sample branch ---- */
    MERGE dbo.FEE_GLAccount AS t
    USING (VALUES
        ('1101',  N'Cash in hand',                    'ASSET',     'CASH'),
        ('1110',  N'Bank - fee collection account',   'ASSET',     'BANK'),
        ('1120',  N'PG clearing (PAYTM)',             'ASSET',     'PG_CLEARING'),
        ('1130',  N'Cheques deposited - uncleared',   'ASSET',     'CHEQUE_CLEARING'),
        ('1200',  N'Student fees receivable',         'ASSET',     'RECEIVABLE'),
        ('2100',  N'Student advance',                 'LIABILITY', 'STUDENT_ADVANCE'),
        ('4142',  N'Fee income - Head 42',            'INCOME',    'FEE_INCOME'),
        ('4143',  N'Fee income - Head 43',            'INCOME',    'FEE_INCOME'),
        ('4144',  N'Fee income - Head 44',            'INCOME',    'FEE_INCOME'),
        ('4151',  N'Fee income - Bus Fee (51)',       'INCOME',    'FEE_INCOME'),
        ('42298', N'Fee income - Skating Fee (2298)', 'INCOME',    'FEE_INCOME'),
        ('4900',  N'Fee income - Late fee',           'INCOME',    'FEE_INCOME'),
        ('5200',  N'Gateway charges',                 'EXPENSE',   'GATEWAY_CHARGES')
    ) AS s (AccountCode, AccountName, AccountType, AccountRole)
    ON t.AccountCode = s.AccountCode
    WHEN NOT MATCHED THEN INSERT (AccountCode, AccountName, AccountType, AccountRole, IsPlaceholder)
                          VALUES (s.AccountCode, s.AccountName, s.AccountType, s.AccountRole, 1);

    MERGE dbo.FEE_FeeHeadGLMap AS t
    USING (VALUES (18,4,42,N'Head 42','4142'),(18,4,43,N'Head 43','4143'),(18,4,44,N'Head 44','4144'),
                  (18,4,51,N'Bus Fee','4151'),(18,4,2298,N'Skating Fee','42298'),(18,4,9001,N'Late Fee (id TBC, Q-6)','4900')
    ) AS s (GroupCode, BranchCode, HeadId, HeadName, IncomeAccountCode)
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.HeadId = s.HeadId
    WHEN NOT MATCHED THEN INSERT VALUES (s.GroupCode, s.BranchCode, s.HeadId, s.HeadName, s.IncomeAccountCode);

    IF NOT EXISTS (SELECT 1 FROM dbo.FEE_PostingPeriod WHERE GroupCode = 18 AND BranchCode = 4 AND PeriodStart = '2026-10-01')
        INSERT dbo.FEE_PostingPeriod (GroupCode, BranchCode, PeriodStart, PeriodEnd, Status) VALUES (18, 4, '2026-10-01', '2026-10-31', 'OPEN');


    /* ===== FE 1: Create CH-L1 (2026-10-01) ===== */
    INSERT dbo.FEE_FinancialEvent (FinancialEventId, GroupCode, BranchCode, SessionFor, EventType, SourceDocumentType, SourceDocumentId, StudentNo,
        TransDate, PostingDate, ReasonCode, Remarks, IdempotencyKey, MakerId, CheckerId, ApprovedAtUtc, EnteredVia)
    VALUES (1, 18, 4, '2026-2027', 'CHALLAN_CREATE', 'CHALLAN', 1001, 'S1804250155', '2026-10-01', '2026-10-01', NULL, N'Create CH-L1',
        'SAMPLE-CH-L1', 'Mukesh', NULL, NULL, 'JOB/GenerateStudentChallan');
    INSERT dbo.FEE_Challan (ChallanId, GroupCode, BranchCode, SessionFor, StudentNo, ClassCode, ChallanNo, ChallanType, ChallanDate, DueDate, Status,
        ReplacesChallanId, RelatedChallanId, CreatedFinancialEventId, CreatedBy)
    VALUES (1001, 18, 4, '2026-2027', 'S1804250155', 'Class7', 'FC/26-27/30179', 'REGULAR', '2026-10-01', '2026-10-12', 'OPEN',
        NULL, NULL, 1, 'Mukesh');
    INSERT dbo.FEE_ChallanLine (ChallanLineId, ChallanId, HeadId, MonthNoFor, SessionFor, DisplayOrder, OriginalAmount, CurrentAmount) VALUES (3001, 1001, 43, 10, '2026-2027', 4, 1518.00, 1518.00);
    INSERT dbo.FEE_ChallanLine (ChallanLineId, ChallanId, HeadId, MonthNoFor, SessionFor, DisplayOrder, OriginalAmount, CurrentAmount) VALUES (3002, 1001, 44, 10, '2026-2027', 5, 353.00, 353.00);
    INSERT dbo.FEE_ChallanLine (ChallanLineId, ChallanId, HeadId, MonthNoFor, SessionFor, DisplayOrder, OriginalAmount, CurrentAmount) VALUES (3003, 1001, 51, 10, '2026-2027', 19, 3500.00, 3500.00);
    INSERT dbo.FEE_ChallanLine (ChallanLineId, ChallanId, HeadId, MonthNoFor, SessionFor, DisplayOrder, OriginalAmount, CurrentAmount) VALUES (3004, 1001, 42, 10, '2026-2027', 30, 7975.00, 7975.00);
    INSERT dbo.FEE_GLJournal (GLJournalId, JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status) VALUES (1, 'JV/26-27/000001', 18, 4, '2026-2027', '2026-10-01', 1, N'Demand CH-L1', 'DRAFT');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (1, 1, 1, '1200', 13346.00, 0.00, 'S1804250155', NULL, NULL, N'Demand CH-L1');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (2, 1, 2, '4143', 0.00, 1518.00, NULL, 43, 10, N'Demand CH-L1');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (3, 1, 3, '4144', 0.00, 353.00, NULL, 44, 10, N'Demand CH-L1');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (4, 1, 4, '4151', 0.00, 3500.00, NULL, 51, 10, N'Demand CH-L1');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (5, 1, 5, '4142', 0.00, 7975.00, NULL, 42, 10, N'Demand CH-L1');
    UPDATE dbo.FEE_GLJournal SET Status = 'POSTED', PostedAtUtc = '2026-10-01T10:05:00' WHERE GLJournalId = 1;
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1001, 18, 4, 'HEAD', 43, 10, '2026-2027', 1518.00, 'DR', 'STUDENT', 'S1804250155', 'DEMAND', N'Oct demand', 1001, '2026-10-01', 'Mukesh', 'JOB/GenerateStudentChallan', 1, 'CHALLAN', 1001, NULL, NULL, NULL, NULL, NULL, NULL, 1, '2026-10-01', NULL, NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1002, 18, 4, 'HEAD', 44, 10, '2026-2027', 353.00, 'DR', 'STUDENT', 'S1804250155', 'DEMAND', N'Oct demand', 1001, '2026-10-01', 'Mukesh', 'JOB/GenerateStudentChallan', 1, 'CHALLAN', 1001, NULL, NULL, NULL, NULL, NULL, NULL, 1, '2026-10-01', NULL, NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1003, 18, 4, 'HEAD', 51, 10, '2026-2027', 3500.00, 'DR', 'STUDENT', 'S1804250155', 'DEMAND', N'Oct demand', 1001, '2026-10-01', 'Mukesh', 'JOB/GenerateStudentChallan', 1, 'CHALLAN', 1001, NULL, NULL, NULL, NULL, NULL, NULL, 1, '2026-10-01', NULL, NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1004, 18, 4, 'HEAD', 42, 10, '2026-2027', 7975.00, 'DR', 'STUDENT', 'S1804250155', 'DEMAND', N'Oct demand', 1001, '2026-10-01', 'Mukesh', 'JOB/GenerateStudentChallan', 1, 'CHALLAN', 1001, NULL, NULL, NULL, NULL, NULL, NULL, 1, '2026-10-01', NULL, NULL);
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'RCV', 'DR', 13346.00, 0.00, 13346.00, 1001, NULL, N'Challan CH-L1 raised', 1, '2026-10-01', '2026-10-01');
    MERGE dbo.FEE_StudentBalance AS t
    USING (SELECT 18 AS GroupCode, 4 AS BranchCode, '2026-2027' AS SessionFor, 'S1804250155' AS StudentNo) AS s
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.SessionFor = s.SessionFor AND t.StudentNo = s.StudentNo
    WHEN MATCHED THEN UPDATE SET ReceivableBalance = 13346.00, AdvanceBalance = 0.00, LastFinancialEventId = 1, UpdatedAtUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN INSERT (GroupCode, BranchCode, SessionFor, StudentNo, ReceivableBalance, AdvanceBalance, LastFinancialEventId)
         VALUES (s.GroupCode, s.BranchCode, s.SessionFor, s.StudentNo, 13346.00, 0.00, 1);

    /* ===== FE 2: Receipt R-L1 (2026-10-10) ===== */
    INSERT dbo.FEE_FinancialEvent (FinancialEventId, GroupCode, BranchCode, SessionFor, EventType, SourceDocumentType, SourceDocumentId, StudentNo,
        TransDate, PostingDate, ReasonCode, Remarks, IdempotencyKey, MakerId, CheckerId, ApprovedAtUtc, EnteredVia)
    VALUES (2, 18, 4, '2026-2027', 'RECEIPT_CREATE', 'RECEIPT', 2001, 'S1804250155', '2026-10-10', '2026-10-10', NULL, N'Receipt R-L1',
        'SAMPLE-R-L1', 'Mukesh', NULL, NULL, 'API/CounterReceipt');
    INSERT dbo.FEE_Receipt (ReceiptId, GroupCode, BranchCode, SessionFor, ReceiptNo, Channel, StudentNo, PaymentMode, CashAccountCode, ReceiptDate,
        OriginalAmount, CurrentAmount, Status, RevisionNo, ClearanceStatus, FinancialEventId, CreatedBy)
    VALUES (2001, 18, 4, '2026-2027', 'RC/26-27/261500', 'COUNTER', 'S1804250155', 'CASH', '1101', '2026-10-10',
        5000.00, 5000.00, 'POSTED', 1, 'NA', 2, 'Mukesh');
    INSERT dbo.FEE_GLJournal (GLJournalId, JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status) VALUES (2, 'JV/26-27/000002', 18, 4, '2026-2027', '2026-10-10', 2, N'Receipt R-L1', 'DRAFT');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (6, 2, 1, '1101', 5000.00, 0.00, NULL, NULL, NULL, N'Receipt R-L1');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (7, 2, 2, '1200', 0.00, 5000.00, 'S1804250155', NULL, NULL, N'Receipt R-L1');
    UPDATE dbo.FEE_GLJournal SET Status = 'POSTED', PostedAtUtc = '2026-10-10T10:05:00' WHERE GLJournalId = 2;
    INSERT dbo.FEE_Allocation (AllocationId, GroupCode, BranchCode, StudentNo, FundingType, ReceiptId, SourceLotId, AdvanceAdjustmentId, ChallanId, ChallanLineId, HeadId, MonthNoFor, Amount, AllocationKind, FinancialEventId) VALUES (1, 18, 4, 'S1804250155', 'RECEIPT', 2001, NULL, NULL, 1001, 3001, 43, 10, 1518.00, 'ALLOC', 2);
    INSERT dbo.FEE_Allocation (AllocationId, GroupCode, BranchCode, StudentNo, FundingType, ReceiptId, SourceLotId, AdvanceAdjustmentId, ChallanId, ChallanLineId, HeadId, MonthNoFor, Amount, AllocationKind, FinancialEventId) VALUES (2, 18, 4, 'S1804250155', 'RECEIPT', 2001, NULL, NULL, 1001, 3002, 44, 10, 353.00, 'ALLOC', 2);
    INSERT dbo.FEE_Allocation (AllocationId, GroupCode, BranchCode, StudentNo, FundingType, ReceiptId, SourceLotId, AdvanceAdjustmentId, ChallanId, ChallanLineId, HeadId, MonthNoFor, Amount, AllocationKind, FinancialEventId) VALUES (3, 18, 4, 'S1804250155', 'RECEIPT', 2001, NULL, NULL, 1001, 3003, 51, 10, 3129.00, 'ALLOC', 2);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1005, 18, 4, 'HEAD', 43, 10, '2026-2027', 1518.00, 'CR', 'STUDENT', 'S1804250155', 'RECV_ALLOC', N'receipt applied', 1001, '2026-10-10', 'Mukesh', 'API/CounterReceipt', 2, 'RECEIPT', 2001, 2001, 1, NULL, NULL, NULL, NULL, 2, '2026-10-10', NULL, NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1006, 18, 4, 'HEAD', 44, 10, '2026-2027', 353.00, 'CR', 'STUDENT', 'S1804250155', 'RECV_ALLOC', N'receipt applied', 1001, '2026-10-10', 'Mukesh', 'API/CounterReceipt', 2, 'RECEIPT', 2001, 2001, 2, NULL, NULL, NULL, NULL, 2, '2026-10-10', NULL, NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1007, 18, 4, 'HEAD', 51, 10, '2026-2027', 3129.00, 'CR', 'STUDENT', 'S1804250155', 'RECV_ALLOC', N'receipt applied', 1001, '2026-10-10', 'Mukesh', 'API/CounterReceipt', 2, 'RECEIPT', 2001, 2001, 3, NULL, NULL, NULL, NULL, 2, '2026-10-10', NULL, NULL);
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'RCV', 'CR', 5000.00, 13346.00, 8346.00, NULL, 2001, N'Receipt R-L1 allocated', 2, '2026-10-10', '2026-10-10');
    UPDATE dbo.FEE_Challan SET Status = 'PARTLY_PAID' WHERE ChallanId = 1001;
    MERGE dbo.FEE_StudentBalance AS t
    USING (SELECT 18 AS GroupCode, 4 AS BranchCode, '2026-2027' AS SessionFor, 'S1804250155' AS StudentNo) AS s
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.SessionFor = s.SessionFor AND t.StudentNo = s.StudentNo
    WHEN MATCHED THEN UPDATE SET ReceivableBalance = 8346.00, AdvanceBalance = 0.00, LastFinancialEventId = 2, UpdatedAtUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN INSERT (GroupCode, BranchCode, SessionFor, StudentNo, ReceivableBalance, AdvanceBalance, LastFinancialEventId)
         VALUES (s.GroupCode, s.BranchCode, s.SessionFor, s.StudentNo, 8346.00, 0.00, 2);

    /* ===== FE 3: Late fee CH-L2 (2026-10-20) ===== */
    INSERT dbo.FEE_FinancialEvent (FinancialEventId, GroupCode, BranchCode, SessionFor, EventType, SourceDocumentType, SourceDocumentId, StudentNo,
        TransDate, PostingDate, ReasonCode, Remarks, IdempotencyKey, MakerId, CheckerId, ApprovedAtUtc, EnteredVia)
    VALUES (3, 18, 4, '2026-2027', 'CHALLAN_CREATE', 'CHALLAN', 1002, 'S1804250155', '2026-10-20', '2026-10-20', N'LATE_PAYMENT', N'Late fee CH-L2',
        'SAMPLE-CH-L2', 'Mukesh', NULL, NULL, 'API/CounterReceipt');
    INSERT dbo.FEE_Challan (ChallanId, GroupCode, BranchCode, SessionFor, StudentNo, ClassCode, ChallanNo, ChallanType, ChallanDate, DueDate, Status,
        ReplacesChallanId, RelatedChallanId, CreatedFinancialEventId, CreatedBy)
    VALUES (1002, 18, 4, '2026-2027', 'S1804250155', 'Class7', 'FC/26-27/30180', 'LATE_FEE', '2026-10-20', '2026-10-20', 'OPEN',
        NULL, 1001, 3, 'Mukesh');
    INSERT dbo.FEE_ChallanLine (ChallanLineId, ChallanId, HeadId, MonthNoFor, SessionFor, DisplayOrder, OriginalAmount, CurrentAmount) VALUES (3005, 1002, 9001, 10, '2026-2027', 99, 200.00, 200.00);
    INSERT dbo.FEE_GLJournal (GLJournalId, JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status) VALUES (3, 'JV/26-27/000003', 18, 4, '2026-2027', '2026-10-20', 3, N'Demand CH-L2', 'DRAFT');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (8, 3, 1, '1200', 200.00, 0.00, 'S1804250155', NULL, NULL, N'Demand CH-L2');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (9, 3, 2, '4900', 0.00, 200.00, NULL, 9001, 10, N'Demand CH-L2');
    UPDATE dbo.FEE_GLJournal SET Status = 'POSTED', PostedAtUtc = '2026-10-20T10:05:00' WHERE GLJournalId = 3;
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1008, 18, 4, 'HEAD', 9001, 10, '2026-2027', 200.00, 'DR', 'STUDENT', 'S1804250155', 'DEMAND', N'Oct late fee', 1002, '2026-10-20', 'Mukesh', 'API/CounterReceipt', 3, 'CHALLAN', 1002, NULL, NULL, NULL, NULL, NULL, NULL, 3, '2026-10-20', NULL, N'LATE_PAYMENT');
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'RCV', 'DR', 200.00, 8346.00, 8546.00, 1002, NULL, N'Challan CH-L2 raised', 3, '2026-10-20', '2026-10-20');
    MERGE dbo.FEE_StudentBalance AS t
    USING (SELECT 18 AS GroupCode, 4 AS BranchCode, '2026-2027' AS SessionFor, 'S1804250155' AS StudentNo) AS s
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.SessionFor = s.SessionFor AND t.StudentNo = s.StudentNo
    WHEN MATCHED THEN UPDATE SET ReceivableBalance = 8546.00, AdvanceBalance = 0.00, LastFinancialEventId = 3, UpdatedAtUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN INSERT (GroupCode, BranchCode, SessionFor, StudentNo, ReceivableBalance, AdvanceBalance, LastFinancialEventId)
         VALUES (s.GroupCode, s.BranchCode, s.SessionFor, s.StudentNo, 8546.00, 0.00, 3);

    /* ===== FE 4: Receipt R-L2 (2026-10-20) ===== */
    INSERT dbo.FEE_FinancialEvent (FinancialEventId, GroupCode, BranchCode, SessionFor, EventType, SourceDocumentType, SourceDocumentId, StudentNo,
        TransDate, PostingDate, ReasonCode, Remarks, IdempotencyKey, MakerId, CheckerId, ApprovedAtUtc, EnteredVia)
    VALUES (4, 18, 4, '2026-2027', 'RECEIPT_CREATE', 'RECEIPT', 2002, 'S1804250155', '2026-10-20', '2026-10-20', NULL, N'Receipt R-L2',
        'SAMPLE-R-L2', 'Mukesh', NULL, NULL, 'API/CounterReceipt');
    INSERT dbo.FEE_Receipt (ReceiptId, GroupCode, BranchCode, SessionFor, ReceiptNo, Channel, StudentNo, PaymentMode, CashAccountCode, ReceiptDate,
        OriginalAmount, CurrentAmount, Status, RevisionNo, ClearanceStatus, FinancialEventId, CreatedBy)
    VALUES (2002, 18, 4, '2026-2027', 'RC/26-27/261501', 'COUNTER', 'S1804250155', 'CASH', '1101', '2026-10-20',
        8546.00, 8546.00, 'POSTED', 1, 'NA', 4, 'Mukesh');
    INSERT dbo.FEE_GLJournal (GLJournalId, JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status) VALUES (4, 'JV/26-27/000004', 18, 4, '2026-2027', '2026-10-20', 4, N'Receipt R-L2', 'DRAFT');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (10, 4, 1, '1101', 8546.00, 0.00, NULL, NULL, NULL, N'Receipt R-L2');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (11, 4, 2, '1200', 0.00, 8546.00, 'S1804250155', NULL, NULL, N'Receipt R-L2');
    UPDATE dbo.FEE_GLJournal SET Status = 'POSTED', PostedAtUtc = '2026-10-20T10:05:00' WHERE GLJournalId = 4;
    INSERT dbo.FEE_Allocation (AllocationId, GroupCode, BranchCode, StudentNo, FundingType, ReceiptId, SourceLotId, AdvanceAdjustmentId, ChallanId, ChallanLineId, HeadId, MonthNoFor, Amount, AllocationKind, FinancialEventId) VALUES (4, 18, 4, 'S1804250155', 'RECEIPT', 2002, NULL, NULL, 1002, 3005, 9001, 10, 200.00, 'ALLOC', 4);
    INSERT dbo.FEE_Allocation (AllocationId, GroupCode, BranchCode, StudentNo, FundingType, ReceiptId, SourceLotId, AdvanceAdjustmentId, ChallanId, ChallanLineId, HeadId, MonthNoFor, Amount, AllocationKind, FinancialEventId) VALUES (5, 18, 4, 'S1804250155', 'RECEIPT', 2002, NULL, NULL, 1001, 3003, 51, 10, 371.00, 'ALLOC', 4);
    INSERT dbo.FEE_Allocation (AllocationId, GroupCode, BranchCode, StudentNo, FundingType, ReceiptId, SourceLotId, AdvanceAdjustmentId, ChallanId, ChallanLineId, HeadId, MonthNoFor, Amount, AllocationKind, FinancialEventId) VALUES (6, 18, 4, 'S1804250155', 'RECEIPT', 2002, NULL, NULL, 1001, 3004, 42, 10, 7975.00, 'ALLOC', 4);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1009, 18, 4, 'HEAD', 9001, 10, '2026-2027', 200.00, 'CR', 'STUDENT', 'S1804250155', 'RECV_ALLOC', N'receipt applied', 1002, '2026-10-20', 'Mukesh', 'API/CounterReceipt', 4, 'RECEIPT', 2002, 2002, 4, NULL, NULL, NULL, NULL, 4, '2026-10-20', NULL, NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1010, 18, 4, 'HEAD', 51, 10, '2026-2027', 371.00, 'CR', 'STUDENT', 'S1804250155', 'RECV_ALLOC', N'receipt applied', 1001, '2026-10-20', 'Mukesh', 'API/CounterReceipt', 4, 'RECEIPT', 2002, 2002, 5, NULL, NULL, NULL, NULL, 4, '2026-10-20', NULL, NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1011, 18, 4, 'HEAD', 42, 10, '2026-2027', 7975.00, 'CR', 'STUDENT', 'S1804250155', 'RECV_ALLOC', N'receipt applied', 1001, '2026-10-20', 'Mukesh', 'API/CounterReceipt', 4, 'RECEIPT', 2002, 2002, 6, NULL, NULL, NULL, NULL, 4, '2026-10-20', NULL, NULL);
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'RCV', 'CR', 8546.00, 8546.00, 0.00, NULL, 2002, N'Receipt R-L2 allocated', 4, '2026-10-20', '2026-10-20');
    UPDATE dbo.FEE_Challan SET Status = 'PAID' WHERE ChallanId = 1001;
    UPDATE dbo.FEE_Challan SET Status = 'PAID' WHERE ChallanId = 1002;
    MERGE dbo.FEE_StudentBalance AS t
    USING (SELECT 18 AS GroupCode, 4 AS BranchCode, '2026-2027' AS SessionFor, 'S1804250155' AS StudentNo) AS s
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.SessionFor = s.SessionFor AND t.StudentNo = s.StudentNo
    WHEN MATCHED THEN UPDATE SET ReceivableBalance = 0.00, AdvanceBalance = 0.00, LastFinancialEventId = 4, UpdatedAtUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN INSERT (GroupCode, BranchCode, SessionFor, StudentNo, ReceivableBalance, AdvanceBalance, LastFinancialEventId)
         VALUES (s.GroupCode, s.BranchCode, s.SessionFor, s.StudentNo, 0.00, 0.00, 4);

    /* ===== FE 5: Cancel CH-L1 (2026-10-22) ===== */
    INSERT dbo.FEE_FinancialEvent (FinancialEventId, GroupCode, BranchCode, SessionFor, EventType, SourceDocumentType, SourceDocumentId, StudentNo,
        TransDate, PostingDate, ReasonCode, Remarks, IdempotencyKey, MakerId, CheckerId, ApprovedAtUtc, EnteredVia)
    VALUES (5, 18, 4, '2026-2027', 'CHALLAN_CANCEL', 'CHALLAN_CANCEL', 5001, 'S1804250155', '2026-10-22', '2026-10-22', N'WRONG_STRUCTURE', N'Cancel CH-L1',
        'SAMPLE-CAN-L1', 'Mukesh', N'Accounts.Officer', '2026-10-22T10:00:00', 'API/FeeMgt');
    INSERT dbo.FEE_ChallanCancellation (CancellationId, ChallanId, CancellationNo, ReasonCode, Remarks, MakerId, CheckerId, Status, ReleasedToAdvance, FinancialEventId)
    VALUES (5001, 1001, 'CAN-L1', 'WRONG_STRUCTURE', N'Bus fee charged to a non-transport student', 'Mukesh', 'Accounts.Officer', 'POSTED', 13346.00, 5);
    INSERT dbo.FEE_GLJournal (GLJournalId, JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status) VALUES (5, 'JV/26-27/000005', 18, 4, '2026-2027', '2026-10-22', 5, N'Cancel CH-L1', 'DRAFT');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (12, 5, 1, '1200', 13346.00, 0.00, 'S1804250155', NULL, NULL, N'Cancel CH-L1');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (13, 5, 2, '4143', 1518.00, 0.00, NULL, 43, 10, N'Cancel CH-L1');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (14, 5, 3, '4144', 353.00, 0.00, NULL, 44, 10, N'Cancel CH-L1');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (15, 5, 4, '4151', 3500.00, 0.00, NULL, 51, 10, N'Cancel CH-L1');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (16, 5, 5, '4142', 7975.00, 0.00, NULL, 42, 10, N'Cancel CH-L1');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (17, 5, 6, '2100', 0.00, 13346.00, 'S1804250155', NULL, NULL, N'Cancel CH-L1');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (18, 5, 7, '1200', 0.00, 13346.00, 'S1804250155', NULL, NULL, N'Cancel CH-L1');
    UPDATE dbo.FEE_GLJournal SET Status = 'POSTED', PostedAtUtc = '2026-10-22T10:05:00' WHERE GLJournalId = 5;
    INSERT dbo.FEE_AdvanceLot (LotId, GroupCode, BranchCode, SessionFor, StudentNo, SourceReceiptId, OriginType, ProvenanceChallanId, ProvenanceHeadId, ProvenanceMonthNo, OriginalAmount, RemainingAmount, CreatedFinancialEventId) VALUES (1, 18, 4, '2026-2027', 'S1804250155', 2001, 'RELEASE', 1001, 43, 10, 1518.00, 1518.00, 5);
    INSERT dbo.FEE_AdvanceLot (LotId, GroupCode, BranchCode, SessionFor, StudentNo, SourceReceiptId, OriginType, ProvenanceChallanId, ProvenanceHeadId, ProvenanceMonthNo, OriginalAmount, RemainingAmount, CreatedFinancialEventId) VALUES (2, 18, 4, '2026-2027', 'S1804250155', 2001, 'RELEASE', 1001, 44, 10, 353.00, 353.00, 5);
    INSERT dbo.FEE_AdvanceLot (LotId, GroupCode, BranchCode, SessionFor, StudentNo, SourceReceiptId, OriginType, ProvenanceChallanId, ProvenanceHeadId, ProvenanceMonthNo, OriginalAmount, RemainingAmount, CreatedFinancialEventId) VALUES (3, 18, 4, '2026-2027', 'S1804250155', 2002, 'RELEASE', 1001, 51, 10, 371.00, 371.00, 5);
    INSERT dbo.FEE_AdvanceLot (LotId, GroupCode, BranchCode, SessionFor, StudentNo, SourceReceiptId, OriginType, ProvenanceChallanId, ProvenanceHeadId, ProvenanceMonthNo, OriginalAmount, RemainingAmount, CreatedFinancialEventId) VALUES (4, 18, 4, '2026-2027', 'S1804250155', 2001, 'RELEASE', 1001, 51, 10, 3129.00, 3129.00, 5);
    INSERT dbo.FEE_AdvanceLot (LotId, GroupCode, BranchCode, SessionFor, StudentNo, SourceReceiptId, OriginType, ProvenanceChallanId, ProvenanceHeadId, ProvenanceMonthNo, OriginalAmount, RemainingAmount, CreatedFinancialEventId) VALUES (5, 18, 4, '2026-2027', 'S1804250155', 2002, 'RELEASE', 1001, 42, 10, 7975.00, 7975.00, 5);
    INSERT dbo.FEE_AllocationRelease (ReleaseId, AllocationId, Amount, ReleaseType, ToAdvanceLotId, FinancialEventId) VALUES (9001, 1, 1518.00, 'CANCELLATION', 1, 5);
    INSERT dbo.FEE_AllocationRelease (ReleaseId, AllocationId, Amount, ReleaseType, ToAdvanceLotId, FinancialEventId) VALUES (9002, 2, 353.00, 'CANCELLATION', 2, 5);
    INSERT dbo.FEE_AllocationRelease (ReleaseId, AllocationId, Amount, ReleaseType, ToAdvanceLotId, FinancialEventId) VALUES (9003, 5, 371.00, 'CANCELLATION', 3, 5);
    INSERT dbo.FEE_AllocationRelease (ReleaseId, AllocationId, Amount, ReleaseType, ToAdvanceLotId, FinancialEventId) VALUES (9004, 3, 3129.00, 'CANCELLATION', 4, 5);
    INSERT dbo.FEE_AllocationRelease (ReleaseId, AllocationId, Amount, ReleaseType, ToAdvanceLotId, FinancialEventId) VALUES (9005, 6, 7975.00, 'CANCELLATION', 5, 5);
    UPDATE dbo.FEE_ChallanLine SET CurrentAmount = 0.00 WHERE ChallanLineId = 3001;
    UPDATE dbo.FEE_ChallanLine SET CurrentAmount = 0.00 WHERE ChallanLineId = 3002;
    UPDATE dbo.FEE_ChallanLine SET CurrentAmount = 0.00 WHERE ChallanLineId = 3003;
    UPDATE dbo.FEE_ChallanLine SET CurrentAmount = 0.00 WHERE ChallanLineId = 3004;
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType, AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, ReleaseId, RefundId, FinancialEventId, TransDate, Narration) VALUES (1, 18, 4, '2026-2027', 'S1804250155', 1, 'CR', 1518.00, 'ADV_CR_RELEASE', 0.00, 1518.00, 2001, NULL, 9001, NULL, 5, '2026-10-22', N'H43/Oct/CH-L1 / REL-001 from AL-001');
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType, AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, ReleaseId, RefundId, FinancialEventId, TransDate, Narration) VALUES (2, 18, 4, '2026-2027', 'S1804250155', 2, 'CR', 353.00, 'ADV_CR_RELEASE', 1518.00, 1871.00, 2001, NULL, 9002, NULL, 5, '2026-10-22', N'H44/Oct/CH-L1 / REL-002 from AL-002');
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType, AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, ReleaseId, RefundId, FinancialEventId, TransDate, Narration) VALUES (3, 18, 4, '2026-2027', 'S1804250155', 3, 'CR', 371.00, 'ADV_CR_RELEASE', 1871.00, 2242.00, 2002, NULL, 9003, NULL, 5, '2026-10-22', N'H51 Bus/Oct/CH-L1 / REL-003 from AL-005');
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType, AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, ReleaseId, RefundId, FinancialEventId, TransDate, Narration) VALUES (4, 18, 4, '2026-2027', 'S1804250155', 4, 'CR', 3129.00, 'ADV_CR_RELEASE', 2242.00, 5371.00, 2001, NULL, 9004, NULL, 5, '2026-10-22', N'H51 Bus/Oct/CH-L1 / REL-004 from AL-003');
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType, AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, ReleaseId, RefundId, FinancialEventId, TransDate, Narration) VALUES (5, 18, 4, '2026-2027', 'S1804250155', 5, 'CR', 7975.00, 'ADV_CR_RELEASE', 5371.00, 13346.00, 2002, NULL, 9005, NULL, 5, '2026-10-22', N'H42/Oct/CH-L1 / REL-005 from AL-006');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1012, 18, 4, 'HEAD', 43, 10, '2026-2027', 1518.00, 'DR', 'STUDENT', 'S1804250155', 'ALLOC_REL', N'release AL-001', 1001, '2026-10-22', 'Mukesh', 'API/FeeMgt', 5, 'CHALLAN_CANCEL', 5001, 2001, 1, NULL, NULL, NULL, 1005, 5, '2026-10-22', N'Accounts.Officer', N'WRONG_STRUCTURE');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1013, 18, 4, 'ADV', 43, 10, '2026-2027', 1518.00, 'CR', 'STUDENT', 'S1804250155', 'ADV_CR_RELEASE', N'advance from REL-001', 1001, '2026-10-22', 'Mukesh', 'API/FeeMgt', 5, 'CHALLAN_CANCEL', 5001, 2001, 1, 1, NULL, NULL, NULL, 5, '2026-10-22', N'Accounts.Officer', N'WRONG_STRUCTURE');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1014, 18, 4, 'HEAD', 43, 10, '2026-2027', 1518.00, 'CR', 'STUDENT', 'S1804250155', 'DEMAND_REV', N'cancel CH-L1', 1001, '2026-10-22', 'Mukesh', 'API/FeeMgt', 5, 'CHALLAN_CANCEL', 5001, NULL, NULL, NULL, NULL, NULL, NULL, 5, '2026-10-22', N'Accounts.Officer', N'WRONG_STRUCTURE');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1015, 18, 4, 'HEAD', 44, 10, '2026-2027', 353.00, 'DR', 'STUDENT', 'S1804250155', 'ALLOC_REL', N'release AL-002', 1001, '2026-10-22', 'Mukesh', 'API/FeeMgt', 5, 'CHALLAN_CANCEL', 5001, 2001, 2, NULL, NULL, NULL, 1006, 5, '2026-10-22', N'Accounts.Officer', N'WRONG_STRUCTURE');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1016, 18, 4, 'ADV', 44, 10, '2026-2027', 353.00, 'CR', 'STUDENT', 'S1804250155', 'ADV_CR_RELEASE', N'advance from REL-002', 1001, '2026-10-22', 'Mukesh', 'API/FeeMgt', 5, 'CHALLAN_CANCEL', 5001, 2001, 2, 2, NULL, NULL, NULL, 5, '2026-10-22', N'Accounts.Officer', N'WRONG_STRUCTURE');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1017, 18, 4, 'HEAD', 44, 10, '2026-2027', 353.00, 'CR', 'STUDENT', 'S1804250155', 'DEMAND_REV', N'cancel CH-L1', 1001, '2026-10-22', 'Mukesh', 'API/FeeMgt', 5, 'CHALLAN_CANCEL', 5001, NULL, NULL, NULL, NULL, NULL, NULL, 5, '2026-10-22', N'Accounts.Officer', N'WRONG_STRUCTURE');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1018, 18, 4, 'HEAD', 51, 10, '2026-2027', 371.00, 'DR', 'STUDENT', 'S1804250155', 'ALLOC_REL', N'release AL-005', 1001, '2026-10-22', 'Mukesh', 'API/FeeMgt', 5, 'CHALLAN_CANCEL', 5001, 2002, 5, NULL, NULL, NULL, 1010, 5, '2026-10-22', N'Accounts.Officer', N'WRONG_STRUCTURE');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1019, 18, 4, 'ADV', 51, 10, '2026-2027', 371.00, 'CR', 'STUDENT', 'S1804250155', 'ADV_CR_RELEASE', N'advance from REL-003', 1001, '2026-10-22', 'Mukesh', 'API/FeeMgt', 5, 'CHALLAN_CANCEL', 5001, 2002, 5, 3, NULL, NULL, NULL, 5, '2026-10-22', N'Accounts.Officer', N'WRONG_STRUCTURE');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1020, 18, 4, 'HEAD', 51, 10, '2026-2027', 3129.00, 'DR', 'STUDENT', 'S1804250155', 'ALLOC_REL', N'release AL-003', 1001, '2026-10-22', 'Mukesh', 'API/FeeMgt', 5, 'CHALLAN_CANCEL', 5001, 2001, 3, NULL, NULL, NULL, 1007, 5, '2026-10-22', N'Accounts.Officer', N'WRONG_STRUCTURE');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1021, 18, 4, 'ADV', 51, 10, '2026-2027', 3129.00, 'CR', 'STUDENT', 'S1804250155', 'ADV_CR_RELEASE', N'advance from REL-004', 1001, '2026-10-22', 'Mukesh', 'API/FeeMgt', 5, 'CHALLAN_CANCEL', 5001, 2001, 3, 4, NULL, NULL, NULL, 5, '2026-10-22', N'Accounts.Officer', N'WRONG_STRUCTURE');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1022, 18, 4, 'HEAD', 51, 10, '2026-2027', 3500.00, 'CR', 'STUDENT', 'S1804250155', 'DEMAND_REV', N'cancel CH-L1', 1001, '2026-10-22', 'Mukesh', 'API/FeeMgt', 5, 'CHALLAN_CANCEL', 5001, NULL, NULL, NULL, NULL, NULL, NULL, 5, '2026-10-22', N'Accounts.Officer', N'WRONG_STRUCTURE');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1023, 18, 4, 'HEAD', 42, 10, '2026-2027', 7975.00, 'DR', 'STUDENT', 'S1804250155', 'ALLOC_REL', N'release AL-006', 1001, '2026-10-22', 'Mukesh', 'API/FeeMgt', 5, 'CHALLAN_CANCEL', 5001, 2002, 6, NULL, NULL, NULL, 1011, 5, '2026-10-22', N'Accounts.Officer', N'WRONG_STRUCTURE');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1024, 18, 4, 'ADV', 42, 10, '2026-2027', 7975.00, 'CR', 'STUDENT', 'S1804250155', 'ADV_CR_RELEASE', N'advance from REL-005', 1001, '2026-10-22', 'Mukesh', 'API/FeeMgt', 5, 'CHALLAN_CANCEL', 5001, 2002, 6, 5, NULL, NULL, NULL, 5, '2026-10-22', N'Accounts.Officer', N'WRONG_STRUCTURE');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1025, 18, 4, 'HEAD', 42, 10, '2026-2027', 7975.00, 'CR', 'STUDENT', 'S1804250155', 'DEMAND_REV', N'cancel CH-L1', 1001, '2026-10-22', 'Mukesh', 'API/FeeMgt', 5, 'CHALLAN_CANCEL', 5001, NULL, NULL, NULL, NULL, NULL, NULL, 5, '2026-10-22', N'Accounts.Officer', N'WRONG_STRUCTURE');
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'RCV', 'DR', 13346.00, 0.00, 13346.00, 1001, NULL, N'CH-L1: allocations released on cancellation', 5, '2026-10-22', '2026-10-22');
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'ADV', 'CR', 13346.00, 0.00, 13346.00, 1001, NULL, N'CH-L1: released amount credited to advance', 5, '2026-10-22', '2026-10-22');
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'RCV', 'CR', 13346.00, 13346.00, 0.00, 1001, NULL, N'CH-L1 cancelled: demand reversed', 5, '2026-10-22', '2026-10-22');
    UPDATE dbo.FEE_Challan SET Status = 'CANCELLED' WHERE ChallanId = 1001;
    MERGE dbo.FEE_StudentBalance AS t
    USING (SELECT 18 AS GroupCode, 4 AS BranchCode, '2026-2027' AS SessionFor, 'S1804250155' AS StudentNo) AS s
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.SessionFor = s.SessionFor AND t.StudentNo = s.StudentNo
    WHEN MATCHED THEN UPDATE SET ReceivableBalance = 0.00, AdvanceBalance = 13346.00, LastFinancialEventId = 5, UpdatedAtUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN INSERT (GroupCode, BranchCode, SessionFor, StudentNo, ReceivableBalance, AdvanceBalance, LastFinancialEventId)
         VALUES (s.GroupCode, s.BranchCode, s.SessionFor, s.StudentNo, 0.00, 13346.00, 5);

    /* ===== FE 6: Replacement CH-L3 (2026-10-22) ===== */
    INSERT dbo.FEE_FinancialEvent (FinancialEventId, GroupCode, BranchCode, SessionFor, EventType, SourceDocumentType, SourceDocumentId, StudentNo,
        TransDate, PostingDate, ReasonCode, Remarks, IdempotencyKey, MakerId, CheckerId, ApprovedAtUtc, EnteredVia)
    VALUES (6, 18, 4, '2026-2027', 'CHALLAN_CREATE', 'CHALLAN', 1003, 'S1804250155', '2026-10-22', '2026-10-22', NULL, N'Replacement CH-L3',
        'SAMPLE-CH-L3', 'Mukesh', NULL, NULL, 'API/FeeMgt');
    INSERT dbo.FEE_Challan (ChallanId, GroupCode, BranchCode, SessionFor, StudentNo, ClassCode, ChallanNo, ChallanType, ChallanDate, DueDate, Status,
        ReplacesChallanId, RelatedChallanId, CreatedFinancialEventId, CreatedBy)
    VALUES (1003, 18, 4, '2026-2027', 'S1804250155', 'Class7', 'FC/26-27/30181', 'REGULAR', '2026-10-22', '2026-10-30', 'OPEN',
        1001, NULL, 6, 'Mukesh');
    INSERT dbo.FEE_ChallanLine (ChallanLineId, ChallanId, HeadId, MonthNoFor, SessionFor, DisplayOrder, OriginalAmount, CurrentAmount) VALUES (3006, 1003, 43, 10, '2026-2027', 4, 1518.00, 1518.00);
    INSERT dbo.FEE_ChallanLine (ChallanLineId, ChallanId, HeadId, MonthNoFor, SessionFor, DisplayOrder, OriginalAmount, CurrentAmount) VALUES (3007, 1003, 44, 10, '2026-2027', 5, 353.00, 353.00);
    INSERT dbo.FEE_ChallanLine (ChallanLineId, ChallanId, HeadId, MonthNoFor, SessionFor, DisplayOrder, OriginalAmount, CurrentAmount) VALUES (3008, 1003, 42, 10, '2026-2027', 30, 7975.00, 7975.00);
    INSERT dbo.FEE_GLJournal (GLJournalId, JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status) VALUES (6, 'JV/26-27/000006', 18, 4, '2026-2027', '2026-10-22', 6, N'Demand CH-L3', 'DRAFT');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (19, 6, 1, '1200', 9846.00, 0.00, 'S1804250155', NULL, NULL, N'Demand CH-L3');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (20, 6, 2, '4143', 0.00, 1518.00, NULL, 43, 10, N'Demand CH-L3');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (21, 6, 3, '4144', 0.00, 353.00, NULL, 44, 10, N'Demand CH-L3');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (22, 6, 4, '4142', 0.00, 7975.00, NULL, 42, 10, N'Demand CH-L3');
    UPDATE dbo.FEE_GLJournal SET Status = 'POSTED', PostedAtUtc = '2026-10-22T10:05:00' WHERE GLJournalId = 6;
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1026, 18, 4, 'HEAD', 43, 10, '2026-2027', 1518.00, 'DR', 'STUDENT', 'S1804250155', 'DEMAND', N'Oct demand (replaces CH-L1)', 1003, '2026-10-22', 'Mukesh', 'API/FeeMgt', 6, 'CHALLAN', 1003, NULL, NULL, NULL, NULL, NULL, NULL, 6, '2026-10-22', NULL, NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1027, 18, 4, 'HEAD', 44, 10, '2026-2027', 353.00, 'DR', 'STUDENT', 'S1804250155', 'DEMAND', N'Oct demand (replaces CH-L1)', 1003, '2026-10-22', 'Mukesh', 'API/FeeMgt', 6, 'CHALLAN', 1003, NULL, NULL, NULL, NULL, NULL, NULL, 6, '2026-10-22', NULL, NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1028, 18, 4, 'HEAD', 42, 10, '2026-2027', 7975.00, 'DR', 'STUDENT', 'S1804250155', 'DEMAND', N'Oct demand (replaces CH-L1)', 1003, '2026-10-22', 'Mukesh', 'API/FeeMgt', 6, 'CHALLAN', 1003, NULL, NULL, NULL, NULL, NULL, NULL, 6, '2026-10-22', NULL, NULL);
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'RCV', 'DR', 9846.00, 0.00, 9846.00, 1003, NULL, N'Challan CH-L3 raised', 6, '2026-10-22', '2026-10-22');
    MERGE dbo.FEE_StudentBalance AS t
    USING (SELECT 18 AS GroupCode, 4 AS BranchCode, '2026-2027' AS SessionFor, 'S1804250155' AS StudentNo) AS s
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.SessionFor = s.SessionFor AND t.StudentNo = s.StudentNo
    WHEN MATCHED THEN UPDATE SET ReceivableBalance = 9846.00, AdvanceBalance = 13346.00, LastFinancialEventId = 6, UpdatedAtUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN INSERT (GroupCode, BranchCode, SessionFor, StudentNo, ReceivableBalance, AdvanceBalance, LastFinancialEventId)
         VALUES (s.GroupCode, s.BranchCode, s.SessionFor, s.StudentNo, 9846.00, 13346.00, 6);

    /* ===== FE 7: Advance adjustment AAD-L1 (2026-10-22) ===== */
    INSERT dbo.FEE_FinancialEvent (FinancialEventId, GroupCode, BranchCode, SessionFor, EventType, SourceDocumentType, SourceDocumentId, StudentNo,
        TransDate, PostingDate, ReasonCode, Remarks, IdempotencyKey, MakerId, CheckerId, ApprovedAtUtc, EnteredVia)
    VALUES (7, 18, 4, '2026-2027', 'ADVANCE_ADJUST', 'ADVANCE_ADJUSTMENT', 7001, 'S1804250155', '2026-10-22', '2026-10-22', NULL, N'Advance adjustment AAD-L1',
        'SAMPLE-AAD-L1', 'Mukesh', N'Accounts.Officer', '2026-10-22T10:00:00', 'API/FeeMgt');
    INSERT dbo.FEE_AdvanceAdjustment (AdjustmentId, GroupCode, BranchCode, SessionFor, StudentNo, AdjustmentNo, Amount, MakerId, CheckerId, Status, FinancialEventId)
    VALUES (7001, 18, 4, '2026-2027', 'S1804250155', 'AAD-L1', 9846.00, 'Mukesh', 'Accounts.Officer', 'POSTED', 7);
    INSERT dbo.FEE_GLJournal (GLJournalId, JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status) VALUES (7, 'JV/26-27/000007', 18, 4, '2026-2027', '2026-10-22', 7, N'AAD-L1', 'DRAFT');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (23, 7, 1, '2100', 9846.00, 0.00, 'S1804250155', NULL, NULL, N'AAD-L1');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (24, 7, 2, '1200', 0.00, 9846.00, 'S1804250155', NULL, NULL, N'AAD-L1');
    UPDATE dbo.FEE_GLJournal SET Status = 'POSTED', PostedAtUtc = '2026-10-22T10:05:00' WHERE GLJournalId = 7;
    INSERT dbo.FEE_Allocation (AllocationId, GroupCode, BranchCode, StudentNo, FundingType, ReceiptId, SourceLotId, AdvanceAdjustmentId, ChallanId, ChallanLineId, HeadId, MonthNoFor, Amount, AllocationKind, FinancialEventId) VALUES (7, 18, 4, 'S1804250155', 'ADVANCE', NULL, 1, 7001, 1003, 3006, 43, 10, 1518.00, 'ALLOC', 7);
    INSERT dbo.FEE_Allocation (AllocationId, GroupCode, BranchCode, StudentNo, FundingType, ReceiptId, SourceLotId, AdvanceAdjustmentId, ChallanId, ChallanLineId, HeadId, MonthNoFor, Amount, AllocationKind, FinancialEventId) VALUES (8, 18, 4, 'S1804250155', 'ADVANCE', NULL, 2, 7001, 1003, 3007, 44, 10, 353.00, 'ALLOC', 7);
    INSERT dbo.FEE_Allocation (AllocationId, GroupCode, BranchCode, StudentNo, FundingType, ReceiptId, SourceLotId, AdvanceAdjustmentId, ChallanId, ChallanLineId, HeadId, MonthNoFor, Amount, AllocationKind, FinancialEventId) VALUES (9, 18, 4, 'S1804250155', 'ADVANCE', NULL, 3, 7001, 1003, 3008, 42, 10, 371.00, 'ALLOC', 7);
    INSERT dbo.FEE_Allocation (AllocationId, GroupCode, BranchCode, StudentNo, FundingType, ReceiptId, SourceLotId, AdvanceAdjustmentId, ChallanId, ChallanLineId, HeadId, MonthNoFor, Amount, AllocationKind, FinancialEventId) VALUES (10, 18, 4, 'S1804250155', 'ADVANCE', NULL, 4, 7001, 1003, 3008, 42, 10, 3129.00, 'ALLOC', 7);
    INSERT dbo.FEE_Allocation (AllocationId, GroupCode, BranchCode, StudentNo, FundingType, ReceiptId, SourceLotId, AdvanceAdjustmentId, ChallanId, ChallanLineId, HeadId, MonthNoFor, Amount, AllocationKind, FinancialEventId) VALUES (11, 18, 4, 'S1804250155', 'ADVANCE', NULL, 5, 7001, 1003, 3008, 42, 10, 4475.00, 'ALLOC', 7);
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType, AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, ReleaseId, RefundId, FinancialEventId, TransDate, Narration) VALUES (6, 18, 4, '2026-2027', 'S1804250155', 1, 'DR', 1518.00, 'ADV_APPLY', 13346.00, 11828.00, 2001, 7, NULL, NULL, 7, '2026-10-22', N'apply to CH-L3 H43 Oct');
    UPDATE dbo.FEE_AdvanceLot SET RemainingAmount = RemainingAmount - 1518.00 WHERE LotId = 1;
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType, AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, ReleaseId, RefundId, FinancialEventId, TransDate, Narration) VALUES (7, 18, 4, '2026-2027', 'S1804250155', 2, 'DR', 353.00, 'ADV_APPLY', 11828.00, 11475.00, 2001, 8, NULL, NULL, 7, '2026-10-22', N'apply to CH-L3 H44 Oct');
    UPDATE dbo.FEE_AdvanceLot SET RemainingAmount = RemainingAmount - 353.00 WHERE LotId = 2;
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType, AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, ReleaseId, RefundId, FinancialEventId, TransDate, Narration) VALUES (8, 18, 4, '2026-2027', 'S1804250155', 3, 'DR', 371.00, 'ADV_APPLY', 11475.00, 11104.00, 2002, 9, NULL, NULL, 7, '2026-10-22', N'apply to CH-L3 H42 Oct');
    UPDATE dbo.FEE_AdvanceLot SET RemainingAmount = RemainingAmount - 371.00 WHERE LotId = 3;
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType, AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, ReleaseId, RefundId, FinancialEventId, TransDate, Narration) VALUES (9, 18, 4, '2026-2027', 'S1804250155', 4, 'DR', 3129.00, 'ADV_APPLY', 11104.00, 7975.00, 2001, 10, NULL, NULL, 7, '2026-10-22', N'apply to CH-L3 H42 Oct');
    UPDATE dbo.FEE_AdvanceLot SET RemainingAmount = RemainingAmount - 3129.00 WHERE LotId = 4;
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType, AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, ReleaseId, RefundId, FinancialEventId, TransDate, Narration) VALUES (10, 18, 4, '2026-2027', 'S1804250155', 5, 'DR', 4475.00, 'ADV_APPLY', 7975.00, 3500.00, 2002, 11, NULL, NULL, 7, '2026-10-22', N'apply to CH-L3 H42 Oct');
    UPDATE dbo.FEE_AdvanceLot SET RemainingAmount = RemainingAmount - 4475.00 WHERE LotId = 5;
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1029, 18, 4, 'HEAD', 43, 10, '2026-2027', 1518.00, 'CR', 'STUDENT', 'S1804250155', 'ADV_ALLOC', N'advance applied', 1003, '2026-10-22', 'Mukesh', 'API/FeeMgt', 7, 'ADVANCE_ADJUSTMENT', 7001, NULL, 7, 6, NULL, NULL, NULL, 7, '2026-10-22', N'Accounts.Officer', NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1030, 18, 4, 'ADV', 43, 10, '2026-2027', 1518.00, 'DR', 'STUDENT', 'S1804250155', 'ADV_APPLY', N'lot ADV-001 applied to CH-L3', 1003, '2026-10-22', 'Mukesh', 'API/FeeMgt', 7, 'ADVANCE_ADJUSTMENT', 7001, 2001, 7, 6, NULL, NULL, NULL, 7, '2026-10-22', N'Accounts.Officer', NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1031, 18, 4, 'HEAD', 44, 10, '2026-2027', 353.00, 'CR', 'STUDENT', 'S1804250155', 'ADV_ALLOC', N'advance applied', 1003, '2026-10-22', 'Mukesh', 'API/FeeMgt', 7, 'ADVANCE_ADJUSTMENT', 7001, NULL, 8, 7, NULL, NULL, NULL, 7, '2026-10-22', N'Accounts.Officer', NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1032, 18, 4, 'ADV', 44, 10, '2026-2027', 353.00, 'DR', 'STUDENT', 'S1804250155', 'ADV_APPLY', N'lot ADV-002 applied to CH-L3', 1003, '2026-10-22', 'Mukesh', 'API/FeeMgt', 7, 'ADVANCE_ADJUSTMENT', 7001, 2001, 8, 7, NULL, NULL, NULL, 7, '2026-10-22', N'Accounts.Officer', NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1033, 18, 4, 'HEAD', 42, 10, '2026-2027', 371.00, 'CR', 'STUDENT', 'S1804250155', 'ADV_ALLOC', N'advance applied', 1003, '2026-10-22', 'Mukesh', 'API/FeeMgt', 7, 'ADVANCE_ADJUSTMENT', 7001, NULL, 9, 8, NULL, NULL, NULL, 7, '2026-10-22', N'Accounts.Officer', NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1034, 18, 4, 'ADV', 42, 10, '2026-2027', 371.00, 'DR', 'STUDENT', 'S1804250155', 'ADV_APPLY', N'lot ADV-003 applied to CH-L3', 1003, '2026-10-22', 'Mukesh', 'API/FeeMgt', 7, 'ADVANCE_ADJUSTMENT', 7001, 2002, 9, 8, NULL, NULL, NULL, 7, '2026-10-22', N'Accounts.Officer', NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1035, 18, 4, 'HEAD', 42, 10, '2026-2027', 3129.00, 'CR', 'STUDENT', 'S1804250155', 'ADV_ALLOC', N'advance applied', 1003, '2026-10-22', 'Mukesh', 'API/FeeMgt', 7, 'ADVANCE_ADJUSTMENT', 7001, NULL, 10, 9, NULL, NULL, NULL, 7, '2026-10-22', N'Accounts.Officer', NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1036, 18, 4, 'ADV', 42, 10, '2026-2027', 3129.00, 'DR', 'STUDENT', 'S1804250155', 'ADV_APPLY', N'lot ADV-004 applied to CH-L3', 1003, '2026-10-22', 'Mukesh', 'API/FeeMgt', 7, 'ADVANCE_ADJUSTMENT', 7001, 2001, 10, 9, NULL, NULL, NULL, 7, '2026-10-22', N'Accounts.Officer', NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1037, 18, 4, 'HEAD', 42, 10, '2026-2027', 4475.00, 'CR', 'STUDENT', 'S1804250155', 'ADV_ALLOC', N'advance applied', 1003, '2026-10-22', 'Mukesh', 'API/FeeMgt', 7, 'ADVANCE_ADJUSTMENT', 7001, NULL, 11, 10, NULL, NULL, NULL, 7, '2026-10-22', N'Accounts.Officer', NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1038, 18, 4, 'ADV', 42, 10, '2026-2027', 4475.00, 'DR', 'STUDENT', 'S1804250155', 'ADV_APPLY', N'lot ADV-005 applied to CH-L3', 1003, '2026-10-22', 'Mukesh', 'API/FeeMgt', 7, 'ADVANCE_ADJUSTMENT', 7001, 2002, 11, 10, NULL, NULL, NULL, 7, '2026-10-22', N'Accounts.Officer', NULL);
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'ADV', 'DR', 9846.00, 13346.00, 3500.00, NULL, NULL, N'advance applied to CH-L3', 7, '2026-10-22', '2026-10-22');
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'RCV', 'CR', 9846.00, 9846.00, 0.00, NULL, NULL, N'CH-L3 settled from advance', 7, '2026-10-22', '2026-10-22');
    UPDATE dbo.FEE_Challan SET Status = 'PAID' WHERE ChallanId = 1003;
    MERGE dbo.FEE_StudentBalance AS t
    USING (SELECT 18 AS GroupCode, 4 AS BranchCode, '2026-2027' AS SessionFor, 'S1804250155' AS StudentNo) AS s
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.SessionFor = s.SessionFor AND t.StudentNo = s.StudentNo
    WHEN MATCHED THEN UPDATE SET ReceivableBalance = 0.00, AdvanceBalance = 3500.00, LastFinancialEventId = 7, UpdatedAtUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN INSERT (GroupCode, BranchCode, SessionFor, StudentNo, ReceivableBalance, AdvanceBalance, LastFinancialEventId)
         VALUES (s.GroupCode, s.BranchCode, s.SessionFor, s.StudentNo, 0.00, 3500.00, 7);

    /* ===== FE 8: Amend CH-L3 (2026-10-25) ===== */
    INSERT dbo.FEE_FinancialEvent (FinancialEventId, GroupCode, BranchCode, SessionFor, EventType, SourceDocumentType, SourceDocumentId, StudentNo,
        TransDate, PostingDate, ReasonCode, Remarks, IdempotencyKey, MakerId, CheckerId, ApprovedAtUtc, EnteredVia)
    VALUES (8, 18, 4, '2026-2027', 'CHALLAN_AMEND', 'CHALLAN_AMENDMENT', 4001, 'S1804250155', '2026-10-25', '2026-10-25', N'RATE_CORRECTION', N'Amend CH-L3',
        'SAMPLE-AMD-L3', 'Mukesh', N'Accounts.Officer', '2026-10-25T10:00:00', 'API/FeeMgt');
    INSERT dbo.FEE_ChallanAmendment (AmendmentId, ChallanId, AmendmentNo, FromVersion, ToVersion, ReasonCode, Remarks, MakerId, CheckerId, Status, FinancialEventId)
    VALUES (4001, 1003, 'AMD-L3', 1, 2, 'RATE_CORRECTION', N'Skating added; H43 rate corrected', 'Mukesh', 'Accounts.Officer', 'POSTED', 8);
    INSERT dbo.FEE_GLJournal (GLJournalId, JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status) VALUES (8, 'JV/26-27/000008', 18, 4, '2026-2027', '2026-10-25', 8, N'Amend CH-L3', 'DRAFT');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (25, 8, 1, '1200', 800.00, 0.00, 'S1804250155', NULL, NULL, N'Amend CH-L3');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (26, 8, 2, '4143', 500.00, 0.00, NULL, 43, 10, N'Amend CH-L3');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (27, 8, 3, '2100', 0.00, 500.00, 'S1804250155', NULL, NULL, N'Amend CH-L3');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (28, 8, 4, '1200', 0.00, 500.00, 'S1804250155', NULL, NULL, N'Amend CH-L3');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (29, 8, 5, '42298', 0.00, 300.00, NULL, 2298, 10, N'Amend CH-L3');
    UPDATE dbo.FEE_GLJournal SET Status = 'POSTED', PostedAtUtc = '2026-10-25T10:05:00' WHERE GLJournalId = 8;
    INSERT dbo.FEE_AdvanceLot (LotId, GroupCode, BranchCode, SessionFor, StudentNo, SourceReceiptId, OriginType, ProvenanceChallanId, ProvenanceHeadId, ProvenanceMonthNo, OriginalAmount, RemainingAmount, CreatedFinancialEventId) VALUES (11, 18, 4, '2026-2027', 'S1804250155', 2001, 'APPLY_REVERSAL', 1003, 43, 10, 500.00, 500.00, 8);
    INSERT dbo.FEE_ChallanAmendmentLine (AmendmentLineId, AmendmentId, ChallanLineId, HeadId, MonthNoFor, OldAmount, NewAmount, ReleasedToAdvance) VALUES (4101, 4001, 3006, 43, 10, 1518.00, 1018.00, 500.00);
    INSERT dbo.FEE_ChallanLine (ChallanLineId, ChallanId, HeadId, MonthNoFor, SessionFor, DisplayOrder, OriginalAmount, CurrentAmount, CreatedByAmendmentId) VALUES (3009, 1003, 2298, 10, '2026-2027', 51, 0.00, 0.00, 4001);
    INSERT dbo.FEE_ChallanAmendmentLine (AmendmentLineId, AmendmentId, ChallanLineId, HeadId, MonthNoFor, OldAmount, NewAmount, ReleasedToAdvance) VALUES (4102, 4001, 3009, 2298, 10, 0.00, 300.00, 0.00);
    UPDATE dbo.FEE_ChallanLine SET CurrentAmount = 300.00 WHERE ChallanLineId = 3009;
    INSERT dbo.FEE_AllocationRelease (ReleaseId, AllocationId, Amount, ReleaseType, ToAdvanceLotId, FinancialEventId) VALUES (9006, 7, 500.00, 'AMENDMENT', 11, 8);
    UPDATE dbo.FEE_ChallanLine SET CurrentAmount = 1018.00 WHERE ChallanLineId = 3006;
    UPDATE dbo.FEE_Challan SET CurrentVersion = 2 WHERE ChallanId = 1003;
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType, AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, ReleaseId, RefundId, FinancialEventId, TransDate, Narration) VALUES (11, 18, 4, '2026-2027', 'S1804250155', 11, 'CR', 500.00, 'ADV_APPLY_REV', 3500.00, 4000.00, 2001, NULL, 9006, NULL, 8, '2026-10-25', N'H43/Oct/CH-L3 / REL-006 from AL-007');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1039, 18, 4, 'HEAD', 43, 10, '2026-2027', 500.00, 'DR', 'STUDENT', 'S1804250155', 'ADV_ALLOC_REV', N'release AL-007', 1003, '2026-10-25', 'Mukesh', 'API/FeeMgt', 8, 'CHALLAN_AMENDMENT', 4001, NULL, 7, NULL, 4001, NULL, 1029, 8, '2026-10-25', N'Accounts.Officer', N'RATE_CORRECTION');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1040, 18, 4, 'ADV', 43, 10, '2026-2027', 500.00, 'CR', 'STUDENT', 'S1804250155', 'ADV_APPLY_REV', N'advance from REL-006', 1003, '2026-10-25', 'Mukesh', 'API/FeeMgt', 8, 'CHALLAN_AMENDMENT', 4001, 2001, 7, 11, 4001, NULL, NULL, 8, '2026-10-25', N'Accounts.Officer', N'RATE_CORRECTION');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1041, 18, 4, 'HEAD', 43, 10, '2026-2027', 500.00, 'CR', 'STUDENT', 'S1804250155', 'DEMAND_REV', N'AMD-L3: reduced', 1003, '2026-10-25', 'Mukesh', 'API/FeeMgt', 8, 'CHALLAN_AMENDMENT', 4001, NULL, NULL, NULL, 4001, NULL, NULL, 8, '2026-10-25', N'Accounts.Officer', N'RATE_CORRECTION');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1042, 18, 4, 'HEAD', 2298, 10, '2026-2027', 300.00, 'DR', 'STUDENT', 'S1804250155', 'DEMAND_ADD', N'AMD-L3: added', 1003, '2026-10-25', 'Mukesh', 'API/FeeMgt', 8, 'CHALLAN_AMENDMENT', 4001, NULL, NULL, NULL, 4001, NULL, NULL, 8, '2026-10-25', N'Accounts.Officer', N'RATE_CORRECTION');
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'RCV', 'DR', 500.00, 0.00, 500.00, 1003, NULL, N'CH-L3: allocation released (H43 Oct)', 8, '2026-10-25', '2026-10-25');
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'ADV', 'CR', 500.00, 3500.00, 4000.00, 1003, NULL, N'advance credited from release', 8, '2026-10-25', '2026-10-25');
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'RCV', 'CR', 500.00, 500.00, 0.00, 1003, NULL, N'CH-L3: H43 Oct demand reversed', 8, '2026-10-25', '2026-10-25');
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'RCV', 'DR', 300.00, 0.00, 300.00, 1003, NULL, N'CH-L3 v2: +H2298 Skating Oct', 8, '2026-10-25', '2026-10-25');
    UPDATE dbo.FEE_Challan SET Status = 'PARTLY_PAID' WHERE ChallanId = 1003;
    MERGE dbo.FEE_StudentBalance AS t
    USING (SELECT 18 AS GroupCode, 4 AS BranchCode, '2026-2027' AS SessionFor, 'S1804250155' AS StudentNo) AS s
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.SessionFor = s.SessionFor AND t.StudentNo = s.StudentNo
    WHEN MATCHED THEN UPDATE SET ReceivableBalance = 300.00, AdvanceBalance = 4000.00, LastFinancialEventId = 8, UpdatedAtUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN INSERT (GroupCode, BranchCode, SessionFor, StudentNo, ReceivableBalance, AdvanceBalance, LastFinancialEventId)
         VALUES (s.GroupCode, s.BranchCode, s.SessionFor, s.StudentNo, 300.00, 4000.00, 8);

    /* ===== FE 9: R-L2 mode Cash->UPI (2026-10-26) ===== */
    INSERT dbo.FEE_FinancialEvent (FinancialEventId, GroupCode, BranchCode, SessionFor, EventType, SourceDocumentType, SourceDocumentId, StudentNo,
        TransDate, PostingDate, ReasonCode, Remarks, IdempotencyKey, MakerId, CheckerId, ApprovedAtUtc, EnteredVia)
    VALUES (9, 18, 4, '2026-2027', 'RECEIPT_REVISION', 'RECEIPT_REVISION', 6001, 'S1804250155', '2026-10-26', '2026-10-26', N'MODE_MISKEYED', N'R-L2 mode Cash->UPI',
        'SAMPLE-R-L2/rev2', 'Mukesh', N'Accounts.Officer', '2026-10-26T10:00:00', 'API/FeeMgt');
    INSERT dbo.FEE_ReceiptRevision (RevisionId, ReceiptId, RevisionNo, RevisionType, FieldName, OldValue, NewValue, AmountDelta, EvidenceRef, ReasonCode, MakerId, CheckerId, Status, FinancialEventId)
    VALUES (6001, 2002, 2, 'MODE', 'PaymentMode', N'CASH', N'UPI', 0.00, N'PAYTM statement 2026-10-20', 'MODE_MISKEYED', 'Mukesh', 'Accounts.Officer', 'POSTED', 9);
    INSERT dbo.FEE_GLJournal (GLJournalId, JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status) VALUES (9, 'JV/26-27/000009', 18, 4, '2026-2027', '2026-10-26', 9, N'R-L2 mode Cash->UPI', 'DRAFT');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (30, 9, 1, '1120', 8546.00, 0.00, NULL, NULL, NULL, N'R-L2 mode Cash->UPI');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (31, 9, 2, '1101', 0.00, 8546.00, NULL, NULL, NULL, N'R-L2 mode Cash->UPI');
    UPDATE dbo.FEE_GLJournal SET Status = 'POSTED', PostedAtUtc = '2026-10-26T10:05:00' WHERE GLJournalId = 9;
    UPDATE dbo.FEE_Receipt SET PaymentMode = 'UPI', CashAccountCode = '1120', CurrentAmount = 8546.00, RevisionNo = 2 WHERE ReceiptId = 2002;
    MERGE dbo.FEE_StudentBalance AS t
    USING (SELECT 18 AS GroupCode, 4 AS BranchCode, '2026-2027' AS SessionFor, 'S1804250155' AS StudentNo) AS s
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.SessionFor = s.SessionFor AND t.StudentNo = s.StudentNo
    WHEN MATCHED THEN UPDATE SET ReceivableBalance = 300.00, AdvanceBalance = 4000.00, LastFinancialEventId = 9, UpdatedAtUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN INSERT (GroupCode, BranchCode, SessionFor, StudentNo, ReceivableBalance, AdvanceBalance, LastFinancialEventId)
         VALUES (s.GroupCode, s.BranchCode, s.SessionFor, s.StudentNo, 300.00, 4000.00, 9);

    /* ===== FE 10: R-L2 amount +100 (2026-10-26) ===== */
    INSERT dbo.FEE_FinancialEvent (FinancialEventId, GroupCode, BranchCode, SessionFor, EventType, SourceDocumentType, SourceDocumentId, StudentNo,
        TransDate, PostingDate, ReasonCode, Remarks, IdempotencyKey, MakerId, CheckerId, ApprovedAtUtc, EnteredVia)
    VALUES (10, 18, 4, '2026-2027', 'RECEIPT_REVISION', 'RECEIPT_REVISION', 6002, 'S1804250155', '2026-10-26', '2026-10-26', N'AMOUNT_UNDER_KEYED', N'R-L2 amount +100',
        'SAMPLE-R-L2/rev3', 'Mukesh', N'Accounts.Officer', '2026-10-26T10:00:00', 'API/FeeMgt');
    INSERT dbo.FEE_ReceiptRevision (RevisionId, ReceiptId, RevisionNo, RevisionType, FieldName, OldValue, NewValue, AmountDelta, EvidenceRef, ReasonCode, MakerId, CheckerId, Status, FinancialEventId)
    VALUES (6002, 2002, 3, 'AMOUNT_UP', 'Amount', N'8546.00', N'8646.00', 100.00, N'PAYTM statement 2026-10-20', 'AMOUNT_UNDER_KEYED', 'Mukesh', 'Accounts.Officer', 'POSTED', 10);
    INSERT dbo.FEE_GLJournal (GLJournalId, JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status) VALUES (10, 'JV/26-27/000010', 18, 4, '2026-2027', '2026-10-26', 10, N'R-L2 rev3 upward correction', 'DRAFT');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (32, 10, 1, '1120', 100.00, 0.00, NULL, NULL, NULL, N'R-L2 rev3 upward correction');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (33, 10, 2, '2100', 0.00, 100.00, 'S1804250155', NULL, NULL, N'R-L2 rev3 upward correction');
    UPDATE dbo.FEE_GLJournal SET Status = 'POSTED', PostedAtUtc = '2026-10-26T10:05:00' WHERE GLJournalId = 10;
    INSERT dbo.FEE_AdvanceLot (LotId, GroupCode, BranchCode, SessionFor, StudentNo, SourceReceiptId, OriginType, ProvenanceChallanId, ProvenanceHeadId, ProvenanceMonthNo, OriginalAmount, RemainingAmount, CreatedFinancialEventId) VALUES (12, 18, 4, '2026-2027', 'S1804250155', 2002, 'RECEIPT_CORRECTION', NULL, NULL, NULL, 100.00, 100.00, 10);
    UPDATE dbo.FEE_Receipt SET PaymentMode = 'UPI', CashAccountCode = '1120', CurrentAmount = 8646.00, RevisionNo = 3 WHERE ReceiptId = 2002;
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType, AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, ReleaseId, RefundId, FinancialEventId, TransDate, Narration) VALUES (12, 18, 4, '2026-2027', 'S1804250155', 12, 'CR', 100.00, 'ADV_CR_RCPT_CORR', 4000.00, 4100.00, 2002, NULL, NULL, NULL, 10, '2026-10-26', N'R-L2 rev3 amount correction +100');
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1043, 18, 4, 'ADV', 0, 0, '2026-2027', 100.00, 'CR', 'STUDENT', 'S1804250155', 'ADV_CR_RCPT_CORR', N'receipt amount corrected upward', NULL, '2026-10-26', 'Mukesh', 'API/FeeMgt', 10, 'RECEIPT_REVISION', 6002, 2002, NULL, 12, NULL, 6002, NULL, 10, '2026-10-26', N'Accounts.Officer', N'AMOUNT_UNDER_KEYED');
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'ADV', 'CR', 100.00, 4000.00, 4100.00, NULL, 2002, N'R-L2 amount correction +100', 10, '2026-10-26', '2026-10-26');
    MERGE dbo.FEE_StudentBalance AS t
    USING (SELECT 18 AS GroupCode, 4 AS BranchCode, '2026-2027' AS SessionFor, 'S1804250155' AS StudentNo) AS s
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.SessionFor = s.SessionFor AND t.StudentNo = s.StudentNo
    WHEN MATCHED THEN UPDATE SET ReceivableBalance = 300.00, AdvanceBalance = 4100.00, LastFinancialEventId = 10, UpdatedAtUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN INSERT (GroupCode, BranchCode, SessionFor, StudentNo, ReceivableBalance, AdvanceBalance, LastFinancialEventId)
         VALUES (s.GroupCode, s.BranchCode, s.SessionFor, s.StudentNo, 300.00, 4100.00, 10);

    /* ===== FE 11: Advance adjustment AAD-L2 (2026-10-28) ===== */
    INSERT dbo.FEE_FinancialEvent (FinancialEventId, GroupCode, BranchCode, SessionFor, EventType, SourceDocumentType, SourceDocumentId, StudentNo,
        TransDate, PostingDate, ReasonCode, Remarks, IdempotencyKey, MakerId, CheckerId, ApprovedAtUtc, EnteredVia)
    VALUES (11, 18, 4, '2026-2027', 'ADVANCE_ADJUST', 'ADVANCE_ADJUSTMENT', 7002, 'S1804250155', '2026-10-28', '2026-10-28', NULL, N'Advance adjustment AAD-L2',
        'SAMPLE-AAD-L2', 'Mukesh', N'Accounts.Officer', '2026-10-28T10:00:00', 'API/FeeMgt');
    INSERT dbo.FEE_AdvanceAdjustment (AdjustmentId, GroupCode, BranchCode, SessionFor, StudentNo, AdjustmentNo, Amount, MakerId, CheckerId, Status, FinancialEventId)
    VALUES (7002, 18, 4, '2026-2027', 'S1804250155', 'AAD-L2', 300.00, 'Mukesh', 'Accounts.Officer', 'POSTED', 11);
    INSERT dbo.FEE_GLJournal (GLJournalId, JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status) VALUES (11, 'JV/26-27/000011', 18, 4, '2026-2027', '2026-10-28', 11, N'AAD-L2', 'DRAFT');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (34, 11, 1, '2100', 300.00, 0.00, 'S1804250155', NULL, NULL, N'AAD-L2');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (35, 11, 2, '1200', 0.00, 300.00, 'S1804250155', NULL, NULL, N'AAD-L2');
    UPDATE dbo.FEE_GLJournal SET Status = 'POSTED', PostedAtUtc = '2026-10-28T10:05:00' WHERE GLJournalId = 11;
    INSERT dbo.FEE_Allocation (AllocationId, GroupCode, BranchCode, StudentNo, FundingType, ReceiptId, SourceLotId, AdvanceAdjustmentId, ChallanId, ChallanLineId, HeadId, MonthNoFor, Amount, AllocationKind, FinancialEventId) VALUES (12, 18, 4, 'S1804250155', 'ADVANCE', NULL, 5, 7002, 1003, 3009, 2298, 10, 300.00, 'ALLOC', 11);
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType, AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, ReleaseId, RefundId, FinancialEventId, TransDate, Narration) VALUES (13, 18, 4, '2026-2027', 'S1804250155', 5, 'DR', 300.00, 'ADV_APPLY', 4100.00, 3800.00, 2002, 12, NULL, NULL, 11, '2026-10-28', N'apply to CH-L3 H2298 Skating Oct');
    UPDATE dbo.FEE_AdvanceLot SET RemainingAmount = RemainingAmount - 300.00 WHERE LotId = 5;
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1044, 18, 4, 'HEAD', 2298, 10, '2026-2027', 300.00, 'CR', 'STUDENT', 'S1804250155', 'ADV_ALLOC', N'advance applied', 1003, '2026-10-28', 'Mukesh', 'API/FeeMgt', 11, 'ADVANCE_ADJUSTMENT', 7002, NULL, 12, 13, NULL, NULL, NULL, 11, '2026-10-28', N'Accounts.Officer', NULL);
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1045, 18, 4, 'ADV', 2298, 10, '2026-2027', 300.00, 'DR', 'STUDENT', 'S1804250155', 'ADV_APPLY', N'lot ADV-005 applied to CH-L3', 1003, '2026-10-28', 'Mukesh', 'API/FeeMgt', 11, 'ADVANCE_ADJUSTMENT', 7002, 2002, 12, 13, NULL, NULL, NULL, 11, '2026-10-28', N'Accounts.Officer', NULL);
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'ADV', 'DR', 300.00, 4100.00, 3800.00, NULL, NULL, N'advance applied to CH-L3', 11, '2026-10-28', '2026-10-28');
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'RCV', 'CR', 300.00, 300.00, 0.00, NULL, NULL, N'CH-L3 settled from advance', 11, '2026-10-28', '2026-10-28');
    UPDATE dbo.FEE_Challan SET Status = 'PAID' WHERE ChallanId = 1003;
    MERGE dbo.FEE_StudentBalance AS t
    USING (SELECT 18 AS GroupCode, 4 AS BranchCode, '2026-2027' AS SessionFor, 'S1804250155' AS StudentNo) AS s
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.SessionFor = s.SessionFor AND t.StudentNo = s.StudentNo
    WHEN MATCHED THEN UPDATE SET ReceivableBalance = 0.00, AdvanceBalance = 3800.00, LastFinancialEventId = 11, UpdatedAtUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN INSERT (GroupCode, BranchCode, SessionFor, StudentNo, ReceivableBalance, AdvanceBalance, LastFinancialEventId)
         VALUES (s.GroupCode, s.BranchCode, s.SessionFor, s.StudentNo, 0.00, 3800.00, 11);

    /* ===== FE 12: Refund RF-L1 (2026-10-30) ===== */
    INSERT dbo.FEE_FinancialEvent (FinancialEventId, GroupCode, BranchCode, SessionFor, EventType, SourceDocumentType, SourceDocumentId, StudentNo,
        TransDate, PostingDate, ReasonCode, Remarks, IdempotencyKey, MakerId, CheckerId, ApprovedAtUtc, EnteredVia)
    VALUES (12, 18, 4, '2026-2027', 'REFUND', 'REFUND', 8001, 'S1804250155', '2026-10-30', '2026-10-30', N'PARENT_REQUEST', N'Refund RF-L1',
        'SAMPLE-RF-L1', 'Accounts.Officer', N'Principal', '2026-10-30T10:00:00', 'API/FeeMgt');
    INSERT dbo.FEE_Refund (RefundId, GroupCode, BranchCode, SessionFor, StudentNo, RequestNo, RefundNo, Amount, PaymentMode, PayoutAccountCode, BeneficiaryName,
        BeneficiaryAccountRef, PaymentRef, Status, ReasonCode, Remarks, RequestedBy, ApprovedBy, ApprovedAtUtc)
    VALUES (8001, 18, 4, '2026-2027', 'S1804250155', 'RFQ-L1', 'RF-L1', 3000.00, 'NEFT', '1110', N'Parent of S1804250155',
        N'XXXXXX4417 (masked)', NULL, 'APPROVED', 'PARENT_REQUEST', N'Excess advance returned at parent request', 'Parent.Portal', 'Principal', '2026-10-30T11:00:00');
    INSERT dbo.FEE_GLJournal (GLJournalId, JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status) VALUES (12, 'JV/26-27/000012', 18, 4, '2026-2027', '2026-10-30', 12, N'Refund RF-L1', 'DRAFT');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (36, 12, 1, '2100', 3000.00, 0.00, 'S1804250155', NULL, NULL, N'Refund RF-L1');
    INSERT dbo.FEE_GLJournalLine (GLJournalLineId, GLJournalId, LineNumber, AccountCode, Debit, Credit, StudentNo, HeadId, MonthNoFor, Narration) VALUES (37, 12, 2, '1110', 0.00, 3000.00, NULL, NULL, NULL, N'Refund RF-L1');
    UPDATE dbo.FEE_GLJournal SET Status = 'POSTED', PostedAtUtc = '2026-10-30T10:05:00' WHERE GLJournalId = 12;
    INSERT dbo.FEE_RefundLine (RefundId, LotId, Amount) VALUES (8001, 5, 3000.00);
    INSERT dbo.FEE_AdvanceLedger (AdvanceTxnId, GroupCode, BranchCode, SessionFor, StudentNo, LotId, CrDr, Amount, TransType, AvailableBefore, AvailableAfter, SourceReceiptId, AllocationId, ReleaseId, RefundId, FinancialEventId, TransDate, Narration) VALUES (14, 18, 4, '2026-2027', 'S1804250155', 5, 'DR', 3000.00, 'ADV_REFUND', 3800.00, 800.00, 2002, NULL, NULL, 8001, 12, '2026-10-30', N'RF-L1');
    UPDATE dbo.FEE_AdvanceLot SET RemainingAmount = RemainingAmount - 3000.00 WHERE LotId = 5;
    INSERT dbo.FEE_FeeHeadLedger (TransId, GroupCode, BranchCode, Bucket, HeadId, MonthNoFor, SessionFor, Amount, CrDr, RefType, RefId, TransType, Narration, ChallanId, TransDate, TransBy, EnteredVia, FinancialEventId, SourceDocumentType, SourceDocumentId, ReceiptId, AllocationId, AdvanceTxnId, AmendmentId, RevisionId, ReversalOfTransId, GLJournalId, PostingDate, ApprovedBy, ReasonCode) VALUES (1046, 18, 4, 'ADV', 0, 0, '2026-2027', 3000.00, 'DR', 'STUDENT', 'S1804250155', 'ADV_REFUND', N'refund RF-L1 from lot ADV-005', NULL, '2026-10-30', 'Accounts.Officer', 'API/FeeMgt', 12, 'REFUND', 8001, 2002, NULL, 14, NULL, NULL, NULL, 12, '2026-10-30', N'Principal', N'PARENT_REQUEST');
    INSERT dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, ChallanId, ReceiptId, Narration, FinancialEventId, TransDate, PostingDate) VALUES (18, 4, '2026-2027', 'S1804250155', 'ADV', 'DR', 3000.00, 3800.00, 800.00, NULL, NULL, N'Refund RF-L1 paid', 12, '2026-10-30', '2026-10-30');
    UPDATE dbo.FEE_Refund SET Status = 'PAID', PaymentRef = 'UTR SBIN2026103000123', PaidAtUtc = '2026-10-30T12:00:00', FinancialEventId = 12 WHERE RefundId = 8001;
    MERGE dbo.FEE_StudentBalance AS t
    USING (SELECT 18 AS GroupCode, 4 AS BranchCode, '2026-2027' AS SessionFor, 'S1804250155' AS StudentNo) AS s
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.SessionFor = s.SessionFor AND t.StudentNo = s.StudentNo
    WHEN MATCHED THEN UPDATE SET ReceivableBalance = 0.00, AdvanceBalance = 800.00, LastFinancialEventId = 12, UpdatedAtUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN INSERT (GroupCode, BranchCode, SessionFor, StudentNo, ReceivableBalance, AdvanceBalance, LastFinancialEventId)
         VALUES (s.GroupCode, s.BranchCode, s.SessionFor, s.StudentNo, 0.00, 800.00, 12);

    COMMIT TRANSACTION;
    PRINT 'Sample lifecycle loaded: 12 financial events.';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

/* Move every sequence past the sample ids so application postings never collide */
ALTER SEQUENCE dbo.SEQ_FEE_FinancialEvent RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_Challan RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_ChallanLine RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_ChallanAmendment RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_ChallanAmendmentLine RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_ChallanCancellation RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_Receipt RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_ReceiptRevision RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_AdvanceLot RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_AdvanceLedger RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_Allocation RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_AllocationRelease RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_AdvanceAdjustment RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_Refund RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_FeeHeadLedger RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_StudentLedger RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_GLJournal RESTART WITH 100000;
ALTER SEQUENCE dbo.SEQ_FEE_GLJournalLine RESTART WITH 100000;
GO
SET NOEXEC OFF;
GO
