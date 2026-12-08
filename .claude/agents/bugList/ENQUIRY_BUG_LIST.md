# SchoolEye 2.0 — Enquiry Module Bug List

| Item | Value |
|------|-------|
| Test plan followed | [ENQUIRY_Testing.md](ENQUIRY_Testing.md) (business tests) + [COMMON_TEST_PLAN.md](COMMON_TEST_PLAN.md) (tags `ALL`, `FORM`, `GRID`, `EDIT`, `STATUS`, `NUMBER`, `PII`, `PRINT`, `REPORT`) |
| Test date | 2026-12-08 |
| Code baseline | `master` @ `5fc14fe` (+ uncommitted title fix in `Enquiry.razor`) |
| Database | `SchoolEyeV2` — read-only: SP text, table columns, indexes, `COUNT` queries. No data changed |
| Method | Code trace page → API → service → SP, plus DB inspection. **No browser run, no live API call** |
| Data volume | 50 enquiries, 0 follow-ups, 0 converted enquiries, 8 sources (test copy) |

**Verdict: NOT READY — 39 bugs: 4 Critical, 8 High, 20 Medium, 7 Low.**

## Items tested

| Layer | Item |
|-------|------|
| UI | `ServerWebUI/Components/Pages/SchoolEnquiry/Enquiry.razor`, `SchoolMaster/SourceofEnquiry.razor`, `User/EnquiryDashboard.razor`, `AdmissionDetailsPages/RegistrationForm.razor` (prefill) |
| API | `api/Enquiry/*` (`EnquiryController.cs`), `api/SourceOfEnquiry/*` (`SourceOfEnquiryController.cs`), `api/AdminDashboard/GetEnquiryDashboardData`, `api/Export/GenerateStudentEnqueryListExcel`, `api/Export/GenerateStudentEnquerySummary` |
| Service | `Infrastructure/Admin/EnquiryService.cs`, `Infrastructure/SchoolMaster/SourceOfEnquiryRepository.cs`, `Infrastructure/StudentDocument/StudentDocumentService.cs` (Excel) |
| DB | `ENQ_UspSubmitEnquiry`, `ENQ_UspAddFollowupDetails`, `GetFollowupDetails`, `USP_GetEnquiryListData`, `ENQ_UspGetEnquirySummaryTable`, `V3M_InsertUpdate_SourceOfEnquiry`, `ADM_UspRegistration`, `UspGenerateID`; tables `ENQ_Enquiry`, `ENQ_FollowUpDetails`, `Mst_SourceOfEnquiry` |

---

## 1. Result per Business Test (ENQUIRY_Testing.md)

