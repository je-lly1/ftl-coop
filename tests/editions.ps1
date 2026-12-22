# Run after packaging both editions. This test never starts a launcher or reads game saves.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$version = & "$root\scripts\version.ps1"
$lan = Join-Path $root "dist\v$version"
$steam = Join-Path $root "dist\private-steam\v$version"
$work = Join-Path $root ('bin\edition-test-' + [guid]::NewGuid().ToString('N'))
foreach ($mode in 'coop','coop_steam') {
    $folder = Join-Path $work $mode
    $game = New-Item -ItemType Directory -Path "$folder\game" -Force
    [IO.File]::WriteAllText("$game\save-name.txt",$mode)
    [IO.File]::WriteAllText("$game\coop-version.txt",'1')
    $target = Join-Path $folder 'FTL Co-op.exe'
    [IO.File]::WriteAllText($target,'test original')
    if ($mode -eq 'coop_steam') { Copy-Item -LiteralPath "$steam\steam_api64.dll" -Destination $folder }
    foreach ($dir in $lan,$steam) {
        $file = Join-Path $dir 'FTL Co-op.exe'
        $hash = (Get-FileHash -LiteralPath $file).Hash
        $same = ($dir -eq $steam) -eq ($mode -eq 'coop_steam')
        $before = (Get-FileHash -LiteralPath $target).Hash
        $rejected = $false
        try { & "$root\scripts\update.ps1" -InstallDir $folder -Launcher $file -ExpectedSha256 $hash }
        catch { if ($_.Exception.Message -notmatch 'same edition') { throw }; $rejected = $true }
        if ($same -eq $rejected) { throw 'Wrong edition decision' }
        $expected = if ($same) { $hash } else { $before }
        if ((Get-FileHash -LiteralPath $target).Hash -ne $expected) { throw 'Unexpected installed executable' }
    }
    $previous = @(Get-ChildItem -LiteralPath $folder -Filter 'previous-*.exe')
    if ($previous.Count -ne 1 -or [IO.File]::ReadAllText($previous[0].FullName) -ne 'test original') { throw 'Backup mismatch' }
    foreach ($item in $target, $previous[0].FullName, "$game\save-name.txt", "$game\coop-version.txt", "$folder\steam_api64.dll") {
        [IO.File]::Delete($item)
    }
    [IO.Directory]::Delete($game.FullName)
    [IO.Directory]::Delete($folder)
}
[IO.Directory]::Delete($work)
Write-Host 'Both same-edition updates, launchers backed up and both cross-edition refusals passed.'
