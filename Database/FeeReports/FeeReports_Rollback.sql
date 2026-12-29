/*
    Fee reports - rollback. Run after the previous API / UI are deployed. No fee data is touched.
    Removes the two menus and the three new procedures; the position report, the collection report and
    the late fee and receipt edit procedures go back to their previous version.
*/
SET NOCOUNT ON;
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
DELETE FROM MST_ACMapping WHERE ActivityId IN (SELECT ActivityId FROM MstActivityList WHERE URL IN ('/FeeReconciliation', '/FeeAuditTrail') AND CreatedBy = 'Migration');
DELETE FROM MstActivityList WHERE URL IN ('/FeeReconciliation', '/FeeAuditTrail') AND CreatedBy = 'Migration';
GO
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspGetFeeTransactionList;
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspGetFeeReconciliation;
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspGetFeeAuditTrail;
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_UspGetFeePositionReport
    @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @FromDate DATE, @ToDate DATE,
    @ClassCode VARCHAR(20) = NULL, @StudentNo VARCHAR(100) = NULL,   -- part of the student no. or name
    @FeeHeadId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @ClassCode = NULLIF(LTRIM(RTRIM(@ClassCode)), ''), @StudentNo = NULLIF(LTRIM(RTRIM(@StudentNo)), ''), @FeeHeadId = NULLIF(@FeeHeadId, 0);

    CREATE TABLE #Std (StudentId BIGINT PRIMARY KEY, ControlNo VARCHAR(50) COLLATE DATABASE_DEFAULT,
                       StudentName VARCHAR(150) COLLATE DATABASE_DEFAULT, ClassSection VARCHAR(100) COLLATE DATABASE_DEFAULT, ClassOrder INT);
    INSERT INTO #Std (StudentId, ControlNo, StudentName, ClassSection, ClassOrder)
    SELECT v.StudentId, MAX(v.ControlNo), MAX(v.StudentName), MAX(v.ClassSection), MAX(v.ClassOrder)
    FROM dbo.vwStudentMiniDetails v
    WHERE v.GroupCode = @GroupCode AND v.BranchCode = @BranchCode AND v.SessionId = @SessionId AND v.StudentId IS NOT NULL
      AND (@ClassCode IS NULL OR v.ClassCode = @ClassCode)
      AND (@StudentNo IS NULL OR CHARINDEX(@StudentNo, v.ControlNo) > 0 OR CHARINDEX(@StudentNo, v.StudentName) > 0)
    GROUP BY v.StudentId;

    SELECT s.StudentId, ISNULL(l.HeadId, 0) AS HeadId, l.Amount,
           CASE WHEN l.TransDate >= @FromDate THEN 1 ELSE 0 END AS InRange,
           CASE WHEN l.TransType = 'SB' THEN 'A' WHEN l.TransType IN ('CON', 'WO') THEN 'C'
                WHEN l.TransType IN ('RECV', 'ADJ') OR (l.TransType = 'LF' AND l.CrDr = 'CR') THEN 'R' ELSE 'D' END AS Kind
    INTO #L
    FROM dbo.V3M_FIN_FeeHeadLedger l
    INNER JOIN #Std s ON l.RefId = CAST(s.StudentId AS VARCHAR(50))
    WHERE l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionFor = CAST(@SessionId AS VARCHAR(20))
      AND l.RefType = 'STUDENT' AND l.IsValid = 1 AND l.TransDate < DATEADD(DAY, 1, @ToDate);

    SELECT s.StudentId, s.ControlNo, s.StudentName, s.ClassSection, x.HeadId, ISNULL(h.FeeHeadName, CONCAT('Fee Head ', x.HeadId)) AS FeeHeadName,
           x.Opening, x.Dues, x.Concession, x.Received, x.Closing
    FROM (SELECT StudentId, HeadId,
                 SUM(CASE WHEN InRange = 0 THEN Amount ELSE 0 END) AS Opening,
                 SUM(CASE WHEN InRange = 1 AND Kind = 'D' THEN Amount ELSE 0 END) AS Dues,
                 SUM(CASE WHEN InRange = 1 AND Kind = 'C' THEN -Amount ELSE 0 END) AS Concession,
                 SUM(CASE WHEN InRange = 1 AND Kind = 'R' THEN -Amount ELSE 0 END) AS Received,
                 SUM(Amount) AS Closing
          FROM #L
          WHERE Kind <> 'A' AND (@FeeHeadId IS NULL OR HeadId = @FeeHeadId)
          GROUP BY StudentId, HeadId) x
    INNER JOIN #Std s ON s.StudentId = x.StudentId
    LEFT JOIN dbo.V3M_FIN_MstFeeHead h ON h.FeeHeadId = x.HeadId
    WHERE x.Opening <> 0 OR x.Dues <> 0 OR x.Concession <> 0 OR x.Received <> 0 OR x.Closing <> 0
    ORDER BY s.ClassOrder, s.ClassSection, s.StudentName, s.StudentId, h.FeeHeadName;

    SELECT s.StudentId, s.ControlNo, s.StudentName, s.ClassSection,
           SUM(CASE WHEN l.InRange = 0 THEN -l.Amount ELSE 0 END) AS OpeningAdvance, SUM(-l.Amount) AS ClosingAdvance
    FROM #L l INNER JOIN #Std s ON s.StudentId = l.StudentId
    WHERE l.Kind = 'A'
    GROUP BY s.StudentId, s.ControlNo, s.StudentName, s.ClassSection
    HAVING SUM(CASE WHEN l.InRange = 0 THEN -l.Amount ELSE 0 END) <> 0 OR SUM(-l.Amount) <> 0;
END
GO
CREATE OR ALTER PROCEDURE dbo.V3M_FIN_GetStudentCollectionReport
    @GroupCode      VARCHAR(10),
    @BranchCode     VARCHAR(10),
    @SessionId      BIGINT       = 0,
    @GroupClassCode VARCHAR(20)  = '',
    @ClassCode      VARCHAR(20)  = '',
    @PaymentMode    VARCHAR(10)  = '',
    @ReceiptMode    INT          = -1,     -- IsAdmissionReceipt: -1 = all
    @FromDate       DATE,
    @ToDate         DATE,
    @SocietyId      INT          = 0,
    @BankAccountId  INT          = 0,
    @FeeReceivedBy  VARCHAR(50)  = ''      -- CreatedBy