| ID | Test | Result | Bug |
|----|------|--------|-----|
| ENQ-01 | Add / edit / deactivate source; inactive not offered | ❌ | BUG-UI-06, BUG-DB-01 |
| ENQ-02 | Duplicate source name in same branch | ⚠️ | BUG-DB-01, BUG-DB-12 |
| ENQ-03 | Delete source used by enquiries | ⚠️ | BUG-DB-13 |
| ENQ-10 | Save with all required data | ✅ (code) | |
| ENQ-11 | Enquiry number unique per branch / session | ❌ | BUG-DB-05 |
| ENQ-12 | Enquiry date not in future | ❌ | BUG-UI-07 |
| ENQ-13 | DOB not future; age fits class | ❌ | BUG-UI-08 |
| ENQ-14 | Only classes of selected session | ❌ | BUG-UI-09 |
| ENQ-15 | Same child + mobile in same session | ❌ | BUG-DB-04 |
| ENQ-16 | Edit: changes saved; number and created by/date unchanged | ❌ | BUG-DB-02, BUG-DB-08 |
| ENQ-17 | Online / walk-in / phone type stored and filterable | ❌ | BUG-UI-01, BUG-UI-02 |
| ENQ-18 | Edit converted enquiry: read-only and rejected by API | ⚠️ | BUG-DB-07 |
| ENQ-20 | Follow-up saved in history with user and time | ✅ (code) | |
| ENQ-21 | Next follow-up / reminder not before today | ⚠️ | BUG-API-05 |
| ENQ-22 | History newest first | ✅ | |
| ENQ-23 | "Never call" | ❌ | BUG-UI-10 |
| ENQ-24 | Follow-up on converted / closed enquiry blocked | ⚠️ | BUG-DB-06 |
| ENQ-25 | Follow-up for other-branch enquiry via API rejected | ❌ | BUG-API-02 |
| ENQ-26 | Reminder shows to right user on right date | ❌ | BUG-UI-11 |
| ENQ-30 | Filters return correct rows | ❌ | BUG-UI-01, BUG-DB-10 |
| ENQ-31 | Summary counts = list rows | ❌ | BUG-DB-09 |
| ENQ-32 | Excel list and summary = screen | ❌ | BUG-UI-03 |
| ENQ-33 | Dashboard cards = DB counts | ⏳ | Counts not run; API open without login (BUG-API-01) |
| ENQ-40 | Registration prefilled correctly | ❌ | BUG-UI-04 |
| ENQ-41 | After registration: read-only, follow-up disabled | ✅ (code) | |
| ENQ-42 | Convert same enquiry twice blocked | ⚠️ | BUG-DB-03 |
| ENQ-43 | Registration cancelled → enquiry status rule | ⏳ | No rule in code or SP |
| ENQ-E2E-01 | Enquiry → admission → first fee | ⏳ | Needs UAT run |

**Totals:** 28 tests — ✅ 4 · ⚠️ 6 · ❌ 15 · ⏳ 3

---

## 2. Bug Summary

| Layer | Critical | High | Medium | Low | Total |
|-------|---------:|-----:|-------:|----:|------:|
| UI | 0 | 2 | 10 | 1 | 13 |
| API | 2 | 1 | 4 | 3 | 10 |
| DB | 2 | 5 | 6 | 3 | 16 |
| **Total** | **4** | **8** | **20** | **7** | **39** |

---

## 3. UI Bugs

