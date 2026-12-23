using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace FtlCoop
{
    sealed partial class Install
    {
        const string Previous = "FTL-Coop-PreviousMod";
        static readonly string[] Originals = { Entry, Data, "Hyperspace.dll", "xinput1_4.dll" };
        readonly Dictionary<string,string> original = new Dictionary<string,string>();
        internal bool RestoresMod { get { return original.Count != 0; } }
        internal Func<string,bool> ConfirmSource;

        // Never treat an approval for downloading dependencies as permission to
        // layer co-op over another mod. Noninteractive callers fail closed.
        void ReviewSource(string source, bool direct)
        {
            string mod = ExistingMods.Detect(source);
            if (mod != null && ConfirmSource == null)
                throw new IOException("Existing file or mod detected: " + mod + ". Confirm in setup before continuing.");
            if (direct && mod != null)
            {
                original.Clear();
                foreach (string name in Originals)
                    if (File.Exists(RootFile(name))) original.Add(name, FileDigest(RootFile(name)));
            }
            if (ConfirmSource != null && (mod != null || direct))
            {
                string backup = MigrateFrom == null ? "Only your saves and profiles will be backed up." :
                    "Saves, profiles and any replaced settings will be backed up.";
                string warning = mod != null ? ExistingMods.Warning(mod,source,direct) :
                    "Replace FTLGame.exe and ftl.dat in this Steam folder? " + backup +
                    " Restore original files by verifying FTL through Steam.\r\n\r\n" + source;
                if (direct && MigrateFrom != null)
                    warning += "\r\n\r\nMigrate from " + MigrateFrom.Target + " and remove its launcher after verification.";
                if (!ConfirmSource(warning)) throw new OperationCanceledException();
            }
        }

        // A fixed-order extension to the existing receipt. Never interpret
        // paths supplied by the receipt as destinations for restored files.
        string OriginalRecord()
        {
            return "originals|" + string.Join("|", Originals.Select(n => original.ContainsKey(n) ? original[n] : "-"));
        }

        void ReadOriginals(string line)
        {
            original.Clear();
            if (line == null)
            {
                if (Directory.Exists(RootFile(Previous))) throw new IOException("Missing mod recovery record. Keep " + Previous + " intact.");
                return;
            }
            var parts = line.Split('|');
            if (parts.Length != Originals.Length + 1 || parts[0] != "originals") throw new IOException("Invalid mod recovery record.");
            for (int i=0; i<Originals.Length; i++)
            {
                string hash = parts[i+1];
                if (i>=2 && hash=="-") continue;
                if (hash.Length != 64 || !hash.All(Uri.IsHexDigit)) throw new IOException("Invalid mod recovery hash.");
                original.Add(Originals[i],hash);
            }
            if (original[Entry]!=StockExe && original[Entry]!=Setup.RuntimeHash) throw new IOException("Unexpected original FTL executable.");
        }

        void CheckOriginals(string folder, bool backup)
        {
            InstallGuard.Safe(folder);
            foreach (string name in Originals)
            {
                string file = Path.Combine(folder,name + (backup ? ".bak" : ""));
                if (original.ContainsKey(name) ? !File.Exists(file) || FileDigest(file)!=original[name] : File.Exists(file))
                    throw new IOException("Previous mod files changed or missing. Check " + file + " before continuing.");
            }
        }

        void CommitDirect(string stage, Migration move, string snapshot)
        {
            var changes = new List<string>();
            if (RestoresMod)
            {
                string backup = Path.Combine(stage,Previous);
                Directory.CreateDirectory(backup);
                foreach (string name in original.Keys)
                    File.Copy(RootFile(name),Path.Combine(backup,name+".bak"));
                CheckOriginals(backup,true);
                changes.Add(Previous);
            }
            CheckDirect(true);
            RequireClosed();
            changes.Add(InstallGuard.DirectMarker);
            // Leave an already matching, verified runtime in place.
            changes.AddRange(DirectNames().Where(n => !original.ContainsKey(n) ||
                original[n] != FileDigest(Path.Combine(stage,n))));
            Commit(stage,changes,() => {
                VerifyDirect();
                if (move != null) move.Import(snapshot);
            });
        }

        void RestoreMod(Dictionary<string,string> installed)
        {
            string backup = RootFile(Previous);
            CheckOriginals(backup,true);
            var restore = new List<string>();
            foreach (string name in Originals.Reverse().Where(original.ContainsKey))
            {
                if (!File.Exists(RootFile(name))) { restore.Add(name); continue; }
                string hash = FileDigest(RootFile(name));
                if (hash==original[name]) continue;
                restore.Add(name);
                if (hash!=installed[name])
                    throw new IOException(name + " changed after installation. Preserve your changes before restoring " + Previous + ".");
            }
            string stage = Target+".coop-stage-"+Guid.NewGuid().ToString("N");
            Directory.CreateDirectory(stage);
            try
            {
                foreach (string name in restore)
                    File.Copy(Path.Combine(backup,name+".bak"),Path.Combine(stage,name));
                RequireClosed();
                Commit(stage,restore,() => {
                    foreach (var item in original)
                        if (FileDigest(RootFile(item.Key))!=item.Value) throw new IOException("Mod restore verification failed.");
                });
            }
            finally
            {
                if (!rollbackIncomplete && Directory.Exists(stage)) Directory.Delete(stage,true);
            }
        }

        void ClearOriginals()
        {
            string backup = RootFile(Previous);
            foreach (string name in original.Keys) File.Delete(Path.Combine(backup,name+".bak"));
            if (!Directory.EnumerateFileSystemEntries(backup).Any()) Directory.Delete(backup);
        }
    }
}
