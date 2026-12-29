/* =====================================================================
   SchoolEye 2.0 - FeeMgt four-ledger schema (SQL Server 2017+)
   Source design : "FeeMgt transaction matrix: four-ledger posting rules"
   Status        : DRAFT - built on the document's working assumptions
                   (Q-4, Q-7, Q-8, Q-10..Q-13). Re-check after sign-off.
   Conventions   : FEE_ prefix, IF NOT EXISTS guards, additive only.
                   Legacy tables (MstChallan, DetChallan, FeeHeadLedger,
                   Counter/Bank Receipt*) are NOT altered.
   ASSUMPTION    : Fee-head and student masters already exist elsewhere;
                   HeadId / StudentNo are stored as plain keys here.
   ASSUMPTION    : FEE_LedgerTransaction (earlier gap work) is superseded
                   by FEE_FeeHeadLedger; map or retire it before go-live.
   Run order     : 01 schema -> 02 sample data -> 03 verification
   ===================================================================== */
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;   -- required for filtered indexes and indexed objects
SET XACT_ABORT ON;
GO

/* ---------------------------------------------------------------------
   1. Sequences (one per table so ids can be pre-allocated in a posting)
   --------------------------------------------------------------------- */
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_FinancialEvent')   CREATE SEQUENCE dbo.SEQ_FEE_FinancialEvent   AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_Challan')          CREATE SEQUENCE dbo.SEQ_FEE_Challan          AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_ChallanLine')      CREATE SEQUENCE dbo.SEQ_FEE_ChallanLine      AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_ChallanAmendment') CREATE SEQUENCE dbo.SEQ_FEE_ChallanAmendment AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_ChallanAmendmentLine') CREATE SEQUENCE dbo.SEQ_FEE_ChallanAmendmentLine AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_ChallanCancellation') CREATE SEQUENCE dbo.SEQ_FEE_ChallanCancellation AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_Receipt')          CREATE SEQUENCE dbo.SEQ_FEE_Receipt          AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_ReceiptRevision')  CREATE SEQUENCE dbo.SEQ_FEE_ReceiptRevision  AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_AdvanceLot')       CREATE SEQUENCE dbo.SEQ_FEE_AdvanceLot       AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_AdvanceLedger')    CREATE SEQUENCE dbo.SEQ_FEE_AdvanceLedger    AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_Allocation')       CREATE SEQUENCE dbo.SEQ_FEE_Allocation       AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_AllocationRelease') CREATE SEQUENCE dbo.SEQ_FEE_AllocationRelease AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_AdvanceAdjustment') CREATE SEQUENCE dbo.SEQ_FEE_AdvanceAdjustment AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_AdvanceTransfer')  CREATE SEQUENCE dbo.SEQ_FEE_AdvanceTransfer  AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_Refund')           CREATE SEQUENCE dbo.SEQ_FEE_Refund           AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_FeeHeadLedger')    CREATE SEQUENCE dbo.SEQ_FEE_FeeHeadLedger    AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_StudentLedger')    CREATE SEQUENCE dbo.SEQ_FEE_StudentLedger    AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_GLJournal')        CREATE SEQUENCE dbo.SEQ_FEE_GLJournal        AS BIGINT START WITH 1 INCREMENT BY 1;
IF NOT EXISTS (SELECT 1 FROM sys.sequences WHERE name = 'SEQ_FEE_GLJournalLine')    CREATE SEQUENCE dbo.SEQ_FEE_GLJournalLine    AS BIGINT START WITH 1 INCREMENT BY 1;
GO

/* ---------------------------------------------------------------------
   2. Reference tables
   --------------------------------------------------------------------- */
IF OBJECT_ID('dbo.FEE_TransTypeMaster', 'U') IS NULL
CREATE TABLE dbo.FEE_TransTypeMaster (
    TransType        VARCHAR(30)   NOT NULL CONSTRAINT PK_FEE_TransTypeMaster PRIMARY KEY,
    Bucket           VARCHAR(4)    NOT NULL CONSTRAINT CK_FEE_TTM_Bucket CHECK (Bucket IN ('HEAD','ADV','BOTH')),
    DefaultCrDr      CHAR(2)       NOT NULL CONSTRAINT CK_FEE_TTM_CrDr   CHECK (DefaultCrDr IN ('DR','CR')),
    Description      NVARCHAR(200) NOT NULL,
    GLPattern        NVARCHAR(200) NULL,
    LegacyTransType  VARCHAR(10)   NULL,      -- DUE / RECV / ADJ / SB in the old FeeHeadLedger
    IsActive         BIT           NOT NULL CONSTRAINT DF_FEE_TTM_IsActive DEFAULT (1),
    CONSTRAINT UQ_FEE_TTM_TypeCrDr UNIQUE (TransType, DefaultCrDr)   -- target of the direction FK
);
GO

IF OBJECT_ID('dbo.FEE_SourceDocTypeMaster', 'U') IS NULL
CREATE TABLE dbo.FEE_SourceDocTypeMaster (
    SourceDocumentType VARCHAR(30)   NOT NULL CONSTRAINT PK_FEE_SourceDocTypeMaster PRIMARY KEY,
    Description        NVARCHAR(200) NOT NULL
);
GO

IF OBJECT_ID('dbo.FEE_GLAccount', 'U') IS NULL
CREATE TABLE dbo.FEE_GLAccount (
    AccountCode   VARCHAR(20)   NOT NULL CONSTRAINT PK_FEE_GLAccount PRIMARY KEY,
    AccountName   NVARCHAR(100) NOT NULL,
    AccountType   VARCHAR(10)   NOT NULL CONSTRAINT CK_FEE_GLA_Type CHECK (AccountType IN ('ASSET','LIABILITY','INCOME','EXPENSE')),
    AccountRole   VARCHAR(20)   NOT NULL CONSTRAINT CK_FEE_GLA_Role CHECK (AccountRole IN
                  ('CASH','BANK','PG_CLEARING','CHEQUE_CLEARING','RECEIVABLE','STUDENT_ADVANCE','FEE_INCOME','GATEWAY_CHARGES','REFUND_PAYABLE')),
    IsPlaceholder BIT           NOT NULL CONSTRAINT DF_FEE_GLA_IsPlaceholder DEFAULT (1)   -- Q-7: replace with the school's chart
);
GO

IF OBJECT_ID('dbo.FEE_FeeHeadGLMap', 'U') IS NULL
CREATE TABLE dbo.FEE_FeeHeadGLMap (
    GroupCode         INT          NOT NULL,
    BranchCode        INT          NOT NULL,
    HeadId            INT          NOT NULL,
    HeadName          NVARCHAR(100) NULL,
    IncomeAccountCode VARCHAR(20)  NOT NULL CONSTRAINT FK_FEE_FHGM_Account REFERENCES dbo.FEE_GLAccount (AccountCode),
    CONSTRAINT PK_FEE_FeeHeadGLMap PRIMARY KEY (GroupCode, BranchCode, HeadId)
);
GO

IF OBJECT_ID('dbo.FEE_PostingPeriod', 'U') IS NULL
CREATE TABLE dbo.FEE_PostingPeriod (
    GroupCode    INT         NOT NULL,
    BranchCode   INT         NOT NULL,
    PeriodStart  DATE        NOT NULL,
    PeriodEnd    DATE        NOT NULL,
    Status       VARCHAR(10) NOT NULL CONSTRAINT CK_FEE_PP_Status CHECK (Status IN ('OPEN','CLOSED')),
    ClosedBy     VARCHAR(50) NULL,
    ClosedAtUtc  DATETIME2(3) NULL,
    CONSTRAINT PK_FEE_PostingPeriod PRIMARY KEY (GroupCode, BranchCode, PeriodStart),
    CONSTRAINT CK_FEE_PP_Range CHECK (PeriodEnd >= PeriodStart)
);
GO

/* ---------------------------------------------------------------------
   3. Financial event: one row per business event; every ledger row
      of all four ledgers points to it (invariant 10, 11)
   --------------------------------------------------------------------- */
IF OBJECT_ID('dbo.FEE_FinancialEvent', 'U') IS NULL
CREATE TABLE dbo.FEE_FinancialEvent (
    FinancialEventId   BIGINT        NOT NULL CONSTRAINT PK_FEE_FinancialEvent PRIMARY KEY
                                     CONSTRAINT DF_FEE_FE_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_FinancialEvent),
    GroupCode          INT           NOT NULL,
    BranchCode         INT           NOT NULL,
    SessionFor         VARCHAR(9)    NOT NULL,          -- '2026-2027'
    EventType          VARCHAR(30)   NOT NULL CONSTRAINT CK_FEE_FE_EventType CHECK (EventType IN
                       ('CHALLAN_CREATE','CHALLAN_AMEND','CHALLAN_CANCEL','RECEIPT_CREATE','RECEIPT_REVISION',
                        'ADVANCE_ADJUST','ADVANCE_ADJUST_REVERSAL','ADVANCE_TRANSFER','REFUND','SETTLEMENT','CLEARANCE')),
    SourceDocumentType VARCHAR(30)   NOT NULL CONSTRAINT FK_FEE_FE_SDT REFERENCES dbo.FEE_SourceDocTypeMaster (SourceDocumentType),
    SourceDocumentId   BIGINT        NOT NULL,
    StudentNo          VARCHAR(20)   NULL,
    TransDate          DATE          NOT NULL,          -- business date
    PostingDate        DATE          NOT NULL,          -- accounting period date (may differ after closed-period override)
    ReasonCode         VARCHAR(40)   NULL,
    Remarks            NVARCHAR(500) NULL,
    IdempotencyKey     VARCHAR(120)  NOT NULL,
    CorrelationId      UNIQUEIDENTIFIER NULL,
    MakerId            VARCHAR(50)   NOT NULL,
    CheckerId          VARCHAR(50)   NULL,
    ApprovedAtUtc      DATETIME2(3)  NULL,
    EnteredVia         VARCHAR(100)  NOT NULL,          -- API endpoint / job / procedure
    CreatedAtUtc       DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_FE_Created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_FEE_FE_Idempotency UNIQUE (GroupCode, BranchCode, IdempotencyKey)
);
GO

/* ---------------------------------------------------------------------
   4. Documents: challan, amendment, cancellation
   --------------------------------------------------------------------- */
