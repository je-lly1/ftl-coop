# FTL Co-op guide

[Back to the README](../README.md) · [Setup](#choose-an-edition) · [Saves and recovery](#saves-and-recovery) · [Shared gameplay](#what-is-shared) · [Developer checks](#developer-checks)

**Beta.11** opens the lobby inside FTL. Each player needs a licensed Windows Steam copy. Close FTL and the tray helper before running setup. Use the same version and edition on both PCs.

New installs default to **Steam friends** and **Install directly in Steam's FTL folder**. Start with clean Steam 1.6.14 files for the tested configuration. Setup asks before replacing `FTLGame.exe` and `ftl.dat`. It backs up saves and profiles in `%LOCALAPPDATA%\FTL Co-op\Save backups`. After **Uninstall** on a previously clean copy, verify FTL through Steam to restore the original game files.

**Already using Hyperspace or Multiverse?** Setup checks the active game files and asks before proceeding. Choose **No** to cancel. Choose **Yes** to keep your mod data and scripts and use the verified Hyperspace 1.23.2 runtime. Both players need the same mods, versions and load order. Multiverse gameplay is experimental. Use a separate copy to leave your original folder alone.

Direct installation over a recognized mod requires Steam 1.6.14 or the verified Hyperspace 1.6.9 executable. Keep `FTL-Coop-PreviousMod` in the game folder. **Uninstall** uses it to restore your previous mod files. Uninstall before applying other mods or verifying Steam files.

Uncheck direct installation for a separate copy or two windows. Setup detects existing copies and offers **Update** in the original location. Use **Scan for installs** or browse to another copy if needed. **Repair** rebuilds a separate copy from the original game. See the [playtest guide](PLAYTEST.txt) and [security notes](../SECURITY.md).

## Moving a separate copy into Steam in beta.12

**Update** upgrades the copy in its current folder. To move a separate beta.10 or beta.11 installation instead, close FTL and its tray helper, select the destination edition, check **Install directly in Steam's FTL folder** and click **Install in Steam**. For custom locations, use **Find separate copy** and choose the folder containing `FTL Co-op.exe`. Check the source and destination before confirming.

- **Migrate to Steam** copies the first game's settings, nickname, co-op difficulty, Veterans preference, network choice and checkpoint history. Setup verifies the direct installation before retiring the old launcher and game files. It removes only matching co-op shortcuts from the Desktop and Start menu. Start FTL with Steam's **Play** button.
- **Keep both** leaves the separate installation and shortcuts in place. Use this if you still play in two windows. Both copies of the same edition share the primary save and profile.
- **Cancel** leaves both folders unchanged.

When switching editions, migration copies your primary campaign and profile to the new edition's save names. It leaves the originals alone and refuses to overwrite conflicting progress. Finish any pending rewind first. Setup saves a snapshot in `%LOCALAPPDATA%\FTL Co-op\Save backups`, including any replaced settings under `previous-settings`. The previous folder keeps personal files and backup copies. Other mods must already be installed in the destination if you want to keep playing with them.

## Choose an edition

| Edition | Network | Separate folder under `%LOCALAPPDATA%\Programs` | Primary save prefix |
|---|---|---|---|
| LAN | Home network or two windows, no Steam login needed for networking | FTL Co-op LAN | hs_coop |
| Steam | Steam friends, home network or two windows | FTL Co-op Steam | hs_coop_steam |

Only one edition fits in the Steam folder. Use separate folders for additional copies. LAN keeps the previous co-op save names. The Steam edition starts with separate saves and backups, including when you select Home network. A normal installation leaves other editions’ runs alone. Only the explicit migration option copies progress between editions. Keep both players on the same edition and version.

**Steam friends.** The combined installer includes the runtime. When using the optional ZIP instead, extract it in full and keep steam_api64.dll beside FTL Co-op.exe. Both players must be online in Steam, have a valid FTL license and be Steam friends. The launcher checks your account locally. FTL may appear in Steam as your current game.

## Launcher size and lobby checks

**Older beta.10** compares the co-op script, edition, protocol, Hyperspace and the entire installed `ftl.dat` archive. Two equal version labels can still leave Ready disabled. If that happens, compare just the `ftl.dat|` and `Hyperspace.dll|` lines in `game\ftl-coop-files.txt` from both co-op install folders. The lines contain file hashes. Keep invites, personal folders and saves private. Save an F9 report from each launcher while both players are still in the lobby.

**Beta.11** includes a resizable launcher. It opens sized for your monitor. Drag any edge or corner to resize it, or maximize it. A lobby mismatch names the component and F9 includes short local hash prefixes. If only the archive differs, two updated launchers compare all unpacked files. Different packaging and LF versus CRLF in the co-op script are accepted. A real content difference blocks Ready. Verify the original unmodded game in Steam and run the updated **Repair** on both PCs to rebuild the separate game copies. The older beta.10 Repair can reuse an old copy even after Steam fixes files in place.

## Joining a game

1. Use the same setup and edition on both PCs. If using a standalone ZIP, extract it, run FTL Co-op.exe, pick the original FTL directory and a separate, dedicated destination, then click **Install**.
2. Approve the download of any missing files from the two FTL-Hyperspace repositories on GitHub. This requires up to 20 MB. For offline setup, put both exact files from [dependency notices](../THIRD-PARTY-NOTICES.md) into `%LOCALAPPDATA%\FTL Co-op\dependencies`. A failed verification stops setup. Move the invalid file out of the cache before retrying.
3. Select **Open game** or launch a direct install through Steam. Open **CO-OP** on the FTL main menu.
4. For **Steam**, select **Host Game** and invite a friend who has the co-op game open. Accept the invite at the title screen or choose **Join Friend**. For **LAN**, the host copies the private code and shares it privately. The guest copies it, selects the host and clicks **Paste Private Code and Join**.
5. The host sets co-op difficulty and Veterans. Both press **Ready**, then the host presses **Link Games**. With no saves, both hangars open. If a save exists, the host chooses New Game or, if both have saves, Continue. Use matching saves. Escape returns to the manual menus.
6. Match FTL difficulty and Advanced Edition in the hangar. The host presses Start first, then the guest.

## Co-op difficulty

The host picks the co-op level in the lobby. Both players must also choose matching FTL difficulty and Advanced Edition settings in the hangar. See the [difficulty table](../README.md#co-op-difficulty) for the bonuses and optional veteran encounters.

In beta.11, **Veterans** gives eligible shared fights a 20% chance of a tougher enemy worth 25% more scrap. After either player fights a Veteran, the next hostile encounter is ordinary. Empty beacons and peaceful events leave the cooldown in place.

Co-op bonuses apply to enemies you meet after jumping together. Solo fights use normal FTL rules. The launcher remembers the host's choice and uses it in **Two windows** mode too. When using the script, choose a level from 1 to 3 with `scripts/play-local.ps1 -Level 2` and add `-Veterans` for veteran enemies.

## Saves and recovery

**Updates** are manual. Close both launchers, including tray icons, and use matching builds. See [safe updates and rollback](../SECURITY.md). No player sends an executable to another player through the lobby.

**Connection quality** appears beside the ping at the bottom of the game. Yellow starts at 120 ms round trip or 40 ms jitter. Red starts at 250 ms or 100 ms jitter. A sync warning or reconnect message takes priority. A warning does not change event timing.

**Shared checkpoint saved** means the launchers found matching latest checkpoints on both PCs. Backups stay on each PC. If the lobby connection drops while the game link survives, rejoin the lobby after closing FTL and check the starred saves.

**Interruptions** trigger a safety pause after the connection times out. Leave the games and helpers running while they retry. After the link returns, check both ships and press Space to resume. Unpausing while disconnected allows solo play and can cause divergence. A closed helper may need to be restarted. If either game exits or warnings persist, close both games and return to a matching save. Press F9 in each launcher to export local diagnostics. Automatic failure reports are available through **Open local reports** in the tray menu. If a rewind stalls, close FTL on both PCs, reconnect with the same player and use **Retry restore**.

**Desktop recovery** requires FTL to be closed. Run `FTLGame.exe --launcher` in the direct installation or `"FTL Co-op.exe" --launcher` in a separate installation on both PCs. Connect in the desktop lobby. You can also open the helper from the tray for F9 diagnostics during play.

**Going back** uses up to 12 recent paired snapshots in the lobby's Saves box. Page through the list and look for the star beside the newest shared checkpoint. The launcher keeps earlier copies for recovery. Only the latest copy of each checkpoint can be selected. Check the last backup time and any warnings before relying on it.

Pick a shared save and press **Go back together**. Once your partner agrees, launch and both press Continue. The previous Continue stays in `backups/before-restore.bak` until the next restore. Matching checks the seed, sector, location, beacon count and checkpoint generation. Legacy saves lack that generation. If you try a legacy pair, back both up first, use Continue together and save again before attempting a joint rewind. Older saves also lack the new enemy health record. Start a disposable new run for playtesting.
If interrupted, close FTL and reconnect the same launchers. Before a commit the request cancels,
and after a commit the launchers retry the restore. Keep the backups folder intact while pending.

**Watch your shared balance.** Simultaneous purchases can put the fleet in debt. The status line shows how much you owe until earnings cover it. Debt carries over when you continue a saved run.

## Playing on one PC

Hyperspace offers to copy your normal profile on the first start, so you keep your unlocked ships.

**Two windows** at the bottom of the separate copy's desktop launcher, or `scripts/play-local.ps1`, starts both games on one PC.
For developer copies run `.\scripts\setup.ps1 -Ftl "C:\path\to\FTL" -Download` first, then `.\scripts\play-local.ps1`. Omit `-Download` to require previously verified dependencies in the repository's ignored `downloads` folder. Setup writes only to the development copies under `instances` and the local build/cache folders. Never point these at an existing game or personal folder.

## What is shared

### Fighting together

The host's game keeps the enemy's hull, shields, systems, ion damage, crew, fires, breaches, cloaking, escape timer and Flagship phases in sync. Both players can board the same enemy. You can see your ally's boarders and boarding drones, and you both benefit from hacking and mind control.

Look for **Targeting: You** or **Targeting: ALLY** in the enemy window. Hull, shields and weapons determine which ship is stronger. That ship takes the first attack and is more likely to take the next one. The enemy can choose the same target twice in a row before switching. This also applies to boarders, drones, mind control, hacking and Flagship surges. Charged weapons fire their stored shots at the current target.

Your ally's ship appears in the background at the top right. You can see and hear shots fired by and at your ally. During a shared fight, opening a menu or event window can make the other game wait.

If your ally is fighting and you aren't, click **SUPPORT STRIKE** beside their ship view. The missile deals 3 damage and bypasses shields, but a defense drone can shoot it down. It takes 60 seconds to recharge.

### Travel and choices

- **Jumps** require both players to click the same beacon. Click again to withdraw before your vote locks. Different window sizes work. If **CONFIRM** appears, click the marked destination on that PC. Once locked, the destination stays pending until both ships arrive. Reconnect before following. Outside a committed jump, you can travel independently when separated or after losing your ally.
- **Choose the next sector together.** Whoever reaches the exit first waits for the other player. If one of you has already gone ahead, follow the sector marked **ALLY**.
- **WAIT** works like a jump vote when both ships can wait. At the Last Stand, each wait brings the Flagship closer. When you're out of fuel, each game rolls its own event.
- **Agree on shared offers.** If you both see a bribe, surrender or mercenary offer during a shared encounter, pick the same answer. You pay once from shared scrap and both get the reward. If only one player gets the offer, their answer counts. Making peace ends the fight for both ships.
- **Other story choices are individual.** You can see what your friend picked. At the same beacon, their crew, systems, weapons, drones and augments can unlock blue options for you. The event window tells you when this happens. A blue option may start a fight for only one ship. The other player can use a support strike.
- **Rebel fleet movement** applies to both players. An event that speeds up or delays the fleet counts only once, even if both games show it.

### Using the ally view

Click the small ship view to enlarge it. You can see rooms, systems, crew, doors, fires, breaches and oxygen, along with combat, repairs and firefighting. Red icons indicate destroyed systems, orange shows damage and blue indicates ion damage.

**Gifts** of fuel, missiles or drone parts take one click. To send a crewmate or cargo, meet at the same beacon outside combat and click twice to confirm. Move equipped weapons and drones to cargo first. If the receiving hold is full, the item waits in **Over capacity** until swapped in. Anything still there at the next jump is left behind.

**Sending help** requires intruders on your ally's ship and both ships at the same beacon. Power your teleporter and move crew into the room. During combat, wait for it to charge. Open the enlarged view and click **SEND CREW**.

- Left-click one helper or drag to select several, then right-click a room. Click an empty spot to clear the selection.
- Click **CLOSE** to return to your ship without recalling the crew. Your friend sees helpers with the `ALLY-` prefix. Injuries and deaths carry over.
- Click **CALL BACK** to recall them. They also return when you jump or three seconds after the last intruder is gone.

### Reviving a ship

If a linked ship takes lethal damage or loses its last crew member without a working clone bay, it becomes disabled. An emergency pilot keeps a crewless ship in the run. Disabled ships can jump but cannot charge weapons.

**Stay in the run.** Meet at a store and close the shop window. The surviving player clicks **REVIVE ALLY** in either ally view. Leaving for the hangar or main menu prevents revival.

The base price is 50 shared scrap in sector 1, plus 10 per additional sector. Each previous revival by the rescuing player doubles the cost. Revival restores 7 hull and at least two crew. Paid repairs above 7 hull are kept. Losing both ships ends the run.

When the run ends, **CO-OP RUN** shows both players' jumps, enemies beaten, damage dealt and taken, crew lost, scrap, gifts, support strikes and boarding assists.

## What stays separate

- Each ship has its own fuel. Both players collect rewards, and their scrap goes into the shared balance.
- Enemy drones appear in both games, but their shots only count for the player under attack. The ally view leaves out your friend's weapons, drones and incoming shots.
- Intruders can remain aboard after their ship is gone. Your ally can still send help. If the enemy's last crew are aboard your ally's ship, the fight ends for you when they die there.
- Each player keeps their own ship unlocks and achievements. Both games use the same seed for matching maps. The co-op copies enable unlocks on seeded runs.

## Building from source

Use 64-bit Windows, PowerShell and Visual Studio Build Tools with the .NET Framework 4.8 targeting pack and Roslyn C# compiler. From the repository root run

```powershell
.\scripts\build-launcher.ps1
```

The default output is `dist\v0.6.0-beta.12\FTL Co-op.exe` with LICENSE and THIRD-PARTY-NOTICES.md. F1 displays both inside the application. The LAN build requires no game installation, dependency download or Steam SDK. Keep older executables and SDK files out of release packages.

To create the combined installer, install the Visual C++ x64 build tools for export checks and supply your own original Valve SDK archive. From the repository root run

```powershell
.\scripts\build-installer.ps1 -SteamSdkZip 'C:\path\to\steamworks_sdk_165.zip'
```

Output goes to `dist\private-steam\setup-0.6.0-beta.12\FTL-Coop-Setup.exe`. The separate LAN build remains available without SDK access.

## Developer checks

Run `.\scripts\verify.ps1 -Lua 'C:\path\to\lua53.exe'` for offline LAN packaging, layout, safety, dependency, restore and gameplay checks. Use Windows PowerShell, Visual Studio Build Tools and Lua 5.3. The build assembles the Lua modules in `mod` into `bin\coop.lua`. Pass `--mod bin` to the CLI.

Run `.\scripts\build.ps1` to compile the bridge. Run `.\tests\dependencies.ps1` after both builds to inspect the package and test offline file validation. Run `.\tests\restore.ps1` for synthetic restore tests. With Lua 5.3, run `lua5.3 tests/sim.lua bin/coop.lua` for gameplay simulations.

Run `.\tests\safety.ps1` for loopback and install checks, and `.\scripts\package.ps1` for a local ZIP and SHA-256 file. The CLI requires matching FTL_COOP_INVITE environment variables for remote LAN connections. The launcher handles pairing itself. See [Steam packaging](STEAM.md) and [beta testing](BETA.md) for packaging and remaining validation. Run tests/editions.ps1 after building both packages to check update isolation.

## How it works

Hyperspace scripts cannot use the network. `mod/coop.lua` keeps a block of integers in memory. The launcher finds that
block in the running game and exchanges it with the other player's launcher over Steam or LAN. LAN games use TCP port 47700. Hosts are found with
UDP on the same port. The two launchers talk on TCP port 47701 for the lobby and checkpoint restores. LAN pairing authenticates both endpoints at connection time. LAN traffic remains unencrypted. Play only with people and networks you trust.

Each side sends running damage totals to tolerate missed frames. Shots and gifts are numbered and repeated. What recovers or moves (shields, systems, crew,
fires) follows the host's game. The guest reports only what its own weapons did. Messages are compressed and never queue
up on a slow link. The number after "linked" is the time a message takes there and back.

Enemy crew in the guest's game are puppets of those in the host's. A player's boarders appear in the other game as
stand-ins named "ALLY-...". Enemies who board one player are hidden in the other game.

Each game remembers its own window coordinates when you vote. Only the destination ID travels over the link.
The launcher moves the in-game pointer to the saved point. The script checks the map and the destination under
the pointer before allowing the press. The system cursor stays put. If a window changed, confirm the marked
destination by hand. Both players should use this version because the local bridge protocol changed.

| Path | What |
|---|---|
| `mod/*.lua` | Core sync, travel, wallet, boarding, recovery and gifts, assembled into one script |
| `src/Bridge.cs` | Links the two games |
| `src/Steam.cs` | The link through Steam, and finding friends who host |
| `src/GameFiles.cs` | Builds the modded copies (1.6.9 rollback, Hyperspace install) |
| `src/launcher/` | The launcher window (FTL look, lobby, save copies, tray), and finding hosts |
| `src/Program.cs` | The same from the command line, for development |
| `scripts/build-launcher.ps1` | Builds the local launcher and includes the notices |
| `scripts/setup.ps1` | Rebuilds the two development copies. Run after changing `coop.lua`, with both games closed |
| `tests/sim.lua` | Run sync tests against a mock game with `lua5.3 tests/sim.lua bin/coop.lua` |
