using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using Obj=System.Collections.Generic.Dictionary<string,object>;

// The upstream CLI owns its YAML and backup format. Only consume the v0.31 API.
// Raw results, aliases, settings and registry values never enter a transfer package.
public sealed class SaveOptions {
    public Dictionary<string,string> Links=new Dictionary<string,string>();
    public List<string> Automatic=new List<string>();
    public List<string> Reviewed=new List<string>();
    public Dictionary<string,string> AutoOwners=new Dictionary<string,string>();
    public Dictionary<string,string> LastSessions=new Dictionary<string,string>();
    public Dictionary<string,string[]> Reserved=new Dictionary<string,string[]>();
    public Dictionary<string,SaveTask> Tasks=new Dictionary<string,SaveTask>();
    public List<string> OptOut=new List<string>();
    public List<string> Assisted=new List<string>();
    public long NextReview;
    public string External="",LastSuccess="";
    public int Full=3,Diff=4;
    public string Format="zip",Compression="deflate";
}
public sealed class ManagedSave {
    public string Title="",Game="",Evidence="",Change="",Issue="",Decision="",HistoryPath="";
    public List<string> Files=new List<string>(),Keys=new List<string>(),Notes=new List<string>();
    public List<Obj> Versions=new List<Obj>();
    public bool Strong;
    public int RawFiles,RawKeys,Excluded,Shared,UnavailableVersions;
    public long Bytes;
    public int Locations{get{return Files.Select(Path.GetDirectoryName).Distinct(StringComparer.OrdinalIgnoreCase).Count();}}
    public bool Allowed{get{return Game!=""&&Issue==""&&Files.Count+Keys.Count>0;}}
    public string State{get{return Issue!=""?Issue:Game==""?"待关联":Files.Count+Keys.Count==0?"未发现可用位置":Versions.Count==0?"已找到 · 未备份":Change=="Same"?"已保护":"有备份 · "+ChangeLabel(Change);}}
    public static string ChangeLabel(string value){
        switch(value){case "New":return "新增";case "Different":return "已变化";case "Removed":return "源已移除";case "Same":return "无变化";default:return "变更未知";}
    }
}
public sealed partial class Ludusavi {
    public const string Release="0.31.0",DefaultRules="ed36f195";
    public readonly string Home,Config;
    public readonly SaveOptions Settings;
    public List<ManagedSave> Items=new List<ManagedSave>();
    public Dictionary<string,string> Unseen=new Dictionary<string,string>();
    public string Revision=DefaultRules,Warning="",Checked="";
    public int RawCount,RawFiles,RawKeys;
    public static readonly StringComparer IC=StringComparer.OrdinalIgnoreCase;
    public static JavaScriptSerializer Json(){return new JavaScriptSerializer{MaxJsonLength=96*1024*1024,RecursionLimit=80};}
    public static string Str(Obj d,string key){return d!=null&&d.ContainsKey(key)?Convert.ToString(d[key],System.Globalization.CultureInfo.InvariantCulture):"";}
    public static bool Yes(Obj d,string key){return Str(d,key)=="True";}
    public static Obj Map(Obj d,string key){object x;return d!=null&&d.TryGetValue(key,out x)&&x is Obj?(Obj)x:new Obj();}
    static Obj Require(Obj d,string key){
        if(d==null||!d.ContainsKey(key)||!(d[key] is Obj))throw new InvalidDataException("0.31 API 缺少字段 "+key);
        return (Obj)d[key];
    }
    public static object[] ArrayOf(Obj d,string key){object x;return d.TryGetValue(key,out x)&&x is object[]?(object[])x:new object[0];}
    static Obj Parse(string s){
        if(String.IsNullOrWhiteSpace(s))throw new InvalidDataException("Ludusavi 没有返回数据。请检查配置和规则。");
        try{var obj=Json().DeserializeObject(s) as Obj;if(obj!=null)return obj;}catch(ArgumentException){}catch(InvalidOperationException){}
        throw new InvalidDataException("Ludusavi 输出不是有效的 0.31 JSON。");
    }
    public static string Sha(string file){
        using(var h=SHA256.Create())using(var s=File.OpenRead(file))return BitConverter.ToString(h.ComputeHash(s)).Replace("-","").ToLowerInvariant();
    }
    static void Guard(string path){
        for(string q=Path.GetFullPath(path);!String.IsNullOrEmpty(q)&&q.Length>3;q=Path.GetDirectoryName(q)){
            if((File.Exists(q)||Directory.Exists(q))&&(File.GetAttributes(q)&FileAttributes.ReparsePoint)!=0)throw new IOException("路径包含重定向，已停止。");
        }
    }
    static void Save(string file,string data){
        Guard(file);
        string tmp=file+"."+Guid.NewGuid().ToString("N");
        File.WriteAllText(tmp,data,new UTF8Encoding(false));
        if(File.Exists(file))File.Replace(tmp,file,null);else File.Move(tmp,file);
    }
    public Ludusavi(){
        Home=Path.Combine(Agent.Root,"Ludusavi");
        Config=Path.Combine(Home,"profile");
        Guard(Config);
        string file=Path.Combine(Home,"settings.json");Guard(file);
        Settings=File.Exists(file)?Json().Deserialize<SaveOptions>(File.ReadAllText(file)):new SaveOptions();
        if(Settings==null||Settings.Links==null||Settings.Reviewed==null||Settings.Automatic==null||Settings.Tasks==null||Settings.Assisted==null||Settings.OptOut==null)throw new InvalidDataException("存档设置损坏。请保留原档案并检查备份。");
    }
    public void Persist(){Directory.CreateDirectory(Home);Save(Path.Combine(Home,"settings.json"),Json().Serialize(Settings));}
    public string History{get{return Path.Combine(Home,"backups");}}
    static string Quote(string s){
        if(s.IndexOfAny(new[]{'\0','\n','\r','"'})>=0)throw new InvalidDataException("参数包含不支持的字符。");
        return "\""+s+new string('\\',s.Length-s.TrimEnd('\\').Length)+"\"";
    }
    static string ReadBounded(StreamReader reader,int limit){
        var buffer=new char[8192];var s=new StringBuilder();int n;
        while((n=reader.Read(buffer,0,buffer.Length))!=0){
            if(s.Length+n>limit)throw new InvalidDataException("引擎输出超出读取上限。");
            s.Append(buffer,0,n);
        }
        return s.ToString();
    }
    public string Executable{get{return Agent.UnpackLudusavi(false);}}
    string Run(string config,CancellationToken token,string[] args,bool partial=false){
        token.ThrowIfCancellationRequested();Guard(config);
        var info=new ProcessStartInfo(Executable,string.Join(" ",new[]{"--config",config,"--no-manifest-update"}.Concat(args).Select(Quote))){
            UseShellExecute=false,CreateNoWindow=true,WorkingDirectory=config,RedirectStandardError=true,RedirectStandardOutput=true,
            StandardOutputEncoding=Encoding.UTF8,StandardErrorEncoding=Encoding.UTF8,RedirectStandardInput=true
        };
        info.EnvironmentVariables["RAYON_NUM_THREADS"]="3";
        // .NET Framework creates an AutoFlush StreamWriter using Console.InputEncoding.
        // Under CP65001 it can write a BOM even to an empty pipe. Ludusavi treats
        // stdin as a game list, so this must be a genuine zero-byte EOF.
        var input=Console.InputEncoding;
        if(input.CodePage==65001&&input.GetPreamble().Length!=0)Console.InputEncoding=new UTF8Encoding(false);
        using(var p=Process.Start(info)){
            p.StandardInput.Close();
            var result=Task.Run(()=>ReadBounded(p.StandardOutput,96*1024*1024));
            var stderr=Task.Run(()=>ReadBounded(p.StandardError,1024*1024));
            try{
                Stopwatch watch=Stopwatch.StartNew();
                while(!p.WaitForExit(150)){
                    token.ThrowIfCancellationRequested();
                    if(watch.Elapsed.TotalMinutes>12)throw new TimeoutException("引擎运行超过 12 分钟，未提交结果。");
                    if(result.IsFaulted||stderr.IsFaulted)throw new IOException("输出异常，未提交。");
                }
                token.ThrowIfCancellationRequested();
                string text=result.GetAwaiter().GetResult(),err=stderr.GetAwaiter().GetResult().Trim();
                if(err!="")Warning="引擎提示（仅本机）   "+err.Substring(0,Math.Min(err.Length,360));
                if(p.ExitCode!=0){
                    if(partial&&text!=""&&Yes(Map(Parse(text),"errors"),"someGamesFailed"))Warning="部分游戏扫描失败，详见记录。";
                    else throw new IOException("Ludusavi 退出码 "+p.ExitCode+"，请核对名称、位置、权限和磁盘空间。"+(err==""?"":Warning));
                }
                return text;
            }finally{if(!p.HasExited){p.Kill();p.WaitForExit();}}
        }
    }
    Obj Call(string config,CancellationToken t,params string[] args){
        var obj=Parse(Run(config,t,args));
        if(Map(obj,"errors").Count!=0)throw new IOException("引擎返回逐项错误，请检查日志与权限。");
        return obj;
    }
    public Obj Configuration(){
        return Call(Config,CancellationToken.None,"config","show","--api");
    }
    public void Ensure(CancellationToken token){
        Guard(Config);Directory.CreateDirectory(Config);
        string rules=Path.Combine(Config,"manifest.yaml"),config=Path.Combine(Config,"config.yaml");
        Guard(rules);Guard(config);
        if(!File.Exists(rules))File.Copy(Agent.UnpackLudusavi(true),rules);
        Revision=Sha(rules).Substring(0,12);
        if(Revision=="105e1305a2df")Revision=DefaultRules;
        if(!File.Exists(config)){
            var defaults=Call(Config,token,"config","show","--api");
            Require(defaults,"runtime")["threads"]=3;
            WriteConfig(defaults,token);
        }
        var settings=Configuration();
        if(Yes(Require(settings,"cloud"),"synchronize")||Str(Require(settings,"backup"),"path")!=History.Replace('\\','/'))throw new IOException("配置来源异常，已暂停。");
        ValidateConfig(Config,settings,token);
        Recover();CheckHistory();
    }
    static void ValidateConfigPath(string path){
        if(Libraries.Clean(path)==""||!File.Exists(path))throw new IOException("请指定存在且可读的本机文件。");
    }
    void ValidateConfig(string dir,Obj expected,CancellationToken token){
        var actual=Call(dir,token,"config","show","--api");
        if(Str(Require(actual,"backup"),"path")!=Str(Require(expected,"backup"),"path")||Yes(Require(actual,"cloud"),"synchronize")||
           ArrayOf(actual,"roots").Length!=ArrayOf(expected,"roots").Length||ArrayOf(actual,"customGames").Length!=ArrayOf(expected,"customGames").Length)
            throw new InvalidDataException("配置未被 0.31 接受。原配置保留。");
    }
    public void WriteConfig(Obj obj,CancellationToken token){
        string dest=History.Replace('\\','/');
        Require(obj,"backup")["path"]=dest;Require(obj,"restore")["path"]=dest;
        obj["cloud"]=new {synchronize=false,path="ludusavi-backup"};
        obj["release"]=new {check=false};
        obj["apps"]=new {rclone=new {path="",arguments=""}};
        obj["runtime"]=new {threads=3,networkSecurity="safe"};
        var config=Parse(Json().Serialize(obj));
        using(var temp=new Scratch(Home)){
            Save(Path.Combine(temp.Dir,"config.yaml"),Json().Serialize(config));
            ValidateConfig(temp.Dir,config,token);
            Save(Path.Combine(Config,"config.yaml"),Json().Serialize(config));
        }
        Items.Clear();Checked="";Settings.NextReview=0;Persist();
    }
    public void ImportProfile(string file,CancellationToken token){
        Warning="";ValidateConfigPath(file);
        using(var tmp=new Scratch(Home)){
            File.Copy(file,Path.Combine(tmp.Dir,"config.yaml"));
            var config=Call(tmp.Dir,token,"config","show","--api");
            if(Warning!="")throw new InvalidDataException("原配置读取异常，未导入。请检查上游配置。");
            var manifest=Require(config,"manifest");
            if(ArrayOf(manifest,"secondary").Length>0)throw new InvalidDataException("原配置含附加清单。请在副本中移除后导入，再逐项选择本机清单。");
            if(Str(manifest,"url")!="")throw new InvalidDataException("自定义远端规则不会自动读取。请导入离线副本。");
            var b=Require(config,"backup");
            if(Str(b,"path")!=""&&Libraries.Folder(Str(b,"path"))!="")Warning="原备份目录未自动接入，可在版本页单独选择。";
            WriteConfig(config,token);
        }
    }
    public void ReplaceRules(string file,bool undo,CancellationToken t){
        string main=Path.Combine(Config,"manifest.yaml"),prev=Path.Combine(Home,"previous.yaml");
        if(undo){file=prev;Guard(file);}else ValidateConfigPath(file);
        if(!File.Exists(file)||new FileInfo(file).Length>64*1024*1024)throw new IOException("缺少可用规则或超过 64 MiB。");
        using(var temp=new Scratch(Home)){
            string copy=Path.Combine(temp.Dir,"manifest.yaml");
            File.Copy(file,copy);
            var probe=RequireManifest(temp.Dir,t);
            if(probe.Count==0)throw new InvalidDataException("没有读到游戏规则。");
            string candidate=main+".next";Guard(candidate);File.Copy(copy,candidate,true);
            File.Replace(candidate,main,prev);
        }
        Revision=Sha(main).Substring(0,12);Items.Clear();Checked="";Settings.NextReview=0;Persist();
    }
    Obj RequireManifest(string dir,CancellationToken token){
        var manifest=Call(dir,token,"manifest","show","--api");
        if(manifest.Count==0)throw new InvalidDataException("清单为空，请检查规则配置。");
        return manifest;
    }
    sealed class Scratch:IDisposable{
        public readonly string Dir;
        public Scratch(string parent){
            Dir=Path.Combine(parent,"work-"+Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(Dir);
        }
        public void Dispose(){try{Directory.Delete(Dir,true);}catch(IOException){}catch(UnauthorizedAccessException){}}
    }
}
