using System;
using System.Collections.Generic;
using System.Linq;
using System.IO;
using System.Threading;
using System.Text.RegularExpressions;
using System.Security.Cryptography;
using System.Text;

public sealed class SaveTask {
    public string Game="",Scope="",Result="",Evidence="",LastSession="";
    public int Count;
    public long Retry;
    public bool Scheduled;
    public DateTime Last;
}
public sealed class BatchResult {
    public int Linked,Written,Same,Blocked,Failed,Waiting;
    public override string ToString(){
        return "自动关联 "+Linked+"   /   新版本 "+Written+"   ·   无变化 "+Same+"   ·   等待退出 "+Waiting+"   ·   待核对 "+Blocked+"   ·   失败 "+Failed;
    }
}
public sealed partial class Ludusavi {
    public SaveTask TaskFor(string name){
        SaveTask task;
        if(!Settings.Tasks.TryGetValue(name,out task))Settings.Tasks[name]=task=new SaveTask();
        return task;
    }
    public static string Scope(ManagedSave row,string game,string evidence){
        var pieces=row.Files.Select(Path.GetDirectoryName).Concat(row.Keys).Select(x=>x.ToUpperInvariant()).Distinct().OrderBy(x=>x,StringComparer.Ordinal);
        string raw=game+"\n"+row.Title+"\n"+evidence+"\n"+string.Join("\n",pieces)+"\n"+(row.Shared!=0);
        using(var hash=SHA256.Create())return Convert.ToBase64String(hash.ComputeHash(Encoding.UTF8.GetBytes(raw)));
    }
    public void Approve(ManagedSave row){
        if(row.Game=="")throw new IOException("请先确认所属作品。");
        TaskFor(row.Title).Scope=Scope(row,row.Game,row.Evidence);
        if(row.Shared!=0&&!Settings.Reviewed.Contains(row.Title))Settings.Reviewed.Add(row.Title);
        Persist();
    }
    void CheckScope(ManagedSave row){
        if(row.Game==""||row.Decision==""||row.Files.Count+row.Keys.Count==0)return;
        var task=TaskFor(row.Title);
        string scope=Scope(row,row.Game,row.Evidence);
        if(task.Scope!=""&&scope!=task.Scope){
            Block(row,"来源范围已变化 · 请复核");
            return;
        }
        bool manual=Settings.Links.ContainsKey(row.Title);
        bool several=row.Files.SelectMany(path=>Regex.Matches(path,@"(?i)\\(?:userdata|SaveGames|profiles?|accounts?)\\(\d{2,})(?:\\|$)").Cast<Match>().Select(x=>x.Groups[1].Value)).Distinct().Take(2).Count()>1;
        if(task.Scope==""&&row.Issue==""&&(!row.Strong||several||row.Shared>0)){
            Block(row,several?"多个账号位置 · 请核对":row.Shared>0?"共享范围需核对":"附加编号 · 请确认归属");return;
        }
        if(row.Issue==""&&task.Scope==""&&(manual||Settings.Automatic.Contains(row.Title)))task.Scope=scope;
    }
    void Remember(ManagedSave row){
        if(row.Game==""&&row.Versions.Count==0&&!Settings.Tasks.ContainsKey(row.Title))return;
        var task=TaskFor(row.Title);
        if(task.Scope==""||row.Game!=""&&task.Scope==Scope(row,row.Game,row.Evidence)){
            task.Game=row.Game;task.Evidence=row.Evidence;
        }
        task.Count=row.Versions.Count;
        DateTime stamp;
        if(task.Count>0&&DateTime.TryParse(Str(row.Versions[0],"when"),out stamp))task.Last=stamp.ToLocalTime();
    }
    // Upgrade the dashboard index from existing backup metadata only. Never rescan user files here.
    public void IndexHistory(List<Item> games){
        if(Settings.Tasks.Count!=0||!Directory.Exists(History))return;
        var token=CancellationToken.None;
        Ensure(token);
        var previous=HistoryList(History,token);
        var manifest=RequireManifest(Config,token);
        foreach(var name in previous.Keys){
            var row=new ManagedSave{Title=name};
            string id;
            if(Settings.Links.TryGetValue(name,out id)||Settings.AutoOwners.TryGetValue(name,out id))row.Game=id;
            else{
                var ids=Identities(Map(manifest,name),true).ToList();
                var owners=games.Where(g=>ids.Any(g.Products.Contains)).ToList();
                if(owners.Count==1)row.Game=owners[0].Id;
            }
            HistoryInto(row,Require(previous,name));Remember(row);
        }
        if(previous.Count>0)Persist();
    }
    public static void ApplyTotals(List<Item> library){
        try{
            var s=new Ludusavi().Settings;
            var lookup=s.Tasks.Values.Where(x=>x.Count>0).ToLookup(x=>x.Game);
            foreach(var g in library){
                g.NativeVersions=lookup[g.Id].Sum(t=>t.Count);
                g.NativeLast=lookup[g.Id].Select(t=>(DateTime?)t.Last).Max();
            }
        }catch(IOException){}catch(UnauthorizedAccessException){}catch(ArgumentException){}catch(InvalidDataException){}
    }
    public string Summary(ManagedSave row,bool assistant){
        SaveTask task;Settings.Tasks.TryGetValue(row.Title,out task);
        string owner=row.Game==""?"待关联":Settings.Links.ContainsKey(row.Title)?"已手动关联":"已自动关联";
        string automatic=!Settings.OptOut.Contains(row.Title)&&Settings.Automatic.Contains(row.Title)&&(!Settings.Assisted.Contains(row.Title)||assistant)?"自动开启":"自动关闭";
        string history=task!=null&&task.Count>0?"   最近 "+task.Last.ToString("yyyy.MM.dd HH:mm"):"";
        string extra=task==null||row.Issue!=""?"":task.Result+(task.Retry>0?"   可重试 "+ReadFields.Date(task.Retry):"");
        return owner+" · "+row.State+" · "+automatic+history+(extra==""?"":"   "+extra);
    }
    public string ProcessOne(List<Item> games,ManagedSave row,bool automate,CancellationToken token,BatchResult result){
        var task=TaskFor(row.Title);task.Retry=0;task.Scheduled=automate;
        if(!row.Allowed){result.Blocked++;return task.Result="待核对 · "+row.State;}
        var game=games.SingleOrDefault(x=>x.Id==row.Game&&x.Enabled);
        if(game==null){result.Blocked++;return task.Result="作品未启用";}
        if(!Settings.Links.ContainsKey(row.Title))result.Linked++;
        try{
            token.ThrowIfCancellationRequested();
            if(automate&&Settings.OptOut.Contains(row.Title)){result.Blocked++;return task.Result="本作已关闭自动化";}
            string scope=Scope(row,row.Game,row.Evidence);
            if(task.Scope!=""&&scope!=task.Scope){result.Blocked++;return task.Result="请复核来源变化";}
            task.Scope=scope;task.Game=game.Id;task.Evidence=row.Evidence;
            // Never acknowledge a session which closes after this source check began.
            string session=automate&&game.Installed&&game.Paths.Count>0?Dashboard.LatestSession(game):"";
            Idle(new[]{game});
            int count=Backup(games,new[]{row},token);
            if(count==0)result.Same++;else result.Written++;
            if(automate&&!Settings.OptOut.Contains(row.Title)){
                Settings.Reserved[row.Title]=row.Files.ToArray();
                if(game.Installed&&game.Paths.Count>0)Settings.LastSessions[row.Title]=session;
                if(game.Installed&&game.Paths.Count>0&&!Settings.Automatic.Contains(row.Title)){
                    Settings.Automatic.Add(row.Title);Settings.Assisted.Add(row.Title);
                    Settings.AutoOwners[row.Title]=game.Id;
                }
            }
            return task.Result=(count==0?"无变化":"备份成功")+(game.Paths.Count==0?" · 仅核对文件稳定性":"");
        }catch(OperationCanceledException){throw;}
        catch(Exception ex){
            bool busy=ex.Message.StartsWith("等待游戏退出");
            if(busy)result.Waiting++;else result.Failed++;
            task.Retry=ReadFields.Now+(busy?60:600);
            return task.Result=(busy?"":"失败 · ")+ex.GetBaseException().Message;
        }finally{Persist();}
    }
    public BatchResult Organize(List<Item> library,CancellationToken token,bool automate,IEnumerable<string> titles=null){
        var filter=titles==null?null:new HashSet<string>(titles);
        Phase="扫描本机存档与已有版本";
        Scan(library,token);
        var rows=Items.Where(x=>filter==null?x.Decision!=""||x.Issue.Contains("排除"):filter.Contains(x.Title)).OrderBy(x=>Settings.Tasks.ContainsKey(x.Title)?Settings.Tasks[x.Title].Retry:0).ToList();
        var result=new BatchResult();
        int index=0;
        foreach(var row in rows){
            token.ThrowIfCancellationRequested();
            Phase="整理 "+(++index)+" / "+rows.Count+"   "+row.Title;
            if(!row.Allowed){result.Blocked++;continue;}
            if(automate&&TaskFor(row.Title).Retry>ReadFields.Now){result.Blocked++;continue;}
            ProcessOne(library,row,automate,token,result);
        }
        if(automate)Settings.NextReview=ReadFields.Now+6*3600;
        Persist();return result;
    }
}
