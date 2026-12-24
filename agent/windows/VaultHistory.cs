using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Threading;
using IO=System.IO.Path;
using Obj=System.Collections.Generic.Dictionary<string,object>;

public partial class Dashboard {
    void Versions(ManagedSave focus,bool external){
        if(!VaultReady()||vaultStop!=null)return;
        string path=vault.History;
        if(external){
            path=PickDirectory("接入 Ludusavi 备份","选择包含游戏子目录及 mapping.yaml 的备份根目录。只读接入，仅可恢复到新目录。");
            if(path==null)return;
            vault.Settings.External=path;vault.Persist();
        }
        LoadVersions(path,focus,external);
    }
    void LoadVersions(string path,ManagedSave focus,bool external){
        Obj catalog=null;
        VaultJob("读取历史版本",t=>{
            vault.Ensure(t);catalog=vault.HistoryList(path,t);
            return "已读取 "+catalog.Count+" 款游戏的备份记录";
        },()=>{
            StackPanel p;var w=Popup(external?"外部历史   /   只读":"版本与恢复   /   Ludusavi",855,760,out p);
            Label(p,path,13);
            var titles=catalog.Keys.OrderBy(s=>s).ToArray();
            if(titles.Length==0){Label(p,"未找到可用历史。原有 PlayLog 版本请从「旧版存档」查看。");w.ShowDialog();return;}
            var pick=SelectBox(p,"游戏",titles,focus==null?0:Array.IndexOf(titles,focus.Title));
            var list=new ListBox{Background=B(Card),Foreground=B(Ink),Height=168,FontSize=15};p.Children.Add(list);
            var summary=Label(p,"");
            List<Obj> versions=null;
            Action update=()=>{
                var row=new ManagedSave();Ludusavi.HistoryInto(row,(Obj)catalog[titles[pick.SelectedIndex]]);
                versions=row.Versions;
                list.ItemsSource=versions.Select(Ludusavi.Version).ToList();list.SelectedIndex=0;
                summary.Text=versions.Count+" 版   ·   锁定会影响后续完整与差异版本的轮换，依赖关系由引擎管理。";
            };
            pick.SelectionChanged+=delegate{update();};update();
            var preview=Input(p,"包含内容与差异","选择版本后点预览。",1000000,true);preview.Height=156;preview.IsReadOnly=true;
            Ludusavi.Plan plan=null;
            var note=Label(p,"恢复副本不会写回游戏或注册表。注册表副本为纯文本。",13);
            Action changed=()=>{plan=null;preview.Text="请重新预览当前版本。";};
            list.SelectionChanged+=delegate{changed();};
            var actions=Pop(p,new WrapPanel());
            bool busy=false;
            Tab(actions,"预览差异",false,async ()=>{
                if(busy||list.SelectedIndex<0)return;
                busy=true;list.IsEnabled=pick.IsEnabled=false;plan=null;
                try{
                    string name=titles[pick.SelectedIndex],id=Ludusavi.Str(versions[list.SelectedIndex],"name");
                    preview.Text="正在校验…";
                    plan=await System.Threading.Tasks.Task.Run(()=>vault.Preview(path,name,id,CancellationToken.None));
                    preview.Text=plan.Preview;note.Text=plan.Paths.Count+" 文件   /   "+plan.Keys.Count+" 注册表键   ·   "+(plan.Trusted?"可复制或核对原位置":"仅副本");
                }catch(Exception e){preview.Text=e.Message;}
                finally{busy=false;list.IsEnabled=pick.IsEnabled=true;}
            });
            Action<bool> restore=original=>{
                if(busy||plan==null){note.Text="请先预览所选版本。";return;}
                if(original&&!plan.Trusted){note.Text="范围受限，仅能恢复副本。";return;}
                string folder=PickDirectory(original?"选择覆盖前副本位置":"恢复到新目录","将在选中位置创建独立子目录。");
                if(folder==null)return;
                var target=IO.Combine(folder,"PlayLog-"+(original?"Before-":"Restore-")+DateTime.Now.ToString("yyyyMMdd-HHmmss"));
                var match=vault.Items.FirstOrDefault(r=>r.Title==plan.Title&&r.Game!="");
                var games=data.Library.Where(g=>match!=null&&g.Id==match.Game).ToList();
                if(original&&(games.Count!=1||!match.Allowed||games[0].Paths.Count==0||data.Active.Any(a=>a.Game.Id==match.Game))){
                    note.Text="请先退出游戏并扫描关联的本作。旧来源或未确认的作品仅可恢复副本。";return;
                }
                if(!Ask((original?"确认将本次预览的文件及游戏注册表写回原位置？\n当前内容会先保存至 ":"确认复制到 ")+target+"\n"+plan.Title+"    "+plan.Version+"\n"+plan.Paths.Count+" 文件    "+plan.Keys.Count+" 个注册表键"))return;
                w.Close();
                VaultJob(original?"保存覆盖前副本并恢复":"正在恢复独立副本",t=>{
                    vault.Restore(plan,target,original,games,t);
                    return original?"已写回，保留覆盖前副本":"已恢复独立副本";
                },()=>OpenFile(target));
            };
            Tab(actions,"恢复到新目录",false,()=>restore(false));
            if(!external){
                Tab(actions,"恢复原位置",false,()=>restore(true));
                Tab(actions,"备注与锁定",false,()=>{
                    if(busy||list.SelectedIndex<0)return;
                    var v=versions[list.SelectedIndex];string name=titles[pick.SelectedIndex];
                    StackPanel pane;var edit=Popup("版本备注与锁定",548,350,out pane);
                    var comment=Input(pane,"备注",Ludusavi.Str(v,"comment"),200);
                    var protect=Option(pane,"锁定此版本",Ludusavi.Yes(v,"locked"));
                    Actions(pane,Act("保存",()=>{
                        string text=comment.Text;bool locked=protect.IsChecked==true;
                        var row=vault.Items.FirstOrDefault(x=>x.Title==name)??new ManagedSave{Title=name};
                        edit.Close();w.Close();
                        VaultJob("正在保存备注",t=>{vault.EditVersion(row,Ludusavi.Str(v,"name"),text,locked,t);return "版本已更新";},()=>Versions(row,false));
                    }));edit.ShowDialog();
                });
            }
            w.Closing+=(o,e)=>{if(busy){e.Cancel=true;note.Text="请等预览读取结束。";}};w.ShowDialog();
        });
    }
}
