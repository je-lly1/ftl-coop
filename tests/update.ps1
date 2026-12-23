# Test matching builds in disposable folders using Windows PowerShell x64.
param([Parameter(Mandatory=$true)][string]$Ftl,[Parameter(Mandatory=$true)][string]$Cache,
      [Parameter(Mandatory=$true)][string]$Previous,[Parameter(Mandatory=$true)][string]$Current)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.IO.Compression
$root=Split-Path $PSScriptRoot
$lab="$root\bin\update-test-"+[guid]::NewGuid().ToString('N')
$null=New-Item -ItemType Directory "$lab\saves"
Write-Host $lab
[IO.File]::WriteAllText("$lab\saves\continue.sav","synthetic")
$source=@("$Ftl\FTLGame.exe","$Ftl\ftl.dat")
$stock=(Get-FileHash -LiteralPath $source).Hash
$flags=[Reflection.BindingFlags]'NonPublic,Instance'
$deny=[Func[string,bool]]{param($patch) return $false}
$msg=[Action[string]]{param($step)}
$old=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes((Resolve-Path $Previous))).GetType('FtlCoop.Install',$true)
$asm=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes((Resolve-Path $Current)))
$eng=$asm.GetType('FtlCoop.Install',$true)
$win=$asm.GetType('FtlCoop.SetupWindow',$true)
$detect=$eng.GetMethod('Detect',[Reflection.BindingFlags]'NonPublic,Static')
function Invoke-InstallMethod($obj,$method,[object[]]$arguments=@()){
    $obj.GetType().GetMethod($method,$flags).Invoke($obj,$arguments)
}
function Test-Maintenance($plan,$state){
    if(!$plan -or (Invoke-InstallMethod $plan $action) -ne $state){throw "Expected $state in $target"}
    $window=$win.GetConstructors($flags)[0].Invoke(@())
    try{
        $win.GetMethod('SelectNewInstall',$flags).Invoke($window,@())
        foreach($choice in 'steam','direct'){
            if(!$win.GetField($choice,$flags).GetValue($window).Checked){throw "New installation should default to $choice"}
        }
        $win.GetMethod('SelectCopy',$flags).Invoke($window,@($plan))
        if($win.GetField('direct',$flags).GetValue($window).Checked -ne $direct){throw 'Existing install mode lost'}
        $button=$win.GetField('apply',$flags).GetValue($window)
        if(!$win.GetField('remove',$flags).GetValue($window).Enabled){throw 'Missing uninstall'}
        if($state -eq 'Uninstall'){
            if($button.Enabled){throw 'Unexpected second direct update'}
        }elseif(!$button.Enabled -or $button.Text -ne "$state $label"){throw "Wrong button $($button.Text)"}
        $win.GetMethod('ShowCompleted',$flags).Invoke($window,@($plan,'Test complete'))
        $visible=[Windows.Forms.Control].GetMethod('GetState',$flags)
        if($button.Text -ne 'Open game' -or !$button.Enabled -or !$visible.Invoke($button,@(2)) -or
            $visible.Invoke($win.GetField('close',$flags).GetValue($window),@(2))){throw 'Completion controls'}
    }finally{$window.Dispose()}
}
foreach($online in $true,$false){
    $label=if($online){'Steam'}else{'LAN'}
    foreach($direct in $false,$true){
        $target="$lab\$label-$direct"
        $action=if($direct){'DirectAction'}else{'State'}
        $prior=$old.GetConstructors($flags)[0].Invoke(@($online,$target))
        if($direct){
            if(!$old.GetMethod('ApplyDirect',$flags)){
                # beta.10 shipped only separate copies. Exercise direct update and
                # rollback with a synthetic direct receipt and its real old launcher.
                $previousFiles=$old.GetField('payload',$flags).GetValue($prior)
                $prior=$eng.GetConstructors($flags)[0].Invoke(@($online,$target))
                $currentFiles=$eng.GetField('payload',$flags).GetValue($prior)
                $currentFiles['FTL Co-op.exe']=$previousFiles['FTL Co-op.exe']
                Write-Host "$label synthetic prior direct install"
            }
            $null=New-Item -ItemType Directory $target
            Copy-Item -LiteralPath $source -Destination $target
            $null=Invoke-InstallMethod $prior ApplyDirect @($Cache,"$lab\saves","$lab\backups",$deny,$msg)
            $settings="$target\settings.ini"
        }else{
            Invoke-InstallMethod $prior Apply @($Ftl,$Cache,$deny,'Install',$msg)
            $settings="$target\game\settings.ini"
        }
        [IO.File]::WriteAllText($settings,'keep')
        $plan=$detect.Invoke($null,@($target))
        Test-Maintenance $plan Update
        if($direct){
            $params=@("$lab\saves","$lab\backups",$msg)
            $files=@("$target\FTLGame.exe","$target\ftl.dat","$target\ftl-coop-direct.txt","$target\coop-version.txt","$target\FTL-Coop-PLAYTEST.txt")
            $before=(Get-FileHash -LiteralPath $files).Hash
            $lock=[IO.File]::Open("$target\FTLGame.exe",'Open','Read','Read')
            try{
                try{$null=Invoke-InstallMethod $plan UpdateDirect $params;throw 'Update ignored lock'}
                catch{if($_.Exception.GetBaseException() -isnot [IO.IOException]){throw}}
            }finally{$lock.Dispose()}
            if(Compare-Object $before (Get-FileHash -LiteralPath $files).Hash){throw 'Direct rollback failed'}
            $backup=Invoke-InstallMethod $plan UpdateDirect $params
            if([IO.File]::ReadAllText("$backup\continue.sav") -ne 'synthetic'){throw 'Save backup failed'}
            Test-Maintenance ($detect.Invoke($null,@($target))) Uninstall
            $kept=Invoke-InstallMethod $plan RemoveDirect
            if($kept){throw "Unexpected direct leftovers $kept"}
        }else{
            Invoke-InstallMethod $plan Apply @($Ftl,$Cache,$deny,'Update',$msg)
            Test-Maintenance ($detect.Invoke($null,@($target))) Repair
            Invoke-InstallMethod $plan Remove
        }
        if([IO.File]::ReadAllText($settings) -ne 'keep' -or $detect.Invoke($null,@($target))){throw "Settings/removal $target"}
        Write-Host "$label direct=$direct update, rescan, settings and removal passed"
    }
}
if(Compare-Object $stock (Get-FileHash -LiteralPath $source).Hash){throw 'Source changed'}
