[CmdletBinding()]
param(
  [string]$EnvName = "production",
  [string]$ApiUrl = "https://api.wineguard.dev",
  [string]$PortalUrl = "https://wineguard.dev",
  [string]$Channel = "stable",
  [string]$DartDefineFile = ""
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$AppDir = Resolve-Path (Join-Path $ScriptDir "..")
$SymbolsDir = Join-Path $AppDir "build\symbols\windows"

Write-Host "[build_release] Bundling embedded wineguard.exe CLI binary..."
& (Join-Path $ScriptDir "bundle_cli.ps1")

if (-not (Test-Path $SymbolsDir)) {
  New-Item -ItemType Directory -Force -Path $SymbolsDir | Out-Null
}

$FlutterArgs = @(
  "build", "windows",
  "--release",
  "--obfuscate",
  "--split-debug-info=$SymbolsDir",
  "--dart-define=WINEGUARD_ENV=$EnvName",
  "--dart-define=WINEGUARD_API_URL=$ApiUrl",
  "--dart-define=WINEGUARD_PORTAL_URL=$PortalUrl",
  "--dart-define=WINEGUARD_UPDATE_CHANNEL=$Channel"
)

if (-not [string]::IsNullOrWhiteSpace($DartDefineFile)) {
  $FlutterArgs += "--dart-define-from-file=$DartDefineFile"
}

Push-Location $AppDir
try {
  Write-Host "[build_release] Running flutter $($FlutterArgs -join ' ')"
  & flutter @FlutterArgs
  if ($LASTEXITCODE -ne 0) {
    throw "flutter build windows failed with exit code $LASTEXITCODE"
  }
}
finally {
  Pop-Location
}

Write-Host "[build_release] Complete. Obfuscation symbols saved under $SymbolsDir"
