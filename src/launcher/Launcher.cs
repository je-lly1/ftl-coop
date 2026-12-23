using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;
using static FtlCoop.GameLocation;

namespace FtlCoop
{
    /// <summary>
    /// Runs the title-screen lobby and game link. The desktop window also handles
    /// setup, recovery and the optional two-window session.
    /// </summary>
    sealed partial class Launcher : Form
    {
        const string Title = "FTL Co-op", ExeName = Title + ".exe", FtlFolderFile = "ftl-folder.txt", NameFile = "player-name.txt", DifficultyFile = "difficulty.txt", NetworkFile = "network.txt";
        internal static readonly string SavePrefix = Dependency.SavePrefix(Steam.Enabled);
        static readonly string InstallName = Dependency.InstallName(Steam.Enabled);
        const int PageWidth = 960, PageHeight = 540;

        readonly string home;
        readonly float dpi;
        float scale;
        Size automaticSize;
        readonly List<Action> layout = new List<Action>();
        static readonly bool Direct = string.Equals(Path.GetFileName(Application.ExecutablePath), "FTLGame.exe", StringComparison.OrdinalIgnoreCase);
        static string GameBinary { get { return Direct ? InstallGuard.DirectGame : "FTLGame.exe"; } }
        static string Runtime { get { return Path.Combine(Application.StartupPath, "steam_api64.dll"); } }
        readonly Parts parts = new Parts { Script = Resource("coop.lua") };
        readonly List<Bridge> bridges = new List<Bridge>();
        readonly List<Process> games = new List<Process>();
        readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer { Interval = 500 };
        readonly NotifyIcon tray;
        Image backdrop;
        bool art; // the backdrop is FTL's own picture
        readonly string ownHash;

        readonly Backups backups;
        UdpClient finder, answerer;
        TcpListener listener;
        bool working, inGame, leaving, toldTray, soloStart;
        Stage page;
        TextItem status, hint;
        Action refresh; // updates what the page shows
        DateTime started;
        int ticks;
        string playerName;

        bool steamMode; // play over Steam instead of the home network; remembered in NetworkFile
        SteamListener steamDoor, steamGame; // the lobby's and the game's, while hosting over Steam
        ulong hostSteam, allySteam; // the host's Steam ID when we joined; the other player's

        // The lobby
        LobbyDoor door;
        LobbyLink link;
        byte[] invite;
        Guid reportId;
        bool awaitingGame;
        string compatible, allyCompatible, lastBackupWarning;
        Compatibility comparison;
        string contentDigest, allyDigest;
        Message waitingCheckpoint;
        SessionReport report;
        bool hosting, meReady, allyReady, allyHello;
        string allyName = "", allyHash = "", hostAddress;
        int allyBuild, ping = -1;

        List<string> allySaves = new List<string>();
        string myOffer, allyOffer, request, partner, peerTransaction;
        bool peerPending;
        int level = Rules.Normal; // the co-op difficulty, chosen by the host
        bool veterans;
        int SelectedRules { get { return Rules.Encode(level, veterans); } }
        int hostRules; // as the host chose them, when we are the guest; see Rules.Encode
        string savesNews;
        Backup chosen;

        [STAThread]
        static void Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            // Different installation directories of one edition share Continue.
            if (Direct && (!File.Exists(Path.Combine(Application.StartupPath, InstallGuard.DirectMarker)) ||
                Setup.Installed(Application.StartupPath) == 0))
            {
                MessageBox.Show("Incomplete direct installation. Run setup to uninstall and follow its recovery instructions.", Title);
                return;
            }
            if (!Direct && Setup.Installed(Path.Combine(Application.StartupPath, "game")) == 0)
            {
                Application.Run(new Launcher(args));
                return;
            }
            var sid = System.Security.Principal.WindowsIdentity.GetCurrent().User.Value;
            using (var owner = new Mutex(false, @"Local\FtlCoop-" + sid + "-" + SavePrefix))
            {
                try
                {
                    if (!owner.WaitOne(0))
                    {
                        MessageBox.Show("This edition is already open. Check the notification area.", Title);
                        return;
                    }
                }
                catch (AbandonedMutexException) { }
                try { Application.Run(new Launcher(args)); }
                finally { owner.ReleaseMutex(); }
            }
        }

        static byte[] Resource(string name)
        {
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
            using (var ms = new MemoryStream()) { s.CopyTo(ms); return ms.ToArray(); }
        }

        // Steam expands %command% to the original game path and any extra
        // arguments. Never run that path or parse its arguments as lobby commands.
        internal static bool SteamPlay(string[] args)
        {
            return Steam.Enabled && Steam.AppId == Steam.FtlAppId &&
                args.Length > 0 && args[0] == "--steam-play";
        }

        internal static bool OpenTitle(bool direct, string[] args, bool pendingRestore)
        {
            if (pendingRestore) return false;
            if (direct) return args.Length != 1 || args[0] != "--launcher";
            return args.Length == 0 || SteamPlay(args);
        }

        internal static string SteamLaunchOptions(string path)
        {
            return "\"" + path + "\" --steam-play %command%";
        }

        Launcher(string[] args)
        {
            home = Direct ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "FTL Co-op", InstallName + " Direct") : Path.GetDirectoryName(Application.ExecutablePath);
            if (Direct) Directory.CreateDirectory(home);
            Text = Title + " v" + Dependency.Version + (Steam.Enabled ? " - STEAM" : " - LAN");
            KeyPreview = true;
            KeyDown += (s, e) => { if (e.KeyCode == Keys.F9) { e.Handled = true; ReportFile(); } };
            KeyDown += (s, e) => { if (e.KeyCode == Keys.F1) { e.Handled = true; ShowNotices(); } };
            AutoScaleMode = AutoScaleMode.None;
            using (var g = Graphics.FromHwnd(IntPtr.Zero)) dpi = g.DpiX / 96f;
            FormBorderStyle = FormBorderStyle.Sizable;
            MaximizeBox = true;
            MinimumSize = SizeFromClientSize(new Size(800, 450));
            scale = OpeningScale(Screen.FromPoint(Cursor.Position).WorkingArea, dpi);
            Look.FontScale = scale / dpi;
            ClientSize = automaticSize = PageSize(scale);
            ClientSizeChanged += (s, e) => LayoutPage();
            Shown += (s, e) => FitWindow();
            ResizeEnd += (s, e) => FitWindow();
            Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            StartPosition = FormStartPosition.CenterScreen;
            Font = Look.Font(10.5f);
            BackColor = Look.Dark;
            ForeColor = Look.White;

            var program = File.ReadAllBytes(Application.ExecutablePath);
            using (var sha = SHA256.Create()) ownHash = BitConverter.ToString(sha.ComputeHash(program)).Replace("-", "");

            backups = new Backups(home, SavePrefix);
            playerName = File.Exists(Path.Combine(home, NameFile)) ? Clean(File.ReadAllText(Path.Combine(home, NameFile))) : "Player";
            LoadDifficulty();
            LoadBackdrop();

