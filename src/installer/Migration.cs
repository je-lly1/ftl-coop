using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;

namespace FtlCoop
{
    sealed partial class Install
    {
        internal Install MigrateFrom;
        internal string DirectHome, DesktopFolder, ProgramsFolder;
        internal string MigrationNotice { get; private set; }
        const string Steam10 = "6CC9235B28F1334CF092EEE02AFF63EFDF07981F1382D93521AAAAD00E2EF43C";
        const string Lan10 = "117A71147DFD9DCE0CEBEF209C0741CB4662087460F79DFAFC62B955AA9495BB";
        const string Steam11 = "DA0990C3FDE5AD85B9CB9F880A0778595A8FBD3DA4C84BA6A5FDC5419A3C8C42";
        const string Lan11 = "D8BB9B7CE43E6903AE9A525B362705FFC3021B1087F26A89F258F401ED582098";

        const string Steam12 = "9EBDDA27E8871CF2B7F205604A4C3C017D7DD15F1EB56BB89E90EEECA76D5B57";
        const string Lan12 = "EC357BD2F565AEFFD7B523202B65114215AD083C85105B4B4D7A9EC630AF7B8D";

        // Do not rely on a product version string to authorize removing an older launcher.
        string CheckMigrationSource()
        {
            string state = State();
            string source = RootFile(Source);
            if (HasDirect || (state != "Update" && state != "Repair") || !File.Exists(Launcher) ||
                !File.Exists(source) || new FileInfo(source).Length > 32768 ||
                !Same(RootFile(Marker), Receipt(File.ReadAllText(source))))
                throw new IOException("Select an existing separate FTL Co-op installation with its original setup receipt.");
            string hash = FileDigest(Launcher);
            if (hash != (steam ? Steam10 : Lan10) && hash != (steam ? Steam11 : Lan11) &&
                hash != (steam ? Steam12 : Lan12) && hash != Digest(payload[Exe]))
                throw new IOException("Unrecognized launcher. Choose Keep both or repair the separate copy before moving it.");
            if (!InstallGuard.Matches(RootFile("game"), prefix))
                throw new IOException("The separate game files changed. Repair that copy or choose Keep both.");
            return hash;
        }

        // Only player state moves. Never import the old game archive, DLLs, source
        // path, install receipts or the successful-link flag from a previous build.
        sealed class Migration
        {
            readonly Install old, next;
            readonly string launcher;
            readonly List<Transfer> files = new List<Transfer>();
            readonly string saves;
            sealed class Transfer
            {
                internal string From, To, Hash, Before, Backup;
            }

            internal Migration(Install plan, string saveFolder, string backupRoot)
            {
                old = plan.MigrateFrom;
                next = plan;
                saves = InstallGuard.Safe(saveFolder);
                InstallGuard.Separate(old.Target, next.Target);
                foreach (string path in new[] { next.DirectHome, saves, backupRoot })
                {
                    InstallGuard.Separate(old.Target, path);
                    InstallGuard.Separate(next.Target, path);
                }
                launcher = old.CheckMigrationSource();
                CheckPending();
                Add(old.RootFile(@"game\settings.ini"), next.RootFile("settings.ini"), true);
                foreach (string file in new[] { "player-name.txt", "difficulty.txt", "network.txt" })
                    Add(old.RootFile(file), Path.Combine(next.DirectHome, file), true);

                string checkpoints = old.RootFile("backups");
                if (Directory.Exists(checkpoints))
                {
                    InstallGuard.Safe(checkpoints);
                    foreach (string path in Directory.GetFiles(checkpoints))
                    {
                        string name = Path.GetFileName(path);
                        if (name == "launcher.id" || name.EndsWith(".sav", StringComparison.OrdinalIgnoreCase) ||
                            (name.StartsWith("before-", StringComparison.OrdinalIgnoreCase) && name.EndsWith(".bak", StringComparison.OrdinalIgnoreCase)))
                            Add(path, Path.Combine(next.DirectHome, "backups", name), name == "launcher.id");
                    }
                }
                // Same edition already uses the same Documents files. Never
                // combine a different edition's campaign with an existing profile.
                if (old.prefix != next.prefix && Directory.Exists(saves)) AddCampaign();
            }

            void AddCampaign()
            {
                var suffixes = new List<string>();
                foreach (string part in new[] { "continue", "prof", "prof_backup", "continue_backup", "version" })
                    foreach (string ext in new[]{ ".sav", ".sav.bak" }) suffixes.Add(part + ext);
                if (suffixes.Any(s => File.Exists(Save(next, s))) &&
                    suffixes.Any(s => File.Exists(Save(old, s)) != File.Exists(Save(next, s))))
                    throw new IOException("This edition already has co-op saves. Choose Keep both or migrate within the original edition.");
                foreach (string suffix in suffixes) Add(Save(old,suffix), Save(next,suffix), false);
            }

            string Save(Install owner,string suffix)
            {
                return Path.Combine(saves, "hs_" + owner.prefix + "_" + suffix);
            }

