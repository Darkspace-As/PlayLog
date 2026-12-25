using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Text.RegularExpressions;
using Obj=System.Collections.Generic.Dictionary<string,object>;

public sealed partial class Ludusavi {
    static string Local(string path){return path.Replace('/','\\');}
    public static bool RegistryAllowed(string key){
        string s=key.Replace('\\','/').TrimEnd('/');
        return Regex.IsMatch(s,@"^HKEY_CURRENT_USER/Software/(?!Microsoft(?:/|$)|Classes(?:/|$)|Policies(?:/|$)|Windows(?:/|$))[^/]+/[^/]+",RegexOptions.IgnoreCase)
            && !s.Contains("..")&&!s.Contains("*")&&!s.Contains("\n");
    }
    static IEnumerable<string> Identities(Obj desc,bool primaryOnly=false){
        foreach(var store in new[]{"steam","gog"}){
            string prefix=store=="steam"?"Steam · ":"GOG · ";
            var id=Str(Map(desc,store),"id");
            if(id!="")yield return prefix+id;
            if(primaryOnly)continue;
            foreach(var extra in ArrayOf(Map(desc,"id"),store+"Extra"))yield return prefix+extra;
        }
    }
    static string Reason(Exception ex){
        return ex is UnauthorizedAccessException?"访问受限":ex is FileNotFoundException||ex is DirectoryNotFoundException?"位置不存在或离线":"文件不可用或被占用";
    }
    static void Block(ManagedSave x,string issue){
        if(x.Issue=="")x.Issue=issue;
        if(!x.Notes.Contains(issue))x.Notes.Add(issue);
    }
    ManagedSave Describe(string title,Obj raw,List<Watch> legacy,bool disabled){
        var x=new ManagedSave{Title=title,Change=Str(raw,"change"),Decision=Str(raw,"decision")};
        var files=Require(raw,"files");var keys=Require(raw,"registry");
        x.RawFiles=files.Count;x.RawKeys=keys.Count;
        if(disabled||x.Decision=="Ignored")Block(x,"被排除 · 游戏已停用");
        else if(x.Decision!="Processed"||Yes(raw,"failed"))Block(x,"处理失败或未处理");
        foreach(var pair in files.Concat(keys)){
            bool registry=keys.ContainsKey(pair.Key);
            var info=pair.Value as Obj;
            if(info==null)throw new InvalidDataException("项目数据格式错误。");
            bool skipped=Yes(info,"ignored");
            string path=pair.Key;
            string note=skipped?"已排除":Yes(info,"failed")?"读取失败":ManagedSave.ChangeLabel(Str(info,"change"));
            var shared=ArrayOf(info,"duplicatedBy");if(shared.Length>0)x.Shared++;
            x.Notes.Add(note+"    "+path+(shared.Length>0?"    共享   "+string.Join(", ",shared):""));
            if(Yes(info,"failed")||info.ContainsKey("error")){Block(x,"逐项失败 · 请检查权限或占用");continue;}
            if(skipped){x.Excluded++;continue;}
            if(Str(info,"change")=="Removed")continue;
            if(registry){
                if(!RegistryAllowed(path))Block(x,"注册表超出授权边界");
                x.Keys.Add(path);
                continue;
            }
            string src=Local(path);
            x.Files.Add(src);
            long bytes;
            if(!long.TryParse(Str(info,"bytes"),out bytes)||bytes<0)throw new InvalidDataException("文件大小不可用。");
            x.Bytes+=bytes;
            if(Str(info,"redirectedPath")!="")x.Notes.Add("规则重定向至   "+Str(info,"redirectedPath"));
            if(!IC.Equals(Libraries.Clean(src),src)){
                try{File.GetAttributes(src);Block(x,"路径边界或重解析限制");}
                catch(Exception ex){Block(x,Reason(ex));}
            }
            var prior=legacy.FirstOrDefault(w=>w.Kind=="save"&&Libraries.Under(src,w.Root));
            if(prior!=null)Block(x,prior.Enabled?"已由旧来源管理 · 请先核对重叠来源":"旧来源已禁用 · 请先核对授权范围");
        }
        if(x.Files.Count+x.Keys.Count==0)Block(x,x.Excluded>0?"已全部排除":"位置不存在或无当前文件");
        if(x.Shared>0&&!Settings.Reviewed.Contains(title))Block(x,"存在共享引用 · 请确认");
        return x;
    }
    public string Canonical(Item game,CancellationToken token){
        Ensure(token);
        var manifest=RequireManifest(Config,token);
        var titles=manifest.Where(x=>Settings.Links.ContainsKey(x.Key)?Settings.Links[x.Key]==game.Id:Identities(x.Value as Obj).Any(id=>game.Products.Contains(id))).Select(x=>x.Key).ToList();
        if(titles.Count!=1)throw new IOException(titles.Count==0?"没有可信编号，请整库扫描后关联规范标题。":"有多条候选规则，请从整库结果中选择。");
        return titles[0];
    }
    public void Bind(string name,string game){
        if(game=="")Settings.Links.Remove(name);else Settings.Links[name]=game;
        Settings.Automatic.Remove(name);Settings.Assisted.Remove(name);Settings.AutoOwners.Remove(name);Settings.Reserved.Remove(name);
        var task=TaskFor(name);task.Scope="";task.Retry=0;
        var row=Items.FirstOrDefault(x=>x.Title==name);
        if(row!=null&&game!=""&&row.Decision!="")task.Scope=Scope(row,game,"手动确认");
        Settings.Reviewed.Remove(name);Persist();
    }
    public void Scan(List<Item> library,CancellationToken token,string single=""){
        Ensure(token);Warning="";
        var manifest=RequireManifest(Config,token);
        var b=Require(Configuration(),"backup");
        var excluded=new HashSet<string>(ArrayOf(b,"ignoredGames").OfType<string>());
        var owners=library.SelectMany(g=>g.Products.Select(p=>new{Product=p,Game=g})).ToLookup(r=>r.Product,r=>r.Game,IC);
        var hits=new Dictionary<string,List<Item>>();
        var uncertain=new Dictionary<string,string>();
        foreach(var entry in manifest){
            var desc=entry.Value as Obj;
            if(desc==null)continue;
            var possible=Identities(desc).SelectMany(i=>owners[i]).Distinct().ToList();
            var matches=possible;
            string chosen;
            if(Settings.Links.TryGetValue(entry.Key,out chosen)){
                matches=library.Where(g=>g.Id==chosen).ToList();
                foreach(var other in possible.Except(matches))uncertain[other.Id]="此规则已手动关联其他作品 · "+entry.Key;
            }else if(possible.Count>1){
                // A secondary ID can represent a DLC or benchmark. It must not displace
                // the main product, or collapse two equally strong platform identities.
                var primary=Identities(desc,true).SelectMany(i=>owners[i]).Distinct().ToList();
                if(primary.Count>0)matches=primary;
                foreach(var other in possible.Except(matches))uncertain[other.Id]="附加编号 · 规则归主商品 "+entry.Key;
            }
            if(matches.Count>0)hits[entry.Key]=matches;
            if(matches.Count>1)foreach(var other in matches)uncertain[other.Id]="归属待确认 · 多个商品身份 "+entry.Key;
        }
        var args=new List<string>{"backup","--preview","--api","--no-cloud-sync","--path",History};
        if(single!=""){
            if(!manifest.ContainsKey(single))throw new IOException("无对应清单标题。");
            args.Add("--");args.Add(single);
        }
        var parsed=Parse(Run(Config,token,args.ToArray(),true));
        var raw=Require(parsed,"games");var overall=Require(parsed,"overall");
        if(Str(overall,"totalGames")!=raw.Count.ToString()&&raw.Count==0&&Str(overall,"totalGames")!="0")throw new InvalidDataException("扫描结果不完整。");
        var previous=HistoryList(History,token);
        var legacy=Agent.WatchList();
        var rows=new List<ManagedSave>();
        var missing=new Dictionary<string,string>();
        foreach(var title in raw.Keys.Concat(previous.Keys).Concat(excluded).Concat(hits.Keys).Concat(Settings.Links.Keys).Concat(Settings.Tasks.Where(x=>x.Value.Count>0).Select(x=>x.Key)).Distinct()){
            token.ThrowIfCancellationRequested();
            if(single!=""&&title!=single)continue;
            bool off=excluded.Contains(title);
            var row=raw.ContainsKey(title)?Describe(title,Require(raw,title),legacy,off):
                new ManagedSave{Title=title,Issue=off?"已排除":previous.ContainsKey(title)?"仅有备份历史":manifest.ContainsKey(title)?"未命中 · 位置不存在或受筛选限制":"无匹配规则"};
            if(hits.ContainsKey(title)&&hits[title].Count==1){
                var game=hits[title][0];row.Game=game.Id;
                row.Evidence=Settings.Links.ContainsKey(title)?"手动确认":string.Join(", ",Identities(Map(manifest,title)).Where(x=>game.Products.Contains(x)));
                row.Strong=Settings.Links.ContainsKey(title)||Identities(Map(manifest,title),true).Any(game.Products.Contains);
                if(!game.Enabled)Block(row,"作品已停用");
            }else row.Evidence=hits.ContainsKey(title)?"身份冲突":"缺少可信商品身份";
            if(previous.ContainsKey(title))HistoryInto(row,Require(previous,title));
            SaveTask known;
            if(row.Versions.Count==0&&Settings.Tasks.TryGetValue(title,out known)&&known.Count>0){
                row.UnavailableVersions=known.Count;
                row.Issue="已有备份不可读 · 请检查该作品的目录及 mapping.yaml";
                row.Notes.Add(row.Issue);
            }
            CheckScope(row);
            rows.Add(row);
        }
        // A missing or unparseable mapping is not evidence that the user removed history.
        foreach(var r in rows.Where(x=>x.UnavailableVersions==0))Remember(r);
        Persist();
        if(single==""){
            var covered=new HashSet<string>(rows.Select(r=>r.Game));
            foreach(var g in library.Where(g=>!covered.Contains(g.Id)))
                missing[g.Id]=uncertain.ContainsKey(g.Id)?uncertain[g.Id]:"无匹配规则或可信商品编号";
        }
        if(single!=""){
            Items.RemoveAll(x=>x.Title==single);Items.AddRange(rows);
        }else{
            RawCount=raw.Count;RawFiles=rows.Sum(x=>x.RawFiles);RawKeys=rows.Sum(x=>x.RawKeys);
            Items=rows;Unseen=missing;Checked=DateTime.Now.ToString("yyyy.MM.dd HH:mm:ss");
        }
    }
    public Obj HistoryList(string path,CancellationToken token){
        if(IC.Equals(path,History))CheckHistory();
        if(!Directory.Exists(path)){
            if(IC.Equals(path,History)&&!HistoryExpected)return new Obj();
            throw new IOException("备份位置离线、缺失或读取受限，无法列出版本。");
        }
        Guard(path);return Require(Call(Config,token,"backups","--api","--path",path),"games");
    }
    public static void HistoryInto(ManagedSave item,Obj info){
        item.HistoryPath=Str(info,"backupPath");
        item.Versions=ArrayOf(info,"backups").OfType<Obj>().OrderByDescending(x=>Str(x,"when")).ToList();
    }
    public static string Version(Obj v){
        DateTime date;
        var n=Str(v,"name");
        string kind=n.Contains("-diff")?"差异":n=="."||n.StartsWith("backup-")?"完整":"类型未知";
        return (DateTime.TryParse(Str(v,"when"),out date)?date.ToLocalTime().ToString("yyyy.MM.dd  HH:mm:ss"):n)+"   ·   "+kind+(Yes(v,"locked")?"   ·   已锁定":"")+"    "+Str(v,"comment");
    }
}
