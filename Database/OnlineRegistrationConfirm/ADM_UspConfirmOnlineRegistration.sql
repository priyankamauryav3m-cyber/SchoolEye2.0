-- View Registration > Enter Registration Fee
-- Online registration is saved with a temporary number (TempRegistrationNo, e.g. TMP0003) and ApplicationStatus = 0.
-- This procedure takes the registration fee, saves the edited details, gives the real RegistrationNo
-- (same numbering as ADM_UspRegistration) and sets ApplicationStatus = 1.
-- New procedure only: no table or existing procedure is changed.
-- @Result : 1 = done, -1 = registration not found, -2 = already confirmed (not a temporary registration), -3 = number not generated, 0 = error

CREATE OR ALTER PROCEDURE [dbo].[ADM_UspConfirmOnlineRegistration]
 @GroupCode VARCHAR(10), @BranchCode VARCHAR(10), @SessionId BIGINT, @RegistrationId BIGINT,
 @FirstName VARCHAR(100), @MiddleName VARCHAR(100), @LastName VARCHAR(100), @Gender VARCHAR(10), @DateOfBirth DATE, @ClassCode VARCHAR(10),
 @MotherTitle VARCHAR(10), @MotherName VARCHAR(100), @MotherContactNo VARCHAR(30), @MotherEmailId VARCHAR(100),
 @FatherTitle VARCHAR(10), @FatherName VARCHAR(100), @FatherContactNo VARCHAR(30), @FatherEmailId VARCHAR(100),
 @SMSMobileNo VARCHAR(13), @AddressLine1 VARCHAR(150), @AddressLine2 VARCHAR(150), @Pincode VARCHAR(10), @ContactNo VARCHAR(20),
 @EWS INT, @Sibling INT, @RegistrationFee DECIMAL(18,2), @PaymentMode VARCHAR(30), @Remarks VARCHAR(300), @CBSERollNo VARCHAR(20),
 @CreatedBy VARCHAR(50),
 @Result INT OUTPUT, @RegistrationNo VARCHAR(20) OUTPUT
