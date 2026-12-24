using System;
using System.Linq;
using System.IO;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;
using Obj=System.Collections.Generic.Dictionary<string,object>;

public sealed partial class Ludusavi {
    public void Advanced(Obj current,object[] roots,object[] custom,object[] redirects,Obj filter,object[] ignored,string secondary,CancellationToken t){
        if(roots.Any(x=>Libraries.Folder(Str(x as Obj,"path"))==""))throw new IOException("库目录不可用。请核对离线磁盘和本地位置。");
        current["roots"]=roots;current["customGames"]=custom;current["redirects"]=redirects;
        foreach(var rule in custom.OfType<Obj>()){
            if(ArrayOf(rule,"registry").Any(k=>!RegistryAllowed(Convert.ToString(k))))throw new IOException("自定义注册表限当前用户的软件专属子键。");
            foreach(string file in ArrayOf(rule,"files").OfType<string>()){
                string value=Local(file);
                if(Regex.IsMatch(value,@"^[A-Za-z]:\\[*?]|^\\\\")||value.StartsWith("<home>\\*")||value=="<home>")throw new IOException("自定义范围过大，请使用专属目录。");
            }
        }
        Require(current,"backup")["filter"]=filter;Require(current,"backup")["ignoredGames"]=ignored;
        if(secondary!=""){
            ValidateConfigPath(secondary);
            string file=Path.Combine(Config,"additional-"+Sha(secondary)+".yaml");
            if(!File.Exists(file))File.Copy(secondary,file);
            var section=Require(current,"manifest");
            section["secondary"]=ArrayOf(section,"secondary").Concat(new object[]{new{path=file.Replace('\\','/'),enable=true}}).ToArray();
        }
        WriteConfig(current,t);
    }
    public string Cloud(bool upload,bool dry,string remote,string tool,CancellationToken token){
        if(!Regex.IsMatch(remote,@"^[a-zA-Z0-9_.-]{1,64}$")||!IC.Equals(Path.GetFileName(tool),"rclone.exe"))throw new IOException("请选择已安装的 rclone.exe 与已配置的远端名称。");
        ValidateConfigPath(tool);
        if(upload&&HistoryList(History,token).Count==0)throw new IOException("没有可上传的完整版本。");
        using(var tmp=new Scratch(Home)){
            var config=Configuration();
            config["apps"]=new{rclone=new{path=tool.Replace('\\','/'),arguments="--fast-list"}};
            Save(Path.Combine(tmp.Dir,"config.yaml"),Json().Serialize(config));
            Run(tmp.Dir,token,new[]{"cloud","set","custom","--id",remote});
            string dir=upload?History:Path.Combine(tmp.Dir,"downloaded");
            if(!upload)Directory.CreateDirectory(dir);
            var result=Call(tmp.Dir,token,"cloud",upload?"upload":"download","--local",dir,"--cloud","PlayLog-Agent","--api",dry?"--preview":"--force");
            if(dry)return "远端预览   ·   "+ArrayOf(result,"cloud").Length+" 项变化";
            if(!upload){
                if(HistoryList(dir,token).Count==0)throw new IOException("未读取到可用版本。");
                string external=Path.Combine(Home,"cloud-"+Guid.NewGuid().ToString("N"));
                Directory.Move(dir,external);Settings.External=external;Persist();
            }
            return upload?"上传命令完成":"已下载到独立目录，可在规则页查看只读历史";
        }
    }
}
public partial class Dashboard {
    static string PickSource(Window owner,string filter){
        var dlg=new OpenFileDialog{CheckFileExists=true,Filter=filter,RestoreDirectory=true};
        return dlg.ShowDialog(owner)==true?dlg.FileName:"";
    }
    void VaultOptions(){
        if(!VaultReady())return;
        Obj config=null;
        VaultJob("读取配置",t=>{vault.Ensure(t);config=vault.Configuration();return "已读取独立配置";},()=>SettingsDialog(config));
    }
    void SettingsDialog(Obj config){
        StackPanel p;var w=Popup("存档规则与设置",804,760,out p);
        var settings=vault.Settings;
        Label(p,"Ludusavi 0.31.0    /    "+vault.Revision+"    ·    默认离线    ·    原采集器设置独立",14,Mint,true);
        Label(p,"受管备份   "+vault.History+"\n轮换时先校验暂存副本，请为现有历史与新版本预留空间。");
        var formats=new[]{"zip","simple"};
        var compression=new[]{"deflate","none","bzip2","zstd"};
        var format=SelectBox(p,"保存格式",new[]{"ZIP","普通目录"},Array.IndexOf(formats,settings.Format));
        var method=SelectBox(p,"ZIP 压缩",compression,Array.IndexOf(compression,settings.Compression));
        var full=Input(p,"保留完整版本数   ·   1 至 99",settings.Full.ToString(),2);
        var diff=Input(p,"每个完整版本的差异版数   ·   0 至 99",settings.Diff.ToString(),2);
        var warn=Label(p,"",13,"#E79D67");
        Actions(p,Act("保存策略",()=>{
            int a,b;
            if(!int.TryParse(full.Text,out a)||a<1||a>99||!int.TryParse(diff.Text,out b)||b<0||b>99){warn.Text="请填写有效保留数量。";return;}
            if((a<settings.Full||b<settings.Diff)&&!Ask("降低保留数量可能在下次备份时轮换较早版本。是否继续？"))return;
            settings.Full=a;settings.Diff=b;settings.Format=formats[format.SelectedIndex];settings.Compression=compression[method.SelectedIndex];vault.Persist();w.Close();
        }),Act("源与排除",()=>RulesDialog(config,w)),Act("授权云备份",()=>CloudOptions(w)));
        Label(p,"规则单独更新   /   配置导入",17,Ink,true);
        Label(p,"仅选择可信本机文件。导入将替换受管读取范围，保留备份路径隔离，不复制云凭据。更新规则或范围后需重新确认自动任务。");
        Actions(p,Act("导入配置副本",()=>{
            string src=PickSource(w,"Ludusavi 配置|*.yaml;*.yml");
            if(src==""||!Ask("读取选中的本机配置，替换 PlayLog 的受管规则和排除项？原配置不变。"))return;
            w.Close();VaultJob("导入配置",t=>{vault.ImportProfile(src,t);return "已导入，请先核对读取范围";});
        }),Act("更新离线清单",()=>{
            string src=PickSource(w,"Ludusavi Manifest|*.yaml;*.yml");
            if(src==""||!Ask("校验并切换到该本机清单？可回退到前一版。"))return;
            w.Close();VaultJob("校验清单",t=>{vault.ReplaceRules(src,false,t);return "已更新   "+vault.Revision;});
        }),Act("回退规则",()=>{w.Close();VaultJob("回退清单",t=>{vault.ReplaceRules("",true,t);return "已回退   "+vault.Revision;});}));
        if(settings.External!="")Actions(p,Act("查看上次外部备份",()=>{w.Close();LoadVersions(settings.External,null,true);}));
        w.ShowDialog();
    }
    void RulesDialog(Obj config,Window parent){
        StackPanel p;var w=Popup("库目录、规则与排除",815,790,out p);
        Label(p,"下列为 0.31 生效配置的副本。可用快捷按钮追加条目，也可编辑高级 JSON。修改前请保留原规则。");
        var json=Ludusavi.Json();
        var b=Ludusavi.Map(config,"backup");
        var roots=Input(p,"游戏库根目录",json.Serialize(Ludusavi.ArrayOf(config,"roots")),500000,true);
        var stores=new[]{"steam","gog","epic","other","uplay","microsoft"};
        var store=SelectBox(p,"新增根目录类型",stores);
        Action<TextBox,object> append=(box,obj)=>{
            try{box.Text=json.Serialize(((object[])json.DeserializeObject(box.Text)).Concat(new[]{obj}).ToArray());}
            catch{MessageBox.Show(w,"请先检查数组格式。");}
        };
        Actions(p,Act("添加游戏库",()=>{
            string path=PickDirectory("添加库根","请选择已授权的本地平台目录。");
            if(path!=null)append(roots,new{store=stores[store.SelectedIndex],path=path.Replace('\\','/')});
        }));
        var custom=Input(p,"自定义作品与路径",json.Serialize(Ludusavi.ArrayOf(config,"customGames")),500000,true);
        var name=Input(p,"规范标题或新增作品名称","");
        Actions(p,Act("追加专属存档目录",()=>{
            if(name.Text.Trim()=="")return;
            string path=PickDirectory("专属存档目录","仅选本作专属位置。请勿选择整个用户目录。");
            if(path!=null)append(custom,new{name=name.Text.Trim(),integration="extend",files=new[]{path.Replace('\\','/')}});
        }));
        var ignored=Input(p,"禁用的规范标题",json.Serialize(Ludusavi.ArrayOf(b,"ignoredGames")),500000,true);
        var filters=Input(p,"路径、注册表、商店截图与云存档游戏排除",json.Serialize(Ludusavi.Map(b,"filter")),500000,true);
        var redirects=Input(p,"重定向   ·   kind、source、target",json.Serialize(Ludusavi.ArrayOf(config,"redirects")),500000,true);
        var secondary=Label(p,"附加清单   "+Ludusavi.ArrayOf(Ludusavi.Map(config,"manifest"),"secondary").Length);
        string file="";
        Actions(p,Act("追加离线清单",()=>{file=PickSource(w,"清单|*.yaml;*.yml");secondary.Text=file;}),Act("保存并校验",()=>{
            try{
                var a=(object[])json.DeserializeObject(roots.Text);var c=(object[])json.DeserializeObject(custom.Text);
                var e=(object[])json.DeserializeObject(ignored.Text);var f=(Obj)json.DeserializeObject(filters.Text);var r=(object[])json.DeserializeObject(redirects.Text);
                if(!Ask("应用上述读取范围？当前自动任务会停用，请在重新扫描后核对。"))return;
                w.Close();parent.Close();VaultJob("校验配置",t=>{vault.Advanced(config,a,c,r,f,e,file,t);return "配置已更新，请重新扫描";});
            }catch{MessageBox.Show(w,"设置格式不正确，请检查 JSON。");}
        }));w.ShowDialog();
    }
    void CloudOptions(Window parent){
        StackPanel p;var w=Popup("高级   /   远端备份",700,550,out p);
        Label(p,"只使用自行安装且已配置的 rclone。不会索取密码。上传可能覆盖远端 PlayLog-Agent 目录。下载进入独立只读历史，不替换本机。");
        var remote=Input(p,"已有 rclone 远端名称（不含冒号）","");
        string exe="";var path=Label(p,"未选择工具");var note=Label(p,"");
        bool approved=false;string bound="";
        Actions(p,Act("选择 rclone.exe",()=>{exe=PickSource(w,"rclone|rclone.exe");path.Text=exe;approved=false;}));
        Action<bool,bool> run=async (upload,dry)=>{
            string id=remote.Text.Trim();string stamp=id+"|"+exe+"|"+upload;
            if(exe==""||id==""){note.Text="请核对远端和工具。";return;}
            if(!dry&&(!approved||bound!=stamp)){note.Text="请先预览对应方向。";return;}
            if(!Ask("允许本次连接 "+id+":PlayLog-Agent "+(dry?"预览变更":upload?"用本地备份同步并覆盖远端":"下载独立副本")+"？"))return;
            approved=false;w.IsEnabled=false;
            try{
                note.Text=await Task.Run(()=>vault.Cloud(upload,dry,id,exe,CancellationToken.None));
                approved=dry;bound=stamp;
            }catch(Exception e){note.Text=e.Message;}
            finally{w.IsEnabled=true;}
        };
        Actions(p,Act("预览上传",()=>run(true,true)),Act("确认上传",()=>run(true,false)),Act("预览下载",()=>run(false,true)),Act("确认下载",()=>run(false,false)));
        w.Closing+=(o,e)=>{if(!w.IsEnabled)e.Cancel=true;};w.ShowDialog();
    }
}
