/* ============================================================================
   LOCAL TEST DATA - 100 students from Students_100_Class1to5.xlsx (Class1 to Class5, 20 each)
     odd  Sr No (1,3,5 ... 99)  -> 50 ENQUIRIES    (ENQ_UspSubmitEnquiry, same as the Enquiry page)
     even Sr No (2,4,6 ... 100) -> 50 REGISTRATIONS (ADM_UspRegistration, same as the Registration page)
   So every class gets 10 enquiries + 10 registrations.
   Session 2026-2027 (SessionId 1043), GroupCode 01 / BranchCode 01.
   Excel has only name / gender / father / mother / class, so:
     Gender     Boy -> Male, Girl -> Female (MstGender)
     DOB        made from the class (Class1 = born 2020 ... Class5 = born 2016)
     Mobile     left empty (no real numbers in the file; nothing is sent to anyone)
     Reg. fee   500 Cash, category General
   NEVER run on the live database.
   ============================================================================ */
SET NOCOUNT ON;

IF DB_NAME() <> N'SchoolEyeV2' OR @@SERVERNAME NOT LIKE N'%SQLEXPRESS01%'
BEGIN
    RAISERROR(N'Stopped: this script is only for the local SchoolEyeV2 (SQLEXPRESS01).', 16, 1);
    RETURN;
END

DECLARE @GroupCode VARCHAR(20) = '01', @BranchCode VARCHAR(20) = '01', @SessionId BIGINT = 1043, @CreatedBy VARCHAR(50) = 'V3M', @Today DATETIME = GETDATE();

