using System;
using System.IO;
using System.Text;
using System.Collections.Generic;
using System.Globalization;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Linq;
using Microsoft.Win32;
using System.Web.Script.Serialization;

public static partial class Agent {
    static string PublicText(string value){
        if(String.IsNullOrEmpty(value))return "";
        return Regex.IsMatch(value,@"(?i)\\|://|(?:^|\s)(?:[a-z]:/|/[\w.-]+/)|\b(?:password|token|apikey|authorization)\s*[:=]|\b\d{15,}\b")?"[已隐藏]":value;
    }
    public static string MedalData(AchievementIndex db,List<Item> library){
        var official=library.ToDictionary(x=>x.Id);
        var sheets=new List<object>();
        foreach(var row in db.Snapshots.Values){
            Item game;
            if(!official.TryGetValue(row.Game,out game)||!(game.SteamId==row.Product||game.SteamIds.Contains(row.Product)))continue;
            var a=db.View(row);
            sheets.Add(new{game_id=row.Game,product_id=row.Product,profile_id=row.Profile,source=row.Source,
                observed_at=a.Seen,read_at=a.ReadAt,earned=a.Earned,total=a.Total,complete=a.Complete,
                entries=a.Details.Select(m=>new{id=m.Id,name=PublicText(m.Name),description=PublicText(m.Description),
                    hidden=m.Hidden,state=m.Unknown?"unknown":m.Unlocked?"unlocked":"locked",unlocked_at=m.When>0?(long?)m.When:null,
                    progress=m.Goal,observed_at=m.Observed}).ToList()});
        }
        if(sheets.Count==0)throw new InvalidDataException("没有可导出的成就快照，请先检查本机缓存或补齐目录。");
        return new JavaScriptSerializer{MaxJsonLength=32*1024*1024}.Serialize(sheets);
    }
    public static async Task<long> ExportScores(string path,long? since,bool json){
        var tmp=Path.Combine(Root,".snapshot-"+Guid.NewGuid().ToString("N")+".tmp");
        try{
            var body=MedalData(AchievementIndex.Load(),Read().Library);
            using(var stream=new FileStream(tmp,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
                var bytes=Encoding.UTF8.GetBytes(body);stream.Write(bytes,0,bytes.Length);
            }
            var args=new List<string>{json?"package-json":"package-export","--destination",path,"--include","sessions,media,saves,history","--files","none","--achievements-json",tmp};
            if(since.HasValue){args.Add("--since");args.Add(since.Value.ToString(CultureInfo.InvariantCulture));}
            string report=await Cli(args.ToArray()).ConfigureAwait(false);
            if(!json)await Cli("package-verify","--file",path).ConfigureAwait(false);
            return ReadFields.Int(Preferences.Serializer().DeserializeObject(report),"through_cursor");
        }finally{if(File.Exists(tmp))File.Delete(tmp);}
    }
}
public partial class Dashboard {
    void ExportScores(){
        if(scanning||working||preview||!ready)return;
        StackPanel p;var w=Popup("成就与游戏档案   /   v2",665,624,out p);
        Label(p,"需支持 v2 的手机端。旧版请返回选择原有 v1 兼容包。",16,Mint,true);
        Label(p,"包含游戏、场次、媒体和存档索引、平台历史以及各账号成就快照。匿名档案编号代替账号，含隐藏成就文字。文件未加密，不包含图片原件或设备令牌。");
        var kind=SelectBox(p,"格式",new[]{"ZIP 索引 · v2","JSON 索引 · v2"});
        var cursor=Input(p,"前次成功导入的 v2 游标（留空导出全量）","",18);
        Label(p,"增量沿用场次游标并携带当前成就快照，缺少前序时请先导入全量。原有自动文件夹同步继续使用 v1。");
        var error=Label(p,"",13,"#F0AC70");
        Actions(p,Act("导出到新文件",()=>{
            bool json=kind.SelectedIndex==1;long value=0;var start=cursor.Text.Trim();
            if(start!=""&&(!long.TryParse(start,out value)||value<0)){error.Text="游标必须为非负整数。";return;}
            var ext=json?".json":".zip";
            var picker=new SaveFileDialog{Title="存储 v2 档案",DefaultExt=ext,Filter="PlayLog (*"+ext+")|*"+ext,FileName="PlayLog-PC-v2-"+DateTime.Now.ToString("yyyyMMdd-HHmmss")+ext};
            if(picker.ShowDialog(w)!=true)return;
            var file=picker.FileName;w.Close();
            Job(async delegate{
                long high=await Task.Run(()=>Agent.ExportScores(file,start==""?(long?)null:value,json));
                MessageBox.Show(this,"已生成 v2 档案。手机确认导入后可用游标 "+high+" 继续导出。\n"+file,"PlayLog");
            });
        }),Act("返回",w.Close));
        w.ShowDialog();
    }
}
