# Offline only. Produce LAN by default, or a separate Steam build when explicitly selected.
param([switch]$PrivateSteam, [string]$SteamSdkZip = '', [uint32]$SteamAppId = 212680)
$ErrorActionPreference = 'Stop'
$version = & "$PSScriptRoot\version.ps1"
$base = Join-Path $PSScriptRoot 'dist'
$edition = 'LAN'
& "$PSScriptRoot\build.ps1"
if ($PrivateSteam) {
    $base = Join-Path $base 'private-steam'
    $edition = 'Steam-PRIVATE'
    & "$PSScriptRoot\build-launcher.ps1" -PrivateSteam -SteamSdkZip $SteamSdkZip -SteamAppId $SteamAppId
} else {
    if ($SteamSdkZip -or $PSBoundParameters.ContainsKey('SteamAppId')) { throw 'Steam inputs require -PrivateSteam.' }
    & "$PSScriptRoot\build-launcher.ps1"
    & "$PSScriptRoot\tests\dependencies.ps1"
}
$dir = Join-Path $base "v$version"
& "$PSScriptRoot\tests\restore.ps1"
& "$PSScriptRoot\tests\steam.ps1" -Dir $dir -PrivateSteam:$PrivateSteam -SteamAppId $SteamAppId
$name = "FTL-Coop-$version-$edition-win-x64"
$zip = Join-Path $base "$name.zip"
$launcher = Join-Path $dir 'FTL Co-op.exe'
$files = @($launcher, "$dir\LICENSE", "$dir\THIRD-PARTY-NOTICES.md", "$PSScriptRoot\README.md", "$PSScriptRoot\SECURITY.md", "$PSScriptRoot\CHANGELOG.md")
if ($PrivateSteam) { $files += "$dir\steam_api64.dll" }
else {
    $files = @($files | Where-Object { (Split-Path -Leaf $_) -ne 'README.md' })
    $files += "$PSScriptRoot\docs\LAN.txt"
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
Compress-Archive -LiteralPath $files -DestinationPath $zip -Force
$archive = [IO.Compression.ZipFile]::Open($zip, [IO.Compression.ZipArchiveMode]::Update)
try {
    [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, "$PSScriptRoot\docs\PLAYTEST.txt", "docs/PLAYTEST.txt") | Out-Null
} finally { $archive.Dispose() }
$archive = [IO.Compression.ZipFile]::OpenRead($zip)
try {
    $expected = $files | ForEach-Object { Split-Path -Leaf $_ }
    $expected += "docs/PLAYTEST.txt"
    $guide = $archive.GetEntry("docs/PLAYTEST.txt").Open()
    try {
        if ((Get-FileHash -InputStream $guide).Hash -ne (Get-FileHash "$PSScriptRoot\docs\PLAYTEST.txt").Hash) { throw "Missing guide" }
    } finally { $guide.Dispose() }
    foreach ($doc in $files | Where-Object { $_.EndsWith(".md") }) {
        foreach ($match in [regex]::Matches([IO.File]::ReadAllText($doc),'\]\((?!https?://|#)([^)#]+)')) {
            if (!$archive.GetEntry($match.Groups[1].Value)) { throw "Missing package link in $doc" }
        }
    }
    if (Compare-Object $expected $archive.Entries.FullName) { throw 'Unexpected archive contents' }
    foreach ($path in $files) {
        $stream = $archive.GetEntry((Split-Path -Leaf $path)).Open()
        try {
            if ((Get-FileHash -InputStream $stream).Hash -ne (Get-FileHash -LiteralPath $path).Hash) { throw "Archive mismatch: $path" }
        } finally { $stream.Dispose() }
    }
} finally { $archive.Dispose() }
$checks = @($zip, $launcher)
if ($PrivateSteam) { $checks += "$dir\steam_api64.dll" }
Get-FileHash -LiteralPath $checks -Algorithm SHA256 | ForEach-Object { $_.Hash + '  ' + (Split-Path -Leaf $_.Path) } |
    Set-Content -Encoding ascii -LiteralPath "$zip.sha256"
Write-Host "Local beta candidate verified at $zip"
