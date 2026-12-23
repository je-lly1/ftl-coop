# Only disposable copies are modified. No download, game launch or real save access.
param([Parameter(Mandatory=$true)][string]$Ftl,[Parameter(Mandatory=$true)][string]$Cache,
      [Parameter(Mandatory=$true)][string]$Setup)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root=Split-Path $PSScriptRoot
$lab=Join-Path $root ('bin\test-mods-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $lab | Out-Null
Write-Host "Testing mod installs in $lab"
$asm=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($Setup))
$install=$asm.GetType('FtlCoop.Install',$true)
$pkg=$asm.GetType('FtlCoop.PkgArchive',$true)
$patcher=$asm.GetType('FtlCoop.Bps',$true)
$mods=$asm.GetType('FtlCoop.ModInstaller',$true)
$flags=[Reflection.BindingFlags]'NonPublic,Instance'
function New-TestPlan([string]$dir) {
    [Activator]::CreateInstance($install,$flags,$null,@($true,$dir),$null)
}
$deny=[Func[string,bool]]{param($message) throw "Unexpected download prompt $message"}
$say=[Action[string]]{param($message) Write-Host $message}
$confirm=[Func[string,bool]]{param($message) $script:warning=$message; return $script:allow}
$apply=$install.GetMethod('ApplyDirect',$flags)
$remove=$install.GetMethod('RemoveDirect',$flags)
$callback=$install.GetField('ConfirmSource',$flags)
$merge=$asm.GetType('FtlCoop.ExistingMods',$true).GetMethod('Merge',[Reflection.BindingFlags]'NonPublic,Static')
$minimal=$merge.Invoke($null,@('<FTL><version>^1.23.2</version></FTL>','coop'))
if(!$minimal.Contains('<prefix>coop</prefix>') -or !$minimal.Contains('enabled="true"') -or !$minimal.Contains('data/coop.lua')){throw 'Missing defaults'}
foreach($invalid in '<FTL><scripts/><scripts/></FTL>','<FTL><version>^1.24.0</version></FTL>','<FTL><saveFile><prefix>hs</prefix><prefix>mv</prefix></saveFile></FTL>'){
    try { $null=$merge.Invoke($null,@($invalid,'coop')); throw 'Merged an incompatible configuration' }
    catch { if($_.Exception.GetBaseException() -isnot [IO.InvalidDataException]){throw} }
}
$source=@("$Ftl\FTLGame.exe","$Ftl\ftl.dat")
$before=(Get-FileHash -LiteralPath $source).Hash
$exe=$patcher::Apply([IO.File]::ReadAllBytes("$Cache\Steam-1.6.14.bps"),[IO.File]::ReadAllBytes($source[0]))
$hs=[IO.Compression.ZipFile]::OpenRead("$Cache\FTL.Hyperspace.1.23.2-Windows.zip")
try {
    foreach($name in 'Hyperspace','Multiverse') {
        $dir="$lab\$name"
        $backups="$lab\$name-snapshots"
        New-Item -ItemType Directory $dir | Out-Null
        foreach($file in 'bass.dll','bassmix.dll','steam_api.dll','steam_wrapper.dll'){
            Copy-Item -LiteralPath "$Ftl\$file" -Destination $dir
        }
        [IO.File]::WriteAllBytes("$dir\FTLGame.exe",$exe)
        $archive=[Activator]::CreateInstance($pkg,@($source[1]))
        $mod=($hs.Entries | Where-Object Name -eq 'Hyperspace.ftl').Open()
        try { $mods::Install($archive,$mod) } finally { $mod.Dispose() }
        foreach($entry in $hs.Entries | Where-Object Name -in 'Hyperspace.dll','xinput1_4.dll'){
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,"$dir\$($entry.Name)")
        }
        if($name -eq 'Multiverse'){
            # Synthetic overhaul. Preserve commented examples, custom scripts and archive entries.
            $xml='<FTL><!-- <scripts/> <prefix>hs</prefix> --><saveFile><prefix>mv</prefix></saveFile><scripts><script>data/multiverse.lua</script></scripts><seeds enabled="true" allowMetaVars="false"/></FTL>'
            $archive.Write('data/hyperspace.xml',[Text.Encoding]::UTF8.GetBytes($xml))
            $archive.Write('data/multiverse.lua',[Text.Encoding]::UTF8.GetBytes('-- keep this file'))
            [IO.File]::WriteAllText("$dir\Hyperspace.dll",'stand-in for an older runtime')
        }
        $archive.Save("$dir\ftl.dat")
        $initial=(Get-FileHash -LiteralPath (Get-ChildItem $dir -File).FullName).Hash
        $plan=New-TestPlan $dir
        $callback.SetValue($plan,$confirm)
        $params=@($Cache,"$lab\isolated-saves",$backups,$deny,$say)
        $script:allow=$false
        $script:warning=''
        try { $null=$apply.Invoke($plan,$params); throw 'Ignored cancellation' }
        catch { if($_.Exception.GetBaseException() -isnot [OperationCanceledException]){throw} }
        if($script:warning -notlike "Detected $name*"){throw "Wrong detection $script:warning"}
        if((Test-Path $backups) -or (Compare-Object $initial (Get-FileHash -LiteralPath (Get-ChildItem $dir -File).FullName).Hash)){throw 'Wrote before consent'}
        $script:allow=$true
        $script:warning=''
        $null=$apply.Invoke($plan,$params)
        if($script:warning -notlike "Detected $name*"){throw 'No second confirmation'}
        $installed=[Activator]::CreateInstance($pkg,@("$dir\ftl.dat"))
        $xml=[Text.Encoding]::UTF8.GetString($installed.Read('data/hyperspace.xml'))
        if(!$installed.Contains('data/coop.lua') -or ([regex]::Matches($xml,'data/coop\.lua')).Count -ne 1 -or !$xml.Contains('<prefix>coop_steam</prefix>')){throw 'Wrong co-op registration'}
        if($name -eq 'Multiverse'){
            if(!$xml.Contains('<script>data/multiverse.lua</script><script>data/coop.lua</script>') -or
                !$xml.Contains('<!-- <scripts/> <prefix>hs</prefix> -->') -or
                [Text.Encoding]::UTF8.GetString($installed.Read('data/multiverse.lua')) -ne '-- keep this file'){throw 'Overwrote mod content'}
        }
        $plan=$install.GetMethod('Detect',[Reflection.BindingFlags]'NonPublic,Static').Invoke($null,@($dir))
        if(!$plan){throw 'Scan missed direct install'}
        if($install.GetMethod('DirectAction',$flags).Invoke($plan,@()) -ne 'Uninstall'){throw 'Cannot reopen'}
        $backup="$dir\FTL-Coop-PreviousMod\Hyperspace.dll.bak"
        $original=[IO.File]::ReadAllBytes($backup)
        [IO.File]::AppendAllText($backup,'damaged')
        try { $null=$remove.Invoke($plan,@()); throw 'Restored damaged backup' }
        catch { if($_.Exception.ToString() -notlike '*Previous mod files changed*'){throw} }
        [IO.File]::WriteAllBytes($backup,$original)
        $null=$remove.Invoke($plan,@())
        if((Test-Path "$dir\FTL-Coop-PreviousMod") -or (Compare-Object $initial (Get-FileHash -LiteralPath (Get-ChildItem $dir -File).FullName).Hash)){throw 'Uninstall did not restore original files'}
        if($name -eq 'Multiverse'){
            $plan=New-TestPlan "$lab\separate"
            $callback.SetValue($plan,$confirm)
            $script:warning=''
            $install.GetMethod('Apply',$flags).Invoke($plan,@($dir,$Cache,$deny,'Install',$say))
            if($script:warning -notlike "Detected $name*" -or !(Test-Path "$lab\separate\game\ftl.dat")){throw 'Separate copy not confirmed'}
            if(Compare-Object $initial (Get-FileHash -LiteralPath (Get-ChildItem $dir -File).FullName).Hash){throw 'Modified source'}
        }
        Write-Host "$name detection, cancellation, merge and restoration passed"
    }
} finally { $hs.Dispose() }
if(Compare-Object $before (Get-FileHash -LiteralPath $source).Hash){throw 'Original game changed'}
