# SchoolEye 2.0 — Admission Bug List

| Item | Value |
|------|-------|
| Test plan followed | [ADMISSION_Testing.md](ADMISSION_Testing.md) (business tests) + [COMMON_TEST_PLAN.md](COMMON_TEST_PLAN.md) (tags) |
| Test date | 2026-12-08 |
| Code baseline | `master` @ `5fc14fe` |
| Database | `SchoolEyeV2` — read-only: SP text, indexes, `COUNT` queries. No data changed |
| Method | Code trace page → API → service → SP, plus DB inspection. **No browser run, no live API call** |
| Data volume | 51 registrations (49 status 1, 2 status 5 = admitted), 502 students with a registration link, 1 promotion row |
| Depth | Deep: admit with fee, direct admission, registration status / cancel, documents, online registration, promotion, number generation. Not run: section, roll numbers, reports, student master edit screens |

**Verdict: NOT READY — 21 bugs: 5 Critical, 9 High, 7 Medium, 0 Low.**

## Items tested

| Layer | Item |
|-------|------|
| UI | `AdmissionDetailsPages/StudentImageUpload.razor` |
| API | `RegistrationController`, `AdmitChildController`, `StudentPromotionController`, `SendSMSController`, `AdminDashboardController`, `SchoolMaster/StudentController` |
| Service | `Infrastructure/Admin/RegistrationService.cs`, `Infrastructure/FinanceMNGT/FeeMNGT/AdmitChildService.cs`, `Infrastructure/SchoolMaster/StudentService.cs` |
| DB | `ADM_UspRegistration`, `ADM_UspOnlineRegistration_Cambridge_Indirapuram`, `ADM_UpdateregistrationStatus`, `V3M_ADM_InsertUpdateRegistrationStatus`, `USP_VerifyAndTakeDocument`, `V3M_FIN_UspAdmitChild`, `V3M_FIN_GeneratedStudentReceiptNo`, `ADM_UspStudentDirectAdmission`, `STU_UspPromoteClass`, `UspGenerateID`, `Usp_UpdateStudentKeyValues` |

---

## 1. Result per Business Test (ADMISSION_Testing.md)

| ID | Test | Result | Bug / note |
|----|------|--------|------------|
| ADM-01 | Save registration | ⏳ | Not run |
| ADM-02 | Registration number unique | ⚠️ | No unique index (BUG-DB-12); 0 duplicates today |
| ADM-03, ADM-04 | Age vs class; open classes | ⏳ | Not run |
| ADM-05 | Duplicate registration blocked | ❌ | BUG-DB-10 |
| ADM-06 … ADM-11 | Sections, parents, address, sibling, flags, points | ⏳ | Not run |
| ADM-12 | Registration fee | ⏳ | Not run |
| ADM-13 | Real failure message | ⏳ | Not run |
| ADM-20 | Online form without login | ✅ (code) | `[AllowAnonymous]` + rate limit; generic error text |
| ADM-21 | Correct school / branch | ⚠️ | BUG-API-06 |
| ADM-22 | Each school's own rules | ❌ | BUG-API-06 |
| ADM-23 | Same child twice online | ❌ | BUG-DB-10 |
| ADM-24 | Captcha on server; per-IP limit | ❌ | BUG-API-05 (rate limit ✅, captcha ❌) |
| ADM-30 | Class document list | ⏳ | Not run |
| ADM-31 | One row per document | ❌ | BUG-DB-07 |
| ADM-32, ADM-33 | Return document; missing mandatory | ⏳ | Not run |
| ADM-40 | Status change, history, creator kept | ❌ | BUG-DB-05, BUG-DB-06 |
| ADM-41 | Cancel registration | ⚠️ | BUG-DB-05 |
| ADM-42 | Cancel admitted registration blocked | ❌ | BUG-DB-05 (status unchanged but reported as done) |
| ADM-43 … ADM-45 | Comments, merit list, SMS filter | ⏳ | Not run |
| ADM-50 | Load approved registration | ⏳ | Not run |
| ADM-51 | Only approved can be admitted | ❌ | BUG-DB-03 |
| ADM-52 | Fee heads decided on server | ❌ | BUG-API-03 |
| ADM-53 | Exact concession value | ❌ | BUG-API-04 |
| ADM-54 | Full / partial / zero payment | ⏳ | Not run |
| ADM-55 | One save — all or nothing | ✅ (code) | Admit SP + receipt SP in one `SqlTransaction`; rollback on failure |
| ADM-56 | Admit same registration twice | ❌ | BUG-DB-04 |
| ADM-57 | Admission number unique; page open uses none | ⚠️ | Page open ✅ (`UspGenerateID` only reads); class-wise setting reuses numbers (BUG-DB-13) |
| ADM-58 | Unique random first password, hashed | ❌ | BUG-DB-01, BUG-DB-02 |
| ADM-59 | Receipt printed from DB | ⏳ | Not run |
| ADM-60 | Mid-session fee from joining month | ⏳ | Not run |
| ADM-61 | Alternate admit path without fee | ⏳ | Not run |
| ADM-70 | Direct admission one save | ⚠️ | BUG-DB-08 |
| ADM-71 | Failure → nothing saved, error shown | ❌ | BUG-DB-08 |
| ADM-72 | Duplicate student warned | ❌ | BUG-DB-09 |
| ADM-80 … ADM-82 | Section, roll no, admission date correction | ⏳ | Not run |
| ADM-83 | Student photo upload | ❌ | BUG-UI-01 |
| ADM-84 | Sensitive details by role | ❌ | BUG-API-01, BUG-API-02, BUG-API-07 |
| ADM-90 … ADM-94 | Student master search / edit / reports | ⏳ | Not run |
| ADM-100 | Promote class-wise | ⏳ | Not run (1 promotion row in DB) |
| ADM-101 | Carry forward rules | ⏳ | Not run |
| ADM-102 | Promote twice blocked | ❌ | BUG-DB-11 |
| ADM-103 | Old session unchanged | ⏳ | Not run |
| ADM-E2E-01 … 04 | End-to-end journeys | ⏳ | Needs UAT |

