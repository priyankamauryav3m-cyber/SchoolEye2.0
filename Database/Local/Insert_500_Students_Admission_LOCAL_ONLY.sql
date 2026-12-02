/* ============================================================================
   LOCAL TEST DATA - 500 ADMISSIONS from Students_Class1to5.xlsx (Class1 to Class5, 100 each)
   Same as Admit Student -> New (popup) -> Submit:
     1. ADM_UspStudentDirectAdmission   (StudentMaster, parent, address, journey, login, fee invoices)
     2. UspGenerateStudentPassword + UspUpdateStudentPassword (MD5 + Base64, same as RegistrationService)
   Session 2026-2027 (1043), GroupCode 01 / BranchCode 01, New Student (PreviousBranchCode 01), Society 0.
   Values for every student:
     Admission date  April 2026 (1 to 30 April, spread by Sr No)
     Section         the class's valid sections in turn (A, B, C ...)
     SMS mobile      9129346284 (also the address contact no.)
     Address         Line 1 Gurugram, Line 2 Noida, address to Father
     Aadhaar         random 12 digits (student, father, mother), first digit 2-9, all different
     Father email    nileshchauhan.v3m@gmail.com
     Mother email    priyankamaurya.v3m@gmail.com
     Gender          Boy -> Male, Girl -> Female; DOB from the class (Class1 = 2020 ... Class5 = 2016)
     Nationality India (2), Religion Hindu (3), Social category General (1), title Mr / Mrs
   NEVER run on the live database.
   ============================================================================ */
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET ANSI_WARNINGS ON;
SET ANSI_PADDING ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
GO

SET NOCOUNT ON;

IF DB_NAME() <> N'SchoolEyeV2' OR @@SERVERNAME NOT LIKE N'%SQLEXPRESS01%'
BEGIN
    RAISERROR(N'Stopped: this script is only for the local SchoolEyeV2 (SQLEXPRESS01).', 16, 1);
    RETURN;
END

DECLARE @GroupCode VARCHAR(10) = '01', @BranchCode VARCHAR(10) = '01', @SessionId BIGINT = 1043, @CreatedBy VARCHAR(20) = 'V3M',
        @SmsNo VARCHAR(10) = '9129346284', @FatherEmail VARCHAR(100) = 'nileshchauhan.v3m@gmail.com',
        @MotherEmail VARCHAR(100) = 'priyankamaurya.v3m@gmail.com', @NoConcession dbo.tblConcessionDetails;

