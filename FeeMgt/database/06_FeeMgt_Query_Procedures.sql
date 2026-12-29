/* =====================================================================
   SchoolEye 2.0 - FeeMgt query procedures for the API and admin dashboard
   Read-only. Paged lists return TotalCount on every row.
   ===================================================================== */
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetMasters
    @GroupCode INT, @BranchCode INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT HeadId, HeadName, DisplayOrder, IncomeAccountCode, IsActive
    FROM dbo.FEE_FeeHeadGLMap WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode ORDER BY DisplayOrder, HeadId;
    SELECT AccountCode, AccountName, AccountType, AccountRole, IsPlaceholder FROM dbo.FEE_GLAccount ORDER BY AccountCode;
    SELECT GroupCode, BranchCode, PeriodStart, PeriodEnd, Status, ClosedBy, ClosedAtUtc
    FROM dbo.FEE_PostingPeriod WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode ORDER BY PeriodStart;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_SearchStudents
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @Search NVARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT TOP (200) d.StudentNo, d.StudentName, d.ClassCode, d.Section, d.GuardianName, d.Mobile, d.UsesTransport, d.IsActive,
           ISNULL(b.ReceivableBalance, 0) AS Outstanding, ISNULL(b.AdvanceBalance, 0) AS Advance
    FROM dbo.FEE_StudentDirectory d
    LEFT JOIN dbo.FEE_StudentBalance b ON b.GroupCode = d.GroupCode AND b.BranchCode = d.BranchCode AND b.SessionFor = d.SessionFor AND b.StudentNo = d.StudentNo
    WHERE d.GroupCode = @GroupCode AND d.BranchCode = @BranchCode AND d.SessionFor = @SessionFor
      AND (@Search IS NULL OR d.StudentNo LIKE CONCAT('%', @Search, '%') OR d.StudentName LIKE CONCAT('%', @Search, '%')
           OR d.ClassCode LIKE CONCAT('%', @Search, '%') OR d.Mobile LIKE CONCAT('%', @Search, '%'))
    ORDER BY d.ClassCode, d.StudentName;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetStudentAccount
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    -- 1 profile + reconciled position
    SELECT d.StudentNo, d.StudentName, d.ClassCode, d.Section, d.GuardianName, d.Mobile, d.UsesTransport,
           ISNULL(p.FHL_Receivable, 0) AS Outstanding, ISNULL(p.AL_Available, 0) AS Advance,
           ISNULL(p.GL_Receivable, 0) AS GLReceivable, ISNULL(p.GL_Advance, 0) AS GLAdvance, ISNULL(p.ReconStatus, 'OK') AS ReconStatus,
           (SELECT ISNULL(SUM(CurrentAmount), 0) FROM dbo.FEE_Receipt r WHERE r.GroupCode = d.GroupCode AND r.BranchCode = d.BranchCode
                AND r.SessionFor = d.SessionFor AND r.StudentNo = d.StudentNo) AS TotalCollected,
           (SELECT ISNULL(SUM(Amount), 0) FROM dbo.FEE_Refund f WHERE f.GroupCode = d.GroupCode AND f.BranchCode = d.BranchCode
                AND f.SessionFor = d.SessionFor AND f.StudentNo = d.StudentNo AND f.Status = 'PAID') AS TotalRefunded
    FROM dbo.FEE_StudentDirectory d
    LEFT JOIN dbo.vw_FEE_StudentPosition p ON p.GroupCode = d.GroupCode AND p.BranchCode = d.BranchCode AND p.SessionFor = d.SessionFor AND p.StudentNo = d.StudentNo
    WHERE d.GroupCode = @GroupCode AND d.BranchCode = @BranchCode AND d.SessionFor = @SessionFor AND d.StudentNo = @StudentNo;
    -- 2 challans
    SELECT c.ChallanId, c.ChallanNo, c.ChallanType, c.ChallanDate, c.DueDate, c.Status, c.CurrentVersion,
           SUM(o.Demand) AS Demand, SUM(o.PaidFromReceipts + o.PaidFromAdvance) AS Paid, SUM(o.Outstanding) AS Outstanding
    FROM dbo.FEE_Challan c JOIN dbo.vw_FEE_ChallanLineOutstanding o ON o.ChallanId = c.ChallanId
    WHERE c.GroupCode = @GroupCode AND c.BranchCode = @BranchCode AND c.SessionFor = @SessionFor AND c.StudentNo = @StudentNo
    GROUP BY c.ChallanId, c.ChallanNo, c.ChallanType, c.ChallanDate, c.DueDate, c.Status, c.CurrentVersion
    ORDER BY c.ChallanDate DESC, c.ChallanId DESC;
    -- 3 receipts
    SELECT r.ReceiptId, r.ReceiptNo, r.ReceiptDate, r.PaymentMode, r.Channel, r.OriginalAmount, r.CurrentAmount, r.Status, r.RevisionNo,
           r.ClearanceStatus, r.SettleDate, r.InstrumentRef
    FROM dbo.FEE_Receipt r
    WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionFor = @SessionFor AND r.StudentNo = @StudentNo
    ORDER BY r.ReceiptDate DESC, r.ReceiptId DESC;
    -- 4 advance lots
    SELECT l.LotId, l.OriginType, r.ReceiptNo AS SourceReceiptNo, c.ChallanNo AS ProvenanceChallanNo, l.ProvenanceHeadId, l.ProvenanceMonthNo,
           l.OriginalAmount, l.RemainingAmount, e.TransDate AS CreatedOn
    FROM dbo.FEE_AdvanceLot l JOIN dbo.FEE_Receipt r ON r.ReceiptId = l.SourceReceiptId
    LEFT JOIN dbo.FEE_Challan c ON c.ChallanId = l.ProvenanceChallanId
    JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = l.CreatedFinancialEventId
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = @SessionFor AND l.StudentNo = @StudentNo
    ORDER BY l.LotId;
    -- 5 statement
    SELECT s.StudentLedgerId, s.TransDate, e.EventType, e.SourceDocumentType, s.SubAccount, s.CrDr, s.Amount, s.BalanceBefore, s.BalanceAfter,
           c.ChallanNo, r.ReceiptNo, s.Narration, s.FinancialEventId
    FROM dbo.FEE_StudentLedger s JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = s.FinancialEventId
    LEFT JOIN dbo.FEE_Challan c ON c.ChallanId = s.ChallanId LEFT JOIN dbo.FEE_Receipt r ON r.ReceiptId = s.ReceiptId
    WHERE s.GroupCode = @GroupCode AND s.BranchCode = @BranchCode AND s.SessionFor = @SessionFor AND s.StudentNo = @StudentNo
    ORDER BY s.StudentLedgerId;
    -- 6 refunds
    SELECT RefundId, RequestNo, RefundNo, Amount, PaymentMode, Status, ReasonCode, RequestedBy, RequestedAtUtc, ApprovedBy, PaymentRef, PaidAtUtc
    FROM dbo.FEE_Refund WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND StudentNo = @StudentNo
    ORDER BY RefundId DESC;
    -- 7 adjustments
    SELECT a.AdjustmentId, a.AdjustmentNo, a.Amount, a.IsReversal, a.ReversalOfAdjustmentId, a.MakerId, a.CheckerId, e.TransDate,
           (SELECT ISNULL(SUM(v.ActiveAmount), 0) FROM dbo.vw_FEE_AllocationActive v JOIN dbo.FEE_Allocation x ON x.AllocationId = v.AllocationId
             WHERE x.AdvanceAdjustmentId = a.AdjustmentId) AS ActiveAmount
    FROM dbo.FEE_AdvanceAdjustment a JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = a.FinancialEventId
    WHERE a.GroupCode = @GroupCode AND a.BranchCode = @BranchCode AND a.SessionFor = @SessionFor AND a.StudentNo = @StudentNo
    ORDER BY a.AdjustmentId DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetChallans
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20) = NULL, @Status VARCHAR(12) = NULL,
    @FromDate DATE = NULL, @ToDate DATE = NULL, @Search NVARCHAR(100) = NULL, @PageNo INT = 1, @PageSize INT = 25
