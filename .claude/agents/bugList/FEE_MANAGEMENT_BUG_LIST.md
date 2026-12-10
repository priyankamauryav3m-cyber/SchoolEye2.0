# SchoolEye 2.0 — Fee Management Bug List

| Item | Value |
|------|-------|
| Test plan followed | [FEEMgt_Testing.md](FEEMgt_Testing.md) (business tests) + [COMMON_TEST_PLAN.md](COMMON_TEST_PLAN.md) (all fee items carry `MONEY`; plus `ALL`, `FORM`, `EDIT`, `STATUS`, `NUMBER`, `PRINT`, `NOTIFY`, `PUBLIC`, `PAYMENT`) |
| Test date | 2026-12-08 |
| Code baseline | `master` @ `5fc14fe` |
| Database | `SchoolEyeV2` — read-only: SP text, indexes, `COUNT` queries. No data changed |
| Method | Code trace page → API → service → SP, plus DB inspection. **No browser run, no live API call** |
| Data volume | 2,005 invoices, 13,544 invoice lines, **2 receipts**, 0 concession mappings (test copy) |
| Depth | Deep: collection, receipt, cancel / refund, edit, advance / waive-off, concession approval, challan generation, online optional-fee payment. API scan only: masters and mapping |

**Verdict: NOT READY — 23 bugs: 5 Critical, 6 High, 9 Medium, 3 Low.**

## Items tested

| Layer | Item |
|-------|------|
| UI | `FinanceMNGT/FeeMNGTDetailsPages/FeeCollection.razor` |
| API | `StudentFeeController`, `StudentFeeReceiptController`, `StudentFeeInvoiceController`, `StudentMiscellaneousController`, all `FinanceManagement/Controllers/Masters/*`, `PaymentGateway/Controllers/PaytmController`, `PhonePeWebhookController` |
| Service | `Infrastructure/FinanceMNGT/FeeMNGT/StudentFeeService.cs`, `Infrastructure/OnlinePayment/OptionalFeePaymentService.cs` |
| DB | `V3M_FIN_InsertCounterReceiptDetails`, `V3M_FIN_GeneratedStudentCounterAdjustemntReceipt`, `V3M_FIN_InsertLateFeeForReceipt`, `V3M_FIN_UspAdjustAdvanceAmount`, `V3M_FIN_UspAdjustWaiveOffAmount`, `V3M_FIN_CancelStudentReceipt`, `V3M_FIN_EditStudentReceipt`, `USP_ManageConcessionApproval`, `Usp_GenerateStudentChallanForAllClassWithTemplate`, `V3M_FIN_Usp_GenerateStudentInvoiceWithTemplat`, `V3M_FIN_CompleteOptionalFeePayment`, `UspGenerateID`, `Usp_UpdateStudentKeyValues` |

---

## 1. Result per Business Test (FEEMgt_Testing.md)