DECLARE @Students TABLE (SrNo INT PRIMARY KEY, StudentName NVARCHAR(150), Gender VARCHAR(10), FatherName NVARCHAR(100), MotherName NVARCHAR(100), ClassCode VARCHAR(20));
INSERT INTO @Students (SrNo, StudentName, Gender, FatherName, MotherName, ClassCode) VALUES
    (1, N'Ansh Goyal', 'Boy', N'Jagdish Goyal', N'Komal Goyal', 'Class1'),
    (2, N'Rajat Nair', 'Boy', N'Ishwar Nair', N'Leela Nair', 'Class1'),
    (3, N'Shlok Rastogi', 'Boy', N'Brijesh Rastogi', N'Jaya Rastogi', 'Class1'),
    (4, N'Hitesh Ghosh', 'Boy', N'Varun Ghosh', N'Leela Ghosh', 'Class1'),
    (5, N'Bhavya Joshi', 'Boy', N'Vinod Joshi', N'Lovely Joshi', 'Class1'),
    (6, N'Ayaan Rawat', 'Boy', N'Kuldeep Rawat', N'Dipti Rawat', 'Class1'),
    (7, N'Rudra Dahiya', 'Boy', N'Yogesh Dahiya', N'Khushboo Dahiya', 'Class1'),
    (8, N'Arnav Saxena', 'Boy', N'Imran Saxena', N'Aarti Saxena', 'Class1'),
    (9, N'Mihir Mukherjee', 'Boy', N'Naresh Mukherjee', N'Damini Mukherjee', 'Class1'),
    (10, N'Nikhil Bansal', 'Boy', N'Arun Bansal', N'Roshni Bansal', 'Class1'),
    (11, N'Lakshya Kapoor', 'Boy', N'Yash Kapoor', N'Hansa Kapoor', 'Class1'),
    (12, N'Ishaan Rajput', 'Boy', N'Ankur Rajput', N'Vandana Rajput', 'Class1'),
    (13, N'Jayesh Agarwal', 'Boy', N'Atul Agarwal', N'Sapna Agarwal', 'Class1'),
    (14, N'Pratyush Kulkarni', 'Boy', N'Varun Kulkarni', N'Dipti Kulkarni', 'Class1'),
    (15, N'Parth Yadav', 'Boy', N'Shailesh Yadav', N'Lata Yadav', 'Class1'),
    (16, N'Ansh Bajaj', 'Boy', N'Rajiv Bajaj', N'Nidhi Bajaj', 'Class1'),
    (17, N'Yash Iyer', 'Boy', N'Rohit Iyer', N'Khushboo Iyer', 'Class1'),
    (18, N'Naman Bajaj', 'Boy', N'Ishwar Bajaj', N'Aarti Bajaj', 'Class1'),
    (19, N'Waman Patil', 'Boy', N'Piyush Patil', N'Chitra Patil', 'Class1'),
    (20, N'Anirudh Joshi', 'Boy', N'Om Joshi', N'Kamini Joshi', 'Class1'),
    (21, N'Arnav Arora', 'Boy', N'Suresh Arora', N'Farah Arora', 'Class1'),
    (22, N'Hardik Bhatt', 'Boy', N'Lakhan Bhatt', N'Neha Bhatt', 'Class1'),
    (23, N'Kabir Agarwal', 'Boy', N'Hitesh Agarwal', N'Veena Agarwal', 'Class1'),
    (24, N'Yash Bhatt', 'Boy', N'Lalit Bhatt', N'Geeta Bhatt', 'Class1'),
    (25, N'Rohan Pandey', 'Boy', N'Naresh Pandey', N'Shalini Pandey', 'Class1'),
    (26, N'Anay Tiwari', 'Boy', N'Rohit Tiwari', N'Alka Tiwari', 'Class1'),
    (27, N'Aarav Tyagi', 'Boy', N'Umesh Tyagi', N'Gunjan Tyagi', 'Class1'),
    (28, N'Nakul Mishra', 'Boy', N'Kamal Mishra', N'Kamini Mishra', 'Class1'),
    (29, N'Yatharth Yadav', 'Boy', N'Sanjay Yadav', N'Radha Yadav', 'Class1'),
    (30, N'Atharv Das', 'Boy', N'Wasim Das', N'Aarti Das', 'Class1'),
    (31, N'Kabir Bhatia', 'Boy', N'Rajiv Bhatia', N'Bharti Bhatia', 'Class1'),
    (32, N'Dev Saxena', 'Boy', N'Lalit Saxena', N'Divya Saxena', 'Class1'),
    (33, N'Vivaan Rajput', 'Boy', N'Girish Rajput', N'Ishita Rajput', 'Class1'),
    (34, N'Pranav Thakur', 'Boy', N'Sameer Thakur', N'Garima Thakur', 'Class1'),
    (35, N'Vedant Garg', 'Boy', N'Satish Garg', N'Radha Garg', 'Class1'),
    (36, N'Gautam Tyagi', 'Boy', N'Pradeep Tyagi', N'Kamini Tyagi', 'Class1'),
    (37, N'Aniket Pillai', 'Boy', N'Bharat Pillai', N'Mona Pillai', 'Class1'),
    (38, N'Vivaan Shah', 'Boy', N'Devendra Shah', N'Lalita Shah', 'Class1'),
    (39, N'Anay Thakur', 'Boy', N'Uttam Thakur', N'Sudha Thakur', 'Class1'),
    (40, N'Dev Rao', 'Boy', N'Satish Rao', N'Shilpa Rao', 'Class1'),
    (41, N'Darsh Kulkarni', 'Boy', N'Mahesh Kulkarni', N'Chanda Kulkarni', 'Class1'),
    (42, N'Utkarsh Srivastava', 'Boy', N'Tapan Srivastava', N'Rekha Srivastava', 'Class1'),
    (43, N'Ayaan Mukherjee', 'Boy', N'Satish Mukherjee', N'Sheetal Mukherjee', 'Class1'),
    (44, N'Nakul Malik', 'Boy', N'Rahul Malik', N'Bindu Malik', 'Class1'),
    (45, N'Yatharth Bajaj', 'Boy', N'Naresh Bajaj', N'Parul Bajaj', 'Class1'),
    (46, N'Yashvardhan Arora', 'Boy', N'Dilip Arora', N'Kavita Arora', 'Class1'),
    (47, N'Rishabh Bhatia', 'Boy', N'Vinod Bhatia', N'Alka Bhatia', 'Class1'),
    (48, N'Nirav Garg', 'Boy', N'Deepak Garg', N'Mamta Garg', 'Class1'),
    (49, N'Girish Qureshi', 'Boy', N'Hitesh Qureshi', N'Nisha Qureshi', 'Class1'),
    (50, N'Hemant Shah', 'Boy', N'Kuldeep Shah', N'Khushboo Shah', 'Class1'),
    (51, N'Sneha Khan', 'Girl', N'Vikram Khan', N'Varsha Khan', 'Class1'),
    (52, N'Himani Garg', 'Girl', N'Omkar Garg', N'Roshni Garg', 'Class1'),
    (53, N'Sneha Reddy', 'Girl', N'Karan Reddy', N'Juhi Reddy', 'Class1'),
    (54, N'Siya Jain', 'Girl', N'Arun Jain', N'Mona Jain', 'Class1'),
    (55, N'Disha Sethi', 'Girl', N'Nilesh Sethi', N'Priya Sethi', 'Class1'),
    (56, N'Palak Das', 'Girl', N'Brijesh Das', N'Anita Das', 'Class1'),
    (57, N'Ridhi Mehra', 'Girl', N'Ganesh Mehra', N'Anita Mehra', 'Class1'),
    (58, N'Zainab Chaudhary', 'Girl', N'Ganesh Chaudhary', N'Heena Chaudhary', 'Class1'),
    (59, N'Ojasvi Rajput', 'Girl', N'Yogesh Rajput', N'Rachna Rajput', 'Class1'),
    (60, N'Harini Sinha', 'Girl', N'Lakhan Sinha', N'Meena Sinha', 'Class1'),
    (61, N'Ujjwala Pandey', 'Girl', N'Yash Pandey', N'Jyoti Pandey', 'Class1'),
    (62, N'Ishita Thakur', 'Girl', N'Ganesh Thakur', N'Zeenat Thakur', 'Class1'),
    (63, N'Ojasvi Bhatt', 'Girl', N'Ajay Bhatt', N'Sapna Bhatt', 'Class1'),
    (64, N'Arya Kumar', 'Girl', N'Pramod Kumar', N'Payal Kumar', 'Class1'),
    (65, N'Mansi Kulkarni', 'Girl', N'Neeraj Kulkarni', N'Nidhi Kulkarni', 'Class1'),
    (66, N'Naina Chaudhary', 'Girl', N'Nitin Chaudhary', N'Kamini Chaudhary', 'Class1'),
    (67, N'Chitra Bhatt', 'Girl', N'Sameer Bhatt', N'Vandana Bhatt', 'Class1'),
    (68, N'Nisha Singh', 'Girl', N'Lokesh Singh', N'Chhavi Singh', 'Class1'),
    (69, N'Amaira Garg', 'Girl', N'Dinesh Garg', N'Tripti Garg', 'Class1'),
    (70, N'Anika Rawat', 'Girl', N'Subhash Rawat', N'Komal Rawat', 'Class1'),
    (71, N'Charvi Sinha', 'Girl', N'Manoj Sinha', N'Yamini Sinha', 'Class1'),
    (72, N'Aarohi Khan', 'Girl', N'Rahul Khan', N'Vandana Khan', 'Class1'),
    (73, N'Kriti Chopra', 'Girl', N'Dilip Chopra', N'Tripti Chopra', 'Class1'),
    (74, N'Inaya Khanna', 'Girl', N'Naveen Khanna', N'Shilpa Khanna', 'Class1'),
    (75, N'Avni Chaudhary', 'Girl', N'Shailesh Chaudhary', N'Trishla Chaudhary', 'Class1'),
    (76, N'Zara Sharma', 'Girl', N'Kuldeep Sharma', N'Heena Sharma', 'Class1'),
    (77, N'Radhika Agarwal', 'Girl', N'Neeraj Agarwal', N'Geeta Agarwal', 'Class1'),
    (78, N'Sara Rawat', 'Girl', N'Yash Rawat', N'Payal Rawat', 'Class1'),
    (79, N'Dhriti Solanki', 'Girl', N'Prakash Solanki', N'Gunjan Solanki', 'Class1'),
    (80, N'Vaidehi Pillai', 'Girl', N'Pradeep Pillai', N'Swati Pillai', 'Class1'),
    (81, N'Rhea Rajput', 'Girl', N'Sandeep Rajput', N'Radha Rajput', 'Class1'),
    (82, N'Drishti Tyagi', 'Girl', N'Praveen Tyagi', N'Vandana Tyagi', 'Class1'),
    (83, N'Damini Srivastava', 'Girl', N'Ajay Srivastava', N'Nidhi Srivastava', 'Class1'),
    (84, N'Gunjan Dahiya', 'Girl', N'Bharat Dahiya', N'Mansi Dahiya', 'Class1'),
    (85, N'Yamini Sinha', 'Girl', N'Vinod Sinha', N'Vimla Sinha', 'Class1'),
    (86, N'Anika Chauhan', 'Girl', N'Praveen Chauhan', N'Rachna Chauhan', 'Class1'),
    (87, N'Khushi Rajput', 'Girl', N'Abhishek Rajput', N'Aarti Rajput', 'Class1'),
    (88, N'Samaira Qureshi', 'Girl', N'Abhishek Qureshi', N'Jasleen Qureshi', 'Class1'),
    (89, N'Radhika Patel', 'Girl', N'Karan Patel', N'Rachna Patel', 'Class1'),
    (90, N'Inaya Solanki', 'Girl', N'Brijesh Solanki', N'Sheetal Solanki', 'Class1'),
    (91, N'Pooja Pandey', 'Girl', N'Hitesh Pandey', N'Vandana Pandey', 'Class1'),
    (92, N'Siya Reddy', 'Girl', N'Lalit Reddy', N'Gauri Reddy', 'Class1'),
    (93, N'Vaidehi Yadav', 'Girl', N'Shailesh Yadav', N'Bindu Yadav', 'Class1'),
    (94, N'Palak Nair', 'Girl', N'Dilip Nair', N'Heena Nair', 'Class1'),
    (95, N'Vanya Khan', 'Girl', N'Anand Khan', N'Komal Khan', 'Class1'),
    (96, N'Nisha Bhatia', 'Girl', N'Suresh Bhatia', N'Juhi Bhatia', 'Class1'),
    (97, N'Palak Naidu', 'Girl', N'Mayur Naidu', N'Bharti Naidu', 'Class1'),
    (98, N'Aadhya Deshmukh', 'Girl', N'Bharat Deshmukh', N'Vandana Deshmukh', 'Class1'),
    (99, N'Inaya Gaikwad', 'Girl', N'Hemant Gaikwad', N'Urmila Gaikwad', 'Class1'),
    (100, N'Zainab Goyal', 'Girl', N'Neeraj Goyal', N'Sheetal Goyal', 'Class1'),
    (101, N'Shaurya Khan', 'Boy', N'Kuldeep Khan', N'Bhavna Khan', 'Class2'),
    (102, N'Aakash Gaikwad', 'Boy', N'Sanjay Gaikwad', N'Archana Gaikwad', 'Class2'),
    (103, N'Vihaan Malik', 'Boy', N'Ajay Malik', N'Priya Malik', 'Class2'),
    (104, N'Nakul Ghosh', 'Boy', N'Pradeep Ghosh', N'Lata Ghosh', 'Class2'),
    (105, N'Pavan Singhal', 'Boy', N'Hitesh Singhal', N'Alka Singhal', 'Class2'),
    (106, N'Kian Ansari', 'Boy', N'Lokesh Ansari', N'Alka Ansari', 'Class2'),
    (107, N'Reyan Chaudhary', 'Boy', N'Om Chaudhary', N'Chhavi Chaudhary', 'Class2'),
    (108, N'Naman Fernandes', 'Boy', N'Umesh Fernandes', N'Kamini Fernandes', 'Class2'),
    (109, N'Zayan Mishra', 'Boy', N'Naveen Mishra', N'Shilpa Mishra', 'Class2'),
    (110, N'Abhay Dubey', 'Boy', N'Kamal Dubey', N'Hema Dubey', 'Class2'),
    (111, N'Anirudh Deshmukh', 'Boy', N'Bharat Deshmukh', N'Veena Deshmukh', 'Class2'),
    (112, N'Hitesh Saxena', 'Boy', N'Lalit Saxena', N'Savita Saxena', 'Class2'),
    (113, N'Varun Fernandes', 'Boy', N'Deepak Fernandes', N'Zeenat Fernandes', 'Class2'),
    (114, N'Madhav Menon', 'Boy', N'Farhan Menon', N'Ekta Menon', 'Class2'),
    (115, N'Yuvraj Menon', 'Boy', N'Lokesh Menon', N'Zeenat Menon', 'Class2'),
    (116, N'Nirav Bajaj', 'Boy', N'Naresh Bajaj', N'Gauri Bajaj', 'Class2'),
    (117, N'Krish Tiwari', 'Boy', N'Uttam Tiwari', N'Khushboo Tiwari', 'Class2'),
    (118, N'Jai Mehta', 'Boy', N'Vishal Mehta', N'Urmila Mehta', 'Class2'),
    (119, N'Daksh Anand', 'Boy', N'Anil Anand', N'Mansi Anand', 'Class2'),
    (120, N'Reyansh Arora', 'Boy', N'Satish Arora', N'Roshni Arora', 'Class2'),
    (121, N'Dhairya Pillai', 'Boy', N'Ishwar Pillai', N'Madhu Pillai', 'Class2'),
    (122, N'Varun Naidu', 'Boy', N'Ravi Naidu', N'Rachna Naidu', 'Class2'),
    (123, N'Anirudh Bhatia', 'Boy', N'Zakir Bhatia', N'Varsha Bhatia', 'Class2'),
    (124, N'Varun Malhotra', 'Boy', N'Tushar Malhotra', N'Dipti Malhotra', 'Class2'),
    (125, N'Uday Anand', 'Boy', N'Shailesh Anand', N'Heena Anand', 'Class2'),
    (126, N'Ansh Mittal', 'Boy', N'Tapan Mittal', N'Rekha Mittal', 'Class2'),
    (127, N'Krish Rao', 'Boy', N'Ravi Rao', N'Damini Rao', 'Class2'),
    (128, N'Siddharth Das', 'Boy', N'Irfan Das', N'Sapna Das', 'Class2'),
    (129, N'Nakul Singh', 'Boy', N'Kuldeep Singh', N'Chanda Singh', 'Class2'),
    (130, N'Chirag Goyal', 'Boy', N'Atul Goyal', N'Anita Goyal', 'Class2'),
    (131, N'Hemant Chauhan', 'Boy', N'Tejpal Chauhan', N'Neha Chauhan', 'Class2'),
    (132, N'Kunal Khanna', 'Boy', N'Gaurav Khanna', N'Hema Khanna', 'Class2'),
    (133, N'Vihaan Sharma', 'Boy', N'Ganesh Sharma', N'Sunita Sharma', 'Class2'),
    (134, N'Sarthak Saxena', 'Boy', N'Piyush Saxena', N'Vineeta Saxena', 'Class2'),
    (135, N'Chirag Deshmukh', 'Boy', N'Tarun Deshmukh', N'Falguni Deshmukh', 'Class2'),
    (136, N'Inder Bhatia', 'Boy', N'Mahesh Bhatia', N'Pooja Bhatia', 'Class2'),
    (137, N'Yuvraj Singhal', 'Boy', N'Neeraj Singhal', N'Payal Singhal', 'Class2'),
    (138, N'Raghav Siddiqui', 'Boy', N'Uttam Siddiqui', N'Gunjan Siddiqui', 'Class2'),
    (139, N'Pavan Kulkarni', 'Boy', N'Rupesh Kulkarni', N'Roshni Kulkarni', 'Class2'),
    (140, N'Ansh Solanki', 'Boy', N'Ravi Solanki', N'Tripti Solanki', 'Class2'),
    (141, N'Arnav Mishra', 'Boy', N'Govind Mishra', N'Bhavna Mishra', 'Class2'),
    (142, N'Hitesh Mukherjee', 'Boy', N'Sameer Mukherjee', N'Rekha Mukherjee', 'Class2'),
    (143, N'Jai Jha', 'Boy', N'Ankur Jha', N'Ritu Jha', 'Class2'),
    (144, N'Rishabh Agarwal', 'Boy', N'Ramesh Agarwal', N'Rani Agarwal', 'Class2'),
    (145, N'Hitesh Bajaj', 'Boy', N'Ashok Bajaj', N'Renu Bajaj', 'Class2'),
    (146, N'Lakshya Patil', 'Boy', N'Arvind Patil', N'Radha Patil', 'Class2'),
    (147, N'Abhay Bisht', 'Boy', N'Rajiv Bisht', N'Tina Bisht', 'Class2'),
    (148, N'Viraj Siddiqui', 'Boy', N'Jai Siddiqui', N'Deepa Siddiqui', 'Class2'),
    (149, N'Farhan Qureshi', 'Boy', N'Chandan Qureshi', N'Parul Qureshi', 'Class2'),
    (150, N'Parth Goyal', 'Boy', N'Hemant Goyal', N'Anupama Goyal', 'Class2'),
    (151, N'Lavanya Siddiqui', 'Girl', N'Jatin Siddiqui', N'Savita Siddiqui', 'Class2'),
    (152, N'Divya Iyer', 'Girl', N'Jatin Iyer', N'Shobha Iyer', 'Class2'),
    (153, N'Lavanya Sethi', 'Girl', N'Imran Sethi', N'Lovely Sethi', 'Class2'),
    (154, N'Meera Agarwal', 'Girl', N'Neeraj Agarwal', N'Anjali Agarwal', 'Class2'),
    (155, N'Diya Jain', 'Girl', N'Yogesh Jain', N'Kiran Jain', 'Class2'),
    (156, N'Yashika Sethi', 'Girl', N'Suresh Sethi', N'Mamta Sethi', 'Class2'),
    (157, N'Diya Siddiqui', 'Girl', N'Ajay Siddiqui', N'Vimla Siddiqui', 'Class2'),
    (158, N'Zainab Khan', 'Girl', N'Vijay Khan', N'Shalini Khan', 'Class2'),
    (159, N'Ahana Verma', 'Girl', N'Bharat Verma', N'Garima Verma', 'Class2'),
    (160, N'Charvi Mishra', 'Girl', N'Jitendra Mishra', N'Seema Mishra', 'Class2'),
    (161, N'Naina Bisht', 'Girl', N'Subhash Bisht', N'Rekha Bisht', 'Class2'),
    (162, N'Ojasvi Patil', 'Girl', N'Om Patil', N'Harpreet Patil', 'Class2'),
    (163, N'Bani Iyer', 'Girl', N'Satish Iyer', N'Uma Iyer', 'Class2'),
    (164, N'Riya Yadav', 'Girl', N'Rajiv Yadav', N'Gunjan Yadav', 'Class2'),
    (165, N'Isha Roy', 'Girl', N'Alok Roy', N'Ojaswi Roy', 'Class2'),
    (166, N'Zoya Ghosh', 'Girl', N'Satish Ghosh', N'Ritu Ghosh', 'Class2'),
    (167, N'Gauri Chopra', 'Girl', N'Satish Chopra', N'Lovely Chopra', 'Class2'),
    (168, N'Ojasvi Shah', 'Girl', N'Mukesh Shah', N'Tripti Shah', 'Class2'),
    (169, N'Vaishnavi Goyal', 'Girl', N'Wasim Goyal', N'Sheetal Goyal', 'Class2'),
    (170, N'Aarna Dubey', 'Girl', N'Sunil Dubey', N'Sheetal Dubey', 'Class2'),
    (171, N'Kashvi Dubey', 'Girl', N'Vishal Dubey', N'Swati Dubey', 'Class2'),
    (172, N'Vaishnavi Khan', 'Girl', N'Pankaj Khan', N'Sudha Khan', 'Class2'),
    (173, N'Drishti Mishra', 'Girl', N'Keshav Mishra', N'Mona Mishra', 'Class2'),
    (174, N'Rhea Shah', 'Girl', N'Mithun Shah', N'Pallavi Shah', 'Class2'),
    (175, N'Larisa Siddiqui', 'Girl', N'Harsh Siddiqui', N'Aarti Siddiqui', 'Class2'),
    (176, N'Himani Shinde', 'Girl', N'Kailash Shinde', N'Vandana Shinde', 'Class2'),
    (177, N'Chhavi Goyal', 'Girl', N'Amit Goyal', N'Lalita Goyal', 'Class2'),
    (178, N'Hansika Jain', 'Girl', N'Jatin Jain', N'Mansi Jain', 'Class2'),
    (179, N'Anushka Fernandes', 'Girl', N'Kailash Fernandes', N'Jasleen Fernandes', 'Class2'),
    (180, N'Avni Rajput', 'Girl', N'Pramod Rajput', N'Jyoti Rajput', 'Class2'),
    (181, N'Damini Sethi', 'Girl', N'Mayur Sethi', N'Monika Sethi', 'Class2'),
    (182, N'Lavanya Goyal', 'Girl', N'Kamal Goyal', N'Babita Goyal', 'Class2'),
    (183, N'Jaya Reddy', 'Girl', N'Devendra Reddy', N'Veena Reddy', 'Class2'),
    (184, N'Anjali Kapoor', 'Girl', N'Ishwar Kapoor', N'Lovely Kapoor', 'Class2'),
    (185, N'Pooja Tiwari', 'Girl', N'Bhupesh Tiwari', N'Bhavna Tiwari', 'Class2'),
    (186, N'Tara Gupta', 'Girl', N'Piyush Gupta', N'Charu Gupta', 'Class2'),
    (187, N'Neha Bhatia', 'Girl', N'Vikram Bhatia', N'Anita Bhatia', 'Class2'),
    (188, N'Ishani Shah', 'Girl', N'Dhiraj Shah', N'Geeta Shah', 'Class2'),
    (189, N'Khushi Shah', 'Girl', N'Ramesh Shah', N'Trishla Shah', 'Class2'),
    (190, N'Aarohi Tyagi', 'Girl', N'Imran Tyagi', N'Kiran Tyagi', 'Class2'),
    (191, N'Kriti Menon', 'Girl', N'Shailesh Menon', N'Garima Menon', 'Class2'),
    (192, N'Mannat Fernandes', 'Girl', N'Irfan Fernandes', N'Lovely Fernandes', 'Class2'),
    (193, N'Shreya Sethi', 'Girl', N'Vishal Sethi', N'Shilpa Sethi', 'Class2'),
    (194, N'Zara Kulkarni', 'Girl', N'Subhash Kulkarni', N'Heena Kulkarni', 'Class2'),
    (195, N'Urvi Bhatt', 'Girl', N'Pankaj Bhatt', N'Bharti Bhatt', 'Class2'),
    (196, N'Kashvi Tiwari', 'Girl', N'Girish Tiwari', N'Shalini Tiwari', 'Class2'),
    (197, N'Urvi Mukherjee', 'Girl', N'Anil Mukherjee', N'Mamta Mukherjee', 'Class2'),
    (198, N'Gitika Gaikwad', 'Girl', N'Lakhan Gaikwad', N'Namrata Gaikwad', 'Class2'),
    (199, N'Zainab Malhotra', 'Girl', N'Abhishek Malhotra', N'Indu Malhotra', 'Class2'),
    (200, N'Eesha Patil', 'Girl', N'Wasim Patil', N'Nandini Patil', 'Class2'),
    (201, N'Kian Verma', 'Boy', N'Tushar Verma', N'Radha Verma', 'Class3'),
    (202, N'Manav Agarwal', 'Boy', N'Jatin Agarwal', N'Leela Agarwal', 'Class3'),
    (203, N'Atharv Joshi', 'Boy', N'Rajesh Joshi', N'Mansi Joshi', 'Class3'),
    (204, N'Reyansh Garg', 'Boy', N'Sanjay Garg', N'Savita Garg', 'Class3'),
    (205, N'Lakshya Deshmukh', 'Boy', N'Vipin Deshmukh', N'Monika Deshmukh', 'Class3'),
    (206, N'Nirav Solanki', 'Boy', N'Bharat Solanki', N'Varsha Solanki', 'Class3'),
    (207, N'Yashvardhan Qureshi', 'Boy', N'Ankur Qureshi', N'Veena Qureshi', 'Class3'),
    (208, N'Neil Bhatt', 'Boy', N'Vivek Bhatt', N'Jyoti Bhatt', 'Class3'),
    (209, N'Anay Nair', 'Boy', N'Yash Nair', N'Vineeta Nair', 'Class3'),
    (210, N'Farhan Rajput', 'Boy', N'Rupesh Rajput', N'Kavita Rajput', 'Class3'),
    (211, N'Zayan Srivastava', 'Boy', N'Karan Srivastava', N'Aarti Srivastava', 'Class3'),
    (212, N'Smit Qureshi', 'Boy', N'Amit Qureshi', N'Dipti Qureshi', 'Class3'),
    (213, N'Rudra Roy', 'Boy', N'Yogesh Roy', N'Priya Roy', 'Class3'),
    (214, N'Yashvardhan Sharma', 'Boy', N'Sachin Sharma', N'Seema Sharma', 'Class3'),
    (215, N'Parth Mukherjee', 'Boy', N'Anil Mukherjee', N'Sheetal Mukherjee', 'Class3'),
    (216, N'Neil Shinde', 'Boy', N'Tapan Shinde', N'Babita Shinde', 'Class3'),
    (217, N'Lavish Agarwal', 'Boy', N'Sameer Agarwal', N'Zeenat Agarwal', 'Class3'),
    (218, N'Umang Chaudhary', 'Boy', N'Ramesh Chaudhary', N'Chanda Chaudhary', 'Class3'),
    (219, N'Zayan Shah', 'Boy', N'Farhan Shah', N'Deepa Shah', 'Class3'),
    (220, N'Anay Iyer', 'Boy', N'Naveen Iyer', N'Renu Iyer', 'Class3'),
    (221, N'Aniket Patel', 'Boy', N'Lokesh Patel', N'Gauri Patel', 'Class3'),
    (222, N'Nikhil Agarwal', 'Boy', N'Govind Agarwal', N'Leela Agarwal', 'Class3'),
    (223, N'Yatharth Mittal', 'Boy', N'Deepak Mittal', N'Jyoti Mittal', 'Class3'),
    (224, N'Ansh Tiwari', 'Boy', N'Uttam Tiwari', N'Pooja Tiwari', 'Class3'),
    (225, N'Kartik Das', 'Boy', N'Tapan Das', N'Madhu Das', 'Class3'),
    (226, N'Farhan Saxena', 'Boy', N'Kuldeep Saxena', N'Varsha Saxena', 'Class3'),
    (227, N'Inder Menon', 'Boy', N'Alok Menon', N'Aarti Menon', 'Class3'),
    (228, N'Chirag Rao', 'Boy', N'Abhishek Rao', N'Zoya Rao', 'Class3'),
    (229, N'Yuvraj Nair', 'Boy', N'Jagdish Nair', N'Kamini Nair', 'Class3'),
    (230, N'Nikhil Roy', 'Boy', N'Govind Roy', N'Indu Roy', 'Class3'),
    (231, N'Lakshya Bajaj', 'Boy', N'Kuldeep Bajaj', N'Komal Bajaj', 'Class3'),
    (232, N'Mayank Chauhan', 'Boy', N'Harsh Chauhan', N'Lalita Chauhan', 'Class3'),
    (233, N'Yash Fernandes', 'Boy', N'Bharat Fernandes', N'Komal Fernandes', 'Class3'),
    (234, N'Reyansh Rajput', 'Boy', N'Suresh Rajput', N'Indu Rajput', 'Class3'),
    (235, N'Bhavya Khanna', 'Boy', N'Jagdish Khanna', N'Yamini Khanna', 'Class3'),
    (236, N'Naman Banerjee', 'Boy', N'Vishal Banerjee', N'Dipti Banerjee', 'Class3'),
    (237, N'Neil Ghosh', 'Boy', N'Sandeep Ghosh', N'Ritu Ghosh', 'Class3'),
    (238, N'Anay Malik', 'Boy', N'Rohit Malik', N'Roshni Malik', 'Class3'),
    (239, N'Inder Das', 'Boy', N'Hitesh Das', N'Garima Das', 'Class3'),
    (240, N'Hitesh Bansal', 'Boy', N'Zakir Bansal', N'Tina Bansal', 'Class3'),
    (241, N'Nikhil Mukherjee', 'Boy', N'Ajay Mukherjee', N'Monika Mukherjee', 'Class3'),
    (242, N'Hardik Sethi', 'Boy', N'Devendra Sethi', N'Tina Sethi', 'Class3'),
    (243, N'Shlok Walia', 'Boy', N'Vipin Walia', N'Gunjan Walia', 'Class3'),
    (244, N'Devansh Nair', 'Boy', N'Sunil Nair', N'Priya Nair', 'Class3'),
    (245, N'Kunal Gaikwad', 'Boy', N'Shailesh Gaikwad', N'Rekha Gaikwad', 'Class3'),
    (246, N'Pratyush Tyagi', 'Boy', N'Mukesh Tyagi', N'Bhavna Tyagi', 'Class3'),
    (247, N'Krish Singh', 'Boy', N'Vinod Singh', N'Babita Singh', 'Class3'),
    (248, N'Kartik Gaikwad', 'Boy', N'Bharat Gaikwad', N'Geeta Gaikwad', 'Class3'),
    (249, N'Parth Gupta', 'Boy', N'Alok Gupta', N'Anita Gupta', 'Class3'),
    (250, N'Zayan Siddiqui', 'Boy', N'Kuldeep Siddiqui', N'Falguni Siddiqui', 'Class3'),
    (251, N'Garima Bisht', 'Girl', N'Mukesh Bisht', N'Neha Bisht', 'Class3'),
    (252, N'Kiara Fernandes', 'Girl', N'Abhishek Fernandes', N'Ishita Fernandes', 'Class3'),
    (253, N'Ananya Sharma', 'Girl', N'Manoj Sharma', N'Hema Sharma', 'Class3'),
    (254, N'Yashika Anand', 'Girl', N'Piyush Anand', N'Komal Anand', 'Class3'),
    (255, N'Pooja Ansari', 'Girl', N'Anand Ansari', N'Pooja Ansari', 'Class3'),
    (256, N'Saanvi Mishra', 'Girl', N'Atul Mishra', N'Sunita Mishra', 'Class3'),
    (257, N'Anaya Kumar', 'Girl', N'Lalit Kumar', N'Lovely Kumar', 'Class3'),
    (258, N'Avya Agarwal', 'Girl', N'Jitendra Agarwal', N'Hema Agarwal', 'Class3'),
    (259, N'Mannat Ansari', 'Girl', N'Irfan Ansari', N'Chanda Ansari', 'Class3'),
    (260, N'Vaidehi Gupta', 'Girl', N'Ashok Gupta', N'Charu Gupta', 'Class3'),
    (261, N'Avya Walia', 'Girl', N'Gopal Walia', N'Mamta Walia', 'Class3'),
    (262, N'Tanvi Arora', 'Girl', N'Rohit Arora', N'Lata Arora', 'Class3'),
    (263, N'Bani Banerjee', 'Girl', N'Ramesh Banerjee', N'Renu Banerjee', 'Class3'),
    (264, N'Disha Siddiqui', 'Girl', N'Sameer Siddiqui', N'Nidhi Siddiqui', 'Class3'),
    (265, N'Ridhi Patel', 'Girl', N'Ravi Patel', N'Neha Patel', 'Class3'),
    (266, N'Ishita Kulkarni', 'Girl', N'Rajiv Kulkarni', N'Payal Kulkarni', 'Class3'),
    (267, N'Aahana Mukherjee', 'Girl', N'Suresh Mukherjee', N'Lovely Mukherjee', 'Class3'),
    (268, N'Kavya Bisht', 'Girl', N'Mohit Bisht', N'Ritu Bisht', 'Class3'),
    (269, N'Aditi Nair', 'Girl', N'Sameer Nair', N'Namrata Nair', 'Class3'),
    (270, N'Palak Bansal', 'Girl', N'Sunil Bansal', N'Sudha Bansal', 'Class3'),
    (271, N'Saanvi Sinha', 'Girl', N'Harsh Sinha', N'Usha Sinha', 'Class3'),
    (272, N'Gauri Reddy', 'Girl', N'Bharat Reddy', N'Rekha Reddy', 'Class3'),
    (273, N'Vidhi Yadav', 'Girl', N'Pankaj Yadav', N'Kavita Yadav', 'Class3'),
    (274, N'Tara Bhatt', 'Girl', N'Dhiraj Bhatt', N'Monika Bhatt', 'Class3'),
    (275, N'Radhika Reddy', 'Girl', N'Tushar Reddy', N'Shweta Reddy', 'Class3'),
    (276, N'Pari Patil', 'Girl', N'Sachin Patil', N'Anjali Patil', 'Class3'),
    (277, N'Lavanya Kumar', 'Girl', N'Jatin Kumar', N'Aarti Kumar', 'Class3'),
    (278, N'Nitya Chopra', 'Girl', N'Alok Chopra', N'Monika Chopra', 'Class3'),
    (279, N'Hansika Dahiya', 'Girl', N'Arun Dahiya', N'Poonam Dahiya', 'Class3'),
    (280, N'Anjali Anand', 'Girl', N'Alok Anand', N'Ojaswi Anand', 'Class3'),
    (281, N'Sneha Sharma', 'Girl', N'Kuldeep Sharma', N'Trishla Sharma', 'Class3'),
    (282, N'Gunjan Qureshi', 'Girl', N'Anand Qureshi', N'Sunita Qureshi', 'Class3'),
    (283, N'Tisha Goyal', 'Girl', N'Chetan Goyal', N'Priya Goyal', 'Class3'),
    (284, N'Charvi Bhatia', 'Girl', N'Abhishek Bhatia', N'Komal Bhatia', 'Class3'),
    (285, N'Diya Rawat', 'Girl', N'Jatin Rawat', N'Damini Rawat', 'Class3'),
    (286, N'Pari Reddy', 'Girl', N'Girish Reddy', N'Shalini Reddy', 'Class3'),
    (287, N'Mansi Singh', 'Girl', N'Rupesh Singh', N'Kamini Singh', 'Class3'),
    (288, N'Vaidehi Tyagi', 'Girl', N'Hitesh Tyagi', N'Farah Tyagi', 'Class3'),
    (289, N'Jhanvi Mishra', 'Girl', N'Sachin Mishra', N'Juhi Mishra', 'Class3'),
    (290, N'Gauri Solanki', 'Girl', N'Ravi Solanki', N'Sunita Solanki', 'Class3'),
    (291, N'Vanya Patel', 'Girl', N'Kailash Patel', N'Farah Patel', 'Class3'),
    (292, N'Anaya Rawat', 'Girl', N'Rohit Rawat', N'Sheetal Rawat', 'Class3'),
    (293, N'Rhea Jha', 'Girl', N'Jagdish Jha', N'Ritu Jha', 'Class3'),
    (294, N'Advika Sinha', 'Girl', N'Suresh Sinha', N'Varsha Sinha', 'Class3'),
    (295, N'Disha Negi', 'Girl', N'Farhan Negi', N'Zeenat Negi', 'Class3'),
    (296, N'Avni Deshmukh', 'Girl', N'Vishal Deshmukh', N'Pallavi Deshmukh', 'Class3'),
    (297, N'Vidhi Bajaj', 'Girl', N'Dilip Bajaj', N'Sapna Bajaj', 'Class3'),
    (298, N'Esha Tiwari', 'Girl', N'Govind Tiwari', N'Hema Tiwari', 'Class3'),
    (299, N'Falak Chopra', 'Girl', N'Umesh Chopra', N'Shilpa Chopra', 'Class3'),
    (300, N'Aahana Negi', 'Girl', N'Tushar Negi', N'Charu Negi', 'Class3'),
    (301, N'Hemant Kulkarni', 'Boy', N'Arun Kulkarni', N'Vineeta Kulkarni', 'Class4'),
    (302, N'Zubin Tiwari', 'Boy', N'Devendra Tiwari', N'Zoya Tiwari', 'Class4'),
    (303, N'Pratyush Reddy', 'Boy', N'Atul Reddy', N'Gunjan Reddy', 'Class4'),
    (304, N'Advait Kulkarni', 'Boy', N'Vishal Kulkarni', N'Alka Kulkarni', 'Class4'),
    (305, N'Tarun Rao', 'Boy', N'Vijay Rao', N'Shweta Rao', 'Class4'),
    (306, N'Reyansh Singhal', 'Boy', N'Mayur Singhal', N'Hansa Singhal', 'Class4'),
    (307, N'Shaurya Saxena', 'Boy', N'Pramod Saxena', N'Indu Saxena', 'Class4'),
    (308, N'Rajat Mehra', 'Boy', N'Ashok Mehra', N'Seema Mehra', 'Class4'),
    (309, N'Inder Patel', 'Boy', N'Tushar Patel', N'Monika Patel', 'Class4'),
    (310, N'Qasim Kapoor', 'Boy', N'Sunil Kapoor', N'Indu Kapoor', 'Class4'),
    (311, N'Shaurya Pillai', 'Boy', N'Bhupesh Pillai', N'Khushboo Pillai', 'Class4'),
    (312, N'Neil Anand', 'Boy', N'Anil Anand', N'Rachna Anand', 'Class4'),
    (313, N'Waman Rajput', 'Boy', N'Bhupesh Rajput', N'Varsha Rajput', 'Class4'),
    (314, N'Manav Srivastava', 'Boy', N'Nitin Srivastava', N'Urmila Srivastava', 'Class4'),
    (315, N'Viraj Bhatia', 'Boy', N'Ajay Bhatia', N'Savita Bhatia', 'Class4'),
    (316, N'Manav Sharma', 'Boy', N'Manoj Sharma', N'Bindu Sharma', 'Class4'),
    (317, N'Shlok Shinde', 'Boy', N'Mayur Shinde', N'Vimla Shinde', 'Class4'),
    (318, N'Aayush Nair', 'Boy', N'Ravi Nair', N'Juhi Nair', 'Class4'),
    (319, N'Sarthak Chauhan', 'Boy', N'Sachin Chauhan', N'Zoya Chauhan', 'Class4'),
    (320, N'Shaurya Arora', 'Boy', N'Dinesh Arora', N'Sheetal Arora', 'Class4'),
    (321, N'Girish Bisht', 'Boy', N'Nitin Bisht', N'Nisha Bisht', 'Class4'),
    (322, N'Girish Das', 'Boy', N'Zakir Das', N'Preeti Das', 'Class4'),
    (323, N'Waman Thakur', 'Boy', N'Anil Thakur', N'Lata Thakur', 'Class4'),
    (324, N'Dev Sharma', 'Boy', N'Pankaj Sharma', N'Sudha Sharma', 'Class4'),
    (325, N'Rajat Walia', 'Boy', N'Prakash Walia', N'Tanu Walia', 'Class4'),
    (326, N'Eshan Yadav', 'Boy', N'Tushar Yadav', N'Parul Yadav', 'Class4'),
    (327, N'Inder Malik', 'Boy', N'Ganesh Malik', N'Sapna Malik', 'Class4'),
    (328, N'Tejas Nair', 'Boy', N'Pankaj Nair', N'Vineeta Nair', 'Class4'),
    (329, N'Advait Thakur', 'Boy', N'Dilip Thakur', N'Divya Thakur', 'Class4'),
    (330, N'Lakshya Rao', 'Boy', N'Prakash Rao', N'Rekha Rao', 'Class4'),
    (331, N'Krish Pandey', 'Boy', N'Ajay Pandey', N'Anita Pandey', 'Class4'),
    (332, N'Mayank Ansari', 'Boy', N'Rohit Ansari', N'Shweta Ansari', 'Class4'),
    (333, N'Tushar Pillai', 'Boy', N'Nilesh Pillai', N'Komal Pillai', 'Class4'),
    (334, N'Utkarsh Deshmukh', 'Boy', N'Nitin Deshmukh', N'Dipti Deshmukh', 'Class4'),
    (335, N'Rudra Jha', 'Boy', N'Uttam Jha', N'Uma Jha', 'Class4'),
    (336, N'Madhav Roy', 'Boy', N'Ganesh Roy', N'Durga Roy', 'Class4'),
    (337, N'Divyansh Walia', 'Boy', N'Kuldeep Walia', N'Lata Walia', 'Class4'),
    (338, N'Mihir Reddy', 'Boy', N'Tushar Reddy', N'Manju Reddy', 'Class4'),
    (339, N'Aditya Tiwari', 'Boy', N'Girish Tiwari', N'Zoya Tiwari', 'Class4'),
    (340, N'Atharv Bhatt', 'Boy', N'Omkar Bhatt', N'Veena Bhatt', 'Class4'),
    (341, N'Ojas Iyer', 'Boy', N'Mithun Iyer', N'Indu Iyer', 'Class4'),
    (342, N'Vivaan Bajaj', 'Boy', N'Yatin Bajaj', N'Jyoti Bajaj', 'Class4'),
    (343, N'Harsh Gaikwad', 'Boy', N'Nitin Gaikwad', N'Anita Gaikwad', 'Class4'),
    (344, N'Veer Shah', 'Boy', N'Varun Shah', N'Yogita Shah', 'Class4'),
    (345, N'Uday Pillai', 'Boy', N'Lokesh Pillai', N'Vandana Pillai', 'Class4'),
    (346, N'Nikhil Sharma', 'Boy', N'Yogesh Sharma', N'Charu Sharma', 'Class4'),
    (347, N'Om Iyer', 'Boy', N'Tapan Iyer', N'Chitra Iyer', 'Class4'),
    (348, N'Gautam Gupta', 'Boy', N'Tejpal Gupta', N'Damini Gupta', 'Class4'),
    (349, N'Manav Khanna', 'Boy', N'Ajay Khanna', N'Roshni Khanna', 'Class4'),
    (350, N'Siddharth Bansal', 'Boy', N'Ramesh Bansal', N'Anita Bansal', 'Class4'),
    (351, N'Bhavna Joshi', 'Girl', N'Tushar Joshi', N'Anita Joshi', 'Class4'),
    (352, N'Trisha Agarwal', 'Girl', N'Govind Agarwal', N'Shweta Agarwal', 'Class4'),
    (353, N'Drishti Banerjee', 'Girl', N'Vivek Banerjee', N'Dipti Banerjee', 'Class4'),
    (354, N'Vaishnavi Rao', 'Girl', N'Varun Rao', N'Shilpa Rao', 'Class4'),
    (355, N'Kriti Rao', 'Girl', N'Suresh Rao', N'Komal Rao', 'Class4'),
    (356, N'Alisha Khanna', 'Girl', N'Uttam Khanna', N'Lovely Khanna', 'Class4'),
    (357, N'Anjali Khanna', 'Girl', N'Girish Khanna', N'Divya Khanna', 'Class4'),
    (358, N'Yamini Dahiya', 'Girl', N'Omkar Dahiya', N'Poonam Dahiya', 'Class4'),
    (359, N'Bani Tiwari', 'Girl', N'Umesh Tiwari', N'Kiran Tiwari', 'Class4'),
    (360, N'Pihu Ghosh', 'Girl', N'Sameer Ghosh', N'Gunjan Ghosh', 'Class4'),
    (361, N'Bhumi Goyal', 'Girl', N'Rajesh Goyal', N'Renu Goyal', 'Class4'),
    (362, N'Charu Mishra', 'Girl', N'Jai Mishra', N'Uma Mishra', 'Class4'),
    (363, N'Yashika Bansal', 'Girl', N'Dhiraj Bansal', N'Payal Bansal', 'Class4'),
    (364, N'Avya Roy', 'Girl', N'Devendra Roy', N'Bhavna Roy', 'Class4'),
    (365, N'Mahi Mukherjee', 'Girl', N'Shailesh Mukherjee', N'Mona Mukherjee', 'Class4'),
    (366, N'Amaira Mukherjee', 'Girl', N'Girish Mukherjee', N'Ishita Mukherjee', 'Class4'),
    (367, N'Damini Shah', 'Girl', N'Arvind Shah', N'Bharti Shah', 'Class4'),
    (368, N'Nisha Arora', 'Girl', N'Rahul Arora', N'Hansa Arora', 'Class4'),
    (369, N'Tanvi Roy', 'Girl', N'Yatin Roy', N'Ekta Roy', 'Class4'),
    (370, N'Mannat Dahiya', 'Girl', N'Alok Dahiya', N'Usha Dahiya', 'Class4'),
    (371, N'Sanya Negi', 'Girl', N'Kailash Negi', N'Heena Negi', 'Class4'),
    (372, N'Saanvi Walia', 'Girl', N'Praveen Walia', N'Ekta Walia', 'Class4'),
    (373, N'Isha Pandey', 'Girl', N'Balram Pandey', N'Nandini Pandey', 'Class4'),
    (374, N'Yamini Iyer', 'Girl', N'Lokesh Iyer', N'Veena Iyer', 'Class4'),
    (375, N'Larisa Dahiya', 'Girl', N'Rahul Dahiya', N'Manju Dahiya', 'Class4'),
    (376, N'Tara Anand', 'Girl', N'Rajesh Anand', N'Priya Anand', 'Class4'),
    (377, N'Anvi Patel', 'Girl', N'Vijay Patel', N'Archana Patel', 'Class4'),
    (378, N'Khushi Dahiya', 'Girl', N'Lokesh Dahiya', N'Deepa Dahiya', 'Class4'),
    (379, N'Charu Solanki', 'Girl', N'Gaurav Solanki', N'Tripti Solanki', 'Class4'),
    (380, N'Kavya Roy', 'Girl', N'Karan Roy', N'Lovely Roy', 'Class4'),
    (381, N'Jahnvi Malik', 'Girl', N'Govind Malik', N'Madhu Malik', 'Class4'),
    (382, N'Aahana Anand', 'Girl', N'Om Anand', N'Durga Anand', 'Class4'),
    (383, N'Akshara Sethi', 'Girl', N'Satish Sethi', N'Chitra Sethi', 'Class4'),
    (384, N'Alisha Agarwal', 'Girl', N'Balram Agarwal', N'Pallavi Agarwal', 'Class4'),
    (385, N'Anika Saxena', 'Girl', N'Ankur Saxena', N'Reena Saxena', 'Class4'),
    (386, N'Falak Rawat', 'Girl', N'Balram Rawat', N'Dipti Rawat', 'Class4'),
    (387, N'Pihu Tyagi', 'Girl', N'Lokesh Tyagi', N'Vimla Tyagi', 'Class4'),
    (388, N'Riya Chaudhary', 'Girl', N'Atul Chaudhary', N'Vandana Chaudhary', 'Class4'),
    (389, N'Inaya Ghosh', 'Girl', N'Yash Ghosh', N'Parul Ghosh', 'Class4'),
    (390, N'Gauri Rastogi', 'Girl', N'Pankaj Rastogi', N'Gunjan Rastogi', 'Class4'),
    (391, N'Ujjwala Ansari', 'Girl', N'Chandan Ansari', N'Damini Ansari', 'Class4'),
    (392, N'Himani Agarwal', 'Girl', N'Mukesh Agarwal', N'Priya Agarwal', 'Class4'),
    (393, N'Ahana Menon', 'Girl', N'Tarun Menon', N'Falguni Menon', 'Class4'),
    (394, N'Eesha Jain', 'Girl', N'Vijay Jain', N'Nandini Jain', 'Class4'),
    (395, N'Mannat Thakur', 'Girl', N'Lalit Thakur', N'Lalita Thakur', 'Class4'),
    (396, N'Vanya Anand', 'Girl', N'Lakhan Anand', N'Shobha Anand', 'Class4'),
    (397, N'Diya Rajput', 'Girl', N'Lakhan Rajput', N'Anita Rajput', 'Class4'),
    (398, N'Ojasvi Pandey', 'Girl', N'Rajiv Pandey', N'Reena Pandey', 'Class4'),
    (399, N'Vaishnavi Menon', 'Girl', N'Tushar Menon', N'Shobha Menon', 'Class4'),
    (400, N'Lavanya Deshmukh', 'Girl', N'Lalit Deshmukh', N'Anjali Deshmukh', 'Class4'),
    (401, N'Qasim Chopra', 'Boy', N'Sanjay Chopra', N'Hema Chopra', 'Class5'),
    (402, N'Inder Jain', 'Boy', N'Ankur Jain', N'Radha Jain', 'Class5'),
    (403, N'Kunal Shah', 'Boy', N'Ajay Shah', N'Leela Shah', 'Class5'),
    (404, N'Yash Mehra', 'Boy', N'Mahesh Mehra', N'Swati Mehra', 'Class5'),
    (405, N'Tanishq Malhotra', 'Boy', N'Alok Malhotra', N'Tanu Malhotra', 'Class5'),
    (406, N'Madhav Khanna', 'Boy', N'Nitin Khanna', N'Zoya Khanna', 'Class5'),
    (407, N'Chirag Verma', 'Boy', N'Uttam Verma', N'Falguni Verma', 'Class5'),
    (408, N'Aryan Dahiya', 'Boy', N'Mahesh Dahiya', N'Leela Dahiya', 'Class5'),
    (409, N'Harsh Pillai', 'Boy', N'Dhiraj Pillai', N'Farah Pillai', 'Class5'),
    (410, N'Vinay Anand', 'Boy', N'Rajiv Anand', N'Sheetal Anand', 'Class5'),
    (411, N'Vivaan Jha', 'Boy', N'Balram Jha', N'Trishla Jha', 'Class5'),
    (412, N'Zubin Bhatt', 'Boy', N'Girish Bhatt', N'Pallavi Bhatt', 'Class5'),
    (413, N'Zubin Anand', 'Boy', N'Vipin Anand', N'Madhu Anand', 'Class5'),
    (414, N'Rohan Mishra', 'Boy', N'Sandeep Mishra', N'Leela Mishra', 'Class5'),
    (415, N'Kian Joshi', 'Boy', N'Keshav Joshi', N'Alka Joshi', 'Class5'),
    (416, N'Advait Reddy', 'Boy', N'Hitesh Reddy', N'Sheetal Reddy', 'Class5'),
    (417, N'Umang Mishra', 'Boy', N'Tarun Mishra', N'Jaya Mishra', 'Class5'),
    (418, N'Parth Tyagi', 'Boy', N'Govind Tyagi', N'Lalita Tyagi', 'Class5'),
    (419, N'Ishaan Mittal', 'Boy', N'Yogesh Mittal', N'Nisha Mittal', 'Class5'),
    (420, N'Abhay Tyagi', 'Boy', N'Harsh Tyagi', N'Falguni Tyagi', 'Class5'),
    (421, N'Qasim Joshi', 'Boy', N'Shailesh Joshi', N'Radha Joshi', 'Class5'),
    (422, N'Kavish Dahiya', 'Boy', N'Bhupesh Dahiya', N'Renu Dahiya', 'Class5'),
    (423, N'Arnav Walia', 'Boy', N'Vijay Walia', N'Anita Walia', 'Class5'),
    (424, N'Shlok Sethi', 'Boy', N'Irfan Sethi', N'Shilpa Sethi', 'Class5'),
    (425, N'Zayan Chauhan', 'Boy', N'Tapan Chauhan', N'Yogita Chauhan', 'Class5'),
    (426, N'Lakshya Shinde', 'Boy', N'Jitendra Shinde', N'Yamini Shinde', 'Class5'),
    (427, N'Dev Rawat', 'Boy', N'Mithun Rawat', N'Manju Rawat', 'Class5'),
    (428, N'Chirag Pillai', 'Boy', N'Hitesh Pillai', N'Yamini Pillai', 'Class5'),
    (429, N'Uday Khan', 'Boy', N'Vinod Khan', N'Sudha Khan', 'Class5'),
    (430, N'Atharv Reddy', 'Boy', N'Arun Reddy', N'Shalini Reddy', 'Class5'),
    (431, N'Smit Bhatia', 'Boy', N'Piyush Bhatia', N'Vandana Bhatia', 'Class5'),
    (432, N'Aayush Kumar', 'Boy', N'Rajiv Kumar', N'Nidhi Kumar', 'Class5'),
    (433, N'Aayush Banerjee', 'Boy', N'Vivek Banerjee', N'Uma Banerjee', 'Class5'),
    (434, N'Viraj Mehra', 'Boy', N'Tejpal Mehra', N'Swati Mehra', 'Class5'),
    (435, N'Reyansh Sinha', 'Boy', N'Kamal Sinha', N'Aarti Sinha', 'Class5'),
    (436, N'Tushar Bajaj', 'Boy', N'Yash Bajaj', N'Tripti Bajaj', 'Class5'),
    (437, N'Inder Chaudhary', 'Boy', N'Om Chaudhary', N'Rekha Chaudhary', 'Class5'),
    (438, N'Sahil Garg', 'Boy', N'Vishal Garg', N'Shilpa Garg', 'Class5'),
    (439, N'Madhav Singhal', 'Boy', N'Deepak Singhal', N'Tanu Singhal', 'Class5'),
    (440, N'Pavan Tiwari', 'Boy', N'Vishal Tiwari', N'Jyoti Tiwari', 'Class5'),
    (441, N'Siddharth Patil', 'Boy', N'Vijay Patil', N'Lalita Patil', 'Class5'),
    (442, N'Rudra Jain', 'Boy', N'Karan Jain', N'Khushboo Jain', 'Class5'),
    (443, N'Tanishq Rao', 'Boy', N'Bhupesh Rao', N'Gunjan Rao', 'Class5'),
    (444, N'Siddharth Kumar', 'Boy', N'Ravi Kumar', N'Lovely Kumar', 'Class5'),
    (445, N'Ekansh Malik', 'Boy', N'Dhiraj Malik', N'Bhavna Malik', 'Class5'),
    (446, N'Mayank Joshi', 'Boy', N'Mahesh Joshi', N'Deepa Joshi', 'Class5'),
    (447, N'Shlok Dubey', 'Boy', N'Tarun Dubey', N'Mona Dubey', 'Class5'),
    (448, N'Vihaan Bajaj', 'Boy', N'Manoj Bajaj', N'Falguni Bajaj', 'Class5'),
    (449, N'Kabir Garg', 'Boy', N'Piyush Garg', N'Urmila Garg', 'Class5'),
    (450, N'Ojas Jain', 'Boy', N'Chetan Jain', N'Tina Jain', 'Class5'),
    (451, N'Pihu Sethi', 'Girl', N'Uttam Sethi', N'Ojaswi Sethi', 'Class5'),
    (452, N'Aisha Yadav', 'Girl', N'Uttam Yadav', N'Rani Yadav', 'Class5'),
    (453, N'Drishti Mukherjee', 'Girl', N'Praveen Mukherjee', N'Pooja Mukherjee', 'Class5'),
    (454, N'Himani Fernandes', 'Girl', N'Kailash Fernandes', N'Bhavna Fernandes', 'Class5'),
    (455, N'Gitika Ansari', 'Girl', N'Arvind Ansari', N'Charu Ansari', 'Class5'),
    (456, N'Aarohi Bhatia', 'Girl', N'Vishal Bhatia', N'Sapna Bhatia', 'Class5'),
    (457, N'Aadhya Srivastava', 'Girl', N'Sunil Srivastava', N'Vimla Srivastava', 'Class5'),
    (458, N'Urvi Banerjee', 'Girl', N'Amit Banerjee', N'Chhavi Banerjee', 'Class5'),
    (459, N'Ira Bhatia', 'Girl', N'Rajiv Bhatia', N'Bindu Bhatia', 'Class5'),
    (460, N'Hansika Chopra', 'Girl', N'Vijay Chopra', N'Heena Chopra', 'Class5'),
    (461, N'Advika Chopra', 'Girl', N'Yogesh Chopra', N'Jaya Chopra', 'Class5'),
    (462, N'Mahi Mittal', 'Girl', N'Mukesh Mittal', N'Seema Mittal', 'Class5'),
    (463, N'Vanya Khanna', 'Girl', N'Ishwar Khanna', N'Falguni Khanna', 'Class5'),
    (464, N'Gunjan Mittal', 'Girl', N'Ishwar Mittal', N'Sheetal Mittal', 'Class5'),
    (465, N'Aarohi Nair', 'Girl', N'Ankur Nair', N'Shilpa Nair', 'Class5'),
    (466, N'Dhriti Naidu', 'Girl', N'Naveen Naidu', N'Mona Naidu', 'Class5'),
    (467, N'Pari Agarwal', 'Girl', N'Karan Agarwal', N'Jaya Agarwal', 'Class5'),
    (468, N'Aahana Iyer', 'Girl', N'Irfan Iyer', N'Nandini Iyer', 'Class5'),
    (469, N'Vanya Singhal', 'Girl', N'Yatin Singhal', N'Nidhi Singhal', 'Class5'),
    (470, N'Mannat Bhatia', 'Girl', N'Vinod Bhatia', N'Sudha Bhatia', 'Class5'),
    (471, N'Pranavi Tiwari', 'Girl', N'Keshav Tiwari', N'Indu Tiwari', 'Class5'),
    (472, N'Bhumi Verma', 'Girl', N'Devendra Verma', N'Kavita Verma', 'Class5'),
    (473, N'Saanvi Thakur', 'Girl', N'Mukesh Thakur', N'Chitra Thakur', 'Class5'),
    (474, N'Avya Mukherjee', 'Girl', N'Ramesh Mukherjee', N'Hansa Mukherjee', 'Class5'),
    (475, N'Charu Ghosh', 'Girl', N'Vijay Ghosh', N'Shobha Ghosh', 'Class5'),
    (476, N'Anvi Singhal', 'Girl', N'Ganesh Singhal', N'Parul Singhal', 'Class5'),
    (477, N'Charvi Reddy', 'Girl', N'Vivek Reddy', N'Hansa Reddy', 'Class5'),
    (478, N'Drishti Dahiya', 'Girl', N'Karan Dahiya', N'Archana Dahiya', 'Class5'),
    (479, N'Drishti Bhatia', 'Girl', N'Dilip Bhatia', N'Renu Bhatia', 'Class5'),
    (480, N'Vaishnavi Bhatt', 'Girl', N'Keshav Bhatt', N'Veena Bhatt', 'Class5'),
    (481, N'Radhika Rawat', 'Girl', N'Varun Rawat', N'Manju Rawat', 'Class5'),
    (482, N'Isha Saxena', 'Girl', N'Chetan Saxena', N'Jaya Saxena', 'Class5'),
    (483, N'Aisha Goyal', 'Girl', N'Nitin Goyal', N'Sunita Goyal', 'Class5'),
    (484, N'Navya Chaudhary', 'Girl', N'Tarun Chaudhary', N'Lata Chaudhary', 'Class5'),
    (485, N'Akshara Dubey', 'Girl', N'Uttam Dubey', N'Yamini Dubey', 'Class5'),
    (486, N'Divya Rastogi', 'Girl', N'Bharat Rastogi', N'Trishla Rastogi', 'Class5'),
    (487, N'Akshara Rajput', 'Girl', N'Bharat Rajput', N'Chanda Rajput', 'Class5'),
    (488, N'Mannat Srivastava', 'Girl', N'Rakesh Srivastava', N'Tina Srivastava', 'Class5'),
    (489, N'Eesha Khan', 'Girl', N'Karan Khan', N'Ritu Khan', 'Class5'),
    (490, N'Alisha Pandey', 'Girl', N'Dinesh Pandey', N'Heena Pandey', 'Class5'),
    (491, N'Lavanya Iyer', 'Girl', N'Alok Iyer', N'Tripti Iyer', 'Class5'),
    (492, N'Trisha Dubey', 'Girl', N'Devendra Dubey', N'Chitra Dubey', 'Class5'),
    (493, N'Roshni Yadav', 'Girl', N'Mukesh Yadav', N'Trishla Yadav', 'Class5'),
    (494, N'Jhanvi Banerjee', 'Girl', N'Sanjay Banerjee', N'Khushboo Banerjee', 'Class5'),
    (495, N'Mansi Yadav', 'Girl', N'Alok Yadav', N'Kamini Yadav', 'Class5'),
    (496, N'Drishti Chauhan', 'Girl', N'Ashok Chauhan', N'Parul Chauhan', 'Class5'),
    (497, N'Mansi Khanna', 'Girl', N'Brijesh Khanna', N'Usha Khanna', 'Class5'),
    (498, N'Aarna Iyer', 'Girl', N'Ankur Iyer', N'Anita Iyer', 'Class5'),
    (499, N'Anjali Rawat', 'Girl', N'Ajay Rawat', N'Parul Rawat', 'Class5'),
    (500, N'Chhavi Solanki', 'Girl', N'Yash Solanki', N'Pooja Solanki', 'Class5');

