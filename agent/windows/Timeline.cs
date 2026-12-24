using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Globalization;

public partial class Dashboard {
    int libPage,timePage,ordering;
    string draft="",libraryTerm="",term="",onlyGame="",onlySource="",onlyDevice="";
    DateTime? fromDate,throughDate;
    bool favourites;
    const int RowsPerPage=30;
    static string ShortId(string s){return string.IsNullOrEmpty(s)?"未知":s.Substring(0,Math.Min(8,s.Length));}
    static string Reason(Round row){
        switch(row.Reason){
            case "agent_stopped":return "暂停记录或退出采集器";
            case "process_exited":return "游戏进程退出";
            case "clock_or_sleep_gap":return "休眠或时钟变化，观测中断";
            case "scan_unavailable":return "进程快照不可用";
            case "process_identity_changed":return "进程身份改变";
            case "mapping_disabled":return "记录规则已停用";
            case "process_access_lost":return "失去进程访问权限";
            case "agent_restarted":case "interrupted":case "agent_interrupted":case "recovered":case "agent_recovered":return "上次记录意外中断";
            default:return row.Open?"仍在观察":row.Reason;
        }
    }
    static string Precise(long ms){return TimeCode(ms)+"."+(ms%1000).ToString("000");}
    void ResetHistory(string id=""){
        onlyGame=id;onlyDevice=onlySource=term="";fromDate=throughDate=null;timePage=0;offset=0;list=null;
    }
    void FilterHistory(){
        StackPanel p;var w=Popup("筛选游玩记录",615,707,out p);
        var word=Input(p,"名称、原名、别名或商品编号",term);
        string[] platforms=new[]{""}.Concat(data.Library.Select(x=>x.Source).Distinct()).ToArray();
        var source=SelectBox(p,"作品来源",platforms.Select(x=>x==""?"全部来源":x).ToArray(),Array.IndexOf(platforms,onlySource));
        string[] devices=new[]{""}.Concat(Agent.Devices()).ToArray();
        var device=SelectBox(p,"记录设备",devices.Select(x=>x==""?"所有本地设备":x).ToArray(),Array.IndexOf(devices,onlyDevice));
        var begin=Input(p,"开始日期 · 例如 2026-01-01",fromDate.HasValue?fromDate.Value.ToString("yyyy-MM-dd"):"",10);
        var end=Input(p,"结束日期 · 包含当日，留空不限",throughDate.HasValue?throughDate.Value.AddDays(-1).ToString("yyyy-MM-dd"):"",10);
        Label(p,"按本地开始日期查询全部已结束的场次。筛选不会更改原记录。");
        Actions(p,Act("应用筛选",()=>{
            DateTime a=DateTime.MinValue,b=DateTime.MaxValue;
            if((begin.Text!=""&&!DateTime.TryParseExact(begin.Text,"yyyy-MM-dd",CultureInfo.InvariantCulture,DateTimeStyles.None,out a))||
               (end.Text!=""&&(!DateTime.TryParseExact(end.Text,"yyyy-MM-dd",CultureInfo.InvariantCulture,DateTimeStyles.None,out b)||b.Year==9999))||a>b){MessageBox.Show(w,"请按示例输入有效起止日期。");return;}
            ResetHistory();term=word.Text.Trim();onlySource=platforms[source.SelectedIndex];onlyDevice=devices[device.SelectedIndex];
            if(begin.Text!="")fromDate=a;if(end.Text!="")throughDate=b.AddDays(1);
            w.Close();Draw();
        }),Act("清空",()=>{ResetHistory();w.Close();Draw();}));w.ShowDialog();
    }
    public static IEnumerable<Item> SortGames(IEnumerable<Item> src,DeskBook personal,int order,string word,bool fav){
        var rows=src.Where(x=>personal.Match(x,word)&&(!fav||personal.Card(x.Id).Star));
        if(order==1)return rows.OrderBy(x=>x.Display,StringComparer.CurrentCultureIgnoreCase);
        if(order==2)return rows.OrderByDescending(x=>SortTime(x,personal)).ThenBy(x=>x.Display);
        return rows;
    }
    static long SortTime(Item game,DeskBook journal){
        var i=game.HistoryKeys.IndexOf(journal.Card(game.Id).TimeSource);
        if(i<0&&game.History.Count==1)i=0;
        return i<0?game.Total:game.History[i]*60000;
    }
    int availability;
    int TimeSource(Item g){
        int i=g.HistoryKeys.IndexOf(book.Card(g.Id).TimeSource);
        return i>=0?i:g.History.Count==1?0:-1;
    }
    string LibraryTime(Item g){
        int i=TimeSource(g);
        if(i>=0)return (g.History[i]/60)+" 小时 "+(g.History[i]%60)+" 分";

        if(g.Count>0)return Duration(g.Total);
        return g.History.Count>1?"多份历史":"时长未知";
    }
    void Items(bool games){
        int current=games?libPage:timePage;
        List<Item> rows=null;List<Round> rounds=null;int count;
        if(games){
            var search=new TextBox{Text=draft,Width=254,Height=40,FontSize=15,Padding=new Thickness(12,6,11,6),VerticalContentAlignment=VerticalAlignment.Center,Background=B(Card),Foreground=B(Ink),CaretBrush=B(Mint),BorderBrush=B(Line),MaxLength=140,ToolTip="输入名称或别名，然后按回车"};
            Add(surface,search,X,106);
            var prompt=Txt(surface,"搜索名称、别名或商品编号",X+14,116,14,Dim);
            prompt.IsHitTestVisible=false;prompt.Visibility=search.Text==""?Visibility.Visible:Visibility.Hidden;
            search.TextChanged+=(o,e)=>{draft=search.Text;prompt.Visibility=draft==""?Visibility.Visible:Visibility.Hidden;};
            Action go=()=>{libraryTerm=search.Text.Trim();libPage=0;Go(1);};
            search.KeyDown+=(o,e)=>{if(e.Key==System.Windows.Input.Key.Enter){e.Handled=true;go();}};
            Btn(surface,X+261,106,89,40,"搜索",null,go,true);
            Btn(surface,X+360,106,100,40,favourites?"★ 收藏":"收藏",null,()=>{favourites=!favourites;libPage=0;Go(1);},favourites);
            for(int i=0;i<3;i++){
                int selection=i;
                Btn(surface,X+472+90*i,106,83,40,new[]{"最近玩","名称","时长"}[i],null,()=>{ordering=selection;libPage=0;Go(1);},ordering==i);
            }
            Btn(surface,X+272,44,166,41,new[]{"全部作品","已安装","仅历史 / 离线"}[availability],null,()=>{availability=(availability+1)%3;libPage=0;Go(1);},availability>0);
            rows=SortGames(data.Library.Where(x=>availability==0||x.Installed==(availability==1)),book,ordering,libraryTerm,favourites).Skip(current*RowsPerPage).Take(RowsPerPage+1).ToList();
            count=rows.Count;
        }else{
            Btn(surface,X,106,144,40,"搜索与筛选",null,FilterHistory,true);
            Btn(surface,X+154,106,95,40,"全部记录",null,()=>{ResetHistory();Draw();});
            var picked=data.Library.FirstOrDefault(g=>g.Id==onlyGame);
            string label=string.Join("   ·   ",new[]{picked==null?"":picked.Display,term,onlySource,onlyDevice==""?"":ShortId(onlyDevice),fromDate.HasValue?fromDate.Value.ToString("yyyy-MM-dd")+" 起":"",throughDate.HasValue?throughDate.Value.AddDays(-1).ToString("yyyy-MM-dd")+" 止":""}.Where(s=>s!=""));
            Txt(surface,label==""?"点击一场查看截图、存档与观测详情":label,X+271,116,14,Dim,false,458);
            var selected=data.Library.Where(g=>(onlyGame==""||g.Id==onlyGame)&&(onlySource==""||g.Source==onlySource)&&book.Match(g,term));
            try{rounds=Agent.HistoryPage(selected,fromDate,throughDate,onlyDevice,current*RowsPerPage,RowsPerPage+1);}
            catch(Exception ex){error=ex.Message;return;}
            count=rounds.Count;
        }
        if(current>0)Btn(surface,X+747,106,72,40,"上页",null,()=>{if(games)libPage--;else timePage--;Go(page);});
        if(current>0||count>RowsPerPage)Txt(surface,(current+1).ToString(),X+821,116,14,Dim,true,53,TextAlignment.Center);
        if(count>RowsPerPage)Btn(surface,X+882,106,77,40,"下页",null,()=>{if(games)libPage++;else timePage++;Go(page);});
        Box(surface,X,166,CW,596,Card,16,Line);
        if(count==0){Empty(surface,X,330,CW,games?"game":"clock",games?"未找到游戏":"没有匹配的已结束场次",games?"输入名称、别名后按回车，或清空搜索。新游戏可以在「发现游戏」登记。":"可清空筛选条件，或返回上一页。");return;}
        list=new ScrollViewer{Width=CW-10,Height=571,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled};
        var panel=new Canvas{Width=CW-35,VerticalAlignment=VerticalAlignment.Top,Height=Math.Min(RowsPerPage,count)*81};
        for(int i=0;i<Math.Min(RowsPerPage,count);i++){
            int y=i*81;
            var r=games?null:rounds[i];var g=games?rows[i]:r.Game;
            var note=games?null:book.Note(r.Id);
            if(i>0)Box(panel,21,y,890,1,Line);
            Tile(panel,22,y+14,52,i%5,g);
            Txt(panel,(book.Card(g.Id).Star?"★  ":"")+g.Display,91,y+15,16,Ink,true,305).ToolTip=g.Display;
            string sub=games?SourceName(g)+"    ·    "+(g.Installed?BuildLabel(g):"仅历史 / 离线"):r.Start.ToString("yyyy-MM-dd   HH:mm:ss")+"    ·    "+SourceName(g);
            Txt(panel,sub,91,y+43,13,Dim,false,304).ToolTip=sub;
            Txt(panel,games?LibraryTime(g):TimeCode(r.Ms),410,y+16,16,Ink,true,164);
            Txt(panel,games?(TimeSource(g)>=0?(g.Count>0?"Steam 累计 · 本机 "+g.Count+" 场":"Steam 累计"):g.Count>0?"本机 · "+g.Count+" 场":g.History.Count>1?"按账号查看":"无计时证据"):note.Excluded?"已排除本机趋势":"观察运行时长",410,y+44,13,Dim,false,165);
            string top=games?(!prefs.Media&&g.Shots+g.Videos+g.Saves==0?"自动归档未启用":g.Shots+" 图   "+g.Videos+" 录像   "+g.Saves+" 存档"):Reason(r);
            string detail=games?(g.Protected>0?"保护中 · "+g.Protected+" 个存档目录":g.Saves>0?"有备份 · 未启用保护":"尚未找到存档来源"):note.Text!=""?note.Text:"已知前台 "+TimeCode(r.Front);
            Txt(panel,top,586,y+17,14,games&&g.Protected>0?Mint:Ink,true,191).ToolTip=top;
            Txt(panel,detail,586,y+43,12,Dim,false,190).ToolTip=detail;
            Btn(panel,790,y+20,120,40,games?(g.Enabled?"查看档案":"已停用"):"本次回顾",null,()=>{if(games)GameInfo(g);else Review(r);});
        }
        list.Content=panel;Add(surface,list,X,177);if(offset>0)list.ScrollToVerticalOffset(offset);
    }
    void Review(Round row){
        StackPanel p;var w=Popup(row.Game.Display+"  ·  本次回顾",816,748,out p);
        var game=row.Game;var note=book.Note(row.Id);
        Label(p,row.Start.ToString("yyyy-MM-dd  HH:mm:ss")+"   →   "+row.End.ToString("yyyy-MM-dd  HH:mm:ss")+"    ·    "+Reason(row),14);
        Label(p,"观察运行    "+Precise(row.Ms),25,Mint,true);
        Label(p,"已知前台 "+Precise(row.Front)+"     可判断前台的时段 "+Precise(row.Known),15,Ink);
        Label(p,"没有前台证据的区间不推算操作时间。平台累计不计入这一场。",13);
        var parts=row.CachedBuild.Split('@');long seen;
        Label(p,parts.Length==2&&long.TryParse(parts[1],out seen)?"开始时缓存的 Steam Build "+parts[0]+"    ·    读取于 "+Agent.LocalTime(seen).ToString("yyyy-MM-dd HH:mm"):"这场没有可核实的版本快照。",13);
        Label(p,SourceName(game)+"    ·    设备 "+ShortId(row.Device)+"    ·    安装 "+ShortId(row.Install)+"    ·    场次 "+ShortId(row.Id),13);
        var media=Agent.Related(game.Id,row.Id,book);
        if(media.Count>=10000)Label(p,"以下计数只覆盖最近 10,000 项，可在本场素材分页查看全部。");
        Label(p,"关联截图 "+media.Count(x=>x.Kind=="screenshot")+"    录像 "+media.Count(x=>x.Kind=="recording")+"    存档 "+media.Count(x=>x.Kind=="save"),17,Ink,true);
        if(media.Count>0)MediaStrip(p,media.Take(4).ToList(),game,w);
        else Label(p,"还没有可靠关联的素材。可从待整理中选择，或等归档完成后再次查看。");
        Label(p,"作品当前状态    ·    "+Protection(game),14,Dim);
        var sync=Agent.Transfers().Where(s=>s.On).ToList();
        Label(p,"本地已保存    ·    "+(sync.Count==0?"未启用增量交换":sync.Count+" 个目标已启用，发布进度见「导出到手机」")+"    ·    手机接收未知",13);
        Actions(p,Act("本场素材",()=>{w.Close();Gallery(game,"",0,row.Id);}),Act("待整理",()=>{w.Close();Gallery(game,"pending",0,row.Id);}),Act("查看存档",()=>{w.Close();Gallery(game,"save");}));
        var memo=Input(p,"本机备注 · 可写下感想、目标或里程碑",note.Text,1600,true);
        var excluded=Option(p,"启动失败或测试运行，不计入本机七日趋势。原始场次与导出照常保留。",note.Excluded);
        Actions(p,Act("保存回顾",()=>{w.Close();StoreEdits(()=>book.Entries[row.Id]=new EntryNote{Text=memo.Text.Trim(),Excluded=excluded.IsChecked==true});Refresh();}),Act("关闭",()=>w.Close()));
        w.ShowDialog();
    }
}