| ID | Test | Result | Bug / note |
|----|------|--------|------------|
| FEE-01 … FEE-09 | Masters (heads, template, periods, concession, bank, cheque, payment mode, transport) | ⏳ | API scan only: no role check (BUG-API-03), raw `ex.Message` (BUG-API-04). Business rules not run |
| FEE-10 … FEE-13 | Template / period type / transport mapping | ⏳ | Not run |
| FEE-14 | Concession map → approve → apply | ❌ | BUG-DB-03 |
| FEE-15, FEE-16 | Head-wise concession; concession on promotion | ⏳ | Not run |
| FEE-20 | Generate for class + period | ⚠️ | BUG-DB-06 |
| FEE-21 | Generate same period again — no duplicates | ❌ | BUG-DB-05 |
| FEE-22 | Amounts calculated on server | ⚠️ | Invoice from template ✅; late fee and receipt head amounts from client (BUG-DB-08, BUG-DB-09) |
| FEE-23, FEE-24 | Misc invoice; add / remove head | ⏳ | Not run |
| FEE-25 | Concession exact value, no truncation | ⚠️ | Admission concession truncated (`AdmitChildService.cs:177`, Admission BUG-API-10); challan path not run |
| FEE-26 … FEE-28 | Cancel invoice; preview; mid-session | ⏳ | Not run |
| FEE-30 | Find student dues | ⏳ | Not run |
| FEE-31 | Full cash payment | ⚠️ | Receipt + ledger ✅; student advance balance overwritten (BUG-DB-01) |
| FEE-32 | Partial payment | ⏳ | Not run |
| FEE-33 | Over-payment only as advance | ❌ | BUG-DB-01 |
| FEE-34 | Cheque / NEFT reference required | ❌ | UI only; API / SP accept blanks (BUG-API-05) |
| FEE-35 | Receipt date window | ❌ | BUG-UI-01, BUG-DB-13 |
| FEE-36 | Late fee per rule; waiver only with permission | ❌ | BUG-DB-08 |
| FEE-37 | Two cashiers, same student | ❌ | BUG-DB-04 |
| FEE-38 | Receipt print from saved receipt | ✅ | `GenerateMultiReceiptPdf` reads header + detail from DB by `ReceiptId` |
| FEE-39 | Misc fee collection | ⏳ | Not run |
| FEE-40 | Edit receipt | ⚠️ | SP locks + `XACT_ABORT` ✅; no role check (BUG-API-03); re-uses counter SP (BUG-DB-01) |
| FEE-41 | Cancel — keep as advance | ✅ | One transaction, reversal ledger rows, reason / user saved |
| FEE-42 | Cancel — refund with OTP | ✅ | OTP SHA-256 hash, expiry, 5-attempt limit, contact on file, 30 s resend gap |
| FEE-43 | Cancel same receipt twice | ✅ (code) | Already-cancelled receipt rejected (`-1`) |
| FEE-44 | Cheque bounce | ⏳ | Not run |
| FEE-45 | Adjust advance | ❌ | BUG-DB-02, BUG-DB-07 |
| FEE-46 | Adjustment receipt / journal voucher | ⏳ | Not run |
| FEE-50 | Parent pays regular dues online | ➖ | Not built: online payment exists only for optional fee and summer activity |
| FEE-51 | Failed / cancelled / pending → no receipt | ✅ | Server-to-server status check before completing; fail SP |
| FEE-52 | Optional fee paid once | ✅ | Amount matched to order; conditional update + `@@ROWCOUNT` (idempotent) |
| FEE-53 | Online + cashier same dues | ➖ | Not built (see FEE-50) |
| FEE-60 … FEE-65 | Ledger, dues, collection, cheque reports | ⏳ | DB has only 2 receipts |
| FEE-E2E-01 … 07 | End-to-end journeys | ⏳ | Needs UAT |

**Totals:** 59 tests — ✅ 6 · ⚠️ 5 · ❌ 8 · ➖ 2 · ⏳ 38

---

## 2. Bug Summary

| Layer | Critical | High | Medium | Low | Total |
|-------|---------:|-----:|-------:|----:|------:|
| UI | 0 | 0 | 2 | 0 | 2 |
| API | 2 | 1 | 2 | 1 | 6 |
| DB | 3 | 5 | 5 | 2 | 15 |
| **Total** | **5** | **6** | **9** | **3** | **23** |

---

## 3. UI Bugs

| ID | Sev | Test | Exact problem | Location | Steps | Actual |
|----|-----|------|---------------|----------|-------|--------|
| BUG-UI-01 | Medium | FEE-35, MONEY-07 | Receipt date `InputDate` has no `min` / `max` | `FeeCollection.razor:155` | Select 01-01-2020 or 01-01-2030 → collect | Back-dated / future receipt saved |
| BUG-UI-02 | Medium | FEE-34, VAL-09 | NEFT / Cheque date `InputDate` has no `min` / `max` | `FeeCollection.razor:509` | Cheque date 01-01-1990 / 2035 | Accepted |

---

## 4. API Bugs

