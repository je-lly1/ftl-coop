# Off-screen LAN launcher, synthetic game archives, loopback only.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
& "$root\scripts\assemble.ps1"
$compiler = & "$([Environment]::GetFolderPath('ProgramFilesX86'))\Microsoft Visual Studio\Installer\vswhere.exe" -products * -find 'MSBuild\**\Roslyn\csc.exe' | Select-Object -First 1
$dir = New-Item -ItemType Directory -Path "$root\bin\launcher-check-$([guid]::NewGuid().ToString('N'))"
$exe = Join-Path $dir.FullName "LauncherChecks.exe"
& $compiler /nologo /platform:x64 /main:FtlCoop.LauncherChecks /r:System.IO.Compression.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll "/out:$exe" "/res:$root\bin\coop.lua,coop.lua" "/win32manifest:$root\src\launcher\app.manifest" "$root\src\*.cs" "$root\src\launcher\*.cs" "$PSScriptRoot\LauncherChecks.cs"
if ($LASTEXITCODE) { throw 'Test build failed' }
& $exe
if ($LASTEXITCODE) { throw 'Launcher checks failed' }
Write-Host "Off-screen previews in $($dir.FullName)"