| ID | Sev | Test | Exact problem | Location | Steps | Actual |
|----|-----|------|---------------|----------|-------|--------|
| BUG-UI-01 | High | ENQ-17, ENQ-30 | "Online" option of Applied From filter has value `"1="` (typo) | `Enquiry.razor:796` `<option value="1=">Online</option>` | Search → Applied From = Online → Search | SP converts `'1='` to bit / int → SQL error → API 500 → grid empty; summary export also fails |
| BUG-UI-02 | High | ENQ-17 | `IsOnline` hard-coded to 1 on every staff save | `Enquiry.razor:1089` `enquiryModel.IsOnline = 1;` | Save a walk-in enquiry → filter Offline | Every staff enquiry stored as Online; Offline filter never finds new enquiries |
| BUG-UI-03 | Medium | ENQ-32, PRT-02 | Excel list columns mapped wrong | `StudentDocumentService.cs:985-1004` | Export to Excel, compare with grid | Col 3 "Student Name" = first name only; col 15 "Enquiry Status" holds Enquiry Date; col 16 "Enquiry Date" holds status number; col 17 "Followup Status" holds Next Followup Date; col 18 "Next Followup Date" holds **Date of Birth** |
| BUG-UI-04 | Medium | ENQ-40 | Registration prefill puts enquiry mobile into **mother's** mobile; email, alternate number, source, area not copied | `RegistrationForm.razor:439-457` (`MotherContactNo = IncomingData.MobileNo`) | Enquiry → select row → Register | Mother mobile = father's number; email / alternate no / source empty |
| BUG-UI-05 | Medium | UI-04, UI-05 | Wrong / raw messages: SP `-2` shown with **success** icon as "EnquiryPlease contact administrator!"; every other failure and follow-up `-1` "Enquiry data not found" shown as "Please contact administrator!"; catch blocks show `ex.Message` | `Enquiry.razor:1097-1105, 1112, 1376, 1410, 1471-1480, 1484` | Save an enquiry whose id no longer exists; force API error | Success popup for a failure; same generic text for every failure; exception text on screen |
| BUG-UI-06 | Medium | ENQ-01 | Source dropdown lists inactive sources (no `IsValid` filter) | `Enquiry.razor:476-479`; same list used in `EnquiryDashboard.razor:796` | Deactivate a source → Add Enquiry | Inactive source still selectable |
| BUG-UI-07 | Medium | ENQ-12, VAL-09 | Enquiry date input `max="9999-12-31"`; no rule in model / API / SP | `Enquiry.razor:365` | Set enquiry date 01-01-2030 → Save | Saved with a future date |
| BUG-UI-08 | Medium | ENQ-13, VAL-08 | DOB not required, defaults to today (`DateOfBirth = DateTime.Today`), no age-for-class rule | `FinanceClass.cs:773`; `Enquiry.razor:424` | Save without touching DOB; save a 15-year-old for Nursery | Saved with DOB = today / wrong age |
| BUG-UI-09 | Medium | ENQ-14 | Class list loaded once from `BranchClass/GetClassCode` with no session; Session dropdown in the form changes `CurrentSession` of the whole page | `Enquiry.razor:351-358, 1231-1232` | Change Session in the enquiry form | Same class list for every session; page session silently changed |
| BUG-UI-10 | Medium | ENQ-23 | No "Never call" control; `NeverCall = "0"` hard-coded on save | `Enquiry.razor:1440` | Open follow-up popup | "Never call" cannot be recorded |
| BUG-UI-11 | Medium | ENQ-26 | "Reminder Date & Time" is an `InputDate` (no time); `max="9999-12-31"`; reminder value not shown on any page or dashboard | `Enquiry.razor:687` (follow-up popup) | Set a reminder | Time cannot be entered; past date accepted; no reminder ever shown |
| BUG-UI-12 | Medium | VAL-01 | Name keypress filters: first / middle / last name `^[a-zA-Z]$` (no space); father / mother `^[a-zA-Z ]$`; model regex `^[a-zA-Z\s]+$` | `Enquiry.razor:387, 395, 403, 440, 448`; `FinanceClass.cs:758, 764` | Type "Mohd Ali", `D'Souza`, `राम` | Space blocked in student name; apostrophe and Hindi blocked; paste bypasses keypress |
| BUG-UI-13 | Low | UI-02, UI-07 | Save has no saving flag (confirm only); on any failure the form is reset (`enquiryModel = NewEnquiry()`); Edit binds the grid row object directly | `Enquiry.razor:1051-1112, 1493-1516` | Fail a save; edit a row then Cancel | Typed data lost on failure; cancelled edits stay visible in the grid until reload |

---

## 4. API Bugs

