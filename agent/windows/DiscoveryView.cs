using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;
using System.Linq;
using System.Threading.Tasks;
using System.IO;
using Microsoft.Win32;
using Forms=System.Windows.Forms;
using System.Diagnostics;

public partial class Dashboard {
    Catalog catalog=new Catalog();
    Preferences prefs=new Preferences();
    DateTime nextScan=DateTime.MaxValue, scannedAt;
    bool scanning;
    string filter="";
    string BuildLabel(Item game){
        string label;
        if(game.Build!="")return game.Build;
        if(prefs.Versions.TryGetValue(game.Id,out label))return label;
        return "版本未知";
    }
    static string SourceName(Item game){return game.Source=="Local"?"本地":game.Source;}
    async void ScanNow(bool first=false){
        if(!initialized||working||scanning||preview||IsEnabled==false)return;
        scanning=true;error="";Draw();
        try{
            bool hadGames=data.Library.Any(g=>g.Enabled);
            var local=prefs.Copy();
            var result=await Task.Run(()=>Organizer.Run(local,true));
            prefs=local;prefs.Save();catalog=result;covers.Clear();images.Clear();scannedAt=DateTime.Now;
            data=await Task.Run(()=>Agent.Read());
            if((first||!hadGames)&&(prefs.Approved||prefs.Resume)&&!prefs.Paused&&data.Library.Any(g=>g.Enabled)&&!Agent.Recording&&!Agent.Held("tray.lock")){
                await Agent.SetRecording(true);
                data=await Task.Run(()=>Agent.Read());
            }
        }catch(Exception ex){error="扫描失败 · "+ex.Message;}
        finally{scanning=false;nextScan=DateTime.UtcNow.AddSeconds(catalog.MoreMedia?30:600);checkFacts=0;Draw();Pump();}
    }
    Window Popup(string title,double width,double height,out StackPanel panel){
        var w=new Window{Title="PlayLog   ·   "+title,Owner=this,ShowInTaskbar=false,Width=width,Height=Math.Min(height,SystemParameters.WorkArea.Height-20),MaxWidth=SystemParameters.WorkArea.Width-20,WindowStartupLocation=WindowStartupLocation.CenterOwner,Background=B(Bg),Foreground=B(Ink),ResizeMode=ResizeMode.CanResize,FontFamily=Body};
        panel=new StackPanel{Margin=new Thickness(26,23,26,25)};
        w.Content=new ScrollViewer{Content=panel,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled};
        Label(panel,title,23,Ink,true);
        return w;
    }
    static TextBlock Label(Panel panel,string s,double size=14,string color=Dim,bool bold=false){
        var t=new TextBlock{Text=s,FontSize=size,Foreground=B(color),FontFamily=bold?Bold:Body,FontWeight=bold?FontWeights.SemiBold:FontWeights.Normal,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,12),LineHeight=size*1.55};panel.Children.Add(t);return t;
    }
    static CheckBox Option(Panel p,string s,bool value){
        var c=new CheckBox{Content=new TextBlock{Text=s,TextWrapping=TextWrapping.Wrap,Foreground=B(Ink),MaxWidth=485,FontSize=14},IsChecked=value,VerticalContentAlignment=VerticalAlignment.Center,Margin=new Thickness(0,7,0,12)};
        p.Children.Add(c);return c;
    }
    void Actions(Panel panel,params Tuple<string,Action>[] buttons){
        var wrap=new WrapPanel{Margin=new Thickness(0,7,0,6)};
        foreach(var command in buttons){
            double w=Math.Max(108,command.Item1.Length*16+34);
            var c=new Canvas{Width=w+10,Height=48};
            Btn(c,0,0,w,38,command.Item1,null,command.Item2,wrap.Children.Count==0);
            wrap.Children.Add(c);
        }
        panel.Children.Add(wrap);
    }
    static Tuple<string,Action> Act(string label,Action command){return Tuple.Create(label,command);}
    string PickDirectory(string title,string tip,bool exeAllowed=false) {
        StackPanel panel;var w=Popup(title,680,367,out panel);
        Label(panel,tip);
        var box=new TextBox{Background=B(Card),Foreground=B(Ink),CaretBrush=B(Mint),Height=44,FontSize=15,VerticalContentAlignment=VerticalAlignment.Center,Padding=new Thickness(11,2,10,2),BorderBrush=B("#455067")};
        panel.Children.Add(box);
        var warning=Label(panel,exeAllowed?"只读取所选本地目录及平台清单指向的游戏库。":"请选择独立的本地目录。盘符根目录、受保护或重定向目录不可用。",13,Dim);
        string value=null;
        Action accept=()=>{
            string p=Libraries.Folder(box.Text);
            if(p==""||!exeAllowed&&File.Exists(Libraries.Clean(box.Text))){warning.Text="目录不存在、过于宽泛或有重定向。请指定具体的本地文件夹。";warning.Foreground=B("#FFCC91");return;}
            value=p;w.DialogResult=true;
        };
        Actions(panel,Act("使用此目录",accept),Act("选择文件夹",()=>{
            using(var dialog=new Forms.FolderBrowserDialog{Description=title,ShowNewFolderButton=!exeAllowed})if(dialog.ShowDialog()==Forms.DialogResult.OK)box.Text=dialog.SelectedPath;
        }),Act("取消",()=>w.Close()));
        box.KeyDown+=(o,e)=>{if(e.Key==System.Windows.Input.Key.Enter)accept();};
        w.Loaded+=(o,e)=>box.Focus();w.ShowDialog();return value;
    }
    void AddFolder(){
        if(scanning||working||!initialized)return;
        string dir=PickDirectory("添加平台或游戏目录","粘贴本机目录、file:/// 链接或客户端 EXE 路径。可以选 Steam、steamapps、SteamLibrary、Epic 清单目录、XboxGames 或自己的游戏总目录。",true);
        if(dir==null)return;
        if(!prefs.Roots.Contains(dir,StringComparer.OrdinalIgnoreCase)){
            if(prefs.Roots.Count>=64){MessageBox.Show("自定义目录已达到 64 个，请先移除无效目录。");return;}
            prefs.Roots.Add(dir);prefs.Save();
        }
        filter="";ScanNow();
    }
    void Scope(){
        StackPanel p;var w=Popup("扫描位置与提示",745,648,out p);
        Label(p,"已定位的位置",16,Mint,true);
        foreach(var found in catalog.Located){
            Label(p,found.Key+"    "+found.Value.Count+" 处",15,Ink,true);
            foreach(string path in found.Value.Take(6))Label(p,path,13);
        }
        if(catalog.Located.Count==0)Label(p,"暂未定位到平台目录。可在发现页添加平台目录或整个游戏库。");
        if(prefs.Roots.Count>0)Label(p,"自定义目录",16,Mint,true);
        foreach(var dir in prefs.Roots.ToList()){
            Label(p,dir,13);var selected=dir;
            Actions(p,Act("移除目录",()=>{if(scanning||working)return;if(Ask("不再扫描此自定义目录？已登记的游戏和归档来源保留，可分别停用。")){prefs.Roots.Remove(selected);prefs.Save();w.Close();ScanNow();}}));
        }
        Label(p,"扫描提示",16,Mint,true);
        if(catalog.Issues.Count==0)Label(p,"未发现读取错误。");
        foreach(var s in catalog.Issues)Label(p,s,13);
        w.ShowDialog();
    }
    void Configure(){
        if(scanning||working){MessageBox.Show(this,"请等当前扫描或操作结束后再修改设置。");return;}
        StackPanel p;var w=Popup("自动记录与归档",645,681,out p);
        Label(p,"游戏记录保存在本机。平台历史单独保存，联网资料可以独立开关。");
        var auto=Option(p,"打开时和每 10 分钟重扫平台与自定义目录",prefs.Auto);
        var approve=Option(p,"自动登记可确定本体的平台游戏，启动时开启记录",prefs.Approved||!prefs.Configured);
        Label(p,"只采用明确的安装清单和可验证的本体。重名、多本体、普通文件夹和非商店快捷方式仍需确认。",13);
        var history=Option(p,"读取本机 Steam 各账号的游戏时长、快捷方式和截图索引",prefs.History);
        var media=Option(p,"自动备份已识别的游戏截图、成品录像和常见存档目录",prefs.Media);
        Label(p,"归档只复制原件。Steam 截图需要同时打开上面两项。包括已登记游戏的专属目录。Game Bar 素材由你在收件箱确认归属。停用自动归档时请先暂停记录。",13);
        var residual=Option(p,"在文档及应用数据内按专属规则查找卸载游戏的存档并备份",prefs.Residual);
        var inbox=Option(p,"索引 Game Bar 和未识别的 Steam 素材，允许本机缓存缩略图",prefs.Inbox);
        Label(p,"这两项需开启自动归档。Steam 资料仍需授权历史读取。仅有存档、截图或平台历史也可建档，不生成场次。",13);
        var hot=Option(p,"启用 Alt + F10 截取当前已登记游戏窗口并归档 PNG",prefs.Hotkey);
        Label(p,"仅在自己按键时截取前台游戏的可见客户区。请移开遮挡窗口，独占全屏或受保护内容可能无法截取。",13);
        Label(p,"游戏资料与进度",17,Mint,true);
        var online=Option(p,"联网按商品编号补全 Steam 封面、中文名、简介、厂商和发行日期",prefs.Online);
        var names=Option(p,"联网时也向 Steam 发送其他已登记游戏的名称和必要的 EXE 产品名来寻找匹配",prefs.NameLookup);
        var progress=Option(p,"本机读取 Steam 各账号成就缓存和支持的游戏存档进度",prefs.ReadProgress);
        Label(p,"联网查询使用 Steam 商店和图片服务器，缺少中文名时按商品编号查询 Wikidata。进度从 Steam 本机资料、星露谷物语与蔚蓝标准存档和已授权的专属存档目录中只读。不会上传存档、截图和账号。",13);
        Actions(p,Act("应用并扫描",()=>{
            if(Agent.Recording&&((prefs.Media&&media.IsChecked!=true)||(prefs.History&&history.IsChecked!=true&&prefs.Media))){
                MessageBox.Show(w,"请先在概览页暂停记录，再关闭现有自动归档来源。");return;
            }
            var changed=prefs.Copy();
            changed.Online=online.IsChecked==true;changed.NameLookup=names.IsChecked==true;changed.ReadProgress=progress.IsChecked==true;
            if((residual.IsChecked==true||inbox.IsChecked==true)&&media.IsChecked!=true){MessageBox.Show(w,"查找残留存档或索引收件箱需要自动归档。关闭归档时请同时取消这两项。");return;}
            changed.Residual=residual.IsChecked==true;changed.Inbox=inbox.IsChecked==true;
            changed.ScopeVersion=4;changed.Configured=true;changed.Approved=approve.IsChecked==true;changed.History=history.IsChecked==true;
            changed.Auto=auto.IsChecked==true;changed.Media=media.IsChecked==true;changed.Hotkey=hot.IsChecked==true;
            bool begin=changed.Approved&&!prefs.Approved;
            if(begin)changed.Paused=false;
            w.Close();ApplyOptions(changed,begin);
        }),Act("取消",()=>w.Close()));w.ShowDialog();
    }
    async void ApplyOptions(Preferences next,bool begin){
        if(working||scanning)return;
        working=true;Draw();
        try{
            if(prefs.Media!=next.Media||prefs.History!=next.History||prefs.Residual!=next.Residual){
                var sources=Agent.WatchList().Where(src=>prefs.Managed.Contains(src.Id)).ToList();
                foreach(var source in sources){
                    bool enable=next.Media&&(source.Kind!="steam"||next.History)&&(!prefs.TraceSources.Contains(source.Id)||next.Residual);
                    if(enable==source.Enabled)continue;
                    if(Agent.Recording)throw new Exception("请先暂停，再重新启用或关闭已管理的来源。");
                    await Agent.Cli(enable?"capture-enable":"capture-disable","--source",source.Id);
                }
            }
            next.Save();prefs=next;RestartExtras();SetHotkey();
        }catch(Exception e){Fail(e);working=false;Draw();return;}
        working=false;page=5;filter="";ScanNow(begin);
    }
    void BindChoice(Detection game) {
        if(working||scanning)return;
        StackPanel p;var w=Popup(game.Title,752,576,out p);
        Label(p,game.Name+"    ·    "+game.BuildText+"    ·    "+(game.Product==""?"无商品编号":game.Product),14,Mint);
        Label(p,game.Root,13);
        if(game.Note!="")Label(p,game.Note,14,Ink);
        if(game.Reason!="")Label(p,game.Reason,14,"#F2C483");
        if(!string.IsNullOrWhiteSpace(game.Publisher))Label(p,"文件公司信息    "+game.Publisher,13);
        Label(p,"选择实际游戏本体。不会启动游戏、修改平台所有权或自动读取成就。",14);
        foreach(var path in game.Choices){
            string target=path;Label(p,target,13,Ink,true);
            Actions(p,Act("确认此程序",()=>{
                if(!Ask("只记录这个路径对应的游戏进程？\n\n"+target))return;
                w.Close();Job(async delegate{
                    await Agent.Bind(game,target);
                    if(game.Note!="")prefs.Details[game.GameId]=game.Note;
                    if(game.BuildText!="版本未知")prefs.Versions[game.GameId]=game.BuildText;
                    prefs.Paused=false;prefs.Resume=true;prefs.Save();
                    if(prefs.Media){await Task.Run(()=>Organizer.Media(catalog,prefs,true));prefs.Save();}
                    await Agent.SetRecording(true);Tell("游戏已登记，照常启动即可。");
                });
            }),Act("关联已有作品",()=>{
                var chosen=ChooseWork();if(chosen==null)return;
                if(!Ask("把这个程序关联到「"+chosen.Title+"」？\\n"+target+"\\n旧场次和已有作品资料保持不变。"))return;
                w.Close();Job(async delegate{
                    await Agent.Bind(game,target,chosen.Id);
                    prefs.Paused=false;prefs.Resume=true;prefs.Save();
                    if(prefs.Media){await Task.Run(()=>Organizer.Media(catalog,prefs,true));prefs.Save();}
                    await Agent.SetRecording(true);Tell("程序已关联到该作品。");
                });
            }));
        }
        if(game.Choices.Count==0){Label(p,"未发现可读取的程序，可选择解锁访问权限后重扫，或手动选游戏本体。");Actions(p,Act("单独选择 EXE",()=>{w.Close();Choose();}));}
        w.ShowDialog();
    }
    void DiscoverPage(){
        string[] platforms={"全部","Steam","Epic","Xbox","Amazon","GOG","待确认"};
        double left=X;
        foreach(string platform in platforms){
            var item=platform;
            bool current=(platform=="全部"?filter=="":filter==platform);
            int count=catalog.Games.Count(g=>Matches(g,platform));
            double wide=platform=="Amazon"?135:platform=="待确认"?125:108;
            var control=Click(surface,left,110,wide,40,item,current?"#203E3D":Card,"#2B3B4C",()=>{filter=item=="全部"?"":item;discoveryPage=0;Go(5);},9,current?"#33766E":Line);
            var body=new Canvas();control.Child=body;
            Txt(body,platform+"  "+count,0,8,14,current?Mint:Dim,true,wide-2,TextAlignment.Center);left+=wide+9;
        }
        Box(surface,X,168,CW,112,Card,15,Line);
        Icon(surface,"scan",X+22,192,25,Mint);
        int fresh=catalog.Games.Count(g=>g.Reliable&&!g.Bound);
        string headline=scanning?"正在扫描平台和游戏目录…":catalog.Games.Count==0?"暂未发现可读取的游戏":catalog.Games.Count+" 个安装项   ·   "+catalog.Games.Count(g=>g.Bound)+" 个已登记   ·   "+fresh+" 个可自动登记";
        Txt(surface,headline,X+60,188,17,Ink,true,570);
        string status=scannedAt==default(DateTime)?"检查注册表、运行中的客户端和游戏库":scannedAt.ToString("HH:mm")+" 已扫描    ·    "+(prefs.Approved?"自动登记开启":"自动登记关闭")+"    ·    "+(prefs.Auto?"每 10 分钟复扫":"仅手动复扫")+"    ·    "+catalog.Issues.Count+" 条提示";
        Txt(surface,status,X+24,232,13,Dim,false,580);
        Btn(surface,X+637,203,130,42,"位置与提示",null,Scope);
        Btn(surface,X+780,203,158,42,prefs.Approved?"管理自动化":"启用自动记录",null,Configure,true);
        Box(surface,X,299,CW,463,Card,16,Line);
        Txt(surface,"游戏与实际程序",X+24,317,13,Dim,true);Txt(surface,"来源与版本",X+393,317,13,Dim,true);Txt(surface,"识别状态",X+635,317,13,Dim,true);
        Box(surface,X+22,353,CW-44,1,Line);
        var shown=catalog.Games.Where(g=>Matches(g,filter)).OrderBy(g=>g.Bound).ToList();
        if(shown.Count==0){Empty(surface,X,438,CW,"scan",scanning?"正在查找游戏":"这里还没有安装项","可以添加平台文件夹或整个游戏库。独立游戏可以直接选择 EXE。");return;}
        int start=Math.Min(discoveryPage*60,((shown.Count-1)/60)*60);
        if(shown.Count>60){
            Btn(surface,X+755,305,71,37,"上一页",null,()=>{discoveryPage=Math.Max(0,start/60-1);offset=0;list=null;Draw();});
            Btn(surface,X+835,305,81,37,"下一页",null,()=>{discoveryPage=Math.Min((shown.Count-1)/60,start/60+1);offset=0;list=null;Draw();});
        }
        list=new ScrollViewer{Width=CW-10,Height=392,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled};
        var canvas=new Canvas{Width=CW-34,VerticalAlignment=VerticalAlignment.Top,Height=Math.Min(60,shown.Count-start)*78};
        int n=0;
        foreach(var entry in shown.Skip(start).Take(60)){
            var g=entry;int y=78*n;
            if(n>0)Box(canvas,24,y,885,1,Line);
            Tile(canvas,23,y+16,46,n%5,data.Library.FirstOrDefault(x=>x.Id==g.GameId),g.Provider=="Steam"?g.Product:"");
            Txt(canvas,g.Title,84,y+13,15,Ink,true,294).ToolTip=g.Title;
            Txt(canvas,g.Target==""?"本体不可用":Path.GetFileName(g.Target),84,y+41,12,Dim,false,293).ToolTip=g.Target;
            Txt(canvas,g.Name,393,y+14,14,Ink,true,224);
            Txt(canvas,g.BuildText,393,y+41,12,Dim,false,224).ToolTip=g.BuildText;
            string note=g.Bound?"已登记":g.Reliable?"可靠待登记":"待确认";
            Txt(canvas,note,635,y+27,14,g.Bound?Mint:g.Reliable?"#AEBFFF":"#F2C483",true,140).ToolTip=g.Reason;
            Btn(canvas,792,y+19,118,39,g.Bound?"查看档案":g.Choices.Count>1?"选择本体":"查看详情",null,()=>{
                if(!g.Bound)BindChoice(g);else{var game=data.Library.FirstOrDefault(a=>a.Id==g.GameId);if(game!=null)GameInfo(game);}
            });
            n++;
        }
        list.Content=canvas;Add(surface,list,X,357);if(offset>0)list.ScrollToVerticalOffset(offset);
    }
    int discoveryPage;
    static bool Matches(Detection g,string platform){
        return platform==""||platform=="全部"||platform=="待确认"&&!g.Bound||g.Provider==platform||platform=="Steam"&&g.Provider=="SteamShortcut";
    }
}