IF OBJECT_ID('dbo.FEE_Challan', 'U') IS NULL
CREATE TABLE dbo.FEE_Challan (
    ChallanId               BIGINT       NOT NULL CONSTRAINT PK_FEE_Challan PRIMARY KEY
                                         CONSTRAINT DF_FEE_CH_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_Challan),
    GroupCode               INT          NOT NULL,
    BranchCode              INT          NOT NULL,
    SessionFor              VARCHAR(9)   NOT NULL,
    StudentNo               VARCHAR(20)  NOT NULL,
    ClassCode               VARCHAR(20)  NULL,
    ChallanNo               VARCHAR(30)  NOT NULL,
    PeriodId                INT          NULL,
    ChallanType             VARCHAR(10)  NOT NULL CONSTRAINT CK_FEE_CH_Type CHECK (ChallanType IN ('REGULAR','LATE_FEE','MISC')),
    ChallanDate             DATE         NOT NULL,
    DueDate                 DATE         NOT NULL,
    Status                  VARCHAR(12)  NOT NULL CONSTRAINT CK_FEE_CH_Status CHECK (Status IN ('OPEN','PARTLY_PAID','PAID','CANCELLED')),
    CurrentVersion          INT          NOT NULL CONSTRAINT DF_FEE_CH_Version DEFAULT (1),
    ReplacesChallanId       BIGINT       NULL CONSTRAINT FK_FEE_CH_Replaces REFERENCES dbo.FEE_Challan (ChallanId),
    RelatedChallanId        BIGINT       NULL CONSTRAINT FK_FEE_CH_Related  REFERENCES dbo.FEE_Challan (ChallanId),  -- late fee -> original challan
    LegacyChallanId         BIGINT       NULL,     -- MstChallan.ChallanId when migrated
    CreatedFinancialEventId BIGINT       NOT NULL CONSTRAINT FK_FEE_CH_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    CreatedBy               VARCHAR(50)  NOT NULL,
    CreatedAtUtc            DATETIME2(3) NOT NULL CONSTRAINT DF_FEE_CH_Created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_FEE_CH_No UNIQUE (GroupCode, BranchCode, ChallanNo)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_FEE_CH_Student')
    CREATE INDEX IX_FEE_CH_Student ON dbo.FEE_Challan (GroupCode, BranchCode, SessionFor, StudentNo) INCLUDE (Status);
GO

IF OBJECT_ID('dbo.FEE_ChallanLine', 'U') IS NULL
CREATE TABLE dbo.FEE_ChallanLine (
    ChallanLineId         BIGINT        NOT NULL CONSTRAINT PK_FEE_ChallanLine PRIMARY KEY
                                        CONSTRAINT DF_FEE_CL_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_ChallanLine),
    ChallanId             BIGINT        NOT NULL CONSTRAINT FK_FEE_CL_Challan REFERENCES dbo.FEE_Challan (ChallanId),
    HeadId                INT           NOT NULL,
    MonthNoFor            TINYINT       NOT NULL CONSTRAINT CK_FEE_CL_Month CHECK (MonthNoFor BETWEEN 1 AND 12),
    SessionFor            VARCHAR(9)    NOT NULL,
    DisplayOrder          INT           NOT NULL,      -- default allocation order (Q-4)
    OriginalAmount        DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_CL_Orig CHECK (OriginalAmount >= 0),
    CurrentAmount         DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_CL_Curr CHECK (CurrentAmount >= 0),  -- cache; history in amendment lines
    CreatedByAmendmentId  BIGINT        NULL,
    CONSTRAINT UQ_FEE_CL_HeadMonth UNIQUE (ChallanId, HeadId, MonthNoFor, SessionFor)
);
GO

IF OBJECT_ID('dbo.FEE_ChallanAmendment', 'U') IS NULL
CREATE TABLE dbo.FEE_ChallanAmendment (
    AmendmentId       BIGINT        NOT NULL CONSTRAINT PK_FEE_ChallanAmendment PRIMARY KEY
                                    CONSTRAINT DF_FEE_CA_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_ChallanAmendment),
    ChallanId         BIGINT        NOT NULL CONSTRAINT FK_FEE_CA_Challan REFERENCES dbo.FEE_Challan (ChallanId),
    AmendmentNo       VARCHAR(30)   NOT NULL,
    FromVersion       INT           NOT NULL,
    ToVersion         INT           NOT NULL,
    ReasonCode        VARCHAR(40)   NOT NULL,
    Remarks           NVARCHAR(500) NULL,
    MakerId           VARCHAR(50)   NOT NULL,
    CheckerId         VARCHAR(50)   NULL,
    Status            VARCHAR(10)   NOT NULL CONSTRAINT CK_FEE_CA_Status CHECK (Status IN ('PENDING','POSTED','REJECTED')),
    FinancialEventId  BIGINT        NULL CONSTRAINT FK_FEE_CA_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    CreatedAtUtc      DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_CA_Created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_FEE_CA_Version CHECK (ToVersion = FromVersion + 1),
    CONSTRAINT CK_FEE_CA_MakerChecker CHECK (CheckerId IS NULL OR CheckerId <> MakerId)
);
GO

IF OBJECT_ID('dbo.FEE_ChallanAmendmentLine', 'U') IS NULL
CREATE TABLE dbo.FEE_ChallanAmendmentLine (
    AmendmentLineId   BIGINT        NOT NULL CONSTRAINT PK_FEE_ChallanAmendmentLine PRIMARY KEY
                                    CONSTRAINT DF_FEE_CAL_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_ChallanAmendmentLine),
    AmendmentId       BIGINT        NOT NULL CONSTRAINT FK_FEE_CAL_Amend REFERENCES dbo.FEE_ChallanAmendment (AmendmentId),
    ChallanLineId     BIGINT        NOT NULL CONSTRAINT FK_FEE_CAL_Line  REFERENCES dbo.FEE_ChallanLine (ChallanLineId),
    HeadId            INT           NOT NULL,
    MonthNoFor        TINYINT       NOT NULL,
    OldAmount         DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_CAL_Old CHECK (OldAmount >= 0),
    NewAmount         DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_CAL_New CHECK (NewAmount >= 0),
    DeltaAmount       AS (NewAmount - OldAmount) PERSISTED,
    ReleasedToAdvance DECIMAL(12,2) NOT NULL CONSTRAINT DF_FEE_CAL_Rel DEFAULT (0)
);
GO

IF OBJECT_ID('dbo.FEE_ChallanCancellation', 'U') IS NULL
CREATE TABLE dbo.FEE_ChallanCancellation (
    CancellationId    BIGINT        NOT NULL CONSTRAINT PK_FEE_ChallanCancellation PRIMARY KEY
                                    CONSTRAINT DF_FEE_CC_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_ChallanCancellation),
    ChallanId         BIGINT        NOT NULL CONSTRAINT FK_FEE_CC_Challan REFERENCES dbo.FEE_Challan (ChallanId),
    CancellationNo    VARCHAR(30)   NOT NULL,
    ReasonCode        VARCHAR(40)   NOT NULL,
    Remarks           NVARCHAR(500) NULL,
    MakerId           VARCHAR(50)   NOT NULL,
    CheckerId         VARCHAR(50)   NULL,
    Status            VARCHAR(10)   NOT NULL CONSTRAINT CK_FEE_CC_Status CHECK (Status IN ('PENDING','POSTED','REJECTED')),
    ReleasedToAdvance DECIMAL(12,2) NOT NULL CONSTRAINT DF_FEE_CC_Rel DEFAULT (0),
    FinancialEventId  BIGINT        NULL CONSTRAINT FK_FEE_CC_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    CreatedAtUtc      DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_CC_Created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_FEE_CC_Challan UNIQUE (ChallanId),
    CONSTRAINT CK_FEE_CC_MakerChecker CHECK (CheckerId IS NULL OR CheckerId <> MakerId)
);
GO

/* ---------------------------------------------------------------------
   5. Documents: receipt and its revisions
   --------------------------------------------------------------------- */
IF OBJECT_ID('dbo.FEE_Receipt', 'U') IS NULL
CREATE TABLE dbo.FEE_Receipt (
    ReceiptId         BIGINT        NOT NULL CONSTRAINT PK_FEE_Receipt PRIMARY KEY
                                    CONSTRAINT DF_FEE_RC_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_Receipt),
    GroupCode         INT           NOT NULL,
    BranchCode        INT           NOT NULL,
    SessionFor        VARCHAR(9)    NOT NULL,
    ReceiptNo         VARCHAR(30)   NOT NULL,
    Channel           VARCHAR(10)   NOT NULL CONSTRAINT CK_FEE_RC_Channel CHECK (Channel IN ('COUNTER','BANK','GATEWAY')),
    StudentNo         VARCHAR(20)   NOT NULL,          -- current party (changes only by PARTY revision)
    PaymentMode       VARCHAR(10)   NOT NULL CONSTRAINT CK_FEE_RC_Mode CHECK (PaymentMode IN ('CASH','UPI','GATEWAY','CHEQUE','NEFT','RTGS','IMPS','DD','CARD')),
    CashAccountCode   VARCHAR(20)   NOT NULL CONSTRAINT FK_FEE_RC_Account REFERENCES dbo.FEE_GLAccount (AccountCode),
    InstrumentRef     VARCHAR(100)  NULL,              -- cheque no / UTR / UPI ref
    BankTransId       VARCHAR(100)  NULL,              -- gateway transaction id (idempotency for callbacks)
    PaymentGateway    VARCHAR(30)   NULL,
    ReceiptDate       DATE          NOT NULL,
    OriginalAmount    DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_RC_Orig CHECK (OriginalAmount > 0),
    CurrentAmount     DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_RC_Curr CHECK (CurrentAmount >= 0),
    Status            VARCHAR(12)   NOT NULL CONSTRAINT CK_FEE_RC_Status CHECK (Status IN ('POSTED','DISHONOURED')),
    RevisionNo        INT           NOT NULL CONSTRAINT DF_FEE_RC_Rev DEFAULT (1),
    ClearanceStatus   VARCHAR(12)   NOT NULL CONSTRAINT CK_FEE_RC_Clear CHECK (ClearanceStatus IN ('NA','PENDING','CLEARED','DISHONOURED')),
    ClearanceDate     DATE          NULL,
    SettleDate        DATE          NULL,
    UTRNo             VARCHAR(60)   NULL,
    Remark            NVARCHAR(500) NULL,
    LegacyReceiptId   BIGINT        NULL,
    LegacySource      VARCHAR(8)    NULL CONSTRAINT CK_FEE_RC_LegacySrc CHECK (LegacySource IN ('COUNTER','BANK')),
    FinancialEventId  BIGINT        NOT NULL CONSTRAINT FK_FEE_RC_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    CreatedBy         VARCHAR(50)   NOT NULL,
    CreatedAtUtc      DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_RC_Created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_FEE_RC_No UNIQUE (GroupCode, BranchCode, ReceiptNo)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UX_FEE_RC_BankTransId')
    CREATE UNIQUE INDEX UX_FEE_RC_BankTransId ON dbo.FEE_Receipt (GroupCode, BranchCode, BankTransId) WHERE BankTransId IS NOT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_FEE_RC_Student')
    CREATE INDEX IX_FEE_RC_Student ON dbo.FEE_Receipt (GroupCode, BranchCode, SessionFor, StudentNo);