AS
BEGIN
    SET NOCOUNT ON;
    WITH x AS (
        SELECT c.ChallanId, c.ChallanNo, c.StudentNo, d.StudentName, d.ClassCode, c.ChallanType, c.ChallanDate, c.DueDate, c.Status, c.CurrentVersion,
               SUM(o.Demand) AS Demand, SUM(o.PaidFromReceipts + o.PaidFromAdvance) AS Paid, SUM(o.Outstanding) AS Outstanding
        FROM dbo.FEE_Challan c
        JOIN dbo.vw_FEE_ChallanLineOutstanding o ON o.ChallanId = c.ChallanId
        LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = c.GroupCode AND d.BranchCode = c.BranchCode AND d.SessionFor = c.SessionFor AND d.StudentNo = c.StudentNo
        WHERE c.GroupCode = @GroupCode AND c.BranchCode = @BranchCode AND c.SessionFor = @SessionFor
          AND (@StudentNo IS NULL OR c.StudentNo = @StudentNo) AND (@Status IS NULL OR c.Status = @Status)
          AND (@FromDate IS NULL OR c.ChallanDate >= @FromDate) AND (@ToDate IS NULL OR c.ChallanDate <= @ToDate)
          AND (@Search IS NULL OR c.ChallanNo LIKE CONCAT('%', @Search, '%') OR c.StudentNo LIKE CONCAT('%', @Search, '%') OR d.StudentName LIKE CONCAT('%', @Search, '%'))
        GROUP BY c.ChallanId, c.ChallanNo, c.StudentNo, d.StudentName, d.ClassCode, c.ChallanType, c.ChallanDate, c.DueDate, c.Status, c.CurrentVersion)
    SELECT *, COUNT(*) OVER () AS TotalCount FROM x
    ORDER BY ChallanDate DESC, ChallanId DESC
    OFFSET (CASE WHEN @PageNo < 1 THEN 0 ELSE @PageNo - 1 END) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetChallanDetail
    @ChallanId BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT c.ChallanId, c.ChallanNo, c.GroupCode, c.BranchCode, c.SessionFor, c.StudentNo, d.StudentName, d.ClassCode, c.ChallanType,
           c.ChallanDate, c.DueDate, c.Status, c.CurrentVersion, c.ReplacesChallanId, rc.ChallanNo AS ReplacesChallanNo,
           c.RelatedChallanId, lc.ChallanNo AS RelatedChallanNo, c.CreatedBy, c.CreatedFinancialEventId
    FROM dbo.FEE_Challan c
    LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = c.GroupCode AND d.BranchCode = c.BranchCode AND d.SessionFor = c.SessionFor AND d.StudentNo = c.StudentNo
    LEFT JOIN dbo.FEE_Challan rc ON rc.ChallanId = c.ReplacesChallanId
    LEFT JOIN dbo.FEE_Challan lc ON lc.ChallanId = c.RelatedChallanId
    WHERE c.ChallanId = @ChallanId;

    SELECT o.ChallanLineId, o.HeadId, m.HeadName, o.MonthNoFor, o.DisplayOrder, cl.OriginalAmount, o.Demand, o.PaidFromReceipts, o.PaidFromAdvance, o.Outstanding
    FROM dbo.vw_FEE_ChallanLineOutstanding o
    JOIN dbo.FEE_ChallanLine cl ON cl.ChallanLineId = o.ChallanLineId
    LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = o.GroupCode AND m.BranchCode = o.BranchCode AND m.HeadId = o.HeadId
    WHERE o.ChallanId = @ChallanId ORDER BY o.DisplayOrder, o.MonthNoFor;

    SELECT a.AllocationId, a.FundingType, a.ChallanLineId, a.HeadId, a.MonthNoFor, a.AllocatedAmount, a.ReleasedAmount, a.ActiveAmount,
           r.ReceiptId, COALESCE(r.ReceiptNo, lr.ReceiptNo) AS ReceiptNo, a.SourceLotId, adj.AdjustmentNo, x.AllocationKind, e.TransDate
    FROM dbo.vw_FEE_AllocationActive a
    JOIN dbo.FEE_Allocation x ON x.AllocationId = a.AllocationId
    JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = x.FinancialEventId
    LEFT JOIN dbo.FEE_Receipt r ON r.ReceiptId = a.ReceiptId
    LEFT JOIN dbo.FEE_Receipt lr ON lr.ReceiptId = a.LotSourceReceiptId
    LEFT JOIN dbo.FEE_AdvanceAdjustment adj ON adj.AdjustmentId = x.AdvanceAdjustmentId
    WHERE a.ChallanId = @ChallanId ORDER BY a.AllocationId;

    SELECT am.AmendmentId, am.AmendmentNo, am.FromVersion, am.ToVersion, am.ReasonCode, am.Remarks, am.MakerId, am.CheckerId, am.CreatedAtUtc,
           al.HeadId, al.MonthNoFor, al.OldAmount, al.NewAmount, al.DeltaAmount, al.ReleasedToAdvance
    FROM dbo.FEE_ChallanAmendment am JOIN dbo.FEE_ChallanAmendmentLine al ON al.AmendmentId = am.AmendmentId
    WHERE am.ChallanId = @ChallanId ORDER BY am.AmendmentId, al.AmendmentLineId;

    SELECT TOP (1) cc.CancellationId, cc.CancellationNo, cc.ReasonCode, cc.Remarks, cc.MakerId, cc.CheckerId, cc.ReleasedToAdvance, cc.CreatedAtUtc, cc.FinancialEventId,
           cc.ReopenedFinancialEventId, v.Demand, v.DuplicateOf
    FROM dbo.FEE_ChallanCancellation cc LEFT JOIN dbo.vw_FEE_ReopenableChallan v ON v.CancellationId = cc.CancellationId
    WHERE cc.ChallanId = @ChallanId ORDER BY cc.CancellationId DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetOpenLines
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT o.ChallanLineId, o.ChallanId, o.ChallanNo, c.ChallanDate, c.DueDate, o.HeadId, m.HeadName, o.MonthNoFor, o.DisplayOrder,
           o.Demand, o.PaidFromReceipts + o.PaidFromAdvance AS Paid, o.Outstanding
    FROM dbo.vw_FEE_ChallanLineOutstanding o
    JOIN dbo.FEE_Challan c ON c.ChallanId = o.ChallanId
    LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = o.GroupCode AND m.BranchCode = o.BranchCode AND m.HeadId = o.HeadId
    WHERE o.GroupCode = @GroupCode AND o.BranchCode = @BranchCode AND o.SessionFor = @SessionFor AND o.StudentNo = @StudentNo
      AND o.ChallanStatus <> 'CANCELLED' AND o.Outstanding > 0
    ORDER BY c.ChallanDate, c.ChallanId, o.DisplayOrder, o.MonthNoFor;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetReceipts
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20) = NULL, @PaymentMode VARCHAR(10) = NULL,
    @Status VARCHAR(12) = NULL, @FromDate DATE = NULL, @ToDate DATE = NULL, @Search NVARCHAR(100) = NULL, @PageNo INT = 1, @PageSize INT = 25
