using System;
using System.IO;
using System.Security.Cryptography;
using System.Text;

namespace FtlCoop
{
    // Proof of possession for trusted LANs. Never broadcast the invite or write it to disk.
    static class Pairing
    {
        public static byte[] RandomBytes()
        {
            var bytes = new byte[16];
            using (var rng = RandomNumberGenerator.Create()) rng.GetBytes(bytes);
            return bytes;
        }

        public static string Code(byte[] key) { return Convert.ToBase64String(key).TrimEnd('=').Replace('+','-').Replace('/','_'); }

        public static byte[] Parse(string code)
        {
            try
            {
                var key = Convert.FromBase64String(code.Replace('-','+').Replace('_','/') + "==");
                return key.Length == 16 && Code(key) == code ? key : null;
            }
            catch (FormatException) { return null; }
        }

        static byte[] Receive(Stream stream, int size)
        {
            var data = new byte[size];
            for (int i = 0, got; i < size; i += got)
                if ((got = stream.Read(data, i, size - i)) == 0) throw new IOException("Peer disconnected.");
            return data;
        }

        static byte[] Proof(byte[] key, bool host, string channel, byte[] server, byte[] client)
        {
            using (var mac = new HMACSHA256(key))
                return mac.ComputeHash(Encoding.ASCII.GetBytes("ftl/2/" + channel + (host ? "/host/" : "/guest/") + Code(server) + Code(client)));
        }

        public static void Authenticate(Stream stream, byte[] key, bool host, string channel)
        {
            if (key == null || key.Length != 16) throw new IOException("Missing LAN invite.");
            stream.ReadTimeout = stream.WriteTimeout = 5000;
            var mine = RandomBytes();
            stream.Write(mine, 0, mine.Length);
            var theirs = Receive(stream, mine.Length);
            var server = host ? mine : theirs;
            var client = host ? theirs : mine;
            var proof = Proof(key, host, channel, server, client);
            stream.Write(proof, 0, proof.Length);
            var expected = Proof(key, !host, channel, server, client);
            var actual = Receive(stream, expected.Length);
            int diff = 0;
            for (int i = 0; i < actual.Length; i++) diff |= expected[i] ^ actual[i];
            if (diff != 0) throw new IOException("Invalid LAN invite.");
            stream.ReadTimeout = stream.WriteTimeout = -1;
        }
    }
}
