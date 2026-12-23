using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace FtlCoop
{
    /// <summary>Reader/writer for FTL's ftl.dat ("PKG\n" archive, big-endian).</summary>
    sealed class PkgArchive
    {
        sealed class Entry
        {
            public string Path;
            public uint Flags;        // high byte of the path-offset word; non-zero means deflated
            public long Offset;       // position in the source file, when Data is null
            public uint Size;
            public uint UnpackedSize;
            public byte[] Data;       // replacement contents
        }

        const uint Magic = 0x504B470A;
        const int HeaderSize = 16, EntrySize = 20;

        readonly string sourcePath;
        readonly Dictionary<string, Entry> entries = new Dictionary<string, Entry>(StringComparer.Ordinal);

        public int Count { get { return entries.Count; } }

        public PkgArchive(string path)
        {
            sourcePath = path;
            using (var fs = File.OpenRead(path))
            {
                var header = ReadExact(fs, HeaderSize);
                if (U32(header, 0) != Magic) throw new InvalidDataException("Not a PKG archive: " + path);
                if (U16(header, 4) != HeaderSize || U16(header, 6) != EntrySize)
                    throw new InvalidDataException("Unexpected PKG layout in " + path);
                int count = checked((int)U32(header, 8));
                if (count > 1000000 || U32(header, 12) > 0x1000000 || HeaderSize + (long)count * EntrySize + U32(header, 12) > fs.Length)
                    throw new InvalidDataException("Invalid FTL archive index.");
                var table = ReadExact(fs, checked(count * EntrySize));
                var paths = ReadExact(fs, checked((int)U32(header, 12)));
                for (int i = 0; i < count; i++)
                {
                    int p = i * EntrySize;
                    uint where = U32(table, p + 4);
                    int start = (int)(where & 0xFFFFFF);
                    if (start >= paths.Length) throw new InvalidDataException("Invalid FTL path offset.");
                    int end = Array.IndexOf(paths, (byte)0, start);
                    if (end <= start) throw new InvalidDataException("Invalid FTL archive path.");
                    var e = new Entry
                    {
                        Path = Encoding.UTF8.GetString(paths, start, end - start),
                        Flags = where >> 24,
                        Offset = U32(table, p + 8),
                        Size = U32(table, p + 12),
                        UnpackedSize = U32(table, p + 16),
                    };
                    if (e.Offset + e.Size > fs.Length) throw new InvalidDataException("Truncated FTL archive.");
                    if (Hash(e.Path) != U32(table, p))
                        throw new InvalidDataException("Path hash mismatch for " + e.Path);
                    entries.Add(e.Path, e);
                }
            }
        }

        internal IEnumerable<string> Paths { get { return entries.Keys; } }
        internal string ConfigText()
        {
            var config = entries[ExistingMods.Config];
            if (config.Size > 32 * 1024 * 1024 || config.UnpackedSize > 32 * 1024 * 1024)
                throw new InvalidDataException("Unexpected hyperspace.xml size.");
            return new UTF8Encoding(false, true).GetString(Read(ExistingMods.Config));
        }

        public bool Contains(string path) { return entries.ContainsKey(path); }

        public byte[] Read(string path)
        {
            var e = entries[path];
            if (e.Data != null) return e.Data;
            using (var fs = File.OpenRead(sourcePath)) return ReadEntry(fs, e);
        }

        static byte[] ReadEntry(Stream fs, Entry e)
        {
            if (e.Size > int.MaxValue || e.Offset + e.Size > fs.Length) throw new InvalidDataException("Truncated FTL entry.");
            fs.Position = e.Offset;
            var raw = ReadExact(fs, checked((int)e.Size));
            if (e.Flags == 0) return raw;
            // zlib stream: skip the two-byte header, DeflateStream handles the rest
            using (var inflate = new DeflateStream(new MemoryStream(raw, 2, raw.Length - 2), CompressionMode.Decompress))
            {
                var decoded = ReadExact(inflate, checked((int)e.UnpackedSize));
                if (inflate.ReadByte() != -1) throw new InvalidDataException("Bad unpacked size for " + e.Path);
                return decoded;
            }
        }

        // Slow path for two validated installs with different on-disk archive hashes.
        // Compare every path and unpacked file, ignoring only archive layout and
        // CRLF vs LF in our own Lua source. Never accept matching version labels alone.
        public string ContentDigest()
        {
            using (var sha = System.Security.Cryptography.SHA256.Create())
            using (var input = File.OpenRead(sourcePath))
            using (var manifest = new MemoryStream())
            using (var writer = new BinaryWriter(manifest, Encoding.UTF8, true))
            {
                foreach (var e in entries.Values.OrderBy(x => x.Path, StringComparer.Ordinal))
                {
                    if (e.Size > 128 * 1024 * 1024 || e.UnpackedSize > 128 * 1024 * 1024)
                        throw new InvalidDataException("Unexpected FTL entry size.");
                    var bytes = e.Data ?? ReadEntry(input, e);
                    if (e.Path == "data/coop.lua")
                    {
                        var text = new UTF8Encoding(false, true);
                        bytes = text.GetBytes(text.GetString(bytes).Replace("\r\n", "\n"));
                    }
                    writer.Write(e.Path);
                    writer.Write(sha.ComputeHash(bytes));
                }
                writer.Flush();
                manifest.Position = 0;
                return BitConverter.ToString(sha.ComputeHash(manifest)).Replace("-", "");
            }
        }

        public void Write(string path, byte[] data)
        {
            entries[path] = new Entry { Path = path, Data = data, Size = (uint)data.Length, UnpackedSize = (uint)data.Length };
        }

        /// <summary>Writes the archive to a new file. The source must not be the destination.</summary>
        public void Save(string destination)
        {
            if (string.Equals(Path.GetFullPath(destination), Path.GetFullPath(sourcePath), StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("Cannot save an archive over itself");

            // The game looks entries up by binary search on the hash
            var ordered = entries.Values.OrderBy(e => Hash(e.Path)).ToList();
            var paths = new MemoryStream();
            var pathOffsets = new Dictionary<Entry, uint>();
            foreach (var e in ordered)
            {
                pathOffsets[e] = (uint)paths.Length;
                var b = Encoding.UTF8.GetBytes(e.Path);
                paths.Write(b, 0, b.Length);
                paths.WriteByte(0);
            }
            if (paths.Length > 0xFFFFFF) throw new InvalidDataException("Too many paths");

            using (var src = File.OpenRead(sourcePath))
            using (var dst = File.Create(destination))
            {
                Put32(dst, Magic);
                Put16(dst, HeaderSize);
                Put16(dst, EntrySize);
                Put32(dst, (uint)ordered.Count);
                Put32(dst, (uint)paths.Length);
                long offset = HeaderSize + (long)ordered.Count * EntrySize + paths.Length;
                foreach (var e in ordered)
                {
                    Put32(dst, Hash(e.Path));
                    Put32(dst, pathOffsets[e] | (e.Flags << 24));
                    Put32(dst, checked((uint)offset));
                    Put32(dst, e.Size);
                    Put32(dst, e.UnpackedSize);
                    offset += e.Size;
                }
                paths.Position = 0;
                paths.CopyTo(dst);
                foreach (var e in ordered)
                {
                    var data = e.Data;
                    if (data == null)
                    {
                        src.Position = e.Offset;
                        data = ReadExact(src, checked((int)e.Size));
                    }
                    dst.Write(data, 0, data.Length);
                }
            }
        }

        static uint Hash(string path)
        {
            uint h = 0;
            foreach (byte b in Encoding.UTF8.GetBytes(path.ToLowerInvariant()))
                h = ((h << 27) | (h >> 5)) ^ b;
            return h;
        }

        static byte[] ReadExact(Stream s, int n)
        {
            var b = new byte[n];
            for (int got = 0; got < n;)
            {
                int r = s.Read(b, got, n - got);
                if (r <= 0) throw new EndOfStreamException();
                got += r;
            }
            return b;
        }

        static uint U32(byte[] b, int p) { return (uint)(b[p] << 24 | b[p + 1] << 16 | b[p + 2] << 8 | b[p + 3]); }
        static int U16(byte[] b, int p) { return b[p] << 8 | b[p + 1]; }
        static void Put32(Stream s, uint v) { s.WriteByte((byte)(v >> 24)); s.WriteByte((byte)(v >> 16)); s.WriteByte((byte)(v >> 8)); s.WriteByte((byte)v); }
        static void Put16(Stream s, int v) { s.WriteByte((byte)(v >> 8)); s.WriteByte((byte)v); }
    }

    /// <summary>Applies a BPS binary patch, checking all three CRCs.</summary>
    static class Bps
    {
        /// <summary>True if this file is already what the patch would make.</summary>
        public static bool IsResult(byte[] patch, byte[] file)
        {
            return patch.Length >= 16 && Crc32(file, file.Length) == BitConverter.ToUInt32(patch, patch.Length - 8);
        }

        public static byte[] Apply(byte[] patch, byte[] source)
        {
            if (patch.Length < 16 || Encoding.ASCII.GetString(patch, 0, 4) != "BPS1")
                throw new InvalidDataException("Not a BPS patch");
            int end = patch.Length - 12;
            if (Crc32(patch, patch.Length - 4) != BitConverter.ToUInt32(patch, end + 8))
                throw new InvalidDataException("The patch file is damaged");

            int p = 4;
            long sourceSize = Number(patch, ref p), targetSize = Number(patch, ref p), metaSize = Number(patch, ref p);
            if (source.Length != sourceSize || Crc32(source, source.Length) != BitConverter.ToUInt32(patch, end))
                throw new InvalidDataException("The patch and FTL version do not match. Verify the installation in Steam.");
            p = checked(p + (int)metaSize);

            var target = new byte[targetSize];
            int o = 0, sourceRel = 0, targetRel = 0;
            while (p < end)
            {
                long data = Number(patch, ref p);
                int length = checked((int)(data >> 2) + 1);
                switch (data & 3)
                {
                    case 0: Buffer.BlockCopy(source, o, target, o, length); o += length; break;
                    case 1: Buffer.BlockCopy(patch, p, target, o, length); p += length; o += length; break;
                    case 2:
                        sourceRel += Signed(Number(patch, ref p));
                        Buffer.BlockCopy(source, sourceRel, target, o, length);
                        sourceRel += length; o += length; break;
                    case 3:
                        targetRel += Signed(Number(patch, ref p));
                        while (length-- > 0) target[o++] = target[targetRel++]; // may overlap: copy bytewise
                        break;
                }
            }
            if (o != target.Length || Crc32(target, target.Length) != BitConverter.ToUInt32(patch, end + 4))
                throw new InvalidDataException("The patched FTLGame.exe failed its checksum");
            return target;
        }

        static int Signed(long v) { return checked((int)((v & 1) != 0 ? -(v >> 1) : v >> 1)); }

        static long Number(byte[] b, ref int p)
        {
            long data = 0, shift = 1;
            while (true)
            {
                byte x = b[p++];
                data += (x & 0x7f) * shift;
                if ((x & 0x80) != 0) return data;
                shift <<= 7;
                data += shift;
            }
        }

        public static uint Checksum(byte[] bytes) { return Crc32(bytes, bytes.Length); }
        static uint[] table;
        static uint Crc32(byte[] b, int count)
        {
            if (table == null)
                table = Enumerable.Range(0, 256).Select(i =>
                {
                    uint c = (uint)i;
                    for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
                    return c;
                }).ToArray();
            uint crc = 0xFFFFFFFF;
            for (int i = 0; i < count; i++) crc = table[(crc ^ b[i]) & 0xFF] ^ (crc >> 8);
            return ~crc;
        }
    }

    /// <summary>
    /// Installs a Slipstream-style .ftl mod. Supports plain files and ".append" files with the two
    /// patch forms Hyperspace uses (findName/setValue and findLike/selector/removeTag); anything else
    /// is refused so that a mod is never half-applied.
    /// </summary>
    static class ModInstaller
    {
        // Latin-1 maps bytes to chars one to one, so UTF-8 text passes through untouched
        static readonly Encoding Raw = Encoding.GetEncoding(28591);
        static readonly Regex Comment = new Regex(@"<!--.*?-->", RegexOptions.Singleline);
        static readonly Regex FindName = new Regex(
            @"<mod:findName\s+type=""(\w+)""\s+name=""([^""]+)""(?:\s+language=""[^""]*"")?\s*>\s*<mod:setValue>(.*?)</mod:setValue>\s*</mod:findName>", RegexOptions.Singleline);
        static readonly Regex FindLikeRemove = new Regex(
            @"<mod:findLike\s+type=""(\w+)""\s*>\s*<mod:selector\s+([^>]*?)/>\s*<mod:removeTag\s*/>\s*</mod:findLike>", RegexOptions.Singleline);
        static readonly Regex Attribute = new Regex(@"([\w-]+)=""([^""]*)""");

        public static void Install(PkgArchive dat, Stream ftlMod)
        {
            using (var zip = new ZipArchive(ftlMod, ZipArchiveMode.Read, true))
            {
                var files = zip.Entries.Where(e => Regex.IsMatch(e.FullName, @"^(data|audio|fonts|img)/.*[^/]$")).ToList();
                // Whole files first, so appends land on the final version
                foreach (var e in files.Where(e => !e.Name.EndsWith(".append"))) dat.Write(e.FullName, ReadAll(e));
                foreach (var e in files.Where(e => e.Name.EndsWith(".append")))
                {
                    string target = e.FullName.Substring(0, e.FullName.Length - ".append".Length);
                    if (!dat.Contains(target)) throw new InvalidDataException("Nothing to append to: " + target);
                    dat.Write(target, Raw.GetBytes(Append(Raw.GetString(dat.Read(target)), Raw.GetString(ReadAll(e)), e.FullName)));
                }
            }
        }

        public static string Append(string text, string mod, string name)
        {
            mod = Regex.Replace(mod, @"^(\xEF\xBB\xBF)?\s*(<\?xml.*?\?>)?", "");
            mod = Comment.Replace(mod, "");
            mod = Regex.Replace(mod, @"</?FTL>", "");

            mod = FindName.Replace(mod, m =>
            {
                var tag = new Regex("(<" + m.Groups[1].Value + @"\b[^>]*\bname=""" + Regex.Escape(m.Groups[2].Value) + @"""[^>]*>)(.*?)(</" + m.Groups[1].Value + ">)", RegexOptions.Singleline);
                var found = tag.Matches(text);
                if (found.Count == 0) return ""; // nothing with this name to change
                var last = found[found.Count - 1]; // Slipstream searches from the end
                text = text.Substring(0, last.Groups[2].Index) + m.Groups[3].Value + text.Substring(last.Groups[3].Index);
                return "";
            });
            mod = FindLikeRemove.Replace(mod, m =>
            {
                var want = Attribute.Matches(m.Groups[2].Value).Cast<Match>().Select(a => a.Value).ToList();
                var tag = new Regex("<" + m.Groups[1].Value + @"\b([^>]*)>.*?</" + m.Groups[1].Value + ">", RegexOptions.Singleline);
                text = tag.Replace(text, t => want.All(w => t.Groups[1].Value.Contains(w)) ? "" : t.Value);
                return "";
            });
            if (Regex.IsMatch(mod, @"<mod(-\w+)?:")) throw new NotSupportedException("Unsupported patch tag in " + name);

            int close = text.LastIndexOf("</FTL>", StringComparison.Ordinal);
            return close < 0 ? text + "\n" + mod + "\n" : text.Substring(0, close) + "\n" + mod + "\n" + text.Substring(close);
        }

        static byte[] ReadAll(ZipArchiveEntry e)
        {
            using (var s = e.Open())
            using (var ms = new MemoryStream()) { s.CopyTo(ms); return ms.ToArray(); }
        }
    }

    /// <summary>What a modded copy is made of, besides the player's own FTL.</summary>
    sealed class Parts
    {
        public byte[] Hyperspace; // the official release, a zip
        public byte[] Rollback;   // BPS patch from the current Steam version to 1.6.9, which Hyperspace needs
        public byte[] Script;     // mod/coop.lua

        /// <summary>Raise when Setup.Run starts making copies differently, so installed copies are rebuilt.</summary>
        const int CopyFormat = 4; // paired sessions and per-install file receipts

        /// <summary>Differs between versions of the mod. Line ends do not count.</summary>
        public int BuildNumber
        {
            get
            {
                uint h = 17;
                foreach (byte b in Script) if (b != 13) h = unchecked(h * 31 + b);
                h = unchecked(h * 31 + CopyFormat);
                return (int)(h & 0x7FFFFFFF);
            }
        }
    }

    // Inspect the active data archive. A downloaded .ftl in a mod manager's
    // library doesn't mean the player has actually applied it.
    static class ExistingMods
    {
        internal const string Config = "data/hyperspace.xml";
        const string Script = "<script>data/coop.lua</script>";

        // Hyperspace accepts XML fragments that a strict XML parser rejects.
        // Mask comments and CDATA without changing indices in the original.
        static string Active(string text)
        {
            return Regex.Replace(text, @"(?s)<!--.*?-->|<!\[CDATA\[.*?\]\]>", m => new string(' ', m.Length));
        }

        internal static string Detect(string folder)
        {
            var dat = new PkgArchive(Path.Combine(folder, "ftl.dat"));
            bool configured = dat.Contains(Config);
            if (dat.Contains("data/coop.lua"))
                throw new IOException("FTL Co-op is already in this game archive. Use its matching setup to update or uninstall.");
            string xml = configured ? Active(dat.ConfigText()) : "";
            bool multiverse = Regex.IsMatch(xml, @"(?i)multiverse|<prefix>\s*(?:mv|mvm|mvhs)\s*</prefix>") ||
                dat.Paths.Any(p => p.IndexOf("multiverse", StringComparison.OrdinalIgnoreCase) >= 0);
            bool overhaul = dat.Contains("data/is_overhaul_mod.xml");
            if ((multiverse || overhaul) && !configured)
                throw new IOException("Found " + (multiverse ? "Multiverse" : "an overhaul") +
                    " without an active Hyperspace configuration. Repair that mod first or use clean FTL.");
            if (multiverse) return "Multiverse (Hyperspace)";
            if (overhaul) return "a Hyperspace overhaul";
            if (configured || File.Exists(Path.Combine(folder, "Hyperspace.dll"))) return "Hyperspace";
            return null;
        }

        internal static string Warning(string mod, string folder, bool direct)
        {
            return "Detected " + mod + " in\r\n" + folder + "\r\n\r\n" +
                "Co-op will use Hyperspace 1.23.2 and keep existing mod scripts. Both players need the same mods, versions and load order. " +
                "Other mods may cause crashes or desyncs. Multiverse compatibility is experimental.\r\n\r\n" +
                (direct ? "Setup will replace FTLGame.exe and ftl.dat and update the Hyperspace runtime if needed. It will back up saves and profiles and keep the previous mod files for uninstall. Choose No to use a separate copy instead.\r\n\r\nInstall on top of this mod?"
                        : "Your original game folder will stay unchanged.\r\n\r\nBuild the co-op copy using these mods?");
        }

        static Match Single(string active, string pattern, string name)
        {
            var matches = Regex.Matches(active, pattern);
            if (matches.Count != 1)
                throw new InvalidDataException("Cannot safely merge hyperspace.xml. Expected one " + name + " section. Use a clean FTL source.");
            return matches[0];
        }

        internal static string Merge(string xml, string prefix)
        {
            string active = Active(xml);
            if (active.Contains("data/coop.lua")) throw new InvalidDataException("Co-op is already registered in hyperspace.xml.");
            var version = Regex.Match(active, @"<version>\s*[\^~>= ]*(\d+\.\d+\.\d+)");
            Version required;
            if (version.Success && Version.TryParse(version.Groups[1].Value, out required) && required > new Version(1,23,2))
                throw new InvalidDataException("This mod requires a newer Hyperspace version than co-op's 1.23.2. Use a clean FTL source.");

            // Some overhauls omit optional sections. Add defaults only when
            // there is no existing element and the document has a single root.
            string extra = "";
            if (!Regex.IsMatch(active, @"</?scripts\b")) extra += "<scripts/>";
            if (!Regex.IsMatch(active, @"</?seeds\b")) extra += "<seeds/>";
            if (!Regex.IsMatch(active, @"</?(?:saveFile|prefix)\b"))
                extra += "<saveFile><prefix>hs</prefix><inheritMode>0</inheritMode></saveFile>";
            if (extra.Length != 0)
            {
                Single(active, @"<FTL\s*>", "FTL");
                int at = Single(active, @"</FTL\s*>", "closing FTL").Index;
                xml = xml.Insert(at, extra);
                active = active.Insert(at, extra);
            }
            var scripts = Single(active, @"<scripts\s*/?>", "scripts");
            var save = Single(active, @"<prefix>\s*[^<]*</prefix\s*>", "save prefix");
            var file = Single(active, @"(?s)<saveFile\s*>.*?</saveFile\s*>", "saveFile");
            if (save.Index < file.Index || save.Index + save.Length > file.Index + file.Length)
                throw new InvalidDataException("Cannot identify the Hyperspace save prefix.");
            var seeds = Single(active, @"<seeds\b[^>]*>", "seeds");
            var edits = new Dictionary<Match,string>();
            if (scripts.Value.Contains("/"))
                edits.Add(scripts, "<scripts>" + Script + "</scripts>");
            else
            {
                var end = Single(active, @"</scripts\s*>", "closing scripts");
                if (end.Index < scripts.Index) throw new InvalidDataException("Invalid scripts section in hyperspace.xml.");
                edits.Add(end, Script + end.Value);
            }
            edits.Add(save, "<prefix>" + prefix + "</prefix>");
            string options = seeds.Value;
            foreach (var key in new[] { "enabled", "allowUnlocks", "allowAchievements" })
            {
                var attr = new Regex(@"\s" + key + @"\s*=\s*(['""])[^'""]*\1");
                string value = " " + key + "=\"true\"";
                options = attr.IsMatch(options) ? attr.Replace(options, value) : options.Insert(6, value);
            }
            edits.Add(seeds, options);
            foreach (var change in edits.OrderByDescending(kv => kv.Key.Index))
                xml = xml.Remove(change.Key.Index, change.Key.Length).Insert(change.Key.Index, change.Value);
            return xml;
        }
    }

    static class Setup
    {
        internal const string RuntimeHash = "76DF0AEDDADA8BE9CABEFD917964C9603C1BB5D4C08943362A463050996A746A";
        const string Stamp = "coop-version.txt";
        /// <summary>Holds the name of the copy's save files, so the launcher can find them.</summary>
        public const string SaveNameFile = "save-name.txt";

        /// <summary>The build of the copy in this folder; 0 if there is none, or an unfinished one.</summary>
        public static int Installed(string dir)
        {
            int build = 0;
            string stamp = Path.Combine(dir, Stamp);
            if (File.Exists(stamp) && File.Exists(Path.Combine(dir, "FTLGame.exe"))) int.TryParse(File.ReadAllText(stamp), out build);
            return build;
        }

        /// <summary>Builds modded copies. The original game folder is only read. Each copy has its own save files.</summary>
        /// <param name="copies">Folder and name of the save files for each copy.</param>
        public static void Run(string game, Parts parts, IDictionary<string, string> copies, Action<string> say)
        {
            foreach (var copy in copies)
            {
                InstallGuard.Separate(game, copy.Key);
                InstallGuard.Validate(copy.Key, copy.Value);
            }
            Dependency.Hyperspace.Verify(parts.Hyperspace);
            Dependency.ForGame(game).Verify(parts.Rollback);
            say("Reading FTL");
            var original = File.ReadAllBytes(Path.Combine(game, "FTLGame.exe"));
            var exe = Bps.IsResult(parts.Rollback, original) ? original : Bps.Apply(parts.Rollback, original);
            using (var sha = System.Security.Cryptography.SHA256.Create())
                if (BitConverter.ToString(sha.ComputeHash(exe)).Replace("-", "") != RuntimeHash)
                    throw new InvalidDataException("The resulting game executable is not the expected FTL 1.6.9.");
            var dat = new PkgArchive(Path.Combine(game, "ftl.dat"));

            if (dat.Contains("data/coop.lua")) throw new IOException("The source already contains co-op.");
            bool configured = dat.Contains(ExistingMods.Config);
            say(configured ? "Keeping existing Hyperspace configuration" : "Adding Hyperspace");
            var dlls = new Dictionary<string, byte[]>();
            using (var zip = new ZipArchive(new MemoryStream(parts.Hyperspace)))
            {
                foreach (var e in zip.Entries)
                {
                    if (!Regex.IsMatch(e.Name, @"\.(ftl|dll)$")) continue;
                    var ms = new MemoryStream();
                    using (var s = e.Open()) s.CopyTo(ms);
                    if (e.Name.EndsWith(".dll")) dlls[e.Name] = ms.ToArray();
                    else if (!configured) { ms.Position = 0; ModInstaller.Install(dat, ms); }
                }
            }
            if (!dlls.ContainsKey("Hyperspace.dll")) throw new InvalidDataException("The Hyperspace download is incomplete");

            string config = dat.ConfigText();
            dat.Write("data/coop.lua", parts.Script);

            foreach (var copy in copies)
            {
                string dir = InstallGuard.Safe(copy.Key) + ".stage-" + Guid.NewGuid().ToString("N");
                say("Writing " + dir);
                Directory.CreateDirectory(dir);

                dat.Write(ExistingMods.Config, Encoding.UTF8.GetBytes(ExistingMods.Merge(config, copy.Value)));
                dat.Save(Path.Combine(dir, "ftl.dat"));
                File.WriteAllBytes(Path.Combine(dir, "FTLGame.exe"), exe);
                foreach (var name in new[] { "bass.dll", "bassmix.dll", "steam_api.dll", "steam_wrapper.dll" })
                    if (File.Exists(Path.Combine(game, name))) File.Copy(Path.Combine(game, name), Path.Combine(dir, name), true);
                foreach (var dll in dlls) File.WriteAllBytes(Path.Combine(dir, dll.Key), dll.Value);
                File.WriteAllText(Path.Combine(dir, SaveNameFile), copy.Value);
                File.WriteAllText(Path.Combine(dir, Stamp), parts.BuildNumber.ToString());
                InstallGuard.Publish(dir, InstallGuard.Safe(copy.Key), copy.Value);
            }
        }

    }
}
