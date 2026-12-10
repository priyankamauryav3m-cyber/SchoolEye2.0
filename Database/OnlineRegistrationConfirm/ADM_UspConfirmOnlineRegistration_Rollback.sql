-- Rollback of ADM_UspConfirmOnlineRegistration.sql
-- Removes only the new procedure. No table or other procedure was changed by the migration.
-- Registrations already confirmed with it keep their RegistrationNo and ApplicationStatus = 1 (data is not reverted).

IF OBJECT_ID('dbo.ADM_UspConfirmOnlineRegistration', 'P') IS NOT NULL
 DROP PROCEDURE dbo.ADM_UspConfirmOnlineRegistration;
GO
