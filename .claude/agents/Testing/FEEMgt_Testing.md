# Fee — Business Tests

Only fee business rules are here. Security, validation, grid, API, DB, transaction, number, money (§16), print, notification, public-page and payment-gateway checks come from [COMMON_TEST_PLAN.md](../COMMON_TEST_PLAN.md) — run them for every fee screen and API by its tags. **Every fee item has the `MONEY` tag.**

No page, API or SP name is written here, so new fee screens or services are covered without changing this file.

## 1. Flow

```
Masters (heads, template, periods, concession, bank, cheque, payment mode, transport slabs)
  → Mapping (template ↔ class, student ↔ period type / transport / concession)
  → Invoice / challan generation (monthly, misc, transport)
  → Collection (counter / online) → Receipt
  → Edit / cancel / refund / cheque bounce / advance adjustment
  → Ledger, dues, collection reports
```

## 2. Masters

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| FEE-01 | Fee head add / edit / deactivate | Saved; duplicate name in branch blocked | P1 |
| FEE-02 | Fee head used in invoices | Cannot be deleted; deactivate only | P1 |
| FEE-03 | Head per session / admission heads | Only active heads for the session appear in templates / admission | P2 |
| FEE-04 | Fee template | Heads, amounts, periods saved; total correct | P1 |
| FEE-05 | Template edit after invoices exist | Issued invoices unchanged; change applies only to new invoices (or blocked) | P1 |
| FEE-06 | Collection periods / months | Order correct; no overlap; months 1–12 | P2 |
| FEE-07 | Concession master | Percent 0–100 or fixed amount ≥ 0; approval rule set | P1 |
| FEE-08 | Bank, bank account, cheque book, cheque type, payment mode, society | Formats valid; inactive ones not offered at collection | P2 |
| FEE-09 | Transport slabs | Distance slabs do not overlap; amount per slab correct | P2 |

## 3. Mapping

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| FEE-10 | Map template to class | One active template per class / session (or as per rule) | P1 |
| FEE-11 | Unmap / remap when invoices exist | Blocked or only future periods change | P1 |
| FEE-12 | Student period type (monthly, quarterly …) | Invoices follow the student's period type | P1 |
| FEE-13 | Transport mapping | Transport fee only for mapped months; change of stop changes future months only | P1 |
| FEE-14 | Student concession | Map → approve → apply; unapproved not applied; unmap restores dues of unpaid invoices | P1 |
| FEE-15 | Head-wise concession | Only selected heads reduced | P1 |
| FEE-16 | Concession on promotion | Carried forward only as per rule | P2 |

## 4. Invoice / challan

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| FEE-20 | Generate for class + period | One invoice per student per period | P1 |
| FEE-21 | Generate same period again | No duplicates | P1 |
| FEE-22 | Amounts | From template, concession, transport, previous balance, late fee — calculated on server | P1 |
| FEE-23 | Misc invoice (with / without template) | Only selected students and heads | P2 |
| FEE-24 | Add / remove head on an invoice | Allowed only if unpaid; totals recalculated | P1 |
| FEE-25 | Apply / remove concession on invoice | Exact value; no truncation | P1 |
| FEE-26 | Cancel invoice | Only if no receipt; reason saved | P1 |
| FEE-27 | Invoice preview / print | Same as saved invoice | P2 |
| FEE-28 | Mid-session joiner / leaver | Invoices only for months in school | P2 |

## 5. Collection and receipt

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| FEE-30 | Find student | Dues show heads, months, previous balance, late fee, advance | P1 |
| FEE-31 | Full payment (cash) | Receipt number; dues become 0; ledger row | P1 |
| FEE-32 | Partial payment / part-paid month | Balance carried; part-paid months shown next time | P1 |
| FEE-33 | Over-payment | Only as advance; advance shown and used later | P1 |
| FEE-34 | Cheque / DD / NEFT / UPI | Reference fields required; cheque status pending until cleared (if rule) | P1 |
| FEE-35 | Receipt date | Allowed window only | P1 |
| FEE-36 | Late fee | Correct per rule and date; waiver only with permission | P2 |
| FEE-37 | Two cashiers, same student | Only one receipt clears the dues | P1 |
| FEE-38 | Receipt print / duplicate copy | From saved receipt; "duplicate" mark on reprint if rule | P1 |
| FEE-39 | Misc fee collection | Same rules as normal collection | P1 |

## 6. After the receipt

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| FEE-40 | Edit receipt | Only allowed fields; only permitted roles; audit kept | P1 |
| FEE-41 | Cancel — keep as advance | Receipt cancelled; amount becomes advance; reason, user, date saved | P1 |
| FEE-42 | Cancel — refund to parent | OTP to parent contact on file; refund receipt; mail / SMS after save | P1 |
| FEE-43 | Cancel same receipt twice | Blocked | P1 |
| FEE-44 | Cheque bounce | Receipt marked bounced; dues restored; bounce charge challan once | P1 |
| FEE-45 | Adjust advance | Advance used once; balance correct | P1 |
| FEE-46 | Adjustment receipt / journal voucher | Debits = credits; ledger updated | P2 |

## 7. Online payment

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| FEE-50 | Parent pays dues online | One receipt on verified success (common §21) | P1 |
| FEE-51 | Payment failed / cancelled / pending | No receipt; dues unchanged; pending resolved later by status check | P1 |
| FEE-52 | Optional fee (activity, trip …) | Only offered fees; correct student; receipt once | P1 |
| FEE-53 | Payment while cashier also collects same dues | Only one clears dues; the other becomes advance / refund as per rule | P1 |

## 8. Ledger and reports

| ID | Test | Expected | Pri |
|----|------|----------|-----|
| FEE-60 | Student ledger | Running balance = invoices − receipts − concessions ± adjustments | P1 |
| FEE-61 | Head-wise ledger | Head totals = invoice / receipt details | P1 |
| FEE-62 | Dues report | Equals sum of unpaid invoice balances | P1 |
| FEE-63 | Collection report (day / mode / user / head) | Equals receipts for the filters; cancelled excluded or shown separately | P1 |
| FEE-64 | Cheque reports | Pending / cleared / bounced counts correct | P2 |
| FEE-65 | Student fee account (from student master) | Same numbers as ledger | P2 |

## 9. End-to-end

| ID | Journey | Check |
|----|---------|-------|
| FEE-E2E-01 | Template → class map → monthly invoice → collection → ledger | Ledger balance correct after each step |
| FEE-E2E-02 | Concession map → approve → invoice → receipt | Exact concession on both |
| FEE-E2E-03 | Cheque receipt → bounce → challan → re-pay | Dues restored then cleared |
| FEE-E2E-04 | Receipt → cancel with refund → refund receipt | One cancel; OTP verified; documents = DB |
| FEE-E2E-05 | Online payment → webhook → receipt | One receipt; amount verified |
| FEE-E2E-06 | New admission → first collection | Dues = invoice − paid at admission |
| FEE-E2E-07 | Promotion → next session invoices | New class template; previous balance carried |
