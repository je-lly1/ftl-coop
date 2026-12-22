# Run after both build scripts. All negative tests are offline and use a unique temp folder.
param([string]$Cache = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$version = & "$root\scripts\version.ps1"
$bridge = Join-Path $root 'bin\FtlCoop.exe'
$package = Join-Path $root "dist\v$version"
$launcher = Join-Path $package 'FTL Co-op.exe'
$allowed = @('FTL Co-op.exe','LICENSE','THIRD-PARTY-NOTICES.md')
if (Compare-Object $allowed (Get-ChildItem -Force -LiteralPath $package).Name) { throw 'Unexpected package contents' }
$asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($launcher))
if ($asm.GetName().Version.ToString() -ne '0.6.0.0') { throw 'Version mismatch' }
$flags = [Reflection.BindingFlags]'Public,Static'
if ($asm.GetType('FtlCoop.Steam').GetField('Enabled',$flags).GetValue($null)) { throw 'Private Steam build in default output' }
$files = @{'coop.lua'='bin\coop.lua'; 'LICENSE'='LICENSE'; 'THIRD-PARTY-NOTICES.md'='THIRD-PARTY-NOTICES.md'}
if (Compare-Object @($files.Keys) $asm.GetManifestResourceNames()) { throw 'Unexpected embedded resources' }
foreach ($name in $files.Keys) {
    $stream = $asm.GetManifestResourceStream($name)
    try {
        if ((Get-FileHash -InputStream $stream).Hash -ne (Get-FileHash -LiteralPath (Join-Path $root $files[$name])).Hash) {
            throw "Resource mismatch for $name"
        }
    } finally { $stream.Dispose() }
}
Write-Host 'Default package, version, notices, game script and Steam setting verified.'
$tmp = New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))
function Assert-DependencyRejected([string]$Reason) {
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $bridge
    $info.Arguments = 'dependencies --out "' + $tmp.FullName + '"'
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($info)
    $err = $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    if ($p.ExitCode -ne 1 -or !$err.Contains($Reason)) { throw "Expected $Reason, got $err" }
    $p.Dispose()
}
Assert-DependencyRejected 'Missing'
$file = Join-Path $tmp.FullName 'FTL.Hyperspace.1.23.2-Windows.zip'
try {
    [IO.File]::WriteAllBytes($file,[byte[]]@(1,2))
    Assert-DependencyRejected 'Incomplete file'
    [IO.File]::WriteAllBytes($file,[byte[]]::new(15171493))
    Assert-DependencyRejected 'Verification failed'
    [IO.File]::WriteAllBytes($file,[byte[]]::new(15171494))
    Assert-DependencyRejected 'Unexpected size'
} finally {
    [IO.File]::Delete($file)
    [IO.Directory]::Delete($tmp.FullName, $false)
}
Write-Host 'Missing, truncated, altered and oversized dependency tests passed.'
if ($Cache) {
    & $bridge dependencies --out $Cache
    if ($LASTEXITCODE) { throw 'Offline cache check failed' }
}
