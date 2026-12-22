// Test tool: Steam's connections over this PC's loopback address, without the games. Run "SteamLoop host" and
// "SteamLoop join" at the same time. Checks connecting, the remote Steam ID, a greeting both ways, a 20 MB transfer
// and confirmation that the joining side notices when the host closes.
// Build: csc /platform:x64 /define:PRIVATE_STEAM /main:FtlCoop.SteamLoop /out:bin\SteamLoop.exe /r:System.IO.Compression.dll tests\SteamLoop.cs src\*.cs
using System;
using System.Diagnostics;
using System.IO;
using System.Threading;

namespace FtlCoop
{
    static class SteamLoop
    {
        const int Big = 20 << 20;

        static int Main(string[] args)
        {
            bool host = args.Length > 0 && args[0] == "host";
            string me = host ? "host: " : "join: ";
            string problem = Steam.Start(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "steam_api64.dll"));
            if (problem != null) { Console.WriteLine(me + "FAIL start: " + problem); return 1; }
            string recheck = Steam.Start(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "steam_api64.dll"));
            if (recheck != null || Steam.Me == 0) { Steam.Stop(); Console.WriteLine(me + "FAIL recheck: " + recheck); return 1; }
            Console.WriteLine(me + "Steam license verified twice for App ID " + Steam.AppId);
            if (Environment.GetEnvironmentVariable("STEAMLOOP_VERBOSE") != null) Steam.Chatty(s => Console.WriteLine(me + s));
            Steam.AllowLocalWithoutCertificate();
            try
            {
                Func<Peer> connect;
                SteamListener listener = null;
                if (host) { listener = Steam.ListenLocal(Steam.LocalTestPort); connect = listener.Accept; }
                else connect = new SteamDialer(() => Steam.ConnectLocal(Steam.LocalTestPort)).Try;
                Peer peer = null;
                var clock = Stopwatch.StartNew();
                while (peer == null && clock.ElapsedMilliseconds < 30000) { peer = connect(); Thread.Sleep(10); }
                if (peer == null) { Console.WriteLine(me + "FAIL connect"); return 1; }
                ulong remote = ((SteamPeer)peer).Remote;
                Console.WriteLine(me + "connected after " + clock.ElapsedMilliseconds + " ms");
                if (host && remote != Steam.Me) { Console.WriteLine(me + "FAIL loopback identity"); return 1; }
                peer.Stream.ReadTimeout = 5000;
                peer.Stream.WriteTimeout = 15000;

                var data = new byte[Big];
                new Random(5).NextBytes(data);
                if (host)
                {
                    var hello = ReadAll(peer, 8);
                    peer.Stream.Write(hello, 0, 8);
                    clock.Restart();
                    peer.Stream.Write(data, 0, data.Length);
                    ReadAll(peer, 1); // the other side has it all
                    Console.WriteLine(me + "sent 20 MB in " + clock.ElapsedMilliseconds + " ms");
                    peer.Dispose();
                    listener.Dispose();
                    return 0;
                }
                peer.Stream.Write(new byte[] { 1, 2, 3, 4, 5, 6, 7, 8 }, 0, 8);
                var echo = ReadAll(peer, 8);
                for (int i = 0; i < echo.Length; i++) if (echo[i] != i + 1) throw new IOException("Incorrect echo");
                clock.Restart();
                var got = ReadAll(peer, Big);
                bool same = true;
                for (int i = 0; i < Big; i++) if (got[i] != data[i]) { same = false; break; }
                Console.WriteLine(me + "20 MB in " + clock.ElapsedMilliseconds + " ms, " + (same ? "identical" : "DIFFERENT"));
                peer.Stream.Write(new byte[1], 0, 1);
                clock.Restart();
                while (!peer.HasData && clock.ElapsedMilliseconds < 8000) Thread.Sleep(10);
                bool noticed = peer.HasData && peer.Stream.Read(new byte[1], 0, 1) == 0;
                Console.WriteLine(me + "host closing noticed: " + noticed + " after " + clock.ElapsedMilliseconds + " ms");
                peer.Dispose();
                return same && noticed ? 0 : 1;
            }
            catch (IOException e) { Console.WriteLine(me + "FAIL " + e.Message); return 1; }
            finally { Steam.Stop(); }
        }

        static byte[] ReadAll(Peer p, int count)
        {
            var b = new byte[count];
            for (int at = 0, n; at < count; at += n)
                if ((n = p.Stream.Read(b, at, count - at)) == 0) throw new IOException("closed early");
            return b;
        }
    }
}
