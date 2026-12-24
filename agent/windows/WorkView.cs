using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Collections.Generic;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using Microsoft.Win32;
using IO=System.IO.Path;

public static class Covers {
    public static BitmapSource Read(string path,int wide){
        using(var stream=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.Read)){
            if(stream.Length<10||stream.Length>64*1024*1024||(File.GetAttributes(path)&FileAttributes.ReparsePoint)!=0)
                throw new IOException("图片超出本机预览范围。");
            var decode=BitmapDecoder.Create(stream,BitmapCreateOptions.PreservePixelFormat,BitmapCacheOption.None);
            var frame=decode.Frames[0];
            if(frame.PixelWidth<1||frame.PixelHeight<1||frame.PixelHeight>16000||frame.PixelWidth>16000||(long)frame.PixelWidth*frame.PixelHeight>40000000)
                throw new IOException("图片像素过大。");
            int bound=Math.Max(1,Math.Min(wide,Math.Max(frame.PixelWidth,frame.PixelHeight)));
            stream.Position=0;
            var bitmap=new BitmapImage();bitmap.BeginInit();bitmap.CacheOption=BitmapCacheOption.OnLoad;
            bitmap.CreateOptions=BitmapCreateOptions.IgnoreColorProfile;
            if(frame.PixelWidth>=frame.PixelHeight)bitmap.DecodePixelWidth=bound;else bitmap.DecodePixelHeight=bound;
            bitmap.StreamSource=stream;bitmap.EndInit();bitmap.Freeze();return bitmap;
        }
    }
    public static string Save(string path){
        var image=Read(path,1400);
        if((Directory.CreateDirectory(DeskBook.Artwork).Attributes&FileAttributes.ReparsePoint)!=0)throw new IOException("封面目录不能重定向。");
        string name=Guid.NewGuid().ToString("N");
        using(var output=new FileStream(IO.Combine(DeskBook.Artwork,name+".png"),FileMode.CreateNew,FileAccess.Write,FileShare.None)){
            var e=new PngBitmapEncoder();e.Frames.Add(BitmapFrame.Create(image));e.Save(output);
        }
        return name;
    }
    public static string Locate(WorkCard card,string steam,IEnumerable<string> roots){
        Guid id;
        if(Guid.TryParseExact(card.Cover,"N",out id)){
            var p=IO.Combine(DeskBook.Artwork,id.ToString("N")+".png");if(File.Exists(p))return p;
        }
        uint app;if(!uint.TryParse(steam,out app)||app==0)return "";
        foreach(var root in roots){
            string cache=Libraries.Folder(IO.Combine(root,"appcache","librarycache"));
            if(cache=="")continue;
            var nested=IO.Combine(cache,app.ToString());
            if(Libraries.Folder(nested)!="")try{
                foreach(var sub in Directory.EnumerateDirectories(nested).Take(64)){
                    if(!System.Text.RegularExpressions.Regex.IsMatch(IO.GetFileName(sub),"^[a-fA-F0-9]{40}$")||Libraries.Folder(sub)=="")continue;
                    foreach(var name in new[]{"library_capsule_schinese.jpg","library_capsule.jpg","library_600x900_schinese.jpg","library_600x900.jpg"}){
                        string file=IO.Combine(sub,name);
                        if(File.Exists(file)&&Libraries.Clean(file)!="")return file;
                    }
                }
            }catch(IOException){}catch(UnauthorizedAccessException){}
            foreach(string n in new[]{"library_600x900","library_capsule","library_600x900_schinese","library_capsule_schinese"}){
                foreach(string p in new[]{IO.Combine(cache,app+"_"+n+".jpg"),IO.Combine(nested,n+".jpg"),IO.Combine(nested,n+".png")}){
                    if(File.Exists(p)&&Libraries.Clean(p)!="")return p;
                }
            }
        }
        return "";
    }
}

