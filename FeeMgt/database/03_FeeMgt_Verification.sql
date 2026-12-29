/* =====================================================================
   SchoolEye 2.0 - FeeMgt verification after loading the sample data
   Part A: reconciliation views (every check must return 'OK' / no rows)
   Part B: negative tests - each attempt must be refused; all rolled back
   Expected figures for student S1804250155 after the lifecycle:
     receivable 0.00 everywhere; advance 800.00 everywhere;
     collections 13,646.00; refunds 3,000.00; cash-type balance 10,646.00
   ===================================================================== */
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;   -- required for filtered indexes and indexed objects
GO

/* ---------------- Part A: reconciliation ---------------- */
PRINT '1. Student position across FHL, Student Ledger, Advance Ledger, lots, GL, challans, cache (expect OK, rcv 0, adv 800)';
SELECT * FROM dbo.vw_FEE_StudentPosition WHERE GroupCode = 18 AND BranchCode = 4;

PRINT '2. Unbalanced journals (expect no rows)';
SELECT * FROM dbo.vw_FEE_UnbalancedJournals;

PRINT '3. Per-event cross check (expect all OK)';
SELECT * FROM dbo.vw_FEE_EventCrossCheck ORDER BY FinancialEventId;

PRINT '4. Collections = refunds + cash-type balance (expect OK: 13646 - 3000 = 10646)';
SELECT * FROM dbo.vw_FEE_CollectionSummary;

PRINT '5. Receipt conservation (expect Difference = 0 for both receipts)';
SELECT * FROM dbo.vw_FEE_ReceiptConservation ORDER BY ReceiptId;

PRINT '6. Cancelled challans with an active allocation (expect no rows)';
SELECT c.ChallanId, c.ChallanNo, SUM(a.ActiveAmount) AS StillAllocated
FROM dbo.FEE_Challan c JOIN dbo.vw_FEE_AllocationActive a ON a.ChallanId = c.ChallanId
WHERE c.Status = 'CANCELLED' GROUP BY c.ChallanId, c.ChallanNo HAVING SUM(a.ActiveAmount) <> 0;

PRINT '7. Challan lines: demand, paid from receipts, paid from advance, outstanding';
SELECT ChallanNo, ChallanStatus, HeadId, MonthNoFor, Demand, PaidFromReceipts, PaidFromAdvance, Outstanding
FROM dbo.vw_FEE_ChallanLineOutstanding ORDER BY ChallanId, DisplayOrder;

PRINT '8. Advance lots with source receipt and provenance (remaining total 800)';
SELECT l.LotId, r.ReceiptNo AS SourceReceipt, l.OriginType, c.ChallanNo AS FromChallan, l.ProvenanceHeadId, l.ProvenanceMonthNo,
       l.OriginalAmount, l.RemainingAmount
FROM dbo.FEE_AdvanceLot l JOIN dbo.FEE_Receipt r ON r.ReceiptId = l.SourceReceiptId
LEFT JOIN dbo.FEE_Challan c ON c.ChallanId = l.ProvenanceChallanId ORDER BY l.LotId;

PRINT '9. Student statement';
SELECT StudentLedgerId, TransDate, EventType, SourceDocumentType, SubAccount, CrDr, Amount, BalanceBefore, BalanceAfter, Narration
FROM dbo.vw_FEE_StudentStatement WHERE StudentNo = 'S1804250155' ORDER BY StudentLedgerId;

PRINT '10. Legacy-shaped FeeHeadLedger for existing reports (signed Amount, DUE/RECV/ADJ/SB)';
SELECT TOP (20) * FROM dbo.vw_FEE_FeeHeadLedgerLegacy ORDER BY TransId;

PRINT '11. Full trace of one receipt: R-L2 (RC/26-27/261501)';
SELECT 'Revision' AS RowKind, CAST(rr.RevisionNo AS VARCHAR(10)) AS Ref, rr.RevisionType AS Kind, rr.AmountDelta AS Amount, rr.OldValue + N' -> ' + rr.NewValue AS Detail
FROM dbo.FEE_ReceiptRevision rr WHERE rr.ReceiptId = 2002
UNION ALL
SELECT 'Allocation', CAST(a.AllocationId AS VARCHAR(10)), a.FundingType, a.ActiveAmount, CONCAT('challan ', a.ChallanId, ' head ', a.HeadId, ' released ', a.ReleasedAmount)
FROM dbo.vw_FEE_AllocationActive a WHERE a.ReceiptId = 2002 OR a.LotSourceReceiptId = 2002
UNION ALL
SELECT 'Lot', CAST(l.LotId AS VARCHAR(10)), l.OriginType, l.RemainingAmount, CONCAT('original ', l.OriginalAmount)
FROM dbo.FEE_AdvanceLot l WHERE l.SourceReceiptId = 2002;
GO