| ID | Sev | Test | Exact problem | Location | Steps | Actual |
|----|-----|------|---------------|----------|-------|--------|
| BUG-API-01 | **Critical** | AUTH-01, AUTH-02 | `[Authorize]` commented out on `StudentFeeController`; no fallback policy | `ServerWebAPI/FinanceManagement/Controllers/FinanceMNGT/StudentFeeController.cs:13` `//[Authorize]` | `POST api/StudentFee/AdjustStudentFeeCollection` and `api/StudentFee/AdjustAdvanceAmount` with **no token** | Fee receipt created, advance / waive-off applied without login. Also open: `GetStudentDetailsForFee`, `GetStudentFeeCollectionDues`, `GetStudentPartPaidMonths`, `GetStudentLedgerChallanMiniDetails`, `GetStudentChallan`, `GetStudentReceipts`, `GetStudentListForBalanceAdjustmentData` |
| BUG-API-02 | **Critical** | SEC-04, SEC-07 | `GroupCode`, `BranchCode`, `SessionId`, `StudentId`, `CreatedBy` / `CancelledBy` / `RequestedBy` taken from request body in every finance API; no finance controller reads the logged-in user (`HttpContext.Items["User"]` used nowhere under `FinanceManagement/` or `PaymentGateway/`) | All `FinanceManagement/Controllers/**` | Login Branch A → collect / cancel / view receipts with Branch B codes and ids; send any `CreatedBy` | Branch B data read and changed; any name saved as cashier |
| BUG-API-03 | High | SEC-01, FEE-40, FEE-36 | No role / permission check in any finance controller (no `V3MAdminOnly`, role or permission check found) | All `FinanceManagement/Controllers/**` | Teacher token → collect fee, edit / cancel receipt, waive off, approve concession, generate / cancel challans, edit fee masters | All allowed |
| BUG-API-04 | Medium | ERR-01 | Raw `ex.Message` returned to the client in ~100 places across 29 finance controllers; e.g. collection 500 returns `Message = ex.Message` (contains SP text "Receipt amount kisi fee head ke due amount se zyada hai…"); `ApplyStudentConcessionOnChallan` returns `ex.Message` and has no null check | `StudentFeeController.cs:179`; `StudentFeeInvoiceController.cs:515-534` (12 places in file); `ViewStudentController.cs` (15); `ConcessionController.cs` (7); `FeeCollectionPeriodConfigController.cs` (10); all `Masters/*Controller.cs` | Force a DB error / over-receive | SQL / SP / exception text shown to cashier |
| BUG-API-05 | Medium | FEE-34, MONEY-02, MONEY-06 | `AdjustStudentFeeCollection` checks amounts only against client fields (`AdjustAmount`, `Balance`); no server check of `ReceiptDate`, `PaymentMode` (free text), `ChequeNo` / `ChequeDate` / `ChequeBank`, `BankAccountId` | `StudentFeeController.cs:122-205` (`ValidateFeeCollectionAmounts`) | POST `PaymentMode="Cheque"` with empty cheque no; `ReceiptDate=2030-01-01`; `PaymentMode="xyz"` | Accepted |
| BUG-API-06 | Low | LOG-01 | Errors written with `Console.WriteLine($"Exception: {ex.Message}")` | `StudentFeeController.cs:242, 289, 334, 391, 450`; `StudentFeeService.cs` (catch blocks); `StudentFeeReceiptController.cs:549` and others | Force any error | Error text to stdout only |

---

## 5. DB Bugs