AS
BEGIN
    SET NOCOUNT ON;

    SET @GroupClassCode = NULLIF(NULLIF(LTRIM(RTRIM(@GroupClassCode)), ''), '0');
    SET @ClassCode      = NULLIF(NULLIF(LTRIM(RTRIM(@ClassCode)), ''), '0');
    SET @PaymentMode    = NULLIF(NULLIF(LTRIM(RTRIM(@PaymentMode)), ''), '0');
    SET @FeeReceivedBy  = NULLIF(NULLIF(LTRIM(RTRIM(@FeeReceivedBy)), ''), '0');

    ;WITH R AS
    (
        SELECT rm.ReceiptId,
               rm.ReceiptNo,
               vs.StudentNo,
               vs.StudentName,
               ISNULL(NULLIF(vs.ClassSection, ''), vs.ClassName) AS ClassSection,
               ISNULL(NULLIF(LTRIM(RTRIM(rm.PaymentMode)), ''), 'Other') AS PaymentMode,
               rm.ChequeNo,
               rm.ChequeBank,
               rm.ChequeDate,
               rm.CreatedDate AS ReceiptDate,
               ISNULL(rm.PaidAmount, 0) AS PaidAmount,
               rm.CreatedBy,
               rm.CancelDate,
               rm.CancelBy,
               rm.Remark,
               orig.ReceiptNo AS OriginalReceiptNo,
               cb.BounceDate,
               CASE WHEN ISNULL(rm.CancelType, 0) = 2           THEN 'EDITED'
                    WHEN cb.BounceDate IS NOT NULL              THEN 'BOUNCED'
                    WHEN rm.Valid = 1                           THEN 'ACTIVE'
                    WHEN rm.CancelSettlement = 1                THEN 'ADVANCE'
                    WHEN rm.CancelSettlement = 2                THEN 'REFUND'
                    ELSE 'CANCELLED' END AS [Status],
               CASE WHEN ISNULL(rm.CancelType, 0) = 2           THEN rm.CancelDate
                    WHEN cb.BounceDate IS NOT NULL              THEN cb.BounceDate
                    WHEN rm.Valid = 1                           THEN NULL
                    ELSE rm.CancelDate END AS EventDate
        FROM dbo.V3M_FIN_StudentReceiptMaster rm WITH (NOLOCK)
        INNER JOIN dbo.vwStudentDetails vs WITH (NOLOCK)
                ON vs.GroupCode  COLLATE DATABASE_DEFAULT = rm.GroupCode  COLLATE DATABASE_DEFAULT
               AND vs.BranchCode COLLATE DATABASE_DEFAULT = rm.BranchCode COLLATE DATABASE_DEFAULT
               AND vs.SessionId  = rm.SessionId
               AND vs.StudentId  = rm.StudentId
        OUTER APPLY
        (
            SELECT TOP 1 b.CreatedDate AS BounceDate
            FROM dbo.V3M_FIN_StudentChequeBounce b WITH (NOLOCK)
            WHERE b.ReceiptId = rm.ReceiptId AND b.IsValid = 1
              AND b.GroupCode  COLLATE DATABASE_DEFAULT = rm.GroupCode  COLLATE DATABASE_DEFAULT
              AND b.BranchCode COLLATE DATABASE_DEFAULT = rm.BranchCode COLLATE DATABASE_DEFAULT
            ORDER BY b.CreatedDate
        ) cb
        OUTER APPLY
        (
            SELECT TOP 1 o.ReceiptNo
            FROM dbo.V3M_FIN_StudentReceiptMaster o WITH (NOLOCK)
            WHERE o.ReceiptId = rm.OriginalReceiptId
        ) orig
        WHERE rm.GroupCode  = @GroupCode
          AND rm.BranchCode = @BranchCode
          AND CAST(rm.CreatedDate AS DATE) <= @ToDate
          AND (@SessionId     = 0     OR rm.SessionId = @SessionId)
          AND (@BankAccountId = 0     OR rm.BankAccountId = @BankAccountId)
          AND (@FeeReceivedBy IS NULL OR rm.CreatedBy = @FeeReceivedBy)
          AND (@SocietyId     = 0     OR rm.SocietyId = @SocietyId)
          AND (@ClassCode     IS NULL OR rm.ClassCode = @ClassCode)
          AND (@PaymentMode   IS NULL OR rm.PaymentMode = @PaymentMode)
          AND (@ReceiptMode   = -1    OR rm.IsAdmissionReceipt = @ReceiptMode)
          AND (@GroupClassCode IS NULL
               OR EXISTS (SELECT 1
                          FROM dbo.V3M_DetClassGroup cg WITH (NOLOCK)
                          WHERE cg.IsValid = 1
                            AND cg.GroupCode  = @GroupCode
                            AND cg.BranchCode = @BranchCode
                            AND cg.CGID       = @GroupClassCode
                            AND cg.ClassCode COLLATE DATABASE_DEFAULT = vs.ClassCode COLLATE DATABASE_DEFAULT))
          -- made in the period, or made earlier and its status changed in the period
          AND (CAST(rm.CreatedDate AS DATE) >= @FromDate
               OR CAST(rm.CancelDate AS DATE) BETWEEN @FromDate AND @ToDate
               OR cb.BounceDate IS NOT NULL)
    )
    SELECT CASE WHEN CAST(R.ReceiptDate AS DATE) >= @FromDate THEN 'PERIOD' ELSE 'EARLIER' END AS Section,
           R.ReceiptId, R.ReceiptNo, R.StudentNo, R.StudentName, R.ClassSection, R.PaymentMode,
           R.ChequeNo, R.ChequeBank, R.ChequeDate, R.ReceiptDate, R.PaidAmount, R.CreatedBy,
           R.[Status], R.EventDate, R.CancelBy, R.Remark, R.OriginalReceiptNo
    FROM R
    WHERE CAST(R.ReceiptDate AS DATE) >= @FromDate
       OR (R.[Status] IN ('BOUNCED', 'ADVANCE', 'REFUND', 'CANCELLED')
           AND CAST(R.EventDate AS DATE) BETWEEN @FromDate AND @ToDate)
    ORDER BY Section DESC, R.ReceiptDate, R.ReceiptId
    OPTION (RECOMPILE);
