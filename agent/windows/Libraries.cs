using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Diagnostics;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using System.Text.RegularExpressions;
using System.Xml;
using System.Xml.Linq;
using Microsoft.Win32;
using Json = System.Web.Script.Serialization.JavaScriptSerializer;
using Map = System.Collections.Generic.Dictionary<string,object>;

public class Detection {
    public string Provider="",Product="",Title="",Build="",Root="",Account="",Reason="",GameId="",Version="",Publisher="",Note="";
    public List<string> Choices=new List<string>();
    public bool Reliable, Bound;
    public string Target {get{return Choices.FirstOrDefault()??"";}}
    public string Name {get{return Provider=="SteamShortcut"?"Steam 快捷方式":Provider=="Local"?"本地":Provider;}}
    public string BuildText {get{return Build!=""?(Provider=="Steam"?"Build ":"版本 ")+Build:Version!=""?"文件版本 "+Version:"版本未知";}}
    public void Metadata(){
        Version=Publisher="";
        if(Target=="")return;
        try{
            var info=FileVersionInfo.GetVersionInfo(Target);
            Version=(info.ProductVersion??info.FileVersion??"").Trim();
            Publisher=(info.CompanyName??"").Trim();
        }catch(IOException){}catch(System.ComponentModel.Win32Exception){}catch(UnauthorizedAccessException){}
    }
}
public class Preferences{
    public int ScopeVersion;
    public int Mode,Palette,Backdrop,FocusX=50,FocusY=50,Shade=25;
    public bool Dense,Mica,ReduceMotion;
    public string Wallpaper="";
    public bool ByApp,AutoVault;
    public string LastQuickResult="";
    // Store only reversible edits made by the optional assistant, never a second configuration.
    public Dictionary<string,bool> QuickBefore=new Dictionary<string,bool>(),QuickSet=new Dictionary<string,bool>();
    public int AlbumOrder;
    public bool ExtendedSaves;
    public List<string> GroupSources=new List<string>();
    public bool Residual,Inbox,StoreApps;
    public List<string> MediaRoots=new List<string>();
    public List<string> TraceSources=new List<string>();
    public bool Online=false,NameLookup=false,ReadProgress=false;
    public Dictionary<string,string> Pins=new Dictionary<string,string>();
    public List<string> Roots=new List<string>();
    public bool Configured=false, Resume=false, Approved=false, Auto=true, History=false, Media=false, Paused=false, Hotkey=false;
    public List<string> Managed=new List<string>();
    public Dictionary<string,string> Versions=new Dictionary<string,string>(), Details=new Dictionary<string,string>();
    public static string FileName{get{return Path.Combine(Agent.Root,"desktop-preferences.json");}}
    public static Json Serializer(){return new Json{MaxJsonLength=16*1024*1024,RecursionLimit=64};}
    public Preferences Copy(){return Serializer().Deserialize<Preferences>(Serializer().Serialize(this));}
    public static Preferences Load(){
        if(!File.Exists(FileName))return new Preferences();
        var val=Serializer().Deserialize<Preferences>(File.ReadAllText(FileName,Encoding.UTF8));
        if(val==null||val.TraceSources==null||val.MediaRoots==null||val.Pins==null||val.Details==null||val.Roots==null||val.Managed==null||val.Versions==null)throw new Exception("桌面设置损坏，已停止自动扫描。请保留原设置并检查备份。");
        return val;
    }
    public void Save(){
        QuickPlan.ForgetOverrides(this);
        string tmp=FileName+"."+Guid.NewGuid().ToString("N")+".tmp";
        File.WriteAllText(tmp,Serializer().Serialize(this),new UTF8Encoding(false));
        if(File.Exists(FileName))File.Replace(tmp,FileName,null);else File.Move(tmp,FileName);
    }
}
public sealed class Catalog {
    public Dictionary<string,SaveAudit> Saves=new Dictionary<string,SaveAudit>();
    public bool MoreMedia;
    public List<StoreEntry> Packages=new List<StoreEntry>();
    public List<InboxFile> Inbox=new List<InboxFile>();
    public List<Detection> Games=new List<Detection>();
    public List<string> Issues=new List<string>();
    public HashSet<string> SteamRoots=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    public Dictionary<string,HashSet<string>> Located=new Dictionary<string,HashSet<string>>();
    public void Found(string provider,string path){
        if(!Located.ContainsKey(provider))Located[provider]=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        Located[provider].Add(path);
    }
    public void Warn(string s){if(Issues.Count<200&&!Issues.Contains(s))Issues.Add(s);}
}
public class Libraries{
    static readonly StringComparer IC=StringComparer.OrdinalIgnoreCase;
    public static string Clean(string raw) {
        if(string.IsNullOrWhiteSpace(raw))return "";
        var p=Environment.ExpandEnvironmentVariables(raw.Trim().Trim('"'));
        if(p.StartsWith(@"\\?\",StringComparison.Ordinal))p=p.Substring(4);
        if(p.StartsWith("file:///",StringComparison.OrdinalIgnoreCase)){
            Uri u;if(!Uri.TryCreate(p,UriKind.Absolute,out u)||!u.IsFile||u.IsUnc)return "";p=u.LocalPath;
        }
        if(!Regex.IsMatch(p,@"^[A-Za-z]:[\\/]")||p.Substring(2).Contains(':'))return "";
        try{
            p=Path.GetFullPath(p).TrimEnd('\\','/');
            if(p.Length<4||p.IndexOfAny(Path.GetInvalidPathChars())>=0)return "";
            var drive=new DriveInfo(p.Substring(0,3));
            if(drive.DriveType!=DriveType.Fixed&&drive.DriveType!=DriveType.Removable)return "";
            string win=Environment.GetFolderPath(Environment.SpecialFolder.Windows);
            if(p.IndexOf(@"\WindowsApps\",StringComparison.OrdinalIgnoreCase)>=0||p.EndsWith(@"\WindowsApps",StringComparison.OrdinalIgnoreCase))return "";
            if(Under(p,win)||Under(p,Agent.Root)||Under(Agent.Root,p)||Under(p,Agent.Runtime))return "";
            for(var q=p;!string.IsNullOrEmpty(q)&&q.Length>3;q=Path.GetDirectoryName(q))
                if((File.GetAttributes(q)&FileAttributes.ReparsePoint)!=0)return "";
            return p;
        }catch{return "";}
    }
    public static bool Under(string path,string root){return !string.IsNullOrEmpty(root)&&(IC.Equals(path,root)||path.StartsWith(root.TrimEnd('\\')+"\\",StringComparison.OrdinalIgnoreCase));}
    public static string Folder(string path){
        string p=Clean(path);
        if(File.Exists(p)&&IC.Equals(Path.GetExtension(p),".exe"))p=Clean(Path.GetDirectoryName(p));
        if(!Directory.Exists(p))return "";
        foreach(string env in new[]{"USERPROFILE","ProgramFiles","ProgramFiles(x86)","APPDATA","ProgramData","LOCALAPPDATA","PUBLIC"})
            if(IC.Equals(p,Environment.GetEnvironmentVariable(env)))return "";
        return p;
    }
    static string Full(string root,string value) {
        if(string.IsNullOrWhiteSpace(value)||value.StartsWith(@"\")||value.Contains(":")&&!Regex.IsMatch(value,@"^[a-zA-Z]:[\\/]"))return "";
        try{string p=Path.GetFullPath(Path.Combine(root,value));return Under(p,root)?Clean(p):"";}catch{return "";}
    }
    static string Reg(RegistryHive hive,RegistryView view,string path,string key) {
        try{using(var baseKey=RegistryKey.OpenBaseKey(hive,view))using(var opened=baseKey.OpenSubKey(path))return opened==null?"":(opened.GetValue(key) as string??"");}catch{return "";}
    }
    readonly Catalog result=new Catalog();
    readonly HashSet<string> roots=new HashSet<string>(IC),files=new HashSet<string>(IC),steam=new HashSet<string>(IC),libraries=new HashSet<string>(IC);
    readonly Dictionary<string,Detection> map=new Dictionary<string,Detection>(IC);
    readonly List<string> extra=new List<string>();
    readonly HashSet<string> fallback=new HashSet<string>(IC);
    readonly Preferences options;
    int total=150000;
    public Libraries(Preferences prefs){options=prefs;}
    static string V(Map data,params string[] keys) {
        if(data!=null) foreach(var k in keys){object v;if(data.TryGetValue(k,out v)&&v!=null&&!(v is IDictionary)&&!(v is Array)&&!string.IsNullOrWhiteSpace(v.ToString()))return v.ToString().Trim();}
        return "";
    }
    static IEnumerable<Map> Rows(Map data,string key) {
        object v;if(data!=null&&data.TryGetValue(key,out v)&&v is IEnumerable)return ((IEnumerable)v).OfType<Map>();
        return new Map[0];
    }
    static Map Read(string path) {
        if(new FileInfo(path).Length>8388608)throw new InvalidDataException();
        return Preferences.Serializer().Deserialize<Map>(File.ReadAllText(path,Encoding.UTF8));
    }
    static bool Good(string path){
        if(!IC.Equals(Path.GetExtension(path),".exe"))return false;
        string name=Path.GetFileNameWithoutExtension(path).ToLowerInvariant();
        if(Regex.IsMatch(name,@"(crash|setup|unins|install|redist|dxdiag|dxsetup|launch(er)?|helper|patcher|update|service|anticheat|easyanti|battleye|bootstrap|vc_runtime|reporter|dedicated|_server|prereq|cefsubprocess|unitycrash|benchmark|editor|squirrel|unrealcef|overlay|toolkit|^steam$|^cmd$|^powershell$|^playlog|^galaxyclient$|^xbox(pcapp)?$|^amazongames$)"))return false;
        try{if(Clean(path)=="")return false;
            using(var f=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete))
            using(var b=new BinaryReader(f)){
                if(f.Length<256||b.ReadUInt16()!=0x5a4d)return false;
                f.Position=60;int off=b.ReadInt32();if(off<=0||off>f.Length-24)return false;
                f.Position=off;if(b.ReadInt32()!=0x4550)return false;
                f.Position=off+22;int flags=b.ReadUInt16();return (flags&2)!=0&&(flags&0x2000)==0;
            }
        }catch{return false;}
    }
    static bool Skip(string n){return Regex.IsMatch(n,@"^(\.git|_?commonredist|redist|support|installers?|uninstall|prereq|webcache|node_modules|engine|reshade-shaders|windowsapps|modtools|__installer|shadercache|steamworks shared|depotcache|userdata|compatdata|downloading|temp|cache|logs|assets|_data|localization|pak[s]?|textures|audio|movies|winredist|dotnet|directx|thirdparty)$",RegexOptions.IgnoreCase);}
    IEnumerable<string> Entries(string path,int max=6000){
        var items=new List<string>();
        try{
            foreach(var entry in Directory.EnumerateFileSystemEntries(path)){
                if(items.Count>=max||--total<0){result.Warn("已达到本次文件扫描上限，可选择更小的游戏目录重试。");break;}
                try{if((File.GetAttributes(entry)&FileAttributes.ReparsePoint)==0)items.Add(entry);}catch{}
            }
        }catch{result.Warn("无法读取目录 · "+path);}
        return items;
    }
    List<string> Executables(string path){
        var choices=new List<string>();var pending=new Queue<Tuple<string,int>>();
        pending.Enqueue(Tuple.Create(path,0));int budget=15000;
        while(pending.Count>0&&budget>0&&total>0&&choices.Count<100){
            var dir=pending.Dequeue();
            foreach(var file in Entries(dir.Item1)){
                if(--budget<0)break;
                string n=Path.GetFileName(file);
                if(IC.Equals(Path.GetExtension(file),".exe")&&Good(file))choices.Add(file);
                else if(dir.Item2<7&&!Skip(n)&&Directory.Exists(file))pending.Enqueue(Tuple.Create(file,dir.Item2+1));
            }
        }
        if(pending.Count>0||budget<=0)result.Warn("安装目录只完成了部分扫描 · "+path);
        return choices.OrderByDescending(p=>p.EndsWith("-Win64-Shipping.exe",StringComparison.OrdinalIgnoreCase)).ThenBy(p=>p.Length).ToList();
    }
    static string Slug(string s){return Regex.Replace(s.ToLowerInvariant(),@"[^\p{L}\p{Nd}]","");}
    void Add(string provider,string product,string title,string root,string build,string target,bool official=true,bool verifiedGame=false,string details=""){
        string home=Folder(root);
        if(home==""||title==""||title.Any(char.IsControl)||product.Any(char.IsControl))return;
        if(provider=="Steam" && (product=="228980"||product=="250820"||product=="431960"||product=="961940"||Regex.IsMatch(title,"(Dedicated Server|Steamworks Common|Soundtrack|Wallpaper Engine|VR Runtime)",RegexOptions.IgnoreCase)))return;
        if(provider!="Local" && product=="")official=false;
        string k=home+"|"+provider;
        Detection old;
        if(map.TryGetValue(k,out old)){
            if(old.Build=="")old.Build=build;
            if(old.Product!=""&&product!=""&&old.Product!=product&&official&&old.Reliable){
                old.Reliable=false;old.Reason="多个商品共用目录，手动核对身份";result.Warn("不同商品清单指向同一游戏目录 · "+home);return;
            }
            if(old.Reliable||target==""&&!verifiedGame)return;
        }
        string exact=Full(home,target);
        bool known=official && Good(exact);
        List<string> exes=known?new List<string>{exact}:Executables(home);
        var shipping=exes.Where(p=>p.EndsWith("-Win64-Shipping.exe",StringComparison.OrdinalIgnoreCase)).ToList();
        if(shipping.Count==1&&exes.All(p=>IC.Equals(p,shipping[0])||IC.Equals(Path.GetFileNameWithoutExtension(p),Path.GetFileName(shipping[0]).Split('-')[0]))) {
            exes.RemoveAll(p=>!IC.Equals(p,shipping[0]));
        }
        var g=new Detection{Provider=provider,Product=product,Root=home,Title=title,Choices=exes,Build=build,Note=details};
        if(exes.Count==0)g.Reason="未找到可读取的游戏本体";
        else if(exes.Count>1)g.Reason="多个 EXE，请选择本体";
        else {
            string exe=Path.GetFileNameWithoutExtension(exes[0]);
            bool engine=shipping.Count==1||Directory.Exists(Path.Combine(Path.GetDirectoryName(exes[0]),exe+"_Data"))||
                File.Exists(Path.Combine(home,"GameAssembly.dll"))||File.Exists(Path.ChangeExtension(exes[0],".pck"));
            bool specific=engine||verifiedGame||provider!="Steam"&&(Slug(exe)==Slug(title)||Slug(exe)==Slug(Path.GetFileName(home)));
            if(provider=="Steam"&&!engine&&!verifiedGame)g.Reason="安装清单无法单独区分软件与游戏，请确认一次";
            g.Reliable=known||(official && specific && target=="");
            if(provider=="Steam"&&product=="2358720"&&IC.Equals(exe,"b1-Win64-Shipping"))g.Reliable=true;
            if(!g.Reliable&&g.Reason=="")g.Reason="请确认游戏程序";
        }
        if(known&&exes.Count==1){
            string name=Path.GetFileNameWithoutExtension(exact);
            string specific=Path.Combine(home,name,"Binaries","Win64",name+"-Win64-Shipping.exe");
            if(Good(specific))g.Choices[0]=specific;
        }
        g.Metadata();map[k]=g;libraries.Add(home);result.Found(provider,home);
    }
    void SteamRoot(string path){
        string dir=Folder(path);if(dir=="")return;
        if(IC.Equals(Path.GetFileName(dir),"common")&&IC.Equals(Path.GetFileName(Path.GetDirectoryName(dir)),"steamapps"))dir=Path.GetDirectoryName(dir);
        if(IC.Equals(Path.GetFileName(dir),"steamapps"))dir=Path.GetDirectoryName(dir);
        if(Folder(Path.Combine(dir,"steamapps"))!=""&&steam.Add(dir)){result.Found("Steam",dir);result.SteamRoots.Add(dir);}
    }
    async Task Steam(string root) {
        var args=new List<string>{"desktop-steam","--root",root,"--local-paths","yes"};
        if(options.History)args.AddRange(new[]{"--account","all"});
        var reply=Preferences.Serializer().Deserialize<Map>(await Agent.Cli(args.ToArray()).ConfigureAwait(false));
        object warnings;if(reply.TryGetValue("warnings",out warnings)&&warnings is Map&&((Map)warnings).Count>0)result.Warn("部分 Steam 清单缺失或不可读取 · "+root);
        var rows=Rows(reply,"games").ToArray();
        var info=SteamInfo.Load(root,rows.Where(m=>V(m,"target")=="").Select(m=>V(m,"product")),result);
        foreach(var item in rows){
            string target=V(item,"target"),product=V(item,"product"),title=V(item,"title");
            if(target!=""){
                string exe=Clean(target);
                if(!Good(exe))continue;
                map["shortcut|"+exe+"|"+V(item,"account")]=new Detection{Title=title,Provider="SteamShortcut",Product=product,Account=V(item,"account"),Root=Path.GetDirectoryName(exe),Choices=new List<string>{exe},Reason="非商店快捷方式，请确认"};
            }else{
                SteamInfo app;string home=V(item,"root");
                if(info.TryGetValue(product,out app)&&app.Type!=""){
                    if(!app.Game){string excluded=Folder(home);if(excluded!="")libraries.Add(excluded);continue;}
                    var paths=app.Targets.Where(p=>Good(Full(Folder(home),p))).ToList();
                    string note=string.Join("    ·    ",new[]{app.Developer==""?"":"开发商 "+app.Developer,app.Publisher==""?"":"发行商 "+app.Publisher}.Where(x=>x!=""));
                    Add("Steam",product,app.Title==""?title:app.Title,home,V(item,"build"),paths.Count==1?paths[0]:"",true,true,note);
                }else Add("Steam",product,title,home,V(item,"build"),"");
            }
        }
        if(options.Approved||options.History){
            var import=new List<string>{"steam-import","--root",root};
            if(options.History)import.AddRange(new[]{"--account","all"});
            await Agent.Cli(import.ToArray()).ConfigureAwait(false);
        }
    }
    void Manifest(string f){
        if(!files.Add(f)||Clean(f)=="")return;
        try{
            var name=Path.GetFileName(f);var parent=Path.GetDirectoryName(f);
            if(IC.Equals(name,"MicrosoftGame.config")){
                var reader=new XmlReaderSettings{DtdProcessing=DtdProcessing.Prohibit,XmlResolver=null,MaxCharactersInDocument=2097152};
                XDocument doc;using(var document=XmlReader.Create(f,reader))doc=XDocument.Load(document);
                var id=doc.Descendants().FirstOrDefault(x=>x.Name.LocalName=="Identity");
                if(id==null)return;
                var shell=doc.Descendants().FirstOrDefault(x=>x.Name.LocalName=="ShellVisuals");
                var title=shell==null?"":(string)shell.Attribute("DefaultDisplayName")??"";
                if(title==""||title.StartsWith("ms-resource:",StringComparison.OrdinalIgnoreCase))title=Path.GetFileName(IC.Equals(Path.GetFileName(parent),"Content")?Path.GetDirectoryName(parent):parent);
                var targets=doc.Descendants().Where(x=>x.Name.LocalName=="Executable"&& !IC.Equals((string)x.Attribute("IsDevOnly"),"true")&&!IC.Equals((string)x.Attribute("TargetDeviceFamily"),"Xbox")).Select(x=>(string)x.Attribute("Name")).Where(x=>!string.IsNullOrEmpty(x)).ToList();
                Add("Xbox",(string)id.Attribute("Name")??"",title,parent,(string)id.Attribute("Version")??"",targets.Count==1?targets[0]:"",targets.Count==1);
            }else if(IC.Equals(name,"LauncherInstalled.dat")){
                foreach(var row in Rows(Read(f),"InstallationList")){
                    string folder=V(row,"InstallLocation");if(folder==""||V(row,"AppName").StartsWith("UE_"))continue;
                    Add("Epic",V(row,"ItemId","AppName"),Path.GetFileName(folder.TrimEnd('\\')),folder,V(row,"AppVersion"),"",false);
                }
            }else if(IC.Equals(Path.GetExtension(f),".item")){
                var m=Read(f);if(IC.Equals(V(m,"bIsIncompleteInstall"),"true")||IC.Equals(V(m,"bIsExecutable"),"false")||V(m,"AppName").StartsWith("UE_"))return;
                Add("Epic",V(m,"CatalogItemId","AppName"),V(m,"DisplayName"),V(m,"InstallLocation"),V(m,"AppVersionString","BuildVersion","AppVersion"),V(m,"LaunchExecutable","LaunchExe","Executable"));
            }else if(name.StartsWith("goggame-",StringComparison.OrdinalIgnoreCase)&&name.EndsWith(".info",StringComparison.OrdinalIgnoreCase)){
                var m=Read(f);var first=Rows(m,"playTasks").Where(t=>(IC.Equals(V(t,"isPrimary"),"true")||V(t,"isPrimary")=="1")).Select(t=>V(t,"path")).FirstOrDefault()??"";
                Add("GOG",V(m,"gameId","rootGameId"),V(m,"name"),parent,V(m,"buildId"),first);
            }else if(IC.Equals(name,"GameInstallInfo.sqlite")){
                result.Found("Amazon",parent);
                foreach(var entry in Agent.Amazon(f)){
                    string target=entry.Target,home=Folder(entry.Root);
                    if(home=="")continue;
                    var fuel=Clean(Path.Combine(home,"fuel.json"));
                    if(fuel!=""&&(target==""||!Good(Full(home,target))))try{
                        var config=Read(fuel);
                        var node=config.FirstOrDefault(k=>IC.Equals(k.Key,"main")).Value as Map;
                        target=V(node,"command","Command","executable","Executable");
                    }catch{result.Warn("无法读取 Amazon 游戏启动清单 · "+home);}
                    Add("Amazon",entry.Product,entry.Title,home,entry.Build,target);
                }
            }
        }catch(Exception){result.Warn("无法读取平台清单 · "+f);}
    }
    void Epic(string path){
        string root=Folder(path);if(root=="")return;
        result.Found("Epic",root);
        foreach(var f in Entries(root))if(IC.Equals(Path.GetExtension(f),".item"))Manifest(f);
    }
    void Known(string p,string platform){
        string path=Folder(p);if(path=="")return;
        if(platform=="Steam"){SteamRoot(path);return;}
        result.Found(platform,path);
        if(platform=="Epic")Epic(Path.Combine(path,@"Data\Manifests"));
        if(platform=="Amazon"){
            Manifest(Path.Combine(path,@"Data\Games\Sql\GameInstallInfo.sqlite"));
            string library=Folder(Path.Combine(path,"Library"));if(library!="")fallback.Add(library);
        }
        if(platform=="GOG")fallback.Add(path);
    }
    public static string[] RegisteredSteamRoots(){
        var result=new HashSet<string>(IC);
        foreach(var hive in new[]{RegistryHive.CurrentUser,RegistryHive.LocalMachine})
        foreach(var view in new[]{RegistryView.Registry32,RegistryView.Registry64})
        foreach(string key in new[]{"SteamPath","InstallPath","SteamExe"}){
            string dir=Folder(Reg(hive,view,@"SOFTWARE\Valve\Steam",key));if(dir!="")result.Add(dir);
        }
        return result.ToArray();
    }
    void Defaults(){
        foreach(var hive in new[]{RegistryHive.CurrentUser,RegistryHive.LocalMachine})
        foreach(var view in new[]{RegistryView.Registry32,RegistryView.Registry64}){
            foreach(string prop in new[]{"SteamPath","InstallPath","SteamExe"})Known(Reg(hive,view,@"SOFTWARE\Valve\Steam",prop),"Steam");
            Known(Reg(hive,view,@"SOFTWARE\EpicGames\Unreal Engine","INSTALLDIR"),"Epic");
            Known(Reg(hive,view,@"SOFTWARE\Epic Games\EpicGamesLauncher","AppDataPath"),"Epic");
            Known(Reg(hive,view,@"SOFTWARE\Amazon Games","InstallLocation"),"Amazon");
            try{
                using(var b=RegistryKey.OpenBaseKey(hive,view))using(var key=b.OpenSubKey(@"SOFTWARE\GOG.com\Games")){
                    if(key!=null)foreach(string name in key.GetSubKeyNames().Take(1500)){
                        using(var g=key.OpenSubKey(name))if(g!=null){
                            string home=g.GetValue("path") as string??"";
                            Add("GOG",name,g.GetValue("gameName") as string??"",home,g.GetValue("ver") as string??"",g.GetValue("exe") as string??"");
                        }
                    }
                }
            }catch{result.Warn("部分 GOG 安装记录不可读");}
        }
        foreach(var pair in new[]{new[]{"steam","Steam"},new[]{"EpicGamesLauncher","Epic"},new[]{"Amazon Games","Amazon"},new[]{"XboxPcApp","Xbox"}}){
            foreach(var proc in Process.GetProcessesByName(pair[0]))using(proc){try{Known(proc.MainModule.FileName,pair[1]);}catch{}}
        }
        foreach(var path in new[]{Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86)}){
            if(path=="")continue;
            Known(Path.Combine(path,"Steam"),"Steam");
            Known(Path.Combine(path,@"Epic Games\Launcher"),"Epic");
            var epicFolder=Folder(Path.Combine(path,"Epic Games"));if(epicFolder!="")fallback.Add(epicFolder);
            Known(Path.Combine(path,@"Amazon Games"),"Amazon");
            Known(Path.Combine(path,@"GOG Galaxy\Games"),"GOG");
        }
        string pd=Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
        if(pd!=""){
            Epic(Path.Combine(pd,@"Epic\EpicGamesLauncher\Data\Manifests"));
            Manifest(Path.Combine(pd,@"Epic\UnrealEngineLauncher\LauncherInstalled.dat"));
        }
        Known(Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"),"Amazon Games"),"Amazon");
        foreach(var drive in DriveInfo.GetDrives()){
            if(drive.DriveType!=DriveType.Fixed)continue;var path=drive.Name;
            SteamRoot(Path.Combine(path,"SteamLibrary"));SteamRoot(Path.Combine(path,"Steam"));
            foreach(var pair in new[]{new[]{"XboxGames","Xbox"},new[]{@"Amazon Games\Library","Amazon"},new[]{"Epic Games","Epic"},new[]{"GOG Games","GOG"}}) {
                var root=Folder(Path.Combine(path,pair[0]));if(root=="")continue;
                result.Found(pair[1],root);fallback.Add(root);
            }
        }
    }
    void Inspect(string dir,int depth,bool explicitRoot){
        if(dir==""||!roots.Add(dir)||total<0)return;
        string leaf=Path.GetFileName(dir);
        if(IC.Equals(leaf,"steamapps")||Directory.Exists(Path.Combine(dir,"steamapps"))||IC.Equals(leaf,"common")&&IC.Equals(Path.GetFileName(Path.GetDirectoryName(dir)),"steamapps")){
            SteamRoot(dir);return;
        }
        if(IC.Equals(leaf,"Launcher")&&Directory.Exists(Path.Combine(dir,"Portal")))return;
        if(File.Exists(Path.Combine(dir,"MicrosoftGame.config"))){Manifest(Path.Combine(dir,"MicrosoftGame.config"));return;}
        if(libraries.Contains(dir))return;
        if(Directory.Exists(Path.Combine(dir,".egstore"))){Manifest(Path.Combine(dir,@".egstore\LauncherInstalled.dat"));return;}
        foreach(string file in Entries(dir)){
            var name=Path.GetFileName(file);
            if(Directory.Exists(file)){
                if(depth>0&&!Skip(name)&&!IC.Equals(name,"Binaries"))Inspect(file,depth-1,explicitRoot);
            }else if(IC.Equals(name,"GameInstallInfo.sqlite")||IC.Equals(name,"LauncherInstalled.dat")||IC.Equals(Path.GetExtension(name),".item")||IC.Equals(Path.GetExtension(name),".info"))Manifest(file);
        }
    }
    void Loose(string dir,bool explicitRoot){
        if(dir==""||total<0||libraries.Any(r=>Under(dir,r)||Under(r,dir)))return;
        var list=Executables(dir);
        if(list.Count==0)return;
        foreach(var group in list.GroupBy(f=>{
            string rel=f.Substring(dir.Length+1);
            int slash=rel.IndexOf('\\');
            if(slash<0||Regex.IsMatch(rel,@"^(bin|x64|win64|binaries|game|bin64)\\",RegexOptions.IgnoreCase))return dir;
            if(rel.IndexOf(@"\Binaries\Win64\",StringComparison.OrdinalIgnoreCase)>0 && File.Exists(Path.Combine(dir,rel.Substring(0,slash)+".exe")))return dir;
            return Path.Combine(dir,rel.Substring(0,slash));
        },IC)){
            if(libraries.Any(r=>Under(group.Key,r)||Under(r,group.Key)))continue;
            string platform=Directory.Exists(Path.Combine(group.Key,".egstore"))?"Epic":dir.IndexOf("Amazon Games",StringComparison.OrdinalIgnoreCase)>=0?"Amazon":"Local";
            if(!explicitRoot&&platform=="Local")continue;
            if(steam.Any(s=>Under(group.Key,s)&&!Under(group.Key,Path.Combine(s,@"steamapps\common"))))continue;
            var g=new Detection{Provider=platform,Title=Path.GetFileName(group.Key),Root=group.Key,Choices=group.ToList(),Reason="无可靠清单，请确认"};
            if(g.Choices.Count==1){g.Metadata();try{string name=FileVersionInfo.GetVersionInfo(g.Target).ProductName;if(!string.IsNullOrWhiteSpace(name)&&name.Length<96&&name!="Microsoft® Windows® Operating System")g.Title=name;}catch{}}
            map["loose|"+group.Key]=g;
        }
    }
    public async Task<Catalog> Scan(bool system){
        if(system){Defaults();if(options.StoreApps)result.Packages=Packages.Read(result);}
        foreach(string raw in options.Roots.Take(64)){
            string dir=Folder(raw);if(dir==""){result.Warn("已选目录不可用 · "+raw);continue;}
            extra.Add(dir);Inspect(dir,6,true);
        }
        foreach(var dir in fallback)Inspect(dir,3,false);
        foreach(string root in steam){
            try{await Steam(root).ConfigureAwait(false);}catch{result.Warn("读取 Steam 游戏库失败 · "+root);}
        }
        foreach(var dir in extra) {
            if(steam.Any(s=>Under(dir,s))){
                var steamRoot=steam.First(s=>Under(dir,s));
                string common=Folder(Path.Combine(steamRoot,@"steamapps\common"));
                if(common!="")foreach(string child in Entries(common).Where(Directory.Exists)){
                    if(!Skip(Path.GetFileName(child))&&!libraries.Contains(child))Loose(child,true);
                }
                continue;
            }
            if(libraries.Any(r=>Under(r,dir))){foreach(string child in Entries(dir).Where(Directory.Exists))if(!Skip(Path.GetFileName(child)))Loose(child,true);}
            else Loose(dir,true);
        }
        foreach(var dir in fallback)foreach(var child in Entries(dir).Where(Directory.Exists))if(!Skip(Path.GetFileName(child))&&!IC.Equals(Path.GetFileName(child),"Launcher"))Loose(child,false);
        result.Games=map.Values.OrderByDescending(g=>g.Reliable).ThenBy(g=>g.Title).ToList();
        foreach(var conflict in result.Games.Where(g=>g.Target!="").GroupBy(g=>g.Target,IC).Where(g=>g.Count()>1)){
            foreach(var g in conflict){g.Reliable=false;g.Reason="多个来源指向同一 EXE";}
        }
        return result;
    }
}
