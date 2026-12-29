/*
    Fee Phase 3 - schema
    V3M_FIN_AdvanceTransaction : one voucher per advance transfer / advance refund / adjustment reversal
        (payment reference, payee and "which adjustment was reversed" have no place in the ledger tables)
        RequestKey     : same key again (double click, approval retry) returns the first voucher
        SourceLedgerId : V3M_FIN_FeeHeadLedger.TransId of the reversed ADJ row, only once
    V3M_FIN_ApprovalRequest    : four more request types in the check constraint. No data is changed.

    Can be run again safely. Rollback: FeePhase3_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
IF OBJECT_ID('dbo.V3M_FIN_AdvanceTransaction', 'U') IS NULL
CREATE TABLE dbo.V3M_FIN_AdvanceTransaction
(
    AdvanceTransId BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_V3M_FIN_AdvanceTransaction PRIMARY KEY,
    GroupCode      VARCHAR(10)   NOT NULL,
    BranchCode     VARCHAR(10)   NOT NULL,
    SessionId      BIGINT        NOT NULL,
    TransType      VARCHAR(10)   NOT NULL CONSTRAINT CK_V3M_FIN_AdvanceTransaction_Type CHECK (TransType IN ('TRANSFER', 'REFUND', 'REVERSAL')),
    VoucherNo      AS (CASE TransType WHEN 'TRANSFER' THEN 'ATR' WHEN 'REFUND' THEN 'ARF' ELSE 'AAR' END
                       + CASE WHEN AdvanceTransId < 100000 THEN RIGHT('00000' + CAST(AdvanceTransId AS VARCHAR(19)), 5) ELSE CAST(AdvanceTransId AS VARCHAR(19)) END),
    StudentId      BIGINT        NOT NULL,
    ToStudentId    BIGINT        NULL,
    InvoiceId      BIGINT        NULL,
    SourceLedgerId BIGINT        NULL,
    Amount         DECIMAL(18,2) NOT NULL CONSTRAINT CK_V3M_FIN_AdvanceTransaction_Amount CHECK (Amount > 0),
    PaymentMode    VARCHAR(30)   NULL,
    PaymentRef     VARCHAR(100)  NULL,
    PayeeName      NVARCHAR(100) NULL,
    Reason         NVARCHAR(250) NOT NULL,
    RequestKey     VARCHAR(50)   NOT NULL,
    CreatedBy      VARCHAR(50)   NOT NULL,
    CreatedDate    DATETIME      NOT NULL CONSTRAINT DF_V3M_FIN_AdvanceTransaction_Created DEFAULT (GETDATE())
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.V3M_FIN_AdvanceTransaction') AND name = 'UX_V3M_FIN_AdvanceTransaction_Key')
    CREATE UNIQUE INDEX UX_V3M_FIN_AdvanceTransaction_Key ON dbo.V3M_FIN_AdvanceTransaction (GroupCode, BranchCode, RequestKey);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.V3M_FIN_AdvanceTransaction') AND name = 'UX_V3M_FIN_AdvanceTransaction_Source')
    CREATE UNIQUE INDEX UX_V3M_FIN_AdvanceTransaction_Source ON dbo.V3M_FIN_AdvanceTransaction (SourceLedgerId) WHERE SourceLedgerId IS NOT NULL;
GO
IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = 'CK_V3M_FIN_ApprovalRequest_Type' AND definition LIKE '%CHALLAN_REOPEN%')
BEGIN
    BEGIN TRANSACTION;
    ALTER TABLE dbo.V3M_FIN_ApprovalRequest DROP CONSTRAINT CK_V3M_FIN_ApprovalRequest_Type;
    ALTER TABLE dbo.V3M_FIN_ApprovalRequest ADD CONSTRAINT CK_V3M_FIN_ApprovalRequest_Type
        CHECK (RequestType IN ('CHALLAN_EDIT', 'CHALLAN_CANCEL', 'RECEIPT_EDIT', 'RECEIPT_CANCEL',
                               'CHALLAN_REOPEN', 'ADVANCE_TRANSFER', 'ADVANCE_REFUND', 'ADVANCE_REVERSAL'));
    COMMIT TRANSACTION;
END
GO
