/* ============================================================================
   View Master Enquiry (/ViewMasterEnquiry) - Enquiry assignment to staff users
   01 : tables + index

   ENQ_EnquiryAssignmentLog : one row per (action, user) - who gave how many enquiries to whom, and when
   ENQ_EnquiryAssignment    : one row per enquiry given to a user. IsActive = 1 is the current owner
                              (only one active row per enquiry); on reassign / unassign the old row is
                              set IsActive = 0, so the full history of every enquiry stays.

   Only new objects are created. Nothing existing is altered or dropped.
   Rollback: 99_Rollback_EnquiryAssignment.sql
   ============================================================================ */
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

IF OBJECT_ID(N'dbo.ENQ_EnquiryAssignmentLog', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.ENQ_EnquiryAssignmentLog
    (
        LogId             BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ENQ_EnquiryAssignmentLog PRIMARY KEY,
        GroupCode         VARCHAR(10) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
        BranchCode        VARCHAR(10) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
        SessionId         BIGINT        NOT NULL,
        ActionType        VARCHAR(20)   NOT NULL,   -- Assign / Unassign
        AssignMode        VARCHAR(20)   NOT NULL,   -- Manual (step-wise assign from the master page)
        AssignedToUserSid INT           NULL,       -- NULL for Unassign
        EnquiryCount      INT           NOT NULL,
        ReassignedCount   INT           NOT NULL CONSTRAINT DF_ENQ_EnquiryAssignmentLog_Reassigned DEFAULT 0,
        Remarks           NVARCHAR(250) NULL,
        CreatedBy         VARCHAR(50)   NOT NULL,
        CreatedDate       DATETIME      NOT NULL CONSTRAINT DF_ENQ_EnquiryAssignmentLog_CreatedDate DEFAULT GETDATE()
    );
    CREATE INDEX IX_ENQ_EnquiryAssignmentLog_School
        ON dbo.ENQ_EnquiryAssignmentLog (GroupCode, BranchCode, SessionId, CreatedDate DESC);
END
GO

IF OBJECT_ID(N'dbo.ENQ_EnquiryAssignment', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.ENQ_EnquiryAssignment
    (
        AssignmentId      BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ENQ_EnquiryAssignment PRIMARY KEY,
        GroupCode         VARCHAR(10) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
        BranchCode        VARCHAR(10) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
        SessionId         BIGINT       NOT NULL,
        EnquiryId         BIGINT       NOT NULL CONSTRAINT FK_ENQ_EnquiryAssignment_Enquiry REFERENCES dbo.ENQ_Enquiry (EnquiryId),
        AssignedToUserSid INT          NOT NULL,
        LogId             BIGINT       NOT NULL CONSTRAINT FK_ENQ_EnquiryAssignment_Log REFERENCES dbo.ENQ_EnquiryAssignmentLog (LogId),
        AssignedBy        VARCHAR(50)  NOT NULL,
        AssignedDate      DATETIME     NOT NULL CONSTRAINT DF_ENQ_EnquiryAssignment_AssignedDate DEFAULT GETDATE(),
        IsActive          BIT          NOT NULL CONSTRAINT DF_ENQ_EnquiryAssignment_IsActive DEFAULT 1,
        RemovedBy         VARCHAR(50)  NULL,
        RemovedDate       DATETIME     NULL,
        RemovedLogId      BIGINT       NULL
    );

    -- one current owner per enquiry
    CREATE UNIQUE INDEX UX_ENQ_EnquiryAssignment_Active
        ON dbo.ENQ_EnquiryAssignment (GroupCode, BranchCode, EnquiryId)
        WHERE IsActive = 1;

    CREATE INDEX IX_ENQ_EnquiryAssignment_User
        ON dbo.ENQ_EnquiryAssignment (GroupCode, BranchCode, AssignedToUserSid, IsActive)
        INCLUDE (EnquiryId, SessionId, AssignedDate);
END
GO

-- follow-up counts per enquiry are read for every row of the master list / user summary;
-- ENQ_FollowUpDetails has no index on EnquiryId today (only additive, existing behaviour unchanged)
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.ENQ_FollowUpDetails') AND name = N'IX_ENQ_FollowUpDetails_Enquiry')
BEGIN
    CREATE INDEX IX_ENQ_FollowUpDetails_Enquiry
        ON dbo.ENQ_FollowUpDetails (GroupCode, BranchCode, EnquiryId)
        INCLUDE (CreatedDate);
END
GO
