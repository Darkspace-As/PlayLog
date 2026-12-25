using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Text;
using System.Threading;

class Features {
    static void Check(bool ok,string label){if(!ok)throw new Exception(label);}
    static void Cli(params string[] args){Agent.Cli(args).GetAwaiter().GetResult();}
    static void Plan(){
        Check(Dashboard.StartsThisCopy("\""+typeof(Dashboard).Assembly.Location+"\" --background")
            &&!Dashboard.StartsThisCopy("\"C:\\old\\PlayLog.exe\" --background")
            &&!Dashboard.StartsThisCopy("\""+typeof(Dashboard).Assembly.Location+"\""),"startup after portable EXE move");
        var old=new Preferences{Paused=true,Hotkey=true,History=false,ReadProgress=false,Palette=2,Online=false};
        old.Roots.Add("test");old.Pins["game"]="skip";
        string before=Preferences.Serializer().Serialize(old);
        var next=QuickPlan.Propose(old,new Dictionary<string,bool>{{"AutoVault",true},{"ReadProgress",true},{"History",true}});
        Check(before==Preferences.Serializer().Serialize(old)&&next.Paused&&next.Hotkey&&!next.Online&&next.Palette==2,"proposal side effect");
        next.Save();next=Preferences.Load();
        next.History=false;next.Save();next.History=true;next.Save();
        var restored=QuickPlan.Undo(Preferences.Load());
        Check(!restored.AutoVault&&!restored.ReadProgress&&restored.History&&restored.Pins["game"]=="skip"&&restored.Roots.Count==1,"manual override");
        Console.WriteLine("PASS proposal is inert, opt-in and detailed settings share state, rollback preserves later changes");
    }
    static Score Read(bool newer){
        var raw=@"{""achievements"":{""nAchieved"":1,""nTotal"":5,""vecHighlight"":[
         {""strID"":""A"",""strName"":""First"",""bAchieved"":true},
         {""strID"":""B"",""strName"":""No numeric goal"",""bAchieved"":false},
         {""strID"":""C"",""strName"":""Progress"",""bAchieved"":false,""flCurrentProgress"":2,""flMaxProgress"":7},
         {""strID"":""D"",""strName"":""Spoiler"",""bAchieved"":false,""bHidden"":true},
         {""strID"":""E"",""strName"":""Unobserved""}]}}";
        var s=ProgressReader.Details(ReadFields.Json(Encoding.UTF8.GetBytes(raw)),null,newer?200:100);
        Check(s.Details.Count==5&&s.Details.Count(x=>x.Unknown)==1&&s.Details.Count(x=>x.Hidden)==1&&!s.Complete,"missing states");
        if(newer){s.Details.Single(x=>x.Id=="B").Unlocked=true;s.Earned++;}
        s.Product="42";s.Account="same suffix";s.Profile="101234";s.ReadAt=newer?205:105;return s;
    }
    [STAThread] static int Main(string[] args){
        try{
            string dir=Environment.GetEnvironmentVariable("LOCALAPPDATA");
            if(!File.Exists(Path.Combine(dir,"synthetic-test")))return 3;
            Agent.Verify();Cli("status");
            if(args.Length>0){
                var all=Agent.Albums("media",new DeskBook(),null,null,false,null);
                Check(all.Count==2&&all.Sum(x=>x.Photos)==23&&all.Sum(x=>x.Videos)==1,"events and same title");
                var g=all.Single(x=>x.Photos==22).Game;
                var card=Agent.Read().Library.Single(x=>x.Id==g);
                var wall=Agent.HistoryPage(new[]{card},null,null,"",0,2);
                Check(wall.Count==2&&wall[0].Start>wall[1].Start&&Dashboard.LatestSession(card)==wall[1].Id,
                    "a backwards clock hid the newest closed session from exit backups");
                Console.WriteLine("PASS newest closed session by receipt order even after wall clock rollback");
                var rows=Agent.Archive(g,"screenshot",0,1000);
                var book=new DeskBook();
                foreach(var x in rows.Take(19))book.Entries[x.Id]=new EntryNote{Star=true};
                var day=rows[0].When.Date;
                var album=Agent.Albums("screenshot",book,day,day.AddDays(1),true,null).Single();
                Check(album.Photos==19&&album.Videos==0&&rows.Select(x=>x.Id).Distinct().Count()==22,"counts or filters");
                Check(Agent.Archive(g,"screenshot",16,16,"",book,day,day.AddDays(1),true).Count==3,"second page");
                Console.WriteLine("PASS event identity, same title isolation, dates, favorites, >1 page, videos separate");
                return 0;
            }
            Plan();
            foreach(string app in new[]{"42","43"}){
                string root=Directory.CreateDirectory(Path.Combine(dir,"games",app)).FullName;
                string exe=Path.Combine(root,"Fixture.exe");
                File.Copy(Path.Combine(Environment.SystemDirectory,"cmd.exe"),exe);
                Cli("desktop-bind","--platform","Steam","--product",app,"--root",root,"--title","Twin","--exe",exe);
            }
            var games=Agent.Read().Library;var game=games.Single(x=>x.SteamId=="42");
            var empty=OfficialScores.Decode(ReadFields.Json(Encoding.UTF8.GetBytes(@"{""updated"":100,""entries"":[]}")),"43","101234");
            Check(empty.Total==0&&empty.Complete,"no achievements");
            var zero=new Score{Product="42",Profile="201234",Account="same suffix",ReadAt=105,Seen=100,Total=5};
            var map=new Dictionary<string,GameProgress>{{game.Id,new GameProgress{Accounts=new List<Score>{Read(false),zero}}}};
            AchievementIndex.Update(map,games,CancellationToken.None);
            Check(map[game.Id].Accounts.Select(x=>x.Profile).Distinct().Count()==2,"profile identity");
            AchievementIndex.SaveOfficial(games.Single(x=>x.SteamId=="43"),empty);
            long high=Agent.ExportScores(Path.Combine(dir,"full.zip"),null,false).GetAwaiter().GetResult();
            Agent.ExportScores(Path.Combine(dir,"older.json"),null,true).GetAwaiter().GetResult();
            map[game.Id]=new GameProgress{Accounts=new List<Score>{Read(true)}};
            AchievementIndex.Update(map,games,CancellationToken.None);
            var offline=new Dictionary<string,GameProgress>{{game.Id,new GameProgress()}};
            AchievementIndex.Update(offline,games,CancellationToken.None);
            Check(offline[game.Id].Accounts.Count==2&&offline[game.Id].Accounts.Max(x=>x.Earned)==2,"persistent offline");
            Agent.ExportScores(Path.Combine(dir,"delta.json"),high,true).GetAwaiter().GetResult();
            Agent.ExportScores(Path.Combine(dir,"latest.zip"),null,false).GetAwaiter().GetResult();
            Agent.Export(Path.Combine(dir,"compat.zip")).GetAwaiter().GetResult();
            Console.WriteLine("PASS desktop state cache, unknown and locked, no progress, hidden, no achievements, same account suffix, v1 and v2");
            return 0;
        }catch(Exception ex){Console.Error.WriteLine(ex);return 2;}
    }
}