public partial class Dashboard {
    DeskBook book=new DeskBook();
    readonly Dictionary<string,BitmapSource> images=new Dictionary<string,BitmapSource>(StringComparer.OrdinalIgnoreCase);
    readonly Dictionary<string,string> covers=new Dictionary<string,string>();
    string CoverFor(Item g,string app=""){
        string key=g==null?"steam-"+app:g.Id;
        if(string.IsNullOrEmpty(key))return "";
        string path;
        if(!covers.TryGetValue(key,out path)){
            path=Covers.Locate(book.Card(key),g==null?app:g.SteamId,catalog.SteamRoots);
            if(g!=null&&(book.Card(key).Cover==""||path=="")){
                try{string remote=LocalExtras.Art(g.Id,Store(g));if(remote!="")path=remote;}catch(IOException){}catch(UnauthorizedAccessException){}
            }
            covers[key]=path;
        }
        return path;
    }
    BitmapSource Picture(string path){
        if(string.IsNullOrEmpty(path))return null;
        BitmapSource image;
        if(!images.TryGetValue(path,out image)){
            try{image=Covers.Read(path,272);}catch{image=null;}
            if(images.Count>=64)images.Remove(images.Keys.First());
            images[path]=image;
        }
        return image;
    }
    void Tile(Canvas panel,double x,double y,double size,int seed,Item game,string app=""){
        var bitmap=game==null?null:NativeIcon(game.Apps.FirstOrDefault()??game.Paths.FirstOrDefault(file=>File.Exists(file)));
        if(bitmap==null)bitmap=Picture(CoverFor(game,app));
        if(bitmap==null){Box(panel,x,y,size,size,"#263246",9);Icon(panel,"game",x+size*.23,y+size*.23,size*.54,Muted);return;}
        Box(panel,x,y,size,size,Bg,9).Background=new ImageBrush(bitmap){Stretch=Stretch.Uniform};
    }
    static TextBox Input(Panel panel,string name,string value,int max=160,bool lines=false){
        if(name!="")Label(panel,name,13,Dim,true);
        var box=new TextBox{Text=value??"",MaxLength=max,Foreground=B(Ink),CaretBrush=B(Mint),Background=B("#202838"),BorderBrush=B("#394357"),Padding=new Thickness(10,7,10,7),Margin=new Thickness(0,0,0,14),FontSize=15,MinHeight=37,AcceptsReturn=lines,TextWrapping=lines?TextWrapping.Wrap:TextWrapping.NoWrap,VerticalScrollBarVisibility=lines?ScrollBarVisibility.Auto:ScrollBarVisibility.Hidden};
        if(lines)box.Height=96;
        panel.Children.Add(box);return box;
    }
    static ComboBox SelectBox(Panel p,string title,string[] options,int selected=0){
        Label(p,title,13,Dim,true);
        var combo=new ComboBox{FontSize=15,Padding=new Thickness(9,6,9,6),MinHeight=38,Margin=new Thickness(0,0,0,14),ItemsSource=options,SelectedIndex=Math.Max(0,selected)};
        p.Children.Add(combo);return combo;
    }
    static string SizeText(long bytes){
        if(bytes>=1073741824)return (bytes/1073741824.0).ToString("0.00")+" GiB";
        if(bytes>=1048576)return (bytes/1048576.0).ToString("0.00")+" MiB";
        if(bytes>=1024)return (bytes/1024.0).ToString("0.0")+" KiB";
        return bytes+" B";
    }
    bool StoreEdits(Action edit){
        var previous=book;
        try{
            book=DeskBook.Load();edit();book.Save();
        }catch(Exception e){book=previous;Fail(e);return false;}
        images.Clear();covers.Clear();Draw();return true;
    }
    void Profile(Panel p,Item game){
        var c=book.Card(game.Id);
        var wrap=new DockPanel{Margin=new Thickness(0,4,0,13)};
        var info=new StackPanel();
        var bitmap=Picture(CoverFor(game));
        if(bitmap!=null){
            var cover=new Border{Width=114,Height=150,CornerRadius=new CornerRadius(10),Margin=new Thickness(0,0,19,10),Background=new ImageBrush(bitmap){Stretch=Stretch.UniformToFill}};
            DockPanel.SetDock(cover,Dock.Left);wrap.Children.Add(cover);
        }
        wrap.Children.Add(info);p.Children.Add(wrap);
        var remote=Store(game);
        string banner=LocalExtras.Art(game.Id,new StoreRecord{Cover=remote.Banner});
        if(banner!="")try{p.Children.Add(new Image{Source=Covers.Read(banner,820),Stretch=Stretch.Uniform,Height=128,HorizontalAlignment=HorizontalAlignment.Left,Margin=new Thickness(0,0,0,14)});}catch(Exception){Label(p,"横图解码失败，已保留其他资料。");}
        string original=c.Original!=""?c.Original:game.Original!=""?game.Original:game.Title;
        if(remote.At>0){
            Label(info,"Steam 商店  ·  "+remote.Basis+(remote.Wiki!=""?"  ·  中文名来自 Wikidata":""),13,Mint,true);
            if(remote.Display!=game.Display)Label(info,remote.Display,15,Ink,true);
            if(remote.Name!=game.Display&&remote.Name!=remote.Display&&remote.Name!=original)Label(info,remote.Name,14);
        }
        if(original!=""&&original!=game.Display)Label(info,original,15,Ink,true);
        if(c.Aliases!="")Label(info,"别名    "+c.Aliases,14);
        string company;
        if(c.Studio!="")Label(info,c.Studio,14,Ink);
        else if(remote.Studio!="")Label(info,"开发商    "+remote.Studio,14,Ink);
        else if(prefs.Details.TryGetValue(game.Id,out company))Label(info,company,14,Ink);
        if(remote.Publisher!="")Label(info,"发行商    "+remote.Publisher,14,Ink);
        string genre=c.Genres!=""?c.Genres:remote.Genres,release=c.Released!=""?c.Released:remote.Released;
        if(release!="")Label(info,"发行日期    "+release,14,Ink);
        if(genre!="")Label(info,genre,14);
        if(game.Store!="")try{
            var d=Preferences.Serializer().Deserialize<Dictionary<string,object>>(game.Store);
            var fields=new List<string>();
            foreach(string key in new[]{"developers","publishers","genres","release_date"}){
                object value;if(!d.TryGetValue(key,out value)||value==null)continue;
                var list=value as System.Collections.IEnumerable;
                fields.Add(value is string?(string)value:list==null?"":string.Join("、",list.Cast<object>()));
            }
            Label(info,"已导入 Steam 资料    "+string.Join("    ·    ",fields.Where(x=>x!="")),13);
        }catch{Label(info,"无法读取已导入的资料",13);}
        if(c.Summary!=""||remote.About!="")Label(p,c.Summary!=""?c.Summary:remote.About,14,Ink);
        var progress=Facts(game);
        if(progress.Accounts.Count>0)Label(p,"成就    "+string.Join("    ",progress.Accounts.Select(a=>a.Account+"    "+Tally(a))),15,Mint,true);
        if(progress.Saves.Count>0)Label(p,progress.Saves[0],14,Mint,true);
        Label(info,(c.Star?"★    ":"")+SourceName(game)+"    ·    "+BuildLabel(game)+"    ·    "+(game.Enabled?"已启用":"已停用"),14,Mint,true);
        Label(info,game.Count==0?"还没有本机已结束场次":"已结束 "+game.Count+" 场     观察运行 "+TimeCode(game.Total),16,Ink,true);
        if(c.ManualMinutes.HasValue)Label(info,"个人补录    "+c.ManualMinutes+" 分钟 · 未计入观察时长",14);
        for(int i=0;i<game.History.Count;i++)Label(info,game.Accounts[i]+"    历史 "+(game.History[i]/60)+" 小时 "+(game.History[i]%60)+" 分",14);
        Label(info,game.History.Count==0?"平台历史未读取。成就与存档进度请打开下方详情。":"平台累计独立显示，不加入本机运行时间。",13);
    }
    void Edit(Item g){
        var c=book.Card(g.Id);StackPanel p;var w=Popup("编辑作品",690,767,out p);
        Label(p,"显示名称会随档案导出。个人封面、别名与备注仅保存在此电脑，重新扫描不会覆盖。");
        var name=Input(p,"本机名称 · 保存后也用于导出",g.Title,120);
        var automatic=Option(p,"界面优先显示自动匹配的中文名，保留本机原名",!(c.ManualName??(book.Cards.ContainsKey(g.Id)&&c.Original!=g.Title)));
        name.TextChanged+=(o,e)=>{if(name.Text.Trim()!=g.Title)automatic.IsChecked=false;};
        var original=Input(p,"原名",c.Original!=""?c.Original:g.Original!=""?g.Original:g.Title);
        var aliases=Input(p,"别名 · 也可用来搜索",c.Aliases,400);
        var fav=Option(p,"加入本机收藏",c.Star);
        var minutes=Input(p,"个人补录的累计分钟 · 单独显示，留空表示未知",c.ManualMinutes.HasValue?c.ManualMinutes.ToString():"",9);
        var time=SelectBox(p,"主库优先显示的历史来源",new[]{"自动 · 多账号时不合计"}.Concat(g.Accounts).ToArray(),1+g.HistoryKeys.IndexOf(c.TimeSource));
        string custom=c.Cover,picked=null;
        var status=Label(p,custom==""?"优先使用已缓存的商店封面，其次使用本地图片。":"使用自选图片。",14,Mint);
        Actions(p,Act("选择封面",()=>{
            var d=new OpenFileDialog{Filter="游戏封面|*.png;*.jpg;*.jpeg;*.bmp",CheckFileExists=true};
            if(d.ShowDialog(w)==true){picked=d.FileName;status.Text=IO.GetFileName(picked);}
        }),Act("恢复自动封面",()=>{picked=null;custom="";status.Text="自动使用本地封面";}));
        var studio=Input(p,"开发商 / 发行商",c.Studio);
        var genre=Input(p,"类型",c.Genres);
        var date=Input(p,"发行日期",c.Released);
        var summary=Input(p,"简介",c.Summary,2000,true);
        Actions(p,Act("保存修改",()=>{
            int entered=0;
            if(minutes.Text.Trim()!=""&&(!int.TryParse(minutes.Text,out entered)||entered<0)){MessageBox.Show(w,"请填入非负整数分钟或留空。");return;}
            string title=name.Text.Trim();
            if(title==""||title.Any(char.IsControl)||title.Contains("\"")){MessageBox.Show(w,"请输入不含英文双引号的有效名称。");return;}
            w.Close();Job(async delegate{
                if(picked!=null)custom=Covers.Save(picked);
                if(g.Title!=title)await Agent.Cli("rename","--game-id",g.Id,"--title",title);
                if(StoreEdits(()=>book.Cards[g.Id]=new WorkCard{TimeSource=time.SelectedIndex<=0?"":g.HistoryKeys[time.SelectedIndex-1],ManualMinutes=minutes.Text.Trim()==""?(long?)null:entered,ManualName=automatic.IsChecked!=true,Original=original.Text.Trim(),Aliases=aliases.Text.Trim(),Studio=studio.Text.Trim(),Genres=genre.Text.Trim(),Released=date.Text.Trim(),Summary=summary.Text.Trim(),Cover=custom,Star=fav.IsChecked==true}))
                Tell("已保存作品资料");
            });
        }),Act("取消",()=>w.Close()));w.ShowDialog();
    }
    Item ChooseWork(string except=""){
        Item selected=null;StackPanel p;var w=Popup("关联已有作品",630,590,out p);
        Label(p,"按名称或别名查找。只改变此后记录的归属，原始场次、平台所有权和账号资料保持不变。");
        var box=Input(p,"","");var listBox=new ListBox{Height=285,FontSize=16,Background=B(Card),Foreground=B(Ink),BorderThickness=new Thickness(0),Margin=new Thickness(0,5,0,14)};
        p.Children.Add(listBox);
        Action filterList=()=>{listBox.Items.Clear();foreach(var g in data.Library.Where(x=>x.Id!=except&&book.Match(x,box.Text)))listBox.Items.Add(new ListBoxItem{Content=g.Display+"   ·   "+SourceName(g)+"   ·   "+g.Id.Substring(0,8),Tag=g,Padding=new Thickness(11,8,9,8)});};
        box.TextChanged+=(o,e)=>filterList();filterList();
        Actions(p,Act("选择作品",()=>{var row=listBox.SelectedItem as ListBoxItem;if(row!=null){selected=(Item)row.Tag;w.Close();}}),Act("取消",()=>w.Close()));
        w.ShowDialog();return selected;
    }
    string PickExe(){
        var d=new OpenFileDialog{Title="选择实际游戏程序",Filter="Windows 程序|*.exe",CheckFileExists=true,RestoreDirectory=true};
        return d.ShowDialog(this)==true?d.FileName:null;
    }
    void AddTo(Item game,string previous="",bool correction=false){
        if(previous!=""&&Agent.Recording){MessageBox.Show(this,"请先暂停记录，再更改现有规则。");return;}
        var target=correction?ChooseWork(game.Id):game;if(target==null)return;
        string path=correction?previous:PickExe();if(path==null)return;
        if(!Ask("将以下程序关联到「"+target.Title+"」？\n\n"+path+(previous!=""?"\n\n原规则将停用，既有场次和来源保留。请另行核对原来的归档目录。":"\n原有安装仍保留。")))return;
        Job(async delegate{
            await Agent.Link(target,path,previous,game.Id);
            if(prefs.Media){await Task.Run(()=>Organizer.Media(new Catalog(),prefs,true));prefs.Save();}
            Tell("已更新，原始记录仍保留。"+(Agent.Recording?"":"可在概览开始记录。"));
        });
    }
    void Diagnose(Item g){
        StackPanel p;var w=Popup("来源与诊断",800,703,out p);
        Label(p,g.Title+"    ·    本机作品 "+g.Id,15,Mint,true);
        foreach(var row in g.Products)Label(p,"商品    "+row);
        Label(p,"新增安装可以保留多个本体。换目录请用「重新定位」。错误归属会改到另一款作品，历史场次保留。替换规则前先暂停记录。");
        Actions(p,Act("追加安装",()=>{w.Close();AddTo(g);}),Act(g.Enabled?"停用记录":"启用记录",()=>{w.Close();Enable(g);}));
        foreach(var exe in g.Paths){
            var path=exe;
            bool valid=Libraries.Clean(path)!=""&&File.Exists(path);
            Label(p,valid?"可读取    "+path:"路径失效或无权访问    "+path,14,valid?Ink:"#FFBD90",true);
            if(valid)try{var info=System.Diagnostics.FileVersionInfo.GetVersionInfo(path);Label(p,"文件信息    "+(info.ProductVersion??info.FileVersion??"版本未知")+"    "+info.CompanyName,13);}catch{}
            Actions(p,Act("重新定位",()=>{w.Close();AddTo(g,path);}),Act("纠正归属",()=>{w.Close();AddTo(g,path,true);}),Act("打开目录",()=>{if(valid)OpenFile(IO.GetDirectoryName(path));}));
        }
        foreach(var x in Agent.Corrections(g.Id))Label(p,x,13);
        Label(p,"如果没有开始计时，请确认已启用记录，并核对游戏启动后的实际程序。启动器、受保护进程和短于采样间隔的运行可能无法观察。");
        w.ShowDialog();
    }
}
