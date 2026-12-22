# FTL CO-OP!!

**2 players · Advanced Edition supported · Steam friends or LAN · Windows x64**

Heya! Ever since I started playing FTL, I’ve wondered what it’d be like to play a co-op run with a friend. So I built (okay, vibeslopped) this mod for exactly two players. Balance is still a bit muddy, so I’d love to hear your ideas!

**[Download the Windows installer](https://github.com/je-lly1/ftl-coop/releases/download/v0.6.0-beta.10/FTL-Coop-Setup.exe)** · [SHA-256](https://github.com/je-lly1/ftl-coop/releases/download/v0.6.0-beta.10/FTL-Coop-Setup.exe.sha256) · [Release notes](https://github.com/je-lly1/ftl-coop/releases/tag/v0.6.0-beta.10)

## How does it play?

You each command your own ship, BUUUT you’re fighting the same enemy! You both see the same hull, shields, systems and crew. You can even teleport your crews aboard and fight side by side.

The enemy targets one of you at a time. It goes for the stronger ship first, then picks a target after each volley. It still favors the stronger ship, but it can only pick the same ship twice in a row. I love how that makes a fight feel like we’re really in it together. It’s also a pain to balance. :)

You vote on the next beacon and sector together. If you both get a surrender offer or a bribe, you’ll need to agree. Most story choices are yours to make at your own pace, that also means you have to wait for your slow friend..

## Important stuff!

- **Scrap is SHARED.** You both earn rewards, but you spend from the same pile. Who gets shields first? Can we still afford that weapon? Talk it out!
- **Pause is shared too.** If one of you pauses, you both pause.
- **Click ALLY** to send supplies, cargo or even a crewmate. If your friend has intruders and you’re at the same beacon, put your crew in the teleporter and click **SEND CREW**. Your crew can fight fires, repair systems and repel boarders.
- **Lost a ship? Stay in the run!** Meet at a store and close the shop window. The surviving player clicks **REVIVE ALLY** to bring you back with 7 hull and at least 2 crew. It costs 50 scrap in sector 1 and gets pricier from there.

## Co-op difficulty

The host picks this in the lobby. It’s separate from FTL’s own difficulty. My favorite combo so far is **Hard co-op + Normal FTL**!

| Co-op | Enemy hull | Flagship hull per phase | Other changes |
| --- | --- | --- | --- |
| Easy | +30% | +50% | Standard weapons and shields |
| Normal | +50% | +75% | Weapons charge 10% faster and shields recharge 15% faster |
| Hard | +75% | Double | Weapons charge 20% faster and shields recharge 30% faster. Boarding ships send one extra boarder. Enemies gain an extra shield layer from sector 5. |

Missiles and bombs always charge at their usual speed.

Tick **Veteran enemies** for a tougher opponent in about one in five shared fights. Look for **VETERAN** next to **TARGET**. A veteran gets an extra shield layer, two extra bars of engine power or an upgraded weapon. Beating one pays **25% more scrap**.

## How to play

1. You both need a Steam copy of FTL. Back up your saves, close FTL and run the same unsigned installer on both PCs. Choose the same edition, install to a separate folder and allow the verified downloads.
2. **Steam friends** — Both choose **Steam**. One clicks **Host on Steam** and the other picks their friend under **Join a game**.<br>
   **LAN** — Both choose **Home network**. The host clicks **Host a game**, then **Copy private invite**. Send the code privately so your friend can join.
3. Both click **Ready**. The host clicks **Launch**. Leave the launchers running in the tray.
4. Wait for `CO-OP: connected`. Match **FTL difficulty** and **Advanced Edition** in both hangars. The host starts first, then the guest. To resume a run, both hit **Continue** from the same checkpoint.

I’ve played a few campaigns and ironed out a bunch of bugs, but this is still an unofficial beta. I vibe-coded it, and my Lua skills are a work in progress, heh. If something breaks, press **F9** in both launchers, review the reports for personal info and [tell me what happened](https://github.com/je-lly1/ftl-coop/issues/new/choose).

<details>
<summary><strong>Build from source</strong></summary>

Use 64-bit Windows, PowerShell and Visual Studio Build Tools with Roslyn and the .NET Framework 4.8 targeting pack. Run this from the repository root for the LAN launcher. No Steam SDK or game installation is needed.

```powershell
.\build-launcher.ps1
```

Output goes to `dist\v0.6.0-beta.10\FTL Co-op.exe`.

For the combined installer, add the Visual C++ x64 build tools and supply your own Steamworks SDK 1.65 archive from Valve.

```powershell
.\build-installer.ps1 -SteamSdkZip 'C:\path\to\steamworks_sdk_165.zip'
```

Output goes to `dist\private-steam\setup-0.6.0-beta.10\FTL-Coop-Setup.exe`.

</details>

[Setup, gameplay and recovery guide](docs/GUIDE.md) · [Security](SECURITY.md) · [MIT license](LICENSE) · [Third-party notices](THIRD-PARTY-NOTICES.md)
