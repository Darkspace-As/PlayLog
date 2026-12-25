using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Threading;
using System.Threading.Tasks;

public partial class Dashboard {
    void GameInfo(Item g,int selectedTab=0){
        Remember();
        StackPanel p;
        var w=Popup(g.Display,944,845,out p);
        p.Children.Clear();
        var header=Pop(p,new Grid{Margin=new Thickness(0,0,0,13)});
        Columns(header,115,0,240);
        var cover=Cell(header,new Border{Width=97,Height=132,HorizontalAlignment=HorizontalAlignment.Left,CornerRadius=new CornerRadius(11),Background=B(Card)},0);
        var art=Picture(CoverFor(g));
        if(art!=null)cover.Background=new ImageBrush(art){Stretch=Stretch.UniformToFill};
        else {var tile=new Canvas{Width=60,Height=60};Tile(tile,0,0,60,0,g);cover.Child=tile;}
        var info=Cell(header,new StackPanel{VerticalAlignment=VerticalAlignment.Center},1);
        Pop(info,Compact(SourceName(g)+"    /    "+BuildLabel(g),13,Mint,true));
        var title=Pop(info,Compact((book.Card(g.Id).Star?"★  ":"")+g.Display,23,Ink,true));
        title.ToolTip=g.Display;
        var last=Agent.HistoryPage(new[]{g},null,null,"",0,1).FirstOrDefault();
        Pop(info,Compact((last==null?"尚无本机场次":"最近游玩   "+DateFor(last.Start))+"     ·     "+g.Shots+" 图   "+g.Videos+" 录像",13,Dim));
        Actions(info,Act("编辑作品",()=>{w.Close();Edit(g);}),Act("查看素材",()=>{Gallery(g,"media");}));
        string wide=LocalExtras.Art(g.Id,new StoreRecord{Cover=Store(g).Banner});
        var image=Cell(header,new Border{Height=122,CornerRadius=new CornerRadius(11),Margin=new Thickness(8,0,0,0)},2);
        if(wide!="")try{image.Background=new ImageBrush(Covers.Read(wide,680)){Stretch=Stretch.UniformToFill};}catch{}
        if(image.Background==null)image.Background=new ImageBrush(headerArt.Value){Stretch=Stretch.UniformToFill,AlignmentX=AlignmentX.Right};
        var metrics=Pop(p,new UniformGrid{Columns=4});
        var live=Metric(metrics,"本次记录",Timing(g));
        var total=Metric(metrics,"本机已结束",g.Count>0?TimeCode(g.Total):"未知");
        var platform=Metric(metrics,"平台历史",PlatformTime(g));
        platform.ToolTip=string.Join("\n",g.Accounts);
        var protectedLabel=Metric(metrics,"存档备份",g.BackupCount+" 版 · "+SavesStatus(g));
        var tabs=Pop(p,new WrapPanel{Margin=new Thickness(0,1,0,6)});
        var content=Pop(p,new StackPanel());
        w.SizeChanged+=(o,e)=>{
            bool small=w.ActualWidth<794;
            header.ColumnDefinitions[2].Width=new GridLength(small?0:240);
            image.Visibility=small?Visibility.Collapsed:Visibility.Visible;
            metrics.Columns=small?2:4;
        };
        Action<int> select=null;
        select=tab=>{
            content.Children.Clear();tabs.Children.Clear();int i=0;
            foreach(string text in new[]{"概览","游玩","成就","素材","存档","来源与诊断"}){
                int n=i++;Tab(tabs,text,n==tab,()=>select(n));
            }
            var panel=Section(content,"");
            if(tab==0){
                Profile(panel,g);
                Actions(panel,Act("成就与进度",()=>{ShowFacts(g);}),Act("存档与恢复",()=>select(4)),Act("检查这款游戏",()=>{w.Close();InspectLibrary(g.Id);}));
                if(g.Paths.Count==0)Actions(panel,Act("关联计时程序",()=>{w.Close();AddTo(g);}));
            }else if(tab==1){
                Label(panel,"已结束场次   /   近七天",16,Ink,true);
                Chart(panel,data.ThisWeek.Where(r=>r.Game.Id==g.Id));
                Label(panel,"进程运行不代表持续操作。平台快照与个人补录均独立保留。",13);
                foreach(var row in Agent.HistoryPage(new[]{g},null,null,"",0,10)){
                    LineItem(panel,DateFor(row.Start),TimeCode(row.Ms)+"   ·   "+(row.Known>0?"已知前台 "+TimeCode(row.Front):"前台未知")+"   ·   "+Reason(row));
                }
                Actions(panel,Act("游玩回顾",()=>{w.Close();ResetHistory(g.Id);Go(2);}));
            }else if(tab==2){
                Medals(panel,g);
            }else if(tab==3){
                MediaStrip(panel,Agent.Archive(g.Id,"media",0,12),g,w);
                Actions(panel,Act("查看全部素材",()=>{Gallery(g,"media");}),Act("未关联场次",()=>{Gallery(g,"pending");}),Act("截图目录",()=>{w.Close();AddWatch(g,"screenshot");}),Act("录像目录",()=>{w.Close();AddWatch(g,"recording");}),Act("选已有文件",()=>{w.Close();AddWatch(g,"file");}));
            }else if(tab==4){
                Actions(panel,Act("Ludusavi 检查本作",()=>{w.Close();CheckGameVault(g);}),Act("Ludusavi 存档",()=>{w.Close();vaultSearch=g.Display;vaultTab=0;Go(11);}));
                if(g.NativeLast.HasValue)LineItem(panel,"最近受管备份",DateFor(g.NativeLast.Value)+"   /   "+g.NativeVersions+" 版");
                AuditRows(panel,w,g);AddWgs(panel,w,g);
                Label(panel,"最近版本",16,Ink,true);
                foreach(var version in Agent.Archive(g.Id,"save",0,8)){
                    LineItem(panel,DateFor(version.When),version.Count+" 个文件    ·    "+SizeText(version.Bytes));
                    Actions(panel,Act("校验并恢复副本",()=>{RestoreWizard(g,version);}));
                }
            }else{
                Coverage(panel,g);
                foreach(var identity in g.Products)Label(panel,identity,14,Ink);
                foreach(var path in g.Paths)Label(panel,path,13);
                Label(panel,"规则 "+SaveSurvey.Revision+"   ·   "+SaveSummary(g)+"   ·   "+SaveReason(g));
                Actions(panel,Act("程序与归属",()=>{w.Close();Diagnose(g);}),Act("追加程序",()=>{w.Close();AddTo(g);}),Act("检查这款游戏",()=>{w.Close();InspectLibrary(g.Id);}));
            }
        };
        select(selectedTab);
        var clock=new DispatcherTimer{Interval=TimeSpan.FromSeconds(2)};
        bool pending=false;
        clock.Tick+=async delegate{
            if(pending||!w.IsVisible||preview)return;
            pending=true;
            try{
                var next=await Task.Run(()=>Agent.Read());
                var fresh=next.Library.FirstOrDefault(x=>x.Id==g.Id);if(fresh==null||!w.IsVisible)return;
                data=next;Decorate();UpdateLiveRows();
                live.Text=Timing(fresh);live.ToolTip=live.Text;
                total.Text=fresh.Count>0?TimeCode(fresh.Total):"未知";
                protectedLabel.Text=fresh.BackupCount+" 版 · "+SavesStatus(fresh);protectedLabel.ToolTip=protectedLabel.Text;
            }catch{live.Text="读取受限";}
            finally{pending=false;}
        };
        w.Closed+=delegate{clock.Stop();};
        clock.Start();w.ShowDialog();
        if(!working&&!preview&&!quitting)Refresh();
    }
}
