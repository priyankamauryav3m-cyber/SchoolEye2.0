/*
    V3M_FIN_StudentReceiptMaster.RequestKey - Fee Phase 1
    One key per Submit on Fee Collection: a double click / retry returns the first receipt instead of a second one.
    Nullable, so old receipts and other receipt screens are not affected. Can be run again safely.
    Rollback: FeePhase1_Rollback.sql (the column stays, it holds data; see the note there)
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
IF COL_LENGTH('dbo.V3M_FIN_StudentReceiptMaster', 'RequestKey') IS NULL
    ALTER TABLE dbo.V3M_FIN_StudentReceiptMaster ADD RequestKey VARCHAR(50) NULL;
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.V3M_FIN_StudentReceiptMaster') AND name = 'UX_V3M_FIN_StudentReceiptMaster_RequestKey')
    CREATE UNIQUE NONCLUSTERED INDEX UX_V3M_FIN_StudentReceiptMaster_RequestKey
        ON dbo.V3M_FIN_StudentReceiptMaster (GroupCode, BranchCode, RequestKey)
        WHERE RequestKey IS NOT NULL;
GO