| ID | Sev | Test | Object | Exact problem | Evidence | Actual |
|----|-----|------|--------|---------------|----------|--------|
| BUG-DB-01 | **Critical** | FEE-31, FEE-33, MONEY-01, MONEY-10 | `V3M_FIN_GeneratedStudentCounterAdjustemntReceipt` (called by `V3M_FIN_InsertCounterReceiptDetails`, also by Edit Receipt) | `UPDATE v3m_fin_Studentbalance SET Balance = @Balance` — student advance **overwritten** with the `Balance` sent by the browser; positive `@Balance` is set to 0 first | SP text | (a) Send `PaidAmount=100` for a ₹100 due with `Balance=-50000` → API check passes (no extra cash) → student gets ₹50,000 advance. (b) Any existing advance / carried dues in `V3M_Fin_StudentBalance` replaced on every receipt |
| BUG-DB-02 | **Critical** | FEE-45, SEC-04 | `V3M_FIN_UspAdjustAdvanceAmount`, `V3M_FIN_UspAdjustWaiveOffAmount` | Cursor reads `V3M_FIN_DetInvoice WHERE DetInvoiceId IN (@en_DetInvoiceId)` with **no** `StudentId`, `GroupCode`, `BranchCode` check | SP text | Student A's advance / approved waive-off marks student B's fee lines paid, in any branch (endpoint is also open without login — BUG-API-01) |
| BUG-DB-03 | **Critical** | FEE-14, STS-04, MONEY-12 | `USP_ManageConcessionApproval` | `UPDATE V3M_FIN_DetConcessionMapToStudent SET Status = 1 … WHERE ConcStudId = @ConcStudId` — no branch / student filter, no `Status = 0` check; overwrites `CreatedBy` and `CreatedDate`; returns `2` when no row exists; no check `ApproveBy <> CreatedBy` | SP text | Any branch's concession approved by id; rejected / approved one approved again; maker lost; "approved" for a missing id |
| BUG-DB-04 | High | FEE-37, MONEY-11, PERF-03 | `V3M_FIN_InsertCounterReceiptDetails` | Invoice lines matched, over-receive guard checked and `ReceivedAmt` updated in separate statements with no `UPDLOCK` / `HOLDLOCK` | SP text lines 140-183 | Two cashiers collecting the same month at the same moment both pass the guard → line received twice |
| BUG-DB-05 | High | FEE-21 | `V3M_FIN_Usp_GenerateStudentInvoiceWithTemplat` | Duplicate guard includes `InvType = @InvoiceTypeId`, so "Without Transport" (1) and "With Transport" (3) invoices are both created for the same student + period with the same fee heads | SP text line 108-111; data | Student 500, session 1043, periods 1–4: two live invoices each (e.g. period 1: ₹40,000 type 1 **and** ₹40,000 type 3) — tuition billed twice |
| BUG-DB-06 | High | FEE-20, TXN-01, ERR-04 | `V3M_FIN_Usp_GenerateStudentInvoiceWithTemplat`, `Usp_GenerateStudentChallanForAllClassWithTemplate` | Inner CATCH runs `IF XACT_STATE() <> 0 ROLLBACK` **and then an unconditional `ROLLBACK`** → error 3903 inside CATCH, so the error log `INSERT` and `RETURN -1` are not reached; outer batch loops periods × students with **no transaction and no TRY** | SP text (inner lines 223-235; outer lines 27-100); `Det_ExceptionDetails` | One failing student stops the batch midway: earlier students have invoices, later ones none. 3,060 exception rows in last 30 days with message `"0"` (2,988 `GenerateInvoice`, 72 `GenerateChallan`; last 2026-12-03) |
| BUG-DB-07 | High | FEE-45, MONEY-10 | `V3M_FIN_UspAdjustAdvanceAmount` | `@AdvAmount` never used (whole advance applied); lines with due ≤ 0 not skipped (else branch adds ≤ 0 to `ReceivedAmt`); `@AdvBalance` unset when no line matches → `Balance = -NULL`; CATCH swallows the error (no rethrow, `@AdvBalance = 0`); debug `SELECT` result sets left in | SP text | Amount typed by user ignored; advance can become NULL; on any SP error API still says "Advance adjusted successfully." |
| BUG-DB-08 | High | FEE-36, MONEY-01 | `V3M_FIN_InsertLateFeeForReceipt` | `IF @LateFeeFromUI > 0` the browser amount replaces the calculated late fee (lower or higher) | SP text lines 138-149 | Cashier sends ₹1 late fee instead of ₹500 — waiver without permission |
| BUG-DB-09 | Medium | FEE-22, MONEY-01 | `V3M_FIN_InsertCounterReceiptDetails` | Receipt detail `FeeHeadAmount` (`FeeHeadAmount - Deduction`) and `FeeHeadConcession` taken from the `@FeeHeadDetails` TVP sent by the browser | SP text lines 128-172 | Receipt shows head amount / concession that differ from the invoice |
| BUG-DB-10 | Medium | MONEY-03, MONEY-04 | `V3M_FIN_InsertCounterReceiptDetails`, `V3M_FIN_GeneratedStudentCounterAdjustemntReceipt` | Lines with no matching open invoice are dropped silently while receipt master `PaidAmount` = client total; `DECLARE @tmpPaidAmount decimal` (= `decimal(18,0)`) used for the student transaction | SP text | Receipt header paid ≠ sum of details; student transaction amount rounded to whole rupees (₹1,250.50 → ₹1,251) |
| BUG-DB-11 | Medium | MONEY-05 | `V3M_FIN_InsertCounterReceiptDetails` | Line status (`Amount - Concession - ReceivedAmt`) and invoice `Ch_Status` balance ignore `WaiveOff` | SP text lines 180, 196 | Line / invoice settled by waive-off + cash stays "part paid" (status 2) |
| BUG-DB-12 | Medium | NUM-02, NUM-03, DB-11 | `UspGenerateID` + `Usp_UpdateStudentKeyValues`; `V3M_FIN_StudentReceiptMaster`, `V3M_FIN_StudentReceiptDetail` | Receipt number read without lock, incremented in a separate call; receipt master and detail are **heaps** (no PK, no index, no unique `ReceiptNo`) | SP text; `sys.indexes` | Duplicate receipt numbers possible under parallel collection (0 today with 2 receipts) |
| BUG-DB-13 | Medium | FEE-35, EDIT-06 | `V3M_FIN_GeneratedStudentCounterAdjustemntReceipt` | Any `@ReceiptDate` accepted; receipt `CreatedDate` is written with `@ReceiptDate` | SP text (`INSERT … CreatedDate … VALUES (… @ReceiptDate …)`) | Back / future dated receipts; real entry time of the receipt lost |
| BUG-DB-14 | Low | DB-06, UI-05 | `V3M_FIN_InsertCounterReceiptDetails` | `THROW 50020, 'Receipt amount kisi fee head ke due amount se zyada hai (duplicate line?).'` reaches the cashier through `ex.Message` | SP text line 162; 1 occurrence logged 2026-11-20 | Non-English technical text on screen |
| BUG-DB-15 | Low | VAL-23 | `V3M_FIN_InsertCounterReceiptDetails`, `V3M_FIN_GeneratedStudentCounterAdjustemntReceipt` | `@CreatedBy VARCHAR(20)`, `@PaymentMode VARCHAR(10)` | SP header | User names > 20 chars cut on receipts; payment mode text > 10 chars cut |

