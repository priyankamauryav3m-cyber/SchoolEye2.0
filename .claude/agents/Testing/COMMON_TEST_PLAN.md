# SchoolEye 2.0 — Common Test Plan (applies to every page, API, service and SP)

This is the complete checklist. It names no page, controller, service or stored procedure on purpose:
every check here applies to **whatever exists today and whatever is added later**.
A new page or service does **not** need a change to this file. You only find which features it has (§2) and run those sections.

Business rules that belong to one module (Enquiry, Admission, Fee, …) are in [Modules/](Modules/).

---

## 1. Keys

| Mark | Meaning |
|------|---------|
| ✅ | Pass |
| ❌ | Fail — log a defect |
| ⚠️ | Partly works — log a defect |
| ⏳ | Not run yet |
| ➖ | Does not apply (write why) |

| Severity | Meaning | Release |
|----------|---------|---------|
| Critical | Wrong money; data of another school/branch visible or changeable; false "success"; write action without login | Blocks |
| High | Security hole, personal data leak, feature does not work | Blocks |
| Medium | Wrong result, missing validation, unsafe or wrong message | Fix or accept in writing |
| Low | Wrong status code, naming, look | Backlog |

| Priority | Meaning |
|----------|---------|
| P1 | Must pass for release |
| P2 | Should pass |
| P3 | Good to have |

---

## 2. How to use for any page / API / service

**Step 1 — Tick the features the item has.** Each feature switches on sections of this file.

| Feature (tag) | The item… | Run sections |
|---------------|-----------|--------------|
| `ALL` | is any page, API, service or SP | §3, §4, §9, §10, §11, §12, §22 |
| `FORM` | takes user input and saves | §5, §6, §13, §14 |
| `GRID` | lists / searches / filters data | §7 |
| `EDIT` | updates or deletes existing data | §8, §13, §14 |
| `STATUS` | has a workflow status (approve, reject, cancel, convert, admit) | §8.2 |
| `NUMBER` | generates a number (enquiry, registration, admission, invoice, receipt, voucher) | §15 |
| `MONEY` | shows, calculates or saves an amount | §16 |
| `PRINT` | prints or exports PDF / Excel | §17 |
| `UPLOAD` | uploads or downloads files / images | §18 |
| `NOTIFY` | sends SMS / email / WhatsApp / OTP | §19 |
| `PUBLIC` | works without login (online form, payment callback, webhook) | §20 |
| `PAYMENT` | talks to a payment gateway | §20, §21 |
| `PII` | shows or saves personal data (Aadhaar, mobile, address, income, health, photo, DOB) | §23 |
| `EXTERNAL` | calls another API / third-party service | §24 |
| `SCHEMA` | adds or changes a table, column, index, SP, view, function | §25 |
| `REPORT` | is a report / dashboard | §7, §17, §26 |

**Step 2 — Run the checks** at each layer the item touches:

```
Blazor page → Blazor service / HttpClient → API controller → Service → Repository (Dapper) → Stored procedure → Tables
```

**Step 3 — Record results** in a test report made from [TEST_REPORT_TEMPLATE.md](TEST_REPORT_TEMPLATE.md) (the report is where page/API names go — never in this file).

**Step 4 — Method** (same for every run):

| Level | How |
|-------|-----|
| Code review | Read the code path page → SP; note `file:line` in the report |
| DB inspection | Read-only: SP text, indexes, `COUNT` queries. Never change shared / live data |
| UI | Browser on UAT, every role in §3.1, private window for public pages |
| API | Swagger / Postman with each role's token and with changed (tampered) requests |
| Integration | UI action → API call → check DB row |
| Concurrency | Parallel requests — only on a disposable DB copy |
| Automated | xUnit + Moq for controllers/services; integration tests on a test DB |

---

## 3. Authentication — `AUTH` (tag `ALL`)

### 3.1 Roles used in every run

| Role | Used to check |
|------|---------------|
| Super / V3M admin | Admin-only actions |
| School admin | Full access inside own branch |
| Reception / front office | Enquiry, registration, admission entry |
| Accountant | Fee masters, collection, cancel, refund |
| Teacher | Must be blocked from fee, admission and master writes |
| Parent / student | Own data only |
| Anonymous (no login) | Public items only |
| User of **another branch / school** | Data isolation |

