// Test tool: stands between the two bridges and behaves like a bad connection.
// BadLink <listen port> <target port> <delay ms, one way> <jitter ms> <stalls, % of chunks> <stall ms> <cut every s> <cut for s> [KB/s]
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using System.Threading;

static class BadLink
{
    static int delay, jitter, stallPercent, stall, cutEvery, cutFor, speed;
    static long bytes;
    static readonly Stopwatch clock = Stopwatch.StartNew();
    static readonly Random random = new Random(1);

    static void Main(string[] a)
    {
        delay = int.Parse(a[2]); jitter = int.Parse(a[3]); stallPercent = int.Parse(a[4]); stall = int.Parse(a[5]);
        cutEvery = int.Parse(a[6]); cutFor = int.Parse(a[7]); speed = a.Length > 8 ? int.Parse(a[8]) : 0;
        var listener = new TcpListener(IPAddress.Loopback, int.Parse(a[0]));
        listener.Start();
        new Thread(() => { while (true) { Thread.Sleep(5000); Console.WriteLine(clock.ElapsedMilliseconds / 1000 + " s: " + Interlocked.Exchange(ref bytes, 0) / 5120 + " KB/s"); } }) { IsBackground = true }.Start();
        while (true)
        {
            var one = listener.AcceptTcpClient();
            try
            {
                var two = new TcpClient("127.0.0.1", int.Parse(a[1]));
                one.NoDelay = two.NoDelay = true;
                Console.WriteLine(clock.ElapsedMilliseconds / 1000 + " s: connected");
                Pump(one, two); Pump(two, one);
            }
            catch (SocketException) { one.Close(); }
        }
    }

    static bool Cut { get { return cutEvery > 0 && clock.ElapsedMilliseconds / 1000 % cutEvery >= cutEvery - cutFor; } }

    // Like TCP over a lossy link: everything arrives, in order, but late
    static void Pump(TcpClient from, TcpClient to)
    {
        var queue = new Queue<KeyValuePair<long, byte[]>>();
        bool open = true;
        new Thread(() =>
        {
            long last = 0;
            var buffer = new byte[16384];
            try
            {
                int n;
                while ((n = from.GetStream().Read(buffer, 0, buffer.Length)) > 0)
                {
                    var chunk = new byte[n];
                    Array.Copy(buffer, chunk, n);
                    lock (queue)
                    {
                        long due = clock.ElapsedMilliseconds + delay;
                        lock (random) { due += random.Next(jitter + 1); if (random.Next(100) < stallPercent) due += stall; }
                        last = Math.Max(last, due) + (speed > 0 ? n / speed : 0);
                        queue.Enqueue(new KeyValuePair<long, byte[]>(last, chunk));
                    }
                    if (speed > 0) while (true) { lock (queue) if (queue.Count < 200) break; Thread.Sleep(1); }
                }
            }
            catch (Exception) { }
            open = false;
        }) { IsBackground = true }.Start();
        new Thread(() =>
        {
            try
            {
                while (true)
                {
                    byte[] chunk = null;
                    lock (queue)
                    {
                        if (queue.Count > 0 && queue.Peek().Key <= clock.ElapsedMilliseconds && !Cut) chunk = queue.Dequeue().Value;
                        else if (queue.Count == 0 && !open) break;
                    }
                    if (chunk == null) { Thread.Sleep(1); continue; }
                    to.GetStream().Write(chunk, 0, chunk.Length);
                    Interlocked.Add(ref bytes, chunk.Length);
                }
            }
            catch (Exception) { }
            from.Close(); to.Close();
        }) { IsBackground = true }.Start();
    }
}
