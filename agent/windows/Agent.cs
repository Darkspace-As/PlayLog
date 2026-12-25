using System;
using System.Runtime.InteropServices;
using System.Collections.Generic;
using System.Text;
using System.IO;
using System.Threading.Tasks;
using System.Threading;
using System.Diagnostics;
using System.Security.Cryptography;

public sealed class Item {
    public string Id,Title,Source;
    public string Translated="",WebName="";
    public bool ShowTitle;
    public string Display{get{return ShowTitle?Translated:Title;}}
    public bool Enabled,Installed;
    public List<string> Apps=new List<string>();
    public List<string> SteamIds=new List<string>();
    public Dictionary<string,string> ObservedBy=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
    public List<string> Paths=new List<string>(),Products=new List<string>();
    public List<string> HistoryKeys=new List<string>();
    public List<long> History=new List<long>();
    public string Build="", Original="", SteamId="", Store="";
    public List<string> Accounts=new List<string>();
    public long Space;
    public DateTime? LastSave;
    public int Protected;
    public List<Watch> Watches=new List<Watch>();
    public int Shots,Videos,Saves,NativeVersions;
    public DateTime? NativeLast;
    public DateTime? LastBackup {get{return NativeLast.HasValue&&(!LastSave.HasValue||NativeLast>LastSave)?NativeLast:LastSave;}}
    public int BackupCount {get{return Saves+NativeVersions;}}
    public int Count;
    public long Total;
}
public sealed class Round {
    public Item Game;
    public DateTime Start,End;
    public string Id="",Install="",Device="",Reason="",CachedBuild="";
    public long Front,Known;
    public long Ms;
    public bool Open;
}
public sealed class Snapshot {
    public List<Item> Library = new List<Item>();
    public List<Round> Recent = new List<Round>(),ThisWeek=new List<Round>();
    public List<Round> Active = new List<Round>();
    public long[] Days = new long[7];
    public int Total, Week;
    public bool Running, Stale;
}
public static partial class Agent {
    public static readonly string Root = Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"),"PlayLogAgent");
    public static readonly string Base = AppDomain.CurrentDomain.BaseDirectory;
    static string Quote(string s) {
        if(s.IndexOf('"')>=0 || s.IndexOf('\0')>=0) throw new Exception("输入含有不支持的字符。");
        return "\""+s+"\"";
    }
    static ProcessStartInfo Info(params string[] args) {
        var p = new ProcessStartInfo(Exe, string.Join(" ",Array.ConvertAll(args,Quote)));
        p.UseShellExecute=false; p.CreateNoWindow=true; p.WorkingDirectory=Path.GetDirectoryName(Exe);
        return p;
    }
    public static async Task<string> Cli(params string[] args) {
        var si=Info(args);
        si.RedirectStandardError=si.RedirectStandardOutput=true;
        si.StandardOutputEncoding=si.StandardErrorEncoding=Encoding.UTF8;
        using (var p=Process.Start(si)) {
            var output=p.StandardOutput.ReadToEndAsync(); var error=p.StandardError.ReadToEndAsync();
            await Task.Run(()=>p.WaitForExit()).ConfigureAwait(false);
            string text=await output.ConfigureAwait(false), message=await error.ConfigureAwait(false);
            if(p.ExitCode!=0)throw new Exception(string.IsNullOrWhiteSpace(message)?"记录器命令失败。请检查数据目录与日志。":message.Trim());
            return text;
        }
    }
    public static bool Held(string name) {
        string path=Path.Combine(Root,name);
        if(!File.Exists(path))return false;
        try {using(var f=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete)) {
            try { f.Lock(0,1); f.Unlock(0,1); return false; }
            catch(IOException ex) { if((ex.HResult&65535)==33)return true; throw; }
        }} catch(FileNotFoundException){return false;}
    }
    public static bool Recording {get {return File.Exists(Path.Combine(Root,"run.state")) && Held("recorder.lock");}}
    public static async Task SetRecording(bool on) {
        if(Recording==on)return;
        if(on) {
            var start=Info("run");
            start.RedirectStandardOutput=start.RedirectStandardError=start.RedirectStandardInput=true;
            using(var p=Process.Start(start)) {
                p.StandardInput.Close(); p.StandardOutput.Close(); p.StandardError.Close();
                for(int i=0;i<80;i++) {await Task.Delay(150); if(Recording)return; if(p.HasExited)break;}
            }
            throw new Exception("记录器未能启动。请查看托盘状态和数据目录。");
        }
        await Cli("stop");
        for(int i=0;i<120;i++){await Task.Delay(200);if(!Held("recorder.lock"))return;}
        throw new Exception("仍在处理归档或同步。请等托盘显示暂停后再继续。");
    }
    public static async Task Export(string dest,string files="none") {
        if(File.Exists(dest))throw new Exception("目标已存在。请选择新的文件名。");
        await Cli("package-export","--destination",dest,"--include","sessions,media,saves,history","--files",files);
        await Cli("package-verify","--file",dest);
    }
    public static Task<string> Register(string path) {
        return Cli("register","--title",Path.GetFileNameWithoutExtension(path),"--exe",path,"--platform","Local");
    }
    // Only query the local v5 index. All writes are performed by the verified Agent executable.
    const string DLL="winsqlite3.dll";
    [DllImport(DLL,CallingConvention=CallingConvention.Cdecl)] [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    static extern int sqlite3_open_v2(byte[] path,out IntPtr db,int flags,IntPtr vfs);
    [DllImport(DLL,CallingConvention=CallingConvention.Cdecl)] [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    static extern int sqlite3_close(IntPtr db);
    [DllImport(DLL,CallingConvention=CallingConvention.Cdecl)] [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    static extern int sqlite3_prepare_v2(IntPtr db,byte[] sql,int length,out IntPtr stmt,IntPtr tail);
    [DllImport(DLL,CallingConvention=CallingConvention.Cdecl)] [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    static extern int sqlite3_step(IntPtr stmt);
    [DllImport(DLL,CallingConvention=CallingConvention.Cdecl)] [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    static extern int sqlite3_finalize(IntPtr stmt);
    [DllImport(DLL,CallingConvention=CallingConvention.Cdecl)] [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    static extern IntPtr sqlite3_column_text16(IntPtr stmt,int index);
    [DllImport(DLL,CallingConvention=CallingConvention.Cdecl)] [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    static extern long sqlite3_column_int64(IntPtr stmt,int index);
    [DllImport(DLL,CallingConvention=CallingConvention.Cdecl)] [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    static extern int sqlite3_busy_timeout(IntPtr db,int ms);
    static string Text(IntPtr s,int i){return Marshal.PtrToStringUni(sqlite3_column_text16(s,i))??"";}
    static byte[] Utf(string s){return Encoding.UTF8.GetBytes(s+"\0");}
    static void Check(int code) {if(code!=0)throw new Exception("读取本地档案失败（SQLite "+code+"）。请保留原文件并在副本上检查档案。");}
    static void Query(IntPtr db,string sql,Action<IntPtr> row) {
        IntPtr q; Check(sqlite3_prepare_v2(db,Utf(sql),-1,out q,IntPtr.Zero));
        try {int step;while((step=sqlite3_step(q))==100)row(q); if(step!=101)Check(step);}
        finally{sqlite3_finalize(q);}
    }
    public static Snapshot Read(){
        var data=new Snapshot();
        data.Running=Recording;
        string dbpath=Path.Combine(Root,"agent.db");
        if(!File.Exists(dbpath))throw new Exception("没有找到本地档案。请检查数据目录。");
        IntPtr db=IntPtr.Zero;
        try {
            Check(sqlite3_open_v2(Utf(dbpath),out db,1,IntPtr.Zero));
            Check(sqlite3_busy_timeout(db,900));
            Query(db,"BEGIN",delegate{});
            Query(db,"PRAGMA user_version",s=>{if(sqlite3_column_int64(s,0)!=5)throw new Exception("需要兼容的 Agent v5 档案。");});
            var games=new Dictionary<string,Item>();
            Query(db,"SELECT g.id,g.title,g.platform,g.enabled,COUNT(s.id),COALESCE(SUM(s.run_ms),0) FROM games g LEFT JOIN sessions s ON g.id=s.game_id AND s.end_reason IS NOT NULL GROUP BY g.id ORDER BY MAX(s.start_ms) DESC,g.title",s=>{
                Item g=new Item{Id=Text(s,0),Title=Text(s,1),Source=Text(s,2),Enabled=sqlite3_column_int64(s,3)!=0,Count=(int)sqlite3_column_int64(s,4),Total=sqlite3_column_int64(s,5)};
                games.Add(g.Id,g);data.Library.Add(g);data.Total+=g.Count;
            });
            Extras(db,games,data);
            var today=DateTime.Today;

            Action<IntPtr> add=s=>{
                Item g;if(!games.TryGetValue(Text(s,0),out g))return;
                var r=DecodeRound(s,g);
                if(r.Open){if(data.Running)data.Active.Add(r);else data.Stale=true;return;}
                if(data.Recent.Count<250)data.Recent.Add(r);
                int day=6-(today-r.Start.Date).Days;
                if(day>=0 && day<7){data.Days[day]+=r.Ms;data.Week++;data.ThisWeek.Add(r);}
            };
            Query(db,RoundColumns+"WHERE end_reason IS NULL ORDER BY start_ms DESC",add);
            long weekStart=(today.AddDays(-6).ToUniversalTime().Ticks-Epoch.Ticks)/10000;
            Query(db,RoundColumns+"WHERE end_reason IS NOT NULL AND start_ms>="+weekStart+" ORDER BY start_ms DESC,id",add);
            if(data.Recent.Count<250) Query(db,RoundColumns+"WHERE end_reason IS NOT NULL AND start_ms<"+weekStart+" ORDER BY start_ms DESC,id LIMIT "+(250-data.Recent.Count),add);
            Query(db,"COMMIT",delegate{});
            Ludusavi.ApplyTotals(data.Library);
            return data;
        } finally {if(db!=IntPtr.Zero)sqlite3_close(db);}
    }
}
