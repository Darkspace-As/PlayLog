using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using Microsoft.Win32;
using Obj=System.Collections.Generic.Dictionary<string,object>;
using IO=System.IO.Path;

public partial class Dashboard {
    Ludusavi vault;
    CancellationTokenSource vaultStop;
    string vaultNote="",vaultSearch="",vaultSelected="";
    int vaultTab;
    TextBlock vaultProgress;
    bool VaultReady(){
        if(vault==null)try{vault=new Ludusavi();}catch(Exception e){vaultNote=e.Message;return false;}
        return true;
    }
    string VaultStatus(){
        if(vaultStop!=null)return vault.Phase;
        if(vaultNote!="")return vaultNote;
        if(vault==null||vault.Checked=="")return "尚未整库扫描";
        return vault.Checked+"   ·   "+vault.RawCount+" 款有引擎结果";
    }
    async void VaultJob(string label,Func<CancellationToken,string> action,Action success=null){
        if(working||scanning||vaultStop!=null||!VaultReady())return;
        Remember();scanning=true;vaultStop=new CancellationTokenSource();
        var token=vaultStop.Token;vault.Phase=label;vaultNote="";Draw();
        bool ok=false;
        try{
            await WaitProtection();
            vaultNote=await Task.Run(()=>action(token));ok=true;
        }catch(OperationCanceledException){vaultNote="已取消 · 已经校验并提交的独立版本保留";}
        catch(Exception e){vaultNote="任务失败   ·   "+e.GetBaseException().Message;}
        finally{
            vaultStop.Dispose();vaultStop=null;scanning=false;Ludusavi.ApplyTotals(data.Library);Remember();Draw();
        }
        if(ok&&success!=null)success();
        if(!ok&&!token.IsCancellationRequested&&IsVisible&&!autoExecuting)MessageBox.Show(DialogOwner(),vaultNote,"存档任务");
        autoExecuting=false;
    }
    void CheckGameVault(Item game){
        if(!Ask("使用 Ludusavi 检查已关联的规范标题、文件与注册表？"))return;
        var library=data.Library.ToList();
        string name="";
        VaultJob("查找本作规则",t=>{
            name=vault.Canonical(game,t);
            vault.Scan(library,t,name);
            if(!vault.Items.Any(r=>r.Title==name&&r.Game==game.Id))throw new IOException("该编号仅为附加项或存在归属冲突。请在整库结果中核对主商品。");
            return "本作预览已刷新";
        },()=>ManagedDetail(vault.Items.Single(x=>x.Title==name)));
    }
    void StartVault(string single=""){
        if(scanning||working||!VaultReady())return;
        if(vault.Checked==""&&!Ask("使用随包 Ludusavi 0.31.0 只读预览？\n按受管配置检查本机游戏库、用户目录和规则指定的游戏注册表键。不会上传结果或写入备份。可在规则与设置核对范围。"))return;
        var games=data.Library.ToList();
        VaultJob("正在检查本机存档   ·   可以继续浏览其他页面",t=>{
            vault.Scan(games,t,single);
            return single==""?"已检查   "+vault.Checked+"    /    "+vault.RawCount+" 个引擎结果    /    "+vault.Items.Count(x=>x.Allowed)+" 款可备份":"本作预览已刷新    ·    "+single;
        });
    }
    string WorkName(ManagedSave r){
        var item=data.Library.FirstOrDefault(g=>g.Id==r.Game);
        return item==null?r.Title:item.Display+(item.Display==r.Title?"":"   /   "+r.Title);
    }
    void VaultPage(){
        var root=new StackPanel();
        PageHeader(root,"Ludusavi  0.31.0    /    "+(VaultReady()?vault.Revision:"配置不可用"),Act("整库存档检查",AuditList),Act("规则与设置",VaultOptions));
        vaultProgress=Label(root,VaultStatus(),14,vaultNote.StartsWith("任务失败")?"#F0AC70":Mint,true);
        if(vault==null){StackView(root);return;}
        if(vaultStop!=null){
            Actions(root,Act("取消任务",()=>{if(vaultStop!=null)vaultStop.Cancel();}));
            Label(root,"任务运行时不会再开一份扫描。取消备份会放弃暂存版本。原位置恢复开始写入后不可中断。");StackView(root);return;
        }
        var box=new ListBox{Background=B(Card),Foreground=B(Ink),BorderThickness=new Thickness(0),FontSize=14,Height=Math.Max(225,viewHeight-442),SelectionMode=SelectionMode.Extended,DisplayMemberPath="Text"};
        ScrollViewer.SetHorizontalScrollBarVisibility(box,ScrollBarVisibility.Disabled);
        var rowStyle=new Style(typeof(ListBoxItem));
        rowStyle.Setters.Add(new Setter(Control.PaddingProperty,new Thickness(10,8,8,8)));
        rowStyle.Setters.Add(new Setter(Control.ForegroundProperty,B(Ink)));
        box.ItemContainerStyle=rowStyle;
        box.Resources[SystemColors.HighlightBrushKey]=B("#213D42");
        box.Resources[SystemColors.HighlightTextBrushKey]=B(Mint);
        box.Resources[SystemColors.InactiveSelectionHighlightBrushKey]=B("#213D42");
        ScrollViewer.SetCanContentScroll(box,true);VirtualizingStackPanel.SetIsVirtualizing(box,true);
        var bar=Pop(root,new WrapPanel());
        var views=new List<VaultEntry>();
        Func<List<ManagedSave>> chosen=()=>box.SelectedItems.OfType<VaultEntry>().Select(x=>x.Row).Where(x=>x!=null).ToList();
        Tab(bar,"一键整理并备份",false,()=>Organize(false));
        Tab(bar,"扫描存档",false,()=>StartVault());
        Tab(bar,"立即备份",false,()=>BackupSelected(chosen()));
        Tab(bar,"版本与恢复",false,()=>Versions(chosen().FirstOrDefault(),false));
        var batchBar=Pop(root,new WrapPanel());
        Tab(batchBar,"备份全部可处理项",false,()=>Organize(true));
        Tab(batchBar,"处理待确认项",false,()=>{vaultSearch="";vaultTab=6;Draw();});
        Tab(bar,"旧版来源",false,Sources);
        Tab(bar,"旧版存档",false,()=>{var g=ChooseWork();if(g!=null)Gallery(g,"save");});
        var body=Section(root,"",(vault.Checked==""?"整库尚未扫描":"上次整库命中 "+vault.RawCount+" 款    ·    "+vault.RawFiles+" 文件    ·    "+vault.RawKeys+" 注册表项")+"    ·    "+vault.Settings.Tasks.Values.Sum(x=>x.Count)+" 版    /    原采集器 "+data.Library.Sum(x=>x.Saves)+" 版");
        var tabBar=Pop(body,new WrapPanel());
        var query=SearchBox(tabBar,vaultSearch,"名称、编号或状态",213);
        var count=Label(body,"",13);
        var filters=new WrapPanel();
        tabBar.Children.Add(filters);
        Action filterRows=()=>{
            filters.Children.Clear();
            string[] filtersText={"全部","已发现","待关联","可备份","有版本","需检查","待确认"};
            for(int i=0;i<filtersText.Length;i++){
                int active=i;
                Tab(filters,filtersText[i],i==vaultTab,()=>{vaultTab=active;Draw();});
            }
            var match=views.Where(v=>v.Matches(vaultTab)&&v.Text.IndexOf(vaultSearch.Trim(),StringComparison.CurrentCultureIgnoreCase)>=0).ToList();
            box.ItemsSource=match;
            count.Text=match.Count+" 条    ·    双击查看依据和归属    /    Ctrl 或 Shift 多选备份";
            box.SelectedItem=match.FirstOrDefault(x=>x.Key==vaultSelected);
        };
        foreach(var r in vault.Items){
            views.Add(new VaultEntry{Key=r.Title,Row=r,Text=WorkName(r)+"   ·   "+(r.UnavailableVersions>0?"上次 "+r.UnavailableVersions:r.Versions.Count.ToString())+" 版   "+r.RawFiles+" 文件   "+r.RawKeys+" 键\n"+vault.Summary(r,prefs.AutoVault)});
        }
        foreach(var g in data.Library.Where(x=>!vault.Items.Any(i=>i.Game==x.Id))){
            string label;
            if(!vault.Unseen.TryGetValue(g.Id,out label))label="尚未扫描";
            views.Add(new VaultEntry{Game=g,Key=g.Id,Text=g.Display+"    ·    "+label+"    "+string.Join(", ",g.Products)});
        }
        query.TextChanged+=delegate{vaultSearch=query.Text;filterRows();};
        filterRows();body.Children.Add(box);
        box.SelectionChanged+=delegate{if(box.SelectedItem!=null)vaultSelected=((VaultEntry)box.SelectedItem).Key;};
        Action open=()=>{
            var picked=box.SelectedItem as VaultEntry;
            if(picked==null)return;
            if(picked.Row==null)GameInfo(picked.Game,4);else ManagedDetail(picked.Row);
        };
        box.MouseDoubleClick+=delegate{open();};
        box.KeyDown+=(s,e)=>{if(e.Key==Key.Enter){e.Handled=true;open();}};
        Actions(body,Act("详情与归属",open),Act("接入已有备份",()=>Versions(null,true)),Act("保存脱敏诊断",()=>SaveDigest(this)));
        if(vault.Settings.LastSuccess!="")Label(root,"最近写入   "+vault.Settings.LastSuccess);
        if(vault.Warning!="")Label(root,vault.Warning);
        StackView(root);
    }
    class VaultEntry{
        public string Key;
        public ManagedSave Row;
        public Item Game;
        public string Text{get;set;}
        public bool Matches(int n){
            switch(n){
                case 1:return Row!=null&&Row.Decision!="";
                case 2:return Row!=null&&Row.Game=="";
                case 3:return Row!=null&&Row.Allowed;
                case 4:return Row!=null&&Row.Versions.Count>0;
                case 5:return Row==null||Row.Issue!="";
                case 6:return Row!=null&&Row.Decision!=""&&!Row.Allowed;
                default:return true;
            }
        }
    }
    void ManagedDetail(ManagedSave r){
        StackPanel p;var w=Popup("存档来源   /   "+r.Title,850,728,out p);
        Label(p,WorkName(r)+"   ·   "+r.State,17,Mint,true);
        LineItem(p,"关联证据",r.Evidence+"    /    "+vault.Revision);
        LineItem(p,"原始发现",r.RawFiles+" 文件    "+r.RawKeys+" 注册表项    "+r.Shared+" 个共享引用");
        LineItem(p,"策略核对",r.Excluded+" 个已排除    "+r.Locations+" 个当前目录    "+SizeText(r.Bytes));
        LineItem(p,"历史版本",r.Versions.Count+" 版    "+ManagedSave.ChangeLabel(r.Change));
        Actions(p,Act("重新扫描本作",()=>{w.Close();StartVault(r.Title);}),Act("关联作品",()=>{
            var game=ChooseWork();if(game==null||!Ask("将 "+r.Title+" 的引擎结果关联至 "+game.Display+"？原有档案与版本不合并。"))return;
            vault.Bind(r.Title,game.Id);w.Close();StartVault(r.Title);
        }),Act("版本与恢复",()=>Versions(r,false)));
        if(r.Game!="")Actions(p,Act("取消手动关联",()=>{vault.Bind(r.Title,"");w.Close();StartVault(r.Title);}));
        Label(p,vault.Summary(r,prefs.AutoVault),14);
        if(r.Game!=""&&(r.Shared>0||r.Issue.Contains("复核")||r.Issue.Contains("账号")||r.Issue.Contains("附加编号")))Actions(p,Act("确认来源组与共享范围",()=>{
            if(!Ask("确认下方列出的文件位置、账号目录及注册表范围均属于本作？共享内容可能在多个游戏版本中分别保存。"))return;
            vault.Approve(r);w.Close();StartVault(r.Title);
        }));
        if(r.Allowed){
            bool auto=!vault.Settings.OptOut.Contains(r.Title)&&vault.Settings.Automatic.Contains(r.Title)&&(!vault.Settings.Assisted.Contains(r.Title)||prefs.AutoVault);
            bool skip=vault.Settings.OptOut.Contains(r.Title);
            Actions(p,Act(skip?"允许助手处理本作":"从自动整理中排除",()=>{
                if(skip)vault.Settings.OptOut.Remove(r.Title);
                else{
                    vault.Settings.OptOut.Add(r.Title);
                    if(vault.Settings.Assisted.Remove(r.Title)){vault.Settings.Automatic.Remove(r.Title);vault.Settings.Reserved.Remove(r.Title);}
                }
                vault.Persist();w.Close();
            }));
            Actions(p,Act("立即备份",()=>{w.Close();BackupSelected(new List<ManagedSave>{r});}),Act(auto?"关闭退出后备份":"退出游戏后备份",()=>{
                var g=data.Library.FirstOrDefault(x=>x.Id==r.Game);
                if(!auto&&(g==null||!g.Installed||!g.Enabled||g.Paths.Count==0)){MessageBox.Show(w,"请先关联可计时的游戏程序。");return;}
                if(!auto&&!Ask("观察到本作进程退出后检查文件稳定性，再备份当前规则中的文件与注册表项？"))return;
                vault.Settings.Assisted.Remove(r.Title);
                if(auto){vault.Settings.Automatic.Remove(r.Title);vault.Settings.Reserved.Remove(r.Title);if(!vault.Settings.OptOut.Contains(r.Title))vault.Settings.OptOut.Add(r.Title);}
                else{
                    vault.Approve(r);vault.Settings.OptOut.Remove(r.Title);
                    if(!vault.Settings.Automatic.Contains(r.Title))vault.Settings.Automatic.Add(r.Title);
                    vault.Settings.LastSessions[r.Title]=LatestSession(g);
                    vault.Settings.AutoOwners[r.Title]=g.Id;
                    vault.Settings.Reserved[r.Title]=r.Files.ToArray();
                }
                vault.Persist();w.Close();
            }));
        }
        var lines=new ListBox{ItemsSource=r.Notes,Background=B(Card),Foreground=B(Ink),Height=256,FontSize=13};
        p.Children.Add(lines);
        Actions(p,Act("返回",w.Close));w.ShowDialog();
    }
    void Organize(bool eligibleOnly){
        if(!Ask("按当前 Ludusavi 受管范围重新扫描文件及注册表，自动关联可靠编号，备份新内容和变化。共享、归属不明、超出范围及旧来源重叠会跳过。没有程序信息的历史游戏只核对文件稳定性。不会覆盖原件或开启自动任务。\n"+vault.History))return;
        var games=data.Library.ToList();
        var names=eligibleOnly&&vault.Checked!=""?vault.Items.Where(x=>x.Allowed).Select(x=>x.Title).ToArray():null;
        VaultJob("整理并备份",t=>vault.Organize(games,t,false,names).ToString());
    }
    void BackupSelected(List<ManagedSave> selection){
        if(selection.Count==0){Tell("请选中一款或多款游戏。");Draw();return;}
        if(selection.Any(x=>!x.Allowed)){MessageBox.Show(DialogOwner(),"所选条目中有未关联、未确认或与旧来源重叠的项目，请先查看详情。");return;}
        if(!Ask("备份选中的 "+selection.Count+" 款游戏？\n"+selection.Sum(x=>x.Files.Count)+" 个文件，"+selection.Sum(x=>x.Keys.Count)+" 项游戏注册表。请先退出游戏。\n"+vault.History))return;
        var library=data.Library.ToList();
        var names=selection.Select(x=>x.Title).ToArray();
        VaultJob("检查来源",t=>vault.Organize(library,t,false,names).ToString());
    }
}
