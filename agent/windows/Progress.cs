using System;
using System.IO;
using System.Xml;
using System.Linq;
using System.Collections.Generic;
using System.Globalization;
using System.Threading;
using System.Text.RegularExpressions;
using Map=System.Collections.Generic.Dictionary<string,object>;

public sealed class Medal {
    public string Id="",Name="",Goal="",Description="",Icon="";
    public bool Unknown,Hidden;
    public long Observed;
    public bool Unlocked;
    public long When;
}
public sealed class Score {
    public string Account="",Profile="",Product="",Source="cache";
    public long ReadAt;
    public bool Complete {get{return Details.Count==Total&&Details.All(x=>!x.Unknown)&&Details.Count(x=>x.Unlocked)==Earned;}}
    public long Seen;
    public int Earned,Total;
    public List<Medal> Details=new List<Medal>();
}
public sealed class GameProgress {
    public List<Score> Accounts=new List<Score>();
    public List<string> Saves=new List<string>();
    public string Note="";
    public bool HasFacts{get{return Accounts.Count>0||Saves.Count>0;}}
}
public static class ProgressReader {
    static void AddSummary(Dictionary<string,Score> all,string id,object row){
        if(ReadFields.Int(row,"appid")!=IdNumber(id))return;
        long value=ReadFields.Int(row,"unlocked"),max=ReadFields.Int(row,"total"),time=ReadFields.Int(row,"cache_time",0);
        if(value<0||max<0||max>100000||value>max||time>ReadFields.Now+86400)return;
        Score previous;
        if(all.TryGetValue(id,out previous)&&previous.Seen>=time)return;
        all[id]=new Score{Earned=(int)value,Total=(int)max,Seen=time};
    }
    static long IdNumber(string id){return ReadFields.Id(id)?long.Parse(id,CultureInfo.InvariantCulture):-2;}
    public static Dictionary<string,Score> Summaries(object root){
        var all=new Dictionary<string,Score>();
        var rows=ReadFields.Field(root,"mapCache");
        foreach(var r in ReadFields.ArrayOf(rows)){
            var pair=r as object[];
            if(pair!=null&&pair.Length==2)AddSummary(all,Convert.ToString(pair[0],CultureInfo.InvariantCulture),pair[1]);
        }
        var keyed=rows as Map;
        if(keyed!=null)foreach(var pair in keyed)AddSummary(all,pair.Key,pair.Value);
        return all;
    }
    static double Numeric(object value){
        if(!(value is int||value is long||value is double||value is decimal))return -1;
        double n=Convert.ToDouble(value,CultureInfo.InvariantCulture);
        return n>=0&&n<=1000000000000?n:-1;
    }
    // vecHighlight is a subset. Never count listed items as the account's total.
    public static Score Details(object root,Score summary,long modified){
        object section=ReadFields.Field(root,"achievements");
        foreach(var group in ReadFields.ArrayOf(root)){
            var row=group as object[];
            if(row!=null&&row.Length==2&&row[0] as string=="achievements"){section=row[1];break;}
        }
        var body=ReadFields.Field(section,"data")??section;
        long value=ReadFields.Int(body,"nAchieved"),total=ReadFields.Int(body,"nTotal");
        if(value<0||total<0||value>total||total>100000)return summary;
        if(summary!=null&&summary.Seen>modified&&(summary.Earned!=value||summary.Total!=total))return summary;
        var score=new Score{Earned=(int)value,Total=(int)total,Seen=Math.Max(modified,summary==null?0:summary.Seen)};
        var ids=new HashSet<string>();
        foreach(var field in new[]{"vecHighlight","vecAchievedHidden","vecUnachieved","vecAchieved"}){
            foreach(var item in ReadFields.ArrayOf(ReadFields.Field(body,field))){
                string name=ReadFields.Str(item,"strName");
                object unlocked=ReadFields.Field(item,"bAchieved");
                string id=ReadFields.Field(item,"strID") as string;
                if(!AchievementIndex.ValidId(id)||!ids.Add(id))continue;
                var m=new Medal{Id=id,Name=name==""?id:name,Unlocked=unlocked is bool&&(bool)unlocked,
                    Unknown=!(unlocked is bool),Hidden=field=="vecAchievedHidden"||true.Equals(ReadFields.Field(item,"bHidden")),
                    Description=ReadFields.Str(item,"strDescription",1024),Icon=AchievementIndex.Icon(ReadFields.Str(item,"strIcon",512)),Observed=modified};
                long ts=ReadFields.Int(item,"rtUnlocked");
                if(m.Unlocked&&ts>0&&ts<=ReadFields.Now+86400)m.When=ts;
                double cur=Numeric(ReadFields.Field(item,"flCurrentProgress")),max=Numeric(ReadFields.Field(item,"flMaxProgress"));
                if(!m.Unknown&&!m.Unlocked&&cur>=0&&max>0&&cur<=max)m.Goal=cur.ToString("0.##")+" / "+max.ToString("0.##");
                score.Details.Add(m);

            }
        }
        if(score.Details.Count>score.Total||score.Details.Count(x=>x.Unlocked)>score.Earned||score.Details.Count(x=>!x.Unlocked&&!x.Unknown)>score.Total-score.Earned)return summary;
        score.Details=score.Details.OrderByDescending(x=>x.When).ToList();
        return score;
    }
    static string Cache(string root,string name){
        var path=Path.Combine(root,name);
        return File.Exists(path)&&Libraries.Clean(path)!=""?path:"";
    }
    static object Load(string name,int bytes){return ReadFields.Json(LocalExtras.Read(name,bytes));}
    static void Steam(string root,Dictionary<string,List<Item>> games,Dictionary<string,GameProgress> results,HashSet<string> visited,CancellationToken stop){
        var baseDir=Libraries.Folder(Path.Combine(root,"userdata"));if(baseDir=="")return;
        foreach(string user in Directory.EnumerateDirectories(baseDir)){
            stop.ThrowIfCancellationRequested();
            string number=Path.GetFileName(user);uint account;
            if(!uint.TryParse(number,NumberStyles.None,CultureInfo.InvariantCulture,out account)||account==0)continue;
            string cache=Libraries.Folder(Path.Combine(user,"config","librarycache"));
            if(cache==""||!visited.Add(cache))continue;
            string tag="Steam · 尾号 "+number.Substring(Math.Max(0,number.Length-4));
            var summaries=new Dictionary<string,Score>();
            bool damaged=false;
            try{
                string path=Cache(cache,"achievement_progress.json");
                if(path!="")summaries=Summaries(Load(path,12*1024*1024));
            }catch{damaged=true;}
            foreach(var pair in games){
                stop.ThrowIfCancellationRequested();
                Score stats;summaries.TryGetValue(pair.Key,out stats);
                bool bad=damaged;
                try{
                    string file=Cache(cache,pair.Key+".json");
                    if(file!=""){
                        var stamp=File.GetLastWriteTimeUtc(file);
                        var data=Load(file,4194304);
                        if(stamp==File.GetLastWriteTimeUtc(file))stats=Details(data,stats,(long)(stamp-Agent.Epoch).TotalSeconds);
                    }
                }catch{bad=true;}
                if(stats!=null){
                    stats.Account=tag+"    ·    商品 "+pair.Key;
                    stats.Profile=account.ToString(CultureInfo.InvariantCulture);
                    stats.Product=pair.Key;stats.ReadAt=ReadFields.Now;
                }
                foreach(var g in pair.Value){
                    if(stats!=null)results[g.Id].Accounts.Add(stats);
                    if(bad)results[g.Id].Note="部分 Steam 缓存损坏、过大或正被占用。";
                }
            }
        }
    }
    public static string ParseSave(Stream stream,string format){
        var fields=new Dictionary<string,string>();
        bool farm=format=="413150";
        if(!farm&&format!="504230")return "";
        var names=farm?new[]{"year","currentSeason","dayOfMonth"}:new[]{"TotalStrawberries","TotalDeaths","UnlockedAreas"};
        var settings=new XmlReaderSettings{DtdProcessing=DtdProcessing.Prohibit,XmlResolver=null,MaxCharactersInDocument=32*1024*1024,IgnoreComments=true,IgnoreWhitespace=true};
        using(var r=XmlReader.Create(stream,settings)){
            r.MoveToContent();
            if(r.LocalName!=(farm?"SaveGame":"SaveData")||r.NamespaceURI!="")return "";
            if(!r.Read())return "";
            while(!r.EOF){
                if(r.Depth==1&&r.NodeType==XmlNodeType.Element&&r.NamespaceURI==""&&names.Contains(r.LocalName)){
                    var key=r.LocalName;if(fields.ContainsKey(key))return "";
                    fields[key]=r.ReadElementContentAsString().Trim();
                }else if(!r.Read())break;
            }
        }
        Func<string,int> num=k=>{
            int v;return fields.ContainsKey(k)&&int.TryParse(fields[k],NumberStyles.None,CultureInfo.InvariantCulture,out v)&&v>=0?v:-1;
        };
        if(farm){
            if(!fields.ContainsKey("currentSeason"))return "";
            int season=Array.IndexOf(new[]{"spring","summer","fall","winter"},fields["currentSeason"]);
            int y=num("year"),day=num("dayOfMonth");
            if(season<0||y<1||y>99999||day<1||day>28)return "";
            return "第 "+y+" 年  ·  "+new[]{"春","夏","秋","冬"}[season]+"季第 "+day+" 天";
        }
        int berries=num("TotalStrawberries"),deaths=num("TotalDeaths"),areas=num("UnlockedAreas");
        if(berries<0||deaths<0)return "";
        return "草莓 "+berries+"  ·  死亡 "+deaths+(areas>=0?"  ·  解锁区域值 "+areas:"");
    }
    static void Saves(Item g,IEnumerable<Watch> sources,string roaming,GameProgress result,CancellationToken stop){
        bool farm=g.SteamId=="413150",mountain=g.SteamId=="504230";
        var roots=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        if(farm&&roaming!="")roots.Add(Path.Combine(roaming,"StardewValley","Saves"));
        if(mountain)foreach(var exe in g.Paths)roots.Add(Path.Combine(Path.GetDirectoryName(exe),"Saves"));
        foreach(var watch in sources.Where(w=>w.Enabled&&w.Game==g.Id&&w.Kind=="save"&&w.Selection=="[]"))roots.Add(watch.Root);
        var paths=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach(var raw in roots){
            string root=Libraries.Folder(raw);if(root=="")continue;
            try{
                if(!farm)foreach(var p in Directory.EnumerateFiles(root,"*.celeste").Take(10))if(Regex.IsMatch(Path.GetFileName(p),@"^\d+\.celeste$"))paths.Add(p);
                if(!mountain)foreach(string dir in new[]{root}.Concat(Directory.EnumerateDirectories(root).Take(40))){
                    string n=Path.GetFileName(dir);
                    if(Regex.IsMatch(n,@"^.{1,120}_[0-9]{3,22}$"))paths.Add(Path.Combine(dir,n));
                }
            }catch{result.Note="存档目录暂时不可读。";}
        }
        foreach(string path in paths.OrderBy(x=>x).Take(24)){
            stop.ThrowIfCancellationRequested();
            if(Cache(Path.GetDirectoryName(path),Path.GetFileName(path))=="")continue;
            try{
                bool celeste=path.EndsWith(".celeste",StringComparison.OrdinalIgnoreCase);
                var time=File.GetLastWriteTimeUtc(path);
                var info=new FileInfo(path);if(info.Length>32*1024*1024||info.Length==0)throw new InvalidDataException();
                string line;
                using(var f=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.Read))
                    line=ParseSave(f,celeste?"504230":"413150");
                if(line!=""&&time==File.GetLastWriteTimeUtc(path))result.Saves.Add((celeste?"蔚蓝":"星露谷物语")+"  ·  "+line+"    "+time.ToLocalTime().ToString("yyyy-MM-dd HH:mm"));
            }catch{result.Note="部分存档格式不支持、过大或正在写入。";}
        }
    }
    public static Dictionary<string,GameProgress> Read(List<Item> library,string[] roots,IEnumerable<Watch> watches,string roaming,CancellationToken stop){
        var results=library.ToDictionary(x=>x.Id,x=>new GameProgress());
        var games=library.SelectMany(x=>x.SteamIds.Concat(new[]{x.SteamId}).Where(ReadFields.Id).Distinct()
            .Select(id=>new{Id=id,Game=x})).GroupBy(x=>x.Id).ToDictionary(k=>k.Key,k=>k.Select(y=>y.Game).ToList());
        if(games.Count>0){
            var visited=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach(var r in roots)try{Steam(r,games,results,visited,stop);}catch{stop.ThrowIfCancellationRequested();foreach(var g in library.Where(x=>x.SteamId!=""))results[g.Id].Note="部分 Steam 账号目录无法读取。";}
        }
        var sources=watches.Where(x=>x.Kind=="save"&&x.Enabled).ToLookup(x=>x.Game);
        foreach(var g in library){
            stop.ThrowIfCancellationRequested();
            if(g.SteamId=="413150"||g.SteamId=="504230"||sources.Contains(g.Id))Saves(g,sources[g.Id],roaming,results[g.Id],stop);
        }
        return results;
    }
}
