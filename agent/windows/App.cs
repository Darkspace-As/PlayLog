using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using System.Windows.Shell;
using System.Threading.Tasks;
using System.Diagnostics;
using System.Windows.Media.Effects;
using System.Web.Script.Serialization;
using System.Windows.Automation;
using Microsoft.Win32;
using IOPath=System.IO.Path;
using Shape=System.Windows.Shapes.Path;

public partial class Dashboard : Window {
    const string Bg="#10131D", Card="#191E2B", Line="#2B3140", Ink="#F4F6FF", Dim="#A1ADC3", Muted="#8793A9", Mint="#5DE9C8", Nav="#141823";
    const double W=1240,H=796,L=213,X=247,CW=959;
    readonly Canvas surface=new Canvas{Width=W,Height=H};
    readonly DispatcherTimer timer=new DispatcherTimer{Interval=TimeSpan.FromSeconds(4)};
    readonly BitmapImage scene=new BitmapImage();
    Snapshot data=new Snapshot();
    bool working,reading,ready,login,preview,initialized;
    int page=0;
    string error="",message="";
    ScrollViewer list;
    double offset;
    DateTime reset;
    static readonly FontFamily Body=new FontFamily("Segoe UI, Microsoft YaHei UI");
    static readonly FontFamily Bold=new FontFamily("Segoe UI Semibold, Microsoft YaHei UI");
    static readonly Dictionary<string,string> glyphs=new Dictionary<string,string> {
        {"medal","M4,3 L9,3 12,8 15,3 20,3 16,10 M4,3 L8,10 M18,15 A6,6 0 1 1 6,15 A6,6 0 1 1 18,15 M10,15 L11.5,16.5 14.5,13.5"},
        {"scan","M3,8 L3,4 8,4 M16,4 L21,4 21,8 M21,16 L21,20 16,20 M8,20 L3,20 3,16 M2,12 L22,12"},
        {"photo","M3,4 L21,4 21,20 3,20 Z M3,17 L9,11 13,15 16,12 21,17 M17,8 A1.5,1.5 0 1 1 14,8 A1.5,1.5 0 1 1 17,8"},
        {"help","M12,2 A10,10 0 1 1 12,22 A10,10 0 1 1 12,2 M9,9 C9,4 17,6 15,10 L12,13 12,14 M12,17 L12,17.2"},
        {"overview","M3,3 L10,3 10,10 3,10Z M14,3 L21,3 21,10 14,10Z M3,14 L10,14 10,21 3,21Z M14,14 L21,14 21,21 14,21Z"},
        {"game","M8,5 L16,5 Q20,5 21,10 L23,17 Q23,20 21,20 Q19,20 16,16 L8,16 Q5,20 3,20 Q1,20 1,17 L3,10 Q4,5 8,5 Z M6,10.7 L10,10.7 M8,8.7 L8,12.7 M15,11.8 L15.1,11.8 M18,9.1 L18.1,9.1"},
        {"clock","M3,11 A9,9 0 1 1 6,19 M3,6 L3,11 8,11 M12,7 L12,12 15,14"},
        {"phone","M8,2 L16,2 Q19,2 19,5 L19,19 Q19,22 16,22 L8,22 Q5,22 5,19 L5,5 Q5,2 8,2 Z M11,18.5 L13,18.5"},
        {"settings","M10,2 L14,2 14.8,4.4 17,5.6 19.6,5.2 21.7,8.8 20,11 20,13 21.7,15.2 19.6,18.8 17,18.4 14.8,19.6 14,22 10,22 9.2,19.6 7,18.4 4.4,18.8 2.3,15.2 4,13 4,11 2.3,8.8 4.4,5.2 7,5.6 9.2,4.4Z M15.4,12 A3.4,3.4 0 1 1 8.6,12 A3.4,3.4 0 1 1 15.4,12"},
        {"folder","M3,5 Q3,4 5,4 L10,4 12.5,7 20.5,7 Q22,7 22,9 L22,18 Q22,20 20,20 L4,20 Q2,20 2,18 L2,6 Q2,5 3,5 Z M3,10 L21,10"},
        {"plus","M12,4 L12,20 M4,12 L20,12"},
        {"pause","M8,5 L8,19 M16,5 L16,19"},
        {"go","M7,4 L20,12 7,20 Z"},
        {"next","M9,6 L15,12 9,18"},
        {"wave","M3,10 L3,14 M8,5 L8,19 M13,2 L13,22 M18,7 L18,17 M23,10 L23,14"},
        {"out","M12,15 L12,2 M7,7 L12,2 17,7 M3,14 L3,19 Q3,21 5,21 L19,21 Q21,21 21,19 L21,14"},
        {"disk","M5,5 L19,5 22,15 22,18 Q22,20 20,20 L4,20 Q2,20 2,18 L2,15 Z M3,14 L21,14 M6,17 L7,17"},
        {"computer","M4,4 L20,4 Q22,4 22,6 L22,15 Q22,17 20,17 L4,17 Q2,17 2,15 L2,6 Q2,4 4,4 Z M12,17 L12,21 M8,21 L16,21"},
        {"minus","M6,12 L18,12"},{"max","M6,6 L18,6 18,18 6,18Z"},{"close","M6,6 L18,18 M18,6 L6,18"},
        {"bars","M4,20 L4,14 M12,20 L12,5 M20,20 L20,10"},
        {"check","M4,13 L9,18 20,6"},
        {"calendar","M6,5 L18,5 Q21,5 21,8 L21,19 Q21,21 19,21 L5,21 Q3,21 3,19 L3,8 Q3,5 6,5Z M3,10 L21,10 M8,3 L8,7 M16,3 L16,7"}
    };
    static SolidColorBrush B(string hex) {var b=(SolidColorBrush)new BrushConverter().ConvertFromString(hex);b.Freeze();return b;}
    static Color ColorOf(string hex){return (Color)ColorConverter.ConvertFromString(hex);}
    static LinearGradientBrush Grad(string a,string b,bool vertical=false){return new LinearGradientBrush(ColorOf(a),ColorOf(b),vertical?90:0);}
    static T Add<T>(Canvas p,T e,double x,double y) where T:FrameworkElement{Canvas.SetLeft(e,x);Canvas.SetTop(e,y);p.Children.Add(e);return e;}
    static Border Box(Canvas p,double x,double y,double w,double h,string color,double r=0,string stroke=null) {
        return Add(p,new Border{Width=w,Height=h,CornerRadius=new CornerRadius(r),Background=B(color),BorderBrush=stroke==null?null:B(stroke),BorderThickness=new Thickness(stroke==null?0:1)},x,y);
    }
    static TextBlock Txt(Canvas p,string text,double x,double y,double size,string color=Ink,bool bold=false,double width=0,TextAlignment align=TextAlignment.Left) {
        var e=new TextBlock{Text=text,FontFamily=bold?Bold:Body,FontWeight=bold?FontWeights.SemiBold:FontWeights.Normal,FontSize=size,Foreground=B(color),TextAlignment=align,TextTrimming=TextTrimming.CharacterEllipsis};
        if(width>0)e.Width=width;
        Add(p,e,x,y);
        return e;
    }
    new static void Icon(Canvas p,string id,double x,double y,double size,string color,double thick=1.85) {
        var path=new Shape{Data=Geometry.Parse(glyphs[id]),Stroke=B(color),StrokeThickness=thick,StrokeLineJoin=PenLineJoin.Round,StrokeStartLineCap=PenLineCap.Round,StrokeEndLineCap=PenLineCap.Round,RenderTransform=new ScaleTransform(size/24,size/24)};
        Add(p,path,x,y);
    }
    static void Dot(Canvas p,double x,double y,double size,string color){Box(p,x,y,size,size,color,size/2);}
    Border Click(Canvas p,double x,double y,double w,double h,string label,string color,string hover,Action action,double radius=10,string border=null){
        var b=Box(p,x,y,w,h,color,radius,border);
        b.Cursor=Cursors.Hand;b.Focusable=true;
        AutomationProperties.SetName(b,label);
        b.MouseEnter+=(o,e)=>b.Background=B(hover);
        b.MouseLeave+=(o,e)=>b.Background=B(color);
        b.GotKeyboardFocus+=(o,e)=>{b.BorderBrush=B(Mint);b.BorderThickness=new Thickness(1);};
        b.LostKeyboardFocus+=(o,e)=>{b.BorderBrush=border==null?null:B(border);b.BorderThickness=new Thickness(border==null?0:1);};
        b.MouseLeftButtonUp+=(o,e)=>{e.Handled=true;action();};
        b.KeyDown+=(o,e)=>{if(e.Key==Key.Enter||e.Key==Key.Space){e.Handled=true;action();}};
        return b;
    }
    void Btn(Canvas p,double x,double y,double w,double h,string label,string icon,Action action,bool main=false,bool glass=false) {
        string color=main?"#0A302B":Ink;
        var b=Click(p,x,y,w,h,label,main?Mint:glass?"#4C485771":"#202635",main?"#83F6DD":"#333E54",action,10,main?null:glass?"#6494A5BC":"#343E51");
        var c=new Canvas();b.Child=c;
        var t=Txt(c,label,0,0,14,color,true);t.Measure(new Size(999,80));
        double left=(w-t.DesiredSize.Width-(icon==null?0:26))/2;
        Canvas.SetLeft(t,Math.Round(left+(icon==null?0:26))-(main?0:1));
        Canvas.SetTop(t,Math.Round((h-t.DesiredSize.Height)/2)-(main?0:1)-1);
        if(icon!=null)Icon(c,icon,left-(main?0:1),Math.Floor((h-18)/2)-(main?0:1),18,color,icon=="pause"?3.6:2);
        if(working)b.Opacity=.65;
    }
    static void Art(Canvas p,double x,double y,double size,int n) {
        // Small procedural pixel landscapes, independent of game artwork.
        n=(n%5+5)%5;
        var c=Add(p,new Canvas{Width=48,Height=48,Clip=new RectangleGeometry(new Rect(0,0,48,48),10,10),RenderTransform=new ScaleTransform(size/48,size/48)},x,y);
        string[] top={"#342570","#21464E","#592253","#233676","#682C42"}, mid={"#F581B4","#83D5BD","#FE9F45","#7A9AF2","#F9826F"}, foot={"#110F34","#082931","#45182F","#101C49","#341933"};
        Box(c,0,0,48,48,Ink).Background=Grad(top[n],mid[n],true);
        var rng=new Random(n+230);
        Dot(c,n%2==0?24:9,9,n%2==0?14:11,n%2==0?"#FFE3A0":"#DEF9E7");
        for(int j=0;j<12;j++)Box(c,rng.Next(45),rng.Next(20),1.6,1.6,"#9DFFFFFF");
        for(int k=0;k<2;k++)for(int i=0;i<24;i++){
            int yy=n==0?20+rng.Next(15)+k*9:18+Math.Abs((i+5*k+n*3)%14-7)*2+9*k+rng.Next(4);
            Box(c,i*2,yy,2,50-yy,k==0?top[n]:foot[n]);
            if(n==0&&k==1)Box(c,i*2,yy+2,1.5,1.5,"#FCA448");
        }
        if(n>0)for(int i=0;i<5;i++){int a=rng.Next(3,46),h=rng.Next(18,34);
            for(int j=0;j<6;j++)Box(c,a-j,h+j*3,1+j*2,4,foot[n]);
        }
    }
    void Logo(){
        var logo=Add(surface,new Canvas(),26,29);
        var arrow=Geometry.Parse("M 6,1 Q 2,-1 2,5 L 2,31 Q 2,36 7,33 L 30,20 Q 35,17 30,14 Z");
        Add(logo,new Shape{Data=arrow,Fill=Grad("#42EBC2","#74DEFC",true)},0,0);
        Add(logo,new Shape{Data=Geometry.Parse("M10,10 L10,24 21.5,17Z"),Fill=B(Nav)},0,0);
        Txt(surface,"PlayLog",70,27,24,Ink,true);
        Txt(surface,"AGENT",72,59,10.5,Mint,true);
    }
    void NavButton(int i,string label,string icon,double y){
        bool active=page==i;
        string fg=active?Mint:Dim;
        var b=Click(surface,16,y,181,46,label,active?"#203B3C":"Transparent",active?"#264446":"#202636",()=>Go(i),10);
        var c=new Canvas();b.Child=c;
        Icon(c,icon,17,13,20,fg,1.85);
        Txt(c,label,51,11,15,fg,active);
        if(i==1)Txt(c,data.Library.Count.ToString(),129,12,13,Muted,true,34,TextAlignment.Right);
    }
    void Sidebar(){
        Box(surface,0,0,L,surface.Height,Nav);Box(surface,L-1,0,1,surface.Height,"#242938");
        Logo();
        NavButton(0,"游戏概览","overview",103);NavButton(5,"发现游戏","scan",154);
        NavButton(1,"游戏库","game",205);NavButton(2,"游玩记录","clock",256);
        Box(surface,28,318,157,1,Line);
        NavButton(6,"截图与存档","photo",337);NavButton(3,"导出到手机","phone",388);
        NavButton(8,"资料与进度","medal",439);
        var platforms=Click(surface,16,490,181,45,"平台","Transparent","#202636",()=>Platforms());
        var content=new Canvas();platforms.Child=content;Icon(content,"computer",17,13,20,Dim);Txt(content,"平台",51,11,15,Dim);
        NavButton(7,"使用说明","help",540);
        var folder=Click(surface,16,586,181,44,"打开数据目录","Transparent","#202636",()=>Folder());
        var c=new Canvas();folder.Child=c;Icon(c,"folder",17,13,20,Dim);Txt(c,"数据目录",51,11,15,Dim);
        NavButton(4,"设置","settings",631);
        Box(surface,24,698,165,1,Line);
        Box(surface,26,724,40,40,"#252D3D",12);Icon(surface,"computer",35,733,22,Dim);
        Txt(surface,"本机档案",79,721,14,Ink,true);
        Dot(surface,80,751,7,!ready?Muted:data.Running?Mint:"#EFBA74");
        Txt(surface,!ready?"正在连接":data.Running?"记录器运行中":"记录已暂停",94,743,12,Dim);
    }
    void Chrome(){
        string[] icons={"minus","max","close"};string[] names={"最小化","最大化或还原","关闭窗口，后台记录由托盘控制"};
        for(int i=0;i<3;i++){
            int k=i;var b=Click(surface,surface.Width-132+44*i,0,44,32,names[i],"Transparent",i==2?"#CA4753":"#293043",()=>{
                if(k==0)WindowState=WindowState.Minimized;else if(k==1)ToggleSize();else Close();
            },0);
            var c=new Canvas();b.Child=c;Icon(c,icons[i],12,6,19,Dim,1.45);b.ToolTip=names[i];
        }
        string[] titles={"游戏概览","游戏库","游玩记录","导出到手机","设置","发现游戏","截图与存档","使用说明","资料与进度"};
        Txt(surface,titles[page],X,46,26,Ink,true);
        if(page==0) {
            string date=DateTime.Now.ToString("M 月 d 日")+"  周"+"日一二三四五六"[(int)DateTime.Now.DayOfWeek];
            Box(surface,X+126,57,1,18,"#363D4D");
            Txt(surface,date,X+145,54,14,Dim);
        }
        if(page==1)Txt(surface,"共 "+data.Library.Count+" 款",X+106,56,14,Dim);
        if(page==2)Txt(surface,"共 "+data.Total+" 场",X+127,56,14,Dim);
        if(page==5){
            Btn(surface,X+CW-407,44,126,41,"重新扫描","scan",()=>ScanNow(),true);
            Btn(surface,X+CW-269,44,138,41,"添加目录","folder",AddFolder);
            Btn(surface,X+CW-119,44,119,41,"单独 EXE","plus",Choose);
        }
        if(page==4)Btn(surface,X+CW-305,44,148,41,"平台与安装",null,()=>Platforms());
        if(page==0||page==4||page==5)Btn(surface,X+CW-(page==5?550:page==4?142:448),44,136,41,prefs.ScopeVersion<4?"设置读取范围":"采集状态",null,Tasks);
        if(page==1)Btn(surface,X+CW-448,44,142,41,"资料与进度",null,()=>Go(8));
        if(page<3) {
            Btn(surface,X+CW-292,44,126,41,"发现游戏","scan",()=>Go(5),true);
            Btn(surface,X+CW-154,44,154,41,"导出到 iPhone","phone",()=>Go(3));
        }
    }
    void Hero(){
        var c=Add(surface,new Canvas{Width=CW,Height=270,Clip=new RectangleGeometry(new Rect(0,0,CW,270),18,18)},X,111);
        var bg=Box(c,0,0,CW,270,"#181D36");
        bg.Background=new ImageBrush(scene){Stretch=Stretch.UniformToFill,AlignmentY=AlignmentY.Center};
        var fade=Grad("#F6091025","#00071022");
        fade.GradientStops.Add(new GradientStop(ColorOf("#CC0A1229"),.235));
        fade.GradientStops.Add(new GradientStop(ColorOf("#080A1320"),.556));
        Box(c,0,0,CW,270,Ink).Background=fade;
        Box(c,0,0,CW,270,"Transparent",18,"#20FFFFFF");
        bool live=data.Running&&data.Active.Count>0;
        bool empty=data.Library.Count==0;
        var current=live?data.Active[0]:null;
        string state=live?"正在记录":empty?"首次使用":data.Running?"等待游戏启动":"记录已暂停";
        string accent=live||empty||data.Running?Mint:"#FFCD89";
        Icon(c,live?"wave":"game",31,30,20,accent,2.65);
        Txt(c,state,60,29,14,accent,true);
        if(live){
            string source=current.Game.Source=="Local"?"本地游戏":current.Game.Source;
            Txt(c,"/   "+source,135,30,13,"#CBDBEE",false,195);
            Txt(c,current.Game.Display,30,65,31,Ink,true,388).ToolTip=current.Game.Display;
            Txt(c,TimeCode(current.Ms),29,104,48,Ink,true);
            Txt(c,"本次时长",237,136,13,"#CAD3E2");
            if(data.Active.Count>1)Txt(c,"另有 "+(data.Active.Count-1)+" 款正在记录",310,136,13,Mint);
        } else {
            Txt(c,empty?(scanning?"正在查找平台":catalog.Games.Count>0?"发现 "+catalog.Games.Count+" 个安装项":"自动查找游戏"):data.Running?"照常启动游戏即可":"准备好就继续",30,76,30,Ink,true);
            Txt(c,empty?"扫描平台与游戏目录，确认后照常启动游戏。":data.Stale?"重新开始记录后，将按最后一次观察结束旧场次。":data.Running?"后台仅记录已确认的游戏进程。":"已有场次仍保留在本机。",31,133,15,"#C4CFE2",false,411);
        }
        if(empty)Btn(c,31,191,145,43,"查看扫描结果","scan",()=>Go(5),true);
        else Btn(c,31,191,133,43,data.Running?"暂停记录":"开始记录",data.Running?"pause":"go",Toggle,!data.Running,true);

    }
    static string TimeCode(long ms){var t=TimeSpan.FromMilliseconds(ms);return ((long)t.TotalHours).ToString("00")+":"+t.Minutes.ToString("00")+":"+t.Seconds.ToString("00");}
    static string Duration(long ms) {
        var t=TimeSpan.FromMilliseconds(ms);
        if(t.TotalMinutes<1)return (long)t.TotalSeconds+" 秒";
        return (t.TotalHours>=1?((long)t.TotalHours+" 小时 "):"")+t.Minutes+" 分";
    }
    static string DateFor(DateTime d) {
        int diff=(DateTime.Today-d.Date).Days;
        return (diff==0?"今天":diff==1?"昨天":d.Year==DateTime.Today.Year?d.ToString("M 月 d 日"):d.ToString("yyyy-MM-dd"))+"  "+d.ToString("HH:mm");
    }
    void Recent(){
        double x=X,y=403,w=519;
        Box(surface,x,y,w,361,Card,17,Line);
        Txt(surface,"最近游玩",x+24,y+21,18,Ink,true);
        var b=Click(surface,x+w-111,y+14,96,38,"全部记录","Transparent","#263246",()=>Go(2));
        var sub=new Canvas();b.Child=sub;Txt(sub,"全部记录",13,9,13,Mint);Icon(sub,"next",70,11,16,Mint,2);
        if(data.Recent.Count==0){Empty(surface,x,y+119,w,"clock","还没有已结束的场次","退出游戏后，本次记录会出现在这里。");return;}
        int i=0;
        foreach(var r in data.Recent.Take(4)) {
            double ry=y+66+71*i;
            if(i>0) Box(surface,x+24,ry-8,w-48,1,Line);
            Tile(surface,x+24,ry+4,47,i,r.Game);
            Txt(surface,r.Game.Display,x+86,ry+3,15,Ink,true,267).ToolTip=r.Game.Display;
            Txt(surface,DateFor(r.Start)+"   ·   "+(r.Game.Source=="Local"?"本地":r.Game.Source),x+86,ry+30,13,Dim,false,274);
            Txt(surface,Duration(r.Ms),x+w-171,ry+15,14,Ink,true,146,TextAlignment.Right).ToolTip=TimeCode(r.Ms);
            var row=r;
            var hit=Click(surface,x+12,ry-6,w-24,65,"查看 "+r.Game.Display+" 本次回顾","Transparent","#135DE9C8",()=>Review(row),9);
            hit.ToolTip="点击查看本次回顾";
            i++;
        }
    }
    static void Empty(Canvas p,double x,double y,double w,string icon,string title,string detail) {
        Box(p,x+w/2-28,y,56,56,"#23363F",18);Icon(p,icon,x+w/2-14,y+14,28,Mint);
        Txt(p,title,x,y+73,17,Ink,true,w,TextAlignment.Center);
        Txt(p,detail,x,y+108,13,Dim,false,w,TextAlignment.Center);
    }
    void Chart(){
        double x=X+539,y=403,w=420;
        Box(surface,x,y,w,361,Card,17,Line);
        Txt(surface,"游玩趋势",x+24,y+21,18,Ink,true);
        Icon(surface,"calendar",x+w-96,y+26,17,Dim);Txt(surface,"近 7 天",x+w-71,y+24,13,Dim);
        var days=(long[])data.Days.Clone();
        int excluded=0;
        if(book.Entries.Any(v=>v.Value.Excluded)){
            foreach(var r in data.ThisWeek.Where(v=>book.Note(v.Id).Excluded)){
                int day=6-(DateTime.Today-r.Start.Date).Days;
                if(day>=0&&day<7){days[day]-=r.Ms;excluded++;}
            }
        }
        long total=days.Sum();var span=TimeSpan.FromMilliseconds(total);
        var t=Txt(surface,((int)span.TotalHours).ToString(),x+24,y+58,35,Ink,true);t.Measure(new Size(300,60));
        double start=x+30+t.DesiredSize.Width;
        Txt(surface,"小时",start,y+78,14,Dim);
        var m=Txt(surface,span.Minutes.ToString("00"),start+40,y+58,35,Ink,true);m.Measure(new Size(300,60));
        Txt(surface,"分",start+47+m.DesiredSize.Width,y+78,14,Dim);
        Txt(surface,(data.Week-excluded)+" 场",x+w-110,y+76,14,Mint,true,85,TextAlignment.Right);
        double bottom=y+279,gh=143;
        double step=Math.Max(1,Math.Ceiling(days.Max()/3600000.0/3.0));
        for(int i=0;i<4;i++) {
            double ty=bottom-i*gh/3;
            Txt(surface,(step*i)+"h",x+15,ty-10,12,Muted,false,30,TextAlignment.Right);
            var line=new System.Windows.Shapes.Line{X1=0,X2=336,Y1=0,Y2=0,Stroke=B("#333A4B"),StrokeThickness=1};
            if(i!=0)line.StrokeDashArray=new DoubleCollection{3,4};
            Add(surface,line,x+58,ty);
        }
        for(int i=0;i<7;i++){
            var day=DateTime.Today.AddDays(i-6);
            double bx=x+69+i*48, height=Math.Max(2,gh*days[i]/3600000.0/(step*3));
            var bar=Box(surface,bx,bottom-height,26,height,"#323C4D",0);
            bar.CornerRadius=new CornerRadius(6,6,2,2);
            if(days[i]>0)bar.Background=i==6?Grad("#71F3D2","#37BDAE",true):Grad("#8398FF","#5164BF",true);
            bar.ToolTip=day.ToString("M 月 d 日")+"   "+TimeCode(days[i]);
            Txt(surface,i==6?"今天":"周"+"日一二三四五六"[(int)day.DayOfWeek],bx-9,bottom+11,12,i==6?Mint:Dim,false,44,TextAlignment.Center);
        }
        Txt(surface,"按开始日期归日，不含标记排除的场次",x+24,y+323,12,Muted);
    }
    void ExportPage(){
        Box(surface,X,111,CW,284,Card,17,Line);
        var c=Add(surface,new Canvas{Width=290,Height=282,Clip=new RectangleGeometry(new Rect(0,0,290,282),16,16)},X+668,112);
        Box(c,0,0,290,282,Bg).Background=new ImageBrush(scene){Stretch=Stretch.UniformToFill,AlignmentX=AlignmentX.Right};
        Box(c,0,0,292,282,Ink).Background=Grad(Card,"#00191E2B");
        Txt(surface,"iPhone 游戏档案",X+30,142,25,Ink,true);
        Txt(surface,data.Total+" 场已结束的记录   ·   "+data.Library.Count+" 款游戏",X+31,194,16,Mint,true);
        Txt(surface,"标准包包含媒体、存档索引和平台历史。附带原件时总量不超过 2 GiB。",X+31,236,14,Dim);
        Txt(surface,"ZIP 未加密。请保存到新文件，仅传给自己的设备。",X+31,263,14,Dim);
        Btn(surface,X+31,315,158,44,"导出档案 ZIP","out",()=>Export("none"),true);
        Btn(surface,X+205,315,199,44,"附带媒体与存档原件",null,()=>Export("all"));
        Btn(surface,X+421,315,173,44,"带截图缩略图",null,()=>Export("thumbnails"));
        try{ExchangePanel();}catch(Exception e){Txt(surface,"无法读取交换状态 · "+e.Message,X,438,15,Dim,false,CW);}
    }
    void Setting(double y,string title,string info,string button,Action action){
        Box(surface,X,y,CW,101,Card,14,Line);
        Txt(surface,title,X+26,y+19,17,Ink,true);
        var t=Txt(surface,info,X+26,y+53,14,Dim,false,723);t.ToolTip=info;
        Btn(surface,X+CW-162,y+30,136,41,button,null,action);
    }
    void Settings(){
        Setting(111,"后台记录",data.Running?"关闭窗口后继续在托盘记录。完全退出请右键托盘图标。":"开始后，仅记录已经确认的游戏。",data.Running?"暂停记录":"开始记录",Toggle);
        Setting(227,"登录 Windows 时启动 PlayLog","仅用于当前账户，保留上次暂停状态。移动 EXE 前请关闭。",login?"关闭自启动":"开启自启动",Login);
        Setting(343,"本地档案",@"%LOCALAPPDATA%\PlayLogAgent","打开目录",Folder);
        Setting(459,"自动扫描与归档","管理自动确认、Steam 本地历史、截图快捷键和媒体归档范围。","管理自动化",Configure);
        Setting(575,"检查本地档案","校验本地索引与归档内容。若发现异常，请先备份整个数据目录。","开始检查",Doctor);
        Txt(surface,"PlayLog    /    档案中心  0.4    ·    x64    ·    构建 "+BuildIdentity.Revision,X,720,14,Muted);
        Btn(surface,X+CW-318,704,144,41,"备份与迁移",null,BackupArchive);
        Btn(surface,X+CW-162,704,136,41,"完全退出",null,ExitAll);
    }
    void Go(int index){if(working)return;page=index;offset=0;list=null;Draw();if(index==4)Refresh();}
    void FitHost(){
        if(preview||ActualWidth<=0||ActualHeight<=0)return;
        double z=Math.Min(ActualWidth/W,ActualHeight/H);
        surface.LayoutTransform=new ScaleTransform(z,z);
        surface.Width=page==5?Math.Max(W,ActualWidth/z):W;
        surface.Height=page==5?Math.Max(H,ActualHeight/z):H;
        if(discoveryGrid!=null){discoveryGrid.Width=surface.Width-X-34;discoveryGrid.Height=surface.Height-193;}
    }
    void Draw(){
        restoreListFocus=page==5&&results!=null&&results.IsKeyboardFocusWithin;
        FitHost();
        if(titles.Count>0)Decorate();
        if(list!=null)offset=list.VerticalOffset;
        list=null;surface.Children.Clear();Sidebar();Chrome();
        if(!ready){
            Box(surface,X,111,CW,653,Card,17,Line);
            Empty(surface,X,284,CW,"disk",error==""?"正在读取本机档案":"暂时无法打开档案",error==""?"请稍候":error);
            if(error!="")Btn(surface,X+CW/2-60,452,120,42,"重试",null,Init,true);
            return;
        }
        switch(page){case 0:Hero();Recent();Chart();break;case 1:Items(true);break;case 2:Items(false);break;case 3:ExportPage();break;case 4:Settings();break;case 5:DiscoverPage();break;case 6:ArchivePage();break;case 7:Guide();break;case 8:InsightsPage();break;}
        string note=error!=""?error:working?"正在处理，请稍候…":DateTime.Now<reset?message:"";
        if(note!=""){
            Box(surface,X+80,705,CW-160,49,error!=""?"#6D2938":"#13433F",12);
            var text=Txt(surface,note,X+92,718,14,Ink,true,CW-184,TextAlignment.Center);text.ToolTip=note;
        }
    }
    void ToggleSize(){WindowState=WindowState==WindowState.Maximized?WindowState.Normal:WindowState.Maximized;}
    void Tell(string s){message=s;reset=DateTime.Now.AddSeconds(4);}
    void Fail(Exception e){error=e.Message;MessageBox.Show(this,error,"PlayLog",MessageBoxButton.OK,MessageBoxImage.Warning);}
    bool Ask(string question){return MessageBox.Show(this,question,"PlayLog",MessageBoxButton.YesNo,MessageBoxImage.Question,MessageBoxResult.No)==MessageBoxResult.Yes;}
    void OpenFile(string path){try{ Process.Start(new ProcessStartInfo(path){UseShellExecute=true});}catch(Exception e){Fail(e);}}
    void Folder(){if(Directory.Exists(Agent.Root))OpenFile(Agent.Root);}
    async void Job(Func<Task> task){
        if(working||preview||!ready||scanning){if(scanning)MessageBox.Show(this,"正在更新游戏库，请稍后重试。","PlayLog");return;}
        working=true;error="";Draw();
        try{await WaitProtection();await task();}
        catch(Exception e){Fail(e);}
        finally{working=false;Draw();Refresh();}
    }
    void Choose(){
        if(scanning||working||preview||!ready)return;
        var d=new OpenFileDialog{Title="选择游戏本体 EXE",Filter="Windows 程序 (*.exe)|*.exe",CheckFileExists=true,Multiselect=false,RestoreDirectory=true};
        if(d.ShowDialog(this)!=true)return;
        string path=d.FileName;
        if(data.Library.Count>0&&Ask("这是已有作品的另一个安装或快捷方式吗？\n\n选择「是」查找已有作品，「否」继续新建。")){
            var chosen=ChooseWork();if(chosen==null)return;
            Job(async delegate{
                var match=catalog.Games.Where(x=>x.Choices.Contains(path,StringComparer.OrdinalIgnoreCase)).ToList();
                if(match.Count==1)await Agent.Bind(match[0],match[0].Choices.First(x=>x.Equals(path,StringComparison.OrdinalIgnoreCase)),chosen.Id);
                else await Agent.Link(chosen,path);
                prefs.Paused=false;prefs.Resume=true;prefs.Save();
                if(prefs.Media){await Task.Run(()=>Organizer.Media(catalog,prefs,true));prefs.Save();}
                await Agent.SetRecording(true);Tell("已关联，原有记录继续保留。");page=1;
            });return;
        }
        if(!Ask("将此程序登记为本地游戏？\n\n"+path+"\n\n请选择实际的游戏程序，避免选择启动器。"+(!data.Running?"\n确认后会同时开始后台记录。":"")))return;
        Job(async delegate{
            var known=catalog.Games.Where(g=>g.Choices.Contains(path,StringComparer.OrdinalIgnoreCase)).ToList();
            if(known.Count==1)await Agent.Bind(known[0],known[0].Choices.First(x=>x.Equals(path,StringComparison.OrdinalIgnoreCase)));
            else await Agent.Register(path);
            prefs.Paused=false;prefs.Resume=true;prefs.Save();
            if(prefs.Media){await Task.Run(()=>Organizer.Media(catalog,prefs,true));prefs.Save();}
            await Agent.SetRecording(true);Tell("已登记。现在可以照常启动游戏。");page=1;
        });
    }
    void Enable(Item g){
        if(!Ask((g.Enabled?"停用":"启用")+"「"+g.Title+"」的记录规则？现有场次会保留。"))return;
        Job(async delegate{await Agent.Cli(g.Enabled?"disable":"enable",g.Id);Tell("游戏规则已更新");});
    }
    void Toggle(){
        if(!data.Library.Any(g=>g.Enabled)&&!data.Running){Go(5);Tell("请先登记或启用一款游戏");Draw();return;}
        bool on=!data.Running;
        Job(async delegate{await Agent.SetRecording(on);prefs.Paused=!on;prefs.Resume=on;prefs.Save();nextProtection=DateTime.MinValue;Tell(on?"后台记录已启动":"已暂停计时和同步，存档保护仍会收尾");});
    }
    void Export(string payload){
        if(working||preview||!ready)return;
        var d=new SaveFileDialog{Title="导出到数据目录以外的新 ZIP 文件",Filter="ZIP 文件 (*.zip)|*.zip",DefaultExt=".zip",AddExtension=true,FileName="PlayLog-PC-"+DateTime.Now.ToString("yyyyMMdd-HHmmss")+".zip",OverwritePrompt=false,RestoreDirectory=true};
        if(d.ShowDialog(this)!=true)return;
        Job(async delegate{
            if(!d.FileName.EndsWith(".zip",StringComparison.OrdinalIgnoreCase))throw new Exception("请选择 .zip 文件名。");
            await Agent.Export(d.FileName,payload);
            MessageBox.Show(this,"档案已保存并校验。请将此文件传给自己的 iPhone。\n\n"+d.FileName,"PlayLog");
        });
    }
    void Login(){
        if(!Ask(login?"关闭此设备的登录自启动？":"登录 Windows 后自动在托盘中打开 PlayLog？将保留上次的暂停状态。"))return;
        Job(async delegate{await ChangeLogin();Tell("登录启动设置已更新");});
    }
    void Doctor(){
        Job(async delegate{
            var result=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(await Agent.Cli("archive-doctor"));
            MessageBox.Show(this,(bool)result["healthy"]?"本地档案校验通过。":"本地档案存在异常。请先保留整个目录，再检查备份。","PlayLog");
        });
    }
    async void Init(){
        if(working||preview)return;
        try{
            working=true;error="";Draw();
            await Task.Run(()=>Agent.Verify());
            await Agent.Cli("status");
            prefs=Preferences.Load();
            try{book=DeskBook.Load();}
            catch(Exception){MessageBox.Show(this,"个人备注文件无法读取。原文件会保留，自动记录仍可用。请先退出并备份数据目录，检查 desktop-journal.json 和 .previous 副本。","PlayLog");}
            data=await Task.Run(()=>Agent.Read());ready=true;
            if(data.Library.Count==0||(!prefs.Approved&&!prefs.Resume&&prefs.Auto))page=5;
            Hook();initialized=true;
            if(!prefs.Auto&&(prefs.Approved||prefs.Resume)&&!prefs.Paused&&data.Library.Any(g=>g.Enabled)&&!Agent.Recording&&!Agent.Held("tray.lock"))await Agent.SetRecording(true);
        }catch(Exception e){error=e.Message;if(Opacity==0){Opacity=1;ShowInTaskbar=true;Show();}}
        finally{working=false;Draw();if(initialized){if(prefs.Auto)ScanNow(true);Refresh();Pump();}}
    }
    async void Refresh(){
        if(working||reading||preview||!initialized||scanning||!IsEnabled)return;
        reading=true;
        try{
            var next=await Task.Run(()=>Agent.Read());
            if(working)return;
            bool previousLogin=login;
            if(page==4)login=LoginStatus()||(bool)new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(await Agent.Cli("autostart-status"))["enabled"];
            if(working)return;
            bool changed=!ready||error!=""||data.Total!=next.Total||data.Library.Count!=next.Library.Count||data.Running!=next.Running||(page==0&&(next.Active.Count>0||data.Active.Count>0))||login!=previousLogin||page==3||message!=""||
                next.Library.Where((g,i)=>data.Library[i].Title!=g.Title||data.Library[i].Enabled!=g.Enabled||data.Library[i].Shots!=g.Shots||data.Library[i].Saves!=g.Saves||data.Library[i].Videos!=g.Videos||data.Library[i].Protected!=g.Protected||SavesStatus(data.Library[i])!=SavesStatus(g)).Any();
            data=next;ready=true;error="";if(titles.Count>0)Decorate();
            if(changed&&!(page==5&&KeyboardFocusOnInput())){Draw();if(DateTime.Now>=reset)message="";}
        }catch(Exception e){error=e.Message;Draw();}
        finally{reading=false;}
    }
    public Dashboard(bool design=false){
        preview=design;
        if(!preview&&Environment.GetCommandLineArgs().Contains("--background")){
            ShowActivated=false;ShowInTaskbar=false;Opacity=0;
        }
        Title="PlayLog  ·  Windows Agent";
        var bounds=SystemParameters.WorkArea;
        var scale=Math.Min(1,Math.Min(bounds.Width/W,bounds.Height/H)*.96);
        Width=W*scale;Height=H*scale;MinWidth=Math.Min(920,Width);MinHeight=Math.Min(590,Height);
        WindowStartupLocation=WindowStartupLocation.CenterScreen;
        WindowStyle=WindowStyle.None;ResizeMode=ResizeMode.CanResize;Background=B(Bg);
        WindowChrome.SetWindowChrome(this,new WindowChrome{ResizeBorderThickness=new Thickness(5),CaptionHeight=0,GlassFrameThickness=new Thickness(0),CornerRadius=new CornerRadius(0),UseAeroCaptionButtons=false});
        surface.Background=B(Bg);
        TextOptions.SetTextFormattingMode(surface,TextFormattingMode.Ideal);
        var host=new Grid{ClipToBounds=true,UseLayoutRounding=true};
        surface.VerticalAlignment=VerticalAlignment.Top;
        surface.HorizontalAlignment=HorizontalAlignment.Center;
        host.Children.Add(surface);Content=host;
        if(!preview)host.SizeChanged+=(o,e)=>FitHost();
        using(var f=typeof(Dashboard).Assembly.GetManifestResourceStream("twilight.png")){
            scene.BeginInit();scene.CacheOption=BitmapCacheOption.OnLoad;scene.StreamSource=f;scene.EndInit();scene.Freeze();
        }
        surface.MouseLeftButtonDown+=(o,e)=>{var pt=e.GetPosition(surface);if(pt.Y<36&&pt.X<surface.Width-135){if(e.ClickCount==2)ToggleSize();else if(e.LeftButton==MouseButtonState.Pressed)DragMove();}};
        Closing+=(o,e)=>{if(working||scanning||taking){e.Cancel=true;HideToTray();return;}if(!quitting&&tray!=null&&ready&&(Agent.Recording||prefs.Approved||data.Library.Any(g=>g.Protected>0))){e.Cancel=true;HideToTray();}};
        Closed+=(o,e)=>{timer.Stop();quitting=true;RestartExtras();Unhook();};
        timer.Tick+=(o,e)=>{RunProtection();if(ready&&prefs.Auto&&!scanning&&!working&&DateTime.UtcNow>nextScan)ScanNow(false);Pump();if(IsVisible&&WindowState!=WindowState.Minimized)Refresh();};
        StateChanged+=(o,e)=>{if(WindowState!=WindowState.Minimized)Refresh();};
        if(!preview)Loaded+=(o,e)=>{Init();timer.Start();};
    }
    public FrameworkElement RenderPreview(Snapshot sample,int tab){
        if(!preview)throw new InvalidOperationException();
        data=sample;ready=true;page=tab;list=null;offset=0;
        Draw();surface.Measure(new Size(W,H));surface.Arrange(new Rect(0,0,W,H));surface.UpdateLayout();return surface;
    }
    [STAThread]public static void Main(){
        bool first;
        using(var mutex=new System.Threading.Mutex(true,@"Local\PlayLogAutoDesktop2-"+AppKey,out first)){
            if(!first){try{using(var handle=System.Threading.EventWaitHandle.OpenExisting(ShowEvent))handle.Set();}catch{MessageBox.Show("PlayLog 已在任务栏运行。","PlayLog");}return;}
            var app=new Application();
            try{app.Run(new Dashboard());}catch(Exception ex){MessageBox.Show(ex.GetBaseException().Message,"PlayLog");}
        }
    }
}
