# Exercise the exact packaged setup engine in unique temporary directories.
# FTL is read only. No real shortcuts, saves or Steam sessions.
param([Parameter(Mandatory=$true)][string]$Ftl,[Parameter(Mandatory=$true)][string]$Cache,
      [string]$Beta2Dist = '', [switch]$FreshCache, [string]$TestEngine, [string]$Lan, [string]$SteamBuild)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$version = & "$root\scripts\version.ps1"
$dist = "$root\dist"
$setup = "$dist\private-steam\setup-$version\FTL-Coop-Setup.exe"
if ($TestEngine) { $setup = $TestEngine }
$lab = Join-Path $root ('bin\test-setup-' + [guid]::NewGuid().ToString('N'))
$source = @("$Ftl\FTLGame.exe","$Ftl\ftl.dat")
$original = (Get-FileHash -LiteralPath $source).Hash
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.IO.Compression
$asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($setup))
$engine = $asm.GetType('FtlCoop.Install',$true)
$guard = $asm.GetType('FtlCoop.InstallGuard',$true)
$detect = $engine.GetMethod('Detect',[Reflection.BindingFlags]'Static,NonPublic')
$find = $engine.GetMethod('FindCopies',[Reflection.BindingFlags]'Static,NonPublic')
$flags = [Reflection.BindingFlags]'NonPublic,Instance'
$consent = [Func[string,bool]]{param($patch) return [bool]$FreshCache}
$deny = [Func[string,bool]]{param($patch) return $false}
$report = [Action[string]]{param($message) Write-Host $message}
function New-SetupPlan([bool]$SteamMode,[string]$Folder) {
    [Activator]::CreateInstance($engine,$flags,$null,[object[]]@($SteamMode,$Folder),$null)
}
function Invoke-SetupStep($Plan,[string]$Method,[object[]]$Parameters=@()) {
    $engine.GetMethod($Method,$flags).Invoke($Plan,$Parameters)
}
function Assert-Blocked([scriptblock]$Operation,[string]$Expected) {
    try { & $Operation } catch {
        if ($_.Exception.GetBaseException().Message -notmatch $Expected) {throw}
        return
    }
    throw "Expected refusal matching $Expected"
}
$null = New-Item -Path $lab -ItemType Directory
if ($FreshCache) { $Cache = "$lab\cache" }
$unknown = "$lab\unrelated"
$null = New-Item -ItemType Directory -Path $unknown
[IO.File]::WriteAllText("$unknown\private.txt",'keep')
Assert-Blocked { Invoke-SetupStep (New-SetupPlan $true $unknown) State } 'empty folder'
$inside = New-SetupPlan $true "$Ftl\blocked"
Assert-Blocked { Invoke-SetupStep $inside Apply @($Ftl,$Cache,$deny,'Install',$report) } 'must be separate'
foreach ($steam in $true,$false) {
    $prefix = if ($steam) { 'coop_steam' } else { 'coop' }
    $base = if ($steam) { "$dist\private-steam" } else { $dist }
    $target = "$lab\$prefix"
    $exe = "$target\FTL Co-op.exe"
    $package = if ($TestEngine) { if ($steam) { $SteamBuild } else { $Lan } } else { "$base\v$version" }
    $pin = (Get-FileHash -LiteralPath "$package\FTL Co-op.exe").Hash
    $plan = New-SetupPlan $steam $target
    if ((Invoke-SetupStep $plan State) -ne 'Install') {throw 'New install not recognized'}
    Assert-Blocked { Invoke-SetupStep $plan Apply @($Ftl,"$lab\missing",$deny,'Install',$report) } 'cancel'
    if (Test-Path -LiteralPath $target) { throw 'Cancelled install wrote to destination' }
    Invoke-SetupStep $plan Apply @($Ftl,$Cache,$consent,'Install',$report)
    if ((Get-FileHash -LiteralPath $exe).Hash -ne $pin -or !$guard::Matches("$target\game",$prefix)) { throw 'Install failed' }
    if ((Test-Path -LiteralPath "$target\steam_api64.dll") -ne $steam) {throw 'Wrong runtime selection'}
    if ($steam -and (Get-FileHash -LiteralPath "$target\steam_api64.dll").Hash -ne 'E6D9BAFB9A41E42FBA7B21553DB49F8719027AF3F0DEB23FF86CFC44D60E776D') {throw 'Steam runtime mismatch'}
    $found = $find.Invoke($null,(,[object][string[]]@($unknown,$Ftl,$target,"$target\",$target.ToUpperInvariant())))
    if ($found.Count -ne 1 -or $engine.GetProperty('InPlace',$flags).GetValue($found[0]) -or
        $engine.GetProperty('SteamEdition',$flags).GetValue($found[0]) -ne $steam -or
        (Invoke-SetupStep $found[0] State) -ne 'Repair') { throw 'Reopen and deduplicate failed' }
    $opposite = New-SetupPlan (!$steam) $target
    Assert-Blocked { Invoke-SetupStep $opposite State } 'edition|separate LAN'
    $null = New-Item -ItemType Directory -Path "$target\backups"
    [IO.File]::WriteAllText("$target\backups\restore.pending",'test')
    if ($detect.Invoke($null,@($target))) { throw 'Rewind pending at discovery' }
    Assert-Blocked { Invoke-SetupStep $plan State } 'pending'
    Assert-Blocked { Invoke-SetupStep $plan Remove } 'pending'
    [IO.File]::Delete("$target\backups\restore.pending")
    [IO.File]::WriteAllText("$target\backups\test.bak",'keep')
    [IO.File]::WriteAllText("$target\game\settings.ini",'settings')
    [IO.File]::WriteAllText("$target\network.txt",'keep')
    if ($Beta2Dist) {
        $second = if ($steam) { "$Beta2Dist\private-steam" } else { $Beta2Dist }
        foreach ($release in 'beta.3','beta.4','beta.5','beta.6','beta.7','beta.8','beta.9') {
            $previous = "$second\v0.6.0-$release\FTL Co-op.exe"
            if (!(Test-Path -LiteralPath $previous)) {continue}
            [IO.File]::Copy($previous,$exe,$true)
            if ((Invoke-SetupStep $plan State) -ne 'Update') {throw "$release upgrade detection failed"}
            Invoke-SetupStep $plan Apply @($Ftl,"$lab\missing",$deny,'Update',$report)
            if ((Get-FileHash -LiteralPath $exe).Hash -ne $pin) {throw "$release upgrade failed"}
        }
        [IO.File]::Copy("$second\v0.6.0-beta.2\FTL Co-op.exe",$exe,$true)
        [IO.File]::Delete("$target\ftl-coop-install.txt")
        if ((Invoke-SetupStep $plan State) -ne 'Update') {throw 'beta.2 upgrade detection failed'}
        Invoke-SetupStep $plan Apply @($Ftl,"$lab\missing",$deny,'Update',$report)
        if ((Get-FileHash -LiteralPath $exe).Hash -ne $pin) {throw 'Upgrade failed'}
    }
    # The beta installer must reject an experimental profile, even if its launcher is present.
    $saveName = "$target\game\save-name.txt"
    $originalPrefix = [IO.File]::ReadAllBytes($saveName)
    try {
        [IO.File]::WriteAllText($saveName, $(if ($steam) { 'coop_fleet_steam' } else { 'coop_fleet' }))
        $refused = $false
        try { Invoke-SetupStep $plan State } catch { $refused = $_.Exception.ToString() -match 'Another edition' }
        if (!$refused) { throw 'Experimental save profile was not protected' }
    } finally { [IO.File]::WriteAllBytes($saveName,$originalPrefix) }
    if ((Invoke-SetupStep $plan State) -ne 'Repair') {throw 'Repair detection failed'}
    # Model an older, intact copy after Steam fixed the original in the same folder.
    $archive = "$target\game\ftl.dat"
    $oldWrite = [datetime]'2001-01-01T00:00:00Z'
    [IO.File]::SetLastWriteTimeUtc($archive,$oldWrite)
    if (!$guard::Matches("$target\game",$prefix)) {throw 'Expected a valid prior receipt'}
    Invoke-SetupStep $plan Apply @($Ftl,$Cache,$deny,'Repair',$report)
    if ([IO.File]::GetLastWriteTimeUtc($archive) -eq $oldWrite -or
        [IO.File]::ReadAllText("$target\game\settings.ini") -ne 'settings' -or
        !$guard::Matches("$target\game",$prefix)) {throw 'Repair did not rebuild the intact copy'}
    # Let the launcher replacement succeed, then force a sharing violation on a later file.
    [IO.File]::WriteAllText($exe,'previous launcher')
    [IO.File]::WriteAllText("$target\PLAYTEST.txt",'locked')
    $held = [IO.File]::Open("$target\PLAYTEST.txt",'Open','Read','Read')
    try {
        $failed = $false
        try { Invoke-SetupStep $plan Apply @($Ftl,$Cache,$deny,'Repair',$report) }
        catch {
            if ($_.Exception.GetBaseException() -isnot [IO.IOException]) { throw }
            $failed = $true
        }
        if (!$failed -or [IO.File]::ReadAllText($exe) -ne 'previous launcher') {throw 'Partial upgrade rollback failed'}
    } finally { $held.Dispose() }
    [IO.File]::WriteAllText($exe,'damaged')
    if ($steam) { [IO.File]::Delete("$target\steam_api64.dll") }
    [IO.File]::Delete("$target\game\Hyperspace.dll")
    Invoke-SetupStep $plan Apply @($Ftl,$Cache,$deny,'Repair',$report)
    if (!$guard::Matches("$target\game",$prefix) -or (Get-FileHash -LiteralPath $exe).Hash -ne $pin -or
        (Test-Path -LiteralPath "$target\steam_api64.dll") -ne $steam -or
        [IO.File]::ReadAllText("$target\game\settings.ini") -ne 'settings') {throw 'Repair failed'}
    if ((Invoke-SetupStep $plan RecoveryFiles @($false)) -notmatch 'unlocks') { throw 'Cleanup was offered before a successful link' }
    [IO.File]::WriteAllText("$target\linked-version.txt",$version,[Text.Encoding]::ASCII)
    $abandoned = Get-ChildItem $lab -Directory -Filter "$prefix.stage-*" | Select-Object -First 1
    if (!$abandoned -or (Invoke-SetupStep $plan RecoveryFiles @($false)) -notmatch '\(staging\)') {throw 'Rollback inventory failed'}
    $personal = Join-Path $abandoned.FullName 'keep.txt'
    [IO.File]::WriteAllText($personal,'keep')
    Invoke-SetupStep $plan RecoveryFiles @($true) | Out-Null
    if (!(Test-Path -LiteralPath $personal) -or (Test-Path -LiteralPath (Join-Path $abandoned.FullName 'FTL Co-op.exe'))) {throw 'Staging cleanup boundary failed'}
    foreach ($previous in Get-ChildItem -LiteralPath $target -Directory -Filter 'previous-*') {
        $copy = Join-Path $previous.FullName 'game'
        if (Test-Path -LiteralPath $copy) { $guard::Remove($copy,$prefix) }
    }
    [IO.File]::WriteAllText("$target\PLAYTEST.txt",'modified')
    Invoke-SetupStep $plan Remove
    if ((Test-Path -LiteralPath $exe) -or (Test-Path -LiteralPath "$target\steam_api64.dll") -or
        (Test-Path -LiteralPath "$target\game\FTLGame.exe") -or [IO.File]::ReadAllText("$target\backups\test.bak") -ne 'keep' -or
        [IO.File]::ReadAllText("$target\network.txt") -ne 'keep' -or [IO.File]::ReadAllText("$target\PLAYTEST.txt") -ne 'modified') {
        throw 'Selective removal failed'
    }
    if ($detect.Invoke($null,@($target))) { throw 'Leftovers detected as an active install' }
    if ((Invoke-SetupStep $plan State) -ne 'Reinstall') { throw 'Residual install folder not recognized' }
    Write-Host "$prefix passed install, cancellation, edition isolation, pending restore, locked-file rollback, maintenance and selective removal."
}
if (Compare-Object $original (Get-FileHash -LiteralPath $source).Hash) {throw 'Source game changed'}
Write-Host "Original FTL game unchanged. Small synthetic test files retained in $lab"
