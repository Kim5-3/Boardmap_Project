# Removes the legacy "system_core" schema (the first prototype of the BoardMap database)
# from boardmap_db, after saving a backup of it.
#
# The current BoardMap app uses only the "public" schema. Nothing in public, the
# backend or the Flutter app refers to system_core (checked: no foreign keys, views
# or functions outside system_core point into it), and backup_restore.ps1 backs up
# only public. system_core stores plain-text passwords, which is why it should not
# stay in the database.
#
# Usage (from the Backend folder, needs the password of the "postgres" superuser,
# which owns system_core):
#   powershell -ExecutionPolicy Bypass -File .\sql\remove_legacy_system_core.ps1
#
# Steps: 1) pg_dump of system_core to Backend\backups\  2) verify the backup lists the
# tables  3) ask you to type DELETE  4) DROP SCHEMA system_core CASCADE in a transaction
# 5) check that the public schema is unchanged.
#
# To bring it back later:
#   & 'C:\Program Files\PostgreSQL\18\bin\pg_restore.exe' -U postgres -d boardmap_db <the .dump file>
param(
    [string]$AdminUser = 'postgres',
    [string]$PgHost,
    [int]$PgPort
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_pg_common.ps1')
Assert-PgTools
$c = Get-BoardMapConnection -PgHost $PgHost -PgPort $PgPort
$backupDir = Join-Path (Split-Path $PSScriptRoot -Parent) 'backups'
$adminPassword = Read-AdminPassword -AdminUser $AdminUser

function Invoke-AdminQuery([string]$Sql) {
    $previous = $env:PGPASSWORD
    try {
        $env:PGPASSWORD = $adminPassword
        $out = & (Join-Path $script:PgBin 'psql.exe') -h $c.Host -p $c.Port -U $AdminUser -d $c.Database -X -q -tA -v ON_ERROR_STOP=1 -c $Sql
        if ($LASTEXITCODE -ne 0) { throw "psql failed (exit $LASTEXITCODE). Wrong postgres password?" }
        return $out
    } finally { $env:PGPASSWORD = $previous }
}

$schemaExists = Invoke-AdminQuery "SELECT count(*) FROM pg_namespace WHERE nspname = 'system_core';"
if ([int]$schemaExists -eq 0) { Write-Host 'system_core does not exist. Nothing to do.' -ForegroundColor Green; exit 0 }

$publicBefore = Invoke-AdminQuery "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public';"
$usersBefore = Invoke-AdminQuery 'SELECT count(*) FROM public.users;'
$legacyTables = Invoke-AdminQuery "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'system_core' AND table_type = 'BASE TABLE';"
$outside = Invoke-AdminQuery @"
SELECT count(*) FROM pg_constraint k
JOIN pg_class t ON t.oid = k.confrelid JOIN pg_namespace n ON n.oid = t.relnamespace
WHERE k.contype = 'f' AND n.nspname = 'system_core' AND k.connamespace <> n.oid;
"@
if ([int]$outside -ne 0) { throw "$outside foreign key(s) outside system_core point into it. Stopping; nothing was changed." }
Write-Host "system_core has $legacyTables tables. public has $publicBefore tables/views; public.users has $usersBefore rows."

# 1) Backup
New-Item -ItemType Directory -Force $backupDir | Out-Null
$dump = Join-Path $backupDir ("system_core_legacy_{0}.dump" -f (Get-Date -Format 'yyyyMMdd_HHmm'))
Write-Host "Backing up system_core to $dump"
$code = Invoke-PgTool -Tool pg_dump -Password $adminPassword -Arguments @(
    '-h', $c.Host, '-p', $c.Port, '-U', $AdminUser, '-d', $c.Database, '-Fc', '-n', 'system_core', '-f', $dump)
if ($code -ne 0 -or -not (Test-Path $dump)) { throw "pg_dump failed (exit $code). Nothing was deleted." }

# 2) Verify the backup really contains the tables' data
$listing = & (Join-Path $script:PgBin 'pg_restore.exe') --list $dump
$dataEntries = @($listing | Where-Object { $_ -match 'TABLE DATA system_core ' }).Count
if ($dataEntries -lt [int]$legacyTables) { throw "Backup lists $dataEntries table(s) of data, expected $legacyTables. Nothing was deleted." }
Write-Host ("Backup verified: {0} tables, {1:N0} KB. It contains plain-text passwords: keep it private (Backend\backups is git-ignored)." -f $dataEntries, ((Get-Item $dump).Length / 1KB)) -ForegroundColor Green

# 3) Confirm
$answer = Read-Host "Type DELETE to remove the system_core schema from $($c.Database) (anything else cancels)"
if ($answer -cne 'DELETE') { Write-Host 'Cancelled. Nothing was deleted; the backup file was kept.'; exit 0 }

# 4) Drop in one transaction
Invoke-AdminQuery 'BEGIN; DROP SCHEMA system_core CASCADE; COMMIT;' | Out-Null

# 5) Check that the real BoardMap data is unchanged
$publicAfter = Invoke-AdminQuery "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public';"
$usersAfter = Invoke-AdminQuery 'SELECT count(*) FROM public.users;'
$gone = Invoke-AdminQuery "SELECT count(*) FROM pg_namespace WHERE nspname = 'system_core';"
if ([int]$gone -ne 0 -or $publicAfter -ne $publicBefore -or $usersAfter -ne $usersBefore) {
    throw "Unexpected result: system_core left=$gone, public tables $publicBefore -> $publicAfter, users $usersBefore -> $usersAfter"
}
Write-Host "Done. system_core removed. public still has $publicAfter tables/views and $usersAfter users." -ForegroundColor Green
Write-Host "Restore later if needed: & '$script:PgBin\pg_restore.exe' -U $AdminUser -d $($c.Database) `"$dump`""
