# Starts the BoardMap API on all network interfaces so an Android phone on the
# same Wi-Fi or hotspot can reach it at http://<laptop-IPv4>:8000.
# Database settings come from Backend\.env as usual; nothing here changes them.
#
# The app finds the server by itself (mDNS + a local subnet scan). If it cannot,
# scan one of the QR codes printed below from the app's Server settings screen.
#
# Usage (from the Backend folder):
#   powershell -ExecutionPolicy Bypass -File .\start_lan.ps1
param([int]$Port = 8000)

Set-Location $PSScriptRoot

$pg = Get-Service -Name 'postgresql*' -ErrorAction SilentlyContinue | Select-Object -First 1
if ($null -eq $pg) {
    Write-Warning 'No PostgreSQL Windows service found. Start PostgreSQL before using the app.'
} elseif ($pg.Status -ne 'Running') {
    Write-Warning "PostgreSQL service '$($pg.Name)' is $($pg.Status). Start it with: Start-Service $($pg.Name)  (as Administrator)"
}

# Windows blocks incoming connections on networks marked "Public".
$public = Get-NetConnectionProfile -ErrorAction SilentlyContinue | Where-Object NetworkCategory -eq 'Public'
foreach ($net in $public) {
    Write-Warning "Network '$($net.Name)' ($($net.InterfaceAlias)) is set to Public, so Windows Firewall may block the phone. Set it to Private in Settings > Network & internet > (your network) > Network profile type."
}

$python = "$PSScriptRoot\.venv\Scripts\python.exe"
Write-Host 'BoardMap API will be reachable at:'
& $python "$PSScriptRoot\show_connection_qr.py" $Port
Write-Host "`nUse the address on the same Wi-Fi/hotspot as your phone. The app also discovers it automatically.`n"

# Announce the API on the local network (mDNS service _boardmap._tcp) for automatic discovery.
$env:ADVERTISE_MDNS = 'true'
$env:PUBLIC_PORT = "$Port"
& $python -m uvicorn app.main:app --host 0.0.0.0 --port $Port