GO

IF OBJECT_ID('dbo.FEE_ReceiptRevision', 'U') IS NULL
CREATE TABLE dbo.FEE_ReceiptRevision (
    RevisionId        BIGINT        NOT NULL CONSTRAINT PK_FEE_ReceiptRevision PRIMARY KEY
                                    CONSTRAINT DF_FEE_RR_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_ReceiptRevision),
    ReceiptId         BIGINT        NOT NULL CONSTRAINT FK_FEE_RR_Receipt REFERENCES dbo.FEE_Receipt (ReceiptId),
    RevisionNo        INT           NOT NULL,
    RevisionType      VARCHAR(14)   NOT NULL CONSTRAINT CK_FEE_RR_Type CHECK (RevisionType IN
                      ('METADATA','MODE','DATE','PARTY','REALLOCATION','AMOUNT_UP','AMOUNT_DOWN','DISHONOUR')),
    FieldName         VARCHAR(50)   NOT NULL,
    OldValue          NVARCHAR(200) NULL,
    NewValue          NVARCHAR(200) NULL,
    AmountDelta       DECIMAL(12,2) NOT NULL CONSTRAINT DF_FEE_RR_Delta DEFAULT (0),
    EvidenceRef       NVARCHAR(200) NULL,
    ReasonCode        VARCHAR(40)   NOT NULL,
    Remarks           NVARCHAR(500) NULL,
    MakerId           VARCHAR(50)   NOT NULL,
    CheckerId         VARCHAR(50)   NULL,
    Status            VARCHAR(10)   NOT NULL CONSTRAINT CK_FEE_RR_Status CHECK (Status IN ('PENDING','POSTED','REJECTED')),
    FinancialEventId  BIGINT        NULL CONSTRAINT FK_FEE_RR_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),  -- NULL for metadata-only
    CreatedAtUtc      DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_RR_Created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_FEE_RR_No UNIQUE (ReceiptId, RevisionNo),
    CONSTRAINT CK_FEE_RR_Delta CHECK (
        (RevisionType IN ('AMOUNT_UP') AND AmountDelta > 0) OR
        (RevisionType IN ('AMOUNT_DOWN','DISHONOUR') AND AmountDelta < 0) OR
        (RevisionType NOT IN ('AMOUNT_UP','AMOUNT_DOWN','DISHONOUR') AND AmountDelta = 0)),
    CONSTRAINT CK_FEE_RR_Evidence CHECK (RevisionType NOT IN ('AMOUNT_UP','AMOUNT_DOWN','DISHONOUR') OR EvidenceRef IS NOT NULL),
    CONSTRAINT CK_FEE_RR_MakerChecker CHECK (CheckerId IS NULL OR CheckerId <> MakerId)
);
GO

/* ---------------------------------------------------------------------
   6. Advance: lots (one per credit) and the Advance Ledger
   --------------------------------------------------------------------- */
IF OBJECT_ID('dbo.FEE_AdvanceLot', 'U') IS NULL
CREATE TABLE dbo.FEE_AdvanceLot (
    LotId                   BIGINT        NOT NULL CONSTRAINT PK_FEE_AdvanceLot PRIMARY KEY
                                          CONSTRAINT DF_FEE_AL_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_AdvanceLot),
    GroupCode               INT           NOT NULL,
    BranchCode              INT           NOT NULL,
    SessionFor              VARCHAR(9)    NOT NULL,
    StudentNo               VARCHAR(20)   NOT NULL,
    SourceReceiptId         BIGINT        NOT NULL CONSTRAINT FK_FEE_LOT_Receipt REFERENCES dbo.FEE_Receipt (ReceiptId), -- advance only ever comes from real money
    OriginType              VARCHAR(20)   NOT NULL CONSTRAINT CK_FEE_LOT_Origin CHECK (OriginType IN
                            ('UNALLOCATED','EXCESS','RELEASE','APPLY_REVERSAL','RECEIPT_CORRECTION','TRANSFER_IN')),
    ProvenanceChallanId     BIGINT        NULL CONSTRAINT FK_FEE_LOT_Challan REFERENCES dbo.FEE_Challan (ChallanId),
    ProvenanceHeadId        INT           NULL,
    ProvenanceMonthNo       TINYINT       NULL,
    OriginalAmount          DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_LOT_Orig CHECK (OriginalAmount > 0),
    RemainingAmount         DECIMAL(12,2) NOT NULL,
    CreatedFinancialEventId BIGINT        NOT NULL CONSTRAINT FK_FEE_LOT_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    CreatedAtUtc            DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_LOT_Created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_FEE_LOT_Remaining CHECK (RemainingAmount >= 0 AND RemainingAmount <= OriginalAmount)   -- invariants 8, 9
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_FEE_LOT_Student')
    CREATE INDEX IX_FEE_LOT_Student ON dbo.FEE_AdvanceLot (GroupCode, BranchCode, SessionFor, StudentNo, LotId) INCLUDE (RemainingAmount);
GO

IF OBJECT_ID('dbo.FEE_AdvanceAdjustment', 'U') IS NULL
CREATE TABLE dbo.FEE_AdvanceAdjustment (
    AdjustmentId           BIGINT        NOT NULL CONSTRAINT PK_FEE_AdvanceAdjustment PRIMARY KEY
                                         CONSTRAINT DF_FEE_AA_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_AdvanceAdjustment),
    GroupCode              INT           NOT NULL,
    BranchCode             INT           NOT NULL,
    SessionFor             VARCHAR(9)    NOT NULL,
    StudentNo              VARCHAR(20)   NOT NULL,
    AdjustmentNo           VARCHAR(30)   NOT NULL,
    Amount                 DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_AA_Amt CHECK (Amount > 0),
    IsReversal             BIT           NOT NULL CONSTRAINT DF_FEE_AA_IsRev DEFAULT (0),
    ReversalOfAdjustmentId BIGINT        NULL CONSTRAINT FK_FEE_AA_Rev REFERENCES dbo.FEE_AdvanceAdjustment (AdjustmentId),
    ReasonCode             VARCHAR(40)   NULL,
    MakerId                VARCHAR(50)   NOT NULL,
    CheckerId              VARCHAR(50)   NULL,
    Status                 VARCHAR(10)   NOT NULL CONSTRAINT CK_FEE_AA_Status CHECK (Status IN ('PENDING','POSTED','REJECTED')),
    FinancialEventId       BIGINT        NULL CONSTRAINT FK_FEE_AA_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    CreatedAtUtc           DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_AA_Created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_FEE_AA_No UNIQUE (GroupCode, BranchCode, AdjustmentNo),
    CONSTRAINT CK_FEE_AA_MakerChecker CHECK (CheckerId IS NULL OR CheckerId <> MakerId)
);
GO

IF OBJECT_ID('dbo.FEE_AdvanceTransfer', 'U') IS NULL
CREATE TABLE dbo.FEE_AdvanceTransfer (
    TransferId        BIGINT        NOT NULL CONSTRAINT PK_FEE_AdvanceTransfer PRIMARY KEY
                                    CONSTRAINT DF_FEE_AT_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_AdvanceTransfer),
    TransferNo        VARCHAR(30)   NOT NULL,
    GroupCode         INT           NOT NULL,
    FromBranchCode    INT           NOT NULL,
    FromSessionFor    VARCHAR(9)    NOT NULL,
    FromStudentNo     VARCHAR(20)   NOT NULL,
    ToBranchCode      INT           NOT NULL,
    ToSessionFor      VARCHAR(9)    NOT NULL,
    ToStudentNo       VARCHAR(20)   NOT NULL,
    Amount            DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_AT_Amt CHECK (Amount > 0),
    ReasonCode        VARCHAR(40)   NOT NULL,
    MakerId           VARCHAR(50)   NOT NULL,
    CheckerId         VARCHAR(50)   NULL,
    Status            VARCHAR(10)   NOT NULL CONSTRAINT CK_FEE_AT_Status CHECK (Status IN ('PENDING','POSTED','REJECTED')),
    FinancialEventId  BIGINT        NULL CONSTRAINT FK_FEE_AT_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    CreatedAtUtc      DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_AT_Created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_FEE_AT_MakerChecker CHECK (CheckerId IS NULL OR CheckerId <> MakerId)
);
GO

IF OBJECT_ID('dbo.FEE_Refund', 'U') IS NULL
CREATE TABLE dbo.FEE_Refund (
    RefundId              BIGINT        NOT NULL CONSTRAINT PK_FEE_Refund PRIMARY KEY
                                        CONSTRAINT DF_FEE_RF_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_Refund),
    GroupCode             INT           NOT NULL,
    BranchCode            INT           NOT NULL,
    SessionFor            VARCHAR(9)    NOT NULL,
    StudentNo             VARCHAR(20)   NOT NULL,
    RequestNo             VARCHAR(30)   NOT NULL,
    RefundNo              VARCHAR(30)   NULL,
    Amount                DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_RF_Amt CHECK (Amount > 0),
    PaymentMode           VARCHAR(10)   NULL,
    PayoutAccountCode     VARCHAR(20)   NULL CONSTRAINT FK_FEE_RF_Account REFERENCES dbo.FEE_GLAccount (AccountCode),
    BeneficiaryName       NVARCHAR(100) NULL,
    BeneficiaryAccountRef NVARCHAR(100) NULL,      -- masked account / UPI id; never the full account number
    PaymentRef            VARCHAR(100)  NULL,      -- UTR / gateway refund id
    Status                VARCHAR(10)   NOT NULL CONSTRAINT CK_FEE_RF_Status CHECK (Status IN ('REQUESTED','APPROVED','PAID','REJECTED','CANCELLED')),
    ReasonCode            VARCHAR(40)   NOT NULL,
    Remarks               NVARCHAR(500) NULL,
    RequestedBy           VARCHAR(50)   NOT NULL,
    RequestedAtUtc        DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_RF_Req DEFAULT (SYSUTCDATETIME()),
    ApprovedBy            VARCHAR(50)   NULL,
    ApprovedAtUtc         DATETIME2(3)  NULL,
    PaidAtUtc             DATETIME2(3)  NULL,
    FinancialEventId      BIGINT        NULL CONSTRAINT FK_FEE_RF_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),   -- set when PAID
    CONSTRAINT UQ_FEE_RF_Req UNIQUE (GroupCode, BranchCode, RequestNo),
    CONSTRAINT CK_FEE_RF_Approver CHECK (ApprovedBy IS NULL OR ApprovedBy <> RequestedBy),
    CONSTRAINT CK_FEE_RF_Paid CHECK (Status <> 'PAID' OR (FinancialEventId IS NOT NULL AND PaymentRef IS NOT NULL AND ApprovedBy IS NOT NULL))
);
GO

