using System;
using System.Collections.Generic;
using System.Linq;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

// Explicit read from an already paired PlayLog server. No Steam API secret on the client.
public static class OfficialScores {
    public static Score Decode(object response,string product,string account){
        var when=ReadFields.Int(response,"updated");
        var array=ReadFields.Field(response,"entries") as object[];
        if(array==null||array.Length>20000||when<1||when>ReadFields.Now+300)throw new InvalidDataException();
        var id=new HashSet<string>();
        var score=new Score{Source="server",Account="Steam · 服务快照   ·   商品 "+product,Product=product,Profile=account,Seen=when,ReadAt=ReadFields.Now,Total=array.Length};
        foreach(var obj in array){
            var name=ReadFields.Str(obj,"name");
            string key=ReadFields.Field(obj,"id") as string;
            object state=ReadFields.Field(obj,"unlocked");
            if(!AchievementIndex.ValidId(key)||!id.Add(key)||!(state is bool))throw new InvalidDataException();
            long stamp=ReadFields.Int(obj,"unlockTime");
            var m=new Medal{Id=key,Name=name==""?key:name,Hidden=name=="隐藏成就",Description=ReadFields.Str(obj,"description",1024),
                Icon=AchievementIndex.Icon(ReadFields.Str(obj,"icon",512)),Observed=when,Unlocked=(bool)state};
            if(m.Unlocked){score.Earned++;if(stamp>0&&stamp<=when+300)m.When=stamp;}
            score.Details.Add(m);
        }
        return score;
    }
    public static async Task<Score> Get(string server,string access,string user,string product){
        Uri url;ulong uid;
        if(!Uri.TryCreate(server,UriKind.Absolute,out url)||url.Scheme!="https"||url.UserInfo!=""||url.PathAndQuery!="/"||url.Fragment!=""||
          access==""||!ReadFields.Id(product)||!ulong.TryParse(user,out uid)||uid<=76561197960265728UL||uid-76561197960265728UL>uint.MaxValue)throw new InvalidDataException();
        using(var client=new HttpClient(new HttpClientHandler{AllowAutoRedirect=false,UseCookies=false,UseDefaultCredentials=false})){
            client.Timeout=TimeSpan.FromSeconds(30);client.MaxResponseContentBufferSize=8*1024*1024;
            client.DefaultRequestHeaders.Authorization=new AuthenticationHeaderValue("Bearer",access);
            using(var result=await client.GetAsync(new Uri(url,"/steam/"+uid+"/achievements/"+product)).ConfigureAwait(false)){
                result.EnsureSuccessStatusCode();
                return Decode(ReadFields.Json(await result.Content.ReadAsByteArrayAsync().ConfigureAwait(false)),product,(uid-76561197960265728UL).ToString());
            }
        }
    }
}
public partial class Dashboard {
    async void MedalIcon(Image target,string url){
        if(!prefs.Online||preview||AchievementIndex.Icon(url)=="")return;
        try{
            var bytes=await StoreClient.Download(url,384000,CancellationToken.None);
            if(!target.IsLoaded||!prefs.Online)return;
            using(var stream=new MemoryStream(bytes)){
                var b=new BitmapImage();b.BeginInit();b.CacheOption=BitmapCacheOption.OnLoad;b.DecodePixelWidth=64;b.StreamSource=stream;b.EndInit();b.Freeze();
                target.Source=b;
            }
        }catch{ /* Offline or no icon. Keep the state glyph. */ }
    }
    void FetchOfficial(Item g,Action render){
        if(!prefs.ReadProgress||!prefs.Online){MessageBox.Show(DialogOwner(),"请先在资料设置启用本机进度和联网。");return;}
        var products=g.SteamIds.Concat(new[]{g.SteamId}).Where(ReadFields.Id).Distinct().ToArray();
        if(products.Length==0){MessageBox.Show(DialogOwner(),"此作品没有已确认的 Steam 商品。");return;}
        StackPanel p;var w=Popup("补齐成就目录   /   已连接的 PlayLog 服务",675,665,out p);
        Label(p,"仅向你指定的 HTTPS 服务发送 SteamID64、商品号和本次设备授权。需要该服务已绑定账号且有权限。不会保存设备令牌，不要填写 Steam 密码或 Web API 密钥。");
        var box=SelectBox(p,"Steam 商品",products);
        var service=Input(p,"受信任的 PlayLog 地址（HTTPS）","",250);
        var user=Input(p,"已绑定 SteamID64","",17);
        Label(p,"PlayLog 设备令牌");var auth=Pop(p,new PasswordBox{Height=34,MaxLength=2048});
        var state=Label(p,"个人成就读取受账号隐私和服务缓存限制。");
        Actions(p,Act("授权本次读取",async ()=>{
            if(officialBusy||localBusy){state.Text="读取中，请等待当前任务完成。";return;}
            officialBusy=true;state.Text="正在请求已授权的成就目录…";
            try{
                var score=await OfficialScores.Get(service.Text.Trim(),auth.Password,user.Text.Trim(),products[box.SelectedIndex]);
                if(!w.IsVisible||!prefs.ReadProgress||quitting)return;
                var loaded=AchievementIndex.SaveOfficial(g,score);
                loaded.Saves=Facts(g).Saves;facts[g.Id]=loaded;
                state.Text="服务快照 "+ReadFields.Date(score.Seen)+"   ·   "+score.Total+" 个成就，保留较新记录。";render();
            }catch{state.Text="未读取到有效快照。请核对 HTTPS 服务、绑定、授权和账号可见性，原数据保留。";}
            finally{auth.Clear();officialBusy=false;}
        }),Act("关闭",w.Close));
        w.ShowDialog();
    }
    void Medals(Panel p,Item game){
        var head=Pop(p,new WrapPanel());
        var message=Label(p,checkResult,13);
        var body=Pop(p,new StackPanel());
        int mode=0,sort=0,number=0;string term="",profile="";bool reveal=false;
        Action render=null;
        render=()=>{
            body.Children.Clear();
            var current=Facts(game);
            if(current.Accounts.Count==0){
                Label(body,!prefs.ReadProgress?"本机成就读取未开启。":game.SteamIds.Count==0&&game.SteamId==""?"尚无已确认的 Steam 商品编号。":"未找到可信成就快照。可在 Steam 打开该作成就页后重新检查。");
            }else{
                var accounts=current.Accounts;
                int which=Math.Max(0,accounts.FindIndex(x=>x.Profile+":"+x.Product==profile));
                var account=SelectBox(body,"账号与商品",accounts.Select(row=>row.Account).ToArray(),which);
                var a=accounts[which];profile=a.Profile+":"+a.Product;
                account.SelectionChanged+=delegate{
                    if(account.SelectedIndex<0)return;
                    var next=accounts[account.SelectedIndex];profile=next.Profile+":"+next.Product;
                    reveal=false;number=0;render();
                };
                Label(body,(a.Total==0?"来源报告无成就":Tally(a)+" 已解锁   ·   "+(a.Complete?"目录完整":"局部快照，已知 "+a.Details.Count+" 个"))+"    /    "+(a.Source=="server"?"PlayLog 服务":"Steam 本机缓存"),16,Mint,true);
                Label(body,"来源时间 "+ReadFields.Date(a.Seen)+"  ·  检查 "+ReadFields.Date(a.ReadAt)+"  ·  解锁率不代表剧情进度。",13);
                var tabs=Pop(body,new WrapPanel());
                var search=SearchBox(tabs,term,"搜索成就",180);
                var filters=Pop(body,new WrapPanel());var list=Pop(body,new StackPanel());
                Action draw=null;draw=()=>{
                    filters.Children.Clear();list.Children.Clear();
                    string[] labels={"全部","已解锁","未解锁","未知"};
                    for(int k=0;k<4;k++){int index=k;Tab(filters,labels[k],mode==k,()=>{mode=index;number=0;draw();});}
                    Choices(filters,new[]{"最近解锁","名称"},sort,i=>{sort=i;number=0;draw();});
                    Tab(filters,reveal?"隐藏剧透":"显示隐藏信息",reveal,()=>{reveal=!reveal;draw();});
                    Func<Medal,bool> secret=m=>m.Hidden&&!m.Unlocked&&!reveal;
                    var rows=a.Details.Where(m=>mode==0||mode==(m.Unknown?3:m.Unlocked?1:2))
                        .Where(m=>(secret(m)?"隐藏成就":m.Name+" "+m.Description).IndexOf(term,StringComparison.CurrentCultureIgnoreCase)>=0);
                    var visible=(sort==1?rows.OrderBy(m=>secret(m)?"":m.Name):rows.OrderByDescending(m=>m.Unlocked).ThenByDescending(m=>m.When)).ToList();
                    number=Math.Min(number,Math.Max(0,(visible.Count-1)/12));
                    Label(list,visible.Count+" 个匹配成就"+(a.Total>a.Details.Count?"   ·   尚缺 "+(a.Total-a.Details.Count)+" 个定义，无法列出":""));
                    foreach(var item in visible.Skip(12*number).Take(12)){
                        var m=item;
                        var card=Pop(list,new DockPanel{Margin=new Thickness(0,5,0,8)});
                        var tile=Pop(card,new Grid{Width=44,Height=44,Margin=new Thickness(0,0,12,0),Background=B(Card)});
                        var glyph=Pop(tile,Compact(secret(m)?"?":m.Unknown?"–":m.Unlocked?"★":"☆",20,m.Unlocked?Mint:Dim));
                        glyph.HorizontalAlignment=HorizontalAlignment.Center;glyph.VerticalAlignment=VerticalAlignment.Center;
                        if(!secret(m)&&m.Icon!=""){var icon=Pop(tile,new Image());icon.Loaded+=delegate{MedalIcon(icon,m.Icon);};}
                        var text=Pop(card,new StackPanel());
                        string state=m.Unknown?"状态未知":m.Unlocked?"已解锁   "+ReadFields.Date(m.When):"未解锁   "+m.Goal;
                        Label(text,(secret(m)?"隐藏成就":m.Name)+"    ·    "+state,15,m.Unlocked?Mint:Ink,true);
                        if(!secret(m)&&m.Description!="")Label(text,m.Description,13);
                        if(m.Observed!=0&&m.Observed<a.Seen)Label(text,"保留记录   "+ReadFields.Date(m.Observed),12);
                    }
                    if(visible.Count>12)Pager(list,number,number*12+12<visible.Count,n=>{number=n;draw();});
                };
                search.TextChanged+=delegate{term=search.Text.Trim();number=0;draw();};draw();
            }
            if(current.Note!="")Label(body,current.Note);
            Label(body,"存档进度",16,Ink,true);
            if(current.Saves.Count==0)Label(body,"暂未读取到已支持的存档进度。");
            foreach(var line in current.Saves)Label(body,line);
        };
        Tab(head,"重新读取本机",false,()=>{
            message.Text=RequestCheck(true,false);
            if(!localBusy&&!localQueued)return;
            var timer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(350)};
            timer.Tick+=delegate{
                if(!body.IsLoaded){timer.Stop();return;}
                if(localBusy||localQueued)return;
                timer.Stop();message.Text=checkResult;render();
            };timer.Start();
        });
        Tab(head,"补齐成就目录",false,()=>FetchOfficial(game,render));
        Tab(head,"资料与匹配",false,()=>ShowFacts(game));
        render();
    }
}