AS
BEGIN
    SET NOCOUNT ON;
    SELECT r.ReceiptId, r.ReceiptNo, r.ReceiptDate, r.StudentNo, d.StudentName, d.ClassCode, r.Channel, r.PaymentMode, r.InstrumentRef, r.BankTransId,
           r.OriginalAmount, r.CurrentAmount, r.Status, r.RevisionNo, r.ClearanceStatus, r.SettleDate, r.UTRNo, r.CreatedBy,
           COUNT(*) OVER () AS TotalCount
    FROM dbo.FEE_Receipt r
    LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = r.GroupCode AND d.BranchCode = r.BranchCode AND d.SessionFor = r.SessionFor AND d.StudentNo = r.StudentNo
    WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionFor = @SessionFor
      AND (@StudentNo IS NULL OR r.StudentNo = @StudentNo) AND (@PaymentMode IS NULL OR r.PaymentMode = @PaymentMode)
      AND (@Status IS NULL OR r.Status = @Status) AND (@FromDate IS NULL OR r.ReceiptDate >= @FromDate) AND (@ToDate IS NULL OR r.ReceiptDate <= @ToDate)
      AND (@Search IS NULL OR r.ReceiptNo LIKE CONCAT('%', @Search, '%') OR r.StudentNo LIKE CONCAT('%', @Search, '%')
           OR d.StudentName LIKE CONCAT('%', @Search, '%') OR r.InstrumentRef LIKE CONCAT('%', @Search, '%'))
    ORDER BY r.ReceiptDate DESC, r.ReceiptId DESC
    OFFSET (CASE WHEN @PageNo < 1 THEN 0 ELSE @PageNo - 1 END) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetReceiptDetail
    @ReceiptId BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT r.*, d.StudentName, d.ClassCode, a.AccountName AS CashAccountName
    FROM dbo.FEE_Receipt r
    LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = r.GroupCode AND d.BranchCode = r.BranchCode AND d.SessionFor = r.SessionFor AND d.StudentNo = r.StudentNo
    LEFT JOIN dbo.FEE_GLAccount a ON a.AccountCode = r.CashAccountCode
    WHERE r.ReceiptId = @ReceiptId;

    SELECT v.AllocationId, v.ChallanId, c.ChallanNo, v.ChallanLineId, v.HeadId, m.HeadName, v.MonthNoFor, v.AllocatedAmount, v.ReleasedAmount, v.ActiveAmount,
           x.AllocationKind, v.FundingType, v.SourceLotId, v.ReceiptId, v.StudentNo, adj.AdjustmentNo
    FROM dbo.vw_FEE_AllocationActive v
    JOIN dbo.FEE_Allocation x ON x.AllocationId = v.AllocationId
    JOIN dbo.FEE_Challan c ON c.ChallanId = v.ChallanId
    LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = v.GroupCode AND m.BranchCode = v.BranchCode AND m.HeadId = v.HeadId
    LEFT JOIN dbo.FEE_AdvanceAdjustment adj ON adj.AdjustmentId = x.AdvanceAdjustmentId
    WHERE v.ReceiptId = @ReceiptId OR v.LotSourceReceiptId = @ReceiptId
    ORDER BY v.AllocationId;

    SELECT RevisionId, RevisionNo, RevisionType, FieldName, OldValue, NewValue, AmountDelta, EvidenceRef, ReasonCode, Remarks, MakerId, CheckerId,
           Status, FinancialEventId, CreatedAtUtc
    FROM dbo.FEE_ReceiptRevision WHERE ReceiptId = @ReceiptId ORDER BY RevisionNo;

    SELECT l.LotId, l.StudentNo, l.OriginType, c.ChallanNo AS ProvenanceChallanNo, l.ProvenanceHeadId, l.ProvenanceMonthNo, l.OriginalAmount, l.RemainingAmount
    FROM dbo.FEE_AdvanceLot l LEFT JOIN dbo.FEE_Challan c ON c.ChallanId = l.ProvenanceChallanId
    WHERE l.SourceReceiptId = @ReceiptId ORDER BY l.LotId;

    SELECT * FROM dbo.vw_FEE_ReceiptConservation WHERE ReceiptId = @ReceiptId;

    -- cancelled challans this receipt had paid: cancelling the receipt can reopen them
    SELECT v.ChallanId, v.ChallanNo, v.StudentNo, v.Demand, v.DuplicateOf, p.PaidByThisReceipt
    FROM dbo.vw_FEE_ReopenableChallan v
    CROSS APPLY (SELECT SUM(rel.Amount) AS PaidByThisReceipt
                 FROM dbo.FEE_AllocationRelease rel JOIN dbo.FEE_Allocation a ON a.AllocationId = rel.AllocationId
                 LEFT JOIN dbo.FEE_AdvanceLot lot ON lot.LotId = a.SourceLotId
                 WHERE rel.FinancialEventId = v.CancelFinancialEventId AND a.ChallanId = v.ChallanId
                   AND rel.ReleaseType <> 'RECEIPT_EDIT'      -- fee taken off on purpose while editing this receipt: not offered
                   AND (a.ReceiptId = @ReceiptId OR lot.SourceReceiptId = @ReceiptId)) p
    WHERE p.PaidByThisReceipt > 0 ORDER BY v.ChallanId;
