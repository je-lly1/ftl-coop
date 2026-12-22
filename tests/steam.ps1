# Offline checks against the actual launcher. No Steam login or game needed.
param([Parameter(Mandatory=$true)][string]$Dir, [switch]$PrivateSteam, [uint32]$SteamAppId = 212680)
$ErrorActionPreference = 'Stop'
$launcher = Join-Path $Dir 'FTL Co-op.exe'
$runtime = Join-Path $Dir 'steam_api64.dll'
$asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($launcher))
$steam = $asm.GetType('FtlCoop.Steam', $true)
$flags = [Reflection.BindingFlags]'Public,NonPublic,Static'
if ($steam.GetField('Enabled',$flags).GetValue($null) -ne [bool]$PrivateSteam) { throw 'Incorrect edition' }
if ($steam.GetField('AppId',$flags).GetValue($null) -ne $SteamAppId) { throw 'Unexpected App ID' }
$prefix = if ($PrivateSteam) { 'coop_steam' } else { 'coop' }
if ($asm.GetType('FtlCoop.Launcher').GetField('SavePrefix',$flags).GetValue($null) -ne $prefix) { throw 'Incorrect save prefix' }
$resources = @('coop.lua','LICENSE','THIRD-PARTY-NOTICES.md')
$files = @('FTL Co-op.exe','LICENSE','THIRD-PARTY-NOTICES.md')
if ($PrivateSteam) {
    $resources += 'steam-profile'
    $files += 'steam_api64.dll'
}
if (Compare-Object $resources $asm.GetManifestResourceNames()) { throw 'Unexpected launcher resources' }
if (Compare-Object $files (Get-ChildItem -Force -LiteralPath $Dir).Name) { throw 'Unexpected edition files' }
if ($steam::ValidRuntime($launcher)) { throw 'Incorrect runtime accepted' }
if ($steam::ValidRuntime($runtime) -ne [bool]$PrivateSteam) { throw 'Runtime validation failure' }
if (!$PrivateSteam -and !$steam::Start($runtime)) { throw 'Steam enabled in LAN build' }
if ($PrivateSteam) {
    $vswhere = "$([Environment]::GetFolderPath('ProgramFilesX86'))\Microsoft Visual Studio\Installer\vswhere.exe"
    $dumpbin = & $vswhere -products * -find 'VC\Tools\MSVC\**\bin\Hostx64\x64\dumpbin.exe' | Select-Object -First 1
    if (!$dumpbin) { throw 'Install the Visual C++ x64 build tools to verify Steam exports.' }
    $exports = & $dumpbin /nologo /exports $runtime
    if ($LASTEXITCODE) { throw 'Could not read runtime exports' }
    $imports = @($steam.GetMethods($flags) | Where-Object { $_.Name -like 'SteamAPI_*' -and ($_.Attributes -band [Reflection.MethodAttributes]::PinvokeImpl) })
    if ($imports.Count -lt 30) { throw 'Steam imports not found' }
    foreach ($method in $imports) {
        if (!($exports -cmatch ('\s' + [regex]::Escape($method.Name) + '\s*$'))) { throw "Missing export $($method.Name)" }
    }
    Write-Host "$($imports.Count) Steam imports checked against the Valve runtime."
}
$access = $steam.GetMethod('AccessProblem', $flags)
function Test-AccessDecision([bool]$Allow, [uint32]$App, [uint32]$Actual, [bool]$Online, [uint64]$UserId, [uint64]$Previous, [bool]$Subscribed, [bool]$Ftl) {
    $license = [Func[uint32,bool]]{ param($id)
        if ($id -ne 212680 -or $App -eq 212680) { throw 'Wrong related application query' }
        return $Ftl
    }
    $reason = $access.Invoke($null, [object[]]@($App,$Actual,$Online,$UserId,$Previous,$Subscribed,$license))
    if ($Allow -ne [string]::IsNullOrEmpty($reason)) { throw "Unexpected access decision for $App/$Actual ($reason)" }
}
Test-AccessDecision $true  212680 212680 $true  7 0 $true  $true
Test-AccessDecision $true  212680 212680 $true  7 7 $true  $true
Test-AccessDecision $false 212680 1      $true  7 0 $true  $true
Test-AccessDecision $false 212680 212680 $false 7 0 $true  $true
Test-AccessDecision $false 212680 212680 $true  0 0 $true  $true
Test-AccessDecision $false 212680 212680 $true  7 8 $true  $true
Test-AccessDecision $false 212680 212680 $true  7 0 $false $true
Test-AccessDecision $false 1      1      $true  7 0 $false $true
Test-AccessDecision $false 1      1      $true  7 0 $true  $false
Test-AccessDecision $true  1      1      $true  7 0 $true  $true
Write-Host 'Edition isolation, runtime pin and 10 license decisions passed.'
