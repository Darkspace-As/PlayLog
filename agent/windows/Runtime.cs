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
    public string Id,Kind,Game,Root,Selection;
    public bool Enabled;
    public string Label{get{return Kind=="screenshot"?"截图":Kind=="recording"?"录像":Kind=="steam"?"Steam 截图":Kind=="save"?"存档":"配置";}}
}
public sealed class SavedObject {
    public string Id,Game,Hash,Ext,Kind;
    public DateTime When;
    public int Count;
    public long Bytes;
}
public static partial class Agent {
    static string Digest(Stream input){using(var h=SHA256.Create())return BitConverter.ToString(h.ComputeHash(input)).Replace("-","");}
    static string Signature(string resource){using(var stream=typeof(Agent).Assembly.GetManifestResourceStream(resource))return Digest(stream);}
    public static readonly string Runtime=Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"),"PlayLogRuntime");
    public static readonly string EngineSha=Signature("agent");
    public static readonly string Bin=Path.Combine(Runtime,EngineSha.Substring(0,16)+"-"+Signature("usage").Substring(0,8)+"-"+Signature("licenses").Substring(0,8));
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
        Extract("agent","playlog-agent.exe");Extract("licenses","THIRD-PARTY.txt");Extract("usage","USAGE.txt");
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
        ReadOnly(Path.Combine(Root,"agent.db"),db=>{
            Query(db,"SELECT r.executable_key,i.game_id FROM rules r JOIN installations i ON r.installation_id=i.id",q=>rules[Normal(Text(q,0))]=Text(q,1));
            Query(db,"SELECT provider,product_id,game_id FROM identities WHERE scope=''",q=>products[Text(q,0)+"|"+Text(q,1)]=Text(q,2));
        });
        foreach(var g in cat.Games){
            string id;
            var found=g.Choices.Where(rules.ContainsKey).ToList();
            if(found.Count==1){
                var selected=found[0];
                g.GameId=rules[selected];g.Bound=true;
                if(selected!=g.Target){g.Choices.Remove(selected);g.Choices.Insert(0,selected);g.Metadata();}
            }
            else if(found.Count>1){g.Reliable=false;g.Reason="多个已登记的程序，请检查对应的档案。";}
            else if(g.Product!=""&&products.TryGetValue(g.Provider+"|"+g.Product,out id)){g.GameId=id;}
        }
    }
    public static async Task Bind(Detection g,string path){
        if(!g.Choices.Contains(path)||Libraries.Clean(path)==""||!Libraries.Under(path,g.Root))throw new Exception("文件已经移动或超出安装目录，请重新扫描。");
        string reply;
        if(g.Product==""||g.Provider=="Local"){
            reply=await Cli("register","--title",g.Title,"--platform",g.Provider,"--exe",path).ConfigureAwait(false);
        }else{
            var args=new List<string>{"desktop-bind","--platform",g.Provider,"--product",g.Product,"--title",g.Title,"--root",g.Root,"--exe",path};
            if(g.Account!="")args.AddRange(new[]{"--account",g.Account});
            reply=await Cli(args.ToArray()).ConfigureAwait(false);
        }
        g.GameId=Preferences.Serializer().Deserialize<Dictionary<string,string>>(reply)["game_id"];
        g.Bound=true;g.Choices.Remove(path);g.Choices.Insert(0,path);g.Metadata();
    }
    public static List<Watch> WatchList(){
        var rows=new List<Watch>();
        ReadOnly(Path.Combine(Root,"agent.db"),db=>{
            Query(db,"SELECT id,kind,game_id,root,enabled,selection_json FROM capture_sources ORDER BY kind,root",q=>rows.Add(new Watch{Id=Text(q,0),Kind=Text(q,1),Game=Text(q,2),Root=Normal(Text(q,3)),Enabled=sqlite3_column_int64(q,4)!=0,Selection=Text(q,5)}));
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
        Query(db,"SELECT DISTINCT r.executable_key,i.game_id FROM rules r JOIN installations i ON i.id=r.installation_id",q=>apply(Text(q,1),g=>g.Paths.Add(Normal(Text(q,0)))));
        Query(db,"SELECT game_id,provider,product_id FROM identities",q=>apply(Text(q,0),g=>g.Products.Add(Text(q,1)+" · "+Text(q,2))));
        Query(db,"SELECT i.game_id,s.build_id FROM steam_installations s JOIN identities i ON i.product_id=CAST(s.app_id AS TEXT) AND i.provider='Steam' AND i.scope='' WHERE s.build_id IS NOT NULL ORDER BY observed_at_unix",q=>apply(Text(q,0),g=>g.Build="Build "+Text(q,1)));
        Query(db,"SELECT i.game_id,s.cumulative_minutes FROM steam_history s JOIN identities i ON i.product_id=CAST(s.app_id AS TEXT) AND i.provider='Steam' AND i.scope='' WHERE s.cumulative_minutes IS NOT NULL ORDER BY s.profile_id",q=>apply(Text(q,0),g=>g.History.Add(sqlite3_column_int64(q,1))));
        Query(db,"SELECT game_id,kind,count(*) FROM media GROUP BY game_id,kind",q=>apply(Text(q,0),g=>{if(Text(q,1)=="screenshot")g.Shots=(int)sqlite3_column_int64(q,2);if(Text(q,1)=="recording")g.Videos=(int)sqlite3_column_int64(q,2);}));
        Query(db,"SELECT game_id,count(*) FROM capture_versions GROUP BY game_id",q=>apply(Text(q,0),g=>g.Saves=(int)sqlite3_column_int64(q,1)));
    }
    public static List<SavedObject> Archive(string game){
        string id=Guid.Parse(game).ToString();var rows=new List<SavedObject>();
        ReadOnly(Path.Combine(Root,"agent.db"),db=>{
            Query(db,"SELECT m.id,m.kind,m.sha256,m.file_ext,m.created_at,o.bytes,1 FROM media m JOIN objects o ON m.game_id=o.game_id AND m.sha256=o.sha256 WHERE m.game_id='"+id+"' UNION ALL SELECT id,'save','','',created_at,total_bytes,file_count FROM capture_versions WHERE game_id='"+id+"' ORDER BY 5 DESC LIMIT 300",q=>rows.Add(new SavedObject{Id=Text(q,0),Kind=Text(q,1),Game=id,Hash=Text(q,2),Ext=Text(q,3),When=new DateTime(1970,1,1,0,0,0,DateTimeKind.Utc).AddSeconds(sqlite3_column_int64(q,4)).ToLocalTime(),Bytes=sqlite3_column_int64(q,5),Count=(int)sqlite3_column_int64(q,6)}));
        });return rows;
    }
    public static void CopyAsset(SavedObject entry,string destination){
        if(!Regex.IsMatch(entry.Hash,"^[0-9a-f]{64}$")||!Regex.IsMatch(entry.Ext,"^(jpg|jpeg|webp|png|bmp|mp4|mkv|webm|mov)$")||!destination.EndsWith("."+entry.Ext,StringComparison.OrdinalIgnoreCase))throw new InvalidDataException("文件类型不支持。");
        var path=Path.Combine(Root,"games",Guid.Parse(entry.Game).ToString(),"objects",entry.Hash);
        using(var src=File.OpenRead(path)){
            if(!string.Equals(entry.Hash,Digest(src),StringComparison.OrdinalIgnoreCase))throw new InvalidDataException("对象校验失败，请保留现有档案。");
            src.Position=0;using(var dest=new FileStream(destination,FileMode.CreateNew,FileAccess.Write,FileShare.None))src.CopyTo(dest);
        }
    }
}
