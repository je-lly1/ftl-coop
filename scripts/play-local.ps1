# Starts both copies on this PC and links them. Closes the bridges once both games are closed.
# -Level 1, 2 or 3 picks the co-op difficulty (Easy, Normal, Hard), -Veterans turns on veteran enemies.
# -Steam links them through Steam's connections instead of plain TCP (over this PC's loopback address; Steam must run).
param([int]$Level = 0, [switch]$Veterans, [switch]$Steam)
$repoRoot = Split-Path -Parent $PSScriptRoot
$ErrorActionPreference = 'Stop'
$rules = $(if ($Level -ge 1) { " --level $Level" } else { '' }) + $(if ($Veterans) { ' --veterans' } else { '' })
$link = $(if ($Steam) { ' --steam-local' } else { '' })
$games = foreach ($p in 'p1', 'p2') {
    Start-Process "$repoRoot\instances\$p\FTLGame.exe" -WorkingDirectory "$repoRoot\instances\$p" -PassThru
}
$bridges = @(
    Start-Process "$repoRoot\bin\FtlCoop.exe" -ArgumentList "host --game `"$repoRoot\instances\p1`"$rules$link" -WindowStyle Minimized -PassThru
    Start-Process "$repoRoot\bin\FtlCoop.exe" -ArgumentList "join --game `"$repoRoot\instances\p2`"$link" -WindowStyle Minimized -PassThru
)
Write-Host 'Both games are starting. Wait for "CO-OP: connected" at the bottom of each window, then start a new game in both.'
try { $games | Wait-Process } finally { $bridges | Where-Object { -not $_.HasExited } | Stop-Process }