### 3.2 Checks

| ID | Check | How | Expected | Pri |
|----|-------|-----|----------|-----|
| AUTH-01 | Login required | Call every non-public API with no token | 401; no data | P1 |
| AUTH-02 | No disabled auth | Search code for commented-out / missing authorize attribute on any controller | Every controller / action is protected or explicitly public | P1 |
| AUTH-03 | Expired / changed token | Expired token; token with one character changed; token of a deleted / inactive user | 401 | P1 |
| AUTH-04 | Wrong password | 5+ wrong logins | Lockout or delay; same message for wrong user and wrong password | P1 |
| AUTH-05 | Refresh token | Refresh; reuse an old refresh token; refresh after logout | Short-lived access token; refresh token rotated, expiry checked, owner checked; reuse rejected; revoked on logout | P1 |
| AUTH-06 | Token storage | Inspect browser storage, logs, URLs | Tokens never in URL, logs or page HTML | P1 |
| AUTH-07 | Logout | Logout, then Back button / open page URL | Redirect to login; no cached data visible | P2 |
| AUTH-08 | Session timeout | Stay idle past expiry, then save | Login prompt or silent refresh; typed data not lost silently | P2 |
| AUTH-09 | Password change / reset | Change, reset link reuse, expired link | One-time, time-limited; old sessions ended | P1 |

---

## 4. Authorization and data isolation — `SEC` (tag `ALL`)

| ID | Check | How | Expected | Pri |
|----|-------|-----|----------|-----|
| SEC-01 | Role check on the server | Call each write API (save, edit, delete, cancel, approve, refund) with a low role (Teacher) | 403; checked in API, not only by hiding menu/button | P1 |
| SEC-02 | Menu | Log in as each role | Page visible only to allowed roles (menu comes from the activity / permission master) | P2 |
| SEC-03 | Direct URL | Open a page URL the role should not see | Blocked / redirected | P1 |
| SEC-04 | Branch / school isolation | Logged in to Branch A, send Branch B's `GroupCode`, `BranchCode` or record id in body / query | 403 or no data; server takes branch from the login, not from the request | P1 |
| SEC-05 | Session isolation | Send another session id | Only allowed sessions | P2 |
| SEC-06 | Record ownership | Parent / student asks for another child's record id | Blocked | P1 |
| SEC-07 | Audit identity | Send a fake `CreatedBy` / `UpdatedBy` / `CancelledBy` / `ApprovedBy` | Saved user = logged-in user | P1 |
| SEC-08 | Higher-privilege protection | Lower role edits an admin user / higher role | Blocked | P1 |
| SEC-09 | Hidden / disabled buttons | Call the API behind a disabled or hidden button | Blocked by API too | P1 |
| SEC-10 | Read-only records | Change a record that is locked (converted, admitted, cancelled, closed period) via API | Rejected by API and SP | P1 |

---

## 5. Field validation — `VAL` (tag `FORM`)

Every rule must be checked **in the UI and again in the API** (send the bad value straight to the API). Paste must be checked the same as typing.

### 5.1 By field type

