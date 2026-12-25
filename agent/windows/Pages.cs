using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

public partial class Dashboard {
    static void Columns(Grid g,params double[] widths){
        foreach(double width in widths)g.ColumnDefinitions.Add(new ColumnDefinition{Width=width<=0?new GridLength(width==0?1:-width,GridUnitType.Star):new GridLength(width)});
    }
    static TextBlock Metric(Panel p,string title,string value,string note=""){
        var stack=new StackPanel();
        var box=Pop(p,CardOf(stack,14));box.Margin=new Thickness(0,0,10,12);
        Pop(stack,Compact(title,12,Dim));
        var v=Pop(stack,Compact(value,17,Ink,true));v.Margin=new Thickness(0,5,0,1);
        if(note!="")Pop(stack,Compact(note,12,Dim));
        return v;
    }
    string PlatformTime(Item g){
        int i=TimeSource(g);
        return i>=0?g.History[i]/60+" 小时 "+g.History[i]%60+" 分":g.History.Count>1?"多份历史":"未知";
    }
    void Chart(Panel p,IEnumerable<Round> sessions){
        var rounds=sessions.Where(r=>!book.Note(r.Id).Excluded).ToList();
        var grid=new UniformGrid{Columns=7,Margin=new Thickness(0,5,0,6)};
        var dates=Enumerable.Range(-6,7).Select(i=>DateTime.Today.AddDays(i)).ToList();
        var values=dates.Select(d=>rounds.Where(r=>r.Start.Date==d).Sum(r=>r.Ms)).ToArray();
        long max=Math.Max(1,values.Max());
        for(int i=0;i<7;i++){
            var bar=Pop(grid,new StackPanel{HorizontalAlignment=HorizontalAlignment.Center});
            var label=values[i]>0?TimeCode(values[i]):"无观察场次";
            var rail=Pop(bar,new Grid{Height=112,Width=22,ToolTip=dates[i].ToString("d")+"   "+label});
            Pop(rail,new Border{Background=B("#252E42"),CornerRadius=new CornerRadius(7)});
            if(values[i]>0)Pop(rail,new Border{Height=Math.Max(4,112.0*values[i]/max),VerticalAlignment=VerticalAlignment.Bottom,Background=B(Mint),CornerRadius=new CornerRadius(7)});
            Pop(bar,new TextBlock{Text=dates[i].ToString("M/d"),Foreground=B(Dim),HorizontalAlignment=HorizontalAlignment.Center,FontSize=12,Margin=new Thickness(0,9,0,0)});
        }
        p.Children.Add(grid);
        Label(p,values.Sum()>0?"本周观察   "+TimeCode(values.Sum())+"    /    按开始日归集":"近七天暂无已结束场次",13,Dim).Margin=new Thickness(0,10,0,0);
    }
    void Overview(){
        var root=new StackPanel();
        PageHeader(root,DateTime.Now.ToString("yyyy 年 M 月 d 日")+"   /   本机游戏档案",Act("发现游戏",()=>Go(5)),Act("采集状态",Tasks));
        var current=data.Active.FirstOrDefault();
        var hero=Banner(prefs,contentWidth-12,245);
        hero.Margin=new Thickness(0,0,10,16);root.Children.Add(hero);
        var text=Pop(hero,new StackPanel{Margin=new Thickness(26,25,20,15),MaxWidth=Math.Max(255,contentWidth*.47),HorizontalAlignment=HorizontalAlignment.Left});
        Pop(text,White(current!=null?"●   正在记录    /    "+SourceName(current.Game):data.Running?"●   记录器已启动":"●   计时已暂停",14,"#77F0D5"));
        Pop(text,White(current!=null?current.Game.Display:data.Running?"照常启动游戏即可":"准备好就继续",26,"#FFFFFF"));
        Pop(text,White(current!=null?TimeCode(current.Ms):"只观察已确认的游戏程序",current!=null?32:16,"#EEF5FF"));
        if(current!=null){
            var g=current.Game;var manual=book.Card(g.Id).ManualMinutes;
            Pop(text,White("本机 "+(g.Count>0?TimeCode(g.Total):"未知")+"    平台 "+PlatformTime(g)+(manual.HasValue?"    补录 "+manual+" 分钟":""),12,"#BCDAEB"));
        }
        Actions(text,Act(data.Library.Count==0?"查看扫描结果":data.Running?"暂停记录":"开始记录",()=>{if(data.Library.Count==0)Go(5);else Toggle();}),Act(current!=null?"打开档案":"检查存档",()=>{if(current!=null)GameInfo(current.Game);else AuditList();}));
        var metrics=Pop(root,new UniformGrid{Columns=narrow?2:4});
        Metric(metrics,"游戏库",data.Library.Count+" 款","可用本体  "+data.Library.Count(g=>g.Installed));
        Metric(metrics,"本机已结束",data.Total+" 场",data.Total==0?"尚无已结束场次":TimeCode(data.Library.Sum(g=>g.Total)));
        var latest=data.Library.Select(g=>g.LastBackup).Max();
        Metric(metrics,"存档保护",data.Library.Count(g=>g.BackupCount>0)+" 款已有备份",data.Library.Sum(g=>g.BackupCount)+" 版   ·   "+(latest.HasValue?latest.Value.ToString("MM.dd HH:mm"):catalog.Saves.Count+" 款已检查"));
        Metric(metrics,"截图与录像",data.Library.Sum(g=>g.Shots+g.Videos)+" 项",catalog.Inbox.Count(x=>x.Game=="")+" 项待匹配");
        var detail=Pop(root,new UniformGrid{Columns=narrow?1:2});
        var recent=Section(detail,"最近游玩");
        foreach(var row in data.Recent.Take(3)){
            var line=Pop(recent,new DockPanel{Margin=new Thickness(0,4,0,11),Cursor=Cursors.Hand});
            var icon=new Canvas{Width=54,Height=43};Tile(icon,0,0,42,0,row.Game);DockPanel.SetDock(icon,Dock.Left);line.Children.Add(icon);
            var d=Pop(line,Compact(TimeCode(row.Ms),14,Ink,true));DockPanel.SetDock(d,Dock.Right);
            var captions=Pop(line,new StackPanel());Pop(captions,Compact(row.Game.Display,14,Ink,true));Pop(captions,Compact(DateFor(row.Start),12,Dim));
            line.MouseLeftButtonUp+=delegate{GameInfo(row.Game);};
        }
        if(data.Recent.Count==0)Label(recent,"下一次游戏结束后，观察时长和场次会展示在这里。");
        Actions(recent,Act("全部记录",()=>Go(2)));
        var activity=Section(detail,"游玩趋势    /    近七天");
        Chart(activity,data.ThisWeek);
        StackView(root);
    }
    static TextBlock White(string s,double size,string color){
        return new TextBlock{Text=s,Foreground=new SolidColorBrush(ColorOf(color)),FontSize=size,FontFamily=Bold,FontWeight=FontWeights.SemiBold,Margin=new Thickness(0,0,0,8),TextTrimming=TextTrimming.CharacterEllipsis,ToolTip=s};
    }
    ListBox shelf;
    double shelfTop;
    string shelfSelection="";
    void SaveShelf(){
        if(shelf.SelectedItem is LibraryEntry)shelfSelection=((LibraryEntry)shelf.SelectedItem).Game.Id;
        var viewer=Descendant<ScrollViewer>(shelf);
        if(viewer!=null)shelfTop=viewer.VerticalOffset;
    }
    static T Descendant<T>(DependencyObject parent)where T:DependencyObject{
        for(int i=0;i<VisualTreeHelper.GetChildrenCount(parent);i++){
            var child=VisualTreeHelper.GetChild(parent,i);
            var match=child as T??Descendant<T>(child);
            if(match!=null)return match;
        }
        return null;
    }
    void UpdateLiveRows(){
        foreach(var pair in liveLabels){
            var current=data.Library.FirstOrDefault(g=>g.Id==pair.Key);
            if(current!=null)pair.Value.Text=Timing(current);
        }
    }
    sealed class LibraryEntry{
        public Dashboard Host;public Item Game;
        public override string ToString(){return Game.Display;}
    }
    public class WorkRow:Border{
        public WorkRow(){
            DataContextChanged+=(o,e)=>{
                var entry=DataContext as LibraryEntry;
                if(entry==null){Child=null;return;}
                var host=entry.Host;var g=entry.Game;
                var grid=new Grid{Margin=new Thickness(12,8,8,8)};
                Columns(grid,65,-1.7,-1.1,-1.3,host.narrow?0:98);
                if(host.narrow)grid.ColumnDefinitions.RemoveAt(4);
                Child=grid;Height=host.prefs.Dense?78:93;
                BorderThickness=new Thickness(0,0,0,1);BorderBrush=B(Line);
                var cover=Cell(grid,new Canvas{Width=55,Height=54,HorizontalAlignment=HorizontalAlignment.Left,VerticalAlignment=VerticalAlignment.Center},0);
                host.Tile(cover,0,0,52,0,g);
                var col=Cell(grid,new StackPanel{VerticalAlignment=VerticalAlignment.Center},1);
                var title=Compact((host.book.Card(g.Id).Star?"★  ":"")+g.Display,15,host.book.Card(g.Id).Star?Mint:Ink,true);
                Pop(col,title);
                Pop(col,Compact(SourceName(g)+"   ·   "+(g.Installed?host.BuildLabel(g):"历史 / 离线"),12,Dim));
                var state=Pop(col,Compact(host.Timing(g),13,g.Installed?Mint:Muted,true));
                host.liveLabels[g.Id]=state;
                var stats=Cell(grid,new StackPanel{VerticalAlignment=VerticalAlignment.Center},2);
                Pop(stats,Compact("本机   "+(g.Count==0?"未知":TimeCode(g.Total)),14,Ink,true));
                Pop(stats,Compact("平台   "+host.PlatformTime(g),12,Dim));
                var manual=host.book.Card(g.Id).ManualMinutes;
                if(manual.HasValue)Pop(stats,Compact("补录   "+manual+" 分钟",12,Dim));
                var saves=Cell(grid,new StackPanel{VerticalAlignment=VerticalAlignment.Center},3);
                Pop(saves,Compact(host.SaveSummary(g),13,Ink,true));
                Pop(saves,Compact(host.SaveReason(g),12,g.Protected>0?Mint:Dim));
                if(!host.narrow){
                    var action=Cell(grid,new Canvas{Height=36,VerticalAlignment=VerticalAlignment.Center},4);
                    host.Btn(action,0,0,91,36,"查看档案",null,()=>host.GameInfo(g));
                }
                Cursor=Cursors.Hand;
            };
            MouseLeftButtonUp+=(o,e)=>{var row=DataContext as LibraryEntry;if(!e.Handled&&row!=null){e.Handled=true;row.Host.GameInfo(row.Game);}};
        }
    }
    string libraryPlatform="";
    bool InLibrary(Item x){
        if(libraryPlatform!=""&&x.Source!=libraryPlatform)return false;
        switch(availability){
            case 1:return x.Installed;
            case 2:return !x.Installed;
            case 3:return !x.Installed&&x.Paths.Count==0&&x.History.Count>0;
            case 4:return !x.Installed&&x.History.Count==0&&(x.BackupCount>0||x.Protected>0);
            case 5:return !x.Installed&&x.Paths.Count>0;
            default:return true;
        }
    }
    void LibraryPage(){
        var body=new DockPanel();ShowPage(body);
        var head=new StackPanel();DockPanel.SetDock(head,Dock.Top);body.Children.Add(head);
        PageHeader(head,"共 "+data.Library.Count+" 款    ·    本次与累计分开显示",Act("整库存档检查",AuditList),Act("发现游戏",()=>Go(5)));
        var bar=Pop(head,new WrapPanel{Margin=new Thickness(0,0,0,8)});
        var search=SearchBox(bar,draft,"名称、别名或编号",196);
        Action reload=()=>{shelfTop=0;shelfSelection="";libPage=0;Draw();};
        search.TextChanged+=delegate{draft=search.Text;if(draft==""&&libraryTerm!=""){libraryTerm="";reload();}};
        search.KeyDown+=(o,e)=>{if(e.Key==Key.Enter){libraryTerm=draft.Trim();e.Handled=true;reload();}};
        Tab(bar,"搜索",false,()=>{libraryTerm=draft.Trim();reload();});
        Choices(bar,new[]{"全部作品","已安装","仅历史 / 离线","仅历史","仅存档","位置离线"},availability,v=>{availability=v;reload();});
        Choices(bar,new[]{"收藏","仅收藏"},favourites?1:0,v=>{favourites=v==1;reload();});
        var platforms=new[]{"所有平台"}.Concat(data.Library.Select(x=>x.Source).Distinct().OrderBy(x=>x)).ToArray();
        Choices(bar,platforms,Math.Max(0,Array.IndexOf(platforms,libraryPlatform)),v=>{libraryPlatform=v==0?"":platforms[v];reload();});
        for(int i=0;i<3;i++){
            int n=i;Tab(bar,new[]{"最近玩","名称","时长"}[i],ordering==i,()=>{ordering=n;reload();});
        }
        var rows=SortGames(data.Library.Where(InLibrary),book,ordering,libraryTerm,favourites)
            .Select(x=>new LibraryEntry{Game=x,Host=this}).ToList();
        var box=new ListBox{Background=Brushes.Transparent,HorizontalContentAlignment=HorizontalAlignment.Stretch,VerticalContentAlignment=VerticalAlignment.Top,BorderThickness=new Thickness(0),ItemTemplate=new DataTemplate{VisualTree=new FrameworkElementFactory(typeof(WorkRow))}};
        ScrollViewer.SetCanContentScroll(box,true);ScrollViewer.SetHorizontalScrollBarVisibility(box,ScrollBarVisibility.Disabled);
        VirtualizingStackPanel.SetIsVirtualizing(box,true);VirtualizingStackPanel.SetVirtualizationMode(box,VirtualizationMode.Recycling);
        box.Resources[SystemColors.HighlightBrushKey]=B("#213D42");box.Resources[SystemColors.InactiveSelectionHighlightBrushKey]=B("#213D42");
        box.ItemsSource=rows;shelf=box;
        box.SelectedItem=rows.FirstOrDefault(r=>r.Game.Id==shelfSelection);
        box.KeyDown+=(o,e)=>{if(e.Key==Key.Enter&&box.SelectedItem!=null){e.Handled=true;GameInfo(((LibraryEntry)box.SelectedItem).Game);}};
        if(rows.Count==0){Label(body,"没有匹配的作品。清空搜索或调整筛选条件。");return;}
        body.Children.Add(CardOf(box,4));
        box.Loaded+=delegate{var v=Descendant<ScrollViewer>(box);if(v!=null&&shelfTop>0)v.ScrollToVerticalOffset(shelfTop);};
    }
}
