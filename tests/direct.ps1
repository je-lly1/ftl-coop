# Compile setup as a test library. Only unique copies inside bin are modified.
param([Parameter(Mandatory=$true)][string]$Ftl,[Parameter(Mandatory=$true)][string]$Cache,
      [Parameter(Mandatory=$true)][string]$Lan,[Parameter(Mandatory=$true)][string]$Steam)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
$lab=Join-Path $root ('bin\test-direct-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $lab | Out-Null
Write-Host "Test directory: $lab"
$files=[ordered]@{
 'LanLauncher'="$Lan\FTL Co-op.exe"; 'SteamLauncher'="$Steam\FTL Co-op.exe"; 'steam_api64.dll'="$Steam\steam_api64.dll"
 'coop.lua'="$root\bin\coop.lua"; 'LICENSE'="$root\LICENSE"; 'THIRD-PARTY-NOTICES.md'="$root\THIRD-PARTY-NOTICES.md"
 'SECURITY.md'="$root\SECURITY.md"; 'PLAYTEST.txt'="$root\docs\PLAYTEST.txt"
}
$files.Keys|ForEach-Object {$_+'|'+(Get-FileHash -LiteralPath $files[$_]).Hash}|Set-Content "$lab\pins.txt" -Encoding ASCII
$files.pins="$lab\pins.txt"
$res=foreach($k in $files.Keys){"/res:$($files[$k]),$k"}
$csc=& "$([Environment]::GetFolderPath('ProgramFilesX86'))\Microsoft Visual Studio\Installer\vswhere.exe" -products * -find 'MSBuild\**\Roslyn\csc.exe' |Select-Object -First 1
& $csc /nologo /target:library /platform:x64 /define:COMBINED_SETUP /warn:4 /optimize @res "/out:$lab\engine.dll" /r:System.IO.Compression.dll /r:Microsoft.CSharp.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll "$root\src\Dependencies.cs" "$root\src\InstallGuard.cs" "$root\src\GameFiles.cs" "$root\src\launcher\GameLocation.cs" "$root\src\installer\*.cs"
if($LASTEXITCODE){throw 'Compile failed'}
$engine=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes("$lab\engine.dll")).GetType('FtlCoop.Install',$true)
$flags=[Reflection.BindingFlags]'NonPublic,Instance'
$source=@("$Ftl\FTLGame.exe","$Ftl\ftl.dat")
$before=(Get-FileHash -LiteralPath $source).Hash
$deny=[Func[string,bool]]{param($patch) return $false}
$say=[Action[string]]{param($s) Write-Host $s}
$saves="$lab\Saves"
New-Item -ItemType Directory $saves|Out-Null
foreach($file in 'prof.sav','ae_prof.sav','continue.sav','hs_coop_continue.sav','keep.txt'){[IO.File]::WriteAllText("$saves\$file","test $file")}
foreach($online in $true,$false){
 $dir="$lab\game-$online"
 $backups="$lab\backup-$online"
 New-Item -ItemType Directory $dir|Out-Null
 foreach($f in 'FTLGame.exe','ftl.dat','bass.dll','bassmix.dll','steam_api.dll','steam_wrapper.dll'){Copy-Item -LiteralPath "$Ftl\$f" -Destination $dir}
 [IO.File]::WriteAllText("$dir\settings.ini","untouched")
 $plan=[Activator]::CreateInstance($engine,$flags,$null,@($online,$dir),$null)
 $apply=$engine.GetMethod('ApplyDirect',$flags)
 $parameters=@($Cache,$saves,$backups,$deny,$say)
 [IO.File]::WriteAllText("$dir\Hyperspace.dll","other")
 try{$null=$apply.Invoke($plan,$parameters);throw 'Accepted existing mod'}catch{if($_.Exception.ToString() -notlike '*Existing file or mod*'){throw}}
 if(Test-Path $backups){throw 'Wrote while blocked'}
 [IO.File]::Delete("$dir\Hyperspace.dll")
 [IO.File]::AppendAllText("$dir\FTLGame.exe","changed")
 try{$null=$apply.Invoke($plan,$parameters);throw 'Accepted modified binary'}catch{if($_.Exception.ToString() -notlike '*tested clean Steam*'){throw}}
 Copy-Item -LiteralPath $source[0] -Destination $dir -Force
 [IO.File]::WriteAllText($backups,"blocked")
 try{$null=$apply.Invoke($plan,$parameters);throw 'Ignored backup failure'}catch{if($_.Exception.ToString() -notlike "*$backups*"){throw}}
 if((Test-Path "$dir\ftl-coop-direct.txt") -or (Test-Path "$dir\Hyperspace.dll") -or (Compare-Object $before (Get-FileHash "$dir\FTLGame.exe","$dir\ftl.dat").Hash)){throw 'Game changed before backup'}
 [IO.File]::Delete($backups)
 $copy=$apply.Invoke($plan,$parameters)
 $detect=$engine.GetMethod('Detect',[Reflection.BindingFlags]'Static,NonPublic')
 $found=$detect.Invoke($null,@($dir))
 if(!$found -or !$engine.GetProperty('InPlace',$flags).GetValue($found) -or
    $engine.GetProperty('SteamEdition',$flags).GetValue($found) -ne $online -or
    $engine.GetMethod('DirectAction',$flags).Invoke($found,@()) -ne 'Uninstall'){throw 'Direct setup reopening failed'}
 $receipt="$dir\ftl-coop-direct.txt"
 $valid=[IO.File]::ReadAllBytes($receipt)
 try{
    [IO.File]::WriteAllLines($receipt,@([IO.File]::ReadAllLines($receipt)[0],'incomplete'))
    if($detect.Invoke($null,@($dir))){throw 'Damaged receipt detected as removable'}
 }finally{[IO.File]::WriteAllBytes($receipt,$valid)}
 if((Get-ChildItem $copy -File).Count -ne 4){throw 'Wrong backup set'}
 foreach($file in Get-ChildItem $saves -Filter '*.sav'){
   if((Get-FileHash "$copy\$($file.Name)").Hash -ne (Get-FileHash $file.FullName).Hash){throw 'Backup mismatch'}
 }
 if((Get-FileHash "$dir\FTLGame-Coop.exe").Hash -ne '76DF0AEDDADA8BE9CABEFD917964C9603C1BB5D4C08943362A463050996A746A'){throw 'Wrong binary'}
 $edition=if($online){$Steam}else{$Lan}
 if((Get-FileHash "$dir\FTLGame.exe").Hash -ne (Get-FileHash "$edition\FTL Co-op.exe").Hash){throw 'Wrong helper'}
 if((Test-Path "$dir\steam_api64.dll") -ne $online){throw 'Runtime mismatch'}
 if($engine.GetMethod('DirectAction',$flags).Invoke($plan,@()) -ne 'Uninstall'){throw 'Uninstall detection'}
 [IO.File]::WriteAllText("$dir\FTL-Coop-PLAYTEST.txt","modified")
 [IO.File]::WriteAllText("$dir\unrelated.txt","keep")
 if($online){foreach($f in $source){Copy-Item -LiteralPath $f -Destination $dir -Force}}
 $kept=$engine.GetMethod('RemoveDirect',$flags).Invoke($plan,@())
 if($detect.Invoke($null,@($dir))){throw 'Removed direct install still detected'}
 if($kept -ne 'FTL-Coop-PLAYTEST.txt' -or [IO.File]::ReadAllText("$dir\settings.ini") -ne 'untouched' -or !(Test-Path "$dir\unrelated.txt")){throw 'Selective uninstall'}
 if((Test-Path "$dir\FTLGame.exe") -ne $online -or (Test-Path "$dir\ftl.dat") -ne $online -or (Test-Path "$dir\FTLGame-Coop.exe") -or (Test-Path "$dir\xinput1_4.dll")){throw 'Wrong cleanup'}
 if($online -and (Compare-Object $before (Get-FileHash "$dir\ftl.dat","$dir\FTLGame.exe").Hash)){throw 'Steam repair overwritten'}
 Write-Host "Steam=$online backup, conflict, install and uninstall checks passed"
}
if(Compare-Object $before (Get-FileHash -LiteralPath $source).Hash){throw 'Source changed'}
