# Beta candidate validation

## Public beta.12.1

- Two muted 1280×720 games on a local connection used a simulated invitation. Old preferences that enabled Veterans on Easy and disabled them on Normal were ignored. Both lobbies showed the host’s Hard setting and both games reached the hangar. Live two-PC Steam play remains untested for this patch.
- Updates from beta.12 passed for separate and direct Steam and LAN installations. The migration test also verified the archived sector 4 campaign with the save reader.
- Gameplay tests cover all three difficulties, the old toggle position, Veteran cooldown and bonus scrap.

## Public beta.12

- The packaged installer migrated separate beta.10 Steam and LAN installations to disposable Steam folders. Tests covered conflicting saves, unfinished rewinds, rollback after a locked settings file, matching shortcuts, and keeping both copies.
- Two windowed 1280×720 games continued a paired sector 4 campaign at beacon 21. They defeated the Auto-Scout, repaired both ships at a store, voted for the Zoltan Homeworlds and saved during a Mantis Scout fight at beacon 25. The guest rejoined first after a full restart. Both completed the fight and reached sector 5, beacon 26 with 510 shared scrap. The final saves had matching checkpoint IDs.
- FTL logged 22 profile-save warnings per player across the two linked sessions. Each player also had 22 completed profile file replacements. Both final profiles matched their respective backups. No progress loss was observed.
- This test used isolated save names and a local loopback helper with the migrated game binaries. It did not exercise automatic launcher startup or live Steam networking between PCs.

## Public beta.11

- Two windowed FTL copies opened the in-game lobby, changed difficulty and Veterans, joined, readied and reached the hangar. Test pairs included 1920×1080 with 1280×720, 2560×1415 with 1600×900, and 1440×900 with 1366×768. Windows limited the height of the 1440p window. The test used 125% Windows scaling and a guest in 100% DPI compatibility mode. Desktop launcher sizing checks also covered 150% and 200%.
- The local helpers simulated Steam invite delivery over loopback and isolated test save names. The [lobby screenshot](screenshots/coop-lobby.png) shows this test. Live two-PC Steam testing remains open.
- Installer checks covered both editions, updates, rollback, removal, an existing Hyperspace installation and simulated Multiverse data. Full Multiverse gameplay remains unverified.

## Public beta.10

- The simulation passed 8,653 checks, including 137 paired jumps across 60 trials with packet loss. The 19 separate regression probes also passed.
- Restore tests covered locked and damaged files, retries from either player and a byte-for-byte restore of two sector 4 saves. These checks run outside FTL.
- Two-player Steam play reached sector 3 in an earlier beta. A complete two-PC campaign and live recovery testing remain open. The earlier entries below record the state of individual builds at test time.

## Run settings in beta.8

- Both players enter the hangar. Compare native FTL difficulty and Advanced Edition independently of the host's co-op rule. The host starts first. Continue and restart also check settings before sharing state.
- Offline coverage includes all 36 pairs of settings for both New Game and Continue. The seed 73 suite passed 8,642 checks, including 137 jumps in 60 lossy trials. All 19 separate probes passed.
- Additional offline checks on the installer script covered the hangar Start button, changing and correcting settings across all 36 player combinations, and 64 simulated reloads using campaign variables. All 324 hangar checks and 960 reload checks passed.
- Full Steam and LAN beta.7 installs updated to beta.8 in disposable directories. Each retained sample settings and a backup. The installed Lua matched the script from the tested branch. Original FTL files were unchanged.
- Live validation remains open. Confirm the Start control in both window sizes, test a last-second change, and check both status messages after a mismatched Continue. Use a dedicated test display. For windowed lab copies disable the manual resolution override and check the video mode in FTL.log.

## Campaign checks for beta.7