/* Allocation: how receipt money or advance is applied to a challan line.
   Rows are immutable; a release is a separate row (invariants 4-6). */
IF OBJECT_ID('dbo.FEE_Allocation', 'U') IS NULL
CREATE TABLE dbo.FEE_Allocation (
    AllocationId                BIGINT        NOT NULL CONSTRAINT PK_FEE_Allocation PRIMARY KEY
                                              CONSTRAINT DF_FEE_ALC_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_Allocation),
    GroupCode                   INT           NOT NULL,
    BranchCode                  INT           NOT NULL,
    StudentNo                   VARCHAR(20)   NOT NULL,
    FundingType                 VARCHAR(8)    NOT NULL CONSTRAINT CK_FEE_ALC_Fund CHECK (FundingType IN ('RECEIPT','ADVANCE')),
    ReceiptId                   BIGINT        NULL CONSTRAINT FK_FEE_ALC_Receipt REFERENCES dbo.FEE_Receipt (ReceiptId),
    SourceLotId                 BIGINT        NULL CONSTRAINT FK_FEE_ALC_Lot     REFERENCES dbo.FEE_AdvanceLot (LotId),
    AdvanceAdjustmentId         BIGINT        NULL CONSTRAINT FK_FEE_ALC_Adj     REFERENCES dbo.FEE_AdvanceAdjustment (AdjustmentId),
    ChallanId                   BIGINT        NOT NULL CONSTRAINT FK_FEE_ALC_Challan REFERENCES dbo.FEE_Challan (ChallanId),
    ChallanLineId               BIGINT        NOT NULL CONSTRAINT FK_FEE_ALC_Line    REFERENCES dbo.FEE_ChallanLine (ChallanLineId),
    HeadId                      INT           NOT NULL,
    MonthNoFor                  TINYINT       NOT NULL,
    Amount                      DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_ALC_Amt CHECK (Amount > 0),
    AllocationKind              VARCHAR(8)    NOT NULL CONSTRAINT CK_FEE_ALC_Kind CHECK (AllocationKind IN ('ALLOC','REALLOC')),
    ReallocatedFromAllocationId BIGINT        NULL CONSTRAINT FK_FEE_ALC_From REFERENCES dbo.FEE_Allocation (AllocationId),
    FinancialEventId            BIGINT        NOT NULL CONSTRAINT FK_FEE_ALC_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    CreatedAtUtc                DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_ALC_Created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_FEE_ALC_Source CHECK (
        (FundingType = 'RECEIPT' AND ReceiptId IS NOT NULL AND SourceLotId IS NULL) OR
        (FundingType = 'ADVANCE' AND SourceLotId IS NOT NULL AND ReceiptId IS NULL))
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_FEE_ALC_Line')
    CREATE INDEX IX_FEE_ALC_Line ON dbo.FEE_Allocation (ChallanLineId) INCLUDE (Amount);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_FEE_ALC_Receipt')
    CREATE INDEX IX_FEE_ALC_Receipt ON dbo.FEE_Allocation (ReceiptId) INCLUDE (Amount) WHERE ReceiptId IS NOT NULL;
GO

IF OBJECT_ID('dbo.FEE_AllocationRelease', 'U') IS NULL
CREATE TABLE dbo.FEE_AllocationRelease (
    ReleaseId         BIGINT        NOT NULL CONSTRAINT PK_FEE_AllocationRelease PRIMARY KEY
                                    CONSTRAINT DF_FEE_REL_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_AllocationRelease),
    AllocationId      BIGINT        NOT NULL CONSTRAINT FK_FEE_REL_Alloc REFERENCES dbo.FEE_Allocation (AllocationId),
    Amount            DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_REL_Amt CHECK (Amount > 0),
    ReleaseType       VARCHAR(20)   NOT NULL CONSTRAINT CK_FEE_REL_Type CHECK (ReleaseType IN
                      ('CANCELLATION','AMENDMENT','REALLOCATION','RECEIPT_CORRECTION','DISHONOUR','ADJUSTMENT_REVERSAL')),
    ToAdvanceLotId    BIGINT        NULL CONSTRAINT FK_FEE_REL_Lot REFERENCES dbo.FEE_AdvanceLot (LotId),   -- NULL for reallocation / money not received
    FinancialEventId  BIGINT        NOT NULL CONSTRAINT FK_FEE_REL_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    CreatedAtUtc      DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_REL_Created DEFAULT (SYSUTCDATETIME())
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_FEE_REL_Alloc')
    CREATE INDEX IX_FEE_REL_Alloc ON dbo.FEE_AllocationRelease (AllocationId) INCLUDE (Amount);
GO

IF OBJECT_ID('dbo.FEE_AdvanceLedger', 'U') IS NULL
CREATE TABLE dbo.FEE_AdvanceLedger (
    AdvanceTxnId      BIGINT        NOT NULL CONSTRAINT PK_FEE_AdvanceLedger PRIMARY KEY
                                    CONSTRAINT DF_FEE_ADL_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_AdvanceLedger),
    GroupCode         INT           NOT NULL,
    BranchCode        INT           NOT NULL,
    SessionFor        VARCHAR(9)    NOT NULL,
    StudentNo         VARCHAR(20)   NOT NULL,
    LotId             BIGINT        NOT NULL CONSTRAINT FK_FEE_ADL_Lot REFERENCES dbo.FEE_AdvanceLot (LotId),
    CrDr              CHAR(2)       NOT NULL,
    Amount            DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_ADL_Amt CHECK (Amount > 0),
    TransType         VARCHAR(30)   NOT NULL,
    AvailableBefore   DECIMAL(12,2) NOT NULL,
    AvailableAfter    DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_ADL_After CHECK (AvailableAfter >= 0),
    SourceReceiptId   BIGINT        NOT NULL CONSTRAINT FK_FEE_ADL_Receipt REFERENCES dbo.FEE_Receipt (ReceiptId),
    AllocationId      BIGINT        NULL CONSTRAINT FK_FEE_ADL_Alloc   REFERENCES dbo.FEE_Allocation (AllocationId),
    ReleaseId         BIGINT        NULL CONSTRAINT FK_FEE_ADL_Release REFERENCES dbo.FEE_AllocationRelease (ReleaseId),
    RefundId          BIGINT        NULL CONSTRAINT FK_FEE_ADL_Refund  REFERENCES dbo.FEE_Refund (RefundId),
    TransferId        BIGINT        NULL CONSTRAINT FK_FEE_ADL_Transfer REFERENCES dbo.FEE_AdvanceTransfer (TransferId),
    FinancialEventId  BIGINT        NOT NULL CONSTRAINT FK_FEE_ADL_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    TransDate         DATE          NOT NULL,
    Narration         NVARCHAR(300) NULL,
    CreatedAtUtc      DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_ADL_Created DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT FK_FEE_ADL_TT FOREIGN KEY (TransType, CrDr) REFERENCES dbo.FEE_TransTypeMaster (TransType, DefaultCrDr),
    CONSTRAINT CK_FEE_ADL_Balance CHECK (AvailableAfter = AvailableBefore + CASE CrDr WHEN 'CR' THEN Amount ELSE -Amount END)
);
GO

IF OBJECT_ID('dbo.FEE_RefundLine', 'U') IS NULL
CREATE TABLE dbo.FEE_RefundLine (
    RefundId  BIGINT        NOT NULL CONSTRAINT FK_FEE_RFL_Refund REFERENCES dbo.FEE_Refund (RefundId),
    LotId     BIGINT        NOT NULL CONSTRAINT FK_FEE_RFL_Lot    REFERENCES dbo.FEE_AdvanceLot (LotId),
    Amount    DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_RFL_Amt CHECK (Amount > 0),
    CONSTRAINT PK_FEE_RefundLine PRIMARY KEY (RefundId, LotId)
);
GO

/* ---------------------------------------------------------------------
   7. General Ledger
   --------------------------------------------------------------------- */
IF OBJECT_ID('dbo.FEE_GLJournal', 'U') IS NULL
CREATE TABLE dbo.FEE_GLJournal (
    GLJournalId         BIGINT        NOT NULL CONSTRAINT PK_FEE_GLJournal PRIMARY KEY
                                      CONSTRAINT DF_FEE_GLJ_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_GLJournal),
    JournalNo           VARCHAR(30)   NOT NULL,
    GroupCode           INT           NOT NULL,
    BranchCode          INT           NOT NULL,
    SessionFor          VARCHAR(9)    NOT NULL,
    PostingDate         DATE          NOT NULL,
    FinancialEventId    BIGINT        NOT NULL CONSTRAINT FK_FEE_GLJ_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    Memo                NVARCHAR(200) NOT NULL,
    Status              VARCHAR(6)    NOT NULL CONSTRAINT CK_FEE_GLJ_Status CHECK (Status IN ('DRAFT','POSTED')),
    ReversalOfJournalId BIGINT        NULL CONSTRAINT FK_FEE_GLJ_Rev REFERENCES dbo.FEE_GLJournal (GLJournalId),
    PostedAtUtc         DATETIME2(3)  NULL,
    IsTallySynced       BIT           NOT NULL CONSTRAINT DF_FEE_GLJ_Tally DEFAULT (0),
    CONSTRAINT UQ_FEE_GLJ_No UNIQUE (GroupCode, BranchCode, JournalNo)
);
GO

IF OBJECT_ID('dbo.FEE_GLJournalLine', 'U') IS NULL
CREATE TABLE dbo.FEE_GLJournalLine (
    GLJournalLineId BIGINT        NOT NULL CONSTRAINT PK_FEE_GLJournalLine PRIMARY KEY
                                  CONSTRAINT DF_FEE_GLL_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_GLJournalLine),
    GLJournalId     BIGINT        NOT NULL CONSTRAINT FK_FEE_GLL_Journal REFERENCES dbo.FEE_GLJournal (GLJournalId),
    LineNumber      INT           NOT NULL,
    AccountCode     VARCHAR(20)   NOT NULL CONSTRAINT FK_FEE_GLL_Account REFERENCES dbo.FEE_GLAccount (AccountCode),
    Debit           DECIMAL(12,2) NOT NULL CONSTRAINT DF_FEE_GLL_Dr DEFAULT (0),
    Credit          DECIMAL(12,2) NOT NULL CONSTRAINT DF_FEE_GLL_Cr DEFAULT (0),
    StudentNo       VARCHAR(20)   NULL,     -- dimension for 1200 / 2100
    HeadId          INT           NULL,     -- dimension for income
    MonthNoFor      TINYINT       NULL,
    Narration       NVARCHAR(200) NULL,
    CONSTRAINT UQ_FEE_GLL_No UNIQUE (GLJournalId, LineNumber),
    CONSTRAINT CK_FEE_GLL_OneSide CHECK (Debit >= 0 AND Credit >= 0 AND (Debit = 0 OR Credit = 0) AND Debit + Credit > 0)
);
GO