| ID | Field type | Must accept | Must reject | Pri |
|----|-----------|-------------|-------------|-----|
| VAL-01 | Person name | Letters, space, `'`, `-`, `.`, Unicode (Hindi etc.), e.g. `D'Souza`, `Anne-Marie`, `राम` | Digits, symbols, only spaces, over max length | P1 |
| VAL-02 | Free text (address, remarks, reason) | Letters, digits, `, . - / #`, Unicode, new lines | Over max length; script runs (see SEC-XSS) | P1 |
| VAL-03 | Mobile | 10 digits starting 6–9 | 9 / 11 digits, letters, all same digit if rule exists | P1 |
| VAL-04 | Email | a.b@c.co.in, user@gmail.com, user@yahoo.in, user@outlook.com, user@domain.com, user@domain.in, user@domain.co.in, user@domain.org, user@domain.net, user@domain.edu, user@domain.edu.in, user@domain.gov.in, user@domain.info, user@domain.biz, user@domain.co.uk, user@domain.org.in | a@b, spaces, two @,
| VAL-05 | Aadhaar | 12 digits, valid checksum | 11 / 13 digits, letters, `000000000000`, starting 0/1 | P1 |
| VAL-06 | PIN code | 6 digits, not starting 0 | 5 digits, letters | P2 |
| VAL-07 | PAN / IFSC / GSTIN / bank account | Official format | Wrong format, wrong length | P2 |
| VAL-08 | Date of birth | Past date in allowed age range for the class | Future, today, age too high / low for the class | P1 |
| VAL-09 | Business date (entry, receipt, invoice, follow-up) | Allowed window for that date's meaning | Far past / future; next follow-up before today; receipt date in future | P1 |
| VAL-10 | Date range (from / to) | From ≤ To | From > To; range too large if limited | P2 |
| VAL-11 | Amount | 0–max, 2 decimals | Negative, letters, 3+ decimals, huge numbers | P1 |
| VAL-12 | Percentage | 0–100, decimals if allowed | Negative, > 100 | P1 |
| VAL-13 | Whole number (count, order, roll no) | Allowed range | 0 or negative if not allowed, decimals | P2 |
| VAL-14 | Dropdown | Value from the list | Empty when required; value not in list (send via API) | P1 |
| VAL-15 | Checkbox / flag | true / false | Other values via API | P3 |
| VAL-16 | OTP | Exact digits | Wrong length, letters | P1 |
| VAL-17 | Password | Policy (length, mix) | Weak, same as user name | P1 |
| VAL-18 | URL | https URL | `javascript:` and other schemes | P2 |
| VAL-19 | Code / short name | Allowed chars, unique | Duplicate, spaces if not allowed | P2 |

### 5.2 Form behaviour

| ID | Check | Expected | Pri |
|----|-------|----------|-----|
| VAL-20 | Required fields | Blank submit shows a message per field; nothing sent to API | P1 |
| VAL-21 | Server model validation | Same bad values sent directly to API → 400 with field messages | P1 |
| VAL-22 | Leading / trailing spaces | Trimmed before save; only-spaces = blank | P2 |
| VAL-23 | Max length | UI `maxlength` = API rule = DB column size | P2 |
| VAL-24 | Dependent fields | Cheque mode needs cheque no/date/bank; "other" option needs text; RTE / special needs flags need their fields | P1 |
| VAL-25 | Cross-field rules | DOB vs class age; to-date ≥ from-date; paid ≤ payable | P1 |
| VAL-26 | Duplicate business record | Same person / same data entered again → blocked or warned (rule per module) | P1 |
| VAL-27 | Cascading dropdowns | Change parent (state → city, class → section) clears and reloads child | P2 |
| VAL-28 | Same message UI and API | Same rule gives the same meaning of message | P3 |

---

## 6. Form UI behaviour — `UI` (tag `FORM`, `ALL`)

| ID | Check | Expected | Pri |
|----|-------|----------|-----|
| UI-01 | Page load | Loads for allowed roles; dropdowns filled; no browser console error | P1 |
| UI-02 | Double click / double Enter on Save | One request: button disabled with a loading / saving flag until reply | P1 |
| UI-03 | Success message | Shown only when API says success; shows the new number / id if one is made | P1 |
| UI-04 | Failure message | Every API failure code shows its own correct message (not "already exists" for every failure) | P1 |
| UI-05 | No raw error | Network / server error shows a friendly message, never exception text | P2 |
| UI-06 | Confirm dialogs | For save / delete / cancel where the module expects it; Cancel really cancels | P2 |
| UI-07 | Reset / clear | Form fully clears after save or cancel; popup reopens empty | P2 |
| UI-08 | Edit mode | Existing values loaded correctly (dates, dropdowns, checkboxes) | P1 |
| UI-09 | Read-only mode | Locked records open read-only; save button disabled | P1 |
| UI-10 | Date input style | Every date input uses the `form-box-group static-label` wrapper | P3 |
| UI-11 | Loader | Shown on slow calls; screen not clickable twice | P3 |
| UI-12 | Responsive | Usable at 360 px, 768 px, 1366 px | P2 |
| UI-13 | Language | Labels from resource files; switching language works; Unicode shown correctly | P3 |
| UI-14 | Branch / session switch | Change session or branch, go back to the page → data reloads for the new one | P1 |
| UI-15 | Unsaved changes | Leaving a filled form warns if the module expects it | P3 |
| UI-16 | Keyboard | Tab order logical; Enter does not submit twice | P3 |
| UI-17 | Browser | Chrome, Edge, Firefox latest; mobile Chrome | P2 |