/* ---------------- Part B: negative tests (all must be refused) ---------------- */
DECLARE @t TABLE (TestName VARCHAR(80), Expected VARCHAR(60), Result VARCHAR(400));
DECLARE @lot BIGINT = (SELECT TOP (1) LotId FROM dbo.FEE_AdvanceLot WHERE RemainingAmount > 0 ORDER BY LotId);

-- B1 ledger rows are append-only
BEGIN TRY
    BEGIN TRAN; UPDATE dbo.FEE_FeeHeadLedger SET Amount = Amount + 1 WHERE TransId = (SELECT MIN(TransId) FROM dbo.FEE_FeeHeadLedger);
    ROLLBACK; INSERT @t VALUES ('B1 update FeeHeadLedger', '51001', 'NOT REFUSED');
END TRY BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; INSERT @t VALUES ('B1 update FeeHeadLedger', '51001', CONCAT(ERROR_NUMBER(), ' ', ERROR_MESSAGE())); END CATCH;

-- B2 advance cannot go negative (apply/refund more than the lot holds)
BEGIN TRY
    BEGIN TRAN; UPDATE dbo.FEE_AdvanceLot SET RemainingAmount = RemainingAmount - 100000 WHERE LotId = @lot;
    ROLLBACK; INSERT @t VALUES ('B2 overdraw advance lot', '547 (CHECK)', 'NOT REFUSED');
END TRY BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; INSERT @t VALUES ('B2 overdraw advance lot', '547 (CHECK)', CONCAT(ERROR_NUMBER(), ' ', ERROR_MESSAGE())); END CATCH;

-- B3 cancelling a challan that still has allocations
BEGIN TRY
    BEGIN TRAN; UPDATE dbo.FEE_Challan SET Status = 'CANCELLED' WHERE ChallanId = 1003;
    ROLLBACK; INSERT @t VALUES ('B3 cancel paid challan without release', '51022', 'NOT REFUSED');
END TRY BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; INSERT @t VALUES ('B3 cancel paid challan without release', '51022', CONCAT(ERROR_NUMBER(), ' ', ERROR_MESSAGE())); END CATCH;

-- B4 receipts are never deleted
BEGIN TRY
    BEGIN TRAN; DELETE dbo.FEE_Receipt WHERE ReceiptId = 2001;
    ROLLBACK; INSERT @t VALUES ('B4 delete receipt', '547 or 51030', 'NOT REFUSED');
END TRY BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; INSERT @t VALUES ('B4 delete receipt', '547 or 51030', CONCAT(ERROR_NUMBER(), ' ', ERROR_MESSAGE())); END CATCH;

-- B5 receipt amount cannot change without a posted revision
BEGIN TRY
    BEGIN TRAN; UPDATE dbo.FEE_Receipt SET CurrentAmount = CurrentAmount + 500 WHERE ReceiptId = 2001;
    ROLLBACK; INSERT @t VALUES ('B5 edit receipt amount directly', '51032', 'NOT REFUSED');
END TRY BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; INSERT @t VALUES ('B5 edit receipt amount directly', '51032', CONCAT(ERROR_NUMBER(), ' ', ERROR_MESSAGE())); END CATCH;

-- B6 retry with the same idempotency key
BEGIN TRY
    BEGIN TRAN;
    INSERT dbo.FEE_FinancialEvent (GroupCode, BranchCode, SessionFor, EventType, SourceDocumentType, SourceDocumentId, StudentNo, TransDate, PostingDate, IdempotencyKey, MakerId, EnteredVia)
    VALUES (18, 4, '2026-2027', 'RECEIPT_CREATE', 'RECEIPT', 2001, 'S1804250155', '2026-10-10', '2026-10-10', 'SAMPLE-R-L1', 'Mukesh', 'API/CounterReceipt');
    ROLLBACK; INSERT @t VALUES ('B6 duplicate idempotency key', '2627 (UNIQUE)', 'NOT REFUSED');
