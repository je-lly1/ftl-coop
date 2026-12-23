using System;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace FtlCoop
{
    // Off-screen forms. Connect the normal launcher listeners over loopback.
    static class LauncherChecks
    {
        const BindingFlags Private = BindingFlags.NonPublic | BindingFlags.Instance;
        static FieldInfo Field(string name) => typeof(Launcher).GetField(name, Private);
        static object Call(Launcher f, string name, params object[] args) =>
            typeof(Launcher).GetMethod(name, Private).Invoke(f, args);
        static void Require(bool ok, string message) { if (!ok) throw new Exception(message); }
        static Stage Page(Launcher f) => (Stage)Field("page").GetValue(f);
        static Control Ready(Launcher f) => Page(f).Controls.Cast<Control>().Single(c => c.Text == "Ready");

        static Launcher Create(string name)
        {
            var f = (Launcher)Activator.CreateInstance(typeof(Launcher), Private, null, new object[]{new string[0]}, null);
            ((NotifyIcon)Field("tray").GetValue(f)).Visible = false;
            ((System.Windows.Forms.Timer)Field("timer").GetValue(f)).Stop();
            var home = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, name);
            Field("home").SetValue(f,home);
            Field("backups").SetValue(f,new Backups(home,"test_" + name));
            f.ShowInTaskbar = false;
            f.Opacity = 0;
            f.Show();
            return f;
        }

        static void Archive(Launcher f, string script, byte eventData)
        {
            var folder = Path.Combine((string)Field("home").GetValue(f), "game");
            Directory.CreateDirectory(folder);
            var empty = Path.Combine(folder, "empty");
            File.WriteAllBytes(empty,new byte[]{80,75,71,10,0,16,0,20,0,0,0,0,0,0,0,0});
            var data = new PkgArchive(empty);
            data.Write("data/coop.lua",Encoding.UTF8.GetBytes(script));
            data.Write("data/events.xml",new byte[]{eventData});
            data.Save(Path.Combine(folder,"ftl.dat"));
            File.WriteAllBytes(Path.Combine(folder,"Hyperspace.dll"),new byte[]{1});
            using (var sha = System.Security.Cryptography.SHA256.Create())
                File.WriteAllLines(Path.Combine(folder,"ftl-coop-files.txt"), new[]{"ftl.dat","Hyperspace.dll"}
                    .Select(x => x+"|"+BitConverter.ToString(sha.ComputeHash(File.ReadAllBytes(Path.Combine(folder,x))))));
        }

        [System.Runtime.InteropServices.DllImport("user32.dll")]
        static extern IntPtr SendMessage(IntPtr window, int message, IntPtr wParam, IntPtr lParam);

        static void CheckResize(Launcher f)
        {
            Require(f.FormBorderStyle==FormBorderStyle.Sizable && f.MaximizeBox,"Fixed border");
            int corner=((f.Bottom-2)<<16) | ((f.Right-2)&65535);
            Require(SendMessage(f.Handle,0x84,IntPtr.Zero,(IntPtr)corner).ToInt32()==17,"Bottom right resize grip");
            var ready=Ready(f);
            foreach(var size in new[]{new Size(1100,720),new Size(1200,550),new Size(800,450)})
            {
                f.ClientSize=size;
                Call(f,"OnResizeEnd",EventArgs.Empty);
                Require(f.ClientSize==size && Ready(f)==ready && ready.Enabled,"Lost manual size or lobby");
                CheckPage(f);
            }
        }

        static void CheckPage(Launcher f)
        {
            var page=Page(f);
            Require(f.ClientRectangle.Contains(page.Bounds) && Math.Abs(page.Width*9-page.Height*16)<=8,"Page stretched");
            Require(Math.Abs(page.Left*2+page.Width-f.ClientSize.Width)<=1 &&
                Math.Abs(page.Top*2+page.Height-f.ClientSize.Height)<=1,"Page off center");
            Require(page.Items.All(x => page.ClientRectangle.Contains(x.Bounds)), "Clipped drawing");
            Require(page.Controls.Cast<Control>().All(c => page.ClientRectangle.Contains(c.Bounds)), "Clipped control");
        }

        static void CheckLayout(Launcher f, Rectangle area, string name)
        {
            Call(f,"FitToArea",area);
            var page=Page(f);
            Require(area.Contains(f.Bounds) && page.Size == f.ClientSize, "Frame outside work area");
            CheckPage(f);
            using (var image=new Bitmap(page.Width,page.Height))
            {
                page.DrawToBitmap(image,page.ClientRectangle);
                image.Save(Path.Combine(AppDomain.CurrentDomain.BaseDirectory,name+".png"));
            }
            Console.WriteLine(name+" "+page.Size);
        }

        static void CheckLobby(Launcher host, Launcher guest, string script, byte events, Compatibility result, bool match)
        {
            Archive(host,"a\n",1);
            Archive(guest,script,events);
            var listener=new TcpListener(IPAddress.Loopback,0);
            listener.Start();
            try
            {
                var client=new TcpClient("127.0.0.1",((IPEndPoint)listener.LocalEndpoint).Port);
                var peer=listener.AcceptTcpClient();
                var forms=new[]{host,guest};
                foreach(var f in forms)
                {
                    Call(f,"ResetAlly");
                    Field("hosting").SetValue(f,f==host);
                    Field("link").SetValue(f,Call(f,"Connect",new TcpPeer(f==host?peer:client)));
                    Call(f,"Hello");
                    Call(f,"ShowLobby");
                }
                for(int i=0;i<500;i++)
                {
                    Application.DoEvents();
                    if(forms.All(f => (Compatibility)Field("comparison").GetValue(f)==result &&
                        (result!=Compatibility.Archive || Field("allyDigest").GetValue(f)!=null) &&
                        (!match || Field("partner").GetValue(f)!=null))) break;
                    Thread.Sleep(10);
                }
                foreach(var f in forms)
                {
                    Require((Compatibility)Field("comparison").GetValue(f)==result,"HELLO classification");
                    if(result==Compatibility.Archive) Require(Field("allyDigest").GetValue(f)!=null,"Content message");
                    Require(Ready(f).Enabled==match,"Unexpected Ready state");
                    if(!match) Require(((string)Call(f,"MenuCompatibility")).Contains("FTL data differs"),
                        "In-game lobby did not explain the archive mismatch");
                    Require((Field("partner").GetValue(f)!=null)==match,"Checkpoint identity");
                }
                if(result==Compatibility.Archive)
                {
                    CheckLayout(host,new Rectangle(-1920,0,1920,1040),match?"equivalent":"blocked");
                    CheckLayout(host,new Rectangle(0,0,2560,1400),match?"large":"warning");
                    Require(Ready(host).Enabled==match,"Lost lobby state while moving");
                    if(match) CheckResize(guest);
                }
                foreach(var f in forms)
                {
                    Call(f,"MenuAction",8,0);
                    Require((bool)Field("meReady").GetValue(f)==match,"In-game Ready gate");
                    Call(f,"MenuAction",8,0);
                    Require(!(bool)Field("meReady").GetValue(f),"In-game Unready");
                }
                Console.WriteLine(result+" Ready="+match);
            }
            finally
            {
                listener.Stop();
                Call(host,"CloseLobby");
                Call(guest,"CloseLobby");
            }
        }

        [STAThread]
        static void Main()
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            foreach(bool direct in new[]{false,true})
            {
                Require(Launcher.OpenTitle(direct,new string[0],false),"Default launch bypassed title");
                Require(!Launcher.OpenTitle(direct,new[]{"--launcher"},false),"Recovery launched FTL");
                Require(!Launcher.OpenTitle(direct,new string[0],true),"Pending restore launched FTL");
            }
            Require(Launcher.OpenTitle(true,new[]{"--host"},false),"Steam argument used as a lobby command");
            using(var host=Create("host"))
            using(var guest=Create("guest"))
            {
                CheckLayout(host,new Rectangle(0,0,2560,1400),"install");
                CheckLayout(host,new Rectangle(0,0,1366,728),"small");
                foreach(var dpi in new[]{1f,1.25f,1.5f,2f})
                foreach(var area in new[]{new Rectangle(0,0,2560,1400),new Rectangle(-1920,0,1920,1040)})
                {
                    var factor=Launcher.OpeningScale(area,dpi);
                    Require(factor>=1.25f && factor*960<=area.Width-32 && factor*540<=area.Height-64,"Bad automatic size");
                }
                CheckLobby(host,guest,"a\n",1,Compatibility.Match,true);
                CheckLobby(host,guest,"a\r\n",1,Compatibility.Archive,true);
                CheckLobby(host,guest,"a\n",2,Compatibility.Archive,false);
            }
        }
    }
}
