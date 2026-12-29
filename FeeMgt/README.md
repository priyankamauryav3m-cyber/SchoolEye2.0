# SchoolEye FeeMgt: four-ledger fee accounting (ASP.NET Core API + Blazor Server + SQL Server)

The solution implements the approved transaction matrix: challan creation, amendment and cancellation, receipt creation, receipt correction and reallocation, advance creation and application, advance transfer, refunds, gateway settlement and cheque clearance, plus an admin dashboard, all four ledgers, reconciliation and an audit trail.

Every posting writes the **fee-head ledger, student ledger, advance ledger and GL** for one `FinancialEventId` inside one SQL transaction. Each posting is idempotent and is checked by the database triggers in script 01.

## Solution layout (SchoolEye layering)

| Project | Role |
|---|---|
| `FeeMgt.DomainModel` | DTOs, request models (DataAnnotations), `ApiResponse<T>`, `PostingResult` |
| `FeeMgt.ApplicationInterface` | Repository and service interfaces, `ICurrentUser` |
| `FeeMgt.Infrastructure` | Dapper repositories (one method per stored procedure), services, maker-checker dispatch |
| `FeeMgt.ServerWebAPI` | Controllers (`[Authorize]` on all), bearer-token login, tenant from token claims |
| `FeeMgt.ServerWebUI` | Blazor Server (InteractiveServer, prerender off), QuickGrid, SweetAlert2, Bootstrap. One design for every page: `wwwroot/app.css` plus `Components/Shared` (`PageHeading`, `FilterBar`, `KpiCard`, `StatusBadge`, `EmptyState`). Add menu pages in `Services/NavMap.cs` |
| `database/` | SQL scripts 01–15 (13 = one SELECT per report: dues, receiving, advance, ledger; 14 = DEV test data for Aman, Sonali, Suraj, run once after the latest 05 and 06; 15 = DEV test data: Sonali, 1000 challan + 500 receipt on each of 19, 20, 21 Dec 2026, run once after 14) |

Request flow: Controller → Service → Repository → Dapper → `Usp_FEE_*` stored procedure. The API Gateway project is not included because the UI calls the API directly. Put the gateway in front if your deployment uses one.

## Setup

1. **Database**: in SQL Server 2019+ (compatibility level 130+ for `OPENJSON`), run the scripts in order on the SchoolEye database:
   `01_FeeMgt_Ledger_Schema` → `02_FeeMgt_Sample_Data` (optional demo lifecycle) → `03_FeeMgt_Verification` (optional; every test should say PASS) → `04_FeeMgt_App_Additions` → `08_FeeMgt_Receipt_Cancel_Edit` → `05_FeeMgt_Posting_Procedures` → `06_FeeMgt_Query_Procedures`. Script 08 must run before 05 and 06.
   **Fee details report**: run `12_FeeMgt_Fee_Position_Report` (procedure `Usp_FEE_GetFeePositionReport`). For test data, run `07_FeeMgt_Reset_Transactions`, then `11_FeeMgt_Report_Test_Data`. Script 11 posts a full April to December 2026 lifecycle for student S1804260001 through the posting procedures.
   **Upgrading an existing database**: run only `08` → `05` → `06`, then restart the API. Do not re-run 04, it adds the demo students again.
   Script 04 seeds the fee heads, GL accounts, posting periods Apr-2026 to Mar-2027 for group 18 / branch 4, and six demo students.
2. **API**: set `ConnectionStrings:SchoolEyeDb` in `src/FeeMgt.ServerWebAPI/appsettings.json`. Then run `dotnet run --project src/FeeMgt.ServerWebAPI --launch-profile https`. The API listens on https://localhost:7036, and Swagger is at /swagger in Development.
3. **UI**: `dotnet run --project src/FeeMgt.ServerWebUI --launch-profile https`, then open https://localhost:7000. `Api:BaseUrl` must point at the API.

### Development logins (group 18, branch 4, session 2026-2027)

| User | Password | Roles |
|---|---|---|
| `admin` | `Admin@123` | Admin, Approver, Maker |
| `clerk` | `Clerk@123` | Maker |
| `accounts` | `Accounts@123` | Approver, Maker |

The logins are stored as PBKDF2 hashes in `appsettings.Development.json` only. Try maker-checker this way: sign in as `clerk` and cancel a challan, then sign in as `accounts` and approve it from **Approvals**. Nobody can approve their own request; both the API and the database refuse it.

