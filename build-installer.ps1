# Windows beta installer. Both launchers and the pinned Valve redistributable are embedded.
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$SteamSdkZip)
$ErrorActionPreference = 'Stop'
$version = & "$PSScriptRoot\version.ps1"
$lan = Join-Path $PSScriptRoot "dist\v$version"
$steam = Join-Path $PSScriptRoot "dist\private-steam\v$version"
$out = Join-Path $PSScriptRoot "dist\private-steam\setup-$version"
& "$PSScriptRoot\build.ps1"
& "$PSScriptRoot\build-launcher.ps1"
& "$PSScriptRoot\build-launcher.ps1" -PrivateSteam -SteamSdkZip $SteamSdkZip
& "$PSScriptRoot\tests\dependencies.ps1"
& "$PSScriptRoot\tests\steam.ps1" -Dir $lan
& "$PSScriptRoot\tests\steam.ps1" -Dir $steam -PrivateSteam
& "$PSScriptRoot\tests\restore.ps1"
$files = [ordered]@{
    'LanLauncher' = "$lan\FTL Co-op.exe"
    'SteamLauncher' = "$steam\FTL Co-op.exe"
    'steam_api64.dll' = "$steam\steam_api64.dll"
    'coop.lua' = "$PSScriptRoot\bin\coop.lua"
    'LICENSE' = "$PSScriptRoot\LICENSE"
    'THIRD-PARTY-NOTICES.md' = "$PSScriptRoot\THIRD-PARTY-NOTICES.md"
    'SECURITY.md' = "$PSScriptRoot\SECURITY.md"
    'PLAYTEST.txt' = "$PSScriptRoot\docs\PLAYTEST.txt"
}
$pins = "$PSScriptRoot\bin\installer-pins.txt"
$files.Keys | ForEach-Object { $_ + '|' + (Get-FileHash -LiteralPath $files[$_]).Hash } | Set-Content -Encoding ascii -LiteralPath $pins
$files['pins'] = $pins
$resources = foreach ($name in $files.Keys) { "/res:$($files[$name]),$name" }
$vswhere = "$([Environment]::GetFolderPath('ProgramFilesX86'))\Microsoft Visual Studio\Installer\vswhere.exe"
$csc = & $vswhere -products * -find 'MSBuild\**\Roslyn\csc.exe' | Select-Object -First 1
if (!$csc) { throw 'Visual Studio Build Tools with Roslyn required' }
New-Item -ItemType Directory -Force $out | Out-Null
$exe = Join-Path $out 'FTL-Coop-Setup.exe'
& $csc /nologo /target:winexe /deterministic /platform:x64 /define:COMBINED_SETUP /warn:4 /optimize @resources "/out:$exe" "/win32manifest:$PSScriptRoot\src\launcher\app.manifest" /r:System.IO.Compression.dll /r:Microsoft.CSharp.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll "$PSScriptRoot\src\Dependencies.cs" "$PSScriptRoot\src\InstallGuard.cs" "$PSScriptRoot\src\GameFiles.cs" "$PSScriptRoot\src\launcher\GameLocation.cs" "$PSScriptRoot\src\installer\*.cs"
if ($LASTEXITCODE) { throw 'Setup compilation failed' }
$asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe))
if (Compare-Object @($files.Keys) $asm.GetManifestResourceNames()) { throw 'Unexpected embedded installer files' }
foreach ($name in $files.Keys) {
    $s = $asm.GetManifestResourceStream($name)
    try {
        if ((Get-FileHash -InputStream $s).Hash -ne (Get-FileHash -LiteralPath $files[$name]).Hash) { throw "Installer resource mismatch for $name" }
    } finally { $s.Dispose() }
}
if ((Get-Item -LiteralPath $exe).VersionInfo.ProductVersion -ne $version) { throw 'Installer version mismatch' }
(Get-FileHash -LiteralPath $exe).Hash + '  FTL-Coop-Setup.exe' | Set-Content -Encoding ascii -LiteralPath "$exe.sha256"
Write-Host "Verified $exe"