---

## 7. Lists, search and reports on screen — `GRID` (tag `GRID`, `REPORT`)

| ID | Check | Expected | Pri |
|----|-------|----------|-----|
| GRID-01 | Each filter alone | Correct rows | P1 |
| GRID-02 | Filters combined | Correct rows (AND) | P1 |
| GRID-03 | Partial / case-insensitive text search | Works as designed | P2 |
| GRID-04 | No result | "No records found"; no crash; API returns 200 with empty list | P1 |
| GRID-05 | First-row access | No crash when the code reads the first row of an empty list | P1 |
| GRID-06 | Sort | Each sortable column, both directions | P3 |
| GRID-07 | Paging | First, last, page size change; total count right | P2 |
| GRID-08 | Large data | 5,000+ rows load in < 3 s or are paged | P2 |
| GRID-09 | Branch / session | Only current branch and session rows | P1 |
| GRID-10 | Columns | No password, token, full Aadhaar or unneeded personal data | P1 |
| GRID-11 | Totals | Footer / summary totals = sum of rows = DB | P1 |
| GRID-12 | Action buttons per row | Shown/enabled by row status and role | P1 |
| GRID-13 | Refresh after action | Grid updates after save / edit / delete | P2 |

---

## 8. Edit, delete and status — `EDIT` (tags `EDIT`, `STATUS`)

### 8.1 Edit / delete

| ID | Check | Expected | Pri |
|----|-------|----------|-----|
| EDIT-01 | Update only what changed | Other columns / sections untouched | P1 |
| EDIT-02 | Edit record id of another branch | Rejected | P1 |
| EDIT-03 | Delete a record used elsewhere | Blocked with clear message (e.g. master used by transactions) | P1 |
| EDIT-04 | Soft delete | Row marked inactive; history kept; not shown in lists | P1 |
| EDIT-05 | Two users edit same record | Last save does not silently wipe the other (warn or merge rule) | P2 |
| EDIT-06 | Audit | Created by/date kept; updated by/date set; important changes logged | P2 |

### 8.2 Workflow status

| ID | Check | Expected | Pri |
|----|-------|----------|-----|
| STS-01 | Allowed moves only | Only valid status changes (e.g. cannot admit a cancelled / rejected record) | P1 |
| STS-02 | Invalid status value via API | 400 | P2 |
| STS-03 | Reason | Cancel / reject needs a reason; reason saved | P1 |
| STS-04 | History | Each change is a history row with user and time; original creator kept | P2 |
| STS-05 | Repeat action | Cancel / approve twice → second rejected | P1 |
| STS-06 | Lock after final status | Final record read-only in UI and API | P1 |

---

## 9. API contract — `API` (tag `ALL`)

| ID | Check | How | Expected | Pri |
|----|-------|-----|----------|-----|
| API-01 | Response shape | Every call | Always the project `ApiResponse<T>` (`Success`, `Code`, `Message`, `Data`) — not plain text, not anonymous object, not raw list | P2 |
| API-02 | Null / empty body | POST with no body / `{}` | 400, safe message — never 500 | P2 |
| API-03 | Missing required params | Leave out branch, session, id | 400 before the database is called | P2 |
| API-04 | Wrong types | Letters in number, bad date, negative id | 400 | P2 |
| API-05 | Success mapping | Force every result the SP can return (success, not found, duplicate, failure, blank, error text) | Only real success → `Success=true`; no "any text = success" logic | P1 |
| API-06 | Status codes | Each outcome | 200 / 201 / 400 / 401 / 403 / 404 / 409 / 429 / 500 used correctly | P3 |
| API-07 | Empty result | Valid query, no rows | 200, `Success=true`, empty list | P3 |
| API-08 | GET is read-only | Call a GET many times | Nothing changes in DB (no number used up, no insert) | P2 |
| API-09 | Same request twice | Repeat a create fast | One record or 409 | P1 |
| API-10 | Message text | Read every message | Correct for the action; same wording style | P3 |
| API-11 | Oversized request | 5 MB body, 10,000-char field | Rejected | P2 |
| API-12 | Extra / unknown fields | Send fields the API does not expect (e.g. `IsApproved=true`, amounts) | Ignored; server decides those values | P1 |
| API-13 | Old / unused endpoints | Find endpoints with no screen using them | Removed or protected; cannot bypass the current flow | P2 |
| API-14 | Swagger | Read docs | Correct names, groups, request/response models; not open to public in production | P3 |
| API-15 | Async | Code review | Async all the way; no `.Result` / `.Wait()` | P3 |

