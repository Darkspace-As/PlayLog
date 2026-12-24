using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;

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
            "商店已补全 "+data.Library.Count(x=>Store(x).At>0)+" · 检测到个人进度 "+data.Library.Count(x=>Facts(x).HasFacts)+" · 存档版本 "+data.Library.Sum(x=>x.Saves);
    }
    void SaveDigest(Window w){
        var dlg=new SaveFileDialog{FileName="PlayLog-status.txt",Filter="文本|*.txt",OverwritePrompt=true};
        try{if(dlg.ShowDialog(w)==true){using(var f=new FileStream(dlg.FileName,FileMode.CreateNew))using(var s=new StreamWriter(f,System.Text.Encoding.UTF8))s.WriteLine(Digest());}}
        catch(Exception ex){MessageBox.Show(w,"请使用新的文件名。"+ex.Message);}
    }
    void Tasks(){
        StackPanel p;var w=Popup("采集状态与范围",738,735,out p);
        Label(p,"一次选择读取范围。停用功能会保留已有档案，暂停计时后仍能浏览、查询资料和发现历史。");
        Actions(p,Act("设置读取范围",()=>{w.Close();Configure();}),Act("位置与提示",()=>{w.Close();Scope();}),Act("整库存档检查",()=>{w.Close();AuditList();}),Act("保存脱敏诊断",()=>SaveDigest(w)));
        Label(p,"本机    ·    "+BuildIdentity.Revision+"    ·    存档规则 "+Organizer.Rules,17,Mint,true);
        LineItem(p,"记录器",data.Running?"记录中，等待已确认游戏":"已暂停计时 · 已授权存档仍会检查",data.Running);
        LineItem(p,"平台与文件夹",scanning?"正在扫描…":scannedAt==default(DateTime)?"尚未扫描":scannedAt.ToString("HH:mm")+"   "+catalog.Games.Count+" 项，"+catalog.Games.Count(x=>!x.Bound)+" 项待登记，"+catalog.Issues.Count+" 条提示");
        LineItem(p,"历史与账号",SwitchState(prefs.History)+"    "+data.Library.Count(x=>x.History.Count>0)+" 款已有 Steam 累计快照");
        LineItem(p,"收件箱",SwitchState(prefs.Inbox)+"    "+catalog.Inbox.Count(x=>x.Game=="")+" 个待匹配"+(catalog.MoreMedia?"，下一批等待扫描":""));
        LineItem(p,"媒体与存档",SwitchState(prefs.Media)+"    已备份 "+data.Library.Sum(x=>x.Shots+x.Videos)+" 个素材，"+data.Library.Sum(x=>x.Saves)+" 个存档版本");
        LineItem(p,"成就与进度",SwitchState(prefs.ReadProgress)+"    "+data.Library.Count(x=>Facts(x).HasFacts)+" 款读到个人数据");
        LineItem(p,"商店与图片",SwitchState(prefs.Online)+"    "+data.Library.Count(x=>Store(x).At>0)+" 款已缓存，"+data.Library.Count(x=>Allowed(x)&&Store(x).At==0&&Store(x).Warning=="")+" 款待处理，"+data.Library.Count(x=>Store(x).Warning!="")+" 款需核实");
        if(prefs.Online)Label(p,"先补全安装项和已有素材的作品，每分钟最多查询 8 款。可在游戏详情里优先刷新。",13);
        if(statusNote!="")Label(p,statusNote);
        Label(p,"保存的诊断只含构建、开关和数量，不包含路径、作品名、账号、文件内容和原始错误。",13);
        Actions(p,Act("查看资料",()=>{w.Close();Go(8);}),Act("查看归档",()=>{w.Close();Go(6);}),Act("扫描平台",()=>{w.Close();Go(5);ScanNow();}));
        w.ShowDialog();
    }
    void Coverage(Panel p,Item g){
        var row=Store(g);var progress=Facts(g);
        Label(p,"数据来源",17,Mint,true);
        LineItem(p,"本体",g.Apps.Count>0&&g.Paths.Count==0?"已登记包入口 · 未绑定进程":g.Installed?"登记的程序可用":g.Paths.Count>0?"原程序已移动或离线，档案保留":"仅有历史痕迹，未登记程序");
        LineItem(p,"商店资料",row.Warning!=""?row.Warning:row.At>0?"已缓存    "+ReadFields.Date(row.At):!prefs.Online?"未启用联网":!Allowed(g)?"需要名称查询或明确的商品编号":"等待查询");
        LineItem(p,"成就",!prefs.ReadProgress?"未启用本机读取":progress.Accounts.Count>0?"已读取 "+progress.Accounts.Count+" 份账号与商品缓存":g.SteamIds.Count==0?"无已确认 Steam 商品身份":"未读取到可用的个人缓存");
        LineItem(p,"存档版本",g.Saves>0?"已备份 "+g.Saves+" 版":g.Protected>0?(data.Running?"已登记来源，等待游戏退出和文件稳定":"已登记来源，暂停时仍检查存档"):!prefs.Media?"未启用自动备份，可添加专属来源":"未找到匹配的存档来源");
        LineItem(p,"存档内容",!prefs.ReadProgress?"未启用进度读取":progress.Saves.Count>0?"已解析 "+progress.Saves.Count+" 个槽位":"无支持的可读内容，仍可备份与恢复");
        if(progress.Note!="")Label(p,progress.Note);
    }
}
