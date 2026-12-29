/*  Read only. Run before 01_V3M_FIN_UspUpdateLateFeeWithMaxLimit.sql. */

-- 1. Both must be OK
SELECT CASE WHEN COL_LENGTH('dbo.V3M_FIN_LateFeeConfigDetail', 'Lid')      IS NULL THEN 'MISSING' ELSE 'OK' END AS LidColumn,
       CASE WHEN COL_LENGTH('dbo.V3M_FIN_LateFeeConfigDetail', 'MaxLimit') IS NULL THEN 'MISSING' ELSE 'OK' END AS MaxLimitColumn;

-- 2. The list must return MaxLimit, otherwise the edit popup opens with 0 and saving would remove the limit
SELECT CASE WHEN OBJECT_DEFINITION(OBJECT_ID('dbo.USP_GetLateFeeConfigList')) LIKE '%MaxLimit%'
            THEN 'OK' ELSE 'CHECK: MaxLimit not returned' END AS ListProcedure;

-- 3. The existing procedure must UPDATE the same Lid row (not insert a new row)
EXEC sp_helptext 'dbo.V3M_FIN_UspUpdateLateFee';
