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
    static string LatestSession(Item g){
        var round=Agent.HistoryPage(new[]{g},null,null,"",0,1).FirstOrDefault();
        return round==null?"":round.Id;
    }
    string PendingVault(List<Item> games){
        foreach(string name in vault.Settings.Automatic.ToList()){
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
        if(!VaultReady()||vault.Settings.Automatic.Count==0)return;
        try{
            var library=data.Library.ToList();
            string name=PendingVault(library);
            if(name=="")return;
            string id=vault.Settings.AutoOwners[name];
            var game=library.Single(g=>g.Id==id);
            string session=LatestSession(game);
            try{Ludusavi.Idle(new[]{game});}catch(IOException){vaultNote="等待游戏退出   ·   "+game.Display;return;}
            vaultNext=DateTime.UtcNow.AddMinutes(2);
            autoExecuting=true;
            VaultJob("等待存档稳定",token=>{
                vault.Scan(library,token,name);
                var row=vault.Items.Single(r=>r.Title==name);
                if(row.Game!=id||!row.Allowed)throw new IOException("需核对自动来源   ·   "+row.State);
                int count=vault.Backup(library,new[]{row},token);
                vault.Settings.LastSessions[name]=session;vault.Settings.Reserved[name]=row.Files.ToArray();vault.Persist();
                return game.Display+(count==0?"   无变化":"   已完成退出后备份");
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
