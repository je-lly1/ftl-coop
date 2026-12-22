# Optional integration test with your own FTL install and verified local dependencies.
# Builds two disposable game copies without running a game or opening a player's saves.
param([Parameter(Mandatory=$true)][string]$Ftl, [Parameter(Mandatory=$true)][string]$Cache)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$version = & "$root\scripts\version.ps1"
$lab = Join-Path $root ('bin\install-test-' + [guid]::NewGuid().ToString('N'))
$source = @("$Ftl\FTLGame.exe","$Ftl\ftl.dat")
$before = (Get-FileHash -LiteralPath $source).Hash
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.IO.Compression
foreach ($edition in 'LAN','Steam-PRIVATE') {
    $base = if ($edition -eq 'LAN') { "$root\dist" } else { "$root\dist\private-steam" }
    $asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes("$base\v$version\FTL Co-op.exe"))
    $flags = [Reflection.BindingFlags]'Public,NonPublic,Static'
    $prefix = $asm.GetType('FtlCoop.Launcher').GetField('SavePrefix',$flags).GetValue($null)
    $parts = [Activator]::CreateInstance($asm.GetType('FtlCoop.Parts'),$true)
    $parts.Hyperspace = [IO.File]::ReadAllBytes("$Cache\FTL.Hyperspace.1.23.2-Windows.zip")
    $dependency = $asm.GetType('FtlCoop.Dependency')
    $parts.Rollback = [IO.File]::ReadAllBytes((Join-Path $Cache ($dependency::ForGame($Ftl)).Name))
    $stream = $asm.GetManifestResourceStream('coop.lua')
    $memory = [IO.MemoryStream]::new()
    try { $stream.CopyTo($memory); $parts.Script = $memory.ToArray() } finally { $stream.Dispose(); $memory.Dispose() }
    $game = Join-Path $lab $edition
    $copies = [Collections.Generic.Dictionary[string,string]]::new()
    $copies.Add($game,$prefix)
    $setup = $asm.GetType('FtlCoop.Setup')
    $guard = $asm.GetType('FtlCoop.InstallGuard')
    $setup::Run($Ftl,$parts,$copies,[Action[string]]{param($message) Write-Host $message})
    if (!$guard::Matches($game,$prefix)) { throw 'Receipt mismatch' }
    $archive = [Activator]::CreateInstance($asm.GetType('FtlCoop.PkgArchive'),[object[]]@("$game\ftl.dat"))
    $config = [Text.Encoding]::UTF8.GetString($archive.Read('data/hyperspace.xml'))
    if (!$config.Contains("<prefix>$prefix</prefix>")) { throw 'Incorrect game profile' }
    if ((Get-FileHash -LiteralPath "$game\FTLGame.exe").Hash -ne '76DF0AEDDADA8BE9CABEFD917964C9603C1BB5D4C08943362A463050996A746A') { throw 'Rollback mismatch' }
    $guard::Remove($game,$prefix)
    if (Test-Path -LiteralPath $game) { throw 'Temporary installation still present' }
    Write-Host "$edition copy verified and removed ($prefix)"
}
[IO.Directory]::Delete($lab)
if (Compare-Object $before (Get-FileHash -LiteralPath $source).Hash) { throw 'Source changed' }
Write-Host 'Original game executable and archive unchanged.'
