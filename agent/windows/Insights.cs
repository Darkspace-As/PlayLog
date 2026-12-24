using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

public partial class Dashboard {
    readonly StoreClient storeClient=new StoreClient();
    readonly Dictionary<string,StoreRecord> titles=new Dictionary<string,StoreRecord>();
    Dictionary<string,GameProgress> facts=new Dictionary<string,GameProgress>();
    CancellationTokenSource pending;
    long checkStore,checkFacts;
    int lastTotal=-1,lastGames=-1;
    string currentFetch="",forceId="",statusNote="";
    int insightPage,showFilter;
    static readonly GameProgress NoFacts=new GameProgress();
    static readonly StoreRecord NoListing=new StoreRecord();
    StoreRecord Store(Item g){
        StoreRecord row;
        if(!titles.TryGetValue(g.Id,out row)||Pin(g)=="skip")return NoListing;
        if(row.App!=""&&ReadFields.Id(g.SteamId)&&row.App!=g.SteamId)return NoListing;
        return row;
    }
    GameProgress Facts(Item g){
        GameProgress f;return prefs.ReadProgress&&facts.TryGetValue(g.Id,out f)?f:NoFacts;
    }
    string Pin(Item g){string value;return prefs.Pins.TryGetValue(g.Id,out value)?value:"";}
    void Decorate(){
        foreach(var g in data.Library){
            var row=Store(g);
            g.Translated=row.Display;
            g.WebName=row.Name;
            var local=book.Card(g.Id);
            bool personal=local.ManualName??(book.Cards.ContainsKey(g.Id)&&local.Original!=g.Title);
            g.ShowTitle=!string.IsNullOrEmpty(row.Display)&&!personal&&
                (!ReadFields.Han(g.Title)||row.Display==g.Title)&&(g.Title.StartsWith("Steam #")||ReadFields.Han(row.Display)||string.Equals(g.Title,row.Display,StringComparison.OrdinalIgnoreCase));
        }
    }
    void RestartExtras(){
        if(pending!=null)pending.Cancel();
        checkFacts=checkStore=0;statusNote="";
        if(!prefs.ReadProgress)facts.Clear();
        if(!prefs.Online)forceId="";
    }
    bool Allowed(Item g){
        return prefs.Online&&Pin(g)!="skip"&&(ReadFields.Id(g.SteamId)||ReadFields.Id(Pin(g))||
            (prefs.NameLookup&&StoreClient.SafeName(g.Title)));
    }
    void UpdateExtras(){
        if(!preview&&!quitting&&ready){
            Decorate();covers.Clear();
            if(working||scanning||!IsEnabled)return;
            if(IsVisible&&(page==8||page==1||page==0||page==2||page==5||page==6)&&!(KeyboardFocusOnInput()))Draw();
        }
    }
    bool KeyboardFocusOnInput(){return System.Windows.Input.Keyboard.FocusedElement is TextBox;}
    async void Pump(){
        if(!initialized||preview||quitting||working||scanning||pending!=null||!ready)return;
        bool changed=lastGames!=data.Library.Count||lastTotal!=data.Total;
        long now=ReadFields.Now;
        if(!changed&&(!prefs.Online||now<checkStore)&&(!prefs.ReadProgress||now<checkFacts))return;
        var cancel=new CancellationTokenSource();var token=cancel.Token;pending=cancel;
        try{
            var list=data.Library.ToList();
            lastGames=list.Count;lastTotal=data.Total;
            var missing=list.Where(x=>!titles.ContainsKey(x.Id)).ToList();
            if(missing.Count>0){
                var records=await Task.Run(()=>missing.ToDictionary(x=>x.Id,x=>LocalExtras.Load(x.Id)),token);
                token.ThrowIfCancellationRequested();
                foreach(var pair in records)titles[pair.Key]=pair.Value;
                UpdateExtras();
            }
            if(prefs.ReadProgress&&(changed||now>=checkFacts)){
                var roots=catalog.SteamRoots.Concat(prefs.Roots.Where(d=>Directory.Exists(System.IO.Path.Combine(d,"steamapps")))).ToArray();
                if(roots.Length==0&&list.Any(g=>g.SteamIds.Count>0||ReadFields.Id(g.SteamId)))roots=Libraries.RegisteredSteamRoots();
                checkFacts=now+120;
                var local=await Task.Run(()=>ProgressReader.Read(list,roots,Agent.WatchList(),Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),token),token);
                token.ThrowIfCancellationRequested();facts=local;
                UpdateExtras();
            }
            if(!prefs.Online||(!changed&&checkStore>now))return;
            checkStore=now+60;
            var batch=list.Where(g=>Allowed(g)&&(g.Id==forceId||Store(g).Next<=now))
                .OrderByDescending(g=>g.Id==forceId).ThenByDescending(g=>g.Installed).ThenByDescending(g=>g.Shots+g.Videos+g.Saves>0).ThenBy(g=>Store(g).Next).Take(8).ToList();
            foreach(var g in batch){
                token.ThrowIfCancellationRequested();
                if(quitting||working||scanning)break;
                string pin=Pin(g);var prior=Store(g);bool byName=prefs.NameLookup;
                currentFetch=g.Display;
                if(forceId==g.Id)forceId="";
                if(page==8&&IsEnabled&&IsVisible)Draw();
                StoreRecord fetched;
                try{
                    fetched=await Task.Run(()=>storeClient.Resolve(g,pin,byName,prior,token),token);
                    if(fetched.App==""&&prior.At>0){
                        prior.Warning=fetched.Warning;prior.Choices=fetched.Choices;prior.Next=fetched.Next;fetched=prior;
                    }
                }catch{
                    token.ThrowIfCancellationRequested();
                    fetched=prior==NoListing?new StoreRecord():prior;fetched.Next=ReadFields.Now+1800;
                    fetched.Warning="商店暂不可用或未找到对应游戏。保留原资料，稍后重试。";
                }
                token.ThrowIfCancellationRequested();
                await Task.Run(()=>LocalExtras.Write(g.Id,fetched),token);
                token.ThrowIfCancellationRequested();
                titles[g.Id]=fetched;currentFetch="";UpdateExtras();
                await Task.Delay(1400,token);
            }
        }catch(OperationCanceledException){}
        catch(Exception){statusNote="部分资料无法读取或保存，请检查本机目录和网络。";checkStore=checkFacts=ReadFields.Now+300;}
        finally{
            pending=null;cancel.Dispose();currentFetch="";
            if(!quitting&&page==8&&ready&&IsVisible&&IsEnabled&&!working&&!scanning)Draw();
        }
    }
    void ExtraOptions(){
        if(scanning||working||!ready)return;
        StackPanel p;var w=Popup("资料与进度设置",685,681,out p);
        Label(p,"按需开启一次，之后会自动更新。关闭联网后仍能使用本机缓存，不影响游戏记录。");
        var online=Option(p,"联网获取封面、中文名、简介、厂商、类型与发行日期",prefs.Online);
        Label(p,"按已登记的 Steam 商品编号查询 Steam 商店与图片服务器。缺少中文名时，通过商品编号查询 Wikidata 中文标签。商店资料保存到本机，通常每周更新。",13);
        var names=Option(p,"也按游戏名搜索其他平台和本地游戏的资料",prefs.NameLookup);
        Label(p,"会发送已登记的名称，可能含自定标题。本地游戏未命中时再用 EXE 产品名。只自动采用唯一的完全同名结果，可随时更正。候选和手动匹配仅用于展示。不会发送游戏路径、账号、存档、备注或截图。",13);
        var read=Option(p,"在本机自动读取 Steam 各账号成就和支持的存档进度",prefs.ReadProgress);
        Label(p,"只读 Steam 游戏库缓存、《星露谷物语》和《蔚蓝》的标准存档以及已授权的专属存档目录。无需登录或 API 密钥，结果仅本机展示。不会改动游戏文件。",13);
        Action apply=()=>{
            var next=prefs.Copy();next.Online=online.IsChecked==true;next.NameLookup=names.IsChecked==true;next.ReadProgress=read.IsChecked==true;
            try{next.Save();}catch(Exception ex){Fail(ex);return;}
            prefs=next;RestartExtras();w.Close();Go(8);Pump();
        };
        var acceptAll=Act("全部开启并更新",()=>{online.IsChecked=names.IsChecked=read.IsChecked=true;apply();});
        if(prefs.Online||prefs.ReadProgress)Actions(p,Act("保存并更新",apply),Act("取消",()=>w.Close()));
        else Actions(p,acceptAll,Act("仅保存所选",apply),Act("取消",()=>w.Close()));
        w.ShowDialog();
    }
    void RefreshOne(Item game,string pin){
        if(working||scanning)return;
        try{
            string before=Pin(game);var change=prefs.Copy();
            if(pin=="")change.Pins.Remove(game.Id);else change.Pins[game.Id]=pin;
            change.Save();prefs=change;
            RestartExtras();
            if(pin=="skip"||(pin!=before&&pin!=Store(game).App)){
                titles[game.Id]=new StoreRecord();LocalExtras.Write(game.Id,titles[game.Id]);
            }
            forceId=game.Id;Go(8);UpdateExtras();Pump();
        }catch(Exception ex){Fail(ex);}
    }
    void ChooseListing(Item game){
        StackPanel p;var w=Popup("匹配商店资料",685,657,out p);
        Label(p,game.Title,17,Ink,true);
        Label(p,"仅用于补全本机作品资料。不会添加 Steam 游戏、读取对应账号成就或更换记录规则。");
        var query=Input(p,"按名称搜索，或输入确切的 Steam AppID",game.Title,120);
        var notice=Label(p,"候选列表可直接点选。手动搜索会将上方名称发送给 Steam。",13);
        var results=new StackPanel();
        var cancel=new CancellationTokenSource();
        Action<List<Listing>> populate=choices=>{
            results.Children.Clear();
            foreach(var result in choices){
                var item=result;
                Label(results,item.Name+"    ·    Steam "+item.Id,15,Ink,true);
                Actions(results,Act("使用此资料",()=>{w.Close();RefreshOne(game,item.Id);}));
            }
        };
        bool busy=false;
        Func<Task> search=async delegate{
            if(busy)return;
            string key=query.Text.Trim();
            if(ReadFields.Id(key)){w.Close();RefreshOne(game,key);return;}
            if(!StoreClient.SafeName(key)){notice.Text="请输入游戏名称或商品编号，不要填写路径或网址。";return;}
            busy=true;notice.Text="正在查询 Steam…";
            try{
                var rows=await storeClient.Find(key,cancel.Token);
                if(!cancel.IsCancellationRequested){notice.Text=rows.Count==0?"没有找到候选。":"核对名称和商品编号后再选择。";populate(rows);}
            }catch{notice.Text="网络或服务暂不可用，请稍后再试。";}
            finally{busy=false;}
        };
        Actions(p,Act("查询或使用编号",async ()=>await search()),Act("恢复自动匹配",()=>{w.Close();RefreshOne(game,"");}),
            Act("不匹配此游戏",()=>{w.Close();RefreshOne(game,"skip");}));
        p.Children.Add(results);populate(Store(game).Choices);
        w.Closed+=(o,e)=>cancel.Cancel();w.ShowDialog();
    }
    void ShowFacts(Item g){
        StackPanel p;var w=Popup(g.Display+"  ·  成就与进度",746,727,out p);
        var row=Store(g);var progress=Facts(g);
        Label(p,"作品资料",17,Mint,true);
        if(row.At>0){
            Label(p,row.Name+(row.Chinese!=""?"    ·    "+row.Chinese:""),18,Ink,true);
            Label(p,"Steam "+row.App+"    ·    "+row.Basis+"    ·    "+ReadFields.Date(row.At)+(row.Wiki!=""?"    ·    中文名 Wikidata "+row.Wiki:""),13);
            if(row.Basis=="同名匹配"||row.Basis=="程序产品名匹配")Label(p,"按唯一同名自动匹配，可能是不同版本。可以重新选择。",13,"#FFC994");
            if(row.Total>0)Label(p,"商店列出 "+row.Total+" 项成就，个人解锁以账号缓存为准。");
        }else Label(p,Pin(g)=="skip"?"已关闭此游戏的匹配。":prefs.Online?"尚未匹配商店资料。":"尚未开启资料联网。");
        if(row.Warning!="")Label(p,row.Warning,14,"#FFC994");
        var actions=new List<Tuple<string,Action>>();
        actions.Add(Act("资料设置",()=>{w.Close();ExtraOptions();}));
        if(prefs.Online&&!ReadFields.Id(g.SteamId))actions.Add(Act("重新匹配",()=>{w.Close();ChooseListing(g);}));
        if(Allowed(g)||prefs.ReadProgress)actions.Add(Act("刷新资料与进度",()=>{w.Close();forceId=g.Id;RestartExtras();Go(8);Pump();}));
        actions.Add(Act("查看档案",()=>{w.Close();GameInfo(g);}));
        Actions(p,actions.ToArray());
        Scores(p,g,progress);
        w.ShowDialog();
    }
    void Scores(Panel p,Item g,GameProgress progress){
        Label(p,"个人成就",17,Mint,true);
        if(progress.Accounts.Count==0)Label(p,!prefs.ReadProgress?"尚未启用本机读取。":g.SteamIds.Count==0&&g.SteamId==""?"没有已确认的 Steam 商品身份，无法读取该账号成就。":"未读取到有效缓存。可在 Steam 打开该游戏的成就页，再回到这里刷新。");
        foreach(var a in progress.Accounts){
            Label(p,a.Account+"     "+Tally(a)+"    ·    成就解锁率 "+(a.Earned*100.0/a.Total).ToString("0.#")+"%",18,Ink,true);
            p.Children.Add(new ProgressBar{Value=a.Earned,Maximum=a.Total,Foreground=B(Mint),Background=B(Line),Height=6,BorderThickness=new Thickness(0),Margin=new Thickness(0,0,0,10)});
            Label(p,"本机 Steam 缓存    ·    "+ReadFields.Date(a.Seen)+"    ·    仅展示缓存含有的明细，不推算本场新增。",13);
            var medals=new StackPanel();p.Children.Add(medals);int index=0;
            Action render=null;render=()=>{
                medals.Children.Clear();
                foreach(var m in a.Details.Skip(index).Take(20))Label(medals,(m.Unlocked?"已解锁    ":"进行中    ")+m.Name+"    ·    "+(m.Unlocked?ReadFields.Date(m.When):m.Goal),14,m.Unlocked?Ink:Dim);
                if(a.Details.Count>20)Label(medals,(index+1)+" – "+Math.Min(index+20,a.Details.Count)+" / "+a.Details.Count+" 条缓存明细");
            };
            render();
            if(a.Details.Count>20)Actions(p,Act("上一页",()=>{index=Math.Max(0,index-20);render();}),Act("下一页",()=>{if(index+20<a.Details.Count)index+=20;render();}));
        }
        Label(p,"存档进度",17,Mint,true);
        foreach(var s in progress.Saves)Label(p,s,15,Ink,true);
        if(progress.Saves.Count==0)Label(p,"没有可解析的存档。支持《星露谷物语》农场日期和《蔚蓝》收集数据。未知章节、通关进度不做估算。");
        if(progress.Note!="")Label(p,progress.Note,13,"#FFC994");
        Label(p,"成就解锁率只表示成就数量占比。存档更新时间可能早于这次记录。",13);
    }
    static string Tally(Score a){return a.Earned+" / "+a.Total;}
    void InsightsPage(){
        int complete=data.Library.Count(g=>Store(g).At>0),tracked=data.Library.Count(g=>Facts(g).HasFacts);
        int pendingCount=data.Library.Count(g=>Store(g).Warning!="");
        Btn(surface,X+CW-155,44,155,41,"资料设置","settings",ExtraOptions,true);
        Btn(surface,X+CW-298,44,130,41,"立即检查","scan",()=>{RestartExtras();Pump();});
        Box(surface,X,111,CW,115,"#192C32",16,"#2A484C");
        string head=prefs.Online||prefs.ReadProgress?"商店资料  "+complete+"  /  "+data.Library.Count+"      ·      成就或进度  "+tracked+" 款":"让游戏库自动补齐资料";
        Txt(surface,head,X+25,129,19,Mint,true,856);
        string line=statusNote!=""?statusNote:currentFetch!=""?"正在查询  ·  "+currentFetch:
            (!prefs.Online&&!prefs.ReadProgress)?"打开右上角「资料设置」，选择联网补全和本机进度读取。无需填写 API 密钥。":
            (prefs.Online?"商店已开启":"联网已关闭")+"    ·    "+(prefs.ReadProgress?"本机进度已开启":"本机进度已关闭")+"    ·    "+pendingCount+" 项待确认或重试";
        Txt(surface,line,X+25,174,14,Ink,false,896).ToolTip=line;
        string[] labels={"全部游戏","成就与进度","待确认或重试"};
        for(int i=0;i<3;i++){int j=i;Btn(surface,X+141*i,246,131,38,labels[i],null,()=>{showFilter=j;insightPage=0;Go(8);},showFilter==j);}
        var selected=data.Library.Where(g=>showFilter==0||(showFilter==1?Facts(g).HasFacts:Store(g).Warning!="")).ToList();
        int pages=Math.Max(1,(selected.Count+4)/5);insightPage=Math.Min(pages-1,Math.Max(insightPage,0));
        if(pages>1)Txt(surface,(insightPage+1)+" / "+pages,X+677,255,14,Dim,false,103,TextAlignment.Right);
        if(insightPage>0)Btn(surface,X+795,246,76,38,"上页",null,()=>{insightPage--;Go(8);});
        if(insightPage+1<pages)Btn(surface,X+882,246,76,38,"下页",null,()=>{insightPage++;Go(8);});
        if(selected.Count==0){Empty(surface,X,392,CW,"game",data.Library.Count==0?"先登记游戏":"当前没有匹配的游戏","从「发现游戏」登记本体，在「资料设置」选择自动读取范围。");return;}
        int k=0;
        foreach(var item in selected.Skip(insightPage*5).Take(5)){
            var g=item;double x=X+k*194;k++;
            var record=Store(g);var f=Facts(g);var a=f.Accounts.FirstOrDefault();
            Box(surface,x,307,182,364,Card,14,Line);
            var image=Picture(CoverFor(g));
            if(image!=null)Box(surface,x+8,315,166,221,Bg,9).Background=new ImageBrush(image){Stretch=Stretch.Uniform};
            else{Box(surface,x+8,315,166,221,"#222B3D",9);Icon(surface,"game",x+66,388,50,Muted);Txt(surface,"暂无封面",x+15,462,14,Dim,false,152,TextAlignment.Center);}
            Txt(surface,g.Display,x+13,551,15,Ink,true,155).ToolTip=g.Display;
            string label=a!=null?(f.Accounts.Count==1?"成就  "+Tally(a):f.Accounts.Count+" 个成就档案"):f.Saves.Count>0?"已读取存档进度":record.Warning!=""?"待核对资料":record.At>0?"已补全资料":"尚未匹配";
            Txt(surface,label,x+13,585,13,a!=null||f.HasFacts?Mint:Dim,false,156);
            if(a!=null&&f.Accounts.Count==1){Box(surface,x+13,611,154,4,Line,2);if(a.Earned>0)Box(surface,x+13,611,154.0*a.Earned/a.Total,4,Mint,2);}
            string date=System.Text.RegularExpressions.Regex.Replace(record.Released,@"^([0-9]{4})\s*年\s*([0-9]{1,2})\s*月\s*([0-9]{1,2})\s*日$","$1.$2.$3");
            Txt(surface,SourceName(g)+"  ·  "+(date!=""?date:"查看详情"),x+13,633,12,Dim,false,153);
            var hit=Click(surface,x,307,182,364,"资料与进度 "+g.Display,"Transparent","#195DE9C8",()=>GameInfo(g),14);hit.ToolTip=g.Display+"  ·  "+label;
        }
        Txt(surface,"点击封面查看资料与个人成就。没有可靠来源的进度保持未知。",X,704,14,Dim);
    }
}
