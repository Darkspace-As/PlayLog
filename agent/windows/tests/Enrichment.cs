using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Text;
using System.Collections.Generic;
using System.Xml;

// No user account, network access or personal saves in CI.
static class Enrichment {
    static void Expect(bool ok,string name){if(!ok)throw new Exception("insights "+name);}
    static void Write(string p,string content){
        Directory.CreateDirectory(Path.GetDirectoryName(p));File.WriteAllText(p,content,new UTF8Encoding(false));
    }
    static MemoryStream Xml(string s){return new MemoryStream(Encoding.UTF8.GetBytes(s));}
    static Item Game(string title,string app){
        return new Item{Title=title,Id=Guid.NewGuid().ToString(),SteamId=app,Enabled=true,Source=app==""?"Local":"Steam"};
    }
    [STAThread] static int Main(){
        try{
            string t=Environment.GetEnvironmentVariable("LOCALAPPDATA");
            if(!File.Exists(Path.Combine(Path.GetDirectoryName(t),"synthetic-test")))return 3;
            Run(t);return 0;
        }catch(Exception e){Console.Error.WriteLine(e.ToString());return 1;}
    }
    public static void Run(string t){
        var official=Game("Private title","42");
        var local=Game("Story One","");
        var options=Preferences.Load();
        Expect(!options.Online&&!options.NameLookup&&!options.ReadProgress,"upgrade stays offline");
        var token=CancellationToken.None;
        bool invalid=false,ambiguous=false,stale=false;
        var calls=new List<string>();
        var service=new StoreClient((url,max,ct)=>{
            calls.Add(url);
            string payload;
            if(url.Contains("storesearch/"))payload=ambiguous?
                @"{""items"":[{""type"":""app"",""id"":42,""name"":""Story One""},{""type"":""app"",""id"":73,""name"":""Story One""}]}":
                @"{""items"":[{""type"":""app"",""id"":42,""name"":""Story One""}]}";
            else if(url.Contains("appdetails?"))payload=@"{""42"":{""success"":true,""data"":{""type"":""game"",""steam_appid"":"+(invalid?43:42)+@",""name"":""Story One"",""short_description"":""<b>简介</b>"",""developers"":[""示例制作""],""publishers"":[""示例发行""],""genres"":[{""description"":""冒险""}],""release_date"":{""date"":""2026 年 1 月 2 日""},""achievements"":{""total"":11},""header_image"":""https://invalid.test/image.jpg""}}}";
            else if(url.Contains("action=query"))payload=@"{""query"":{""searchinfo"":{""totalhits"":1},""search"":[{""title"":""Q42""}]}}";
            else if(url.Contains("action=wbgetentities"))payload=@"{""entities"":{""Q42"":{""labels"":{""zh-hans"":{""value"":""示例游戏""}}}}}";
            else payload="invalid image";
            if(stale)throw new IOException("offline");
            return Task.FromResult(Encoding.UTF8.GetBytes(payload));
        });
        var row=service.Resolve(official,"",false,new StoreRecord(),token).GetAwaiter().GetResult();
        Expect(row.App=="42"&&row.Chinese=="示例游戏"&&row.Total==11&&row.About=="简介"&&row.Studio=="示例制作"&&row.Publisher=="示例发行"&&row.Released!=""&&row.Genres=="冒险","labels and details");
        Expect(row.Cover==""&&calls.All(x=>!x.Contains("invalid.test")&&!x.Contains("Private")&&!x.Contains("storesearch")),"ID only, unsafe cover blocked");
        Expect(!StoreClient.ArtworkUrl("https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/1/header.jpg","42"),"cross-app artwork");
        Expect(!StoreClient.SafeName(@"C:\local\private.exe")&&!StoreClient.SafeName("name@example.com"),"private input");
        calls.Clear();
        try{service.Resolve(local,"",false,row,token).GetAwaiter().GetResult();throw new Exception("no name consent");}catch(InvalidOperationException){}
        Expect(calls.Count==0,"opt-out");
        ambiguous=true;
        var pending=service.Resolve(local,"",true,new StoreRecord(),token).GetAwaiter().GetResult();
        Expect(pending.App==""&&pending.Choices.Count==2,"ambiguous");
        ambiguous=false;
        var resolved=service.Resolve(local,"",true,new StoreRecord(),token).GetAwaiter().GetResult();
        Expect(resolved.App=="42"&&local.SteamId==""&&local.Source=="Local","no ownership");
        LocalExtras.Write(local.Id,resolved);
        invalid=true;
        try{service.Resolve(official,"",false,row,token).GetAwaiter().GetResult();throw new Exception("id mismatch");}catch(InvalidDataException){}
        stale=true;
        try{service.Resolve(local,"42",false,row,token).GetAwaiter().GetResult();throw new Exception("offline");}catch(IOException){}
        Expect(LocalExtras.Load(local.Id).Chinese=="示例游戏","offline cache");
        string steam=Path.Combine(t,"Fixture Steam");
        string a=Path.Combine(steam,@"userdata\1001\config\librarycache"),b=Path.Combine(steam,@"userdata\1002\config\librarycache");
        Write(Path.Combine(a,"achievement_progress.json"),@"{""nVersion"":2,""mapCache"":[[42,{""appid"":42,""unlocked"":3,""total"":11,""cache_time"":110}],[42,{""appid"":42,""unlocked"":1,""total"":11,""cache_time"":100}],[43,{""appid"":43,""unlocked"":4,""total"":2}]]}");
        Write(Path.Combine(a,"42.json"),@"[[""achievements"",{""data"":{""nAchieved"":3,""nTotal"":11,""vecHighlight"":[{""strID"":""A"",""strName"":""初次游玩"",""bAchieved"":true,""rtUnlocked"":100}],""vecUnachieved"":[{""strID"":""B"",""strName"":""寻找宝箱"",""bAchieved"":false,""flCurrentProgress"":2,""flMaxProgress"":9}]}}]]");
        Write(Path.Combine(b,"achievement_progress.json"),@"{""mapCache"":[[42,{""appid"":42,""unlocked"":0,""total"":11,""cache_time"":125}]]}");
        Write(Path.Combine(b,"42.json"),"broken");
        var farm=Game("Farm","413150");var mountain=Game("Celeste","504230");
        var unsupported=Game("Bad","43");
        var xml="<SaveGame><player><year>44</year></player><dayOfMonth>9</dayOfMonth><currentSeason>fall</currentSeason><year>2</year></SaveGame>";
        var path=Path.Combine(t,@"StardewValley\Saves\Synthetic_12345\Synthetic_12345");
        Write(path,xml);
        mountain.Paths.Add(Path.Combine(t,"Celeste.exe"));
        Write(Path.Combine(t,@"Saves\0.celeste"),"<SaveData><TotalStrawberries>21</TotalStrawberries><TotalDeaths>91</TotalDeaths></SaveData>");
        var facts=ProgressReader.Read(new List<Item>{official,local,farm,mountain,unsupported},new[]{steam,steam},new Watch[0],t,token);
        var merged=Game("two editions","");
        merged.SteamIds.AddRange(new[]{"42","44"});
        Write(Path.Combine(a,"44.json"),@"[[""achievements"",{""data"":{""nAchieved"":11,""nTotal"":11}}]]");
        var editions=ProgressReader.Read(new List<Item>{merged},new[]{steam},new Watch[0],t,token)[merged.Id];
        Expect(editions.Accounts.Count==3&&editions.Accounts.Any(x=>x.Earned==11&&x.Account.Contains("44")),"multi-edition identities");
        var scores=facts[official.Id].Accounts;
        Expect(scores.Count==2&&scores.Any(x=>x.Earned==0&&x.Total==11),"account separation and measured zero");
        var best=scores.Single(x=>x.Earned==3);
        Expect(best.Details.Count==2&&best.Details.Any(m=>m.When==100)&&best.Details.Any(m=>m.Goal=="2 / 9"),"time and goal");
        Expect(!facts[local.Id].HasFacts&&!facts[unsupported.Id].HasFacts,"no false link or made-up zero");
        Expect(facts[farm.Id].Saves.Single().Contains("第 2 年  ·  秋季第 9 天")&&File.ReadAllText(path)==xml,"read-only farm progress");
        Expect(facts[mountain.Id].Saves.Single().Contains("草莓 21"),"collectibles");
        Expect(ProgressReader.ParseSave(Xml(xml.Replace(">9<",">35<")),"413150")=="","invalid date");
        try{ProgressReader.ParseSave(Xml("<!DOCTYPE SaveGame><SaveGame/>"),"413150");throw new Exception("DTD");}catch(XmlException){}
    }
}
