using System;
using System.IO;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using Microsoft.Win32;
using Obj=System.Collections.Generic.Dictionary<string,object>;

class ManagedTests {
    static void Check(bool v,string msg){if(!v)throw new Exception(msg);}
    [STAThread] static int Main(){
        string root=Environment.GetEnvironmentVariable("LOCALAPPDATA");
        if(!File.Exists(Path.Combine(root,"synthetic-test")))return 4;
        string sub=@"Software\PlayLogTests\"+Guid.NewGuid().ToString("N");
        string key="HKEY_CURRENT_USER/"+sub.Replace('\\','/');
        // Match a Windows CI console configured for UTF-8 (empty stdin must have no BOM).
        if(!Console.IsInputRedirected)Console.InputEncoding=new System.Text.UTF8Encoding(true);
        var token=CancellationToken.None;
        try{
            using(var k=Registry.CurrentUser.CreateSubKey(sub))k.SetValue("Example","before");
            var engine=new Ludusavi();Agent.Verify();Agent.Cli("status").GetAwaiter().GetResult();
            var f=Directory.CreateDirectory(Path.Combine(root,"中文 测试","account one")).FullName;
            var s=Directory.CreateDirectory(Path.Combine(root,"other","account two")).FullName;
            var a=Path.Combine(f,"slot.oddext");var b=Path.Combine(s,"player");
            File.WriteAllText(a,"before");File.WriteAllText(b,"world");
            Directory.CreateDirectory(engine.Config);
            File.WriteAllText(Path.Combine(engine.Config,"manifest.yaml"),"Fixture:\n  files:\n    '<winLocalAppData>/Test-Disabled-Entry/slot': {}\n");
            engine.Ensure(token);
            Obj profile=engine.Configuration();
            profile["roots"]=new object[0];
            profile["customGames"]=new[]{new{name="Fixture",files=new[]{a.Replace('\\','/'),b.Replace('\\','/')},registry=new[]{key}}};
            engine.WriteConfig(profile,token);
            string game=Guid.NewGuid().ToString();
            var library=new List<Item>{new Item{Id=game,Title="中文别名",Enabled=true,Paths=new List<string>{Path.Combine(f,"never-running-test.exe")}}};
            engine.Scan(library,token);
            var r=engine.Items.Single();
            Check(r.Files.Count==2&&r.Keys.Count==1&&r.Game==""&&!r.Allowed,"unassigned multiple roots");
            engine.Bind("Fixture",game);engine.Scan(library,token);r=engine.Items.Single();
            Check(r.Allowed,"game disabled "+r.State);
            Check(engine.Backup(library,new[]{r},token)==1,"first");
            string id=Ludusavi.Str(r.Versions.Single(),"name");
            bool full=false;
            try{Ludusavi.CheckSpace(6*1024*1024,5*1024*1024,2*1024*1024);}catch(IOException){full=true;}
            Check(full,"space must cover staged history and input");
            Ludusavi.CheckSpace(20*1024*1024,5*1024*1024,2*1024*1024);
            // Simulate loss of the active tree without deleting any backup.
            var offline=Path.Combine(root,"history-offline");
            Directory.Move(engine.History,offline);
            bool missing=false;
            try{engine.Scan(library,token);}catch(IOException){missing=true;}
            finally{Directory.Move(offline,engine.History);}
            Check(missing&&new Ludusavi().Settings.Tasks["Fixture"].Count==1,"unavailable history incorrectly reset to zero");
            var rollback=Path.Combine(engine.Home,"last-transaction");
            Directory.Move(engine.History,rollback);
            var interrupted=new Ludusavi();interrupted.Ensure(token);
            Check(Directory.Exists(engine.History)&&!Directory.Exists(rollback)&&interrupted.HistoryList(engine.History,token).Count==1,"interrupted swap");
            Console.WriteLine("PASS offline history preserves last index, interrupted swap recovers on startup");

            Check(engine.Backup(library,new[]{r},token)==0,"unchanged");
            using(var writer=new FileStream(a,FileMode.Open,FileAccess.Write,FileShare.None)){
                bool locked=false;
                try{engine.Backup(library,new[]{r},token);}catch(IOException){locked=true;}
                Check(locked&&r.Versions.Count==1,"locked input produced a version");
            }
            Console.WriteLine("PASS capacity boundary and locked input leave the original history intact");
            File.WriteAllText(a,"after");
            using(var k=Registry.CurrentUser.OpenSubKey(sub,true))k.SetValue("Example","after");
            engine.Scan(library,token,"Fixture");r=engine.Items.Single();
            Check(engine.Backup(library,new[]{r},token)==1&&r.Versions.Count==2,"diff");
            Check(r.Versions.Any(x=>Ludusavi.Str(x,"name").Contains("-diff")),"differential");
            engine.EditVersion(r,id,"Important",true,token);
            Check(r.Versions.Any(x=>Ludusavi.Yes(x,"locked")&&Ludusavi.Str(x,"comment")=="Important"),"lock");
            var plan=engine.Preview(engine.History,r.Title,id,token);
            string area=Directory.CreateDirectory(Path.Combine(root,"copies")).FullName;string dest=Path.Combine(area,"copy");
            engine.Restore(plan,dest,false,library,token);
            Check(Directory.GetFiles(dest,"*",SearchOption.AllDirectories).Any(x=>File.ReadAllText(x)=="before"),"version copy");
            Check(File.ReadAllText(a)=="after"&&File.ReadAllText(Path.Combine(dest,"registry.reg.txt")).Contains("before"),"registry dump");
            using(var k=Registry.CurrentUser.OpenSubKey(sub))Check((string)k.GetValue("Example")=="after","registry untouched");
            string old=Path.Combine(area,"safety");engine.Restore(plan,old,true,library,token);
            Check(File.ReadAllText(a)=="before"&&File.ReadAllText(Path.Combine(old,"before.json")).Contains("after"),"pre-image");
            using(var k=Registry.CurrentUser.OpenSubKey(sub))Check((string)k.GetValue("Example")=="before","registry original");
            Console.WriteLine("PASS CLI 0.31 native roots, unknown and extensionless files, registry, differential ZIP, lock, comment, no-op, selected copy and guarded restore");
            string src=Path.Combine(root,"test-manifest.yaml");
            File.WriteAllText(src,"Canonical:\n  steam:\n    id: 12345\n  id:\n    steamExtra: [12346]\n  files:\n    '"+b.Replace('\\','/')+"': {}\n");
            engine.ReplaceRules(src,false,token);
            var main=new Item{Id=Guid.NewGuid().ToString(),Products=new List<string>{"Steam · 12345"}};
            var extra=new Item{Id=Guid.NewGuid().ToString(),Products=new List<string>{"Steam · 12346"}};
            engine.Scan(new List<Item>{main,extra},token);
            Check(engine.Items.Single(x=>x.Title=="Canonical").Game==main.Id&&engine.Unseen[extra.Id].Contains("附加编号"),"primary ID must win");
            var duplicate=new Item{Id=Guid.NewGuid().ToString(),Products=new List<string>{"Steam · 12345"}};
            engine.Scan(new List<Item>{main,duplicate},token);
            Check(engine.Items.Single(x=>x.Title=="Canonical").Game==""&&engine.Unseen[main.Id].Contains("归属待确认"),"equal evidence must wait");
            engine.ReplaceRules("",true,token);
            Console.WriteLine("PASS primary product vs additional ID, equally strong candidates remain unresolved");
            File.WriteAllText(src,"Test Manifest:\n  files:\n    '<winLocalAppData>/PrivateTest/*.saved': {}\n");
            string digest=Ludusavi.Sha(Path.Combine(engine.Config,"manifest.yaml"));
            engine.ReplaceRules(src,false,token);
            Check(digest!=Ludusavi.Sha(Path.Combine(engine.Config,"manifest.yaml")),"rules update");
            engine.ReplaceRules("",true,token);
            Check(digest==Ludusavi.Sha(Path.Combine(engine.Config,"manifest.yaml")),"offline rollback");
            var both=engine.Configuration();
            var sample=Path.Combine(s,"extra.dat");File.WriteAllText(sample,"sample");
            both["customGames"]=new[]{new{name="Fixture",files=new[]{a.Replace('\\','/'),b.Replace('\\','/')},registry=new[]{key}},
                                      new{name="Fixture Two",files=new[]{sample.Replace('\\','/')},registry=new string[0]}};
            File.WriteAllText(a,"batch");
            engine.WriteConfig(both,token);
            string second=Guid.NewGuid().ToString();
            library.Add(new Item{Id=second,Title="另一款",Enabled=true});
            engine.Bind("Fixture Two",second);
            engine.Settings.Format="simple";engine.Settings.Diff=0;
            engine.Scan(library,token);
            Check(engine.Backup(library,engine.Items,token)==2,"batch and simple");
            Check(engine.HistoryList(engine.History,token).Count==2,"batch history");
            Check(!Ludusavi.RegistryAllowed("HKEY_LOCAL_MACHINE/Software/Other")&&!Ludusavi.RegistryAllowed("HKEY_CURRENT_USER/Software/Microsoft/Windows"),"registry boundary");
            Console.WriteLine("PASS offline rule replace and rollback, multiple games in ordinary directory, registry scope");
            // Loss of one history folder must not reset the count or stop the other game.
            string missingPath=engine.Items.Single(x=>x.Title=="Fixture").HistoryPath.Replace('/','\\');
            var displaced=Path.Combine(root,"one-missing");
            Directory.Move(missingPath,displaced);
            try{
                engine.Scan(library,token);
                var absent=engine.Items.Single(x=>x.Title=="Fixture");
                Check(!absent.Allowed&&absent.UnavailableVersions>0&&engine.Items.Single(x=>x.Title=="Fixture Two").Allowed,"isolate missing history");
            }finally{Directory.Move(displaced,missingPath);}
            Console.WriteLine("PASS a missing backup folder does not clear receipts or block unrelated games");
            // Simulate an independent task failure with a known, active game process.
            library[0].Paths.Add(System.Diagnostics.Process.GetCurrentProcess().MainModule.FileName);
            File.WriteAllText(sample,"next");
            var results=engine.Organize(library,token,true);
            Check(results.Waiting==1&&results.Written==1&&engine.Settings.Tasks["Fixture"].Retry>0,"blocked game must not block next");
            library[0].Paths.RemoveAt(1);
            var resumed=new Ludusavi();
            Check(resumed.Settings.Tasks["Fixture"].Retry>0&&resumed.Settings.Links.Count==2,"persistent status");
            var again=resumed.Organize(library,token,false);
            Check(again.Same==2&&again.Written==0,"no redundant versions");
            var current=resumed.Items.Single(x=>x.Title=="Fixture Two");
            current.Files.Add(Path.Combine(root,"new-account","save"));
            Check(Ludusavi.Scope(current,current.Game,current.Evidence)!=resumed.Settings.Tasks[current.Title].Scope,"scope change");
            engine=resumed;
            engine.Settings.Automatic.Add("Fixture Two");engine.Persist();
            Console.WriteLine("PASS per-game queue, stable no-op, restart, scope change and unrelated edit isolation");
            var excluded=engine.Configuration();Ludusavi.Map(excluded,"backup")["ignoredGames"]=new[]{"Fixture"};
            engine.WriteConfig(excluded,token);engine.Scan(library,token);Check(!engine.Items.Single(x=>x.Title=="Fixture").Allowed,"excluded");
            Check(engine.Settings.Automatic.Contains("Fixture Two"),"configuration edits preserve automation");
            bool cancelled=false;
            try{engine.Scan(library,new CancellationToken(true));}catch(OperationCanceledException){cancelled=true;}
            Check(cancelled,"cancel");
            Console.WriteLine("PASS excluded game and cancellation");
            return 0;
        }catch(Exception e){Console.Error.WriteLine(e);return 1;}
        finally{Registry.CurrentUser.DeleteSubKey(sub,false);}
    }
}
