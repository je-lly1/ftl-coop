using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

namespace FtlCoop
{
    sealed partial class Launcher
    {
        // Pre-game only. Never read actions from a network frame. The Lua
        // title screen supplies a serial, action and selected row token in
        // its own outgoing frame. Steam IDs and LAN keys stay in this process.
        const int MenuAt = 2077, MenuMagic = 0x434f4f50;
        Process menuGame;
        GameMailbox menuBox;
        ListBox menuList;
        HostEntry menuEntry;
        int menuSerial, menuToken, joinGeneration, probes;
        string menuNotice = "";
        bool joining, directStart, steamPlay;

        readonly System.Collections.Generic.List<Steam.Friend> targets = new System.Collections.Generic.List<Steam.Friend>();
        Steam.Friend joiningFriend;
        int acceptedSerial;
        int targetIndex;
        DateTime nextScan, nextSend;

        Steam.Friend Target { get { return targets.Count==0 ? null : targets[targetIndex]; } }

        void UpdateInvites(bool title)
        {
            // Steam only posts this callback after the guest has chosen to join.
            // Consume once even when busy, so a stale invitation cannot take over later.
            var from = Steam.TakeInvite();
            bool available = title && steamMode && Steam.Running && link==null && !joining && !Restoring && !working && !inGame;
            if (!joining) joiningFriend = null;
            if (available && !hosting && from != null)
            {
                menuNotice = "";
                menuToken++;
                acceptedSerial = acceptedSerial % 1000000 + 1;
                joiningFriend = from;
                JoinSteam(from.Id,Clean(from.Name));
            }
            if (!available || !hosting)
            {
                if (targets.Count>0) { targets.Clear(); targetIndex=0; menuToken++; }
                nextScan=DateTime.MinValue;
                return;
            }
            if (DateTime.UtcNow<nextScan) return;
            nextScan=DateTime.UtcNow.AddSeconds(2);
            var previous=Target;
            targets.Clear();
            targets.AddRange(Steam.FriendsInFtl());
            targetIndex=previous==null ? 0 : Math.Max(0,targets.FindIndex(f=>f.Id==previous.Id));
            if (Target?.Id != previous?.Id || Target?.Name != previous?.Name) menuToken++;
        }

        void InviteAction(int action, int token)
        {
            if (!steamMode || link!=null || joining || Restoring || !Steam.Running) return;
            if (token!=menuToken) { menuNotice="List changed. Check the name and try again."; return; }
            if (!hosting || Target==null) return;
            if (action==17 || action==18)
            {
                targetIndex=(targetIndex+targets.Count+(action==17 ? -1 : 1))%targets.Count;
                menuToken++;
            }
            else if (action==19)
            {
                if (DateTime.UtcNow<nextSend) { menuNotice="Wait a few seconds before inviting again."; return; }
                var to=Target;
                if (!Steam.InviteFriend(to.Id)) { menuNotice="Could not invite. Check Steam and FTL."; return; }
                nextSend=DateTime.UtcNow.AddSeconds(10);
                menuNotice="Steam invite sent to "+Clean(to.Name)+".";
            }
        }

        void StartMenu()
        {
            string exe = Path.Combine(GameDir, GameBinary);
            if (Restoring || inGame || link != null || hosting || Running(exe) != null) { FromTray(); return; }
            var start = new ProcessStartInfo(exe) { WorkingDirectory = GameDir, UseShellExecute = false };
            // Let a Steam Library launch inherit FTL's own overlay context.
            // Never pass through a different game's environment.
            if (!steamPlay || Environment.GetEnvironmentVariable("SteamAppId") != Steam.FtlAppId.ToString() ||
                (Environment.GetEnvironmentVariable("SteamGameId") ?? Steam.FtlAppId.ToString()) != Steam.FtlAppId.ToString())
                Steam.WithoutSteamId(start);
            try
            {
                menuGame = Process.Start(start);
                directStart = true;
                toldTray = true;
                Hide();
            }
            catch (Exception ex) when (ex is System.ComponentModel.Win32Exception || ex is InvalidOperationException || ex is IOException)
            { Problem("Could not start FTL. " + ex.Message); }
        }

