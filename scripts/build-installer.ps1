# Windows beta installer. Both launchers and the pinned Valve redistributable are embedded.
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$SteamSdkZip)
$repoRoot = Split-Path -Parent $PSScriptRoot
$ErrorActionPreference = 'Stop'
$version = & "$PSScriptRoot\version.ps1"
$lan = Join-Path $repoRoot "dist\v$version"
$steam = Join-Path $repoRoot "dist\private-steam\v$version"
$out = Join-Path $repoRoot "dist\private-steam\setup-$version"
& "$PSScriptRoot\build.ps1"
& "$PSScriptRoot\build-launcher.ps1"
& "$PSScriptRoot\build-launcher.ps1" -PrivateSteam -SteamSdkZip $SteamSdkZip
& "$repoRoot\tests\dependencies.ps1"
& "$repoRoot\tests\steam.ps1" -Dir $lan
& "$repoRoot\tests\steam.ps1" -Dir $steam -PrivateSteam
& "$repoRoot\tests\restore.ps1"
$files = [ordered]@{
    'LanLauncher' = "$lan\FTL Co-op.exe"
    'SteamLauncher' = "$steam\FTL Co-op.exe"
    'steam_api64.dll' = "$steam\steam_api64.dll"
    'coop.lua' = "$repoRoot\bin\coop.lua"
    'LICENSE' = "$repoRoot\LICENSE"
    'THIRD-PARTY-NOTICES.md' = "$repoRoot\THIRD-PARTY-NOTICES.md"
    'SECURITY.md' = "$repoRoot\SECURITY.md"
    'PLAYTEST.txt' = "$repoRoot\docs\PLAYTEST.txt"
}
$pins = "$repoRoot\bin\installer-pins.txt"
$files.Keys | ForEach-Object { $_ + '|' + (Get-FileHash -LiteralPath $files[$_]).Hash } | Set-Content -Encoding ascii -LiteralPath $pins
$files['pins'] = $pins
$resources = foreach ($name in $files.Keys) { "/res:$($files[$name]),$name" }
$vswhere = "$([Environment]::GetFolderPath('ProgramFilesX86'))\Microsoft Visual Studio\Installer\vswhere.exe"
$csc = & $vswhere -products * -find 'MSBuild\**\Roslyn\csc.exe' | Select-Object -First 1
if (!$csc) { throw 'Visual Studio Build Tools with Roslyn required' }
New-Item -ItemType Directory -Force $out | Out-Null
$exe = Join-Path $out 'FTL-Coop-Setup.exe'
& $csc /nologo /target:winexe /deterministic /platform:x64 /define:COMBINED_SETUP /warn:4 /optimize @resources "/out:$exe" "/win32manifest:$repoRoot\src\launcher\app.manifest" /r:System.IO.Compression.dll /r:Microsoft.CSharp.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll "$repoRoot\src\Dependencies.cs" "$repoRoot\src\InstallGuard.cs" "$repoRoot\src\GameFiles.cs" "$repoRoot\src\launcher\GameLocation.cs" "$repoRoot\src\installer\*.cs"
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
