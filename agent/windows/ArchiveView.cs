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
    void GameInfo(Item g){
        StackPanel p;var w=Popup(g.Title,755,725,out p);
        Label(p,SourceName(g)+"   ·   "+BuildLabel(g)+"   ·   "+(g.Enabled?"启用记录":"已停用"),14,Mint,true);
        string note;if(prefs.Details.TryGetValue(g.Id,out note))Label(p,note,14,Ink);
        if(g.Products.Count>0)Label(p,"商品编号    "+string.Join("    ",g.Products),14);
        Label(p,"本机已结束场次    "+g.Count+" 场        观察运行    "+TimeCode(g.Total),16,Ink,true);
        Label(p,g.History.Count==0?"平台累计    暂无可验证的历史数据":"Steam 历史累计（各本地档案独立）    "+string.Join("    /    ",g.History.Select(m=>(m/60)+" 小时 "+(m%60)+" 分")),14);
        Label(p,"平台累计与本机观察值分别保存。Steam Build 是构建编号，不能用于判断游戏进度。",13);
        foreach(var e in g.Paths.Take(8)){
            Label(p,e,13,Ink);
            try{
                if(Libraries.Clean(e)!=""){
                    var info=FileVersionInfo.GetVersionInfo(e);
                    string file=info.ProductVersion??info.FileVersion??"";
                    if(file!=""||!string.IsNullOrEmpty(info.CompanyName))Label(p,"EXE 自报信息    "+file+"   "+info.CompanyName,13);
                }
            }catch{}
        }
        Label(p,"截图 "+g.Shots+"    ·    录像 "+g.Videos+"    ·    存档版本 "+g.Saves,16,Mint,true);
        Actions(p,Act("查看与恢复",()=>{w.Close();Objects(g);}),Act(g.Enabled?"停用记录":"启用记录",()=>{w.Close();Enable(g);}),Act("打开游戏目录",()=>{if(g.Paths.Count>0&&Libraries.Clean(g.Paths[0])!="")OpenFile(IOPath.GetDirectoryName(g.Paths[0]));}));
        Label(p,"补充来源",16,Ink,true);
        Label(p,"选择只属于这款游戏的目录，或在混合目录内选择指定文件。后续会自动检查变化。",13);
        Actions(p,Act("截图目录",()=>{w.Close();AddWatch(g,"screenshot");}),Act("录像目录",()=>{w.Close();AddWatch(g,"recording");}),Act("存档目录",()=>{w.Close();AddWatch(g,"save");}),Act("选已有文件",()=>{w.Close();AddWatch(g,"file");}));
        Label(p,"已检测到的共享 Steam 截图按平台编号自动匹配。无法确认的内容保留在原目录。",13);
        w.ShowDialog();
    }
    void AddWatch(Item g,string kind){
        string dir="",file="";
        if(kind=="file"){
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
    void Objects(Item g){
        StackPanel p;var w=Popup(g.Title+"  ·  已归档",802,712,out p);
        List<SavedObject> objects;
        try{objects=Agent.Archive(g.Id);}catch(Exception ex){Fail(ex);return;}
        Label(p,"显示最近 300 项。存档只复制到新文件夹，不替换游戏目录中的任何文件。");
        if(objects.Count==0)Label(p,"尚无备份。请检查来源授权、等待文件写入完成。存档需在游戏退出后才会备份。",15,Ink);
        foreach(var item in objects){
            var entry=item;
            string type=entry.Kind=="save"?"存档版本  ·  "+entry.Count+" 个文件":entry.Kind=="recording"?"录像":"截图";
            Label(p,type+"    "+entry.When.ToString("yyyy-MM-dd HH:mm")+"    "+(entry.Bytes/(1024.0*1024)).ToString("0.00")+" MiB",14,Ink,true);
            Actions(p,Act(entry.Kind=="save"?"恢复至新目录":"另存原件",()=>{
                if(entry.Kind=="save"){
                    string parent=PickDirectory("选择恢复位置","请先退出游戏并暂停记录。PlayLog 将在这里新建一个文件夹，保留原始存档。");
                    if(parent==null)return;
                    string dest=IOPath.Combine(parent,"PlayLog-Restore-"+DateTime.Now.ToString("yyyyMMdd-HHmmss"));
                    if(Agent.Recording){MessageBox.Show(w,"请暂停记录，再恢复到新的文件夹。");return;}
                    if(!Ask("确认将选定的完整存档版本复制到以下新目录？\n"+dest))return;
                    w.Close();Job(async delegate{await Agent.Cli("restore-preview","--version",entry.Id);await Agent.Cli("restore-copy","--version",entry.Id,"--destination",dest);OpenFile(dest);});
                }else{
                    var dialog=new SaveFileDialog{Title="保存到新文件",FileName="PlayLog-"+entry.When.ToString("yyyyMMdd-HHmmss")+"."+entry.Ext,OverwritePrompt=false};
                    if(dialog.ShowDialog(w)!=true)return;
                    w.Close();Job(async delegate{await Task.Run(()=>Agent.CopyAsset(entry,dialog.FileName));Tell("已校验并保存原件");});
                }
            }));
        }
        w.ShowDialog();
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
                Label(p,entry.Label+"    ·    "+(game==null?"按平台编号关联":game.Title)+"    ·    "+(entry.Enabled?"已启用":"已停用"),14,Ink,true);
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
    void ArchivePage(){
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
        Txt(surface,"本机截图、导出原件和存档恢复都保留原文件。混合目录可在「游戏库 → 查看」选择已有文件。",X+23,319,13,Dim);
        Btn(surface,X+770,251,163,37,"打开截图库","photo",()=>{Directory.CreateDirectory(Organizer.Pictures);OpenFile(Organizer.Pictures);});
        Box(surface,X,377,CW,385,Card,17,Line);
        Txt(surface,"游戏档案",X+24,396,17,Ink,true);
        if(data.Library.Count==0){Empty(surface,X,475,CW,"photo","还没有登记游戏","先从「发现游戏」启用自动记录。");return;}
        list=new ScrollViewer{Width=CW-15,Height=309,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled};
        var panel=new Canvas{Width=CW-35,Height=data.Library.Count*63};int idx=0;
        foreach(var game in data.Library){
            var g=game;int y=idx++*63;Box(panel,23,y,893,1,Line);
            Txt(panel,g.Title,23,y+20,15,Ink,true,276).ToolTip=g.Title;
            Txt(panel,"截图 "+g.Shots+"    ·    录像 "+g.Videos+"    ·    存档 "+g.Saves,315,y+20,14,Dim,false,323);
            Btn(panel,648,y+13,125,38,"管理来源",null,()=>GameInfo(g));
            Btn(panel,786,y+13,125,38,"查看与恢复",null,()=>Objects(g));
        }
        list.Content=panel;Add(surface,list,X,439);if(offset>0)list.ScrollToVerticalOffset(offset);
    }
    void Guide(){
        Box(surface,X,111,CW,651,Card,16,Line);
        var view=new ScrollViewer{Width=CW-14,Height=627,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled};
        var p=new StackPanel{Margin=new Thickness(26,16,31,18)};view.Content=p;
        string[][] info={
            new[]{"01   打开后怎么开始？","进入「发现游戏」，扫描结果会显示 Steam、Epic、Xbox、Amazon 和 GOG 的本地安装项。选择「启用自动记录」，确认范围并应用。可靠项目批量登记。若有多个程序，请在「待确认」选择实际游戏本体。以后照常从平台、快捷方式或游戏本体启动。"},
            new[]{"02   没有找到平台怎么办？","点「添加目录」，粘贴 Steam 客户端或 SteamLibrary 路径、Epic 清单或游戏文件夹、XboxGames、Amazon Games 等。也可以选择游戏总目录。路径保存在本机，重扫时复用。不要选择盘符根目录。独立游戏还可以点「单独 EXE」。受保护的目录不会强行读取。"},
            new[]{"03   游戏名、版本和游玩时长在哪里？","打开「游戏库 → 查看」。自动读取清单提供的名称、平台、商品 ID、可用版本和 EXE 信息。Steam 本地账号历史需单独授权。历史累计和本机观察时长绝不相加。不同账号分开列出，不能读取的资料保留为未知。暂停会结束本次观察，恢复时创建新的场次。"},
            new[]{"04   我截的图和录像存在哪里？","在「管理自动化」开启自动归档。Steam 使用 F12，启用 Steam 本地历史后可按游戏编号归档原图。Game Bar 用 Win + Alt + Print Screen 截图，用 Win + Alt + R 录制。成品通常在「视频 → 捕获」。已识别的游戏专用截图、成品视频目录和可唯一匹配的捕获文件会自动接入。专用分段录像需先由平台导出成片。"},
            new[]{"05   用 PlayLog 截图","开启 Alt + F10 后，在已登记的游戏窗口前台按下快捷键，PNG 原件放在「图片 → PlayLog → 游戏编号」。仅按键时截取可见客户区，可能包含遮挡物。独占全屏可能黑屏，可改用系统截图。PlayLog 不持续录屏、不采集声音。归档对象经校验后可在「截图与存档 → 查看与恢复」另存。"},
            new[]{"06   存档如何备份？","开启自动归档后，识别游戏目录下的 Saved、SaveGames、Saves 等常见位置。例如《黑神话：悟空》会查找 b1 → Saved → SaveGames。记录器运行时约每 15 秒检查，游戏退出且文件稳定后生成新版本。找不到时，在游戏详情补充具体目录。恢复前退出游戏并暂停记录，恢复只写入新目录。"},
            new[]{"07   传到 iPhone","游戏结束后等约 3–5 秒，确认记录已结束。选择「导出到手机」，将 ZIP 放到自己 iPhone 的「文件」。在含 PC 游戏档案入口的 PlayLog 里打开「我的 → 同步与备份 → PC 游戏档案」，预览并导入。默认包只含记录和索引。选择附带原件时请留意隐私与体积。"},
            new[]{"08   后台运行、数据和卸载","关闭窗口会在记录或自动模式下收至托盘，双击图标恢复。右键可完全退出，也可在「设置」底部退出。故障可查看数据目录中 logs 下的 events.log。本机档案在 %LOCALAPPDATA%\\PlayLogAgent，独立运行组件在 %LOCALAPPDATA%\\PlayLogRuntime。换电脑时请先关闭自启动，退出程序，另备份完整档案。不要直接同步运行中的数据库。要清理时保留档案，只移除 EXE 和已退出的运行缓存。"}
        };
        foreach(var pair in info){Label(p,pair[0],18,Mint,true);Label(p,pair[1]+"\n",15,Ink);}
        Actions(p,Act("打开数据目录",Folder),Act("进阶使用说明",()=>OpenFile(IOPath.Combine(Agent.Bin,"USAGE.txt"))),Act("第三方声明",()=>OpenFile(IOPath.Combine(Agent.Bin,"THIRD-PARTY.txt"))));
        Add(surface,view,X+4,121);
    }
}