**Totals:** 61 tests — ✅ 2 · ⚠️ 5 · ❌ 17 · ⏳ 37

---

## 2. Bug Summary

| Layer | Critical | High | Medium | Low | Total |
|-------|---------:|-----:|-------:|----:|------:|
| UI | 0 | 0 | 1 | 0 | 1 |
| API | 3 | 3 | 1 | 0 | 7 |
| DB | 2 | 6 | 5 | 0 | 13 |
| **Total** | **5** | **9** | **7** | **0** | **21** |

---

## 3. UI Bugs

| ID | Sev | Test | Exact problem | Location | Steps | Actual |
|----|-----|------|---------------|----------|-------|--------|
| BUG-UI-01 | Medium | ADM-83, FILE-01 | Student photo upload is not wired to any API: `// TODO: no upload endpoint specified yet - wire this once provided.` | `ServerWebUI/Components/Pages/AdmissionDetailsPages/StudentImageUpload.razor:374` | Select photo → upload | Photo not saved to server |

---

## 4. API Bugs

| ID | Sev | Test | Exact problem | Location | Steps | Actual |
|----|-----|------|---------------|----------|-------|--------|
| BUG-API-01 | **Critical** | AUTH-01, NOTIF | `[Authorize]` commented out on `SendSMSController`; no fallback policy | `ServerWebAPI/Addmission/Controllers/Admin/SendSMSController.cs:14` `//[Authorize]` | Call `POST /api/WhatsApp/SendRegistrationMessage`, `POST /api/SMS/SendRegistrationMessage`, `GetMessageHistory`, `GetSmsBalance`, `send-sms-log` with **no token** | WhatsApp / SMS sent to any registration's parent mobile, message history and SMS balance returned without login; `sentBy` saved as empty |
| BUG-API-02 | **Critical** | AUTH-01 | `[Authorize]` commented out on `AdminDashboardController` (same bug as Enquiry list BUG-API-01) | `ServerWebAPI/Addmission/Controllers/Admin/AdminDashboardController.cs:13` | Call dashboard APIs with no token | Admission / enquiry counts and lists returned without login |
| BUG-API-03 | **Critical** | SEC-04, ADM-52, MONEY-01 | Admit-with-fee takes `GroupCode`, `BranchCode`, `CreatedBy` and all money values (`TotalAmount`, `PaidAmount`, `Concession`, `Balance`, `LateFee`, `PreviousBalance`, `ReceiptDate`) from the request body and passes them straight to `V3M_FIN_GeneratedStudentReceiptNo` | `Infrastructure/FinanceMNGT/FeeMNGT/AdmitChildService.cs:84-125` | Login Branch A → admit Branch B registration; send `Concession` = total fee | Other branch's child admitted; admission receipt / dues saved with the client's amounts and any cashier name |
| BUG-API-04 | High | ADM-53, MONEY-03 | Admission concession value cut to whole number with `decimal.Truncate(x.ConcessionValue)` | `Infrastructure/FinanceMNGT/FeeMNGT/AdmitChildService.cs:177` | Admit with concession 12.5 % or ₹333.50 | Saved as 12 % / ₹333 |
| BUG-API-05 | High | ADM-24, PUB | No captcha check anywhere in `ServerWebAPI` (search for "captcha" = 0 results); public registration protected only by `V3MAPI_Call_Limit` rate limit | `RegistrationController.cs:542-545` (`OnlineRegistration`) | Script POSTs to `OnlineRegistration` from many IPs | Unlimited fake registrations accepted |
| BUG-API-06 | High | ADM-21, ADM-22 | Online registration for every school calls the one school-specific SP `ADM_UspOnlineRegistration_Cambridge_Indirapuram` | `Infrastructure/Admin/RegistrationService.cs:862` | Submit online form for a different school / branch | That school's rules / fields not used |
| BUG-API-07 | Medium | AUTH-01, ADM-84 | `SchoolMaster/StudentController` has no `[Authorize]` at class or method level | `ServerWebAPI/Addmission/Controllers/SchoolMaster/StudentController.cs:12` | Call `GetStudent?studentId=0`, `AddOrUpdateStudent`, `DeleteStudent`, `UploadPhoto` with no token | All `Students` rows (name, DOB, email, photo path) returned; add / deactivate / photo upload allowed without login |

