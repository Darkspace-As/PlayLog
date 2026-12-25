using System;
using System.Linq;
using System.IO;
using System.Collections.Generic;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;

public partial class Dashboard {
    Task settling;
    DateTime nextProtection;
    string lastProtection="";
    string Timing(Item g){
        if(g==null)return "未关联";
        var open=data.Active.FirstOrDefault(x=>x.Game.Id==g.Id);
        if(open!=null)return "正在记录  "+TimeCode(open.Ms);
        if(g.Paths.Count==0)return "需关联程序";
        if(!g.Installed)return "本体离线或读取受限";
        return !data.Running||!g.Enabled?"已暂停":"等待启动";
    }
    static string SavesStatus(Item g){
        if(g.NativeVersions>0)return "含受管备份 "+g.NativeVersions+" 版";
        var sources=g.Watches.Where(w=>w.Enabled).ToList();
        if(sources.Count==0)return g.BackupCount>0?"有备份 · 未启用保护":"未启用保护";
        foreach(string code in new[]{"denied","limit","unavailable","unsupported","offline","unstable","busy","waiting","ready","empty"}){
            if(sources.Any(x=>(x.Status??"").StartsWith(code+":"))){
                switch(code){
                    case "busy":return "等待退出或核实程序";
                    case "waiting":return "等待稳定";
                    case "empty":return "位置已登记 · 未匹配文件";
                    case "ready":return g.BackupCount>0?"已有保护版本":"等待备份";
                    case "limit":return "超过安全上限";
                    case "unsupported":return "文件组不完整或受限";
                    case "offline":return "位置离线";
                    case "unstable":return "占用或文件变化";
                    default:return "读取受限";
                }
            }
        }
        return "保护已排队";
    }
    string SaveSummary(Item g){
        SaveAudit a;
        if(catalog.Saves.TryGetValue(g.Id,out a))
            return a.Locations+" 位置  ·  "+a.Files+" 文件  ·  "+g.BackupCount+" 版";
        int n=0;bool seen=false;
        foreach(var w in g.Watches){
            int k;var parts=(w.Status??"").Split(':');
            if(parts.Length==2&&int.TryParse(parts[1],out k)){seen=true;n+=k;}
        }
        return (g.Watches.Count==0?"未整库检查":g.Watches.Count+" 来源 · "+(seen?n.ToString():"待查")+" 文件")+"  ·  "+g.BackupCount+" 版";
    }
    string SaveReason(Item g){
        SaveAudit a;
        if(catalog.Saves.TryGetValue(g.Id,out a)){
            if(a.Hits.Any(h=>h.Issue.Contains("归属"))&&g.Protected==0)return "归属待确认";
            if(g.Protected==0)return a.State;
        }
        return SavesStatus(g);
    }
    async Task Settle(){
        try{
            lastProtection="正在检查完整文件组…";
            await Agent.Cli("capture-scan","--source","saves");
            int waiting=Agent.WatchList().Count(w=>w.Enabled&&w.Kind=="save"&&!(w.Status??"").StartsWith("ready:"));
            lastProtection=waiting==0?"存档检查已完成":waiting+" 个来源等待退出、稳定或匹配";
        }catch{lastProtection="有来源尚未完成，请查看归档来源。下次会重试。";}
        nextProtection=DateTime.UtcNow.AddSeconds(90);
    }
    void RunProtection(){
        if(!initialized||preview||quitting||working||scanning||Agent.Recording||Agent.Held("recorder.lock")||DateTime.UtcNow<nextProtection)return;
        if(data.Library.Any(x=>x.Protected>0)&&(settling==null||settling.IsCompleted))settling=Settle();
    }
    async Task WaitProtection(){if(settling!=null)await settling;}
    async Task<bool> FinishProtection(){
        await WaitProtection();
        var list=Agent.WatchList().Where(w=>w.Enabled&&w.Kind=="save").ToList();
        if(list.Count==0)return true;
        var pending=list.Count(w=>!(w.Status??"").StartsWith("ready:"));
        var choice=MessageBox.Show(this,"已启用 "+list.Count+" 处存档保护，最近检查有 "+pending+" 处未就绪。游戏退出后可能仍有新写入。\n\n是   再检查一次，等候文件稳定后退出\n否   停止后台任务，下次启动重新检查\n取消   返回应用","退出前保护存档",MessageBoxButton.YesNoCancel,MessageBoxImage.Question);
        if(choice==MessageBoxResult.Cancel)return false;
        if(Agent.Recording)await Agent.SetRecording(false);
        if(choice==MessageBoxResult.Yes){
            await Settle();
            if(!lastProtection.EndsWith("已完成")&&!Ask(lastProtection+"\n仍然退出？选择否将留在应用内，稍后可重试。")){
                prefs.Paused=true;prefs.Resume=false;prefs.Save();return false;
            }
        }
        return true;
    }
    void InspectLibrary(){InspectLibrary("");}
    void InspectLibrary(string only){
        if(!prefs.ExtendedSaves){
            if(!Ask("仅检查本机并记录位置？\n读取已登记游戏、系统文档、Saved Games、应用数据、ProgramData 和获准 Steam 用户目录的已知位置。本次只读。要自动备份请在设置开启整库检查与归档。"))return;
        }
        Job(async delegate{
            await WaitProtection();
            var local=prefs.Copy();
            var c=new Catalog();c.SteamRoots.UnionWith(catalog.SteamRoots);
            if(local.History)c.SteamRoots.UnionWith(Libraries.RegisteredSteamRoots());
            c.Games.AddRange(catalog.Games);
            await Task.Run(()=>new SaveSurvey(c,local).Scan(data.Library,local.ExtendedSaves&&local.Media&&(!local.AutoVault||only!=""),only));
            catalog.Saves=c.Saves;
            prefs=local;prefs.Save();nextProtection=DateTime.MinValue;
            data=await Task.Run(()=>Agent.Read());
            Tell("已检查 "+catalog.Saves.Count+" 款 · "+catalog.Saves.Values.Count(a=>a.Files>0)+" 款有候选文件");
        });
    }
    void ConfirmLocation(Item game,SaveHit h){
        if(Ludusavi.ReservedByEngine(h.Root)){Tell("请先停用该作品的 Ludusavi 自动备份。");return;}
        if(!Ask("将这个目录中的受支持文件组归于「"+game.Display+"」并启用保护？\n"+h.Root+"\n请先核对文件夹只属于这一款游戏。混合目录应改用指定存档文件。"))return;
        Job(async delegate{
            await WaitProtection();
            h.Source=await Agent.Track("save-group",h.Root,game.Id);
            h.Issue="";h.Owner=game.Id;
            nextProtection=DateTime.MinValue;Tell("已确认关联，等待游戏退出及文件稳定");
        });
    }
    void AuditRows(Panel p,Window w,Item g){
        SaveAudit a;
        Label(p,SaveSummary(g)+"     "+SaveReason(g),16,Mint,true);
        Label(p,"规则 "+SaveSurvey.Revision+"    ·    最近成功 "+(g.LastBackup.HasValue?g.LastBackup.Value.ToString("g"):"暂无版本")+"    ·    "+lastProtection,13);
        Actions(p,Act("重新检查本作",()=>{w.Close();InspectLibrary(g.Id);}),Act("指定存档目录",()=>{w.Close();AddWatch(g,"save");}),Act("指定存档文件",()=>{w.Close();AddWatch(g,"exact");}),Act("版本与恢复",()=>{Gallery(g,"save");}));
        foreach(var s in g.Watches){
            Label(p,SourceState(s)+"    ·    "+s.Root,13,Ink);
            Actions(p,Act("打开原始位置",()=>{if(Libraries.Folder(s.Root)!="")OpenFile(s.Root);else MessageBox.Show(w,"原位置不可用");}),Act("管理来源",()=>{Sources();}));
        }
        if(catalog.Saves.TryGetValue(g.Id,out a)){
            foreach(var h in a.Hits){
                Label(p,h.Evidence+"    "+h.Files+" 文件    "+(h.Latest==default(DateTime)?"":h.Latest.ToString("g")),14,Ink,true);
                Label(p,h.Root+(h.Issue==""?"":"\n"+h.Issue),13,h.Issue==""?Dim:"#F2C483");
                if(h.Source==""&&h.Files>0){
                    Actions(p,Act("查看文件夹",()=>{if(Libraries.Folder(h.Root)!="")OpenFile(h.Root);}),Act("确认属于本作",()=>{w.Close();ConfirmLocation(g,h);}),Act("关联其他作品",()=>{w.Close();var target=ChooseWork(g.Id);if(target!=null)ConfirmLocation(target,h);}));
                }
            }
            var fold=new Expander{Header="已检查位置与规则依据  ·  "+a.Checks.Count,Foreground=B(Ink),Margin=new Thickness(0,8,0,15)};
            var details=new StackPanel();foreach(var text in a.Checks)Label(details,text,12);
            fold.Content=details;p.Children.Add(fold);
        }
        Label(p,"识别文件与解析剧情分别处理。恢复始终写入新目录，不会替换游戏存档。",13);
    }
    void AuditList(){
        StackPanel p;var w=Popup("整库存档检查",920,790,out p);
        Label(p,"已检查 "+catalog.Saves.Count+" / "+data.Library.Count+" 款    ·    "+catalog.Saves.Values.Count(a=>a.Files>0)+" 款有候选文件    ·    "+data.Library.Count(g=>g.BackupCount>0)+" 款已有备份",15,Mint);
        Label(p,"检查位置与文件数为最近扫描的候选值，包含待确认项。备份版本按校验通过的记录计数。"+lastProtection,13);
        Actions(p,Act("检查整库",()=>{w.Close();InspectLibrary();}),Act("存档保护设置",()=>{Configure();}),Act("归档来源",()=>{Sources();}),Act("脱敏诊断",()=>SaveDigest(w)));
        if(!prefs.ExtendedSaves||!prefs.Media)Actions(p,Act("启用整库保护",()=>{
            if(!Ask("启用整库位置规则、残留存档识别和自动归档？将复制可信的专属文件组及已授权媒体，可能占用较多空间。Steam 用户目录仍需开启历史。"))return;
            var copy=prefs.Copy();copy.ExtendedSaves=true;copy.Residual=true;copy.Media=true;copy.Configured=true;w.Close();ApplyOptions(copy,false);
        }));
        var search=SearchBox(p,"","游戏、平台编号或状态",325);
        Label(p,"双击查看位置和依据",13);
        var view=new ListBox{Height=380,Background=B(Card),Foreground=B(Ink),BorderBrush=B(Line),FontSize=14,DisplayMemberPath="Text"};
        p.Children.Add(view);
        var rows=data.Library.OrderByDescending(g=>g.Installed).ThenByDescending(g=>g.Protected).Select(g=>new{Game=g,Text=g.Display+"   /   "+SourceName(g)+" "+g.SteamId+"     "+SaveSummary(g)+"     "+SaveReason(g)}).ToList();
        view.ItemsSource=rows;
        search.TextChanged+=delegate{view.ItemsSource=rows.Where(r=>r.Text.IndexOf(search.Text,StringComparison.CurrentCultureIgnoreCase)>=0).ToList();};
        Action open=()=>{var item=rows.FirstOrDefault(r=>r==view.SelectedItem);if(item!=null){GameInfo(item.Game,4);}};
        view.MouseDoubleClick+=delegate{open();};
        Actions(p,Act("查看选中作品",open));w.ShowDialog();
    }
}
