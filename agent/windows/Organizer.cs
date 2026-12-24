using System;
using System.Linq;
using System.IO;
using System.Collections.Generic;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using Microsoft.Win32;

public static partial class Organizer {
    static readonly StringComparer IC=StringComparer.OrdinalIgnoreCase;
    public static readonly string Pictures=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures),"PlayLog");
    public static string PictureFolder(string id){return Path.Combine(Pictures,"Highlights",Guid.Parse(id).ToString());}
    public static string Captures(){
        string saved=Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders","{EDC0FE71-98D8-4F4A-B920-C8DC133CB165}",null) as string;
        string videos=Environment.GetFolderPath(Environment.SpecialFolder.MyVideos);
        return Libraries.Folder(string.IsNullOrEmpty(saved)?Path.Combine(videos,"Captures"):saved);
    }
    public static async Task<Catalog> Run(Preferences prefs,bool system) {
        Catalog c=await new Libraries(prefs).Scan(system).ConfigureAwait(false);
        Agent.Inspect(c);
        foreach(var g in c.Games){
            if(prefs.Approved&&g.Reliable&&!g.Bound){
                try{await Agent.Bind(g,g.Target).ConfigureAwait(false);}
                catch(Exception){g.Reason="绑定冲突或文件已变化";g.Reliable=false;c.Warn(g.Title+" · "+g.Reason);}
            }
            if(g.Bound&&g.Note!="")prefs.Details[g.GameId]=g.Note;
            if(g.Bound&&g.BuildText!="版本未知")prefs.Versions[g.GameId]=g.BuildText;
        }
        if(prefs.History)await TraceSteam(c,prefs).ConfigureAwait(false);
        if(prefs.Media)await Media(c,prefs,system).ConfigureAwait(false);
        return c;
    }
    static IEnumerable<string> Children(string root) {
        var list=new List<string>();
        if(Libraries.Folder(root)=="")return list;
        try{foreach(var p in Directory.EnumerateDirectories(root).Take(100)){
            var dir=Libraries.Folder(p);if(dir!="")list.Add(dir);
        }}catch(IOException){}catch(UnauthorizedAccessException){}
        return list;
    }
    static async Task Attach(Catalog cat,Preferences prefs,List<Watch> watches,string kind,string dir,string game,string account="",string file=""){
        var root=Libraries.Folder(dir);if(root=="")return;
        string real=kind=="steam"?Path.Combine(root,"userdata",account,"760"):root;
        if(Libraries.Folder(real)=="")return;
        var previous=watches.FirstOrDefault(w=>w.Kind==kind&&IC.Equals(w.Root,real)&&(w.Selection=="[]"||w.Selection==Preferences.Serializer().Serialize(new[]{file})));
        if(previous!=null){if(previous.Game!=game)cat.Warn("已有其他游戏使用这个来源，已跳过 · "+real);return;}
        try{
            string id=await Agent.Track(kind,root,game,account,file).ConfigureAwait(false);
            if(!prefs.Managed.Contains(id))prefs.Managed.Add(id);
            watches.Add(new Watch{Id=id,Kind=kind,Root=real,Game=game,Selection=file==""?"[]":Preferences.Serializer().Serialize(new[]{file}),Enabled=true});
        }catch{cat.Warn("归档目录未绑定，请检查权限或归属 · "+real);}
    }
    public static async Task Media(Catalog cat,Preferences prefs,bool system){
        var watches=Agent.WatchList();
        if(system&&prefs.Residual)await Residual(cat,prefs,watches,Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),Environment.GetEnvironmentVariable("LOCALAPPDATA")).ConfigureAwait(false);
        var data=Agent.Read();
        if(prefs.History)foreach(var root in cat.SteamRoots){
            foreach(var account in Dirs(Path.Combine(root,"userdata"),cat)){
                uint number;if(!uint.TryParse(Path.GetFileName(account),out number)||number==0)continue;
                await Attach(cat,prefs,watches,"steam",root,"",number.ToString()).ConfigureAwait(false);
            }
        }
        var plans=new List<Tuple<string,string,string>>();
        var games=cat.Games.Where(x=>x.Bound&&x.GameId!=""&&data.Library.Any(l=>l.Id==x.GameId&&l.Enabled)).ToList();
        foreach(var item in data.Library.Where(g=>g.Enabled)){
            foreach(string path in item.Paths){
                string exe=Libraries.Clean(path);
                if(exe==""||games.Any(g=>IC.Equals(g.Target,exe)))continue;
                string home=Path.GetDirectoryName(exe);
                if(home.EndsWith(@"\Binaries\Win64",StringComparison.OrdinalIgnoreCase))home=Path.GetDirectoryName(Path.GetDirectoryName(home));
                if(Libraries.Folder(home)=="")continue;
                games.Add(new Detection{Root=home,Title=item.Title,GameId=item.Id,Provider=item.Source,Bound=true,Choices=new List<string>{exe}});
            }
        }
        foreach(var g in games){
            var folders=new HashSet<string>(IC){g.Root};
            string leaf=Path.GetFileName(g.Root);
            if(!Libraries.Under(g.Target,g.Root))continue;
            string nested=g.Target.Substring(g.Root.Length).TrimStart('\\').Split('\\')[0];
            if(nested!=""&&Directory.Exists(Path.Combine(g.Root,nested,"Saved")))folders.Add(Path.Combine(g.Root,nested));
            bool wukong=g.Provider=="Steam"&&g.Product=="2358720"||IC.Equals(Path.GetFileName(g.Target),"b1-Win64-Shipping.exe");
            if(wukong)folders.Add(Path.Combine(g.Root,"b1"));
            if(system){
                string docs=Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
                foreach(string n in new[]{leaf,g.Title,wukong?"b1":""}){
                    if(n.Length<2||n.Length>120||n.IndexOfAny(Path.GetInvalidFileNameChars())>=0||n.Contains("..")||Regex.IsMatch(n,@"^(Local|Microsoft|Steam|Programs|Windows|AppData|Temp|common|Content|Saved|Documents|Games|Binaries|Win64)$",RegexOptions.IgnoreCase))continue;
                    if(docs!="")folders.Add(Path.Combine(docs,"My Games",n));
                    string local=Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"),n);
                    if(Directory.Exists(Path.Combine(local,"Saved")))folders.Add(local);
                }
            }
            foreach(string root in folders){
                if(Libraries.Folder(root)=="")continue;
                foreach(string rel in new[]{"Screenshots",@"Saved\Screenshots",@"Saved\ScreenShots","Captures"}){
                    var d=Libraries.Folder(Path.Combine(root,rel));if(d!="")plans.Add(Tuple.Create("screenshot",d,g.GameId));
                }
                foreach(string rel in new[]{"Recordings","Clips","Captures",@"Saved\Recordings",@"Saved\VideoCaptures"}){
                    var d=Libraries.Folder(Path.Combine(root,rel));if(d!="")plans.Add(Tuple.Create("recording",d,g.GameId));
                }
                foreach(string rel in new[]{@"Saved\SaveGames","SaveGames","Saves"}){
                    var d=Libraries.Folder(Path.Combine(root,rel));if(d!="")plans.Add(Tuple.Create("save",d,g.GameId));
                }
            }
        }
        foreach(var group in plans.GroupBy(x=>x.Item2+"|"+x.Item1,IC)){
            if(group.Select(x=>x.Item3).Distinct().Count()!=1){cat.Warn("目录同时匹配多款游戏，请手动核实 · "+group.First().Item2);continue;}
            var plan=group.First();
            await Attach(cat,prefs,watches,plan.Item1,plan.Item2,plan.Item3).ConfigureAwait(false);
        }
        if(system)await Shared(Captures(),cat,prefs,watches,data).ConfigureAwait(false);
    }
    public static async Task Shared(string dir,Catalog c,Preferences prefs,List<Watch> watches,Snapshot snap) {
        if(Libraries.Folder(dir)=="")return;
        string[] paths;
        try{paths=Directory.EnumerateFiles(dir).Take(2500).ToArray();}catch{c.Warn("无法读取 Game Bar 捕获目录");return;}
        int added=0,uncertain=0;
        foreach(string path in paths){
            string ext=Path.GetExtension(path).ToLowerInvariant();
            string kind=new[]{".mp4",".mkv",".mov",".webm"}.Contains(ext)?"recording":new[]{".png",".jpg",".jpeg",".bmp",".webp"}.Contains(ext)?"screenshot":"";
            if(kind==""||Libraries.Clean(path)=="")continue;
            string name=Path.GetFileName(path);
            var match=Regex.Match(Path.GetFileNameWithoutExtension(name),@"^(.+?)\s+(?:-|–\s+)?\s*20\d\d[-_ .]\d\d[-_ .]\d\d(?:\D|$)");
            if(!match.Success){uncertain++;continue;}
            string prefix=match.Groups[1].Value.Trim();
            var games=snap.Library.Where(g=>g.Enabled&&(IC.Equals(g.Title,prefix)||g.Paths.Any(p=>IC.Equals(Path.GetFileNameWithoutExtension(p),prefix)))).ToList();
            if(games.Count!=1||prefix.Length<3){uncertain++;continue;}
            if(watches.Any(w=>IC.Equals(w.Root,dir)&&w.Kind==kind&&(w.Selection=="[]"||w.Selection==Preferences.Serializer().Serialize(new[]{name}))))continue;
            if(added>=50){c.Warn("本次已接入 50 个捕获文件，剩余将在后续扫描处理。");break;}
            await Attach(c,prefs,watches,kind,dir,games[0].Id,"",name).ConfigureAwait(false);added++;
        }
        if(uncertain>0)c.Warn("Game Bar 有 "+uncertain+" 个文件缺少唯一游戏标识，可在归档页手动选择。");
    }
}