-- already run? stop, so the same students are not admitted twice
IF EXISTS (SELECT 1 FROM dbo.StudentMaster m
           INNER JOIN @Students s
                   ON m.FirstName COLLATE DATABASE_DEFAULT = LEFT(s.StudentName, CHARINDEX(' ', s.StudentName + ' ') - 1)
                  AND m.ClassCode COLLATE DATABASE_DEFAULT = s.ClassCode
           WHERE m.GroupCode = @GroupCode AND m.BranchCode = @BranchCode AND m.SessionId = @SessionId
             AND m.CreatedBy = @CreatedBy AND m.AadhaarNo IS NOT NULL
             AND m.LastName COLLATE DATABASE_DEFAULT = RIGHT(s.StudentName, CHARINDEX(' ', REVERSE(s.StudentName)) - 1))
BEGIN
    RAISERROR(N'Stopped: these students are already admitted in this session (script was run before).', 16, 1);
    RETURN;
END

-- valid sections of each class, numbered 0..n-1
DECLARE @Sections TABLE (ClassCode VARCHAR(20), Seq INT, SectionId INT, SectionName VARCHAR(20), Cnt INT);
INSERT INTO @Sections
SELECT ClassCode COLLATE DATABASE_DEFAULT, ROW_NUMBER() OVER (PARTITION BY ClassCode ORDER BY SectionName) - 1, SectionId, SectionName COLLATE DATABASE_DEFAULT,
       COUNT(*) OVER (PARTITION BY ClassCode)
