using System;
using System.IO;
using System.Collections;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Media.Imaging;
using System.Windows.Interop;
using System.Windows.Controls;
using System.Windows.Media;

public sealed class StoreEntry {
    public string Name="",Family="",Version="",Id="",Package="",LocalSaves="";
    public bool Evidence;
}
public static class Packages {
    static object Field(object o,string name){return o.GetType().GetProperty(name).GetValue(o,null);}
    static string Text(object o,string name){try{return Field(o,name).ToString();}catch{return "";}}
    public static List<StoreEntry> Read(Catalog cat){
        var results=new List<StoreEntry>();
        try{
            var type=Type.GetType("Windows.Management.Deployment.PackageManager, Windows.Management.Deployment, ContentType=WindowsRuntime",true);
            var manager=Activator.CreateInstance(type);
            var packages=(IEnumerable)type.GetMethod("FindPackagesForUser",new[]{typeof(string)}).Invoke(manager,new object[]{""});
            int bad=0;
            foreach(var package in packages){
                try{
                    if(new[]{"IsFramework","IsResourcePackage","IsBundle","IsOptional","IsStub"}.Any(s=>Text(package,s)=="True"))continue;
                    var identity=Field(package,"Id");
                    string family=Text(identity,"FamilyName"),name=Text(identity,"Name");
                    if(!Regex.IsMatch(family,@"^[\w.-]+_[a-z0-9]{13}$",RegexOptions.IgnoreCase))continue;
                    string local=Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"),"Packages",family,"SystemAppData","wgs");
                    string config=Text(package,"InstalledPath");
                    bool game=config!=""&&File.Exists(Path.Combine(config,"MicrosoftGame.config"));
                    var method=package.GetType().GetMethod("GetAppListEntries");
                    if(method==null)throw new NotSupportedException();
                    foreach(object e in (IEnumerable)method.Invoke(package,null)){
                        string id=Text(e,"AppUserModelId");
                        if(!id.StartsWith(family+"!",StringComparison.OrdinalIgnoreCase))continue;
                        string label=Text(Field(e,"DisplayInfo"),"DisplayName");
                        if(label=="")continue;
                        string full=Text(identity,"FullName");
                        results.Add(new StoreEntry{Name=label,Family=family,Id=id,Version=full.Split('_').Skip(1).FirstOrDefault()??"",Package=name,Evidence=game,LocalSaves=Libraries.Folder(local)});
                    }
                }catch{bad++;}
            }
            if(bad>0)cat.Warn("有 "+bad+" 个包的应用入口不可用。");
        }catch{cat.Warn("Windows 当前用户包枚举不可用，未更改系统权限。");}
        return results.GroupBy(x=>x.Id,StringComparer.OrdinalIgnoreCase).Select(x=>x.First()).OrderByDescending(x=>x.Evidence).ThenBy(x=>x.Name).ToList();
    }
    [ComImport,Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ImageFactory { void GetImage(System.Drawing.Size size,uint flags,out IntPtr handle); }
    [DllImport("shell32.dll",CharSet=CharSet.Unicode,PreserveSig=false)]
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    static extern void SHCreateItemFromParsingName(string path,IntPtr context,ref Guid iid,[MarshalAs(UnmanagedType.Interface)]out ImageFactory item);
    [DllImport("gdi32.dll")]
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    static extern bool DeleteObject(IntPtr p);
    public static BitmapSource Icon(string key){
        if(string.IsNullOrEmpty(key))return null;
        ImageFactory item=null;IntPtr h=IntPtr.Zero;
        try{
            string path;
            if(Regex.IsMatch(key,@"^[\w.-]+_[a-zA-Z0-9]{13}![\w.-]+$"))path=@"shell:AppsFolder\"+key;
            else{
                path=Libraries.Clean(key);
                if(!File.Exists(path)||!path.EndsWith(".exe",StringComparison.OrdinalIgnoreCase))return null;
            }
            var iid=typeof(ImageFactory).GUID;
            SHCreateItemFromParsingName(path,IntPtr.Zero,ref iid,out item);
            item.GetImage(new System.Drawing.Size(80,80),4,out h);
            var bitmap=Imaging.CreateBitmapSourceFromHBitmap(h,IntPtr.Zero,Int32Rect.Empty,BitmapSizeOptions.FromEmptyOptions());bitmap.Freeze();return bitmap;
        }catch{return null;}
        finally{if(h!=IntPtr.Zero)DeleteObject(h);if(item!=null)Marshal.ReleaseComObject(item);}
    }
}
public partial class Dashboard {
    BitmapSource NativeIcon(string key){
        if(string.IsNullOrEmpty(key))return null;
        BitmapSource icon;
        if(!images.TryGetValue(key,out icon)){
            icon=Packages.Icon(key);
            if(images.Count>120)images.Clear();images[key]=icon;
        }
        return icon;
    }
    void AddWgs(Panel p,Window owner,Item game){
        foreach(var app in catalog.Packages.Where(a=>game.Apps.Contains(a.Id)&&a.LocalSaves!="")){
            try{
                int index=0;
                foreach(string folder in System.IO.Directory.EnumerateDirectories(app.LocalSaves)){
                    if(Libraries.Folder(folder)==""||!System.IO.File.Exists(System.IO.Path.Combine(folder,"containers.index")))continue;
                    string selected=folder;
                    Label(p,"本机 WGS 容器 "+(++index)+"    ·    只支持可读的标准文件组。请先退出游戏，内容未解析。",13);
                    Actions(p,Act("备份此容器",()=>{
                        if(!Ask("添加此容器作为专属来源？无进程规则时只能检查文件稳定性。恢复仅生成新目录副本。\n"+selected))return;
                        owner.Close();Job(async delegate{await Agent.Track("save",selected,game.Id);Tell("已添加容器，运行记录器后检查文件组。");});
                    }));
                }
            }catch{Label(p,"本机容器目录不可访问。");}
        }
    }
    int storePage;
    bool storeAll;
    string storeTab="Steam";
    void PlatformPage(){
        var root=new StackPanel();
        PageHeader(root,"本机安装与身份    /    未授权云端账号",Act("重新扫描",()=>ScanNow()),Act("读取范围",Configure));
        var tabs=Pop(root,new WrapPanel());
        foreach(var item in new[]{"Steam","Epic","GOG","Amazon","Xbox","Microsoft Store"}){
            int count=item=="Microsoft Store"?catalog.Packages.Count(x=>x.Evidence):catalog.Games.Count(g=>Matches(g,item));
            Tab(tabs,item+"  "+count,storeTab==item,()=>{storeTab=item;storePage=0;positions[9]=0;Draw();});
        }
        if(storeTab!="Microsoft Store"){
            var games=catalog.Games.Where(g=>Matches(g,storeTab)).ToList();
            var linked=data.Library.Where(g=>g.Source==storeTab||g.Products.Any(x=>x.StartsWith(storeTab+" · "))).ToList();
            var p=Section(root,storeTab+"    ·    "+games.Count+" 个安装项    /    "+linked.Count+" 个作品",
                storeTab=="Steam"?"本机历史和成就取决于读取范围与缓存。不同用户的存档目录分别核对。":"支持本机安装清单和已绑定的程序。账号历史及云端成就未接入。");
            LineItem(p,"程序与存档",linked.Count(g=>g.Installed&&g.Enabled)+" 款已关联可读程序     "+linked.Count(g=>g.Protected>0)+" 款启用保护");
            if(storeTab=="Steam")LineItem(p,"本机身份",linked.SelectMany(g=>g.Accounts).Select(x=>x.Split('·').Take(2).Last()).Distinct().Count()+" 份本机历史档案   ·   "+linked.Count(g=>Facts(g).Accounts.Count>0)+" 款有成就缓存");
            if(storeTab=="Xbox")Label(p,"应用包与标准 WGS 容器请在 Microsoft Store 分区确认。检测到包不代表已启用计时。");
            if(storePage*10>=games.Count)storePage=0;
            foreach(var d in games.Skip(storePage*10).Take(10)){
                var game=data.Library.FirstOrDefault(g=>g.Id==d.GameId);
                var wrap=Section(root,d.Title+"    /    "+d.BuildText,d.Name+"    ·    "+(game==null?Why(d):Timing(game)+"     "+SaveSummary(game)));
                Actions(wrap,Act(game==null?"核对程序":"查看档案",()=>{if(game==null)BindChoice(d);else GameInfo(game);}));
            }
            if(games.Count==0)Actions(p,Act("添加目录",AddFolder),Act("打开游戏库",()=>Go(1)));
            Pager(root,storePage,(storePage+1)*10<games.Count,n=>{storePage=n;positions[9]=0;Draw();},(games.Count+9)/10);
            StackView(root);return;
        }
        StorePackages(root,storePage,storeAll);StackView(root);
    }
    void StorePackages(StackPanel p,int number,bool all){
        var entries=catalog.Packages.Where(x=>all||x.Evidence||data.Library.Any(g=>g.Apps.Contains(x.Id))).ToList();
        if(number*10>=entries.Count)storePage=number=0;
        Label(p,"Microsoft Store    ·    "+(prefs.StoreApps?entries.Count+" 项":"未启用"),17,Ink,true);
        Label(p,"优先显示带游戏配置的入口。包身份、可用 EXE、本地 WGS 和云端历史相互独立。单独登记包不会计时。",13);
        var filters=Pop(p,new WrapPanel());
        for(int i=0;i<2;i++){
            bool everything=i==1;
            Tab(filters,everything?"全部应用入口":"仅游戏线索",everything==all,()=>{storeAll=everything;storePage=0;positions[9]=0;Draw();});
        }
        foreach(var entry in entries.Skip(number*10).Take(10)){
            var row=entry;var tile=new DockPanel();p.Children.Add(tile);
            tile.Children.Add(new Image{Source=NativeIcon(row.Id),Width=48,Height=48,Margin=new Thickness(0,0,15,10)});
            var box=new StackPanel();tile.Children.Add(box);
            Label(box,row.Name+"   ·   "+row.Version+"    "+(row.Evidence?"游戏配置":"需确认是否为游戏"),15,Ink,true);
            Label(box,row.Id+(row.LocalSaves==""?"":"    ·    有本机 WGS 目录"),12);
            var linked=data.Library.FirstOrDefault(x=>x.Apps.Contains(row.Id));
            if(linked!=null)Actions(box,Act("查看档案",()=>{GameInfo(linked);}));
            else Actions(box,Act("确认为游戏",()=>{
                if(!Ask("将这个应用入口登记为游戏？不会启动应用，也不会自动开启计时。\n"+row.Name+"\n"+row.Id))return;
                Job(async delegate{await Agent.Cli("desktop-package","--product",row.Id,"--title",row.Name);Tell("已登记包身份。可从游戏档案添加可访问的本体。");});
            }));
        }
        Pager(p,number,(number+1)*10<entries.Count,n=>{storePage=n;positions[9]=0;Draw();},(entries.Count+9)/10);
    }
}