DECLARE @Students TABLE (SrNo INT PRIMARY KEY, StudentName NVARCHAR(150), Gender VARCHAR(10), FatherName NVARCHAR(100), MotherName NVARCHAR(100), ClassCode VARCHAR(20));
INSERT INTO @Students (SrNo, StudentName, Gender, FatherName, MotherName, ClassCode) VALUES
    (1, N'Pavan Bhatt', 'Boy', N'Vivek Bhatt', N'Gauri Bhatt', 'Class1'),
    (2, N'Harsh Chopra', 'Boy', N'Rupesh Chopra', N'Garima Chopra', 'Class1'),
    (3, N'Reyan Naidu', 'Boy', N'Lokesh Naidu', N'Nandini Naidu', 'Class1'),
    (4, N'Harsh Malik', 'Boy', N'Zakir Malik', N'Anupama Malik', 'Class1'),
    (5, N'Lakshya Malik', 'Boy', N'Ravi Malik', N'Chanda Malik', 'Class1'),
    (6, N'Hardik Solanki', 'Boy', N'Harish Solanki', N'Archana Solanki', 'Class1'),
    (7, N'Yuvraj Chaudhary', 'Boy', N'Arun Chaudhary', N'Nidhi Chaudhary', 'Class1'),
    (8, N'Varun Pandey', 'Boy', N'Yatin Pandey', N'Khushboo Pandey', 'Class1'),
    (9, N'Kabir Yadav', 'Boy', N'Shailesh Yadav', N'Farah Yadav', 'Class1'),
    (10, N'Vedant Rao', 'Boy', N'Balram Rao', N'Rachna Rao', 'Class1'),
    (11, N'Aarna Mittal', 'Girl', N'Ajay Mittal', N'Seema Mittal', 'Class1'),
    (12, N'Aahana Jain', 'Girl', N'Jai Jain', N'Usha Jain', 'Class1'),
    (13, N'Aditi Rajput', 'Girl', N'Chandan Rajput', N'Ekta Rajput', 'Class1'),
    (14, N'Drishti Rajput', 'Girl', N'Rahul Rajput', N'Priya Rajput', 'Class1'),
    (15, N'Amaira Menon', 'Girl', N'Hemant Menon', N'Pallavi Menon', 'Class1'),
    (16, N'Zoya Garg', 'Girl', N'Vivek Garg', N'Durga Garg', 'Class1'),
    (17, N'Inaya Rastogi', 'Girl', N'Dinesh Rastogi', N'Shweta Rastogi', 'Class1'),
    (18, N'Bhumi Bajaj', 'Girl', N'Mukesh Bajaj', N'Shweta Bajaj', 'Class1'),
    (19, N'Alisha Chaudhary', 'Girl', N'Sameer Chaudhary', N'Shobha Chaudhary', 'Class1'),
    (20, N'Saanvi Patil', 'Girl', N'Ravi Patil', N'Savita Patil', 'Class1'),
    (21, N'Ekansh Tyagi', 'Boy', N'Varun Tyagi', N'Zoya Tyagi', 'Class2'),
    (22, N'Lakshya Chaudhary', 'Boy', N'Dhiraj Chaudhary', N'Zoya Chaudhary', 'Class2'),
    (23, N'Neil Bisht', 'Boy', N'Jagdish Bisht', N'Poonam Bisht', 'Class2'),
    (24, N'Hitesh Gupta', 'Boy', N'Dilip Gupta', N'Rekha Gupta', 'Class2'),
    (25, N'Yug Chopra', 'Boy', N'Tejpal Chopra', N'Anupama Chopra', 'Class2'),
    (26, N'Darsh Mittal', 'Boy', N'Govind Mittal', N'Tripti Mittal', 'Class2'),
    (27, N'Yash Joshi', 'Boy', N'Manoj Joshi', N'Damini Joshi', 'Class2'),
    (28, N'Raghav Pillai', 'Boy', N'Yash Pillai', N'Geeta Pillai', 'Class2'),
    (29, N'Inder Jha', 'Boy', N'Yogesh Jha', N'Dipti Jha', 'Class2'),
    (30, N'Devansh Tyagi', 'Boy', N'Rajesh Tyagi', N'Divya Tyagi', 'Class2'),
    (31, N'Bani Rao', 'Girl', N'Rahul Rao', N'Zoya Rao', 'Class2'),
    (32, N'Aditi Jain', 'Girl', N'Imran Jain', N'Khushboo Jain', 'Class2'),
    (33, N'Ishani Kapoor', 'Girl', N'Praveen Kapoor', N'Pallavi Kapoor', 'Class2'),
    (34, N'Chitra Solanki', 'Girl', N'Ravi Solanki', N'Mamta Solanki', 'Class2'),
    (35, N'Zara Qureshi', 'Girl', N'Arvind Qureshi', N'Rani Qureshi', 'Class2'),
    (36, N'Ojasvi Dahiya', 'Girl', N'Sunil Dahiya', N'Anjali Dahiya', 'Class2'),
    (37, N'Vidhi Patil', 'Girl', N'Rajesh Patil', N'Alka Patil', 'Class2'),
    (38, N'Diya Malhotra', 'Girl', N'Rajiv Malhotra', N'Urmila Malhotra', 'Class2'),
    (39, N'Pooja Reddy', 'Girl', N'Imran Reddy', N'Tanu Reddy', 'Class2'),
    (40, N'Tara Shinde', 'Girl', N'Hitesh Shinde', N'Ekta Shinde', 'Class2'),
    (41, N'Vansh Deshmukh', 'Boy', N'Alok Deshmukh', N'Deepa Deshmukh', 'Class3'),
    (42, N'Utkarsh Tyagi', 'Boy', N'Vinod Tyagi', N'Lalita Tyagi', 'Class3'),
    (43, N'Ayaan Khanna', 'Boy', N'Alok Khanna', N'Monika Khanna', 'Class3'),
    (44, N'Farhan Mittal', 'Boy', N'Mithun Mittal', N'Renu Mittal', 'Class3'),
    (45, N'Lavish Rawat', 'Boy', N'Jatin Rawat', N'Bindu Rawat', 'Class3'),
    (46, N'Jayesh Sharma', 'Boy', N'Tushar Sharma', N'Archana Sharma', 'Class3'),
    (47, N'Tushar Bisht', 'Boy', N'Shailesh Bisht', N'Anita Bisht', 'Class3'),
    (48, N'Shlok Qureshi', 'Boy', N'Jitendra Qureshi', N'Chhavi Qureshi', 'Class3'),
    (49, N'Vihaan Sinha', 'Boy', N'Abhishek Sinha', N'Rachna Sinha', 'Class3'),
    (50, N'Hitesh Mittal', 'Boy', N'Tejpal Mittal', N'Anita Mittal', 'Class3'),
    (51, N'Aditi Patel', 'Girl', N'Lakhan Patel', N'Radha Patel', 'Class3'),
    (52, N'Zainab Ansari', 'Girl', N'Praveen Ansari', N'Bharti Ansari', 'Class3'),
    (53, N'Pihu Pandey', 'Girl', N'Anand Pandey', N'Kamini Pandey', 'Class3'),
    (54, N'Anjali Fernandes', 'Girl', N'Rakesh Fernandes', N'Tripti Fernandes', 'Class3'),
    (55, N'Gunjan Sharma', 'Girl', N'Bhupesh Sharma', N'Kavita Sharma', 'Class3'),
    (56, N'Isha Patel', 'Girl', N'Atul Patel', N'Lovely Patel', 'Class3'),
    (57, N'Isha Tyagi', 'Girl', N'Lalit Tyagi', N'Sapna Tyagi', 'Class3'),
    (58, N'Trisha Patil', 'Girl', N'Umesh Patil', N'Ishita Patil', 'Class3'),
    (59, N'Saanvi Qureshi', 'Girl', N'Bharat Qureshi', N'Nandini Qureshi', 'Class3'),
    (60, N'Hansika Srivastava', 'Girl', N'Pramod Srivastava', N'Indu Srivastava', 'Class3'),
    (61, N'Hardik Rastogi', 'Boy', N'Keshav Rastogi', N'Rachna Rastogi', 'Class4'),
    (62, N'Qasim Kumar', 'Boy', N'Anil Kumar', N'Mamta Kumar', 'Class4'),
    (63, N'Reyan Khanna', 'Boy', N'Mohit Khanna', N'Sunita Khanna', 'Class4'),
    (64, N'Jai Gupta', 'Boy', N'Chandan Gupta', N'Charu Gupta', 'Class4'),
    (65, N'Kian Ghosh', 'Boy', N'Pankaj Ghosh', N'Nidhi Ghosh', 'Class4'),
    (66, N'Tarun Arora', 'Boy', N'Vipin Arora', N'Renu Arora', 'Class4'),
    (67, N'Bhavya Reddy', 'Boy', N'Ashok Reddy', N'Mansi Reddy', 'Class4'),
    (68, N'Dhairya Deshmukh', 'Boy', N'Uttam Deshmukh', N'Harpreet Deshmukh', 'Class4'),
    (69, N'Abhay Rawat', 'Boy', N'Yash Rawat', N'Mona Rawat', 'Class4'),
    (70, N'Devansh Anand', 'Boy', N'Nitin Anand', N'Manju Anand', 'Class4'),
    (71, N'Radhika Negi', 'Girl', N'Keshav Negi', N'Chhavi Negi', 'Class4'),
    (72, N'Gauri Khanna', 'Girl', N'Abhishek Khanna', N'Priya Khanna', 'Class4'),
    (73, N'Zainab Mishra', 'Girl', N'Kailash Mishra', N'Zeenat Mishra', 'Class4'),
    (74, N'Palak Singhal', 'Girl', N'Sandeep Singhal', N'Swati Singhal', 'Class4'),
    (75, N'Ananya Malhotra', 'Girl', N'Suresh Malhotra', N'Shweta Malhotra', 'Class4'),
    (76, N'Vaishnavi Garg', 'Girl', N'Pramod Garg', N'Leela Garg', 'Class4'),
    (77, N'Riya Rao', 'Girl', N'Mohit Rao', N'Shilpa Rao', 'Class4'),
    (78, N'Aarohi Rastogi', 'Girl', N'Mithun Rastogi', N'Leela Rastogi', 'Class4'),
    (79, N'Esha Solanki', 'Girl', N'Nilesh Solanki', N'Lalita Solanki', 'Class4'),
    (80, N'Sneha Nair', 'Girl', N'Yash Nair', N'Seema Nair', 'Class4'),
    (81, N'Neil Nair', 'Boy', N'Kailash Nair', N'Hansa Nair', 'Class5'),
    (82, N'Pratyush Fernandes', 'Boy', N'Ajay Fernandes', N'Babita Fernandes', 'Class5'),
    (83, N'Tanmay Reddy', 'Boy', N'Keshav Reddy', N'Rani Reddy', 'Class5'),
    (84, N'Vivek Sethi', 'Boy', N'Ankur Sethi', N'Swati Sethi', 'Class5'),
    (85, N'Shaurya Chopra', 'Boy', N'Subhash Chopra', N'Gunjan Chopra', 'Class5'),
    (86, N'Nirav Thakur', 'Boy', N'Hemant Thakur', N'Shweta Thakur', 'Class5'),
    (87, N'Viraj Rajput', 'Boy', N'Ganesh Rajput', N'Archana Rajput', 'Class5'),
    (88, N'Hriday Das', 'Boy', N'Dinesh Das', N'Damini Das', 'Class5'),
    (89, N'Veer Mishra', 'Boy', N'Lakhan Mishra', N'Lalita Mishra', 'Class5'),
    (90, N'Sarthak Rawat', 'Boy', N'Ankur Rawat', N'Nandini Rawat', 'Class5'),
    (91, N'Myra Rastogi', 'Girl', N'Uttam Rastogi', N'Sudha Rastogi', 'Class5'),
    (92, N'Nitya Kumar', 'Girl', N'Sandeep Kumar', N'Durga Kumar', 'Class5'),
    (93, N'Advika Bhatt', 'Girl', N'Devendra Bhatt', N'Anita Bhatt', 'Class5'),
    (94, N'Rhea Mittal', 'Girl', N'Omkar Mittal', N'Indu Mittal', 'Class5'),
    (95, N'Vanya Qureshi', 'Girl', N'Vivek Qureshi', N'Ekta Qureshi', 'Class5'),
    (96, N'Saanvi Dubey', 'Girl', N'Vishal Dubey', N'Pooja Dubey', 'Class5'),
    (97, N'Vanya Solanki', 'Girl', N'Govind Solanki', N'Tripti Solanki', 'Class5'),
    (98, N'Nitya Bhatt', 'Girl', N'Arun Bhatt', N'Divya Bhatt', 'Class5'),
    (99, N'Kavya Dahiya', 'Girl', N'Suresh Dahiya', N'Preeti Dahiya', 'Class5'),
    (100, N'Aarohi Walia', 'Girl', N'Ganesh Walia', N'Usha Walia', 'Class5');