- Two instrumented local copies of beta.6 completed eight sectors and all three Flagship phases with an assisted pilot. A sector 4 exit required clicking the edge of the beacon to avoid a hidden support strike.
- Replaying that section with the candidate fix at 1280x720 and 1600x900 let both players confirm the beacon center without spending a strike. The simulator also covers the Flagship AI taking over in each phase.
- One instrumented checkpoint load crashed on the host. The same pair loaded on both the original and patched scripts without automation. The cause remains open. Repeat Continue and the final victory check on separate Steam PCs.
- The packaged script passed 8,021 checks with seed 73, including 134 paired jumps across 60 lossy trials. All 19 regression probes passed.
- Full beta.6 Steam and LAN installs updated to beta.7 in disposable directories. Both retained sample settings and backups. The script in each installed game archive matched the tested replay script byte for byte.

## Stability checks for beta.6

- Run `.\scripts\verify.ps1 -Lua 'C:\path\to\lua53.exe'` in Windows PowerShell to build and inspect the LAN ZIP and exercise the assembled Lua script. Seed 73 passed 7,994 simulator assertions, including 134 shared jumps in 60 delayed and lossy trials. Each trial ends with an explicit agreed destination. The simulator disables clock-based reseeding so the supplied seed controls the inputs.
- The 19 targeted regression cases cover both reload orders, stale generation, interrupted transfers and revive, failed crew insertion, helper health, translated events, spending, rescue and late follow. The simulator also checks damage on Continue and an injury on the recall frame.
- Two muted FTL copies on one PC used a fixed lab seed, isolated profiles, development bridges and instrumented scripts. At 1280x720 and 1600x900 the wrong replay point needed manual confirmation. Both games arrived at beacon index 5 with 20 scrap and the same 11-hull enemy. A second pair continued the snapshots and agreed on hull, scrap and generation. A lethal area hit disabled one ship at 3 hull.
- The launcher rewind handlers restored those lab snapshots byte for byte in isolated destinations. To repeat with disposable snapshots, use `.\tests\restore.ps1 -LabPair 'host.sav','guest.sav'`. Synthetic checks also covered truncated saves, checkpoint identity, retention, interrupted commits and a locked file.
- Both editions passed disposable setup and maintenance tests using cached dependencies and Steam 1.6.14. These included launchers from beta.2 through beta.5, cross-edition refusal, pending restores, locked-file rollback, staging cleanup and selective removal. The original executable and archive hashes were unchanged. The private runtime passed the import and simulated ownership checks.
- Still needed on two PCs are real Steam matchmaking and relay tests on this build, a campaign through the flagship and a joint rewind from the packaged lobby. Also check multiple monitors and display scales, clean installations, and a disconnect during launch or a committed jump. Retain both F9 reports. The private installer stays subject to the distribution checklist in STEAM.md.

## Jump checks for beta.5

- Two local windows at 1280×720 and 1280×800 reached the same encounter automatically after the host moved the cursor off the vote.
- With 1280×720 and 1600×900, the scaled guest jumped automatically. A test script deliberately changed the host's saved pixel to a different beacon. FTL rejected the wrong destination, displayed CONFIRM and accepted a manual click on the correct one.
- Simulated cases cover offsets, fractional scales, closing and reopening the map, motion between hover and press, dropped requests, WAIT and sector votes.
- Before widening testing, try real fullscreen switches, Windows mixed DPI monitors, slow PCs, late-sector WAIT and sector transitions over Steam on separate machines.

## Gameplay checks for beta.4

Two muted local instances were exercised over the LAN bridge with test-only scenario scripts. Both games jumped into the same fight, registered the pirate destruction and agreed on salvage after boarding. The ally test moved two visiting helpers together. The store test restored 7 hull twice, charging 50 and 100 from the shared balance. A separate powered clone bay test returned a crew member without disabling the ship. These tests do not cover internet latency or a complete campaign.

The installer checks used the local cache with Steam 1.6.14 and both previous launcher versions. Both editions passed installation, updates, repair, selective removal and locked-file rollback. The source game hashes were unchanged.