FROM dbo.MstClassSection
WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode AND IsValid = 1
  AND ClassCode COLLATE DATABASE_DEFAULT IN (SELECT DISTINCT ClassCode FROM @Students);

IF EXISTS (SELECT 1 FROM @Students s WHERE NOT EXISTS (SELECT 1 FROM @Sections c WHERE c.ClassCode = s.ClassCode))
BEGIN
    RAISERROR(N'Stopped: a class of the file has no valid section.', 16, 1);
    RETURN;
END

DECLARE @Aadhaar TABLE (No VARCHAR(12) PRIMARY KEY);
DECLARE @Result TABLE (SrNo INT, StudentName NVARCHAR(150), ClassCode VARCHAR(20), SectionName VARCHAR(20), StudentNo VARCHAR(50), LoginId VARCHAR(50), PasswordSet INT);

DECLARE @SrNo INT = 0, @Name NVARCHAR(150), @Gender VARCHAR(10), @Father NVARCHAR(100), @Mother NVARCHAR(100), @Class VARCHAR(20),
        @First VARCHAR(50), @Middle VARCHAR(50), @Last VARCHAR(50), @FFirst VARCHAR(50), @FLast VARCHAR(50), @MFirst VARCHAR(50), @MLast VARCHAR(50),
        @Dob DATETIME, @AdmDate DATETIME, @ClassNo INT, @SectionId INT, @SectionName VARCHAR(20), @RowInClass INT,
        @StuAadhaar VARCHAR(12), @FatAadhaar VARCHAR(12), @MotAadhaar VARCHAR(12), @Try VARCHAR(12), @i INT,
        @StudentNo VARCHAR(50), @Control VARCHAR(50), @ControlNo VARCHAR(20), @LoginId VARCHAR(50),
        @PwdName VARCHAR(50), @Plain VARCHAR(50), @Hash VARBINARY(16), @Encrypted NVARCHAR(200), @PwdResult INT, @DobYear VARCHAR(4);

