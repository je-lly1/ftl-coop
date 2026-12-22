# FTL Co-op 0.6.0-beta.10

Command two ships against a shared enemy. Both Windows editions support a trusted LAN and two windows on one PC. The Steam edition adds online play with a Steam friend. Each player needs a Steam copy of FTL. The installer recognizes Windows versions 1.6.12, 1.6.13, 1.6.14 and 1.6.22 and prepares a separate 1.6.9 copy. Only 1.6.14 has been tested with an actual source installation.

**[Download the Windows installer](https://github.com/je-lly1/ftl-coop/releases/download/v0.6.0-beta.10/FTL-Coop-Setup.exe)** · [SHA-256](https://github.com/je-lly1/ftl-coop/releases/download/v0.6.0-beta.10/FTL-Coop-Setup.exe.sha256) · [Release notes](https://github.com/je-lly1/ftl-coop/releases/tag/v0.6.0-beta.10)

**Public beta.** This is an unofficial mod. The installer is unsigned. Back up your saves and use a new co-op run for testing. For the combined Windows x64 installer, run **FTL-Coop-Setup.exe** on both PCs. Choose **Steam friends** or **LAN / Local**. Confirm the original Steam folder and separate destination, then choose Install or Update. Allow the verified dependency downloads if prompted. Select Open launcher. The guide in Setup covers first launch, joining and diagnostics. Steam play has been tested through sector 3. Full two-PC campaigns and recovery after connection loss still need testing.

A matching packaged beta.2 through beta.9 installation can update in place. Choose its exact folder. Earlier Steam test builds used `FTL Co-op Steam (Private)`. For the earlier beta.10 test build, choose Repair in that folder. LAN now defaults to a new folder to avoid conflicts with legacy installations. LAN continues to use its existing save prefix, so avoid running old and new copies together. Rerun setup to repair or remove beta.10. Remove leaves settings, backups and changed files intact. See [the playtest guide](docs/PLAYTEST.txt) and [security notes](SECURITY.md).

## Choose an edition

| Edition | Network | Default folder under `%LOCALAPPDATA%\Programs` | Primary save prefix |
|---|---|---|---|
| LAN | Home network or two windows, no Steam login needed for networking | FTL Co-op LAN | hs_coop |
| Steam | Steam friends, home network or two windows | FTL Co-op Steam | hs_coop_steam |

Install each edition in its own empty destination. LAN keeps the previous co-op save names. The Steam edition starts with separate saves and backups, including when you select Home network. It does not migrate previous runs. Keep both players on the same edition and version.

**Steam friends.** The combined installer includes the runtime. When using the optional ZIP instead, extract it in full and keep steam_api64.dll beside FTL Co-op.exe. Both players must be online in Steam, have a valid FTL license and be Steam friends. The launcher checks your account locally. FTL may appear in Steam as your current game.

## Build from source

Use 64-bit Windows, PowerShell and Visual Studio Build Tools with the .NET Framework 4.8 targeting pack and Roslyn C# compiler. From the repository root run

```powershell
.\build-launcher.ps1
```

The default output is `dist\v0.6.0-beta.10\FTL Co-op.exe` with LICENSE and THIRD-PARTY-NOTICES.md. F1 displays both inside the application. The LAN build requires no game installation, dependency download or Steam SDK. Keep older executables and SDK files out of release packages.

To create the combined installer, install the Visual C++ x64 build tools for export checks and supply your own original Valve SDK archive. From the repository root run

```powershell
.\build-installer.ps1 -SteamSdkZip 'C:\path\to\steamworks_sdk_165.zip'
```

Output goes to `dist\private-steam\setup-0.6.0-beta.10\FTL-Coop-Setup.exe`. The separate LAN build remains available without SDK access.

## Play

1. Use the same setup and edition on both PCs. If using a standalone ZIP, extract it, run FTL Co-op.exe, pick the original FTL directory and a separate, dedicated destination, then click **Install**.
2. Approve the download of any missing files from the two FTL-Hyperspace repositories on GitHub. This requires up to 20 MB. For offline setup, put both exact files from [dependency notices](THIRD-PARTY-NOTICES.md) into `%LOCALAPPDATA%\FTL Co-op\dependencies`. A failed verification stops setup. Move the invalid file out of the cache before retrying.
3. Choose a nickname and use Refresh to rescan the host list. For Steam, choose **Steam** on both PCs. One player clicks **Host on Steam** and the other selects that friend under **Join a game**. For LAN, choose **Home network**. The LAN host clicks **Host a game**, then **Copy private invite** and shares the code privately. The guest clicks the host name or enters the host address and pastes the invite. Only allow private networks in Windows Firewall.
4. In the lobby both press **Ready**, then the host presses **Launch**: FTL starts on both PCs, and the launcher moves
   to the tray (double-click its icon to open it). When FTL closes, you are back in the lobby.
5. Wait for "CO-OP: connected". For a new game, both open the hangar. Match FTL difficulty and Advanced Edition (AE).
   The lobby's co-op difficulty is a separate setting. The host presses Start first, then the guest.
   To resume, both press Continue. If settings differ, the mod pauses before linking or sharing scrap.
   Return to the hangar to correct a new game, or restore a matching pair of saves for Continue.

If the Steam license check fails, sign in to the account with FTL and choose **Steam** to retry. You can explicitly select **Home network** for LAN play. Do not expose LAN ports to the internet.

**Difficulty**: two ships against one enemy is easier than the normal game, so the host picks a co-op level in
the lobby's **Difficulty** box. The guest sees the choice. It is separate from FTL's own Easy/Normal/Hard, which you
still both pick in the game; if your games are on different FTL difficulties, both see a warning, as enemies and
scrap would not match.

- **Easy**: enemies have 30% more hull. The flagship has 50% more hull in each stage.
- **Normal**: 50% more hull, weapons charge 10% faster and shields recharge 15% faster. Flagship: 75% more hull.
- **Hard**: 75% more hull, weapons 20% and shields 30% faster, one more shield layer from sector 5, and ships that
  board you bring one more boarder. Flagship: twice the hull.
- Missiles and bombs never charge faster.
- **Veteran enemies** (a tick box): about one shared fight in five has a tougher enemy, marked VETERAN next to TARGET:
  one more shield layer, two more engine power, or one weapon a step better. It pays 25% more scrap, shared as usual.

Only enemies you meet after a jump made together are changed; a fight one of you meets alone stays as in the normal
game. The host's choice is remembered for the next time, and **Two windows** uses it too.
`play-local.ps1 -Level 1..3 -Veterans` sets it when starting both games from the script.

**Updates** are manual. Close both launchers, including tray icons, and use matching builds. See [safe updates and rollback](SECURITY.md). No player sends an executable to another player through the lobby.

**Connection quality** appears beside the ping at the bottom of the game. Yellow starts at 120 ms round trip or 40 ms jitter. Red starts at 250 ms or 100 ms jitter. A sync warning or reconnect message takes priority. A warning does not change event timing.

**Shared checkpoint saved** means the launchers found matching latest checkpoints on both PCs. Backups stay on each PC. If the lobby connection drops while the game link survives, rejoin the lobby after closing FTL and check the starred saves.

**Interruptions** trigger a safety pause after the connection times out. Leave the games and helpers running while they retry. After the link returns, check both ships and press Space to resume. Unpausing while disconnected allows solo play and can cause divergence. A closed helper may need to be restarted. If either game exits or warnings persist, close both games and return to a matching save. Press F9 in each launcher to export local diagnostics. Automatic failure reports are available through **Open local reports** in the tray menu. If a rewind stalls, close FTL on both PCs, reconnect with the same player and use **Retry restore**.

**Going back** uses up to 12 recent paired snapshots in the lobby's Saves box. Page through the list and look for the star beside the newest shared checkpoint. The launcher keeps earlier copies for recovery. Only the latest copy of each checkpoint can be selected. Check the last backup time and any warnings before relying on it.

Pick a shared save and press **Go back together**. Once your partner agrees, launch and both press Continue. The previous Continue stays in `backups/before-restore.bak` until the next restore. Matching checks the seed, sector, location, beacon count and checkpoint generation. Legacy saves lack that generation. If you try a legacy pair, back both up first, use Continue together and save again before attempting a joint rewind. Older saves also lack the new enemy health record. Start a disposable new run for playtesting.
If interrupted, close FTL and reconnect the same launchers. Before a commit the request cancels,
and after a commit the launchers retry the restore. Keep the backups folder intact while pending.

**Shared scrap**: either player can revive using the shared balance. Watch for the ally spending
and store menu notices. Simultaneous purchases can put the fleet in debt. The status line shows
the amount until earnings cover it. Debt carries over when continuing a saved run.

Hyperspace offers to copy your normal profile on the first start, so you keep your unlocked ships.

**Two windows** at the bottom of the launcher, or `play-local.ps1`, starts both games on one PC.
For developer copies run `.\setup.ps1 -Ftl "C:\path\to\FTL" -Download` first, then `.\play-local.ps1`. Omit `-Download` to require previously verified dependencies in the repository's ignored `downloads` folder. Setup writes only to the development copies under `instances` and the local build/cache folders. Never point these at an existing game or personal folder.

## Developer checks

Run `.\verify.ps1 -Lua 'C:\path\to\lua53.exe'` for offline LAN packaging, layout, safety, dependency, restore and gameplay checks. Use Windows PowerShell, Visual Studio Build Tools and Lua 5.3. The build assembles the Lua modules in `mod` into `bin\coop.lua`. Pass `--mod bin` to the CLI.

Run `.\build.ps1` to compile the bridge. Run `.\tests\dependencies.ps1` after both builds to inspect the package and test offline file validation. Run `.\tests\restore.ps1` for synthetic restore tests. With Lua 5.3, run `lua5.3 tests/sim.lua mod/coop.lua` for gameplay simulations.

Run `.\tests\safety.ps1` for loopback and install checks, and `.\package.ps1` for a local ZIP and SHA-256 file. The CLI requires matching FTL_COOP_INVITE environment variables for remote LAN connections. The launcher handles pairing itself. See docs/STEAM.md and docs/BETA.md in the source tree for packaging and remaining validation. Run tests/editions.ps1 after building both packages to check update isolation.

## What is shared

- **The enemy**: hull, shields, systems, ion, crew (with the same names), fires, breaches, cloaking, its escape timer,
  and the stages of the flagship. The host's game decides.
- **One target at a time**: the enemy attacks one player, then switches after a volley, at most two turns in a row.
  Its first volley goes to the stronger ship (hull, shields and weapons), and after that it leans to the stronger
  ship too, but not always. "Targeting: You" or "Targeting: ALLY" is in the enemy's window. This includes its
  boarders, drones, mind control, hacking and the flagship's surges. Weapons that store shots, such as the Ion
  Charger, only fire them at the player under attack.
- **Boarding**: your boarders and the other player's fight side by side on the enemy ship, and the other player's
  boarding drones show up too. Hacking and mind control by one player also work for the other.
- **Scrap, pause and the map.** During a shared fight, a menu or event window open in one game makes the other wait.
- **Shots**: you see the other player's shots, and the enemy's shots at them, with their sounds. The other player's
  ship floats faded in the background at the top right; their shots leave from it.
- **Jumps** require both players to click the same beacon. Click again to withdraw before your vote locks.
  Different window sizes are supported. If CONFIRM appears, click the marked destination on that PC.
  Once committed, the destination stays pending until both ships arrive. Reconnect before following.
  Outside a committed jump you can travel independently when separated or after losing your ally.
- **The next sector** is chosen together: the first to reach the exit waits there for the other. If one of you
  went ahead anyway, the other can only follow to the sector marked ALLY.
- **Waiting**: the map's WAIT button (out of fuel, or at the Last Stand) is a vote like a jump when both of you can
  wait. At the Last Stand each wait brings the flagship closer, so you only wait together there while the other
  player is still flying. What happens while you wait without fuel is still rolled in each game on its own.
- **Answers to a ship**: a bribe, a surrender or a mercenary offer is asked in both games, and you both have to choose
  the same answer. It is paid once from the shared scrap, and both get the reward. If only one of you is asked,
  that answer counts, and peace ends the fight for both.
- **The rebel fleet**: events that delay or speed it up count for both, once even if both games show them.
- **Support strike**: while the other player fights and you do not, a SUPPORT STRIKE button appears by their ship's
  view. It fires a missile from your ship in the background at their enemy (3 damage; it passes shields, but a
  defense drone can shoot it down), then
  recharges for 60 seconds.
- **The other ship**: a small view with rooms, systems, crew, doors, fires, breaches and oxygen. Click it to enlarge it.
  The view mirrors the other crew's movements, combat, repairs and firefighting. Red icons show destroyed systems, orange marks damage and blue indicates ion damage.
- **Gifts**: buttons under the enlarged view send fuel, missiles and drone parts with one click. Crew and cargo need a
  second click to confirm, and only work at the same beacon, and not while an enemy is hostile. To send a fitted weapon or drone, move it to
  cargo first. If the other cargo hold is full, the item waits in the game's "Over capacity" box until it is swapped in;
  it is left behind at the next jump.
- **Helping aboard**: while the other player has intruders, at the same beacon, the enlarged view shows SEND CREW.
  It sends the crew in your teleporter room (in a fight, the teleporter must be charged). Over there they fight as
  your people. You control them. Left-click one helper or drag a box around several, then right-click a room.
  Click an empty spot to clear selection. Click CLOSE to return to your ship without recalling them.
  Their health counts in both games, death too. They come back to your teleporter room 3 seconds after the last
  intruder is gone, at a jump, or with CALL BACK. The other player sees them as ALLY- crew.
- **Second chance**. When a linked ship loses its last crew without a working clone or takes lethal damage,
  it becomes disabled. An emergency pilot keeps a crewless ship in the run. Disabled ships retain a small hull
  buffer and can jump, but cannot charge weapons. Stay in the run and meet at a store. Close the shop window
  while still at that beacon. The surviving player clicks REVIVE ALLY in the small or large ally view.
  It costs 50 shared scrap in sector one, plus 10 per additional sector. Each previous revival by that player
  doubles the price. Revival restores the ship to 7 hull and at least two crew. Paid repairs above 7 are kept. Losing both ships ends the run.
  Reviving cannot recover a run after leaving for the hangar or main menu.
- **Run stats**: when a run ends, lost or won, a CO-OP RUN panel shows both players' jumps, enemies beaten, damage
  dealt and taken, crew lost, scrap, gifts, support strikes and trips to help.

Other story choices are your own. You see what the other player chose. At the same beacon, blue options also count
the other player's crew, systems, weapons, drones and augments; the event window says so when that opened one. A
blue option can start a fight in one game only; the other player can then help with the support strike.

## Not shared

- The enemy's drones fly in both games, but their shots only count for the player under attack.
- Intruders who stay aboard after their ship is gone are only that player's problem, though the other player can
  send crew to help (see Helping aboard).
- If the enemy's last crew are boarding the other player, the fight ends for you once they are dead there; a note
  says so.
- Fuel.
- The view of the other ship leaves out its weapons, drones and incoming shots.
- Both players collect the full reward from each kill. Without a co-op difficulty (see Play), enemies are as in the
  normal game, so two players have it easier.
- Ship unlocks and achievements: each player keeps their own. Runs are seeded so both maps match, and Hyperspace
  normally drops unlocks from seeded runs, so the game copies turn that setting on.

## How it works

Hyperspace scripts cannot use the network. `mod/coop.lua` keeps a block of integers in memory; the launcher finds that
block in the running game and exchanges it with the other player's launcher over TCP port 47700. Hosts are found with
UDP on the same port. The two launchers talk on TCP port 47701 for the lobby and checkpoint restores. LAN pairing authenticates both endpoints at connection time. Traffic remains unencrypted. Play only with people and networks you trust.

Each side sends running damage totals to tolerate missed frames. Shots and gifts are numbered and repeated. What recovers or moves (shields, systems, crew,
fires) follows the host's game; the guest reports only what its own weapons did. Messages are compressed and never queue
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
| `build-launcher.ps1` | Builds the local launcher and includes the notices |
| `setup.ps1` | Rebuilds the two development copies; run after changing `coop.lua`, with both games closed |
| `tests/sim.lua` | Sync tests against a mock game: `lua5.3 tests/sim.lua mod/coop.lua` |
| `tests/restore.ps1` | Isolated rewind and interruption tests using temporary saves |
| `tests/BadLink.cs` | Stands between the two bridges and adds delay, stalls and dropouts |
| `tests/SteamLoop.cs` | Checks the Steam connection between two processes on one PC, without the game |
| `src/Dependencies.cs` | Versioned upstream URLs, integrity checks and local cache |

## License

[MIT](LICENSE) for original co-op work. See [third-party notices](THIRD-PARTY-NOTICES.md) for game, Steam and Hyperspace terms. The Git allowlist excludes game copies, dependencies, private plans, screenshots, logs, saves and binaries.
