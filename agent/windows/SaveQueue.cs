using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Threading;

public sealed partial class Ludusavi {
    public static bool ReservedByEngine(string dir){
        try{
            var s=new Ludusavi().Settings;
            return s.Reserved.Values.Any(files=>files.Any(f=>Libraries.Under(f,dir)));
        }catch{return true;}
    }
}
public static partial class Agent {
    // The wall clock can move backwards. The v5 change log orders committed exits
    // independently of the dates shown in the play history.
    public static Dictionary<string,string> LatestClosed(IEnumerable<string> gameIds){
        var ids=gameIds.Distinct().ToArray();
        var result=new Dictionary<string,string>();
        if(ids.Length==0)return result;
        string sql="SELECT game_id,id FROM (SELECT s.game_id,s.id,ROW_NUMBER() OVER "+
            "(PARTITION BY s.game_id ORDER BY c.seq DESC) n FROM sessions s "+
            "JOIN change_log c ON c.entity='session' AND c.entity_id=s.id "+
            "WHERE c.operation IN ('baseline','closed') AND s.end_reason IS NOT NULL AND s.game_id IN "+IdSet(ids)+") WHERE n=1";
        Index(db=>Query(db,sql,s=>result.Add(Text(s,0),Text(s,1))));
        return result;
    }
}
public partial class Dashboard {
    DateTime vaultNext;
    bool autoExecuting;
    public static string LatestSession(Item g){
        string last;
        return Agent.LatestClosed(new[]{g.Id}).TryGetValue(g.Id,out last)?last:"";
    }
    string PendingVault(List<Item> games){
        var settings=vault.Settings;
        if(settings.Automatic.Count==0)return "";
        var enabled=new HashSet<string>(games.Where(x=>x.Enabled).Select(x=>x.Id));
        var names=settings.Automatic.Where(name=>!settings.OptOut.Contains(name)
            &&(!settings.Assisted.Contains(name)||prefs.AutoVault)
            &&vault.TaskFor(name).Retry<=ReadFields.Now
            &&settings.AutoOwners.ContainsKey(name)&&enabled.Contains(settings.AutoOwners[name])).ToList();
        var exits=Agent.LatestClosed(names.Select(name=>settings.AutoOwners[name]));
        foreach(string name in names){
            string last,previous;
            if(exits.TryGetValue(settings.AutoOwners[name],out last)&&
               (!settings.LastSessions.TryGetValue(name,out previous)||last!=previous))return name;
        }
        return "";
    }
    void PollVault(){
        if(vaultProgress!=null&&vaultProgress.IsVisible&&vaultStop!=null)vaultProgress.Text=VaultStatus();
        if(preview||!initialized||working||scanning||quitting||!IsEnabled||DateTime.UtcNow<vaultNext)return;
        vaultNext=DateTime.UtcNow.AddSeconds(8);
        if(!VaultReady())return;
        if(prefs.AutoVault&&vault.Settings.NextReview<=ReadFields.Now){
            autoExecuting=true;vaultNext=DateTime.UtcNow.AddMinutes(10);
            var snapshot=data.Library.ToList();
            VaultJob("自动整理 · 首次及定期检查",token=>vault.Organize(snapshot,token,true).ToString(),()=>vaultNext=DateTime.UtcNow);
            return;
        }
        try{
            var library=data.Library.ToList();
            string name=PendingVault(library);
            if(name==""&&prefs.AutoVault)name=vault.Settings.Tasks.Where(x=>x.Value.Scheduled&&x.Value.Retry>0&&x.Value.Retry<=ReadFields.Now&&!vault.Settings.OptOut.Contains(x.Key)).OrderBy(x=>x.Value.Retry).Select(x=>x.Key).FirstOrDefault()??"";
            if(name=="")return;
            var state=vault.TaskFor(name);
            string id;if(!vault.Settings.AutoOwners.TryGetValue(name,out id))id=state.Game;
            var game=library.FirstOrDefault(g=>g.Id==id&&g.Enabled);
            if(game==null){state.Retry=0;state.Result="归属已变化，请复核";vault.Persist();return;}
            string session=LatestSession(game);
            vaultNext=DateTime.UtcNow.AddSeconds(8);autoExecuting=true;
            VaultJob("等待存档稳定",token=>{
                try{
                    vault.Scan(library,token,name);
                    var row=vault.Items.Single(r=>r.Title==name);
                    if(row.Game!=id||!row.Allowed)throw new IOException("需核对自动来源   ·   "+row.State);
                    var counts=new BatchResult();
                    string note=vault.ProcessOne(library,row,prefs.AutoVault,token,counts);
                    if(counts.Written+counts.Same>0){
                        vault.Settings.LastSessions[name]=session;
                        vault.Settings.Reserved[name]=row.Files.ToArray();vault.Persist();
                    }
                    return game.Display+"   "+note;
                }catch(OperationCanceledException){throw;}
                catch(Exception ex){state.Result=ex.Message;state.Retry=ReadFields.Now+600;vault.Persist();return game.Display+"   "+ex.Message;}
            },()=>{vaultNext=DateTime.UtcNow;});
        }catch(Exception e){vaultNote=e.Message;}
    }
    bool FinishVault(){
        if(!VaultReady()||vault.Settings.Automatic.Count==0)return true;
        try{
            string name=PendingVault(data.Library);
            if(name==""&&!Agent.Read().Active.Any(r=>vault.Settings.AutoOwners.Values.Contains(r.Game.Id)))return true;
            if(Ask("有 Ludusavi 来源仍在运行或等候备份。现在退出并在下次启动时重新检查？选择否会保留后台任务。"))return true;
            vaultNext=DateTime.MinValue;PollVault();return false;
        }catch(Exception e){return Ask(e.Message+"\n无法核对排队任务，仍退出？");}
    }
}
