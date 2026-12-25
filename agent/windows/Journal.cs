using System;
using System.Collections.Generic;
using System.Linq;
using System.IO;
using System.Text;
using System.Threading.Tasks;

public sealed class WorkCard {
    public string Original="",Aliases="",Cover="",Summary="",Studio="",Genres="",Released="";
    public string TimeSource="";
    public long? ManualMinutes;
    public bool Star;
    public bool? ManualName;
}
public sealed class EntryNote {
    public string Text="",RoundId="";
    public bool Star,Excluded;
}
// Local personal edits are separate from the recorder and its immutable session IDs.
public sealed class DeskBook {
    public int Format=1;
    public Dictionary<string,WorkCard> Cards=new Dictionary<string,WorkCard>();
    public Dictionary<string,EntryNote> Entries=new Dictionary<string,EntryNote>();
    public static string FileName {get{return Path.Combine(Agent.Root,"desktop-journal.json");}}
    public static string Artwork {get{return Path.Combine(Agent.Root,"desktop-covers");}}
    public WorkCard Card(string id){WorkCard c;return !string.IsNullOrEmpty(id)&&Cards.TryGetValue(id,out c)?c:new WorkCard();}
    public EntryNote Note(string id){EntryNote n;return !string.IsNullOrEmpty(id)&&Entries.TryGetValue(id,out n)?n:new EntryNote();}
    public bool Match(Item g,string word){
        var c=Card(g.Id);
        return string.IsNullOrWhiteSpace(word)||new[]{g.Title,g.Translated,g.WebName,c.Aliases,c.Original,g.Original,g.Source}.Concat(g.Products).Any(x=>(x??"").IndexOf(word.Trim(),StringComparison.OrdinalIgnoreCase)>=0);
    }
    public static DeskBook Load(){
        if(!File.Exists(FileName))return new DeskBook();
        var b=Preferences.Serializer().Deserialize<DeskBook>(File.ReadAllText(FileName,Encoding.UTF8));
        if(b==null||b.Format!=1||b.Cards==null||b.Entries==null||b.Cards.Values.Any(x=>x==null)||b.Entries.Values.Any(x=>x==null))
            throw new InvalidDataException("个人档案格式异常，原文件已保留。请先检查备份。");
        return b;
    }
    public void Save(){
        var path=FileName;var tmp=path+"."+Guid.NewGuid().ToString("N")+".tmp";
        try{
            var bytes=new UTF8Encoding(false).GetBytes(Preferences.Serializer().Serialize(this));
            using(var file=new FileStream(tmp,FileMode.CreateNew,FileAccess.Write,FileShare.None)){file.Write(bytes,0,bytes.Length);file.Flush(true);}
            if(File.Exists(path))File.Replace(tmp,path,path+".previous");else File.Move(tmp,path);
        }finally{if(File.Exists(tmp))File.Delete(tmp);}
    }
}
public sealed class RestoreRow {
    public string Name,Hash,Change;
    public long Bytes;
}
public sealed class TransferState {
    public string Id,Kind,Destination,State,Scope,LastPackage;
    public bool On;
    public long Seconds,Cursor,Success,Failures,Pending,Latest;
}
public static partial class Agent {
    static long Number(IntPtr s,int i){return sqlite3_column_int64(s,i);}
    public static readonly DateTime Epoch=new DateTime(1970,1,1,0,0,0,DateTimeKind.Utc);
    public static DateTime LocalTime(long seconds){return Epoch.AddSeconds(seconds).ToLocalTime();}
    static void Index(Action<IntPtr> task){ReadOnly(Path.Combine(Root,"agent.db"),db=>{
        Query(db,"BEGIN",delegate{});task(db);Query(db,"COMMIT",delegate{});
    });}
    const string RoundColumns="SELECT game_id,start_ms,run_ms,end_reason IS NULL,id,end_ms,foreground_ms,foreground_known_ms,end_reason,installation_id,device_id,(SELECT value FROM meta WHERE key='desktop.build.'||sessions.id) FROM sessions ";
    static Round DecodeRound(IntPtr s,Item game){
        return new Round{Game=game,Start=Epoch.AddMilliseconds(Number(s,1)).ToLocalTime(),Ms=Number(s,2),Open=Number(s,3)!=0,
            Id=Text(s,4),End=Epoch.AddMilliseconds(Number(s,5)).ToLocalTime(),Front=Number(s,6),Known=Number(s,7),Reason=Text(s,8),Install=Text(s,9),Device=Text(s,10),CachedBuild=Text(s,11)};
    }
    public static List<Round> HistoryPage(IEnumerable<Item> selection,DateTime? from,DateTime? until,string device,int skip,int take,string byId=""){
        var items=selection.ToDictionary(g=>Guid.Parse(g.Id).ToString());var result=new List<Round>();
        if(items.Count==0)return result;
        var sql=RoundColumns+"WHERE end_reason IS NOT NULL AND game_id IN ('"+string.Join("','",items.Keys)+"')";
        if(from.HasValue)sql+=" AND start_ms>="+(from.Value.ToUniversalTime().Ticks-Epoch.Ticks)/10000;
        if(until.HasValue)sql+=" AND start_ms<"+(until.Value.ToUniversalTime().Ticks-Epoch.Ticks)/10000;
        if(!string.IsNullOrEmpty(device))sql+=" AND device_id='"+Guid.Parse(device)+"'";
        if(!string.IsNullOrEmpty(byId))sql+=" AND id='"+Guid.Parse(byId)+"'";
        sql+=" ORDER BY start_ms DESC,id LIMIT "+Math.Min(101,Math.Max(1,take))+" OFFSET "+Math.Max(0,skip);
        Index(db=>Query(db,sql,s=>result.Add(DecodeRound(s,items[Text(s,0)]))));
        return result;
    }
    public static List<string> Devices(){
        var ids=new List<string>();Index(db=>Query(db,"SELECT id FROM devices",s=>ids.Add(Text(s,0))));return ids;
    }
    public static List<string> Corrections(string game){
        var list=new List<string>();
        Index(db=>Query(db,"SELECT value FROM meta WHERE key GLOB 'desktop.edit.*' ORDER BY rowid DESC",s=>{
            var row=Preferences.Serializer().Deserialize<Dictionary<string,object>>(Text(s,0));
            if((string)row["game"]==game||(string)row["target"]==game)list.Add(LocalTime(Convert.ToInt64(row["date"])).ToString("yyyy-MM-dd")+"    "+row["old"]+"  →  "+row["new"]+"\n"+row["game"]+"  →  "+row["target"]);
        }));
        return list;
    }
    public static async Task<AccountBinding> Link(Item target,string exe,string previous="",string oldOwner=""){
        string path=Libraries.Clean(exe);
        if(!File.Exists(path)||!path.EndsWith(".exe",StringComparison.OrdinalIgnoreCase))throw new IOException("游戏程序不存在或不可访问。");
        var args=new List<string>{"desktop-bind","--platform","Local","--product","local","--title",target.Title,"--root",Path.GetDirectoryName(path),"--exe",path,"--game-id",target.Id};
        if(previous!=""){args.AddRange(new[]{"--replace",previous,"--old-owner",oldOwner});}
        return Preferences.Serializer().Deserialize<AccountBinding>(await Cli(args.ToArray()).ConfigureAwait(false));
    }
    public sealed class AccountBinding{public string game_id,installation_id;}
    public static List<RestoreRow> FilesFor(string version){
        var list=new List<RestoreRow>();
        string id=Guid.Parse(version).ToString();
        Index(db=>Query(db,"SELECT f.relative_name,a.sha256,o.bytes FROM capture_version_files f JOIN save_snapshots a ON a.id=f.asset_id JOIN objects o ON a.game_id=o.game_id AND o.sha256=a.sha256 WHERE f.version_id='"+id+"' ORDER BY f.relative_name",s=>list.Add(new RestoreRow{Name=Text(s,0),Hash=Text(s,1),Bytes=Number(s,2)})));
        return list;
    }
    public static async Task<List<RestoreRow>> Preview(SavedObject entry){
        var report=Preferences.Serializer().Deserialize<Dictionary<string,object>>(await Cli("restore-preview","--version",entry.Id).ConfigureAwait(false));
        if(!(bool)report["verified"]||(string)report["game_id"]!=entry.Game||Convert.ToInt64(report["file_count"])!=entry.Count||Convert.ToInt64(report["total_bytes"])!=entry.Bytes)throw new InvalidDataException("版本校验失败。");
        var files=FilesFor(entry.Id);string previous="";
        if(files.Count!=entry.Count||files.Sum(x=>x.Bytes)!=entry.Bytes)throw new InvalidDataException("版本文件清单不完整。");
        Index(db=>Query(db,"SELECT id FROM capture_versions WHERE source_id=(SELECT source_id FROM capture_versions WHERE id='"+Guid.Parse(entry.Id)+"') AND rowid<(SELECT rowid FROM capture_versions WHERE id='"+Guid.Parse(entry.Id)+"') ORDER BY rowid DESC LIMIT 1",s=>previous=Text(s,0)));
        var old=(previous==""?new List<RestoreRow>():FilesFor(previous)).ToDictionary(x=>x.Name,StringComparer.OrdinalIgnoreCase);
        foreach(var file in files){
            RestoreRow before;file.Change=previous==""?"首版":!old.TryGetValue(file.Name,out before)?"新增":before.Hash==file.Hash?"未变":"修改";
            old.Remove(file.Name);
        }
        foreach(var removed in old.Values){removed.Change="本版无";files.Add(removed);}
        return files;
    }
    public static List<TransferState> Transfers(){
        var rows=new List<TransferState>();
        Index(db=>Query(db,"SELECT id,kind,locator,enabled,status,interval_sec,COALESCE(cursor,-1),last_success,failures,selection_json,last_package,(SELECT count(*) FROM change_log c WHERE c.entity='session' AND c.operation='closed' AND c.seq>coalesce(t.cursor,0)),coalesce((SELECT max(seq) FROM change_log),0) FROM sync_targets t ORDER BY rowid DESC",
        s=>rows.Add(new TransferState{Id=Text(s,0),Kind=Text(s,1),Destination=Text(s,1)=="folder"?Normal(Text(s,2)):"WebDAV",On=Number(s,3)!=0,State=Text(s,4),Seconds=Number(s,5),Cursor=Number(s,6),Success=Number(s,7),Failures=Number(s,8),Scope=Text(s,9),LastPackage=Text(s,10),Pending=Number(s,11),Latest=Number(s,12)})));
        return rows;
    }
    public static async Task<string> SetupFolder(string folder,string files){
        if(!Directory.Exists(folder)||Libraries.Folder(folder)=="")throw new IOException("请选择独立的本地交换目录。");
        string result=await Cli("sync-config","--kind","folder","--destination",folder,"--interval-sec","60","--include","sessions,media,saves,history","--files",files).ConfigureAwait(false);
        string id=(string)Preferences.Serializer().Deserialize<Dictionary<string,object>>(result)["id"];
        await Cli("sync-enable","--target",id).ConfigureAwait(false);return id;
    }
    static void VerifiedCopy(string path,string target){
        if((File.GetAttributes(path)&FileAttributes.ReparsePoint)!=0)throw new IOException("备份来源被重定向。");
        File.Copy(path,target,false);
        using(var a=File.OpenRead(path))using(var b=File.OpenRead(target))if(Digest(a)!=Digest(b))throw new IOException("桌面资料副本校验失败。");
    }
    public static async Task Backup(string dest){
        if(Recording)throw new IOException("请先暂停记录，等待归档完成。");
        if(Directory.Exists(dest)||File.Exists(dest))throw new IOException("请选择全新的备份目录。");
        string target=Path.GetFullPath(dest);
        if(Libraries.Under(target,Runtime)||Libraries.Folder(Path.GetDirectoryName(target))=="")throw new IOException("请选择独立的本机备份位置。");
        Index(db=>Query(db,"SELECT locator FROM sync_targets WHERE kind='folder' UNION SELECT root FROM capture_sources",s=>{
            if(Libraries.Under(target,Normal(Text(s,0))))throw new IOException("备份不能放在交换目录或归档来源内。");
        }));
        string stage=dest+"-未完成-"+Guid.NewGuid().ToString("N");
        var result=Preferences.Serializer().Deserialize<Dictionary<string,object>>(await Cli("archive-backup","--destination",stage).ConfigureAwait(false));
        if(!(bool)result["verified"])throw new IOException("本地档案副本未通过校验。");
        foreach(string p in new[]{DeskBook.FileName,Preferences.FileName,AchievementIndex.PathName})if(File.Exists(p))VerifiedCopy(p,Path.Combine(stage,Path.GetFileName(p)));
        if(Directory.Exists(DeskBook.Artwork)){
            if((File.GetAttributes(DeskBook.Artwork)&FileAttributes.ReparsePoint)!=0)throw new IOException("封面目录被重定向。");
            var folder=Directory.CreateDirectory(Path.Combine(stage,"desktop-covers"));
            foreach(string p in Directory.EnumerateFiles(DeskBook.Artwork,"*.png"))VerifiedCopy(p,Path.Combine(folder.FullName,Path.GetFileName(p)));
        }
        if(Directory.Exists(LocalExtras.Root)){
            LocalExtras.Ensure();
            string folder=Directory.CreateDirectory(Path.Combine(stage,"desktop-insights")).FullName;
            foreach(string p in Directory.EnumerateFiles(LocalExtras.Root,"*.json")){
                Guid id;
                if(!Guid.TryParseExact(Path.GetFileNameWithoutExtension(p),"N",out id))continue;
                string rowPath=Path.Combine(folder,Path.GetFileName(p));
                VerifiedCopy(p,rowPath);
                var row=Preferences.Serializer().Deserialize<StoreRecord>(File.ReadAllText(rowPath,Encoding.UTF8));
                string art=LocalExtras.Art(id.ToString(),row);
                if(art!="")VerifiedCopy(art,Path.Combine(folder,Path.GetFileName(art)));
                string banner=LocalExtras.Art(id.ToString(),new StoreRecord{Cover=row.Banner});
                if(banner!=""&&banner!=art)VerifiedCopy(banner,Path.Combine(folder,Path.GetFileName(banner)));
            }
        }
        Directory.Move(stage,dest);
    }
}