---

## 6. Verified OK

| Area | Result |
|------|--------|
| `V3M_FIN_CancelStudentReceipt` | Branch-filtered; OTP SHA-256 hash, expiry, 5-attempt limit; one transaction; reversal ledger rows; keep-as-advance / refund settlement |
| `V3M_FIN_EditStudentReceipt` | `XACT_ABORT`; `UPDLOCK, HOLDLOCK` on the receipt |
| `V3M_FIN_InsertCounterReceiptDetails` | One transaction with `XACT_ABORT`; dues read from `Fn_GetStudentBalance`; lines limited to the student; over-receive guard; rethrows |
| Receipt / refund PDFs | Built from DB by `ReceiptId` |
| `CancelStudentReceipt`, `SendReceiptRefundOtp`, `GenerateReceiptChqBounceChallan` APIs | Input checks (reason required, ≤ 250 chars, 6-digit OTP, channel); OTP not returned in response |
| Online optional fee (Paytm / PhonePe) | Server-to-server status check; amount matched to order; idempotent completion; webhook body size limit; return URL protected with data-protection key; `no-store` headers |
| Data checks | Duplicate receipt / invoice numbers = 0; overpaid lines = 0; negative `ReceivedAmt` = 0; NULL student balance = 0; invoice header = detail = 0 mismatches |

---

## 7. Not Run (needs UAT)

| Item | Needs |
|------|-------|
| FEE-01 … FEE-16 masters and mapping business rules | UAT run per master page |
| FEE-23, 24, 26–28, 32, 39, 44, 46 | UAT run |
| FEE-60 … FEE-65 reports | Data with real receipts (DB has 2) |
| BUG-DB-04, BUG-DB-12 concurrency | Two parallel cashiers on a disposable DB copy |
| FEE-E2E-01 … 07 | Full journeys on UAT |
| Browser confirmation of every ❌ / ⚠️ above | UAT with Accountant, Teacher, other-branch and no-login calls |
