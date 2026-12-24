using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using Microsoft.Win32;
using Obj=System.Collections.Generic.Dictionary<string,object>;

public sealed partial class Ludusavi {
    public sealed class Plan {
        public string Title,Source,Version,Preview,Stamp;
        public List<string> Paths=new List<string>(),Keys=new List<string>();
        public bool Trusted;
    }
    Obj RestoreCommand(string config,string source,string title,string id,bool preview,CancellationToken token){
        var result=Call(config,token,"restore","--path",source,"--backup",id,"--api","--no-cloud-sync",preview?"--preview":"--force","--dump-registry","--",title);
        var row=Require(Require(result,"games"),title);
        if(Str(row,"decision")!="Processed"||Require(row,"files").Concat(Require(row,"registry")).Any(pair=>Yes(pair.Value as Obj,"failed")))
            throw new IOException("无法完整恢复，旧版本已保留。");
        return row;
    }
    static IEnumerable<KeyValuePair<string,object>> Targets(Obj row,string key){
        return Require(row,key).Where(x=>!Yes(x.Value as Obj,"ignored")&&Str(x.Value as Obj,"change")!="Removed");
    }
    static string RestoreStamp(Obj row){
        using(var h=System.Security.Cryptography.SHA256.Create())
            return Convert.ToBase64String(h.ComputeHash(Encoding.UTF8.GetBytes(Json().Serialize(row))));
    }
    public Plan Preview(string path,string title,string id,CancellationToken token){
        Guard(path);
        var versions=Require(HistoryList(path,token),title);
        if(!ArrayOf(versions,"backups").OfType<Obj>().Any(v=>Str(v,"name")==id))throw new InvalidDataException("未找到指定版本。");
        var row=RestoreCommand(Config,path,title,id,true,token);
        var input=Targets(row,"files").ToList();var keys=Targets(row,"registry").ToList();
        if(input.Count+keys.Count==0)throw new InvalidDataException("无可恢复成员，请检查排除设置。");
        var plan=new Plan{Title=title,Source=path,Version=id,Trusted=IC.Equals(History,path),Stamp=RestoreStamp(row)};
        var text=new StringBuilder();
        foreach(var pair in input.Concat(keys)){
            var info=(Obj)pair.Value;
            text.AppendLine(ManagedSave.ChangeLabel(Str(info,"change"))+"    "+pair.Key);
            if(Str(info,"originalPath")!="")text.AppendLine("    原路径   "+Str(info,"originalPath"));
        }
        plan.Preview=text.ToString();
        plan.Paths=input.Select(f=>Local(f.Key)).ToList();plan.Keys=keys.Select(k=>k.Key).ToList();
        if(plan.Keys.Any(k=>!RegistryAllowed(k)))plan.Trusted=false;
        return plan;
    }
    static string Relative(string src){
        string p=Local(src);
        if(p.Length<5||!Char.IsLetter(p[0])||p[1]!=':'||p[2]!='\\'||p.Substring(2).Contains(":")||p.Contains("..")||
           p.Split('\\').Skip(1).Any(x=>x.Length==0||x!=x.TrimEnd(' ','.'))||!IC.Equals(Path.GetFullPath(p),p))throw new InvalidDataException("非常规文件路径，已拒绝恢复。");
        return Path.Combine("drive-"+p[0],p.Substring(3));
    }
    static bool Restorable(string path){
        if(!IC.Equals(Libraries.Clean(Path.GetDirectoryName(path)),Path.GetDirectoryName(path)))return false;
        if(File.Exists(path)&&!IC.Equals(Libraries.Clean(path),path))return false;
        string suffix=Path.GetExtension(path).ToLowerInvariant();
        return !new[]{".exe",".com",".dll",".msi",".lnk",".pif",".reg",".bat",".cmd",".vbs",".ps1",".scr",".sys",".js"}.Contains(suffix)
            &&path.IndexOf(@"\Start Menu\",StringComparison.OrdinalIgnoreCase)<0;
    }
    void Snapshot(Plan plan,Obj row,string dest,CancellationToken token){
        var snapshot=new List<object>();
        foreach(var path in plan.Paths){
            token.ThrowIfCancellationRequested();
            if(!Restorable(path))throw new IOException("原位置受限或目录不存在，请先恢复到新目录。");
            string copy=Path.Combine(dest,Relative(path));
            bool exists=File.Exists(path);
            if(exists){
                Directory.CreateDirectory(Path.GetDirectoryName(copy));File.Copy(path,copy);
                if(Sha(path)!=Sha(copy))throw new IOException("原件副本校验失败。");
            }
            snapshot.Add(new{path,exists});
        }
        foreach(var pair in Targets(row,"registry")){
            if(!RegistryAllowed(pair.Key))throw new IOException("注册表范围受限。");
            string sub=Local(pair.Key).Substring(@"HKEY_CURRENT_USER\".Length);
            using(var key=Registry.CurrentUser.OpenSubKey(sub)){
                foreach(var v in Map(pair.Value as Obj,"values")){
                    if(Yes(v.Value as Obj,"ignored"))continue;
                    bool exists=key!=null&&key.GetValueNames().Contains(v.Key,IC);
                    snapshot.Add(new{path=pair.Key,name=v.Key,exists,kind=exists?key.GetValueKind(v.Key).ToString():"",
                        value=exists?key.GetValue(v.Key,null,RegistryValueOptions.DoNotExpandEnvironmentNames):null});
                }
            }
        }
        Save(Path.Combine(dest,"before.json"),Json().Serialize(snapshot));
    }
    public void Restore(Plan plan,string newDir,bool original,List<Item> games,CancellationToken token){
        if(original&&(!plan.Trusted||games.Count!=1||games[0].Paths.Count==0||!IC.Equals(plan.Source,History)))throw new IOException("该来源仅允许恢复到新目录。");
        if(original)Idle(games);
        string parent=Path.GetDirectoryName(newDir);
        if(!IC.Equals(Libraries.Folder(parent),parent)||File.Exists(newDir)||Directory.Exists(newDir)||
           Libraries.Under(newDir,plan.Source)||plan.Paths.Any(p=>Libraries.Under(p,newDir)))throw new IOException("请选择独立的新目录。");
        Guard(newDir);
        var row=RestoreCommand(Config,plan.Source,plan.Title,plan.Version,true,token);
        if(plan.Stamp!=RestoreStamp(row))throw new IOException("数据已发生变化，请重新预览。");
        if(original){
            Directory.CreateDirectory(newDir);Snapshot(plan,row,newDir,token);
            Idle(games);token.ThrowIfCancellationRequested();
            if(plan.Stamp!=RestoreStamp(RestoreCommand(Config,plan.Source,plan.Title,plan.Version,true,token)))throw new IOException("文件有变化，已中止。");
            RestoreCommand(Config,plan.Source,plan.Title,plan.Version,false,CancellationToken.None);
            return;
        }
        using(var tmp=new Scratch(Home))
        using(var stage=new Scratch(parent)){
            var config=Configuration();
            var redirect=new List<object>();
            var registry=new Obj();
            foreach(var key in plan.Keys)registry[key]=false;
            var planned=new HashSet<string>(IC);
            foreach(var entry in Targets(row,"files")){
                string source=Str(entry.Value as Obj,"originalPath");if(source=="")source=entry.Key;
                string target=Path.Combine(stage.Dir,Relative(source));
                if(!Libraries.Under(target,stage.Dir)||!planned.Add(target))throw new IOException("目标重叠。");
                redirect.Add(new{kind="restore",source=source.Replace('\\','/'),target=target.Replace('\\','/')});
            }
            config["redirects"]=redirect;
            var restore=Require(config,"restore");restore["reverseRedirects"]=false;
            restore["toggledRegistry"]=new Obj{{plan.Title,registry}};
            Save(Path.Combine(tmp.Dir,"config.yaml"),Json().Serialize(config));
            File.WriteAllText(Path.Combine(tmp.Dir,"manifest.yaml"),"{}");
            var preview=RestoreCommand(tmp.Dir,plan.Source,plan.Title,plan.Version,true,token);
            var targets=Targets(preview,"files").Select(x=>Local(x.Key)).ToArray();
            if(!planned.SetEquals(targets)||Targets(preview,"registry").Any())throw new IOException("预览未完全重定向。拒绝改动原件。");
            if(planned.Count>0)RestoreCommand(tmp.Dir,plan.Source,plan.Title,plan.Version,false,token);
            foreach(string target in planned){Guard(target);if(!File.Exists(target))throw new IOException("恢复文件不完整。");}
            if(plan.Keys.Count>0){
                string dump=Str(Map(row,"dump"),"registry");
                if(dump=="")throw new IOException("缺少注册表副本。");
                File.WriteAllText(Path.Combine(stage.Dir,"registry.reg.txt"),dump,Encoding.Unicode);
            }
            token.ThrowIfCancellationRequested();Directory.Move(stage.Dir,newDir);
        }
    }
}
