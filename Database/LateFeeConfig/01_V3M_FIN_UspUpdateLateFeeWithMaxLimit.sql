/*
    V3M_FIN_UspUpdateLateFeeWithMaxLimit: edit of a late fee row now also saves Max Late Fee (MaxLimit)

    Page    : /feeCollectionPeriod -> View Late Fee -> Search -> Edit
    How     : calls the existing V3M_FIN_UspUpdateLateFee (not changed), then saves MaxLimit on the same row.
              No outer transaction: the existing procedure may use its own. If the MaxLimit step fails an error
              is returned and the user can save again.
    MaxLimit: 0 = no limit (same rule as V3M_FIN_CalculateLateFee).
    Result  : same @ResultValue as V3M_FIN_UspUpdateLateFee (1 = updated, -1 = already exists).
    Order   : run this BEFORE deploying the new API.
    Rollback: 01_V3M_FIN_UspUpdateLateFeeWithMaxLimit_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE [dbo].[V3M_FIN_UspUpdateLateFeeWithMaxLimit]
    @Lid         INT,
    @GroupCode   VARCHAR(10),
    @BranchCode  VARCHAR(10),
    @SessionId   BIGINT,
    @Amount      DECIMAL(18,2),
    @MaxLimit    DECIMAL(18,2),
    @PeriodId    INT,
    @ClassCode   VARCHAR(MAX),
    @StartDate   DATETIME,
    @EndDate     DATETIME,
    @CreatedBy   VARCHAR(100),
    @ResultValue INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    IF ISNULL(@MaxLimit, 0) < 0
        THROW 50001, 'Max late fee cannot be negative.', 1;

    EXEC dbo.V3M_FIN_UspUpdateLateFee
         @Lid         = @Lid,
         @GroupCode   = @GroupCode,
         @BranchCode  = @BranchCode,
         @SessionId   = @SessionId,
         @Amount      = @Amount,
         @periodId    = @PeriodId,
         @ClassCode   = @ClassCode,
         @StartDate   = @StartDate,
         @EndDate     = @EndDate,
         @CreatedBy   = @CreatedBy,
         @ResultValue = @ResultValue OUTPUT;

    IF @ResultValue = 1
    BEGIN
        UPDATE dbo.V3M_FIN_LateFeeConfigDetail
        SET MaxLimit = ISNULL(@MaxLimit, 0)
        WHERE Lid = @Lid AND GroupCode = @GroupCode AND BranchCode = @BranchCode;

        IF @@ROWCOUNT = 0
            THROW 50002, 'Max late fee was not saved. Late fee record was not found.', 1;
    END
END
GO