END TRY BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; INSERT @t VALUES ('B6 duplicate idempotency key', '2627 (UNIQUE)', CONCAT(ERROR_NUMBER(), ' ', ERROR_MESSAGE())); END CATCH;

-- B7 unbalanced journal cannot be posted
BEGIN TRY
    BEGIN TRAN;
    DECLARE @j BIGINT = NEXT VALUE FOR dbo.SEQ_FEE_GLJournal;
    INSERT dbo.FEE_GLJournal (GLJournalId, JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status)
    VALUES (@j, 'JV/TEST/UNBAL', 18, 4, '2026-2027', '2026-10-31', 1, N'unbalanced test', 'DRAFT');
    INSERT dbo.FEE_GLJournalLine (GLJournalId, LineNumber, AccountCode, Debit, Credit) VALUES (@j, 1, '1101', 100, 0), (@j, 2, '1200', 0, 90);
    UPDATE dbo.FEE_GLJournal SET Status = 'POSTED' WHERE GLJournalId = @j;
    ROLLBACK; INSERT @t VALUES ('B7 post unbalanced journal', '51041', 'NOT REFUSED');
END TRY BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; INSERT @t VALUES ('B7 post unbalanced journal', '51041', CONCAT(ERROR_NUMBER(), ' ', ERROR_MESSAGE())); END CATCH;

-- B8 money can be released only once
BEGIN TRY
    BEGIN TRAN;
    INSERT dbo.FEE_AllocationRelease (AllocationId, Amount, ReleaseType, FinancialEventId)
    SELECT TOP (1) AllocationId, AllocatedAmount + 1, 'AMENDMENT', 1 FROM dbo.vw_FEE_AllocationActive WHERE ActiveAmount > 0 ORDER BY AllocationId;
    ROLLBACK; INSERT @t VALUES ('B8 release more than allocated', '51012', 'NOT REFUSED');
END TRY BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; INSERT @t VALUES ('B8 release more than allocated', '51012', CONCAT(ERROR_NUMBER(), ' ', ERROR_MESSAGE())); END CATCH;

-- B9 allocation beyond line demand (double application of the same rupee)
BEGIN TRY
    BEGIN TRAN;
    INSERT dbo.FEE_Allocation (GroupCode, BranchCode, StudentNo, FundingType, ReceiptId, ChallanId, ChallanLineId, HeadId, MonthNoFor, Amount, AllocationKind, FinancialEventId)
    SELECT TOP (1) 18, 4, 'S1804250155', 'RECEIPT', 2002, cl.ChallanId, cl.ChallanLineId, cl.HeadId, cl.MonthNoFor, 1, 'ALLOC', 4
    FROM dbo.FEE_ChallanLine cl JOIN dbo.FEE_Challan c ON c.ChallanId = cl.ChallanId WHERE c.Status = 'PAID' AND cl.CurrentAmount > 0;
    ROLLBACK; INSERT @t VALUES ('B9 allocate to an already paid line', '51010', 'NOT REFUSED');
END TRY BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; INSERT @t VALUES ('B9 allocate to an already paid line', '51010', CONCAT(ERROR_NUMBER(), ' ', ERROR_MESSAGE())); END CATCH;

-- B10 posting into a closed / undefined period
BEGIN TRY
    BEGIN TRAN;
    INSERT dbo.FEE_GLJournal (JournalNo, GroupCode, BranchCode, SessionFor, PostingDate, FinancialEventId, Memo, Status)
    VALUES ('JV/TEST/CLOSED', 18, 4, '2026-2027', '2026-09-15', 1, N'closed period test', 'DRAFT');
    ROLLBACK; INSERT @t VALUES ('B10 post into a period that is not open', '51043', 'NOT REFUSED');
END TRY BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; INSERT @t VALUES ('B10 post into a period that is not open', '51043', CONCAT(ERROR_NUMBER(), ' ', ERROR_MESSAGE())); END CATCH;

SELECT TestName, Expected, Result, CASE WHEN Result LIKE 'NOT REFUSED%' THEN 'FAIL' ELSE 'PASS' END AS Outcome FROM @t;
GO
