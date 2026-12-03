/* ============================================================================
   Login OTP SMS settings for GroupCode 01 / BranchCode 01 (same as group 18 / branch 03)

   LoginOTPMessage : registered SMS text, (OTP) and (duration) are filled by the API
   LoginOTPMins    : OTP validity in minutes

   Inserts only when the key is not there yet (safe to run again).

   Rollback:
      DELETE FROM DefaultSettings
       WHERE GroupCode = '01' AND BranchCode = '01'
         AND KeyName IN ('LoginOTPMessage', 'LoginOTPMins');
   ============================================================================ */

SET XACT_ABORT ON;
BEGIN TRAN;

IF NOT EXISTS (SELECT 1 FROM dbo.DefaultSettings
                WHERE GroupCode = '01' AND BranchCode = '01' AND KeyName = 'LoginOTPMessage')
    INSERT INTO dbo.DefaultSettings (GroupCode, BranchCode, KeyName, KeyValue, Description)
    VALUES ('01', '01', 'LoginOTPMessage', 'OTP',
            '(OTP) is the OTP to login to your ERP System. It is valid for (duration) minutes. OTPs are SECRET. Do Not disclose it to anyone.');

IF NOT EXISTS (SELECT 1 FROM dbo.DefaultSettings
                WHERE GroupCode = '01' AND BranchCode = '01' AND KeyName = 'LoginOTPMins')
    INSERT INTO dbo.DefaultSettings (GroupCode, BranchCode, KeyName, KeyValue, Description)
    VALUES ('01', '01', 'LoginOTPMins', '5', 'OTP Validity in Minutes');

COMMIT TRAN;

SELECT DID, GroupCode, BranchCode, KeyName, KeyValue, Description
  FROM dbo.DefaultSettings
 WHERE KeyName LIKE '%OTP%'
 ORDER BY GroupCode, BranchCode, KeyName;
