/*
    Fee Phase 2 - approval queue procedures
      V3M_FIN_UspSubmitApprovalRequest     maker sends the change (or is told that no approval is needed)
      V3M_FIN_UspDecideApprovalRequest     checker approves / rejects; an approved row is claimed once
      V3M_FIN_UspCompleteApprovalRequest   result of the posting
      V3M_FIN_UspGetApprovalRequestList    approver: all of the branch, others: only their own

    DefaultSettings (per GroupCode + BranchCode):
      FeeApprovalFor    comma separated request types that need approval; missing / blank = nothing needs approval
      FeeApprovalRoles  comma separated MstRoles.RoleName that can approve

    Caller  : FeeApprovalRepository
    Rollback: FeePhase2_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- @Result: 0 approval not needed, 1 sent, 2 same request already waiting, 3 already approved (refund: go on with the OTP),
--          -1 document not found / cancelled, -2 approver role is not set
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspSubmitApprovalRequest
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @RequestType VARCHAR(20), @Operation VARCHAR(20), @DocumentId BIGINT,
    @Summary NVARCHAR(500), @Reason NVARCHAR(250) = NULL, @RefIds VARCHAR(200) = NULL, @PayloadJson NVARCHAR(MAX),
    @MakerId INT, @MakerName VARCHAR(50), @Result INT OUTPUT, @RequestId BIGINT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT @Result = 0, @RequestId = 0;

    DECLARE @For NVARCHAR(1000), @Roles NVARCHAR(1000);
    SELECT @For   = MAX(CASE WHEN KeyName = 'FeeApprovalFor'   THEN KeyValue END),
           @Roles = MAX(CASE WHEN KeyName = 'FeeApprovalRoles' THEN KeyValue END)
    FROM dbo.DefaultSettings
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND KeyName IN ('FeeApprovalFor', 'FeeApprovalRoles');

    IF NOT EXISTS (SELECT 1 FROM STRING_SPLIT(ISNULL(@For, ''), ',') WHERE LTRIM(RTRIM(value)) = @RequestType)
        RETURN;

    IF LTRIM(RTRIM(ISNULL(@Roles, ''))) = ''
    BEGIN SET @Result = -2; RETURN; END

    DECLARE @StudentId BIGINT, @SessionId BIGINT, @DocumentNo VARCHAR(50), @Amount DECIMAL(18,2), @Received DECIMAL(18,2);

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @Lock INT, @LockName NVARCHAR(255) = CONCAT(N'FEEAPR|', LEFT(@RequestType, 7), N'|', @DocumentId);
        EXEC @Lock = sp_getapplock @Resource = @LockName, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
        IF @Lock < 0
            THROW 50024, 'Another request is being saved for this document. Please try again.', 1;

        IF @RequestType LIKE 'CHALLAN%'
            SELECT @StudentId = StudentId, @SessionId = SessionId, @DocumentNo = InvoiceNo,
                   @Amount = ISNULL(TotalAmount, 0) - ISNULL(TotalConcession, 0), @Received = ISNULL(ReceivedAmount, 0)
            FROM dbo.V3M_FIN_MstInvoice
            WHERE InvoiceId = @DocumentId AND GroupCode = @GroupCode AND BranchCode = @BranchCode AND Ch_Status > 0;
        ELSE
            SELECT @StudentId = StudentId, @SessionId = SessionId, @DocumentNo = ReceiptNo,
                   @Amount = PaidAmount, @Received = PaidAmount
            FROM dbo.V3M_FIN_StudentReceiptMaster
            WHERE ReceiptId = @DocumentId AND GroupCode = @GroupCode AND BranchCode = @BranchCode AND Valid = 1;

        IF @StudentId IS NULL
            SET @Result = -1;

        -- refund already approved: the cashier can send the OTP / cancel now
        IF @Result = 0 AND @Operation = 'REFUND'
        BEGIN
            SELECT TOP 1 @RequestId = RequestId FROM dbo.V3M_FIN_ApprovalRequest
            WHERE DocumentId = @DocumentId AND RequestType = @RequestType AND Operation = 'REFUND' AND Status = 'APPROVED'
              AND GroupCode = @GroupCode AND BranchCode = @BranchCode
            ORDER BY RequestId DESC;
            IF @RequestId > 0 SET @Result = 3;
        END

        -- an invoice can have several different edits waiting, everything else only one request per document
        IF @Result = 0
        BEGIN
            SELECT TOP 1 @RequestId = RequestId FROM dbo.V3M_FIN_ApprovalRequest
            WHERE DocumentId = @DocumentId AND GroupCode = @GroupCode AND BranchCode = @BranchCode
              AND Status IN ('PENDING', 'PROCESSING')
              AND ((@RequestType LIKE 'RECEIPT%' AND RequestType LIKE 'RECEIPT%')
                   OR (@RequestType = 'CHALLAN_CANCEL' AND RequestType = 'CHALLAN_CANCEL')
                   OR (@RequestType = 'CHALLAN_EDIT' AND RequestType = 'CHALLAN_CANCEL')
                   OR (@RequestType = 'CHALLAN_EDIT' AND RequestType = 'CHALLAN_EDIT' AND Operation = @Operation AND PayloadJson = @PayloadJson))
            ORDER BY RequestId DESC;
            IF @RequestId > 0 SET @Result = 2;
        END

        IF @Result = 0
        BEGIN
            IF @Summary LIKE '%{HEAD}%'
                SET @Summary = REPLACE(@Summary, '{HEAD}', ISNULL((SELECT TOP 1 FeeHeadName FROM dbo.V3M_FIN_MstFeeHead
                    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND CAST(FeeHeadId AS VARCHAR(20)) = @RefIds), @RefIds));
            IF @Summary LIKE '%{CONCESSION}%'
                SET @Summary = REPLACE(@Summary, '{CONCESSION}', ISNULL((SELECT STRING_AGG(c.Concession, ', ') FROM dbo.V3M_FIN_MstConcession c
                    WHERE c.ConcessionId IN (SELECT TRY_CAST(value AS INT) FROM STRING_SPLIT(@RefIds, ','))), @RefIds));

            INSERT INTO dbo.V3M_FIN_ApprovalRequest
                (GroupCode, BranchCode, SessionId, StudentId, RequestType, Operation, DocumentId, DocumentNo, Amount, ReceivedAmount,
                 Summary, Reason, PayloadJson, MakerId, MakerName)
            VALUES
                (@GroupCode, @BranchCode, @SessionId, @StudentId, @RequestType, @Operation, @DocumentId, @DocumentNo, @Amount, @Received,
                 @Summary, @Reason, @PayloadJson, @MakerId, @MakerName);
            SELECT @RequestId = SCOPE_IDENTITY(), @Result = 1;
        END

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        INSERT INTO Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
        VALUES ('Finance', 'FeeApproval', 'V3M_FIN_UspSubmitApprovalRequest', ERROR_MESSAGE(), GETDATE());
        THROW;
    END CATCH
END
GO
-- @Result: 1 approved and claimed (the row is returned, the API posts it now), 2 rejected, 3 approved, waiting for the refund OTP,
--          -1 not found, -2 already decided, -3 own request, -4 not an approver, -5 document changed (request closed as FAILED)
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspDecideApprovalRequest
    @RequestId BIGINT, @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @CheckerId INT, @CheckerName VARCHAR(50),
    @Approve BIT, @Remarks NVARCHAR(250) = NULL, @Result INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Result = 0;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @MakerId INT, @Status VARCHAR(12), @RequestType VARCHAR(20), @Operation VARCHAR(20), @DocumentId BIGINT,
                @Received DECIMAL(18,2), @DecidedDate DATETIME, @DocOk BIT = 0;

        SELECT @MakerId = MakerId, @Status = Status, @RequestType = RequestType, @Operation = Operation,
               @DocumentId = DocumentId, @Received = ReceivedAmount, @DecidedDate = DecidedDate
        FROM dbo.V3M_FIN_ApprovalRequest WITH (UPDLOCK, HOLDLOCK)
        WHERE RequestId = @RequestId AND GroupCode = @GroupCode AND BranchCode = @BranchCode;

        IF @MakerId IS NULL
            SET @Result = -1;
        ELSE IF NOT EXISTS (
            SELECT 1 FROM dbo.MstUsers u
            INNER JOIN dbo.MstRoles r ON r.RoleId = u.RoleId AND ISNULL(r.IsValid, 0) = 1
            INNER JOIN dbo.DefaultSettings s ON s.GroupCode = @GroupCode AND s.BranchCode = @BranchCode AND s.KeyName = 'FeeApprovalRoles'
            CROSS APPLY STRING_SPLIT(s.KeyValue, ',') v
            WHERE u.UserSid = @CheckerId AND ISNULL(u.IsValid, 1) = 1 AND LTRIM(RTRIM(v.value)) = r.RoleName)
            SET @Result = -4;
        ELSE IF @MakerId = @CheckerId
            SET @Result = -3;
        -- PROCESSING for long = the API stopped in between: it can only be closed (rejected) after checking the document,
        -- an approved refund can be taken back while it is not used
        ELSE IF @Status <> 'PENDING'
            AND NOT (@Approve = 0 AND (@Status = 'APPROVED' OR (@Status = 'PROCESSING' AND @DecidedDate < DATEADD(MINUTE, -10, GETDATE()))))
            SET @Result = -2;
        ELSE IF @Approve = 0
            SET @Result = 2;
        ELSE
        BEGIN
            IF @RequestType LIKE 'CHALLAN%'
                SELECT @DocOk = 1 FROM dbo.V3M_FIN_MstInvoice
                WHERE InvoiceId = @DocumentId AND GroupCode = @GroupCode AND BranchCode = @BranchCode AND Ch_Status > 0
                  -- money received after the request: the approver has not seen it
                  AND (@RequestType <> 'CHALLAN_CANCEL' OR ISNULL(ReceivedAmount, 0) = @Received);
            ELSE
                SELECT @DocOk = 1 FROM dbo.V3M_FIN_StudentReceiptMaster
                WHERE ReceiptId = @DocumentId AND GroupCode = @GroupCode AND BranchCode = @BranchCode AND Valid = 1;

            SET @Result = CASE WHEN @DocOk = 0 THEN -5 WHEN @Operation = 'REFUND' THEN 3 ELSE 1 END;
        END

        IF @Result IN (1, 2, 3, -5)
            UPDATE dbo.V3M_FIN_ApprovalRequest
            SET Status         = CASE @Result WHEN 1 THEN 'PROCESSING' WHEN 2 THEN 'REJECTED' WHEN 3 THEN 'APPROVED' ELSE 'FAILED' END,
                CheckerId      = @CheckerId, CheckerName = @CheckerName, DecidedDate = GETDATE(), CheckerRemarks = @Remarks,
                CompletedDate  = CASE WHEN @Result IN (2, -5) THEN GETDATE() END,
                ResultMessage  = CASE WHEN @Result = -5 THEN 'Document was changed or cancelled after the request was sent.' END
            WHERE RequestId = @RequestId;

        COMMIT TRANSACTION;

        IF @Result = 1
            SELECT RequestId, GroupCode, BranchCode, RequestType, Operation, DocumentId, DocumentNo, PayloadJson, MakerId, MakerName
            FROM dbo.V3M_FIN_ApprovalRequest WHERE RequestId = @RequestId;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        INSERT INTO Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
        VALUES ('Finance', 'FeeApproval', 'V3M_FIN_UspDecideApprovalRequest', ERROR_MESSAGE(), GETDATE());
        THROW;
    END CATCH
END
GO
-- @RequestId = 0: the approved refund of @DocumentId is used now
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspCompleteApprovalRequest
    @RequestId BIGINT, @DocumentId BIGINT = 0, @GroupCode VARCHAR(10), @BranchCode VARCHAR(10),
    @Success BIT, @ResultMessage NVARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.V3M_FIN_ApprovalRequest
    SET Status = CASE WHEN @Success = 1 THEN 'COMPLETED' ELSE 'FAILED' END, ResultMessage = @ResultMessage, CompletedDate = GETDATE()
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode
      AND ((@RequestId > 0 AND RequestId = @RequestId AND Status = 'PROCESSING')
           OR (@RequestId = 0 AND DocumentId = @DocumentId AND RequestType = 'RECEIPT_CANCEL' AND Operation = 'REFUND' AND Status = 'APPROVED'));
END
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetApprovalRequestList
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @UserId INT, @Status VARCHAR(12) = NULL   -- NULL = all, OPEN = still to be done
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @IsApprover BIT = CASE WHEN EXISTS (
        SELECT 1 FROM dbo.MstUsers u
        INNER JOIN dbo.MstRoles r ON r.RoleId = u.RoleId AND ISNULL(r.IsValid, 0) = 1
        INNER JOIN dbo.DefaultSettings s ON s.GroupCode = @GroupCode AND s.BranchCode = @BranchCode AND s.KeyName = 'FeeApprovalRoles'
        CROSS APPLY STRING_SPLIT(s.KeyValue, ',') v
        WHERE u.UserSid = @UserId AND ISNULL(u.IsValid, 1) = 1 AND LTRIM(RTRIM(v.value)) = r.RoleName) THEN 1 ELSE 0 END;

    SELECT TOP 500 a.RequestId, a.RequestType, a.Operation, a.DocumentId, a.DocumentNo, a.StudentId, st.StudentName, st.ClassCode,
           a.Amount, a.ReceivedAmount, a.Summary, a.Reason, a.Status, a.MakerName, a.CreatedDate, a.CheckerName, a.DecidedDate,
           a.CheckerRemarks, a.ResultMessage,
           CAST(CASE WHEN a.MakerId = @UserId THEN 1 ELSE 0 END AS BIT) AS IsOwn,
           CAST(CASE WHEN @IsApprover = 1 AND a.MakerId <> @UserId AND a.Status = 'PENDING' THEN 1 ELSE 0 END AS BIT) AS CanApprove,
           CAST(CASE WHEN @IsApprover = 1 AND a.MakerId <> @UserId
                      AND (a.Status IN ('PENDING', 'APPROVED') OR (a.Status = 'PROCESSING' AND a.DecidedDate < DATEADD(MINUTE, -10, GETDATE())))
                     THEN 1 ELSE 0 END AS BIT) AS CanReject
    FROM dbo.V3M_FIN_ApprovalRequest a
    OUTER APPLY (SELECT TOP 1 v.StudentName, v.ClassCode FROM dbo.vwStudentMiniDetails v
                 WHERE v.StudentId = a.StudentId AND v.SessionId = a.SessionId) st
    WHERE a.GroupCode = @GroupCode AND a.BranchCode = @BranchCode
      AND (@IsApprover = 1 OR a.MakerId = @UserId)
      AND (@Status IS NULL OR a.Status = @Status OR (@Status = 'OPEN' AND a.Status IN ('PENDING', 'APPROVED', 'PROCESSING')))
    ORDER BY CASE WHEN a.Status = 'PENDING' THEN 0 ELSE 1 END, a.RequestId DESC;
END
GO