END;
GO

/* Lines the receipt edit screen can change: everything this receipt pays now, plus the student's other open lines. */
CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetReceiptEditLines
    @ReceiptId BIGINT, @GroupCode INT, @BranchCode INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT o.ChallanLineId, o.ChallanId, o.ChallanNo, o.HeadId, m.HeadName, o.MonthNoFor, o.Demand, o.Outstanding, p.PaidByThisReceipt,
           CAST(CASE WHEN e.EventType = 'RECEIPT_EDIT' THEN 1 ELSE 0 END AS BIT) AS AddedByReceiptEdit
    FROM dbo.FEE_Receipt r
    JOIN dbo.vw_FEE_ChallanLineOutstanding o ON o.GroupCode = r.GroupCode AND o.BranchCode = r.BranchCode AND o.SessionFor = r.SessionFor AND o.StudentNo = r.StudentNo
    JOIN dbo.FEE_Challan c ON c.ChallanId = o.ChallanId
    JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = c.CreatedFinancialEventId
    CROSS APPLY (SELECT ISNULL(SUM(a.ActiveAmount), 0) AS PaidByThisReceipt FROM dbo.vw_FEE_AllocationActive a
                 WHERE a.ChallanLineId = o.ChallanLineId AND (a.ReceiptId = r.ReceiptId OR a.LotSourceReceiptId = r.ReceiptId)) p
    LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = o.GroupCode AND m.BranchCode = o.BranchCode AND m.HeadId = o.HeadId
    WHERE r.ReceiptId = @ReceiptId AND r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode
      AND o.ChallanStatus <> 'CANCELLED' AND (o.Outstanding > 0 OR p.PaidByThisReceipt > 0)
    ORDER BY c.ChallanDate, c.ChallanId, o.DisplayOrder, o.MonthNoFor;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetAdvanceLots
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20) = NULL, @OnlyOpen BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SELECT l.LotId, l.StudentNo, d.StudentName, l.OriginType, r.ReceiptNo AS SourceReceiptNo, l.SourceReceiptId, c.ChallanNo AS ProvenanceChallanNo,
           l.ProvenanceHeadId, l.ProvenanceMonthNo, l.OriginalAmount, l.RemainingAmount, e.TransDate AS CreatedOn
    FROM dbo.FEE_AdvanceLot l
    JOIN dbo.FEE_Receipt r ON r.ReceiptId = l.SourceReceiptId
    JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = l.CreatedFinancialEventId
    LEFT JOIN dbo.FEE_Challan c ON c.ChallanId = l.ProvenanceChallanId
    LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = l.GroupCode AND d.BranchCode = l.BranchCode AND d.SessionFor = l.SessionFor AND d.StudentNo = l.StudentNo
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = @SessionFor
      AND (@StudentNo IS NULL OR l.StudentNo = @StudentNo) AND (@OnlyOpen = 0 OR l.RemainingAmount > 0)
    ORDER BY l.StudentNo, l.LotId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetAdjustments
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT a.AdjustmentId, a.AdjustmentNo, a.StudentNo, d.StudentName, a.Amount, a.IsReversal, a.ReversalOfAdjustmentId, ro.AdjustmentNo AS ReversalOfNo,
           a.ReasonCode, a.MakerId, a.CheckerId, e.TransDate,
           (SELECT ISNULL(SUM(v.ActiveAmount), 0) FROM dbo.vw_FEE_AllocationActive v JOIN dbo.FEE_Allocation x ON x.AllocationId = v.AllocationId
             WHERE x.AdvanceAdjustmentId = a.AdjustmentId) AS ActiveAmount
    FROM dbo.FEE_AdvanceAdjustment a
    JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = a.FinancialEventId
    LEFT JOIN dbo.FEE_AdvanceAdjustment ro ON ro.AdjustmentId = a.ReversalOfAdjustmentId
    LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = a.GroupCode AND d.BranchCode = a.BranchCode AND d.SessionFor = a.SessionFor AND d.StudentNo = a.StudentNo
    WHERE a.GroupCode = @GroupCode AND a.BranchCode = @BranchCode AND a.SessionFor = @SessionFor AND (@StudentNo IS NULL OR a.StudentNo = @StudentNo)
    ORDER BY a.AdjustmentId DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetTransfers
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT t.TransferId, t.TransferNo, t.FromStudentNo, t.ToStudentNo, t.Amount, t.ReasonCode, t.MakerId, t.CheckerId, t.Status, e.TransDate
    FROM dbo.FEE_AdvanceTransfer t JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = t.FinancialEventId
    WHERE t.GroupCode = @GroupCode AND t.FromBranchCode = @BranchCode AND t.FromSessionFor = @SessionFor
    ORDER BY t.TransferId DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetRefunds
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @Status VARCHAR(10) = NULL, @StudentNo VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT f.RefundId, f.RequestNo, f.RefundNo, f.StudentNo, d.StudentName, f.Amount, f.PaymentMode, f.BeneficiaryName, f.BeneficiaryAccountRef,
           f.Status, f.ReasonCode, f.Remarks, f.RequestedBy, f.RequestedAtUtc, f.ApprovedBy, f.ApprovedAtUtc, f.PaymentRef, f.PaidAtUtc, f.FinancialEventId,
           ISNULL(b.AdvanceBalance, 0) AS AvailableAdvance
    FROM dbo.FEE_Refund f
    LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = f.GroupCode AND d.BranchCode = f.BranchCode AND d.SessionFor = f.SessionFor AND d.StudentNo = f.StudentNo
    LEFT JOIN dbo.FEE_StudentBalance b ON b.GroupCode = f.GroupCode AND b.BranchCode = f.BranchCode AND b.SessionFor = f.SessionFor AND b.StudentNo = f.StudentNo
    WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode AND f.SessionFor = @SessionFor
      AND (@Status IS NULL OR f.Status = @Status) AND (@StudentNo IS NULL OR f.StudentNo = @StudentNo)
    ORDER BY f.RefundId DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetApprovals
    @GroupCode INT, @BranchCode INT, @Status VARCHAR(10) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT TOP (500) RequestId, SessionFor, StudentNo, RequestType, DocumentRef, Summary, Amount, MakerId, RequestedAtUtc, Status, CheckerId,
           DecidedAtUtc, DecisionRemarks, FinancialEventId, ResultMessage
    FROM dbo.FEE_ApprovalRequest
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND (@Status IS NULL OR Status = @Status)
    ORDER BY CASE WHEN Status = 'PENDING' THEN 0 ELSE 1 END, RequestId DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetFeeHeadLedger
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20) = NULL, @ChallanId BIGINT = NULL,
    @FromDate DATE = NULL, @ToDate DATE = NULL, @TransType VARCHAR(30) = NULL, @PageNo INT = 1, @PageSize INT = 50
