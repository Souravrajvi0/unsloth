# SPDX-License-Identifier: AGPL-3.0-only
# Copyright 2026-present the Unsloth AI Inc. team. All rights reserved. See /studio/LICENSE.AGPL-3.0
# Signs install.ps1 immediately before the Windows NSIS bundler reads it. Authenticode covers
# the exact bytes NSIS will embed; signing earlier in the release job left room for the working
# tree or bundler to drift from the signed payload and surface as HashMismatch on disk.

$ErrorActionPreference = 'Stop'

if ($env:TAURI_ENV_PLATFORM -and $env:TAURI_ENV_PLATFORM -ne 'windows') {
    exit 0
}

if (-not $env:AZURE_CLIENT_ID) {
    Write-Host 'sign-install-script-before-bundle: no AZURE_CLIENT_ID; leaving install.ps1 unsigned for this build'
    exit 0
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$script = Join-Path $root 'install.ps1'
if (-not (Test-Path -LiteralPath $script)) {
    Write-Host "::error::install.ps1 not found at $script"
    exit 1
}

# Re-materialize the index blob: a runner checkout must not sign a CRLF working tree when git
# stores LF (-text). HashMismatch with a present signature is worse than shipping unsigned.
Push-Location $root
try {
    & git checkout HEAD -- install.ps1
    if ($LASTEXITCODE -ne 0) {
        Write-Host "::error::could not reset install.ps1 from HEAD (exit $LASTEXITCODE)"
        exit 1
    }
} finally {
    Pop-Location
}

$bytes = [System.IO.File]::ReadAllBytes($script)
if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
    Write-Host '::error::install.ps1 has a UTF-8 BOM; Authenticode must cover the LF index bytes only'
    exit 1
}
if ($bytes -contains 13) {
    Write-Host '::error::install.ps1 contains CR bytes; the NSIS bundle must embed LF-only script bytes'
    exit 1
}
if (-not ($bytes.Length -gt 0 -and $bytes[-1] -eq 0x0A)) {
    Write-Host '::error::install.ps1 must end with a single LF before signing'
    exit 1
}

$signer = Join-Path $PSScriptRoot 'sign-with-trusted-signing.ps1'
& $signer -Path $script
if ($LASTEXITCODE -ne 0) {
    Write-Host "::error::could not sign install.ps1 (exit $LASTEXITCODE)"
    exit 1
}

$sig = Get-AuthenticodeSignature -LiteralPath $script
Write-Host "install.ps1 (pre-bundle) -> $($sig.Status) $($sig.SignerCertificate.Subject)"
if ($sig.Status -ne 'Valid') {
    Write-Host "::error::install.ps1 is $($sig.Status) immediately before bundling"
    exit 1
}

exit 0