| ID | Sev | Test | Exact problem | Location | Steps | Actual |
|----|-----|------|---------------|----------|-------|--------|
| BUG-API-01 | **Critical** | ENQ-33, AUTH-01, AUTH-02 | `[Authorize]` commented out on `AdminDashboardController`; no fallback policy in `Program.cs` | `ServerWebAPI/Addmission/Controllers/Admin/AdminDashboardController.cs:13` `// [Authorize]` | `POST api/AdminDashboard/GetEnquiryDashboardData` with no token and any `GroupCode` / `BranchCode` | Enquiry dashboard data of any school returned without login. Same for `GetAdminDashboard`, `GetHeadCollectionDashboard`, `GetAdmissionDas`, `GetFeeManagementDashboard`, `GetAdmissionDashboardData` |
| BUG-API-02 | **Critical** | ENQ-25, SEC-04, SEC-07 | `GroupCode`, `BranchCode`, `SessionId`, `CreatedBy`, `EnquiryId` taken from request body; never compared with logged-in user | `EnquiryController.cs:26, 86, 111, 142, 195` → `EnquiryService.cs:32-34, 64-83, 115-117, 140-148, 205-207` | Login Branch A → `POST api/Enquiry/GetEnquiryList` with Branch B codes; `AddFollowup` on Branch B `EnquiryId` with Branch B codes; any `CreatedBy` | Branch B enquiries (names, mobiles, addresses) returned; follow-up written to Branch B; fake user saved as creator |
| BUG-API-03 | High | SEC-01 | Only login checked; no role / permission on write APIs | `EnquiryController` (`AddOrUpdateEnquiry`, `AddFollowup`), `SourceOfEnquiryController` (`AddOrUpdateSourceOfEnquiry`, `DeleteSourceOfEnquiry`) | Teacher token → add / edit enquiry, add / deactivate source | Allowed |
| BUG-API-04 | Medium | ERR-01, API-01 | `GetSourceOfEnquiry` returns `error = ex.Message` in an anonymous object; success returns a raw list | `SourceOfEnquiryController.cs:28-37` | Force DB error | Exception text sent to browser; not `ApiResponse` shape |
| BUG-API-05 | Medium | ENQ-21, VAL-09, VAL-21 | No server check on `NextFollowupDate`, `ReminderDateTime`, `FollowupDate`, `EnquiryDate`; no `StringLength` on any enquiry / follow-up field | `EnquiryController.cs:142-155`; `FinanceClass.cs:752-882` | `POST api/Enquiry/AddFollowup` with `NextFollowupDate=2020-01-01`; 2,000-char `Remarks` | Accepted (text then cut by SP — BUG-DB-11) |
| BUG-API-06 | Medium | API-05 | `AddOrUpdateEnquiry` returns `Success=true, Code=2` "updated successfully" whenever SP returns `'2'` — SP returns `'2'` even when 0 rows changed (BUG-DB-02) | `EnquiryController.cs:57-65` | Edit with a different `SessionId` | "Enquiry updated successfully"; nothing saved |
| BUG-API-07 | Medium | PRT-01, PRT-03 | Excel files built from list sent by the browser, not from DB | `ExportController.cs:189-214`; `Enquiry.razor:1357, 1403` | `POST api/Export/GenerateStudentEnqueryListExcel` with any rows | Excel with school header made from any posted data |
| BUG-API-08 | Low | API-02, API-01 | `GetEnquiryList` has no null check (null body → 500); `GetFollowupDetails` returns plain string `"Invalid parameters"`; `GetEnquiryDashboardData` has no try/catch and returns a raw object | `EnquiryController.cs:86-90, 116-119`; `AdminDashboardController.cs:102-107` | POST empty body | 500 / mixed response shapes |
| BUG-API-09 | Low | API-05 | `AddOrUpdateSourceOfEnquiry` returns `Success=true` for "already exists" (`Code=0`); `DeleteSourceOfEnquiry` returns success when no row exists | `SourceOfEnquiryController.cs:59-64, 108-110` | Add a duplicate source; delete `sourceId=99999` | Success reported for both |
| BUG-API-10 | Low | LOG-01 | Errors written with `Console.WriteLine($"Exception: {ex.Message}")`; no `ILogger` | `EnquiryController.cs:75, 100, 130, 184, 229`; `EnquiryService.cs:223`; `SourceOfEnquiryRepository.cs:39, 59` | Force any error | Error text to stdout only |

---

## 5. DB Bugs

