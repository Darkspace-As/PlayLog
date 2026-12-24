using System;
using System.Collections.Generic;
using System.Linq;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Interop;
using System.Windows.Threading;
using System.Runtime.InteropServices;
using Microsoft.Win32;

public partial class Dashboard {
    static bool light;
    static int palette;
    static string Tint(string s){
        if(SystemParameters.HighContrast){
            if(s==Bg||s==Nav||s==Card)return SystemColors.WindowColor.ToString();
            if(s==Ink||s==Dim||s==Muted||s==Line)return SystemColors.WindowTextColor.ToString();
            if(s==Mint)return SystemColors.HighlightColor.ToString();
            if(s=="#0A302B")return SystemColors.HighlightTextColor.ToString();
        }
        if(s==Mint)return light?new[]{"#006753","#045EA6","#46506C"}[palette]:new[]{Mint,"#79C7FF","#BFCAED"}[palette];
        if(s=="#0A302B")return light?"#FFFFFF":s;
        if(s==Nav)return light?"#E7EDF4":new[]{Nav,"#0E1D31","#202227"}[palette];
        if(s==Bg)return light?"#F3F6FA":new[]{Bg,"#0B1626","#17181B"}[palette];
        if(s==Card)return light?"#FFFFFF":new[]{Card,"#15273C","#23252C"}[palette];
        if(!light)return s;
        if(s==Ink)return "#142236";
        if(s==Dim||s==Muted)return "#50627C";
        if(s==Line||s=="#343E51"||s=="#455067")return "#CCD7E3";
        if(s=="#203B3C"||s=="#203E3D"||s=="#213D42")return palette==0?"#C0EDE4":"#CCE1FA";
        if(s=="#83F6DD")return "#185D72";
        if(s=="#F2C483"||s=="#FFC994"||s=="#EFBA74"||s=="#FFCC91")return "#944C11";
        if(s=="#FFB291"||s=="#6D2938")return "#B34D44";
        if(s.StartsWith("#")&&s.Length==7){
            Color c=(Color)ColorConverter.ConvertFromString(s);
            if(c.R+c.G+c.B<195)return "#E6EDF6";
            if(c.R+c.G+c.B<300)return "#D3DFEE";
        }
        return s;
    }
    static bool Flag(string reg,string key,int fallback=1){
        try{return Convert.ToInt32(Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\"+reg,key,fallback)??fallback)!=0;}catch{return fallback!=0;}
    }
    bool Material(){
        if(preview||!prefs.Mica||SystemParameters.HighContrast||!Flag(@"Themes\Personalize","EnableTransparency"))return false;
        var handle=new WindowInteropHelper(this).Handle;
        if(handle==IntPtr.Zero)return false;
        int dark=light?0:1,mode=2;
        DwmSetWindowAttribute(handle,20,ref dark,4);
        return DwmSetWindowAttribute(handle,38,ref mode,4)==0;
    }
    [DllImport("dwmapi.dll")]
    static extern int DwmSetWindowAttribute(IntPtr hwnd,int attribute,ref int value,int size);
    static void Colors(Preferences pref){
        light=pref.Mode==1||pref.Mode==2&&Flag(@"Themes\Personalize","AppsUseLightTheme");
        if(SystemParameters.HighContrast)light=SystemColors.WindowColor.R>140;
        palette=Math.Max(0,Math.Min(2,pref.Palette));
        foreach(var pair in paintCache)if(!pair.Value.IsFrozen){
            var desired=ColorOf(Tint(pair.Key));
            if(pair.Value.Color!=desired)pair.Value.Color=desired;
        }
    }
    readonly Grid frame=new Grid{UseLayoutRounding=true,ClipToBounds=true};
    readonly Grid bodyHost=new Grid();
    readonly DispatcherTimer layoutDelay=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(115)};
    double viewport=1240,viewHeight=796,navSize=206,contentWidth=980;
    int section;
    void ResetWindow(){
        WindowState=WindowState.Normal;
        var a=SystemParameters.WorkArea;Width=Math.Min(a.Width*.94,W);Height=Math.Min(a.Height*.94,H);
        Left=a.Left+(a.Width-Width)/2;Top=a.Top+(a.Height-Height)/2;
    }
    string WindowFile{get{return System.IO.Path.Combine(Agent.Root,"window-position.txt");}}
    void RestoreBoundsSafe(){
        try{
            var parts=File.ReadAllLines(WindowFile).Select(int.Parse).ToArray();
            if(parts.Length!=5||parts[2]<MinWidth||parts[3]<MinHeight)return;
            var pt=new Point(parts[0]+parts[2]/2,parts[1]+20);
            var screen=PresentationSource.FromVisual(this).CompositionTarget.TransformToDevice.Transform(pt);
            if(!System.Windows.Forms.Screen.AllScreens.Any(s=>s.WorkingArea.Contains((int)screen.X,(int)screen.Y)))return;
            WindowStartupLocation=WindowStartupLocation.Manual;
            Left=parts[0];Top=parts[1];Width=parts[2];Height=parts[3];
            if(parts[4]==1)WindowState=WindowState.Maximized;
        }catch{/* First launch or a removed monitor. */}
    }
    void SaveBoundsSafe(){
        try{
            var b=RestoreBounds;
            if(b.Width<MinWidth||b.Height<MinHeight||!ready)return;
            File.WriteAllLines(WindowFile,new[]{b.Left,b.Top,b.Width,b.Height,WindowState==WindowState.Maximized?1:0}.Select(x=>((int)x).ToString()));
        }catch{/* Window preferences never block shutdown. */}
    }
    [DllImport("user32.dll")]static extern IntPtr MonitorFromWindow(IntPtr handle,int flags);
    [DllImport("user32.dll")]static extern bool GetMonitorInfo(IntPtr monitor,ref Monitor layout);
    [StructLayout(LayoutKind.Sequential)]struct Monitor{public int Size,L,T,R,B,Left,Top,Right,Bottom,Flags;}
    static bool FitMonitor(IntPtr window,IntPtr limits){
        var info=new Monitor{Size=Marshal.SizeOf(typeof(Monitor))};
        if(!GetMonitorInfo(MonitorFromWindow(window,2),ref info))return false;
        Marshal.WriteInt32(limits,8,info.Right-info.Left);Marshal.WriteInt32(limits,12,info.Bottom-info.Top);
        Marshal.WriteInt32(limits,16,info.Left-info.L);Marshal.WriteInt32(limits,20,info.Top-info.T);
        return true;
    }
    double railOffset;
    bool narrow;
    readonly Dictionary<int,double> positions=new Dictionary<int,double>();
    ScrollViewer scrolling;
    readonly Dictionary<string,TextBlock> liveLabels=new Dictionary<string,TextBlock>();
    string[] pageNames={"游戏概览","游戏库","游玩记录","导出到手机","设置","发现游戏","截图","使用说明","资料与进度","平台","采集","存档"};
    static Border CardOf(UIElement element,double pad=18){
        var b=PanelCard(element);b.Padding=new Thickness(pad);return b;
    }
    static ScrollViewer Scroller(UIElement child){
        return new ScrollViewer{Content=child,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled,PanningMode=PanningMode.VerticalOnly};
    }
    void ShowPage(UIElement primary){
        bodyHost.Children.Add(primary);
    }
    void StackView(Panel p){
        scrolling=Scroller(p);ShowPage(scrolling);
        if(positions.ContainsKey(page))scrolling.ScrollToVerticalOffset(positions[page]);
    }
    static T Pop<T>(Panel parent,T child)where T:UIElement{parent.Children.Add(child);return child;}
    static StackPanel Section(Panel p,string title,string hint=""){
        var inside=new StackPanel();
        var panel=Pop(p,CardOf(inside));panel.Margin=new Thickness(0,0,10,14);
        if(title!="")Label(inside,title,17,Ink,true);
        if(hint!="")Label(inside,hint,13);
        return inside;
    }
    void Compose(){
        Colors(prefs);
        frame.Children.Clear();frame.ColumnDefinitions.Clear();frame.RowDefinitions.Clear();
        var mica=Material();
        Background=mica?Brushes.Transparent:B(Bg);frame.Background=mica?Brushes.Transparent:B(Bg);
        if(!mica&&!preview&&new WindowInteropHelper(this).Handle!=IntPtr.Zero){int disable=1;DwmSetWindowAttribute(new WindowInteropHelper(this).Handle,38,ref disable,4);}
        narrow=viewport<1050;
        bool tiny=viewport<975;
        navSize=tiny?72:viewport<1180?174:206;
        contentWidth=viewport-navSize-52;
        frame.ColumnDefinitions.Add(new ColumnDefinition{Width=new GridLength(navSize)});
        frame.ColumnDefinitions.Add(new ColumnDefinition());
        frame.RowDefinitions.Add(new RowDefinition{Height=new GridLength(34)});
        frame.RowDefinitions.Add(new RowDefinition());
        var nav=new DockPanel{Background=B(Nav),LastChildFill=true};
        Grid.SetRowSpan(Cell(frame,nav,0),2);
        var logo=new Canvas{Height=86,Margin=new Thickness(0,0,0,4)};
        DockPanel.SetDock(logo,Dock.Top);nav.Children.Add(logo);
        Add(logo,new Image{Source=Brand(),Width=41,Height=41},tiny?15:19,26);
        if(!tiny){Txt(logo,"PlayLog",66,20,22,Ink,true);Txt(logo,"A G E N T",68,51,10,Mint,true);}
        var bar=new Canvas{Height=70};
        DockPanel.SetDock(bar,Dock.Bottom);nav.Children.Add(bar);
        Dot(bar,tiny?31:21,31,9,data.Running?Mint:"#EFBA74");
        if(!tiny)Txt(bar,data.Running?data.Active.Count>0?"记录进行中":"等待启动":"计时已暂停",42,24,14,Dim);
        var rail=new StackPanel();
        var side=Scroller(rail);nav.Children.Add(side);
        side.ScrollChanged+=(o,e)=>{if(e.ExtentHeightChange==0)railOffset=side.VerticalOffset;};
        side.Loaded+=delegate{side.ScrollToVerticalOffset(railOffset);};
        var icons=new[]{"overview","game","clock","phone","settings","scan","photo","help","medal","computer","scan","disk"};
        foreach(int n in new[]{0,5,1,2,6,11,8,9,3,10,4}){
            bool active=n==page||page==7&&n==4;
            var item=Pop(rail,new Canvas{Height=prefs.Dense||viewHeight<675?42:51,Margin=new Thickness(0,n==6||n==10?15:0,0,0)});
            var mark=Click(item,11,1,navSize-22,item.Height-6,pageNames[n],active?"#203B3C":"Transparent",active?"#264446":"#202636",()=>Go(n));
            Mark(mark,active);var cc=new Canvas();mark.Child=cc;mark.ToolTip=pageNames[n];
            Icon(cc,icons[n],15,(item.Height-26)/2,20,active?Mint:Dim);
            if(!tiny)Txt(cc,pageNames[n],48,(item.Height-27)/2,15,active?Mint:Dim,active);
        }
        var head=Cell(frame,new Grid{Background=Brushes.Transparent},1);
        var cap=new Canvas{Width=138,HorizontalAlignment=HorizontalAlignment.Right};head.Children.Add(cap);
        for(int i=0;i<3;i++){
            int n=i;
            var key=Click(cap,i*46,0,46,34,new[]{"最小化","最大化或还原","关闭窗口，后台记录由托盘控制"}[i],"Transparent",i==2?"#CA4753":"#293043",()=>{if(n==0)WindowState=WindowState.Minimized;else if(n==1)ToggleSize();else Close();},0);
            var c=new Canvas();key.Child=c;Icon(c,new[]{"minus","max","close"}[n],13,6,19,Dim,1.5);
        }
        head.MouseLeftButtonDown+=(o,e)=>{if(e.GetPosition(head).X>=head.ActualWidth-138)return;if(e.ClickCount==2)ToggleSize();else if(e.LeftButton==MouseButtonState.Pressed)DragMove();};
        bodyHost.Children.Clear();
        bodyHost.Margin=new Thickness(26,0,24,18);
        Cell(frame,bodyHost,1,1);
        liveLabels.Clear();
    }
    void PageHeader(Panel p,string subtitle,params Tuple<string,Action>[] buttons){
        var toolbar=Pop(p,new DockPanel{Margin=new Thickness(0,4,0,14)});
        var right=new StackPanel{MaxWidth=Math.Max(220,contentWidth-270)};
        DockPanel.SetDock(right,Dock.Right);toolbar.Children.Add(right);
        Actions(right,buttons);
        var left=Pop(toolbar,new StackPanel{VerticalAlignment=VerticalAlignment.Center});
        Label(left,pageNames[page],26,Ink,true).Margin=new Thickness(0,0,0,3);
        if(subtitle!="")Label(left,subtitle,13).Margin=new Thickness(0);
    }
    void SizePage(){
        if(preview||ActualWidth<=0||ActualHeight<=0)return;
        viewport=ActualWidth;viewHeight=ActualHeight;
        layoutDelay.Stop();layoutDelay.Start();
    }
    void Draw(){
        restoreListFocus=page==5&&results!=null&&results.IsKeyboardFocusWithin;
        if(titles.Count>0)Decorate();
        if(list!=null)offset=list.VerticalOffset;
        if(surface.Parent is ScrollViewer)((ScrollViewer)surface.Parent).Content=null;
        list=null;scrolling=null;surface.Children.Clear();
        Compose();
        surface.Width=page==5?Math.Max(900,contentWidth):CW;
        surface.Height=page==5?Math.Max(610,viewHeight-22):H;
        surface.Background=B(Bg);
        if(!ready){
            var p=new StackPanel{VerticalAlignment=VerticalAlignment.Center,HorizontalAlignment=HorizontalAlignment.Center};
            Label(p,error==""?"正在读取本机档案…":error,18,Ink,true);
            if(error!="")Actions(p,Act("重试",Init));ShowPage(p);return;
        }
        switch(page){
            case 0:Overview();break;
            case 1:LibraryPage();break;
            case 4:PreferencesPage();break;
            case 9:PlatformPage();break;
            case 6:ImagesPage();break;
            case 10:CollectionPage();break;
            case 11:VaultPage();break;
            default:
                Chrome();
                switch(page){case 2:Items(false);break;case 3:ExportPage();break;case 5:DiscoverPage();break;case 7:Guide();break;case 8:InsightsPage();break;}
                var legacy=new ScrollViewer{Content=surface,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalContentAlignment=HorizontalAlignment.Center};
                surface.Margin=new Thickness(0,-34,0,-21);ShowPage(legacy);
                break;
        }
        string status=error!=""?error:working?"正在处理，请稍候…":DateTime.Now<reset?message:"";
        if(status!=""){
            var messageBox=CardOf(Compact(status,14,error==""?Mint:Ink,true),13);
            messageBox.MaxWidth=Math.Max(330,contentWidth-60);
            messageBox.VerticalAlignment=VerticalAlignment.Bottom;messageBox.HorizontalAlignment=HorizontalAlignment.Center;
            messageBox.IsHitTestVisible=false;ShowPage(messageBox);
        }
    }
    void Remember(){
        if(scrolling!=null)positions[page]=scrolling.VerticalOffset;
        if(page==1&&shelf!=null)SaveShelf();
    }
    void Go(int tab){
        if(working)return;
        Remember();page=tab;offset=0;list=null;Draw();
        if(!preview&&!prefs.ReduceMotion&&SystemParameters.ClientAreaAnimation)
            bodyHost.BeginAnimation(OpacityProperty,new System.Windows.Media.Animation.DoubleAnimation(.78,1,TimeSpan.FromMilliseconds(115)){FillBehavior=System.Windows.Media.Animation.FillBehavior.Stop});
        if(tab==4)Refresh();
    }
    void PreferencesPage(){
        var root=new StackPanel();
        PageHeader(root,"PlayLog  0.6.0   ·   x64   /   "+BuildIdentity.Revision,Act("采集状态",Tasks),Act("完全退出",ExitAll));
        var tabs=Pop(root,new WrapPanel{Margin=new Thickness(0,0,0,12)});
        int idx=0;
        foreach(string title in new[]{"常规与记录","扫描与存档","外观与主题","数据与备份","帮助与关于"}){
            int n=idx++;
            Tab(tabs,title,n==section,()=>{section=n;positions[4]=0;Draw();});
        }
        if(section==0){
            Actions(Section(root,"后台计时",data.Running?"正在观察已确认的游戏进程。关闭窗口会留在托盘。":"计时暂停时，存档保护仍会检查已授权的位置。"),Act(data.Running?"暂停记录":"开始记录",Toggle),Act("整库存档检查",AuditList));
            Actions(Section(root,"随 Windows 启动","仅当前账户。移动程序前请关闭自启动。保留上次暂停状态。"),Act(login?"关闭自启动":"开启自启动",Login));
            Actions(Section(root,"窗口与退出","关闭窗口收至托盘。完全退出时可完成存档检查或停止本次任务。"),Act("恢复默认位置",ResetWindow));
        }else if(section==1){
            var scan=Section(root,"存档保护    /    "+SaveSurvey.Revision,"关闭任一范围前先暂停计时。已保存的备份继续保留。");
            LineItem(scan,"整库规则",SwitchState(prefs.ExtendedSaves)+"   ·   自动归档 "+SwitchState(prefs.Media)+"   ·   残留建档 "+SwitchState(prefs.Residual));
            LineItem(scan,"Steam 用户目录",SwitchState(prefs.History)+"   ·   规则命中后按用户目录分组");
            LineItem(scan,"最近检查",catalog.Saves.Count+" 款    ·    "+data.Library.Count(g=>g.Protected>0)+" 款启用保护    "+lastProtection);
            Actions(scan,Act("设置读取范围",Configure),Act("整库存档检查",AuditList),Act("检查整库",InspectLibrary),Act("归档来源",Sources));
            Actions(Section(root,"安装与媒体","扫描本机安装目录、当前用户的应用包和已授权的文件夹。"),Act("重新扫描",()=>ScanNow()),Act("平台",()=>Go(9)),Act("素材收件箱",Inbox));
        }else if(section==2)Appearance(root);
        else if(section==3){
            Actions(Section(root,"本地档案   ·   "+SizeText(data.Library.Sum(g=>g.Space))+" 已归档对象",Agent.Root),Act("打开数据目录",Folder),Act("开始检查",Doctor));
            Actions(Section(root,"备份、恢复与迁移","先完全退出其他记录器。恢复到新目录，始终保留原档案及备份。"),Act("备份与迁移",BackupArchive),Act("导出到手机",()=>Go(3)));
        }else{
            Actions(Section(root,"PlayLog Agent 0.6.0","Windows x64    /    "+BuildIdentity.Revision+"    ·    未签名候选"),Act("使用说明",()=>Go(7)),Act("日志目录",()=>OpenFile(System.IO.Path.Combine(Agent.Root,"logs"))),Act("脱敏诊断",()=>SaveDigest(this)));
            Actions(Section(root,"数据来源与声明","存档位置使用随包固定版 Ludusavi Manifest 的 Windows 文件路径子集。注册表、特殊变量和多数复杂模式需要手动确认。"),Act("第三方声明",()=>OpenFile(System.IO.Path.Combine(Agent.Bin,"THIRD-PARTY.txt"))),Act("规则许可",()=>OpenFile(System.IO.Path.Combine(Agent.Bin,"Manifest-LICENSE.txt"))));
        }
        StackView(root);
    }
    void Tab(Panel p,string label,bool selected,Action action){
        double wide=Math.Max(74,label.Length*15+34);
        var c=Pop(p,new Canvas{Width=wide+8,Height=46});
        Btn(c,0,0,wide,36,label,null,action,selected);
        Mark((Border)c.Children[0],selected);
    }
}
