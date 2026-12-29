/*
    Rollback of 01_V3M_FIN_UspUpdateLateFeeWithMaxLimit.sql
    First deploy the old API (it calls V3M_FIN_UspUpdateLateFee, which was never changed), then run this.
    MaxLimit values already saved from the edit popup stay as they are.
*/
DROP PROCEDURE IF EXISTS [dbo].[V3M_FIN_UspUpdateLateFeeWithMaxLimit];
GO
