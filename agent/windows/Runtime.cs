using System;
using System.Collections.Generic;
using System.Linq;
using System.IO;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

public sealed class Watch {
    public string Id,Kind,Game,Root,Selection,Status;
    public bool Enabled;
    public string Label{get{return Kind=="screenshot"?"截图":Kind=="recording"?"录像":Kind=="steam"?"Steam 截图":Kind=="save"?"存档":"配置";}}
}
public sealed class SavedObject {
    public string Id,Game,Hash,Ext,Kind,Session="",Installation="",Source="",Evidence="";
    public DateTime When,Archived;
    public int Count;
    public long Bytes;
}
public static partial class Agent {
    static string Digest(Stream input){using(var h=SHA256.Create())return BitConverter.ToString(h.ComputeHash(input)).Replace("-","");}
    static string Signature(string resource){using(var stream=typeof(Agent).Assembly.GetManifestResourceStream(resource))return Digest(stream);}
    public static readonly string Runtime=Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"),"PlayLogRuntime");
    public static readonly string EngineSha=Signature("agent");
    public static readonly string Bin=Path.Combine(Runtime,EngineSha.Substring(0,16)+"-"+Signature("usage").Substring(0,8)+"-"+Signature("licenses").Substring(0,8)+"-"+Signature("manifest-license").Substring(0,8));
    public static readonly string Exe=Path.Combine(Bin,"playlog-agent.exe");
    static void Extract(string name,string file) {
        string hash=name=="agent"?EngineSha:Signature(name);
        string path=Path.Combine(Bin,file);
        if(!File.Exists(path)){
            string staging=path+"."+Guid.NewGuid().ToString("N")+".tmp";
            using(var src=typeof(Agent).Assembly.GetManifestResourceStream(name))
            using(var output=new FileStream(staging,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
                src.CopyTo(output);output.Flush(true);
            }
            try{File.Move(staging,path);}finally{if(File.Exists(staging))File.Delete(staging);}
        }
        if((File.GetAttributes(path)&FileAttributes.ReparsePoint)!=0)throw new Exception("运行文件异常，已停止打开。");
        using(var input=File.OpenRead(path))if(Digest(input)!=hash)throw new Exception("运行文件校验失败。请先退出旧版，将运行缓存目录改名后重新打开。\n"+Bin);
    }
    public static void Verify(){
        foreach(var dir in new[]{Runtime,Bin})if((Directory.CreateDirectory(dir).Attributes&FileAttributes.ReparsePoint)!=0)throw new Exception("运行缓存目录不能重定向。");
        Extract("lud-license","Ludusavi-LICENSE.txt");Extract("agent","playlog-agent.exe");Extract("manifest-license","Manifest-LICENSE.txt");Extract("licenses","THIRD-PARTY.txt");Extract("usage","USAGE.txt");
    }
    public static string UnpackLudusavi(bool manifest){
        Verify();
        string wanted=manifest?"105E1305A2DF2D1536D84AD7016D64187941C2F293DE6AA2B3974988D519FCED":"5192FD1EF31B5718CDB787D3F41ABDCCA8682BA4CBAD31812D44CA6630EC2C0C";
        string file=Path.Combine(Bin,manifest?"ed36f195.yaml":"ludusavi-031.exe");
        if(!File.Exists(file)){
            string tmp=file+"."+Guid.NewGuid().ToString("N");
            try{
                using(var source=typeof(Agent).Assembly.GetManifestResourceStream(manifest?"lud-data":"lud-zip"))
                using(var target=new FileStream(tmp,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
                    if(manifest)using(var gz=new System.IO.Compression.GZipStream(source,System.IO.Compression.CompressionMode.Decompress))gz.CopyTo(target);
                    else using(var zip=new System.IO.Compression.ZipArchive(source))using(var stream=zip.GetEntry("ludusavi.exe").Open())stream.CopyTo(target);
                }
                using(var check=File.OpenRead(tmp))if(Digest(check)!=wanted)throw new InvalidDataException("引擎包校验失败。");
                File.Move(tmp,file);
            }finally{if(File.Exists(tmp))File.Delete(tmp);}
        }
        if((File.GetAttributes(file)&FileAttributes.ReparsePoint)!=0)throw new InvalidDataException("引擎缓存被重定向。");
        using(var check=File.OpenRead(file))if(Digest(check)!=wanted)throw new InvalidDataException("引擎或清单损坏，请退出并移走运行缓存。");
        return file;
    }
    static void ReadOnly(string path,Action<IntPtr> action){
        IntPtr db=IntPtr.Zero;
        try{
            Check(sqlite3_open_v2(Utf(path),out db,1,IntPtr.Zero));Check(sqlite3_busy_timeout(db,800));
            Query(db,"PRAGMA trusted_schema=OFF",delegate{});action(db);
        }finally{if(db!=IntPtr.Zero)sqlite3_close(db);}
    }
    public static List<Detection> Amazon(string path){
        var items=new List<Detection>();
        ReadOnly(path,db=>{
            var cols=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            Query(db,"PRAGMA table_info(DbSet)",q=>cols.Add(Text(q,1)));
            if(!cols.Contains("Installed")||!cols.Contains("InstallDirectory")||!cols.Contains("Id")||!cols.Contains("ProductTitle"))throw new InvalidDataException("Amazon 数据库格式不支持");
            string ver=new[]{"InstalledVersion","ProductVersion","Version","BuildId"}.FirstOrDefault(cols.Contains)??"NULL";
            string exe=new[]{"LaunchExecutable","ExecutablePath","Executable"}.FirstOrDefault(cols.Contains)??"NULL";
            Query(db,"SELECT Id,ProductTitle,InstallDirectory,"+ver+","+exe+" FROM DbSet WHERE Installed=1 LIMIT 5000",q=>{
                items.Add(new Detection{Provider="Amazon",Product=Text(q,0),Title=Text(q,1),Root=Text(q,2),Build=Text(q,3),Choices=new List<string>{Text(q,4)}});
            });
        });
        return items;
    }
    static string Normal(string path){return path.StartsWith(@"\\?\")?path.Substring(4):path;}
    public static void Inspect(Catalog cat){
        var rules=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
        var products=new Dictionary<string,string>();
        var retired=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        ReadOnly(Path.Combine(Root,"agent.db"),db=>{
            Query(db,"SELECT r.executable_key,i.game_id FROM rules r JOIN installations i ON r.installation_id=i.id",q=>rules[Normal(Text(q,0))]=Text(q,1));
            Query(db,"SELECT value FROM meta WHERE key GLOB 'desktop.edit.*'",q=>retired.Add((string)Preferences.Serializer().Deserialize<Dictionary<string,object>>(Text(q,0))["old"]));
            Query(db,"SELECT provider,product_id,game_id FROM identities WHERE scope=''",q=>products[Text(q,0)+"|"+Text(q,1)]=Text(q,2));
        });
        foreach(var g in cat.Games){
            string id;
            var found=g.Choices.Where(rules.ContainsKey).ToList();
            if(g.Choices.Any(retired.Contains)){g.Reliable=false;g.Reason="程序曾被纠正，请核对后再登记。";}
            if(found.Count==1){
                var selected=found[0];
                g.GameId=rules[selected];g.Bound=true;
                if(selected!=g.Target){g.Choices.Remove(selected);g.Choices.Insert(0,selected);g.Metadata();}
            }
            else if(found.Count>1){g.Reliable=false;g.Reason="多个已登记的程序，请检查对应的档案。";}
            else if(g.Product!=""&&products.TryGetValue(g.Provider+"|"+g.Product,out id)){g.GameId=id;}
        }
    }
    public static async Task Bind(Detection g,string path,string existing=""){
        if(!g.Choices.Contains(path)||Libraries.Clean(path)==""||!Libraries.Under(path,g.Root))throw new Exception("文件已经移动或超出安装目录，请重新扫描。");
        string reply;
        if(g.Product==""||g.Provider=="Local"){
            if(existing=="")reply=await Cli("register","--title",g.Title,"--platform",g.Provider,"--exe",path).ConfigureAwait(false);
            else reply=await Cli("desktop-bind","--platform","Local","--product","local","--root",g.Root,"--title",g.Title,"--exe",path,"--game-id",existing).ConfigureAwait(false);
        }else{
            var args=new List<string>{"desktop-bind","--platform",g.Provider,"--product",g.Product,"--title",g.Title,"--root",g.Root,"--exe",path};
            if(existing!="")args.AddRange(new[]{"--game-id",existing});
            if(g.Account!="")args.AddRange(new[]{"--account",g.Account});
            reply=await Cli(args.ToArray()).ConfigureAwait(false);
        }
        g.GameId=Preferences.Serializer().Deserialize<Dictionary<string,string>>(reply)["game_id"];
        g.Bound=true;g.Choices.Remove(path);g.Choices.Insert(0,path);g.Metadata();
    }
    public static List<Watch> WatchList(){
        var rows=new List<Watch>();
        ReadOnly(Path.Combine(Root,"agent.db"),db=>{
            Query(db,"SELECT id,kind,game_id,root,enabled,selection_json,(SELECT value FROM meta WHERE key='desktop.scan.'||capture_sources.id) FROM capture_sources ORDER BY kind,root",q=>rows.Add(new Watch{Id=Text(q,0),Kind=Text(q,1),Game=Text(q,2),Root=Normal(Text(q,3)),Enabled=sqlite3_column_int64(q,4)!=0,Selection=Text(q,5),Status=Text(q,6)}));
        });return rows;
    }
    public static async Task<string> Track(string kind,string root,string game,string account="",string file=""){
        if(Libraries.Folder(root)=="")throw new IOException("目录不可用或范围过大。");
        var args=new List<string>{"desktop-watch","--root",root,"--kind",kind};
        if(game!="")args.AddRange(new[]{"--game-id",game});
        if(account!="")args.AddRange(new[]{"--account",account});
        if(file!="")args.AddRange(new[]{"--file",file});
        var answer=await Cli(args.ToArray()).ConfigureAwait(false);
        return (string)Preferences.Serializer().Deserialize<Dictionary<string,object>>(answer)["id"];
    }
    static void Extras(IntPtr db,Dictionary<string,Item> games,Snapshot snap){
        Action<string,Action<Item>> apply=(id,change)=>{Item g;if(games.TryGetValue(id,out g))change(g);};
        Query(db,"SELECT r.executable_key,i.game_id,i.id FROM rules r JOIN installations i ON i.id=r.installation_id",q=>apply(Text(q,1),g=>{var exe=Normal(Text(q,0));g.Paths.Add(exe);g.Installed|=File.Exists(exe);g.ObservedBy[exe]=Text(q,2);}));
        Query(db,"SELECT game_id,provider,product_id,scope FROM identities",q=>apply(Text(q,0),g=>{
            if(Text(q,1)=="MicrosoftStore")g.Apps.Add(Text(q,2));
            g.Products.Add(Text(q,1)+" · "+Text(q,2));
            if(Text(q,1)=="Steam"&&Text(q,3)==""){g.SteamId=Text(q,2);g.SteamIds.Add(g.SteamId);}
        }));
        Query(db,"SELECT i.game_id,s.build_id,s.title,i.product_id FROM steam_installations s JOIN identities i ON i.product_id=CAST(s.app_id AS TEXT) AND i.provider='Steam' AND i.scope='' ORDER BY observed_at_unix",q=>apply(Text(q,0),g=>{if(Text(q,1)!="")g.Build="Build "+Text(q,1);g.Original=Text(q,2);g.SteamId=Text(q,3);}));
        Query(db,"SELECT i.game_id,d.details_json FROM steam_details d JOIN identities i ON i.product_id=CAST(d.app_id AS TEXT) AND i.provider='Steam' AND i.scope=''",q=>apply(Text(q,0),g=>g.Store=Text(q,1)));
        Query(db,"SELECT i.game_id,s.cumulative_minutes,s.profile_id,p.label,s.app_id,s.minutes_observed_at_unix FROM steam_history s LEFT JOIN profiles p ON p.id=s.profile_id JOIN identities i ON i.product_id=CAST(s.app_id AS TEXT) AND i.provider='Steam' AND i.scope='' WHERE s.cumulative_minutes IS NOT NULL ORDER BY s.profile_id",q=>apply(Text(q,0),g=>{g.HistoryKeys.Add(Text(q,2)+"/"+Text(q,4));g.History.Add(Number(q,1));var label=Text(q,3);g.Accounts.Add((label==""||label=="Steam local profile"?"Steam 本地档案":label)+" · "+Text(q,2).Substring(0,8)+" · "+Text(q,4)+" · "+ReadFields.Date(Number(q,5)));}));
        // A work may represent multiple editions. A single AppID must never stand in for all of them.
        Query(db,"SELECT game_id FROM identities WHERE provider='Steam' AND scope='' GROUP BY game_id HAVING count(DISTINCT product_id)>1",q=>apply(Text(q,0),g=>g.SteamId=""));
        Query(db,"SELECT m.game_id,m.kind,count(*) FROM media m LEFT JOIN capture_entries e ON e.asset_id=m.id GROUP BY m.game_id,m.kind",q=>apply(Text(q,0),g=>{if(Text(q,1)=="screenshot")g.Shots=(int)sqlite3_column_int64(q,2);if(Text(q,1)=="recording")g.Videos=(int)sqlite3_column_int64(q,2);}));
        Query(db,"SELECT game_id,count(*),MAX(created_at) FROM capture_versions GROUP BY game_id",q=>apply(Text(q,0),g=>{g.Saves=(int)Number(q,1);g.LastSave=LocalTime(Number(q,2));}));
        Query(db,"SELECT game_id,count(*) FROM capture_sources WHERE enabled=1 AND kind='save' GROUP BY game_id",q=>apply(Text(q,0),g=>g.Protected=(int)Number(q,1)));
        Query(db,"SELECT id,game_id,root,enabled,selection_json,(SELECT value FROM meta WHERE key='desktop.scan.'||capture_sources.id) FROM capture_sources WHERE kind='save'",q=>apply(Text(q,1),g=>g.Watches.Add(new Watch{Kind="save",Id=Text(q,0),Game=g.Id,Root=Normal(Text(q,2)),Enabled=Number(q,3)!=0,Selection=Text(q,4),Status=Text(q,5)})));
        Query(db,"SELECT game_id,sum(bytes) FROM objects GROUP BY game_id",q=>apply(Text(q,0),g=>g.Space=Number(q,1)));
    }
    public static List<SavedObject> Related(string game,string session,DeskBook book){
        return Archive(game,"",0,10000,session,book);
    }
    static string IdSet(IEnumerable<string> ids){
        return "('"+string.Join("','",ids.Select(x=>Guid.Parse(x).ToString()))+"')";
    }
    public sealed class Album {
        public string Game;public int Photos,Videos;
        public DateTime? Recent;public DateTime Added;
    }
    public static List<Album> Albums(string kind,DeskBook book,DateTime? from,DateTime? until,bool star,IEnumerable<string> ids){
        var result=new List<Album>();
        string sql="SELECT game_id,SUM(kind='screenshot'),SUM(kind='recording'),MAX(CASE WHEN kind='screenshot' THEN evidence_at END),MAX(added) FROM ("+
            ArchiveSQL("",kind,"",book,from,until??DateTime.MaxValue,star,ids)+") WHERE kind IN ('screenshot','recording') GROUP BY game_id";
        Index(db=>Query(db,sql,q=>result.Add(new Album{Game=Text(q,0),Photos=(int)Number(q,1),Videos=(int)Number(q,2),Recent=Number(q,1)==0?(DateTime?)null:LocalTime(Number(q,3)),Added=LocalTime(Number(q,4))})));
        return result;
    }
    static string ArchiveSQL(string game,string kind,string session,DeskBook personal,DateTime? day,DateTime? until,bool starred,IEnumerable<string> allowed){
        string id=game==""?"":Guid.Parse(game).ToString();
        var book=personal??new DeskBook();
        string condition=" WHERE 1=1";
        if(kind=="save")condition+=" AND kind='save'";
        if(kind=="media"||kind=="pending")condition+=" AND kind IN ('screenshot','recording')";
        if(kind=="screenshot"||kind=="recording")condition+=" AND kind='"+kind+"'";
        if(allowed!=null)condition+=" AND game_id IN "+IdSet(allowed);
        if(kind=="star"||starred)condition+=" AND id IN "+IdSet(book.Entries.Where(x=>x.Value.Star).Select(x=>x.Key));
        if(kind=="pending")condition+=" AND kind!='save' AND COALESCE(session_id,'')='' AND id NOT IN "+IdSet(book.Entries.Where(x=>x.Value.RoundId!="").Select(x=>x.Key));
        else if(session!=""){
            string sid=Guid.Parse(session).ToString();
            condition+=" AND (session_id='"+sid+"' OR (COALESCE(session_id,'')='' AND id IN "+IdSet(book.Entries.Where(x=>x.Value.RoundId==sid).Select(x=>x.Key))+"))";
        }
        if(day.HasValue)condition+=" AND evidence_at>="+(long)(day.Value.Date.ToUniversalTime()-Epoch).TotalSeconds;
        if(day.HasValue&&!until.HasValue)until=day.Value.Date.AddDays(1);
        if(until.HasValue&&until!=DateTime.MaxValue)condition+=" AND evidence_at<"+(long)(until.Value.Date.ToUniversalTime()-Epoch).TotalSeconds;
        string one=id==""?"":" WHERE game_id='"+id+"'";
        // Keep legacy asset notes on the first event. Further captures share bytes, not identity.
        string media="SELECT CASE WHEN e.seq>1 THEN e.id ELSE m.id END AS id,m.kind,m.sha256,m.file_ext,COALESCE(e.captured_at,m.created_at) AS evidence_at,o.bytes,1,m.session_id,m.installation_id,NULL,COALESCE(e.observed_at,m.created_at) AS added,e.time_source,m.game_id AS game_id FROM media m JOIN objects o ON m.game_id=o.game_id AND m.sha256=o.sha256 LEFT JOIN (SELECT id,asset_id,captured_at,time_source,observed_at,ROW_NUMBER() OVER (PARTITION BY asset_id ORDER BY rowid) seq FROM capture_entries"+one+") e ON e.asset_id=m.id "+one.Replace(" WHERE game_id"," WHERE m.game_id");
        return "SELECT * FROM ("+media+" UNION ALL SELECT id,'save','','',created_at,total_bytes,file_count,'',installation_id,source_id,created_at,NULL,game_id FROM capture_versions"+one+")"+condition;
    }
    public static List<SavedObject> Archive(string game,string kind="",int offset=0,int count=300,string session="",DeskBook personal=null,DateTime? day=null,DateTime? until=null,bool starred=false,IEnumerable<string> allowed=null){
        var rows=new List<SavedObject>();
        string sql=ArchiveSQL(game,kind,session,personal,day,until,starred,allowed)+" ORDER BY evidence_at DESC,id LIMIT "+Math.Max(1,count)+" OFFSET "+Math.Max(0,offset);
        Index(db=>Query(db,sql,q=>rows.Add(new SavedObject{Id=Text(q,0),Kind=Text(q,1),Game=Text(q,12),Hash=Text(q,2),Ext=Text(q,3),When=LocalTime(Number(q,4)),Bytes=Number(q,5),Count=(int)Number(q,6),Session=Text(q,7),Installation=Text(q,8),Source=Text(q,9),Archived=LocalTime(Number(q,10)),Evidence=Text(q,11)})));
        return rows;
    }
    public static string ObjectFile(SavedObject entry){
        if(!Regex.IsMatch(entry.Hash,"^[0-9a-f]{64}$"))throw new InvalidDataException("文件摘要异常。");
        var path=Path.Combine(Root,"games",Guid.Parse(entry.Game).ToString(),"objects",entry.Hash);
        for(var p=path;p!=Root;p=Path.GetDirectoryName(p))if((File.GetAttributes(p)&FileAttributes.ReparsePoint)!=0)throw new IOException("对象路径重定向。");
        return path;
    }
    public static void CheckOriginal(SavedObject entry){
        using(var f=File.OpenRead(ObjectFile(entry)))if(f.Length!=entry.Bytes||Digest(f)!=entry.Hash.ToUpperInvariant())throw new InvalidDataException("原件校验失败，请保留档案并从备份中检查。");
    }
    public static void CopyAsset(SavedObject entry,string destination){
        if(!Regex.IsMatch(entry.Hash,"^[0-9a-f]{64}$")||!Regex.IsMatch(entry.Ext,"^(jpg|jpeg|webp|png|bmp|mp4|mkv|webm|mov)$")||!destination.EndsWith("."+entry.Ext,StringComparison.OrdinalIgnoreCase))throw new InvalidDataException("文件类型不支持。");
        var path=ObjectFile(entry);
        using(var src=File.OpenRead(path)){
            if(!string.Equals(entry.Hash,Digest(src),StringComparison.OrdinalIgnoreCase))throw new InvalidDataException("对象校验失败，请保留现有档案。");
            src.Position=0;using(var dest=new FileStream(destination,FileMode.CreateNew,FileAccess.Write,FileShare.None))src.CopyTo(dest);
        }
    }
}