AS
BEGIN
    SET NOCOUNT ON;
    SELECT f.TransId, f.TransDate, f.RefId AS StudentNo, f.Bucket, f.HeadId, m.HeadName, f.MonthNoFor, f.Amount, f.CrDr, f.TransType,
           c.ChallanNo, r.ReceiptNo, f.AllocationId, f.AdvanceTxnId, f.ReversalOfTransId, f.Narration, f.FinancialEventId, f.SourceDocumentType,
           f.GLJournalId, f.TransBy, f.ApprovedBy, COUNT(*) OVER () AS TotalCount
    FROM dbo.FEE_FeeHeadLedger f
    LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = f.GroupCode AND m.BranchCode = f.BranchCode AND m.HeadId = f.HeadId
    LEFT JOIN dbo.FEE_Challan c ON c.ChallanId = f.ChallanId
    LEFT JOIN dbo.FEE_Receipt r ON r.ReceiptId = f.ReceiptId
    WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode AND f.SessionFor = @SessionFor
      AND (@StudentNo IS NULL OR f.RefId = @StudentNo) AND (@ChallanId IS NULL OR f.ChallanId = @ChallanId)
      AND (@FromDate IS NULL OR f.TransDate >= @FromDate) AND (@ToDate IS NULL OR f.TransDate <= @ToDate)
      AND (@TransType IS NULL OR f.TransType = @TransType)
    ORDER BY f.TransId DESC
    OFFSET (CASE WHEN @PageNo < 1 THEN 0 ELSE @PageNo - 1 END) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetStudentLedger
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20) = NULL, @PageNo INT = 1, @PageSize INT = 50
AS
BEGIN
    SET NOCOUNT ON;
    SELECT s.StudentLedgerId, s.TransDate, s.StudentNo, e.EventType, s.SubAccount, s.CrDr, s.Amount, s.BalanceBefore, s.BalanceAfter,
           c.ChallanNo, r.ReceiptNo, s.Narration, s.FinancialEventId, COUNT(*) OVER () AS TotalCount
    FROM dbo.FEE_StudentLedger s JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = s.FinancialEventId
    LEFT JOIN dbo.FEE_Challan c ON c.ChallanId = s.ChallanId LEFT JOIN dbo.FEE_Receipt r ON r.ReceiptId = s.ReceiptId
    WHERE s.GroupCode = @GroupCode AND s.BranchCode = @BranchCode AND s.SessionFor = @SessionFor AND (@StudentNo IS NULL OR s.StudentNo = @StudentNo)
    ORDER BY s.StudentLedgerId DESC
    OFFSET (CASE WHEN @PageNo < 1 THEN 0 ELSE @PageNo - 1 END) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetAdvanceLedger
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20) = NULL, @PageNo INT = 1, @PageSize INT = 50
AS
BEGIN
    SET NOCOUNT ON;
    SELECT a.AdvanceTxnId, a.TransDate, a.StudentNo, a.LotId, a.CrDr, a.Amount, a.TransType, a.AvailableBefore, a.AvailableAfter,
           r.ReceiptNo AS SourceReceiptNo, a.AllocationId, a.ReleaseId, a.RefundId, a.TransferId, a.Narration, a.FinancialEventId, COUNT(*) OVER () AS TotalCount
    FROM dbo.FEE_AdvanceLedger a JOIN dbo.FEE_Receipt r ON r.ReceiptId = a.SourceReceiptId
    WHERE a.GroupCode = @GroupCode AND a.BranchCode = @BranchCode AND a.SessionFor = @SessionFor AND (@StudentNo IS NULL OR a.StudentNo = @StudentNo)
    ORDER BY a.AdvanceTxnId DESC
    OFFSET (CASE WHEN @PageNo < 1 THEN 0 ELSE @PageNo - 1 END) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetJournals
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @FromDate DATE = NULL, @ToDate DATE = NULL, @AccountCode VARCHAR(20) = NULL,
    @PageNo INT = 1, @PageSize INT = 25
