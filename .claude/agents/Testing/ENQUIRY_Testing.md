# Enquiry — Business Tests

Only enquiry business rules are here. Security, validation, grid, API, DB, print and other common checks come from [COMMON_TEST_PLAN.md](../COMMON_TEST_PLAN.md) — run them for every enquiry screen and API by its tags (`FORM`, `GRID`, `EDIT`, `STATUS`, `NUMBER`, `PII`, `PRINT`, `REPORT`, `NOTIFY`).

No page, API or SP name is written here, so new enquiry screens or services are covered without changing this file.

## 1. Flow

```
Source of enquiry master → New enquiry → Follow-ups → Search / summary / export → Convert to registration
```

## 2. Masters (source of enquiry and similar lists)

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| ENQ-01 | Add, edit, deactivate a source | Saved; inactive source not offered in new enquiries | P2 |
| ENQ-02 | Duplicate source name in same branch | Blocked | P2 |
| ENQ-03 | Delete a source used by enquiries | Blocked or soft delete; old enquiries still show it | P2 |

## 3. New / edit enquiry

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| ENQ-10 | Save with all required data (child name, parent name, mobile, gender, class, enquiry date, address) | Enquiry number shown; row in list | P1 |
| ENQ-11 | Enquiry number | Unique per branch / session; format correct (common §15) | P1 |
| ENQ-12 | Enquiry date | Not in future; old date only if allowed | P2 |
| ENQ-13 | Child DOB | Not future; age fits selected class | P2 |
| ENQ-14 | Class | Only classes offered in the selected session | P2 |
| ENQ-15 | Same child + mobile again in same session | Warned or blocked (as per school rule) | P2 |
| ENQ-16 | Edit enquiry | Changes saved; enquiry number and created by/date unchanged | P1 |
| ENQ-17 | Online / walk-in / phone type | Stored and filterable | P3 |
| ENQ-18 | Edit an enquiry already converted to registration | Read-only on screen and rejected by API | P1 |

## 4. Follow-up

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| ENQ-20 | Add follow-up (status, remarks, interaction mode, next action) | Saved in history with user and time; enquiry's latest status / next date updated | P1 |
| ENQ-21 | Next follow-up date / reminder | Not before today | P2 |
| ENQ-22 | History order | Newest first; earlier rows unchanged | P2 |
| ENQ-23 | "Never call" | Enquiry removed from call lists / reminders | P3 |
| ENQ-24 | Follow-up on converted or closed enquiry | Blocked | P1 |
| ENQ-25 | Follow-up for unknown / other-branch enquiry via API | Rejected | P1 |
| ENQ-26 | Reminder | Reminder shows to the right user on the right date | P3 |

## 5. Search, summary, export

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| ENQ-30 | Filters: class, date range (enquiry / follow-up date), status, applied from, name, mobile, registration no, source | Correct rows | P1 |
| ENQ-31 | Summary counts (by class / source / status) | Equal to list rows for same filters | P1 |
| ENQ-32 | Excel list and summary | Same rows and totals as screen | P2 |
| ENQ-33 | Enquiry dashboard cards | Equal to DB counts for the session | P2 |

## 6. Convert to registration

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| ENQ-40 | Start registration from an enquiry | Registration form prefilled: child name, DOB, class, gender, father, mother, **mobile in the right parent field**, email, alternate number, address, source | P1 |
| ENQ-41 | After registration saved | Enquiry shows registration number; becomes read-only; follow-up disabled | P1 |
| ENQ-42 | Convert same enquiry twice | Second blocked | P1 |
| ENQ-43 | Registration cancelled later | Enquiry status follows the school rule (stays converted or reopens) | P3 |

## 7. End-to-end

| ID | Journey | Check |
|----|---------|-------|
| ENQ-E2E-01 | Enquiry → follow-ups → registration → admission → first fee | Each step linked to the original enquiry; counts on enquiry dashboard move correctly |
