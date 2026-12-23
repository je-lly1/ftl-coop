# Build scripts and tests share the launcher's version.
$repoRoot = Split-Path -Parent $PSScriptRoot
$source = [IO.File]::ReadAllText((Join-Path $repoRoot 'src\Dependencies.cs'))
if ($source -notmatch 'public const string Version = "([0-9.]+-beta\.[0-9]+(?:\.[0-9]+)?)";') { throw 'Missing build version' }
$matches[1]
