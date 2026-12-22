# Compiles the real rewind handlers with an in-memory link and isolated Continue.
# Optional disposable lab files are read only. Never point these at personal saves.
param([string[]]$LabPair = @())
if ($LabPair.Count -ne 0 -and $LabPair.Count -ne 2) { throw 'Supply both test snapshots' }
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
$work=New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString("N").Substring(0,12)))
$vswhere="${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$csc=& $vswhere -products * -find 'MSBuild\**\Roslyn\csc.exe' | Select-Object -First 1
$code=Get-Content -Raw (Join-Path $root 'src/launcher/Launcher.cs')
$handlers=$code.Substring($code.IndexOf('        bool Restoring'))
$handlers=$handlers.Substring(0,$handlers.IndexOf('        // ---'))
$backups=Get-Content -Raw (Join-Path $root 'src/launcher/Backups.cs')
$backups=$backups -replace 'save = Path.Combine\(Environment[^;]+;', 'save = Path.Combine(home, "test.sav");'
if ($backups.Contains('Environment.GetFolderPath')) { throw 'Save isolation failed' }
$test=@'
using System;
using System.Linq;
using System.IO;
using System.Collections.Generic;
namespace FtlCoop {
class Message {
 public string Word; public string[] Fields;
 public Message(params string[] args){Word=args[0];Fields=args.Skip(1).ToArray();}
}
class Test {
 Backups backups;
 bool peerPending, inGame=false, working=false, SameBuild=true;
 string myOffer, allyOffer, request, partner, peerTransaction, savesNews, Title="", allyName="";
 Backup chosen;
 List<string> allySaves;
 Queue<Message> queue=new Queue<Message>();
 Test link {get{return this;}}
 void Send(params string[] args){queue.Enqueue(new Message(args));}
 bool IsOpen(){return false;}
 void Problem(string s){throw new Exception(s);}
 void Notify(string a,string b){}
 void SendSaves(){}
 void refresh(){}
 // HANDLERS
 static byte[] Save(int run,int place,int ship,int generation=8) {
  using(var ms=new MemoryStream()){
   var w=new BinaryWriter(ms);
   foreach(int n in new[]{11,0,1,1,0,3,0,0,0,0,2})w.Write(n);
   w.Write(run>0?4:0);
   if(run>0)foreach(var p in new Dictionary<string,int>{{"coop_run_lo",run},{"coop_run_hi",1},{"coop_place",place},{"coop_gen",generation}}){
    w.Write(p.Key.Length); w.Write(p.Key.ToCharArray());w.Write(p.Value);
   }
   w.Write(ship);w.Write(1);w.Write(6);w.Write("PIRATE".ToCharArray());return ms.ToArray();
  }
 }
 string home;
 string current {get{return Path.Combine(home,"test.sav");}}
 Test(string folder,int ship){
  home=folder;backups=new Backups(home,"unused");
  string dir=Path.Combine(home,"backups");Directory.CreateDirectory(dir);
  if(!File.Exists(current)){
   File.WriteAllBytes(current,Save(5,6,ship));
   File.WriteAllBytes(Path.Combine(dir,"checkpoint.sav"),Save(1,2,ship));
  }
  chosen=backups.List().First();
 }
 Message Hello(){return new Message("CHECKPOINTS",backups.Identity,backups.Pending?backups.Transaction[0]:"-");}
 static void Connect(Test a,Test b){
  var x=a.Hello();var y=b.Hello();a.RestoreMessage(y);b.RestoreMessage(x);
  a.allySaves=new List<string>{b.chosen.Token};b.allySaves=new List<string>{a.chosen.Token};
 }
 static void Check(bool ok, [System.Runtime.CompilerServices.CallerLineNumber] int line=0){if(!ok)throw new Exception("restore test failed "+line);}
 static void Pump(Test a,Test b){
  for(int i=0;i<8;i++){
   if(a.queue.Count>0)b.RestoreMessage(a.queue.Dequeue());
   if(b.queue.Count>0)a.RestoreMessage(b.queue.Dequeue());
  }
 }
 public static void Main(string[] args){
  Check(Backups.Read(Save(0,2,1)).Token==null);
  Check(Backups.Read(Save(1,2,1)).Token!=Backups.Read(Save(2,2,1)).Token);
  Check(Backups.Read(Save(1,2,1)).Token!=Backups.Read(Save(1,3,1)).Token);
  Check(Backups.Read(Save(1,2,1)).Token!=Backups.Read(Save(1,2,2,9)).Token);
  var fixture=Save(1,2,1);
  for(int len=0;len<fixture.Length;len++)Check(Backups.Read(fixture.Take(len).ToArray())==null);
  var advanced=(byte[])fixture.Clone();advanced[8]=0;
  var hard=(byte[])fixture.Clone();hard[12]=2;
  Check(Backups.Read(advanced).Token!=Backups.Read(fixture).Token);
  Check(Backups.Read(hard).Token!=Backups.Read(fixture).Token);
  hard[12]=3;Check(Backups.Read(hard)==null);
  var copy=new Test(Path.Combine(args[0],"copy"),1);
  File.WriteAllBytes(copy.current,fixture.Take(fixture.Length-4).ToArray());
  copy.backups.Check(); System.Threading.Thread.Sleep(2100);
  Check(!copy.backups.Check() && copy.backups.Warning!=null && File.Exists(copy.chosen.File));
  File.WriteAllBytes(copy.current,Save(1,2,7));
  copy.backups.Check(); System.Threading.Thread.Sleep(2100);
  Check(copy.backups.Check() && copy.backups.Warning==null && File.Exists(copy.chosen.File));
  Check(copy.backups.List().Count==2);
  File.WriteAllBytes(copy.current,Save(2,4,1));Check(copy.backups.Check(true));
  Check(!copy.backups.Check(true) && copy.backups.List().Count==3);
  File.WriteAllBytes(copy.current,fixture.Take(60).ToArray());
  Check(!copy.backups.Check(true) && copy.backups.List().Count==3);
  Console.WriteLine("Final save, native settings, save boundaries and retention passed");
  for(int cut=0;cut<=3;cut++){
   var a=new Test(Path.Combine(args[0],"a"+cut),1);var b=new Test(Path.Combine(args[0],"b"+cut),2);
   Console.WriteLine("cut "+cut); Connect(a,b);a.Offer();Pump(a,b);b.Agree();
   Check(File.ReadAllBytes(b.current).SequenceEqual(Save(5,6,2)));
   if(cut>=1)a.RestoreMessage(b.queue.Dequeue());
   if(cut>=2)b.RestoreMessage(a.queue.Dequeue());
   if(cut==3)Pump(a,b);
   else {a=new Test(a.home,1);b=new Test(b.home,2);Connect(a,b);Pump(a,b);}
   Check(!a.Restoring&&!b.Restoring);
   Check(File.ReadAllBytes(a.current).SequenceEqual(cut==0?Save(5,6,1):Save(1,2,1)));
   Check(File.ReadAllBytes(b.current).SequenceEqual(cut==0?Save(5,6,2):Save(1,2,2)));
   Check(File.ReadAllBytes(Path.Combine(b.home,"backups","before-restore.bak")).SequenceEqual(Save(5,6,2)));
  }
  if(args.Length==3){
   var a=new Test(Path.Combine(args[0],"lab1"),1);var b=new Test(Path.Combine(args[0],"lab2"),2);
   var first=File.ReadAllBytes(args[1]);var second=File.ReadAllBytes(args[2]);
   File.WriteAllBytes(a.chosen.File,first);File.WriteAllBytes(b.chosen.File,second);
   a.backups.Refresh();b.backups.Refresh();
   a.chosen=a.backups.List().Single();b.chosen=b.backups.List().Single();
   Check(a.chosen.Token!=null && a.chosen.Token==b.chosen.Token);
   Connect(a,b);a.Offer();Pump(a,b);b.Agree();Pump(a,b);
   Check(!a.Restoring&&!b.Restoring);
   Check(File.ReadAllBytes(a.current).SequenceEqual(first) && File.ReadAllBytes(b.current).SequenceEqual(second));
   Console.WriteLine("Lab pair restored byte-for-byte at "+a.chosen.Token);
  }
  foreach(bool leader in new[]{true,false}){
   var a=new Test(Path.Combine(args[0],"retryA"+leader),1);
   var b=new Test(Path.Combine(args[0],"retryB"+leader),2);
   Connect(a,b);a.Offer();Pump(a,b);b.Agree();
   a.RestoreMessage(b.queue.Dequeue());
   a.queue.Clear(); // lose the first COMMIT
   File.WriteAllBytes(b.current,Save(6,9,2));
   string original=b.partner;b.partner="other";
   try{b.RetryRestore();Check(false);}catch(Exception e){Check(e.Message.Contains("original player"));}
   Check(b.queue.Count==0);b.partner=original;
   (leader?a:b).RetryRestore(); Pump(a,b);
   Check(!a.Restoring&&!b.Restoring);
   Check(File.ReadAllBytes(b.current).SequenceEqual(Save(1,2,2)));
   Check(File.ReadAllBytes(Directory.GetFiles(Path.Combine(b.home,"backups"),"before-retry-*.bak").Single()).SequenceEqual(Save(6,9,2)));
  }
  var damaged=new Test(Path.Combine(args[0],"damaged"),1);
  damaged.backups.Stage(damaged.chosen.Token,"test","peer",true);
  File.WriteAllBytes(Path.Combine(damaged.home,"backups","restore.stage"),Save(1,2,33));
  try{damaged.backups.Apply();Check(false);}catch(IOException){}
  Check(damaged.backups.Pending && File.ReadAllBytes(damaged.current).SequenceEqual(Save(5,6,1)));
  Console.WriteLine("Partner checks, retry from either side, changed saves and damaged staging passed");
  var locked=new Test(Path.Combine(args[0],"locked"),1);
  locked.backups.Stage(locked.chosen.Token,"id","peer",true);
  using(var f=File.Open(locked.current,FileMode.Open,FileAccess.Read,FileShare.None)){
   try{ locked.backups.Apply(); Check(false); } catch(IOException){}
  }
  Check(locked.backups.Pending && File.ReadAllBytes(locked.current).SequenceEqual(Save(5,6,1)));
  locked.backups.Apply();locked.Completed();
  Check(locked.savesNews.Contains("Restored") && File.ReadAllBytes(locked.current).SequenceEqual(Save(1,2,1)));
  Console.WriteLine("Locked file retry, identity, normal rewind, three interruption points and recovery copies passed");
 }
}}
'@
[IO.File]::WriteAllText("$work\Test.cs",$test.Replace('// HANDLERS',$handlers))
[IO.File]::WriteAllText("$work\Backups.cs",$backups)
& $csc /nologo "/out:$work\test.exe" "$work\Test.cs" "$work\Backups.cs"
if($LASTEXITCODE){throw 'compile failed'}
& "$work\test.exe" "$work" @LabPair
if($LASTEXITCODE){throw 'restore tests failed'}
