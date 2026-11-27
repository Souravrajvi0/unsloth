# Fail when install.ps1 extracted from a Windows desktop installer is not Valid Authenticode.
# Catches post-sign mutation (line endings, extra separators before the signature block, etc.)
# that release signing alone cannot see once the script is packed.

param(
    [Parameter(Mandatory = $true)][string[]] $Path,
    [string] $SevenZip = '7z'
)

$ErrorActionPreference = 'Stop'

function Find-InstallScript {
    param([string] $Root)
    Get-ChildItem -LiteralPath $Root -Recurse -File -Filter 'install.ps1' -ErrorAction SilentlyContinue |
        Sort-Object FullName |
        Select-Object -First 1
}

foreach ($bundle in $Path) {
    if (-not (Test-Path -LiteralPath $bundle -PathType Leaf)) {
        Write-Host "::error::bundle not found: $bundle"
        exit 1
    }

    $name = Split-Path -Leaf $bundle
    $dest = Join-Path $env:RUNNER_TEMP ("install-ps1-verify-" + [IO.Path]::GetFileNameWithoutExtension($name))
    Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue

    & $SevenZip x -y "-o$dest" $bundle | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "::error::7-Zip exited $LASTEXITCODE unpacking $name"
        exit 1
    }

    $script = Find-InstallScript $dest
    if (-not $script) {
        Write-Host "::error::no install.ps1 found inside $name"
        exit 1
    }

    $sig = Get-AuthenticodeSignature -LiteralPath $script.FullName
    Write-Host "$name -> install.ps1 @ $($script.FullName) : $($sig.Status)"
    if ($sig.Status -eq 'HashMismatch') {
        Write-Host '::error::install.ps1 has a signature block but the embedded bytes no longer match it (HashMismatch)'
        exit 1
    }
    if ($sig.Status -ne 'Valid') {
        Write-Host "::error::bundled install.ps1 must be Valid Authenticode, got $($sig.Status)"
        exit 1
    }

    $bytes = [System.IO.File]::ReadAllBytes($script.FullName)
    if ($bytes -contains 13) {
        Write-Host '::error::bundled install.ps1 contains CR bytes'
        exit 1
    }
  Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host 'Every bundled install.ps1 is Valid Authenticode with LF-only bytes.'
exit 0