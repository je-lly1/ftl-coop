# Developer reference

[Player guide](GUIDE.md) · [Build instructions](../README.md) · [Steam packaging](STEAM.md) · [Beta test results](BETA.md)

## Build and test

Use Windows PowerShell from the repository root with Visual Studio Build Tools, Roslyn and the .NET Framework 4.8 targeting pack. The offline tests also need Lua 5.3.

| Task | Command |
| --- | --- |
| Build the LAN launcher | `.\scripts\build-launcher.ps1` |
| Assemble the Lua modules and compile the bridge | `.\scripts\build.ps1` |
| Build the LAN ZIP and checksum | `.\scripts\package.ps1` |
| Run packaging, layout, safety, Lua regression and simulation checks | `.\scripts\verify.ps1 -Lua 'C:\path\to\lua53.exe'` |
| Check dependency validation after building the launcher and bridge | `.\tests\dependencies.ps1` |
| Test checkpoint restoration | `.\tests\restore.ps1` |
| Check update isolation after building both editions | `.\tests\editions.ps1` |

The LAN build needs neither a game installation nor the Steam SDK. For the combined installer, follow the **Build from source** section of the [README](../README.md). Keep the SDK archive and older executables out of release packages.

## Run two development copies

Close both games first. Use a clean game folder as input and keep `instances` for disposable test copies. Rerun setup after changing Lua files.

```powershell
.\scripts\setup.ps1 -Ftl 'C:\path\to\FTL' -Download
.\scripts\play-local.ps1 -Level 2
```

Omit `-Download` to use verified files already in `downloads`. Levels 1–3 select Easy, Normal and Hard. Normal and Hard include Veterans. Easy has none. For CLI setup, pass `--mod bin` to use the assembled `bin\coop.lua`.

## How synchronization works

Hyperspace scripts cannot use the network. The launcher reads a block of integers in the running game and exchanges updates with the other launcher. The host tracks enemy state, including shields, systems, crew and fires. Both games track cumulative damage so missed frames do not drop hits. Numbered messages let the games repeat shots and gifts without applying them twice.

Each player votes for a destination ID. The pointer coordinates stay local. Before the jump, the script checks that the marked destination still matches the map. If the window changed, the player may need to confirm manually.

LAN uses TCP 47700 for gameplay, UDP 47700 for discovery and TCP 47701 for the lobby and restores. Pairing authenticates both ends, but LAN traffic is unencrypted. Use a trusted private network and never forward these ports publicly. The launcher handles pairing. Remote LAN sessions using the CLI need matching `FTL_COOP_INVITE` values. See [Security](../SECURITY.md).

## Source map

| Path | Purpose |
| --- | --- |
| [mod/](../mod) | Lua gameplay, travel, shared scrap, boarding and recovery |
| [src/Bridge.cs](../src/Bridge.cs) | Exchange game state between players |
| [src/Steam.cs](../src/Steam.cs) | Steam transport and friend discovery |
| [src/GameFiles.cs](../src/GameFiles.cs) | Prepare FTL and install Hyperspace |
| [src/installer/](../src/installer) | Installation, migration and removal |
| [src/launcher/](../src/launcher) | Lobby, tray helper, diagnostics and checkpoints |
| [src/Program.cs](../src/Program.cs) | Command-line tools |
| [tests/sim.lua](../tests/sim.lua) | Gameplay simulation |
