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
$play = $asm.GetType('FtlCoop.Launcher').GetMethod('SteamPlay',$flags)
function Test-SteamPlay([bool]$expected, [string[]]$launch) {
    if ($play.Invoke($null,(,[object]$launch)) -ne $expected) { throw "Wrong Steam Play mode for $launch" }
}
Test-SteamPlay ($PrivateSteam -and $SteamAppId -eq 212680) @('--steam-play','Z:\Steam test\FTLGame.exe','--host')
Test-SteamPlay $false @('--launcher')
Test-SteamPlay $false @('--join','--steam-play')
Test-SteamPlay $false @()
$launchLine = $asm.GetType('FtlCoop.Launcher').GetMethod('SteamLaunchOptions',$flags).Invoke($null,@('C:\Games\FTL Co-op.exe'))
if ($launchLine -cne '"C:\Games\FTL Co-op.exe" --steam-play %command%') { throw 'Wrong Steam launch options' }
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

# Exercise the callback object and its payload without opening Steam or sending anything.
if ([IntPtr]::Size -ne 8) { throw 'The launcher callback tests require x64 PowerShell.' }
$marshal = [Runtime.InteropServices.Marshal]
$cb = $steam.GetMethod('MakeCallback',$flags).Invoke($null,@())
$buf = $marshal::AllocHGlobal(264)
try {
    $vtable = $marshal::ReadIntPtr($cb)
    if ($marshal::ReadInt32($cb,12) -ne 337 -or $marshal::ReadInt32($cb,8) -ne 0) { throw 'Incorrect join callback ID or flags' }
    $size = $marshal::GetDelegateForFunctionPointer($marshal::ReadIntPtr($vtable,16),$steam.GetNestedType('JoinBytes','NonPublic'))
    if ($size.Invoke($cb) -ne 264) { throw 'Wrong invitation structure size' }
    $hostId = [uint64]76561198000000001
    $payload = $steam.GetMethod('InviteText',$flags).Invoke($null,@($hostId))
    # Both the Friends menu and direct invites must reach the same validated callback.
    $presence = @{}
    $capture = [Action[string,string]]{ param($key,$value) $presence[$key] = $value }
    $publish = $steam.GetMethod('WriteHostingPresence',$flags)
    foreach ($id in @($hostId,[uint64]0,$hostId,[uint64]0)) {
        $publish.Invoke($null,@($id,$capture))
        if ($id) {
            if ($presence['connect'] -cne $payload -or $presence['ftlcoop'] -cne 'host' -or !$presence['status']) { throw 'Open lobby missing Steam join data' }
        } elseif ($presence['connect'] -or $presence['ftlcoop'] -or $presence['status']) { throw 'Closed lobby still advertised' }
    }
    Write-Host 'Steam Friends open, clear and reopen presence passed.'
    $sender = $steam.GetField('acceptedFriend',$flags)
    foreach ($slot in 0,8) {
        $run = $marshal::GetDelegateForFunctionPointer($marshal::ReadIntPtr($vtable,$slot),$steam.GetNestedType('RunJoin','NonPublic'))
        foreach ($text in @('', 'bad', ($payload + ' extra'), '+ftlcoop_join 76561198000000002', $payload)) {
            $bytes = New-Object byte[] 264
            [BitConverter]::GetBytes($hostId).CopyTo($bytes,0)
            [Text.Encoding]::ASCII.GetBytes($text).CopyTo($bytes,8)
            $marshal::Copy($bytes,0,$buf,264)
            $run.Invoke($cb,$buf)
            $want = if ($text -ceq $payload) { $hostId } else { 0 }
            if ($sender.GetValue($null) -ne $want) { throw 'Join payload validation failed' }
            if ($steam::TakeInvite() -or $sender.GetValue($null) -ne 0) { throw 'Offline invitation was retained' }
        }
    }
    Write-Host 'Steam join callback layout, sender binding, malformed invitations and offline discard passed.'
} finally {
    $marshal::FreeHGlobal($buf)
    $marshal::FreeHGlobal($cb)
}
