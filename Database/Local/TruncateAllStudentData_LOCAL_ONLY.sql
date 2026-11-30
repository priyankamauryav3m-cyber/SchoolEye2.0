/* ============================================================================
   LOCAL TEST DB ONLY - removes EVERY student record (enquiry, registration, admission,
   parents, address, documents, attendance, fee invoice / receipt / ledger, messages,
   summer activity registrations, activity log). Masters (class, section, fee head,
   fee template, session, users, settings) are NOT touched.
   NEVER run on the live database.
   Backup taken before the first run:
     ...\MSSQL\Backup\SchoolEyeV2_BeforeStudentTruncate_20261130_1643.bak
   ============================================================================ */
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF DB_NAME() <> N'SchoolEyeV2' OR @@SERVERNAME NOT LIKE N'%SQLEXPRESS01%'
BEGIN
    RAISERROR(N'Stopped: this script is only for the local SchoolEyeV2 (SQLEXPRESS01).', 16, 1);
    RETURN;
END

DECLARE @tables TABLE (Seq INT IDENTITY, Name SYSNAME);
INSERT INTO @tables (Name) VALUES
 -- enquiry
 (N'ENQ_FollowUpDetails'), (N'ENQ_EnquiryHistroy'), (N'ENQ_Enquiry'),
 -- registration
 (N'ADM_AddressInformation'), (N'ADM_FamilyInfoDetails'), (N'ADM_InteractionComments'), (N'ADM_OtherInformation'),
 (N'ADM_ParentDetails'), (N'ADM_PassportDetails'), (N'ADM_PublishListDetails'), (N'ADM_RegistrationPointDetails'),
 (N'ADM_RegistrationReceipt'), (N'ADM_RegistrationStatus'), (N'ADM_StudentDocument'), (N'ADM_StudentDocumentHistory'),
 (N'adm_studentregistrationSubject'), (N'ADM_StudentRegistrationSubjectMarks'), (N'MstAdmissionClassHistory'), (N'Adm_Registration'),
 -- student (admission)
 (N'StudentMaster'), (N'StudentMasterHistory'), (N'StudentParent'), (N'StudentParentHistory'),
 (N'StudentAddress'), (N'StudentAddressHistory'), (N'StudentAdditionalInformation'), (N'StudentAdditionalInformationHistory'),
 (N'StudentPassportDetails'), (N'StudentPassportDetailsHistory'), (N'StudentVisitorsDetails'), (N'StudentVisitorsDetailsHistory'),
 (N'StudentJourney'), (N'Students'), (N'STU_ClassPromotion'), (N'STU_RollNoHistory'), (N'ATT_StudentAttendanceMaster'),
 (N'MstStudentAlumniData'), (N'MstStudentAlumniDataHistory'), (N'V3M_StudentTCDetail'), (N'V3M_DIS_StudentIndiscipline'),
 (N'V3M_CCE_OptionalSubjectStudent'), (N'EX_FeedBackSmsLink'), (N'TPT_FeeMonthConfig'),
 -- fee
 (N'FEE_MiscellaneousReceipt'), (N'FEE_MiscellaneousChallan'), (N'FEE_AdjustmentReceipt'), (N'FEE_LedgerTransaction'),
 (N'V3M_FIN_ReceiptRefundOtp'), (N'V3M_FIN_StudentChequeBounce'), (N'V3M_FIN_FeeHeadLedger'), (N'V3M_FIN_StudentReceiptDetail'),
 (N'V3M_FIN_StudentReceiptMaster'), (N'V3M_FIN_DetInvoice'), (N'V3M_FIN_MstInvoice'), (N'V3M_FIN_MstStudentBankReceived'),
 (N'V3M_FIN_Online_InitiateTransDetails'), (N'V3M_FIN_StudentLedger'), (N'V3M_Fin_StudentBalance'), (N'V3M_FIN_StudentLibilities'),
 (N'V3M_Fin_StudentWaiveOff'), (N'V3M_FIN_AdvanceDonationWaiveOff'), (N'V3M_FIN_StudentBankAccount'),
 (N'V3M_FIN_DetConcessionMapToStudent'), (N'V3M_FIN_DetConcessionMapToStudentHistory'), (N'V3M_FIN_DetFeeHeadMappedToStudent'),
 (N'V3M_FIN_DetMapStudentFeeHeadConcession'),
 -- summer activity registrations, messages to students, activity log
 (N'V3M_FIN_Online_SummerActivities_InitiateTransDetails'), (N'OtherActivities'),
 (N'Alert_SmsEmailToBeSend'), (N'ActivityLog');

DECLARE @Seq INT = 1, @Max INT = (SELECT MAX(Seq) FROM @tables), @Name SYSNAME, @Sql NVARCHAR(400), @Rows BIGINT;
DECLARE @done TABLE (TableName SYSNAME, RowsRemoved BIGINT, Method VARCHAR(10));

WHILE @Seq <= @Max
BEGIN
    SELECT @Name = Name FROM @tables WHERE Seq = @Seq;
    IF OBJECT_ID(N'dbo.' + @Name, N'U') IS NOT NULL
    BEGIN
        SELECT @Rows = SUM(p.rows) FROM sys.partitions p WHERE p.object_id = OBJECT_ID(N'dbo.' + @Name) AND p.index_id IN (0, 1);
        -- a table referenced by a foreign key cannot be truncated: delete + reseed
        IF EXISTS (SELECT 1 FROM sys.foreign_keys WHERE referenced_object_id = OBJECT_ID(N'dbo.' + @Name))
        BEGIN
            SET @Sql = N'DELETE FROM dbo.' + QUOTENAME(@Name) + N';';
            EXEC sp_executesql @Sql;
            IF OBJECTPROPERTY(OBJECT_ID(N'dbo.' + @Name), 'TableHasIdentity') = 1
            BEGIN
                SET @Sql = N'DBCC CHECKIDENT (''dbo.' + @Name + N''', RESEED, 0) WITH NO_INFOMSGS;';
                EXEC sp_executesql @Sql;
            END
            INSERT INTO @done VALUES (@Name, @Rows, 'DELETE');
        END
        ELSE
        BEGIN
            SET @Sql = N'TRUNCATE TABLE dbo.' + QUOTENAME(@Name) + N';';
            EXEC sp_executesql @Sql;
            INSERT INTO @done VALUES (@Name, @Rows, 'TRUNCATE');
        END
    END
    SET @Seq += 1;
END

SELECT TableName, RowsRemoved, Method FROM @done ORDER BY RowsRemoved DESC, TableName;
