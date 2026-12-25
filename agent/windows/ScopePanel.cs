using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;

public static partial class Agent {
    public static string LastCapture(bool save){
        long at=0;
        Index(db=>Query(db,"SELECT MAX(created_at) FROM "+(save?"capture_versions":"media"),r=>at=Number(r,0)));
        return at>0?LocalTime(at).ToString("yyyy.MM.dd  HH:mm:ss"):"暂无已提交记录";
    }
}
public partial class Dashboard {
    static string SwitchState(bool on){return on?"已开启":"未启用";}
    static void LineItem(Panel panel,string name,string message,bool good=false){
        var row=new Grid{Margin=new Thickness(0,0,0,4)};
        row.ColumnDefinitions.Add(new ColumnDefinition{Width=new GridLength(132)});
        row.ColumnDefinitions.Add(new ColumnDefinition());
        var left=Label(row,name,14,Dim,true);
        left.Margin=new Thickness(0,5,8,5);
        var right=Label(row,message,14,good?Mint:Ink);
        right.Margin=new Thickness(0,5,0,5);
        Grid.SetColumn(right,1);panel.Children.Add(row);
    }
    string Digest(){
        return "PlayLog "+GetType().Assembly.GetName().Version+" / "+BuildIdentity.Revision+" / Windows "+Environment.OSVersion.Version+" / x64\r\n"+
            "扫描 "+SwitchState(prefs.Auto)+" · 登记 "+SwitchState(prefs.Approved)+" · 记录 "+(data.Running?"运行中":"暂停")+"\r\n"+
            "历史 "+SwitchState(prefs.History)+" · 归档 "+SwitchState(prefs.Media)+" · 商店 "+SwitchState(prefs.Online)+" · 成就 "+SwitchState(prefs.ReadProgress)+"\r\n"+
            "作品 "+data.Library.Count+" · 无可用程序 "+data.Library.Count(x=>!x.Installed)+" · 场次 "+data.Total+" · 待登记 "+catalog.Games.Count(x=>!x.Bound)+" · 来源提示 "+catalog.Issues.Count+"\r\n"+
            "存档规则 "+SaveSurvey.Revision+" · 已检查 "+catalog.Saves.Count+" · 有候选 "+catalog.Saves.Values.Count(a=>a.Files>0)+" · 冲突 "+catalog.Saves.Values.Count(a=>a.Hits.Any(h=>h.Issue.Contains("归属")))+"\r\n"+
            (vault==null?"":"Ludusavi "+Ludusavi.Release+" · 清单 "+vault.Revision+" · 命中 "+vault.RawCount+" · 文件 "+vault.RawFiles+" · 注册表 "+vault.RawKeys+" · 关联 "+vault.Items.Count(r=>r.Decision!=""&&r.Game!="")+" · 可备份 "+vault.Items.Count(r=>r.Allowed)+" · 版本 "+vault.Items.Sum(r=>r.Versions.Count)+"\r\n")+
            "商店已补全 "+data.Library.Count(x=>Store(x).At>0)+" · 检测到个人进度 "+data.Library.Count(x=>Facts(x).HasFacts)+" · 存档版本 "+data.Library.Sum(x=>x.BackupCount);
    }
    void SaveDigest(Window w){
        var dlg=new SaveFileDialog{FileName="PlayLog-status.txt",Filter="文本|*.txt",OverwritePrompt=true};
        try{if(dlg.ShowDialog(w)==true){using(var f=new FileStream(dlg.FileName,FileMode.CreateNew))using(var s=new StreamWriter(f,System.Text.Encoding.UTF8))s.WriteLine(Digest());}}
        catch(Exception ex){MessageBox.Show(w,"请使用新的文件名。"+ex.Message);}
    }
    void Tasks(){Go(10);}
    int collectTab;
    void CollectionPage(){
        var root=new StackPanel();
        PageHeader(root,scanning?"正在扫描本机…":scannedAt==default(DateTime)?"本次启动还没有扫描": "最近扫描   "+scannedAt.ToString("yyyy.MM.dd   HH:mm:ss"),Act("重新扫描",()=>ScanNow()),Act("读取范围",Configure));
        var tabs=Pop(root,new WrapPanel());
        string[] names={"采集状态","任务详情","日志与诊断"};
        for(int i=0;i<names.Length;i++){int n=i;Tab(tabs,names[n],n==collectTab,()=>{collectTab=n;positions[10]=0;Draw();});}
        if(collectTab==0){
            var common=Section(root,"本机与平台");
            LineItem(common,"游戏计时",data.Running?data.Active.Count>0?"正在记录   "+data.Active.Count+" 款游戏":"等待已确认的游戏启动":"计时已暂停   ·   仍可检查已授权的存档",data.Running);
            LineItem(common,"发现游戏",catalog.Games.Count+" 个安装项    "+catalog.Games.Count(x=>!x.Bound)+" 个待确认    "+catalog.Issues.Count+" 条提示");
            LineItem(common,"历史与账号",SwitchState(prefs.History)+"    "+data.Library.Count(x=>x.History.Count>0)+" 款有平台快照");
            Actions(common,Act("位置与提示",Scope),Act("发现游戏",()=>Go(5)),Act("设置读取范围",Configure));
            var media=Section(root,"截图与录像");
            LineItem(media,"自动归档",SwitchState(prefs.Media)+"    "+data.Library.Sum(x=>x.Shots)+" 张截图    "+data.Library.Sum(x=>x.Videos)+" 份录像");
            LineItem(media,"待整理",SwitchState(prefs.Inbox)+"    "+catalog.Inbox.Count(x=>x.Game=="")+" 份待确认"+(catalog.MoreMedia?"   继续扫描中":""));
            Actions(media,Act("归档来源",Sources),Act("素材收件箱",Inbox),Act("浏览截图",()=>Go(6)));
            var saves=Section(root,"存档保护",lastProtection);
            LineItem(saves,"本机规则",catalog.Saves.Count+" 款已查    "+data.Library.Sum(x=>x.BackupCount)+" 个备份版本");
            LineItem(saves,"Ludusavi",VaultStatus());
            Actions(saves,Act("存档管理",()=>Go(11)),Act("整库存档检查",AuditList),Act("任务详情",()=>{collectTab=1;positions[10]=0;Draw();}));
        }else if(collectTab==1){
            var tasks=Section(root,"任务详情",scanning?"正在扫描本地游戏":working?"正在处理档案":lastProtection);
            LineItem(tasks,"Ludusavi",VaultStatus());
            LineItem(tasks,"上次存档成功",Agent.LastCapture(true));
            LineItem(tasks,"上次媒体归档",Agent.LastCapture(false));
            LineItem(tasks,"成就与进度",SwitchState(prefs.ReadProgress)+"    "+data.Library.Count(x=>Facts(x).HasFacts)+" 款有本机证据");
            LineItem(tasks,"商店与图片",SwitchState(prefs.Online)+"    "+data.Library.Count(x=>Store(x).At>0)+" 款已缓存    "+data.Library.Count(x=>Store(x).Warning!="")+" 款需核实");
            if(statusNote!="")Label(tasks,statusNote);
            if(error!="")Label(tasks,error,14,"#EBAD75");
            Actions(tasks,Act("位置与提示",Scope),Act("归档来源",Sources),Act("核对存档",AuditList));
            foreach(var group in data.Library.Where(g=>g.Protected>0).GroupBy(SavesStatus))LineItem(tasks,group.Count()+" 款",group.Key);
            foreach(var group in Agent.WatchList().Where(x=>x.Enabled&&x.Kind!="save").GroupBy(x=>x.Label+"   "+(x.Status??"等待检查")))LineItem(tasks,group.Count()+" 个来源",group.Key);
            Label(tasks,"离线请重连原盘，读取受限请检查权限，文件占用或变化请等待写入结束后重试。");
        }else{
            var p=Section(root,"诊断与日志","导出只含版本、开关与汇总数。日志与本机位置可能含私人信息。");
            Label(p,Digest());
            Actions(p,Act("位置与提示",Scope),Act("保存脱敏诊断",()=>SaveDigest(this)),Act("日志目录",()=>OpenFile(System.IO.Path.Combine(Agent.Root,"logs"))));
        }
        StackView(root);
    }
    void Coverage(Panel p,Item g){
        var row=Store(g);var progress=Facts(g);
        Label(p,"数据来源",17,Mint,true);
        LineItem(p,"本体",g.Apps.Count>0&&g.Paths.Count==0?"已登记包入口 · 未绑定进程":g.Installed?"登记的程序可用":g.Paths.Count>0?"原程序已移动或离线，档案保留":"仅有历史痕迹，未登记程序");
        LineItem(p,"商店资料",row.Warning!=""?row.Warning:row.At>0?"已缓存    "+ReadFields.Date(row.At):!prefs.Online?"未启用联网":!Allowed(g)?"需要名称查询或明确的商品编号":"等待查询");
        LineItem(p,"成就",!prefs.ReadProgress?"未启用本机读取":progress.Accounts.Count>0?"已读取 "+progress.Accounts.Count+" 份账号与商品缓存":g.SteamIds.Count==0?"无已确认 Steam 商品身份":"未读取到可用的个人缓存");
        LineItem(p,"存档版本",g.BackupCount>0?"已备份 "+g.BackupCount+" 版":g.Protected>0?(data.Running?"已登记来源，等待游戏退出和文件稳定":"已登记来源，暂停时仍检查存档"):!prefs.Media?"未启用自动备份，可添加专属来源":"未找到匹配的存档来源");
        LineItem(p,"存档内容",!prefs.ReadProgress?"未启用进度读取":progress.Saves.Count>0?"已解析 "+progress.Saves.Count+" 个槽位":"无支持的可读内容，仍可备份与恢复");
        if(progress.Note!="")Label(p,progress.Note);
    }
}
