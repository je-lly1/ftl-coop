using System;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Collections.Generic;

namespace FtlCoop
{
    static class InstallGuard
    {
        internal const string DirectMarker = "ftl-coop-direct.txt";
        internal const string DirectGame = "FTLGame-Coop.exe";

        const string Receipt = "ftl-coop-files.txt";
        static readonly string[] Managed = { "FTLGame.exe", "ftl.dat", "steam_api.dll", "steam_wrapper.dll", "bass.dll", "bassmix.dll", "Hyperspace.dll", "xinput1_4.dll", "save-name.txt", "coop-version.txt" };

        public static string Safe(string path)
        {
            string full = Path.GetFullPath(path).TrimEnd('\\','/');
            if (full.Length <= 3 || full.StartsWith(@"\\") || full.IndexOf(':', 2) >= 0)
                throw new IOException("Choose a dedicated local folder.");
            for (var d = new DirectoryInfo(full); d != null; d = d.Parent)
                if (d.Exists && (d.Attributes & FileAttributes.ReparsePoint) != 0)
                    throw new IOException("Use a local folder without links or junctions.");
            return full;
        }

        public static void Separate(string game, string target)
        {
            string a = Safe(game) + "\\", b = Safe(target) + "\\";
            if (a.StartsWith(b, StringComparison.OrdinalIgnoreCase) || b.StartsWith(a, StringComparison.OrdinalIgnoreCase))
                throw new IOException("The co-op folder and the original FTL folder must be separate.");
        }

        public static void Destination(string game, string target, string launcher)
        {
            Separate(game, target);
            if (!Directory.Exists(target)) return;
            foreach (var entry in Directory.GetFileSystemEntries(target))
            {
                if (string.Equals(Path.GetFullPath(entry), Path.GetFullPath(launcher), StringComparison.OrdinalIgnoreCase)) continue;
                throw new IOException("Choose an empty folder. To update, close the installed launcher and replace only its executable.");
            }
        }

        static string Hash(string file)
        {
            using (var sha = SHA256.Create())
            using (var stream = File.OpenRead(file)) return BitConverter.ToString(sha.ComputeHash(stream));
        }

        public static void Validate(string dir, string prefix)
        {
            Safe(dir);
            if (!Directory.Exists(dir) || !Directory.EnumerateFileSystemEntries(dir).Any()) return;
            if (Setup.Installed(dir) == 0 || !File.Exists(Path.Combine(dir,"Hyperspace.dll")) ||
                !File.Exists(Path.Combine(dir,Setup.SaveNameFile)) || File.ReadAllText(Path.Combine(dir,Setup.SaveNameFile)).Trim() != prefix)
                throw new IOException("Unrecognized game folder. Choose a new, empty folder: " + dir);
            foreach (var path in Directory.EnumerateFileSystemEntries(dir))
                if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0) throw new IOException("Linked file in game folder: " + path);
        }

        // The receipt detects local changes. It is not an independent signature on the installation.
        public static bool Matches(string dir, string prefix)
        {
            return MatchesGame(dir, prefix, false);
        }

        public static bool MatchesGame(string dir, string prefix, bool direct)
        {
            Validate(dir, prefix);
            var file = Path.Combine(dir, Receipt);
            if (!File.Exists(file)) return false;
            var recorded = new HashSet<string>(File.ReadAllLines(file));
            foreach (var required in new[] { "FTLGame.exe", "ftl.dat", "Hyperspace.dll", "save-name.txt", "coop-version.txt" })
                if (!File.Exists(Path.Combine(dir, required))) return false;
            foreach (var name in Managed)
            {
                var path = Path.Combine(dir, direct && name == "FTLGame.exe" ? DirectGame : name);
                if (File.Exists(path) && !recorded.Remove(name + "|" + Hash(path))) return false;
            }
            return recorded.Count == 0;
        }

        internal static void WriteReceipt(string stage, string directSource = null)
        {
            var lines = new List<string>();
            foreach (string name in Managed)
            {
                string file = Path.Combine(stage,name);
                if (directSource != null && name != "ftl.dat" && name != "coop-version.txt")
                    file = Path.Combine(directSource,name == "FTLGame.exe" ? DirectGame : name);
                if (File.Exists(file)) lines.Add(name + "|" + Hash(file));
            }
            File.WriteAllLines(Path.Combine(stage,Receipt),lines);
        }

        public static void Publish(string stage, string dir, string prefix)
        {
            Validate(dir, prefix);
            string settings = Path.Combine(dir,"settings.ini");
            if (File.Exists(settings)) File.Copy(settings, Path.Combine(stage,"settings.ini"));
            WriteReceipt(stage);
            string backup = dir + ".previous-" + Guid.NewGuid().ToString("N");
            bool existing = Directory.Exists(dir);
            if (existing) Directory.Move(dir, backup);
            try { Directory.Move(stage, dir); }
            catch
            {
                if (existing && !Directory.Exists(dir)) Directory.Move(backup, dir);
                throw;
            }
        }

        public static void Remove(string dir, string prefix)
        {
            if (!Directory.Exists(dir)) return;
            Safe(dir);
            string receipt = Path.Combine(dir, Receipt);
            if (!File.Exists(receipt)) throw new IOException("This older copy lacks an install receipt. Kept " + dir);
            var entries = new HashSet<string>(File.ReadAllLines(receipt));
            if (!entries.Contains(Setup.SaveNameFile + "|" + Hash(Path.Combine(dir, Setup.SaveNameFile))) ||
                File.ReadAllText(Path.Combine(dir,Setup.SaveNameFile)).Trim() != prefix)
                throw new IOException("Game folder identity changed. No files removed.");
            foreach (var name in Managed)
            {
                string file = Path.Combine(dir,name);
                if (File.Exists(file) && (File.GetAttributes(file) & FileAttributes.ReparsePoint) == 0 &&
                    entries.Contains(name + "|" + Hash(file))) File.Delete(file);
            }
            File.Delete(receipt);
            if (!Directory.EnumerateFileSystemEntries(dir).Any()) Directory.Delete(dir);
        }
    }
}
