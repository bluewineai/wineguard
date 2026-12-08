[CmdletBinding()]
param(
  [ValidateSet("windows-amd64", "windows-arm64", "linux-amd64", "darwin-arm64", "darwin-amd64")]
  [string]$Target = "",
  [string]$OutPath = "",
  [string]$Version = ""
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$AppDir = Resolve-Path (Join-Path $ScriptDir "..")
$RepoRoot = Resolve-Path (Join-Path $AppDir "..")
$CliDir = Join-Path $RepoRoot "cli"

if ([string]::IsNullOrWhiteSpace($Target)) {
  $arch = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "arm64" } else { "amd64" }
  $Target = "windows-$arch"
}

$Parts = $Target.Split("-")
$GoOs = $Parts[0]
$GoArch = $Parts[1]

if ([string]::IsNullOrWhiteSpace($OutPath)) {
  if ($GoOs -eq "windows") {
    $OutPath = Join-Path $AppDir "windows\runner\bin\wineguard.exe"
  } elseif ($GoOs -eq "linux") {
    $OutPath = Join-Path $AppDir "linux\bin\wineguard"
  } else {
    $OutPath = Join-Path $AppDir "macos\Runner\wineguard"
  }
}

$OutParent = Split-Path -Parent $OutPath
if (-not (Test-Path $OutParent)) {
  New-Item -ItemType Directory -Force -Path $OutParent | Out-Null
}

$GoExe = Get-Command go -ErrorAction SilentlyContinue
if (-not $GoExe) {
  if (Test-Path $OutPath) {
    Write-Host "[bundle_cli] Go not found; keeping existing binary at $OutPath"
    exit 0
  }
  throw "Go compiler not found on PATH and no prebuilt wineguard binary exists at $OutPath"
}

$LdFlags = "-s -w"
if (-not [string]::IsNullOrWhiteSpace($Version)) {
  $LdFlags = "$LdFlags -X main.version=$Version"
}

Push-Location $CliDir
try {
  $env:CGO_ENABLED = "0"
  $env:GOOS = $GoOs
  $env:GOARCH = $GoArch
  Write-Host "[bundle_cli] Building wineguard ($GoOs/$GoArch) -> $OutPath"
  & $GoExe.Source build -trimpath "-ldflags=$LdFlags" -o $OutPath ./cmd/wineguard
  if ($LASTEXITCODE -ne 0) {
    throw "go build failed with exit code $LASTEXITCODE"
  }
}
finally {
  Remove-Item Env:CGO_ENABLED -ErrorAction SilentlyContinue
  Remove-Item Env:GOOS -ErrorAction SilentlyContinue
  Remove-Item Env:GOARCH -ErrorAction SilentlyContinue
  Pop-Location
}

Write-Host "[bundle_cli] Ready: $OutPath"
