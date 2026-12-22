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
            Check(SessionInfo.Label(v9) == "0.6.0-beta.9 Steam" && SessionInfo.Label("8/PrivateName/coop/") == "unknown");
            Check(SessionInfo.Guidance(v9,v10).StartsWith("Your PC") && SessionInfo.Guidance(v10,v9).StartsWith("Your ally"));
            Check(SessionInfo.Guidance(v9,v9+"2").Contains("Repair") && SessionInfo.Guidance(v9,v9.Replace("_steam","")).Contains("edition"));
            Check(SessionInfo.Advice(0) == "" && SessionInfo.Advice(8) == "");
            for (int i=1; i<=7; i++) Check(SessionInfo.Advice(i).Length > 0);
            Console.WriteLine("Checkpoint sequencing, mismatch guidance and seven sync warnings passed.");
            var reports = new SessionReport(id, 42);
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