        void EndMenu()
        {
            if (menuBox != null)
            {
                try { menuBox.WriteMenu(new byte[128]); } catch (IOException) { }
                menuBox.Dispose();
                menuBox = null;
            }
            if (menuGame != null) { menuGame.Dispose(); menuGame = null; }
        }

        HostEntry SelectedHost()
        {
            return hosting || link != null || menuList == null || menuList.IsDisposed ? null : menuList.SelectedItem as HostEntry;
        }

        static void MenuText(byte[] data, int offset, int length, string text)
        {
            var bytes = Encoding.ASCII.GetBytes(text ?? "");
            for (int i = 0; i < Math.Min(length, bytes.Length); i++)
                data[offset+i] = bytes[i] >= 32 && bytes[i] < 127 ? bytes[i] : (byte)' ';
        }

        void TickMenu()
        {
            if (menuGame.HasExited)
            {
                joinGeneration++;
                EndMenu();
                if (!backups.Pending) backups.Check(true);
                Quit();
                return;
            }
            try
            {
                if (menuBox == null)
                {
                    if (++probes > 90) { EndMenu(); FromTray(); Problem("FTL menu unavailable. Check the installed co-op scripts."); return; }
                    menuBox = GameMailbox.TryOpen(GameDir, GameBinary);
                    if (menuBox == null) return;
                    if (menuBox.Pid != menuGame.Id) { EndMenu(); FromTray(); return; }
                }
                var frame = menuBox.ReadFrame();
                if (frame == null || Visible) return;
                int marker = BitConverter.ToInt32(frame, MenuAt*4);
                bool title = BitConverter.ToInt32(frame, 0)==0 && (marker==0x434f00 || marker==0x434f01);
                int beforeInvite = acceptedSerial;
                UpdateInvites(title);
                if (!title)
                {
                    if (meReady && link != null) { meReady = false; link.Send("READY", 0); }
                    return;
                }
                int serial = BitConverter.ToInt32(frame, (MenuAt+1)*4);
                if (marker==0x434f01 && serial > 0 && serial != menuSerial)
                {
                    menuSerial = serial;
                    if (beforeInvite == acceptedSerial)
                    {
                        menuNotice = "";
                        MenuAction(BitConverter.ToInt32(frame,(MenuAt+2)*4), BitConverter.ToInt32(frame,(MenuAt+3)*4));
                    }
                    if (menuBox == null) return; // game bridge now owns the mailbox
                }
                var row = SelectedHost();
                var recipient = hosting && link==null && steamMode ? Target : null;
                var invite = joining ? joiningFriend : null;
                if (row != menuEntry) { menuEntry = row; menuToken++; }
                int flags = (steamMode ? 1 : 0) | (Steam.Enabled ? 2 : 0) | (hosting ? 4 : 0)
                    | (link != null ? 8 : 0) | (meReady ? 16 : 0) | (allyReady ? 32 : 0)
                    | (SameBuild && !Restoring ? 64 : 0) | (joining ? 128 : 0) | (acceptedSerial << 10)
                    | (recipient!=null && DateTime.UtcNow<nextSend ? 512 : 0);
                var data = new byte[128];
                int[] header = { MenuMagic, flags, hosting || link==null ? SelectedRules : hostRules,
                    ping, menuToken, menuSerial, invite!=null ? 1 : recipient!=null ? targets.Count : row==null ? 0 : menuList.Items.Count,
                    invite!=null ? 1 : recipient!=null ? targetIndex+1 : row==null ? 0 : menuList.SelectedIndex+1 };
                Buffer.BlockCopy(header,0,data,0,32);
                var friend = recipient ?? invite;
                MenuText(data,32,40,friend!=null ? Clean(friend.Name)+" #"+(friend.Id%10000).ToString("D4") :
                    row != null ? row.Label : allyName);
                string message = Restoring ? "Restore pending. Open the tray to recover." :
                    allyHello && !SameBuild ? MenuCompatibility() :
                    steamMode && !Steam.Running ? "Steam offline. Retry Steam or select LAN." : menuNotice;
                MenuText(data,72,50,message);
                menuBox.WriteMenu(data);
            }
            catch (IOException) { EndMenu(); FromTray(); }
            catch (ExternalException) { menuNotice = "Clipboard busy. Try again."; }
        }

