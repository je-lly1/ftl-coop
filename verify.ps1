# Offline LAN release checks. Lua 5.3 is a development dependency only.
param([string]$Lua = 'lua5.3', [int]$Seed = 73)
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    & .\package.ps1
    & .\tests\layout.ps1
    & .\tests\safety.ps1
    & $Lua tests/regression.lua bin/coop.lua 1
    if ($LASTEXITCODE) { throw 'Regression tests failed' }
    & $Lua tests/sim.lua bin/coop.lua $Seed
    if ($LASTEXITCODE) { throw "Gameplay simulation failed for seed $Seed" }
    Write-Host "Offline LAN checks passed for seed $Seed"
} finally { Pop-Location }
