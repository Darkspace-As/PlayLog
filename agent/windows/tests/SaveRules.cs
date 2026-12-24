using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
class SaveRules {
    static readonly string home=Environment.GetEnvironmentVariable("LOCALAPPDATA");
    static string Put(string name,string contents="sample"){
        string p=Path.Combine(home,name);Directory.CreateDirectory(Path.GetDirectoryName(p));
        File.WriteAllText(p,contents);File.SetLastWriteTimeUtc(p,DateTime.UtcNow.AddMinutes(-2));return p;
    }
    static void Check(bool good,string test){if(!good)throw new Exception(test);}
    static string Run(params string[] args){return Agent.Cli(args).GetAwaiter().GetResult();}
    [STAThread]static void Main(){
        Check(File.Exists(Path.Combine(home,"synthetic-test")),"isolated test required");
        Agent.Verify();Run("status");
        var c=new Catalog();c.SteamRoots.Add(Path.Combine(home,"Steam"));
        var prefs=new Preferences{History=true,ExtendedSaves=true,Media=true};
        var map=new Dictionary<string,string>{{"<low>",home},{"<saved>",home},{"<winAppData>",home}};
        foreach(string id in new[]{"499170","3489700","3731020","1453375253"}){
            var path=Put(id+@"\Game.exe");File.Copy(Path.Combine(Environment.SystemDirectory,"cmd.exe"),path,true);
            Run("desktop-bind","--platform",id=="1453375253"?"GOG":"Steam","--product",id,"--title","作品 "+id,"--root",Path.GetDirectoryName(path),"--exe",path);
        }
        Put(@"3731020\Game_Data\app.info","工作室\n试用版");
        Put(@"工作室\试用版\Saves\_global");
        Put(@"Order of the Sinking Star\默认\a.history");
        Put(@"Order of the Sinking Star\默认\b.menu_state");
        string farm=Put(@"StardewValley\Saves\Blue_123456\Blue_123456");
        Put(@"StardewValley\Saves\Blue_123456\SaveGameInfo");
        foreach(string id in new[]{"499170","3489700"})foreach(string f in new[]{"a.bin","b.save"})
            Put(@"Steam\userdata\123\"+id+@"\remote\"+f);
        Put(@"Steam\userdata\321\3489700\remote\unique.save");
        var lib=Agent.Read().Library;
        Organizer.Residual(c,prefs,Agent.WatchList(),home,home,home).Wait();
        Check(Agent.Read().Library.Count==4&&Agent.WatchList().Single().Game==lib.Single(i=>i.Title.EndsWith("1453375253")).Id,"GOG owner");
        for(int pass=0;pass<2;pass++){
            var s=new SaveSurvey(c,prefs,map);s.Scan(lib,true).Wait();
            Check(s.Results.Count==4&&s.Results.Values.SelectMany(a=>a.Hits).Count(h=>h.Issue.Contains("跨商品"))==2,"mixed folders");
            Check(Agent.WatchList().Count==4,"group registration and replay");
        }
        Run("capture-scan","--source","saves");
        Check(Agent.Read().Library.Sum(g=>g.Saves)==4,"published sets");
        Put(@"Order of the Sinking Star\默认\new.unknown");
        Put(@"Order of the Sinking Star\默认\a.history","changed");
        var save=Path.Combine(home,@"工作室\试用版\Saves");
        Directory.Move(save,save+"offline");
        try{Run("capture-scan","--source","saves");}catch{}
        Check(Agent.Read().Library.Sum(g=>g.Saves)==4&&Agent.WatchList().Any(x=>x.Status.StartsWith("offline"))&&Agent.WatchList().Any(x=>x.Status.StartsWith("unsupported")),"no partial snapshot");
        Check(File.Exists(farm),"preserved original");
        Console.WriteLine("PASS redirected locations, GOG ownership, mixed remote, Unity, alternate account, offline, unknown member, stable replay");
    }
}
