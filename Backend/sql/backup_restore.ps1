# Backup and restore test for the BoardMap database.
#
#   -Action backup        pg_dump of the BoardMap schema + a zip of uploaded files
#   -Action restore-test  restores the newest backup into a SEPARATE database
#                         (boardmap_restore_test) and compares row counts with live
#   -Action both          (default) backup, then restore-test
#
# The live database is only READ (pg_dump). The restore always goes into
# boardmap_restore_test, never into the live database.
#
# Usage (from the Backend folder):
#   powershell -ExecutionPolicy Bypass -File .\sql\backup_restore.ps1
param(
    [ValidateSet('backup', 'restore-test', 'both')][string]$Action = 'both',
    [string]$AdminUser = 'postgres',
    [string]$PgHost,
    [int]$PgPort
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_pg_common.ps1')
Assert-PgTools
$c = Get-BoardMapConnection -PgHost $PgHost -PgPort $PgPort
$backend = Split-Path $PSScriptRoot -Parent
$backupDir = Join-Path $backend 'backups'
$testDb = 'boardmap_restore_test'
if ($testDb -eq $c.Database) { throw 'Refusing to run: the restore-test database name equals the live database name.' }
$tables = 'users', 'boarding_houses', 'listing_rooms', 'listing_features', 'house_images', 'favorites',
          'inquiries', 'inquiry_messages', 'listing_moderation_events', 'issue_reports',
          'issue_report_messages', 'issue_report_history', 'notifications'

function Get-RowCounts([string]$Db, [string]$User, [string]$Password) {
    $sql = ($tables | ForEach-Object { "SELECT '$_', COUNT(*) FROM $_" }) -join ' UNION ALL '
    $previous = $env:PGPASSWORD
    $ErrorActionPreference = 'Continue'
    try {
        $env:PGPASSWORD = $Password
        $rows = & (Join-Path $script:PgBin 'psql.exe') -h $c.Host -p $c.Port -U $User -d $Db -X -tA -F '|' -c $sql
        if ($LASTEXITCODE -ne 0) { throw "Could not count rows in $Db" }
    } finally { $env:PGPASSWORD = $previous }
    $counts = @{}
    foreach ($row in $rows) { $name, $count = $row -split '\|'; $counts[$name] = [int]$count }
    return $counts
}

if ($Action -in 'backup', 'both') {
    New-Item -ItemType Directory -Force $backupDir | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd_HHmm'
    $dump = Join-Path $backupDir "boardmap_$stamp.dump"
    Write-Host "Backing up $($c.Database) (schema public) to $dump"
    # -Fc = compressed custom format (needed for pg_restore). -n public = BoardMap's schema only.
    $code = Invoke-PgTool -Tool pg_dump -Password $c.Password -Arguments @(
        '-h', $c.Host, '-p', $c.Port, '-U', $c.User, '-d', $c.Database, '-Fc', '-n', 'public', '--no-owner', '-f', $dump)
    if ($code -ne 0) { throw "pg_dump failed (exit $code)" }
    Write-Host ("  database backup: {0:N0} KB" -f ((Get-Item $dump).Length / 1KB)) -ForegroundColor Green

    # The database stores only file paths; the photos and report attachments live on disk.
    $folders = @('uploads', (Join-Path '..' 'private_reports')) | ForEach-Object { Join-Path $backend $_ } | Where-Object { Test-Path $_ }
    if ($folders) {
        $zip = Join-Path $backupDir "boardmap_files_$stamp.zip"
        Compress-Archive -Path $folders -DestinationPath $zip -Force
        Write-Host ("  files backup:    {0:N0} KB ({1})" -f ((Get-Item $zip).Length / 1KB), ($folders -join ', ')) -ForegroundColor Green
    }
}

if ($Action -in 'restore-test', 'both') {
    $latest = Get-ChildItem $backupDir -Filter 'boardmap_*.dump' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($null -eq $latest) { throw "No backup found in $backupDir. Run with -Action backup first." }
    Write-Host "`nRestoring $($latest.Name) into the separate database '$testDb'"
    $adminPassword = Read-AdminPassword -AdminUser $AdminUser
    $common = @('-h', $c.Host, '-p', $c.Port, '-U', $AdminUser)
    [void](Invoke-PgTool -Tool dropdb -Password $adminPassword -Arguments ($common + @('--if-exists', $testDb)))
    $code = Invoke-PgTool -Tool createdb -Password $adminPassword -Arguments ($common + @($testDb))
    if ($code -ne 0) { throw "createdb $testDb failed (exit $code)" }
    # --clean --if-exists replaces the empty default 'public' schema of the new database.
    $code = Invoke-PgTool -Tool pg_restore -Password $adminPassword -Arguments ($common + @('-d', $testDb, '--clean', '--if-exists', '--no-owner', '--no-privileges', $latest.FullName))
    if ($code -ne 0) { throw "pg_restore failed (exit $code)" }

    $live = Get-RowCounts $c.Database $c.User $c.Password
    $restored = Get-RowCounts $testDb $AdminUser $adminPassword
    $ok = $true
    $report = foreach ($t in $tables) {
        $match = $live[$t] -eq $restored[$t]
        if (-not $match) { $ok = $false }
        [pscustomobject]@{ Table = $t; Live = $live[$t]; Restored = $restored[$t]; Match = $(if ($match) { 'yes' } else { 'NO' }) }
    }
    $report | Format-Table -AutoSize | Out-String | Write-Host
    if ($ok) {
        Write-Host "Restore verified: every table in '$testDb' matches the live database." -ForegroundColor Green
    } else {
        Write-Host 'Row counts differ. If the app was in use during the backup, run the backup again.' -ForegroundColor Yellow
    }
    Write-Host "Remove the test copy later with: & '$script:PgBin\dropdb.exe' -U $AdminUser $testDb"
}
