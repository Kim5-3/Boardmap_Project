# Resets the password of the PostgreSQL superuser "postgres" when it has been forgotten.
#
# Run in PowerShell opened AS ADMINISTRATOR (Start > type PowerShell > Run as administrator):
#   cd C:\Users\MyPc\Documents\Boardmap\Backend
#   powershell -ExecutionPolicy Bypass -File .\sql\reset_postgres_password.ps1
#
# What it does:
#   1. backs up pg_hba.conf (the login rules file)
#   2. temporarily lets connections from 127.0.0.1 log in without a password, restarts PostgreSQL
#   3. sets the new password you type
#   4. ALWAYS restores the original pg_hba.conf and restarts PostgreSQL again (even on error)
# The database data is not touched. The BoardMap backend loses its connection for a few
# seconds during each restart; restart the backend afterwards if it shows errors.
param(
    [string]$ServiceName = 'postgresql-x64-18',
    [string]$DataDir = 'C:\Program Files\PostgreSQL\18\data',
    [string]$PgBin = 'C:\Program Files\PostgreSQL\18\bin'
)
$ErrorActionPreference = 'Stop'

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this from PowerShell opened as Administrator.'
}

$hba = Join-Path $DataDir 'pg_hba.conf'
if (-not (Test-Path $hba)) { throw "pg_hba.conf not found at $hba" }

$new1 = Read-Host 'New password for postgres' -AsSecureString
$new2 = Read-Host 'Type it again' -AsSecureString
$plain1 = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($new1))
$plain2 = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($new2))
if ($plain1 -ne $plain2) { throw 'The two passwords do not match. Nothing was changed.' }
if ($plain1.Length -lt 8) { throw 'Use at least 8 characters. Nothing was changed.' }

$backup = "$hba.before-password-reset"
Copy-Item $hba $backup -Force
Write-Host "Backed up login rules to $backup"

try {
    # Only the IPv4 localhost rule becomes 'trust', and only until this script ends.
    $lines = Get-Content $hba
    $changed = $lines | ForEach-Object {
        if ($_ -match '^\s*host\s+all\s+all\s+127\.0\.0\.1/32\s+') { 'host    all             all             127.0.0.1/32            trust' } else { $_ }
    }
    Set-Content -Path $hba -Value $changed -Encoding ASCII
    Write-Host 'Restarting PostgreSQL with temporary local access...'
    Restart-Service $ServiceName
    Start-Sleep -Seconds 3

    $escaped = $plain1.Replace("'", "''")
    & (Join-Path $PgBin 'psql.exe') -h 127.0.0.1 -U postgres -d postgres -X -q -c "ALTER USER postgres WITH PASSWORD '$escaped';"
    if ($LASTEXITCODE -ne 0) { throw 'Could not set the password.' }
    Write-Host 'Password changed.' -ForegroundColor Green
}
finally {
    Copy-Item $backup $hba -Force
    Write-Host 'Restored the original login rules. Restarting PostgreSQL...'
    Restart-Service $ServiceName
    Start-Sleep -Seconds 3
    Write-Host "PostgreSQL service status: $((Get-Service $ServiceName).Status)"
}

# Prove the new password works with the normal (password-required) rules.
$env:PGPASSWORD = $plain1
& (Join-Path $PgBin 'psql.exe') -h 127.0.0.1 -U postgres -d postgres -X -tAc "SELECT 'Login with the new password works.'"
$env:PGPASSWORD = $null
