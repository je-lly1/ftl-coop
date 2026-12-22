using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Security.Cryptography;

namespace FtlCoop
{
    /// <summary>A copy of the co-op run's save, as it was on arriving at one beacon.</summary>
    sealed class Backup
    {
        public string File;
        public DateTime Time;
        public int Sector, Beacons;
        public string Ship, Key;
        public string Token { get { return Key == null ? null : Sector + ":" + Beacons + ":" + Key; } }

        public string Label
        {
            get
            {
                string day = Time.Date == DateTime.Today ? "today" : Time.Date == DateTime.Today.AddDays(-1) ? "yesterday" : Time.ToString("d", CultureInfo.CurrentCulture);
                return "Sector " + Sector + ", beacon " + Beacons + "   " + day + " " + Time.ToString("HH:mm", CultureInfo.InvariantCulture);
            }
        }
    }

    /// <summary>
    /// Keeps the last few saves of the co-op run. FTL writes its save on arriving at each beacon; a copy
    /// is made each time, so the two players can go back to the same jump together.
    /// </summary>
    sealed class Backups
    {
        public const int Keep = 12;
        readonly string folder, save;
        DateTime seen;
        long seenSize = -1;
        DateTime changedAt;
        List<Backup> cached;
        public string Warning { get; private set; }
        public void Refresh() { cached = null; }
        public string Summary {
            get {
                var latest = List().FirstOrDefault();
                if (Warning != null) return Warning;
                return latest == null ? "No backup yet" : "Last backup " + latest.Time.ToString("g");
            }
        }

