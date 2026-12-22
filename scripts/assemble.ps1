# Lexically combine the Lua modules. No disk I/O or module loader in FTL.
$repoRoot = Split-Path -Parent $PSScriptRoot
$ErrorActionPreference = 'Stop'
$folder = Join-Path $repoRoot 'mod'
$source = [IO.File]::ReadAllText((Join-Path $folder 'coop.lua'))
$scriptText = [regex]::Replace($source,'(?m)^-- @include ([a-z]+\.lua)\r?\n',{
    param($match)
    [IO.File]::ReadAllText((Join-Path $folder $match.Groups[1].Value))
})
if ($scriptText.Contains('@include')) { throw 'Invalid Lua include' }
$null = New-Item -ItemType Directory -Force -Path (Join-Path $repoRoot 'bin')
[IO.File]::WriteAllText((Join-Path $repoRoot 'bin\coop.lua'),$scriptText.Replace("`r`n","`n"))
