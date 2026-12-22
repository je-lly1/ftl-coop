# Builds the two modded FTL copies in instances\. The FTL install given is only read.
param([Parameter(Mandatory=$true)][string]$Ftl, [switch]$Download, [switch]$PrivateSteam)
$ErrorActionPreference = 'Stop'
& "$PSScriptRoot\build.ps1" -PrivateSteam:$PrivateSteam
$options = @()
if ($Download) { $options += '--download' }
& "$PSScriptRoot\bin\FtlCoop.exe" dependencies --ftl $Ftl --out "$PSScriptRoot\downloads" @options
if ($LASTEXITCODE -ne 0) { throw 'Dependencies missing or invalid. Use -Download for missing files.' }
& "$PSScriptRoot\bin\FtlCoop.exe" setup --ftl $Ftl --mod "$PSScriptRoot\bin" --out "$PSScriptRoot\instances" `
    --hyperspace "$PSScriptRoot\downloads\FTL.Hyperspace.1.23.2-Windows.zip"
if ($LASTEXITCODE -ne 0) { throw 'Setup failed' }