/* ---------------------------------------------------------------------
   8. FeeHeadLedger (new) - keeps every legacy column name + traceability
   --------------------------------------------------------------------- */
IF OBJECT_ID('dbo.FEE_FeeHeadLedger', 'U') IS NULL
CREATE TABLE dbo.FEE_FeeHeadLedger (
    TransId            BIGINT        NOT NULL CONSTRAINT PK_FEE_FeeHeadLedger PRIMARY KEY
                                     CONSTRAINT DF_FEE_FHL_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_FeeHeadLedger),
    GroupCode          INT           NOT NULL,
    BranchCode         INT           NOT NULL,
    Bucket             VARCHAR(4)    NOT NULL CONSTRAINT CK_FEE_FHL_Bucket CHECK (Bucket IN ('HEAD','ADV')),
    HeadId             INT           NOT NULL,      -- 0 on ADV rows with no head provenance
    MonthNoFor         TINYINT       NOT NULL,      -- 0 on ADV rows with no month provenance
    SessionFor         VARCHAR(9)    NOT NULL,
    Amount             DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_FHL_Amt CHECK (Amount > 0),
    CrDr               CHAR(2)       NOT NULL,      -- true direction
    RefType            VARCHAR(20)   NOT NULL CONSTRAINT DF_FEE_FHL_RefType DEFAULT ('STUDENT'),   -- party type (legacy name kept)
    RefId              VARCHAR(20)   NOT NULL,      -- StudentNo
    TransType          VARCHAR(30)   NOT NULL,
    Narration          NVARCHAR(500) NULL,
    IsValid            BIT           NOT NULL CONSTRAINT DF_FEE_FHL_IsValid DEFAULT (1),
    ChallanId          BIGINT        NULL CONSTRAINT FK_FEE_FHL_Challan REFERENCES dbo.FEE_Challan (ChallanId),
    TransDate          DATE          NOT NULL,
    TransBy            VARCHAR(50)   NOT NULL,
    CreatedAtUtc       DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_FHL_Created DEFAULT (SYSUTCDATETIME()),
    EnteredVia         VARCHAR(100)  NOT NULL,
    -- traceability
    FinancialEventId   BIGINT        NOT NULL CONSTRAINT FK_FEE_FHL_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    SourceDocumentType VARCHAR(30)   NOT NULL CONSTRAINT FK_FEE_FHL_SDT REFERENCES dbo.FEE_SourceDocTypeMaster (SourceDocumentType),
    SourceDocumentId   BIGINT        NOT NULL,
    SourceLineId       BIGINT        NULL,
    ReceiptId          BIGINT        NULL CONSTRAINT FK_FEE_FHL_Receipt REFERENCES dbo.FEE_Receipt (ReceiptId),
    AllocationId       BIGINT        NULL CONSTRAINT FK_FEE_FHL_Alloc   REFERENCES dbo.FEE_Allocation (AllocationId),
    AdvanceTxnId       BIGINT        NULL CONSTRAINT FK_FEE_FHL_Adv     REFERENCES dbo.FEE_AdvanceLedger (AdvanceTxnId),
    AmendmentId        BIGINT        NULL CONSTRAINT FK_FEE_FHL_Amend   REFERENCES dbo.FEE_ChallanAmendment (AmendmentId),
    RevisionId         BIGINT        NULL CONSTRAINT FK_FEE_FHL_Rev     REFERENCES dbo.FEE_ReceiptRevision (RevisionId),
    ReversalOfTransId  BIGINT        NULL CONSTRAINT FK_FEE_FHL_RevOf   REFERENCES dbo.FEE_FeeHeadLedger (TransId),
    GLJournalId        BIGINT        NULL CONSTRAINT FK_FEE_FHL_GLJ     REFERENCES dbo.FEE_GLJournal (GLJournalId),
    PostingDate        DATE          NOT NULL,
    ApprovedBy         VARCHAR(50)   NULL,
    ReasonCode         VARCHAR(40)   NULL,
    CONSTRAINT FK_FEE_FHL_TT FOREIGN KEY (TransType, CrDr) REFERENCES dbo.FEE_TransTypeMaster (TransType, DefaultCrDr),
    CONSTRAINT CK_FEE_FHL_HeadNeedsChallan CHECK (Bucket = 'ADV' OR (ChallanId IS NOT NULL AND HeadId > 0 AND MonthNoFor BETWEEN 1 AND 12))
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_FEE_FHL_Student')
    CREATE INDEX IX_FEE_FHL_Student ON dbo.FEE_FeeHeadLedger (GroupCode, BranchCode, SessionFor, RefId, Bucket) INCLUDE (Amount, CrDr);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_FEE_FHL_Challan')
    CREATE INDEX IX_FEE_FHL_Challan ON dbo.FEE_FeeHeadLedger (ChallanId, HeadId, MonthNoFor) INCLUDE (Amount, CrDr) WHERE ChallanId IS NOT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_FEE_FHL_Event')
    CREATE INDEX IX_FEE_FHL_Event ON dbo.FEE_FeeHeadLedger (FinancialEventId);
GO

/* ---------------------------------------------------------------------
   9. Student Ledger + balance cache (lock target for concurrency)
   --------------------------------------------------------------------- */
IF OBJECT_ID('dbo.FEE_StudentLedger', 'U') IS NULL
CREATE TABLE dbo.FEE_StudentLedger (
    StudentLedgerId  BIGINT        NOT NULL CONSTRAINT PK_FEE_StudentLedger PRIMARY KEY
                                   CONSTRAINT DF_FEE_SL_Id DEFAULT (NEXT VALUE FOR dbo.SEQ_FEE_StudentLedger),
    GroupCode        INT           NOT NULL,
    BranchCode       INT           NOT NULL,
    SessionFor       VARCHAR(9)    NOT NULL,
    StudentNo        VARCHAR(20)   NOT NULL,
    SubAccount       CHAR(3)       NOT NULL CONSTRAINT CK_FEE_SL_Sub CHECK (SubAccount IN ('RCV','ADV')),
    CrDr             CHAR(2)       NOT NULL CONSTRAINT CK_FEE_SL_CrDr CHECK (CrDr IN ('DR','CR')),
    Amount           DECIMAL(12,2) NOT NULL CONSTRAINT CK_FEE_SL_Amt CHECK (Amount > 0),
    BalanceBefore    DECIMAL(12,2) NOT NULL,
    BalanceAfter     DECIMAL(12,2) NOT NULL,
    ChallanId        BIGINT        NULL CONSTRAINT FK_FEE_SL_Challan REFERENCES dbo.FEE_Challan (ChallanId),
    ReceiptId        BIGINT        NULL CONSTRAINT FK_FEE_SL_Receipt REFERENCES dbo.FEE_Receipt (ReceiptId),
    Narration        NVARCHAR(300) NOT NULL,
    FinancialEventId BIGINT        NOT NULL CONSTRAINT FK_FEE_SL_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    TransDate        DATE          NOT NULL,
    PostingDate      DATE          NOT NULL,
    CreatedAtUtc     DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_SL_Created DEFAULT (SYSUTCDATETIME()),
    -- RCV: DR raises receivable. ADV: CR raises advance.
    CONSTRAINT CK_FEE_SL_Balance CHECK (BalanceAfter = BalanceBefore +
        CASE WHEN (SubAccount = 'RCV' AND CrDr = 'DR') OR (SubAccount = 'ADV' AND CrDr = 'CR') THEN Amount ELSE -Amount END),
    CONSTRAINT CK_FEE_SL_AdvNonNeg CHECK (SubAccount = 'RCV' OR BalanceAfter >= 0)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_FEE_SL_Student')
    CREATE INDEX IX_FEE_SL_Student ON dbo.FEE_StudentLedger (GroupCode, BranchCode, SessionFor, StudentNo, StudentLedgerId);
GO

IF OBJECT_ID('dbo.FEE_StudentBalance', 'U') IS NULL
CREATE TABLE dbo.FEE_StudentBalance (
    GroupCode            INT           NOT NULL,
    BranchCode           INT           NOT NULL,
    SessionFor           VARCHAR(9)    NOT NULL,
    StudentNo            VARCHAR(20)   NOT NULL,
    ReceivableBalance    DECIMAL(12,2) NOT NULL CONSTRAINT DF_FEE_SB_Rcv DEFAULT (0),
    AdvanceBalance       DECIMAL(12,2) NOT NULL CONSTRAINT DF_FEE_SB_Adv DEFAULT (0),
    LastFinancialEventId BIGINT        NULL CONSTRAINT FK_FEE_SB_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    UpdatedAtUtc         DATETIME2(3)  NOT NULL CONSTRAINT DF_FEE_SB_Upd DEFAULT (SYSUTCDATETIME()),
    RowVer               ROWVERSION,
    CONSTRAINT PK_FEE_StudentBalance PRIMARY KEY (GroupCode, BranchCode, SessionFor, StudentNo),
    CONSTRAINT CK_FEE_SB_AdvNonNeg CHECK (AdvanceBalance >= 0)
);
GO

/* =====================================================================
   10. Integrity triggers
   ===================================================================== */

-- 10a. Ledger and allocation rows are append-only (invariant 6, 12)
CREATE OR ALTER TRIGGER dbo.trg_FEE_FeeHeadLedger_Immutable ON dbo.FEE_FeeHeadLedger INSTEAD OF UPDATE, DELETE AS
BEGIN SET NOCOUNT ON; THROW 51001, 'FEE_FeeHeadLedger is append-only. Post a compensating row with ReversalOfTransId.', 1; END;
GO
CREATE OR ALTER TRIGGER dbo.trg_FEE_StudentLedger_Immutable ON dbo.FEE_StudentLedger INSTEAD OF UPDATE, DELETE AS
BEGIN SET NOCOUNT ON; THROW 51002, 'FEE_StudentLedger is append-only.', 1; END;
GO
CREATE OR ALTER TRIGGER dbo.trg_FEE_AdvanceLedger_Immutable ON dbo.FEE_AdvanceLedger INSTEAD OF UPDATE, DELETE AS
BEGIN SET NOCOUNT ON; THROW 51003, 'FEE_AdvanceLedger is append-only.', 1; END;
GO
CREATE OR ALTER TRIGGER dbo.trg_FEE_Allocation_Immutable ON dbo.FEE_Allocation INSTEAD OF UPDATE, DELETE AS
BEGIN SET NOCOUNT ON; THROW 51004, 'FEE_Allocation is append-only. Insert a FEE_AllocationRelease row instead.', 1; END;
GO
CREATE OR ALTER TRIGGER dbo.trg_FEE_AllocationRelease_Immutable ON dbo.FEE_AllocationRelease INSTEAD OF UPDATE, DELETE AS
BEGIN SET NOCOUNT ON; THROW 51005, 'FEE_AllocationRelease is append-only.', 1; END;
GO
CREATE OR ALTER TRIGGER dbo.trg_FEE_ReceiptRevision_Immutable ON dbo.FEE_ReceiptRevision INSTEAD OF UPDATE, DELETE AS
BEGIN SET NOCOUNT ON; THROW 51006, 'FEE_ReceiptRevision is append-only.', 1; END;
GO
CREATE OR ALTER TRIGGER dbo.trg_FEE_GLJournalLine_Immutable ON dbo.FEE_GLJournalLine INSTEAD OF UPDATE, DELETE AS
BEGIN SET NOCOUNT ON; THROW 51007, 'FEE_GLJournalLine is append-only. Post a reversing journal.', 1; END;
GO

-- 10b. Allocation cannot exceed what the challan line still needs (over-allocation guard)
CREATE OR ALTER TRIGGER dbo.trg_FEE_Allocation_LineLimit ON dbo.FEE_Allocation AFTER INSERT AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1
        FROM (SELECT DISTINCT ChallanLineId FROM inserted) i
        JOIN dbo.FEE_ChallanLine cl ON cl.ChallanLineId = i.ChallanLineId
        CROSS APPLY (SELECT ISNULL(SUM(a.Amount), 0) - ISNULL(SUM(r.Released), 0) AS Active
                     FROM dbo.FEE_Allocation a
                     OUTER APPLY (SELECT SUM(x.Amount) AS Released FROM dbo.FEE_AllocationRelease x WHERE x.AllocationId = a.AllocationId) r
                     WHERE a.ChallanLineId = cl.ChallanLineId) s
        WHERE s.Active > cl.CurrentAmount)
        THROW 51010, 'Allocation exceeds the outstanding amount of the challan line.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.FEE_Challan c ON c.ChallanId = i.ChallanId WHERE c.Status = 'CANCELLED')
        THROW 51011, 'Cannot allocate to a cancelled challan.', 1;
