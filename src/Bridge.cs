using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace FtlCoop
{
    /// <summary>
    /// The integer block that mod/coop.lua allocates inside the game. Keep in sync with that file.
    /// Frames hold running totals and a list of recent shots, so a lost or repeated frame does no harm.
    /// </summary>
    static class Layout
    {
        public static readonly int[] Magic = { 0x46544C43, 0x4F4F5031, 0x5AC35AC3, 0x1D2E3F40 };
        public const int Version = 9;
        public const int Words = 4192;
        public const int VersionAt = 4;
        public const int SessionAt = 6;
        public const int CheckpointAt = 7; // launcher confirmation counter, local only
        public const int OutAt = 8;        // frame written by the game
        public const int RoleAt = 2096;    // 1 host, 2 guest; written by the bridge
        public const int ConnectedAt = 2097;
        public const int PingAt = 2098;    // ms there and back, then the jitter in ms; written by the bridge
        public const int ClickAt = 2100;   // number, x, y: a click the script wants made in its own window
        public const int SettingsAt = 2103; // the host's co-op difficulty, see Bridge.Settings; written by the bridge
        public const int PeerAt = 2104;    // the other player's frame; written by the bridge
        public const int FrameWords = 2088;
        public const int FrameBytes = FrameWords * 4;

        public static bool FrameValid(byte[] frame)
        {
            long h = 17;
            for (int i = 0; i < FrameWords - 1; i++)
                h = (h * 31 + BitConverter.ToUInt32(frame, i * 4)) & 0x7FFFFFFF;
            return h == BitConverter.ToInt32(frame, (FrameWords - 1) * 4);
        }
    }

    /// <summary>Finds and accesses the block inside one running FTL process.</summary>
    /// <summary>The co-op difficulty the host picks, as Bridge.Settings carries it; see "Difficulty" in mod/coop.lua.</summary>
    static class Rules
    {
        public const int Easy = 1, Normal = 2, Hard = 3;
        public static readonly string[] Names = { "", "EASY", "NORMAL", "HARD" };
        public static readonly string[] Effects =
        {
            "",
            "Enemies: 30% more hull. Flagship: 50% more hull in each stage.",
            "Enemies: 50% more hull, weapons charge 10% and shields 15% faster. Flagship: 75% more hull in each stage.",
            "Enemies: 75% more hull, weapons 20% and shields 30% faster, a shield layer more from sector 5, one more boarder. Flagship: twice the hull.",
        };

        public static int Encode(int level, bool veterans) { return level | (veterans ? 16 : 0) | 256; }
    }

    sealed class GameMailbox : IDisposable
    {
        readonly IntPtr process;
        readonly long address;
        public readonly int Pid;

        GameMailbox(IntPtr process, long address, int pid) { this.process = process; this.address = address; Pid = pid; }

        /// <summary>Returns null while the game, or the script inside it, is not up yet.</summary>
        public static GameMailbox TryOpen(string gameDir, string binary = "FTLGame.exe")
        {
            string wanted = Path.GetFullPath(Path.Combine(gameDir, binary));
            foreach (var p in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(binary)))
            using (p)
            {
                // Query/read/write memory only, and only for the copy in this folder
                IntPtr h = OpenProcess(0x0400 | 0x0008 | 0x0010 | 0x0020, false, p.Id);
                if (h == IntPtr.Zero) continue;
                var name = new StringBuilder(1024);
                int size = name.Capacity;
                if (QueryFullProcessImageName(h, 0, name, ref size) &&
                    string.Equals(name.ToString(), wanted, StringComparison.OrdinalIgnoreCase))
                {
                    long at = Scan(h);
                    if (at != 0) return new GameMailbox(h, at, p.Id);
                }
                CloseHandle(h);
            }
            return null;
        }

        static long Scan(IntPtr h)
        {
            const int Chunk = 1 << 20, Overlap = Layout.Words * 4;
            var buffer = new byte[Chunk + Overlap];
            long at = 0x10000;
            MEMORY_BASIC_INFORMATION info;
            while (at < 0xFFFF0000L && VirtualQueryEx(h, (IntPtr)at, out info, (IntPtr)Marshal.SizeOf(typeof(MEMORY_BASIC_INFORMATION))) != IntPtr.Zero)
            {
                long start = (long)info.BaseAddress, end = start + (long)info.RegionSize;
                if (info.State == 0x1000 && info.Protect == 0x04 && info.Type == 0x20000) // committed, read-write, private
                    for (long pos = start; pos < end; pos += Chunk)
                    {
                        int want = (int)Math.Min(buffer.Length, end - pos);
                        IntPtr got;
                        if (!ReadProcessMemory(h, (IntPtr)pos, buffer, (IntPtr)want, out got)) continue;
                        for (int i = 0; i + Layout.Words * 4 <= (int)got; i += 4)
                            if (BitConverter.ToInt32(buffer, i) == Layout.Magic[0] && IsBlock(buffer, i)) return pos + i;
                    }
                if (end <= at) break;
                at = end;
            }
            return 0;
        }

        static bool IsBlock(byte[] b, int at)
        {
            for (int i = 1; i < Layout.Magic.Length; i++)
                if (BitConverter.ToInt32(b, at + i * 4) != Layout.Magic[i]) return false;
            return BitConverter.ToInt32(b, at + Layout.VersionAt * 4) == Layout.Version;
        }

        /// <summary>The game's latest frame, or null if it was caught mid-write. Throws once the game has exited.</summary>
        public byte[] ReadFrame()
        {
            var all = new byte[Layout.Words * 4];
            IntPtr got;
            if (!ReadProcessMemory(process, (IntPtr)address, all, (IntPtr)all.Length, out got) || !IsBlock(all, 0) ||
                BitConverter.ToInt32(all, 0) != Layout.Magic[0])
                throw new IOException("The game closed");
            var frame = new byte[Layout.FrameBytes];
            Buffer.BlockCopy(all, Layout.OutAt * 4, frame, 0, frame.Length);
            return Layout.FrameValid(frame) ? frame : null;
        }

        // Before the game bridge starts, the incoming frame is idle. A local
        // menu snapshot never advances the peer heartbeat or reports a link.
        public void WriteMenu(byte[] snapshot)
        {
            if (snapshot.Length != 128) throw new ArgumentException("Menu snapshot");
            Write(Layout.PeerAt, snapshot);
        }

        int heartbeat;
        public void WriteFrame(byte[] frame)
        {
            Write(Layout.PeerAt, frame);
            heartbeat = (heartbeat % 1000000) + 1;
            Write(5, BitConverter.GetBytes(heartbeat));
        }

        public void WriteQuality(int ping, int jitter)
        {
            Write(Layout.PingAt, BitConverter.GetBytes(ping));
            Write(Layout.PingAt + 1, BitConverter.GetBytes(jitter));
        }

        int clicksDone, moved;
        bool attached;
        IntPtr movedWindow;
        int movedPoint;

        /// <summary>
        /// Scripts cannot start a jump, so the script asks for a click on the star map. It is posted to this
        /// game's window only; the real mouse does not move.
        /// </summary>
        public void DiscardClicks() { attached = false; moved = 0; }

        // MainWindowHandle can pick an input overlay owned by the game. FTL's SIL
        // window has a per-launch class suffix. Refuse ambiguous or disabled windows.
        internal static bool GameClass(string name)
        {
            return name == "SILWindowClass" || name.StartsWith("SILWindowClass.", StringComparison.Ordinal);
        }

        bool IsGameWindow(IntPtr window)
        {
            int owner;
            if (GetWindowThreadProcessId(window, out owner) == 0 || owner != Pid ||
                !IsWindowVisible(window) || !IsWindowEnabled(window)) return false;
            var name = new StringBuilder(256);
            return GetClassName(window, name, name.Capacity) > 0 && GameClass(name.ToString());
        }

        IntPtr FindGameWindow()
        {
            IntPtr found = IntPtr.Zero;
            bool complete = EnumWindows((handle, unused) => {
                if (!IsGameWindow(handle)) return true;
                if (found != IntPtr.Zero) return false;
                found = handle;
                return true;
            }, IntPtr.Zero);
            return complete ? found : IntPtr.Zero;
        }

        public void MakeClicks()
        {
            var b = new byte[12];
            IntPtr got;
            if (!ReadProcessMemory(process, (IntPtr)(address + Layout.ClickAt * 4), b, (IntPtr)b.Length, out got)) return;
            int number = BitConverter.ToInt32(b, 0), x = BitConverter.ToInt32(b, 4), y = BitConverter.ToInt32(b, 8);
            if (!attached) { clicksDone = number; attached = true; return; }
            if (number == clicksDone) return;
            clicksDone = number;
            int previous = moved;
            moved = 0;
            bool title = x == -1 && (settingsWritten & 0x200) != 0 &&
                (y == 1 || (y == 2 && (settingsWritten & 0x400) != 0));
            if (number == 0 || (!title && x < 0) || y < 0 || x > 0x7FFF || y > 0x7FFF) return;
            IntPtr window;
            try
            {
                using (var p = Process.GetProcessById(Pid))
                {
                    if (p.HasExited) return;
                    window = FindGameWindow();
                }
            }
            catch (Exception e) when (e is ArgumentException || e is InvalidOperationException || e is System.ComponentModel.Win32Exception)
            {
                throw new IOException("FTL closed during map confirmation.", e);
            }
            if (window == IntPtr.Zero || IsIconic(window)) return;
            IntPtr restore = IntPtr.Zero;
            try
            {
                try { restore = SetThreadDpiAwarenessContext(GetWindowDpiAwarenessContext(window)); }
                catch (EntryPointNotFoundException) { } // before Windows 10 1607
                ClientRect rect;
                if (!IsGameWindow(window) || !GetClientRect(window, out rect)) return;
                if (title)
                {
                    // Fixed local menu actions only. Lua checks the game's actual
                    // translated hover before permitting the corresponding press.
                    double scale = Math.Min(rect.Right / 1280.0, rect.Bottom / 720.0);
                    x = (int)Math.Round(rect.Right * 0.5 + 438 * scale);
                    y = (int)Math.Round(rect.Bottom * 0.5 + (y == 1 ? 6 : -55) * scale);
                }
                if (x < 0 || y < 0 || x >= rect.Right || y >= rect.Bottom) return;
                int at = y << 16 | x;
                if (number < 0)
                {
                    // Move only. Lua must see the agreed destination under FTL's cursor.
                    if (PostMessage(window, 0x200, IntPtr.Zero, (IntPtr)at))
                    {
                        moved = number;
                        movedPoint = at;
                        movedWindow = window;
                    }
                }
                else if (previous == -number && movedWindow == window && movedPoint == at)
                {
                    if (PostMessage(window, 0x201, (IntPtr)1, (IntPtr)at))
                        PostMessage(window, 0x202, IntPtr.Zero, (IntPtr)at);
                }
            }
            finally { if (restore != IntPtr.Zero) SetThreadDpiAwarenessContext(restore); }
        }

        readonly int session = 1 + (Guid.NewGuid().GetHashCode() & 0xFFFFFF);
        public void WriteStatus(int role, bool connected)
        {
            Write(Layout.SessionAt, BitConverter.GetBytes(session));
            Write(Layout.RoleAt, BitConverter.GetBytes(role));
            Write(Layout.ConnectedAt, BitConverter.GetBytes(connected ? 1 : 0));
        }

        int checkpointWritten;
        public void WriteCheckpoint(int sequence)
        {
            if (sequence == checkpointWritten) return;
            Write(Layout.CheckpointAt, BitConverter.GetBytes(sequence));
            checkpointWritten = sequence;
        }

        int settingsWritten = -1;

        public void WriteSettings(int settings)
        {
            if (settings == settingsWritten) return;
            Write(Layout.SettingsAt, BitConverter.GetBytes(settings));
            settingsWritten = settings;
        }

        void Write(int word, byte[] data)
        {
            IntPtr done;
            if (!WriteProcessMemory(process, (IntPtr)(address + word * 4), data, (IntPtr)data.Length, out done))
                throw new IOException("The game closed");
        }

        public void Dispose() { CloseHandle(process); }

        [StructLayout(LayoutKind.Sequential)]
        struct MEMORY_BASIC_INFORMATION
        {
            public IntPtr BaseAddress, AllocationBase;
            public uint AllocationProtect;
            public IntPtr RegionSize;
            public uint State, Protect, Type;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct ClientRect { public int Left, Top, Right, Bottom; }
        delegate bool WindowCallback(IntPtr window, IntPtr data);
        [DllImport("user32")] static extern bool EnumWindows(WindowCallback callback, IntPtr data);
        [DllImport("user32")] static extern uint GetWindowThreadProcessId(IntPtr window, out int pid);
        [DllImport("user32")] static extern bool IsWindowVisible(IntPtr window);
        [DllImport("user32")] static extern bool IsWindowEnabled(IntPtr window);
        [DllImport("user32", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder name, int length);
        [DllImport("user32")] static extern bool GetClientRect(IntPtr window, out ClientRect rect);
        [DllImport("user32")] static extern bool IsIconic(IntPtr window);
        [DllImport("user32")] static extern IntPtr GetWindowDpiAwarenessContext(IntPtr window);
        [DllImport("user32")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
        [DllImport("user32")] static extern bool PostMessage(IntPtr window, uint message, IntPtr w, IntPtr l);
        [DllImport("kernel32", SetLastError = true)] static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
        [DllImport("kernel32")] static extern bool CloseHandle(IntPtr h);
        [DllImport("kernel32", CharSet = CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr h, int flags, StringBuilder name, ref int size);
        [DllImport("kernel32")] static extern IntPtr VirtualQueryEx(IntPtr h, IntPtr at, out MEMORY_BASIC_INFORMATION info, IntPtr size);
        [DllImport("kernel32")] static extern bool ReadProcessMemory(IntPtr h, IntPtr at, byte[] buffer, IntPtr size, out IntPtr got);
        [DllImport("kernel32")] static extern bool WriteProcessMemory(IntPtr h, IntPtr at, byte[] buffer, IntPtr size, out IntPtr done);
    }

    /// <summary>
    /// Frames as sent over the network: {length, number, last number received, send time}, then the
    /// compressed frame. The numbers tell how much is still under way and how long it takes. Without a
    /// frame, the message is only an answer; those are always allowed, so the two sides cannot block each other.
    /// </summary>
    sealed class Wire
    {
        const int Header = 16, MaxBody = 65536;
        const int Window = 12;        // unanswered messages allowed, so a slow link never builds up a queue
        const int JitterMs = 10000;   // jitter is judged over this period
        readonly Stream stream;
        readonly Stopwatch clock = Stopwatch.StartNew();
        readonly Dictionary<int, long> sentAt = new Dictionary<int, long>();
        readonly Queue<KeyValuePair<long, int>> transits = new Queue<KeyValuePair<long, int>>();
        byte[] buffer = new byte[Header];
        int have, sent, received, answered;
        public int Ping, Jitter;
        /// <summary>Bytes of the last message sent.</summary>
        public int LastSize;

        public Wire(Stream stream) { this.stream = stream; }

        public bool MaySend { get { return sent - answered < Window; } }
        /// <summary>The other side waits for an answer.</summary>
        public bool Owes { get { return received != reported; } }
        int reported;

        public void Send(byte[] frame)
        {
            var message = new MemoryStream();
            message.Write(new byte[Header], 0, Header);
            if (frame != null)
            {
                using (var z = new DeflateStream(message, CompressionMode.Compress, true)) z.Write(frame, 0, frame.Length);
                sentAt[++sent] = clock.ElapsedMilliseconds;
            }
            var bytes = message.ToArray();
            LastSize = bytes.Length;
            reported = received;
            var head = new[] { bytes.Length - Header, sent, received, (int)clock.ElapsedMilliseconds };
            Buffer.BlockCopy(head, 0, bytes, 0, Header);
            stream.Write(bytes, 0, bytes.Length);
        }

        /// <summary>Reads what is there. Returns a frame once one is complete, else null.</summary>
        public byte[] Receive()
        {
            int n = stream.Read(buffer, have, buffer.Length - have);
            if (n == 0) throw new IOException("Closed");
            have += n;
            if (have < buffer.Length) return null;
            int body = BitConverter.ToInt32(buffer, 0);
            if (body < 0 || body > MaxBody) throw new IOException("Not our protocol");
            if (body > 0 && buffer.Length == Header) { Array.Resize(ref buffer, Header + body); return null; }

            var message = buffer;
            buffer = new byte[Header];
            have = 0;
            CountAnswer(BitConverter.ToInt32(message, 8));
            if (body == 0) return null;
            var frame = new byte[Layout.FrameBytes];
            try
            {
                using (var z = new DeflateStream(new MemoryStream(message, Header, body), CompressionMode.Decompress))
                {
                    for (int at = 0, got; at < frame.Length; at += got)
                        if ((got = z.Read(frame, at, frame.Length - at)) == 0) throw new IOException("Short frame");
                    if (z.ReadByte() >= 0) throw new IOException("Oversized frame");
                }
            }
            catch (InvalidDataException) { throw new IOException("Not our protocol"); }
            if (!Layout.FrameValid(frame)) throw new IOException("Damaged frame");

            long now = clock.ElapsedMilliseconds;
            received = BitConverter.ToInt32(message, 4);
            // The two clocks differ by some fixed amount, which cancels out in the spread
            if (transits.Count >= 1024) transits.Dequeue();
            transits.Enqueue(new KeyValuePair<long, int>(now, unchecked((int)now - BitConverter.ToInt32(message, 12))));
            while (transits.Peek().Key < now - JitterMs) transits.Dequeue();
            int low = int.MaxValue, high = int.MinValue;
            foreach (var t in transits) { low = Math.Min(low, t.Value); high = Math.Max(high, t.Value); }
            Jitter = high - low;
            return frame;
        }

        void CountAnswer(int answer)
        {
            long at;
            if (answer <= answered || !sentAt.TryGetValue(answer, out at)) return;
            int trip = (int)(clock.ElapsedMilliseconds - at);
            Ping = Ping == 0 ? trip : (Ping * 7 + trip) / 8;
            for (int i = answered + 1; i <= answer; i++) sentAt.Remove(i);
            answered = answer;
        }
    }

    /// <summary>A connection to the other player's program: TCP on a home network, or Steam (see Steam.cs).</summary>
    abstract class Peer : IDisposable
    {
        public abstract Stream Stream { get; }
        /// <summary>True when a read would not wait: something has arrived, or the connection has closed.</summary>
        public abstract bool HasData { get; }
        public abstract void Dispose();
    }

    sealed class TcpPeer : Peer
    {
        readonly TcpClient client;

        public TcpPeer(TcpClient client)
        {
            this.client = client;
            client.NoDelay = true;
        }

        public IPAddress Address { get { return ((IPEndPoint)client.Client.RemoteEndPoint).Address; } }
        public override Stream Stream { get { return client.GetStream(); } }
        public override bool HasData { get { return client.Client.Poll(0, SelectMode.SelectRead); } }
        public override void Dispose() { client.Close(); }

        /// <summary>For Bridge: whoever is waiting on this listener, or null.</summary>
        public static Func<Peer> Accepting(TcpListener l) { return () => l.Pending() ? new TcpPeer(l.AcceptTcpClient()) : null; }

        /// <summary>For Bridge: connects, or returns null while the other side is not listening.</summary>
        public static Func<Peer> Dialing(string host, int port)
        {
            return () => { try { return new TcpPeer(new TcpClient(host, port)); } catch (SocketException) { return null; } };
        }
    }

    /// <summary>For Bridge: keeps one Steam connection attempt going until it opens.</summary>
    sealed class SteamDialer
    {
        readonly Func<SteamPeer> connect;
        SteamPeer trying;

        public SteamDialer(Func<SteamPeer> connect) { this.connect = connect; }

        public Peer Try()
        {
            if (trying == null) trying = connect();
            if (trying.Ready) { var p = trying; trying = null; return p; }
            if (trying.IsClosed) { trying.Dispose(); trying = null; }
            return null;
        }
    }

    /// <summary>Carries frames between the local game and the other player's bridge, over TCP or Steam.</summary>
    sealed class Bridge
    {
        const int SilenceMs = 3000, KeepAliveMs = 100, IntervalMs = 25;
        readonly string gameDir;
        readonly int role;
        readonly Func<Peer> connect;
        readonly Action<string> say;
        readonly int build;
        volatile bool stopped;
        /// <summary>Round trip in ms while linked, else -1.</summary>
        public byte[] Invite;
        internal string GameBinary = "FTLGame.exe";
        public volatile int Drops, Connections, Warning, Jitter;
        public volatile bool InRun, Paired;
        public volatile int Sector, Beacon, Balance, Hull, Paused, NativeLevel, Advanced, Jump, Vote;
        public volatile int Ping = -1;
        /// <summary>
        /// The host's co-op difficulty for its game: level (1 easy, 2 normal, 3 hard) | 16 for veteran enemies | 256.
        /// 0 leaves it to the game. The guest's game takes the host's from its frame.
        /// </summary>
        public volatile int Settings;
        // Set only for an explicit in-game lobby launch. Never on a reconnect.
        internal int TitleOptions = 0;
        public volatile int CheckpointNotice = 0;
        long sentBytes;
        /// <summary>Bytes sent to the other player so far, to see how much a link needs.</summary>
        public long SentBytes { get { return Interlocked.Read(ref sentBytes); } }

        /// <param name="build">Both players must have the same; see Setup.BuildNumber.</param>
        public Bridge(string gameDir, bool host, int build, Func<Peer> connect, Action<string> say)
        {
            this.gameDir = gameDir;
            role = host ? 1 : 2;
            this.build = build;
            this.connect = connect;
            this.say = say;
        }

        public void Stop() { stopped = true; }

        public void Run()
        {
            while (!stopped)
            {
                say("Waiting for the game to start");
                GameMailbox game;
                while ((game = GameMailbox.TryOpen(gameDir, GameBinary)) == null) { if (stopped) return; Thread.Sleep(1000); }
                using (game)
                {
                    try { while (!stopped) Session(game); game.WriteStatus(role, false); }
                    catch (IOException e) { say(e.Message); }
                    finally { Ping = -1; }
                }
            }
        }

        bool otherBuild;

        // Returns when the connection drops; throws IOException when the game goes away.
        void Session(GameMailbox game)
        {
            game.WriteStatus(role, false);
            // A hover approved on the old link cannot authorize a press on the next one.
            game.DiscardClicks();
            bool announcedTitle = Connections == 0 && TitleOptions != 0;
            Peer client = null;
            if (!otherBuild) say("Waiting for the other player");
            while (client == null)
            {
                if (stopped) return;
                game.ReadFrame(); // notices if the game closes meanwhile
                game.WriteSettings(Settings | (announcedTitle ? TitleOptions : 0));
                try { client = connect(); }
                catch (SocketException) { }
                catch (InvalidOperationException) when (stopped) { return; }
                catch (IOException) { } // Steam is not up; the game closing is noticed above
                if (client == null) Thread.Sleep(250);
            }
            using (client)
            {
                client.Stream.WriteTimeout = SilenceMs;
                var wire = new Wire(client.Stream);
                byte[] sent = null;
                Stopwatch silence = Stopwatch.StartNew(), sinceSent = Stopwatch.StartNew();
                bool announced = false;
                try
                {
                    if (Invite != null) Net(() => Pairing.Authenticate(client.Stream, Invite, role == 1, "game"));
                    client.Stream.WriteTimeout = SilenceMs;
                    Net(() => Greet(client.Stream));
                    silence.Restart();
                    while (!stopped && silence.ElapsedMilliseconds < SilenceMs)
                    {
                        if (announced) game.MakeClicks();
                        game.WriteSettings(Settings | (announcedTitle ? TitleOptions : 0));
                        game.WriteCheckpoint(CheckpointNotice);
                        var frame = game.ReadFrame();
                        if (frame != null)
                        {
                            InRun = BitConverter.ToInt32(frame, 0) == 1;
                            Warning = BitConverter.ToInt32(frame, 22 * 4);
                            Paused = BitConverter.ToInt32(frame, 9 * 4);
                            Balance = BitConverter.ToInt32(frame, 19 * 4);
                            Hull = BitConverter.ToInt32(frame, 21 * 4);
                            Beacon = BitConverter.ToInt32(frame, 1161 * 4);
                            Vote = BitConverter.ToInt32(frame, 1162 * 4);
                            Jump = BitConverter.ToInt32(frame, 1166 * 4);
                            NativeLevel = BitConverter.ToInt32(frame, 2027 * 4);
                            Advanced = BitConverter.ToInt32(frame, 2073 * 4);
                            Sector = BitConverter.ToInt32(frame, 2075 * 4);
                            Paired = BitConverter.ToInt32(frame, 2076 * 4) == 1;
                        }
                        long since = sinceSent.ElapsedMilliseconds;
                        if (frame != null && since >= IntervalMs && wire.MaySend && (since >= KeepAliveMs || wire.Owes || !Same(frame, sent)))
                        {
                            Net(() => wire.Send(frame));
                            Interlocked.Add(ref sentBytes, wire.LastSize);
                            sent = frame;
                            sinceSent.Restart();
                        }
                        else if (since >= IntervalMs && wire.Owes && !wire.MaySend)
                        {
                            Net(() => wire.Send(null));
                            Interlocked.Add(ref sentBytes, wire.LastSize);
                            sinceSent.Restart();
                        }

                        byte[] latest = null;
                        for (int batch = 0; batch < 48 && client.HasData; batch++)
                            Net(() => latest = wire.Receive() ?? latest);
                        if (latest != null)
                        {
                            silence.Restart();
                            game.WriteFrame(latest);
                            game.WriteQuality(wire.Ping, wire.Jitter);
                            Jitter = wire.Jitter;
                            Ping = wire.Ping;
                            if (!announced) { Connections++; game.WriteStatus(role, true); say("Linked with the other player"); announced = true; }
                        }
                        Thread.Sleep(5);
                    }
                }
                catch (PeerGone) { }
                catch (SocketException) { }
                catch (ObjectDisposedException) when (stopped) { }
                Ping = -1;
                Paired = false;
                if (announced) game.WriteStatus(role, false);
                if (otherBuild) { say("The other player has a different version of FTL Co-op. Use the same one on both PCs."); Thread.Sleep(2000); }
                else if (announced) { Drops++; say("Link lost. Reconnecting..."); }
            }
            if (!otherBuild) Thread.Sleep(250);
        }

        // Frames from another version would be misread, so compare versions first
        void Greet(Stream stream)
        {
            var hello = new byte[8];
            Buffer.BlockCopy(new[] { 0x4F435446, build }, 0, hello, 0, 8);
            stream.Write(hello, 0, 8);
            stream.ReadTimeout = SilenceMs;
            var theirs = new byte[8];
            for (int at = 0, got; at < 8; at += got)
                if ((got = stream.Read(theirs, at, 8 - at)) == 0) throw new IOException("Closed");
            stream.ReadTimeout = SilenceMs;
            if (BitConverter.ToInt32(theirs, 0) != BitConverter.ToInt32(hello, 0)) throw new IOException("Not our protocol");
            otherBuild = BitConverter.ToInt32(theirs, 4) != build;
            if (otherBuild) throw new IOException("Other version");
        }

        // The checksum is the last word, so frames that differ almost always differ there first
        static bool Same(byte[] a, byte[] b)
        {
            if (b == null) return false;
            for (int i = a.Length - 1; i >= 0; i--) if (a[i] != b[i]) return false;
            return true;
        }

        sealed class PeerGone : Exception { }

        // Network trouble means the peer is gone; it must not be mistaken for the game closing.
        static void Net(Action io)
        {
            try { io(); }
            catch (IOException) { throw new PeerGone(); }
            catch (SocketException) { throw new PeerGone(); }
        }
    }

}
