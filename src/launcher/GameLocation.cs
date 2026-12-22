using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using Microsoft.Win32;

namespace FtlCoop
{
    static class GameLocation
    {
        public static bool IsFtl(string dir)
        {
            return !string.IsNullOrEmpty(dir) && File.Exists(Path.Combine(dir, "FTLGame.exe")) && File.Exists(Path.Combine(dir, "ftl.dat"));
        }

        public static string FindFtl()
        {
            var steam = Registry.GetValue(@"HKEY_CURRENT_USER\Software\Valve\Steam", "SteamPath", null) as string;
            if (steam == null) return null;
            var libraries = new List<string> { steam };
            string list = Path.Combine(steam, "steamapps", "libraryfolders.vdf");
            try
            {
                if (File.Exists(list))
                    foreach (Match m in Regex.Matches(File.ReadAllText(list), "\"path\"\\s+\"([^\"]+)\"")) libraries.Add(m.Groups[1].Value.Replace(@"\\", @"\"));
                return libraries.Select(l => Path.GetFullPath(Path.Combine(l, "steamapps", "common", "FTL Faster Than Light"))).FirstOrDefault(IsFtl);
            }
            catch (Exception e) when (e is IOException || e is ArgumentException || e is NotSupportedException || e is UnauthorizedAccessException) { return null; }
        }
    }
}
