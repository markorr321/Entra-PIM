# Publish-Module.ps1
# Creates the .nupkg for GitHub releases and the PowerShell Gallery

param(
    [string]$OutputPath = ".\release",

    # For local test builds only
    [switch]$SkipSignatureCheck
)

$ErrorActionPreference = 'Stop'

# Only these files ship. Packing the whole folder would include .git, docs and old releases.
$signedFiles = 'Entra-PIM.ps1', 'Entra-PIM.psm1', 'Entra-PIM.psd1'
$packageFiles = $signedFiles + 'LICENSE', 'README.md', 'msalruntime.dll'

if (-not (Test-Path $OutputPath)) {
    New-Item -ItemType Directory -Path $OutputPath -Force | Out-Null
}

$modulePath = $PSScriptRoot
$manifest = Import-PowerShellDataFile "$modulePath\Entra-PIM.psd1"
$version = $manifest.ModuleVersion

Write-Host "Packaging Entra-PIM v$version..." -ForegroundColor Cyan

if (-not $SkipSignatureCheck) {
    foreach ($file in $signedFiles) {
        $signature = Get-AuthenticodeSignature (Join-Path $modulePath $file)
        if ($signature.Status -ne 'Valid') {
            throw "$file signature is $($signature.Status). Sign it before packaging."
        }
        if (-not $signature.TimeStamperCertificate) {
            Write-Warning "$file has no timestamp, so its signature stops being valid when the certificate expires on $($signature.SignerCertificate.NotAfter.ToShortDateString())."
        }
    }
}

# Stage the package files (the folder name must match the module name)
$stageRoot = Join-Path ([System.IO.Path]::GetTempPath()) "EntraPIMStage-$([guid]::NewGuid())"
$stagePath = Join-Path $stageRoot "Entra-PIM"
New-Item -ItemType Directory -Path $stagePath -Force | Out-Null
foreach ($file in $packageFiles) {
    Copy-Item (Join-Path $modulePath $file) -Destination $stagePath
}

# Create temp local repo
$tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "EntraPIMRepo"
if (Test-Path $tempRepo) { Remove-Item $tempRepo -Recurse -Force }
New-Item -ItemType Directory -Path $tempRepo -Force | Out-Null

$repoName = "EntraPIMTemp"
Unregister-PSResourceRepository -Name $repoName -ErrorAction SilentlyContinue
Register-PSResourceRepository -Name $repoName -Uri $tempRepo -Trusted

Publish-PSResource -Path $stagePath -Repository $repoName

$nupkg = Get-ChildItem $tempRepo -Filter "*.nupkg" | Select-Object -First 1
if ($nupkg) {
    Copy-Item $nupkg.FullName -Destination $OutputPath
    Write-Host "Created: $OutputPath\$($nupkg.Name)" -ForegroundColor Green
    Write-Host "Upload this file to your GitHub release." -ForegroundColor Yellow
    Write-Host "To publish it to the PowerShell Gallery:" -ForegroundColor Yellow
    Write-Host "  Publish-PSResource -NupkgPath '$OutputPath\$($nupkg.Name)' -Repository PSGallery -ApiKey <key>" -ForegroundColor White
}

Unregister-PSResourceRepository -Name $repoName -ErrorAction SilentlyContinue
Remove-Item $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