---

## 5. DB Bugs

| ID | Sev | Test | Object | Exact problem | Evidence | Actual |
|----|-----|------|--------|---------------|----------|--------|
| BUG-DB-01 | **Critical** | ADM-58, SEC | `V3M_FIN_UspAdmitChild` | Every admitted student's login is created with the **same fixed password value** (hard-coded encoded string, not a per-user hash) in `MstUsers` and `UsersAuditTrail` | SP lines 234-238; 7 users in `MstUsers` carry this value | Knowing one student's first password = knowing all; value reversible, not hashed |
| BUG-DB-02 | High | ADM-58, PII | `UsersAuditTrail` (written by admit, direct admission, promotion) | Password column copied into the audit trail on every user insert / validity change | 120,175 rows with non-empty `UserPassword` | Passwords stored a second time in an audit table |
| BUG-DB-03 | **Critical** | ADM-51 | `V3M_FIN_UspAdmitChild` | No check of `ADM_Registration.ApplicationStatus` (only sets it to 5 at line 263) | SP text | Registered / rejected / cancelled / waiting registration can be admitted directly |
| BUG-DB-04 | High | ADM-56, MONEY-11 | `V3M_FIN_UspAdmitChild`, `V3M_FIN_GeneratedStudentReceiptNo` | If a student already exists for the registration, the SP re-activates it and returns `1` (lines 46-70) instead of stopping; receipt SP's "already exists" check is commented out (line 110) | SP text | Second admit (two tabs / double click) creates a second admission receipt and invoice for the same child |
| BUG-DB-05 | High | ADM-40, ADM-41, ADM-42 | `V3M_ADM_InsertUpdateRegistrationStatus` (called by cancel / status change, `RegistrationService.cs:874-890`) | Status is changed only when current status is 0-4, but a history row is still inserted; no `SET NOCOUNT ON`, service returns affected-row count as result; if a history row with the same status exists it is **overwritten** (`ChangedDate`, `ChangedBy`); no transaction | SP lines 50-77 | Cancel on an admitted registration: status stays 5 yet response = success and history says "cancelled"; earlier history entry (who / when) lost |
| BUG-DB-06 | Medium | ADM-40 | `ADM_UpdateregistrationStatus` | Returns `2` (success) also when status is not 0/1/2 and nothing was changed; update + history insert not in a transaction | SP text | "Approved" message for admitted / cancelled / rejected registrations |
| BUG-DB-07 | Medium | ADM-31 | `USP_VerifyAndTakeDocument` | Inserts `ADM_StudentDocument` row with no "already exists" check; registration not checked to exist in the branch | SP text | Double click / repeat → duplicate document rows (0 today) |
| BUG-DB-08 | High | ADM-70, ADM-71, TXN-01 | `ADM_UspStudentDirectAdmission` | `RETURN` at lines 77 and 80 (empty `StudentNo` / `ControlNo`) after `BEGIN TRANSACTION` (line 20) with no `COMMIT` / `ROLLBACK`; CATCH returns an error result set (`ERROR_MESSAGE`, `ERROR_PROCEDURE`, `ERROR_LINE`) | SP text | Transaction left open (error 266 to caller, locks on `MstIdGeneration` held), nothing saved, no clear error; SQL error details returned as data |
| BUG-DB-09 | Medium | ADM-72 | `ADM_UspStudentDirectAdmission` | No duplicate check on name + DOB + parent mobile | SP text | Same child admitted twice directly |
| BUG-DB-10 | Medium | ADM-05, ADM-23 | `ADM_UspRegistration`, `ADM_UspOnlineRegistration_Cambridge_Indirapuram` | No duplicate child check (only class / enquiry existence checks) | SP text; 0 duplicates in data today | Same child + DOB + mobile registered twice in a session |
| BUG-DB-11 | High | ADM-102, ADM-103 | `STU_UspPromoteClass` | All pre-checks run only when demoting; no check that the student is already in the target session; `AdmSession` check compares a year text (`SUBSTRING(AdmSession,1,4)`) with numeric `@SessionId` (e.g. 1043) | SP lines 21-75; `StudentMasterHistory` has 500 student + session pairs with more than one row | Second promotion runs again: new `STU_ClassPromotion` and history rows, journey updated again |
| BUG-DB-12 | Medium | ADM-02, ADM-57, NUM-02 | `Adm_Registration`, `StudentMaster` | `Adm_Registration`: PK only, no unique registration number. `StudentMaster`: no unique `AdmissionNo`; unique `(SessionId, StudentNo)` has no `GroupCode` / `BranchCode` | `sys.indexes` | Duplicate numbers not blocked by DB; two branches with same student no in a session collide (0 duplicates today) |
| BUG-DB-13 | High | ADM-57, NUM-01 | `V3M_FIN_UspAdmitChild` | When `DefaultSettings.ClassWiseControlNo = 1`, the SP reads `StudentNo`, `StudentControlNo`, `AdmissionNo` but increments only `StudentNo` | SP lines 90-102 | Next admission gets the same admission number and control number |

