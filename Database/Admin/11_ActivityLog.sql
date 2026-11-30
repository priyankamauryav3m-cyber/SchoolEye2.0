/* ============================================================================
   Recent Activity (Admin Dashboard /adminDashboard)
   Every important action of SchoolEye (fee paid, receipt / invoice cancelled, message sent / failed,
   registration, admission, summer activity payment ...) writes one row; the dashboard shows the latest 10.

   SchoolEye has no SchoolId: a school is GroupCode + BranchCode (same as every other table).
   EntityType + EntityId: Student / Registration / Receipt / Invoice of the action. When Reference / ClassName
   are not given, the insert fills them from StudentMaster or Adm_Registration; a receipt / invoice number
   is added to the title (V3M_FIN_StudentReceiptMaster / V3M_FIN_MstInvoice).

   Status: Completed / InProgress / Rejected / Failed / Cancelled

   Rollback: DROP PROCEDURE dbo.usp_ActivityLog_Insert, dbo.usp_ActivityLog_Recent; DROP TABLE dbo.ActivityLog;
   ============================================================================ */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

IF OBJECT_ID(N'dbo.ActivityLog', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.ActivityLog
    (
        ActivityId   BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ActivityLog PRIMARY KEY,
        GroupCode    VARCHAR(50)   NOT NULL,
        BranchCode   VARCHAR(50)   NOT NULL,
        ActivityType VARCHAR(50)   NOT NULL,   -- FEE_PAID, RECEIPT_CANCELLED, INVOICE_CANCELLED, MESSAGE_SENT, MESSAGE_FAILED ...
        Title        NVARCHAR(150) NOT NULL,   -- "Fee Paid"
        Reference    NVARCHAR(200) NULL,       -- student name / "Receipt R-102"
        ClassName    NVARCHAR(100) NULL,       -- "Nursery - A"
        PerformedBy  NVARCHAR(100) NOT NULL,   -- login name or "System" / "Online"
        Status       VARCHAR(20)   NOT NULL,   -- Completed / InProgress / Rejected / Failed / Cancelled
        EntityType   VARCHAR(20)   NULL,       -- Student / Registration / Receipt / Invoice / SummerActivity
        EntityId     BIGINT        NULL,
        CreatedOn    DATETIME2(0)  NOT NULL CONSTRAINT DF_ActivityLog_CreatedOn DEFAULT SYSDATETIME()
    );
    CREATE INDEX IX_ActivityLog_School_Date ON dbo.ActivityLog (GroupCode, BranchCode, CreatedOn DESC);
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_ActivityLog_Insert
    @GroupCode    VARCHAR(50),
    @BranchCode   VARCHAR(50),
    @ActivityType VARCHAR(50),
    @Title        NVARCHAR(150),
    @Reference    NVARCHAR(200) = NULL,
    @ClassName    NVARCHAR(100) = NULL,
    @PerformedBy  NVARCHAR(100),
    @Status       VARCHAR(20),
    @EntityType   VARCHAR(20)   = NULL,
    @EntityId     BIGINT        = NULL
AS
BEGIN
    SET NOCOUNT ON;

    -- receipt / invoice: number in the title, then the student of it
    DECLARE @StudentId BIGINT = CASE WHEN @EntityType = 'Student' THEN @EntityId END, @DocNo NVARCHAR(100);
    IF @EntityType = 'Receipt' AND @EntityId > 0
        SELECT TOP (1) @StudentId = r.StudentId, @DocNo = r.ReceiptNo
        FROM dbo.V3M_FIN_StudentReceiptMaster r
        WHERE r.ReceiptId = @EntityId AND r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode;
    ELSE IF @EntityType = 'Invoice' AND @EntityId > 0
        SELECT TOP (1) @StudentId = i.StudentId, @DocNo = i.InvoiceNo
        FROM dbo.V3M_FIN_MstInvoice i
        WHERE i.InvoiceId = @EntityId AND i.GroupCode = @GroupCode AND i.BranchCode = @BranchCode;
    IF @DocNo IS NOT NULL AND CHARINDEX(@DocNo, @Title) = 0
        SET @Title = @Title + N' - ' + @DocNo;

    -- student / registration name and class when the caller did not send them
    IF (@StudentId > 0 OR (@EntityType = 'Registration' AND @EntityId > 0)) AND (@Reference IS NULL OR @ClassName IS NULL)
    BEGIN
        DECLARE @Name NVARCHAR(200), @Class NVARCHAR(100);

        IF @StudentId > 0
            SELECT TOP (1)
                   @Name  = LTRIM(RTRIM(CONCAT(s.FirstName, ' ', NULLIF(s.MiddleName, ''), ' ', s.LastName))),
                   @Class = CONCAT(c.ClassName, CASE WHEN cs.SectionName IS NOT NULL THEN N' - ' + cs.SectionName END)
            FROM dbo.StudentMaster s
            LEFT JOIN dbo.MstBranchClass c
                   ON c.ClassCode = s.ClassCode AND c.GroupCode = s.GroupCode AND c.BranchCode = s.BranchCode
            LEFT JOIN dbo.MstClassSection cs
                   ON cs.SectionId = s.SectionId AND cs.GroupCode = s.GroupCode AND cs.BranchCode = s.BranchCode
                  AND cs.SessionId = s.SessionId
            WHERE s.StudentId = @StudentId AND s.GroupCode = @GroupCode AND s.BranchCode = @BranchCode
            ORDER BY s.SessionId DESC;
        ELSE IF @EntityType = 'Registration'
            SELECT TOP (1)
                   @Name  = LTRIM(RTRIM(CONCAT(r.ChildFirstName, ' ', NULLIF(r.ChildMiddleName, ''), ' ', r.ChildLastName))),
                   @Class = c.ClassName
            FROM dbo.Adm_Registration r
            LEFT JOIN dbo.MstBranchClass c
                   ON c.ClassCode = r.ClassCode AND c.GroupCode = r.GroupCode AND c.BranchCode = r.BranchCode
            WHERE r.RegistrationId = @EntityId AND r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode;

        SET @Reference = COALESCE(@Reference, NULLIF(REPLACE(@Name, '  ', ' '), ''));
        SET @ClassName = COALESCE(@ClassName, NULLIF(@Class, ''));
    END

    INSERT INTO dbo.ActivityLog (GroupCode, BranchCode, ActivityType, Title, Reference, ClassName, PerformedBy, Status, EntityType, EntityId)
    VALUES (@GroupCode, @BranchCode, @ActivityType, LEFT(@Title, 150), LEFT(@Reference, 200), LEFT(@ClassName, 100),
            LEFT(ISNULL(NULLIF(@PerformedBy, ''), 'System'), 100), @Status, @EntityType, @EntityId);
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_ActivityLog_Recent
    @GroupCode  VARCHAR(50),
    @BranchCode VARCHAR(50),
    @Top        INT = 10
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TOP (@Top) ActivityId, ActivityType, Title, Reference, ClassName, PerformedBy, Status, EntityType, EntityId, CreatedOn
    FROM dbo.ActivityLog
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode
    ORDER BY CreatedOn DESC, ActivityId DESC;
END
GO
