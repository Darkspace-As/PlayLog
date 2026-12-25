using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Threading.Tasks;
using System.Windows.Media.Imaging;

class Journey {
    static string home;
    static string Put(string name,string contents="sample"){
        string p=Path.Combine(home,name);
        Directory.CreateDirectory(Path.GetDirectoryName(p));File.WriteAllText(p,contents);
        File.SetLastWriteTimeUtc(p,DateTime.UtcNow.AddMinutes(-1));return p;
    }
    static void Expect(bool condition,string detail){if(!condition)throw new Exception(detail);}
    static string Cli(params string[] args){return Agent.Cli(args).GetAwaiter().GetResult();}
    [STAThread] public static int Main(){
        home=Environment.GetEnvironmentVariable("LOCALAPPDATA");
        if(!File.Exists(Path.Combine(home,"synthetic-test")))return 2;
        try{
            Agent.Verify();Cli("status");
            string steam=Path.Combine(home,"Steam");
            Put(@"Steam\steamapps\libraryfolders.vdf","\"libraryfolders\" {}");
            Put(@"Steam\userdata\123\config\localconfig.vdf","\"UserLocalConfigStore\" { \"Software\" { \"Valve\" { \"Steam\" { \"Apps\" { \"2358720\" { \"Playtime\" \"6000\" } } } } } }");
            var photo=Put(@"Steam\userdata\123\760\remote\504230\screenshots\photo.png");
            File.WriteAllBytes(photo,Convert.FromBase64String("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="));
            var prefs=new Preferences{History=true,Media=true,Residual=true,Inbox=true,Roots=new List<string>{steam}};
            var cat=Organizer.Run(prefs,false).Result;
            var old=Agent.Read();
            Expect(old.Library.Count==2&&old.Library.All(x=>x.Paths.Count==0&&x.Count==0)&&old.Library.Single(x=>x.SteamId=="2358720").History.Single()==6000,"history without executable");
            Put(@"My Games\Skyrim Special Edition\Saves\slot.ess");
            Put(@"My Games\Skyrim Special Edition\Saves\unrelated.dat");
            Put(@"My Games\Fallout4\Saves\slot.fos");
            Put(@"Larian Studios\Baldur's Gate 3\PlayerProfiles\Public\Savegames\Story\Sample\A.lsv");
            Put(@"EldenRing\11111111111111111\ER0000.sl2");
            var farm=Put(@"StardewValley\Saves\Blue_123456\Blue_123456","<SaveGame><year>2</year><currentSeason>fall</currentSeason><dayOfMonth>7</dayOfMonth></SaveGame>");
            Put(@"StardewValley\Saves\Blue_123456\SaveGameInfo");
            Put(@"StardewValley\Saves\Blue_123456\secret.sav");
            Organizer.Residual(cat,prefs,Agent.WatchList(),home,home,home).Wait();
            var library=Agent.Read().Library;
            Expect(library.Count==7,"save-only works");
            var item=library.Single(x=>x.Title=="Stardew Valley");
            Expect(item.SteamId=="","no Steam entitlement");
            string dir=Path.GetDirectoryName(Put(@"custom\save1"));
            foreach(var f in new[]{"a.sav","b.sl2","c.ess","d.fos","e.lsv","unrelated","token.sav","plugin.exe","A.other","B.other"})Put("custom/"+f);
            Agent.Track("save",dir,item.Id).Wait();
            foreach(var file in new[]{"A.other","B.other"})Agent.Track("save",dir,item.Id,"",file).Wait();
            Cli("capture-scan");
            library=Agent.Read().Library;
            Expect(library.Single(x=>x.SteamId=="504230").Shots==1,"screenshot without install");
            var versions=library.SelectMany(g=>Agent.Archive(g.Id,"save")).ToList();
            Expect(versions.Count==7&&versions.Sum(x=>x.Count)==14,"complete grouped sets: "+string.Join(",",versions.Select(x=>x.Count)));
            var version=versions.Single(x=>x.Count==6);
            var dest=Path.Combine(home,"restored");
            Cli("restore-preview","--version",version.Id);Cli("restore-copy","--version",version.Id,"--destination",dest);
            Expect(File.Exists(Path.Combine(dest,"save1"))&&Directory.GetFiles(dest).Length==6,"lossless restore");
            File.WriteAllText(farm,"changed");
            using(var busy=new FileStream(farm,FileMode.Open,FileAccess.ReadWrite,FileShare.None)){
                try{Cli("capture-scan");}catch{}
                Expect(Agent.Read().Library.Sum(x=>x.Saves)==7,"busy item leaves previous version");
            }
            var exe=Put(@"install\Farm.exe");
            File.Copy(Path.Combine(Environment.SystemDirectory,"cmd.exe"),exe,true);
            Cli("desktop-bind","--platform","Steam","--product","413150","--title","Stardew Valley","--root",Path.GetDirectoryName(exe),"--exe",exe);
            Expect(Agent.Read().Library.Single(x=>x.SteamId=="413150").Id==item.Id,"reinstall into same work");
            File.Delete(exe);
            Expect(!Agent.Read().Library.Single(x=>x.Id==item.Id).Installed,"offline work");
            var many=Path.Combine(home,"inbox");
            for(int n=0;n<2513;n++)Put("inbox/clip"+n+".mp4");
            var p=Put("inbox/photo.png");File.Copy(photo,p,true);File.SetLastWriteTimeUtc(p,DateTime.UtcNow.AddMinutes(-1));
            var results=new List<InboxFile>();
            var snap=Agent.Read();var watches=Agent.WatchList();
            for(int i=0;i<5;i++)results=InboxIndex.Scan(many,"",new Catalog(),watches,snap);
            Expect(results.Count==2514&&results.All(x=>x.Game==""),"mixed inbox paging");
            var row=results.Single(x=>!x.Video);
            Expect(InboxIndex.ReadPoster(row)!=null,"image preview");
            File.WriteAllText(InboxIndex.Poster(row),"corrupt");
            Expect(InboxIndex.ReadPoster(row)!=null,"thumbnail repair");
            File.Delete(p);
            row=InboxIndex.Scan(many,"",new Catalog(),watches,snap).Single(x=>!x.Video);
            Expect(row.Offline&&InboxIndex.ReadPoster(row)!=null,"cached offline preview");
            string app="PlayLog.Example_abcdefgh12345!Game";
            var store=Cli("desktop-package","--product",app,"--title","Microsoft demo");
            Expect(store==Cli("desktop-package","--product",app,"--title","Microsoft demo"),"idempotent Store registration");
            var ms=Agent.Read().Library.Single(x=>x.Apps.Contains(app));
            Expect(ms.Paths.Count==0&&ms.Count==0,"Store registration is not a process confirmation");
            string account=Path.GetDirectoryName(Put(@"Packages\Test\SystemAppData\wgs\sample\containers.index"));
            var folder=Path.Combine(account,new string('a',32));
            Put(Path.Combine(folder,"container.1"));var blob=Put(Path.Combine(folder,new string('b',32)));
            string source=Agent.Track("save",account,ms.Id).Result;
            Cli("capture-scan","--source",source);
            Expect(Agent.Archive(ms.Id,"save").Single().Count==3,"WGS snapshot");
            File.Delete(blob);
            try{Cli("capture-scan","--source",source);}catch{}
            Expect(Agent.Archive(ms.Id,"save").Single().Count==3,"incomplete WGS must not replace good version");
            var zip=Path.Combine(home,"export.zip");Agent.Export(zip).Wait();
            Expect(Agent.Read().Total==0,"never invent sessions");
            Console.WriteLine("PASS traces, 100h history, 7 save sets, restore, busy file, reinstall, 2514 inbox, offline, Store package, WGS, export");
            return 0;
        }catch(Exception e){Console.Error.WriteLine(e.ToString());return 1;}
    }
}
