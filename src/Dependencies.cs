using System;
using System.IO;
using System.Net;
using System.Security.Cryptography;

[assembly: System.Reflection.AssemblyVersion("0.6.0.0")]
[assembly: System.Reflection.AssemblyFileVersion("0.6.0.13")]
#if COMBINED_SETUP
[assembly: System.Reflection.AssemblyTitle("FTL Co-op Setup")]
[assembly: System.Reflection.AssemblyProduct("FTL Co-op Setup (Public Beta)")]
#elif PRIVATE_STEAM
[assembly: System.Reflection.AssemblyProduct("FTL Co-op Steam")]
#else
[assembly: System.Reflection.AssemblyProduct("FTL Co-op LAN")]
#endif
[assembly: System.Reflection.AssemblyInformationalVersion(FtlCoop.Dependency.Version)]

namespace FtlCoop
{
    // The pins are compiled into the launcher. No filenames or URLs come from the lobby.
    sealed class Dependency
    {
        public const string Version = "0.6.0-beta.12.1";

        // Sort prereleases numerically, including patch releases such as beta.12.1.
        internal static (System.Version, int, int, int)? Release(string value)
        {
            var match = System.Text.RegularExpressions.Regex.Match(value ?? "",
                @"^(\d+\.\d+\.\d+)(?:-(alpha|beta)\.(\d+)(?:\.(\d+))?)?\z");
            System.Version version;
            int number, patch = 0;
            if (!match.Success || !System.Version.TryParse(match.Groups[1].Value, out version)) return null;
            if (!match.Groups[2].Success) return (version, 2, 0, 0);
            if (!int.TryParse(match.Groups[3].Value, out number) ||
                (match.Groups[4].Success && !int.TryParse(match.Groups[4].Value, out patch))) return null;
            return (version, match.Groups[2].Value == "beta" ? 1 : 0, number, patch);
        }

        public static string SavePrefix(bool steam) { return steam ? "coop_steam" : "coop"; }
        public static string InstallName(bool steam) { return steam ? "FTL Co-op Steam" : "FTL Co-op LAN"; }
        internal static string DirectHome(bool steam)
        {
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "FTL Co-op", InstallName(steam) + " Direct");
        }

        public static readonly Dependency Hyperspace = new Dependency(
            "FTL.Hyperspace.1.23.2-Windows.zip",
            "https://github.com/FTL-Hyperspace/FTL-Hyperspace/releases/download/v1.23.2/",
            15171493, "4F3A87BD9E6DD2EFC9FA1505E77BCD05BB31ED711FFE88C6167D4CDE50DD7A8B");
        const string PatchSource = "https://raw.githubusercontent.com/FTL-Hyperspace/FTL-Version-Rollback/bce6c003a59822885ea35098432fb50ff2cf2efd/patch/";
        static readonly Dependency Patch12 = new Dependency("Steam-1.6.12.bps", PatchSource,
            5042670, "6A3300A5949796733CE5FDC62FB25395B8D0E479DDE3A1315E7777E5BF35D014");
        static readonly Dependency Patch13 = new Dependency("Steam-1.6.13.bps", PatchSource,
            5051031, "B2BCE4931A941C21DD395AF9BC7C007DDB10E67323118202629D348FBE979281");
        static readonly Dependency Patch22 = new Dependency("Steam-1.6.22.bps", PatchSource,
            5053647, "2C5CA0C417683DB84785E2D48758E8B6FDC692F22DA6BF9A7C61767D89DEE0BF");

        public static Dependency ForGame(string folder)
        {
            var file = new FileInfo(Path.Combine(folder, "FTLGame.exe"));
            if (file.Length > 64000000) throw new InvalidDataException("Unrecognized FTL executable.");
            return ForChecksum(Bps.Checksum(File.ReadAllBytes(file.FullName)));
        }

        // CRC identifies the BPS source. Always verify the final executable against the known SHA-256.
        public static Dependency ForChecksum(uint crc)
        {
            switch (crc)
            {
                case 2078176800u: return Patch12;
                case 3555049312u: return Patch13;
                case 295300843u: case 2966436340u: return Rollback;
                case 4003766415u: return Patch22;
                default: throw new InvalidDataException("Unsupported FTLGame.exe. Use an unmodified Windows Steam copy (1.6.12, 1.6.13, 1.6.14 or 1.6.22).");
            }
        }

        public static readonly Dependency Rollback = new Dependency(
            "Steam-1.6.14.bps",
            "https://raw.githubusercontent.com/FTL-Hyperspace/FTL-Version-Rollback/bce6c003a59822885ea35098432fb50ff2cf2efd/patch/",
            5050970, "A1B70589C0614EE9AA9C1ACD55AF527BBEC10F3E7AF4640579B03CED0BD69F52");

        public static string Cache
        {
            get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "FTL Co-op", "dependencies"); }
        }

        public readonly string Name;
        readonly string url, hash;
        readonly int size;

        Dependency(string name, string source, int size, string hash)
        {
            Name = name;
            url = source + name;
            this.size = size;
            this.hash = hash;
        }

        public byte[] Verify(byte[] data)
        {
            using (var sha = SHA256.Create())
                if (data == null || data.Length != size || BitConverter.ToString(sha.ComputeHash(data)).Replace("-", "") != hash)
                    throw new InvalidDataException("Verification failed for " + Name + ". Use the exact official file listed in THIRD-PARTY-NOTICES.md.");
            return data;
        }

        byte[] Read(Stream input)
        {
            var data = new byte[size];
            for (int offset = 0; offset < size;)
            {
                int n = input.Read(data, offset, size - offset);
                if (n == 0) throw new InvalidDataException("Incomplete file: " + Name);
                offset += n;
            }
            if (input.ReadByte() != -1) throw new InvalidDataException("Unexpected size: " + Name);
            return Verify(data);
        }

        public byte[] Load(string folder, bool allowDownload, Action<string> report)
        {
            string path = Path.Combine(folder, Name);
            if (File.Exists(path))
            {
                report("Checking " + Name);
                try { using (var file = File.OpenRead(path)) return Read(file); }
                catch (InvalidDataException e) { throw new InvalidDataException(e.Message + " Move the invalid file out of " + folder + " and retry."); }
            }
            if (!allowDownload) throw new IOException("Missing " + path);
            report("Downloading " + Name);
            byte[] verified;
            try
            {
                ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
                var request = WebRequest.CreateHttp(url);
                request.UserAgent = "FTL-Coop/" + Version;
                request.Timeout = request.ReadWriteTimeout = 30000;
                using (var response = request.GetResponse())
                using (var stream = response.GetResponseStream()) verified = Read(stream);
            }
            catch (WebException e)
            {
                throw new IOException("Could not download " + Name + ". Check your connection or put the official file in " + folder + ". " + e.Message, e);
            }
            Directory.CreateDirectory(folder);
            string temp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
            try
            {
                File.WriteAllBytes(temp, verified);
                File.Move(temp, path);
            }
            finally { if (File.Exists(temp)) File.Delete(temp); }
            return verified;
        }

        public static void Prepare(Parts parts, string folder, bool download, Action<string> report, Dependency patch = null)
        {
            parts.Hyperspace = Hyperspace.Load(folder, download, report);
            parts.Rollback = (patch ?? Rollback).Load(folder, download, report);
        }
    }
}
