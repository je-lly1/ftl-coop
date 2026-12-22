$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$compiler = & "$([Environment]::GetFolderPath('ProgramFilesX86'))\Microsoft Visual Studio\Installer\vswhere.exe" -products * -find 'MSBuild\**\Roslyn\csc.exe' | Select-Object -First 1
$exe = Join-Path $env:TEMP ("ftl-test-" + [guid]::NewGuid() + ".exe")
& $compiler /nologo /main:FtlCoop.Safety /r:System.IO.Compression.dll "/out:$exe" "$root\src\*.cs" "$root\src\launcher\Lan.cs" "$root\src\launcher\Lobby.cs" "$root\src\launcher\SessionReport.cs" "$PSScriptRoot\Safety.cs"
if ($LASTEXITCODE) { throw 'Test build failed' }
& $exe
if ($LASTEXITCODE) { throw 'Safety tests failed' }
