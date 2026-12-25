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
        Remember();scanning=true;error="";Draw();
        try{
            bool hadGames=data.Library.Any(g=>g.Enabled);
            await WaitProtection();
            var local=prefs.Copy();
            var result=await Task.Run(()=>Organizer.Run(local,true));
            prefs=local;prefs.Save();catalog=result;covers.Clear();images.Clear();scannedAt=DateTime.Now;
            data=await Task.Run(()=>Agent.Read());
            if((first||!hadGames)&&(prefs.Approved||prefs.Resume)&&!prefs.Paused&&data.Library.Any(g=>g.Enabled)&&!Agent.Recording&&!Agent.Held("tray.lock")){
                await Agent.SetRecording(true);
                data=await Task.Run(()=>Agent.Read());
            }
        }catch(Exception ex){error="扫描失败 · "+ex.Message;}
        finally{scanning=false;nextScan=DateTime.UtcNow.AddSeconds(catalog.MoreMedia?30:600);checkFacts=0;Remember();Draw();Pump();if(prefs.AutoVault)PollVault();}
    }
    Window DialogOwner(){
        Window owner=this;
        while(true){
            var child=owner.OwnedWindows.Cast<Window>().LastOrDefault(x=>x.IsVisible);
            if(child==null)return owner;
            owner=child;
        }
    }
    static void EscapeLayer(Window w){
        w.KeyDown+=(o,e)=>{if(e.Key==System.Windows.Input.Key.Escape&&!e.Handled){e.Handled=true;w.Close();}};
    }
    Window Popup(string title,double width,double height,out StackPanel panel){
        var parent=DialogOwner();
        var focus=System.Windows.Input.Keyboard.FocusedElement as FrameworkElement;
        var scroll=parent.Content as ScrollViewer;
        double before=scroll==null?0:scroll.VerticalOffset;
        var w=new Window{Title="PlayLog   ·   "+title,Owner=parent,ShowInTaskbar=false,Width=width,Height=Math.Min(height,SystemParameters.WorkArea.Height-20),MaxWidth=SystemParameters.WorkArea.Width-20,WindowStartupLocation=WindowStartupLocation.CenterOwner,Background=B(Bg),Foreground=B(Ink),ResizeMode=ResizeMode.CanResize,FontFamily=Body};
        if(Resources.Contains(typeof(System.Windows.Controls.Primitives.ScrollBar)))w.Resources[typeof(System.Windows.Controls.Primitives.ScrollBar)]=Resources[typeof(System.Windows.Controls.Primitives.ScrollBar)];
        w.Icon=Brand();
        EscapeLayer(w);
        w.Closed+=delegate{
            parent.Dispatcher.BeginInvoke(new Action(()=>{
                if(!parent.IsVisible||!parent.IsEnabled)return;
                if(focus!=null&&focus.IsVisible&&Window.GetWindow(focus)==parent)focus.Focus();
                if(scroll!=null)scroll.ScrollToVerticalOffset(before);
            }),System.Windows.Threading.DispatcherPriority.Input);
        };
        panel=new StackPanel{Margin=new Thickness(26,23,26,25)};
        w.Content=new ScrollViewer{Content=panel,Background=B(Bg),VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled};
        Label(panel,title,23,Ink,true);
        return w;
    }
    static TextBlock Label(Panel panel,string s,double size=14,string color=Dim,bool bold=false){
        var t=new TextBlock{Text=s,FontSize=size,Foreground=B(color),FontFamily=bold?Bold:Body,FontWeight=bold?FontWeights.SemiBold:FontWeights.Normal,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,12),LineHeight=size*1.55};panel.Children.Add(t);return t;
    }
    static CheckBox Option(Panel p,string s,bool value){
        var c=new CheckBox{Content=new TextBlock{Text=s,TextWrapping=TextWrapping.Wrap,Foreground=B(Ink),MaxWidth=485,FontSize=14},IsChecked=value,VerticalContentAlignment=VerticalAlignment.Center,Margin=new Thickness(0,7,0,12)};
        c.Checked+=delegate{((TextBlock)c.Content).Foreground=B(Mint);};
        c.Unchecked+=delegate{((TextBlock)c.Content).Foreground=B(Ink);};
        if(value)((TextBlock)c.Content).Foreground=B(Mint);
        p.Children.Add(c);return c;
    }
    void Actions(Panel panel,params Tuple<string,Action>[] buttons){
        var wrap=new WrapPanel{Margin=new Thickness(0,7,0,6)};
        foreach(var command in buttons){
            double w=Math.Max(108,command.Item1.Length*16+34);
            var c=new Canvas{Width=w+10,Height=48};
            Btn(c,0,0,w,38,command.Item1,null,command.Item2,false);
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
        if(prefs.MediaRoots.Count>0)Label(p,"收件箱目录",16,Mint,true);
        foreach(var path in prefs.MediaRoots.ToArray()){
            Label(p,path,13);
            Actions(p,Act("停止索引",()=>{if(scanning||working)return;prefs.MediaRoots.Remove(path);prefs.Save();w.Close();ScanNow();}));
        }
        Label(p,"扫描提示",16,Mint,true);
        if(catalog.Issues.Count==0)Label(p,"未发现读取错误。");
        foreach(var s in catalog.Issues)Label(p,s,13);
        w.ShowDialog();
    }
    void Configure(){
        if(scanning||working){MessageBox.Show(this,"请等当前扫描或操作结束后再修改设置。");return;}
        StackPanel p;var w=Popup("自动记录与归档",645,681,out p);
        Label(p,"原来的选择会保留。读取 Steam 历史会建立无安装档案，启用归档后按编号复制旧截图，请预留磁盘空间。联网补全单独选择。");
        Label(p,"本机发现与记录",17,Mint,true);
        var auto=Option(p,"打开时和每 10 分钟重扫平台与自定义目录",prefs.Auto);
        var approve=Option(p,"自动登记可确定本体的平台游戏，启动时开启记录",prefs.Approved||!prefs.Configured);
        Label(p,"只采用明确的安装清单和可验证的本体。重名、多本体、普通文件夹和非商店快捷方式仍需确认。",13);
        Label(p,"本机历史与文件",17,Mint,true);
        var history=Option(p,"读取本机 Steam 各账号的游戏时长、快捷方式和截图索引",prefs.History);
        var media=Option(p,"自动备份已识别的游戏截图、成品录像和常见存档目录",prefs.Media);
        Label(p,"归档只复制原件。Steam 截图需要同时打开上面两项。包括已登记游戏的专属目录。Game Bar 素材由你在收件箱确认归属。停用自动归档时请先暂停记录。",13);
        var storeApps=Option(p,"枚举当前用户 Microsoft Store 应用入口，在设置中确认游戏",prefs.StoreApps);
        Label(p,"存档保护",17,Mint,true);
        var native=Option(p,"Ludusavi 自动整理 · 首次、每 6 小时与退出后备份（按受管配置）",prefs.AutoVault);
        var library=Option(p,"整库检查 · 商品规则、系统文档、Saved Games、LocalLow、ProgramData 及专属存档目录",prefs.ExtendedSaves);
        Label(p,"开启后按作品查找。允许历史时同时检查各 Steam 用户的商品 remote。开启自动归档后保护可信文件组，暂停计时仍会收尾。关闭前请先暂停。",13);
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
            changed.AutoVault=native.IsChecked==true;
            changed.ExtendedSaves=library.IsChecked==true;changed.StoreApps=storeApps.IsChecked==true;changed.Residual=residual.IsChecked==true;changed.Inbox=inbox.IsChecked==true;
            changed.ScopeVersion=4;changed.Configured=true;changed.Approved=approve.IsChecked==true;changed.History=history.IsChecked==true;
            changed.Auto=auto.IsChecked==true;changed.Media=media.IsChecked==true;changed.Hotkey=hot.IsChecked==true;
            bool begin=changed.Approved&&!prefs.Approved;
            if(begin)changed.Paused=false;
            w.Close();ApplyOptions(changed,begin);
        }),Act("取消",()=>w.Close()));w.ShowDialog();
    }
    async void ApplyOptions(Preferences next,bool begin,string summary=null){
        if(working||scanning)return;
        working=true;Draw();
        var switched=new List<Watch>();bool committed=false,stopped=false;
        try{
            await WaitProtection();
            if(next.AutoVault&&!prefs.AutoVault){
                if(!VaultReady())throw new IOException(vaultNote);
                vault.Settings.NextReview=0;vault.Persist();vaultNext=DateTime.MinValue;
            }
            if(summary!=null&&!begin&&Agent.Recording&&(next.Paused||prefs.Resume&&!next.Resume||prefs.Approved&&!next.Approved)){await Agent.SetRecording(false);stopped=true;}
            if(prefs.ExtendedSaves!=next.ExtendedSaves||prefs.Media!=next.Media||prefs.History!=next.History||prefs.Residual!=next.Residual){
                var sources=Agent.WatchList().Where(src=>prefs.Managed.Contains(src.Id)).ToList();
                foreach(var source in sources){
                    bool userSource=prefs.GroupSources.Contains(source.Id)&&source.Root.IndexOf(@"\userdata\",StringComparison.OrdinalIgnoreCase)>=0;
                    bool enable=next.Media&&(!prefs.GroupSources.Contains(source.Id)||next.ExtendedSaves)&&(!userSource||next.History)&&(source.Kind!="steam"||next.History)&&(!prefs.TraceSources.Contains(source.Id)||next.Residual);
                    if(enable==source.Enabled)continue;
                    if(Agent.Recording)throw new Exception("请先暂停，再重新启用或关闭已管理的来源。");
                    await Agent.Cli(enable?"capture-enable":"capture-disable","--source",source.Id);
                    switched.Add(source);
                }
            }
            if(summary!=null)next.LastQuickResult=DateTime.Now.ToString("yyyy.MM.dd HH:mm")+" 已应用 "+summary.Split('\n').Length+" 项设置   ·   任务进度见采集";
            next.Save();prefs=next;committed=true;nextProtection=DateTime.MinValue;if(!next.Inbox)catalog.Inbox.Clear();RestartExtras();SetHotkey();
        }catch(Exception e){
            var report=new List<string>();
            if(!committed){
                foreach(var src in switched)try{Agent.Cli(src.Enabled?"capture-enable":"capture-disable","--source",src.Id).GetAwaiter().GetResult();}
                catch{report.Add("请复核来源 "+src.Root);}
                if(stopped)report.Add("记录器已暂停，请从概览手动恢复。");
            }
            working=false;Draw();
            MessageBox.Show(this,(committed?"设置已保存，部分任务未启动。":"本次设置未保存，修正后可重新应用。")+"\n"+e.Message+"\n"+string.Join("\n",report));return;
        }
        working=false;Remember();
        if(summary!=null){
            Tell("选择已保存，任务结果请查看采集。");
            if(!next.Auto&&!next.History&&!next.Media&&!next.ExtendedSaves){
                if(begin&&!Agent.Recording&&data.Library.Any(g=>g.Enabled))Toggle();
                Draw();Pump();if(next.AutoVault)PollVault();return;
            }
        }
        ScanNow(begin);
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
            var control=Click(surface,left,110,wide,40,item,current?"#203E3D":Card,"#2B3B4C",()=>{filter=item=="全部"?"":item;selectedSource="";scanPosition=0;Go(5);},9,current?"#33766E":Line);
            Mark(control,current);var body=new Canvas();control.Child=body;
            Txt(body,platform+"  "+count,0,8,14,current?Mint:Dim,true,wide-2,TextAlignment.Center);left+=wide+9;
        }
        BuildDiscovery();
    }
    static bool Matches(Detection g,string platform){
        return platform==""||platform=="全部"||platform=="待确认"&&!g.Bound||g.Provider==platform||platform=="Steam"&&g.Provider=="SteamShortcut";
    }
}
