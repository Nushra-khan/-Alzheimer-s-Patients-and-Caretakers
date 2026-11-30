# Builds the signed app bundle (.aab) for Google Play.
#
#   powershell -ExecutionPolicy Bypass -File tool\build_play_release.ps1 -KeyProperties C:\private\key.properties
#
# It stops if anything needed for a public release is missing. Before every
# upload, raise the number after + in the "version" line of pubspec.yaml.
# Read docs/PLAY_STORE.md first.

param(
    [Parameter(Mandatory = $true)][string]$KeyProperties,
    [string]$Config = 'config/production.json',
    [string]$Flutter = 'flutter'
)

$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)

if (-not (Test-Path -LiteralPath $Config -PathType Leaf)) {
    Write-Host "Not built. Create $Config first (see docs/PLAY_STORE.md)."
    exit 1
}
if (-not (Test-Path -LiteralPath $KeyProperties -PathType Leaf)) {
    Write-Host "Not built. Upload key settings not found: $KeyProperties"
    exit 1
}

$settings = Get-Content -LiteralPath $Config -Raw | ConvertFrom-Json
$problems = @()
foreach ($name in 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY', 'PUBLISHER_NAME',
    'SUPPORT_EMAIL', 'LEGAL_EFFECTIVE_DATE', 'PRIVACY_POLICY_URL',
    'ACCOUNT_DELETION_URL') {
    if ([string]::IsNullOrWhiteSpace($settings.$name)) { $problems += "$name is missing" }
}
foreach ($name in 'SUPABASE_URL', 'PRIVACY_POLICY_URL', 'ACCOUNT_DELETION_URL') {
    if ($settings.$name -and $settings.$name -notmatch '^https://') {
        $problems += "$name must start with https://"
    }
}
# Everything in this file can end up inside the app, so it must hold no secrets.
$raw = Get-Content -LiteralPath $Config -Raw
if ($raw -match 'PRIVATE KEY|service_role|sb_secret_|sbp_') {
    $problems += 'the config contains a private key or secret'
}
if ($problems.Count -gt 0) {
    Write-Host "Not built. Fix these in ${Config}:"
    $problems | ForEach-Object { Write-Host "  - $_" }
    exit 1
}

# The public pages must open without signing in.
foreach ($name in 'PRIVACY_POLICY_URL', 'ACCOUNT_DELETION_URL') {
    try {
        $response = Invoke-WebRequest -Uri $settings.$name -UseBasicParsing -TimeoutSec 20
        if ($response.Content -notmatch 'Memora') { throw 'the page does not mention Memora' }
    } catch {
        Write-Host "Not built. $name could not be checked: $($_.Exception.Message)"
        exit 1
    }
}

$previous = $env:MEMORA_KEY_PROPERTIES
try {
    $env:MEMORA_KEY_PROPERTIES = (Resolve-Path -LiteralPath $KeyProperties).Path
    & $Flutter build appbundle --release "--dart-define-from-file=$Config"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
    $env:MEMORA_KEY_PROPERTIES = $previous
}
Write-Host 'Built build\app\outputs\bundle\release\app-release.aab'