END;
GO

-- 10c. A release can never exceed its allocation (invariant 7)
CREATE OR ALTER TRIGGER dbo.trg_FEE_AllocationRelease_Limit ON dbo.FEE_AllocationRelease AFTER INSERT AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1
        FROM (SELECT DISTINCT AllocationId FROM inserted) i
        JOIN dbo.FEE_Allocation a ON a.AllocationId = i.AllocationId
        CROSS APPLY (SELECT SUM(r.Amount) AS Released FROM dbo.FEE_AllocationRelease r WHERE r.AllocationId = a.AllocationId) s
        WHERE s.Released > a.Amount)
        THROW 51012, 'Release exceeds the allocation amount (money can be released only once).', 1;
END;
GO

-- 10d. Challan: cancelled challan keeps no active allocation; line demand cannot drop below what is allocated (invariant 5)
CREATE OR ALTER TRIGGER dbo.trg_FEE_Challan_Guard ON dbo.FEE_Challan AFTER UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND EXISTS (SELECT 1 FROM deleted)
        THROW 51020, 'Challans are never deleted. Cancel them instead.', 1;
    IF EXISTS (SELECT 1 FROM deleted d JOIN inserted i ON i.ChallanId = d.ChallanId WHERE d.Status = 'CANCELLED' AND i.Status <> 'CANCELLED')
        THROW 51021, 'A cancelled challan cannot be reopened. Create a replacement challan.', 1;
    IF EXISTS (
        SELECT 1 FROM inserted i
        WHERE i.Status = 'CANCELLED'
          AND EXISTS (SELECT 1 FROM dbo.FEE_Allocation a
                      WHERE a.ChallanId = i.ChallanId
                        AND a.Amount > ISNULL((SELECT SUM(r.Amount) FROM dbo.FEE_AllocationRelease r WHERE r.AllocationId = a.AllocationId), 0)))
        THROW 51022, 'Challan still has active allocations. Release them to advance before cancelling.', 1;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_FEE_ChallanLine_Guard ON dbo.FEE_ChallanLine AFTER UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND EXISTS (SELECT 1 FROM deleted)
        THROW 51023, 'Challan lines are never deleted. Amend the amount to 0.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.ChallanLineId = i.ChallanLineId WHERE i.OriginalAmount <> d.OriginalAmount)
        THROW 51024, 'OriginalAmount is fixed at creation.', 1;
    IF EXISTS (
        SELECT 1 FROM inserted i
        CROSS APPLY (SELECT ISNULL(SUM(a.Amount), 0) - ISNULL(SUM(r.Released), 0) AS Active
                     FROM dbo.FEE_Allocation a
                     OUTER APPLY (SELECT SUM(x.Amount) AS Released FROM dbo.FEE_AllocationRelease x WHERE x.AllocationId = a.AllocationId) r
                     WHERE a.ChallanLineId = i.ChallanLineId) s
        WHERE s.Active > i.CurrentAmount)
        THROW 51025, 'New line amount is below the allocated amount. Release the excess to advance first.', 1;
END;
GO

-- 10e. Receipt: never deleted; OriginalAmount/ReceiptNo fixed; CurrentAmount must equal original + posted revision deltas (invariant 6)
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
END;
GO

-- 10f. GL: journal can be posted only when balanced; posted journals are frozen (invariant 1)
CREATE OR ALTER TRIGGER dbo.trg_FEE_GLJournal_Guard ON dbo.FEE_GLJournal AFTER UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    -- posted journals: only IsTallySynced may change; never deleted
    IF EXISTS (SELECT 1 FROM deleted d LEFT JOIN inserted i ON i.GLJournalId = d.GLJournalId
               WHERE d.Status = 'POSTED'
                 AND (i.GLJournalId IS NULL OR i.Status <> d.Status OR i.PostingDate <> d.PostingDate OR i.Memo <> d.Memo
                      OR i.FinancialEventId <> d.FinancialEventId OR i.JournalNo <> d.JournalNo OR i.BranchCode <> d.BranchCode))
        THROW 51040, 'Posted journals cannot be changed or deleted. Post a reversing journal.', 1;
    IF EXISTS (
        SELECT 1 FROM inserted i
        OUTER APPLY (SELECT SUM(l.Debit) AS Dr, SUM(l.Credit) AS Cr, COUNT(*) AS N
                     FROM dbo.FEE_GLJournalLine l WHERE l.GLJournalId = i.GLJournalId) s
        WHERE i.Status = 'POSTED' AND (s.N < 2 OR s.Dr <> s.Cr))
        THROW 51041, 'Journal is not balanced (total debit <> total credit) or has fewer than two lines.', 1;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_FEE_GLJournalLine_DraftOnly ON dbo.FEE_GLJournalLine AFTER INSERT AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted l JOIN dbo.FEE_GLJournal j ON j.GLJournalId = l.GLJournalId WHERE j.Status = 'POSTED')
        THROW 51042, 'Lines can only be added to a DRAFT journal.', 1;
END;
GO

-- 10g. Postings only into open periods
CREATE OR ALTER TRIGGER dbo.trg_FEE_GLJournal_OpenPeriod ON dbo.FEE_GLJournal AFTER INSERT AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i
               WHERE NOT EXISTS (SELECT 1 FROM dbo.FEE_PostingPeriod p
                                 WHERE p.GroupCode = i.GroupCode AND p.BranchCode = i.BranchCode
                                   AND i.PostingDate BETWEEN p.PeriodStart AND p.PeriodEnd AND p.Status = 'OPEN'))
        THROW 51043, 'PostingDate is not in an open posting period (see Q-16 for overrides).', 1;
END;
GO

/* =====================================================================
   11. Reporting and reconciliation views
   ===================================================================== */

-- Active amount of each allocation after releases
CREATE OR ALTER VIEW dbo.vw_FEE_AllocationActive AS
SELECT a.AllocationId, a.GroupCode, a.BranchCode, a.StudentNo, a.FundingType, a.ReceiptId, a.SourceLotId,
       lot.SourceReceiptId AS LotSourceReceiptId,
       a.ChallanId, a.ChallanLineId, a.HeadId, a.MonthNoFor, a.Amount AS AllocatedAmount,
       ISNULL(r.Released, 0) AS ReleasedAmount,
       a.Amount - ISNULL(r.Released, 0) AS ActiveAmount
FROM dbo.FEE_Allocation a
LEFT JOIN dbo.FEE_AdvanceLot lot ON lot.LotId = a.SourceLotId
OUTER APPLY (SELECT SUM(x.Amount) AS Released FROM dbo.FEE_AllocationRelease x WHERE x.AllocationId = a.AllocationId) r;
GO

-- Outstanding per challan line (replaces DetChallan.ReceivedAmt / Adjusted)
CREATE OR ALTER VIEW dbo.vw_FEE_ChallanLineOutstanding AS
SELECT c.GroupCode, c.BranchCode, c.SessionFor, c.StudentNo, c.ChallanId, c.ChallanNo, c.Status AS ChallanStatus,
       cl.ChallanLineId, cl.HeadId, cl.MonthNoFor, cl.DisplayOrder, cl.CurrentAmount AS Demand,
       ISNULL(SUM(CASE WHEN aa.FundingType = 'RECEIPT' THEN aa.ActiveAmount END), 0) AS PaidFromReceipts,
       ISNULL(SUM(CASE WHEN aa.FundingType = 'ADVANCE' THEN aa.ActiveAmount END), 0) AS PaidFromAdvance,
       CASE WHEN c.Status = 'CANCELLED' THEN 0 ELSE cl.CurrentAmount - ISNULL(SUM(aa.ActiveAmount), 0) END AS Outstanding
FROM dbo.FEE_Challan c
JOIN dbo.FEE_ChallanLine cl ON cl.ChallanId = c.ChallanId
LEFT JOIN dbo.vw_FEE_AllocationActive aa ON aa.ChallanLineId = cl.ChallanLineId
GROUP BY c.GroupCode, c.BranchCode, c.SessionFor, c.StudentNo, c.ChallanId, c.ChallanNo, c.Status,
         cl.ChallanLineId, cl.HeadId, cl.MonthNoFor, cl.DisplayOrder, cl.CurrentAmount;
GO

