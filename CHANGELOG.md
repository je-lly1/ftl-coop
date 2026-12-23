# Changelog

## 0.6.0-beta.12.1 - Veterans follow co-op difficulty

- Easy has no Veterans. Normal and Hard automatically include them. The lobby no longer has a separate toggle.
- The 20% chance, one-fight cooldown and 25% scrap bonus are unchanged. Existing encounters keep their saved state.
- Update both players to beta.12.1. The installer recognizes beta.12 as an older build.

## 0.6.0-beta.12 - Migrate a separate copy to Steam

- Move a separate installation into Steam, keep both or cancel. Preserve the primary campaign, profiles, game settings, launcher preferences and checkpoint history.
- Back up replaced settings and stop on conflicting progress or a pending rewind. Retire the old launcher and matching shortcuts only after the Steam copy passes verification.

## 0.6.0-beta.11 - in-game lobby and Steam installation

- Host, join, invite Steam friends and choose co-op difficulty from FTL's main menu. Link both games to start or continue together.
- Default to direct Steam installation on clean systems. Detect existing installs and offer Update or Uninstall. Back up saves and profiles before changing a direct install.
- Ask before installing over detected Hyperspace or Multiverse files. Keep existing scripts and restore the previous mod files when uninstalling a direct installation.
- Explain lobby mismatches, compare unpacked game data when archives differ and rebuild separate game copies on Repair.
- Resize the desktop helper by dragging an edge or corner. Use the tray for diagnostics.
- Retry an interrupted jump after checking the selected beacon again. Log the reason for retries and manual confirmation.
- Block support strikes from disabled ships and discard late requests when the target escapes or the fight changes.
- Keep ally shields inside the compact panel, hide targeting labels during events and escapes, and skip old projectile visuals after reconnecting.
- Leave one ordinary fight after a Veteran. Eligible fights keep their 20% chance. Difficulty bonuses and shared scrap payouts are unchanged.

## 0.6.0-beta.10 - connection and recovery feedback

- First public Windows prerelease with Steam friends and LAN / Local in one installer.
- Show connection quality, reconnect and sync warnings, and confirm matching checkpoints in play.
- Explain mismatched builds in the lobby and make reports accessible before launch.

## 0.6.0-beta.9 - checkpoint recovery and diagnostics

- Capture the final Continue file on game exit. Match saved difficulty and Advanced Edition when offering a shared checkpoint.
- Retry an interrupted restore with the original partner. Verify the staged and restored files and preserve a changed Continue before retrying.
- Record warning codes, link state, beacon and combat details in F9 reports. Keep the last five automatic failure reports locally.

## 0.6.0-beta.8 - matching run settings

- Both players open the hangar and match FTL difficulty and Advanced Edition. The status line shows both selections on a mismatch. Start is blocked until the settings match. The host starts first.
- Continue and restart check run settings again. Mismatched games stay paused and unlinked, keeping the players' scrap separate.
- The host still sets co-op difficulty independently in the lobby. Update both PCs to the same edition of beta.8. Setup recognizes managed beta.7 installations.

## 0.6.0-beta.7 - map clicks and Flagship victory

- Keep map clicks away from hidden controls. Confirming a beacon after combat no longer spends a support strike or blocks the jump.
- Count each Flagship phase when its hull is destroyed, even if the automated AI took control after the last Rebel died.
- Update matching beta.6 Steam and LAN installations in place. Both players should use the same edition of beta.7.

## 0.6.0-beta.6 - checkpoint and multiplayer stability

- Update both PCs to the same edition and build. Protocol 8 checks game data, dependencies and the shared script before launch. Use a fresh test run.
- Pause on a missing player or incompatible Continue. Match checkpoint generations, wallet totals and debt. Keep prior snapshots, report backup failures and page through the lobby's shared saves.
- Lock both jump votes before travel. Preserve the destination during manual follow and remember boosted enemy hull across Continue.
- Track temporary crew by identity and preserve health on arrival and recall. Check actual lethal hits and last-crew loss before disabling a ship. Revives restore seven hull.
- Save pending gifts, receipts and revive charges. Match shared choices and fleet events across translations. Tie shared refunds to paid choices.
- Coordinate launcher startup, protect save ownership, cap launcher scale and show a refreshable list of hosts. Setup reports recovery folders and offers selective staging cleanup.
- Include a LAN first-run guide, assemble Lua modules and check the packaged script with verify.ps1.

## 0.6.0-beta.5 — window-independent jump votes

- Replay each player's own map point after both votes agree. Check the target in FTL before pressing, including sector and WAIT votes.
- Offer manual confirmation when the point no longer matches or automatic input fails.
- Update both editions together. The launcher and script now use local mailbox version 7.

## 0.6.0-beta.4 — ally controls and rescue

- Left-click or drag to select visiting helpers and right-click a room to move them.
- Show the remote crew animation frames, fire tiles, door level, shields and engine flames using locally installed resources.
- Intervene on last crew loss in a linked run. Protect a disabled ship against continuing fire and sabotage and offer revival in both ally views.
- Set revival to 7 hull, preserving repairs already bought. Keep the existing scrap prices.
- Resolve crew combat aboard the enemy ship on the host to prevent early salvage on the guest.
- Recognize managed beta.3 installations in the combined Steam and LAN setup.

## 0.6.0-beta.3 — single installer for private testing

- One Windows x64 setup file with Steam friends and LAN / Local options, Steam library detection, optional desktop shortcut, Start menu entry and playtest guide.
- Added matching beta.2 updates, repair, selective removal and recovery copies. Setup refuses unrelated folders, cross-edition replacements and pending rewinds.
- LAN uses its own default install folder and shortcut. Save prefixes and gameplay remain unchanged.

## 0.6.0-beta.2 — local LAN and private Steam candidates

- Updated Steam networking to the verified Steamworks SDK 1.65 runtime. Added local license, account, App ID and friends checks.
- Kept the LAN package independent of Steamworks. Separated installation folders, shortcuts, saves and update checks.
- Added offline license and native API tests, installer tests and separate ZIP checksums. Steam remains private pending permission and two-account validation.

## 0.6.0-beta.1 — local candidate

Adds offline packaging, checksums, a manual update helper with rollback, diagnostics instructions and a beta verification checklist. No public release has been made.

## 0.5.0 — local alpha

Added a bridge heartbeat, validated local reconnect and added pinned private Steam profiles. Two-PC testing is still required.

## 0.4.0 — compatibility

Selects a rollback patch for four Windows Steam builds and verifies the resulting 1.6.9 executable. Tested with 1.6.14.

## 0.3.0 — recovery

Pauses on link loss, warns about persistent beacon, scrap and enemy hull differences, and exports session counters through F9.

## 0.2.0 — installation and LAN safety

Added private invites, bounded lobby queues, staged installation, retained prior game copies and selective removal of unmodified files.

## 0.1.0 — local development milestone

- Established the source repository and MIT license for original contributions.
- Moved Hyperspace and the version rollback patch out of the executable. Installation checks the size and SHA-256 of both files, including offline copies.
- Added dependency credits and a license viewer (F1).
- Made trusted LAN and two-window play the default. Steam networking remains experimental, disabled by default and requires a separately supplied runtime.
- Removed executable transfers between peers. Both players install matching builds manually.
- Retained the existing gameplay, checkpoint recovery and shared scrap fixes.

This milestone has not been published. It has no automatic release updater.
