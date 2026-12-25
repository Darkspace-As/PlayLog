using System;
using System.Collections.Generic;
using System.IO;
using System.Diagnostics;
using System.Linq;
using System.Threading;
using Obj=System.Collections.Generic.Dictionary<string,object>;

public sealed partial class Ludusavi {
    public volatile string Phase="";
    string Rollback{get{return Path.Combine(Home,"last-transaction");}}
    void Recover(){
        Guard(History);Guard(Rollback);
        if(Directory.Exists(Rollback)&&!Directory.Exists(History))Directory.Move(Rollback,History);
    }
    bool HistoryExpected {get{return Settings.Tasks.Values.Any(v=>v.Count>0)||Settings.LastSuccess!="";}}
    void CheckHistory(){
        if(!HistoryExpected)return;
        try{
            Guard(History);
            if(!Directory.EnumerateFileSystemEntries(History).Any())
                throw new IOException("原有备份目录为空，保留上次统计。请核对磁盘及历史版本。");
        }catch(DirectoryNotFoundException){
            throw new IOException("原有备份目录缺失或离线，已暂停写入并保留上次统计。请重新连接或恢复完整目录。");
        }catch(UnauthorizedAccessException){
            throw new IOException("无权读取原有备份目录，已保留上次统计。请检查目录权限。");
        }
    }
    static long TreeBytes(string dir,CancellationToken token){
        long total=0;
        foreach(var entry in Directory.EnumerateFileSystemEntries(dir)){
            token.ThrowIfCancellationRequested();
            Guard(entry);
            total=checked(total+(Directory.Exists(entry)?TreeBytes(entry,token):new FileInfo(entry).Length));
        }
        return total;
    }
    [System.Runtime.InteropServices.DllImport("kernel32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode,SetLastError=true)]
    static extern bool GetDiskFreeSpaceEx(string path,out ulong available,IntPtr total,IntPtr free);
    public static void CheckSpace(ulong available,long history,long input){
        // Existing versions are staged as a complete tree. Reserve metadata space
        // before copying. The CLI result and full staged history still need validation.
        long needed=checked(history+input+4L*1024*1024);
        if(available<(ulong)needed)throw new IOException("磁盘可用空间不足。临时副本及本次文件预计需要 "+
            Math.Ceiling(needed/1048576d)+" MiB，当前可用 "+(available/1048576UL)+" MiB。请清理其他文件后重试。");
    }
    void Preflight(long input,CancellationToken token){
        CheckHistory();
        long history=Directory.Exists(History)?TreeBytes(History,token):0;
        ulong available;
        if(!GetDiskFreeSpaceEx(Home,out available,IntPtr.Zero,IntPtr.Zero))
            throw new IOException("无法核对备份磁盘的剩余空间，请检查位置和权限。");
        CheckSpace(available,history,input);
    }
    static void Clone(string from,string to,CancellationToken t){
        Guard(from);Directory.CreateDirectory(to);
        if(!Directory.Exists(from))return;
        foreach(var f in Directory.EnumerateFileSystemEntries(from)){
            t.ThrowIfCancellationRequested();Guard(f);
            var target=Path.Combine(to,Path.GetFileName(f));
            if(Directory.Exists(f))Clone(f,target,t);else File.Copy(f,target);
        }
    }
    void Commit(string stage){
        CheckHistory();
        // Only swap a validated, complete native tree. Never mutate imported backups.
        if(Directory.Exists(Rollback))Directory.Delete(Rollback,true);
        if(Directory.Exists(History))Directory.Move(History,Rollback);
        try{Directory.Move(stage,History);}
        catch{Recover();throw;}
    }
    public static void Idle(IEnumerable<Item> games){
        foreach(var game in games){
            foreach(var file in game.Paths){
                foreach(var p in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(file))){
                    using(p){
                        try{if(!IC.Equals(p.MainModule.FileName,file))continue;}
                        catch{throw new IOException("游戏进程读取受限，请退出后再试。");}
                        throw new IOException("等待游戏退出   ·   "+game.Display);
                    }
                }
            }
        }
    }
    static string Stable(ManagedSave r,CancellationToken t){
        var stamp=new System.Text.StringBuilder();
        foreach(string f in r.Files.OrderBy(x=>x,IC)){
            t.ThrowIfCancellationRequested();Guard(f);
            using(var stream=new FileStream(f,FileMode.Open,FileAccess.Read,FileShare.Read)){
                stamp.Append(f).Append('\0').Append(stream.Length).Append(':').Append(File.GetLastWriteTimeUtc(f).Ticks).Append('\n');
            }
        }
        return stamp.ToString();
    }
    ManagedSave Recheck(string title,CancellationToken t){
        var b=Require(Configuration(),"backup");
        if(ArrayOf(b,"ignoredGames").Contains(title))throw new IOException("已停用该游戏。");
        var scan=Call(Config,t,"backup","--preview","--api","--no-cloud-sync","--path",History,"--",title);
        var raw=Require(scan,"games");
        if(!raw.ContainsKey(title))throw new IOException("未找到可备份的资料。");
        var r=Describe(title,Require(raw,title),Agent.WatchList(),false);
        if(r.Issue!="")throw new IOException(title+"   ·   "+r.Issue);
        return r;
    }
    public int Backup(List<Item> library,IEnumerable<ManagedSave> selection,CancellationToken t){
        var chosen=selection.ToList();
        if(chosen.Count==0||chosen.Any(r=>!r.Allowed))throw new IOException("请先确认作品身份与来源。");
        var games=chosen.Select(x=>library.Single(g=>g.Id==x.Game&&g.Enabled)).ToList();
        Idle(games);Ensure(t);
        Phase="等待文件稳定";
        var stamps=chosen.Select(x=>Stable(x,t)).ToList();
        if(t.WaitHandle.WaitOne(1800))t.ThrowIfCancellationRequested();
        var changes=new List<ManagedSave>();
        for(int i=0;i<chosen.Count;i++){
            var old=chosen[i];
            var r=Recheck(old.Title,t);
            if(stamps[i]!=Stable(r,t)||!new HashSet<string>(old.Keys,IC).SetEquals(r.Keys))throw new IOException("保存位置或文件组变化，请重新扫描。");
            if(r.Change!="Same")changes.Add(r);
        }
        if(changes.Count==0){foreach(var x in chosen)x.Change="Same";return 0;}
        Preflight(changes.Sum(x=>x.Bytes),t);
        Phase="备份中   ·   "+changes.Count+" 款";
        using(var tmp=new Scratch(Home)){
            string stage=Path.Combine(tmp.Dir,"backups");
            Clone(History,stage,t);
            foreach(var r in changes){
                Idle(games);
                var args=new List<string>{"backup","--force","--api","--no-cloud-sync","--path",stage,"--format",Settings.Format,"--full-limit",Settings.Full.ToString(),"--differential-limit",Settings.Diff.ToString()};
                if(Settings.Format=="zip")args.AddRange(new[]{"--compression",Settings.Compression});
                args.Add("--");args.Add(r.Title);
                var row=Require(Require(Call(Config,t,args.ToArray()),"games"),r.Title);
                var taken=Describe(r.Title,row,Agent.WatchList(),false);
                if(taken.Issue!=""||taken.Decision!="Processed"||!new HashSet<string>(r.Files,IC).SetEquals(taken.Files)||!new HashSet<string>(r.Keys,IC).SetEquals(taken.Keys))
                    throw new IOException("备份未通过完整文件组校验。");
                if(Stable(r,t)!=stamps[chosen.FindIndex(x=>x.Title==r.Title)])throw new IOException("备份期间检测到写入，稍后重试。");
            }
            Phase="校验版本与文件";
            var catalog=HistoryList(stage,t);
            foreach(var old in Items.Where(x=>x.Versions.Count>0)){
                if(!catalog.ContainsKey(old.Title)||ArrayOf(Require(catalog,old.Title),"backups").Length==0)
                    throw new IOException("暂存区缺少已有备份，已保留原件。请核对 "+old.Title);
            }
            foreach(var r in changes){
                var list=ArrayOf(Require(catalog,r.Title),"backups");
                if(list.Length==0)throw new IOException("备份缺少版本记录。");
                var result=Call(Config,t,"backup","--api","--preview","--no-cloud-sync","--path",stage,"--",r.Title);
                var check=Require(Require(result,"games"),r.Title);
                if(Str(check,"change")!="Same")throw new IOException("源与新版本不一致，未替换已有历史。");
            }
            Idle(games);t.ThrowIfCancellationRequested();Commit(stage);
            foreach(var r in chosen){
                HistoryInto(r,Require(catalog,r.Title));r.Change="Same";
                r.HistoryPath=Path.Combine(History,Path.GetFileName(Local(r.HistoryPath)));
            }
        }
        foreach(var row in chosen)Remember(row);
        Settings.LastSuccess=DateTime.Now.ToString("yyyy.MM.dd HH:mm:ss");Persist();
        return changes.Count;
    }
    public void EditVersion(ManagedSave r,string id,string comment,bool locked,CancellationToken t){
        Ensure(t);Preflight(0,t);
        using(var tmp=new Scratch(Home)){
            string stage=Path.Combine(tmp.Dir,"backups");
            Clone(History,stage,t);
            Run(Config,t,new[]{"backups","edit","--path",stage,"--backup",id,locked?"--lock":"--unlock","--comment",comment,"--",r.Title});
            var result=Require(HistoryList(stage,t),r.Title);
            var edit=ArrayOf(result,"backups").OfType<Obj>().Single(x=>Str(x,"name")==id);
            if(Yes(edit,"locked")!=locked||Str(edit,"comment")!=comment)throw new IOException("版本编辑校验失败。");
            Commit(stage);HistoryInto(r,result);
        }
    }
}