END
GO
/*
    V3M_FIN_InsertLateFeeForReceipt  (05, 14-12-2026)  - late fee also when the dues are adjusted from advance (no receipt)

    Problem : Fee Collection with 0 cash (all dues + late fee taken from the student's advance) still made a receipt
              in V3M_FIN_StudentReceiptMaster, and this procedure added the late fee to that receipt's PaidAmount,
              so a receipt of only the late fee (e.g. 400) was made although nothing was paid.
    Change  : new optional mode "no receipt" (@ReceiptId = 0 and @AdjStudentId > 0), used by
              V3M_FIN_InsertCounterReceiptDetails when no cash is paid:
                - student / session / class / date come from the parameters, not from a receipt
                - invoices settled now (@PaidNowInvoiceIds) count as paid on @AdjDate for the late fee days
                - late fee invoice, DetInvoice, student ledger and fee head ledger are made as before,
                  but NOTHING is written to V3M_FIN_StudentReceiptMaster / V3M_FIN_StudentReceiptDetail
                - ledger narration says "adjusted from advance", ReceiptId stays NULL
              With a receipt (@ReceiptId > 0) the procedure works exactly as before.
    Callers : V3M_FIN_InsertCounterReceiptDetails, V3M_FIN_EditStudentReceipt (both with a receipt, unchanged).
    Rollback: 05_FeeCollection_NoReceiptAdjust_Rollback.sql
    Order   : run this file first, then 05_V3M_FIN_InsertCounterReceiptDetails_NoReceiptAdjust.sql, then deploy the API.
*/
CREATE OR ALTER PROCEDURE [dbo].[V3M_FIN_InsertLateFeeForReceipt]
    @GroupCode        VARCHAR(10),
    @BranchCode       VARCHAR(10),
    @ReceiptId        BIGINT,
    @CreatedBy        VARCHAR(20),
    @LateFeeFromUI    DECIMAL(18,2) = 0,         -- > 0: yahi amount lagega; 0: SP khud calculate karega
    @LateFeeHeadId    INT = NULL,                -- fallback: template mein head na mile to
    @LateFeeAmount    DECIMAL(18,2) = 0 OUTPUT,  -- kitni late fee lagi
    @LateFeeInvoiceId BIGINT = 0 OUTPUT,         -- late fee ka naya invoice
    -- no-receipt mode (@ReceiptId = 0): dues adjusted from advance, nothing goes to the receipt tables
    @AdjStudentId      BIGINT = 0,
    @AdjSessionId      BIGINT = 0,
    @AdjClassCode      VARCHAR(20) = '',
    @AdjDate           DATE = NULL,
    @AdjSocietyId      INT = 0,
    @PaidNowInvoiceIds VARCHAR(MAX) = ''         -- invoices settled now by the adjustment (comma separated)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @LateFeeAmount = 0;
    SET @LateFeeInvoiceId = 0;
    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    DECLARE @NoReceipt BIT = CASE WHEN ISNULL(@ReceiptId, 0) = 0 AND ISNULL(@AdjStudentId, 0) > 0 THEN 1 ELSE 0 END;

    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION;

        ------------------------------------------------------------------
        -- 1. Receipt ki details (no-receipt mode: parameters se)
        ------------------------------------------------------------------
        DECLARE @StudentId BIGINT, @SessionId BIGINT, @ClassCode VARCHAR(20), @ReceiptNo VARCHAR(50),
                @ReceiptDate DATE, @PaymentMode VARCHAR(10), @ChequeNo VARCHAR(50), @SocietyId INT;

        IF @NoReceipt = 1
        BEGIN
            SELECT @StudentId   = @AdjStudentId, @SessionId = @AdjSessionId, @ClassCode = @AdjClassCode,
                   @ReceiptNo   = '', @ReceiptDate = ISNULL(@AdjDate, CAST(GETDATE() AS DATE)),
                   @PaymentMode = '', @ChequeNo = '', @SocietyId = ISNULL(@AdjSocietyId, 0);
        END
        ELSE
        BEGIN
            SELECT @StudentId   = StudentId,   @SessionId   = SessionId,  @ClassCode = ClassCode,
                   @ReceiptNo   = ReceiptNo,   @ReceiptDate = CAST(CreatedDate AS DATE),
                   @PaymentMode = PaymentMode, @ChequeNo    = ISNULL(ChequeNo, ''), @SocietyId = ISNULL(SocietyId, 0)
            FROM V3M_FIN_StudentReceiptMaster
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;
        END

        IF @StudentId IS NULL
        BEGIN
            IF @OwnTran = 1 COMMIT TRANSACTION;
            RETURN 0;
        END

        -- invoices settled now without a receipt: their last payment date is the adjustment date
        DECLARE @PaidNow TABLE (InvoiceId BIGINT PRIMARY KEY);
        IF @NoReceipt = 1 AND ISNULL(@PaidNowInvoiceIds, '') <> ''
            INSERT INTO @PaidNow (InvoiceId)
            SELECT DISTINCT TRY_CAST(LTRIM(RTRIM(value)) AS BIGINT)
            FROM STRING_SPLIT(@PaidNowInvoiceIds, ',')
            WHERE TRY_CAST(LTRIM(RTRIM(value)) AS BIGINT) IS NOT NULL;

        ------------------------------------------------------------------
        -- 2. GATE: student ka koi bhi invoice unpaid (1) ya partial (2) hai to late fee abhi nahi
        ------------------------------------------------------------------
        IF EXISTS (SELECT 1 FROM V3M_FIN_MstInvoice
                   WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode
                     AND SessionId = @SessionId AND StudentId = @StudentId
                     AND Ch_Status IN (1, 2) AND PeriodId <> 0)
        BEGIN
            IF @OwnTran = 1 COMMIT TRANSACTION;
            RETURN 0;
        END

        ------------------------------------------------------------------
        -- 3. Saare paid late invoices jinki late fee abhi tak nahi lagi
        --    Din: due date se us invoice ki aakhri payment ki date tak
        --    (receipt ki date, ya abhi advance se adjust hua ho to aaj ki adjustment date)
        ------------------------------------------------------------------
        CREATE TABLE #LF
        (
            ParentInvoiceId BIGINT PRIMARY KEY,
            ParentInvoiceNo VARCHAR(50),
            FeeTemplateId   INT,
            InvType         INT,
            LateFee         DECIMAL(18,2),
            LateFeeHeadId   INT NULL
        );

        ;WITH Inv AS
        (
            SELECT mi.InvoiceId, mi.InvoiceNo, mi.PeriodId, mi.ClassCode, mi.FeeTemplateId, mi.InvType,
                   CAST(mi.DueDate AS DATE) AS DueDate, lp.LastPaidDate
            FROM V3M_FIN_MstInvoice mi
            CROSS APPLY
            (
                SELECT MAX(d) AS LastPaidDate
                FROM
                (
                    SELECT CAST(rm.CreatedDate AS DATE) AS d
                    FROM V3M_FIN_StudentReceiptDetail rd
                    INNER JOIN V3M_FIN_StudentReceiptMaster rm
                        ON rm.ReceiptId = rd.ReceiptId AND rm.Valid = 1
                    WHERE rd.InvoiceId = mi.InvoiceId AND rd.Valid = 1
                      AND rd.GroupCode = @GroupCode AND rd.BranchCode = @BranchCode
                    UNION ALL
                    SELECT @ReceiptDate
                    FROM @PaidNow pn
                    WHERE pn.InvoiceId = mi.InvoiceId
                ) x
            ) lp
            WHERE mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode
              AND mi.StudentId = @StudentId AND mi.SessionId = @SessionId
              AND mi.Ch_Status = 3
              AND mi.PeriodId <> 0
              AND lp.LastPaidDate IS NOT NULL
              AND CAST(mi.DueDate AS DATE) < lp.LastPaidDate
              AND NOT EXISTS
              (
                  SELECT 1 FROM V3M_FIN_MstInvoice x
                  WHERE x.GroupCode = @GroupCode AND x.BranchCode = @BranchCode
                    AND x.StudentId = @StudentId AND x.SessionId = @SessionId
                    AND x.PeriodId = 0 AND x.Ch_Status > 0
                    AND x.Narration LIKE 'Late Fee|%'
                    AND x.Narration LIKE '%|' + CAST(mi.InvoiceId AS VARCHAR(20)) + '|%'
              )
        ),
        Calc AS
        (
            SELECT i.InvoiceId, i.InvoiceNo, i.FeeTemplateId, i.InvType,
                   ISNULL(TRY_CAST(l.PenaltyType AS INT), 0) AS PType,
                   ISNULL(l.MaxLimit, 0) AS MaxLimit,
                   CASE WHEN ISNULL(TRY_CAST(l.PenaltyType AS INT), 0) = 0
                        THEN l.Amount
                        ELSE l.Amount * (DATEDIFF(DAY,
                                 CASE WHEN i.DueDate > CAST(l.StartDate AS DATE) THEN i.DueDate ELSE CAST(l.StartDate AS DATE) END,
                                 CASE WHEN CAST(l.EndDate AS DATE) < i.LastPaidDate THEN CAST(l.EndDate AS DATE) ELSE i.LastPaidDate END) + 1)
                   END AS RowFee
            FROM Inv i
            INNER JOIN V3M_FIN_LateFeeConfigDetail l
                ON l.GroupCode = @GroupCode AND l.BranchCode = @BranchCode AND l.SessionId = @SessionId
               AND l.PeriodId = i.PeriodId AND l.ClassCode = i.ClassCode AND l.IsValid = 1
               AND CAST(l.StartDate AS DATE) <= i.LastPaidDate
               AND CAST(l.EndDate   AS DATE) >= i.DueDate
        )
        INSERT INTO #LF (ParentInvoiceId, ParentInvoiceNo, FeeTemplateId, InvType, LateFee)
        SELECT InvoiceId, InvoiceNo, FeeTemplateId, InvType,
               CASE WHEN MaxLimit > 0 AND Fee > MaxLimit THEN MaxLimit ELSE Fee END
        FROM
        (
            SELECT InvoiceId, InvoiceNo, FeeTemplateId, InvType, MAX(MaxLimit) AS MaxLimit,
                   CASE WHEN MAX(PType) = 0 THEN MAX(RowFee)
                        ELSE SUM(CASE WHEN RowFee > 0 THEN RowFee ELSE 0 END) END AS Fee
            FROM Calc
            GROUP BY InvoiceId, InvoiceNo, FeeTemplateId, InvType
        ) a
        WHERE (CASE WHEN MaxLimit > 0 AND Fee > MaxLimit THEN MaxLimit ELSE Fee END) > 0;

        SELECT @LateFeeAmount = ISNULL(SUM(LateFee), 0) FROM #LF;

        IF @LateFeeAmount <= 0
        BEGIN
            IF @OwnTran = 1 COMMIT TRANSACTION;
            RETURN 0;
        END

        ------------------------------------------------------------------
        -- 3b. UI se amount aaya hai to wahi lagao (calculate hue ratio mein baant kar)
        ------------------------------------------------------------------
        IF ISNULL(@LateFeeFromUI, 0) > 0
        BEGIN
            DECLARE @CalcTotal DECIMAL(18,2) = @LateFeeAmount, @Diff DECIMAL(18,2);

            UPDATE #LF SET LateFee = ROUND(LateFee * @LateFeeFromUI / @CalcTotal, 2);

            SELECT @Diff = @LateFeeFromUI - SUM(LateFee) FROM #LF;

            ;WITH Top1 AS (SELECT TOP 1 LateFee FROM #LF ORDER BY LateFee DESC, ParentInvoiceId)
            UPDATE Top1 SET LateFee = LateFee + @Diff;

            SET @LateFeeAmount = @LateFeeFromUI;
        END

        ------------------------------------------------------------------
        -- 4. Late Fee head: invoice ke FeeTemplateId ki mapping se
        ------------------------------------------------------------------
        UPDATE lf
        SET lf.LateFeeHeadId = th.FeeHeadId
        FROM #LF lf
        CROSS APPLY
        (
            SELECT TOP 1 t.FeeHeadId
            FROM V3M_FIN_DetFeeHeadMappedWithTemplate t
            INNER JOIN V3M_FIN_MstFeeHead fh
                ON fh.FeeHeadId = t.FeeHeadId
               AND fh.GroupCode = @GroupCode AND fh.BranchCode = @BranchCode
               AND fh.IsValid = 1 AND fh.FeeHeadType = 'Fine'
               AND (fh.FeeHeadName LIKE 'Late Fee%' OR LTRIM(RTRIM(fh.FeeHeadAbbr)) = 'LATF')
            WHERE t.FeeTemplateId = lf.FeeTemplateId
              AND t.SessionId = @SessionId AND t.IsValid = 1
            ORDER BY t.TemplateFeeId DESC
        ) th;

        IF ISNULL(@LateFeeHeadId, 0) = 0
            SELECT TOP 1 @LateFeeHeadId = FeeHeadId
            FROM V3M_FIN_MstFeeHead
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND IsValid = 1
              AND FeeHeadType = 'Fine'
              AND (FeeHeadName LIKE 'Late Fee%' OR LTRIM(RTRIM(FeeHeadAbbr)) = 'LATF')
            ORDER BY FeeHeadId;

        UPDATE #LF SET LateFeeHeadId = @LateFeeHeadId WHERE LateFeeHeadId IS NULL;

        IF EXISTS (SELECT 1 FROM #LF WHERE ISNULL(LateFeeHeadId, 0) = 0)
            THROW 50010, 'Late Fee head na template mein mila na V3M_FIN_MstFeeHead mein.', 1;

        ------------------------------------------------------------------
        -- 5. MstInvoice: late fee ka naya invoice (total = received, Ch_Status 3)
        ------------------------------------------------------------------
        DECLARE @InvoiceNo VARCHAR(20), @Narration VARCHAR(500), @Now DATETIME = GETDATE(),
                @MonthNo INT = MONTH(@ReceiptDate), @Result INT,
                @MaxId BIGINT, @Sql NVARCHAR(300), @Lock INT,
                @DetCnt INT, @FirstDet SQL_VARIANT, @FirstDetId BIGINT;

        -- Ek time par sirf ek receipt sequence sync/ID generate kare (transaction khatam hote hi lock chhut jata hai)
        EXEC @Lock = sys.sp_getapplock @Resource = 'V3M_FIN_LateFeeIdSync', @LockMode = 'Exclusive',
                                       @LockOwner = 'Transaction', @LockTimeout = 15000;
        IF @Lock < 0
            THROW 50030, 'ID generate karne ke liye lock nahi mila, dobara try karein.', 1;

        EXEC UspGenerateID @GroupCode, @BranchCode, '', @SessionId, 'StudentChallan', @InvoiceNo OUTPUT;

        -- Invoice ID: sequence table ke max se piche ho to sync karo
        SELECT @MaxId = ISNULL(MAX(InvoiceId), 0) FROM V3M_FIN_MstInvoice;
        SET @LateFeeInvoiceId = NEXT VALUE FOR dbo.Seq_V3M_FIN_InvoiceId;

        IF @LateFeeInvoiceId <= @MaxId
        BEGIN
            SET @Sql = N'ALTER SEQUENCE dbo.Seq_V3M_FIN_InvoiceId RESTART WITH ' + CAST(@MaxId + 1 AS NVARCHAR(20));
            EXEC sys.sp_executesql @Sql;
            SET @LateFeeInvoiceId = NEXT VALUE FOR dbo.Seq_V3M_FIN_InvoiceId;
        END

        -- DetInvoice IDs: ek saath range reserve karo (har #LF row ke liye ek), wahi sync check
        SELECT @DetCnt = COUNT(*) FROM #LF;
        SELECT @MaxId = ISNULL(MAX(DetInvoiceId), 0) FROM V3M_FIN_DetInvoice;

        EXEC sys.sp_sequence_get_range @sequence_name = N'dbo.Seq_V3M_FIN_DetInvoiceId',
                                       @range_size = @DetCnt, @range_first_value = @FirstDet OUTPUT;
        SET @FirstDetId = CAST(@FirstDet AS BIGINT);

        IF @FirstDetId <= @MaxId
        BEGIN
            SET @Sql = N'ALTER SEQUENCE dbo.Seq_V3M_FIN_DetInvoiceId RESTART WITH ' + CAST(@MaxId + 1 AS NVARCHAR(20));
            EXEC sys.sp_executesql @Sql;
            EXEC sys.sp_sequence_get_range @sequence_name = N'dbo.Seq_V3M_FIN_DetInvoiceId',
                                           @range_size = @DetCnt, @range_first_value = @FirstDet OUTPUT;
            SET @FirstDetId = CAST(@FirstDet AS BIGINT);
        END

        SELECT @Narration = 'Late Fee|' + STRING_AGG(CAST(ParentInvoiceId AS VARCHAR(20)), '|') + '|'
        FROM #LF;

        INSERT INTO V3M_FIN_MstInvoice
            (InvoiceId, GroupCode, BranchCode, SessionId, StudentId, ClassCode, InvoiceNo, PeriodId,
             TotalAmount, TotalConcession, TotalWaiveOff, ReceivedAmount,
             IsActive, Ch_Status, BankId, AccountNo, CretaedBy, CreatedDate, DueDate,
             FeeTemplateId, SocietyId, InvType, Narration, TransDate)
        SELECT TOP 1
             @LateFeeInvoiceId, @GroupCode, @BranchCode, @SessionId, @StudentId, @ClassCode, @InvoiceNo, 0,
             @LateFeeAmount, 0, 0, @LateFeeAmount,
             0, 3, 0, '', @CreatedBy, @Now, @ReceiptDate,
             FeeTemplateId, @SocietyId, 5, @Narration, @Now
        FROM #LF
        ORDER BY ParentInvoiceId;

        ------------------------------------------------------------------
        -- 6. DetInvoice: Late Fee head ki line (har parent ke liye)
        ------------------------------------------------------------------
        INSERT INTO V3M_FIN_DetInvoice
            (DetInvoiceId, InvoiceId, FeeHeadId, DisplayOrder, MonthNo, Amount, Concession,
             ReceivedAmt, Adjusted, WaiveOff, IsValid, [Status], ReceivedDate)
        SELECT @FirstDetId + ROW_NUMBER() OVER (ORDER BY lf.ParentInvoiceId) - 1,
               @LateFeeInvoiceId, lf.LateFeeHeadId, 0, @MonthNo,
               lf.LateFee, 0, lf.LateFee, 0, 0, 1, 3, @Now
        FROM #LF lf;

        ------------------------------------------------------------------
        -- 7. Receipt detail + receipt master (only when there is a receipt)
        ------------------------------------------------------------------
        IF @NoReceipt = 0
        BEGIN
            INSERT INTO V3M_FIN_StudentReceiptDetail
                (ReceiptNo, ReceiptId, InvoiceId, FeeHeadId, MonthNo, PaidAmount, FeeHeadAmount,
                 FeeHeadConcession, Valid, CreatedBy, CreatedDate, GroupCode, BranchCode, IsAdjusted)
            SELECT @ReceiptNo, @ReceiptId, @LateFeeInvoiceId, lf.LateFeeHeadId, @MonthNo, lf.LateFee, lf.LateFee,
                   0, 1, @CreatedBy, @Now, @GroupCode, @BranchCode, 0
            FROM #LF lf;

            UPDATE V3M_FIN_StudentReceiptMaster
            SET LateFee    = ISNULL(LateFee, 0)    + @LateFeeAmount,
                PaidAmount = ISNULL(PaidAmount, 0) + @LateFeeAmount
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;
        END

        ------------------------------------------------------------------
        -- 8. Student ledger: charge (+) aur received / adjusted (-), net 0
        ------------------------------------------------------------------
        DECLARE @NegLateFee DECIMAL(18,2) = -@LateFeeAmount;

        EXEC V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @InvoiceNo,
             'Late Fee', 'Late Fee Fine', @LateFeeAmount, '', '', @ReceiptDate, @CreatedBy, @Result OUTPUT;

        IF @NoReceipt = 0
            EXEC V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @ReceiptNo,
                 'Late Fee Received', 'Late Fee received in receipt', @NegLateFee, @PaymentMode, @ChequeNo,
                 @ReceiptDate, @CreatedBy, @Result OUTPUT;
        ELSE
            EXEC V3M_FIN_StudentTrans @GroupCode, @BranchCode, @SessionId, @StudentId, @InvoiceNo,
                 'Late Fee Adjusted', 'Late Fee adjusted from advance', @NegLateFee, '', '',
                 @ReceiptDate, @CreatedBy, @Result OUTPUT;

        ------------------------------------------------------------------
        -- 9. Fee head ledger: LF DR (+) aur LF CR (-)
        ------------------------------------------------------------------
        INSERT INTO V3M_FIN_FeeHeadLedger
            (GroupCode, BranchCode, CurrentSession, HeadId, MonthNoFor, MonthNoInDue, SessionFor, Amount,
             RefType, RefId, TransType, Narration, IsValid, InvoiceId, TransDate, TransBy, ReceiptId,
             IsReceiptOnline, CrDr, EnteredVia, CreatedDate, SessionId)
        SELECT @GroupCode, @BranchCode, @SessionId, lf.LateFeeHeadId, @MonthNo, MONTH(@Now), @SessionId, lf.LateFee,
               'STUDENT', @StudentId, 'LF', 'Late Fee for Invoice ' + lf.ParentInvoiceNo, 1, @LateFeeInvoiceId,
               @ReceiptDate, @CreatedBy, NULLIF(@ReceiptId, 0), 0, 'DR', 'Pro_V3M_FIN_InsertLateFeeForReceipt', @Now, @SessionId
        FROM #LF lf
        UNION ALL
        SELECT @GroupCode, @BranchCode, @SessionId, lf.LateFeeHeadId, @MonthNo, MONTH(@Now), @SessionId, -lf.LateFee,
               'STUDENT', @StudentId, 'LF',
               CASE WHEN @NoReceipt = 1 THEN 'Late Fee adjusted from advance - Invoice ' + lf.ParentInvoiceNo
                    ELSE 'Late Fee received - Receipt ' + @ReceiptNo END,
               1, @LateFeeInvoiceId,
               @ReceiptDate, @CreatedBy, NULLIF(@ReceiptId, 0), 0, 'CR', 'Pro_V3M_FIN_InsertLateFeeForReceipt', @Now, @SessionId
        FROM #LF lf;

        EXEC Usp_UpdateStudentKeyValues @GroupCode, @BranchCode, @SessionId, 'StudentChallan';

        IF @OwnTran = 1 COMMIT TRANSACTION;
        RETURN 0;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO
/*
    V3M_FIN_EditStudentReceipt  (08, 02-11-2026)  - revised receipt Total / Balance

    Problem : the revised receipt was saved with TotalAmount = its fee head lines - late fee and the old receipt's
              Balance (SR0095: Total 28,000, Paid 29,220, Balance 91,000).
    Change  : run 03_V3M_FIN_InsertCounterReceiptDetails_DuesFromServer.sql first. That procedure now writes
              Total = dues before the revised receipt (incl. the late fee due) and Balance = Total - Paid itself.
              Here only the line that took the late fee out of TotalAmount is removed; LateFee is still set.
              Nothing else is changed.
    Rollback: 08_V3M_FIN_EditStudentReceipt_ReceiptTotal_Rollback.sql
*/

CREATE OR ALTER PROCEDURE [dbo].[V3M_FIN_EditStudentReceipt]
    @GroupCode      VARCHAR(10),
    @BranchCode     VARCHAR(10),
    @ReceiptId      BIGINT,
    @PaymentMode    VARCHAR(10),
    @ChequeNo       VARCHAR(50)  = '',
    @ChequeDate     DATE         = NULL,
    @ChequeBank     VARCHAR(50)  = '',
    @ChequeType     VARCHAR(20)  = '',
    @BankBranch     VARCHAR(100) = '',
    @BankAccountId  INT          = 0,
    @ReceiptDate    DATE,
    @Remark         VARCHAR(200) = '',
    @EditReason     VARCHAR(250),
    @DifferenceMode TINYINT      = 1,
    @EditedBy       VARCHAR(20),
    @Lines          dbo.EditReceiptLineType READONLY,
    @NewReceiptId   BIGINT       OUTPUT,
    @NewReceiptNo   VARCHAR(50)  OUTPUT,
    @Result         INT          OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SELECT @NewReceiptId = 0, @NewReceiptNo = '', @Result = 0;

    DECLARE @StudentId BIGINT, @SessionId BIGINT, @ClassCode VARCHAR(20), @SectionId INT, @SocietyId INT,
            @ReceiptNo VARCHAR(50), @PreviousBalance DECIMAL(18,2), @OldPaid DECIMAL(18,2), @OldBalance DECIMAL(18,2),
            @OldPaymentMode VARCHAR(50), @OldBankAccountId INT, @OldReceiptDate DATE, @OldRemark VARCHAR(250),
            @OldChequeNo VARCHAR(50), @OldChequeDate DATE, @OldChequeBank VARCHAR(50), @OldChequeType VARCHAR(50), @OldBankBranch VARCHAR(100);

    SELECT @StudentId = StudentId, @SessionId = SessionId, @ClassCode = ClassCode, @SectionId = SectionId,
           @SocietyId = ISNULL(SocietyId, 0), @ReceiptNo = ReceiptNo,
           @PreviousBalance = ISNULL(PreviousBalance, 0), @OldPaid = ISNULL(PaidAmount, 0), @OldBalance = ISNULL(Balance, 0),
           @OldPaymentMode = PaymentMode, @OldBankAccountId = ISNULL(BankAccountId, 0), @OldReceiptDate = CAST(CreatedDate AS DATE),
           @OldRemark = Remark, @OldChequeNo = ChequeNo, @OldChequeDate = CAST(ChequeDate AS DATE), @OldChequeBank = ChequeBank,
           @OldChequeType = ChequeType, @OldBankBranch = ChequeBankBranch
    FROM dbo.V3M_FIN_StudentReceiptMaster
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId AND Valid = 1;

    IF @StudentId IS NULL
    BEGIN SET @Result = -1; RETURN; END

    IF EXISTS (SELECT 1 FROM dbo.V3M_FIN_StudentReceiptMaster
               WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId
                 AND SessionId = @SessionId AND Valid = 1 AND ReceiptId > @ReceiptId)
    BEGIN SET @Result = -2; RETURN; END

    ----------------------------------------------------------------------
    -- old lines paired with their invoice line (same pairing the cancel SP uses)
    ----------------------------------------------------------------------
    DECLARE @Old TABLE (DetInvoiceId BIGINT NULL, PaidAmount DECIMAL(18,2));

    INSERT INTO @Old (DetInvoiceId, PaidAmount)
    SELECT f.DetInvoiceId, SUM(f.PaidAmount)
    FROM dbo.V3M_FIN_FnReceiptInvoiceLines(@ReceiptId) f
    WHERE f.GroupCode = @GroupCode AND f.BranchCode = @BranchCode
    GROUP BY f.DetInvoiceId, f.InvoiceId, f.FeeHeadId, f.MonthNo;

    IF EXISTS (SELECT 1 FROM @Old WHERE DetInvoiceId IS NULL)
    BEGIN SET @Result = -3; RETURN; END

    ----------------------------------------------------------------------
    -- new lines: only dues of this student / session on a live invoice
    ----------------------------------------------------------------------
    DECLARE @New TABLE
    (
        DetInvoiceId BIGINT PRIMARY KEY, InvoiceId BIGINT, FeeHeadId INT, MonthNo INT,
        Amount DECIMAL(18,2), Concession DECIMAL(18,2), WaiveOff DECIMAL(18,2),
        PaidElsewhere DECIMAL(18,2), OldPaid DECIMAL(18,2), PaidAmount DECIMAL(18,2),
        RemoveFromInvoice BIT, IsLateFee BIT
    );

    INSERT INTO @New (DetInvoiceId, InvoiceId, FeeHeadId, MonthNo, Amount, Concession, WaiveOff, PaidElsewhere, OldPaid, PaidAmount, RemoveFromInvoice, IsLateFee)
    SELECT l.DetInvoiceId, di.InvoiceId, di.FeeHeadId, di.MonthNo,
           ISNULL(di.Amount, 0), ISNULL(di.Concession, 0), ISNULL(di.WaiveOff, 0),
           ISNULL(di.ReceivedAmt, 0) - ISNULL(o.PaidAmount, 0), ISNULL(o.PaidAmount, 0),
           l.PaidAmount, l.RemoveFromInvoice,
           -- late fee invoices are created by V3M_FIN_InsertLateFeeForReceipt (PeriodId 0, Narration 'Late Fee|...')
           CASE WHEN mi.PeriodId = 0 AND mi.Narration LIKE 'Late Fee|%' THEN 1 ELSE 0 END
    FROM @Lines l
    INNER JOIN dbo.V3M_FIN_DetInvoice di ON di.DetInvoiceId = l.DetInvoiceId
    INNER JOIN dbo.V3M_FIN_MstInvoice mi
        ON mi.InvoiceId = di.InvoiceId AND mi.GroupCode = @GroupCode AND mi.BranchCode = @BranchCode
       AND mi.StudentId = @StudentId AND mi.SessionId = @SessionId AND mi.Ch_Status > 0
    LEFT JOIN @Old o ON o.DetInvoiceId = l.DetInvoiceId;

    IF (SELECT COUNT(*) FROM @New) <> (SELECT COUNT(*) FROM @Lines)
       OR EXISTS (SELECT 1 FROM @Lines WHERE PaidAmount < 0)
    BEGIN SET @Result = -4; RETURN; END

    IF EXISTS (SELECT 1 FROM @New WHERE PaidAmount > Amount - Concession - WaiveOff - PaidElsewhere)
    BEGIN SET @Result = -5; RETURN; END

    IF EXISTS (SELECT 1 FROM @New WHERE RemoveFromInvoice = 1 AND (PaidAmount > 0 OR PaidElsewhere > 0))
    BEGIN SET @Result = -6; RETURN; END

    ----------------------------------------------------------------------
    -- amounts of the revised receipt
    ----------------------------------------------------------------------
    DECLARE @OldLinesTotal DECIMAL(18,2) = ISNULL((SELECT SUM(PaidAmount) FROM @Old), 0);
    DECLARE @NewLinesTotal DECIMAL(18,2) = ISNULL((SELECT SUM(PaidAmount) FROM @New), 0);
    DECLARE @Reduced       DECIMAL(18,2) = @OldLinesTotal - @NewLinesTotal;   -- > 0 heads reduced, < 0 heads increased
    DECLARE @NewPaid DECIMAL(18,2), @NewBalance DECIMAL(18,2);

    IF @DifferenceMode = 2
    BEGIN
        -- refund: the revised receipt holds only what is kept
        SET @NewPaid    = @OldPaid - @Reduced;
        SET @NewBalance = @OldBalance;
    END
    ELSE
    BEGIN
        -- advance: the money received stays in the receipt, the reduced part becomes student advance (negative balance)
        SET @NewPaid    = @OldPaid + CASE WHEN @Reduced < 0 THEN -@Reduced ELSE 0 END;
        SET @NewBalance = CASE WHEN @Reduced > 0
                               THEN (CASE WHEN @OldBalance > 0 THEN 0 ELSE @OldBalance END) - @Reduced
                               ELSE @OldBalance END;
    END

    IF @NewPaid < 0
    BEGIN SET @Result = -7; RETURN; END

    DECLARE @AmountChanged BIT =
        CASE WHEN EXISTS (SELECT 1 FROM @New n FULL JOIN @Old o ON o.DetInvoiceId = n.DetInvoiceId
                          WHERE ISNULL(n.PaidAmount, 0) <> ISNULL(o.PaidAmount, 0) OR ISNULL(n.RemoveFromInvoice, 0) = 1)
             THEN 1 ELSE 0 END;

    DECLARE @PostingChanged BIT =
        CASE WHEN @AmountChanged = 1
               OR @NewPaid <> @OldPaid
               OR ISNULL(@PaymentMode, '') <> ISNULL(@OldPaymentMode, '')
               OR ISNULL(@BankAccountId, 0) <> @OldBankAccountId
               OR @ReceiptDate <> @OldReceiptDate
             THEN 1 ELSE 0 END;

    DECLARE @DetailsChanged BIT =
        CASE WHEN ISNULL(@ChequeNo, '')   <> ISNULL(@OldChequeNo, '')
               OR ISNULL(@ChequeDate, '19000101') <> ISNULL(@OldChequeDate, '19000101')
               OR ISNULL(@ChequeBank, '') <> ISNULL(@OldChequeBank, '')
               OR ISNULL(@ChequeType, '') <> ISNULL(@OldChequeType, '')
               OR ISNULL(@BankBranch, '') <> ISNULL(@OldBankBranch, '')
               OR ISNULL(@Remark, '')     <> ISNULL(@OldRemark, '')
             THEN 1 ELSE 0 END;

    IF @PostingChanged = 0 AND @DetailsChanged = 0
    BEGIN SET @Result = -8; RETURN; END

    BEGIN TRY
        BEGIN TRANSACTION;

        -- lock the receipt row and re-check inside the transaction (two users editing at once)
        IF NOT EXISTS (SELECT 1 FROM dbo.V3M_FIN_StudentReceiptMaster WITH (UPDLOCK, HOLDLOCK)
                       WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId AND Valid = 1)
        BEGIN
            ROLLBACK TRANSACTION;
            SET @Result = -1;
            RETURN;
        END

        DECLARE @Audit dbo.ColumnChangeType;

        ------------------------------------------------------------------
        -- only payment details changed -> same receipt, audit only
        ------------------------------------------------------------------
        IF @PostingChanged = 0
        BEGIN
            INSERT INTO @Audit (ColumnName, OldValue, NewValue)
            VALUES ('ChequeNo', @OldChequeNo, @ChequeNo),
                   ('ChequeDate', CONVERT(VARCHAR(10), @OldChequeDate, 103), CONVERT(VARCHAR(10), @ChequeDate, 103)),
                   ('ChequeBank', @OldChequeBank, @ChequeBank),
                   ('ChequeType', @OldChequeType, @ChequeType),
                   ('ChequeBankBranch', @OldBankBranch, @BankBranch),
                   ('Remark', @OldRemark, @Remark),
                   ('EditReason', NULL, @EditReason);

            UPDATE dbo.V3M_FIN_StudentReceiptMaster
            SET ChequeNo = @ChequeNo, ChequeDate = @ChequeDate, ChequeBank = @ChequeBank, ChequeType = @ChequeType,
                ChequeBankBranch = @BankBranch, Remark = @Remark, EditReason = @EditReason
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;

            EXEC dbo.Usp_SaveTransactionLog
                @ReferenceKey = 'V3M_FIN_StudentReceiptMaster', @ReferenceId = @ReceiptNo,
                @TableName = 'V3M_FIN_StudentReceiptMaster', @OperationType = 'EDIT',
                @TransBy = @EditedBy, @IP = NULL, @Changes = @Audit;

            COMMIT TRANSACTION;
            SELECT @NewReceiptId = @ReceiptId, @NewReceiptNo = @ReceiptNo, @Result = 2;
            RETURN;
        END

        ------------------------------------------------------------------
        -- 1. cancel the old receipt as "Edited"
        --    (the cancel SP appends ' | Cancelled: <reason>' to Remark, VARCHAR(250);
        --     the full old remark is kept in the audit log below)
        ------------------------------------------------------------------
        DECLARE @CancelNote VARCHAR(30) = 'Edited';
        IF LEN(ISNULL(@OldRemark, '')) > 250 - LEN(' | Cancelled: ' + @CancelNote)
            UPDATE dbo.V3M_FIN_StudentReceiptMaster
            SET Remark = LEFT(Remark, 250 - LEN(' | Cancelled: ' + @CancelNote))
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;

        DECLARE @CancelResult INT = 0;
        EXEC dbo.V3M_FIN_CancelStudentReceipt
            @ReceiptId = @ReceiptId, @GroupCode = @GroupCode, @BranchCode = @BranchCode,
            @CancelledBy = @EditedBy, @CancelReason = @CancelNote, @CancelType = 2,
            @Result = @CancelResult OUTPUT;

        IF ISNULL(@CancelResult, 0) <> 1
            THROW 50101, 'Receipt could not be cancelled for edit.', 1;

        -- student advance after the cancel took back the old receipt's own effect; the revised receipt's
        -- save SP overwrites the balance, so it is set again below from this value + the new receipt's SB rows
        DECLARE @BalanceAfterCancel DECIMAL(18,2) = ISNULL((
            SELECT TOP 1 Balance FROM dbo.V3M_Fin_StudentBalance
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId
              AND SessionId = @SessionId AND IsValid = 1), 0);

        ------------------------------------------------------------------
        -- 2. fee heads removed from the invoice as well
        ------------------------------------------------------------------
        DECLARE @RmInvoiceId BIGINT, @RmHeadId INT, @RmMonthNo INT, @RmResult INT;
        DECLARE @RmNarration VARCHAR(200) = LEFT('Edit receipt ' + @ReceiptNo + ': ' + @EditReason, 200);

        DECLARE curRemove CURSOR LOCAL FAST_FORWARD FOR
            SELECT InvoiceId, FeeHeadId, MonthNo FROM @New WHERE RemoveFromInvoice = 1;
        OPEN curRemove;
        FETCH NEXT FROM curRemove INTO @RmInvoiceId, @RmHeadId, @RmMonthNo;
        WHILE @@FETCH_STATUS = 0
        BEGIN
            SET @RmResult = 0;
            EXEC dbo.FIN_Usp_RemoveFeeHeadFromChallan
                @StudentId = @StudentId, @InvoiceId = @RmInvoiceId, @HeadId = @RmHeadId, @MonthNo = @RmMonthNo,
                @CreatedBy = @EditedBy, @Narration1 = @RmNarration, @Result = @RmResult OUTPUT;

            IF ISNULL(@RmResult, 0) <> 1
                THROW 50102, 'Fee head could not be removed from the invoice.', 1;

            FETCH NEXT FROM curRemove INTO @RmInvoiceId, @RmHeadId, @RmMonthNo;
        END
        CLOSE curRemove;
        DEALLOCATE curRemove;

        -- invoices that lost lines: status from what is left on them
        UPDATE mi
        SET mi.Ch_Status = CASE WHEN ISNULL(b.Due, 0) <= 0 THEN 3 WHEN ISNULL(b.Received, 0) > 0 THEN 2 ELSE 1 END
        FROM dbo.V3M_FIN_MstInvoice mi
        INNER JOIN (SELECT DISTINCT InvoiceId FROM @New WHERE RemoveFromInvoice = 1) r ON r.InvoiceId = mi.InvoiceId
        OUTER APPLY (
            SELECT SUM(di.Amount - ISNULL(di.Concession, 0) - ISNULL(di.WaiveOff, 0) - ISNULL(di.ReceivedAmt, 0)) AS Due,
                   SUM(ISNULL(di.ReceivedAmt, 0)) AS Received
            FROM dbo.V3M_FIN_DetInvoice di
            WHERE di.InvoiceId = mi.InvoiceId
        ) b
        WHERE mi.Ch_Status > 0;

        ------------------------------------------------------------------
        -- 3. revised receipt (new receipt number)
        ------------------------------------------------------------------
        IF @NewLinesTotal > 0 OR @NewPaid > 0
        BEGIN
            DECLARE @FeeHeads dbo.FeeHeadDetailType;

            -- normal lines (StatusFlag 1, no adjustment): receipt TotalAmount = head amount, Concession = head concession
            INSERT INTO @FeeHeads (FeeHeadId, PaidAmount, LumpsumAmount, MonthNoCsv, FeeHeadAmount, Concession, Deduction, StatusFlag, DetInvoiceId, AdjustAmount)
            SELECT FeeHeadId, PaidAmount, Amount, CAST(MonthNo AS VARCHAR(10)), Amount, Concession, WaiveOff, '1', CAST(DetInvoiceId AS INT), 0
            FROM @New
            WHERE PaidAmount > 0;

            DECLARE @RcptNo VARCHAR(50), @RcptId BIGINT;

            EXEC dbo.V3M_FIN_InsertCounterReceiptDetails
                @StudentId = @StudentId, @GroupCode = @GroupCode, @BranchCode = @BranchCode,
                @SessionId = @SessionId, @ClassCode = @ClassCode, @SectionId = @SectionId,
                @PaidAmount = @NewPaid, @Balance = @NewBalance, @PaymentMode = @PaymentMode,
                @ChequeNo = @ChequeNo, @ChequeDate = @ChequeDate, @ChequeBank = @ChequeBank, @ChequeType = @ChequeType,
                @LateFee = 0, @PreviousBalance = @PreviousBalance, @Remark = @Remark, @SocietyId = @SocietyId,
                @CreatedBy = @EditedBy, @ReceiptDate = @ReceiptDate, @BankAccountId = @BankAccountId, @BankBranch = @BankBranch,
                @FeeHeadDetails = @FeeHeads, @StudentReceiptNo = @RcptNo OUTPUT, @ReceiptId = @RcptId OUTPUT;

            IF ISNULL(@RcptNo, '') = '' OR ISNULL(@RcptId, 0) = 0
                THROW 50103, 'Revised receipt could not be generated.', 1;

            -- every line must have reached its invoice line (the save SP skips lines it cannot match)
            IF ISNULL((SELECT SUM(PaidAmount) FROM dbo.V3M_FIN_StudentReceiptDetail
                       WHERE ReceiptId = @RcptId AND GroupCode = @GroupCode AND BranchCode = @BranchCode
                         AND InvoiceId IN (SELECT InvoiceId FROM @New)), 0) < @NewLinesTotal
                THROW 50104, 'Revised receipt lines do not match the selected fee heads.', 1;

            -- link to the old receipt; late fee lines shown as late fee, the same as the receipt they replace
            DECLARE @NewLateFee DECIMAL(18,2) = ISNULL((SELECT SUM(PaidAmount) FROM @New WHERE IsLateFee = 1 AND PaidAmount > 0), 0);

            UPDATE dbo.V3M_FIN_StudentReceiptMaster
            SET OriginalReceiptId = @ReceiptId,
                EditReason        = @EditReason,
                LateFee           = ISNULL(LateFee, 0) + @NewLateFee
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @RcptId;

            -- V3M_FIN_GeneratedStudentCounterAdjustemntReceipt sets Balance = @NewBalance (absolute);
            -- keep every other advance of the student: balance after cancel + this receipt's SB rows
            UPDATE dbo.V3M_Fin_StudentBalance
            SET Balance = @BalanceAfterCancel + ISNULL((
                    SELECT SUM(Amount) FROM dbo.V3M_FIN_FeeHeadLedger
                    WHERE ReceiptId = @RcptId AND TransType = 'SB' AND IsValid = 1), 0)
            WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND StudentId = @StudentId
              AND SessionId = @SessionId AND IsValid = 1;

            SELECT @NewReceiptId = @RcptId, @NewReceiptNo = @RcptNo;
        END

        UPDATE dbo.V3M_FIN_StudentReceiptMaster
        SET IsEdited = 1, EditReason = @EditReason
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND ReceiptId = @ReceiptId;

        ------------------------------------------------------------------
        -- 4. journal voucher of the old receipt (V3M_Fin_ReceiptJournalEntry, BillNo = ReceiptId)
        ------------------------------------------------------------------
        UPDATE jd
        SET jd.IsValid = 0, jd.UpdatedBy = @EditedBy, jd.UpdatedDate = GETDATE()
        FROM dbo.V3M_Fin_DetJournalLedger jd
        INNER JOIN dbo.V3M_Fin_MstJournalLedger jm ON jm.JLSeedId = jd.JLID
        WHERE jm.GroupCode = @GroupCode AND jm.BranchCode = @BranchCode AND jm.TransType = 'REC'
          AND jm.BillNo = CAST(@ReceiptId AS VARCHAR(20)) AND jm.IsValid = 1;

        UPDATE dbo.V3M_Fin_MstJournalLedger
        SET IsValid = 0, IsModified = 1, UpdatedBy = @EditedBy, UpdatedDate = GETDATE()
        WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND TransType = 'REC'
          AND BillNo = CAST(@ReceiptId AS VARCHAR(20)) AND IsValid = 1;

        ------------------------------------------------------------------
        -- 5. audit
        ------------------------------------------------------------------
        INSERT INTO @Audit (ColumnName, OldValue, NewValue)
        VALUES ('ReceiptNo', @ReceiptNo, NULLIF(@NewReceiptNo, '')),
               ('PaidAmount', CAST(@OldPaid AS VARCHAR(20)), CAST(@NewPaid AS VARCHAR(20))),
               ('FeeHeadTotal', CAST(@OldLinesTotal AS VARCHAR(20)), CAST(@NewLinesTotal AS VARCHAR(20))),
               ('PaymentMode', @OldPaymentMode, @PaymentMode),
               ('ReceiptDate', CONVERT(VARCHAR(10), @OldReceiptDate, 103), CONVERT(VARCHAR(10), @ReceiptDate, 103)),
               ('Remark', @OldRemark, @Remark),
               ('Difference', NULL, CASE WHEN @Reduced > 0 THEN CASE WHEN @DifferenceMode = 2 THEN 'Refund ' ELSE 'Advance ' END + CAST(@Reduced AS VARCHAR(20)) END),
               ('EditReason', NULL, @EditReason);

        EXEC dbo.Usp_SaveTransactionLog
            @ReferenceKey = 'V3M_FIN_StudentReceiptMaster', @ReferenceId = @ReceiptNo,
            @TableName = 'V3M_FIN_StudentReceiptMaster', @OperationType = 'EDIT',
            @TransBy = @EditedBy, @IP = NULL, @Changes = @Audit;

        COMMIT TRANSACTION;
        SET @Result = CASE WHEN @NewReceiptId > 0 THEN 1 ELSE 3 END;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        INSERT INTO dbo.Det_ExceptionDetails (ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
        VALUES ('Finance', 'ViewStudentReceipt', 'V3M_FIN_EditStudentReceipt', ERROR_MESSAGE() + ' Line:' + CAST(ERROR_LINE() AS VARCHAR(10)), GETDATE());

        SELECT @NewReceiptId = 0, @NewReceiptNo = '', @Result = 0;
        THROW;
    END CATCH
END
GO
