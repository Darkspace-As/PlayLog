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
    void Platforms(int number=0,bool all=false){
        StackPanel p;var w=Popup("平台与安装入口",822,747,out p);
        Label(p,"当前用户  ·  本机安装与识别",15,Mint,true);
        foreach(string key in new[]{"Steam","Epic","GOG","Amazon","Xbox"}){
            int count=catalog.Games.Count(g=>g.Provider==key);
            LineItem(p,key,(count==0?"未检测到安装项":count+" 项安装候选")+"    ·    "+(key=="Steam"?"可选本机历史、成就和截图":"仅安装与可确认的进程，无账号历史"),count>0);
        }
        var entries=catalog.Packages.Where(x=>all||x.Evidence||data.Library.Any(g=>g.Apps.Contains(x.Id))).ToList();
        Label(p,"Microsoft Store    ·    "+(prefs.StoreApps?entries.Count+" 项":"未启用"),17,Ink,true);
        Label(p,"有 MicrosoftGame.config 的条目优先。其他应用须手动确认，框架及资源包略过。登记包身份不会计时，计时仍需可访问且已确认的游戏 EXE。",13);
        Actions(p,Act("读取范围",()=>{w.Close();Configure();}),Act(all?"游戏线索":"全部应用入口",()=>{w.Close();Platforms(0,!all);}),
            Act("上页",()=>{if(number>0){w.Close();Platforms(number-1,all);}}),Act("下页",()=>{if(entries.Count>(number+1)*10){w.Close();Platforms(number+1,all);}}));
        foreach(var entry in entries.Skip(number*10).Take(10)){
            var row=entry;var tile=new DockPanel();p.Children.Add(tile);
            tile.Children.Add(new Image{Source=NativeIcon(row.Id),Width=48,Height=48,Margin=new Thickness(0,0,15,10)});
            var box=new StackPanel();tile.Children.Add(box);
            Label(box,row.Name+"   ·   "+row.Version+"    "+(row.Evidence?"游戏配置":"需确认是否为游戏"),15,Ink,true);
            Label(box,row.Id+(row.LocalSaves==""?"":"    ·    有本机 WGS 目录"),12);
            var linked=data.Library.FirstOrDefault(x=>x.Apps.Contains(row.Id));
            if(linked!=null)Actions(box,Act("查看档案",()=>{w.Close();GameInfo(linked);}));
            else Actions(box,Act("确认为游戏",()=>{
                if(!Ask("将这个应用入口登记为游戏？不会启动应用，也不会自动开启计时。\n"+row.Name+"\n"+row.Id))return;
                w.Close();Job(async delegate{await Agent.Cli("desktop-package","--product",row.Id,"--title",row.Name);Tell("已登记包身份。可从游戏档案添加可访问的本体。");});
            }));
        }
        w.ShowDialog();
    }
}
