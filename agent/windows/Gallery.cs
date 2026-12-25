using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Collections.Generic;
using System.Linq;
using System.IO;
using Microsoft.Win32;
using IO=System.IO.Path;

public static partial class Agent {
    [DllImport(DLL,CallingConvention=CallingConvention.Cdecl)] [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    static extern IntPtr sqlite3_column_blob(IntPtr stmt,int index);
    [DllImport(DLL,CallingConvention=CallingConvention.Cdecl)] [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    static extern int sqlite3_column_bytes(IntPtr stmt,int index);
    public static BitmapSource Thumbnail(SavedObject entry){
        byte[] data=null;
        Index(db=>Query(db,"SELECT jpeg FROM capture_thumbnails t WHERE t.game_id='"+Guid.Parse(entry.Game)+"' AND t.sha256='"+(System.Text.RegularExpressions.Regex.IsMatch(entry.Hash,"^[0-9a-f]{64}$")?entry.Hash:"")+"' AND length(jpeg)<=524288",s=>{
            var ptr=sqlite3_column_blob(s,0);int n=sqlite3_column_bytes(s,0);
            if(n>0&&n<=524288&&ptr!=IntPtr.Zero){data=new byte[n];Marshal.Copy(ptr,data,0,n);}
        }));
        if(data==null){CheckOriginal(entry);return Covers.Read(ObjectFile(entry),320);}
        using(var stream=new MemoryStream(data)){
            var image=new BitmapImage();image.BeginInit();image.CacheOption=BitmapCacheOption.OnLoad;
            image.DecodePixelWidth=320;image.StreamSource=stream;image.EndInit();image.Freeze();return image;
        }
    }
    public static string Video(SavedObject entry){
        if(entry.Kind!="recording"||!new[]{"mp4","mov","webm","mkv"}.Contains(entry.Ext))throw new IOException("录像格式不可播放。");
        var dir=Directory.CreateDirectory(IO.Combine(Runtime,"Playback"));
        if((dir.Attributes&FileAttributes.ReparsePoint)!=0)throw new IOException("播放目录被重定向。");
        string path=IO.Combine(dir.FullName,Guid.Parse(entry.Id)+"."+entry.Ext);
        if(!File.Exists(path))CopyAsset(entry,path);
        if((File.GetAttributes(path)&FileAttributes.ReparsePoint)!=0)throw new IOException("副本路径被重定向。");
        using(var stream=File.OpenRead(path))if(Digest(stream)!=entry.Hash.ToUpperInvariant())throw new IOException("播放副本已损坏，请清理运行缓存后重试。");
        return path;
    }
}

public partial class Dashboard {
    static string Protection(Item g){
        return (g.Protected>0?"已启用 "+g.Protected+" 个存档来源":"未启用存档来源")+"    ·    "+(g.LastBackup.HasValue?"最近成功备份 "+g.LastBackup.Value.ToString("yyyy-MM-dd HH:mm"):"暂无备份，需游戏退出且文件稳定");
    }
    static string Kind(SavedObject entry){return entry.Kind=="save"?"存档版本":entry.Kind=="recording"?"录像":entry.Kind=="artwork"?"图片":"截图";}
    string Attached(SavedObject entry){return entry.Session!=""?entry.Session:book.Note(entry.Id).RoundId;}
    readonly System.Threading.SemaphoreSlim thumbnails=new System.Threading.SemaphoreSlim(2);
    // Query only visible page covers. A late result must not populate a different page.
    async void AlbumPreview(Image image,string game,string kind,DeskBook notes,DateTime? from,DateTime? until,bool starred){
        try{
            SavedObject sample;
            await thumbnails.WaitAsync();
            try{
                if(!image.IsLoaded)return;
                sample=await Task.Run(()=>Agent.Archive(game,kind,0,1,"",notes,from,until??DateTime.MaxValue,starred).FirstOrDefault());
            }finally{thumbnails.Release();}
            if(!image.IsLoaded||sample==null)return;
            if(sample.Kind=="recording"&&sample.Bytes>=128*1024*1024){
                image.ToolTip="录像较大，请打开相册后按需播放。";return;
            }
            LoadThumbnail(image,sample,new TextBlock());
        }catch(Exception){image.ToolTip="暂时无法读取相册预览，请重新打开或检查档案。";}
    }
    async void LoadThumbnail(Image image,SavedObject entry,TextBlock errorLabel){
        try{
            await thumbnails.WaitAsync();
            try{
                if(!image.IsLoaded)return;
                var source=entry.Kind=="recording"?await FirstFrame(await Task.Run(()=>Agent.Video(entry))):await Task.Run(()=>Agent.Thumbnail(entry));
                if(source==null){errorLabel.Text="编码或文件不支持";return;}
                errorLabel.Text="";
                if(image.IsLoaded)image.Source=source;
            }finally{thumbnails.Release();}
        }catch{errorLabel.Text="文件缺失或解码失败";errorLabel.Foreground=B("#F9B998");}
    }
    void MediaStrip(Panel parent,List<SavedObject> entries,Item game,Window owner,Dictionary<string,CheckBox> checks=null){
        var grid=new WrapPanel();parent.Children.Add(grid);
        foreach(var obj in entries){
            var entry=obj;var note=book.Note(entry.Id);
            var target=game??data.Library.FirstOrDefault(x=>x.Id==entry.Game);
            if(target==null)continue;
            var item=new StackPanel{Width=168,Margin=new Thickness(0,0,12,14)};
            var frame=new Canvas{Width=168,Height=107};item.Children.Add(frame);grid.Children.Add(item);
            var button=Click(frame,0,0,168,103,Kind(entry)+" "+entry.When.ToString("g"),Card,"#213542",()=>{ShowObject(target,entry);},10,Line);
            var contents=new Grid{ClipToBounds=true};button.Child=contents;
            var caption=new TextBlock{Text=entry.Kind=="save"?entry.Count+" 个文件":entry.Kind=="recording"?"▶   "+entry.Ext.ToUpperInvariant():"",FontSize=16,Foreground=B(Mint),VerticalAlignment=VerticalAlignment.Center,HorizontalAlignment=HorizontalAlignment.Center};
            contents.Children.Add(caption);
            if(entry.Kind!="save"&&(entry.Kind!="recording"||entry.Bytes<128*1024*1024)){
                var image=new Image{Stretch=Stretch.UniformToFill,Margin=new Thickness(2)};
                contents.Children.Add(image);
                image.Loaded+=(o,e)=>LoadThumbnail(image,entry,caption);
            }
            var tag=new Border{Background=B("#DB111725"),CornerRadius=new CornerRadius(6),Padding=new Thickness(7,3,7,3),HorizontalAlignment=HorizontalAlignment.Left,VerticalAlignment=VerticalAlignment.Top,Margin=new Thickness(6),Child=new TextBlock{Text=(note.Star?"★  ":"")+Kind(entry),Foreground=B(note.Star?Mint:Ink),FontSize=12}};
            contents.Children.Add(tag);
            var when=new TextBlock{Text=(entry.Evidence=="steam_index"?"平台 ":entry.Evidence=="file_modified"?"修改 ":"归档 ")+entry.When.ToString("yy-MM-dd HH:mm"),Foreground=B(Ink),FontSize=13,Margin=new Thickness(1,4,0,4)};
            item.Children.Add(when);
            string desc=game==null?target.Display:note.Text==""?SizeText(entry.Bytes)+"   ·   "+(Attached(entry)==""?"未关联":"已关联"):note.Text;
            item.Children.Add(new TextBlock{Text=desc,ToolTip=desc,TextTrimming=TextTrimming.CharacterEllipsis,Foreground=B(Dim),FontSize=12});
            if(checks!=null)checks[entry.Id]=Option(item,"选中",false);
        }
    }
    void Gallery(Item game,string kind="",int number=0,string session="",DateTime? date=null){
        StackPanel p;var w=Popup(game.Title+"  ·  "+(session!=""?"本次游玩":kind=="save"?"存档版本":"素材"),852,786,out p);
        Label(p,Protection(game),14,Mint);
        MediaBrowser(p,w,game,kind,number,session,date);
        w.ShowDialog();
    }
    void ImagesPage(){
        var p=new StackPanel();
        PageHeader(p,data.Library.Sum(g=>g.Shots)+" 张截图   ·   "+data.Library.Sum(g=>g.Videos)+" 份录像",Act("素材收件箱 "+catalog.Inbox.Count(x=>x.Game==""),Inbox),Act("归档来源",Sources),Act("读取范围",Configure));
        Label(p,"Steam F12   /   Game Bar   /   "+(prefs.Hotkey&&registered?"Alt + F10 前台截图":"可在读取范围启用 Alt + F10")+"。点击查看、收藏、关联场次或导出。");
        MediaBrowser(p,this,null,photoKind,photoPage,"",photoFrom);
        StackView(p);
    }
    string photoKind="media",photoTerm="";
    int photoPage;
    bool photoStar;
    DateTime? photoFrom,photoUntil;
    void MediaBrowser(Panel p,Window host,Item game,string kind,int number,string session,DateTime? date,bool initialStar=false,DateTime? end=null,bool album=false){
        bool global=game==null;
        bool star=global?photoStar:initialStar||kind=="star";
        string termLocal=global?photoTerm:"";
        DateTime? until=global?photoUntil:album?end:date.HasValue?date.Value.AddDays(1):(DateTime?)null;
        if(kind=="star")kind="media";
        var chooser=Pop(p,new WrapPanel());
        var tabs=Pop(p,new WrapPanel());
        var filters=Pop(p,new WrapPanel());
        var first=DateControl(filters,"开始日期",date);
        var last=DateControl(filters,"结束日期   ·   包含当天",until.HasValue?until.Value.AddDays(-1):(DateTime?)null);
        var tools=Pop(p,new WrapPanel());
        TextBox word=global?SearchBox(tools,termLocal,"按游戏或别名搜索"):null;
        var body=Pop(p,new StackPanel());
        Action render=null;
        render=()=>{
            try{
                tabs.Children.Clear();body.Children.Clear();chooser.Children.Clear();
                if(global){
                    Action<bool,int> change=(mode,sort)=>{
                        if(scanning||working){MessageBox.Show(host,"请在本次扫描结束后切换。");return;}
                        var next=prefs.Copy();next.ByApp=mode;next.AlbumOrder=sort;
                        try{if(!preview)next.Save();prefs=next;number=0;render();}catch(Exception e){Fail(e);}
                    };
                    Tab(chooser,"按时间",!prefs.ByApp,()=>change(false,prefs.AlbumOrder));
                    Tab(chooser,"按应用",prefs.ByApp,()=>change(true,prefs.AlbumOrder));
                    if(prefs.ByApp)Choices(chooser,new[]{"最近新增","截图最多","名称"},prefs.AlbumOrder,i=>change(true,i));
                }
                foreach(var k in (global?new[]{"media","screenshot","recording","pending"}:new[]{"","media","screenshot","recording","save","pending"})){
                    var key=k;
                    Tab(tabs,key=="media"?"素材":key=="screenshot"?"截图":key=="recording"?"录像":key=="save"?"存档":key=="pending"?"未关联场次":"全部",key==kind,()=>{kind=key;number=0;render();});
                }
                Tab(tabs,star?"✓ 仅收藏":"仅收藏",star,()=>{star=!star;number=0;render();});
                var ids=global&&termLocal!=""?data.Library.Where(x=>book.Match(x,termLocal)).Select(g=>g.Id):null;
                if(global&&prefs.ByApp){
                    var games=data.Library.ToDictionary(g=>g.Id);
                    var groups=Agent.Albums(kind,book,date,until,star,ids).Where(a=>games.ContainsKey(a.Game));
                    var albums=(prefs.AlbumOrder==2?groups.OrderBy(a=>games[a.Game].Display):prefs.AlbumOrder==1?groups.OrderByDescending(a=>a.Photos):groups.OrderByDescending(a=>a.Added)).ThenBy(a=>a.Game).ToList();
                    number=Math.Min(number,Math.Max(0,(albums.Count-1)/12));
                    photoKind=kind;photoStar=star;photoTerm=termLocal;photoPage=number;photoFrom=date;photoUntil=until;
                    Label(body,albums.Count+" 个相册    ·    当前筛选 "+albums.Sum(a=>a.Photos)+" 张截图，"+albums.Sum(a=>a.Videos)+" 份录像    ·    未确认游戏的文件请到素材收件箱。",13);
                    var wrap=Pop(body,new WrapPanel());
                    var filterNotes=new DeskBook();
                    if(star||kind=="pending"){
                        foreach(var item in book.Entries.Where(x=>x.Value.Star||x.Value.RoundId!=""))
                            filterNotes.Entries[item.Key]=new EntryNote{Star=item.Value.Star,RoundId=item.Value.RoundId};
                    }
                    foreach(var a in albums.Skip(number*12).Take(12)){
                        var target=games[a.Game];
                        var canvas=Pop(wrap,new Canvas{Width=220,Height=209});
                        Action open=()=>{
                            StackPanel parent;var dialog=Popup(target.Display+"   ·   应用相册",884,780,out parent);
                            MediaBrowser(parent,dialog,target,kind,0,"",date,star,until,true);
                            dialog.ShowDialog();
                        };
                        var button=Click(canvas,0,0,207,196,"打开相册 "+target.Display,Card,"#213542",open,12,Line);
                        var inner=new StackPanel{Margin=new Thickness(9)};button.Child=inner;
                        var cover=Pop(inner,new Image{Height=91,Stretch=Stretch.UniformToFill,ClipToBounds=true});
                        var file=CoverFor(target);
                        cover.Loaded+=delegate{
                            if(cover.Source!=null)return;
                            var pic=Picture(file);
                            if(pic!=null){cover.Source=pic;return;}
                            AlbumPreview(cover,target.Id,kind=="pending"?"pending":a.Photos>0?"screenshot":"recording",filterNotes,date,until,star);
                        };
                        var name=Pop(inner,Compact(target.Display,15,Ink,true));name.ToolTip=target.Display;
                        Pop(inner,Compact(a.Photos+(target.Shots==a.Photos?"":" / "+target.Shots)+" 张截图   ·   "+a.Videos+(target.Videos==a.Videos?"":" / "+target.Videos)+" 份录像",13,Mint));
                        Pop(inner,Compact((a.Recent.HasValue?a.Recent.Value.ToString("yyyy.MM.dd HH:mm"):"暂无截图")+"  ·  "+ShortId(target.Id),12,Dim));
                    }
                    if(albums.Count>12)Pager(body,number,number*12+12<albums.Count,n=>{number=n;render();if(scrolling!=null)scrolling.ScrollToTop();});
                    return;
                }
                List<SavedObject> items;
                do{
                    items=Agent.Archive(global?"":game.Id,kind,number*16,17,session,book,date,until??DateTime.MaxValue,star,ids);
                    if(items.Count>0||number==0)break;
                    number--;
                }while(true);
                if(global){photoKind=kind;photoStar=star;photoTerm=termLocal;photoPage=number;photoFrom=date;photoUntil=until;}
                if(items.Count==0)Label(body,"未找到匹配项目。请检查筛选条件或归档来源。");
                var checks=!global&&kind=="pending"?new Dictionary<string,CheckBox>():null;
                if(checks!=null&&items.Count>0){
                    Actions(body,Act("全选本页",()=>{foreach(var check in checks.Values)check.IsChecked=true;}),Act(session==""?"关联选中项":"关联到本场",()=>{
                        var selected=checks.Where(x=>x.Value.IsChecked==true).Select(x=>x.Key).ToList();if(selected.Count==0)return;
                        string target=session==""?PickRound(game):session;
                        if(target==""||!Ask("确认关联 "+selected.Count+" 项到 "+ShortId(target)+"？"))return;
                        StoreEdits(()=>{foreach(string id in selected){var n=book.Note(id);n.RoundId=target;book.Entries[id]=n;}});render();
                    }));
                }
                MediaStrip(body,items.Take(16).ToList(),game,host,checks);
                if(items.Count>16||number>0)Pager(body,number,items.Count>16,n=>{number=n;render();var view=global?scrolling:host.Content as ScrollViewer;if(view!=null)view.ScrollToTop();});
            }catch(Exception ex){Label(body,"归档读取失败   ·   "+ex.Message,14,"#ED9B68");}
        };
        Action apply=()=>{DateTime? a,b;if(!Range(first,last,out a,out b))return;date=a;until=b;if(word!=null)termLocal=word.Text.Trim();number=0;render();};
        Tab(tools,global?"应用筛选":"应用日期",false,apply);
        if(word!=null)word.KeyDown+=(o,e)=>{if(e.Key==System.Windows.Input.Key.Enter)apply();};
        render();
    }
    string PickRound(Item game){
        StackPanel p;var w=Popup("关联到哪次游玩？",633,555,out p);
        var box=new ListBox{Height=315,Background=B(Card),Foreground=B(Ink),BorderThickness=new Thickness(0),FontSize=15};
        p.Children.Add(box);int current=0;bool more=false;string result="";
        Action load=()=>{
            box.Items.Clear();var rows=Agent.HistoryPage(new[]{game},null,null,"",current*30,31);
            more=rows.Count>30;
            foreach(var row in rows.Take(30))box.Items.Add(new ListBoxItem{Content=row.Start.ToString("yyyy-MM-dd  HH:mm:ss")+"     "+Precise(row.Ms)+"    ·    "+ShortId(row.Id),Tag=row.Id,Padding=new Thickness(12,9,8,9)});
        };
        load();
        Actions(p,Act("选择场次",()=>{var item=box.SelectedItem as ListBoxItem;if(item!=null){result=(string)item.Tag;w.Close();}}),Act("上一页",()=>{if(current>0){current--;load();}}),Act("下一页",()=>{if(more){current++;load();}}));
        w.ShowDialog();return result;
    }
    void ShowObject(Item game,SavedObject entry){
        try{
            StackPanel p;var w=Popup(game.Title+"  ·  "+Kind(entry),876,775,out p);
            var note=book.Note(entry.Id);string link=Attached(entry);
            if(entry.Evidence!="")Label(p,(entry.Evidence=="steam_index"?"Steam 索引时间    ":"文件修改时间    ")+entry.When.ToString("yyyy-MM-dd HH:mm:ss zzz"),13);
            Label(p,"归档 "+entry.Archived.ToString("yyyy-MM-dd HH:mm:ss")+"    ·    "+SizeText(entry.Bytes)+"    ·    安装 "+ShortId(entry.Installation),14,Mint,true);
            if(entry.Kind=="save"){
                Label(p,"共 "+entry.Count+" 个文件。预览会校验原件，列出与同一来源上一版本的差异。");
                Actions(p,Act("查看恢复预览",()=>{RestoreWizard(game,entry);}));
            }else{
                if(entry.Kind=="recording"){
                    var previewPanel=new StackPanel();p.Children.Add(previewPanel);
                    w.Loaded+=async(a,b)=>{try{var file=await Task.Run(()=>Agent.Video(entry));if(w.IsLoaded)Player(previewPanel,w,file);}catch{Label(previewPanel,"录像缺失、校验失败或空间不足。");}};
                    Label(p,"调用系统播放器打开校验后的 "+entry.Ext.ToUpperInvariant()+" 副本。副本在运行缓存的 Playback 目录中，清理缓存后可重新生成。");
                    Actions(p,Act("播放录像",()=>{Job(async delegate{OpenFile(await Task.Run(()=>Agent.Video(entry)));});}));
                }else{
                    var state=Label(p,"正在校验原件…",13);
                    var image=new Image{Height=335,Stretch=Stretch.Uniform};
                    p.Children.Add(image);Zoom(p,image);
                    w.Loaded+=async(o,e)=>{
                        try{
                            var bmp=await Task.Run(()=>{Agent.CheckOriginal(entry);return Covers.Read(Agent.ObjectFile(entry),2400);});
                            image.Source=bmp;state.Text="原件校验通过，点击可放大。";
                            image.Cursor=System.Windows.Input.Cursors.Hand;
                            image.MouseLeftButtonUp+=(a,b)=>{
                                var viewer=new Window{Owner=w,Title=game.Title,Background=B(Bg),WindowStartupLocation=WindowStartupLocation.CenterOwner,Width=Math.Min(1210,SystemParameters.WorkArea.Width),Height=Math.Min(842,SystemParameters.WorkArea.Height),Content=new Image{Source=bmp,Stretch=Stretch.Uniform}};
                                EscapeLayer(viewer);viewer.ShowDialog();
                            };
                        }catch(Exception ex){state.Text="无法预览，原文件已保留。"+ex.Message;}
                    };
                }
                Actions(p,Act("另存原件",()=>{
                    var dialog=new SaveFileDialog{Title="保存到新文件",FileName="PlayLog-"+entry.When.ToString("yyyyMMdd-HHmmss")+"."+entry.Ext,OverwritePrompt=false};
                    if(dialog.ShowDialog(w)!=true)return;
                    w.Close();Job(async delegate{await Task.Run(()=>Agent.CopyAsset(entry,dialog.FileName));Tell("已校验并保存原件。");});
                }));
            }
            var linked=Label(p,link==""?"尚未关联场次。":(entry.Session==""?"个人关联    ":"采集时关联    ")+ShortId(link),13,Mint,true);
            if(link!="")Actions(p,Act("回到场次",()=>{
                var r=Agent.HistoryPage(new[]{game},null,null,"",0,1,link).FirstOrDefault();
                if(r==null){MessageBox.Show(w,"请等本场结束后查看回顾。");return;}Review(r);
            }));
            var text=Input(p,"本机备注",note.Text,1600,true);
            var star=Option(p,"收藏此"+Kind(entry),note.Star);
            if(entry.Session=="")Actions(p,Act("选择场次",()=>{
                var id=PickRound(game);if(id!=""){link=id;linked.Text="待保存    "+ShortId(id);}
            }),Act("解除关联",()=>{link="";linked.Text="保存后不关联场次";}));
            Actions(p,Act("保存备注",()=>{w.Close();StoreEdits(()=>book.Entries[entry.Id]=new EntryNote{Text=text.Text.Trim(),Star=star.IsChecked==true,RoundId=entry.Session==""?link:""});}),Act("返回",()=>w.Close()));
            w.ShowDialog();

        }catch(Exception e){Fail(e);}
    }
    async void RestoreWizard(Item game,SavedObject entry){
        if(working||scanning)return;
        working=true;Tell("正在校验版本与完整文件清单…");Draw();
        List<RestoreRow> files;
        try{files=await Agent.Preview(entry);}
        catch(Exception e){Fail(e);return;}
        finally{working=false;Draw();}
        StackPanel p;var w=Popup("恢复预览   ·   "+game.Title,839,742,out p);
        Label(p,entry.When.ToString("yyyy-MM-dd  HH:mm:ss")+"    ·    "+entry.Count+" 个文件    ·    "+SizeText(entry.Bytes)+"    ·    校验通过",16,Mint,true);
        Label(p,"版本 "+ShortId(entry.Id)+"    ·    安装 "+ShortId(entry.Installation)+"    ·    场次 "+ShortId(Attached(entry)),13);
        Label(p,"与同一来源上一版本比较    "+string.Join("    ",files.GroupBy(x=>x.Change).Select(x=>x.Key+" "+x.Count())),14,Ink,true);
        Label(p,"只恢复选中版本的文件。「本版无」表示仅上个版本存在，不会复制或删除该文件。");
        var listBox=new ListBox{Background=B(Card),Foreground=B(Ink),BorderThickness=new Thickness(0),Height=235,FontSize=14,ItemsSource=files.Select(x=>x.Change+"    "+SizeText(x.Bytes)+"    "+x.Name).ToList()};
        p.Children.Add(listBox);
        Label(p,"请先退出游戏并暂停记录。仅复制到全新文件夹。核对结果后自行决定如何使用，原目录和已有版本保持不变。");
        var target=Label(p,"尚未选择恢复位置",15,Mint,true);string dest=null;
        Actions(p,Act("选择位置",()=>{
            var parent=PickDirectory("选择恢复位置","请选择游戏目录与档案目录以外的位置。");
            if(parent==null)return;
            dest=IO.Combine(parent,"PlayLog-Restore-"+DateTime.Now.ToString("yyyyMMdd-HHmmss"));target.Text=dest;
        }),Act("确认复制",()=>{
            if(dest==null||Agent.Recording){MessageBox.Show(w,"请先暂停记录并选择位置。");return;}
            if(!Ask("确认将 "+entry.Count+" 个已校验文件复制到新目录？\n"+dest))return;
            w.Close();Job(async delegate{
                await Agent.Cli("restore-copy","--version",entry.Id,"--destination",dest);
                MessageBox.Show(this,"已恢复 "+entry.Count+" 个文件，原始版本和当前存档均已保留。\n"+dest);OpenFile(dest);
            });
        }),Act("取消",()=>w.Close()));w.ShowDialog();
    }
}
