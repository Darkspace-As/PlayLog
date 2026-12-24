using System;
using System.IO;
using System.Linq;
using System.IO.Compression;
using System.Collections.Generic;
using System.Threading.Tasks;
using System.Text.RegularExpressions;
using System.Runtime.InteropServices;

// Local inventory only. Never serialize to the exchange ledger, online lookups or logs.
public sealed class SaveHit {
    public string Root="",Evidence="",Issue="",Source="",Owner="",Group="",Account="";
    public bool Trusted,Remote;
    public long Bytes;
    public int Files;
    public DateTime Latest;
    internal List<string> Signs=new List<string>();
}
public sealed class SaveAudit {
    public string Id,Title,Platform,Build,Installation,Accounts;
    public int Versions;
    public List<string> Checks=new List<string>();
    public List<SaveHit> Hits=new List<SaveHit>();
    public bool Matched;
    public int Files{get{return Hits.Where(h=>!Hits.Any(parent=>parent!=h&&parent.Files>0&&parent.Issue.IndexOf("超过",StringComparison.Ordinal)<0&&Libraries.Under(h.Root,parent.Root))).Sum(h=>h.Files);}}
    public int Locations{get{return Hits.Count(h=>h.Files>0);}}
    public string State{
        get{
            if(Hits.Any(h=>h.Files>0&&h.Source!=""&&h.Issue==""))return "已登记位置";
            if(Hits.Any(h=>h.Files>0&&h.Issue==""))return "已找到";
            if(Hits.Any(h=>h.Issue.Contains("归属")))return "归属待确认";
            if(Hits.Any(h=>h.Issue!=""))return Hits.First(h=>h.Issue!="").Issue;
            if(!Matched)return "未有匹配规则";
            return Checks.Any(s=>s.Contains("受限")||s.Contains("离线"))?"位置离线或受限":"已检查 · 未见文件";
        }
    }
}
public sealed class SaveSurvey {
    const int FileCap=10000;
    public const string Revision="2026.12-r2 / ed36f195";
    static readonly StringComparer IC=StringComparer.OrdinalIgnoreCase;
    static readonly Lazy<ILookup<string,string>> index=new Lazy<ILookup<string,string>>(Load);
    public readonly Dictionary<string,SaveAudit> Results=new Dictionary<string,SaveAudit>();
    readonly Dictionary<string,string> roots=new Dictionary<string,string>(IC);
    readonly List<string> users=new List<string>();
    readonly List<Watch> watches;
    readonly Preferences prefs;
    readonly Catalog catalog;
    [DllImport("shell32.dll",ExactSpelling=true)]
    static extern int SHGetKnownFolderPath(ref Guid id,uint flags,IntPtr token,[MarshalAs(UnmanagedType.LPWStr)]out string path);
    static string Known(string id){
        Guid key=new Guid(id);string p;
        return SHGetKnownFolderPath(ref key,0,IntPtr.Zero,out p)==0?p:"";
    }
    static ILookup<string,string> Load(){
        var list=new List<string[]>();
        using(var gz=new GZipStream(typeof(SaveSurvey).Assembly.GetManifestResourceStream("locations"),CompressionMode.Decompress))
        using(var reader=new StreamReader(gz)){
            string line;
            while((line=reader.ReadLine())!=null)list.Add(line.Split('\t'));
        }
        return list.ToLookup(x=>x[0]+" · "+x[1],x=>x[2],IC);
    }
    public SaveSurvey(Catalog c,Preferences p,Dictionary<string,string> redirected=null){
        catalog=c;prefs=p;watches=Agent.WatchList().Where(s=>s.Kind=="save").ToList();
        roots["<winDocuments>"]=Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
        roots["<winAppData>"]=Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        roots["<winLocalAppData>"]=Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        roots["<winProgramData>"]=Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
        roots["<low>"]=Known("A520A1A4-1780-4FF6-BD18-167343C5AF16");
        roots["<saved>"]=Known("4C5C32FF-BB9D-43B0-B5B4-2D72E54EAAA4");
        if(redirected!=null)foreach(var k in roots.Keys.ToArray())roots[k]=redirected.ContainsKey(k)?redirected[k]:"";
        if(p.History)foreach(var s in c.SteamRoots){
            string baseDir=Path.Combine(s,"userdata");
            if(Libraries.Folder(baseDir)=="")continue;
            try{users.AddRange(Directory.GetDirectories(baseDir).Where(u=>Regex.IsMatch(Path.GetFileName(u),@"^[1-9][0-9]{0,9}$")&&Libraries.Folder(u)!=""));}
            catch{c.Warn("Steam 用户目录不可读，无法核对存档。");}
        }
    }
    static bool Safe(string s){
        return s.Length>0&&s.Length<=140&&s!="."&&!s.Contains("..")&&s==s.TrimEnd(' ','.')&&s.IndexOfAny(Path.GetInvalidFileNameChars())<0;
    }
    static string Reason(Exception e){
        if(e is UnauthorizedAccessException)return "权限受限";
        if(e is PathTooLongException)return "路径过长";
        if(e is DirectoryNotFoundException||e is FileNotFoundException)return "目录不存在";
        return e is InvalidDataException?e.Message:"离线或读取受限";
    }
    static void Clean(string path){
        if(path.Length<4||path[1]!=':'||path[2]!='\\')throw new InvalidDataException("网络或非常规位置受限");
        if(!Directory.Exists(Path.GetPathRoot(path)))throw new InvalidDataException("磁盘离线");
        for(string d=path;d!=null&&d.Length>3;d=Path.GetDirectoryName(d))
            if((File.GetAttributes(d)&(FileAttributes.ReparsePoint|FileAttributes.Offline))!=0)throw new InvalidDataException("位置离线或重解析受限");
    }
    static readonly Regex blocked=new Regex(@"(?:credential|password|cookie|token|login|secret|private_key|wallet|auth|sessionstore|browser)|(^|\\)(?:\.|cache\\|logs\\|temp\\|tmp\\|userdata\\|thumbnails\\)",RegexOptions.IgnoreCase);
    static readonly Regex extensions=new Regex(@"^\.(sav|save|dat|bin|json|xml|ini|cfg|srm|state|bak|slot|es3|sl2|ess|fos|lsv|celeste|skse|f4se|history|menu_state|sokoban_status|old|backup|game|bytes|txt|vcfg|lst|s|dt|sgd|aws|png|jpg|jpeg|profile|idx|data|db)$",RegexOptions.IgnoreCase);
    static void Count(SaveHit h,string dir,ref int visited,int depth){
        if(depth>12)throw new InvalidDataException("超过 12 层，不提交部分版本");
        foreach(string file in Directory.EnumerateFileSystemEntries(dir)){
            if(++visited>FileCap)throw new InvalidDataException("超过 10000 项，检查不完整");
            var a=File.GetAttributes(file);
            if((a&(FileAttributes.ReparsePoint|FileAttributes.Offline))!=0)throw new InvalidDataException("部分成员离线或重解析受限");
            string rel=file.Substring(h.Root.Length+1),leaf=Path.GetFileName(file);
            if(blocked.IsMatch(rel)){h.Issue="存在受限成员，需核对";continue;}
            if((a&FileAttributes.Directory)!=0){Count(h,file,ref visited,depth+1);continue;}
            if(IC.Equals(leaf,"steam_autocloud.vdf")||IC.Equals(leaf,"desktop.ini")||IC.Equals(Path.GetExtension(file),".log"))continue;
            var info=new FileInfo(file);
            if(info.Length==0||Path.GetExtension(file)!=""&&!extensions.IsMatch(Path.GetExtension(file))){
                h.Issue="存在空文件或未支持成员 · "+Path.GetExtension(file);continue;
            }
            h.Files++;h.Bytes+=info.Length;
            if(h.Files>2048||h.Bytes>2147483648L)throw new InvalidDataException("文件组超过 2048 个或 2 GiB");
            if(h.Latest<info.LastWriteTime)h.Latest=info.LastWriteTime;
            if(h.Remote)h.Signs.Add(rel.ToLowerInvariant()+"|"+info.Length);
        }
    }
    void Visit(SaveAudit a,string path,string evidence,bool trusted,bool remote=false,string account=""){
        if(string.IsNullOrEmpty(path))return;
        a.Matched=true;
        var other=a.Hits.FirstOrDefault(x=>IC.Equals(x.Root,path));
        if(other!=null){other.Trusted|=trusted;return;}
        var h=new SaveHit{Root=path,Evidence=evidence,Trusted=trusted,Remote=remote,Account=account,Owner=a.Id};
        var w=watches.FirstOrDefault(x=>IC.Equals(x.Root,path));
        if(w!=null){h.Owner=w.Game;h.Source=w.Id;}
        try{
            Clean(path);
            if(Libraries.Folder(path)=="")throw new InvalidDataException("范围受限");
            if(w!=null&&w.Selection!="[]"){
                foreach(string relative in Preferences.Serializer().Deserialize<string[]>(w.Selection)){
                    var target=Path.GetFullPath(Path.Combine(path,relative));
                    if(!Libraries.Under(target,path))throw new InvalidDataException("所选文件离开授权位置");
                    Clean(target);
                    var info=new FileInfo(target);
                    h.Files++;h.Bytes+=info.Length;
                    if(h.Latest<info.LastWriteTime)h.Latest=info.LastWriteTime;
                }
            }else{
                int n=0;
                Count(h,path,ref n,0);
            }
            if(!trusted&&w==null&&h.Files>0&&h.Issue=="")h.Issue="归属待确认";
            a.Checks.Add(path+"  ·  "+evidence+"  ·  "+h.Files+" 个文件"+(h.Issue!=""?"  ·  "+h.Issue:""));
        }catch(Exception e){
            h.Issue=Reason(e);a.Checks.Add(path+"  ·  "+evidence+"  ·  "+h.Issue);
            if(w==null&&h.Issue=="目录不存在")return;
        }
        if(h.Files>0||w!=null||h.Issue!="")a.Hits.Add(h);
    }
    void Expand(SaveAudit a,string rule,string home,string evidence){
        if(rule=="!missing")return;
        if(rule=="!registry"){a.Checks.Add("含注册表规则 · 未支持");return;}
        string p=rule.Replace("<home>/Saved Games/","<saved>/").Replace("<home>/AppData/LocalLow/","<low>/").Replace("<home>/AppData/Local/","<winLocalAppData>/").Replace("<home>/AppData/Roaming/","<winAppData>/").Replace("<home>/Documents/","<winDocuments>/");
        if(p.StartsWith("<root>/userdata/")){
            var child=Regex.Match(p,@"^<root>/userdata/<storeUserId>/(\d+)/remote/([\w-]+)$");
            if(child.Success&&evidence=="Steam · "+child.Groups[1].Value&&Safe(child.Groups[2].Value))
                foreach(var u in users)Visit(a,Path.Combine(u,child.Groups[1].Value,"remote",child.Groups[2].Value),evidence+" · 商品专用子目录",true,true);
            a.Checks.Add(rule+" · 按账号核对 remote，不扫描整个平台目录");return;
        }
        var parts=p.Split('/');
        string root=home;
        if(parts.Length<2||parts[0]!="<base>"&&!roots.TryGetValue(parts[0],out root)){
            a.Checks.Add(rule+" · 未支持的路径变量");return;
        }
        if(string.IsNullOrEmpty(root)){a.Checks.Add(rule+" · 未取得安装或系统位置");return;}
        var todo=new List<string>{root};
        for(int i=1;i<parts.Length;i++){
            var segment=parts[i];
            if(segment.Contains("<storeUserId>")&&i>1){
                a.Checks.Add(rule+" · 仅展开本地数字或十六进制用户目录");
                var next=new List<string>();
                foreach(string parent in todo){
                    try{
                        Clean(parent);
                        var match="^"+Regex.Escape(segment).Replace("<storeUserId>","[0-9a-fA-F]{1,32}")+"$";
                        foreach(var d in Directory.EnumerateDirectories(parent)){
                            if(Regex.IsMatch(Path.GetFileName(d),match)){Clean(d);next.Add(d);}
                            if(next.Count>128)throw new InvalidDataException("账号目录超过限制");
                        }
                    }catch(Exception ex){a.Checks.Add(parent+" · "+Reason(ex));}
                }
                todo=next;continue;
            }
            if(i==parts.Length-1&&(segment.Contains("*")||Path.HasExtension(segment))){
                if(i==1){a.Checks.Add(rule+" · 共享根文件请手动指定");return;}
                foreach(string dir in todo){
                    if(Libraries.Folder(dir)!="")a.Checks.Add(Path.Combine(dir,segment)+" · 文件规则，请核对专属目录");
                }
                if(parts.Length<=3)return;
                break;
            }
            if(!Safe(segment)){a.Checks.Add(rule+" · 模式未支持");return;}
            todo=todo.Select(d=>Path.Combine(d,segment)).ToList();
        }
        foreach(var d in todo){
            string leaf=Path.GetFileName(d);
            if(Regex.IsMatch(leaf,@"^(games|my games|local|documents|desktop|steam|packages|windows|saved games|users|temp|appdata|program files|data|system32|microsoft|wgs|common|ubisoft|rockstar games)$",RegexOptions.IgnoreCase)){
                a.Checks.Add(d+" · 共享目录或容器，需选择专属位置");continue;
            }
            bool scoped=Regex.IsMatch(leaf,@"^(saves?|savegames?|savedata|savefiles|saved games? data|savegamesbackup|synceddata|SteamSaveDir)$",RegexOptions.IgnoreCase);
            bool precise=Regex.IsMatch(rule,@"/(CD/save/<storeUserId>|LocalStorage_Shared/User_<storeUserId>|Saved Games/Order of the Sinking Star)$");
            if(p=="<winAppData>/StardewValley/Saves"){
                try{
                    Clean(d);
                    foreach(var slot in Directory.EnumerateDirectories(d).Take(512)){
                        string n=Path.GetFileName(slot);
                        if(!Regex.IsMatch(n,@"^.{1,120}_\d{3,22}$")||Libraries.Folder(slot)=="")continue;
                        if(File.Exists(Path.Combine(slot,n)))Visit(a,slot,evidence+" · 农场同名主档",true);
                    }
                }catch(Exception ex){a.Checks.Add(d+" · "+Reason(ex));}
                continue;
            }
            if(IC.Equals(d,home)||IC.Equals(leaf,"StardewValley")||p.Contains("StardewValley/Saves"))continue;
            Visit(a,d,evidence+"  "+rule,precise||scoped&&parts.Length>=3&&Safe(parts.Last()));
        }
    }
    void Install(SaveAudit a,string exe){
        var folder=Path.GetDirectoryName(exe);
        if(Libraries.Clean(exe)==""){a.Checks.Add(exe+" · 安装离线或受限");return;}
        foreach(var name in new[]{@"Saved\SaveGames","SaveGames","Saves"})Visit(a,Path.Combine(folder,name),"本体相邻目录",true);
        if(folder.EndsWith(@"\Binaries\Win64",StringComparison.OrdinalIgnoreCase)){
            string project=Path.GetDirectoryName(Path.GetDirectoryName(folder));
            Visit(a,Path.Combine(project,@"Saved\SaveGames"),"UE 项目",true);
            if(roots["<winLocalAppData>"]!="")Visit(a,Path.Combine(roots["<winLocalAppData>"],Path.GetFileName(project),@"Saved\SaveGames"),"UE 本体项目名",true);
        }
        string info=Path.Combine(folder,Path.GetFileNameWithoutExtension(exe)+"_Data","app.info");
        if(roots["<low>"]==""||Libraries.Clean(info)=="")return;
        try{
            if(new FileInfo(info).Length>1024)return;
            var id=File.ReadAllLines(info);
            if(id.Length!=2||!id.All(Safe))return;
            string parent=Path.Combine(roots["<low>"],id[0],id[1]);
            foreach(var name in new[]{"Save","Saves","SteamSaveDir","SaveData","SaveGames","SyncedData"})
                Visit(a,Path.Combine(parent,name),"Unity app.info · "+id[0]+" / "+id[1],true);
        }catch(Exception e){a.Checks.Add(info+" · "+Reason(e));}
    }