---

## 10. Error handling — `ERR` (tag `ALL`)

| ID | Check | How | Expected | Pri |
|----|-------|-----|----------|-----|
| ERR-01 | No internal details | Force DB error (DB down, bad parameter, constraint) | Fixed safe message; no exception text, SQL, stack trace, server path, connection string | P1 |
| ERR-02 | Service does not hide errors as data | Code review | Service throws / returns a failure code — never returns `"Error: …"` text as normal data | P1 |
| ERR-03 | UI never shows exception text | Force error on every action | Friendly message only | P2 |
| ERR-04 | Partial failure | Fail the 2nd step of a multi-step save | Nothing half-saved; error shown (see §14) | P1 |
| ERR-05 | Timeouts | Slow DB / external call | Clear message; no duplicate data on retry | P2 |

---

## 11. Logging and audit — `LOG` (tag `ALL`)

| ID | Check | Expected | Pri |
|----|-------|----------|-----|
| LOG-01 | Logger | Errors logged through the logging framework, not console prints | P2 |
| LOG-02 | No secrets in logs | No password, token, OTP, full Aadhaar, card / bank data | P1 |
| LOG-03 | Useful context | Log has action, user id, branch, correlation id — enough to trace | P3 |
| LOG-04 | Activity log | Important business actions (admit, fee paid, cancel, refund, approve) recorded with user and time | P2 |
| LOG-05 | Audit tables | Do not store passwords or old credentials | P1 |

---

## 12. Injection and browser security — `SEC-IN` (tag `ALL`)

| ID | Check | Input | Expected | Pri |
|----|-------|-------|----------|-----|
| SEC-IN-01 | SQL injection | `' OR 1=1 --`, `'; WAITFOR DELAY '0:0:5'--` in every text / search field | Treated as text; only parameters; no string-built SQL in C# or SP | P1 |
| SEC-IN-02 | Stored XSS | `<script>alert(1)</script>`, `<img src=x onerror=alert(1)>` in every text field | Shown as text on screens, popups, PDF, Excel, emails | P1 |
| SEC-IN-03 | Raw HTML rendering | Code review | No raw markup rendering of user data | P1 |
| SEC-IN-04 | Excel formula injection | `=HYPERLINK(...)`, `=1+1` in text, then export | Exported as text | P2 |
| SEC-IN-05 | Open redirect | Change any return / redirect URL parameter | Only own domains | P1 |
| SEC-IN-06 | CORS | Call API from an unknown origin | Blocked | P2 |
| SEC-IN-07 | HTTPS / headers | Check responses | HTTPS only; no-store on personal-data responses | P2 |
| SEC-IN-08 | Secrets in code | Search repo | No passwords, keys, connection strings, gateway salts committed | P1 |

---

## 13. Database rules — `DB` (tags `ALL`, `FORM`, `EDIT`)

| ID | Check | How | Expected | Pri |
|----|-------|-----|----------|-----|
| DB-01 | Branch filter | Read every SP the item uses | Reads and updates filter by group + branch | P1 |
| DB-02 | Session filter | Read SP | Session data filtered by session; "current session" lookups also branch-filtered | P1 |
| DB-03 | Parameters only | Read SP and any inline SQL | No concatenated dynamic SQL; dynamic SQL only via `sp_executesql` with parameters | P1 |
| DB-04 | Named columns | Read SP / inline SQL | No `SELECT *` | P3 |
| DB-05 | Duplicate check | Insert same business row twice | `IF NOT EXISTS` / unique constraint blocks it | P1 |
| DB-06 | Return codes | Read SP | Every outcome returns a clear code / output that the API maps | P2 |
| DB-07 | Soft delete | Delete action | Flag change, not hard delete (especially financial and student data) | P1 |
| DB-08 | Audit columns | Update | Created by/date unchanged; updated by/date set | P2 |
| DB-09 | `NOLOCK` | Read SP | Only in reports; never before a write or in number generation | P2 |
| DB-10 | Data types | Read table | Money `decimal(18,2)`; dates `date` / `datetime2`; no numbers stored as text | P1 |
| DB-11 | Keys and indexes | Check table | Primary key on every table; index on search / join columns; no duplicate indexes | P2 |
| DB-12 | Data counts | Read-only `COUNT` / `GROUP BY` queries | No duplicates, no orphan rows, no header/detail mismatch | P1 |

