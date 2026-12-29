/*
    Rollback of 09_V3M_FIN_UspGetFeeEventDetail.sql. Run after the previous API / UI are deployed.
    Removes the new read only procedure. No table or fee data is touched.
*/
SET NOCOUNT ON;
GO
DROP PROCEDURE IF EXISTS dbo.V3M_FIN_UspGetFeeEventDetail;
GO