AS
BEGIN
 SET NOCOUNT ON;
 SET @Result = 0;
 SET @RegistrationNo = NULL;
 DECLARE @AppStatus INT;
 DECLARE @NewRegNo VARCHAR(20);
 DECLARE @KeyValue BIGINT;
 DECLARE @ReservedSeat BIT = CASE WHEN @EWS = 1 THEN 1 ELSE 0 END;

 BEGIN TRY
 BEGIN TRANSACTION

  -- lock the row till COMMIT, so the same registration is not confirmed twice
  SELECT @AppStatus = ApplicationStatus
  FROM ADM_Registration WITH (UPDLOCK, HOLDLOCK)
  WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND RegistrationId = @RegistrationId;

  IF (@AppStatus IS NULL)
  BEGIN
   SET @Result = -1;
   ROLLBACK TRANSACTION;
   RETURN;
  END

  IF (@AppStatus <> 0)
  BEGIN
   SET @Result = -2;
   ROLLBACK TRANSACTION;
   RETURN;
  END

  -- lock the number row till COMMIT, so no other registration takes the same RegistrationNo in between
  SELECT @KeyValue = KeyValue FROM MstIdGeneration WITH (UPDLOCK, HOLDLOCK)
  WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND KeyWord = 'RegistrationNo';

  -- same numbering as ADM_UspRegistration
  EXEC UspGenerateID @GroupCode, @BranchCode, '', @SessionId, 'RegistrationNo', @NewRegNo OUTPUT;

  IF (ISNULL(@NewRegNo, '') = '')
  BEGIN
   SET @Result = -3;
   ROLLBACK TRANSACTION;
   RETURN;
  END

  SELECT @FirstName = dbo.Fn_GetNamingConvention(@GroupCode, @BranchCode, @FirstName);
  SELECT @MiddleName = dbo.Fn_GetNamingConvention(@GroupCode, @BranchCode, @MiddleName);
  SELECT @LastName = dbo.Fn_GetNamingConvention(@GroupCode, @BranchCode, @LastName);
  SELECT @FatherName = dbo.Fn_GetNamingConvention(@GroupCode, @BranchCode, @FatherName);
  SELECT @MotherName = dbo.Fn_GetNamingConvention(@GroupCode, @BranchCode, @MotherName);

  UPDATE ADM_Registration
  SET RegistrationNo = @NewRegNo,
      ApplicationStatus = 1,
      ChildFirstName = @FirstName,
      ChildMiddleName = @MiddleName,
      ChildLastName = @LastName,
      Gender = @Gender,
      DateOfBirth = @DateOfBirth,
      ClassCode = @ClassCode,
      RegistrationFee = @RegistrationFee,
      PaymentMode = @PaymentMode,
      remarks = @Remarks,
      CBSERollNo = @CBSERollNo
  WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND RegistrationId = @RegistrationId;

  IF EXISTS (SELECT 1 FROM ADM_ParentDetails WHERE SessionId = @SessionId AND RegistrationId = @RegistrationId)
  BEGIN
   UPDATE ADM_ParentDetails
   SET FatherTitle = @FatherTitle, FatherName = @FatherName, FatherContactNo = @FatherContactNo, FatherEMail = @FatherEmailId,
       MotherTitle = @MotherTitle, MotherName = @MotherName, MotherContactNo = @MotherContactNo, MotherEMail = @MotherEmailId,
       SMSMobileNo = @SMSMobileNo
   WHERE SessionId = @SessionId AND RegistrationId = @RegistrationId;
  END
  ELSE
  BEGIN
   INSERT INTO ADM_ParentDetails(SessionId, RegistrationId, FatherTitle, FatherName, FatherQualification,
     FatherOccupation, FatherEMail, FatherAnnualIncome, FatherContactNo, MotherTitle, MotherName, MotherQualification,
     MotherOccupation, MotherEMail, MotherAnnualIncome, MotherContactNo, SMSMobileNo, CreatedDate, CreatedBy)
   VALUES(@SessionId, @RegistrationId, @FatherTitle, @FatherName, 0, 0, @FatherEmailId,
     0, @FatherContactNo, @MotherTitle, @MotherName, 0, 0, @MotherEmailId, 0, @MotherContactNo, @SMSMobileNo, GETDATE(), @CreatedBy);
  END

  IF EXISTS (SELECT 1 FROM ADM_AddressInformation WHERE SessionId = @SessionId AND RegistrationId = @RegistrationId AND AddressType = 'C')
  BEGIN
   UPDATE ADM_AddressInformation
   SET Line1 = @AddressLine1, Line2 = @AddressLine2, PinCode = @Pincode, ContactNo = @ContactNo
   WHERE SessionId = @SessionId AND RegistrationId = @RegistrationId AND AddressType = 'C';
  END
  ELSE
  BEGIN
   INSERT INTO ADM_AddressInformation(SessionId, RegistrationId, Line1, Line2, PinCode, ContactNo, AddressTo, AddressType, CreatedDate, CreatedBy)
   VALUES(@SessionId, @RegistrationId, @AddressLine1, @AddressLine2, @Pincode, @ContactNo, 'Student', 'C', GETDATE(), @CreatedBy);
  END

  IF EXISTS (SELECT 1 FROM ADM_OtherInformation WHERE SessionId = @SessionId AND RegistrationId = @RegistrationId)
  BEGIN
   UPDATE ADM_OtherInformation
   SET CoreCategory = @EWS, IsReservedSeat = @ReservedSeat, Sibling = CASE WHEN @Sibling = 1 THEN 1 ELSE 0 END
   WHERE SessionId = @SessionId AND RegistrationId = @RegistrationId;
  END
  ELSE
  BEGIN
   INSERT INTO ADM_OtherInformation(SessionId, RegistrationId, DistanceFromSchool, CoreCategory,
     IsReservedSeat, SingleParent, FatherTransferableJob, MoterTransferableJob, GirlChildOnly, DefencePerson, IsFirstBornChild, Sibling, CreatedDate, CreatedBy)
   VALUES(@SessionId, @RegistrationId, '0', @EWS, @ReservedSeat, 0, 0, 0, 0, 0, 0, CASE WHEN @Sibling = 1 THEN 1 ELSE 0 END, GETDATE(), @CreatedBy);
  END

  INSERT INTO ADM_RegistrationStatus(SessionId, RegistrationId, RegistrationStatus, ChangedDate, ChangedBy)
  VALUES(@SessionId, @RegistrationId, 1, GETDATE(), @CreatedBy);

  IF (@RegistrationFee > 0)
  BEGIN
   INSERT INTO ADM_RegistrationReceipt(SessionId, RegistrationId, Amount, ReceiptDate, CreatedBy, PaymentMode)
   VALUES(@SessionId, @RegistrationId, @RegistrationFee, GETDATE(), @CreatedBy, @PaymentMode);
  END

  -- next number, same as ADM_UspRegistration
  IF EXISTS (SELECT 1 FROM MstAdmissionClass WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND ClassCode = @ClassCode AND ISNULL(RegistrationId, 0) > 0)
  BEGIN
   UPDATE MstAdmissionClass SET RegistrationId = RegistrationId + 1
   WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND ClassCode <> 'Nursury';
  END
  ELSE
  BEGIN
   EXEC Usp_UpdateStudentKeyValues @GroupCode, @BranchCode, @SessionId, 'RegistrationNo';
  END

 COMMIT TRANSACTION
 SET @RegistrationNo = @NewRegNo;
 SET @Result = 1;
 END TRY
 BEGIN CATCH
  IF (@@TRANCOUNT > 0)
   ROLLBACK TRANSACTION;
  SET @Result = 0;
  SET @RegistrationNo = NULL;
  INSERT INTO Det_ExceptionDetails(ExcModule, ExcPage, ExcMethod, ExcMessage, ExcDate)
  VALUES('Procedure', 'ViewRegistration', 'Confirm Online Registration', ERROR_MESSAGE() + ' Line: ' + CAST(ERROR_LINE() AS VARCHAR(10)), GETDATE());
 END CATCH
END
GO

-- Test (local only):
-- DECLARE @r INT, @no VARCHAR(20)
-- EXEC ADM_UspConfirmOnlineRegistration @GroupCode='01', @BranchCode='01', @SessionId=1043, @RegistrationId=0,
--   @FirstName='A', @MiddleName='', @LastName='', @Gender='Male', @DateOfBirth='2018-01-01', @ClassCode='Class1',
--   @MotherTitle='Mrs', @MotherName='', @MotherContactNo='', @MotherEmailId='', @FatherTitle='Mr', @FatherName='', @FatherContactNo='', @FatherEmailId='',
--   @SMSMobileNo='9999999999', @AddressLine1='', @AddressLine2='', @Pincode='', @ContactNo='', @EWS=0, @Sibling=0,
--   @RegistrationFee=500, @PaymentMode='Cash', @Remarks='', @CBSERollNo='', @CreatedBy='admin', @Result=@r OUTPUT, @RegistrationNo=@no OUTPUT
-- SELECT @r Result, @no RegistrationNo
