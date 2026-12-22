# Build scripts and tests share the launcher's version.
$source = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'src\Dependencies.cs'))
if ($source -notmatch 'public const string Version = "([0-9.]+-beta\.[0-9]+)";') { throw 'Missing build version' }
$matches[1]
