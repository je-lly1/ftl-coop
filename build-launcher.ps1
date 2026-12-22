# Offline launcher builds. Steam requires the original, locally supplied SDK ZIP.
param([string]$Out = '', [switch]$PrivateSteam,
      [uint32]$SteamAppId = 212680, [string]$SteamSdkZip = '')
$ErrorActionPreference = 'Stop'
if (!$PrivateSteam -and ($SteamSdkZip -or $PSBoundParameters.ContainsKey('SteamAppId'))) {
    throw 'Only -PrivateSteam builds accept Steam inputs.'
}
$version = & "$PSScriptRoot\version.ps1"
& "$PSScriptRoot\assemble.ps1"
if (!$Out) { $Out = "$PSScriptRoot\dist\v$version" }
$definitions = @()
if ($PrivateSteam) {
    if (!$SteamSdkZip -or !$SteamAppId -or $SteamAppId -gt 16777215) { throw 'Provide -SteamSdkZip and a valid application ID.' }
    if (!$PSBoundParameters.ContainsKey("Out")) { $Out = "$PSScriptRoot\dist\private-steam\v$version" }
    if ((Get-FileHash -LiteralPath $SteamSdkZip -Algorithm SHA256).Hash -ne '8C42792E09100988E31E3DC069DE2EB1BC60702A0445BB37298BA0C54067C202') {
        throw 'Expected the pinned Valve Steamworks SDK 1.65 ZIP. Review new SDK versions before updating.'
    }
    $profile = Join-Path $PSScriptRoot "bin\steam-$SteamAppId.txt"
    New-Item -ItemType Directory -Force (Split-Path $profile) | Out-Null
    [IO.File]::WriteAllText($profile, $SteamAppId.ToString())
    $definitions = @('/define:PRIVATE_STEAM', "/res:$profile,steam-profile")
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead((Get-Item -LiteralPath $SteamSdkZip).FullName)
    $runtime = Join-Path $PSScriptRoot ("bin\" + [guid]::NewGuid() + ".dll")
    try {
        # Extract only this fixed path. Never unpack the SDK tree into build output.
        $entry = $archive.GetEntry('sdk/redistributable_bin/win64/steam_api64.dll')
        if (!$entry -or $entry.Length -ne 319128) { throw 'Missing or unexpected Steam redistributable.' }
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $runtime)
        $signature = Get-AuthenticodeSignature -LiteralPath $runtime
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(^|, )CN=Valve Corp(oration|\.)?(,|$)') {
            throw 'The Steam runtime needs a valid Valve signature.'
        }
        $pin = (Get-FileHash -LiteralPath $runtime -Algorithm SHA256).Hash
        if (!(Select-String -LiteralPath "$PSScriptRoot\src\Steam.cs" -SimpleMatch ('const string RuntimeHash = "' + $pin + '";'))) {
            throw 'Runtime differs from the launcher pin.'
        }
        New-Item -ItemType Directory -Force $Out | Out-Null
        $destination = Join-Path $Out 'steam_api64.dll'
        if (!(Test-Path -LiteralPath $destination)) { [IO.File]::Copy($runtime, $destination, $false) }
        if ((Get-FileHash -LiteralPath $destination).Hash -ne $pin) { throw 'Unexpected Steam DLL in output. Use a clean folder.' }
    } finally {
        $archive.Dispose()
        if ([IO.File]::Exists($runtime)) { [IO.File]::Delete($runtime) }
    }
} elseif (Test-Path -LiteralPath (Join-Path $Out 'steam_api64.dll')) {
    throw 'Choose a LAN output folder without Steam binaries.'
}
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$csc = & $vswhere -products * -find 'MSBuild\**\Roslyn\csc.exe' | Select-Object -First 1
if (-not $csc) { throw 'No C# compiler found. Install Visual Studio Build Tools.' }
New-Item -ItemType Directory -Force $Out | Out-Null
& $csc @definitions /nologo /deterministic /optimize "/res:$PSScriptRoot\LICENSE,LICENSE" "/res:$PSScriptRoot\THIRD-PARTY-NOTICES.md,THIRD-PARTY-NOTICES.md" /platform:x64 /target:winexe /warn:4 "/out:$Out\FTL Co-op.exe" "/win32manifest:$PSScriptRoot\src\launcher\app.manifest" `
    /r:System.IO.Compression.dll /r:Microsoft.CSharp.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll `
    "/res:$PSScriptRoot\bin\coop.lua,coop.lua" `
    "$PSScriptRoot\src\Pairing.cs" "$PSScriptRoot\src\InstallGuard.cs" "$PSScriptRoot\src\Dependencies.cs" `
    "$PSScriptRoot\src\Bridge.cs" "$PSScriptRoot\src\GameFiles.cs" "$PSScriptRoot\src\Steam.cs" "$PSScriptRoot\src\launcher\*.cs"
if ($LASTEXITCODE -ne 0) { throw "Compile failed ($LASTEXITCODE)" }
Copy-Item "$PSScriptRoot\LICENSE","$PSScriptRoot\THIRD-PARTY-NOTICES.md" -Destination $Out -Force
Write-Host "Built $Out\FTL Co-op.exe"