        string MenuCompatibility()
        {
            switch (comparison)
            {
                case Compatibility.Archive:
                    if (contentDigest == "-") return "Cannot read local ftl.dat. Check installation.";
                    if (allyDigest == "-") return "Ally cannot read ftl.dat. Check installation.";
                    if (contentDigest == null || allyDigest == null) return "Checking files inside ftl.dat...";
                    return "FTL data differs. Verify both game installs.";
                case Compatibility.Release: return "Versions: " + Dependency.Version + " / " + SessionInfo.Label(allyCompatible).Split(' ')[0];
                case Compatibility.Edition: return "Editions differ. Match Steam or LAN in Setup.";
                case Compatibility.Script: return "Co-op scripts differ. Update both installs.";
                case Compatibility.Protocol: return "Protocols differ. Update both installs.";
                case Compatibility.Hyperspace: return "Hyperspace differs. Check both installs.";
                default: return "Cannot verify game files. Open tray for F9.";
            }
        }

        void MenuAction(int action, int token)
        {
            if (inGame || working) return;
            if (action>=17) { InviteAction(action,token); return; }
            if (action == 10)
            {
                joinGeneration++;
                joining = false;
                LeaveLobby();
                ResetAlly();
                return;
            }
            if (joining) return;
            if (action == 8 && link != null && SameBuild && !Restoring && (hosting || hostRules != 0))
            {
                meReady = !meReady;
                link.Send("READY", meReady ? 1 : 0);
                return;
            }
            if (action == 9 && hosting && allyHello) { Launch(); return; }
            if (action == 11 && hosting && !steamMode && invite != null)
            {
                Clipboard.SetText(Pairing.Code(invite));
                menuNotice = "Code copied. Share privately with your ally.";
                return;
            }
            if (link != null && !hosting) return;
            if (((action >= 12 && action <= 14) || action == 16) && !meReady && !allyReady)
            {
                ChooseDifficulty(action <= 14 ? action-11 : level, action==16 ? !veterans : veterans);
                return;
            }
            if (hosting) return;
            if (action == 1 && Steam.Enabled) ChooseNetwork(true);
            else if (action == 2) ChooseNetwork(false);
            else if (action == 3) OpenLobby();
            else if (action == 4) ShowHome();
            else if ((action==5 || action==6) && menuList.Items.Count > 0)
                menuList.SelectedIndex = (menuList.SelectedIndex + (action==5 ? -1 : 1) + menuList.Items.Count) % menuList.Items.Count;
            else if (action == 7)
            {
                var row = SelectedHost();
                if (row==null || row!=menuEntry || token!=menuToken) { menuNotice="List changed. Select the host again."; return; }
                if (steamMode) JoinSteam(row.SteamId, row.Label);
                else
                {
                    string code = Clipboard.GetText().Trim();
                    var key = code.Length==22 ? Pairing.Parse(code) : null;
                    if (key==null) { menuNotice="Copy the host's private code before joining."; return; }
                    invite = key;
                    Join(row.Label, () => LobbyLink.Connect(row.Address,key),row.Address.ToString(),0,
                        "Join failed. Check the LAN code and host.");
                }
            }
        }
    }
}
