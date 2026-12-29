/* =====================================================================
   07_FeeMgt_Reset_Transactions.sql
   DEV/TEST ONLY. Clears every transaction (challans, receipts, advance,
   refunds, allocations, approvals and all four ledgers), restarts the
   number sequences, and leaves a single student: Nilesh Chauhan.
   Masters are kept: TransType, SourceDocType, GLAccount, FeeHeadGLMap,
   PostingPeriod.
   ===================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
BEGIN TRANSACTION;

-- Ledger tables are append-only (immutable triggers) and linked by FKs.
DISABLE TRIGGER ALL ON dbo.FEE_FeeHeadLedger;
DISABLE TRIGGER ALL ON dbo.FEE_StudentLedger;
DISABLE TRIGGER ALL ON dbo.FEE_AdvanceLedger;
DISABLE TRIGGER ALL ON dbo.FEE_Allocation;
DISABLE TRIGGER ALL ON dbo.FEE_AllocationRelease;
DISABLE TRIGGER ALL ON dbo.FEE_ReceiptRevision;
DISABLE TRIGGER ALL ON dbo.FEE_GLJournalLine;
DISABLE TRIGGER ALL ON dbo.FEE_GLJournal;
DISABLE TRIGGER ALL ON dbo.FEE_Challan;
DISABLE TRIGGER ALL ON dbo.FEE_ChallanLine;
DISABLE TRIGGER ALL ON dbo.FEE_Receipt;

EXEC sp_MSforeachtable 'ALTER TABLE ? NOCHECK CONSTRAINT ALL';

DELETE FROM dbo.FEE_ApprovalRequest;
DELETE FROM dbo.FEE_GLJournalLine;
DELETE FROM dbo.FEE_GLJournal;
DELETE FROM dbo.FEE_FeeHeadLedger;
DELETE FROM dbo.FEE_StudentLedger;
DELETE FROM dbo.FEE_StudentBalance;
DELETE FROM dbo.FEE_AdvanceLedger;
DELETE FROM dbo.FEE_RefundLine;
DELETE FROM dbo.FEE_Refund;
DELETE FROM dbo.FEE_AllocationRelease;
DELETE FROM dbo.FEE_Allocation;
DELETE FROM dbo.FEE_AdvanceTransfer;
DELETE FROM dbo.FEE_AdvanceAdjustment;
DELETE FROM dbo.FEE_AdvanceLot;
DELETE FROM dbo.FEE_ReceiptRevision;
DELETE FROM dbo.FEE_Receipt;
DELETE FROM dbo.FEE_ChallanCancellation;
DELETE FROM dbo.FEE_ChallanAmendmentLine;
DELETE FROM dbo.FEE_ChallanAmendment;
DELETE FROM dbo.FEE_ChallanLine;
DELETE FROM dbo.FEE_Challan;
DELETE FROM dbo.FEE_FinancialEvent;

-- Students: keep only Nilesh Chauhan
DELETE FROM dbo.FEE_StudentDirectory;
INSERT INTO dbo.FEE_StudentDirectory
    (GroupCode, BranchCode, SessionFor, StudentNo, StudentName, ClassCode, Section, GuardianName, Mobile, UsesTransport, IsActive)
VALUES
    (18, 4, '2026-2027', 'S1804260001', 'Nilesh Chauhan', 'Class7', 'A', 'Guardian of Nilesh Chauhan', '9000000001', 0, 1);

EXEC sp_MSforeachtable 'ALTER TABLE ? WITH CHECK CHECK CONSTRAINT ALL';

ENABLE TRIGGER ALL ON dbo.FEE_FeeHeadLedger;
ENABLE TRIGGER ALL ON dbo.FEE_StudentLedger;
ENABLE TRIGGER ALL ON dbo.FEE_AdvanceLedger;
ENABLE TRIGGER ALL ON dbo.FEE_Allocation;
ENABLE TRIGGER ALL ON dbo.FEE_AllocationRelease;
ENABLE TRIGGER ALL ON dbo.FEE_ReceiptRevision;
ENABLE TRIGGER ALL ON dbo.FEE_GLJournalLine;
ENABLE TRIGGER ALL ON dbo.FEE_GLJournal;
ENABLE TRIGGER ALL ON dbo.FEE_Challan;
ENABLE TRIGGER ALL ON dbo.FEE_ChallanLine;
ENABLE TRIGGER ALL ON dbo.FEE_Receipt;

DBCC CHECKIDENT ('dbo.FEE_ApprovalRequest', RESEED, 0) WITH NO_INFOMSGS;

ALTER SEQUENCE dbo.SEQ_FEE_FinancialEvent       RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_Challan              RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_ChallanLine          RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_ChallanAmendment     RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_ChallanAmendmentLine RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_ChallanCancellation  RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_Receipt              RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_ReceiptRevision      RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_AdvanceLot           RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_AdvanceLedger        RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_Allocation           RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_AllocationRelease    RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_AdvanceAdjustment    RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_AdvanceTransfer      RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_Refund               RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_FeeHeadLedger        RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_StudentLedger        RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_GLJournal            RESTART WITH 1;
ALTER SEQUENCE dbo.SEQ_FEE_GLJournalLine        RESTART WITH 1;

COMMIT TRANSACTION;
PRINT 'Reset complete: all transactions cleared, one student (Nilesh Chauhan) kept.';