-- Invariants 2 + 3: the same student position from every source
CREATE OR ALTER VIEW dbo.vw_FEE_StudentPosition AS
WITH k AS (
    SELECT GroupCode, BranchCode, SessionFor, RefId AS StudentNo FROM dbo.FEE_FeeHeadLedger
    UNION SELECT GroupCode, BranchCode, SessionFor, StudentNo FROM dbo.FEE_StudentLedger
    UNION SELECT GroupCode, BranchCode, SessionFor, StudentNo FROM dbo.FEE_AdvanceLedger
    UNION SELECT GroupCode, BranchCode, SessionFor, StudentNo FROM dbo.FEE_StudentBalance),
fhl AS (
    SELECT GroupCode, BranchCode, SessionFor, RefId AS StudentNo,
           SUM(CASE WHEN Bucket = 'HEAD' THEN CASE CrDr WHEN 'DR' THEN Amount ELSE -Amount END ELSE 0 END) AS FHL_Receivable,
           SUM(CASE WHEN Bucket = 'ADV'  THEN CASE CrDr WHEN 'CR' THEN Amount ELSE -Amount END ELSE 0 END) AS FHL_Advance
    FROM dbo.FEE_FeeHeadLedger GROUP BY GroupCode, BranchCode, SessionFor, RefId),
sl AS (
    SELECT GroupCode, BranchCode, SessionFor, StudentNo,
           SUM(CASE WHEN SubAccount = 'RCV' THEN CASE CrDr WHEN 'DR' THEN Amount ELSE -Amount END ELSE 0 END) AS SL_Receivable,
           SUM(CASE WHEN SubAccount = 'ADV' THEN CASE CrDr WHEN 'CR' THEN Amount ELSE -Amount END ELSE 0 END) AS SL_Advance
    FROM dbo.FEE_StudentLedger GROUP BY GroupCode, BranchCode, SessionFor, StudentNo),
adl AS (
    SELECT GroupCode, BranchCode, SessionFor, StudentNo,
           SUM(CASE CrDr WHEN 'CR' THEN Amount ELSE -Amount END) AS AL_Available
    FROM dbo.FEE_AdvanceLedger GROUP BY GroupCode, BranchCode, SessionFor, StudentNo),
lots AS (
    SELECT GroupCode, BranchCode, SessionFor, StudentNo, SUM(RemainingAmount) AS Lots_Remaining
    FROM dbo.FEE_AdvanceLot GROUP BY GroupCode, BranchCode, SessionFor, StudentNo),
gl AS (
    SELECT j.GroupCode, j.BranchCode, j.SessionFor, l.StudentNo,
           SUM(CASE WHEN a.AccountRole = 'RECEIVABLE'      THEN l.Debit - l.Credit ELSE 0 END) AS GL_Receivable,
           SUM(CASE WHEN a.AccountRole = 'STUDENT_ADVANCE' THEN l.Credit - l.Debit ELSE 0 END) AS GL_Advance
    FROM dbo.FEE_GLJournal j
    JOIN dbo.FEE_GLJournalLine l ON l.GLJournalId = j.GLJournalId
    JOIN dbo.FEE_GLAccount a ON a.AccountCode = l.AccountCode
    WHERE j.Status = 'POSTED' AND l.StudentNo IS NOT NULL
    GROUP BY j.GroupCode, j.BranchCode, j.SessionFor, l.StudentNo),
ch AS (
    SELECT GroupCode, BranchCode, SessionFor, StudentNo, SUM(Outstanding) AS Challan_Outstanding
    FROM dbo.vw_FEE_ChallanLineOutstanding GROUP BY GroupCode, BranchCode, SessionFor, StudentNo)
SELECT k.GroupCode, k.BranchCode, k.SessionFor, k.StudentNo,
       ISNULL(fhl.FHL_Receivable, 0) AS FHL_Receivable, ISNULL(sl.SL_Receivable, 0) AS SL_Receivable,
       ISNULL(gl.GL_Receivable, 0) AS GL_Receivable, ISNULL(ch.Challan_Outstanding, 0) AS Challan_Outstanding,
       ISNULL(sb.ReceivableBalance, 0) AS Cache_Receivable,
       ISNULL(fhl.FHL_Advance, 0) AS FHL_Advance, ISNULL(sl.SL_Advance, 0) AS SL_Advance,
       ISNULL(adl.AL_Available, 0) AS AL_Available, ISNULL(lots.Lots_Remaining, 0) AS Lots_Remaining,
       ISNULL(gl.GL_Advance, 0) AS GL_Advance, ISNULL(sb.AdvanceBalance, 0) AS Cache_Advance,
       CASE WHEN ISNULL(fhl.FHL_Receivable,0) = ISNULL(sl.SL_Receivable,0) AND ISNULL(sl.SL_Receivable,0) = ISNULL(gl.GL_Receivable,0)
             AND ISNULL(gl.GL_Receivable,0) = ISNULL(ch.Challan_Outstanding,0) AND ISNULL(ch.Challan_Outstanding,0) = ISNULL(sb.ReceivableBalance,0)
             AND ISNULL(fhl.FHL_Advance,0) = ISNULL(sl.SL_Advance,0) AND ISNULL(sl.SL_Advance,0) = ISNULL(adl.AL_Available,0)
             AND ISNULL(adl.AL_Available,0) = ISNULL(lots.Lots_Remaining,0) AND ISNULL(lots.Lots_Remaining,0) = ISNULL(gl.GL_Advance,0)
             AND ISNULL(gl.GL_Advance,0) = ISNULL(sb.AdvanceBalance,0)
            THEN 'OK' ELSE 'MISMATCH' END AS ReconStatus
FROM k
LEFT JOIN fhl  ON fhl.GroupCode = k.GroupCode AND fhl.BranchCode = k.BranchCode AND fhl.SessionFor = k.SessionFor AND fhl.StudentNo = k.StudentNo
LEFT JOIN sl   ON sl.GroupCode  = k.GroupCode AND sl.BranchCode  = k.BranchCode AND sl.SessionFor  = k.SessionFor AND sl.StudentNo  = k.StudentNo
LEFT JOIN adl  ON adl.GroupCode = k.GroupCode AND adl.BranchCode = k.BranchCode AND adl.SessionFor = k.SessionFor AND adl.StudentNo = k.StudentNo
LEFT JOIN lots ON lots.GroupCode = k.GroupCode AND lots.BranchCode = k.BranchCode AND lots.SessionFor = k.SessionFor AND lots.StudentNo = k.StudentNo
LEFT JOIN gl   ON gl.GroupCode  = k.GroupCode AND gl.BranchCode  = k.BranchCode AND gl.SessionFor  = k.SessionFor AND gl.StudentNo  = k.StudentNo
LEFT JOIN ch   ON ch.GroupCode  = k.GroupCode AND ch.BranchCode  = k.BranchCode AND ch.SessionFor  = k.SessionFor AND ch.StudentNo  = k.StudentNo
LEFT JOIN dbo.FEE_StudentBalance sb ON sb.GroupCode = k.GroupCode AND sb.BranchCode = k.BranchCode AND sb.SessionFor = k.SessionFor AND sb.StudentNo = k.StudentNo;
GO

-- Receipt conservation: every rupee of a receipt is allocated, held, used from advance, or refunded
CREATE OR ALTER VIEW dbo.vw_FEE_ReceiptConservation AS
SELECT r.ReceiptId, r.ReceiptNo, r.StudentNo, r.Status, r.CurrentAmount,
       ISNULL(d.DirectActive, 0) AS DirectAllocated,
       ISNULL(v.ViaAdvanceActive, 0) AS AllocatedFromAdvance,
       ISNULL(l.LotsRemaining, 0) AS AdvanceRemaining,
       ISNULL(f.Refunded, 0) AS Refunded,
       r.CurrentAmount - ISNULL(d.DirectActive,0) - ISNULL(v.ViaAdvanceActive,0) - ISNULL(l.LotsRemaining,0) - ISNULL(f.Refunded,0) AS Difference
FROM dbo.FEE_Receipt r
OUTER APPLY (SELECT SUM(ActiveAmount) AS DirectActive FROM dbo.vw_FEE_AllocationActive WHERE ReceiptId = r.ReceiptId) d
OUTER APPLY (SELECT SUM(ActiveAmount) AS ViaAdvanceActive FROM dbo.vw_FEE_AllocationActive WHERE FundingType = 'ADVANCE' AND LotSourceReceiptId = r.ReceiptId) v
OUTER APPLY (SELECT SUM(RemainingAmount) AS LotsRemaining FROM dbo.FEE_AdvanceLot WHERE SourceReceiptId = r.ReceiptId) l
OUTER APPLY (SELECT SUM(rl.Amount) AS Refunded FROM dbo.FEE_RefundLine rl JOIN dbo.FEE_AdvanceLot lt ON lt.LotId = rl.LotId
             JOIN dbo.FEE_Refund rf ON rf.RefundId = rl.RefundId AND rf.Status = 'PAID' WHERE lt.SourceReceiptId = r.ReceiptId) f;
GO

-- Invariant 1
CREATE OR ALTER VIEW dbo.vw_FEE_UnbalancedJournals AS
SELECT j.GLJournalId, j.JournalNo, j.Status, SUM(l.Debit) AS TotalDebit, SUM(l.Credit) AS TotalCredit
FROM dbo.FEE_GLJournal j
LEFT JOIN dbo.FEE_GLJournalLine l ON l.GLJournalId = j.GLJournalId
GROUP BY j.GLJournalId, j.JournalNo, j.Status
HAVING ISNULL(SUM(l.Debit), 0) <> ISNULL(SUM(l.Credit), 0) OR COUNT(l.GLJournalLineId) < 2;
GO

-- Invariant 4: collections, refunds and cash-type balances per branch/session
CREATE OR ALTER VIEW dbo.vw_FEE_CollectionSummary AS
WITH coll AS (SELECT GroupCode, BranchCode, SessionFor, SUM(CurrentAmount) AS Collections FROM dbo.FEE_Receipt GROUP BY GroupCode, BranchCode, SessionFor),
     ref  AS (SELECT GroupCode, BranchCode, SessionFor, SUM(Amount) AS Refunds FROM dbo.FEE_Refund WHERE Status = 'PAID' GROUP BY GroupCode, BranchCode, SessionFor),
     cash AS (SELECT j.GroupCode, j.BranchCode, j.SessionFor, SUM(l.Debit - l.Credit) AS CashTypeBalance
              FROM dbo.FEE_GLJournal j JOIN dbo.FEE_GLJournalLine l ON l.GLJournalId = j.GLJournalId
              JOIN dbo.FEE_GLAccount a ON a.AccountCode = l.AccountCode
              WHERE j.Status = 'POSTED' AND a.AccountRole IN ('CASH','BANK','PG_CLEARING','CHEQUE_CLEARING','GATEWAY_CHARGES')
              GROUP BY j.GroupCode, j.BranchCode, j.SessionFor)