---

## 14. Transactions — `TXN` (tags `FORM`, `EDIT` with more than one write)

| ID | Check | How | Expected | Pri |
|----|-------|-----|----------|-----|
| TXN-01 | One unit | Read code / SP for multi-step saves (header + detail, student + login, receipt + ledger) | All steps in one transaction; `XACT_ABORT ON`; rollback + rethrow on error | P1 |
| TXN-02 | Forced failure | Make the last step fail on UAT | No rows from earlier steps remain | P1 |
| TXN-03 | Same connection | Code review | All steps use the same connection / transaction object | P1 |
| TXN-04 | No user wait inside | Code review | No SMS / email / external call inside the transaction (do it after commit) | P2 |

---

## 15. Number generation — `NUM` (tag `NUMBER`)

| ID | Check | How | Expected | Pri |
|----|-------|-----|----------|-----|
| NUM-01 | Unique under load | 20 parallel creates on a disposable copy | All numbers unique | P1 |
| NUM-02 | Locking | Read SP | Read + increment in one locked statement (`UPDLOCK, HOLDLOCK` or sequence) | P1 |
| NUM-03 | Unique index | Check table | Unique index on number per branch / session | P1 |
| NUM-04 | Format | Create records | Follows the active format (prefix, session, padding); changing format affects only new records | P2 |
| NUM-05 | No gaps from reads | Open the page / call GET many times | Counter does not move | P2 |
| NUM-06 | Rollback | Fail the save after number is taken | Rule for gaps is known and accepted | P3 |
| NUM-07 | Session / year reset | First record of a new session | Starts per the rule | P2 |

---

## 16. Money — `MONEY` (tag `MONEY`)

| ID | Check | How | Expected | Pri |
|----|-------|-----|----------|-----|
| MONEY-01 | Server decides amounts | Change fee amount, concession, late fee, previous balance, total in the request | Server re-reads them from template / ledger; only "amount paid now" comes from the user | P1 |
| MONEY-02 | Paid limits | Paid < 0; paid > payable | Rejected (over-payment only as advance if the rule allows) | P1 |
| MONEY-03 | Rounding | 12.5 %, ₹333.50, ₹0.005 | No truncation; one rounding rule in API and SP | P1 |
| MONEY-04 | Header = details | Read-only query | Receipt / invoice header totals = sum of detail rows | P1 |
| MONEY-05 | Balance | After payment | Dues = invoice − concession − paid; next screen shows the same | P1 |
| MONEY-06 | Payment mode | Cheque / DD / NEFT / UPI / card | Required reference fields checked on server; mode only from the master list | P1 |
| MONEY-07 | Transaction date | Future / old date | Only allowed window; back-dating needs permission | P1 |
| MONEY-08 | Cancel | Cancel a receipt / invoice | Reversed in dues and ledger; reason, user, date saved; cannot cancel twice; cannot cancel an invoice that has a receipt | P1 |
| MONEY-09 | Refund | Refund | Needs permission + OTP / approval; refund document created | P1 |
| MONEY-10 | Advance | Pay extra, use later | Advance stored and used once | P1 |
| MONEY-11 | Two cashiers at once | Same student, same dues, parallel | Only one payment clears the dues | P1 |
| MONEY-12 | Concession | Apply, approve, remove | Only approved concession used; exact value; removal restores dues | P1 |
| MONEY-13 | Period close | Change data of a closed period | Blocked | P2 |
| MONEY-14 | Display | All amounts | ₹ with 2 decimals; Indian grouping where used | P3 |
| MONEY-15 | Ledger | Running balance | Equals sum of invoices − receipts − concessions ± adjustments | P1 |

---

## 17. Print and export — `PRT` (tag `PRINT`, `REPORT`)

