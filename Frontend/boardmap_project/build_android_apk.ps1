# Builds the BoardMap release APK.
#
# The app finds the API by itself at runtime (saved address, mDNS discovery, a scan of
# the phone's Wi-Fi/hotspot subnet, QR code or manual entry in Server settings), so the
# APK no longer has to be rebuilt when the laptop's IP address changes.
#
# Usage (from Frontend\boardmap_project):
#   powershell -ExecutionPolicy Bypass -File .\build_android_apk.ps1
#   powershell -ExecutionPolicy Bypass -File .\build_android_apk.ps1 -ApiUrl https://api.boardmap.example
#
# -ApiUrl is optional: it becomes the first address the app tries (e.g. a hosted HTTPS API).
# No database credentials are included in the app (they stay in Backend\.env).
param(
    [string]$ApiUrl = '',
    # Kept for older instructions: -ApiHost 192.168.x.x is the same as -ApiUrl http://192.168.x.x:8000
    [string]$ApiHost = '',
    [int]$Port = 8000
)

if ($ApiHost -and -not $ApiUrl) { $ApiUrl = "http://${ApiHost}:$Port" }
if ($ApiUrl -match '://(localhost|127\.)') {
    throw 'localhost/127.0.0.1 means the phone itself. Leave -ApiUrl out (the app discovers the laptop) or use the laptop''s LAN IPv4.'
}

Set-Location $PSScriptRoot
$defines = @()
if ($ApiUrl) {
    Write-Host "Building release APK with preferred API address $ApiUrl"
    $defines += "--dart-define=BOARDMAP_API_URL=$ApiUrl"
} else {
    Write-Host 'Building release APK with automatic server discovery'
}
flutter build apk --release @defines
if ($LASTEXITCODE -eq 0) {
    Write-Host "`nAPK: $PSScriptRoot\build\app\outputs\flutter-apk\app-release.apk"
}
