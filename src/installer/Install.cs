using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace FtlCoop
{
    // Only fixed, compiled-in file names are ever written. No network-sourced executables.
    sealed partial class Install
    {
        internal const string Exe = "FTL Co-op.exe", Dll = "steam_api64.dll";
        const string Marker = "ftl-coop-install.txt", Source = "ftl-folder.txt";
        const string Lan9 = "7E24D428D3396E1B2AE8BA4E4C10EE67DA87B3741C190EB0F405C6D006E07539";
        const string Steam9 = "337E923DED085CC7E901EC3C807A24430BB5CD863BEE4871D2CE5B8F4BC1A1BD";
        const string Lan8 = "E9BFD01EAFDDEC64C6D061D12507FB834FA0096F05872CF6E35EAA1935F7C397";
        const string Steam8 = "4673F5F1BA5A20D19E6407EC7A42EE006E813E00BA9683BB1D903924BAF326F1";
        const string Lan7 = "8ED8A08EF34234355F70514DED354FEB8AD4A1B4F32745DBC8CACA972B45F7B2";
        const string Steam7 = "D2361E2CD22C5498EE570D498E4BE3B223EE3EF90744A304A68215FCB2F73D34";
        const string Lan6 = "37FB3C0B3395696C30734E4D05DEA3AE105BC36395C3DACD977952EBE8E0AD2B";
        const string Steam6 = "4B3C888A904664817EC6D9A6B3D3CAD8A3B4ED5C39CBF097833E9D82BD8D6DB7";
        const string Lan5 = "C40CFFFC2D74220D7BCA7DA55E52B3B2BCAFA662B3EEEE57996C31D70F88BD7C";
        const string Steam5 = "F4DE86590D54FD2D1B0427051CA4705D51D3F3F3CF0AF30C62E168A5F4CAE5B8";
        const string Lan4 = "7B9EBDF533E9E1DB6C524DEC0DF4DFE0FAAEB035166AF43B3C420AB6B48D0F97";
        const string Steam4 = "780318327CA51038854723322A1100F5FCDD2E2FF6E70367CD5C3E7F6EED9B6B";
        const string Lan3 = "A46BE16797952DB9797002FA2E907374CEF898939C1C79A11CB5062C343B2483";
        const string Steam3 = "336D19116350D07C149D2956250523FF647498B840E11A089BE1499083EBC2D2";
        const string Steam2 = "25317524997174E2AD7AE84186FBE2FA6D3CE910E9AF202E4C12B979B69ADF75";
        const string Lan2 = "47C75F548747E6D8F6CC3B1EDF3AD89D83B3D8E190C1447BFB67C85FE44AF2D3";
        readonly bool steam;
        readonly string prefix;
        readonly Dictionary<string,byte[]> payload = new Dictionary<string,byte[]>();
        internal readonly string Name;
        internal readonly string Target;
        internal string Launcher { get { return Path.Combine(Target, Exe); } }
        internal static string Edition(bool steam) { return Dependency.InstallName(steam); }

        internal static byte[] Read(string name)
        {
            using (var s = typeof(Install).Assembly.GetManifestResourceStream(name))
            using (var m = new MemoryStream())
            {
                if (s == null) throw new InvalidDataException("Missing installer resource " + name);
                s.CopyTo(m);
                return m.ToArray();
            }
        }

        static string Digest(byte[] bytes)
        {
            using (var sha = SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-", "");
        }

        static bool Same(string path, byte[] data)
        {
            return File.Exists(path) && new FileInfo(path).Length == data.Length &&
                Digest(File.ReadAllBytes(path)) == Digest(data);
        }

        internal Install(bool useSteam, string target)
        {
            steam = useSteam;
            Name = Edition(steam);
            prefix = Dependency.SavePrefix(steam);
            DirectHome = Dependency.DirectHome(steam);
            DesktopFolder = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
            ProgramsFolder = Environment.GetFolderPath(Environment.SpecialFolder.Programs);
            if (!Regex.IsMatch(target, @"^[a-zA-Z]:[\\/]")) throw new IOException("Choose a full local installation path.");
            Target = InstallGuard.Safe(target);
            var pins = Encoding.ASCII.GetString(Read("pins")).Split(new[] {'\r','\n'}, StringSplitOptions.RemoveEmptyEntries);
            foreach (var pin in pins)
            {
                var item = pin.Split('|');
                if (item.Length != 2 || Digest(Read(item[0])) != item[1])
                    throw new InvalidDataException("Damaged installer. Obtain a new copy from the host.");
            }
            payload.Add(Exe, Read(steam ? "SteamLauncher" : "LanLauncher"));
            if (steam) payload.Add(Dll, Read(Dll));
            foreach (var name in new[] { "LICENSE", "THIRD-PARTY-NOTICES.md", "PLAYTEST.txt", "SECURITY.md" })
                payload.Add(name, Read(name));
        }

        internal static void RequireClosed()
        {
            foreach (var name in new[] { "FTL Co-op", "FTLGame", "FTLGame-Coop" })
                if (Process.GetProcessesByName(name).Length > 0)
                    throw new IOException("Close FTL and quit FTL Co-op from the notification area first.");
        }

        byte[] Receipt(string source)
        {
            return Encoding.UTF8.GetBytes(Name + "\n" + Digest(Encoding.UTF8.GetBytes(source)));
        }

        static void RejectLink(string path)
        {
            if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0)
                throw new IOException("Linked files and junctions are not supported here. Choose another folder.");
        }

        internal string InstalledVersion { get; private set; }

        // Early alphas reused a file version. Compare the product release and
        // prerelease number numerically, without loading any installed code.
        static (Version, int, int)? Release(string value)
        {
            var match = Regex.Match(value ?? "", @"^(\d+\.\d+\.\d+)(?:-(alpha|beta)\.(\d+))?$");
            Version version;
            int number;
            if (!match.Success || !Version.TryParse(match.Groups[1].Value, out version)) return null;
            if (!match.Groups[2].Success) return (version, 2, 0);
            if (!int.TryParse(match.Groups[3].Value, out number)) return null;
            return (version, match.Groups[2].Value == "beta" ? 1 : 0, number);
        }

        string MaintenanceAction(string file, string fallback)
        {
            InstalledVersion = null;
            if (!File.Exists(file)) return fallback;
            RejectLink(file);
            var info = FileVersionInfo.GetVersionInfo(file);
            var installed = Release(info.ProductVersion);
            var offered = Release(Dependency.Version);
            if (info.ProductName != Name || installed == null || offered == null) return fallback;
            InstalledVersion = info.ProductVersion;
            int comparison = installed.Value.CompareTo(offered.Value);
            return comparison < 0 ? "Update" : comparison > 0 ? "Newer" : fallback;
        }

        internal static bool CanRemove(string action)
        {
            return action == "Repair" || action == "Update" || action == "Newer" || action == "Uninstall";
        }

        // Legacy releases use pinned launcher hashes. Newer ones carry a product version.
        internal string State()
        {
            InstallGuard.Safe(Target);
            if (File.Exists(Target)) throw new IOException("Choose a folder, not a file.");
            if (!Directory.Exists(Target)) return "Install";
            var entries = Directory.GetFileSystemEntries(Target);
            if (entries.Length == 0) return "Install";
            foreach (string item in entries) RejectLink(item);
            if (File.Exists(Path.Combine(Target, "backups", "restore.pending")))
                throw new IOException("Finish the pending co-op rewind before changing this installation.");
            if (!steam && File.Exists(Path.Combine(Target, Dll)))
                throw new IOException("This folder contains a Steam runtime. Choose a separate LAN folder.");
            string receipt = Path.Combine(Target, Marker);
            foreach (string file in payload.Keys.Concat(new[] { Marker, Source }))
                if (Directory.Exists(Path.Combine(Target,file))) throw new IOException("A folder conflicts with " + file + ". Choose a separate location.");
            string edition = Regex.Escape(Name);
            bool known = File.Exists(receipt) && new FileInfo(receipt).Length < 256 &&
                Regex.IsMatch(File.ReadAllText(receipt), "^" + edition + "\n[A-F0-9]{64}$");
            foreach (var game in new[] { "game", "game-2" })
            {
                string dir = Path.Combine(Target, game);
                if (File.Exists(dir)) throw new IOException("A file conflicts with the game folder.");
                if (!Directory.Exists(dir)) continue;
                foreach (string item in Directory.EnumerateFileSystemEntries(dir)) RejectLink(item);
                string save = Path.Combine(dir, Setup.SaveNameFile);
                if (File.Exists(save) && File.ReadAllText(save).Trim() != prefix + (game == "game" ? "" : "_2"))
                    throw new IOException("Another edition uses this folder. Select its matching edition or an empty folder.");
            }
            if (known && File.Exists(Launcher) && new FileInfo(Launcher).Length < 16000000)
            {
                string installed = Digest(File.ReadAllBytes(Launcher));
                if (installed == (steam ? Steam3 : Lan3) || installed == (steam ? Steam4 : Lan4) || installed == (steam ? Steam5 : Lan5) ||
                    installed == (steam ? Steam6 : Lan6) || installed == (steam ? Steam7 : Lan7) ||
                    installed == (steam ? Steam8 : Lan8) ||
                    installed == (steam ? Steam9 : Lan9)) return "Update";
            }
            if (known) return !File.Exists(Launcher) && !File.Exists(Path.Combine(Target,"game","ftl-coop-files.txt"))
                ? "Reinstall" : MaintenanceAction(Launcher, "Repair");
            if (!File.Exists(receipt) && File.Exists(Launcher) && new FileInfo(Launcher).Length < 16000000 &&
                Digest(File.ReadAllBytes(Launcher)) == (steam ? Steam2 : Lan2) &&
                File.Exists(Path.Combine(Target, "game", Setup.SaveNameFile)) &&
                File.Exists(Path.Combine(Target, "game", "ftl-coop-files.txt"))) return "Update";
            throw new IOException("Choose an empty folder or a matching FTL Co-op installation. Existing files were left alone.");
        }

        internal static Dependency CheckSource(string ftl, string target)
        {
            if (!Regex.IsMatch(ftl, @"^[a-zA-Z]:[\\/]") || !GameLocation.IsFtl(ftl))
                throw new IOException("Select your Steam FTL folder containing FTLGame.exe and ftl.dat.");
            InstallGuard.Separate(ftl, target);
            if (File.Exists(Path.Combine(ftl, Setup.SaveNameFile))) throw new IOException("Use your original Steam game as the source.");
            return Dependency.ForGame(ftl);
        }

        static void Move(string path, string next)
        {
            if (Directory.Exists(path)) Directory.Move(path, next);
            else File.Move(path, next);
        }

        // Every replacement has an inverse. The old game and any changed files remain recoverable.
        void Commit(string stage, List<string> names, Action verifyDirect = null)
        {
            // Direct updates only need temporary rollback files during the transaction.
            string previous = verifyDirect == null ? Path.Combine(Target, "previous-" + Guid.NewGuid().ToString("N"))
                : Path.Combine(stage, "rollback");
            var undo = new Stack<Action>();
            try
            {
                foreach (string name in names)
                {
                    string current = Path.Combine(Target, name), staged = Path.Combine(stage, name);
                    if (File.Exists(current) || Directory.Exists(current))
                    {
                        RejectLink(current);
                        Directory.CreateDirectory(previous);
                        string backup = Path.Combine(previous, name);
                        Move(current, backup);
                        undo.Push(() => Move(backup, current));
                    }
                    Move(staged, current);
                    undo.Push(() => Move(current, staged));
                }
                if (verifyDirect != null) verifyDirect();
            }
            catch
            {
                bool failed = false;
                while (undo.Count > 0)
                    try { undo.Pop()(); } catch { failed = true; }
                rollbackIncomplete = failed;
                if (failed) throw new IOException("Rollback incomplete. Keep both folders and recover from " + previous);
                throw;
            }
            if (!Directory.EnumerateFileSystemEntries(stage).Any()) Directory.Delete(stage);
        }

        // Mark only abandoned copies that never entered a commit or rolled back fully.
        const string Abandoned = "ftl-coop-abandoned.txt";
        bool rollbackIncomplete;

        internal string RecoveryFiles(bool clean)
        {
            RequireClosed();
            if (!CanRemove(State())) throw new IOException("Finish setup first.");
            var root = Directory.GetParent(Target);
            string label = Path.GetFileName(Target) + ".stage-";
            var lines = new List<string>();
            var ok = Same(Path.Combine(Target, "linked-version.txt"), Encoding.ASCII.GetBytes(Dependency.Version));
            foreach (string dir in Directory.GetDirectories(Target,"previous-*").Concat(
                Directory.GetDirectories(root.FullName).Where(p => p.StartsWith(Target + ".stage-", StringComparison.OrdinalIgnoreCase))))
            {
                RejectLink(dir);
                bool stage = Path.GetFileName(dir).StartsWith(label, StringComparison.OrdinalIgnoreCase);
                Guid id;
                if (!Guid.TryParseExact(Path.GetFileName(dir).Substring(stage ? label.Length : 9), "N", out id)) continue;
                var note = Path.Combine(dir, Abandoned);
                var owned = stage && File.Exists(note);
                if (owned) { RejectLink(note); owned = Same(note,Encoding.ASCII.GetBytes(Name)); }
                long size = 0;
                foreach (var part in new[] { dir, Path.Combine(dir,"game"), Path.Combine(dir,"game-2") })
                {
                    if (!Directory.Exists(part)) continue;
                    RejectLink(part);
                    foreach (string file in Directory.GetFiles(part)) { RejectLink(file); size += new FileInfo(file).Length; }
                }
                lines.Add((size / 1048576.0).ToString("0.0") + " MB  " + dir +
                    (owned && ok ? "  (staging)" : "  (keep)"));
                if (!clean || !owned || !ok) continue;
                foreach (var file in payload)
                {
                    var path = Path.Combine(dir,file.Key);
                    if (Same(path,file.Value)) File.Delete(path);
                }
                foreach (string game in new[] { "game", "game-2" })
                {
                    string path = Path.Combine(dir,game), save = game == "game" ? prefix : prefix+"_2";
                    if (File.Exists(Path.Combine(path,"ftl-coop-files.txt")) && InstallGuard.Matches(path,save))
                        InstallGuard.Remove(path,save);
                }
                if (Directory.GetFileSystemEntries(dir).Length == 1 && File.Exists(note))
                {
                    File.Delete(note);
                    Directory.Delete(dir);
                }
            }
            if (!ok) lines.Add("Cleanup unlocks after your first successful game link on this version.");
            return lines.Count == 0 ? "No retained setup files found." : string.Join(Environment.NewLine,lines);
        }

        internal void Apply(string source, string cache, Func<string,bool> consent, string expected, Action<string> report)
        {
            RequireClosed();
            if (expected == "Newer") throw new IOException("This copy is newer than setup. Use a matching or newer installer.");
            if (State() != expected) throw new IOException("The installation changed. Check the folder again.");
            string ftl = InstallGuard.Safe(source);
            Dependency patch = CheckSource(source, Target);
            string first = Path.Combine(Target, "game");
            var parts = new Parts { Script = Read("coop.lua") };
            Func<string,string,bool> intact = (folder, id) => {
                try { return Setup.Installed(folder) == parts.BuildNumber && InstallGuard.Matches(folder, id); }
                catch (IOException) { return false; }
            };
            report("Checking installed game files");
            bool sameSource = Same(Path.Combine(Target, Source), Encoding.UTF8.GetBytes(ftl));
            // Steam verification can change ftl.dat in place. A receipt only proves
            // that the installed copy is unchanged since the previous installation.
            bool refreshSource = expected == "Repair" || !sameSource;
            bool rebuild = refreshSource || !intact(first, prefix);
            string second = Path.Combine(Target, "game-2");
            bool rebuildSecond = Directory.Exists(second) && (refreshSource || !intact(second, prefix + "_2"));
            if (rebuild || rebuildSecond)
            {
                ReviewSource(ftl,false);
                long bytes = (rebuild && rebuildSecond ? 2L : 1L) * 1024 * 1024 * 1024;
                if (new DriveInfo(Path.GetPathRoot(Target)).AvailableFreeSpace < bytes)
                    throw new IOException("Allow 1 GB of free space per game copy on the destination drive.");
                bool missing = !File.Exists(Path.Combine(cache, Dependency.Hyperspace.Name)) ||
                    !File.Exists(Path.Combine(cache, patch.Name));
                if (missing && !consent(patch.Name)) throw new OperationCanceledException();
                Dependency.Prepare(parts, cache, missing, report, patch);
            }
            string stage = Target + ".stage-" + Guid.NewGuid().ToString("N");
            InstallGuard.Separate(ftl, stage);
            Directory.CreateDirectory(stage);
            rollbackIncomplete = false;
            try
            {
                var changes = new List<string>();
                if (rebuild || rebuildSecond)
                {
                    var games = new Dictionary<string,string>();
                    if (rebuild) games.Add(Path.Combine(stage,"game"), prefix);
                    if (rebuildSecond) games.Add(Path.Combine(stage,"game-2"), prefix + "_2");
                    Setup.Run(ftl, parts, games, msg => report(msg.StartsWith("Writing ") ? "Preparing the game copy" : msg));
                    foreach (var game in games)
                    {
                        string name = Path.GetFileName(game.Key);
                        string settings = Path.Combine(Target,name,"settings.ini");
                        if (File.Exists(settings)) File.Copy(settings, Path.Combine(game.Key,"settings.ini"));
                        if (!InstallGuard.Matches(game.Key,game.Value)) throw new IOException("Game copy verification failed.");
                        changes.Add(name);
                    }
                }
                report("Verifying launcher and support files");
                var files = new Dictionary<string,byte[]>(payload);
                files.Add(Source, Encoding.UTF8.GetBytes(ftl));
                files.Add(Marker, Receipt(ftl));
                foreach (var file in files)
                {
                    if (Same(Path.Combine(Target,file.Key), file.Value)) continue;
                    string path = Path.Combine(stage, file.Key);
                    File.WriteAllBytes(path, file.Value);
                    if (!Same(path,file.Value)) throw new IOException("Could not verify " + file.Key);
                    changes.Add(file.Key);
                }
                RequireClosed();
                if (State() != expected) throw new IOException("Installation changed during setup. Retry after checking the folder.");
                if (!Directory.Exists(Target)) Directory.Move(stage, Target);
                else Commit(stage, changes);
            }
            catch
            {
                if (!rollbackIncomplete && Directory.Exists(stage))
                {
                    try { File.WriteAllText(Path.Combine(stage,Abandoned),Name,Encoding.ASCII); }
                    catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { }
                }
                throw;
            }
            report("Installation verified");
        }

        internal void Open()
        {
            if (!Same(Launcher, payload[Exe]) || (steam && !Same(Path.Combine(Target,Dll),payload[Dll])))
                throw new IOException("Installed launcher files changed. Run setup again.");
            Process.Start(new ProcessStartInfo(Launcher) { WorkingDirectory = Target, UseShellExecute = false });
        }

        internal void Remove()
        {
            RequireClosed();
            if (!CanRemove(State())) throw new IOException("Only installations created by this setup can be removed here.");
            foreach (string name in new[] { "game", "game-2" })
            {
                string folder = Path.Combine(Target,name);
                if (File.Exists(Path.Combine(folder,"ftl-coop-files.txt")))
                    InstallGuard.Remove(folder, name == "game" ? prefix : prefix + "_2");
            }
            foreach (var file in payload)
            {
                string path = Path.Combine(Target,file.Key);
                if (Same(path,file.Value)) File.Delete(path);
            }
            string source = Path.Combine(Target,Source), marker = Path.Combine(Target,Marker);
            if (File.Exists(source) && new FileInfo(source).Length <= 32768 && Same(marker,Receipt(File.ReadAllText(source))))
                File.Delete(source);
            // Leave the edition identity with any remaining user files so a future reinstall can recognize them.
            if (Directory.GetFileSystemEntries(Target).Length == 1 && File.Exists(marker))
            {
                File.Delete(marker);
                Directory.Delete(Target);
            }
        }
    }
}
