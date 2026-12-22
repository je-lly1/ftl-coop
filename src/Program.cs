using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Net;
using System.Net.Sockets;

namespace FtlCoop
{
    /// <summary>Command line version, for development and for two games on one PC. Players use the launcher.</summary>
    static class Program
    {
        const string Usage =
@"FTL co-op

  FtlCoop dependencies --out <folder> [--ftl <game>] [--download]
  FtlCoop setup --ftl <FTL folder> --hyperspace <zip> [--rollback <bps>] --mod <assembled script folder, normally bin> --out <folder>
  FtlCoop host  --game <FTL copy> [--port 47700] [--lan | --steam | --steam-local] [--level 1|2|3] [--veterans]
  FtlCoop join  --game <FTL copy> [--address 127.0.0.1] [--port 47700]
  FtlCoop join  --game <FTL copy> --steam <host's Steam ID> | --steam-local

host only accepts connections from this PC unless --lan is given. --level sets the co-op difficulty:
1 easy, 2 normal, 3 hard; without it enemies are as in the normal game.
--steam links through Steam's relays; the host accepts Steam friends only. --steam-local uses Steam's
connections over this PC's loopback address, to test the Steam path with two games on one PC.
Steam transport requires the Steam edition and its matching Steam runtime.";

        static int Main(string[] args)
        {
            try
            {
                var o = Options(args);
                string command = args.Length > 0 ? args[0] : "";
                int port = int.Parse(Get(o, "port", "47700"));
                if (command == "dependencies")
                {
                    Dependency.Prepare(new Parts(), Get(o, "out"), o.ContainsKey("download"), Console.WriteLine, o.ContainsKey("ftl") ? Dependency.ForGame(Get(o, "ftl")) : Dependency.Rollback);
                    Console.WriteLine("Both dependency hashes verified.");
                    return 0;
                }
                if (command == "setup")
                {
                    var parts = new Parts
                    {
                        Hyperspace = File.ReadAllBytes(Get(o, "hyperspace")), Rollback = File.ReadAllBytes(Get(o, "rollback", Path.Combine(Path.GetDirectoryName(Get(o,"hyperspace")), Dependency.ForGame(Get(o,"ftl")).Name))),
                        Script = File.ReadAllBytes(Path.Combine(Get(o, "mod"), "coop.lua")),
                    };
                    if (System.Text.Encoding.UTF8.GetString(parts.Script).Contains("-- @include"))
                        throw new InvalidDataException("Run scripts/build.ps1 first and pass --mod bin to use the assembled co-op script.");
                    var copies = new Dictionary<string, string>();
                    foreach (var name in new[] { "p1", "p2" }) copies[Path.Combine(Get(o, "out"), name)] = "coop_" + name;
                    Setup.Run(Get(o, "ftl"), parts, copies, Console.WriteLine);
                    return 0;
                }
                if (command == "host" || command == "join")
                {
                    string game = Get(o, "game"), address = Get(o, "address", "127.0.0.1");
                    bool host = command == "host", steam = o.ContainsKey("steam"), local = o.ContainsKey("steam-local");
                    Func<Peer> connect;
                    if (steam || local)
                    {
                        string problem = Steam.Start(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "steam_api64.dll"));
                        if (problem != null) throw new IOException(problem);
                        Console.WriteLine("Steam is up, your Steam ID is " + Steam.Me);
                        if (local) Steam.AllowLocalWithoutCertificate();
                        if (host)
                        {
                            var l = local ? Steam.ListenLocal(Steam.LocalTestPort) : Steam.Listen(Steam.GamePort, Steam.IsFriend);
                            connect = l.Accept;
                        }
                        else
                        {
                            ulong to = local ? 0 : ulong.Parse(Get(o, "steam"));
                            connect = new SteamDialer(() => local ? Steam.ConnectLocal(Steam.LocalTestPort) : Steam.Connect(to, Steam.GamePort)).Try;
                        }
                    }
                    else if (host)
                    {
                        var listener = new TcpListener(o.ContainsKey("lan") ? IPAddress.Any : IPAddress.Loopback, port);
                        listener.Start(1);
                        connect = TcpPeer.Accepting(listener);
                    }
                    else connect = TcpPeer.Dialing(address, port);
                    var bridge = new Bridge(game, host, Setup.Installed(game), connect, Console.WriteLine);
                    if (!steam && !local && (o.ContainsKey("lan") || (!host && address != "127.0.0.1")))
                    {
                        bridge.Invite = Pairing.Parse(Environment.GetEnvironmentVariable("FTL_COOP_INVITE") ?? "");
                        if (bridge.Invite == null) throw new ArgumentException("Set FTL_COOP_INVITE to the same private pairing code on both PCs.");
                    }
                    int level = int.Parse(Get(o, "level", "0"));
                    if (level < 0 || level > 3) throw new ArgumentException("--level must be 1, 2 or 3");
                    if (level > 0) bridge.Settings = Rules.Encode(level, o.ContainsKey("veterans"));
                    ReportRate(bridge);
                    try { bridge.Run(); }
                    finally { Steam.Stop(); }
                    return 0;
                }
                Console.WriteLine(Usage);
                return 2;
            }
            catch (Exception e) when (e is ArgumentException || e is IOException || e is InvalidDataException || e is NotSupportedException || e is SocketException || e is FormatException || e is Win32Exception)
            {
                Console.Error.WriteLine("Error: " + e.Message);
                return 1;
            }
        }

        // How much the link carries, every 30 s while linked
        static void ReportRate(Bridge bridge)
        {
            new System.Threading.Thread(() =>
            {
                long before = 0;
                while (true)
                {
                    System.Threading.Thread.Sleep(30000);
                    long now = bridge.SentBytes;
                    if (bridge.Ping >= 0) Console.WriteLine("Sending " + ((now - before) / 30.0 / 1024).ToString("0.0") + " KB/s, ping " + bridge.Ping + " ms");
                    before = now;
                }
            }) { IsBackground = true }.Start();
        }

        static Dictionary<string, string> Options(string[] args)
        {
            var o = new Dictionary<string, string>();
            for (int i = 1; i < args.Length; i++)
            {
                if (!args[i].StartsWith("--")) throw new ArgumentException("Unexpected argument: " + args[i]);
                bool hasValue = i + 1 < args.Length && !args[i + 1].StartsWith("--");
                o[args[i].Substring(2)] = hasValue ? args[++i] : "";
            }
            return o;
        }

        static string Get(Dictionary<string, string> o, string name, string fallback = null)
        {
            string v;
            if (o.TryGetValue(name, out v) && v != "") return v;
            if (fallback == null) throw new ArgumentException("Missing --" + name + "\n\n" + Usage);
            return fallback;
        }
    }
}
