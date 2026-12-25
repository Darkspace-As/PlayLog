using System;
using System.IO;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Threading.Tasks;
using IO=System.IO.Path;

public partial class Dashboard {
    static string TransferStatus(TransferState t){
        if(!t.On)return "已停用";
        if(t.State=="retry_needed")return "发布未成功 · 已失败 "+t.Failures+" 次";
        if(t.State=="publishing")return "正在打包或校验";
        if(t.Cursor<0)return "等待首次发布";
        if(t.Latest>t.Cursor)return "有更新待发布";
        return "已发布到目标";
    }
    void AddExchange(){
        if(working||scanning)return;
        var path=PickDirectory("选择交换文件夹","选择电脑和 iPhone 都可以访问的同步目录。需先在 Windows 同步客户端中设为本地可用。使用独立的空文件夹，避免包含档案或游戏存档。");
        if(path==null)return;
        StackPanel p;var w=Popup("自动发布到文件夹",623,536,out p);
        Label(p,path,14,Mint,true);
        Label(p,"首次发布全部已结束场次、媒体与存档索引和已读取的平台历史。以后记录器运行时每 60 秒检查增量。暂停会暂停自动发布。");
        var type=SelectBox(p,"选择范围",new[]{"索引与截图缩略图 · 推荐","仅索引","索引与全部媒体、存档原件"});
        Label(p,"只发布 ZIP 及完成标记。文件未加密，请使用自己的专用目录。手机端需选择同一目录并确认导入。切换范围时请停用旧目标，以免继续发布旧范围。");
        Actions(p,Act("确认并启用",()=>{
            int choice=type.SelectedIndex;
            if(choice==2&&!Ask("包含完整截图、成品视频和存档原件，可能包含私人信息。确认自动发送到这个位置？\n"+path))return;
            w.Close();Job(async delegate{
                string id=await Agent.SetupFolder(path,new[]{"thumbnails","none","all"}[choice]);
                Tell("已设置目标 "+ShortId(id)+"。记录器启动后自动发布，也可立即发布。");
            });
        }),Act("取消",()=>w.Close()));w.ShowDialog();
    }
    void ManageTransfer(){
        try{
            var targets=Agent.Transfers();
            StackPanel p;var w=Popup("交换位置与状态",742,725,out p);
            Label(p,"本地保存 → 打包 → 发布到目标。手机是否接收请在 iPhone 查看。发布成功仅说明目标处的 ZIP 和完成标记已经校验。");
            Actions(p,Act("添加交换文件夹",()=>{w.Close();AddExchange();}));
            if(targets.Count==0)Label(p,"尚未配置，仍可用手动 ZIP。");
            foreach(var row in targets){
                var t=row;
                Label(p,TransferStatus(t)+"    ·    "+(t.Kind=="folder"?"文件夹":"WebDAV")+" "+ShortId(t.Id),16,t.Failures>0?"#F9B998":Mint,true);
                Label(p,t.Destination,14,Ink);
                var rule=Preferences.Serializer().Deserialize<Dictionary<string,object>>(t.Scope);
                string detail=string.Join("、",new[]{"sessions","media","saves","history","thumbnails","media_files","save_files"}.Select((key,i)=>rule.ContainsKey(key)&&Convert.ToBoolean(rule[key])?new[]{"场次","媒体索引","存档索引","历史","缩略图","媒体原件","存档原件"}[i]:"").Where(x=>x!=""));
                Label(p,"范围    "+detail+"    ·    间隔 "+t.Seconds+" 秒",13);
                Label(p,"最近成功检查    "+(t.Success>0?Agent.LocalTime(t.Success).ToString("yyyy-MM-dd HH:mm:ss"):"暂无")+"    ·    目标游标 "+(t.Cursor<0?"暂无":t.Cursor.ToString()),13);
                Label(p,"游标后全库结束场次 "+t.Pending+"    ·    上次包 "+(string.IsNullOrEmpty(t.LastPackage)?"暂无":ShortId(t.LastPackage)),13);
                if(t.Failures>0)Label(p,"请检查同步目录是否可写、空间及连接。失败时会保留游标并退避重试。冲突时保留两端文件，不手改完成标记。",13,"#FFBD90");
                var buttons=new List<Tuple<string,Action>>();
                if(t.On)buttons.Add(Act(t.Failures>0?"重新尝试":"立即发布",()=>{
                    w.Close();Job(async delegate{
                        var response=Preferences.Serializer().Deserialize<Dictionary<string,object>>(await Agent.Cli("sync-now","--target",t.Id));
                        var payload=response["published"] as Dictionary<string,object>;
                        string message=payload==null?"目标已是最新。":"已发布并校验 "+SizeText(Convert.ToInt64(payload["bytes"]))+"。";
                        MessageBox.Show(this,message+"请在手机查看接收状态。","PlayLog");
                    });
                }));
                buttons.Add(Act(t.On?"停用":"启用",()=>{
                    if(!Ask((t.On?"停用此目标？已经发布的文件会保留，正在进行的操作可能完成。":"确认启用此交换范围？文件未加密。\n"+detail)+"\n"+t.Destination))return;
                    w.Close();Job(async delegate{await Agent.Cli(t.On?"sync-disable":"sync-enable","--target",t.Id);Tell("交换设置已更新。");});
                }));
                if(t.Kind=="folder")buttons.Add(Act("查看目录",()=>{if(Directory.Exists(t.Destination))OpenFile(t.Destination);else MessageBox.Show(w,"目录暂不可用。");}));
                Actions(p,buttons.ToArray());
            }
            w.ShowDialog();
        }catch(Exception e){Fail(e);}
    }
    void BackupArchive(){
        if(Agent.Recording){MessageBox.Show(this,"请先暂停记录，等待归档任务结束后再备份。");return;}
        string parent=PickDirectory("备份与迁移","选择本机的备份位置。会新建目录，包含 SQLite 校验副本、媒体、存档、个人备注、封面和桌面设置。备份不含游戏程序或系统凭据。");
        if(parent==null)return;
        string dest=IO.Combine(parent,"PlayLog-Backup-"+DateTime.Now.ToString("yyyyMMdd-HHmmss"));
        if(!Ask("备份含私人信息，未加密。请不要放入交换目录。\n\n"+dest+"\n\n生成完整可迁移副本？"))return;
        Job(async delegate{
            await Task.Run(()=>Agent.Backup(dest));
            MessageBox.Show(this,"已完成校验。\n"+dest+"\n\n迁移时先完全退出两个设备的 PlayLog。在目标电脑备份现有档案，保留旧目录，在空的 %LOCALAPPDATA%\\PlayLogAgent 放入副本的全部内容。启动后核对游戏路径、归档来源与自启动。副本内交换目标默认停用，同一设备身份请只运行一份。","PlayLog");
            OpenFile(dest);
        });
    }
    void ExchangePanel(){
        List<TransferState> targets;
        try{targets=Agent.Transfers();}catch(Exception e){error=e.Message;return;}
        var active=targets.Where(t=>t.On).ToList();
        string text=active.Count==0?"设置一次，后续自动发布增量":active.Count+" 个已启用目标    ·    "+(active.Any(t=>t.Failures>0)?"有目标需要重试":!data.Running?"记录器已暂停":string.Join("    ",active.Take(2).Select(TransferStatus)));
        Box(surface,X,414,CW,108,"#1A2C32",16,"#29434A");
        Txt(surface,text,X+26,433,17,Mint,true,552);
        Txt(surface,"只发布校验过的档案包。手机是否已接收，请在 iPhone 查看。",X+26,473,14,Dim,false,572);
        Btn(surface,X+611,446,144,42,"状态与重试",null,ManageTransfer);
        Btn(surface,X+767,446,165,42,"设置交换文件夹",null,AddExchange,true);
        Txt(surface,"在 iPhone 上接收",X,548,20,Ink,true);
        string[] steps={"打开 PlayLog，进入「我的 → 同步与备份 → PC 游戏档案」。","选择同一云盘交换文件夹，或直接选「文件」里的手动 ZIP。","核对机型来源、时间与素材，确认导入。再次打开档案页会检查新包。"};
        for(int i=0;i<3;i++){
            Box(surface,X,599+51*i,32,32,"#203E3F",16);
            Txt(surface,(i+1).ToString(),X,603+i*51,15,Mint,true,32,TextAlignment.Center);
            Txt(surface,steps[i],X+51,603+i*51,15,Ink,false,899);
        }
    }
}