SELECT c.GroupCode, c.BranchCode, c.SessionFor, c.Collections, ISNULL(r.Refunds, 0) AS Refunds,
       c.Collections - ISNULL(r.Refunds, 0) AS NetCollections, ISNULL(k.CashTypeBalance, 0) AS CashTypeBalance,
       CASE WHEN c.Collections - ISNULL(r.Refunds, 0) = ISNULL(k.CashTypeBalance, 0) THEN 'OK' ELSE 'MISMATCH' END AS ReconStatus
FROM coll c
LEFT JOIN ref r  ON r.GroupCode = c.GroupCode AND r.BranchCode = c.BranchCode AND r.SessionFor = c.SessionFor
LEFT JOIN cash k ON k.GroupCode = c.GroupCode AND k.BranchCode = c.BranchCode AND k.SessionFor = c.SessionFor;
GO

-- Invariant 10: per event, the four ledgers moved by the same amount
CREATE OR ALTER VIEW dbo.vw_FEE_EventCrossCheck AS
WITH f AS (SELECT FinancialEventId,
                  SUM(CASE WHEN Bucket='HEAD' THEN CASE CrDr WHEN 'DR' THEN Amount ELSE -Amount END ELSE 0 END) AS dRcv,
                  SUM(CASE WHEN Bucket='ADV'  THEN CASE CrDr WHEN 'CR' THEN Amount ELSE -Amount END ELSE 0 END) AS dAdv
           FROM dbo.FEE_FeeHeadLedger GROUP BY FinancialEventId),
     s AS (SELECT FinancialEventId,
                  SUM(CASE WHEN SubAccount='RCV' THEN CASE CrDr WHEN 'DR' THEN Amount ELSE -Amount END ELSE 0 END) AS dRcv,
                  SUM(CASE WHEN SubAccount='ADV' THEN CASE CrDr WHEN 'CR' THEN Amount ELSE -Amount END ELSE 0 END) AS dAdv
           FROM dbo.FEE_StudentLedger GROUP BY FinancialEventId),
     a AS (SELECT FinancialEventId, SUM(CASE CrDr WHEN 'CR' THEN Amount ELSE -Amount END) AS dAdv
           FROM dbo.FEE_AdvanceLedger GROUP BY FinancialEventId),
     g AS (SELECT j.FinancialEventId,
                  SUM(CASE WHEN ac.AccountRole='RECEIVABLE'      THEN l.Debit - l.Credit ELSE 0 END) AS dRcv,
                  SUM(CASE WHEN ac.AccountRole='STUDENT_ADVANCE' THEN l.Credit - l.Debit ELSE 0 END) AS dAdv
           FROM dbo.FEE_GLJournal j JOIN dbo.FEE_GLJournalLine l ON l.GLJournalId = j.GLJournalId
           JOIN dbo.FEE_GLAccount ac ON ac.AccountCode = l.AccountCode
           WHERE j.Status = 'POSTED' GROUP BY j.FinancialEventId)
SELECT e.FinancialEventId, e.EventType, e.SourceDocumentType, e.SourceDocumentId,
       ISNULL(f.dRcv,0) AS FHL_dRcv, ISNULL(s.dRcv,0) AS SL_dRcv, ISNULL(g.dRcv,0) AS GL_dRcv,
       ISNULL(f.dAdv,0) AS FHL_dAdv, ISNULL(s.dAdv,0) AS SL_dAdv, ISNULL(a.dAdv,0) AS AL_dAdv, ISNULL(g.dAdv,0) AS GL_dAdv,
       CASE WHEN ISNULL(f.dRcv,0) = ISNULL(s.dRcv,0) AND ISNULL(s.dRcv,0) = ISNULL(g.dRcv,0)
             AND ISNULL(f.dAdv,0) = ISNULL(s.dAdv,0) AND ISNULL(s.dAdv,0) = ISNULL(a.dAdv,0) AND ISNULL(a.dAdv,0) = ISNULL(g.dAdv,0)
            THEN 'OK' ELSE 'MISMATCH' END AS ReconStatus
FROM dbo.FEE_FinancialEvent e
LEFT JOIN f ON f.FinancialEventId = e.FinancialEventId
LEFT JOIN s ON s.FinancialEventId = e.FinancialEventId
LEFT JOIN a ON a.FinancialEventId = e.FinancialEventId
LEFT JOIN g ON g.FinancialEventId = e.FinancialEventId;
GO

-- Backward-compatible projection for existing reports (legacy sign convention and TransType)
CREATE OR ALTER VIEW dbo.vw_FEE_FeeHeadLedgerLegacy AS
SELECT f.TransId, f.GroupCode, f.BranchCode, f.HeadId, f.MonthNoFor, f.SessionFor,
       CASE f.CrDr WHEN 'DR' THEN f.Amount ELSE -f.Amount END AS Amount,      -- legacy: sign carries direction
       f.RefType, f.RefId,
       ISNULL(t.LegacyTransType, f.TransType) AS TransType,
       f.Narration, f.IsValid, f.ChallanId, f.TransDate, f.TransBy, f.CreatedAtUtc AS CreatedDate, f.EnteredVia,
       CASE WHEN ISNULL(t.LegacyTransType, '') = 'DUE' THEN 'DR' ELSE 'CR' END AS CrDr   -- legacy: CrDr follows TransType
FROM dbo.FEE_FeeHeadLedger f
LEFT JOIN dbo.FEE_TransTypeMaster t ON t.TransType = f.TransType;
GO

-- Student statement (both sub-accounts, in posting order)
CREATE OR ALTER VIEW dbo.vw_FEE_StudentStatement AS
SELECT s.GroupCode, s.BranchCode, s.SessionFor, s.StudentNo, s.StudentLedgerId, s.TransDate, s.PostingDate,
       e.EventType, e.SourceDocumentType, e.SourceDocumentId, s.SubAccount, s.CrDr, s.Amount,
       s.BalanceBefore, s.BalanceAfter, s.ChallanId, s.ReceiptId, s.Narration
FROM dbo.FEE_StudentLedger s
JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = s.FinancialEventId;
GO

/* =====================================================================
   12. Reference data (safe to re-run)
   ===================================================================== */
BEGIN TRY
    BEGIN TRANSACTION;

    MERGE dbo.FEE_TransTypeMaster AS t
    USING (VALUES
        ('DEMAND',          'HEAD','DR', N'Challan line raised',                                N'Dr 1200 / Cr 41xx',            'DUE'),
        ('DEMAND_ADD',      'HEAD','DR', N'Line added or increased by amendment',               N'Dr 1200 / Cr 41xx',            'DUE'),
        ('DEMAND_REV',      'HEAD','CR', N'Line reduced, removed or cancelled',                 N'Dr 41xx / Cr 1200',            'DUE'),
        ('RECV_ALLOC',      'HEAD','CR', N'Receipt money allocated to a line',                  N'Dr cash-type / Cr 1200',       'RECV'),
        ('RECV_REALLOC',    'HEAD','CR', N'Same receipt re-allocated to another line',          N'none (same receivable)',       'RECV'),
        ('ALLOC_REL',       'HEAD','DR', N'Receipt allocation released or withdrawn',           N'Dr 1200 / Cr 2100 (or none)',  'RECV'),
        ('RCPT_CORR_DOWN',  'BOTH','DR', N'Receipt corrected downward / dishonoured',           N'Dr 1200 or 2100 / Cr cash-type','RECV'),
        ('ADV_CR_RECEIPT',  'ADV', 'CR', N'Unallocated or excess receipt money held as advance',N'Dr cash-type / Cr 2100',       'SB'),
        ('ADV_CR_RELEASE',  'ADV', 'CR', N'Released allocation credited to advance',            N'with ALLOC_REL',               'SB'),
        ('ADV_CR_RCPT_CORR','ADV', 'CR', N'Approved upward receipt correction',                 N'Dr cash-type / Cr 2100',       'SB'),
        ('ADV_APPLY',       'ADV', 'DR', N'Advance lot consumed by an application',             N'Dr 2100 / Cr 1200',            'SB'),
        ('ADV_ALLOC',       'HEAD','CR', N'Line settled from advance',                          N'with ADV_APPLY',               'ADJ'),
        ('ADV_ALLOC_REV',   'HEAD','DR', N'Advance-funded allocation reversed or released',     N'Dr 1200 / Cr 2100',            'ADJ'),
        ('ADV_APPLY_REV',   'ADV', 'CR', N'Advance restored after ADV_ALLOC_REV',               N'with ADV_ALLOC_REV',           'SB'),
        ('ADV_REFUND',      'ADV', 'DR', N'Advance paid back to payer',                         N'Dr 2100 / Cr cash-type',       'SB'),
        ('ADV_TRANSFER_OUT','ADV', 'DR', N'Advance moved out (student/session/branch)',         N'Dr 2100 (from)',               'SB'),
        ('ADV_TRANSFER_IN', 'ADV', 'CR', N'Advance moved in (student/session/branch)',          N'Cr 2100 (to)',                 'SB')
    ) AS s (TransType, Bucket, DefaultCrDr, Description, GLPattern, LegacyTransType)
    ON t.TransType = s.TransType
    WHEN MATCHED THEN UPDATE SET Bucket = s.Bucket, DefaultCrDr = s.DefaultCrDr, Description = s.Description, GLPattern = s.GLPattern, LegacyTransType = s.LegacyTransType
    WHEN NOT MATCHED THEN INSERT (TransType, Bucket, DefaultCrDr, Description, GLPattern, LegacyTransType)
                          VALUES (s.TransType, s.Bucket, s.DefaultCrDr, s.Description, s.GLPattern, s.LegacyTransType);

    MERGE dbo.FEE_SourceDocTypeMaster AS t
    USING (VALUES
        ('CHALLAN', N'Challan header + lines'), ('CHALLAN_AMENDMENT', N'Versioned change to a challan'),
        ('CHALLAN_CANCEL', N'Challan cancellation'), ('RECEIPT', N'Counter, bank or gateway receipt'),
        ('RECEIPT_REVISION', N'Metadata, mode, date, party or amount correction of a receipt'),
        ('REALLOCATION', N'Receipt allocation moved'), ('ADVANCE_ADJUSTMENT', N'Advance application'),
        ('ADVANCE_ADJ_REVERSAL', N'Reversal of an advance application'), ('ADVANCE_TRANSFER', N'Advance transfer'),
        ('REFUND', N'Refund document'), ('SETTLEMENT', N'Gateway payout'), ('CLEARANCE', N'Cheque clearance')
    ) AS s (SourceDocumentType, Description)
    ON t.SourceDocumentType = s.SourceDocumentType
    WHEN NOT MATCHED THEN INSERT (SourceDocumentType, Description) VALUES (s.SourceDocumentType, s.Description);

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
