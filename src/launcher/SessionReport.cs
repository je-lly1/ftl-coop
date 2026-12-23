using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace FtlCoop
{
    // A matching older row in the backup list doesn't confirm the new save.
    sealed class CheckpointNotice
    {
        string last;
        public CheckpointNotice(string initial) { last = initial; }
        public bool Changed(string local, string peer)
        {
            if (string.IsNullOrEmpty(local) || local != peer || local == last) return false;
            last = local;
            return true;
        }
    }

    enum Compatibility { Waiting, Match, Edition, Release, Protocol, Script, Hyperspace, Archive, Invalid }

    static class SessionInfo
    {
        // HELLO also carries file manifests. Only display a strictly bounded version and edition.
        static readonly Regex Prefix = new Regex(@"^[0-9]{1,3}/([0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}-(?:alpha|beta)\.[0-9]{1,4}(?:\.[0-9]{1,4})?)/(coop(?:_fleet)?(?:_steam)?)/");
        public static string Label(string data)
        {
            var m = Prefix.Match(data ?? "");
            return m.Success ? m.Groups[1].Value + (m.Groups[2].Value.EndsWith("_steam", StringComparison.Ordinal) ? " Steam" : " LAN") : "unknown";
        }
        static readonly Regex FileField = new Regex(@"^(ftl\.dat|Hyperspace\.dll)\|[0-9A-F]{2}(?:-[0-9A-F]{2}){31}\z");
        // Short local file fingerprints for comparing two F9 exports. Never
        // include free-form peer text, paths or the contents of any file.
        public static string Fingerprints(string data)
        {
            var header = Prefix.Match(data ?? "");
            if (!header.Success) return "unavailable";
            var fields = data.Substring(header.Length).Split('/');
            if (fields.Length != 2 || !fields.All(s => FileField.IsMatch(s))) return "unavailable";
            return string.Join(" / ", fields.Select(s => s.Split('|')).Select(p =>
                p[0] + " " + p[1].Replace("-", "").Substring(0, 12)));
        }

        public static Compatibility Compare(string local, string peer, int build, int otherBuild)
        {
            var a = Prefix.Match(local ?? "");
            var b = Prefix.Match(peer ?? "");
            if (!a.Success || !b.Success) return Compatibility.Invalid;
            if (a.Groups[2].Value != b.Groups[2].Value) return Compatibility.Edition;
            if (a.Groups[1].Value != b.Groups[1].Value) return Compatibility.Release;
            if (a.Value != b.Value) return Compatibility.Protocol;
            if (build != otherBuild) return Compatibility.Script;
            var x = local.Substring(a.Length).Split('/');
            var y = peer.Substring(b.Length).Split('/');
            if (x.Length != 2 || y.Length != 2 || !x.All(f => FileField.IsMatch(f)) || !y.All(f => FileField.IsMatch(f)))
                return Compatibility.Invalid;
            Array.Sort(x, StringComparer.Ordinal);
            Array.Sort(y, StringComparer.Ordinal);
            if (x[0][0] != 'H' || x[1][0] != 'f' || y[0][0] != 'H' || y[1][0] != 'f') return Compatibility.Invalid;
            if (x[0] != y[0]) return Compatibility.Hyperspace;
            return x[1] == y[1] ? Compatibility.Match : Compatibility.Archive;
        }

        public static bool Compatible(Compatibility result, string digest, string other)
        {
            return result == Compatibility.Match || (result == Compatibility.Archive &&
                digest != null && digest.Length == 64 && digest == other);
        }

        public static string ActionFor(Compatibility result, string local, string peer, string digest, string other)
        {
            switch (result)
            {
                case Compatibility.Protocol:
                case Compatibility.Script: return "Co-op code differs. Install the same official build on both PCs.";
                case Compatibility.Hyperspace: return "Hyperspace.dll differs. Run Repair on both PCs using the same installer.";
                case Compatibility.Archive:
                    if (digest == null) return "Checking the files inside ftl.dat on this PC...";
                    if (digest == "-") return "Cannot read this PC's ftl.dat. Run Repair and save an F9 report.";
                    if (other == "-") return "Your ally could not read ftl.dat. Ask them to run Repair.";
                    if (other == null) return "Archives differ. Both PCs need the content check. Save F9 reports on both.";
                    return "FTL data differs. Verify unmodded FTL in Steam, then Repair both co-op copies.";
                case Compatibility.Invalid: return "Could not verify the game files. Save F9 reports on both PCs.";
                case Compatibility.Edition: return "Choose the same edition in Setup on both PCs. Changing network mode alone won't switch editions.";
                default: return Guidance(local, peer);
            }
        }

        public static string Guidance(string local, string peer)
        {
            var a = Prefix.Match(local ?? "");
            var b = Prefix.Match(peer ?? "");
            if (!a.Success || !b.Success) return "Install the same version and edition on both PCs.";
            if (a.Groups[2].Value.Contains("_fleet") != b.Groups[2].Value.Contains("_fleet")) return "Fleet Combat needs the same prototype on both PCs. Keep the public beta separate.";
            if (a.Groups[2].Value != b.Groups[2].Value) return "Choose the same edition on both PCs. Steam and LAN installs use separate saves.";
            var mine = a.Groups[1].Value;
            var theirs = b.Groups[1].Value;
            if (mine == theirs) return "Game files differ. Repair both copies with the same installer and matching FTL files.";
            var x = Dependency.Release(mine);
            var y = Dependency.Release(theirs);
            if (!x.HasValue || !y.HasValue) return "Use the same installer on both PCs.";
            return (x.Value.CompareTo(y.Value) < 0 ? "Your PC" : "Your ally's PC") + " has the older build. Close both launchers and use the same installer.";
        }
        public static string Advice(int warning)
        {
            switch (warning)
            {
                case 1: return "Different beacons. Compare maps and meet at the same beacon.";
                case 2: return "Scrap differs. Pause and check your last shared save.";
                case 3: return "Enemy hull differs. Pause and compare ships. Save both F9 reports if it persists.";
                case 4: return "Match FTL difficulty and Advanced Edition in both hangars.";
                case 5: return "Saves differ. Close both games and restore a shared save together.";
                case 6: return "Combat is out of sync. Save both F9 reports and restore a shared save.";
                case 7: return "Different runs. Start together or restore a shared save.";
                default: return "";
            }
        }
    }

    enum SessionEnd { PreLaunch, Running, Closed, EarlyExit, GameError, LinkTimeout, StartFailed, PartnerFailed, LocalWindowClosed, Stopped }

    // Only launcher-controlled labels, random session IDs and numeric observations leave this class.
    // Never copy game logs, exception text, invite codes, account IDs or the contents of a save.
    sealed class SessionReport
    {
        internal enum Profile { Unchecked, Present, Missing, Empty, Unfinished, Unavailable }
        internal Profile Primary, Secondary;

        // Only inspect closed games. A normal Hyperspace save briefly stages a .new
        // file and can log a vanilla FTL warning even when the rename succeeds.
        internal static Profile CheckProfile(string folder, string prefix)
        {
            if (string.IsNullOrWhiteSpace(folder)) return Profile.Unavailable;
            try
            {
                string path = Path.Combine(folder, "hs_" + prefix + "_prof");
                try
                {
                    File.GetAttributes(path + ".new.sav");
                    return Profile.Unfinished;
                }
                catch (FileNotFoundException) { }
                var profile = new FileInfo(path + ".sav");
                if ((File.GetAttributes(profile.FullName) & (FileAttributes.Directory | FileAttributes.ReparsePoint)) != 0)
                    return Profile.Unavailable;
                return profile.Length > 0 ? Profile.Present : Profile.Empty;
            }
            catch (FileNotFoundException) { return Profile.Missing; }
            catch (DirectoryNotFoundException) { return Profile.Missing; }
            catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException || ex is System.Security.SecurityException)
            { return Profile.Unavailable; }
        }

        internal bool ProfileWarning
        {
            get { return (Primary != Profile.Unchecked && Primary != Profile.Present) ||
                         (Secondary != Profile.Unchecked && Secondary != Profile.Present); }
        }

        const int Limit = 600;
        readonly Queue<string> rows = new Queue<string>();
        readonly Guid session;
        readonly int build;
        SessionEnd reason = SessionEnd.Running;
        int? code;
        int warnings, maxPing, maxDrops;

        public SessionReport(Guid id, int buildNumber) { session = id; build = buildNumber; }
        public void Finish(SessionEnd end, int? exitCode) { reason = end; code = exitCode; }
        public void Sample(int elapsed, bool local, bool steam, bool host, Bridge b, bool backupWarning, bool pending)
        {
            if (b.Warning > 0 && b.Warning <= 7) warnings |= 1 << b.Warning;
            maxPing = Math.Max(maxPing, b.Ping);
            maxDrops = Math.Max(maxDrops, b.Drops);
            while (rows.Count >= Limit) rows.Dequeue();
            rows.Enqueue(string.Join(",", elapsed, local ? "local" : steam ? "Steam" : "LAN", host ? "host" : "guest",
                b.Connections, b.Drops, b.Ping, b.Jitter, b.SentBytes, b.InRun ? 1 : 0, b.Warning,
                b.Paired ? 1 : 0, b.Sector, b.Beacon, b.Jump, b.Vote, b.Balance, b.Hull, b.Paused,
                b.NativeLevel, b.Advanced, backupWarning ? 1 : 0, pending ? 1 : 0));
        }

        public string[] Lines()
        {
            return new[] {
                "FTL Co-op " + Dependency.Version + " / build " + build + " / protocol " + LobbyLink.Protocol,
                "Hyperspace 1.23.2 / runtime FTL 1.6.9 / Windows " + Environment.OSVersion.Version,
                "Session " + session.ToString("N"),
                "Outcome " + reason + " / exit code " + (code.HasValue ? code.Value.ToString() : "unknown") +
                    " / profile " + Primary + " / second profile " + Secondary,
                "Peak ping (ms) " + maxPing + " / most drops on a link " + maxDrops,
                "Warnings observed " + (warnings == 0 ? "none" : string.Join(",", Enumerable.Range(1,7).Where(i => (warnings & (1 << i)) != 0))),
                "Warning 0 none, 1 beacon, 2 balance, 3 enemy hull, 4 settings, 5 checkpoint, 6 enemy conflict, 7 different runs",
                "FTL difficulty 1 easy, 2 normal, 3 hard. Advanced Edition 1 off, 2 on. Zero means unknown.",
                "seconds,transport,role,connections,drops,pingMs,jitterMs,sentBytes,inRun,warning,paired,sector,beaconIndex,jump,vote,scrap,enemyHull,paused,difficulty,advanced,backupWarning,restorePending"
            }.Concat(rows).ToArray();
        }

        public static string Folder { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "FTL Co-op", "Diagnostics"); } }

        public bool Archive(string folder)
        {
            try
            {
                var dir = Directory.CreateDirectory(folder);
                if ((dir.Attributes & FileAttributes.ReparsePoint) != 0) return false;
                string path = Path.Combine(folder, "failure-" + Guid.NewGuid().ToString("N") + ".txt");
                using (var file = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                using (var writer = new StreamWriter(file, Encoding.UTF8))
                    foreach (var line in Lines()) writer.WriteLine(line);
                foreach (var old in dir.GetFiles("failure-*.txt")
                    .Where(f => Regex.IsMatch(f.Name, @"^failure-[a-f0-9]{32}\.txt$") && (f.Attributes & FileAttributes.ReparsePoint) == 0)
                    .OrderByDescending(f => f.LastWriteTimeUtc).ThenByDescending(f => f.FullName == path).Skip(5))
                    old.Delete();
                return true;
            }
            catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException || ex is System.Security.SecurityException)
            { return false; } // a diagnostic must never prevent recovery
        }
    }
}
