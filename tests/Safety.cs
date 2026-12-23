using System;
using System.Net;
using System.Net.Sockets;
using System.IO;
using System.Threading.Tasks;

namespace FtlCoop
{
    class Safety
    {
        static void Check(bool ok) { if (!ok) throw new Exception("Safety check failed"); }
        static void Reject(Action a) { try { a(); } catch (IOException) { return; } throw new Exception("Expected refusal"); }

        static void Pair(bool match, string channel)
        {
            var key = Pairing.RandomBytes();
            var listener = new TcpListener(IPAddress.Loopback, 0);
            listener.Start();
            try
            {
                var server = Task.Run(() => {
                    using (var c = listener.AcceptTcpClient())
                    {
                        try { Pairing.Authenticate(c.GetStream(), key, true, "game"); return true; }
                        catch (IOException) { return false; }
                    }
                });
                using (var c = new TcpClient())
                {
                    c.Connect((IPEndPoint)listener.LocalEndpoint);
                    bool ok = false;
                    try { Pairing.Authenticate(c.GetStream(), match ? Pairing.Parse(Pairing.Code(key)) : Pairing.RandomBytes(), false, channel); ok = true; }
                    catch (IOException) { }
                    Check(ok == (match && channel == "game") && server.Result == ok);
                }
            }
            finally { listener.Stop(); }
        }

        static void Lobby()
        {
            var invite = Pairing.RandomBytes();
            var accepted = new TaskCompletionSource<Peer>();
            var door = new LobbyDoor(true, invite, c => accepted.TrySetResult(c));
            try
            {
                Reject(() => LobbyLink.Connect(IPAddress.Loopback, Pairing.RandomBytes()));
                using (var guest = LobbyLink.Connect(IPAddress.Loopback, invite))
                {
                    Check(accepted.Task.Wait(4000));
                    var got = new TaskCompletionSource<Message>();
                    var ended = new TaskCompletionSource<bool>();
                    var host = new LobbyLink(accepted.Task.Result, m => got.TrySetResult(m), () => ended.TrySetResult(true));
                    var client = new LobbyLink(guest, m => {}, () => {});
                    try
                    {
                        client.Send("HELLO", LobbyLink.Protocol, 44, "test", 0, "Local Guest");
                        Check(got.Task.Wait(4000) && got.Task.Result.Rest(4) == "Local Guest");
                        client.Send("CHECKPOINTS", "invalid", "-");
                        Check(ended.Task.Wait(4000));
                    }
                    finally { host.Close(); client.Close(); }
                }
            }
            finally { door.Close(); }
        }

        static void CompatibilityChecks(string root)
        {
            var empty = Path.Combine(root, "empty.pkg");
            File.WriteAllBytes(empty, new byte[]{80,75,71,10,0,16,0,20,0,0,0,0,0,0,0,0});
            var package = new PkgArchive(empty);
            package.Write("data/events.xml", new byte[]{1});
            package.Write("data/coop.lua", new byte[]{65,10});
            var game = Path.Combine(root,"first.pkg");
            package.Save(game);
            var first = new PkgArchive(game).ContentDigest();
            package.Write("data/coop.lua", new byte[]{65,13,10});
            package.Save(game);
            var second = new PkgArchive(game).ContentDigest();
            Check(first == second);
            package.Write("data/events.xml", new byte[]{2});
            package.Save(game);
            var changed = new PkgArchive(game).ContentDigest();
            Check(first != changed);
            string header = "8/0.6.0-beta.10/coop_steam/";
            var ftl = "ftl.dat|" + BitConverter.ToString(new byte[32]);
            var dll = "Hyperspace.dll|" + BitConverter.ToString(new byte[32]);
            var local = header + ftl + "/" + dll;
            Compatibility Compare(string peer, int build = 42) { return SessionInfo.Compare(local, peer, 42, build); }
            Check(SessionInfo.Fingerprints(local) == "ftl.dat 000000000000 / Hyperspace.dll 000000000000");
            Check(SessionInfo.Fingerprints(header+"sensitive") == "unavailable");
            Check(Compare(local) == Compatibility.Match && Compare(header+dll+"/"+ftl) == Compatibility.Match);
            var archive = Compare(header + ftl.Replace('0','A') + "/" + dll);
            Check(archive == Compatibility.Archive && SessionInfo.Compatible(archive,first,second));
            Check(!SessionInfo.Compatible(archive, first,changed) && !SessionInfo.Compatible(archive,null,null));
            Check(!SessionInfo.Compatible(archive,"-","-"));
            Check(Compare(header+ftl+"/"+dll.Replace('0','B')) == Compatibility.Hyperspace);
            Check(Compare(local.Replace("beta.10","beta.9")) == Compatibility.Release);
            Check(Compare(local.Replace("_steam","")) == Compatibility.Edition);
            Check(Compare(local.Replace("8/","9/")) == Compatibility.Protocol);
            Check(Compare(local,43) == Compatibility.Script);
            Check(Compare(header+dll+"/"+dll) == Compatibility.Invalid && Compare("wrong") == Compatibility.Invalid);
            foreach (Compatibility result in Enum.GetValues(typeof(Compatibility)))
                if (result != Compatibility.Match && result != Compatibility.Archive)
                    Check(!SessionInfo.Compatible(result,first,first));
            Console.WriteLine("Lobby version, edition, script, DLL, archive contents and rejection checks passed.");
        }