    public async Task Scan(List<Item> library,bool attach,string only=""){
        foreach(var g in library){
            var a=new SaveAudit{Id=g.Id,Title=g.Display,Platform=string.Join(", ",g.Products.DefaultIfEmpty(g.Source)),Build=prefs.Versions.ContainsKey(g.Id)?prefs.Versions[g.Id]:g.Build,Accounts=string.Join(", ",g.Accounts),Installation=g.Installed?"已安装":g.Paths.Count>0?"本体离线":g.History.Count>0?"仅历史":"仅档案",Versions=g.Saves};
            Results.Add(g.Id,a);
            foreach(var w in watches.Where(s=>s.Game==g.Id))
                Visit(a,w.Root,w.Selection=="[]"?"已登记来源":"已指定的文件",true,w.Root.IndexOf(@"\userdata\",StringComparison.OrdinalIgnoreCase)>=0);
            foreach(var path in g.Paths)Install(a,path);
            foreach(string product in g.Products){
                var detection=catalog.Games.FirstOrDefault(d=>d.GameId==g.Id&&IC.Equals(d.Provider+" · "+d.Product,product));
                var home=detection!=null?detection.Root:g.Paths.Count==1?Path.GetDirectoryName(g.Paths[0]):"";
                foreach(string rule in index.Value[product])try{Expand(a,rule,home,product);}catch(Exception e){a.Checks.Add(rule+" · "+Reason(e));}
            }
            foreach(var steam in g.SteamIds.Where(x=>ReadFields.Id(x)&&x!="760"&&x!="753")){
                if(users.Count==0)a.Checks.Add(prefs.History?"未找到可用 Steam 用户目录":"未授权 Steam 历史及 userdata");
                foreach(var user in users)Visit(a,Path.Combine(user,steam,"remote"),"Steam "+steam+" · 本机用户 "+(users.IndexOf(user)+1),true,true,"本机用户 "+(users.IndexOf(user)+1));
            }
            if(g.Products.Contains("Xbox · Microsoft.MinecraftUWP")){
                var paths=new[]{Path.Combine(roots["<winLocalAppData>"],@"Packages\Microsoft.MinecraftUWP_8wekyb3d8bbwe\LocalState\games\com.mojang\minecraftWorlds"),Path.Combine(roots["<winAppData>"],"Minecraft Bedrock","Users")};
                foreach(var dir in paths)if(Path.IsPathRooted(dir)){
                    if(dir.EndsWith("Users")&&Libraries.Folder(dir)!=""){
                        try{foreach(var u in Directory.GetDirectories(dir))if(Libraries.Folder(u)!="")Visit(a,Path.Combine(u,@"games\com.mojang\minecraftWorlds"),"Bedrock 世界 · 请核对格式",false);}catch{a.Checks.Add(dir+" · 受限");}
                    }else Visit(a,dir,"Bedrock 世界 · 请核对格式",false);
                }
            }
            foreach(var store in g.Apps){
                var family=store.Split('!')[0];
                if(!Safe(family)||roots["<winLocalAppData>"]=="")continue;
                string wgs=Path.Combine(roots["<winLocalAppData>"],"Packages",family,@"SystemAppData\wgs");
                a.Checks.Add(wgs+(Libraries.Folder(wgs)!=""?" · WGS 需在详情确认标准文件组":" · 本地容器不可用")+" · 云端未知");
            }
            if(!a.Matched)a.Checks.Add("无可执行的位置规则 · 可指定专属目录或文件");
        }
        // Steam folders sometimes contain identical mixed files under unrelated app IDs.
        // Look for shared relative names AND lengths across different works, never just matching titles.
        var hits=Results.Values.SelectMany(a=>a.Hits).ToList();
        var repeated=new HashSet<string>(hits.Where(h=>h.Remote).SelectMany(h=>h.Signs.Select(k=>new{Key=k,h.Owner})).GroupBy(x=>x.Key).Where(g=>g.Select(x=>x.Owner).Distinct().Skip(1).Any()).Select(g=>g.Key));
        foreach(var a in Results.Values){
            foreach(var h in a.Hits.OrderByDescending(s=>s.Root.Length)){
                var conflict=hits.FirstOrDefault(other=>other.Owner!=a.Id&&(Libraries.Under(h.Root,other.Root)||Libraries.Under(other.Root,h.Root)));
                if(conflict!=null)h.Issue="归属冲突 · "+Results[conflict.Owner].Title;
                if(h.Remote&&h.Issue==""&&h.Signs.Count>0&&h.Signs.Count(repeated.Contains)>=Math.Min(h.Signs.Count,2))
                    h.Issue=h.Source!=""?"已登记来源中有跨商品重复文件，请核实":"归属待确认 · 跨商品重复文件";
                if(h.Remote&&h.Source==""&&a.Hits.Any(x=>x!=h&&Libraries.Under(x.Root,h.Root)&&x.Issue==""))h.Issue="仅保护商品专属子目录，外层归属待确认";
                if(only!=""&&only!=a.Id||h.Source!=""||h.Files==0||!h.Trusted||h.Issue!=""||!attach)continue;
                if(a.Hits.Any(x=>x!=h&&(Libraries.Under(h.Root,x.Root)||Libraries.Under(x.Root,h.Root))&&x.Source!="")){h.Issue="已有重叠来源，请核对范围";continue;}
                if(Ludusavi.ReservedByEngine(h.Root)){h.Issue="Ludusavi 已管理";continue;}
                if(!library.Any(g=>g.Id==a.Id&&g.Enabled)){h.Issue="作品已停用";continue;}
                try{
                    var key=await Agent.Track("save-group",h.Root,a.Id).ConfigureAwait(false);
                    h.Source=key;prefs.Managed.Add(key);prefs.GroupSources.Add(key);
                }catch{h.Issue="未登记 · 归属、成员或权限受限";}
            }
            foreach(var h in a.Hits)h.Signs.Clear();
        }
        catalog.Saves=Results;
    }
}