AS
BEGIN
    SET NOCOUNT ON;
    SELECT j.GLJournalId, j.JournalNo, j.PostingDate, j.Memo, j.Status, j.FinancialEventId, e.EventType, e.StudentNo,
           (SELECT SUM(Debit) FROM dbo.FEE_GLJournalLine l WHERE l.GLJournalId = j.GLJournalId) AS TotalDebit,
           (SELECT SUM(Credit) FROM dbo.FEE_GLJournalLine l WHERE l.GLJournalId = j.GLJournalId) AS TotalCredit,
           j.IsTallySynced, COUNT(*) OVER () AS TotalCount
    FROM dbo.FEE_GLJournal j JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = j.FinancialEventId
    WHERE j.GroupCode = @GroupCode AND j.BranchCode = @BranchCode AND j.SessionFor = @SessionFor
      AND (@FromDate IS NULL OR j.PostingDate >= @FromDate) AND (@ToDate IS NULL OR j.PostingDate <= @ToDate)
      AND (@AccountCode IS NULL OR EXISTS (SELECT 1 FROM dbo.FEE_GLJournalLine l WHERE l.GLJournalId = j.GLJournalId AND l.AccountCode = @AccountCode))
    ORDER BY j.GLJournalId DESC
    OFFSET (CASE WHEN @PageNo < 1 THEN 0 ELSE @PageNo - 1 END) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetJournalLines
    @GLJournalId BIGINT, @GroupCode INT, @BranchCode INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT j.JournalNo, j.PostingDate, l.LineNumber, l.AccountCode, a.AccountName, l.Debit, l.Credit, l.StudentNo, l.HeadId, l.MonthNoFor, l.Narration
    FROM dbo.FEE_GLJournal j JOIN dbo.FEE_GLJournalLine l ON l.GLJournalId = j.GLJournalId JOIN dbo.FEE_GLAccount a ON a.AccountCode = l.AccountCode
    WHERE j.GLJournalId = @GLJournalId AND j.GroupCode = @GroupCode AND j.BranchCode = @BranchCode ORDER BY l.LineNumber;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetTrialBalance
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @AsOfDate DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT a.AccountCode, a.AccountName, a.AccountType, a.AccountRole,
           ISNULL(SUM(l.Debit), 0) AS TotalDebit, ISNULL(SUM(l.Credit), 0) AS TotalCredit,
           ISNULL(SUM(l.Debit), 0) - ISNULL(SUM(l.Credit), 0) AS NetDebit
    FROM dbo.FEE_GLAccount a
    LEFT JOIN dbo.FEE_GLJournalLine l ON l.AccountCode = a.AccountCode
         AND EXISTS (SELECT 1 FROM dbo.FEE_GLJournal j WHERE j.GLJournalId = l.GLJournalId AND j.Status = 'POSTED' AND j.GroupCode = @GroupCode
                     AND j.BranchCode = @BranchCode AND j.SessionFor = @SessionFor AND (@AsOfDate IS NULL OR j.PostingDate <= @AsOfDate))
    GROUP BY a.AccountCode, a.AccountName, a.AccountType, a.AccountRole
    HAVING ISNULL(SUM(l.Debit), 0) + ISNULL(SUM(l.Credit), 0) > 0
    ORDER BY a.AccountCode;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetReconciliation
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.*, d.StudentName FROM dbo.vw_FEE_StudentPosition p
    LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = p.GroupCode AND d.BranchCode = p.BranchCode AND d.SessionFor = p.SessionFor AND d.StudentNo = p.StudentNo
    WHERE p.GroupCode = @GroupCode AND p.BranchCode = @BranchCode AND p.SessionFor = @SessionFor
    ORDER BY CASE WHEN p.ReconStatus = 'OK' THEN 1 ELSE 0 END, p.StudentNo;
    SELECT u.* FROM dbo.vw_FEE_UnbalancedJournals u JOIN dbo.FEE_GLJournal j ON j.GLJournalId = u.GLJournalId
    WHERE j.GroupCode = @GroupCode AND j.BranchCode = @BranchCode AND j.SessionFor = @SessionFor;
    SELECT * FROM dbo.vw_FEE_CollectionSummary WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor;
    SELECT c.* FROM dbo.vw_FEE_ReceiptConservation c JOIN dbo.FEE_Receipt r ON r.ReceiptId = c.ReceiptId
    WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionFor = @SessionFor AND c.Difference <> 0;
    SELECT x.* FROM dbo.vw_FEE_EventCrossCheck x JOIN dbo.FEE_FinancialEvent e ON e.FinancialEventId = x.FinancialEventId
    WHERE e.GroupCode = @GroupCode AND e.BranchCode = @BranchCode AND e.SessionFor = @SessionFor AND x.ReconStatus <> 'OK';
    SELECT c.ChallanId, c.ChallanNo, SUM(a.ActiveAmount) AS StillAllocated
    FROM dbo.FEE_Challan c JOIN dbo.vw_FEE_AllocationActive a ON a.ChallanId = c.ChallanId
    WHERE c.GroupCode = @GroupCode AND c.BranchCode = @BranchCode AND c.SessionFor = @SessionFor AND c.Status = 'CANCELLED'
    GROUP BY c.ChallanId, c.ChallanNo HAVING SUM(a.ActiveAmount) <> 0;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetEvents
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @StudentNo VARCHAR(20) = NULL, @EventType VARCHAR(30) = NULL,
    @FromDate DATE = NULL, @ToDate DATE = NULL, @PageNo INT = 1, @PageSize INT = 25
