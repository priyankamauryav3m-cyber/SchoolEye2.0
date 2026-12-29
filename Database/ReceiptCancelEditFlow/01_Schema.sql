/*
    Receipt Cancel / Edit flow - schema (run first)
      V3M_FIN_StudentReceiptEdit      one row per edit: the receipt as it was before (an edit now changes the same receipt)
      V3M_FIN_StudentReceiptEditLine  the fee head lines as they were before that edit
      dbo.ReceiptReversePickType      dues selected on the adjustment screen (DetInvoiceId, Amount)
    Additive only: no existing table, column or row is changed.
    Order   : 01 -> 02 -> 03 -> 04 -> 05 -> 07 -> 08, then deploy the API and the UI together.
    Rollback: ReceiptCancelEditFlow_Rollback.sql (these two tables stay, they hold history)
*/
SET NOCOUNT ON;
GO
IF OBJECT_ID('dbo.V3M_FIN_StudentReceiptEdit', 'U') IS NULL
    CREATE TABLE dbo.V3M_FIN_StudentReceiptEdit
    (
        EditId          BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_V3M_FIN_StudentReceiptEdit PRIMARY KEY,
        GroupCode       VARCHAR(10)   NOT NULL,
        BranchCode      VARCHAR(10)   NOT NULL,
        SessionId       BIGINT        NOT NULL,
        StudentId       BIGINT        NOT NULL,
        ReceiptId       BIGINT        NOT NULL,
        ReceiptNo       VARCHAR(50)   NOT NULL,
        OldReceiptDate  DATETIME      NULL,
        OldPreviousBalance DECIMAL(18,2) NULL,
        OldTotalAmount  DECIMAL(18,2) NULL,
        OldConcession   DECIMAL(18,2) NULL,
        OldLateFee      DECIMAL(18,2) NULL,
        OldPaidAmount   DECIMAL(18,2) NULL,
        OldBalance      DECIMAL(18,2) NULL,
        OldPaymentMode  VARCHAR(50)   NULL,
        OldChequeNo     VARCHAR(50)   NULL,
        OldChequeDate   DATE          NULL,
        OldChequeBank   VARCHAR(100)  NULL,
        OldRemark       VARCHAR(500)  NULL,
        NewReceiptDate  DATETIME      NULL,
        NewPaidAmount   DECIMAL(18,2) NULL,
        NewPaymentMode  VARCHAR(50)   NULL,
        DifferenceMode  TINYINT       NOT NULL,          -- 1 reduced amount kept as advance, 2 refunded
        EditReason      VARCHAR(250)  NULL,
        EditedBy        VARCHAR(50)   NOT NULL,
        EditedDate      DATETIME      NOT NULL CONSTRAINT DF_V3M_FIN_StudentReceiptEdit_EditedDate DEFAULT (GETDATE())
    );
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.V3M_FIN_StudentReceiptEdit') AND name = 'IX_V3M_FIN_StudentReceiptEdit_ReceiptId')
    CREATE INDEX IX_V3M_FIN_StudentReceiptEdit_ReceiptId ON dbo.V3M_FIN_StudentReceiptEdit (ReceiptId);
GO
IF OBJECT_ID('dbo.V3M_FIN_StudentReceiptEditLine', 'U') IS NULL
    CREATE TABLE dbo.V3M_FIN_StudentReceiptEditLine
    (
        EditLineId       BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_V3M_FIN_StudentReceiptEditLine PRIMARY KEY,
        EditId           BIGINT        NOT NULL CONSTRAINT FK_V3M_FIN_StudentReceiptEditLine_Edit REFERENCES dbo.V3M_FIN_StudentReceiptEdit (EditId),
        ReceiptDetailSid BIGINT        NOT NULL,         -- V3M_FIN_StudentReceiptDetail.Sid at that time
        InvoiceId        BIGINT        NULL,
        FeeHeadId        INT           NULL,
        MonthNo          INT           NULL,
        FeeHeadAmount    DECIMAL(18,2) NULL,
        FeeHeadConcession DECIMAL(18,2) NULL,
        PaidAmount       DECIMAL(18,2) NULL,
        CreatedBy        VARCHAR(50)   NULL,
        CreatedDate      DATETIME      NULL
    );
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.V3M_FIN_StudentReceiptEditLine') AND name = 'IX_V3M_FIN_StudentReceiptEditLine_EditId')
    CREATE INDEX IX_V3M_FIN_StudentReceiptEditLine_EditId ON dbo.V3M_FIN_StudentReceiptEditLine (EditId);
GO
IF TYPE_ID('dbo.ReceiptReversePickType') IS NULL
    CREATE TYPE dbo.ReceiptReversePickType AS TABLE
    (
        DetInvoiceId BIGINT        NOT NULL PRIMARY KEY,
        Amount       DECIMAL(18,2) NOT NULL
    );
GO