| ID | Check | Expected | Pri |
|----|-------|----------|-----|
| PRT-01 | Source of data | PDF / print is built from the saved DB record by id — never from screen values sent by the browser | P1 |
| PRT-02 | Same numbers | PDF / Excel amounts and counts = DB | P1 |
| PRT-03 | Access | Export API protected like the data it shows (login, role, branch) | P1 |
| PRT-04 | Personal data | Masked where the screen masks it | P1 |
| PRT-05 | Unicode | Hindi / special names print correctly | P2 |
| PRT-06 | Empty data | Clear message, no empty / broken file | P3 |
| PRT-07 | Large export | 1,000+ rows within 30 s; no timeout | P3 |
| PRT-08 | School header | Correct school / branch name, logo, address | P2 |

---

## 18. File upload / download — `FILE` (tag `UPLOAD`)

| ID | Check | Input | Expected | Pri |
|----|-------|-------|----------|-----|
| FILE-01 | Type by content | `.exe` renamed `.jpg`; `.svg` with script; `.html` | Rejected — content (file signature) checked, not only extension | P1 |
| FILE-02 | Size | Above limit | Rejected with message | P2 |
| FILE-03 | Name / path | `../../x.jpg`, very long name, Unicode name | Saved with a generated safe name | P1 |
| FILE-04 | Storage | Where saved | Not directly executable; private files not served publicly without a check | P1 |
| FILE-05 | Download access | Download another branch's / student's file by URL or id | Blocked | P1 |
| FILE-06 | Replace / remove | Upload new, remove | Old file removed or kept per rule; placeholder shown | P3 |
| FILE-07 | UI really uploads | Pick file → upload | File reaches server (no unfinished handler) | P1 |

---

## 19. Notifications — `NOTIF` (tag `NOTIFY`)

| ID | Check | Expected | Pri |
|----|-------|----------|-----|
| NOTIF-01 | Right person | Sent only to the contact on file, not one typed in the request | P1 |
| NOTIF-02 | Content | Correct name, amount, number; no password / full Aadhaar | P1 |
| NOTIF-03 | Failure | SMS / email failure does not undo the saved business action; failure reported | P2 |
| NOTIF-04 | Repeat | Resend limit; no spam on double click | P2 |
| NOTIF-05 | OTP | 6 digits, expires, single use, limited tries, not returned in API response or logs | P1 |
| NOTIF-06 | Templates | Approved template text; Unicode works | P3 |

---

## 20. Public endpoints — `PUB` (tag `PUBLIC`, `PAYMENT`)

| ID | Check | How | Expected | Pri |
|----|-------|-----|----------|-----|
| PUB-01 | Works without login | Private browser window | Page and its dropdowns load; nothing depends on login session storage or protected APIs | P1 |
| PUB-02 | School chosen safely | Change school / branch code in the request | Rejected or mapped by a signed link / known code only | P1 |
| PUB-03 | Captcha | Call API without captcha token | Rejected — captcha checked on server | P1 |
| PUB-04 | Rate limit | 50 requests / minute from one IP; normal users from other IPs at same time | Only that IP limited (per-IP limit, real client IP behind proxy); others not blocked | P1 |
| PUB-05 | Minimal response | Read response | Only the reference number / status — no internal ids or other people's data | P1 |
| PUB-06 | Duplicate submit | Same data twice | Blocked or flagged | P2 |
| PUB-07 | Same rules as staff screens | Validation and per-school rules | Same validation; correct school's rules (nothing hard-coded for one school) | P1 |

---

## 21. Payment gateway — `PAY` (tag `PAYMENT`)

| ID | Check | Expected | Pri |
|----|-------|----------|-----|
| PAY-01 | Signature | Callback / webhook signature or checksum verified on server; bad one → rejected | P1 |
| PAY-02 | Amount match | Gateway amount and order id must match the saved order | P1 |
| PAY-03 | Once only | Same success callback / webhook twice → one receipt | P1 |
| PAY-04 | Status | Success → receipt; failure / cancel / pending → no receipt, dues unchanged | P1 |
| PAY-05 | Verify call | Status checked with gateway server-to-server before marking paid | P1 |
| PAY-06 | Late webhook | Webhook after user closed browser still completes the payment | P1 |
| PAY-07 | Return URL | Cannot redirect to an outside site | P1 |
| PAY-08 | Keys | Gateway keys only in configuration / secret store; one settings source for all gateways | P1 |
| PAY-09 | Reconciliation | Daily gateway report = receipts in DB | P2 |

---

