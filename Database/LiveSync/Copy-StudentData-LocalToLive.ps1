<#
============================================================================
 LOCAL -> LIVE : replace ALL student data on live with the local test data
 (500 admissions + 50 enquiry + 50 registration + ActivityLog, made on 2026-11-30)

 What it does on LIVE
   0. ActivityLog table / SPs missing on live -> runs ..\Admin\11_ActivityLog.sql (create only)
   1. Checks: both DBs reachable, every table exists on both, no live NOT NULL column missing
      in local, no FK from another table into these tables, no UserSid clash.
   2. -Commit only: backup of every affected table into schema [bak_yyyyMMdd_HHmm] on live
      (SELECT * INTO, data stays in the live DB).
   3. ONE transaction:
        - DELETE every row of the student tables (all branches, same list as
          ..\Local\TruncateAllStudentData_LOCAL_ONLY.sql)
        - DELETE student logins on live (MstUsers RoleId NULL + their MstUsersRights / MstUsers_PII)
        - copy local rows (same identity values) with SqlBulkCopy
        - copy local student logins (MstUsers RoleId NULL, MstUsersRights, MstUsers_PII)
        - MstIdGeneration: KeyValue of every Sid updated from local (Admission / Registration /
          Enquiry / Student no. counters)
        - FKs re-checked (WITH CHECK), row counts compared with local
      any error -> ROLLBACK, live unchanged.
   Without -Commit the transaction is always rolled back (dry run).

 Run (Windows PowerShell, from this folder):
   .\Copy-StudentData-LocalToLive.ps1                 # dry run, nothing saved
   .\Copy-StudentData-LocalToLive.ps1 -Commit         # backup + replace on live

 Passwords are asked at run time (not stored in this file).

 Rollback (after -Commit): rows of every table are in [bak_...] on live, e.g.
   DELETE FROM dbo.StudentMaster; SET IDENTITY_INSERT dbo.StudentMaster ON;
   INSERT INTO dbo.StudentMaster (<cols>) SELECT <cols> FROM [bak_...].StudentMaster; ...
 Ask before restoring; the script prints the backup schema name.
