# Compiles bin\FtlCoop.exe with the C# compiler from Visual Studio Build Tools.
param([switch]$PrivateSteam)
$definitions = @()
if ($PrivateSteam) { $definitions += '/define:PRIVATE_STEAM' }
$ErrorActionPreference = 'Stop'
& "$PSScriptRoot\assemble.ps1"
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$csc = & $vswhere -products * -latest -find 'MSBuild\**\Roslyn\csc.exe' | Select-Object -First 1
if (-not $csc) { $csc = & $vswhere -products * -find 'MSBuild\**\Roslyn\csc.exe' | Select-Object -First 1 }
if (-not $csc) { throw 'No C# compiler found. Install Visual Studio Build Tools.' }
New-Item -ItemType Directory -Force "$PSScriptRoot\bin" | Out-Null
& $csc @definitions /nologo /optimize "/res:$PSScriptRoot\LICENSE,LICENSE" "/res:$PSScriptRoot\THIRD-PARTY-NOTICES.md,THIRD-PARTY-NOTICES.md" /platform:x64 /warn:4 "/out:$PSScriptRoot\bin\FtlCoop.exe" `
    /r:System.IO.Compression.dll "$PSScriptRoot\src\*.cs"
if ($LASTEXITCODE -ne 0) { throw "Compile failed ($LASTEXITCODE)" }
Write-Host "Built $PSScriptRoot\bin\FtlCoop.exe"
