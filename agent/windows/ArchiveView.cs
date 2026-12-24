using System;
using System.Linq;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;
using IOPath=System.IO.Path;

public partial class Dashboard {
    void GameInfo(Item g,int selectedTab=0){
        StackPanel p;var w=Popup(g.Display,755,725,out p);
        Profile(p,g);
        Actions(p,Act("编辑作品",()=>{w.Close();Edit(g);}),Act("成就与进度",()=>{w.Close();ShowFacts(g);}),Act("游玩回顾",()=>{w.Close();ResetHistory(g.Id);Go(2);}),Act("来源与诊断",()=>{w.Close();Diagnose(g);}));
        Label(p,"档案与保护",17,Ink,true);
        Label(p,Protection(g),14,Dim);
        Label(p,g.Shots+" 张截图    ·    "+g.Videos+" 段录像    ·    "+g.Saves+" 个存档版本    ·    原件 "+SizeText(g.Space),15,Ink,true);
        Actions(p,Act("查看素材",()=>{w.Close();Gallery(g,"media");}),Act("存档与恢复",()=>{w.Close();Gallery(g,"save");}),Act("待整理",()=>{w.Close();Gallery(g,"pending");}));
        Coverage(p,g);AuditRows(p,w,g);
        Label(p,"补充来源",16,Ink,true);
        Label(p,"选择只属于这款游戏的目录，或在混合目录内选择指定文件。后续会自动检查变化。",13);
        Actions(p,Act("截图目录",()=>{w.Close();AddWatch(g,"screenshot");}),Act("录像目录",()=>{w.Close();AddWatch(g,"recording");}),Act("存档目录",()=>{w.Close();AddWatch(g,"save");}),Act("指定存档文件",()=>{w.Close();AddWatch(g,"exact");}),Act("选已有文件",()=>{w.Close();AddWatch(g,"file");}));
        AddWgs(p,w,g);
        Label(p,"已检测到的共享 Steam 截图按平台编号自动匹配。无法确认的内容保留在原目录。",13);
        w.ShowDialog();
    }
    void AddWatch(Item g,string kind){
        string dir="",file="";
        if(kind=="exact"){
            var dialog=new OpenFileDialog{Title="选择明确的存档文件，可无后缀。仅在同一游戏专属目录中追加。",Filter="全部文件|*.*",CheckFileExists=true};
            if(dialog.ShowDialog(this)!=true)return;
            file=IOPath.GetFileName(dialog.FileName);dir=IOPath.GetDirectoryName(dialog.FileName);kind="save";
        }else if(kind=="file"){
            var dialog=new OpenFileDialog{Title="选择属于「"+g.Title+"」的一张截图或一段成品录像",Filter="截图与录像|*.png;*.jpg;*.jpeg;*.webp;*.bmp;*.mp4;*.mkv;*.mov;*.webm",CheckFileExists=true};
            if(dialog.ShowDialog(this)!=true)return;
            file=IOPath.GetFileName(dialog.FileName);dir=IOPath.GetDirectoryName(dialog.FileName);
            kind=new[]{".mov",".webm",".mkv",".mp4"}.Contains(IOPath.GetExtension(file).ToLowerInvariant())?"recording":"screenshot";
        }else{
            dir=PickDirectory("指定归档目录","只添加属于「"+g.Title+"」的专用文件夹。请不要把一个混合游戏目录整体指定给某款游戏。");
            if(dir==null)return;
        }
        if(!Ask("将以下来源关联到「"+g.Title+"」，并在记录时自动备份？\n\n"+IOPath.Combine(dir,file)))return;
        Job(async delegate{await Agent.Track(kind,dir,g.Id,"",file);Tell("已添加归档来源。记录器运行时会等待文件稳定后复制。");});
    }
    static string SourceState(Watch w){
        if(!w.Enabled)return "已停用";
        if(!Directory.Exists(w.Root))return "路径离线或访问受限";
        var s=(w.Status??"").Split(':');
        string n=s.Length<2?"":s[1]+" 个文件 · ";
        switch(s[0]){
            case "unsupported":return "成员受限或不支持，未提交部分版本";
            case "unstable":return "文件被占用或继续写入，等待重新检查";
            case "offline":return "原件离线或已移动";
            case "denied":return "访问权限受限";
            case "limit":return "超出安全扫描上限，请缩小范围";
            case "busy":return n+"等待退出、规则启用或确认程序已停止";
            case "waiting":return n+"等待写入稳定";
            case "unavailable":return n+"占用、游戏仍在运行或读取失败，请检查";
            case "empty":return "未找到匹配文件";
            case "ready":return n+"上次检查完成";
            default:return "等待记录器检查";
        }
    }
    void Sources(){
        StackPanel p;var w=Popup("归档来源",800,715,out p);
        Label(p,"自动归档只读原文件，停用来源不会删除备份。请先暂停记录再启用或停用来源。");
        try{
            var sources=Agent.WatchList();
            if(sources.Count==0)Label(p,"当前没有授权的来源。在「管理自动化」开启归档，或在「游戏库」里添加专属目录。");
            foreach(var entry in sources){
                var source=entry;
                var game=data.Library.FirstOrDefault(g=>g.Id==entry.Game);
                Label(p,entry.Label+"    ·    "+(game==null?"按平台编号关联":game.Title)+"    ·    "+SourceState(entry),14,Ink,true);
                Label(p,entry.Root+(entry.Selection=="[]"?"":"    "+entry.Selection),13);
                Actions(p,Act(source.Enabled?"停用来源":"启用来源",()=>{
                    if(Agent.Recording){MessageBox.Show(w,"请先暂停记录，再修改归档来源。");return;}
                    if(!Ask("确定"+(source.Enabled?"停用":"启用")+"这个来源？\n"+source.Root))return;
                    w.Close();Job(async delegate{await Agent.Cli(source.Enabled?"capture-disable":"capture-enable","--source",source.Id);prefs.Managed.Remove(source.Id);prefs.Save();Tell("来源授权已更新");});
                }));
            }
        }catch(Exception e){Label(p,e.Message,13,"#FFB291");}
        w.ShowDialog();
    }
    int archivePage;
    void ArchivePage(){
        Btn(surface,X+CW-609,45,137,40,"整库存档检查",null,AuditList);
        Btn(surface,X+CW-460,45,160,40,"素材收件箱 "+catalog.Inbox.Count(x=>x.Game==""),null,Inbox,true);
        Btn(surface,X+CW-289,45,133,40,"归档来源","folder",Sources);
        Btn(surface,X+CW-143,45,143,40,"管理自动化",null,Configure,true);
        string[] names={"截图","成品录像","存档版本"};
        int[] counts={data.Library.Sum(g=>g.Shots),data.Library.Sum(g=>g.Videos),data.Library.Sum(g=>g.Saves)};
        for(int i=0;i<3;i++){
            double x=X+325*i;Box(surface,x,111,309,109,Card,15,Line);
            Txt(surface,names[i],x+22,130,14,Dim);Txt(surface,counts[i].ToString(),x+22,155,30,Ink,true);
            Icon(surface,i==0?"photo":i==1?"go":"disk",x+246,150,31,Mint);
        }
        Box(surface,X,240,CW,117,"#1D2B35",15,"#28424A");
        Txt(surface,prefs.Hotkey&&registered?"Alt + F10    截取前台游戏":"使用 Steam F12 或 Game Bar 保存媒体",X+23,257,17,Mint,true,637);
        Txt(surface,"录像可用 Win + Alt + R 开始或结束。截图和视频写完后，记录器会从授权目录复制。",X+23,292,14,Ink);
        Txt(surface,"本机截图、导出原件和存档恢复都保留原文件。混合目录可在「游戏库 → 查看档案」选择已有文件。",X+23,319,13,Dim);
        Btn(surface,X+770,251,163,37,"打开截图库","photo",()=>{Directory.CreateDirectory(Organizer.Pictures);OpenFile(Organizer.Pictures);});
        Box(surface,X,377,CW,385,Card,17,Line);
        Txt(surface,"游戏档案",X+24,396,17,Ink,true);
        if(data.Library.Count==0){Empty(surface,X,475,CW,"photo","还没有登记游戏","先从「发现游戏」启用自动记录。");return;}
        int pages=(data.Library.Count+RowsPerPage-1)/RowsPerPage;
        archivePage=Math.Max(0,Math.Min(archivePage,pages-1));
        if(pages>1){
            Txt(surface,"第 "+(archivePage+1)+" / "+pages+" 页",X+535,397,14,Dim,false,200,TextAlignment.Right);
            if(archivePage>0)Btn(surface,X+754,389,79,36,"上一页",null,()=>{archivePage--;Go(6);});
            if(archivePage+1<pages)Btn(surface,X+845,389,82,36,"下一页",null,()=>{archivePage++;Go(6);});
        }
        var visible=data.Library.Skip(archivePage*RowsPerPage).Take(RowsPerPage).ToList();
        list=new ScrollViewer{Width=CW-15,Height=309,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled};
        var panel=new Canvas{Width=CW-35,VerticalAlignment=VerticalAlignment.Top,Height=visible.Count*63};int idx=0;
        foreach(var game in visible){
            var g=game;int y=idx++*63;Box(panel,23,y,893,1,Line);
            Txt(panel,g.Display,23,y+20,15,Ink,true,276).ToolTip=g.Display;
            Txt(panel,"截图 "+g.Shots+"    ·    "+SaveSummary(g),315,y+8,14,Ink,false,323);
            Txt(panel,SaveReason(g),315,y+33,12,g.Protected>0?Mint:Dim,false,323);
            Btn(panel,648,y+13,125,38,"管理来源",null,()=>GameInfo(g));
            Btn(panel,786,y+13,125,38,"查看与恢复",null,()=>Gallery(g));
        }
        list.Content=panel;Add(surface,list,X,439);if(offset>0)list.ScrollToVerticalOffset(offset);
    }
    void Guide(){
        Box(surface,X,111,CW,651,Card,16,Line);
        var view=new ScrollViewer{Width=CW-14,Height=627,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled};
        var p=new StackPanel{Margin=new Thickness(26,16,31,18)};view.Content=p;
        string[][] info={
            new[]{"0.5   ·   自动补全资料","从左侧「资料与进度 → 资料设置」开启。已确认的 Steam 游戏按编号查询，勾选名称搜索可为其他游戏找资料。同名匹配不会授予游戏所有权，识别错误可进「成就与进度 → 重新匹配」。中文名来自商店或 Wikidata，个人修改优先。"},
            new[]{"成就和进度怎样看？","开启本机读取，在作品档案点击「成就与进度」。按 Steam 账号分开展示解锁数量、缓存中的成就名和目标数值。找不到时可在 Steam 打开成就页，再点刷新。星露谷物语和蔚蓝支持部分明文存档，其他游戏不猜测章节。成就解锁率与剧情进度分开。"},
            new[]{"作品整理   ·   个人封面与别名","「游戏库」支持搜索名称、原名与别名，按最近游玩、名称或时长排序。点「查看档案 → 编辑作品」选择自己的封面、别名和收藏。优先显示自选封面，其次显示商店或本机封面，缺少时保留像素风景。更名会随档案导出，个人封面、分类和笔记保留在电脑。"},
            new[]{"移动游戏或认错本体怎么办？","先暂停记录。在「游戏库 → 查看档案 → 来源与诊断」选择重新定位、追加安装或纠正归属。原观察和商品身份保留。变更 EXE 不会挪动存档目录，请核对原来源。发现页也可把新找到的程序关联到已有作品。"},
            new[]{"回顾、看图和恢复","点击最近游玩或「游玩记录 → 本次回顾」查看时间证据和素材。可写备注或从七日趋势排除测试场次。截图可以放大，录像通过系统播放器打开。无时间证据的素材可在待整理里批量关联。存档详情支持收藏和备注，恢复预览逐项校验版本，列出与上一版本的差异。"},
            new[]{"自动交换和整机迁移","在「导出到手机」选择交换文件夹和范围，运行时每分钟检查。手机选择同一云盘目录，检查并确认接收。发布到目录不等于手机已收到。迁移前暂停，在「设置 → 备份与迁移」生成包含个人资料的校验副本。"},
            new[]{"01   打开后怎么开始？","进入「发现游戏」，扫描结果会显示 Steam、Epic、Xbox、Amazon 和 GOG 的本地安装项。选择「启用自动记录」，确认范围并应用。可靠项目批量登记。若有多个程序，请在「待确认」选择实际游戏本体。以后照常从平台、快捷方式或游戏本体启动。"},
            new[]{"02   没有找到平台怎么办？","点「添加目录」，粘贴 Steam 客户端或 SteamLibrary 路径、Epic 清单或游戏文件夹、XboxGames、Amazon Games 等。也可以选择游戏总目录。路径保存在本机，重扫时复用。不要选择盘符根目录。独立游戏还可以点「单独 EXE」。受保护的目录不会强行读取。"},
            new[]{"03   游戏名、版本和游玩时长在哪里？","打开「游戏库 → 查看档案」。自动读取清单提供的名称、平台、商品 ID、可用版本和 EXE 信息。Steam 本地账号历史需单独授权。历史累计和本机观察时长绝不相加。不同账号分开列出，不能读取的资料保留为未知。暂停会结束本次观察，恢复时创建新的场次。"},
            new[]{"04   我截的图和录像存在哪里？","在「管理自动化」开启自动归档。Steam 使用 F12，启用 Steam 本地历史后可按游戏编号归档原图。Game Bar 用 Win + Alt + Print Screen 截图，用 Win + Alt + R 录制。成品通常在「视频 → 捕获」。专属目录可自动接入。在读取范围启用收件箱后，去「截图与存档 → 素材收件箱」浏览混合目录，确认作品后归档。专用分段录像需先由平台导出成片。"},
            new[]{"05   用 PlayLog 截图","开启 Alt + F10 后，在已登记的游戏窗口前台按下快捷键，PNG 原件放在「图片 → PlayLog → Highlights → 游戏编号」。仅按键时截取可见客户区，可能包含遮挡物。独占全屏可能黑屏，可改用系统截图。PlayLog 不持续录屏、不采集声音。归档对象经校验后可在「截图与存档 → 查看与恢复」另存。"},
            new[]{"06   存档如何备份？","开启自动归档后，识别游戏目录下的 Saved、SaveGames、Saves 等常见位置。例如《黑神话：悟空》会查找 b1 → Saved → SaveGames。记录器运行时约每 15 秒检查，游戏退出且文件稳定后生成新版本。已卸载游戏可按专属规则查找存档。找不到时，在游戏详情补充专属目录或指定存档文件。恢复前退出游戏并暂停记录，恢复只写入新目录。"},
            new[]{"07   传到 iPhone","游戏结束后等约 3–5 秒，确认记录已结束。选择「导出到手机」，将 ZIP 放到自己 iPhone 的「文件」。在含 PC 游戏档案入口的 PlayLog 里打开「我的 → 同步与备份 → PC 游戏档案」，预览并导入。默认包只含记录和索引。选择附带原件时请留意隐私与体积。"},
            new[]{"08   后台运行、数据和卸载","关闭窗口会在记录或自动模式下收至托盘，双击图标恢复。右键可完全退出，也可在「设置」底部退出。故障可查看数据目录中 logs 下的 events.log。本机档案在 %LOCALAPPDATA%\\PlayLogAgent，独立运行组件在 %LOCALAPPDATA%\\PlayLogRuntime。换电脑时请先关闭自启动，退出程序，另备份完整档案。不要直接同步运行中的数据库。要清理时保留档案，只移除 EXE 和已退出的运行缓存。"}
        };
        foreach(var pair in info){Label(p,pair[0],18,Mint,true);Label(p,pair[1]+"\n",15,Ink);}
        Actions(p,Act("打开数据目录",Folder),Act("进阶使用说明",()=>OpenFile(IOPath.Combine(Agent.Bin,"USAGE.txt"))),Act("第三方声明",()=>OpenFile(IOPath.Combine(Agent.Bin,"THIRD-PARTY.txt"))));
        Add(surface,view,X+4,121);
    }
}
