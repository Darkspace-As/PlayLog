using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Input;
using System.Windows.Threading;
using System.Collections.Generic;

public partial class Dashboard {
    Grid discoveryGrid;
    string query="",selectedSource="";
    double scanPosition;
    ListBox results;
    bool restoreListFocus;
    static string KeyFor(Detection d){return d.Provider+"|"+d.Product+"|"+d.Root+"|"+d.Target;}
    static string Why(Detection d){return d.Bound?"已登记":d.Reliable?"可靠待登记":d.Choices.Count==0?"缺少程序":d.Choices.Count>1?"多个程序":"待确认";}
    static Border PanelCard(UIElement child){
        return new Border{BorderBrush=B(Line),BorderThickness=new Thickness(1),CornerRadius=new CornerRadius(14),Background=B(Card),Child=child};
    }
    static TextBlock Compact(string value,double size,string color,bool bold=false){
        return new TextBlock{Text=value,Foreground=B(color),FontSize=size,FontFamily=bold?Bold:Body,FontWeight=bold?FontWeights.SemiBold:FontWeights.Normal,TextTrimming=TextTrimming.CharacterEllipsis,ToolTip=value,Margin=new Thickness(0,2,8,2)};
    }
    static T Cell<T>(Grid grid,T node,int col,int row=0) where T:UIElement{
        grid.Children.Add(node);Grid.SetColumn(node,col);Grid.SetRow(node,row);return node;
    }
    static Grid CandidateGrid(){
        var grid=new Grid{Margin=new Thickness(14,0,10,0)};
        foreach(double w in new[]{56.0,0,139,112})grid.ColumnDefinitions.Add(new ColumnDefinition{Width=w==0?new GridLength(1,GridUnitType.Star):new GridLength(w)});
        return grid;
    }
    sealed class Choice {
        public Dashboard Owner;public Detection Source;public Item Work;
        public override string ToString(){return Source.Title+"  "+Why(Source);}
    }
    public sealed class CandidateRow:Border {
        public CandidateRow(){
            DataContextChanged+=(s,e)=>{
                var r=DataContext as Choice;if(r==null){Child=null;return;}
                var d=r.Source;var grid=CandidateGrid();Child=grid;Height=74;BorderThickness=new Thickness(0,0,0,1);BorderBrush=B(Line);
                var icon=r.Owner.NativeIcon(d.Target);
                if(icon==null)icon=r.Owner.Picture(r.Owner.CoverFor(r.Work,d.Provider=="Steam"?d.Product:""));
                var box=Cell(grid,new Border{Height=42,Width=42,CornerRadius=new CornerRadius(9),Background=B("#252E42"),HorizontalAlignment=HorizontalAlignment.Left},0);
                if(icon!=null)box.Child=new Image{Source=icon,Stretch=Stretch.Uniform};
                else box.Child=new TextBlock{Text="—",HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center,Foreground=B(Muted)};
                var name=Cell(grid,new StackPanel{VerticalAlignment=VerticalAlignment.Center},1);
                name.Children.Add(Compact(r.Work!=null?r.Work.Display:d.Title,15,Ink,true));
                name.Children.Add(Compact(d.Target==""?"本体不可用":Path.GetFileName(d.Target),12,Dim));
                var info=Cell(grid,new StackPanel{VerticalAlignment=VerticalAlignment.Center},2);
                info.Children.Add(Compact(d.Name,14,Ink,true));info.Children.Add(Compact(d.BuildText,12,Dim));
                Cell(grid,Compact(Why(d),13,d.Bound?Mint:d.Reliable?"#B4C7FF":"#F4C787",true),3).VerticalAlignment=VerticalAlignment.Center;
            };
        }
    }
    void BuildDiscovery(){
        bool focus=restoreListFocus;
        if(results!=null)scanPosition=ScrollOffset(results,scanPosition);
        var grid=new Grid{Width=surface.Width-X-34,Height=surface.Height-193};
        discoveryGrid=grid;
        Add(surface,grid,X,168);
        grid.ColumnDefinitions.Add(new ColumnDefinition());
        grid.ColumnDefinitions.Add(new ColumnDefinition{Width=new GridLength(283)});
        grid.RowDefinitions.Add(new RowDefinition{Height=new GridLength(72)});
        grid.RowDefinitions.Add(new RowDefinition());
        var banner=new DockPanel{Margin=new Thickness(1,0,0,16)};
        Grid.SetColumnSpan(Cell(grid,banner,0),2);
        var actions=new Canvas{Width=294};DockPanel.SetDock(actions,Dock.Right);banner.Children.Add(actions);
        Btn(actions,0,6,125,42,"位置与提示",null,Scope);
        Btn(actions,136,6,158,42,prefs.Approved?"管理自动化":"启用自动记录",null,Configure,true);
        var search=new TextBox{Text=query,FontSize=15,Width=228,Height=40,MaxLength=140,Padding=new Thickness(10,6,10,6),VerticalContentAlignment=VerticalAlignment.Center,Background=B(Card),Foreground=B(Ink),CaretBrush=B(Mint),BorderBrush=B(Line),ToolTip="搜索游戏名、商品编号或程序"};
        DockPanel.SetDock(search,Dock.Left);banner.Children.Add(search);
        var status=new StackPanel{Margin=new Thickness(18,1,10,0),VerticalAlignment=VerticalAlignment.Center};banner.Children.Add(status);
        var summary=Compact("",15,Ink,true);status.Children.Add(summary);
        status.Children.Add(Compact(scanning?"正在扫描…":(scannedAt==default(DateTime)?"尚未扫描":scannedAt.ToString("HH:mm")+" 已扫描")+"    ·    "+catalog.Issues.Count+" 条提示    ·    "+(prefs.Auto?"定期复扫":"手动复扫"),12,Dim));
        var left=new Grid{Margin=new Thickness(0,6,0,7)};
        left.RowDefinitions.Add(new RowDefinition{Height=new GridLength(44)});left.RowDefinitions.Add(new RowDefinition());
        var header=Cell(left,CandidateGrid(),0);
        string[] labels={"","游戏与实际程序","平台与版本","识别状态"};
        for(int i=1;i<4;i++)Cell(header,Compact(labels[i],13,Dim,true),i).VerticalAlignment=VerticalAlignment.Center;
        Cell(grid,PanelCard(left),0,1);
        var detail=new StackPanel{Margin=new Thickness(18,20,16,12)};
        var card=Cell(grid,PanelCard(new ScrollViewer{Content=detail,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled}),1,1);card.Margin=new Thickness(15,0,0,0);
        var box=Cell(left,new ListBox{Background=Brushes.Transparent,BorderThickness=new Thickness(0),HorizontalContentAlignment=HorizontalAlignment.Stretch,VerticalContentAlignment=VerticalAlignment.Top,Padding=new Thickness(0),ItemTemplate=new DataTemplate{VisualTree=new FrameworkElementFactory(typeof(CandidateRow))}},0,1);
        results=box;box.Name="CandidateList";
        ScrollViewer.SetHorizontalScrollBarVisibility(box,ScrollBarVisibility.Disabled);
        VirtualizingPanel.SetIsVirtualizing(box,true);VirtualizingPanel.SetVirtualizationMode(box,VirtualizationMode.Recycling);
        var itemStyle=new Style(typeof(ListBoxItem));itemStyle.Setters.Add(new Setter(Control.PaddingProperty,new Thickness(0)));
        itemStyle.Setters.Add(new Setter(Control.HorizontalContentAlignmentProperty,HorizontalAlignment.Stretch));
        var border=new FrameworkElementFactory(typeof(Border));border.SetValue(Border.BackgroundProperty,Brushes.Transparent);border.Name="line";
        border.AppendChild(new FrameworkElementFactory(typeof(ContentPresenter)));
        var tpl=new ControlTemplate(typeof(ListBoxItem)){VisualTree=border};
        foreach(var selector in new[]{UIElement.IsMouseOverProperty,ListBoxItem.IsSelectedProperty}){
            var trigger=new Trigger{Property=selector,Value=true};
            trigger.Setters.Add(new Setter(Border.BackgroundProperty,B(selector==ListBoxItem.IsSelectedProperty?"#213D42":"#242D41"),"line"));tpl.Triggers.Add(trigger);
        }
        itemStyle.Setters.Add(new Setter(Control.TemplateProperty,tpl));box.ItemContainerStyle=itemStyle;
        var empty=Cell(left,Compact("未匹配到安装项",15,Dim),0,1);empty.HorizontalAlignment=HorizontalAlignment.Center;empty.VerticalAlignment=VerticalAlignment.Center;
        Action current=()=>{
            var r=box.SelectedItem as Choice;if(r==null)return;
            if(r.Work!=null&&r.Source.Bound)GameInfo(r.Work);else BindChoice(r.Source);
        };
        Action show=()=>{
            detail.Children.Clear();
            var r=box.SelectedItem as Choice;
            if(r==null){Label(detail,"选择安装项",17,Ink,true);Label(detail,"选择左侧记录，会在这里显示识别依据。无安装的作品请到游戏库查看历史。");Actions(detail,Act("查看游戏库",()=>Go(1)));return;}
            var d=r.Source;selectedSource=KeyFor(d);
            Label(detail,Why(d),13,Mint,true);
            Label(detail,r.Work!=null?r.Work.Display:d.Title,19,Ink,true);
            Label(detail,d.Name+(d.Product==""?"":"    ·    "+d.Product),14,Ink);
            Label(detail,d.BuildText,13);
            Label(detail,d.Reason!=""?d.Reason:d.Bound?"已关联档案。可从原平台启动。":"来自安装清单，确认后即可记录。");
            if(d.Target!="")Label(detail,Path.GetFileName(d.Target),14,Ink,true).ToolTip=d.Target;
            Actions(detail,Act(d.Bound?"查看档案":"核对程序",current));
            if(!d.Bound&&d.Reliable)Actions(detail,Act("登记全部可靠项",ConfirmReliable));
            if(r.Work!=null)Label(detail,LibraryTime(r.Work)+"    ·    "+(TimeSource(r.Work)>=0?"Steam 累计":"本机记录"));
        };
        box.SelectionChanged+=(s,e)=>show();box.MouseDoubleClick+=(s,e)=>current();
        box.KeyDown+=(s,e)=>{if(e.Key==Key.Enter){e.Handled=true;current();}};
        var games=data.Library.ToDictionary(g=>g.Id);
        var options=catalog.Games.Where(g=>Matches(g,filter)).OrderBy(g=>g.Bound).Select(g=>new Choice{Owner=this,Source=g,Work=games.ContainsKey(g.GameId)?games[g.GameId]:null}).ToList();
        Action refresh=()=>{
            var rows=options.Where(r=>new[]{r.Source.Title,r.Source.Product,Path.GetFileName(r.Source.Target),r.Work==null?"":r.Work.Display}.Any(s=>s.IndexOf(query.Trim(),StringComparison.OrdinalIgnoreCase)>=0)).ToList();
            box.ItemsSource=rows;empty.Visibility=rows.Count>0?Visibility.Hidden:Visibility.Visible;
            summary.Text=rows.Count+" 项   ·   "+rows.Count(x=>x.Source.Bound)+" 已登记   ·   "+rows.Count(x=>!x.Source.Bound)+" 待确认";
            box.SelectedItem=rows.FirstOrDefault(x=>KeyFor(x.Source)==selectedSource)??rows.FirstOrDefault();show();
        };
        var hint=new TextBlock{Text="搜索名称、编号或程序",Margin=new Thickness(12,0,0,18),IsHitTestVisible=false,FontSize=14,VerticalAlignment=VerticalAlignment.Center,Foreground=B(Dim)};
        Cell(grid,hint,0);hint.Visibility=query==""?Visibility.Visible:Visibility.Collapsed;
        search.TextChanged+=(s,e)=>{query=search.Text;hint.Visibility=query==""?Visibility.Visible:Visibility.Collapsed;scanPosition=0;refresh();};
        refresh();
        if(scanPosition>0||focus)Dispatcher.BeginInvoke(DispatcherPriority.Loaded,new Action(()=>{
            if(page!=5||results!=box)return;
            if(focus)box.Focus();
            var scroll=ScrollChild(box);if(scroll!=null)scroll.ScrollToVerticalOffset(scanPosition);
        }));
    }
    static ScrollViewer ScrollChild(DependencyObject d){
        if(d is ScrollViewer)return (ScrollViewer)d;
        for(int i=0;i<VisualTreeHelper.GetChildrenCount(d);i++){var child=ScrollChild(VisualTreeHelper.GetChild(d,i));if(child!=null)return child;}
        return null;
    }
    static double ScrollOffset(ListBox box,double fallback){var s=ScrollChild(box);return s==null?fallback:s.VerticalOffset;}
    void ConfirmReliable(){
        if(scanning||working)return;
        var items=results.Items.Cast<Choice>().Where(c=>!c.Source.Bound&&c.Source.Reliable&&c.Source.Target!="").ToArray();
        if(items.Length==0||!Ask("确认登记当前结果中的 "+items.Length+" 个可靠项？\n"+string.Join("、",items.Take(8).Select(x=>x.Source.Title))+(items.Length>8?"…":"")))return;
        Job(async delegate{
            int added=0;
            foreach(var item in items)try{await Agent.Bind(item.Source,item.Source.Target);added++;}catch{catalog.Warn("程序已变化或存在冲突 · "+item.Source.Title);}
            Tell("已登记 "+added+" 项，"+(items.Length-added)+" 项需检查。");
        });
    }
}