WHILE 1 = 1
BEGIN
    SELECT TOP (1) @SrNo = SrNo, @Name = LTRIM(RTRIM(StudentName)), @Gender = CASE Gender WHEN 'Girl' THEN 'Female' ELSE 'Male' END,
                   @Father = LTRIM(RTRIM(FatherName)), @Mother = LTRIM(RTRIM(MotherName)), @Class = ClassCode
    FROM @Students WHERE SrNo > @SrNo ORDER BY SrNo;
    IF @@ROWCOUNT = 0 BREAK;

    -- names: first / middle / last
    SET @First  = LEFT(@Name, CHARINDEX(' ', @Name + ' ') - 1);
    SET @Last   = CASE WHEN CHARINDEX(' ', @Name) > 0 THEN RIGHT(@Name, CHARINDEX(' ', REVERSE(@Name)) - 1) ELSE '' END;
    SET @Middle = LTRIM(RTRIM(SUBSTRING(@Name, LEN(@First) + 2, LEN(@Name) - LEN(@First) - LEN(@Last) - 1)));
    SET @FFirst = LEFT(@Father, CHARINDEX(' ', @Father + ' ') - 1);
    SET @FLast  = LTRIM(SUBSTRING(@Father, LEN(@FFirst) + 2, 100));
    SET @MFirst = LEFT(@Mother, CHARINDEX(' ', @Mother + ' ') - 1);
    SET @MLast  = LTRIM(SUBSTRING(@Mother, LEN(@MFirst) + 2, 100));

    -- DOB from the class, admission date in April 2026
    SET @ClassNo = TRY_CAST(REPLACE(@Class, 'Class', '') AS INT);
    SET @Dob = DATEFROMPARTS(2021 - ISNULL(@ClassNo, 1), 1 + (@SrNo % 12), 1 + ((@SrNo * 7) % 28));
    SET @AdmDate = DATEFROMPARTS(2026, 4, 1 + ((@SrNo - 1) % 30));

    -- section: the class's sections in turn
    SELECT @RowInClass = COUNT(*) FROM @Students WHERE ClassCode = @Class AND SrNo < @SrNo;
    SELECT @SectionId = SectionId, @SectionName = SectionName FROM @Sections
    WHERE ClassCode = @Class AND Seq = @RowInClass % Cnt;

    -- three different random 12 digit Aadhaar numbers (first digit 2-9)
    SET @i = 0;
    WHILE @i < 3
    BEGIN
        SET @Try = CAST(2 + ABS(CHECKSUM(NEWID())) % 8 AS VARCHAR(1))
                 + RIGHT('00000000000' + CAST(ABS(CAST(CAST(NEWID() AS VARBINARY(8)) AS BIGINT)) % 100000000000 AS VARCHAR(11)), 11);
        IF NOT EXISTS (SELECT 1 FROM @Aadhaar WHERE No = @Try)
        BEGIN
            INSERT INTO @Aadhaar VALUES (@Try);
            IF @i = 0 SET @StuAadhaar = @Try ELSE IF @i = 1 SET @FatAadhaar = @Try ELSE SET @MotAadhaar = @Try;
            SET @i += 1;
        END
    END

    SELECT @StudentNo = NULL, @Control = NULL, @ControlNo = NULL, @LoginId = NULL, @PwdResult = 0, @Encrypted = NULL;

    EXEC dbo.ADM_UspStudentDirectAdmission
         @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionId = @SessionId,
         @FirstName = @First, @MiddleName = @Middle, @LastName = @Last, @Gender = @Gender, @ClassCode = @Class, @DateOfBirth = @Dob,
         @Religion = 3, @SocialCategoryId = 1, @NationalityId = 2, @IsUsingTpt = 0, @RouteDistance = 0,
         @FatherTitle = 'Mr', @FatherFirstName = @FFirst, @FatherMiddleName = '', @FatherLastName = @FLast,
         @FatherContactNo = '', @FatherEmailId = @FatherEmail, @FatherOccupation = 0, @FatherOccupationOther = '',
         @MotherTitle = 'Mrs', @MotherFirstName = @MFirst, @MotherMiddleName = '', @MotherLastName = @MLast,
         @MotherContactNo = '', @MotherEmailId = @MotherEmail, @MotherOccupation = 0, @MotherOccupationOther = '',
         @SMSContactNo = @SmsNo, @AddressLine1 = 'Gurugram', @AddressLine2 = 'Noida', @PinCode = '', @AddContactNo = @SmsNo,
         @AddressTo = 'Father', @CreatedBy = @CreatedBy, @PreviousBranchCode = '01', @StudentNo = @StudentNo OUTPUT,
         @SocietyId = 0, @SiblingID = '0', @isEWS = '0', @AdmissionDate = @AdmDate, @SectionId = @SectionId, @stuManualAdmNo = '',
         @StudentControlStudentNo = @Control OUTPUT, @ControlNo = @ControlNo OUTPUT, @LoginId = @LoginId OUTPUT,
         @StudentAadharNo = @StuAadhaar, @FatherAadharNo = @FatAadhaar, @MotherAadharNo = @MotAadhaar,
         @RegId = 0, @MapConAndChallan = 1, @ConcessionId = '', @ConcessionFromDate = NULL, @ConcessionToDate = NULL,
         @ConcessionDetails = @NoConcession, @ConcessionRemarks = '', @FeeTemplateId = 0, @ApaarId = '', @PenNo = '', @Caste = '';

    -- password, same as RegistrationService.StudentDirectAdmissionData (MD5 of the text, Base64)
    IF ISNULL(@StudentNo, '') <> '' AND ISNULL(@LoginId, '') <> ''
    BEGIN
        SELECT TOP (1) @PwdName = LEFT(StudentName, 50), @Dob = DateOfBirth
        FROM dbo.vwStudentDetails
        WHERE StudentNo = @StudentNo AND GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId;

        SET @Plain = NULL;
        SET @DobYear = CAST(YEAR(@Dob) AS VARCHAR(4));
        IF @PwdName IS NOT NULL
            EXEC dbo.UspGenerateStudentPassword @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionId = @SessionId,
                 @StudentName = @PwdName, @StudentDOBYear = @DobYear, @StudentPassword = @Plain OUTPUT;

        IF ISNULL(@Plain, '') <> ''
        BEGIN
            SET @Hash = HASHBYTES('MD5', CAST(REPLACE(@Plain, 'V3M', '+') AS VARCHAR(50)));
            SET @Encrypted = CAST(N'' AS XML).value('xs:base64Binary(sql:variable("@Hash"))', 'NVARCHAR(200)');
            EXEC dbo.UspUpdateStudentPassword @GroupCode = @GroupCode, @BranchCode = @BranchCode, @SessionId = @SessionId,
                 @LoginId = @LoginId, @Password = @Encrypted, @Result = @PwdResult OUTPUT;
        END
    END

    -- password saved = the encrypted text was made and sent to UspUpdateStudentPassword
    INSERT INTO @Result VALUES (@SrNo, @Name, @Class, @SectionName, @StudentNo, @LoginId, CASE WHEN @Encrypted IS NULL THEN 0 ELSE 1 END);
END

-- summary, then any student that was not admitted
SELECT ClassCode, SectionName, COUNT(*) AS Students,
       SUM(CASE WHEN ISNULL(StudentNo, '') = '' THEN 1 ELSE 0 END) AS NotAdmitted,
       SUM(CASE WHEN ISNULL(PasswordSet, 0) = 0 THEN 1 ELSE 0 END) AS NoPassword
FROM @Result GROUP BY ClassCode, SectionName ORDER BY ClassCode, SectionName;
SELECT SrNo, StudentName, ClassCode, StudentNo, LoginId FROM @Result WHERE ISNULL(StudentNo, '') = '';