- Use disposable, matched copies for the two-player checks in PLAYTEST.txt. Recheck helper selection in both directions and when the view is scaled. Compare the remote view with the receiving player's crew, rooms, doors, fire and engines.
- Test lethal damage and last crew loss separately. A disabled pilot needs to stay in the run. At a store, dismiss the shop, click REVIVE ALLY in the preview or expanded view and check 7 hull and at least two crew. Retest after buying repairs and with a powered clone bay.
- Verify first and second sector-one prices of 50 and 100 scrap. Test simultaneous deaths, disconnect during a rescue, save and continue, and the same scenarios over Steam on separate PCs.
- Use the installer checks below with both packaged beta.2 and managed beta.3 versions in the previous dist folder.

## Single installer checks for beta.3

- Verified the embedded resources against both built launchers, the Valve runtime, the game script and the included documents. The standalone setup process started in an otherwise empty folder.
- Rendered both setup choices on Windows. Detected the installed Steam FTL library, matching Steam beta.2 upgrade and separate default LAN destination.
- Exercised the packaged installer engine using disposable game copies from Steam 1.6.14. Tested both editions, fresh GitHub downloads, verified offline cache use, download cancellation, rejection of unrelated folders and cross-edition updates, matching packaged beta.2 upgrades, pending restores, rollback on a locked file, repair and selective removal. Verified the source executable and data hashes after the tests.
- To repeat the engine tests, run tests/installer.ps1 with -Ftl and -Cache. Add -Beta2Dist with the prior dist directory to include the upgrade test. Add -FreshCache to download both public dependencies into the test workspace.
- Still to test on a second PC are the full interactive setup flow, shortcut creation, Steam discovery and a complete two-player session. This is an unsigned, private playtest build.

## Edition checks for beta.2

- Compared all 38 Steam API imports with the signed SDK 1.65 x64 runtime. Two processes on the same account checked the FTL subscription twice each, exchanged 20 MiB over loopback and detected closure. Ten synthetic decisions cover login, changed account, wrong App ID and missing licenses.
- Both editions prepared disposable game copies from Steam 1.6.14. Verified the independent Hyperspace prefixes inside the game archives, file receipts, rollback hash and selective removal. Original FTL executable and data hashes were unchanged. Run tests/install-editions.ps1 with -Ftl and -Cache after building both packages to repeat this check.
- Verified same-edition updates with backups and rejection in both cross-edition directions using disposable installations. No GUI, separate-account, remote relay or campaign validation is implied.

## Earlier local evidence

- Verified checksums of the four upstream Steam patches. Only 1.6.14 has been exercised with an actual source game. The resulting executable matched the expected 1.6.9 SHA-256. The original executable and data archive hashes did not change.
- Tested the game and lobby invite handshakes on loopback, mismatched invites, different channels, malformed checkpoint IDs, failed file validation, install boundaries and selective removal.
- Verified two real, muted, isolated Windows games with unique test profiles on one PC using the development bridges. The games agreed on seed, 20 shared scrap and checkpoint identifiers. Both paused after stopping the guest bridge, remained paused after it restarted and resumed together.
- Tested the private Steam transport with two local processes. The 20 MiB transfer matched byte for byte and the client detected closure. No two-account session was established.
- Lua seed 1 completed 7,173 checks. The randomized section's count varies with the simulated events. The restore harness covers interrupted handshakes at three points and locked-file retry using synthetic saves.

## Further testing before a stable release

1. Verify the packaged launcher on clean Windows installations with different Steam library paths, display scales, non-English names, Steam Cloud settings and existing mods. Include offline install, update, rollback and removal.
2. Exercise the other Steam versions with authentic installs before advertising them as tested.
3. On two PCs, swap hosts and test discovery, wrong invites, readiness, launch, real store revival, gifts, simultaneous spending, boarding, events and all flagship phases. Complete a campaign, save and continue on another day, then rewind using real copies.
4. Drop the connection during combat, jumps and checkpoint restore. Keep both diagnostics files and verify the shared session ID. Check recovery under sustained latency and interruptions.
5. Obtain independent tester feedback. Block release on save loss, hangs, persistent divergence or an unverified install path. Repeat the live checks in STEAM.md.
6. Verify the exact artifact, notices, trusted checksum channel and rollback instructions. Check the packaged contents again immediately before any separately authorized publication.