| ID | Sev | Test | Object | Exact problem | Evidence | Actual |
|----|-----|------|--------|---------------|----------|--------|
| BUG-DB-01 | **Critical** | ENQ-01, ENQ-02, SEC-04 | `Mst_SourceOfEnquiry`, `V3M_InsertUpdate_SourceOfEnquiry`, inline SQL in `SourceOfEnquiryRepository.cs:26-55` | Table has no `GroupCode` / `BranchCode` (columns: SourceId, SourceName, IsValid, CreatedDate, CreatedBy); list, insert, update, toggle have no school filter | `sys.columns` | One school adds, renames or deactivates a source for **every** school |
| BUG-DB-02 | **Critical** | ENQ-16, API-05 | `ENQ_UspSubmitEnquiry` (update path) | `UPDATE` does not set `SourceOfEnquiry`, `Remarks`, `SessionId`; `WHERE` includes `SessionId = @SessionId` while existence check does not; returns `'2'` without checking rows | SP text | Edit of Source / Remarks silently lost; edit with changed session updates 0 rows; both report "updated successfully" |
| BUG-DB-03 | High | ENQ-42 | `ADM_UspRegistration` | Sets `ENQ_Enquiry.RegistrationId = @RegistrationId` with no check that it is already set | SP text (lines 88-91) | Same enquiry registered twice (stale grid / second tab / API); second registration overwrites link of the first |
| BUG-DB-04 | High | ENQ-15, VAL-26 | `ENQ_UspSubmitEnquiry` | Duplicate check (mobile + class + session) commented out on insert and update | SP text; data | **5** duplicate groups (same mobile + class + session) in 50 enquiries |
| BUG-DB-05 | High | ENQ-11, NUM-01..03 | `UspGenerateID` + `Usp_UpdateStudentKeyValues`, `ENQ_Enquiry` | Number read without lock and incremented in a separate statement; `ENQ_Enquiry` has only `PK_ENQ_Enquiry` — no unique index on `EnquiryNo` | SP text; `sys.indexes` | Duplicate enquiry numbers possible under parallel saves (0 today at low volume) |
| BUG-DB-06 | High | ENQ-24 | `ENQ_UspAddFollowupDetails` | No check of `RegistrationId` (converted) or `IsValid = 0` (never call) | SP text | Follow-up added to converted / closed enquiry via API |
| BUG-DB-07 | High | ENQ-18, SEC-10 | `ENQ_UspSubmitEnquiry` (update path) | No check of `RegistrationId`; converted enquiry is updated | SP text | Converted enquiry edited via API |
| BUG-DB-08 | Medium | ENQ-16, EDIT-06, DB-08 | `ENQ_UspSubmitEnquiry` (update path) | Overwrites `CreatedBy` and `CreatedDate`; no history row on update (history only on insert); `UPPER()` applied on insert, not on update | SP text | Original creator lost; no edit history; names saved in mixed case after edit |
| BUG-DB-09 | Medium | ENQ-31, RPT-01 | `ENQ_UspGetEnquirySummaryTable` | Declares but ignores `@DateWorkAs`, `@FollowStatus`, `@StudentName`, `@MobileNo`; no `@Source`, `@RegistrationNo`; no `IsValid = 1`; `BETWEEN @FromDate AND @ToDate` with NULL dates; "Reg → Adm" counted only when `StudentFirstName = sm.FirstName` | SP text | Summary ≠ list for any filter other than class / date / applied-from; "all dates" summary = 0 rows; never-call enquiries counted; admitted child with corrected name not counted |
| BUG-DB-10 | Medium | ENQ-30, GRID-03 | `USP_GetEnquiryListData` | Name search only on `StudentFirstName LIKE`; mobile search exact on `MobileNo` only; `@RegistrationNo varchar(10)`; source filter splits on `,` | SP text | Search by last name / alternate number finds nothing; registration numbers > 10 chars cut; source names with a comma cannot be filtered |
| BUG-DB-11 | Medium | VAL-23, VAL-01 | `ENQ_UspSubmitEnquiry`, `ENQ_UspAddFollowupDetails` | Parameter sizes / types smaller than table: names `VARCHAR(50)` (table 100), `@Email VARCHAR(80)` (table 100), `@Address VARCHAR(150)` (table `nvarchar(300)`), `@Remarks VARCHAR(150)` (table `nvarchar(500)`), `@SourceOfEnquiry VARCHAR(100)` (table `nvarchar(100)`); follow-up dates passed as `VARCHAR(20)` | SP header vs `sys.columns` | Names > 50 and emails > 80 chars silently cut; Hindi text in address / remarks / names saved as `?` |
| BUG-DB-12 | Medium | ENQ-02 | `V3M_InsertUpdate_SourceOfEnquiry` | Duplicate check `LOWER(SourceName) = LOWER(@SourceName)` without trim; `@SourceName VARCHAR(100)` for `nvarchar(200)` column; no unique index on `SourceName`; update of non-existing `SourceId` returns `'2'` | SP text; `sys.indexes` | "Walk In " and "Walk In" both saved; Hindi names saved as `?`; update of missing id reported as updated |
| BUG-DB-13 | Medium | ENQ-03, EDIT-03 | `ENQ_Enquiry.SourceOfEnquiry` (text), source rename / toggle | Enquiry stores the source **name**, not `SourceId`; rename updates only the master; toggle has no in-use check and no audit | Table columns; repository SQL | After rename, old enquiries hold a name not in the master and cannot be selected in the Source filter |
| BUG-DB-14 | Low | ERR-02, DB-06 | `ENQ_UspAddFollowupDetails`, `ENQ_UspSubmitEnquiry` | CATCH runs `SELECT @@ERROR` (extra result set); follow-up CATCH leaves `@Result` NULL and does not rethrow; "Never call" overwrites `CreatedBy` / `CreatedDate` of the enquiry | SP text | Failed follow-up shown as "Unknown operation result"; creator lost on never-call |
| BUG-DB-15 | Low | DB-02 | `ENQ_UspSubmitEnquiry` | `if(@SessionId = null …)` never true; when `@SessionId = 0` it assigns text `'2026-2027'` to a `BIGINT` | SP text | Save with `SessionId = 0` fails (code 0) |
| BUG-DB-16 | Low | PERF-05, DB-10 | `ENQ_Enquiry`, `vwEnquiryDetails` | Only the PK index (none on `MobileNo`, `SessionId`, `EnquiryDate`); list filters on `TRY_CONVERT(DATE, AppliedDate, 103)` (date as text in the view) | `sys.indexes`; SP text | Full scans on search as data grows |

