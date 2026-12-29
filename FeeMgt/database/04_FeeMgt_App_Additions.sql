/* =====================================================================
   SchoolEye 2.0 - FeeMgt application additions (run after 01..03)
   Additive only. Adds:
     - FEE_ApprovalRequest   maker-checker queue used by the API
     - FEE_StudentDirectory  ASSUMPTION: stand-in for the SchoolEye student
                             master; replace with a view over the real table
     - DisplayOrder / IsActive on FEE_FeeHeadGLMap
     - Reference data for GroupCode 18 / BranchCode 4 (heads, accounts,
       posting periods Apr-2026..Mar-2027, demo students)
   ===================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF OBJECT_ID('dbo.FEE_ApprovalRequest', 'U') IS NULL
CREATE TABLE dbo.FEE_ApprovalRequest (
    RequestId        BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_FEE_ApprovalRequest PRIMARY KEY,
    GroupCode        INT            NOT NULL,
    BranchCode       INT            NOT NULL,
    SessionFor       VARCHAR(9)     NOT NULL,
    StudentNo        VARCHAR(20)    NULL,
    RequestType      VARCHAR(30)    NOT NULL CONSTRAINT CK_FEE_APR_Type CHECK (RequestType IN
                     ('CHALLAN_AMEND','CHALLAN_CANCEL','RECEIPT_REVISION','RECEIPT_REALLOCATION','ADVANCE_ADJUST',
                      'ADVANCE_ADJUST_REVERSAL','ADVANCE_TRANSFER')),
    DocumentRef      VARCHAR(40)    NULL,
    Summary          NVARCHAR(500)  NOT NULL,
    Amount           DECIMAL(12,2)  NULL,
    PayloadJson      NVARCHAR(MAX)  NOT NULL CONSTRAINT CK_FEE_APR_Json CHECK (ISJSON(PayloadJson) = 1),
    IdempotencyKey   VARCHAR(120)   NOT NULL,
    MakerId          VARCHAR(50)    NOT NULL,
    RequestedAtUtc   DATETIME2(3)   NOT NULL CONSTRAINT DF_FEE_APR_Req DEFAULT (SYSUTCDATETIME()),
    Status           VARCHAR(10)    NOT NULL CONSTRAINT CK_FEE_APR_Status CHECK (Status IN ('PENDING','APPROVED','REJECTED','FAILED'))
                                    CONSTRAINT DF_FEE_APR_Status DEFAULT ('PENDING'),
    CheckerId        VARCHAR(50)    NULL,
    DecidedAtUtc     DATETIME2(3)   NULL,
    DecisionRemarks  NVARCHAR(500)  NULL,
    FinancialEventId BIGINT         NULL CONSTRAINT FK_FEE_APR_FE REFERENCES dbo.FEE_FinancialEvent (FinancialEventId),
    ResultMessage    NVARCHAR(1000) NULL,
    CONSTRAINT UQ_FEE_APR_Idem UNIQUE (GroupCode, BranchCode, IdempotencyKey),
    CONSTRAINT CK_FEE_APR_MakerChecker CHECK (CheckerId IS NULL OR CheckerId <> MakerId)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_FEE_APR_Status')
    CREATE INDEX IX_FEE_APR_Status ON dbo.FEE_ApprovalRequest (GroupCode, BranchCode, Status, RequestedAtUtc);
GO

IF OBJECT_ID('dbo.FEE_StudentDirectory', 'U') IS NULL
CREATE TABLE dbo.FEE_StudentDirectory (
    GroupCode    INT           NOT NULL,
    BranchCode   INT           NOT NULL,
    SessionFor   VARCHAR(9)    NOT NULL,
    StudentNo    VARCHAR(20)   NOT NULL,
    StudentName  NVARCHAR(100) NOT NULL,
    ClassCode    VARCHAR(20)   NOT NULL,
    Section      VARCHAR(10)   NULL,
    GuardianName NVARCHAR(100) NULL,
    Mobile       VARCHAR(15)   NULL,
    UsesTransport BIT          NOT NULL CONSTRAINT DF_FEE_SD_Transport DEFAULT (0),
    IsActive     BIT           NOT NULL CONSTRAINT DF_FEE_SD_Active DEFAULT (1),
    CONSTRAINT PK_FEE_StudentDirectory PRIMARY KEY (GroupCode, BranchCode, SessionFor, StudentNo)
);
GO

IF COL_LENGTH('dbo.FEE_FeeHeadGLMap', 'DisplayOrder') IS NULL
    ALTER TABLE dbo.FEE_FeeHeadGLMap ADD DisplayOrder INT NOT NULL CONSTRAINT DF_FEE_FHGM_Order DEFAULT (50);
IF COL_LENGTH('dbo.FEE_FeeHeadGLMap', 'IsActive') IS NULL
    ALTER TABLE dbo.FEE_FeeHeadGLMap ADD IsActive BIT NOT NULL CONSTRAINT DF_FEE_FHGM_Active DEFAULT (1);
GO

BEGIN TRY
    BEGIN TRANSACTION;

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
        ('4152',  N'Fee income - Head 52',            'INCOME',    'FEE_INCOME'),
        ('4153',  N'Fee income - Head 53',            'INCOME',    'FEE_INCOME'),
        ('4154',  N'Fee income - Head 54',            'INCOME',    'FEE_INCOME'),
        ('4155',  N'Fee income - Head 55',            'INCOME',    'FEE_INCOME'),
        ('4157',  N'Fee income - Head 57',            'INCOME',    'FEE_INCOME'),
        ('42242', N'Fee income - Head 2242',          'INCOME',    'FEE_INCOME'),
        ('42298', N'Fee income - Skating Fee (2298)', 'INCOME',    'FEE_INCOME'),
        ('4900',  N'Fee income - Late fee',           'INCOME',    'FEE_INCOME'),
        ('5200',  N'Gateway charges',                 'EXPENSE',   'GATEWAY_CHARGES')
    ) AS s (AccountCode, AccountName, AccountType, AccountRole)
    ON t.AccountCode = s.AccountCode
    WHEN NOT MATCHED THEN INSERT (AccountCode, AccountName, AccountType, AccountRole, IsPlaceholder)
                          VALUES (s.AccountCode, s.AccountName, s.AccountType, s.AccountRole, 1);

    -- Head ids and display orders are from DetChallan in FeeDetails 1.xlsx; names other than 51/2298 are not in the workbook.
    MERGE dbo.FEE_FeeHeadGLMap AS t
    USING (VALUES (18,4,55,N'Head 55','4155',2),(18,4,43,N'Head 43','4143',4),(18,4,44,N'Head 44','4144',5),
                  (18,4,52,N'Head 52','4152',6),(18,4,53,N'Head 53','4153',7),(18,4,57,N'Head 57','4157',9),
                  (18,4,54,N'Head 54','4154',11),(18,4,51,N'Bus Fee','4151',19),(18,4,42,N'Head 42','4142',30),
                  (18,4,2242,N'Head 2242','42242',39),(18,4,2298,N'Skating Fee','42298',51),
                  (18,4,9001,N'Late Fee (id TBC, Q-6)','4900',99)
    ) AS s (GroupCode, BranchCode, HeadId, HeadName, IncomeAccountCode, DisplayOrder)
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.HeadId = s.HeadId
    WHEN MATCHED THEN UPDATE SET DisplayOrder = s.DisplayOrder
    WHEN NOT MATCHED THEN INSERT (GroupCode, BranchCode, HeadId, HeadName, IncomeAccountCode, DisplayOrder, IsActive)
                          VALUES (s.GroupCode, s.BranchCode, s.HeadId, s.HeadName, s.IncomeAccountCode, s.DisplayOrder, 1);

    DECLARE @m DATE = '2026-04-01';
    WHILE @m <= '2027-03-01'
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.FEE_PostingPeriod WHERE GroupCode = 18 AND BranchCode = 4 AND PeriodStart = @m)
            INSERT dbo.FEE_PostingPeriod (GroupCode, BranchCode, PeriodStart, PeriodEnd, Status) VALUES (18, 4, @m, EOMONTH(@m), 'OPEN');
        SET @m = DATEADD(MONTH, 1, @m);
    END;

    MERGE dbo.FEE_StudentDirectory AS t
    USING (VALUES
        (18,4,'2026-2027','S1804250155',N'Sample Student 0155','Class7','A',N'Guardian 0155','9000000155',0),
        (18,4,'2026-2027','S1804250156',N'Demo Student 0156','Class7','A',N'Guardian 0156','9000000156',1),
        (18,4,'2026-2027','S1804250157',N'Demo Student 0157','Class7','B',N'Guardian 0157','9000000157',0),
        (18,4,'2026-2027','S1804250158',N'Demo Student 0158','Class8','A',N'Guardian 0158','9000000158',1),
        (18,4,'2026-2027','S1804250159',N'Demo Student 0159','Class8','B',N'Guardian 0159','9000000159',0),
        (18,4,'2026-2027','S1804250160',N'Demo Student 0160','Class6','A',N'Guardian 0160','9000000160',1)
    ) AS s (GroupCode, BranchCode, SessionFor, StudentNo, StudentName, ClassCode, Section, GuardianName, Mobile, UsesTransport)
    ON t.GroupCode = s.GroupCode AND t.BranchCode = s.BranchCode AND t.SessionFor = s.SessionFor AND t.StudentNo = s.StudentNo
    WHEN NOT MATCHED THEN INSERT (GroupCode, BranchCode, SessionFor, StudentNo, StudentName, ClassCode, Section, GuardianName, Mobile, UsesTransport)
                          VALUES (s.GroupCode, s.BranchCode, s.SessionFor, s.StudentNo, s.StudentName, s.ClassCode, s.Section, s.GuardianName, s.Mobile, s.UsesTransport);

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
