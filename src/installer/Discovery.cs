using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;

namespace FtlCoop
{
    sealed partial class Install
    {
        internal bool SteamEdition { get { return steam; } }
        internal bool InPlace { get; private set; }

        internal static string DefaultFolder(bool online)
        {
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Programs", Edition(online));
        }

        // A shortcut is only a hint. Never run it or use its arguments.
        static string ShortcutFolder(bool online, Environment.SpecialFolder folder)
        {
            try
            {
                string path = Path.Combine(Environment.GetFolderPath(folder), Edition(online) + ".lnk");
                if (!File.Exists(path)) return null;
                RejectLink(path);
                dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell", true));
                string file = shell.CreateShortcut(path).TargetPath;
                return string.Equals(Path.GetFileName(file), Exe, StringComparison.OrdinalIgnoreCase)
                    ? Path.GetDirectoryName(file) : null;
            }
            catch (Exception ex) when (ex is COMException || ex is IOException || ex is UnauthorizedAccessException ||
                ex is NotSupportedException || ex is ArgumentException || ex is TypeLoadException) { return null; }
        }

        internal static IEnumerable<string> Locations(string game, string selected)
        {
            yield return selected;
            yield return game;
            // A direct install interrupted after writing its receipt may lack FTLGame.exe.
            foreach (var path in GameLocation.SteamFolders()) yield return path;
            foreach (var online in new[] { true, false })
            {
                yield return DefaultFolder(online);
                yield return ShortcutFolder(online, Environment.SpecialFolder.Programs);
                yield return ShortcutFolder(online, Environment.SpecialFolder.DesktopDirectory);
            }
        }

        // Discover only existing, removable copies. Recheck the complete receipt
        // and maintenance guards again in SetupWindow before enabling any action.
        internal static Install Detect(string folder)
        {
            if (string.IsNullOrWhiteSpace(folder) || folder.Length < 3 || folder[1] != ':' || (folder[2] != '\\' && folder[2] != '/')) return null;
            try
            {
                var dir = InstallGuard.Safe(folder);
                string receipt = Path.Combine(dir, InstallGuard.DirectMarker);
                bool direct = File.Exists(receipt);
                if (!direct) receipt = Path.Combine(dir, Marker);
                if (!File.Exists(receipt)) return null;
                RejectLink(receipt);
                if (new FileInfo(receipt).Length > 4096) return null;
                string edition;
                using (var reader = File.OpenText(receipt)) edition = reader.ReadLine();
                if (edition != Edition(true) && edition != Edition(false)) return null;
                var plan = new Install(edition == Edition(true), dir) { InPlace = direct };
                return CanRemove(direct ? plan.DirectAction() : plan.State()) ? plan : null;
            }
            catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException ||
                ex is NotSupportedException || ex is ArgumentException) { return null; }
        }

        internal static List<Install> FindCopies(IEnumerable<string> folders)
        {
            var found = new List<Install>();
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var path in folders)
            {
                if (string.IsNullOrWhiteSpace(path) || seen.Contains(path.TrimEnd('\\','/'))) continue;
                var plan = Detect(path);
                if (plan != null && seen.Add(plan.Target)) found.Add(plan);
            }
            return found;
        }
    }
}
