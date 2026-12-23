using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace FtlCoop
{
    /// <summary>
    /// Internet play through Steam: peer-to-peer connections relayed by Steam, so no port forwarding is needed.
    /// Uses Steam's flat C API in steam_api64.dll, from the pinned Valve SDK 1.65 redistributable.
    /// Only the transport differs from the home network; what goes over it is the same.
    /// </summary>
    static class Steam
    {
#if PRIVATE_STEAM
        public static readonly bool Enabled = true;
#else
        public static readonly bool Enabled = false;
#endif
        public const uint FtlAppId = 212680;
        public static readonly uint AppId = FtlAppId;
        public const string RuntimeHash = "E6D9BAFB9A41E42FBA7B21553DB49F8719027AF3F0DEB23FF86CFC44D60E776D";

        static Steam()
        {
            using (var profile = typeof(Steam).Assembly.GetManifestResourceStream("steam-profile"))
            {
                if (profile == null || !Enabled) return;
                using (var reader = new StreamReader(profile))
                    AppId = uint.Parse(reader.ReadLine(), System.Globalization.CultureInfo.InvariantCulture);
            }
        }

        public static bool ValidRuntime(string path)
        {
            if (!Enabled || !File.Exists(path)) return false;
            using (var file = File.OpenRead(path))
            using (var hash = System.Security.Cryptography.SHA256.Create())
                return BitConverter.ToString(hash.ComputeHash(file)).Replace("-", "") == RuntimeHash;
        }
        public const int GamePort = 0, LobbyPort = 1; // Steam's virtual ports, like the two TCP ports on a home network
        public const int LocalTestPort = 47710;         // --steam-local: Steam's sockets over this PC's loopback address
        const string PresenceKey = "ftlcoop";

        static readonly object gate = new object(); // every call into Steam goes through here
        static readonly Dictionary<uint, SteamPeer> peers = new Dictionary<uint, SteamPeer>();
        static readonly Dictionary<uint, SteamListener> listeners = new Dictionary<uint, SteamListener>();
        static IntPtr sockets, utils, friends, user, apps, appUtils, module;
        static Thread pump;
        static volatile bool running;

        public static bool Running { get { return running; } }
        /// <summary>Set to see Steam's connection events.</summary>
        public static Action<string> Log { get; set; }
        public static ulong Me { get; private set; }

        /// <summary>Starts Steam's API, once. Returns null when it works, else what the player should do.</summary>
        /// <param name="dll">Where steam_api64.dll is.</param>
        public static string Start(string dll)
        {
            if (!Enabled) return "Steam networking is disabled in this build.";
            lock (gate)
            {
                if (running) return CheckAccess();
                if (!File.Exists(dll)) return "steam_api64.dll is missing in " + Path.GetDirectoryName(dll) + ".";
                try
                {
                    // Keep the verified file locked through loading. Reuse the module when switching modes.
                    using (var held = File.OpenRead(dll))
                    {
                        if (!ValidRuntime(dll)) return "Wrong Steam runtime. Repair the Steam edition with Setup.";
                        if (module == IntPtr.Zero) module = LoadLibrary(Path.GetFullPath(dll));
                        if (module == IntPtr.Zero) return "steam_api64.dll could not be loaded (error " + Marshal.GetLastWin32Error() + ").";
                    }
                }
                catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException) { return ex.Message; }
                var oldApp = Environment.GetEnvironmentVariable("SteamAppId");
                var oldGame = Environment.GetEnvironmentVariable("SteamGameId");
                bool initialized = false;
                try
                {
                    Environment.SetEnvironmentVariable("SteamAppId", AppId.ToString());
                    Environment.SetEnvironmentVariable("SteamGameId", AppId.ToString());
                    var error = new byte[1024];
                    int result = SteamAPI_InitFlat(error);
                    if (result != 0)
                    {
                        string why = Encoding.UTF8.GetString(error, 0, Math.Max(0, Array.IndexOf(error, (byte)0)));
                        return result == 2 ? "Start Steam and sign in to play over Steam." :
                            "Steam did not start" + (why == "" ? "" : ": " + why) + ". Check your Steam client and FTL license.";
                    }
                    initialized = true;
                    user = SteamAPI_SteamUser_v023();
                    apps = SteamAPI_SteamApps_v009();
                    appUtils = SteamAPI_SteamUtils_v011();
                    string problem = CheckAccess();
                    if (problem != null) return problem;

                    sockets = SteamAPI_SteamNetworkingSockets_SteamAPI_v013();
                    utils = SteamAPI_SteamNetworkingUtils_SteamAPI_v004();
                    friends = SteamAPI_SteamFriends_v018();
                    if (sockets == IntPtr.Zero || utils == IntPtr.Zero || friends == IntPtr.Zero)
                        return "Steam networking is unavailable. Update and restart Steam.";
                    Config(9, 2 << 20);
                    Config(10, 256 << 10);
                    Config(11, 4 << 20);
                    if (!SteamAPI_ISteamNetworkingUtils_SetGlobalCallback_SteamNetConnectionStatusChanged(utils, Marshal.GetFunctionPointerForDelegate(statusChanged)))
                        return "Steam could not register its networking callback.";
                    SteamAPI_ISteamNetworkingUtils_InitRelayNetworkAccess(utils);
                    joinCallback = MakeCallback();
                    SteamAPI_RegisterCallback(joinCallback, JoinRequested);
                    pump = new Thread(Pump) { IsBackground = true, Name = "Steam" };
                    running = true;
                    try { pump.Start(); }
                    catch { running = false; throw; }
                    return null;
                }
                catch (Exception e) when (e is EntryPointNotFoundException || e is DllNotFoundException || e is BadImageFormatException)
                {
                    return "Steamworks SDK 1.65 is unavailable. Run Steam edition setup again and update Steam.";
                }
                finally
                {
                    if (initialized && !running) Shutdown();
                    Environment.SetEnvironmentVariable("SteamAppId", oldApp);
                    Environment.SetEnvironmentVariable("SteamGameId", oldGame);
                }
            }
        }

        // Steam licenses are checked locally on each PC. Installation alone says nothing about entitlement.
        internal static string AccessProblem(uint expected, uint actual, bool online, ulong account, ulong previous,
            bool subscribed, Func<uint, bool> hasLicense)
        {
            if (actual != expected) return "Steam started with the wrong App ID. Check the launcher folder and restart Steam.";
            if (!online || account == 0) return "Sign in to Steam in online mode to play over Steam.";
            if (previous != 0 && account != previous) return "Steam accounts changed. Restart the launcher.";
            if (!subscribed || (expected != FtlAppId && !hasLicense(FtlAppId)))
                return "Steam could not confirm a license for FTL and this application. Check your Steam account and library.";
            return null;
        }

        static string CheckAccess()
        {
            if (user == IntPtr.Zero || apps == IntPtr.Zero || appUtils == IntPtr.Zero)
                return "Steam could not check your FTL license. Update and restart Steam.";
            ulong id = SteamAPI_ISteamUser_GetSteamID(user);
            string error = AccessProblem(AppId, SteamAPI_ISteamUtils_GetAppID(appUtils),
                SteamAPI_ISteamUser_BLoggedOn(user), id, Me, SteamAPI_ISteamApps_BIsSubscribed(apps),
                app => SteamAPI_ISteamApps_BIsSubscribedApp(apps, app));
            if (error == null) Me = id;
            return error;
        }

        static void Shutdown()
        {
            if (joinCallback != IntPtr.Zero)
            {
                SteamAPI_UnregisterCallback(joinCallback);
                Marshal.FreeHGlobal(joinCallback);
                joinCallback = IntPtr.Zero;
            }
            acceptedFriend = 0;
            Me = 0;
            sockets = utils = friends = user = apps = appUtils = IntPtr.Zero;
            SteamAPI_Shutdown();
        }

        /// <summary>Closes every Steam connection and shuts Steam's API down.</summary>
        public static void Stop()
        {
            lock (gate)
            {
                if (!running) return;
                running = false;
                foreach (var p in new List<SteamPeer>(peers.Values)) p.Closed();
                foreach (var c in peers.Keys) SteamAPI_ISteamNetworkingSockets_CloseConnection(sockets, c, 0, null, false);
                peers.Clear();
                foreach (var l in listeners.Keys) SteamAPI_ISteamNetworkingSockets_CloseListenSocket(sockets, l);
                listeners.Clear();
                SteamAPI_ISteamFriends_ClearRichPresence(friends);
                Shutdown();
            }
        }

        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate void DebugOutput(int type, IntPtr text);
        static DebugOutput debugOutput;

        /// <summary>Steam's own messages about its connections, for finding problems.</summary>
        public static void Chatty(Action<string> say, int detail = 6)
        {
            lock (gate)
            {
                debugOutput = (type, text) => say("[steam] " + Marshal.PtrToStringAnsi(text));
                SteamAPI_ISteamNetworkingUtils_SetDebugOutputFunction(utils, detail, Marshal.GetFunctionPointerForDelegate(debugOutput));
            }
        }

        /// <summary>For --steam-local: connections over the loopback address need no Steam certificate.</summary>
        public static void AllowLocalWithoutCertificate() { lock (gate) Config(23, 1); }

        static void Config(int what, int value)
        {
            SteamAPI_ISteamNetworkingUtils_SetConfigValue(utils, what, 1, IntPtr.Zero, 1, ref value); // global, int32
        }

        /// <summary>A process started with this does not get our Steam app id.</summary>
        public static void WithoutSteamId(System.Diagnostics.ProcessStartInfo start)
        {
            start.EnvironmentVariables.Remove("SteamAppId");
            start.EnvironmentVariables.Remove("SteamGameId");
        }

        // Steam's events: a connection opening, being accepted, or closing
        static void Pump()
        {
            while (running)
            {
                lock (gate)
                {
                    if (!running || Thread.CurrentThread != pump) return;
                    // Steam's networking needs its own callbacks run, such as the one bringing its certificate,
                    // so this is the ordinary dispatch, not the manual one
                    SteamAPI_RunCallbacks();
                    SteamAPI_ISteamNetworkingSockets_RunCallbacks(sockets);
                }
                Thread.Sleep(5);
            }
        }

        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate void StatusChanged(IntPtr e);
        static readonly StatusChanged statusChanged = Changed; // kept here so it is never collected

        // SteamNetConnectionStatusChangedCallback_t: the connection, then SteamNetConnectionInfo_t from byte 8
        static void Changed(IntPtr e)
        {
            uint conn = (uint)Marshal.ReadInt32(e, 0);
            ulong remote = (ulong)Marshal.ReadInt64(e, 8 + 8); // m_identityRemote: type, size, then the Steam ID
            uint socket = (uint)Marshal.ReadInt32(e, 8 + 144);
            int state = Marshal.ReadInt32(e, 8 + 176);
            if (Log != null) Log("Steam connection " + conn + ": state " + state + ", remote " + remote + ", listen socket " + socket +
                ", end " + Marshal.ReadInt32(e, 8 + 180) + " " + Marshal.PtrToStringAnsi(e + 8 + 184));
            SteamPeer peer;
            peers.TryGetValue(conn, out peer);
            if (state == 1 && peer == null) // someone connects to one of our listen sockets
            {
                SteamListener l;
                if (socket != 0 && listeners.TryGetValue(socket, out l) && l.Allows(remote) &&
                    (l.Local || (Marshal.ReadInt32(e, 8) == 16 && Marshal.ReadInt32(e, 12) == 8 &&
                        IsFriend(remote) && CheckAccess() == null)) &&
                    SteamAPI_ISteamNetworkingSockets_AcceptConnection(sockets, conn) == 1)
                    peers[conn] = new SteamPeer(conn, remote, l);
                else SteamAPI_ISteamNetworkingSockets_CloseConnection(sockets, conn, 1000, "Not allowed", false);
            }
            else if (state == 3 && peer != null) peer.Opened();
            else if ((state == 4 || state == 5) && peer != null)
            {
                peer.Closed();
                peers.Remove(conn);
                SteamAPI_ISteamNetworkingSockets_CloseConnection(sockets, conn, 0, null, false);
            }
        }

        /// <summary>Waits for connections on a virtual port, from the players <paramref name="allows"/> lets in.</summary>
        public static SteamListener Listen(int port, Func<ulong, bool> allows, Action<SteamPeer> arrived = null)
        {
            lock (gate)
            {
                if (!running) throw new IOException("Steam is not running");
                uint socket = SteamAPI_ISteamNetworkingSockets_CreateListenSocketP2P(sockets, port, 0, IntPtr.Zero);
                if (socket == 0) throw new IOException("Steam could not listen");
                return listeners[socket] = new SteamListener(socket, allows, arrived);
            }
        }

        /// <summary>Like Listen, over this PC's loopback address, to test the Steam path with two games on one PC.</summary>
        public static SteamListener ListenLocal(int port)
        {
            lock (gate)
            {
                if (!running) throw new IOException("Steam is not running");
                uint socket = SteamAPI_ISteamNetworkingSockets_CreateListenSocketIP(sockets, Loopback(port), 0, IntPtr.Zero);
                if (socket == 0) throw new IOException("Steam could not listen on port " + port);
                return listeners[socket] = new SteamListener(socket, id => true, null, true);
            }
        }

        /// <summary>Starts connecting to a player's virtual port; the result is open once Ready is true.</summary>
        public static SteamPeer Connect(ulong to, int port)
        {
            var identity = new byte[136]; // SteamNetworkingIdentity: type 16 (Steam ID), size 8, the ID
            BitConverter.GetBytes(16).CopyTo(identity, 0);
            BitConverter.GetBytes(8).CopyTo(identity, 4);
            BitConverter.GetBytes(to).CopyTo(identity, 8);
            lock (gate)
            {
                if (!running) throw new IOException("Steam is not running");
                if (!IsFriend(to)) throw new IOException("Only Steam friends can join.");
                string problem = CheckAccess();
                if (problem != null) throw new IOException(problem);
                return Opening(SteamAPI_ISteamNetworkingSockets_ConnectP2P(sockets, identity, port, 0, IntPtr.Zero), to);
            }
        }

        public static SteamPeer ConnectLocal(int port)
        {
            lock (gate)
            {
                if (!running) throw new IOException("Steam is not running");
                return Opening(SteamAPI_ISteamNetworkingSockets_ConnectByIPAddress(sockets, Loopback(port), 0, IntPtr.Zero), 0);
            }
        }

        static SteamPeer Opening(uint conn, ulong to)
        {
            if (conn == 0) throw new IOException("Steam could not connect");
            return peers[conn] = new SteamPeer(conn, to, null);
        }

        /// <summary>Connects and waits until open; null when there is no answer.</summary>
        public static SteamPeer ConnectAndWait(ulong to, int port, int timeoutMs)
        {
            var p = Connect(to, port);
            var waited = System.Diagnostics.Stopwatch.StartNew();
            while (!p.Ready && !p.IsClosed && waited.ElapsedMilliseconds < timeoutMs) Thread.Sleep(20);
            if (p.Ready) return p;
            p.Dispose();
            return null;
        }

        // SteamNetworkingIPAddr: IPv6 with IPv4 mapped into it, then the port
        static byte[] Loopback(int port)
        {
            var a = new byte[18];
            a[10] = a[11] = 0xFF;
            a[12] = 127; a[15] = 1;
            BitConverter.GetBytes((ushort)port).CopyTo(a, 16);
            return a;
        }

        internal static void Forget(SteamPeer p, bool linger)
        {
            lock (gate)
            {
                if (!peers.Remove(p.Connection) || !running) return;
                SteamAPI_ISteamNetworkingSockets_CloseConnection(sockets, p.Connection, 0, null, linger);
            }
        }

        internal static void Forget(SteamListener l)
        {
            lock (gate)
            {
                if (!listeners.Remove(l.Socket) || !running) return;
                SteamAPI_ISteamNetworkingSockets_CloseListenSocket(sockets, l.Socket);
            }
        }

        /// <summary>Sends one reliable message without waiting to fill a packet. False while Steam's buffer is full.</summary>
        internal static bool Send(uint conn, byte[] data, int offset, int count)
        {
            var pin = GCHandle.Alloc(data, GCHandleType.Pinned);
            try
            {
                int r;
                lock (gate)
                {
                    if (!running) throw new IOException("Steam stopped");
                    r = SteamAPI_ISteamNetworkingSockets_SendMessageToConnection(sockets, conn, pin.AddrOfPinnedObject() + offset, (uint)count, 8 | 1, IntPtr.Zero);
                }
                if (r == 1) return true;
                if (r == 25) return false; // k_EResultLimitExceeded
                throw new IOException("Closed");
            }
            finally { pin.Free(); }
        }

        /// <summary>Messages that have arrived on a connection, or null once it is gone.</summary>
        internal static List<byte[]> Receive(uint conn)
        {
            var got = new List<byte[]>();
            var messages = new IntPtr[32];
            lock (gate)
            {
                if (!running) return null;
                int n = SteamAPI_ISteamNetworkingSockets_ReceiveMessagesOnConnection(sockets, conn, messages, messages.Length);
                if (n < 0) return null;
                for (int i = 0; i < n; i++)
                {
                    // SteamNetworkingMessage_t: the data, then its size
                    var bytes = new byte[Marshal.ReadInt32(messages[i], 8)];
                    Marshal.Copy(Marshal.ReadIntPtr(messages[i], 0), bytes, 0, bytes.Length);
                    got.Add(bytes);
                    SteamAPI_SteamNetworkingMessage_t_Release(messages[i]);
                }
            }
            return got;
        }

        // ------------------------------------------------------------------ friends

        public sealed class Friend
        {
            public ulong Id;
            public string Name;
            public bool Hosting; // else only playing FTL, possibly hosting before Steam has told us
        }

        // GameRichPresenceJoinRequested_t, SDK 1.65. Keep the regular
        // callback pump for the networking sockets and relay certificate.
        const int JoinRequested = 337, JoinSize = 8 + 256;
        static IntPtr joinCallback;
        static ulong acceptedFriend;
        static DateTime acceptedUntil;

        internal static string InviteText(ulong host)
        {
            return "+ftlcoop_join " + host.ToString(System.Globalization.CultureInfo.InvariantCulture);
        }

        // Never interpret command-line arguments. Compare the complete,
        // NUL-terminated payload to the identity Steam supplied separately.
        internal static ulong ReadInvite(IntPtr data)
        {
            if (data == IntPtr.Zero) return 0;
            ulong sender = unchecked((ulong)Marshal.ReadInt64(data));
            if (sender == 0) return 0;
            string expected = InviteText(sender);
            for (int i=0; i<expected.Length; i++)
                if (Marshal.ReadByte(data, 8+i) != expected[i]) return 0;
            return Marshal.ReadByte(data, 8+expected.Length)==0 ? sender : 0;
        }

        [UnmanagedFunctionPointer(C)] delegate void RunJoin(IntPtr self, IntPtr data);
        [UnmanagedFunctionPointer(C)] delegate int JoinBytes(IntPtr self);
        static readonly RunJoin onJoin = (self,data) =>
        {
            // Called inside Pump under gate. No UI or Steam reentry here.
            ulong sender = ReadInvite(data);
            if (sender != 0 && sender != Me)
            {
                acceptedFriend = sender;
                acceptedUntil = DateTime.UtcNow.AddSeconds(90);
            }
        };
        static readonly JoinBytes joinBytes = self => JoinSize;

        static IntPtr MakeCallback()
        {
            // SDK CCallbackBase on Windows x64: vptr, flags, padding, ID.
            // Both Run overloads have the same first two arguments on x64.
            // The trailing three pointers form the vtable, rooted above.
            if (IntPtr.Size != 8) throw new PlatformNotSupportedException();
            var run = Marshal.GetFunctionPointerForDelegate(onJoin);
            var size = Marshal.GetFunctionPointerForDelegate(joinBytes);
            var obj = Marshal.AllocHGlobal(40);
            Marshal.WriteIntPtr(obj, IntPtr.Add(obj,16));
            Marshal.WriteInt32(obj,8,0);
            Marshal.WriteInt32(obj,12,JoinRequested);
            Marshal.WriteIntPtr(obj,16,run);
            Marshal.WriteIntPtr(obj,24,run);
            Marshal.WriteIntPtr(obj,32,size);
            return obj;
        }

        public static Friend TakeInvite()
        {
            lock (gate)
            {
                ulong sender = acceptedFriend;
                acceptedFriend = 0;
                if (!running || sender==0 || DateTime.UtcNow>=acceptedUntil || !IsFriend(sender)) return null;
                return new Friend { Id=sender, Name=Text(SteamAPI_ISteamFriends_GetFriendPersonaName(friends,sender)) };
            }
        }

        public static bool InviteFriend(ulong id)
        {
            lock (gate)
            {
                var game = new byte[32];
                return running && id!=0 && id!=Me && CheckAccess()==null && IsFriend(id)
                    && SteamAPI_ISteamFriends_GetFriendGamePlayed(friends,id,game)
                    && (BitConverter.ToUInt64(game,0)&0xffffff)==AppId
                    && SteamAPI_ISteamFriends_InviteUserToGame(friends,id,InviteText(Me));
            }
        }

        static int asked;

        /// <summary>Steam friends in FTL, the ones hosting a co-op lobby first.</summary>
        public static List<Friend> FriendsInFtl()
        {
            var found = new List<Friend>();
            var game = new byte[32];
            lock (gate)
            {
                if (!running) return found;
                bool ask = asked++ % 5 == 0;
                int count = SteamAPI_ISteamFriends_GetFriendCount(friends, 4); // k_EFriendFlagImmediate
                for (int i = 0; i < count; i++)
                {
                    ulong id = SteamAPI_ISteamFriends_GetFriendByIndex(friends, i, 4);
                    if (!SteamAPI_ISteamFriends_GetFriendGamePlayed(friends, id, game) || (BitConverter.ToUInt64(game, 0) & 0xFFFFFF) != AppId) continue;
                    if (ask) SteamAPI_ISteamFriends_RequestFriendRichPresence(friends, id);
                    found.Add(new Friend
                    {
                        Id = id,
                        Name = Text(SteamAPI_ISteamFriends_GetFriendPersonaName(friends, id)),
                        Hosting = Text(SteamAPI_ISteamFriends_GetFriendRichPresence(friends, id, PresenceKey)) == "host",
                    });
                }
            }
            found.Sort((a, b) => a.Hosting == b.Hosting ? string.Compare(a.Name, b.Name, StringComparison.CurrentCultureIgnoreCase) : a.Hosting ? -1 : 1);
            return found;
        }

        public static bool IsFriend(ulong id)
        {
            lock (gate) return running && SteamAPI_ISteamFriends_GetFriendRelationship(friends, id) == 3;
        }

        // Steam's Friends menu uses "connect". The private host flag only
        // sorts the in-game list. Empty values remove all three keys.
        internal static void WriteHostingPresence(ulong host, Action<string,string> set)
        {
            set("connect", host != 0 ? InviteText(host) : "");
            set(PresenceKey, host != 0 ? "host" : "");
            set("status", host != 0 ? "Hosting FTL co-op" : "");
        }

        public static void SetHosting(bool on)
        {
            lock (gate)
            {
                if (!running) return;
                WriteHostingPresence(on ? Me : 0, (key,value) =>
                    SteamAPI_ISteamFriends_SetRichPresence(friends,key,value));
            }
        }

        static string Text(IntPtr utf8)
        {
            if (utf8 == IntPtr.Zero) return "";
            int n = 0;
            while (Marshal.ReadByte(utf8, n) != 0) n++;
            var b = new byte[n];
            Marshal.Copy(utf8, b, 0, n);
            return Encoding.UTF8.GetString(b);
        }

        // ------------------------------------------------------------------ steam_api64.dll

        const string Dll = "steam_api64";
        const CallingConvention C = CallingConvention.Cdecl;
        [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr LoadLibrary(string path);
        [DllImport(Dll, CallingConvention = C)] static extern int SteamAPI_InitFlat(byte[] error);
        [DllImport(Dll, CallingConvention = C)] static extern void SteamAPI_Shutdown();
        [DllImport(Dll, CallingConvention = C)] static extern void SteamAPI_RunCallbacks();
        [DllImport(Dll, CallingConvention = C)] static extern void SteamAPI_RegisterCallback(IntPtr callback, int id);
        [DllImport(Dll, CallingConvention = C)] static extern void SteamAPI_UnregisterCallback(IntPtr callback);
        [DllImport(Dll, CallingConvention = C)] [return: MarshalAs(UnmanagedType.I1)] static extern bool SteamAPI_ISteamFriends_InviteUserToGame(IntPtr self, ulong id, string connect);
        [DllImport(Dll, CallingConvention = C)] static extern IntPtr SteamAPI_SteamNetworkingSockets_SteamAPI_v013();
        [DllImport(Dll, CallingConvention = C)] static extern IntPtr SteamAPI_SteamNetworkingUtils_SteamAPI_v004();
        [DllImport(Dll, CallingConvention = C)] static extern IntPtr SteamAPI_SteamFriends_v018();
        [DllImport(Dll, CallingConvention = C)] static extern IntPtr SteamAPI_SteamUser_v023();
        [DllImport(Dll, CallingConvention = C)] static extern IntPtr SteamAPI_SteamApps_v009();
        [DllImport(Dll, CallingConvention = C)] static extern IntPtr SteamAPI_SteamUtils_v011();
        [DllImport(Dll, CallingConvention = C)] static extern uint SteamAPI_ISteamUtils_GetAppID(IntPtr self);
        [DllImport(Dll, CallingConvention = C)] [return: MarshalAs(UnmanagedType.I1)] static extern bool SteamAPI_ISteamUser_BLoggedOn(IntPtr self);
        [DllImport(Dll, CallingConvention = C)] [return: MarshalAs(UnmanagedType.I1)] static extern bool SteamAPI_ISteamApps_BIsSubscribed(IntPtr self);
        [DllImport(Dll, CallingConvention = C)] [return: MarshalAs(UnmanagedType.I1)] static extern bool SteamAPI_ISteamApps_BIsSubscribedApp(IntPtr self, uint id);
        [DllImport(Dll, CallingConvention = C)] static extern ulong SteamAPI_ISteamUser_GetSteamID(IntPtr self);
        [DllImport(Dll, CallingConvention = C)] static extern void SteamAPI_ISteamNetworkingUtils_InitRelayNetworkAccess(IntPtr self);
        [DllImport(Dll, CallingConvention = C)] [return: MarshalAs(UnmanagedType.I1)] static extern bool SteamAPI_ISteamNetworkingUtils_SetConfigValue(IntPtr self, int what, int scope, IntPtr scopeObject, int type, ref int value);
        [DllImport(Dll, CallingConvention = C)] [return: MarshalAs(UnmanagedType.I1)] static extern bool SteamAPI_ISteamNetworkingUtils_SetGlobalCallback_SteamNetConnectionStatusChanged(IntPtr self, IntPtr function);
        [DllImport(Dll, CallingConvention = C)] static extern void SteamAPI_ISteamNetworkingSockets_RunCallbacks(IntPtr self);
        [DllImport(Dll, CallingConvention = C)] static extern void SteamAPI_ISteamNetworkingUtils_SetDebugOutputFunction(IntPtr self, int detail, IntPtr function);
        [DllImport(Dll, CallingConvention = C)] static extern uint SteamAPI_ISteamNetworkingSockets_CreateListenSocketP2P(IntPtr self, int port, int options, IntPtr option);
        [DllImport(Dll, CallingConvention = C)] static extern uint SteamAPI_ISteamNetworkingSockets_CreateListenSocketIP(IntPtr self, byte[] address, int options, IntPtr option);
        [DllImport(Dll, CallingConvention = C)] static extern uint SteamAPI_ISteamNetworkingSockets_ConnectP2P(IntPtr self, byte[] identity, int port, int options, IntPtr option);
        [DllImport(Dll, CallingConvention = C)] static extern uint SteamAPI_ISteamNetworkingSockets_ConnectByIPAddress(IntPtr self, byte[] address, int options, IntPtr option);
        [DllImport(Dll, CallingConvention = C)] static extern int SteamAPI_ISteamNetworkingSockets_AcceptConnection(IntPtr self, uint conn);
        [DllImport(Dll, CallingConvention = C)] [return: MarshalAs(UnmanagedType.I1)] static extern bool SteamAPI_ISteamNetworkingSockets_CloseConnection(IntPtr self, uint conn, int reason, string debug, [MarshalAs(UnmanagedType.I1)] bool linger);
        [DllImport(Dll, CallingConvention = C)] [return: MarshalAs(UnmanagedType.I1)] static extern bool SteamAPI_ISteamNetworkingSockets_CloseListenSocket(IntPtr self, uint socket);
        [DllImport(Dll, CallingConvention = C)] static extern int SteamAPI_ISteamNetworkingSockets_SendMessageToConnection(IntPtr self, uint conn, IntPtr data, uint size, int flags, IntPtr number);
        [DllImport(Dll, CallingConvention = C)] static extern int SteamAPI_ISteamNetworkingSockets_ReceiveMessagesOnConnection(IntPtr self, uint conn, IntPtr[] messages, int max);
        [DllImport(Dll, CallingConvention = C)] static extern void SteamAPI_SteamNetworkingMessage_t_Release(IntPtr message);
        [DllImport(Dll, CallingConvention = C)] static extern int SteamAPI_ISteamFriends_GetFriendCount(IntPtr self, int flags);
        [DllImport(Dll, CallingConvention = C)] static extern ulong SteamAPI_ISteamFriends_GetFriendByIndex(IntPtr self, int i, int flags);
        [DllImport(Dll, CallingConvention = C)] static extern IntPtr SteamAPI_ISteamFriends_GetFriendPersonaName(IntPtr self, ulong id);
        [DllImport(Dll, CallingConvention = C)] static extern int SteamAPI_ISteamFriends_GetFriendRelationship(IntPtr self, ulong id);
        [DllImport(Dll, CallingConvention = C)] [return: MarshalAs(UnmanagedType.I1)] static extern bool SteamAPI_ISteamFriends_GetFriendGamePlayed(IntPtr self, ulong id, byte[] info);
        [DllImport(Dll, CallingConvention = C)] static extern IntPtr SteamAPI_ISteamFriends_GetFriendRichPresence(IntPtr self, ulong id, string key);
        [DllImport(Dll, CallingConvention = C)] [return: MarshalAs(UnmanagedType.I1)] static extern bool SteamAPI_ISteamFriends_SetRichPresence(IntPtr self, string key, string value);
        [DllImport(Dll, CallingConvention = C)] static extern void SteamAPI_ISteamFriends_ClearRichPresence(IntPtr self);
        [DllImport(Dll, CallingConvention = C)] static extern void SteamAPI_ISteamFriends_RequestFriendRichPresence(IntPtr self, ulong id);
    }

    /// <summary>A listen socket on one of Steam's virtual ports.</summary>
    sealed class SteamListener : IDisposable
    {
        internal readonly uint Socket;
        internal readonly bool Local;
        readonly Func<ulong, bool> allows;
        readonly Action<SteamPeer> arrived;
        readonly Queue<SteamPeer> waiting = new Queue<SteamPeer>();

        internal SteamListener(uint socket, Func<ulong, bool> allows, Action<SteamPeer> arrived, bool local = false)
        {
            Local = local;
            Socket = socket;
            this.allows = allows;
            this.arrived = arrived;
        }

        internal bool Allows(ulong who) { return allows(who); }

        // Called on Steam's thread, holding its lock
        internal void Opened(SteamPeer p)
        {
            if (arrived != null) ThreadPool.QueueUserWorkItem(_ => arrived(p));
            else lock (waiting) waiting.Enqueue(p);
        }

        /// <summary>A connection that has opened, or null; does not wait.</summary>
        public Peer Accept()
        {
            lock (waiting)
                while (waiting.Count > 0)
                {
                    var p = waiting.Dequeue();
                    if (!p.IsClosed) return p;
                }
            return null;
        }

        public void Dispose()
        {
            Steam.Forget(this);
            lock (waiting) while (waiting.Count > 0) waiting.Dequeue().Dispose();
        }
    }

    /// <summary>One Steam connection, read and written as a stream like a TCP connection.</summary>
    sealed class SteamPeer : Peer
    {
        internal readonly uint Connection;
        /// <summary>The other player's Steam ID; 0 on a --steam-local test connection that we opened.</summary>
        public readonly ulong Remote;
        readonly SteamListener from;
        readonly SteamStream stream;
        volatile bool ready, closed;

        internal SteamPeer(uint connection, ulong remote, SteamListener from)
        {
            Connection = connection;
            Remote = remote;
            this.from = from;
            stream = new SteamStream(this);
        }

        public bool Ready { get { return ready; } }
        public bool IsClosed { get { return closed; } }
        public override Stream Stream { get { return stream; } }
        public override bool HasData { get { return stream.Fill() || closed; } }

        internal void Opened()
        {
            if (ready) return;
            ready = true;
            if (from != null) from.Opened(this);
        }

        internal void Closed() { closed = true; }

        /// <summary>Lets what was sent go out, then closes.</summary>
        public override void Dispose()
        {
            closed = true;
            Steam.Forget(this, ready);
        }

        sealed class SteamStream : Stream
        {
            const int Piece = 64 << 10;
            readonly SteamPeer peer;
            readonly Queue<byte[]> arrived = new Queue<byte[]>();
            int at; // read so far of the first message

            public SteamStream(SteamPeer peer) { this.peer = peer; }

            public override int ReadTimeout { get; set; } = Timeout.Infinite;
            public override int WriteTimeout { get; set; } = Timeout.Infinite;
            public override bool CanTimeout { get { return true; } }

            // Takes what Steam has for us; true if there is something to read
            internal bool Fill()
            {
                lock (arrived)
                {
                    if (arrived.Count > 0) return true;
                    var got = Steam.Receive(peer.Connection);
                    if (got == null) { peer.closed = true; return false; }
                    foreach (var m in got) if (m.Length > 0) arrived.Enqueue(m);
                    return arrived.Count > 0;
                }
            }

            public override int Read(byte[] buffer, int offset, int count)
            {
                var waited = System.Diagnostics.Stopwatch.StartNew();
                while (!Fill())
                {
                    if (peer.closed) return 0;
                    if (ReadTimeout != Timeout.Infinite && waited.ElapsedMilliseconds > ReadTimeout) throw new IOException("No answer");
                    Thread.Sleep(2);
                }
                lock (arrived)
                {
                    var m = arrived.Peek();
                    int n = Math.Min(count, m.Length - at);
                    Buffer.BlockCopy(m, at, buffer, offset, n);
                    at += n;
                    if (at == m.Length) { arrived.Dequeue(); at = 0; }
                    return n;
                }
            }

            public override void Write(byte[] buffer, int offset, int count)
            {
                var waited = System.Diagnostics.Stopwatch.StartNew();
                while (count > 0)
                {
                    if (peer.closed) throw new IOException("Closed");
                    int n = Math.Min(count, Piece);
                    if (!Steam.Send(peer.Connection, buffer, offset, n))
                    {
                        if (WriteTimeout != Timeout.Infinite && waited.ElapsedMilliseconds > WriteTimeout) throw new IOException("Steam's send buffer stays full");
                        Thread.Sleep(5);
                        continue;
                    }
                    waited.Restart();
                    offset += n;
                    count -= n;
                }
            }

            public override bool CanRead { get { return true; } }
            public override bool CanWrite { get { return true; } }
            public override bool CanSeek { get { return false; } }
            public override void Flush() { }
            public override long Length { get { throw new NotSupportedException(); } }
            public override long Position { get { throw new NotSupportedException(); } set { throw new NotSupportedException(); } }
            public override long Seek(long offset, SeekOrigin origin) { throw new NotSupportedException(); }
            public override void SetLength(long value) { throw new NotSupportedException(); }
        }
    }
}
