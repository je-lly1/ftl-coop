# Steam multiplayer

The standalone build defaults to LAN. The combined installer defaults to Steam friends. Separate copies support two windows. Each player supplies a licensed Steam copy of FTL. The Steam edition includes the verified Valve runtime.

## Signing a future Windows release

The beta.12.1 installer and both launchers are unsigned. To sign a future release, install the Windows SDK signing tools and use a trusted code-signing certificate accessible through the current user's Windows certificate store. Pass both `-SigningThumbprint` and `-TimestampUrl` to `scripts\build-installer.ps1` along with the usual SDK path. Use the certificate thumbprint and your signing provider's RFC 3161 timestamp service. Never commit private keys or certificate passwords.

The build signs and verifies each launcher before embedding its checksum, then signs and verifies Setup before computing the release checksum. It leaves Valve's runtime unchanged. Omitting both options creates the usual unsigned build. Signing identifies the publisher but cannot guarantee that SmartScreen will accept a new file. See [Microsoft's SignTool reference](https://learn.microsoft.com/en-us/windows/win32/seccrypto/signtool).

## Steam integration

FTL Co-op is an unofficial mod using the Steamworks SDK and FTL App ID 212680. Only the pinned runtime is packaged. Keep the SDK archive and any private correspondence out of the repository.

## Windows setup

Use `scripts/build-installer.ps1 -SteamSdkZip <path>` for the combined playtest setup. It builds and verifies both launchers, embeds only the selected SDK redistributable, and installs that DLL solely for the Steam option. Keep the combined executable out of public LAN packages. On a clean PC beta.12.1 defaults to direct Steam installation. After setup, **Open game** uses Steam's Play command for a direct installation or the installed helper for a separate copy. Both open FTL with the **CO-OP** title menu. Accept invites while the co-op title screen is running.

## Maintainer build path

Use the original [Steamworks SDK ZIP from Valve](https://partner.steamgames.com/downloads/list) under your own agreement. Keep it outside the repository. Windows x64 packaging requires the Visual Studio C++ tools for dumpbin as well as Roslyn. The archive and runtime hashes are pinned for SDK 1.65. A newer SDK requires review of the flat API, native struct layout, callback offsets, runtime pins and tests.

```powershell
.\scripts\package.ps1
.\scripts\package.ps1 -PrivateSteam -SteamSdkZip 'C:\path\to\steamworks_sdk_165.zip'
.\tests\editions.ps1
```

The first command produces the LAN ZIP under dist. The second produces a Steam-PRIVATE ZIP and SHA-256 file under dist/private-steam. Only the fixed win64 redistributable path is extracted. The build checks Valve's signature, the runtime SHA-256 and every imported Steam symbol. Neither package contains the SDK archive, headers, a publisher key or a game copy. The developer CLI and SteamLoop test require the matching DLL beside the executable.

The default Steam profile uses App ID 212680. Supply -SteamAppId only for a separately approved profile. The launcher checks ISteamUtils::GetAppID, ISteamUser::BLoggedOn, the account ID and [ISteamApps::BIsSubscribed](https://partner.steamgames.com/doc/api/ISteamApps#BIsSubscribed). For a companion ID, it also calls BIsSubscribedApp for FTL. Steam decides whether a license is active. No permanent-purchase restriction has been added for valid shared licenses. LAN networking has no Steam API requirement.

Checks run locally on each side at startup, when hosting or joining, at launch and on new P2P connections. A modified client could skip its own check. Independent remote license verification would require additional work such as [Steam session tickets](https://partner.steamgames.com/doc/features/auth) for the active App ID.

Before changing the default, test two independent accounts on two networks, both hosting directions, nonfriend rejection, the actual lobby launch, both games playing a full run, restoring, relinking, and closing. Test a clean PC with no pre-existing DLL. Verify the correct presence and App ID and repeat the native interface checks for any SDK update.
