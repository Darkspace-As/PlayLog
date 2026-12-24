using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

public static partial class Agent {
    public static List<string> HistoryKeys(){
        var ids=new List<string>();
        Index(db=>Query(db,"SELECT DISTINCT CAST(h.app_id AS TEXT) FROM steam_history h LEFT JOIN identities i ON i.provider='Steam' AND i.scope='' AND i.product_id=CAST(h.app_id AS TEXT) WHERE i.game_id IS NULL AND h.app_id>0 AND h.app_id<=2147483647 AND (h.cumulative_minutes IS NOT NULL OR h.last_played_unix>0)",q=>ids.Add(Text(q,0))));
        return ids;
    }
    public static async Task<Dictionary<string,string>> TraceIds(string source,IEnumerable<string> ids,Dictionary<string,string> labels=null){
        var result=new Dictionary<string,string>();
        var rows=ids.Where(ReadFields.Id).Distinct().ToList();
        for(int i=0;i<rows.Count;i+=32){
            var batch=rows.Skip(i).Take(32).ToArray();
            var args=new List<string>{"desktop-traces","--origin",source,"--apps",string.Join(",",batch)};
            if(labels!=null){
                var names=batch.Where(labels.ContainsKey).ToDictionary(id=>id,id=>labels[id]);
                if(names.Count>0)args.AddRange(new[]{"--labels",Convert.ToBase64String(System.Text.Encoding.UTF8.GetBytes(Preferences.Serializer().Serialize(names)))});
            }
            var reply=await Cli(args.ToArray()).ConfigureAwait(false);
            foreach(var e in Preferences.Serializer().Deserialize<Dictionary<string,string>>(reply))result.Add(e.Key,e.Value);
        }
        return result;
    }
}
public static partial class Organizer {
    public const string Rules="2026.12-r1";
    static IEnumerable<string> Dirs(string dir,Catalog cat){
        if(Libraries.Folder(dir)=="")return new string[0];
        try{return Directory.EnumerateDirectories(dir).Where(x=>Libraries.Folder(x)!="").ToArray();}
        catch{cat.Warn("目录权限受限或离线 · "+dir);return new string[0];}
    }
    static bool AnyMatch(string dir,string pattern,Catalog cat){
        if(Libraries.Folder(dir)=="")return false;
        try{return Directory.EnumerateFiles(dir).Any(f=>Regex.IsMatch(Path.GetFileName(f),pattern,RegexOptions.IgnoreCase)&&Libraries.Clean(f)!=""&&new FileInfo(f).Length>0);}
        catch{cat.Warn("文件暂时不可读 · "+dir);return false;}
    }
    public static async Task TraceSteam(Catalog cat,Preferences prefs){
        var keys=new HashSet<string>(Agent.HistoryKeys());
        foreach(string root in cat.SteamRoots){
            if(prefs.Media)foreach(var user in Dirs(Path.Combine(root,"userdata"),cat)){
                uint id;if(!uint.TryParse(Path.GetFileName(user),out id)||id==0)continue;
                foreach(var app in Dirs(Path.Combine(user,@"760\remote"),cat)){
                    string key=Path.GetFileName(app);
                    if(!ReadFields.Id(key)||key=="753"||key=="760"||key=="0")continue;
                    if(AnyMatch(Path.Combine(app,"screenshots"),@"\.(png|jpg|jpeg|webp|bmp)$",cat))keys.Add(key);
                }
            }
        }
        keys.ExceptWith(Agent.Read().Library.SelectMany(g=>g.SteamIds));
        var titles=new Dictionary<string,string>();
        keys.ExceptWith(new[]{"753","760","228980","480"});
        foreach(string root in cat.SteamRoots){
            if(keys.Count==0)break;
            var info=SteamInfo.Load(root,keys,cat);
            foreach(var i in info){
                if(i.Value.Type!=""&&!i.Value.Game)keys.Remove(i.Key);
                else if(!string.IsNullOrWhiteSpace(i.Value.Title)&&i.Value.Title.Length<=120&&!i.Value.Title.Any(char.IsControl))titles[i.Key]=i.Value.Title.Trim();
            }
        }
        await Agent.TraceIds("Steam",keys.OrderByDescending(titles.ContainsKey),titles).ConfigureAwait(false);
    }
    // Independently authored, narrow rules. Never enumerate a profile tree or a whole drive.
    public static async Task Residual(Catalog cat,Preferences prefs,List<Watch> watches,string docs,string roaming,string local){
        var hits=new List<Tuple<string,string>>();
        Action<string,string,string> match=(id,root,regex)=>{
            if(AnyMatch(root,regex,cat))hits.Add(Tuple.Create(id,root));
        };
        if(!string.IsNullOrEmpty(docs)){
            match("489830",Path.Combine(docs,@"My Games\Skyrim Special Edition\Saves"),@"\.ess$");
            match("377160",Path.Combine(docs,@"My Games\Fallout4\Saves"),@"\.fos$");
        }
        if(!string.IsNullOrEmpty(roaming)){
            foreach(var folder in Dirs(Path.Combine(roaming,"EldenRing"),cat))
                if(Regex.IsMatch(Path.GetFileName(folder),@"^\d{8,20}$"))match("1245620",folder,@"^ER\d+\.sl2$");
            foreach(var farm in Dirs(Path.Combine(roaming,@"StardewValley\Saves"),cat)){
                string n=Path.GetFileName(farm);
                if(Regex.IsMatch(n,@"^.{1,120}_\d{3,22}$"))match("413150",farm,"^"+Regex.Escape(n)+"$");
            }
        }
        if(!string.IsNullOrEmpty(local)){
            foreach(var player in Dirs(Path.Combine(local,@"Larian Studios\Baldur's Gate 3\PlayerProfiles"),cat))
                foreach(var slot in Dirs(Path.Combine(player,@"Savegames\Story"),cat))match("1086940",slot,@"\.lsv$");
        }
        var ids=await Agent.TraceIds("SaveRule",hits.Select(e=>e.Item1)).ConfigureAwait(false);
        var enabled=new HashSet<string>(Agent.Read().Library.Where(g=>g.Enabled).Select(g=>g.Id));
        foreach(var hit in hits)if(enabled.Contains(ids[hit.Item1])){
            int count=watches.Count;
            await Attach(cat,prefs,watches,"save",hit.Item2,ids[hit.Item1]).ConfigureAwait(false);
            if(count<watches.Count)prefs.TraceSources.Add(watches.Last().Id);
        }
    }
}
