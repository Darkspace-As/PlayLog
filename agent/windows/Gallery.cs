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
        Index(db=>Query(db,"SELECT jpeg FROM capture_thumbnails t JOIN media m ON m.game_id=t.game_id AND t.sha256=m.sha256 WHERE m.id='"+Guid.Parse(entry.Id)+"' AND length(jpeg)<=524288",s=>{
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
        return (g.Protected>0?"已启用 "+g.Protected+" 个存档来源":"未启用存档来源")+"    ·    "+(g.LastSave.HasValue?"最近成功备份 "+g.LastSave.Value.ToString("yyyy-MM-dd HH:mm"):"暂无备份，需游戏退出且文件稳定");
    }
    static string Kind(SavedObject entry){return entry.Kind=="save"?"存档版本":entry.Kind=="recording"?"录像":entry.Kind=="artwork"?"图片":"截图";}
    string Attached(SavedObject entry){return entry.Session!=""?entry.Session:book.Note(entry.Id).RoundId;}
    readonly System.Threading.SemaphoreSlim thumbnails=new System.Threading.SemaphoreSlim(2);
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
            var item=new StackPanel{Width=168,Margin=new Thickness(0,0,12,14)};
            var frame=new Canvas{Width=168,Height=107};item.Children.Add(frame);grid.Children.Add(item);
            var button=Click(frame,0,0,168,103,Kind(entry)+" "+entry.When.ToString("g"),Card,"#213542",()=>{owner.Close();ShowObject(game,entry);},10,Line);
            var contents=new Grid{ClipToBounds=true};button.Child=contents;
            var caption=new TextBlock{Text=entry.Kind=="save"?entry.Count+" 个文件":entry.Kind=="recording"?"▶   "+entry.Ext.ToUpperInvariant():"",FontSize=16,Foreground=B(Mint),VerticalAlignment=VerticalAlignment.Center,HorizontalAlignment=HorizontalAlignment.Center};
            contents.Children.Add(caption);
            if(entry.Kind!="save"&&(entry.Kind!="recording"||entry.Bytes<128*1024*1024)){
                var image=new Image{Stretch=Stretch.UniformToFill,Margin=new Thickness(2)};
                contents.Children.Add(image);
                image.Loaded+=(o,e)=>LoadThumbnail(image,entry,caption);
            }
            var tag=new Border{Background=B("#DB111725"),CornerRadius=new CornerRadius(6),Padding=new Thickness(7,3,7,3),HorizontalAlignment=HorizontalAlignment.Left,VerticalAlignment=VerticalAlignment.Top,Margin=new Thickness(6),Child=new TextBlock{Text=(note.Star?"★  ":"")+Kind(entry),Foreground=B(Ink),FontSize=12}};
            contents.Children.Add(tag);
            var when=new TextBlock{Text=(entry.Evidence=="steam_index"?"平台 ":entry.Evidence=="file_modified"?"修改 ":"归档 ")+entry.When.ToString("yy-MM-dd HH:mm"),Foreground=B(Ink),FontSize=13,Margin=new Thickness(1,4,0,4)};
            item.Children.Add(when);
            string desc=note.Text==""?SizeText(entry.Bytes)+"   ·   "+(Attached(entry)==""?"未关联":"已关联"):note.Text;
            item.Children.Add(new TextBlock{Text=desc,ToolTip=desc,TextTrimming=TextTrimming.CharacterEllipsis,Foreground=B(Dim),FontSize=12});
            if(checks!=null)checks[entry.Id]=Option(item,"选中",false);
        }
    }
    void Gallery(Item game,string kind="",int number=0,string session="",DateTime? date=null){
        try{
            var items=Agent.Archive(game.Id,kind,number*16,17,session,book,date);
            StackPanel p;var w=Popup(game.Title+"  ·  "+(session!=""&&kind!="pending"?"本次游玩":"截图与存档"),831,765,out p);
            Label(p,Protection(game),14,Mint);
            Label(p,"优先按 Steam 索引或文件修改日期筛选，缺失时用归档日期。点击图片放大，点击存档查看文件差异。",13);
            var dateBox=new DatePicker{SelectedDate=date,Width=176,HorizontalAlignment=HorizontalAlignment.Left,Margin=new Thickness(0,0,0,8),FontSize=15};
            p.Children.Add(dateBox);
            Action<string> change=k=>{w.Close();Gallery(game,k,0,k=="pending"?session:"",dateBox.SelectedDate);};
            Actions(p,Act("全部",()=>change("")),Act("媒体",()=>change("media")),Act("存档",()=>change("save")),Act("收藏",()=>change("star")),Act("待整理",()=>change("pending")),Act("应用日期",()=>{w.Close();Gallery(game,kind,0,session,dateBox.SelectedDate);}));
            if(number>0||items.Count>16){
                Label(p,"第 "+(number+1)+" 页",13);
                Actions(p,Act("上一页",()=>{w.Close();Gallery(game,kind,Math.Max(0,number-1),session,date);}),Act("下一页",()=>{if(items.Count>16){w.Close();Gallery(game,kind,number+1,session,date);}}));
            }
            if(items.Count==0)Label(p,"没有找到匹配的项目。可在游戏详情里检查来源，等待文件写入完成后重试。",14,Ink);
            var checks=kind=="pending"?new Dictionary<string,CheckBox>():null;
            if(checks!=null&&items.Count>0){
                Label(p,"这些素材没有可靠的场次证据。确认后只在本机添加关联，保留原文件和原始时间。",13);
                Actions(p,Act("全选本页",()=>{foreach(var c in checks.Values)c.IsChecked=true;}),Act(session==""?"关联选中项":"关联到本场",()=>{
                    var ids=checks.Where(x=>x.Value.IsChecked==true).Select(x=>x.Key).ToList();if(ids.Count==0)return;
                    string target=session==""?PickRound(game):session;
                    if(target==""||!Ask("确认将 "+ids.Count+" 份素材关联到场次 "+ShortId(target)+"？"))return;
                    w.Close();StoreEdits(()=>{foreach(var id in ids){var n=book.Note(id);n.RoundId=target;book.Entries[id]=n;}});
                    Gallery(game,kind,0,session,date);
                }));
            }
            MediaStrip(p,items.Take(16).ToList(),game,w,checks);
            w.ShowDialog();
        }catch(Exception e){Fail(e);}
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
                Actions(p,Act("查看恢复预览",()=>{w.Close();RestoreWizard(game,entry);}));
            }else{
                if(entry.Kind=="recording"){
                    var previewPanel=new StackPanel();p.Children.Add(previewPanel);
                    w.Loaded+=async(a,b)=>{try{var file=await Task.Run(()=>Agent.Video(entry));if(w.IsLoaded)Player(previewPanel,w,file);}catch{Label(previewPanel,"录像缺失、校验失败或空间不足。");}};
                    Label(p,"调用系统播放器打开校验后的 "+entry.Ext.ToUpperInvariant()+" 副本。副本在运行缓存的 Playback 目录中，清理缓存后可重新生成。");
                    Actions(p,Act("播放录像",()=>{w.Close();Job(async delegate{OpenFile(await Task.Run(()=>Agent.Video(entry)));});}));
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
                                viewer.ShowDialog();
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
                if(r==null){MessageBox.Show(w,"请等本场结束后查看回顾。");return;}w.Close();Review(r);
            }));
            var text=Input(p,"本机备注",note.Text,1600,true);
            var star=Option(p,"收藏此"+Kind(entry),note.Star);
            if(entry.Session=="")Actions(p,Act("选择场次",()=>{
                var id=PickRound(game);if(id!=""){link=id;linked.Text="待保存    "+ShortId(id);}
            }),Act("解除关联",()=>{link="";linked.Text="保存后不关联场次";}));
            Actions(p,Act("保存备注",()=>{w.Close();StoreEdits(()=>book.Entries[entry.Id]=new EntryNote{Text=text.Text.Trim(),Star=star.IsChecked==true,RoundId=entry.Session==""?link:""});}),Act("返回全部",()=>{w.Close();Gallery(game);}));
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