## Pages

Dashboard · Students (search, account with challans/receipts/lots/statement/refunds) · Collect fee · New challan · Challans · Challan detail (amend, cancel, reopen) · Receipts · Receipt detail (edit amount / fee heads, correct details, reallocate, cancel) · Advance (lots, adjustments + reversal, transfers) · Apply advance · Transfer advance · Refunds (request, approve/reject, pay) · Approvals · Fee-head / student / advance ledgers · General ledger + trial balance · Reconciliation · Settlement & cheque clearance · Audit trail + event detail (all four ledgers side by side) · Posting periods.

## Which actions need an approver

| Posts immediately | Goes to the approval queue |
|---|---|
| New challan, new receipt, receipt metadata (remark, instrument ref, UTR), refund request | Challan amendment, challan cancellation, reopening a cancelled challan, receipt mode / date / party / amount / dishonour, receipt edit (fee heads and amount), receipt cancellation, reallocation, advance application and its reversal, advance transfer |
| Approver/Admin only: refund approve/reject/pay, gateway settlement, cheque clearance | Admin only: open/close posting periods |

## Receipt cancellation and receipt edit

- **Cancel**: the full current amount is returned from the account that holds it (cash, bank, gateway or cheque clearing). Unused advance from the receipt is removed, and every challan it paid, directly or through an advance adjustment, is due again. This also follows advance transferred to another student. The receipt stays on record with amount 0, status CANCELLED and an `RCN/...` number, and cannot be reopened.
- **Cancelled challans**: if the receipt had paid a challan that was cancelled later, cancelling the receipt also reopens that challan and its full demand is due again. The cancel screen lists these challans ticked; untick any that should stay cancelled. A challan whose head and month is already charged by another active challan is not ticked, because that would charge the fee twice.
- **Reopen challan** (challan detail page) does the same for one cancelled challan, for example when its receipt was cancelled earlier.
- **Edit**: fee heads can be added, removed or changed and the amount raised or lowered in one posting. Freed money pays the added heads first; the rest becomes advance. A head that is on no challan can be added too: its demand is raised on a new MISC challan in the same posting. A removed head is due again unless "Remove fee also" is ticked; then the unpaid part comes off the challan (a challan left empty is cancelled).
- A return proof is required for a cancellation and whenever the amount changes. A receipt that was partly refunded cannot be cancelled; edit its amount down to the refunded part instead.

## Assumptions to confirm (also marked `ASSUMPTION` in code)

- **Authentication**: ASP.NET Core's built-in bearer tokens stand in for SchoolEye's JWT. To switch, replace `AddBearerToken` with `AddJwtBearer` in the API `Program.cs`. The rest of the code reads only these claims: NameIdentifier, Name, Role, `grp`, `brn` and `ses`.
- **Students**: `FEE_StudentDirectory` (script 04) stands in for the SchoolEye student master. Point the query procedures at the real table or view when you integrate.
- **Return codes**: 0 means success, 1 means a business rule refused the posting (HTTP 422, message shown to the user), and 2 means a system error (HTTP 500, nothing saved).
- GL account codes, reason codes and the auto-allocation order (oldest challan first, then head `DisplayOrder`, then month) are placeholders from the matrix questions Q-1 to Q-22.
- Lists load up to 1,000 rows and page in the browser with QuickGrid. Server-side paging parameters already exist on the procedures for larger volumes.

## What has and has not been verified

- `dotnet build` passes for both apps with zero errors and zero warnings. That build ran offline against compile-only stand-ins with the same signatures for Dapper, Microsoft.Data.SqlClient, QuickGrid, Blazored.SessionStorage and Swashbuckle. Your first `dotnet restore` downloads the real packages (versions are pinned in the .csproj files).
- Every repository call was checked against the stored-procedure parameter lists, and every procedure's INSERT/UPDATE columns against the schema. All `BEGIN/END`, `TRY/CATCH` and parenthesis pairs balance.
- Scripts 01, 04, 05, 06 and 08 were run on a SQL Server 2019 test database. Receipt cancellation, receipt edit, dishonour and amount reduction were tested there through the procedures and the API, with every reconciliation check clean. Scripts 02 and 03 were not part of that run.
