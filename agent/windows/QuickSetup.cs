using System;
using System.Linq;
using System.Collections.Generic;
using System.IO;
using System.Windows;
using System.Windows.Controls;

public static class QuickPlan {
    public static readonly Dictionary<string,string> Names=new Dictionary<string,string>{
        {"Auto","每 10 分钟发现平台游戏及已选游戏目录"},{"Approved","登记安装清单和本体明确的游戏"},
        {"Resume","自动记录已确认的游戏"},{"History","读取 Steam 本机账号历史和 F12 截图索引"},
        {"Media","归档专属目录中的截图、成品录像及原有存档来源"},{"Inbox","索引 Game Bar、混合目录和待确认素材"},
        {"ExtendedSaves","检查已登记作品的系统和商品存档目录"},{"Residual","按规则查找历史及残留存档"},
        {"AutoVault","Ludusavi 自动整理及备份"},{"ReadProgress","读取本机成就和可解析的存档进度"},
        {"Paused","保持计时暂停"},{"Configured","已确认读取范围"}
    };
    public static bool Value(Preferences p,string key){return (bool)typeof(Preferences).GetField(key).GetValue(p);}
    public static void ForgetOverrides(Preferences p){
        foreach(string k in p.QuickSet.Keys.ToArray())if(!Names.ContainsKey(k)||Value(p,k)!=p.QuickSet[k]){
            p.QuickBefore.Remove(k);p.QuickSet.Remove(k);
        }
    }
    public static Preferences Propose(Preferences old,Dictionary<string,bool> changes){
        var next=old.Copy();ForgetOverrides(next);
        foreach(var pair in changes){
            if(!Names.ContainsKey(pair.Key))throw new InvalidDataException("未知选项。");
            bool prior=Value(old,pair.Key);
            if(prior==pair.Value)continue;
            if(!next.QuickBefore.ContainsKey(pair.Key))next.QuickBefore[pair.Key]=prior;
            next.QuickSet[pair.Key]=pair.Value;
            typeof(Preferences).GetField(pair.Key).SetValue(next,pair.Value);
        }
        if(!next.Media&&(next.Inbox||next.Residual))throw new InvalidDataException("混合素材及残留来源需同时启用自动归档。");
        return next;
    }
    public static Preferences Undo(Preferences old){
        var next=old.Copy();ForgetOverrides(next);
        foreach(var pair in next.QuickBefore)if(next.QuickSet.ContainsKey(pair.Key))
            typeof(Preferences).GetField(pair.Key).SetValue(next,pair.Value);
        next.QuickSet.Clear();next.QuickBefore.Clear();
        if(next.Inbox||next.Residual)next.Media=true;
        return next;
    }
    public static string Delta(Preferences old,Preferences next){
        return string.Join("\n",Names.Where(x=>Value(old,x.Key)!=Value(next,x.Key)).Select(x=>x.Value+"     "+(Value(old,x.Key)?"开 → 关":"关 → 开")));
    }
}
public partial class Dashboard {
    void QuickEntry(Panel root){
        var hero=Section(root,"快捷设置 · 自动收集",prefs.QuickSet.Count>0?"已使用助手   ·   当前状态与详细设置同步":"可选助手   ·   查看方案不会更改当前设置");
        Actions(hero,Act("使用快捷设置",QuickSetup),Act("保持当前设置",()=>Tell("未更改任何设置。")),Act("详细读取范围",Configure));
        if(!String.IsNullOrEmpty(prefs.LastQuickResult))Label(hero,prefs.LastQuickResult,14,Ink);
        if(prefs.AutoVault)Label(hero,"存档任务   ·   "+VaultStatus(),14);
        if(error!="")Label(hero,error,14,"#F0AC70");
        if(prefs.QuickBefore.Count>0)Actions(hero,Act("暂停助手新增的自动收集",()=>ReviewQuick(QuickPlan.Undo(prefs),null,"停止助手新增的任务，恢复未被手动更改的开关。既有任务和记录保留。")));
    }
    void ReviewQuick(Preferences next,Window owner,string description){
        if(scanning||working){MessageBox.Show(owner??this,"正在处理其他任务，请待结束后重试。");return;}
        var diff=QuickPlan.Delta(prefs,next);
        StackPanel p;var w=Popup("确认设置变化",755,690,out p);
        Label(p,description,15,Mint,true);
        Label(p,diff==""?"没有需要更改的项目。":diff,15,Ink);
        Label(p,"按当前授权读取，不改变平台目录、排除项、自定义规则、账号和逐游戏选择。",14);
        if(next.Auto||next.History||next.ReadProgress)Label(p,"平台安装清单、Steam userdata 及已选目录\n"+string.Join("\n",prefs.Roots));
        if(next.Media)Label(p,"已关联专属目录"+(next.Inbox?"、Game Bar 和混合素材目录\n"+string.Join("\n",prefs.MediaRoots):""));
        if(next.ExtendedSaves||next.Residual)Label(p,"文档、Saved Games、AppData 及匹配的商品专属目录。");
        if(next.AutoVault)Label(p,"按 Ludusavi 受管配置检查各游戏库、本地文件及 HKCU 游戏专属键。立即安排现有存档，之后每 6 小时及本体退出时检查。无程序的历史来源仅检查文件稳定性。重叠、共享及不确定项需复核。",14);
        Label(p,(next.Online?"保留已授权联网，更新商店和 Wikidata"+(next.NameLookup?"，含名称查询。":"。"):"不新增联网查询。")+"自启动、热键和同步设置保持原值。没有开启自动录屏。");
        if(!next.Paused&&(next.Approved||next.Resume))Label(p,"开始记录时会同时运行你原先已开启的归档及同步目标。");
        if(diff!="")Actions(p,Act("应用所选方案",()=>{
            if(scanning||working)return;
            w.Close();if(owner!=null)owner.Close();
            Dispatcher.BeginInvoke(new Action(()=>ApplyOptions(next,(next.Resume||next.Approved)&&!next.Paused,diff)));
        }));
        Actions(p,Act("取消",w.Close));w.ShowDialog();
    }
    void QuickSetup(){
        if(working||scanning){MessageBox.Show(this,"请等当前任务完成。");return;}
        StackPanel p;var w=Popup("快捷设置 · 自动收集",770,795,out p);
        Label(p,"选择方案只调整下方草稿，确认应用后才会生效。关闭本窗口不暂停任务。",15,Mint,true);
        var boxes=new Dictionary<string,CheckBox>();
        bool capture=(prefs.Resume||prefs.Approved)&&!prefs.Paused;
        Action<bool> recommend=extended=>{
            foreach(var pair in boxes){
                string k=pair.Key;
                pair.Value.IsChecked=k=="Resume"?capture||!prefs.Paused:
                    k=="History"||k=="Residual"?extended||QuickPlan.Value(prefs,k):true;
            }
        };
        Actions(p,Act("推荐组合",()=>recommend(false)),Act("扩大历史收集",()=>recommend(true)),Act("保持当前设置",w.Close));
        Label(p,"自定义选择   /   "+(Agent.Recording?"记录器运行中":prefs.Paused?"计时已暂停，推荐组合保留暂停":"等待开始记录"),16,Ink,true);
        foreach(var pair in QuickPlan.Names.Where(x=>x.Key!="Configured"&&x.Key!="Paused")){
            bool on=pair.Key=="Resume"?capture:QuickPlan.Value(prefs,pair.Key);
            boxes[pair.Key]=Option(p,pair.Value+"   ·   当前"+(on?"已开启":"未开启"),on);
        }
        if(catalog.Issues.Count!=0||error!="")Label(p,"发现 "+catalog.Issues.Count+" 条扫描提示   "+error+"   ·   详见采集中心。",14,"#F0AC70");
        Label(p,"混合素材只进入收件箱，待确认游戏后再归档。联机查询、热键、同步和自启动均保持原设置。");
        var warning=Label(p,"",14,"#F0AC70");
        Actions(p,Act("预览变化",()=>{
            try{
                var changes=boxes.ToDictionary(x=>x.Key,x=>x.Value.IsChecked==true);
                changes["Configured"]=true;
                if(changes["Resume"]==capture&&changes["Approved"]==prefs.Approved)changes.Remove("Resume");
                else changes["Paused"]=!changes["Resume"];
                var next=QuickPlan.Propose(prefs,changes);
                next.ScopeVersion=4;
                ReviewQuick(next,w,"请核对改变的开关和所需范围。");
            }catch(Exception e){warning.Text=e.Message;}
        }),Act("恢复启用前设置",()=>ReviewQuick(QuickPlan.Undo(prefs),w,"仅还原助手改动且之后未另行调整的开关，保留已入库内容。")),Act("关闭",w.Close));
        w.ShowDialog();
    }
}
