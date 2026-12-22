using System;
using System.Collections.Concurrent;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;

namespace FtlCoop
{
    /// <summary>A message between the two launchers: a word and its fields.</summary>
    sealed class Message
    {
        public string Word;
        public string[] Fields;

        public int Int(int i)
        {
            int n;
            return i < Fields.Length && int.TryParse(Fields[i], out n) ? n : 0;
        }

        /// <summary>The rest of the line from field i on, for names with spaces.</summary>
        public string Rest(int i) { return i < Fields.Length ? string.Join(" ", Fields, i, Fields.Length - i) : ""; }
    }

    /// <summary>
    /// The lobby's connection between the two launchers. It is open from joining until one of them leaves,
    /// also while playing, so the launchers can start the games together and go back to a save together.
    /// One text message per line.
    /// </summary>
    sealed class LobbyLink
    {
        public const int Port = Lan.Port + 1;
        public const int Protocol = 3;

        readonly Peer client;
        readonly Stream stream;
        readonly BlockingCollection<byte[]> outbox = new BlockingCollection<byte[]>(96);
        readonly Action<Message> heard;
        readonly Action closed;
        volatile bool over;
        /// <summary>The other PC's address on a home network; null over Steam.</summary>
        public readonly IPAddress Other;

        /// <param name="client">On a home network or over Steam.</param>
        public LobbyLink(Peer client, Action<Message> heard, Action closed)
        {
            this.client = client;
            this.heard = heard;
            this.closed = closed;
            stream = client.Stream;
            stream.WriteTimeout = 15000;
            var tcp = client as TcpPeer;
            Other = tcp != null ? tcp.Address : null;
            new Thread(Listen) { IsBackground = true }.Start();
            new Thread(Speak) { IsBackground = true }.Start();
        }

        public static Peer Connect(IPAddress to, byte[] invite)
        {
            var c = new TcpClient();
            var wait = c.BeginConnect(to, Port, null, null);
            if (!wait.AsyncWaitHandle.WaitOne(4000) || !c.Connected) { c.Close(); throw new SocketException((int)SocketError.TimedOut); }
            c.EndConnect(wait);
            try { Pairing.Authenticate(c.GetStream(), invite, false, "lobby"); return new TcpPeer(c); }
            catch { c.Close(); throw; }
        }

        public void Send(params object[] fields)
        {
            Write(Encoding.UTF8.GetBytes(string.Join(" ", fields).Replace('\n', ' ').Replace('\r', ' ') + "\n"));
        }

        void Write(byte[] line)
        {
            try { if (!over && !outbox.TryAdd(line)) Close(); }
            catch (InvalidOperationException) { } // just closed
        }

        // Sends in order on its own thread, so a slow link does not block the window
        void Speak()
        {
            try
            {
                foreach (var m in outbox.GetConsumingEnumerable())
                {
                    if (over) return;
                    stream.Write(m, 0, m.Length);
                }
            }
            catch (IOException) { Close(); }
            catch (ObjectDisposedException) { Close(); }
        }

        static bool ValidId(string value) { Guid id; return Guid.TryParseExact(value, "N", out id); }

        void Listen()
        {
            try
            {
                var line = new MemoryStream();
                var rate = System.Diagnostics.Stopwatch.StartNew();
                int messages = 0;
                stream.ReadTimeout = 20000;
                while (!over)
                {
                    int b = stream.ReadByte();
                    if (b < 0) break;
                    if (b != '\n') { if (line.Length > 4000) break; line.WriteByte((byte)b); continue; }
                    if (rate.ElapsedMilliseconds >= 1000) { messages = 0; rate.Restart(); }
                    if (++messages > 80) break;
                    var parts = Encoding.UTF8.GetString(line.ToArray()).Split(' ');
                    line.SetLength(0);
                    var m = new Message { Word = parts[0], Fields = new string[parts.Length - 1] };
                    Array.Copy(parts, 1, m.Fields, 0, m.Fields.Length);
                    if (m.Word == "UPDATE") break; // legacy binary payloads are unsupported
                    if (m.Fields.Length > 32 || Array.Exists(m.Fields, f => Array.Exists(f.ToCharArray(), char.IsControl))) break;
                    if (m.Word == "CHECKPOINTS" && (m.Fields.Length != 2 || !ValidId(m.Fields[0]) || (m.Fields[1] != "-" && !ValidId(m.Fields[1])))) break;
                    if (m.Word == "REWIND" && (m.Fields.Length != 2 || !ValidId(m.Fields[0]))) break;
                    heard(m);
                }
            }
            catch (IOException) { }
            catch (ObjectDisposedException) { }
            Close();
        }

        public void Close()
        {
            if (over) return;
            over = true;
            outbox.CompleteAdding();
            try { client.Dispose(); } catch (SocketException) { }
            closed();
        }
    }

    /// <summary>Waits for the other player's launcher to join the lobby on a home network. Over Steam, see Steam.Listen.</summary>
    sealed class LobbyDoor
    {
        readonly TcpListener listener;
        volatile bool closed;

        /// <summary>Throws SocketException when this PC already hosts.</summary>
        public LobbyDoor(bool here, byte[] invite, Action<Peer> arrived)
        {
            listener = new TcpListener(here ? IPAddress.Loopback : IPAddress.Any, LobbyLink.Port) { ExclusiveAddressUse = true };
            listener.Start(2);
            new Thread(() =>
            {
                while (!closed)
                {
                    TcpClient c;
                    try { c = listener.AcceptTcpClient(); }
                    catch (SocketException) { return; }
                    catch (ObjectDisposedException) { return; }
                    try { Pairing.Authenticate(c.GetStream(), invite, true, "lobby"); arrived(new TcpPeer(c)); }
                    catch (IOException) { c.Close(); }
                    catch (SocketException) { c.Close(); }
                }
            }) { IsBackground = true }.Start();
        }

        public void Close()
        {
            closed = true;
            listener.Stop();
        }
    }
}
