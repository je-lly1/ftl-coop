# Lexically combine the Lua modules. No disk I/O or module loader in FTL.
$ErrorActionPreference = 'Stop'
$folder = Join-Path $PSScriptRoot 'mod'
$source = [IO.File]::ReadAllText((Join-Path $folder 'coop.lua'))
$scriptText = [regex]::Replace($source,'(?m)^-- @include ([a-z]+\.lua)\r?\n',{
    param($match)
    [IO.File]::ReadAllText((Join-Path $folder $match.Groups[1].Value))
})
if ($scriptText.Contains('@include')) { throw 'Invalid Lua include' }
$null = New-Item -ItemType Directory -Force -Path (Join-Path $PSScriptRoot 'bin')
[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'bin\coop.lua'),$scriptText.Replace("`r`n","`n"))
