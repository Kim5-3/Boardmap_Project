# Installs the IT 108 database objects into the BoardMap database:
#   02_views.sql, 03_functions.sql, 04_triggers.sql   (as the app role from Backend\.env)
#   06_security.sql                                   (as the PostgreSQL superuser)
# All of them only ADD objects; no app table or row is changed or deleted.
# Running it again is safe (every script is re-runnable).
#
# Usage (from the Backend folder):
#   powershell -ExecutionPolicy Bypass -File .\sql\apply_rubric_sql.ps1
#   powershell -ExecutionPolicy Bypass -File .\sql\apply_rubric_sql.ps1 -Demo     # also runs 05, 07, 08
param(
    [switch]$Demo,
    [switch]$Yes,
    [string]$AdminUser = 'postgres',
    [string]$PgHost,
    [int]$PgPort
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_pg_common.ps1')
Assert-PgTools
$c = Get-BoardMapConnection -PgHost $PgHost -PgPort $PgPort

Write-Host "Target database: $($c.Database) on $($c.Host):$($c.Port)  (app role: $($c.User))"
Write-Host 'This adds 3 views, 3 functions, 1 procedure, 2 audit triggers + db_audit_log table, and 3 read-only roles.'
Write-Host 'It does not change or delete any existing table or row.'
if (-not $Yes) {
    $answer = Read-Host 'Continue? (y/n)'
    if ($answer -notmatch '^(y|yes)$') { Write-Host 'Cancelled.'; exit 1 }
}

function Invoke-SqlFile([string]$File, [string]$User, [string]$Password) {
    Write-Host "`n>>> $File  (as $User)" -ForegroundColor Cyan
    $code = Invoke-PgTool -Tool psql -Password $Password -Arguments @(
        '-h', $c.Host, '-p', $c.Port, '-U', $User, '-d', $c.Database, '-X', '-q', '-f', (Join-Path $PSScriptRoot $File))
    if ($code -ne 0) { throw "$File failed (exit $code). Nothing after it was run." }
}

Invoke-SqlFile '02_views.sql' $c.User $c.Password
Invoke-SqlFile '03_functions.sql' $c.User $c.Password
Invoke-SqlFile '04_triggers.sql' $c.User $c.Password

$adminPassword = Read-AdminPassword -AdminUser $AdminUser
Invoke-SqlFile '06_security.sql' $AdminUser $adminPassword

if ($Demo) {
    # The demo scripts show expected errors on purpose, so their exit codes are not fatal.
    foreach ($file in '05_queries.sql', '07_transactions.sql', '08_performance.sql') {
        Write-Host "`n>>> $file  (as $($c.User))" -ForegroundColor Cyan
        [void](Invoke-PgTool -Tool psql -Password $c.Password -Arguments @(
            '-h', $c.Host, '-p', $c.Port, '-U', $c.User, '-d', $c.Database, '-X', '-f', (Join-Path $PSScriptRoot $file)))
    }
}

Write-Host "`nDone. The BoardMap app keeps working as before; restart is not needed." -ForegroundColor Green
