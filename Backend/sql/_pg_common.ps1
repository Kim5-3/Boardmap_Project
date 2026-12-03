# Shared helpers for apply_rubric_sql.ps1 and backup_restore.ps1 (dot-sourced).
# Reads the app's connection from Backend\.env so no password is typed into scripts.

$script:PgBin = 'C:\Program Files\PostgreSQL\18\bin'

function Get-BoardMapConnection {
    param([string]$PgHost, [int]$PgPort)
    $envFile = Join-Path (Split-Path $PSScriptRoot -Parent) '.env'
    if (-not (Test-Path $envFile)) { throw "Backend\.env not found at $envFile" }
    $line = Select-String -Path $envFile -Pattern '^\s*DATABASE_URL\s*=' | Select-Object -First 1
    if ($null -eq $line) { throw 'DATABASE_URL is missing from Backend\.env' }
    $url = ($line.Line -split '=', 2)[1].Trim().Trim('"').Trim("'")
    $m = [regex]::Match($url, '^postgresql(\+\w+)?://(?<user>[^:@/]+)(:(?<pass>[^@]*))?@(?<host>[^:/]+)(:(?<port>\d+))?/(?<db>[^?]+)')
    if (-not $m.Success) { throw 'DATABASE_URL in Backend\.env is not a postgresql:// URL' }
    [pscustomobject]@{
        User     = [uri]::UnescapeDataString($m.Groups['user'].Value)
        Password = [uri]::UnescapeDataString($m.Groups['pass'].Value)
        Host     = $(if ($PgHost) { $PgHost } else { $m.Groups['host'].Value })
        Port     = $(if ($PgPort) { $PgPort } elseif ($m.Groups['port'].Success) { [int]$m.Groups['port'].Value } else { 5432 })
        Database = $m.Groups['db'].Value
    }
}

function Assert-PgTools {
    foreach ($tool in 'psql', 'pg_dump', 'pg_restore', 'createdb', 'dropdb') {
        if (-not (Test-Path (Join-Path $script:PgBin "$tool.exe"))) {
            throw "PostgreSQL tool $tool.exe not found in $script:PgBin. Edit `$PgBin in sql\_pg_common.ps1."
        }
    }
}

# Runs a PostgreSQL tool with a password supplied only through the environment.
function Invoke-PgTool {
    param([string]$Tool, [string]$Password, [string[]]$Arguments)
    $previous = $env:PGPASSWORD
    # psql prints NOTICEs and the expected demo ERRORs on stderr; they must not abort
    # the PowerShell script, only the exit code decides.
    $ErrorActionPreference = 'Continue'
    try {
        $env:PGPASSWORD = $Password
        # Out-Host keeps the tool's output on screen and out of this function's return value.
        & (Join-Path $script:PgBin "$Tool.exe") @Arguments 2>&1 | ForEach-Object { "$_" } | Out-Host
        return $LASTEXITCODE
    } finally {
        $env:PGPASSWORD = $previous
    }
}

function Read-AdminPassword {
    param([string]$AdminUser)
    if ($env:BOARDMAP_PG_ADMIN_PASSWORD) { return $env:BOARDMAP_PG_ADMIN_PASSWORD }
    $secure = Read-Host "Password for PostgreSQL superuser '$AdminUser' (press Enter if none)" -AsSecureString
    return [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))
}