-- already run? stop, so the same students are not saved twice
IF EXISTS (SELECT 1 FROM dbo.ENQ_Enquiry e INNER JOIN @Students s
             ON e.StudentFirstName COLLATE DATABASE_DEFAULT = UPPER(LEFT(s.StudentName, CHARINDEX(' ', s.StudentName + ' ') - 1)) AND e.ClassCode COLLATE DATABASE_DEFAULT = s.ClassCode
           WHERE e.GroupCode = @GroupCode AND e.BranchCode = @BranchCode AND e.SessionId = @SessionId AND e.Remarks LIKE 'Test data%')
   OR EXISTS (SELECT 1 FROM dbo.Adm_Registration r INNER JOIN @Students s
             ON r.ChildFirstName COLLATE DATABASE_DEFAULT = LEFT(s.StudentName, CHARINDEX(' ', s.StudentName + ' ') - 1) AND r.ClassCode COLLATE DATABASE_DEFAULT = s.ClassCode
           WHERE r.GroupCode = @GroupCode AND r.BranchCode = @BranchCode AND r.SessionId = @SessionId AND r.Remarks LIKE 'Test data%')
BEGIN
    RAISERROR(N'Stopped: these students are already saved in this session (script was run before).', 16, 1);
    RETURN;
END

DECLARE @Result TABLE (SrNo INT, StudentName NVARCHAR(150), ClassCode VARCHAR(20), SavedAs VARCHAR(20), Number VARCHAR(20));

