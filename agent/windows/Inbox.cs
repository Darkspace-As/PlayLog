using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Controls;
using IO=System.IO.Path;

public sealed class InboxFile {
    public string FilePath="",Product="",Game="",Format="";
    public long Stamp,Bytes;
    public bool Video,Offline,Writing;
    public string Key{get{return InboxIndex.Hash(FilePath.ToUpperInvariant()+"|"+Stamp+"|"+Bytes);}}
    public bool Valid(){try{return Unchanged();}catch{return false;}}
    bool Unchanged(){
        if(Libraries.Clean(FilePath)==""||!InboxIndex.Media(FilePath))return false;
        var f=new FileInfo(FilePath);
        return f.Exists&&f.Length==Bytes&&f.LastWriteTimeUtc.Ticks==Stamp&&!Writing;
    }
}
public static class InboxIndex {
    static readonly StringComparer IC=StringComparer.OrdinalIgnoreCase;
    public static string Hash(string s){
        using(var hash=System.Security.Cryptography.SHA256.Create())return BitConverter.ToString(hash.ComputeHash(System.Text.Encoding.UTF8.GetBytes(s))).Replace("-","");
    }
    static string Cache(){
        string folder=Path.Combine(Agent.Root,"desktop-inbox");
        if((Directory.CreateDirectory(folder).Attributes&FileAttributes.ReparsePoint)!=0)throw new IOException("索引目录已重定向");
        return folder;
    }
    static string[] clips={".mp4",".mov",".mkv",".webm"};
    public static bool Media(string f){return clips.Contains(Path.GetExtension(f),IC)||new[]{".png",".jpeg",".jpg",".bmp",".webp"}.Contains(Path.GetExtension(f),IC);}
    public static string Poster(InboxFile item){return Path.Combine(Cache(),item.Key+".png");}
    static void Write(string dest,string value){
        var temp=dest+"."+Guid.NewGuid().ToString("N");
        File.WriteAllText(temp,value);
        if(File.Exists(dest))File.Replace(temp,dest,null);else File.Move(temp,dest);
    }
    // Each source has its own page cursor. Revisit from the beginning after the last
    // page to notice updates and files added before the cursor. Never delete originals.
    public static List<InboxFile> Scan(string root,string product,Catalog cat,IEnumerable<Watch> watches,Snapshot snap,int batch=512){
        string raw=Path.GetFullPath(root);
        string key=Path.Combine(Cache(),Hash(raw.ToUpperInvariant()));
        string index=key+".json",cursor=key+".cursor";
        var rows=new Dictionary<string,InboxFile>(IC);
        var json=Preferences.Serializer();json.MaxJsonLength=128*1024*1024;
        bool safe=Libraries.Folder(raw)!="";
        try{
            if(File.Exists(index)&&new FileInfo(index).Length<json.MaxJsonLength&&(File.GetAttributes(index)&FileAttributes.ReparsePoint)==0)
                foreach(var row in json.Deserialize<InboxFile[]>(File.ReadAllText(index))){
                    if(IC.Equals(Path.GetDirectoryName(row.FilePath),raw)&&Media(row.FilePath))rows[row.FilePath]=row;
                }
        }catch{cat.Warn("素材索引损坏，将重新索引该目录。");rows.Clear();}
        try{
            if(!safe)throw new DirectoryNotFoundException();
            string after=File.Exists(cursor)&&new FileInfo(cursor).Length<8192&&(File.GetAttributes(cursor)&FileAttributes.ReparsePoint)==0?File.ReadAllText(cursor):"";
            var files=Directory.EnumerateFiles(raw).Where(Media).OrderBy(x=>x,IC).ToList();
            var chunk=files.Where(x=>IC.Compare(x,after)>0).Take(batch+1).ToList();
            var names=new HashSet<string>(files,IC);
            foreach(var entry in rows)entry.Value.Offline=!names.Contains(entry.Key);
            foreach(var path in chunk.Take(batch)){
                try{
                    if(Libraries.Clean(path)=="")continue;
                    var f=new FileInfo(path);
                    rows[path]=new InboxFile{FilePath=path,Stamp=f.LastWriteTimeUtc.Ticks,Bytes=f.Length,
                        Video=clips.Contains(f.Extension,IC),Format=f.Extension.TrimStart('.').ToUpperInvariant(),
                        Writing=f.Length==0||DateTime.UtcNow-f.LastWriteTimeUtc<TimeSpan.FromSeconds(2)};
                }catch{cat.Warn("有素材正在写入或权限不足，下次继续。");}
            }
            if(rows.Values.Any(x=>x.Writing&&!x.Offline&&x.Bytes>0&&new DateTime(x.Stamp,DateTimeKind.Utc)>DateTime.UtcNow.AddSeconds(-4)))cat.MoreMedia=true;
            Write(index,json.Serialize(rows.Values));
            Write(cursor,chunk.Count>batch?chunk[batch-1]:"");
            if(chunk.Count>batch)cat.MoreMedia=true;
        }catch{foreach(var r in rows.Values)r.Offline=true;cat.Warn("素材目录离线、权限不足或索引不可写，保留已有预览。");}
        var selected=new Dictionary<string,string>(IC);
        foreach(var w in watches.Where(x=>IC.Equals(x.Root,raw)&&x.Kind!="save"&&x.Selection!="[]"))
            foreach(var f in json.Deserialize<string[]>(w.Selection))selected[f]=w.Game;
        var work=snap.Library.FirstOrDefault(g=>product!=""&&g.SteamIds.Contains(product));
        foreach(var row in rows.Values){
            string game;
            row.Product=product;
            row.Game=work!=null?work.Id:selected.TryGetValue(Path.GetFileName(row.FilePath),out game)?game:"";
        }
        return rows.Values.ToList();
    }
    public static BitmapSource ReadPoster(InboxFile row){
        var path=Poster(row);
        if(File.Exists(path)&&(File.GetAttributes(path)&FileAttributes.ReparsePoint)==0)try{return Covers.Read(path,360);}catch{}
        if(!row.Valid())throw new IOException("文件离线或正在写入");
        if(row.Video)return null;
        var image=Covers.Read(row.FilePath,360);
        if(!row.Valid())throw new IOException("文件已变化");
        SavePoster(row,image);return image;
    }
    public static void SavePoster(InboxFile row,BitmapSource image){
        try{
            string path=Poster(row),temp=path+"."+Guid.NewGuid().ToString("N");
            var codec=new PngBitmapEncoder();codec.Frames.Add(BitmapFrame.Create(image));
            using(var s=new FileStream(temp,FileMode.CreateNew))codec.Save(s);
            if(File.Exists(path))File.Replace(temp,path,null);else File.Move(temp,path);
        }catch(IOException){}catch(UnauthorizedAccessException){}
    }
}
public partial class Dashboard {
    static async Task<BitmapSource> FirstFrame(string path){
        var player=new MediaPlayer{IsMuted=true,ScrubbingEnabled=true};
        var open=new TaskCompletionSource<bool>();
        player.MediaOpened+=(s,e)=>open.TrySetResult(true);
        player.MediaFailed+=(s,e)=>open.TrySetResult(false);
        try{
            player.Open(new Uri(path));
            if(await Task.WhenAny(open.Task,Task.Delay(4000))!=open.Task||!open.Task.Result||!player.HasVideo)return null;
            player.Position=TimeSpan.FromMilliseconds(100);player.Play();await Task.Delay(280);player.Pause();
            int height=(int)Math.Min(460,Math.Max(1,320.0*player.NaturalVideoHeight/Math.Max(1,player.NaturalVideoWidth)));
            var drawing=new DrawingVisual();
            using(var c=drawing.RenderOpen())c.DrawVideo(player,new Rect(0,0,320,height));
            var image=new RenderTargetBitmap(320,height,96,96,PixelFormats.Pbgra32);image.Render(drawing);image.Freeze();return image;
        }finally{player.Close();}
    }
    async void InboxPoster(Image image,TextBlock state,InboxFile row){
        if(row.Writing){state.Text="等待文件稳定";return;}
        await thumbnails.WaitAsync();
        try{
            if(!image.IsLoaded)return;
            var poster=await Task.Run(()=>InboxIndex.ReadPoster(row));
            if(poster==null&&row.Video&&image.IsLoaded){
                poster=await FirstFrame(row.FilePath);
                if(poster!=null)await Task.Run(()=>InboxIndex.SavePoster(row,poster));
            }
            if(image.IsLoaded){image.Source=poster;state.Text=poster!=null?"":row.Video?"视频编码不支持或文件不完整":"图片解码失败";}
        }catch{state.Text=row.Offline?"原件离线，暂无缓存":"读取失败，请检查权限或格式";}
        finally{thumbnails.Release();}
    }
    bool inboxAll;
    int inboxPage;
    void Inbox(){
        StackPanel p;var w=Popup("素材收件箱",951,745,out p);
        Action render=null;
        render=()=>{
        p.Children.Clear();Label(p,"素材收件箱",23,Ink,true);
        var rows=catalog.Inbox.Where(r=>inboxAll||r.Game=="").OrderByDescending(x=>x.Stamp).ToList();
        int pages=Math.Max(1,(rows.Count+11)/12);inboxPage=Math.Max(0,Math.Min(pages-1,inboxPage));
        Label(p,(!prefs.Inbox||!prefs.Media)?"先在读取范围开启自动归档和收件箱。":"共 "+rows.Count+" 个  ·  "+(inboxPage+1)+" / "+pages+" 页    按文件修改时间排序    "+(catalog.MoreMedia?"尚有素材待扫描":"不推断拍摄时间"));
        var tabs=Pop(p,new WrapPanel());
        Tab(tabs,"待匹配",!inboxAll,()=>{inboxAll=false;inboxPage=0;render();});
        Tab(tabs,"所有来源",inboxAll,()=>{inboxAll=true;inboxPage=0;render();});
        Tab(tabs,"继续扫描",false,()=>{w.Close();ScanNow();});
        Tab(tabs,"读取范围",false,Configure);
        Tab(tabs,"添加媒体目录",false,MediaDirectory);
        if(rows.Count==0)Label(p,inboxAll?"这里还没有已索引的素材。":"没有待匹配素材。已关联的截图、录像可在「所有来源」或对应作品中查看。");
        var grid=new WrapPanel();p.Children.Add(grid);
        foreach(var r in rows.Skip(12*inboxPage).Take(12)){
            var item=r;var card=new StackPanel{Width=202,Margin=new Thickness(0,2,12,7)};
            var frame=new Canvas{Width=202,Height=117};card.Children.Add(frame);grid.Children.Add(card);
            var btn=Click(frame,0,0,202,113,"预览 "+IO.GetFileName(item.FilePath),Card,"#243449",()=>PreviewInbox(item,w,rows),10);
            var contents=new Grid();btn.Child=contents;
            var status=Label(contents,"加载中…",13);
            status.HorizontalAlignment=HorizontalAlignment.Center;status.VerticalAlignment=VerticalAlignment.Center;
            var image=new Image{Stretch=Stretch.Uniform,Margin=new Thickness(2)};contents.Children.Add(image);
            image.Loaded+=(o,e)=>InboxPoster(image,status,item);
            var tag=(item.Video?"▶  ":"")+item.Format+"    "+new DateTime(item.Stamp,DateTimeKind.Utc).ToLocalTime().ToString("yyyy-MM-dd");
            var note=Label(card,tag+"   "+(item.Offline?"离线":item.Game==""?"待匹配":"已关联"),12,item.Offline?Dim:Mint);
            note.ToolTip=IO.GetFileName(item.FilePath);
        }
        if(pages>1)Pager(p,inboxPage,inboxPage+1<pages,n=>{inboxPage=n;render();((ScrollViewer)w.Content).ScrollToTop();},pages);
        };
        render();w.ShowDialog();
    }
    void MediaDirectory(){
        if(scanning||working)return;
        if(!prefs.Inbox||!prefs.Media){Configure();return;}
        var dir=PickDirectory("索引素材文件夹","只读取本层的图片与成品录像。不会自动归属或导出。");
        if(dir==null||!Ask("索引此目录中的截图与视频并允许在本机缓存缩略图？\n"+dir))return;
        if(!prefs.MediaRoots.Contains(dir,StringComparer.OrdinalIgnoreCase))prefs.MediaRoots.Add(dir);
        prefs.Save();ScanNow();
    }
    void PreviewInbox(InboxFile row,Window parent,List<InboxFile> rows){
        StackPanel p;var w=Popup("查看原素材",833,742,out p);w.Owner=parent;
        Action<InboxFile> show=null;
        show=entry=>{
        var selected=entry;
        p.Children.Clear();Label(p,"查看原素材",23,Ink,true);
        Label(p,IO.GetFileName(selected.FilePath)+"    ·    "+selected.Format+"    ·    "+SizeText(selected.Bytes),15,Ink,true);
        Label(p,"修改于 "+new DateTime(selected.Stamp,DateTimeKind.Utc).ToLocalTime().ToString("yyyy-MM-dd HH:mm:ss zzz")+"    ·    "+(selected.Offline?"原件离线":"尚未确认拍摄日期"));
        int pos=rows.IndexOf(selected);
        Pager(p,pos,pos+1<rows.Count,n=>show(rows[n]),rows.Count);
        bool valid=selected.Valid();
        if(!valid)Label(p,"原件离线、权限不足或正在写入。请稍后重新扫描。");
        else{
            if(selected.Video)Player(p,w,selected.FilePath);
            else{
                var image=new Image{Height=320,Stretch=Stretch.Uniform};p.Children.Add(image);
                var state=Label(p,"正在载入…");
                image.Loaded+=async(a,b)=>{try{image.Source=await Task.Run(()=>Covers.Read(selected.FilePath,2400));state.Text="";}catch{state.Text="图片损坏或缺少对应解码器。";}};
                Zoom(p,image);
            }
            Actions(p,Act("打开所在目录",()=>OpenFile(IO.GetDirectoryName(selected.FilePath))),Act("系统打开",()=>{if(selected.Valid())OpenFile(selected.FilePath);}));
            if(selected.Game==""&&data.Library.Count>0){
                var games=data.Library.OrderBy(g=>g.Display).ToList();
                var to=SelectBox(p,"确认归属后，记录器将复制这个文件。",new[]{"请选择作品"}.Concat(games.Select(g=>g.Display+"   ·   "+g.Source+"   "+ShortId(g.Id))).ToArray());
                Actions(p,Act("确认归档",()=>{
                    if(to.SelectedIndex<1||!selected.Valid())return;
                    var game=games[to.SelectedIndex-1];
                    if(!Ask("只把这个文件归档到「"+game.Display+"」？"))return;
                    w.Close();
                    Job(async delegate{await Agent.Track(selected.Video?"recording":"screenshot",IO.GetDirectoryName(selected.FilePath),game.Id,"",IO.GetFileName(selected.FilePath));selected.Game=game.Id;Tell("已登记。等待记录器复制稳定文件。");});
                }));
            }
        }
        };
        show(row);
        w.ShowDialog();
    }
    void Zoom(Panel p,Image image){
        var scroll=new ScrollViewer{Height=image.Height,HorizontalScrollBarVisibility=ScrollBarVisibility.Auto,VerticalScrollBarVisibility=ScrollBarVisibility.Auto};
        int index=p.Children.IndexOf(image);p.Children.RemoveAt(index);scroll.Content=image;p.Children.Insert(index,scroll);
        double h=image.Height;
        var scale=new Slider{Minimum=1,Maximum=4,Value=1,Margin=new Thickness(0,6,0,12),ToolTip="缩放图片"};
        scale.ValueChanged+=(s,e)=>image.Height=h*scale.Value;p.Children.Insert(index+1,scale);
    }
    void Player(Panel p,Window w,string file){
        var clip=new MediaElement{Height=285,LoadedBehavior=MediaState.Manual,UnloadedBehavior=MediaState.Close,Stretch=Stretch.Uniform,ScrubbingEnabled=true,IsMuted=true};
        p.Children.Add(clip);var info=Label(p,"正在检查系统视频解码器…");
        clip.MediaFailed+=(s,e)=>info.Text="系统未能解码这段视频。请检查文件完整性或用外部播放器打开。";
        clip.MediaOpened+=(s,e)=>{info.Text=clip.NaturalVideoWidth+" × "+clip.NaturalVideoHeight+"    "+(clip.NaturalDuration.HasTimeSpan?clip.NaturalDuration.TimeSpan.ToString(@"hh\:mm\:ss"):"时长未知");};
        clip.Source=new Uri(file);clip.Pause();
        w.Closed+=(s,e)=>clip.Close();
        Actions(p,Act("播放",()=>clip.Play()),Act("暂停",()=>clip.Pause()),Act("静音 / 声音",()=>clip.IsMuted=!clip.IsMuted));
    }
}
