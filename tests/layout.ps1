# Check the two views of the shared block, including the final checksum word.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$cs = [IO.File]::ReadAllText("$root\src\Bridge.cs")
$lua = [IO.File]::ReadAllText("$root\bin\coop.lua") -replace '(?m)--.*$', ''
$constants = @{}
foreach ($m in [regex]::Matches($cs,'public const int (\w+) = (\d+);')) {
    $constants[$m.Groups[1].Value] = [int]$m.Groups[2].Value
}
$numbers = @{}
foreach ($m in [regex]::Matches($lua,'(?m)^(?:local )?((?:more\.)?[A-Z_]+(?:, (?:more\.)?[A-Z_]+)*) = (\d+(?:, \d+)*)\s*$')) {
    $names = $m.Groups[1].Value.Replace('more.', '').Split(',')
    $values = $m.Groups[2].Value.Split(',')
    if ($names.Count -ne $values.Count) { throw "Bad declaration $m" }
    for ($i=0; $i -lt $names.Count; $i++) { $numbers[$names[$i].Trim()] = [int]$values[$i] }
}
foreach ($name in 'Version','Words','OutAt','RoleAt','ConnectedAt','PeerAt','PingAt','ClickAt','SettingsAt','FrameWords') {
    $key = $name -replace 'At$','' -replace 'FrameWords','FRAME_WORDS'
    if (!$constants.ContainsKey($name) -or $numbers[$key] -ne $constants[$name]) { throw "Mismatch for $name in Bridge.cs and coop.lua" }
}
if ($lua -notmatch "box\[$($constants.VersionAt)\] = VERSION" -or $lua -notmatch "box\[$($constants.SessionAt)\]" -or
    $numbers.OUT+$numbers.FRAME_WORDS -ne $numbers.ROLE -or $numbers.PEER+$numbers.FRAME_WORDS -ne $numbers.WORDS -or
    $numbers.JITTER -ne $numbers.PING+1 -or $numbers.CLICK+3 -ne $numbers.SETTINGS -or $numbers.SETTINGS+1 -ne $numbers.PEER) {
    throw 'Invalid mailbox boundaries'
}
$occupied = @{}
function Reserve-Fields([string]$label, [int]$start, [int]$length) {
    if ($start -lt 0 -or $length -le 0 -or $start+$length -ge $numbers.FRAME_WORDS) { throw "$label outside frame" }
    for ($i=$start; $i -lt $start+$length; $i++) {
        if ($occupied.ContainsKey($i)) { throw "$label overlaps $($occupied[$i]) at $i" }
        $occupied[$i]=$label
    }
}
foreach ($table in 'F','S','T','X') {
    $block = [regex]::Match($lua,"local $table = \{([^}]+)\}").Groups[1].Value
    if (!$block) { throw "Missing table $table" }
    foreach ($m in [regex]::Matches($block,'(\w+) = (\d+)')) {
        $length = if ($table -eq 'S') { $numbers.SYSTEMS } else { 1 }
        Reserve-Fields "$table.$($m.Groups[1].Value)" $m.Groups[2].Value $length
    }
}
$extras = [regex]::Match($lua,'local more = \{([^}]+)\}').Groups[1].Value
foreach ($m in [regex]::Matches($extras,'(\w+) = (\d+)')) { $numbers[$m.Groups[1].Value]=[int]$m.Groups[2].Value }
$n=$numbers
Reserve-Fields weapons $n.CHARGE $n.WEAPONS
foreach ($key in 'ROOM_STATE','MADE','MADE_SEEN') { Reserve-Fields $key $n[$key] $n.ROOMS }
foreach ($key in 'HACKED','LOCKS') { Reserve-Fields $key $n[$key] $n.SYSTEMS }
foreach ($key in 'CREW_DEALT','CREW_SEEN') { Reserve-Fields $key $n[$key] ($n.ENEMY_CREW+2*$n.BOARDERS) }
Reserve-Fields standins $n.STAND_INS (2*$n.BOARDERS)
Reserve-Fields returned $n.LENT_BACK $n.LEND_SLOTS
Reserve-Fields fleet $n.FLEET (2*$n.FLEET_SLOTS)
Reserve-Fields drones $n.DRONES (2*$n.DRONE_SLOTS)
$stats = [regex]::Match($lua,'(?s)more.STAT_LIST = \{(.*?)\n\}').Groups[1].Value
Reserve-Fields stats $n.STATS ([regex]::Matches($stats,'\{"').Count)
Reserve-Fields shots $n.SHOTS ($n.SHOT_SLOTS*$n.SHOT_WORDS)
Reserve-Fields ship $n.SHIP ($n.CREW_AT+$n.CREW*$n.CREW_WORDS)
Reserve-Fields choices $n.CHOICES ($n.CHOICE_SLOTS*$n.CHOICE_WORDS)
Reserve-Fields people $n.PEOPLE (($n.ENEMY_CREW+$n.BOARDERS)*$n.PERSON_WORDS)
Reserve-Fields gifts $n.GIFTS ($n.GIFT_SLOTS*$n.GIFT_WORDS)
Reserve-Fields equipment $n.EQUIP ($n.EQUIP_SLOTS+1)
Reserve-Fields rules $n.RULES 2
Reserve-Fields helpers $n.LEND ($n.LEND_SLOTS*$n.LEND_WORDS)
Reserve-Fields rescue $n.DOWN 3
Reserve-Fields health 2055 $n.LEND_SLOTS
Reserve-Fields lobby $n.MENU_AT 7
Write-Host "Layout v$($n.VERSION) verified, $($n.FRAME_WORDS) words per frame"
