/* =====================================================================
   SchoolEye 2.0 - FeeMgt receipt cancellation, receipt edit and challan reopening (schema part)
   Additive and safe to re-run. Widens CHECK constraints, adds the new source
   document types, lets a cancelled challan be reopened by a posted event only,
   and protects cancelled receipts in the guard trigger.
   Run this BEFORE 05 and 06: their procedures use the column and view added here.
   Run order:
     new database      : 01 -> 04 -> 08 -> 05 -> 06
     existing database : 08 -> 05 -> 06   (do NOT re-run 04; it re-adds demo students)
   ===================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

BEGIN TRY
    BEGIN TRANSACTION;

    ALTER TABLE dbo.FEE_FinancialEvent DROP CONSTRAINT IF EXISTS CK_FEE_FE_EventType;
    ALTER TABLE dbo.FEE_FinancialEvent WITH CHECK ADD CONSTRAINT CK_FEE_FE_EventType CHECK (EventType IN
        ('CHALLAN_CREATE','CHALLAN_AMEND','CHALLAN_CANCEL','CHALLAN_REOPEN','RECEIPT_CREATE','RECEIPT_REVISION','RECEIPT_EDIT','RECEIPT_CANCEL',
         'ADVANCE_ADJUST','ADVANCE_ADJUST_REVERSAL','ADVANCE_TRANSFER','REFUND','SETTLEMENT','CLEARANCE'));

    ALTER TABLE dbo.FEE_Receipt DROP CONSTRAINT IF EXISTS CK_FEE_RC_Status;
    ALTER TABLE dbo.FEE_Receipt WITH CHECK ADD CONSTRAINT CK_FEE_RC_Status CHECK (Status IN ('POSTED','DISHONOURED','CANCELLED'));
    ALTER TABLE dbo.FEE_Receipt DROP CONSTRAINT IF EXISTS CK_FEE_RC_CancelledZero;
    ALTER TABLE dbo.FEE_Receipt WITH CHECK ADD CONSTRAINT CK_FEE_RC_CancelledZero CHECK (Status <> 'CANCELLED' OR CurrentAmount = 0);

    ALTER TABLE dbo.FEE_ReceiptRevision DROP CONSTRAINT IF EXISTS CK_FEE_RR_Type;
    ALTER TABLE dbo.FEE_ReceiptRevision WITH CHECK ADD CONSTRAINT CK_FEE_RR_Type CHECK (RevisionType IN
        ('METADATA','MODE','DATE','PARTY','REALLOCATION','AMOUNT_UP','AMOUNT_DOWN','DISHONOUR','EDIT','CANCEL'));
    ALTER TABLE dbo.FEE_ReceiptRevision DROP CONSTRAINT IF EXISTS CK_FEE_RR_Delta;
    ALTER TABLE dbo.FEE_ReceiptRevision WITH CHECK ADD CONSTRAINT CK_FEE_RR_Delta CHECK (
        (RevisionType = 'AMOUNT_UP' AND AmountDelta > 0) OR
        (RevisionType IN ('AMOUNT_DOWN','DISHONOUR','CANCEL') AND AmountDelta < 0) OR
        (RevisionType = 'EDIT') OR      -- fee heads and/or amount, either direction
        (RevisionType NOT IN ('AMOUNT_UP','AMOUNT_DOWN','DISHONOUR','CANCEL','EDIT') AND AmountDelta = 0));
    ALTER TABLE dbo.FEE_ReceiptRevision DROP CONSTRAINT IF EXISTS CK_FEE_RR_Evidence;
    ALTER TABLE dbo.FEE_ReceiptRevision WITH CHECK ADD CONSTRAINT CK_FEE_RR_Evidence CHECK (
        EvidenceRef IS NOT NULL OR
        (RevisionType NOT IN ('AMOUNT_UP','AMOUNT_DOWN','DISHONOUR','CANCEL') AND NOT (RevisionType = 'EDIT' AND AmountDelta <> 0)));

    ALTER TABLE dbo.FEE_AllocationRelease DROP CONSTRAINT IF EXISTS CK_FEE_REL_Type;
    ALTER TABLE dbo.FEE_AllocationRelease WITH CHECK ADD CONSTRAINT CK_FEE_REL_Type CHECK (ReleaseType IN
        ('CANCELLATION','AMENDMENT','REALLOCATION','RECEIPT_CORRECTION','DISHONOUR','ADJUSTMENT_REVERSAL','RECEIPT_EDIT','RECEIPT_CANCEL'));

    ALTER TABLE dbo.FEE_ApprovalRequest DROP CONSTRAINT IF EXISTS CK_FEE_APR_Type;
    ALTER TABLE dbo.FEE_ApprovalRequest WITH CHECK ADD CONSTRAINT CK_FEE_APR_Type CHECK (RequestType IN
        ('CHALLAN_AMEND','CHALLAN_CANCEL','CHALLAN_REOPEN','RECEIPT_REVISION','RECEIPT_REALLOCATION','RECEIPT_EDIT','RECEIPT_CANCEL','ADVANCE_ADJUST',
         'ADVANCE_ADJUST_REVERSAL','ADVANCE_TRANSFER'));

    INSERT dbo.FEE_SourceDocTypeMaster (SourceDocumentType, Description)
    SELECT s.T, s.D
    FROM (VALUES ('CHALLAN_REOPEN', N'Cancelled challan reopened: demand restored'),
                 ('RECEIPT_EDIT', N'Edit of a receipt: fee heads added / removed / changed, amount up or down'),
                 ('RECEIPT_CANCEL', N'Receipt cancellation: full amount returned, dues reopened')) s (T, D)
    WHERE NOT EXISTS (SELECT 1 FROM dbo.FEE_SourceDocTypeMaster m WHERE m.SourceDocumentType = s.T);

    -- Reopening: the cancellation stays on record and points to the event that reopened the challan. NULL = still cancelled.
    IF COL_LENGTH('dbo.FEE_ChallanCancellation', 'ReopenedFinancialEventId') IS NULL
        ALTER TABLE dbo.FEE_ChallanCancellation ADD ReopenedFinancialEventId BIGINT NULL
            CONSTRAINT FK_FEE_CC_ReopenFE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId);
    -- a reopened challan can be cancelled again, so "one per challan" becomes "one that is not reopened per challan"
    ALTER TABLE dbo.FEE_ChallanCancellation DROP CONSTRAINT IF EXISTS UQ_FEE_CC_Challan;
    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UX_FEE_CC_ActiveChallan')
        EXEC (N'CREATE UNIQUE INDEX UX_FEE_CC_ActiveChallan ON dbo.FEE_ChallanCancellation (ChallanId) WHERE ReopenedFinancialEventId IS NULL');

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

-- Cancelled challans that can be reopened, with the demand the cancellation reversed.
-- DuplicateOf = an active challan of the same student that already demands one of the same heads and months (probably its replacement).
CREATE OR ALTER VIEW dbo.vw_FEE_ReopenableChallan AS
SELECT c.GroupCode, c.BranchCode, c.SessionFor, c.StudentNo, c.ChallanId, c.ChallanNo, cc.CancellationId, cc.CancellationNo,
       cc.FinancialEventId AS CancelFinancialEventId, d.Demand, dup.ChallanNo AS DuplicateOf
FROM dbo.FEE_Challan c
JOIN dbo.FEE_ChallanCancellation cc ON cc.ChallanId = c.ChallanId AND cc.Status = 'POSTED' AND cc.ReopenedFinancialEventId IS NULL
CROSS APPLY (SELECT SUM(f.Amount) AS Demand FROM dbo.FEE_FeeHeadLedger f
             WHERE f.FinancialEventId = cc.FinancialEventId AND f.ChallanId = c.ChallanId AND f.TransType = 'DEMAND_REV') d
OUTER APPLY (SELECT TOP (1) o.ChallanNo
             FROM dbo.FEE_FeeHeadLedger f
             JOIN dbo.FEE_ChallanLine ol ON ol.HeadId = f.HeadId AND ol.MonthNoFor = f.MonthNoFor AND ol.SessionFor = c.SessionFor AND ol.CurrentAmount > 0
             JOIN dbo.FEE_Challan o ON o.ChallanId = ol.ChallanId AND o.StudentNo = c.StudentNo AND o.GroupCode = c.GroupCode AND o.BranchCode = c.BranchCode
                                   AND o.Status <> 'CANCELLED' AND o.ChallanId <> c.ChallanId
             WHERE f.FinancialEventId = cc.FinancialEventId AND f.ChallanId = c.ChallanId AND f.TransType = 'DEMAND_REV'
             ORDER BY o.ChallanId DESC) dup
WHERE c.Status = 'CANCELLED' AND d.Demand > 0;
GO

-- Same rules as script 01, except: a cancelled challan may leave CANCELLED once a posted event has reopened its cancellation.
CREATE OR ALTER TRIGGER dbo.trg_FEE_Challan_Guard ON dbo.FEE_Challan AFTER UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND EXISTS (SELECT 1 FROM deleted)
        THROW 51020, 'Challans are never deleted. Cancel them instead.', 1;
    IF EXISTS (SELECT 1 FROM deleted d JOIN inserted i ON i.ChallanId = d.ChallanId WHERE d.Status = 'CANCELLED' AND i.Status <> 'CANCELLED'
                 AND (EXISTS (SELECT 1 FROM dbo.FEE_ChallanCancellation cc WHERE cc.ChallanId = d.ChallanId AND cc.ReopenedFinancialEventId IS NULL)
                   OR NOT EXISTS (SELECT 1 FROM dbo.FEE_ChallanCancellation cc WHERE cc.ChallanId = d.ChallanId)))
        THROW 51021, 'A cancelled challan can only be reopened by a posted reopening.', 1;
    IF EXISTS (
        SELECT 1 FROM inserted i
        WHERE i.Status = 'CANCELLED'
          AND EXISTS (SELECT 1 FROM dbo.FEE_Allocation a
                      WHERE a.ChallanId = i.ChallanId
                        AND a.Amount > ISNULL((SELECT SUM(r.Amount) FROM dbo.FEE_AllocationRelease r WHERE r.AllocationId = a.AllocationId), 0)))
        THROW 51022, 'Challan still has active allocations. Release them to advance before cancelling.', 1;
END;
GO

-- Same rules as script 01, plus: a cancelled receipt stays cancelled.
CREATE OR ALTER TRIGGER dbo.trg_FEE_Receipt_Guard ON dbo.FEE_Receipt AFTER UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND EXISTS (SELECT 1 FROM deleted)
        THROW 51030, 'Receipts are never deleted. Use a receipt revision or a refund.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.ReceiptId = i.ReceiptId
               WHERE i.OriginalAmount <> d.OriginalAmount OR i.ReceiptNo <> d.ReceiptNo OR i.GroupCode <> d.GroupCode OR i.BranchCode <> d.BranchCode)
        THROW 51031, 'ReceiptNo, OriginalAmount and branch of a receipt cannot change.', 1;
    IF EXISTS (SELECT 1 FROM inserted i
               WHERE i.CurrentAmount <> i.OriginalAmount + ISNULL((SELECT SUM(rr.AmountDelta) FROM dbo.FEE_ReceiptRevision rr
                                                                    WHERE rr.ReceiptId = i.ReceiptId AND rr.Status = 'POSTED'), 0))
        THROW 51032, 'Receipt CurrentAmount must equal OriginalAmount plus posted amount revisions.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.ReceiptId = i.ReceiptId
               WHERE i.RevisionNo <> d.RevisionNo
                 AND NOT EXISTS (SELECT 1 FROM dbo.FEE_ReceiptRevision rr WHERE rr.ReceiptId = i.ReceiptId AND rr.RevisionNo = i.RevisionNo AND rr.Status = 'POSTED'))
        THROW 51033, 'Receipt RevisionNo can only move to a posted revision.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.ReceiptId = i.ReceiptId WHERE d.Status = 'CANCELLED' AND i.Status <> 'CANCELLED')
        THROW 51034, 'A cancelled receipt cannot be reopened. Create a new receipt.', 1;
END;
GO