## 22. Performance and concurrency — `PERF` (tag `ALL`)

| ID | Check | Expected | Pri |
|----|-------|----------|-----|
| PERF-01 | Page load | < 3 s on UAT | P2 |
| PERF-02 | Save | < 2 s normal | P3 |
| PERF-03 | Parallel same action | Two users save the same thing at the same moment → one result, no duplicates | P1 |
| PERF-04 | Rate limiter | Normal users never get 429 in normal work | P2 |
| PERF-05 | Query plan | Large searches use indexes; no full scans on big tables | P3 |
| PERF-06 | Connections | Connections opened with `using` and closed | P2 |

---

## 23. Personal data (DPDP) — `PII` (tag `PII`)

| ID | Check | Expected | Pri |
|----|-------|----------|-----|
| PII-01 | Masking | Aadhaar shows only last 4 digits; mobile masked where not needed | P1 |
| PII-02 | Need to know | Sensitive fields (health, income, Aadhaar, photo) only for permitted roles — checked on server | P1 |
| PII-03 | Response size | API returns only fields the screen uses | P1 |
| PII-04 | Caching | `no-store` on sensitive responses | P2 |
| PII-05 | Export | Sensitive data in export only for permitted roles | P1 |
| PII-06 | Passwords | Unique random first password; salted one-way hash; never in response, log or audit table | P1 |
| PII-07 | Consent / purpose | Data collected only for stated purpose (per module) | P3 |

---

## 24. Calls to other systems — `EXT` (tag `EXTERNAL`)

| ID | Check | Expected | Pri |
|----|-------|----------|-----|
| EXT-01 | Where the call lives | In a dedicated API client / service — not in controller, repository or DB class | P2 |
| EXT-02 | HttpClient | From `IHttpClientFactory`; base URL from configuration | P2 |
| EXT-03 | Failure | Timeout, 500, bad JSON handled; user gets a clear message | P1 |
| EXT-04 | Status check | HTTP status checked before reading the body | P2 |
| EXT-05 | Logs | Request / response logged without tokens or personal data | P1 |
| EXT-06 | Approval | No new third-party service or package without approval | P1 |

---

## 25. Schema changes — `SCH` (tag `SCHEMA`)

| ID | Check | Expected | Pri |
|----|-------|----------|-----|
| SCH-01 | Script | Change script saved in the project; can run twice safely (`IF NOT EXISTS`) | P1 |
| SCH-02 | Rollback | Rollback script / steps written | P1 |
| SCH-03 | No destructive change | No drop of table / column without approval; existing data kept | P1 |
| SCH-04 | Callers | Every caller of a changed SP checked; old behaviour kept unless asked | P1 |
| SCH-05 | Keys / indexes | New table has primary key; indexes justified; existing indexes reviewed | P2 |
| SCH-06 | Naming | Follows existing prefixes and naming | P3 |

---

## 26. Dashboards and reports — `RPT` (tag `REPORT`)

| ID | Check | Expected | Pri |
|----|-------|----------|-----|
| RPT-01 | Numbers | Every card / chart value = a DB query for the same filters | P1 |
| RPT-02 | Filters | Session, branch, date range applied to every number | P1 |
| RPT-03 | Drill-down | Count on card = rows in the drill-down list | P2 |
| RPT-04 | Role | Report visible only to allowed roles | P1 |

---

## 27. Regression (run before every release) — `REG`

| ID | Flow | Pass when |
|----|------|-----------|
| REG-01 | Login, refresh, logout | §3 passes |
| REG-02 | Menu for each role | §4 SEC-02 passes |
| REG-03 | Dashboard | §26 passes for current session |
| REG-04 | Session / branch switch | UI-14 passes on main pages |
| REG-05 | Each module's main flow | Every P1 business test in [Modules/](Modules/) passes |
| REG-06 | Money | §16 P1 checks pass |
| REG-07 | Print / export | §17 P1 checks pass |
| REG-08 | Public pages and payment | §20, §21 pass |
| REG-09 | Build | Solution builds with 0 errors; automated tests pass |

---

## 28. Release exit criteria

| Criterion |
|-----------|
| All P1 checks pass for every item in scope (by its tags) |
| No open Critical or High defect |
| Module P1 business tests pass |
| Regression §27 passes |
| Test report filled from the template, with verdict |
