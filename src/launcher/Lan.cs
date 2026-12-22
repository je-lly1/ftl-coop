using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Threading;

namespace FtlCoop
{
    /// <summary>
    /// Finds hosts on the local network. The joining PC asks everyone; hosts answer with their name. That
    /// way only the host's firewall has to let anything in, which it must do for the game itself anyway.
    /// </summary>
    static class Lan
    {
        public const int Port = 47700;
        const string Question = "FTL-COOP?", Answer = "FTL-COOP!";

        /// <summary>Answers until the returned socket is closed.</summary>
        public static UdpClient AnswerQuestions(Func<string> name)
        {
            var socket = new UdpClient(new IPEndPoint(IPAddress.Any, Port));
            Start(() =>
            {
                while (true)
                {
                    var from = new IPEndPoint(IPAddress.Any, 0);
                    try
                    {
                        if (Encoding.UTF8.GetString(socket.Receive(ref from)) != Question) continue;
                        var answer = Encoding.UTF8.GetBytes(Answer + name());
                        socket.Send(answer, answer.Length, from);
                    }
                    catch (ObjectDisposedException) { return; }
                    catch (SocketException e) { if (e.SocketErrorCode != SocketError.ConnectionReset) return; }
                }
            });
            return socket;
        }

        /// <summary>Reports address and name of each host that answers, until the returned socket is closed.</summary>
        public static UdpClient FindHosts(Action<IPAddress, string> found)
        {
            var socket = new UdpClient(new IPEndPoint(IPAddress.Any, 0)) { EnableBroadcast = true };
            var question = Encoding.UTF8.GetBytes(Question);
            Start(() =>
            {
                while (true)
                {
                    foreach (var to in BroadcastAddresses())
                        try { socket.Send(question, question.Length, new IPEndPoint(to, Port)); }
                        catch (ObjectDisposedException) { return; }
                        catch (SocketException) { } // this network is down
                    Thread.Sleep(1500);
                }
            });
            Start(() =>
            {
                while (true)
                {
                    var from = new IPEndPoint(IPAddress.Any, 0);
                    try
                    {
                        string text = Encoding.UTF8.GetString(socket.Receive(ref from));
                        if (text.StartsWith(Answer) && text.Length < 100) found(from.Address, text.Substring(Answer.Length));
                    }
                    catch (ObjectDisposedException) { return; }
                    catch (SocketException e) { if (e.SocketErrorCode != SocketError.ConnectionReset) return; }
                }
            });
            return socket;
        }

        static void Start(ThreadStart work) { new Thread(work) { IsBackground = true }.Start(); }

        static IEnumerable<UnicastIPAddressInformation> OwnNetworks()
        {
            return from n in NetworkInterface.GetAllNetworkInterfaces()
                   where n.OperationalStatus == OperationalStatus.Up && n.NetworkInterfaceType != NetworkInterfaceType.Loopback
                   from a in n.GetIPProperties().UnicastAddresses
                   where a.Address.AddressFamily == AddressFamily.InterNetwork && a.IPv4Mask != null
                   select a;
        }

        static List<IPAddress> BroadcastAddresses()
        {
            var all = new List<IPAddress> { IPAddress.Broadcast, IPAddress.Loopback };
            foreach (var a in OwnNetworks())
            {
                byte[] ip = a.Address.GetAddressBytes(), mask = a.IPv4Mask.GetAddressBytes();
                all.Add(new IPAddress(ip.Select((b, i) => (byte)(b | ~mask[i])).ToArray()));
            }
            return all;
        }

        /// <summary>This PC's addresses in home networks, to type in on the other PC if it finds nothing.</summary>
        public static string OwnAddresses()
        {
            // An adapter without a gateway, such as one for virtual machines, does not lead to the other PC
            var withGateway = NetworkInterface.GetAllNetworkInterfaces()
                .Where(n => n.OperationalStatus == OperationalStatus.Up && n.GetIPProperties().GatewayAddresses.Any(g => g.Address.AddressFamily == AddressFamily.InterNetwork))
                .SelectMany(n => n.GetIPProperties().UnicastAddresses)
                .Where(a => a.Address.AddressFamily == AddressFamily.InterNetwork).Select(a => a.Address.ToString()).ToList();
            return string.Join(" or ", withGateway);
        }
    }
}
