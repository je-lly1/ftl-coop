# Use this trusted local script with a SHA-256 obtained independently from the maintainer.
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][string]$InstallDir,
    [Parameter(Mandatory)][string]$Launcher,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$ExpectedSha256
)
$ErrorActionPreference = 'Stop'
$root = (Get-Item -LiteralPath $InstallDir).FullName
$target = Join-Path $root 'FTL Co-op.exe'
$backupDir = Join-Path $root 'backups'
if (!(Test-Path -LiteralPath $target -PathType Leaf) -or !(Test-Path -LiteralPath (Join-Path $root 'game\coop-version.txt') -PathType Leaf) -or
    !(Test-Path -LiteralPath (Join-Path $root 'game\save-name.txt') -PathType Leaf) -or
    (Get-Content -LiteralPath (Join-Path $root 'game\save-name.txt') -Raw).Trim() -notin @('coop','coop_steam')) { throw 'Choose an installed co-op launcher folder.' }
if (Test-Path -LiteralPath (Join-Path $backupDir 'restore.pending')) { throw 'Finish the shared save restore before updating.' }
foreach ($name in $root,$target,$backupDir,(Join-Path $root 'game')) {
    if ((Test-Path -LiteralPath $name) -and ((Get-Item -LiteralPath $name -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Refusing a linked path.' }
}
if (Get-Process -Name 'FTL Co-op','FTLGame' -ErrorAction SilentlyContinue) { throw 'Close FTL and the launcher, including its tray icon, first.' }
$candidate = Get-Item -LiteralPath $Launcher
if ($candidate.Length -gt 16MB -or (Get-FileHash -LiteralPath $candidate.FullName -Algorithm SHA256).Hash -ne $ExpectedSha256) { throw 'Launcher hash mismatch or unexpected size.' }
$steam = (Get-Content -LiteralPath (Join-Path $root 'game\save-name.txt') -Raw).Trim() -eq 'coop_steam'
$product = if ($steam) { 'FTL Co-op Steam' } else { 'FTL Co-op LAN' }
if ($candidate.VersionInfo.ProductName -ne $product) { throw 'Use an update for the same edition. Install another edition separately.' }
if ($steam) {
    $runtime = Join-Path $root 'steam_api64.dll'
    if (!(Test-Path -LiteralPath $runtime -PathType Leaf) -or (Get-FileHash -LiteralPath $runtime).Hash -ne 'E6D9BAFB9A41E42FBA7B21553DB49F8719027AF3F0DEB23FF86CFC44D60E776D') {
        throw 'The installed Steam runtime is missing or different. Install the full matching Steam edition in a new folder.'
    }
}
if (!$PSCmdlet.ShouldProcess($target,'Back up and replace the launcher')) { return }
$stamp = [Guid]::NewGuid().ToString('N')
$previous = Join-Path $root "previous-$stamp.exe"
$temp = Join-Path $root "update-$stamp.tmp"
try {
    [IO.File]::Copy($candidate.FullName,$temp,$false)
    if ((Get-FileHash -LiteralPath $temp -Algorithm SHA256).Hash -ne $ExpectedSha256) { throw 'Staged copy failed verification.' }
    [IO.File]::Replace($temp,$target,$previous)
    Write-Output "Updated. Previous launcher saved at $previous"
} finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