DECLARE @SrNo INT = 0, @Name NVARCHAR(150), @Gender VARCHAR(10), @Father NVARCHAR(100), @Mother NVARCHAR(100), @Class VARCHAR(20),
        @First VARCHAR(50), @Middle VARCHAR(50), @Last VARCHAR(50), @Dob DATE, @No VARCHAR(20), @ClassNo INT, @Source VARCHAR(100);

WHILE 1 = 1
BEGIN
    SELECT TOP (1) @SrNo = SrNo, @Name = LTRIM(RTRIM(StudentName)), @Gender = CASE Gender WHEN 'Girl' THEN 'Female' ELSE 'Male' END,
                   @Father = FatherName, @Mother = MotherName, @Class = ClassCode
    FROM @Students WHERE SrNo > @SrNo ORDER BY SrNo;
    IF @@ROWCOUNT = 0 BREAK;

    -- "Pavan Bhatt" -> first Pavan, last Bhatt; three words -> middle name too
    SET @First  = LEFT(@Name, CHARINDEX(' ', @Name + ' ') - 1);
    SET @Last   = CASE WHEN CHARINDEX(' ', @Name) > 0 THEN RIGHT(@Name, CHARINDEX(' ', REVERSE(@Name)) - 1) ELSE '' END;
    SET @Middle = LTRIM(RTRIM(SUBSTRING(@Name, LEN(@First) + 2, LEN(@Name) - LEN(@First) - LEN(@Last) - 1)));

    -- Class1 -> 2020, Class5 -> 2016; month / day spread by Sr No
    SET @ClassNo = TRY_CAST(REPLACE(@Class, 'Class', '') AS INT);
    SET @Dob = DATEFROMPARTS(2021 - ISNULL(@ClassNo, 1), 1 + (@SrNo % 12), 1 + ((@SrNo * 7) % 28));
    SET @Source = CHOOSE(1 + (@SrNo % 7), 'Website', 'Google', 'Facebook', 'Instagram', 'WhatsApp', 'Referral', 'Walking');
    SET @No = NULL;

    IF @SrNo % 2 = 1
    BEGIN
        EXEC dbo.ENQ_UspSubmitEnquiry
             @EnqId = 0, @groupCode = @GroupCode, @branchCode = @BranchCode, @SessionId = @SessionId, @EnquiryDate = @Today,
             @ChildFirstName = @First, @ChildMiddleName = @Middle, @ChildLastName = @Last, @ClassCode = @Class, @DOB = @Dob,
             @Gender = @Gender, @Email = '', @MobileNo = '', @AlternateContactNo = '', @FatherFirstName = @Father,
             @MotherFirstName = @Mother, @Address = '', @SourceOfEnquiry = @Source, @Remarks = 'Test data (Excel)',
             @createdBy = @CreatedBy, @IsOnline = 0, @Area = '', @EnquiryType = '', @LastSchool = '', @EnquiryNo = @No OUTPUT;
        INSERT INTO @Result VALUES (@SrNo, @Name, @Class, 'Enquiry', @No);
    END
    ELSE
    BEGIN
        EXEC dbo.ADM_UspRegistration
             @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionId = @SessionId,
             @FirstName = @First, @MiddleName = @Middle, @LastName = @Last, @Gender = @Gender, @DateOfBirth = @Dob,
             @ClassCode = @Class, @StreamCode = '', @MotherTitle = 'Mrs', @MotherName = @Mother, @MotherContactNo = '', @MotherEmailId = '',
             @FatherTitle = 'Mr', @FatherName = @Father, @FatherContactNo = '', @FatherEmailId = '', @SMSMobileNo = '',
             @AddressToWhome = '', @AddressLine1 = '', @AddressLine2 = '', @Pincode = '', @ContactNo = '',
             @EWS = 0, @Sibling = 0, @RegistrationFee = 500, @EnquiryId = 0, @CreatedBy = @CreatedBy, @PaymentMode = 'Cash',
             @StudentCategory = 3, @Remarks = 'Test data', @CBSERollNo = '', @RegistrationNo = @No OUTPUT;
        INSERT INTO @Result VALUES (@SrNo, @Name, @Class, 'Registration', @No);
    END
END

-- summary + any student that was not saved (empty / 0 number)
SELECT SavedAs, ClassCode, COUNT(*) AS Students, SUM(CASE WHEN ISNULL(Number, '') IN ('', '0') THEN 1 ELSE 0 END) AS NotSaved
FROM @Result GROUP BY SavedAs, ClassCode ORDER BY SavedAs, ClassCode;
SELECT SrNo, StudentName, ClassCode, SavedAs, Number FROM @Result WHERE ISNULL(Number, '') IN ('', '0');