---

## 6. Verified OK

| Area | Result |
|------|--------|
| `AdmitChildController`, `StudentPromotionController` | `[Authorize]` present |
| Admit with fee | Admit SP + receipt SP in one transaction; rollback when either fails |
| `UspGenerateID` | Read only — opening the admit page does not use up a number |
| `ADM_UspStudentDirectAdmission` numbers | `TABLOCKX, HOLDLOCK` on `MstIdGeneration` until commit |
| Online registration API | `[AllowAnonymous]` + `V3MAPI_Call_Limit` rate limit; generic error message; blank registration no = failure |
| Data checks | Duplicate `AdmissionNo` = 0; duplicate registrations = 0; duplicate document rows = 0; students with > 1 admission receipt = 0 |

---

## 7. Not Run (needs UAT)

| Item | Needs |
|------|-------|
| ADM-01, 03, 04, 06–13 registration form rules | UAT run |
| ADM-30, 32, 33, 43–45, 50, 54, 59–61 | UAT run |
| ADM-80–82, 90–94, 100, 101, 103 | UAT run with promoted data (DB has 1 promotion row) |
| BUG-DB-04, BUG-DB-13 concurrency / repeat | Two tabs on a disposable DB copy |
| ADM-E2E-01 … 04 | Full journeys on UAT |
| Browser confirmation of every ❌ / ⚠️ above | UAT with Admission user, Teacher, other-branch and no-login calls |