        public static void Main(string[] args)
        {
            Lobby();
            Check(Dependency.ForChecksum(4003766415u).Name == "Steam-1.6.22.bps");
            Check(Dependency.ForChecksum(2078176800u).Name == "Steam-1.6.12.bps");
            Check(Dependency.ForChecksum(3555049312u).Name == "Steam-1.6.13.bps");
            Check(Dependency.ForChecksum(295300843u).Name == "Steam-1.6.14.bps");
            Pair(true,"game"); Pair(false,"game"); Pair(true,"lobby");
            Check(Pairing.Parse("oops") == null);
            string root = Path.Combine(Path.GetTempPath(), "ftl-test-" + Guid.NewGuid().ToString("N"));
            string src = Path.Combine(root, "steam"), target = Path.Combine(root, "game");
            Directory.CreateDirectory(src);
            CompatibilityChecks(root);
            Reject(() => InstallGuard.Separate(src, root));
            Reject(() => InstallGuard.Separate(src, Path.Combine(src, "nested")));
            Reject(() => InstallGuard.Separate(src, Path.Combine(root, "game", "..", "steam")));
            InstallGuard.Separate(src, target);
            Directory.CreateDirectory(target);
            File.WriteAllText(Path.Combine(target, "personal.txt"), "keep");
            Reject(() => InstallGuard.Validate(target, "coop"));
            Reject(() => InstallGuard.Remove(target, "coop"));
            Reject(() => InstallGuard.Destination(src,target,"ftl.exe"));
            string stage = Path.Combine(root,"stage"), final = Path.Combine(root,"copy");
            Directory.CreateDirectory(stage);
            foreach (var name in new[]{"FTLGame.exe","Hyperspace.dll","ftl.dat","save-name.txt","coop-version.txt"})
                File.WriteAllText(Path.Combine(stage,name), name == "coop-version.txt" ? "123" : "coop");
            InstallGuard.Publish(stage,final,"coop");
            ValidateCopy(final);
            Check(InstallGuard.Matches(final, "coop"));
            Directory.CreateDirectory(Path.Combine(final,"notes"));
            File.WriteAllText(Path.Combine(final,"ftl.dat"),"changed");
            Check(!InstallGuard.Matches(final, "coop"));
            InstallGuard.Remove(final,"coop");
            Check(File.Exists(Path.Combine(target,"personal.txt")) && Directory.Exists(Path.Combine(final,"notes")) &&
                !File.Exists(Path.Combine(final,"FTLGame.exe")) && File.ReadAllText(Path.Combine(final,"ftl.dat")) == "changed");
            var id = Guid.NewGuid();
            var notice = new CheckpointNotice("original");
            Check(!notice.Changed("original","original") && !notice.Changed(null,null));
            Check(!notice.Changed("new","original") && notice.Changed("new","new") && !notice.Changed("new","new"));
            Check(!notice.Changed("new","next") && notice.Changed("next","next"));
            string v9 = "8/0.6.0-beta.9/coop_steam/PrivateName", v10 = "8/0.6.0-beta.10/coop_steam/files";
            string prototype = "10/0.7.0-alpha.4/coop_fleet_steam/files";
            Check(Rules.Encode(1) == 257 && Rules.Encode(2) == 258 && Rules.Encode(3) == 259);
            string v12 = v10.Replace("beta.10", "beta.12"), patch = v10.Replace("beta.10", "beta.12.1");
            Check(SessionInfo.Label(patch) == "0.6.0-beta.12.1 Steam");
            Check(SessionInfo.Compare(v12, patch, 1, 1) == Compatibility.Release);
            Check(SessionInfo.Guidance(v12,patch).StartsWith("Your PC") && SessionInfo.Guidance(patch,v12).StartsWith("Your ally"));
            Check(SessionInfo.Guidance(patch,v10.Replace("beta.10","beta.13")).StartsWith("Your PC"));
            Check(SessionInfo.Label(patch.Replace(".12.1/",".12.1.2/")) == "unknown");
            Check(SessionInfo.Label(prototype) == "0.7.0-alpha.4 Steam");
            Check(SessionInfo.Guidance(prototype, v10).Contains("Fleet Combat"));
            Check(SessionInfo.Label(v9) == "0.6.0-beta.9 Steam" && SessionInfo.Label("8/PrivateName/coop/") == "unknown");
            Check(SessionInfo.Guidance(v9,v10).StartsWith("Your PC") && SessionInfo.Guidance(v10,v9).StartsWith("Your ally"));
            Check(SessionInfo.Guidance(v9,v9+"2").Contains("Repair") && SessionInfo.Guidance(v9,v9.Replace("_steam","")).Contains("edition"));
            Check(SessionInfo.Advice(0) == "" && SessionInfo.Advice(8) == "");
            for (int i=1; i<=7; i++) Check(SessionInfo.Advice(i).Length > 0);
            Console.WriteLine("Checkpoint sequencing, mismatch guidance and seven sync warnings passed.");
            Check(GameMailbox.GameClass("SILWindowClass.1421599787"));
            Check(!GameMailbox.GameClass("UAC_InputIndicatorOverlayWnd") && !GameMailbox.GameClass("NVOpenGLPbuffer"));
            Check(!GameMailbox.GameClass("SILWindowClassExtra"));
            var reports = new SessionReport(id, 42);
            string prof = Path.Combine(root, "hs_test_prof");
            Check(!reports.ProfileWarning && SessionReport.CheckProfile(root, "test") == SessionReport.Profile.Missing);
            Check(SessionReport.CheckProfile(null, "test") == SessionReport.Profile.Unavailable);
            File.WriteAllText(prof + ".sav", "");
            Check(SessionReport.CheckProfile(root, "test") == SessionReport.Profile.Empty);
            File.WriteAllText(prof + ".sav", "original");
            File.WriteAllText(prof + "_backup.sav", "backup");
            reports.Primary = SessionReport.CheckProfile(root, "test");
            Check(reports.Primary == SessionReport.Profile.Present && !reports.ProfileWarning);
            File.WriteAllText(prof + ".new.sav", "pending");
            reports.Secondary = SessionReport.CheckProfile(root, "test");
            Check(reports.Secondary == SessionReport.Profile.Unfinished && reports.ProfileWarning);
            Check(File.ReadAllText(prof + ".sav") == "original" && File.ReadAllText(prof + "_backup.sav") == "backup" &&
                File.ReadAllText(prof + ".new.sav") == "pending");
            Console.WriteLine("Game window class and read-only profile checks passed.");
            var bridge = new Bridge(@"C:\DoNotIncludePlayerName", true, 42, () => null, _ => {}) {
                Warning = 6, Sector = 4, Beacon = 17, Balance = 434, Hull = 14, Ping = 300, Drops = 2, Paired = true
            };
            reports.Sample(0,false,true,true,bridge,false,false);
            bridge.Warning = 0; bridge.Ping = 23;
            for (int i=1; i<=601; i++) reports.Sample(i,false,true,true,bridge,true,false);
            reports.Finish(SessionEnd.GameError, 101);
            var lines = reports.Lines();
            var content = string.Join("\n",lines);
            Check(lines.Length == 609 && lines[9].StartsWith("2,Steam,host,"));
            Check(content.Contains("Warnings observed 6") && content.Contains("GameError / exit code 101"));
            Check(content.Contains("profile Present / second profile Unfinished"));
            Check(content.Contains(id.ToString("N")) && !content.Contains("DoNotInclude") && !content.Contains(root));
            var dir = Path.Combine(root,"reports");
            Directory.CreateDirectory(dir);
            File.WriteAllText(Path.Combine(dir,"failure-notes.txt"),"keep");
            for(int i=0;i<7;i++) Check(reports.Archive(dir));
            Check(Directory.GetFiles(dir).Length == 6 && File.Exists(Path.Combine(dir,"failure-notes.txt")));
            Check(!reports.Archive(Path.Combine(dir,"failure-notes.txt")));
            Console.WriteLine("Report privacy, warning history, write failure and rotation passed.");
            Console.WriteLine("LAN authentication, channel separation, installation boundaries and selective removal passed.");
        }
        static void ValidateCopy(string dir) { InstallGuard.Validate(dir, "coop"); Reject(() => InstallGuard.Validate(dir,"coop_2")); }
    }
}
