# FTL Co-op 0.6.0-beta.10 dependency notices

The MIT license in LICENSE covers original FTL Co-op work. Other projects and games retain their respective terms. This unofficial community project is independent of Subset Games, Valve and the Hyperspace team.

## FTL Hyperspace 1.23.2 for Windows

Credit to the [FTL Hyperspace contributors](https://github.com/FTL-Hyperspace/FTL-Hyperspace/releases/tag/v1.23.2). This release uses [Creative Commons Attribution-ShareAlike 4.0 International](https://creativecommons.org/licenses/by-sa/4.0/). See its [version-specific license and component notices](https://github.com/FTL-Hyperspace/FTL-Hyperspace/blob/v1.23.2/LICENSE.md), including ZHL by Kilburn (@FixItVinh). Recheck terms before changing versions.

The launcher obtains the unmodified upstream archive separately. On the player's computer it applies Hyperspace to a separate game copy, registers coop.lua, changes the save prefix and enables seeded unlocks. Upstream DLLs are unchanged. The resulting game copy stays local.

[FTL.Hyperspace.1.23.2-Windows.zip](https://github.com/FTL-Hyperspace/FTL-Hyperspace/releases/download/v1.23.2/FTL.Hyperspace.1.23.2-Windows.zip)

SHA-256 `4f3a87bd9e6dd2efc9fa1505e77bcd05bb31ed711ffe88c6167d4cde50dd7a8b`

## FTL Version Rollback

Credit to the [FTL-Version-Rollback project](https://github.com/FTL-Hyperspace/FTL-Version-Rollback/tree/bce6c003a59822885ea35098432fb50ff2cf2efd). The pinned tree has no explicit project license that we could verify. This project claims no rights to redistribute its patches. The player obtains the patch directly from upstream for local use with their own game.

[Steam-1.6.14.bps](https://raw.githubusercontent.com/FTL-Hyperspace/FTL-Version-Rollback/bce6c003a59822885ea35098432fb50ff2cf2efd/patch/Steam-1.6.14.bps)

SHA-256 `a1b70589c0614ee9aa9c1acd55af527bbec10f3e7af4640579b03ced0bd69f52`

The launcher selects one patch. Additional files from the [same pinned upstream folder](https://github.com/FTL-Hyperspace/FTL-Version-Rollback/tree/bce6c003a59822885ea35098432fb50ff2cf2efd/patch) are listed below with SHA-256.

| File | Digest |
|---|---|
| Steam-1.6.12.bps | `6a3300a5949796733ce5fdc62fb25395b8d0e479dde3a1315e7777e5bf35d014` |
| Steam-1.6.13.bps | `b2bce4931a941c21dd395af9bc7c007ddb10e67323118202629d348fbe979281` |
| Steam-1.6.22.bps | `2c5ca0c417683db84785e2d48758e8b6fdc692f22da6bf9a7c61767d89dee0bf` |

## FTL and Steam

FTL: Faster Than Light and its assets belong to Subset Games and its licensors. Steam and Steamworks belong to Valve. Each player supplies a licensed game installation. Keep game files, libraries, modded copies, player data and dependency caches out of source control and release packages.

The standalone LAN package contains no Steamworks runtime. The combined installer embeds the Valve runtime and installs it only when Steam friends is chosen. The sole SDK file in the installer or Steam package is the unmodified Windows x64 steam_api64.dll from Valve's Steamworks SDK 1.65 redistributable_bin, copyright Valve Corporation. It is covered by the [Steamworks SDK Access Agreement](https://partner.steamgames.com/documentation/sdk_access_agreement). SHA-256 `E6D9BAFB9A41E42FBA7B21553DB49F8719027AF3F0DEB23FF86CFC44D60E776D`.

The Steam edition uses FTL App ID 212680. This is an unofficial mod. The SDK archive and game files are not included.
