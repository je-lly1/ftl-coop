using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;

namespace FtlCoop
{
    sealed partial class Install
    {
        const string StockData = "D7C4744F91F96303C0342B30C2DCB63843050E0F489426200C683D02FB8ABC7D";
        const string StockExe = "216AB7EC04AF5C9C5D09C9C449D409A4CF0501E6C09C8CF252F650D5674D634C";
        const string Entry = "FTLGame.exe", Data = "ftl.dat";
        static readonly string[] Added = { InstallGuard.DirectGame, "Hyperspace.dll", "xinput1_4.dll",
            "ftl-coop-files.txt", "coop-version.txt", "save-name.txt", "FTL-Coop-LICENSE.txt",
            "FTL-Coop-NOTICES.md", "FTL-Coop-PLAYTEST.txt", "FTL-Coop-SECURITY.md" };
        string RootFile(string name) { return Path.Combine(Target, name); }
        string[] DirectNames()
        {
            return Added.Concat(steam ? new[] { Dll } : new string[0]).Concat(new[] { Data, Entry }).ToArray();
        }
        static string FileDigest(string path)
        {
            RejectLink(path);
            using (var sha = SHA256.Create())
            using (var stream = File.OpenRead(path))
                return BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "");
        }

        internal static string Saves {
            get {
                var docs = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
                if (string.IsNullOrEmpty(docs)) throw new IOException("Cannot locate Documents for FTL save backup.");
                return Path.Combine(docs,"My Games","FasterThanLight");
            }
        }
        internal static string SaveBackups {
            get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"FTL Co-op","Save backups"); }
        }

        internal static string Snapshot(string source, string destination)
        {
            string[] entries;
            try { entries = Directory.GetFiles(source); }
            catch (DirectoryNotFoundException) { return null; }
            var files = entries.Where(p => p.EndsWith(".sav",StringComparison.OrdinalIgnoreCase) ||
                p.EndsWith(".sav.bak",StringComparison.OrdinalIgnoreCase)).ToArray();
            if (files.Length==0) return null;
            string folder = InstallGuard.Safe(Path.Combine(destination,DateTime.Now.ToString("yyyyMMdd-HHmmss")+"-"+Guid.NewGuid().ToString("N").Substring(0,8)));
            Directory.CreateDirectory(folder);
            foreach (string file in files)
            {
                string target = Path.Combine(folder,Path.GetFileName(file));
                string hash = FileDigest(file);
                File.Copy(file,target,false);
                if (FileDigest(target)!=hash) throw new IOException("Save backup verification failed. Installation stopped.");
            }
            return folder;
        }

        internal bool HasDirect { get { return File.Exists(RootFile(InstallGuard.DirectMarker)); } }
        void CheckDirect(bool hashes)
        {
            InstallGuard.Safe(Target);
            if (!GameLocation.IsFtl(Target)) throw new IOException("Select the original Steam FTL folder.");
            foreach (var entry in Directory.EnumerateFileSystemEntries(Target)) RejectLink(entry);
            foreach (var name in Added.Concat(new[] { Dll, InstallGuard.DirectMarker, Previous, "dinput8.dll", "winmm.dll", "version.dll" }))
            {
                bool loader = name=="Hyperspace.dll" || (name=="xinput1_4.dll" && File.Exists(RootFile("Hyperspace.dll")));
                if (loader && !Directory.Exists(RootFile(name))) continue;
                if (File.Exists(RootFile(name)) || Directory.Exists(RootFile(name)))
                    throw new IOException("Existing file or mod detected: " + name + ". Use a clean Steam installation.");
            }
            if (!hashes) return;
            if (RestoresMod)
            {
                CheckOriginals(Target,false);
                if (original[Entry]!=StockExe && original[Entry]!=Setup.RuntimeHash)
                    throw new IOException("Unsupported modded FTL executable. Use Steam FTL 1.6.14 or the verified Hyperspace 1.6.9 build.");
                if (original[Data]!=StockData && !new PkgArchive(RootFile(Data)).Contains(ExistingMods.Config))
                    throw new IOException("Unknown modified ftl.dat without Hyperspace configuration. Use a clean game folder.");
            }
            else if (File.Exists(RootFile("Hyperspace.dll")) || FileDigest(RootFile(Entry))!=StockExe || FileDigest(RootFile(Data))!=StockData)
                throw new IOException("Direct install requires the tested clean Steam game files or a recognized Hyperspace install.");
        }

        void CheckPending()
        {
            string home = DirectHome;
            if (File.Exists(Path.Combine(home, "backups", "restore.pending")))
                throw new IOException("Finish the pending co-op rewind before changing this installation.");
        }

        internal string DirectAction()
        {
            CheckPending();
            if (!HasDirect) { CheckDirect(false); return "Install"; }
            ReadDirect();
            return MaintenanceAction(RootFile(Entry), "Uninstall");
        }

        Dictionary<string,string> ReadDirect()
        {
            InstallGuard.Safe(Target);
            string path = RootFile(InstallGuard.DirectMarker);
            RejectLink(path);
            if (new FileInfo(path).Length>4096) throw new IOException("Invalid direct installation receipt.");
            var lines=File.ReadAllLines(path);
            var names=DirectNames();
            if (lines.Length==0 || lines[0]!=Name) throw new IOException("Select the edition used for this installation.");
            if (lines.Length!=names.Length+1 && lines.Length!=names.Length+2) throw new IOException("Incomplete direct installation receipt.");
            ReadOriginals(lines.Length==names.Length+2 ? lines.Last() : null);
            var result=new Dictionary<string,string>();
            for (int i=0;i<names.Length;i++)
            {
                string[] parts=lines[i+1].Split('|');
                if (parts.Length!=2 || parts[0]!=names[i] || parts[1].Length!=64 || !parts[1].All(Uri.IsHexDigit))
                    throw new IOException("Invalid direct installation receipt.");
                result.Add(names[i],parts[1]);
            }
            if (result[Entry]==StockExe || result[Data]==StockData) throw new IOException("Invalid stock file entry.");
            return result;
        }

        internal string ApplyDirect(string cache, string saves, string backups, Func<string,bool> consent, Action<string> report)
        {
            RequireClosed();
            CheckPending();
            CheckDirect(false);
            report("Checking for existing mods");
            original.Clear();
            MigrationNotice = null;
            var move = MigrateFrom == null ? null : new Migration(this,saves,backups);
            ReviewSource(Target,true);
            CheckDirect(true);
            if (RestoresMod && new DriveInfo(Path.GetPathRoot(Target)).AvailableFreeSpace < 2 * new FileInfo(RootFile(Data)).Length + 128L * 1024 * 1024)
                throw new IOException("Free space for two copies of the modded ftl.dat plus 128 MB before installing in Steam.");
            var parts = new Parts { Script=Read("coop.lua") };
            var patch = Dependency.ForGame(Target);
            bool missing = !File.Exists(Path.Combine(cache,Dependency.Hyperspace.Name)) || !File.Exists(Path.Combine(cache,patch.Name));
            if (missing && !consent(patch.Name)) throw new OperationCanceledException();
            Dependency.Prepare(parts,cache,missing,report,patch);
            string work = Target+".coop-stage-"+Guid.NewGuid().ToString("N");
            string stage=Path.Combine(work,"patched");
            Directory.CreateDirectory(work);
            try
            {
                Setup.Run(Target,parts,new Dictionary<string,string>{{stage,prefix}},report);
                if (!InstallGuard.Matches(stage,prefix)) throw new IOException("Patched game failed verification.");
                File.Move(Path.Combine(stage,Entry),Path.Combine(stage,InstallGuard.DirectGame));
                StageHelper(stage);
                var names = DirectNames();
                string receipt = StageReceipt(stage);
                report("Backing up saves and profiles");
                string snapshot = Snapshot(saves,backups);
                if (RestoresMod || move != null)
                {
                    if (move != null && snapshot == null)
                    {
                        snapshot = InstallGuard.Safe(Path.Combine(backups,"Migration-" + Guid.NewGuid().ToString("N")));
                        Directory.CreateDirectory(snapshot);
                    }
                    report(move == null ? "Preserving the previous mod installation" : "Migrating and verifying co-op files");
                    CommitDirect(stage,move,snapshot);
                    if (move != null)
                    {
                        report("Removing the previous launcher and its shortcuts");
                        MigrationNotice = move.Retire();
                    }
                    return snapshot;
                }
                CheckDirect(true);
                RequireClosed();
                report("Installing in the Steam folder");
                // Publish the recovery receipt first. Replace Steam's entry point last.
                // No original game data is retained. Uninstall handles incomplete installs.
                File.Move(receipt, RootFile(InstallGuard.DirectMarker));
                foreach (string n in names)
                {
                    string path=Path.Combine(stage,n);
                    if (n==Entry || n==Data) File.Replace(path,RootFile(n),null);
                    else File.Move(path,RootFile(n));
                }
                if (!InstallGuard.MatchesGame(Target,prefix,true) || ReadDirect().Any(kv=>FileDigest(RootFile(kv.Key))!=kv.Value))
                    throw new IOException("Verification failed. Uninstall and verify FTL through Steam.");
                return snapshot;
            }
            finally
            {
                if (!rollbackIncomplete && Directory.Exists(work)) Directory.Delete(work,true);
            }
        }

        void StageHelper(string stage)
        {
            File.WriteAllBytes(Path.Combine(stage,Entry),payload[Exe]);
            if (steam) File.WriteAllBytes(Path.Combine(stage,Dll),payload[Dll]);
            foreach (var file in new[]{"LICENSE","THIRD-PARTY-NOTICES.md","PLAYTEST.txt","SECURITY.md"})
            {
                string suffix = file=="LICENSE" ? "LICENSE.txt" : file=="THIRD-PARTY-NOTICES.md" ? "NOTICES.md" : file;
                File.WriteAllBytes(Path.Combine(stage,"FTL-Coop-"+suffix),payload[file]);
            }
        }

        string StageReceipt(string stage)
        {
            string receipt = Path.Combine(stage,InstallGuard.DirectMarker);
            var lines = new List<string> { Name };
            foreach (string name in DirectNames())
            {
                string file = Path.Combine(stage,name);
                lines.Add(name+"|"+FileDigest(File.Exists(file) ? file : RootFile(name)));
            }
            if (RestoresMod) lines.Add(OriginalRecord());
            File.WriteAllLines(receipt,lines);
            return receipt;
        }

        void VerifyDirect()
        {
            if (!InstallGuard.MatchesGame(Target,prefix,true) ||
                ReadDirect().Any(kv => !File.Exists(RootFile(kv.Key)) || FileDigest(RootFile(kv.Key)) != kv.Value))
                throw new IOException("Direct installation files changed. Check the installation before continuing.");
            if (RestoresMod) CheckOriginals(RootFile(Previous),true);
        }

        // A direct copy already contains Hyperspace. Replacing only the script
        // avoids applying the Steam downgrade and the XML patches twice.
        internal string UpdateDirect(string saves, string backups, Action<string> report)
        {
            RequireClosed();
            if (DirectAction() != "Update") throw new IOException("Reopen setup to check the installed version.");
            report("Verifying the direct installation");
            VerifyDirect();
            string original = FileDigest(RootFile(InstallGuard.DirectMarker));
            string stage = Target+".coop-stage-"+Guid.NewGuid().ToString("N");
            Directory.CreateDirectory(stage);
            try
            {
                var parts = new Parts { Script=Read("coop.lua") };
                var dat = new PkgArchive(RootFile(Data));
                if (!dat.Contains("data/coop.lua")) throw new IOException("Missing co-op script. Reinstall the mod.");
                report("Updating co-op files");
                dat.Write("data/coop.lua",parts.Script);
                dat.Save(Path.Combine(stage,Data));
                File.WriteAllText(Path.Combine(stage,"coop-version.txt"),parts.BuildNumber.ToString());
                StageHelper(stage);
                InstallGuard.WriteReceipt(stage,Target);
                StageReceipt(stage);
                var changes = DirectNames().Where(n => File.Exists(Path.Combine(stage,n))).ToList();
                changes.Add(InstallGuard.DirectMarker);
                report("Backing up saves and profiles");
                string snapshot = Snapshot(saves,backups);
                report("Installing the update");
                RequireClosed();
                CheckPending();
                if (original != FileDigest(RootFile(InstallGuard.DirectMarker)))
                    throw new IOException("Installation changed during setup. Check the folder and try again.");
                VerifyDirect();
                Commit(stage,changes,() => {
                    VerifyDirect();
                    if (!Same(RootFile(Entry),payload[Exe]) || Setup.Installed(Target) != parts.BuildNumber ||
                        !new PkgArchive(RootFile(Data)).Read("data/coop.lua").SequenceEqual(parts.Script))
                        throw new IOException("The updated game did not pass verification.");
                });
                return snapshot;
            }
            finally
            {
                if (!rollbackIncomplete && Directory.Exists(stage)) Directory.Delete(stage,true);
            }
        }

        internal string RemoveDirect()
        {
            RequireClosed();
            CheckPending();
            var hashes=ReadDirect();
            if (RestoresMod) RestoreMod(hashes);
            var changed=new List<string>();
            foreach (string n in DirectNames().Reverse())
            {
                if (original.ContainsKey(n)) continue;
                string path=RootFile(n);
                if (!File.Exists(path)) continue;
                string hash=FileDigest(path);
                if (hash==hashes[n]) File.Delete(path);
                else if (!((n==Entry && hash==StockExe) || (n==Data && hash==StockData))) changed.Add(n);
            }
            File.Delete(RootFile(InstallGuard.DirectMarker));
            if (RestoresMod) ClearOriginals();
            return string.Join(", ",changed);
        }
    }
}
