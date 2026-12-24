using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Reflection;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

class Smoke {
    [STAThread] static int Main(string[] args){
        try{
            Console.OutputEncoding=new UTF8Encoding(false);
            if(!File.Exists(Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"),"synthetic-test")))return 2;
            Agent.Verify();
            switch(args[0]){
                case "init": Agent.Cli("status").GetAwaiter().GetResult();break;
                case "scan":
                    var prefs=Preferences.Load();
                    prefs.Roots=args.Skip(2).ToList();
                    prefs.Approved=prefs.History=prefs.Media=args[1]=="yes";
                    prefs.Auto=false;
                    var catalog=Organizer.Run(prefs,false).GetAwaiter().GetResult();
                    if(prefs.Media){
                        var dir=Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"),"Captures");
                        var sample=Agent.Read();
                        var entries=InboxIndex.Scan(dir,"",catalog,Agent.WatchList(),sample);
                        if(entries.Count!=2||entries.Any(e=>e.FilePath.Contains("Unrelated")&&e.Game!=""))throw new Exception("mixed media");
                        var file=entries.Single(e=>e.FilePath.Contains("黑神话"));
                        if(file.Game=="")Agent.Track("recording",dir,sample.Library.Single(x=>x.SteamId=="2358720").Id,"",Path.GetFileName(file.FilePath)).GetAwaiter().GetResult();
                    }
                    prefs.Save();
                    Console.WriteLine(Preferences.Serializer().Serialize(new {games=catalog.Games,issues=catalog.Issues,watches=Agent.WatchList()}));
                    return 0;
                case "start": Agent.SetRecording(true).GetAwaiter().GetResult();break;
                case "stop": Agent.SetRecording(false).GetAwaiter().GetResult();break;
                case "archive":
                    var g=Agent.Read().Library.Single(a=>a.Source=="Steam");
                    var objects=Agent.Archive(g.Id);
                    var shot=objects.First(a=>a.Kind=="screenshot");
                    Agent.CopyAsset(shot,args[1]+"."+shot.Ext);
                    var save=objects.First(a=>a.Kind=="save");
                    Agent.Cli("restore-preview","--version",save.Id).GetAwaiter().GetResult();
                    Agent.Cli("restore-copy","--version",save.Id,"--destination",args[2]).GetAwaiter().GetResult();
                    break;
                case "export":Agent.Export(args[1],args[2]).GetAwaiter().GetResult();break;
                case "profile":
                    var library=Agent.Read().Library;
                    var item=library.Single(a=>a.Source=="Steam");
                    var personal=DeskBook.Load();
                    var card=new WorkCard{Aliases="花果山",Original=item.Title,Cover=Covers.Save(args[1]),Star=true};
                    personal.Cards[item.Id]=card;personal.Save();
                    if(Dashboard.SortGames(library,DeskBook.Load(),2,"花果",true).Single().Id!=item.Id)throw new Exception("search");
                    if(Covers.Read(Covers.Locate(card,item.SteamId,new string[0]),128).PixelWidth==0)throw new Exception("cover");
                    var latest=Agent.HistoryPage(library,null,null,"",0,1).Single();
                    if(latest.Id==""||latest.Ms<1||latest.Front>latest.Known||latest.Known>latest.Ms||!latest.CachedBuild.StartsWith("123456@"))throw new Exception("session metadata "+latest.CachedBuild);
                    var picture=Agent.Related(item.Id,latest.Id,personal).Single();
                    if(picture.Kind!="screenshot"||picture.Installation!=latest.Install||Agent.Thumbnail(picture).PixelWidth==0)throw new Exception("session screenshot");
                    if(Agent.Archive(item.Id,"pending",0,10,"",personal).Count!=3)throw new Exception("unproven media");
                    var version=Agent.Archive(item.Id,"save").First();
                    var changes=Agent.Preview(version).GetAwaiter().GetResult();
                    if(!changes.Any(a=>a.Change=="修改")||!changes.Any(a=>a.Change=="新增"))throw new Exception("save changes");
                    personal.Entries[version.Id]=new EntryNote{Star=true,Text="更新前",RoundId=latest.Id};
                    personal.Entries[latest.Id]=new EntryNote{Text="测试回顾",Excluded=true};
                    personal.Save();
                    if(Agent.Related(item.Id,latest.Id,DeskBook.Load()).Count!=2)throw new Exception("manual link");
                    var id=Agent.SetupFolder(args[2],"thumbnails").GetAwaiter().GetResult();
                    Agent.Cli("sync-now","--target",id).GetAwaiter().GetResult();
                    if(Agent.Transfers().Single().State!="published")throw new Exception("publish");
                    Agent.Cli("rename","--game-id",item.Id,"--title","个人标题").GetAwaiter().GetResult();
                    Agent.Cli("sync-now","--target",id).GetAwaiter().GetResult();
                    if(Agent.Transfers().Single().Pending!=0)throw new Exception("publish delta");
                    try{
                        Agent.Backup(System.IO.Path.Combine(args[2],"forbidden")).GetAwaiter().GetResult();
                        throw new Exception("database in exchange");
                    }catch(System.IO.IOException e){if(!e.Message.Contains("交换目录"))throw;}
                    Agent.Backup(args[3]).GetAwaiter().GetResult();
                    break;
                case "link":
                    var before=Agent.Read().Library.Single(x=>x.Id==args[1]);
                    Agent.Link(before,args[2],args[3],args[1]).GetAwaiter().GetResult();
                    if(Agent.Corrections(before.Id).Count==0)throw new Exception("audit");
                    break;
                case "old":
                    var page=Agent.HistoryPage(Agent.Read().Library,null,null,"",250,30);
                    if(page.Count==0)throw new Exception("pagination");
                    Console.WriteLine(page.Count);return 0;
                case "draw":
                    var snapshot=Agent.Read();
                    var settings=Preferences.Load();
                    var fixture=Organizer.Run(settings,false).GetAwaiter().GetResult();
                    var app=new Application();var d=new Dashboard(true);
                    typeof(Dashboard).GetField("book",BindingFlags.Instance|BindingFlags.NonPublic).SetValue(d,DeskBook.Load());
                    typeof(Dashboard).GetField("catalog",BindingFlags.Instance|BindingFlags.NonPublic).SetValue(d,fixture);
                    typeof(Dashboard).GetField("prefs",BindingFlags.Instance|BindingFlags.NonPublic).SetValue(d,settings);
                    for(int i=0;i<10;i++){
                        var node=d.RenderPreview(snapshot,i);
                        var bmp=new RenderTargetBitmap(1240,796,96,96,PixelFormats.Pbgra32);bmp.Render(node);
                        if(args.Length>1){
                            var png=new PngBitmapEncoder();png.Frames.Add(BitmapFrame.Create(bmp));using(var f=File.Create(Path.Combine(args[1],"screen"+i+".png")))png.Save(f);
                        }
                    }
                    var flags=BindingFlags.NonPublic|BindingFlags.Instance;
                    foreach(var n in new[]{0,1,2,150}){
                        var cases=new Catalog();
                        for(int i=0;i<n;i++)cases.Games.Add(new Detection{Title="测试游戏 · 长中文名称与重复候选 "+i,Provider="Steam",Product=(123+i).ToString(),Reliable=i%2==0});
                        typeof(Dashboard).GetField("catalog",flags).SetValue(d,cases);
                        typeof(Dashboard).GetField("filter",flags).SetValue(d,"待确认");
                        var scanNode=d.RenderPreview(snapshot,5);
                        var list=(System.Windows.Controls.ListBox)typeof(Dashboard).GetField("results",flags).GetValue(d);
                        if(list.Items.Count!=n)throw new Exception("missing unconfirmed game");
                        if(n>0){
                            var first=(FrameworkElement)list.ItemContainerGenerator.ContainerFromIndex(0);
                            if(first==null||first.TranslatePoint(new Point(),list).Y>5)throw new Exception("discovery rows not top aligned");
                        }
                        foreach(double dpi in new double[]{96,120,144,192})
                            new RenderTargetBitmap((int)(1240*dpi/96),(int)(796*dpi/96),dpi,dpi,PixelFormats.Pbgra32).Render(scanNode);
                    }
                    foreach(var size in new[]{new Size(930,640),new Size(1366,768),new Size(1920,1080),new Size(2560,1440),new Size(3440,1440)}){
                        foreach(int viewId in new[]{0,1,4,5,9}){
                            var root=d.RenderAt(snapshot,viewId,size.Width,size.Height);
                            if(root.ActualWidth!=size.Width||root.ActualHeight!=size.Height||!root.LayoutTransform.Value.IsIdentity)
                                throw new Exception("root scaled or clipped");
                        }
                    }
                    var source=Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"),"paper.png");
                    using(var file=File.Create(source))d.GetType().Assembly.GetManifestResourceStream("brand").CopyTo(file);
                    settings.Mode=1;settings.Palette=2;settings.Backdrop=3;settings.Wallpaper=Covers.Save(source);settings.Save();
                    File.Move(source,source+".moved");
                    var appearance=Preferences.Load();
                    if(appearance.Mode!=1||appearance.Palette!=2||appearance.Backdrop!=3||!File.Exists(Path.Combine(DeskBook.Artwork,appearance.Wallpaper+".png")))throw new Exception("appearance persistence");
                    typeof(Dashboard).GetField("prefs",flags).SetValue(d,appearance);
                    d.RenderPreview(snapshot,0);
                    for(int k=0;k<5;k++){
                        typeof(Dashboard).GetField("section",flags).SetValue(d,k);
                        d.RenderPreview(snapshot,4);
                    }
                    // Large libraries must not instantiate an archive row for every game.
                    snapshot=new Snapshot();
                    for(int n=0;n<1201;n++)snapshot.Library.Add(new Item{Id=Guid.NewGuid().ToString(),Title="离线测试作品 "+n,Source="Local"});
                    d.RenderPreview(snapshot,1);
                    var shelf=(System.Windows.Controls.ListBox)typeof(Dashboard).GetField("shelf",flags).GetValue(d);
                    if(shelf.Items.Count!=1201||shelf.ItemContainerGenerator.ContainerFromIndex(0)==null||shelf.ItemContainerGenerator.ContainerFromIndex(1200)!=null)
                        throw new Exception("library must virtualize");
                    var field=typeof(Dashboard).GetField("archivePage",BindingFlags.Instance|BindingFlags.NonPublic);
                    foreach(int n in new[]{0,39,40,100}){
                        field.SetValue(d,n);d.RenderPreview(snapshot,6);
                        var view=(System.Windows.Controls.ScrollViewer)typeof(Dashboard).GetField("list",BindingFlags.Instance|BindingFlags.NonPublic).GetValue(d);
                        var rows=(System.Windows.Controls.Canvas)view.Content;
                        var titles=rows.Children.OfType<System.Windows.Controls.TextBlock>().Where(a=>a.Text.StartsWith("离线测试作品 ")).ToList();
                        if(titles.Count!=(n>=40?1:30)||titles[0].Text!="离线测试作品 "+(Math.Min(n,40)*30))throw new Exception("archive page bounds");
                    }
                    break;
                case "read":break;
                default:Console.WriteLine(Agent.Cli(args).GetAwaiter().GetResult());return 0;
            }
            Console.WriteLine(Preferences.Serializer().Serialize(Agent.Read()));
            return 0;
        }catch(Exception e){Console.Error.WriteLine(e.ToString());return 1;}
    }
}
