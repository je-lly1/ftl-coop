# FTL CO-OP!!

[![Latest release including prereleases](https://img.shields.io/github/v/release/je-lly1/ftl-coop?include_prereleases&sort=date&label=latest%20release&color=4685c4)](https://github.com/je-lly1/ftl-coop/releases)
[![Installer downloads across all releases](https://img.shields.io/github/downloads/je-lly1/ftl-coop/FTL-Coop-Setup.exe?displayAssetName=false&label=installer%20downloads&color=25816f)](https://github.com/je-lly1/ftl-coop/releases)

**2 players · Advanced Edition supported · Steam friends or LAN · Windows x64**

Heya! Ever since I started playing FTL, I’ve wondered what it’d be like to play a co-op run with a friend. So I built (okay, vibeslopped) this mod for exactly two players. Balance is still a bit muddy, so I’d love to hear your ideas!

**[Download the Windows installer](https://github.com/je-lly1/ftl-coop/releases/download/v0.6.0-beta.12.1/FTL-Coop-Setup.exe)** · [Release notes](https://github.com/je-lly1/ftl-coop/releases/tag/v0.6.0-beta.12.1)

> [!WARNING]
> The installer and launchers are unsigned. SmartScreen may show “Windows protected your PC.”

| Taking down a pirate | Defending your ally | Voting on a beacon |
| :---: | :---: | :---: |
| [![A pirate fighter explodes with both player ships on screen](docs/screenshots/pirate-destroyed.png)](docs/screenshots/pirate-destroyed.png) | [![Two selected crew members fight intruders aboard your ally’s ship](docs/screenshots/defend-ally.png)](docs/screenshots/defend-ally.png) | [![The beacon map shows your vote while you wait for your friend to pick a destination](docs/screenshots/beacon-vote.png)](docs/screenshots/beacon-vote.png) |

*From earlier beta playtests. Click a screenshot to enlarge it.*

## How does it play?

You each command your own ship, BUUUT you’re fighting the same enemy! You both see the same hull, shields, systems and crew. You can even teleport your crews aboard and fight side by side.

The enemy targets one of you at a time. It goes for the stronger ship first, then picks a target after each volley. It still favors the stronger ship, but it can only pick the same ship twice in a row. I love how that makes a fight feel like we’re really in it together. It’s also a pain to balance. :)

You vote on the next beacon and sector together. If you both get a surrender offer or a bribe, you’ll need to agree. Most story choices are yours to make at your own pace, that also means you have to wait for your slow friend..

## Important stuff!

- **Scrap is SHARED.** You both earn rewards, but you spend from the same pile. Who gets shields first? Can we still afford that weapon? Talk it out!
- **Pause is shared too.** If one of you pauses, you both pause.
- **Click ALLY** to send supplies, cargo or even a crewmate. If your friend has intruders and you’re at the same beacon, put your crew in the teleporter and click **SEND CREW**. Your crew can fight fires, repair systems and repel boarders.
- **Lost a ship? Stay in the run!** Meet at a store. The surviving player clicks **REVIVE ALLY** to bring you back for a hefty price tag.. but you can't put a price on your beloved friend :) can you?

## Co-op difficulty

The host picks this in the lobby. It’s separate from FTL’s own difficulty. My personal favorite so far is Hard co-op + Normal FTL, it feels hard enough to make sure teamwork is necessary and not so easy that scrap is super easy to get.

| Co-op | Enemy hull | Flagship hull per phase | Other changes |
| --- | --- | --- | --- |
| Easy | +30% | +50% | Standard weapons and shields |
| Normal | +50% | +75% | Weapons charge 10% faster and shields recharge 15% faster |
| Hard | +75% | Double | Weapons charge 20% faster and shields recharge 30% faster. Boarding ships send one extra boarder. Enemies gain an extra shield layer from sector 5. |

Missiles and bombs always charge at their usual speed.

**Veterans** are automatic on Normal and Hard co-op difficulty. Easy has none. Each eligible shared fight has a 20% chance of a Veteran. The fight after a Veteran is always ordinary. Look for **VETERAN** next to **TARGET**. A veteran gets an extra shield layer, two extra bars of engine power or an upgraded weapon. Beating one pays **25% more scrap**.

## How to play beta.12.1

1. Both players need FTL on Steam. Close FTL and its co-op helper, run the same installer and choose the same edition. **Update** keeps an existing installation. New installs default to Steam’s FTL folder. Uncheck direct installation to keep a separate copy. To move an older copy, follow the [Steam migration guide](docs/GUIDE.md#moving-a-separate-copy-into-steam-in-beta12).
2. Click **Open game**, then **CO-OP** on FTL’s main menu. For **Steam**, host and invite your friend while they’re on the co-op title screen. For **LAN**, host and send the private code to your friend so they can select you and join.
3. The host picks the co-op difficulty. Both click **Ready**, then the host clicks **Link Games**. If you have matching saves, the host can choose **Continue**.
4. For a new run, match **FTL difficulty** and **Advanced Edition** in both hangars. The host presses **Start** first.

<details>
<summary><strong>See the in-game lobby</strong></summary>

[![Both players ready in the FTL Co-op lobby with Hard and Veterans enabled](docs/screenshots/coop-lobby.png)](docs/screenshots/coop-lobby.png)

*Local playtest with a simulated Steam invitation.*

</details>

I’ve played a few campaigns and ironed out a bunch of bugs, but this is still.. well I vibe-coded it so make of that what you will.. my Lua skills are a work in progress, could not mess with hyperspace even if I tried!! heh. If something breaks let me know
<details>
<summary><strong>Build from source</strong></summary>

Use 64-bit Windows, PowerShell and Visual Studio Build Tools with Roslyn and the .NET Framework 4.8 targeting pack. Run this from the repository root for the LAN launcher. No Steam SDK or game installation is needed.

```powershell
.\scripts\build-launcher.ps1
```

Output goes to `dist\v0.6.0-beta.12.1\FTL Co-op.exe`.

For the combined installer, add the Visual C++ x64 build tools and supply your own Steamworks SDK 1.65 archive from Valve.

```powershell
.\scripts\build-installer.ps1 -SteamSdkZip 'C:\path\to\steamworks_sdk_165.zip'
```

Output goes to `dist\private-steam\setup-0.6.0-beta.12.1\FTL-Coop-Setup.exe`.

</details>

[Setup, gameplay and recovery guide](docs/GUIDE.md) · [Security](SECURITY.md) · [MIT license](LICENSE) · [Third-party notices](THIRD-PARTY-NOTICES.md)
