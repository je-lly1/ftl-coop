# Builds the two modded FTL copies in instances\. The FTL install given is only read.
param([Parameter(Mandatory=$true)][string]$Ftl, [switch]$Download, [switch]$PrivateSteam)
$repoRoot = Split-Path -Parent $PSScriptRoot
$ErrorActionPreference = 'Stop'
& "$PSScriptRoot\build.ps1" -PrivateSteam:$PrivateSteam
$options = @()
if ($Download) { $options += '--download' }
& "$repoRoot\bin\FtlCoop.exe" dependencies --ftl $Ftl --out "$repoRoot\downloads" @options
if ($LASTEXITCODE -ne 0) { throw 'Dependencies missing or invalid. Use -Download for missing files.' }
& "$repoRoot\bin\FtlCoop.exe" setup --ftl $Ftl --mod "$repoRoot\bin" --out "$repoRoot\instances" `
    --hyperspace "$repoRoot\downloads\FTL.Hyperspace.1.23.2-Windows.zip"
if ($LASTEXITCODE -ne 0) { throw 'Setup failed' }
