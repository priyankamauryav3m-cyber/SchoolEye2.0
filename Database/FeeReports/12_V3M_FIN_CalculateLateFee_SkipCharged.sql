/*
    12 - V3M_FIN_CalculateLateFee: late fee of an invoice is not counted again once it is charged

    Problem : an invoice that is still unpaid / part paid (Ch_Status 1 or 2) was always counted, even when its
              late fee invoice (PeriodId 0, Narration 'Late Fee|<InvoiceId>|') already exists and is paid.
              Only paid invoices (Ch_Status 3) had that check. Example: Q2 18000, received 17400, late fee
              400 already charged and paid -> the function still gave 400, so Fee Collection / Student Fee
              Account showed late fee 400 again and balance 1000 instead of 600.
    Change  : the "late fee already charged" check now applies to every invoice (status 1, 2 and 3).
              Open amount also takes off TotalWaiveOff, the same as the save SPs (Amount - Concession - WaiveOff).
              Nothing else is changed. Read only function, no data is changed.
    Note    : V3M_FIN_InsertLateFeeForReceipt already skips invoices that have a late fee invoice, so
              screen and save now give the same amount.
    Callers : V3M_FIN_GetStudentDetailsForFee, USP_GetStudentInvoiceDues (all periods),
              V3M_FIN_GetStudentDetailsForOnlinePayment and other procedures that show the student's late fee.
    Rollback: 12_V3M_FIN_CalculateLateFee_SkipCharged_Rollback.sql

    Check   : SELECT dbo.V3M_FIN_CalculateLateFee('01', '01', 1043, 71, '2026-12-22', '');   -- 400 before, 0 after
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER FUNCTION [dbo].[V3M_FIN_CalculateLateFee]
(
    @GroupCode    VARCHAR(10),
    @BranchCode   VARCHAR(10),
    @SessionId    BIGINT,
    @StudentId    BIGINT,
    @receiptDate  VARCHAR(50) = '',
    @DuesupToDate VARCHAR(50) = ''
)
RETURNS DECIMAL(18,2)
AS
BEGIN
    DECLARE @CurrentDate DATE = CASE WHEN ISNULL(@receiptDate, '')  <> '' THEN CAST(@receiptDate  AS DATE) ELSE CAST(GETDATE() AS DATE) END;
    DECLARE @UpToDueDate DATE = CASE WHEN ISNULL(@DuesupToDate, '') <> '' THEN CAST(@DuesupToDate AS DATE) ELSE @CurrentDate END;
    DECLARE @Total DECIMAL(18,2);

    ;WITH Inv AS
    (
        SELECT mi.InvoiceId, mi.PeriodId, mi.ClassCode, CAST(mi.DueDate AS DATE) AS DueDate,
               CASE WHEN mi.Ch_Status = 3 THEN lp.LastPaidDate ELSE @CurrentDate END AS PayDate
        FROM V3M_FIN_MstInvoice mi
        OUTER APPLY
        (
            SELECT MAX(CAST(rm.CreatedDate AS DATE)) AS LastPaidDate
            FROM V3M_FIN_StudentReceiptDetail rd
            INNER JOIN V3M_FIN_StudentReceiptMaster rm ON rm.ReceiptId = rd.ReceiptId AND rm.Valid = 1
            WHERE rd.InvoiceId = mi.InvoiceId AND rd.Valid = 1
              AND rd.GroupCode = @GroupCode AND rd.BranchCode = @BranchCode
        ) lp
        WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode
          AND mi.SessionId = @SessionId AND mi.StudentId = @StudentId
          AND mi.PeriodId <> 0
          AND (
                (mi.Ch_Status IN (1, 2)
                 AND (mi.TotalAmount - mi.TotalConcession - ISNULL(mi.TotalWaiveOff, 0) - mi.ReceivedAmount) > 0
                 AND CAST(mi.DueDate AS DATE) < @UpToDueDate)
                OR
                mi.Ch_Status = 3
              )
          -- late fee of this invoice already charged (any status): not again
          AND NOT EXISTS (SELECT 1 FROM V3M_FIN_MstInvoice x
                          WHERE x.GroupCode = @GroupCode AND x.BranchCode = @BranchCode
                            AND x.StudentId = @StudentId AND x.SessionId = @SessionId
                            AND x.PeriodId = 0 AND x.Ch_Status > 0
                            AND x.Narration LIKE 'Late Fee|%'
                            AND x.Narration LIKE '%|' + CAST(mi.InvoiceId AS VARCHAR(20)) + '|%')
    ),
    Calc AS
    (
        SELECT i.InvoiceId,
               ISNULL(TRY_CAST(l.PenaltyType AS INT), 0) AS PType,
               ISNULL(l.MaxLimit, 0) AS MaxLimit,
               CASE WHEN ISNULL(TRY_CAST(l.PenaltyType AS INT), 0) = 0
                    THEN l.Amount
                    ELSE l.Amount * (DATEDIFF(DAY,
                             CASE WHEN i.DueDate > CAST(l.StartDate AS DATE) THEN i.DueDate ELSE CAST(l.StartDate AS DATE) END,
                             CASE WHEN CAST(l.EndDate AS DATE) < i.PayDate THEN CAST(l.EndDate AS DATE) ELSE i.PayDate END) + 1)
               END AS RowFee
        FROM Inv i
        INNER JOIN V3M_FIN_LateFeeConfigDetail l
                ON l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionId = @SessionId
               AND l.PeriodId = i.PeriodId AND l.ClassCode = i.ClassCode AND l.IsValid = 1
               AND CAST(l.StartDate AS DATE) <= i.PayDate
               AND CAST(l.EndDate   AS DATE) >= i.DueDate
        WHERE i.PayDate IS NOT NULL AND i.DueDate < i.PayDate
    ),
    PerInv AS
    (
        SELECT InvoiceId, MAX(MaxLimit) AS MaxLimit,
               CASE WHEN MAX(PType) = 0 THEN MAX(RowFee)
                    ELSE SUM(CASE WHEN RowFee > 0 THEN RowFee ELSE 0 END) END AS Fee
        FROM Calc
        GROUP BY InvoiceId
    )
    SELECT @Total = SUM(CASE WHEN MaxLimit > 0 AND Fee > MaxLimit THEN MaxLimit ELSE Fee END)
    FROM PerInv;

    RETURN CASE WHEN ISNULL(@Total, 0) < 0 THEN 0 ELSE ISNULL(@Total, 0) END;
END
GO