            var menu = new ContextMenuStrip();
            menu.Items.Add("Open " + Title, null, (s, e) => FromTray());
            if (!Direct && Steam.Enabled && Steam.AppId == Steam.FtlAppId && Setup.Installed(GameDir) != 0)
                menu.Items.Add("Copy FTL Steam launch options", null, (s,e) =>
                {
                    try
                    {
                        Clipboard.SetText(SteamLaunchOptions(Application.ExecutablePath));
                        tray.ShowBalloonTip(5000, Title, "Paste in Steam under FTL > Properties > General > Launch Options.", ToolTipIcon.Info);
                    }
                    catch (ExternalException) { Problem("Clipboard busy. Try copying the launch options again."); }
                });
            menu.Items.Add("Open local reports", null, (s, e) => {
                try {
                    Directory.CreateDirectory(SessionReport.Folder);
                    Process.Start("explorer.exe", "\"" + SessionReport.Folder + "\"");
                } catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException || ex is System.ComponentModel.Win32Exception) { Problem(ex.Message); }
            });
            menu.Items.Add("Save diagnostics (F9)", null, (s, e) => { FromTray(); ReportFile(); });
            menu.Items.Add("Quit", null, (s, e) => Quit());
            tray = new NotifyIcon { Icon = Icon, Text = Title, Visible = true, ContextMenuStrip = menu };
            tray.DoubleClick += (s, e) => FromTray();
            FormClosed += (s, e) => { EndMenu(); tray.Visible = false; tray.Dispose(); CloseLobby(); Steam.Stop(); };
            Resize += (s, e) => { if (WindowState == FormWindowState.Minimized && (inGame || menuGame != null)) ToTray(); };

            timer.Tick += (s, e) => Tick();
            timer.Start();
            FormClosing += OnClosing;

            if (Setup.Installed(GameDir) == 0) { ShowInstall(); return; }
            string preference = Path.Combine(home, NetworkFile);
            steamMode = Steam.Enabled && (!File.Exists(preference) || File.ReadAllText(preference).Trim() == "steam");
            backups.Refresh();
            if (!Direct && !Steam.Enabled && args.Length == 1 && args[0] == "--two-windows" && !backups.Pending)
            {
                // A preconfigured local pair never needs a LAN host scan or an invitation.
                soloStart = true;
                NewPage();
                Shown += (s, e) => {
                    if (IsOpen()) { Close(); return; }
                    if (!Windowed(GameDir) || !Windowed(SecondDir))
                    {
                        Problem("Prepare both windowed copies with Two windows in the LAN launcher first.");
                        Close();
                        return;
                    }
                    Prepare(true, () => {
                        if (!Windowed(GameDir) || !Windowed(SecondDir))
                        {
                            Problem("Set both FTL copies to windowed mode before using the two-window shortcut.");
                            Close();
                            return;
                        }
                        HostBoth();
                    });
                };
                return;
            }
            string problem = steamMode ? Steam.Start(Runtime) : null;
            ShowHome();
            steamPlay = Direct || SteamPlay(args);
            if (OpenTitle(Direct, args, backups.Pending))
            {
                Shown += (s, e) => { Hide(); Prepare(false, StartMenu); };
                return;
            }
            // Never treat Steam's command line as a lobby command during recovery.
            if (steamPlay) args = new string[0];
            if (problem != null)
            {
                Shown += (s, e) => Problem(problem + "\n\nChoose Steam to retry or Home network for LAN play.");
                return; // Do not silently turn a requested Steam host into a LAN listener.
            }

            int at = Array.IndexOf(args, "--join"), atSteam = Array.IndexOf(args, "--join-steam");
            IPAddress again;
            ulong againSteam;
            if (args.Contains("--host")) Shown += (s, e) => Prepare(false, OpenLobby);
            else if (!steamMode && at >= 0 && at + 1 < args.Length && IPAddress.TryParse(args[at + 1], out again)) Shown += (s, e) => Prepare(false, () => JoinLan(again, again.ToString()));
            else if (atSteam >= 0 && atSteam + 1 < args.Length && ulong.TryParse(args[atSteam + 1], out againSteam) && steamMode)
                Shown += (s, e) => Prepare(false, () => JoinSteam(againSteam, "the host"));
        }

        // ------------------------------------------------------------------ Steam

        bool StartSteam()
        {
            string problem = Steam.Start(Runtime);
            if (problem != null) Problem(problem);
            return problem == null;
        }

        void ChooseNetwork(bool steam)
        {
            if (working || (steam == steamMode && (!steam || Steam.Running))) return;
            if (steam && !StartSteam()) return;
            steamMode = steam;
            if (!steam && link == null && games.Count == 0) Steam.Stop();
            try { File.WriteAllText(Path.Combine(home, NetworkFile), steam ? "steam" : "lan"); }
            catch (IOException) { } // only remembered for now
            catch (UnauthorizedAccessException) { }
            ShowHome();
        }

        string GameDir { get { return Direct ? Application.StartupPath : Path.Combine(home, "game"); } }
        string SecondDir { get { return Path.Combine(home, "game-2"); } }

        void LoadBackdrop()
        {
            string saved = Path.Combine(home, FtlFolderFile);
            var places = new List<string> { Path.Combine(GameDir, "ftl.dat") };
            if (File.Exists(saved)) places.Add(Path.Combine(File.ReadAllText(saved).Trim(), "ftl.dat"));
            string found = FindFtl();
            if (found != null) places.Add(Path.Combine(found, "ftl.dat"));
            backdrop = places.Select(p => Look.Picture(p, "img/main_menus/main_base2.png")).FirstOrDefault(i => i != null);
            art = backdrop != null;
            if (!art) backdrop = Look.Stars(PageWidth, PageHeight);
        }

        static string Clean(string name)
        {
            name = new string((name ?? "").Where(c => !char.IsControl(c)).ToArray()).Trim();
            if (name.Length > 20) name = name.Substring(0, 20).Trim();
            return name == "" ? "Player" : name;
        }

        // ------------------------------------------------------------------ building blocks

        internal static float OpeningScale(Rectangle area, float dpi)
        {
            float limit = Math.Min((area.Width - 32f) / PageWidth, (area.Height - 64f) / PageHeight);
            float automatic = Math.Max(dpi, Math.Min(2f, (float)Math.Round(limit * 2.8f) / 4f));
            return Math.Max(0.25f, Math.Min(limit, automatic));
        }

        static Size PageSize(float zoom)
        {
            return new Size((int)Math.Round(PageWidth * zoom), (int)Math.Round(PageHeight * zoom));
        }

        void FitWindow()
        {
            if (WindowState != FormWindowState.Normal || page == null) return;
            FitToArea(Screen.FromControl(this).WorkingArea);
        }

        void FitToArea(Rectangle area)
        {
            // Follow monitor size until the player chooses a size by dragging or snapping.
            if (ClientSize != automaticSize) automaticSize = Size.Empty;
            var center = new Point(Left + Width / 2, Top + Height / 2);
            if (!automaticSize.IsEmpty)
                ClientSize = automaticSize = PageSize(OpeningScale(area, dpi));
            else if (Width > area.Width || Height > area.Height)
                Size = new Size(Math.Min(Width, area.Width), Math.Min(Height, area.Height));
            Location = new Point(Math.Max(area.Left, Math.Min(area.Right - Width, center.X - Width / 2)),
                Math.Max(area.Top, Math.Min(area.Bottom - Height, center.Y - Height / 2)));
        }

        Rectangle PageBounds()
        {
            var size = PageSize(scale);
            return new Rectangle((ClientSize.Width - size.Width) / 2, (ClientSize.Height - size.Height) / 2,
                size.Width, size.Height);
        }

        void LayoutPage()
        {
            if (page == null || page.IsDisposed || WindowState == FormWindowState.Minimized || ClientSize.IsEmpty) return;
            // Keep the artwork and controls in the same proportions without rebuilding the lobby.
            float next = Math.Min((float)ClientSize.Width / PageWidth, (float)ClientSize.Height / PageHeight);
            if (next <= 0) return;
            page.SuspendLayout();
            page.Zoom = scale = next;
            page.Bounds = PageBounds();
            Look.FontScale = scale / dpi;
            foreach (var resize in layout) resize();
            page.ResumeLayout();
            page.Invalidate(true);
        }

        Rectangle Place(int x, int y, int w, int h)
        {
            return new Rectangle((int)(x * scale), (int)(y * scale), (int)(w * scale), (int)(h * scale));
        }

        T DrawItem<T>(T item, int x, int y, int w, int h, float font = 0) where T : Item
        {
            Action resize = () => {
                item.Bounds = Place(x, y, w, h);
                if (item is TextItem text) text.Font = Look.Font(font);
            };
            layout.Add(resize);
            resize();
            return page.Add(item);
        }

        void NewPage()
        {
            SuspendLayout();
            if (page != null) { Controls.Remove(page); page.Dispose(); }
            if (finder != null) { finder.Close(); finder = null; }
            refresh = null;
            layout.Clear();
            page = new Stage { Bounds = PageBounds(), Backdrop = backdrop, Zoom = scale };
            Controls.Add(page);
            // FTL's picture has the big FTL letters in its top right; without it, the launcher writes them
            if (!art) Say("FTL", 636, 30, 272, 130, Look.White, 80, StringAlignment.Center);
            Say("CO-OP", 708, 176, 200, 30, Look.Yellow, 18, StringAlignment.Far);
            DrawItem(new BandItem(), 0, 506, PageWidth, PageHeight - 506);
            status = Say("", 16, 512, 390, 24, Look.White, 10);
            hint = null;
            ResumeLayout();
        }

        WindowItem Window(string title, int x, int y, int w, int h)
        {
            return DrawItem(new WindowItem { Title = title }, x, y, w, h);
        }

        TextItem Say(string text, int x, int y, int w, int h, Color color, float size = 10.5f, StringAlignment align = StringAlignment.Near)
        {
            return DrawItem(new TextItem { Text = text, Color = color, Align = align }, x, y, w, h, size);
        }

        TextItem Say(string text, int x, int y, int w, int h) { return Say(text, x, y, w, h, Look.Faint); }

        T Add<T>(T control, int x, int y, int w, int h) where T : Control
        {
            float size = control.Font.SizeInPoints / Look.FontScale;
            Action resize = () => {
                control.Font = Look.Font(size);
                control.Bounds = Place(x, y, w, h);
            };
            layout.Add(resize);
            resize();
            page.Controls.Add(control);
            return control;
        }

        FtlButton Press(string text, int x, int y, int w, int h, Action act, float size = 11)
        {
            var b = new FtlButton { Text = text, Font = Look.Font(size) };
            b.Click += (s, e) => { if (b.Enabled) act(); };
            return Add(b, x, y, w, h);
        }

        TextBox Field(string text, int x, int y, int w, string cue = null)
        {
            DrawItem(new FieldItem(), x, y, w, 28);
            var box = Add(new TextBox { Text = text, BackColor = Look.Dark, ForeColor = Look.White, BorderStyle = BorderStyle.None, Font = Look.Font(11) }, x + 7, y + 5, w - 14, 20);
            if (cue != null)
            {
                // A grey hint while empty
                if (box.IsHandleCreated) SendMessage(box.Handle, 0x1501, (IntPtr)1, cue);
                else box.HandleCreated += (s, e) => SendMessage(box.Handle, 0x1501, (IntPtr)1, cue);
            }
            return box;
        }

        [DllImport("user32", CharSet = CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr window, int message, IntPtr w, string l);

        void Problem(string text)
        {
            if (menuGame != null && !Visible) { menuNotice = text.Split('\n')[0]; return; }
            if (!Visible) FromTray();
            MessageBox.Show(this, text, Title, MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }

        void OnScreen(Action act)
        {
            try { BeginInvoke(act); } catch (InvalidOperationException) { } // the window is closed
        }

        // ------------------------------------------------------------------ installing

        void ShowNotices()
        {
            using (var dialog = new Form { Text = Title + " licenses", Width = 760, Height = 540, StartPosition = FormStartPosition.CenterParent })
            {
                var text = new TextBox { Multiline = true, ReadOnly = true, ScrollBars = ScrollBars.Vertical, Dock = DockStyle.Fill };
                text.Text = string.Join("\r\n", new[] { "LICENSE", "THIRD-PARTY-NOTICES.md" }
                    .Select(name => System.Text.Encoding.UTF8.GetString(Resource(name)).Replace("\r", "").Replace("\n", "\r\n")));
                text.Select(0, 0);
                dialog.Controls.Add(text);
                dialog.ShowDialog(this);
            }
        }

        void ShowInstall()
        {
            NewPage();
            Window("INSTALL", 540, 200, 400, 296);
            Say("Makes a separate, modded copy of your FTL for two players. Your normal FTL and its saves are not changed.", 560, 226, 360, 38);
            Say("YOUR FTL FOLDER", 560, 266, 300, 20, Look.White, 10);
            var ftl = Field(FindFtl() ?? "", 560, 286, 270);
            Press("Browse", 840, 286, 80, 28, () => Browse(ftl), 10);
            Say("INSTALL TO", 560, 320, 300, 20, Look.White, 10);
            var target = Field(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", InstallName), 560, 340, 270);
            Press("Browse", 840, 340, 80, 28, () => { if (Browse(target) && Path.GetFileName(target.Text) != InstallName) target.Text = Path.Combine(target.Text, InstallName); }, 10);
            var shortcut = Add(new FtlCheck { Text = "Put a shortcut on the desktop", Checked = true, Font = Look.Font(10.5f) }, 560, 376, 360, 26);
            ActiveControl = Press("Install", 560, 414, 170, 44, () => Install(ftl.Text.Trim(), target.Text.Trim(), shortcut.Checked), 14);
            Say("Allow 1 GB per copy.", 744, 428, 180, 20);
            Press("Licenses (F1)", 560, 510, 130, 26, ShowNotices, 9.5f);
            if (ftl.Text == "") status.Text = "FTL was not found in Steam. Choose its folder above.";
        }

        bool Browse(TextBox field)
        {
            using (var d = new FolderBrowserDialog { SelectedPath = field.Text })
            {
                if (d.ShowDialog(this) != DialogResult.OK) return false;
                field.Text = d.SelectedPath;
                return true;
            }
        }

        void Install(string ftl, string target, bool shortcut)
        {
            if (!IsFtl(ftl)) { Problem("There is no FTL in that folder. It must contain FTLGame.exe and ftl.dat."); return; }
            if (!Regex.IsMatch(target, @"^[A-Za-z]:[\\/]")) { Problem("Choose a folder to install to."); return; }
            try { InstallGuard.Destination(ftl, target, Application.ExecutablePath); }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is ArgumentException || e is NotSupportedException) { Problem(e.Message); return; }
            string runtime = Path.Combine(home, "steam_api64.dll");
            try
            {
                if (Steam.Enabled && !Steam.ValidRuntime(runtime))
                {
                    Problem("The verified Steam runtime is missing or changed. Run the matching Steam installer again.");
                    return;
                }
            }
            catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException) { Problem(ex.Message); return; }
            bool download;
            if (!ConfirmDependencies(ftl, out download)) return;
            string exe = Path.Combine(target, ExeName);
            Work(() =>
            {
                InstallGuard.Destination(ftl, target, Application.ExecutablePath);
                Dependency.Prepare(parts, Dependency.Cache, download, Report, Dependency.ForGame(ftl));
                Setup.Run(ftl, parts, new Dictionary<string, string> { { Path.Combine(target, "game"), SavePrefix } }, Report);
                File.WriteAllText(Path.Combine(target, FtlFolderFile), ftl);
                if (Steam.Enabled)
                {
                    string installed = Path.Combine(target, "steam_api64.dll");
                    File.Copy(runtime, installed, false);
                    if (!Steam.ValidRuntime(installed)) throw new IOException("Steam runtime changed during install.");
                }
                if (!string.Equals(Application.ExecutablePath, exe, StringComparison.OrdinalIgnoreCase)) File.Copy(Application.ExecutablePath, exe, false);
            }, () =>
            {
                MakeShortcut(Environment.GetFolderPath(Environment.SpecialFolder.Programs), exe);
                if (shortcut) MakeShortcut(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), exe);
                if (string.Equals(Application.ExecutablePath, exe, StringComparison.OrdinalIgnoreCase)) { LoadBackdrop(); ShowHome(); return; }
                Process.Start(new ProcessStartInfo(exe) { WorkingDirectory = target, UseShellExecute = false });
                leaving = true;
                Close();
            });
        }

        static void MakeShortcut(string folder, string exe)
        {
            try
            {
                dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"));
                var file = Path.Combine(folder, InstallName + ".lnk");
                if (File.Exists(file)) return;
                var link = shell.CreateShortcut(file);
                link.TargetPath = exe;
                link.WorkingDirectory = Path.GetDirectoryName(exe);
                link.Save();
            }
            catch (Exception e) when (e is COMException || e is UnauthorizedAccessException || e is IOException) { } // works without
        }

        // Runs something slow in the background, then the rest on the screen's thread
        void Work(Action slow, Action then)
        {
            if (working) return;
            working = true;
            foreach (Control c in page.Controls) c.Enabled = false;
            UseWaitCursor = true;
            new Thread(() =>
            {
                string problem = null;
                try { slow(); }
                catch (UnauthorizedAccessException) { problem = "Windows does not allow writing to that folder. Choose another one."; }
                catch (IOException e) { problem = e.Message; }
                catch (InvalidDataException e) { problem = e.Message; }
                catch (NotSupportedException e) { problem = e.Message; }
                catch (ArgumentException e) { problem = e.Message; }
                catch (COMException e) { problem = e.Message; }
                OnScreen(() =>
                {
                    working = false;
                    UseWaitCursor = false;
                    foreach (Control c in page.Controls) c.Enabled = true;
                    if (refresh != null) refresh();
                    if (problem != null) { status.Text = ""; Problem(problem); } else then();
                });
            }) { IsBackground = true }.Start();
        }

        void Report(string text) { OnScreen(() => { if (status != null) status.Text = text + " ..."; }); }

        // Ask once before downloading anything on the worker thread.
        bool ConfirmDependencies(string game, out bool download)
        {
            download = false;
            Dependency patch;
            try
            {
                patch = Dependency.ForGame(game);
                string mod = ExistingMods.Detect(game);
                if (mod != null && MessageBox.Show(this,ExistingMods.Warning(mod,game,false),Title,
                    MessageBoxButtons.YesNo,MessageBoxIcon.Warning,MessageBoxDefaultButton.Button2)!=DialogResult.Yes) return false;
            }
            catch (Exception e) when (e is IOException || e is InvalidDataException || e is UnauthorizedAccessException) { Problem(e.Message); return false; }
            string cache = Dependency.Cache;
            download = !File.Exists(Path.Combine(cache, Dependency.Hyperspace.Name)) ||
                       !File.Exists(Path.Combine(cache, patch.Name));
            return !download || MessageBox.Show(this,
                "Download missing files from the FTL-Hyperspace projects on GitHub? (up to 20 MB)\n\n" +
                "Hyperspace 1.23.2 (CC BY-SA 4.0) and " + patch.Name + ". " +
                "Both are checked against the expected SHA-256 before use.\n\n" +
                "For offline installation, put both files here and retry:\n" + cache,
                Title, MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes;
        }

        void Prepare(bool second, Action then)
        {
            if (second && backups.Pending) { Problem("Reconnect to your partner to finish the restore first."); return; }
            var copies = new Dictionary<string, string>();
            status.Text = "Checking installed game files ...";
            Work(() => {
                if (Direct)
                {
                    if (second || Setup.Installed(GameDir) != parts.BuildNumber || !InstallGuard.MatchesGame(GameDir, SavePrefix, true))
                        throw new IOException("The direct install changed. Uninstall with setup and follow its recovery instructions.");
                    return;
                }
                if (Setup.Installed(GameDir) != parts.BuildNumber || !InstallGuard.Matches(GameDir, SavePrefix)) copies[GameDir] = SavePrefix;
                if (second && (Setup.Installed(SecondDir) != parts.BuildNumber || !InstallGuard.Matches(SecondDir, SavePrefix + "_2"))) copies[SecondDir] = SavePrefix + "_2";
            }, () => { status.Text = ""; FinishPrepare(copies, then); });
        }

        void FinishPrepare(Dictionary<string, string> copies, Action then)
        {
            if (copies.Count == 0) { then(); return; }
            if (IsOpen()) return;
            string saved = Path.Combine(home, FtlFolderFile), ftl = File.Exists(saved) ? File.ReadAllText(saved).Trim() : "";
            if (!IsFtl(ftl)) ftl = FindFtl();
            if (ftl == null) { Problem("Your normal FTL was not found. It is needed to make the copy. Install it again in Steam."); return; }
            bool download;
            if (!ConfirmDependencies(ftl, out download)) return;
            Work(() => { Dependency.Prepare(parts, Dependency.Cache, download, Report, Dependency.ForGame(ftl)); Setup.Run(ftl, parts, copies, Report); }, () => { status.Text = ""; then(); });
        }

        // ------------------------------------------------------------------ the first page

        sealed class HostEntry
        {
            public string Label;
            public IPAddress Address;
            public ulong SteamId;
            public Action Join;
            public override string ToString() { return Label; }
        }

        void ShowHome()
        {
            NewPage();
            Window("PLAY TOGETHER", 540, 200, 400, 296);
            Say("YOUR NAME", 560, 223, 100, 20, Look.White, 10);
            var name = Field(playerName, 660, 217, 260);
            name.MaxLength = 20;
            name.TextChanged += (s, e) => Rename(name.Text);
            Press("Home network", 560, 252, 175, 26, () => ChooseNetwork(false), 10).On = !steamMode;
            if (Steam.Enabled) Press("Steam", 745, 252, 175, 26, () => ChooseNetwork(true), 10).On = steamMode;
            else Press("Licenses (F1)", 745, 252, 175, 26, ShowNotices, 10);
            ActiveControl = Press(steamMode ? "Host on Steam" : "Host a game", 560, 288, 360, 40, () => Prepare(false, OpenLobby), 15);
            Say("JOIN A GAME", 560, 336, 200, 20, Look.White, 10);
            var list = Add(new ListBox { Font = Look.Font(10), ForeColor = Look.White, BackColor = Look.Dark,
                IntegralHeight = false, BorderStyle = BorderStyle.FixedSingle }, 560, 360, 265, 94);
            menuList = list;
            Action joinSelected = () => { var entry = list.SelectedItem as HostEntry; if (entry != null) entry.Join(); };
            list.DoubleClick += (s,e) => joinSelected();
            list.KeyDown += (s,e) => { if (e.KeyCode == Keys.Enter) { e.SuppressKeyPress = true; joinSelected(); } };
            Press("Join", 832, 360, 88, 40, joinSelected, 10);
            Press("Refresh", 832, 406, 88, 40, ShowHome, 10);

            Press("Bug report (F9)", 412, 510, 134, 26, ReportFile, 9.5f);
            if (!Direct) Press("Two windows", 556, 510, 110, 26, () => Prepare(true, HostBoth), 9.5f);
            Press("Backups", 676, 510, 80, 26, () => { Directory.CreateDirectory(Path.Combine(home, "backups")); Process.Start("explorer.exe", "\"" + Path.Combine(home, "backups") + "\""); }, 9.5f);
            Press("Folder", 766, 510, 80, 26, () => Process.Start("explorer.exe", "\"" + home + "\""), 9.5f);
            Press("Remove", 856, 510, 90, 26, RemoveAll, 9.5f);
            if (steamMode) { ShowSteamFriends(list); return; }

            var hosts = new Dictionary<IPAddress, HostEntry>();
            var address = Field("", 560, 462, 250, "or type the host's address");
            Action joinTyped = () =>
            {
                string to = address.Text.Trim();
                if (to == "") { Problem("Type the address the host's window shows, for example 192.168.1.20."); return; }
                Find(to, ip => Prepare(false, () => JoinLan(ip, to)));
            };
            Press("Join", 820, 462, 100, 28, joinTyped);
            address.KeyDown += (s, e) => { if (e.KeyCode == Keys.Enter) { e.SuppressKeyPress = true; joinTyped(); } };
            status.Text = "Host or join on the same home network.";

            var shown = page;
            try
            {
                finder = Lan.FindHosts((ip, host) => OnScreen(() =>
                {
                    if (shown != page) return;
                    host = Clean(host);
                    HostEntry row;
                    if (hosts.TryGetValue(ip, out row))
                    {
                        row.Label = host + "  (" + ip + ")";
                        list.Refresh();
                        return;
                    }
                    if (hosts.Count >= 256) return;
                    hosts[ip] = new HostEntry { Address = ip, Label = host + "  (" + ip + ")", Join = () => Prepare(false, () => JoinLan(ip, host)) };
                    list.Items.Add(hosts[ip]);
                    if (list.SelectedIndex < 0) list.SelectedIndex = 0;
                }));
            }
            catch (SocketException) { status.Text = "No network. Check your connection and refresh."; }
        }

        // Friends in FTL, the ones hosting first; refreshed every two seconds by Tick
        void ShowSteamFriends(ListBox list)
        {
            if (!Steam.Running)
            {
                status.Text = "Steam offline. Retry Steam or choose Home network.";
                list.Enabled = false;
                return;
            }
            status.Text = "Host or join with a Steam friend. Keep Steam open.";
            string listed = null;
            refresh = () =>
            {
                var found = Steam.FriendsInFtl();

                string now = string.Join(",", found.Select(f => f.Id + (f.Hosting ? "+" : "-") + f.Name));
                if (now != listed)
                {
                    listed = now;
                    var previous = list.SelectedItem as HostEntry;
                    list.BeginUpdate();
                    list.Items.Clear();
                    foreach (var f in found)
                    {
                        var row = new HostEntry { Label = f.Name + (f.Hosting ? "" : "  (in FTL)"), SteamId = f.Id,
                            Join = () => Prepare(false, () => JoinSteam(f.Id, f.Name)) };
                        list.Items.Add(row);
                        if (previous != null && previous.SteamId == f.Id) list.SelectedItem = row;
                    }
                    if (previous == null && found.Count > 0) list.SelectedIndex = 0;
                    list.EndUpdate();
                }
            };
            Say("Your friend shows here once they press Host on Steam.", 560, 466, 360, 20);
            refresh();
        }

        void Rename(string text)
        {
            playerName = Clean(text);
            try { File.WriteAllText(Path.Combine(home, NameFile), playerName); }
            catch (IOException) { } // only remembered for now
            catch (UnauthorizedAccessException) { }
            if (link != null) link.Send("NAME", playerName);
        }

        // Turns a typed name or address into an address, without stopping the window
        void Find(string to, Action<IPAddress> then)
        {
            IPAddress ip;
            if (IPAddress.TryParse(to, out ip)) { then(ip); return; }
            status.Text = "Looking up " + to + " ...";
            new Thread(() =>
            {
                IPAddress found = null;
                try { found = Dns.GetHostAddresses(to).FirstOrDefault(a => a.AddressFamily == AddressFamily.InterNetwork); }
                catch (SocketException) { }
                catch (ArgumentException) { }
                OnScreen(() =>
                {
                    status.Text = "";
                    if (found == null) Problem("There is no PC called " + to + " in your network. Type the address the host's window shows, for example 192.168.1.20.");
                    else then(found);
                });
            }) { IsBackground = true }.Start();
        }

        // ------------------------------------------------------------------ the lobby

        void OpenLobby()
        {
            if (steamMode)
            {
                if (!StartSteam()) return;
                try { steamDoor = Steam.Listen(Steam.LobbyPort, Steam.IsFriend, c => OnScreen(() => Arrived(c))); }
                catch (IOException e) { Problem(e.Message); return; }
                Steam.SetHosting(true);
            }
            else
            {
                invite = Pairing.RandomBytes();
                try { door = new LobbyDoor(false, invite, c => OnScreen(() => Arrived(c))); }
                catch (SocketException) { Problem(Title + " is already hosting on this PC."); return; }
                try { answerer = Lan.AnswerQuestions(() => playerName); } catch (SocketException) { } // they can still type the address
            }
            hosting = true;
            hostSteam = 0;
            ResetAlly();
            meReady = false;
            ShowLobby();
        }

        void Arrived(Peer c)
        {
            if ((c is SteamPeer) != steamMode) { c.Dispose(); return; }
            if (link != null || !hosting || inGame)
            {
                try { var no = System.Text.Encoding.UTF8.GetBytes("BUSY\n"); c.Stream.Write(no, 0, no.Length); } catch (IOException) { }
                c.Dispose();
                return;
            }
            menuNotice = "";
            link = Connect(c);
            if (steamDoor != null) Steam.SetHosting(false);
            hostAddress = null;
            var steam = c as SteamPeer;
            allySteam = steam != null ? steam.Remote : 0;
            Hello();
            Notify(Title, "A player joined your lobby");
            if (refresh != null) refresh();
        }

        void JoinLan(IPAddress ip, string name)
        {
            using (var prompt = new Form { Text = "LAN invite from your host", ClientSize = new Size(376, 104), StartPosition = FormStartPosition.CenterParent, MaximizeBox = false, MinimizeBox = false })
            {
                var field = new TextBox { Left = 16, Top = 16, Width = 344, MaxLength = 64 };
                var ok = new Button { Left = 245, Top = 54, Width = 115, Text = "Join", DialogResult = DialogResult.OK };
                prompt.Controls.Add(field); prompt.Controls.Add(ok); prompt.AcceptButton = ok;
                if (prompt.ShowDialog(this) != DialogResult.OK) return;
                invite = Pairing.Parse(field.Text.Trim());
                if (invite == null) { Problem("Paste the 22-character invite from the host."); return; }
            }
            var key = invite;
            Join(name, () => LobbyLink.Connect(ip, key), ip.ToString(), 0,
                "Check your invite and host " + name + ". The host must have pressed Host, and " + Title + " must be allowed on the host's private network. The lobby did not connect.");
        }

        void JoinSteam(ulong id, string name)
        {
            if (!StartSteam()) return;
            Join(name, () => Steam.ConnectAndWait(id, Steam.LobbyPort, 20000), null, id,
                "No answer from " + name + " over Steam. They must have pressed Host on Steam, and you must be friends on Steam. " +
                "Both players must select Steam. Refresh the host list and try again.");
        }

        void Join(string name, Func<Peer> dial, string address, ulong steamId, string noAnswer)
        {
            int attempt = ++joinGeneration;
            joining = true;
            status.Text = "Joining " + name + " ...";
            new Thread(() =>
            {
                Peer c = null;
                try { c = dial(); }
                catch (SocketException) { }
                catch (IOException) { }
                OnScreen(() =>
                {
                    if (attempt != joinGeneration) { if (c != null) c.Dispose(); return; }
                    joining = false;
                    status.Text = "";
                    if (c == null) { Problem(noAnswer); return; }
                    if ((c is SteamPeer) != steamMode || hosting || link != null || inGame) { c.Dispose(); return; }
                    CloseLobby();
                    hosting = false;
                    ResetAlly();
                    meReady = false;
                    hostAddress = address;
                    hostSteam = allySteam = steamId;
                    link = Connect(c);
                    Hello();
                    ShowLobby();
                });
            }) { IsBackground = true }.Start();
        }

        LobbyLink Connect(Peer c)
        {
            LobbyLink made = null;
            made = new LobbyLink(c, m => OnScreen(() => { if (made == link) Heard(m); }), () => OnScreen(() => { if (made == link) Gone(); }));
            return made;
        }

        void Hello()
        {
            try
            {
                // Compare the validated copy's data and Hyperspace, alongside the mailbox version.
                var files = File.ReadAllLines(Path.Combine(GameDir,"ftl-coop-files.txt"));
                compatible = FtlCoop.Layout.Version + "/" + Dependency.Version + "/" + SavePrefix + "/" +
                    string.Join("/", files.Where(s => s.StartsWith("ftl.dat|") || s.StartsWith("Hyperspace.dll|")).OrderBy(s => s));
            }
            catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException) { link.Close(); Problem(ex.Message); return; }
            link.Send("HELLO", LobbyLink.Protocol, parts.BuildNumber, ownHash, compatible, playerName);
            link.Send("READY", meReady ? 1 : 0);
            RestoreAction(() => link.Send("CHECKPOINTS", backups.Identity, backups.Pending ? backups.Transaction[0] : "-"));
            SendSaves();
            SendRules();
        }

        void SendRules() { if (link != null && hosting) link.Send("RULES", SelectedRules); }

        void LoadDifficulty()
        {
            string file = Path.Combine(home, DifficultyFile);
            var words = File.Exists(file) ? File.ReadAllText(file).Split((char[])null, StringSplitOptions.RemoveEmptyEntries) : new string[0];
            int n;
            if (words.Length > 0 && int.TryParse(words[0], out n) && n >= Rules.Easy && n <= Rules.Hard) level = n;
            veterans = words.Length > 1 && words[1] == "1";
        }

        void ChooseDifficulty(int newLevel, bool newVeterans)
        {
            level = newLevel;
            veterans = newVeterans;
            try { File.WriteAllText(Path.Combine(home, DifficultyFile), level + " " + (veterans ? 1 : 0)); }
            catch (IOException) { } // only remembered for next time
            catch (UnauthorizedAccessException) { }
            SendRules();
            if (refresh != null) refresh();
        }

        CheckpointNotice checkpoint;
        string LatestToken { get { return backups.List().Select(b => b.Token).FirstOrDefault(); } }

        void CheckSharedSave()
        {
            if (!inGame || !SameBuild || link == null || partner == null || backups.Pending ||
                backups.Warning != null || bridges.Count != 1 || games.Count != 1 || games[0].HasExited) return;
            if (checkpoint.Changed(LatestToken, allySaves.FirstOrDefault())) bridges[0].CheckpointNotice++;
        }

        void SendSaves()
        {
            if (link == null) return;
            link.Send("SAVES", string.Join(",", backups.List().Select(b => b.Token)));
            CheckSharedSave();
        }

        void ResetAlly()
        {
            allyHello = allyReady = meReady = false;
            comparison = Compatibility.Waiting;
            waitingCheckpoint = null;
            contentDigest = allyDigest = allyCompatible = null;
            allyName = allyHash = "";
            allyBuild = 0;

            ping = -1;
            allySaves = new List<string>();
            myOffer = allyOffer = request = partner = peerTransaction = null;
            peerPending = false;
            hostRules = 0;
            allySteam = 0;
        }

        bool SameBuild { get { return allyHello && SessionInfo.Compatible(comparison, contentDigest, allyDigest); } }

        // Only a difference in the archive can take this path. Older clients
        // ignore CONTENT1 and keep their original exact-file requirement.
        void CompareArchive()
        {
            var connection = link;
            new Thread(() =>
            {
                string digest = "-";
                try
                {
                    digest = new PkgArchive(Path.Combine(GameDir, "ftl.dat")).ContentDigest();
                }
                catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException ||
                    ex is InvalidDataException || ex is ArgumentException || ex is OverflowException) { }
                OnScreen(() =>
                {
                    if (connection != link || comparison != Compatibility.Archive) return;
                    contentDigest = digest;
                    link.Send("CONTENT1", digest);
                    AcceptCheckpoint();
                    refresh?.Invoke();
                });
            }) { IsBackground = true }.Start();
        }

        bool SameProgram { get { return allyHello && allyHash == ownHash; } }

        void AcceptCheckpoint()
        {
            if (waitingCheckpoint == null || !SameBuild) return;
            var message = waitingCheckpoint;
            waitingCheckpoint = null;
            RestoreAction(() => RestoreMessage(message));
        }

        void Heard(Message m)
        {
            if (!allyHello && m.Word != "HELLO" && m.Word != "BUSY") { link.Close(); return; }
            if (m.Word == "HELLO" && (allyHello || m.Int(0) != LobbyLink.Protocol || m.Fields.Length < 5)) { link.Close(); return; }
            switch (m.Word)
            {
                case "HELLO":
                    menuNotice = "";
                    allyHello = true;
                    allyBuild = m.Int(1);
                    allyCompatible = m.Fields[3];
                    allyHash = m.Fields.Length > 2 ? m.Fields[2] : "";

                    allyName = Clean(m.Rest(4));
                    comparison = SessionInfo.Compare(compatible, allyCompatible, parts.BuildNumber, allyBuild);
                    if (comparison == Compatibility.Archive) CompareArchive();
                    break;
                case "CONTENT1":
                    if (comparison == Compatibility.Archive && allyDigest == null && m.Fields.Length == 1 &&
                        (m.Fields[0] == "-" || Regex.IsMatch(m.Fields[0], @"^[0-9A-F]{64}$")))
                    {
                        allyDigest = m.Fields[0];
                        AcceptCheckpoint();
                    }
                    break;
                case "NAME": allyName = Clean(m.Rest(0)); break;
                case "READY": allyReady = m.Int(0) == 1; break;
                case "RULES":
                    int value = m.Int(0), levelValue = value & 15;
                    if (!hosting && levelValue >= Rules.Easy && levelValue <= Rules.Hard &&
                        value == Rules.Encode(levelValue, (value & 16) != 0))
                    {
                        if (hostRules != value && meReady && !inGame) { meReady = false; link.Send("READY", 0); }
                        hostRules = value;
                    }
                    break;
                case "PING": link.Send("PONG", m.Rest(0)); break;
                case "PONG": ping = Math.Max(0, Environment.TickCount - m.Int(0)); break;
                case "SAVES": allySaves = m.Rest(0).Split(new[] { ',' }, StringSplitOptions.None).ToList(); CheckSharedSave(); break;
                case "LAUNCH":
                    // A host launch can cross a still-unanswered guest request.
                    if (!hosting && !backups.Pending) myOffer = null;
                    Guid id;
                    if (!hosting && meReady && allyReady && !inGame && !working && SameBuild && !Restoring && Guid.TryParseExact(m.Rest(0), "N", out id))
                    {
                        reportId = id;
                        LaunchGuest();
                    }
                    else if (!hosting) link.Send("STARTFAILED", m.Rest(0));
                    break;
                case "STARTFAILED":
                    if (inGame && awaitingGame && m.Rest(0) == reportId.ToString("N"))
                    {
                        EndReport(SessionEnd.PartnerFailed);
                        StopAll();
                        Problem("The other game did not start. Close any open FTL windows and retry together.");
                    }
                    break;
                case "RETRY": case "RESOLVED": case "CHECKPOINTS": case "REWIND": case "CANCEL": case "STAGED": case "COMMIT": case "RESTORED":
                    // Both sides send checkpoint identity immediately after HELLO.
                    // Hold that one message while a slower content comparison finishes.
                    if (m.Word == "CHECKPOINTS" && comparison == Compatibility.Archive && !SameBuild)
                        waitingCheckpoint = waitingCheckpoint ?? m;
                    else RestoreAction(() => RestoreMessage(m));
                    break;

                case "BYE":
                    savesNews = null;

                    break;
                case "BUSY":
                    Problem("Someone else is already in that lobby.");
                    break;
            }
            if (refresh != null) refresh();
        }

        // The other launcher left
        void Gone()
        {
            string who = allyName;
            link = null;
            ResetAlly();
            if (inGame) return; // the games stay linked by themselves
            if (hosting)
            {
                if (steamDoor != null) Steam.SetHosting(true);
                if (refresh != null) refresh();
                return;
            }

            ShowHome();
            status.Text = (who == "" ? "The host" : who) + " closed the lobby.";
        }

        void CloseLobby()
        {
            var l = link;
            link = null;
            if (l != null) l.Close();
            if (door != null) { door.Close(); door = null; }
            if (answerer != null) { answerer.Close(); answerer = null; }
            if (steamDoor != null) { steamDoor.Dispose(); steamDoor = null; Steam.SetHosting(false); }
            hosting = false;
        }

        void LeaveLobby()
        {
            if (link != null) link.Send("BYE");
            var l = link;
            link = null;
            // Lets the goodbye go out first
            if (l != null) new System.Threading.Timer(_ => l.Close(), null, 300, Timeout.Infinite);
            CloseLobby();
            ShowHome();
        }

        void ShowLobby()
        {
            NewPage();
            Window("LOBBY", 540, 200, 400, 296);
            Say("HOST", 560, 224, 60, 22, Look.Yellow, 10);
            var hostName = Say("", 616, 220, 200, 26, Look.White, 13);
            var hostState = Say("", 810, 224, 110, 22, Look.Faint, 10, StringAlignment.Far);
            Say("GUEST", 560, 258, 60, 22, Look.Yellow, 10);
            var guestName = Say("", 616, 254, 200, 26, Look.White, 13);
            var guestState = Say("", 810, 258, 110, 22, Look.Faint, 10, StringAlignment.Far);
            var line = Say("", 560, 290, 360, 40);

            if (hosting && !steamMode)
                Press("Copy private invite", 560, 331, 360, 30, () => {
                    try { Clipboard.SetText(Pairing.Code(invite)); status.Text = "Invite copied. Send it privately to your guest."; }
                    catch (ExternalException) { Problem("Clipboard busy. Please try again."); }
                }, 10);
            var ready = Press("Ready", 560, 372, 175, 46, () => { meReady = !meReady; if (link != null) link.Send("READY", meReady ? 1 : 0); refresh(); }, 14);
            FtlButton launch = hosting ? Press("Launch", 745, 372, 175, 46, Launch, 14) : null;
            var note = Say("", 560, 426, 360, 60);
            Press("Bug report (F9)", 672, 510, 134, 26, ReportFile, 9.5f);
            Press("Leave lobby", 816, 510, 130, 26, LeaveLobby, 9.5f);

            // The host chooses; the guest sees the choice
            Window("DIFFICULTY", 20, 66, 480, 150);
            var levels = new List<FtlButton>();
            for (int i = Rules.Easy; i <= Rules.Hard; i++)
            {
                int n = i;
                levels.Add(Press(Rules.Names[n], 40 + 150 * (n - 1), 84, 140, 30, () => ChooseDifficulty(n, veterans), 11));
            }
            var effect = Say("", 40, 120, 440, 50, Look.Faint, 9.5f);
            var vet = Add(new FtlCheck { Text = "Veterans: 20% when eligible, no streaks, +25% scrap", Font = Look.Font(10) }, 40, 178, 440, 26);
            vet.Click += (s, e) => { if (hosting) ChooseDifficulty(level, vet.Checked); };

            Window("SAVES", 20, 236, 480, 260);
            int offset = 0;
            var rows = new List<FtlButton>();
            var newer = Press("Newer", 294, 237, 88, 20, () => { offset = Math.Max(0,offset-5); refresh(); }, 9);
            var older = Press("Older", 390, 237, 88, 20, () => { offset += 5; refresh(); }, 9);
            for (int i = 0; i < 5; i++)
            {
                int n = i;
                var row = Press("", 40, 260 + 31 * i, 440, 28, () => { var all = backups.List(); chosen = offset+n < all.Count ? all[offset+n] : null; savesNews = null; refresh(); }, 10);
                rows.Add(row);
            }
            var savesText = Say("", 40, 418, 440, 38);
            var back = Press("Go back together", 40, 458, 200, 28, Offer, 10);
            var retry = Press("Retry restore", 260, 458, 210, 28, RetryRestore, 10);
            var agree = Press("Agree", 260, 458, 100, 28, Agree, 10);
            var no = Press("No", 370, 458, 100, 28, () => { if (link != null) link.Send("CANCEL", request); allyOffer = null; refresh(); }, 10);

            refresh = () =>
            {
                string ally = allyHello ? allyName : link != null ? "Connecting ..." : hosting ? "Waiting for a player ..." : "";
                hostName.Text = hosting ? playerName : ally;
                guestName.Text = hosting ? ally : playerName;
                hostName.Color = hosting || allyHello ? Look.White : Look.Faint;
                guestName.Color = !hosting || allyHello ? Look.White : Look.Faint;
                var mine = hosting ? hostState : guestState;
                var theirs = hosting ? guestState : hostState;
                mine.Text = meReady ? "READY" : "NOT READY";
                mine.Color = meReady ? Look.Green : Look.Faint;
                theirs.Text = !allyHello ? "" : allyReady ? "READY" : "NOT READY";
                theirs.Color = allyReady ? Look.Green : Look.Faint;

                line.Color = Look.Faint;
                if (!allyHello)
                {
                    string own = steamMode ? "" : Lan.OwnAddresses();
                    line.Text = !hosting ? "" : steamMode ? "Your Steam friend sees you under JOIN A GAME after choosing Steam." :
                        "The other player sees \"" + playerName + "\" when joining" + (own == "" ? "." : ", or can type " + own + ".");
                }
                else
                {
                    string speed = ping >= 0 ? "Ping " + ping + " ms. " : "";
                    if (SameBuild && comparison == Compatibility.Archive) line.Text = speed + "Game contents match.";
                    else if (SameProgram && SameBuild) line.Text = speed + "Same version.";
                    else if (!SameBuild)
                    {
                        line.Color = Look.Red;
                        switch (comparison)
                        {
                            case Compatibility.Archive:
                                line.Text = contentDigest == null ? "Comparing FTL data..." :
                                    allyDigest == null ? "Waiting for the other data check" : "FTL data check failed";
                                break;
                            case Compatibility.Script: line.Text = "Co-op scripts differ"; break;
                            case Compatibility.Hyperspace: line.Text = "Hyperspace files differ"; break;
                            case Compatibility.Protocol: line.Text = "Connection protocols differ"; break;
                            case Compatibility.Invalid: line.Text = "Installation details unavailable"; break;
                            default:
                                line.Text = "You: " + SessionInfo.Label(compatible) + "\nAlly: " + SessionInfo.Label(allyCompatible);
                                break;
                        }
                    }
                    else line.Text = speed + "Different launchers, matching game builds.";
                }

                ready.Enabled = SameBuild && !working && !Restoring;
                ready.On = meReady;
                ready.Text = meReady ? "Ready!" : "Ready";
                if (launch != null) launch.Enabled = allyHello && meReady && allyReady && SameBuild && !working && !Restoring;
                note.Text = !allyHello ? (hosting && !steamMode ? "Copy the invite and send it privately. Allow only private networks through the firewall." : "") :
                    !SameBuild ? SessionInfo.ActionFor(comparison, compatible, allyCompatible, contentDigest, allyDigest) :
                    Restoring ? "Finish the restore before starting a game." :
                    hosting ? (meReady && allyReady ? "Press LAUNCH to start FTL on both PCs." : "Press READY. When you are both ready, LAUNCH starts FTL on both PCs.") :
                    "Press READY. When you are both ready, the host starts FTL on both PCs.";

                int shown = hosting ? SelectedRules : hostRules, shownLevel = shown & 15;
                for (int i = 0; i < levels.Count; i++)
                {
                    levels[i].Enabled = hosting;
                    levels[i].On = shown != 0 && shownLevel == i + 1;
                    levels[i].Visible = shown != 0;
                }
                vet.Visible = shown != 0;
                vet.Enabled = hosting;
                vet.Checked = (shown & 16) != 0;
                effect.Text = shown == 0 ? (allyHello ? "" : "The host chooses how tough enemies are.") :
                    (hosting ? "" : "The host chose this. ") + Rules.Effects[shownLevel] + " Missiles and bombs charge as usual.";
                if (shownLevel == Rules.Easy) effect.Text = effect.Text.Replace(" Missiles and bombs charge as usual.", "");

                var all = backups.List();
                if (offset >= all.Count) offset = 0;
                newer.Enabled = offset > 0;
                older.Enabled = offset + rows.Count < all.Count;
                var common = all.FirstOrDefault(AllyHas);
                if (chosen != null && backups.Find(chosen.Token)?.File != chosen.File) chosen = null;
                for (int i = 0; i < rows.Count; i++)
                {
                    rows[i].Visible = i + offset < all.Count;
                    if (i + offset >= all.Count) continue;
                    var b = all[i + offset];
                    bool earlier = b.Token != null && backups.Find(b.Token) != b;
                    rows[i].Enabled = b.Token != null && !earlier;
                    rows[i].Text = (b == common ? "* " : "") + b.Label + (b.Token == null ? "   (legacy)" : earlier ? "   (earlier copy)" : allyHello && !AllyHas(b) ? "   (" + allyName + " has none)" : "");
                    rows[i].On = chosen != null && chosen.File == b.File;
                }
                bool busy = games.Any(g => !g.HasExited) || working;
                back.Enabled = chosen != null && allyHello && AllyHas(chosen) && !Restoring && !busy;
                retry.Visible = backups.Pending && allyOffer == null;
                retry.Enabled = SameBuild && partner != null && !busy;
                agree.Visible = no.Visible = allyOffer != null;
                agree.Enabled = allyOffer != null && backups.Find(allyOffer) != null && !busy;
                savesText.Color = Look.Faint;
                if (allyOffer != null)
                {
                    savesText.Color = Look.Yellow;
                    savesText.Text = allyName + " wants to restore " + (backups.Find(allyOffer)?.Label ?? "a missing save") + ".";
                }
                else if (backups.Pending || peerPending)
                {
                    savesText.Color = Look.Yellow;
                    savesText.Text = backups.Pending ? "Restore pending. Close FTL and retry with the original player." : "Waiting for the other player to finish restoring.";
                }
                else if (myOffer != null) savesText.Text = "Waiting for " + allyName + " to agree.";
                else if (savesNews != null) { savesText.Text = savesNews; savesText.Color = Look.Green; }
                else savesText.Text = backups.Summary + (common == null ? "" : "   * Latest shared save");
            };
            refresh();
        }

        bool Restoring { get { return backups.Pending || myOffer != null || allyOffer != null || peerPending; } }
        bool AllyHas(Backup b) { return partner != null && b.Token != null && allySaves.Contains(b.Token); }

        void Offer()
        {
            if (chosen == null || link == null || Restoring || !AllyHas(chosen) || IsOpen()) return;
            myOffer = chosen.Token;
            request = Guid.NewGuid().ToString("N");
            savesNews = null;
            link.Send("REWIND", request, myOffer);
            refresh();
        }

        void Agree()
        {
            if (allyOffer == null || link == null || IsOpen()) return;
            RestoreAction(() => {
                peerTransaction = request;
                backups.Stage(allyOffer, request, partner, false);
                allyOffer = null;
                link.Send("STAGED", request);
                savesNews = "Waiting for both saves to be restored.";
            });
            refresh();
        }

        void RetryRestore()
        {
            if (!backups.Pending || !SameBuild || link == null || partner == null || working || inGame || IsOpen()) return;
            RestoreAction(() => {
                var tx = backups.Transaction;
                if (tx[1] != partner || (peerTransaction != null && peerTransaction != tx[0])) { Problem("Reconnect to the original player first."); return; }
                if (tx[3] == "wait") link.Send("RETRY", tx[0]);
                else
                {
                    backups.Apply();
                    if (peerTransaction == null) { Completed(); link.Send("RESOLVED"); }
                    else link.Send("COMMIT", tx[0]);
                }
            });
            refresh();
        }

        void RestoreAction(Action action)
        {
            try { action(); }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
                if (!backups.Pending && request != null) link.Send("CANCEL", request);
                myOffer = allyOffer = null;
                Problem("Restore interrupted. Close FTL and retry with the same player. " + e.Message);
            }
        }

        void Completed()
        {
            backups.Finish();
            peerPending = false;
            myOffer = allyOffer = null;
            savesNews = "Restored. After launch, both press Continue.";
            SendSaves();
        }

        void RestoreMessage(Message m)
        {
            if (!SameBuild || link == null) return;
            string id = m.Fields.ElementAtOrDefault(0);
            if (m.Word == "CHECKPOINTS")
            {
                if (partner != null) return;
                partner = id;
                string other = m.Fields.ElementAtOrDefault(1);
                peerPending = other != "-";
                peerTransaction = peerPending ? other : null;
                if (!backups.Pending) return;
                var tx = backups.Transaction;
                if (partner != tx[1] || (peerPending && other != tx[0]))
                {
                    savesNews = "Reconnect to the original player to finish the restore.";
                    return;
                }
                if (tx[3] == "wait")
                {
                    // No durable decision means the requester never committed.
                    if (!peerPending) { backups.Finish(); link.Send("RESOLVED"); savesNews = "Restore cancelled. Continue is unchanged."; }
                    return;
                }
                if (inGame || working || IsOpen()) return;
                backups.Apply();
                if (peerPending) link.Send("COMMIT", tx[0]);
                else { Completed(); link.Send("RESOLVED"); } // responder already finished before the link closed
                return;
            }
            if (partner == null) return;
            if (m.Word == "RESOLVED") { peerPending = false; return; }
            if (m.Word == "REWIND")
            {
                string token = m.Fields.ElementAtOrDefault(1);
                if (Restoring || inGame || working || backups.Find(token) == null)
                {
                    link.Send("CANCEL", id);
                    return;
                }
                request = id;
                allyOffer = token;
                savesNews = null;
                Notify(Title, allyName + " wants to go back to an earlier save");
            }
            else if (m.Word == "STAGED" && myOffer != null && id == request && !backups.Pending)
            {
                if (inGame || working || IsOpen()) { link.Send("CANCEL", id); myOffer = null; return; }
                peerTransaction = id;
                backups.Stage(myOffer, id, partner, true);
                backups.Apply();
                link.Send("COMMIT", id);
            }
            else if (backups.Pending)
            {
                var tx = backups.Transaction;
                if (id != tx[0] || partner != tx[1]) return;
                if (m.Word == "RETRY" && tx[3] == "commit" && !inGame && !working && !IsOpen())
                {
                    backups.Apply();
                    link.Send("COMMIT", id);
                }
                else if (m.Word == "COMMIT" && tx[3] == "wait" && !inGame && !working && !IsOpen())
                {
                    backups.Apply();
                    Completed();
                    link.Send("RESTORED", id);
                }
                else if (m.Word == "RESTORED" && tx[3] == "commit") Completed();
                else if (m.Word == "CANCEL" && tx[3] == "wait") { backups.Finish(); peerPending = false; savesNews = "Restore cancelled."; }
            }
            else if (m.Word == "CANCEL" && id == request)
            {
                myOffer = allyOffer = null;
                savesNews = "Restore cancelled.";
            }
        }

        // ------------------------------------------------------------------ playing

        void Launch()
        {
            if (Restoring || link == null || !SameBuild || !meReady || !allyReady) return;
            Func<Peer> accept;
            if (allySteam != 0)
            {
                if (!StartSteam()) return;
                ulong ally = allySteam;
                try { steamGame = Steam.Listen(Steam.GamePort, id => id == ally); }
                catch (IOException e) { Problem(e.Message); return; }
                accept = steamGame.Accept;
            }
            else
            {
                TcpListener l;
                try
                {
                    l = new TcpListener(IPAddress.Any, Lan.Port) { ExclusiveAddressUse = true };
                    l.Start(1);
                }
                catch (SocketException) { Problem("The game port is in use. Close other copies of " + Title + ", then try again."); return; }
                listener = l;
                accept = TcpPeer.Accepting(l);
            }
            reportId = Guid.NewGuid();
            ShowRunning("IN GAME");
            if (StartGame(GameDir, true, accept)) link.Send("LAUNCH", reportId.ToString("N"));
        }

        void LaunchGuest()
        {
            if (hostSteam != 0 && !StartSteam()) { report = new SessionReport(reportId, parts.BuildNumber); EndReport(SessionEnd.StartFailed); link.Send("STARTFAILED", reportId.ToString("N")); return; }
            ShowRunning("IN GAME");
            if (hostSteam != 0)
            {
                ulong to = hostSteam;
                StartGame(GameDir, false, new SteamDialer(() => Steam.Connect(to, Steam.GamePort)).Try);
            }
            else StartGame(GameDir, false, TcpPeer.Dialing(hostAddress ?? link.Other.ToString(), Lan.Port));
        }

        static bool Windowed(string dir)
        {
            try
            {
                string path = Path.Combine(dir, "settings.ini");
                if (!File.Exists(path)) return false;
                var options = File.ReadAllLines(path).Select(s => s.Trim()).ToArray();
                return options.Contains("fullscreen=0") && !options.Any(s => s.StartsWith("fullscreen=") && s != "fullscreen=0")
                    && (!options.Contains("manual=1") || (options.Contains("windowed=1") && !options.Contains("windowed=0")));
            }
            catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException) { return false; }
        }

        [StructLayout(LayoutKind.Sequential)]
        struct WindowBounds { public int Left, Top, Right, Bottom; }
        [DllImport("user32")] static extern bool GetWindowRect(IntPtr h, out WindowBounds rect);
        [DllImport("user32")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int height, uint flags);

        void ArrangePair()
        {
            var screens = Screen.AllScreens.OrderByDescending(s => s.Primary).ToArray();
            for (int i = 0; i < 2; i++)
            {
                games[i].Refresh();
                IntPtr h = games[i].MainWindowHandle;
                WindowBounds r;
                if (h == IntPtr.Zero || !GetWindowRect(h,out r)) continue;
                var area = screens[i % screens.Length].WorkingArea;
                int dx = Math.Max(0,area.Width - (r.Right-r.Left));
                int dy = Math.Max(0,area.Height - (r.Bottom-r.Top));
                // Move once without resizing, changing Z order or taking focus.
                SetWindowPos(h,IntPtr.Zero,area.Left+(screens.Length==1 ? i*dx : dx/2),
                    area.Top+dy/2,0,0,0x0001 | 0x0004 | 0x0010);
            }
        }

        // Both games on this PC, mainly for trying things out
        void HostBoth()
        {
            TcpListener l;
            try
            {
                l = new TcpListener(IPAddress.Loopback, Lan.Port) { ExclusiveAddressUse = true };
                l.Start(1);
            }
            catch (SocketException) { Problem(Title + " is already hosting on this PC."); return; }
            listener = l;
            reportId = Guid.NewGuid();
            ShowRunning("TWO WINDOWS");
            hint.Text = "Start a new game in both windows. Begin with the first one that opened, which is the host.";
            if (!StartGame(GameDir, true, TcpPeer.Accepting(l))) return;
            StartGame(SecondDir, false, TcpPeer.Dialing("127.0.0.1", Lan.Port));
        }

        bool linkedFromMenu;

        void ShowRunning(string heading)
        {
            linkedFromMenu = menuGame != null && link != null;
            EndMenu();
            report = new SessionReport(reportId, parts.BuildNumber);
            checkpoint = new CheckpointNotice(LatestToken);
            awaitingGame = inGame = true;
            NewPage();
            Window(heading, 540, 200, 400, 296);
            status = Say("Starting FTL", 560, 222, 360, 30, Look.White, 14);
            hint = Say("", 560, 258, 360, 50);
            Say("IN THE GAME", 560, 314, 360, 20, Look.White, 10);
            Say("1.  Wait for \"CO-OP: connected\" at the bottom of the window.\n" +
                "2.  Both open the hangar. Match FTL difficulty and Advanced Edition.\n" +
                "3.  Host starts first, then guest. For a saved run, both press Continue.", 560, 336, 360, 110, Look.Faint, 10);
            Press("Bug report (F9)", 790, 450, 135, 34, ReportFile, 9);
            Press("Stop", 560, 450, 88, 34, () => { if (ConfirmStop()) { EndReport(SessionEnd.Stopped); StopAll(); } });
            Press("To the tray", 660, 450, 118, 34, ToTray);
            Say("This window links the two games while you play.", 16, 512, 520, 24, Look.Faint, 10);
            started = DateTime.UtcNow;
            ToTray();
        }

        bool StartGame(string dir, bool host, Func<Peer> connect)
        {
            string exe = Path.Combine(dir, GameBinary);
            var start = new ProcessStartInfo(exe) { WorkingDirectory = dir, UseShellExecute = false };
            Steam.WithoutSteamId(start); // FTL starts as it always has, whether or not we use Steam
            try { games.Add(Running(exe) ?? Process.Start(start)); }
            catch (Exception e) when (e is System.ComponentModel.Win32Exception || e is InvalidOperationException || e is IOException)
            {
                EndReport(SessionEnd.StartFailed);
                StopAll();
                Problem("FTL could not start. Close any open FTL windows and retry. " + e.Message);
                return false;
            }
            var session = report;
            var bridge = new Bridge(dir, host, parts.BuildNumber, connect, text =>
                OnScreen(() => { if (inGame && report == session && status != null) status.Text = text; }));
            if (link != null && !steamMode) bridge.Invite = invite;
            // Seed both local windows before the first peer frame arrives.
            bridge.GameBinary = GameBinary;
            bridge.Settings = host || dir == SecondDir ? SelectedRules : hostRules;
            if (linkedFromMenu) bridge.TitleOptions = 0x200 | (backups.HasSave ? 0x400 : 0);
            bridges.Add(bridge);
            new Thread(bridge.Run) { IsBackground = true }.Start();
            return true;
        }

        // The game may still be open from before
        static Process Running(string exe)
        {
            foreach (var p in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(exe)))
            {
                try { if (string.Equals(p.MainModule.FileName, exe, StringComparison.OrdinalIgnoreCase)) return p; }
                catch (System.ComponentModel.Win32Exception) { } // not ours
                catch (InvalidOperationException) { } // just closed
                p.Dispose();
            }
            return null;
        }

        // Numeric counters only. No free-form log lines, player names, identifiers, invites or file paths.
        static string DigestStatus(string digest)
        {
            return digest == null ? "unavailable" : digest == "-" ? "unreadable" : "checked";
        }

        void ReportFile()
        {
            var current = report;
            if (current == null)
            {
                current = new SessionReport(reportId, parts.BuildNumber);
                current.Finish(SessionEnd.PreLaunch, null);
            }
            var snapshot = new[] {
                "At export: " + (Steam.Enabled ? "Steam edition" : "LAN edition") +
                " / ally build " + (allyHello ? SessionInfo.Label(allyCompatible) : "unavailable") +
                " / compatible " + SameBuild + " / restore pending " + backups.Pending,
                "Local SHA-256 prefixes " + SessionInfo.Fingerprints(compatible),
                "Lobby check " + comparison + " / local script " + parts.BuildNumber +
                " / ally script " + (allyHello ? allyBuild.ToString() : "unavailable") +
                " / local content " + DigestStatus(contentDigest) + " / ally content " + DigestStatus(allyDigest)
            }.Concat(current.Lines()).ToArray();
            using (var dlg = new SaveFileDialog { Filter = "Diagnostic text|*.txt", FileName = "FTL-Coop-" + reportId.ToString("N") + ".txt" })
            {
                if (dlg.ShowDialog(this) != DialogResult.OK) return;
                try
                {
                    File.WriteAllLines(dlg.FileName, snapshot);
                }
                catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException) { Problem(ex.Message); }
            }
        }

        void Sample()
        {
            for (int i = 0; i < bridges.Count; i++)
            {
                report.Sample((int)(DateTime.UtcNow - started).TotalSeconds, bridges.Count == 2,
                    steamMode, bridges.Count == 2 ? i == 0 : hosting, bridges[i], backups.Warning != null, backups.Pending);
            }
        }

        void EndReport(SessionEnd reason, int? code = null)
        {
            if (report == null) return;
            if (inGame) Sample();
            report.Finish(reason, code);
            if (report.ProfileWarning || (reason != SessionEnd.Closed && reason != SessionEnd.Stopped))
            {
                var saved = report.Archive(SessionReport.Folder);
                Notify(Title, saved ? "Diagnostic report saved locally. Open Reports from the tray." :
                    "Could not save a report. Press F9 before launching again.");
            }
        }

        // Twice a second
        void Tick()
        {
            ticks++;
            if (menuGame != null) { TickMenu(); if (leaving || IsDisposed) return; }
            if (inGame && ticks % 2 == 0) Sample();
            if (games.Count > 0) { Watch(); if (leaving || IsDisposed) return; }
            if (ticks % 2 == 0 && link != null) link.Send("PING", Environment.TickCount);
            if (ticks % 4 == 0)
            {
                if (!backups.Pending && !working && File.Exists(Path.Combine(GameDir, "coop-version.txt")) && backups.Check()) SendSaves();
                if (backups.Warning != lastBackupWarning)
                {
                    lastBackupWarning = backups.Warning;
                    if (lastBackupWarning != null)
                    {
                        if (status != null) status.Text = lastBackupWarning;
                        tray.ShowBalloonTip(6000, Title, lastBackupWarning, ToolTipIcon.Warning);
                    }
                }
                if (refresh != null) refresh();
            }
            string now = Title + (status == null || status.Text == "" ? "" : ": " + status.Text);
            tray.Text = now.Length > 63 ? now.Substring(0, 60) + "..." : now;
        }

        void Watch()
        {
            if (games.Any(g => g.HasExited))
            {
                if (soloStart && games.Any(g => !g.HasExited) && games.Where(g => g.HasExited).All(g => g.ExitCode == 0))
                {
                    status.Text = "Close the second local game to finish.";
                    return;
                }
                bool early = DateTime.UtcNow - started < TimeSpan.FromSeconds(10);
                bool partial = games.Any(g => !g.HasExited);
                // Only the primary profile belongs to this backup store. The process has closed its handles.
                if (games[0].HasExited && !backups.Pending && backups.Check(true)) SendSaves();
                int? code = null;
                foreach (var game in games.Where(g => g.HasExited))
                {
                    try { code = game.ExitCode; if (code != 0) break; }
                    catch (Exception e) when (e is System.ComponentModel.Win32Exception || e is InvalidOperationException) { }
                }
                var reason = code.HasValue && code != 0 ? SessionEnd.GameError :
                    partial ? SessionEnd.LocalWindowClosed : early ? SessionEnd.EarlyExit : SessionEnd.Closed;
                string profileNotice = "";
                if (report != null)
                {
                    string docs = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
                    string folder = string.IsNullOrEmpty(docs) ? null : Path.Combine(docs, "My Games", "FasterThanLight");
                    if (games[0].HasExited) report.Primary = SessionReport.CheckProfile(folder, SavePrefix);
                    if (games.Count > 1 && games[1].HasExited) report.Secondary = SessionReport.CheckProfile(folder, SavePrefix + "_2");
                    if (report.ProfileWarning)
                        profileNotice = "Check your co-op profile before playing again. Primary " + report.Primary +
                            (games.Count > 1 ? ", second " + report.Secondary : "") +
                            ". Keep the profile and backup files in Documents\\My Games\\FasterThanLight. This check is separate from Continue.";
                }
                EndReport(reason, code);
                if ((directStart || soloStart) && !Visible && reason == SessionEnd.Closed && profileNotice.Length == 0 &&
                    !backups.Pending && backups.Warning == null)
                {
                    leaving = true;
                    StopAll();
                    Close();
                    return;
                }
                StopAll();
                string message = "";
                if (reason == SessionEnd.GameError)
                {
                    message = "FTL exited with code " + code + ". Keep both F9 reports. Check the latest shared save before restarting." +
                        (partial ? " Close the other local window first." : "");
                }
                else if (partial) message = "One local game closed. Close the other window before restarting.";
                else if (early) message = "FTL closed right after it started. Start Steam, then try again.";
                if (profileNotice.Length > 0) message = message.Length == 0 ? profileNotice : message + "\r\n\r\n" + profileNotice;
                if (message.Length > 0) Problem(message);
                return;
            }
            if (awaitingGame && bridges.All(b => b.Connections > 0))
            {
                awaitingGame = false;
                if (soloStart && games.Count == 2)
                {
                    try { ArrangePair(); }
                    catch (InvalidOperationException) { } // a game exited during placement
                    catch (System.ComponentModel.Win32Exception) { } // placement is optional
                }
                try
                {
                    string marker = Path.Combine(home, "linked-version.txt");
                    if (!File.Exists(marker) || ((File.GetAttributes(marker) & FileAttributes.ReparsePoint) == 0 &&
                        new FileInfo(marker).Length < 64 && Regex.IsMatch(File.ReadAllText(marker), @"^[0-9.]+-(?:alpha|beta)\.\d+$")))
                        File.WriteAllText(marker, Dependency.Version, System.Text.Encoding.ASCII);
                }
                catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException) { }
            }
            if (awaitingGame && DateTime.UtcNow - started > TimeSpan.FromSeconds(90))
            {
                EndReport(SessionEnd.LinkTimeout);
                StopAll();
                Problem("The games did not link within 90 seconds. Close any open FTL windows and retry together.");
                return;
            }
            if (!awaitingGame && bridges.Any(b => b.Ping < 0))
            {
                status.Color = Look.Red;
                status.Text = "Reconnecting...";
                hint.Text = "Stay paused. Leave both games and launchers open. Check both ships before unpausing.";
                return;
            }
            if (!awaitingGame && bridges.Count > 0)
            {
                int ms = bridges.Max(b => b.Ping), jitter = bridges.Max(b => b.Jitter);
                int warning = bridges.Max(b => b.Warning);
                status.Color = ms >= 250 || jitter >= 100 ? Look.Red : ms >= 120 || jitter >= 40 ? Look.Yellow : Look.Green;
                status.Text = "Linked, " + ms + " ms, jitter " + jitter + " ms";
                hint.Text = warning != 0 ? SessionInfo.Advice(warning) : backups.Warning ??
                    (link == null && bridges.Count == 1 ? "Lobby disconnected. Saves stay local. Rejoin the lobby after closing FTL." : "");
                return;
            }
            if (listener == null && steamGame == null && status.Text == "Waiting for the other player" && DateTime.UtcNow - started > TimeSpan.FromSeconds(30))
                hint.Text = "No answer from the host's game yet." + (hostSteam != 0 ? "" : " " + Title + " must be allowed in the firewall of the host's PC.");
        }

        bool ConfirmStop()
        {
            return games.All(g => g.HasExited) || MessageBox.Show(this, "This ends the link between the two games. FTL itself stays open. Stop?", Title,
                MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes;
        }

        void StopAll()
        {
            if (awaitingGame && link != null) link.Send("STARTFAILED", reportId.ToString("N"));
            awaitingGame = false;
            foreach (var b in bridges) b.Stop();
            bridges.Clear();
            foreach (var g in games) g.Dispose();
            games.Clear();
            if (listener != null) { listener.Stop(); listener = null; }
            if (steamGame != null) { steamGame.Dispose(); steamGame = null; }
            inGame = false;
            if (IsDisposed || leaving) return;
            // A lost lobby link must not expose a seat until the run ends.
            if (steamDoor != null && link == null) Steam.SetHosting(true);
            meReady = false;
            if (link != null) link.Send("READY", 0);
            FromTray();
            if (link != null || hosting) ShowLobby(); else ShowHome();
        }

        // ------------------------------------------------------------------ the tray

        void ToTray()
        {
            Hide();
            if (toldTray) return;
            toldTray = true;
            Notify(Title, "Still linking the games from here. Double-click to open.");
        }

        void FromTray()
        {
            Show();
            if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
            FitWindow();
            Activate();
        }

        void Notify(string title, string text)
        {
            if (Visible && WindowState != FormWindowState.Minimized && ContainsFocus) return;
            tray.ShowBalloonTip(4000, title, text, ToolTipIcon.Info);
        }

        void Quit()
        {
            if (working) return;
            if (games.Count > 0 && !ConfirmStop()) return;
            leaving = true;
            if (inGame) EndReport(SessionEnd.Stopped);
            if (link != null) link.Send("BYE");
            StopAll();
            Close();
        }

        void OnClosing(object sender, FormClosingEventArgs e)
        {
            if (leaving || e.CloseReason != CloseReason.UserClosing) return;
            if (working) { e.Cancel = true; return; } // a copy is being written
            if (games.Count > 0 || menuGame != null) { e.Cancel = true; ToTray(); return; }
            if (link != null) { link.Send("BYE"); Thread.Sleep(150); }
        }

        // Windows does not let anyone replace or delete the files of a running game
        bool IsOpen()
        {
            if (new[] { GameDir, SecondDir }.All(dir => Running(Path.Combine(dir, GameBinary)) == null)) return false;
            Problem("Close FTL first, then try again.");
            return true;
        }

        void RemoveAll()
        {
            if (Direct) { Problem("Close FTL, run setup and choose Uninstall in the Steam folder."); return; }
            if (IsOpen()) return;
            if (backups.Pending) { Problem("Finish the pending restore with your partner first."); return; }
            if (MessageBox.Show(this, "Remove the modded copy of FTL from this PC? Your normal FTL and all saves stay.", Title,
                MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
            status.Text = "Removing ...";
            Work(() =>
            {
                InstallGuard.Remove(GameDir, SavePrefix);
                InstallGuard.Remove(SecondDir, SavePrefix + "_2");
                foreach (var folder in new[] { Environment.SpecialFolder.Programs, Environment.SpecialFolder.DesktopDirectory })
                {
                    string file = Path.Combine(Environment.GetFolderPath(folder), InstallName + ".lnk");
                    if (!File.Exists(file)) continue;
                    dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"));
                    if (string.Equals((string)shell.CreateShortcut(file).TargetPath, Application.ExecutablePath, StringComparison.OrdinalIgnoreCase))
                        File.Delete(file);
                }
            }, () =>
            {
                MessageBox.Show(this, "Removed managed files. Keep backups and any personal files in\n" + home, Title);
                leaving = true;
                Close();
            });
        }
    }
}