AS
BEGIN
    SET NOCOUNT ON;
    SELECT e.FinancialEventId, e.EventType, e.SourceDocumentType, e.SourceDocumentId, e.StudentNo, e.TransDate, e.PostingDate, e.ReasonCode,
           e.Remarks, e.MakerId, e.CheckerId, e.EnteredVia, e.CreatedAtUtc, COUNT(*) OVER () AS TotalCount
    FROM dbo.FEE_FinancialEvent e
    WHERE e.GroupCode = @GroupCode AND e.BranchCode = @BranchCode AND e.SessionFor = @SessionFor
      AND (@StudentNo IS NULL OR e.StudentNo = @StudentNo) AND (@EventType IS NULL OR e.EventType = @EventType)
      AND (@FromDate IS NULL OR e.TransDate >= @FromDate) AND (@ToDate IS NULL OR e.TransDate <= @ToDate)
    ORDER BY e.FinancialEventId DESC
    OFFSET (CASE WHEN @PageNo < 1 THEN 0 ELSE @PageNo - 1 END) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetEventDetail
    @FinancialEventId BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT e.FinancialEventId, e.GroupCode, e.BranchCode, e.EventType, e.SourceDocumentType, e.SourceDocumentId, e.StudentNo, e.TransDate,
           e.PostingDate, e.ReasonCode, e.Remarks, e.MakerId, e.CheckerId, e.EnteredVia, e.CreatedAtUtc, e.IdempotencyKey
    FROM dbo.FEE_FinancialEvent e WHERE e.FinancialEventId = @FinancialEventId;
    SELECT f.TransId, f.TransDate, f.RefId AS StudentNo, f.Bucket, f.HeadId, f.MonthNoFor, f.Amount, f.CrDr, f.TransType, c.ChallanNo, r.ReceiptNo,
           f.AllocationId, f.AdvanceTxnId, f.ReversalOfTransId, f.Narration
    FROM dbo.FEE_FeeHeadLedger f LEFT JOIN dbo.FEE_Challan c ON c.ChallanId = f.ChallanId LEFT JOIN dbo.FEE_Receipt r ON r.ReceiptId = f.ReceiptId
    WHERE f.FinancialEventId = @FinancialEventId ORDER BY f.TransId;
    SELECT s.StudentLedgerId, s.StudentNo, s.SubAccount, s.CrDr, s.Amount, s.BalanceBefore, s.BalanceAfter, s.Narration
    FROM dbo.FEE_StudentLedger s WHERE s.FinancialEventId = @FinancialEventId ORDER BY s.StudentLedgerId;
    SELECT a.AdvanceTxnId, a.StudentNo, a.LotId, a.CrDr, a.Amount, a.TransType, a.AvailableBefore, a.AvailableAfter, r.ReceiptNo AS SourceReceiptNo, a.Narration
    FROM dbo.FEE_AdvanceLedger a JOIN dbo.FEE_Receipt r ON r.ReceiptId = a.SourceReceiptId
    WHERE a.FinancialEventId = @FinancialEventId ORDER BY a.AdvanceTxnId;
    SELECT j.JournalNo, j.PostingDate, j.Status, l.LineNumber, l.AccountCode, ac.AccountName, l.Debit, l.Credit, l.StudentNo, l.HeadId, l.MonthNoFor, l.Narration
    FROM dbo.FEE_GLJournal j JOIN dbo.FEE_GLJournalLine l ON l.GLJournalId = j.GLJournalId JOIN dbo.FEE_GLAccount ac ON ac.AccountCode = l.AccountCode
    WHERE j.FinancialEventId = @FinancialEventId ORDER BY j.GLJournalId, l.LineNumber;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetPendingSettlement
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT r.ReceiptId, r.ReceiptNo, r.ReceiptDate, r.StudentNo, d.StudentName, r.PaymentMode, r.BankTransId, r.CurrentAmount
    FROM dbo.FEE_Receipt r
    LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = r.GroupCode AND d.BranchCode = r.BranchCode AND d.SessionFor = r.SessionFor AND d.StudentNo = r.StudentNo
    WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionFor = @SessionFor
      AND r.CashAccountCode = '1120' AND r.SettleDate IS NULL AND r.Status = 'POSTED'
    ORDER BY r.ReceiptDate, r.ReceiptId;
    SELECT r.ReceiptId, r.ReceiptNo, r.ReceiptDate, r.StudentNo, d.StudentName, r.PaymentMode, r.InstrumentRef, r.CurrentAmount
    FROM dbo.FEE_Receipt r
    LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = r.GroupCode AND d.BranchCode = r.BranchCode AND d.SessionFor = r.SessionFor AND d.StudentNo = r.StudentNo
    WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionFor = @SessionFor
      AND r.ClearanceStatus = 'PENDING' AND r.Status = 'POSTED'
    ORDER BY r.ReceiptDate, r.ReceiptId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.Usp_FEE_GetDashboard
    @GroupCode INT, @BranchCode INT, @SessionFor VARCHAR(9), @AsOfDate DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @AsOfDate = ISNULL(@AsOfDate, CAST(SYSDATETIME() AS DATE));
    DECLARE @MonthStart DATE = DATEFROMPARTS(YEAR(@AsOfDate), MONTH(@AsOfDate), 1);

    -- 1 KPIs
    SELECT
        (SELECT ISNULL(SUM(cl.CurrentAmount), 0) FROM dbo.FEE_ChallanLine cl JOIN dbo.FEE_Challan c ON c.ChallanId = cl.ChallanId
          WHERE c.GroupCode = @GroupCode AND c.BranchCode = @BranchCode AND c.SessionFor = @SessionFor AND c.Status <> 'CANCELLED') AS TotalDemand,
        (SELECT ISNULL(SUM(CurrentAmount), 0) FROM dbo.FEE_Receipt WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor) AS TotalCollected,
        (SELECT ISNULL(SUM(CurrentAmount), 0) FROM dbo.FEE_Receipt WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND ReceiptDate = @AsOfDate) AS CollectedToday,
        (SELECT ISNULL(SUM(CurrentAmount), 0) FROM dbo.FEE_Receipt WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor
            AND ReceiptDate BETWEEN @MonthStart AND @AsOfDate) AS CollectedThisMonth,
        (SELECT ISNULL(SUM(ReceivableBalance), 0) FROM dbo.FEE_StudentBalance WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor) AS TotalOutstanding,
        (SELECT ISNULL(SUM(RemainingAmount), 0) FROM dbo.FEE_AdvanceLot WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor) AS AdvanceHeld,
        (SELECT ISNULL(SUM(Amount), 0) FROM dbo.FEE_Refund WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND Status = 'PAID') AS RefundsPaid,
        (SELECT COUNT(*) FROM dbo.FEE_ApprovalRequest WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND Status = 'PENDING') AS PendingApprovals,
        (SELECT COUNT(*) FROM dbo.FEE_Refund WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND Status IN ('REQUESTED','APPROVED')) AS PendingRefunds,
        (SELECT ISNULL(SUM(CurrentAmount), 0) FROM dbo.FEE_Receipt WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor
            AND CashAccountCode = '1120' AND SettleDate IS NULL AND Status = 'POSTED') AS UnsettledGateway,
        (SELECT ISNULL(SUM(CurrentAmount), 0) FROM dbo.FEE_Receipt WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor
            AND ClearanceStatus = 'PENDING' AND Status = 'POSTED') AS UnclearedCheques,
        (SELECT COUNT(*) FROM dbo.FEE_StudentBalance WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND ReceivableBalance > 0) AS StudentsWithDues,
        (SELECT COUNT(*) FROM dbo.vw_FEE_StudentPosition WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND ReconStatus <> 'OK') AS ReconMismatches,
        (SELECT COUNT(*) FROM dbo.FEE_Challan WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor
            AND Status IN ('OPEN','PARTLY_PAID') AND DueDate < @AsOfDate) AS OverdueChallans;

    -- 2 collection by mode
    SELECT PaymentMode, COUNT(*) AS Receipts, SUM(CurrentAmount) AS Amount
    FROM dbo.FEE_Receipt WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor AND Status = 'POSTED'
    GROUP BY PaymentMode ORDER BY Amount DESC;

    -- 3 daily collection, last 14 days
    ;WITH d AS (SELECT DATEADD(DAY, -n, @AsOfDate) AS Day FROM (VALUES (0),(1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12),(13)) v(n))
    SELECT d.Day, ISNULL(SUM(r.CurrentAmount), 0) AS Amount
    FROM d LEFT JOIN dbo.FEE_Receipt r ON r.ReceiptDate = d.Day AND r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionFor = @SessionFor
    GROUP BY d.Day ORDER BY d.Day;

    -- 4 demand vs collected by month of fee
    SELECT o.MonthNoFor, SUM(o.Demand) AS Demand, SUM(o.PaidFromReceipts + o.PaidFromAdvance) AS Collected, SUM(o.Outstanding) AS Outstanding
    FROM dbo.vw_FEE_ChallanLineOutstanding o
    WHERE o.GroupCode = @GroupCode AND o.BranchCode = @BranchCode AND o.SessionFor = @SessionFor AND o.ChallanStatus <> 'CANCELLED'
    GROUP BY o.MonthNoFor
    ORDER BY CASE WHEN o.MonthNoFor >= 4 THEN o.MonthNoFor - 3 ELSE o.MonthNoFor + 9 END;

    -- 5 top 10 dues
    SELECT TOP (10) b.StudentNo, d.StudentName, d.ClassCode, b.ReceivableBalance AS Outstanding, b.AdvanceBalance AS Advance
    FROM dbo.FEE_StudentBalance b
    LEFT JOIN dbo.FEE_StudentDirectory d ON d.GroupCode = b.GroupCode AND d.BranchCode = b.BranchCode AND d.SessionFor = b.SessionFor AND d.StudentNo = b.StudentNo
    WHERE b.GroupCode = @GroupCode AND b.BranchCode = @BranchCode AND b.SessionFor = @SessionFor AND b.ReceivableBalance > 0
    ORDER BY b.ReceivableBalance DESC;

    -- 6 recent events
    SELECT TOP (12) FinancialEventId, EventType, SourceDocumentType, StudentNo, TransDate, MakerId, CheckerId, Remarks, CreatedAtUtc
    FROM dbo.FEE_FinancialEvent WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionFor = @SessionFor
    ORDER BY FinancialEventId DESC;

    -- 7 collection applied by fee head
    SELECT a.HeadId, m.HeadName, SUM(a.ActiveAmount) AS Amount
    FROM dbo.vw_FEE_AllocationActive a
    JOIN dbo.FEE_Challan c ON c.ChallanId = a.ChallanId
    LEFT JOIN dbo.FEE_FeeHeadGLMap m ON m.GroupCode = a.GroupCode AND m.BranchCode = a.BranchCode AND m.HeadId = a.HeadId
    WHERE c.GroupCode = @GroupCode AND c.BranchCode = @BranchCode AND c.SessionFor = @SessionFor
    GROUP BY a.HeadId, m.HeadName HAVING SUM(a.ActiveAmount) > 0 ORDER BY Amount DESC;
END;
GO
