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
public partial class Dashboard {
    DateTime vaultNext;
    bool autoExecuting;
    public static string LatestSession(Item g){
        var round=Agent.HistoryPage(new[]{g},null,null,"",0,1).FirstOrDefault();
        return round==null?"":round.Id;
    }
    string PendingVault(List<Item> games){
        foreach(string name in vault.Settings.Automatic.ToList()){
            if(vault.Settings.OptOut.Contains(name)||vault.Settings.Assisted.Contains(name)&&!prefs.AutoVault)continue;
            if(vault.TaskFor(name).Retry>ReadFields.Now)continue;
            string id,previous;
            if(!vault.Settings.AutoOwners.TryGetValue(name,out id))continue;
            var game=games.FirstOrDefault(x=>x.Id==id&&x.Enabled);
            if(game==null)continue;
            string last=LatestSession(game);
            if(last!=""&&(!vault.Settings.LastSessions.TryGetValue(name,out previous)||last!=previous))return name;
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