============================================================================
#>
[CmdletBinding()]
param(
    [string]$LocalServer = 'localhost\SQLEXPRESS01',
    [string]$LocalDatabase = 'SchoolEyeV2',
    [string]$LocalUser = 'sa',
    [string]$LiveServer = '103.25.175.221',
    [string]$LiveDatabase = 'SchoolEyeV2',
    [string]$LiveUser = 'sa',
    [switch]$Commit
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Data

# same list / order as ..\Local\TruncateAllStudentData_LOCAL_ONLY.sql
$Tables = @(
    'ENQ_FollowUpDetails', 'ENQ_EnquiryHistroy', 'ENQ_Enquiry',
    'ADM_AddressInformation', 'ADM_FamilyInfoDetails', 'ADM_InteractionComments', 'ADM_OtherInformation',
    'ADM_ParentDetails', 'ADM_PassportDetails', 'ADM_PublishListDetails', 'ADM_RegistrationPointDetails',
    'ADM_RegistrationReceipt', 'ADM_RegistrationStatus', 'ADM_StudentDocument', 'ADM_StudentDocumentHistory',
    'adm_studentregistrationSubject', 'ADM_StudentRegistrationSubjectMarks', 'MstAdmissionClassHistory', 'Adm_Registration',
    'StudentMaster', 'StudentMasterHistory', 'StudentParent', 'StudentParentHistory',
    'StudentAddress', 'StudentAddressHistory', 'StudentAdditionalInformation', 'StudentAdditionalInformationHistory',
    'StudentPassportDetails', 'StudentPassportDetailsHistory', 'StudentVisitorsDetails', 'StudentVisitorsDetailsHistory',
    'StudentJourney', 'Students', 'STU_ClassPromotion', 'STU_RollNoHistory', 'ATT_StudentAttendanceMaster',
    'MstStudentAlumniData', 'MstStudentAlumniDataHistory', 'V3M_StudentTCDetail', 'V3M_DIS_StudentIndiscipline',
    'V3M_CCE_OptionalSubjectStudent', 'EX_FeedBackSmsLink', 'TPT_FeeMonthConfig',
    'FEE_MiscellaneousReceipt', 'FEE_MiscellaneousChallan', 'FEE_AdjustmentReceipt', 'FEE_LedgerTransaction',
    'V3M_FIN_ReceiptRefundOtp', 'V3M_FIN_StudentChequeBounce', 'V3M_FIN_FeeHeadLedger', 'V3M_FIN_StudentReceiptDetail',
    'V3M_FIN_StudentReceiptMaster', 'V3M_FIN_DetInvoice', 'V3M_FIN_MstInvoice', 'V3M_FIN_MstStudentBankReceived',
    'V3M_FIN_Online_InitiateTransDetails', 'V3M_FIN_StudentLedger', 'V3M_Fin_StudentBalance', 'V3M_FIN_StudentLibilities',
    'V3M_Fin_StudentWaiveOff', 'V3M_FIN_AdvanceDonationWaiveOff', 'V3M_FIN_StudentBankAccount',
    'V3M_FIN_DetConcessionMapToStudent', 'V3M_FIN_DetConcessionMapToStudentHistory', 'V3M_FIN_DetFeeHeadMappedToStudent',
    'V3M_FIN_DetMapStudentFeeHeadConcession',
    'V3M_FIN_Online_SummerActivities_InitiateTransDetails', 'OtherActivities',
    'Alert_SmsEmailToBeSend', 'ActivityLog'
)
# student logins: only these rows of the user tables are replaced
$StudentUserFilter = 'RoleId IS NULL'
$UserTables = @('MstUsers', 'MstUsersRights', 'MstUsers_PII')

# password: environment variable (SE_LOCAL_PWD / SE_LIVE_PWD) if set, otherwise asked
function Read-Password([string]$Prompt, [string]$EnvName) {
    $fromEnv = [Environment]::GetEnvironmentVariable($EnvName)
    if ($fromEnv) { return $fromEnv }
    $secure = Read-Host -Prompt $Prompt -AsSecureString
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
}

function New-Connection([string]$Server, [string]$Database, [string]$User, [string]$Password) {
    $b = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
    $b['Data Source'] = $Server; $b['Initial Catalog'] = $Database
    $b['User ID'] = $User; $b['Password'] = $Password
    $b['TrustServerCertificate'] = $true; $b['Encrypt'] = $true; $b['Connect Timeout'] = 30
    $c = New-Object System.Data.SqlClient.SqlConnection $b.ConnectionString
    $c.Open(); $c
}

function Invoke-Sql($Conn, [string]$Sql, $Tran = $null, [hashtable]$Params = @{}) {
    $cmd = $Conn.CreateCommand(); $cmd.CommandText = $Sql; $cmd.CommandTimeout = 600
    if ($Tran) { $cmd.Transaction = $Tran }
    foreach ($k in $Params.Keys) { [void]$cmd.Parameters.AddWithValue($k, $Params[$k]) }
    $dt = New-Object System.Data.DataTable
    $r = $cmd.ExecuteReader(); try { $dt.Load($r) } finally { $r.Close() }
    , $dt
}

function Invoke-Exec($Conn, [string]$Sql, $Tran = $null) {
    $cmd = $Conn.CreateCommand(); $cmd.CommandText = $Sql; $cmd.CommandTimeout = 600
    if ($Tran) { $cmd.Transaction = $Tran }
    $cmd.ExecuteNonQuery()
}

function Invoke-Scalar($Conn, [string]$Sql, $Tran = $null, [hashtable]$Params = @{}) {
    $cmd = $Conn.CreateCommand(); $cmd.CommandText = $Sql; $cmd.CommandTimeout = 600
    if ($Tran) { $cmd.Transaction = $Tran }
    foreach ($k in $Params.Keys) { [void]$cmd.Parameters.AddWithValue($k, $Params[$k]) }
    $cmd.ExecuteScalar()
}

function Get-Columns($Conn, [string]$Table) {
    Invoke-Sql $Conn @"
SELECT c.name, c.is_nullable, c.is_identity, c.is_computed,
       CAST(CASE WHEN c.default_object_id <> 0 THEN 1 ELSE 0 END AS bit) AS has_default,
       t.name AS type_name
FROM sys.columns c JOIN sys.types t ON t.user_type_id = c.user_type_id
WHERE c.object_id = OBJECT_ID(@t) ORDER BY c.column_id
"@ -Params @{ '@t' = "dbo.$Table" }
}

function Copy-Rows($Source, $Target, $Tran, [string]$Table, [string]$Where, [bool]$KeepIdentity, $LiveCols, $LocalCols) {
    # columns on both sides (computed / timestamp skipped)
    $liveNames = @($LiveCols | Where-Object { -not $_.is_computed -and $_.type_name -ne 'timestamp' } | ForEach-Object { $_.name })
    $common = @($LocalCols | Where-Object { -not $_.is_computed -and $_.type_name -ne 'timestamp' -and $liveNames -contains $_.name } |
                ForEach-Object { $_.name })
    if (-not $KeepIdentity) {
        $ident = @($LiveCols | Where-Object { $_.is_identity } | ForEach-Object { $_.name })
        $common = @($common | Where-Object { $ident -notcontains $_ })
    }
    $colSql = ($common | ForEach-Object { "[$_]" }) -join ', '
    $sql = "SELECT $colSql FROM dbo.[$Table]" + $(if ($Where) { " WHERE $Where" } else { '' })
    $cmd = $Source.CreateCommand(); $cmd.CommandText = $sql; $cmd.CommandTimeout = 600
    $reader = $cmd.ExecuteReader()
    try {
        $opt = [System.Data.SqlClient.SqlBulkCopyOptions]::KeepNulls
        if ($KeepIdentity) { $opt = $opt -bor [System.Data.SqlClient.SqlBulkCopyOptions]::KeepIdentity }
        $bc = New-Object System.Data.SqlClient.SqlBulkCopy($Target, $opt, $Tran)
        $bc.DestinationTableName = "dbo.[$Table]"; $bc.BulkCopyTimeout = 600; $bc.BatchSize = 2000
        foreach ($c in $common) { [void]$bc.ColumnMappings.Add($c, $c) }
        $bc.WriteToServer($reader)
    } finally { $reader.Close() }
}

# ------------------------------------------------------------------ connect
Write-Host "LOCAL: $LocalServer / $LocalDatabase    LIVE: $LiveServer / $LiveDatabase" -ForegroundColor Cyan
$local = New-Connection $LocalServer $LocalDatabase $LocalUser (Read-Password "LOCAL password ($LocalUser)" 'SE_LOCAL_PWD')
$live = New-Connection $LiveServer $LiveDatabase $LiveUser (Read-Password "LIVE password ($LiveUser)" 'SE_LIVE_PWD')

# ------------------------------------------------------------------ 0. ActivityLog on live
$activityLogId = Invoke-Scalar $live "SELECT OBJECT_ID('dbo.ActivityLog','U')"
if ($null -eq $activityLogId -or $activityLogId -is [DBNull]) {
    if (-not $Commit) {
        Write-Host "ActivityLog is missing on live: -Commit will create it (..\Admin\11_ActivityLog.sql). Dry run stops here for that table." -ForegroundColor Yellow
        $Tables = @($Tables | Where-Object { $_ -ne 'ActivityLog' })
    } else {
        Write-Host "Creating ActivityLog on live (..\Admin\11_ActivityLog.sql)" -ForegroundColor Yellow
        $script = Get-Content -Raw -Path (Join-Path $PSScriptRoot '..\Admin\11_ActivityLog.sql')
        foreach ($batch in [regex]::Split($script, '(?im)^\s*GO\s*$')) {
            if ($batch.Trim()) { [void](Invoke-Exec $live $batch) }
        }
    }
}

# ------------------------------------------------------------------ 1. checks
$all = $Tables + $UserTables
$problems = New-Object System.Collections.Generic.List[string]
$cols = @{}
foreach ($t in $all) {
    $lc = Get-Columns $local $t; $vc = Get-Columns $live $t
    if ($lc.Rows.Count -eq 0) { $problems.Add("$t missing on LOCAL"); continue }
    if ($vc.Rows.Count -eq 0) { $problems.Add("$t missing on LIVE"); continue }
    $cols[$t] = @{ Local = $lc.Rows; Live = $vc.Rows }
    foreach ($c in $vc.Rows) {
        $inLocal = @($lc.Rows | Where-Object { $_.name -eq $c.name }).Count -gt 0
        if (-not $inLocal -and -not $c.is_nullable -and -not $c.has_default -and -not $c.is_identity -and -not $c.is_computed) {
            $problems.Add("$t.$($c.name) is NOT NULL on live but not in local")
        }
    }
    foreach ($c in $lc.Rows) {
        if (@($vc.Rows | Where-Object { $_.name -eq $c.name }).Count -eq 0) { Write-Host "  note: $t.$($c.name) only in local, not copied" -ForegroundColor DarkYellow }
    }
}
$inList = ($all | ForEach-Object { "'$_'" }) -join ','
$fk = Invoke-Sql $live "SELECT OBJECT_NAME(parent_object_id) AS child, OBJECT_NAME(referenced_object_id) AS parent FROM sys.foreign_keys WHERE OBJECT_NAME(referenced_object_id) IN ($inList) AND OBJECT_NAME(parent_object_id) NOT IN ($inList)"
foreach ($r in $fk.Rows) { $problems.Add("FK $($r.child) -> $($r.parent): $($r.child) is not in the list") }

$liveOtherSids = Invoke-Sql $live "SELECT UserSid FROM dbo.MstUsers WHERE NOT ($StudentUserFilter)"
$localStudentSids = Invoke-Sql $local "SELECT UserSid FROM dbo.MstUsers WHERE $StudentUserFilter"
$clash = @($localStudentSids.Rows | ForEach-Object { $_.UserSid }) | Where-Object { @($liveOtherSids.Rows | ForEach-Object { $_.UserSid }) -contains $_ }
if ($clash) { $problems.Add("UserSid used by a live non-student user: $($clash -join ',')") }

if ($problems.Count -gt 0) {
    Write-Host "STOPPED, nothing changed on live:" -ForegroundColor Red
    $problems | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
    $local.Close(); $live.Close(); exit 1
}
Write-Host "Checks OK ($($all.Count) tables)." -ForegroundColor Green

# ------------------------------------------------------------------ 2. backup (live, -Commit only)
if ($Commit) {
    $bak = 'bak_' + (Get-Date -Format 'yyyyMMdd_HHmm')
    Write-Host "Backup into schema [$bak] on live ..." -ForegroundColor Cyan
    [void](Invoke-Exec $live "IF SCHEMA_ID('$bak') IS NULL EXEC('CREATE SCHEMA [$bak]')")
    foreach ($t in $all + @('MstIdGeneration')) {
        [void](Invoke-Exec $live "SELECT * INTO [$bak].[$t] FROM dbo.[$t]")
    }
    Write-Host "Backup done: [$bak]" -ForegroundColor Green
}

# ------------------------------------------------------------------ 3. replace (one transaction)
$tran = $live.BeginTransaction('StudentLocalToLive')
try {
    foreach ($t in $all) { [void](Invoke-Exec $live "ALTER TABLE dbo.[$t] NOCHECK CONSTRAINT ALL" $tran) }

    # student logins first (rights / PII by student user)
    [void](Invoke-Exec $live "DELETE R FROM dbo.MstUsersRights R WHERE R.UserName COLLATE DATABASE_DEFAULT IN (SELECT UserName COLLATE DATABASE_DEFAULT FROM dbo.MstUsers WHERE $StudentUserFilter)" $tran)
    [void](Invoke-Exec $live "DELETE P FROM dbo.MstUsers_PII P WHERE P.UserSid IN (SELECT UserSid FROM dbo.MstUsers WHERE $StudentUserFilter)" $tran)
    [void](Invoke-Exec $live "DELETE FROM dbo.MstUsers WHERE $StudentUserFilter" $tran)

    foreach ($t in $Tables) {
        $n = Invoke-Scalar $live "DELETE FROM dbo.[$t]; SELECT @@ROWCOUNT" $tran
        Write-Host ("  deleted {0,6}  {1}" -f $n, $t)
    }

    foreach ($t in $Tables) {
        Copy-Rows $local $live $tran $t $null $true $cols[$t].Live $cols[$t].Local
    }
    Copy-Rows $local $live $tran 'MstUsers' $StudentUserFilter $true $cols['MstUsers'].Live $cols['MstUsers'].Local
    # rights: new URSID on live (identity may already be used by a non-student right)
    Copy-Rows $local $live $tran 'MstUsersRights' "UserName COLLATE DATABASE_DEFAULT IN (SELECT UserName COLLATE DATABASE_DEFAULT FROM dbo.MstUsers WHERE $StudentUserFilter)" $false $cols['MstUsersRights'].Live $cols['MstUsersRights'].Local
    Copy-Rows $local $live $tran 'MstUsers_PII' "UserSid IN (SELECT UserSid FROM dbo.MstUsers WHERE $StudentUserFilter)" $false $cols['MstUsers_PII'].Live $cols['MstUsers_PII'].Local

    # number counters: KeyValue of each Sid from local
    $ids = Invoke-Sql $local "SELECT Sid, KeyValue FROM dbo.MstIdGeneration"
    $updated = 0
    foreach ($r in $ids.Rows) {
        $updated += Invoke-Scalar $live "UPDATE dbo.MstIdGeneration SET KeyValue = @v WHERE Sid = @s AND ISNULL(KeyValue,-1) <> ISNULL(@v,-1); SELECT @@ROWCOUNT" $tran @{ '@v' = $r.KeyValue; '@s' = $r.Sid }
    }
    Write-Host "  MstIdGeneration counters updated: $updated"

    # FKs back on and checked (fails -> rollback)
    foreach ($t in $all) { [void](Invoke-Exec $live "ALTER TABLE dbo.[$t] WITH CHECK CHECK CONSTRAINT ALL" $tran) }

    # counts must match local
    $bad = @()
    foreach ($t in $Tables) {
        $a = Invoke-Scalar $local "SELECT COUNT_BIG(*) FROM dbo.[$t]"
        $b = Invoke-Scalar $live "SELECT COUNT_BIG(*) FROM dbo.[$t]" $tran
        if ($a -ne $b) { $bad += "$t local=$a live=$b" } elseif ($a -gt 0) { Write-Host ("  copied  {0,6}  {1}" -f $b, $t) -ForegroundColor Green }
    }
    $a = Invoke-Scalar $local "SELECT COUNT_BIG(*) FROM dbo.MstUsers WHERE $StudentUserFilter"
    $b = Invoke-Scalar $live "SELECT COUNT_BIG(*) FROM dbo.MstUsers WHERE $StudentUserFilter" $tran
    if ($a -ne $b) { $bad += "MstUsers (students) local=$a live=$b" } else { Write-Host ("  copied  {0,6}  MstUsers (student logins)" -f $b) -ForegroundColor Green }
    if ($bad) { throw "Row count mismatch: $($bad -join '; ')" }

    if ($Commit) {
        $tran.Commit()
        Write-Host "COMMITTED on live. Backup schema: [$bak]" -ForegroundColor Green
    } else {
        $tran.Rollback()
        Write-Host "DRY RUN OK - rolled back, live unchanged. Run again with -Commit to apply." -ForegroundColor Yellow
    }
}
catch {
    try { $tran.Rollback() } catch { }
    Write-Host "FAILED - rolled back, live unchanged: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
finally {
    $local.Close(); $live.Close()
}