            void CheckPending()
            {
                foreach (string home in new[] { old.Target, next.DirectHome })
                {
                    string folder = InstallGuard.Safe(Path.Combine(home, "backups"));
                    // Backups.Finish removes the journal but may leave restore.stage behind.
                    if (File.Exists(Path.Combine(folder,"restore.pending")))
                        throw new IOException("Finish the pending co-op rewind before migrating.");
                }
            }

            void Add(string from, string to, bool replace)
            {
                if (!File.Exists(from)) return;
                InstallGuard.Safe(Path.GetDirectoryName(to));
                if (Directory.Exists(to)) throw new IOException("A folder conflicts with " + to);
                string hash = FileDigest(from), before = File.Exists(to) ? FileDigest(to) : null;
                if (before != null && before != hash && !replace)
                    throw new IOException("Different progress already exists at " + to + ". Choose Keep both to avoid overwriting it.");
                files.Add(new Transfer { From=from, To=to, Hash=hash, Before=before });
            }

            static void Put(string source, string destination, string hash, string expected)
            {
                string dir = InstallGuard.Safe(Path.GetDirectoryName(destination));
                Directory.CreateDirectory(dir);
                string temp = Path.Combine(dir,".coop-" + Guid.NewGuid().ToString("N") + ".tmp");
                try
                {
                    File.Copy(source, temp, false);
                    if (FileDigest(temp) != hash) throw new IOException("Migration copy failed verification: " + source);
                    if (expected == null) File.Move(temp,destination);
                    else
                    {
                        if (FileDigest(destination) != expected) throw new IOException("File changed during migration: " + destination);
                        File.Replace(temp,destination,null);
                    }
                }
                finally { if (File.Exists(temp)) File.Delete(temp); }
            }

            // Called inside the direct install transaction, after validating the
            // replacement game. Undo state writes before the game rollback runs.
            internal void Import(string snapshot)
            {
                RequireClosed();
                CheckPending();
                var written = new Stack<Transfer>();
                try
                {
                    foreach (var item in files)
                    {
                        if (item.Hash == item.Before) continue;
                        if (item.Before != null)
                        {
                            item.Backup = Path.Combine(snapshot,"previous-settings",Path.GetFileName(item.To));
                            Put(item.To,item.Backup,item.Before,null);
                        }
                        Put(item.From,item.To,item.Hash,item.Before);
                        written.Push(item);
                    }
                    foreach (var item in files)
                        if (FileDigest(item.To)!=item.Hash || FileDigest(item.From)!=item.Hash)
                            throw new IOException("A file changed during migration: " + item.From);
                    CheckPending();
                }
                catch
                {
                    bool failed = false;
                    foreach (var item in written)
                    {
                        try
                        {
                            if (item.Before != null) Put(item.Backup,item.To,item.Before,item.Hash);
                            else if (FileDigest(item.To)==item.Hash) File.Delete(item.To);
                            else failed = true;
                        }
                        catch { failed = true; }
                    }
                    if (failed) throw new IOException("Some settings could not be rolled back. Keep the separate copy and check " + snapshot);
                    throw;
                }
            }

            // Retirement is deliberately last. A locked file or shortcut here
            // must never roll back an already verified and playable Steam copy.
            internal string Retire()
            {
                var warnings = new List<string>();
                try
                {
                    RequireClosed();
                    CheckPending();
                    if (old.CheckMigrationSource() != launcher) throw new IOException("The old installation changed.");
                    foreach (string folder in new[] { next.DesktopFolder, next.ProgramsFolder })
                    {
                        if (string.IsNullOrEmpty(folder)) continue;
                        try { RemoveShortcut(folder); }
                        catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is COMException)
                        { warnings.Add("Check the old shortcut in " + folder); }
                    }
                    InstallGuard.Remove(old.RootFile("game"),old.prefix);
                    if (FileDigest(old.Launcher)==launcher) File.Delete(old.Launcher);
                    foreach (var entry in old.payload)
                    {
                        string file = old.RootFile(entry.Key);
                        if (entry.Key != Exe && Same(file,entry.Value)) File.Delete(file);
                    }
                    // The edition marker lets Setup reinstall into the remaining
                    // folder without treating personal files as a new install.
                    if (Same(old.RootFile(Marker),old.Receipt(File.ReadAllText(old.RootFile(Source)))))
                        File.Delete(old.RootFile(Source));
                }
                catch (Exception e)
                {
                    warnings.Add("Steam installation verified. Check leftover files in " + old.Target + ". " + e.Message);
                }
                return string.Join(Environment.NewLine,warnings);
            }

            void RemoveShortcut(string folder)
            {
                string path = Path.Combine(InstallGuard.Safe(folder), old.Name + ".lnk");
                if (!File.Exists(path)) return;
                RejectLink(path);
                dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell",true));
                dynamic link = shell.CreateShortcut(path);
                if (string.Equals((string)link.TargetPath, old.Launcher, StringComparison.OrdinalIgnoreCase))
                    File.Delete(path);
            }
        }
    }
}