---

## 6. Verified OK

| Area | Result |
|------|--------|
| `AddOrUpdateEnquiry` | Null body → 400; negative SP codes never treated as an enquiry number; safe 500 text |
| `GetFollowupDetails` SP | Branch-filtered; newest first; named columns |
| `USP_GetEnquiryListData` | Branch + session filter; parameters only, no dynamic SQL; `IsValid = 1` |
| Enquiry page | Registered rows open read-only; Edit / Follow-up disabled; "Registration have already done." when registering again from the grid |
| Follow-up popup | Next follow-up date before today blocked in UI; remarks required |
| Mobile / email fields | `[ValidMobileNo]`, `[ValidEmail]` on model; digits-only input for mobile |
| Source master | Soft deactivate (toggle), old enquiries keep their source text |
| Data checks | Duplicate EnquiryNo = 0; future enquiry dates = 0; DOB after enquiry date = 0; source text not in master = 0 |

---

## 7. Test Document Issues

| File | Problem |
|------|---------|
| `ENQUIRY_Testing.md` | Link `../COMMON_TEST_PLAN.md` points to `.claude/agents/`; the file is in the same folder (`COMMON_TEST_PLAN.md`) |
| `COMMON_TEST_PLAN.md` | Links to `Modules/` and `TEST_REPORT_TEMPLATE.md`; neither exists |

## 8. Not Run (needs UAT)

| Item | Needs |
|------|-------|
| Browser run of every ⚠️ / ❌ above | UAT with Admin, Reception, Teacher and other-branch logins |
| ENQ-33 dashboard card counts | Dashboard SP + DB counts per session |
| ENQ-43, ENQ-E2E-01 | School rule for cancelled registration; full journey on UAT |
| NUM-01 parallel enquiry saves | Disposable DB copy |
| Follow-up / conversion data checks | Test data with follow-ups and converted enquiries (current DB has 0 of each) |
