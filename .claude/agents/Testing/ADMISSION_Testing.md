# Admission — Business Tests

Only admission business rules are here. Security, validation, grid, API, DB, transaction, number, money, print, upload, public-page and personal-data checks come from [COMMON_TEST_PLAN.md](../COMMON_TEST_PLAN.md) — run them for every admission screen and API by its tags.

No page, API or SP name is written here, so new admission screens or services are covered without changing this file.

## 1. Flow

```
Registration (counter / online) → Documents → Application status → Merit / publish list
   → Admit (with admission fee) or Direct admission → Section / roll no → Student master → Promotion
```

## 2. Registration (counter)

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| ADM-01 | Save registration with child details | Registration number shown; status = registered | P1 |
| ADM-02 | Registration number | Unique per branch / session; follows the active format; old numbers unchanged after format change | P1 |
| ADM-03 | Child age vs class | Child outside class age range is blocked (or needs override with permission) | P1 |
| ADM-04 | Class / session | Only classes and sessions open for admission | P2 |
| ADM-05 | Duplicate registration | Same child + DOB + parent mobile in same session → blocked | P1 |
| ADM-06 | Sections saved separately (child, parents, family, address, other info, documents) | Saving one section does not change another | P1 |
| ADM-07 | Parents / guardian | At least one parent or guardian required; guardian fields required when no parent | P2 |
| ADM-08 | Address | "Same as permanent" copies values; state / city cascade; PIN valid | P2 |
| ADM-09 | Sibling | Link to existing student; link visible both ways; sibling concession offered later | P1 |
| ADM-10 | RTE / special needs / other flags | Extra fields required; student appears in related reports after admission | P2 |
| ADM-11 | Points / criteria | Total points calculated correctly | P2 |
| ADM-12 | Registration fee | Collected once; receipt created and printable; shown in registration receipts | P1 |
| ADM-13 | Save failure | Real failure message (not "already exists" for every failure) | P1 |

## 3. Online registration (public)

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| ADM-20 | Open without login | Form and lists load (common §20) | P1 |
| ADM-21 | Submit | Reference number only; record visible in the **correct school / branch** registration list | P1 |
| ADM-22 | Each school's rules | Each school uses its own rules / fields — nothing fixed to one school | P1 |
| ADM-23 | Same child twice | Second blocked | P2 |
| ADM-24 | Abuse | Captcha on server; per-IP limit; parents not blocked by others | P1 |

## 4. Documents

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| ADM-30 | Class document list | Shows documents required for the class | P2 |
| ADM-31 | Verify / take document | Status saved with user and date; one row per document | P1 |
| ADM-32 | Deactivate / return document | Status and history kept | P2 |
| ADM-33 | Mandatory documents missing | Admission blocked or warned as per rule | P2 |

## 5. Application status and lists

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| ADM-40 | Status change (shortlisted, approved, rejected, waiting) | Only allowed moves; history row; original creator kept | P1 |
| ADM-41 | Cancel registration | Reason required; status cancelled; cannot be admitted | P1 |
| ADM-42 | Cancel an admitted registration | Blocked | P1 |
| ADM-43 | Interaction / comments | Saved in history; earlier comments unchanged | P3 |
| ADM-44 | Merit / publish list | Correct order; the intended list chosen when several exist; no mobile / Aadhaar on public list | P2 |
| ADM-45 | SMS / message sent filter | Lists registrations that received messages | P3 |

## 6. Admit with admission fee

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| ADM-50 | Load approved registration | Child data and class fee template heads load | P1 |
| ADM-51 | Only approved registrations | Not-approved / cancelled / rejected cannot be admitted | P1 |
| ADM-52 | Fee heads | Same as class template for the session (amounts decided on server) | P1 |
| ADM-53 | Concession at admission (sibling, staff, RTE) | Exact value (e.g. 12.5 %, ₹333.50) on receipt and on future invoices | P1 |
| ADM-54 | Full / partial / zero payment | All allowed as per rule; balance goes to fee dues | P1 |
| ADM-55 | One save | Student, admission number, login, invoice, receipt, concession, status "admitted" — all saved together or none | P1 |
| ADM-56 | Admit same registration twice (two tabs / parallel) | Exactly one admission | P1 |
| ADM-57 | Admission number | Unique; opening the page does not use up a number | P1 |
| ADM-58 | Student login | Unique random first password; hashed; sent to parent safely; never shown in API response | P1 |
| ADM-59 | Admission receipt | Printed from saved receipt; same as DB | P1 |
| ADM-60 | Mid-session admission | Fee period starts from joining month | P2 |
| ADM-61 | Any older / alternate admit path | Cannot admit without the fee step if the school requires fee at admission | P1 |

## 7. Direct admission (without registration)

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| ADM-70 | Admit directly | Student + admission number + login in one save | P1 |
| ADM-71 | Failure in any step | Error shown; nothing saved; never "success" with error text | P1 |
| ADM-72 | Duplicate student (same name + DOB + parent mobile) | Warned / blocked | P2 |

## 8. After admission

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| ADM-80 | Section allocation | Student listed; class strength limit respected if set | P2 |
| ADM-81 | Roll numbers (school, board, registration numbers) | Unique in section / board; order rule followed | P2 |
| ADM-82 | Admission date correction | Only permitted roles; reason / audit kept | P2 |
| ADM-83 | Student photo | Uploads and shows; remove shows placeholder | P3 |
| ADM-84 | Sensitive details | Only permitted roles; masked elsewhere | P1 |

## 9. Student master

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| ADM-90 | Search by admission no / name / class / mobile | Correct rows | P1 |
| ADM-91 | Edit personal, parent, address, passport, visitor details | Each part saves on its own; admission number not editable | P1 |
| ADM-92 | Sibling add / remove | Linked both ways; student never deleted | P2 |
| ADM-93 | Documents handover / unmap | Status and audit kept | P2 |
| ADM-94 | Reports (sibling, RTE, special needs, absconding, birthday, class-gender) | Counts = DB for session | P2 |

## 10. Promotion

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| ADM-100 | Promote class-wise | Students move to next class in next session; failed / detained stay | P1 |
| ADM-101 | Carry forward | Concession, transport, sibling carried only as per rule | P1 |
| ADM-102 | Promote twice | Second blocked | P1 |
| ADM-103 | Old session | Previous session data and ledger unchanged | P1 |

## 11. End-to-end

| ID | Journey | Check |
|----|---------|-------|
| ADM-E2E-01 | Online registration → approve → admit with fee | Correct school; history; one admission; receipt = DB |
| ADM-E2E-02 | Counter registration → documents → admit → section → roll no → first fee collection | Dues = invoice − paid at admission |
| ADM-E2E-03 | Direct admission → section → fee | Invoice from joining month |
| ADM-E2E-04 | Admission → promotion → next session fee | Class and fee template of new class used |
