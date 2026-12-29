/*
    V3M_FIN_ApprovalRequest - Fee Phase 2 (maker-checker queue)
    One row per request: the change is saved as JSON and is posted only when another user approves it.

    Status : PENDING    waiting for the approver
             PROCESSING approved, the change is being saved (stays so only if the API stopped in between)
             APPROVED   refund only: approved, the cashier still has to send the OTP to the parent and cancel
             COMPLETED  change saved
             REJECTED   refused by the approver
             FAILED     approved, but the change could not be saved (see ResultMessage)

    Additive, can be run again safely. Rollback: FeePhase2_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
IF OBJECT_ID('dbo.V3M_FIN_ApprovalRequest', 'U') IS NULL
CREATE TABLE dbo.V3M_FIN_ApprovalRequest
(
    RequestId      BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_V3M_FIN_ApprovalRequest PRIMARY KEY,
    GroupCode      VARCHAR(10)    NOT NULL,
    BranchCode     VARCHAR(10)    NOT NULL,
    SessionId      BIGINT         NULL,
    StudentId      BIGINT         NULL,
    RequestType    VARCHAR(20)    NOT NULL CONSTRAINT CK_V3M_FIN_ApprovalRequest_Type
                       CHECK (RequestType IN ('CHALLAN_EDIT', 'CHALLAN_CANCEL', 'RECEIPT_EDIT', 'RECEIPT_CANCEL')),
    Operation      VARCHAR(20)    NOT NULL,
    DocumentId     BIGINT         NOT NULL,          -- InvoiceId / ReceiptId
    DocumentNo     VARCHAR(50)    NULL,
    Amount         DECIMAL(18,2)  NULL,              -- invoice net amount / receipt paid amount
    ReceivedAmount DECIMAL(18,2)  NULL,              -- received on the invoice when the request was made
    Summary        NVARCHAR(500)  NOT NULL,
    Reason         NVARCHAR(250)  NULL,
    PayloadJson    NVARCHAR(MAX)  NOT NULL CONSTRAINT CK_V3M_FIN_ApprovalRequest_Json CHECK (ISJSON(PayloadJson) = 1),
    Status         VARCHAR(12)    NOT NULL CONSTRAINT DF_V3M_FIN_ApprovalRequest_Status DEFAULT ('PENDING')
                       CONSTRAINT CK_V3M_FIN_ApprovalRequest_Status
                       CHECK (Status IN ('PENDING', 'PROCESSING', 'APPROVED', 'COMPLETED', 'REJECTED', 'FAILED')),
    MakerId        INT            NOT NULL,          -- MstUsers.UserSid
    MakerName      VARCHAR(50)    NULL,
    CreatedDate    DATETIME       NOT NULL CONSTRAINT DF_V3M_FIN_ApprovalRequest_Created DEFAULT (GETDATE()),
    CheckerId      INT            NULL,
    CheckerName    VARCHAR(50)    NULL,
    DecidedDate    DATETIME       NULL,
    CheckerRemarks NVARCHAR(250)  NULL,
    ResultMessage  NVARCHAR(500)  NULL,
    CompletedDate  DATETIME       NULL,
    CONSTRAINT CK_V3M_FIN_ApprovalRequest_MakerChecker CHECK (CheckerId IS NULL OR CheckerId <> MakerId)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.V3M_FIN_ApprovalRequest') AND name = 'IX_V3M_FIN_ApprovalRequest_Status')
    CREATE INDEX IX_V3M_FIN_ApprovalRequest_Status ON dbo.V3M_FIN_ApprovalRequest (GroupCode, BranchCode, Status, CreatedDate);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.V3M_FIN_ApprovalRequest') AND name = 'IX_V3M_FIN_ApprovalRequest_Document')
    CREATE INDEX IX_V3M_FIN_ApprovalRequest_Document ON dbo.V3M_FIN_ApprovalRequest (DocumentId, RequestType, Status);
GO
