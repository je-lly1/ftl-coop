# FTL Co-op guide

[Download beta.12.1](https://github.com/je-lly1/ftl-coop/releases/tag/v0.6.0-beta.12.1) · [Move to Steam](#moving-a-separate-copy-into-steam-in-beta12) · [Revive a ship](#reviving-a-ship) · [Recover a save](#saves-and-recovery) · [Troubleshooting](#troubleshooting)

## Install on both PCs

Each player needs a licensed Steam copy of FTL on Windows x64. Close FTL and its tray helper, then back up `Documents\My Games\FasterThanLight`. Run the **same installer** and choose the **same edition** on both PCs.

- **Steam friends** supports Steam and LAN. The default **Install in Steam** option lets you launch co-op with Steam’s **Play** button. Direct installation replaces `FTLGame.exe` and `ftl.dat`. Setup backs up saves and profiles in `%LOCALAPPDATA%\FTL Co-op\Save backups`.
- **Want to keep FTL untouched or play in two windows?** Uncheck **Install directly in Steam's FTL folder** and choose a separate folder.
- **Already installed?** Use **Update** to stay in the same folder. Use **Scan for installs** if needed, or [move a separate copy to Steam](#moving-a-separate-copy-into-steam-in-beta12).

The installer is unsigned. If antivirus blocks a file, leave it quarantined and check the [security guide](../SECURITY.md#windows-installer).

## Joining a game

**On one PC**, choose **Two windows** in a separate copy’s [desktop launcher](#saves-and-recovery).

**On two PCs**, click **Open game** or launch a direct install through Steam. Both players open **CO-OP** on FTL’s main menu.

| Connection | Host | Guest |
| --- | --- | --- |
| Steam | Choose **Host Game** and invite your Steam friend. | Accept with co-op open at the title screen, or choose **Join Friend**. |
| LAN | Choose **Host Game** and share the code privately on a trusted network. | Copy the code, select the host and click **Paste Private Code and Join**. |

The host picks [co-op difficulty](../README.md#co-op-difficulty). Veterans are automatic on Normal and Hard and off on Easy. Both click **Ready**, then the host clicks **Link Games**.

- **New game** — Match FTL difficulty and Advanced Edition in both hangars. The host presses **Start** first.
- **Continue** — The host chooses **Continue** when both players have matching saves.

## Moving a separate copy into Steam in beta.12

For a separate beta.10, beta.11 or beta.12 copy, check **Install directly in Steam's FTL folder** and click **Install in Steam**. If needed, use **Find separate copy** to select the folder containing `FTL Co-op.exe`. Check both paths before confirming.

- **Migrate to Steam** keeps your primary campaign, profile, settings and checkpoints. After verification, setup removes the old launcher, managed game files and matching shortcuts. Finish any pending rewind first. Setup stops if saves conflict.
- **Keep both** preserves the separate copy for two-window play. Copies of the same edition share the primary save and profile.
- **Cancel** leaves both folders unchanged.

Migration doesn’t move other mods. Install them in the destination first.

## Playing together

- **Travel** — Vote for the same beacon or sector. If **CONFIRM** appears, click the marked destination on that PC. Agree on shared bribes and surrender offers. Most story choices are individual.
- **Scrap and pause** are shared. Fuel is separate. Take turns shopping to avoid spending the same scrap twice.
- **Gifts** — Open **ALLY** to send supplies. For crew or cargo, meet at the same beacon outside combat and click twice to confirm. Move equipped items to cargo first.
- **Boarding help** — If your ally has intruders at your beacon, put crew in a powered teleporter and choose **ALLY → SEND CREW**. Drag to select, right-click to move and use **CALL BACK** to recall them.
- **SUPPORT STRIKE** fires a missile when your ally is fighting and you aren’t.

### Reviving a ship

**Stay in the run.** Going to the hangar or main menu prevents revival. Meet at a store and close the shop. The survivor clicks **REVIVE ALLY** in the ally view.

Revival restores 7 hull and at least two crew. It costs 50 shared scrap in sector 1, plus 10 per additional sector. Each previous revival by that rescuer doubles the price.

## Saves and recovery

**Disconnected?** Leave both games and helpers running. Wait for the link to return, check both ships, then press **Space**. Playing ahead alone can put your saves out of sync.

**Need to rewind?** Close FTL on both PCs. Open PowerShell in each installation folder and run the command for that copy.

| Installation | Desktop launcher command |
| --- | --- |
| Direct Steam | `.\FTLGame.exe --launcher` |
| Separate copy | `& ".\FTL Co-op.exe" --launcher` |

Reconnect in the desktop lobby. In **Saves**, the star marks the newest shared checkpoint. Choose **Go back together**. Once your partner agrees, launch and both press **Continue**. If interrupted, keep the backups folder intact, close both games, reconnect with the same player and choose **Retry restore**.

## Troubleshooting

- **Offline setup** — Put both [dependency files](../THIRD-PARTY-NOTICES.md) in `%LOCALAPPDATA%\FTL Co-op\dependencies`.
- **Ready is disabled** — Check the mismatch message, edition, version and mods. Use **Repair** for a separate copy. For diagnostics, press **F9** in each desktop launcher.
- **Hyperspace or Multiverse** — Use matching mods, versions and load order. Setup asks before installing over either. Multiverse is experimental. Keep `FTL-Coop-PreviousMod` so **Uninstall** can restore the previous mod. Uninstall co-op before changing mods or verifying Steam files.
- **Removing a direct install** — Run setup again and choose **Uninstall**. If you started with clean FTL, verify the game files in Steam afterward.

[README](../README.md) · [Developer reference](DEVELOPMENT.md) · [Playtest checklist](PLAYTEST.txt)
