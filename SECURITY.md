# Security and updates

Play only with people you trust. For LAN play, use a private network. Discovery broadcasts reveal the host's chosen player name. Never forward TCP 47700 or 47701 or UDP 47700 to the public internet. Use an independently secured private network for remote LAN testing.

In LAN mode both sides prove possession of the same random 128-bit lobby invite using HMAC-SHA256 and fresh challenges. The game and lobby use separate challenge contexts. A reconnect requires the same invite. Leave and host again to rotate it. Clear the clipboard and clipboard history after sharing. The invite handshake does not encrypt or authenticate subsequent frames. A network observer can read gameplay traffic. The development CLI's loopback mode assumes trusted local processes.

The Steam edition uses Steam Networking Sockets, a friends-only lobby and a game connection restricted to the selected friend. Steam friends can see hosting status. Each launcher checks the active Steam license locally. Neither player independently verifies the other player's license.

## Windows installer

Only run FTL-Coop-Setup.exe from a trusted source. Compare its SHA-256 with a value confirmed separately by the host. The installer itself is unsigned. Stop if the digest differs or a security tool blocks the file. Keep protections enabled. Set up both PCs with the same version and edition.

A SmartScreen “Windows protected your PC” warning can appear for an unsigned or unfamiliar download. A named antivirus threat or quarantine is a separate report. Keep protection enabled. Record the exact warning and affected file, then contact the maintainer privately. See [Microsoft's SmartScreen guidance](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/smartscreen-reputation).

For new installations starting with beta.11, direct mode replaces `FTLGame.exe` and `ftl.dat` after confirmation. It backs up saves and profiles to `%LOCALAPPDATA%\FTL Co-op\Save backups`. Keep the installer for removal. For a previously clean game, verify through Steam after uninstalling to recover the original files. When you approve installing over Hyperspace or Multiverse, setup preserves the previous executable, data archive and existing loader files in `FTL-Coop-PreviousMod` for restoration on uninstall. It checks their hashes before restoring. Only continue with mods you trust. Their installed scripts will run alongside co-op. Uncheck direct mode to keep the original game untouched. Only use launcher-only update instructions for separate copies.

Setup uses the local Steam game as input. It asks before downloading missing dependencies and checks their hashes. The combined installer contains both launchers and a pinned Steam runtime. Only the Steam edition installs that runtime.

## Safe updates

Close FTL and exit the tray launcher. Resolve any pending rewind with the same partner first. Use an independently trusted SHA-256 for the new launcher. A checksum delivered alongside an untrusted file alone cannot establish authenticity. The launcher never installs executables sent by peers. Builds are unsigned. No automatic updater, release server or telemetry is enabled.

Use the same edition for upgrades. Keep the matching Steam DLL alongside the Steam launcher. Install older private builds and builds with different runtime requirements separately. Never copy a Steam launcher over a LAN installation or vice versa.

For beta.10, rerun the same setup and select the same folder. Update accepts matching packaged beta.2 binaries and managed beta.3 through beta.9 installations. Repair checks beta.10 game files, the launcher and runtime. Changed files may remain under previous-* inside the install folder. Keep the existing installation and backups intact if an operation is interrupted. Use Remove in setup for managed beta.10 files.

For manual launcher-only updates, if you already have a trusted source checkout, run its scripts/update.ps1 with -InstallDir, -Launcher and -ExpectedSha256. It verifies the replacement, keeps the previous launcher and never runs the new file. Otherwise keep a copy of the old launcher and manually replace only FTL Co-op.exe after verification. Back up the installation and co-op saves first. Both players should use matching builds.

On rebuild a prior game folder is retained as game.previous-* or game-2.previous-* alongside the new copy. Keep it until the new installation works. Uninstall removes only unchanged files listed on a local receipt. Previous copies, changed files, settings and backups can remain. Inspect them before reclaiming space. Setup can report recovery folders and their sizes. After a successful connection it can remove verified staging files with your approval. Keep rollback copies until you have checked both players' saves.

## Diagnostics

Choose Save diagnostics from the tray or Bug report (F9) in the launcher. After beta.10, lobby reports also include the comparison outcome, numeric script builds and the first 12 hexadecimal characters of the local game archive and Hyperspace SHA-256 values. Manual reports include the current edition, the other launcher's reported version and edition if available, build compatibility and restore status. The session data covers the current or most recent game in this launcher. Review the text before sharing. The report contains a random session ID, build, platform, role, transport, relative times, warning codes, exit code, network counters, checkpoint status, difficulty, Advanced Edition, beacon, vote, scrap and enemy hull. It excludes raw game logs, player names, Steam IDs, personal files, addresses and invite codes. Keep sensitive reports private.

Startup failures, nonzero game exits and early or partial exits create local reports under `%LOCALAPPDATA%\FTL Co-op\Diagnostics`. The launcher keeps the five latest automatic reports across editions. Use **Open local reports** in the tray. No report is uploaded automatically. A report can help diagnose a crash but cannot capture every failure, particularly if the launcher itself exits.

Close FTL before retrying a pending restore with the same partner. The launcher preserves the previous Continue in `backups\before-restore.bak` and writes an extra `before-retry-*.bak` if Continue changed while a restore was pending. Keep these files private.