        /// <param name="saveName">The copy's name for its save files, see Setup.Run.</param>
        public Backups(string home, string saveName)
        {
            folder = Path.Combine(home, "backups");
            save = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), "My Games", "FasterThanLight", "hs_" + saveName + "_continue.sav");
        }

        public bool HasSave { get { return File.Exists(save); } }

        /// <summary>Reads what FTL's save tells about the run, or null if it is not a save of a known kind.</summary>
        public static Backup Read(byte[] data)
        {
            try
            {
                using (var r = new BinaryReader(new MemoryStream(data), Encoding.UTF8))
                {
                    int format = r.ReadInt32();
                    if (format != 11 && format != 9 && format != 2) return null;
                    if (format == 11) r.ReadInt32(); // random native
                    int advanced = r.ReadInt32(), difficulty = r.ReadInt32();
                    if (advanced < 0 || advanced > 1 || difficulty < 0 || difficulty > 2) return null;
                    r.ReadInt32(); // ships defeated
                    int beacons = r.ReadInt32();
                    r.ReadInt32(); // scrap collected
                    r.ReadInt32(); // crew hired
                    string ship = Text(r);
                    Text(r); // the ship's type
                    int sector = r.ReadInt32();
                    if (sector < 1 || sector > 8 || beacons < 0 || beacons > 1000) return null;
                    var raw = Encoding.ASCII.GetString(data);
                int mark = raw.IndexOf("coop_", StringComparison.Ordinal);
                string key = null;
                if (mark >= 0)
                {
                    var fields = Variables(data, mark);
                    if (fields == null || !CompleteTail(data, mark)) return null;
                    int lo, hi, place, generation;
                    if (fields.TryGetValue("coop_run_lo", out lo) && fields.TryGetValue("coop_run_hi", out hi) &&
                        fields.TryGetValue("coop_place", out place) && fields.TryGetValue("coop_gen", out generation) &&
                        lo > 0 && lo <= 65536 && hi > 0 && hi <= 65536 && place > 0 && place <= 16777216 &&
                        generation > 0 && generation <= 16777216)
                        key = lo + "-" + hi + "-" + place + "-" + generation + "-" + difficulty + advanced;
                }
                else if (!CompleteTail(data, (int)r.BaseStream.Position)) return null;
                return new Backup { Key = key, Sector = sector, Beacons = beacons, Ship = ship };
                }
            }
            catch (EndOfStreamException) { return null; }
        }

        // Read a counted Hyperspace variable table, including non-coop keys.
        // Walk back from the first mod record to allow other variables before it.
        static Dictionary<string,int> Variables(byte[] data, int first)
        {
            int start = first - 4;
            for (int prior = 0; prior < 4096 && start >= 4; prior++)
            {
                int n = BitConverter.ToInt32(data, start - 4);
                if (n > prior && n <= 4096)
                {
                    var vars = new Dictionary<string,int>();
                    int pos = start;
                    for (int i = 0; i < n; i++)
                    {
                        if (pos > data.Length - 8) break;
                        int len = BitConverter.ToInt32(data, pos);
                        if (len < 1 || len > 256 || len > data.Length - pos - 8) break;
                        string name = Encoding.ASCII.GetString(data, pos + 4, len);
                        if (name.Any(char.IsControl) || vars.ContainsKey(name)) break;
                        pos += 8 + len;
                        vars.Add(name, BitConverter.ToInt32(data, pos - 4));
                        if (i == n - 1 && vars.Keys.Any(k => k.StartsWith("coop_", StringComparison.Ordinal)) &&
                            pos <= data.Length - 12) return vars;
                    }
                }
                int before = start;
                for (int len = 1; len <= 256 && start >= len + 8; len++)
                    if (BitConverter.ToInt32(data, start - len - 8) == len) { start -= len + 8; break; }
                if (start == before) break;
            }
            return null;
        }

        // The supported co-op saves end with a counted vector of event names.
        // Fail closed on unknown tails. This is a structural check, not an FTL load.
        static bool CompleteTail(byte[] data, int from)
        {
            int pos = data.Length;
            for (int count = 1; count <= 4096; count++)
            {
                int end = pos;
                for (int len = 1; len <= 256 && pos - len - 8 >= from; len++)
                {
                    if (data[pos - len] < 32) break;
                    if (BitConverter.ToInt32(data, pos - len - 4) == len) { pos -= len + 4; break; }
                }
                if (pos == end) return false;
                if (BitConverter.ToInt32(data, pos - 4) == count) return true;
            }
            return false;
        }

        static string Text(BinaryReader r)
        {
            int n = r.ReadInt32();
            if (n < 0 || n > 200) throw new EndOfStreamException();
            return Encoding.UTF8.GetString(r.ReadBytes(n));
        }

        /// <summary>Newest first.</summary>
        public List<Backup> List()
        {
            if (cached != null) return cached;
            var all = new List<Backup>();
            try
            {
                foreach (var f in Directory.GetFiles(folder, "*.sav"))
                {
                    try
                    {
                        var b = Read(File.ReadAllBytes(f));
                        if (b == null) continue;
                        b.File = f;
                        b.Time = File.GetLastWriteTime(f);
                        all.Add(b);
                    }
                    catch (IOException) { Warning = "Some backups could not be read."; }
                    catch (UnauthorizedAccessException) { Warning = "Check backup file permissions."; }
                }
            }
            catch (DirectoryNotFoundException) { }
            catch (IOException) { Warning = "Cannot list backups. Check disk and path."; }
            catch (UnauthorizedAccessException) { Warning = "Check backup folder permissions."; }
            return cached = all.OrderByDescending(b => b.Time).ThenBy(b => b.File, StringComparer.Ordinal).ToList();
        }

        /// <summary>Called now and then: copies the save once FTL has finished writing a new one. True when it did.</summary>
        public bool Check(bool gameExited = false)
        {
            try
            {
                var info = new FileInfo(save);
                if (!info.Exists) { seenSize = -1; changedAt = DateTime.MinValue; return false; }
                if (gameExited || info.LastWriteTimeUtc != seen || info.Length != seenSize)
                {
                    seen = info.LastWriteTimeUtc;
                    seenSize = info.Length;
                    changedAt = DateTime.UtcNow;
                    if (!gameExited) return false;
                }
                if (!gameExited && (changedAt == DateTime.MinValue || DateTime.UtcNow - changedAt < TimeSpan.FromSeconds(2))) return false;
                Refresh();
                bool copied = Copy();
                changedAt = DateTime.MinValue;
                return copied;
            }
            catch (PathTooLongException) { Warning = "Backup failed. Use a shorter install path."; }
            catch (IOException) { Warning = "Backup failed. Check disk space and locked files."; }
            catch (UnauthorizedAccessException) { Warning = "Backup failed. Check folder permissions."; }
            return false;
        }

        bool Copy()
        {
            var data = File.ReadAllBytes(save);
            var about = Read(data);
            if (about == null) { Warning = "Incomplete or unknown save. Previous backups kept."; return false; }
            Warning = null;
            var list = List();
            // An unreadable older checkpoint must not prevent a new backup.
            foreach (var previous in list.Where(b => b.Token == about.Token))
            {
                try { if (File.ReadAllBytes(previous.File).SequenceEqual(data)) return false; }
                catch (IOException) { Warning = "An older checkpoint could not be compared."; }
                catch (UnauthorizedAccessException) { Warning = "An older checkpoint is locked."; }
            }
            Directory.CreateDirectory(folder);
            string path = Path.Combine(folder, Guid.NewGuid().ToString("N").Substring(0,16) + ".sav");
            if (path.Length + 17 >= 260) throw new PathTooLongException();
            Atomic(path, data);
            if (!File.ReadAllBytes(path).SequenceEqual(data)) throw new IOException("Backup verification failed.");
            Refresh();
            // Keep an earlier version even after another save at this beacon.
            // Legacy copies never push a paired checkpoint out of the rotation.
            if (about.Token != null)
                foreach (var old in list.Where(b => b.Token != null).Skip(Keep - 1)) File.Delete(old.File);
            else
                foreach (var old in list.Where(b => b.Token == null).Skip(Keep - 1)) File.Delete(old.File);
            Refresh();
            return true;
        }

        public Backup Find(string token)
        {
            return string.IsNullOrEmpty(token) ? null : List().FirstOrDefault(b => b.Token == token);
        }

        static void Atomic(string path, byte[] bytes)
        {
            string tmp = Path.Combine(Path.GetDirectoryName(path), Guid.NewGuid().ToString("N").Substring(0,16) + ".tmp");
            try
            {
                using (var f = new FileStream(tmp, FileMode.CreateNew, FileAccess.Write))
                {
                    f.Write(bytes, 0, bytes.Length);
                    f.Flush(true);
                }
                if (File.Exists(path)) File.Replace(tmp, path, null);
                else File.Move(tmp, path);
            }
            finally { if (File.Exists(tmp)) File.Delete(tmp); }
        }

        // A durable decision survives a launcher exit. Only a staged local copy can become Continue.
        string Journal { get { return Path.Combine(folder, "restore.pending"); } }
        string Staged { get { return Path.Combine(folder, "restore.stage"); } }
        public bool Pending { get { return File.Exists(Journal); } }
        public string[] Transaction
        {
            get
            {
                string[] fields = File.ReadAllLines(Journal);
                if ((fields.Length != 5 && fields.Length != 6) || (fields[3] != "wait" && fields[3] != "commit")) throw new IOException("Incomplete restore journal.");
                return fields;
            }
        }
        static string Digest(byte[] data)
        {
            using (var sha = SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(data));
        }
        public string Identity
        {
            get
            {
                Directory.CreateDirectory(folder);
                string path = Path.Combine(folder, "launcher.id");
                if (!File.Exists(path)) Atomic(path, Encoding.ASCII.GetBytes(Guid.NewGuid().ToString("N")));
                return File.ReadAllText(path);
            }
        }

        public void Stage(string token, string id, string partner, bool leader)
        {
            if (Pending) throw new IOException("Another restore is pending.");
            Refresh();
            var b = Find(token);
            if (b == null) throw new IOException("Checkpoint missing.");
            byte[] data = File.ReadAllBytes(b.File);
            if (Read(data)?.Token != token) throw new IOException("Checkpoint changed.");
            Directory.CreateDirectory(Path.GetDirectoryName(save));
            var prior = HasSave ? File.ReadAllBytes(save) : null;
            if (prior != null) Atomic(Path.Combine(folder, "before-restore.bak"), prior);
            Atomic(Staged, data);
            if (!File.ReadAllBytes(Staged).SequenceEqual(data)) throw new IOException("Checkpoint staging failed.");
            Atomic(Journal, Encoding.ASCII.GetBytes(string.Join("\n", id, partner, token, leader ? "commit" : "wait",
                Digest(data), prior == null ? "-" : Digest(prior))));
        }

        public void Apply()
        {
            var tx = Transaction;
            byte[] data = File.ReadAllBytes(Staged);
            var token = Read(data)?.Token;
            // A beta.8 journal predates the native settings suffix and original-file digest.
            if (tx.Length == 5 && token != null) token = token.Substring(0, token.LastIndexOf('-'));
            if (Digest(data) != tx[4] || token != tx[2]) throw new IOException("Staged checkpoint is invalid.");
            // A retry can follow a process exit after the replacement, or a later local save.
            var current = HasSave ? File.ReadAllBytes(save) : null;
            if (current == null || !current.SequenceEqual(data))
            {
                if (current != null && (tx.Length == 5 || Digest(current) != tx[5]))
                    Atomic(Path.Combine(folder, "before-retry-" + Guid.NewGuid().ToString("N").Substring(0, 12) + ".bak"), current);
                Atomic(save, data);
            }
            if (!File.ReadAllBytes(save).SequenceEqual(data)) throw new IOException("Continue verification failed. Retry the restore.");
            seen = File.GetLastWriteTimeUtc(save);
            seenSize = data.Length;
            changedAt = DateTime.MinValue;
        }

        public void Finish()
        {
            File.Delete(Journal);
        }
    }
}