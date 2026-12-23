# Run only on a read-only source and a disposable paired QA checkpoint.
# Neither the system desktop nor the player's save directory is a destination.
param([Parameter(Mandatory=$true)][string]$Ftl, [Parameter(Mandatory=$true)][string]$Cache,
      [Parameter(Mandatory=$true)][string]$Previous,[Parameter(Mandatory=$true)][string]$Current,
      [Parameter(Mandatory=$true)][string]$TestPrefix)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.IO.Compression
$root=Split-Path $PSScriptRoot
$lab=Join-Path $root ('bin\migration-test-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $lab|Out-Null
Write-Host $lab
$published=@(
    'AB2C8D15C9359D3D649C8802DEE587772A141BC368F62D64E6C8FF4166EB2A9D' # beta.10
    '4FE003B0A978251BB3B87E4C63F3F81BD0C75ABEC1564036FD4B344BA0F1BEB7' # beta.12
)
if((Get-FileHash -LiteralPath $Previous).Hash -notin $published){throw 'Use the public beta.10 or beta.12 installer'}
$old=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($Previous)).GetType('FtlCoop.Install',$true)
$asm=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($Current))
$eng=$asm.GetType('FtlCoop.Install',$true)
$win=$asm.GetType('FtlCoop.SetupWindow',$true)
$dialog=$asm.GetType('FtlCoop.MigrationDialog',$true)
$flags=[Reflection.BindingFlags]'NonPublic,Instance'
$static=[Reflection.BindingFlags]'NonPublic,Static'
$detect=$eng.GetMethod('Detect',$static)
$deny=[Func[string,bool]]{param($patch) throw "Unexpected download $patch"}
$msg=[Action[string]]{param($step) Write-Host $step}
$source=@("$Ftl\FTLGame.exe","$Ftl\ftl.dat")
$stock=(Get-FileHash -LiteralPath $source).Hash
$members='continue.sav','prof.sav','prof_backup.sav','version.sav'
function Invoke-Plan($obj,$method,[object[]]$arguments=@()){
    $obj.GetType().GetMethod($method,$flags).Invoke($obj,$arguments)
}
function Assert-Identical($left,$right) {
    if((Get-FileHash -LiteralPath $left).Hash -ne (Get-FileHash -LiteralPath $right).Hash){throw "Mismatch $left / $right"}
}
function Assert-Rejected($pattern){
    try { $null=Invoke-Plan $plan ApplyDirect $parameters;throw 'Unexpectedly accepted migration' }
    catch {if($_.Exception.ToString() -notmatch $pattern){throw}}
    Assert-Identical $source[0] "$game\FTLGame.exe"
    Assert-Identical $source[1] "$game\ftl.dat"
    if((Test-Path "$game\ftl-coop-direct.txt") -or !(Test-Path "$prior\FTL Co-op.exe") -or !(Test-Path "$case\Desktop\$label.lnk")){throw 'Changed installation after failure'}
}
function New-TestShortcut($folder,$destination){
    $shell=New-Object -ComObject WScript.Shell
    $link=$shell.CreateShortcut("$case\$folder\$label.lnk")
    $link.TargetPath=$destination
    $link.WorkingDirectory=Split-Path $destination
    $link.Save()
}
foreach($online in $true,$false){
    $label=if($online){'FTL Co-op Steam'}else{'FTL Co-op LAN'}
    $prefix=if($online){'hs_coop_steam_'}else{'hs_coop_'}
    $case="$lab\$online"
    $prior="$case\Custom separate copy"
    $game="$case\Steam FTL"
    $homeDir="$case\Direct"
    $saves="$case\Saves"
    $snap="$case\Snapshots"
    foreach($p in "$case\Desktop","$case\Programs",$game,$homeDir,$saves){New-Item -ItemType Directory -Path $p | Out-Null}
    foreach($file in 'FTLGame.exe','ftl.dat','bass.dll','bassmix.dll','steam_api.dll','steam_wrapper.dll'){
        Copy-Item -LiteralPath "$Ftl\$file" -Destination $game
    }
    $legacy=[Activator]::CreateInstance($old,$flags,$null,@($online,$prior),$null)
    Invoke-Plan $legacy Apply @($game,$Cache,$deny,'Install',$msg)
    $from=$detect.Invoke($null,@($prior))
    if(!$from -or (Invoke-Plan $from State) -ne 'Update'){throw 'Update detection failed'}
    [IO.File]::WriteAllText("$prior\game\settings.ini","windowed=1`nsound=0")
    [IO.File]::WriteAllText("$game\settings.ini",'earlier Steam settings')
    [IO.File]::WriteAllText("$prior\player-name.txt",'Kestrel')
    [IO.File]::WriteAllText("$prior\difficulty.txt",'3 1')
    [IO.File]::WriteAllText("$prior\network.txt",'lan')
    [IO.File]::WriteAllText("$prior\personal.txt",'leave me alone')
    [IO.File]::WriteAllText("$homeDir\player-name.txt",'previous direct name')
    $null=New-Item -ItemType Directory "$prior\backups"
    [IO.File]::WriteAllText("$prior\backups\launcher.id",[guid]::NewGuid().ToString('N'))
    [IO.File]::WriteAllText("$prior\backups\unrelated.txt",'leave me alone')
    [IO.File]::WriteAllText("$prior\backups\restore.stage",'completed rewind')
    foreach($file in $members){Copy-Item -LiteralPath "$TestPrefix$file" -Destination "$saves\$prefix$file"}
    foreach($file in '123456789abcdef0.sav','before-restore.bak'){Copy-Item -LiteralPath "${TestPrefix}continue.sav" -Destination "$prior\backups\$file"}
    New-TestShortcut Desktop "$prior\FTL Co-op.exe"
    if($online){New-TestShortcut Programs "$prior\FTL Co-op.exe"}else{New-TestShortcut Programs "$case\Other\FTL Co-op.exe"}
    $plan=[Activator]::CreateInstance($eng,$flags,$null,@($true,$game),$null)
    foreach($f in @{DirectHome=$homeDir;DesktopFolder="$case\Desktop";ProgramsFolder="$case\Programs"}.GetEnumerator()){
        $eng.GetField($f.Key,$flags).SetValue($plan,$f.Value)
    }
    $parameters=@($Cache,$saves,$snap,$deny,$msg)
    $form=$win.GetConstructors($flags)[0].Invoke(@())
    try {
        Invoke-Plan $form SelectCopy @($from)
        $win.GetField('game',$flags).GetValue($form).Text=$game
        $win.GetField('direct',$flags).GetValue($form).Checked=$true
        $win.GetField('steam',$flags).GetValue($form).Checked=$true
        if($win.GetField('selectedSeparate',$flags).GetValue($form) -ne $prior){throw 'Forgot custom location'}
        $copies=$eng.GetMethod('FindCopies',$static).Invoke($null,(,[string[]]@($prior,$game)))
        if($copies.Count -ne 1){throw 'Invalid source scan'}
        foreach($scale in 1,1.25,1.5,2){
            $prompt=$dialog.GetConstructors($flags)[0].Invoke(@($plan,$copies,[single]$scale))
            try{
                $prompt.StartPosition='Manual'
                $prompt.Location=[Drawing.Point]::new(-30000,-30000)
                $prompt.ShowInTaskbar=$false
                $prompt.Show()
                [Windows.Forms.Application]::DoEvents()
                if($prompt.CancelButton.Text -ne 'Cancel' -or $prompt.Controls.Count -lt 7){throw 'Bad prompt controls'}
                foreach($c in $prompt.Controls){
                    if(!$prompt.ClientRectangle.Contains($c.Bounds)){throw "Control outside prompt $($c.Text)"}
                    if($c -is [Windows.Forms.Label] -and $c.GetPreferredSize([Drawing.Size]::new($c.Width,0)).Height -gt $c.Height){throw "Clipped label at $scale $($c.Text)"}
                }
                if($scale -eq 1.25){
                    $bmp=[Drawing.Bitmap]::new($prompt.Width,$prompt.Height)
                    $prompt.DrawToBitmap($bmp,[Drawing.Rectangle]::new(0,0,$bmp.Width,$bmp.Height))
                    $bmp.Save("$case\prompt.png",[Drawing.Imaging.ImageFormat]::Png)
                    $bmp.Dispose()
                }
                $choice=if($scale -eq 1){'Migrate to Steam'}elseif($scale -eq 1.25){'Keep both'}else{'Cancel'}
                $expected=if($scale -eq 1){'Yes'}elseif($scale -eq 1.25){'No'}else{'Cancel'}
                ($prompt.Controls|Where-Object Text -eq $choice).PerformClick()
                if($prompt.DialogResult.ToString() -ne $expected){throw 'Wrong migration choice'}
            }finally{$prompt.Dispose()}
        }
    }finally{$form.Dispose()}
    if($online){
        $keep="$case\Keep"
        $null=New-Item -ItemType Directory $keep
        Copy-Item -LiteralPath $source -Destination $keep
        $side=[Activator]::CreateInstance($eng,$flags,$null,@($true,$keep),$null)
        $eng.GetField('DirectHome',$flags).SetValue($side,"$case\KeepHome")
        $null=Invoke-Plan $side ApplyDirect $parameters
        if(!(Test-Path "$case\Desktop\$label.lnk") -or !(Test-Path "$prior\FTL Co-op.exe") -or (Test-Path "$case\KeepHome\player-name.txt")){throw 'Keep both modified existing files'}
        $null=Invoke-Plan $side RemoveDirect
        Write-Host 'Keep both and subsequent direct uninstall left the separate copy intact.'
    }
    $eng.GetField('MigrateFrom',$flags).SetValue($plan,$from)
    $consent=$eng.GetField('ConfirmSource',$flags)
    $consent.SetValue($plan,[Func[string,bool]]{param($warning) return $false})
    Assert-Rejected 'OperationCanceledException'
    $consent.SetValue($plan,[Func[string,bool]]{param($warning) if(!$warning.Contains('Migrate from')){throw 'Missing confirmation'};return $true})
    [IO.File]::WriteAllText("$prior\backups\restore.pending",'wait')
    Assert-Rejected 'pending co-op rewind'
    [IO.File]::Delete("$prior\backups\restore.pending")
    if(!$online){
        [IO.File]::WriteAllText("$saves\hs_coop_steam_continue.sav",'different campaign')
        Assert-Rejected 'already has co-op saves'
        [IO.File]::Delete("$saves\hs_coop_steam_continue.sav")
    }else{
        # Allow the read checks, then fail File.Replace during the settings import.
        $lock=[IO.File]::Open("$homeDir\player-name.txt",'Open','Read','Read')
        try{Assert-Rejected 'IOException|UnauthorizedAccessException'}finally{$lock.Dispose()}
        if([IO.File]::ReadAllText("$game\settings.ini") -ne 'earlier Steam settings'){throw 'Settings rollback failed'}
    }
    $backup=Invoke-Plan $plan ApplyDirect $parameters
    if($eng.GetProperty('MigrationNotice',$flags).GetValue($plan)){throw 'Cleanup failed'}
    if((Invoke-Plan $plan DirectAction) -ne 'Uninstall'){throw 'Missing direct installation'}
    if($detect.Invoke($null,@($prior)) -or (Test-Path "$prior\FTL Co-op.exe") -or (Test-Path "$prior\game\ftl.dat")){throw 'Old installation survived'}
    if((Test-Path "$case\Desktop\$label.lnk") -or (Test-Path "$case\Programs\$label.lnk") -eq $online){throw 'Wrong shortcut cleanup'}
    if((Test-Path "$homeDir\backups\restore.stage") -or !(Test-Path "$prior\personal.txt") -or (Test-Path "$homeDir\backups\unrelated.txt")){throw 'Personal file mishandled'}
    if([IO.File]::ReadAllText("$backup\previous-settings\settings.ini") -ne 'earlier Steam settings' -or
        [IO.File]::ReadAllText("$backup\previous-settings\player-name.txt") -ne 'previous direct name'){throw 'Missing previous settings'}
    foreach($file in $members){
        Assert-Identical "$TestPrefix$file" "$saves\hs_coop_steam_$file"
        Assert-Identical "$TestPrefix$file" "$backup\$prefix$file"
        Assert-Identical "$TestPrefix$file" "$saves\$prefix$file"
    }
    Assert-Identical "$prior\game\settings.ini" "$game\settings.ini"
    foreach($file in 'player-name.txt','difficulty.txt','network.txt','backups\launcher.id','backups\123456789abcdef0.sav','backups\before-restore.bak'){
        Assert-Identical "$prior\$file" "$homeDir\$file"
    }
    $launcher=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes("$game\FTLGame.exe"))
    $reader=$launcher.GetType('FtlCoop.Backups',$true)
    $checkpoints=[Activator]::CreateInstance($reader,@($homeDir,'coop_steam'))
    $records=$checkpoints.List()
    $continued=$reader::Read([IO.File]::ReadAllBytes("$saves\hs_coop_steam_continue.sav"))
    if($records.Count -ne 1 -or !$records[0].Token -or $continued.Token -ne $records[0].Token){throw 'Checkpoint unavailable'}
    Write-Host "$label to direct Steam passed. Restored sector $($continued.Sector), beacon $($continued.Beacons) in launcher reader."
}
if(Compare-Object $stock (Get-FileHash -LiteralPath $source).Hash){throw 'Source changed'}
