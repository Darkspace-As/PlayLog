using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Automation;
using System.Windows.Media;
using System.Windows.Input;
using System.Threading.Tasks;
using System.Diagnostics;
using System.Reflection;
using System.IO;
using System.Linq;
using System.Collections.Generic;

class Controls{
    static bool checkVault,recovered;
    static void PrepareManaged(string root){
        var engine=new Ludusavi();
        string id=Agent.Read().Library.Single().Id;
        var token=System.Threading.CancellationToken.None;
        Directory.CreateDirectory(engine.Config);
        File.WriteAllText(Path.Combine(engine.Config,"manifest.yaml"),"{}");
        engine.Ensure(token);
        var config=engine.Configuration();
        string target=Path.Combine(root,"存档 文件","slot1.sav");
        config["roots"]=new object[0];
        config["customGames"]=new[]{new{name="Fixture",files=new[]{target.Replace('\\','/')}}};
        engine.WriteConfig(config,token);engine.Bind("Fixture",id);
        engine.Settings.Automatic.Add("Fixture");
        engine.Settings.AutoOwners["Fixture"]=id;
        engine.Settings.LastSessions["Fixture"]="";
        engine.Settings.Reserved["Fixture"]=new[]{target};
        engine.Persist();
    }
    static async Task CheckExit(){
            string path=Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"),"存档 文件");
            Directory.CreateDirectory(path);
            var slot=Path.Combine(path,"slot1.sav");
            File.WriteAllText(slot,"active");
            if(!Ludusavi.ReservedByEngine(path))throw new Exception("missing reservation");
            await Agent.Cli("status");
            await Task.Delay(2500);
            if(Agent.Read().Library.Single().Saves!=0)throw new Exception("premature");
            Console.WriteLine("PASS no backup while playing");
            var exe=Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"),"Fixture.exe");
            using(var test=Process.GetProcessById(int.Parse(Environment.GetEnvironmentVariable("PLAYLOG_FIXTURE_PID")))){
                if(test.MainModule.FileName!=exe)throw new Exception("not our fixture");
                test.Kill();test.WaitForExit();
            }
            File.WriteAllText(slot,"finished");
            Press("暂停记录");
            await Until(()=>Idle()&&!Agent.Recording);
            win.Close();
            if(win.IsVisible)throw new Exception("tray close");
            await Until(()=>Idle()&&new Ludusavi().Settings.LastSuccess!="");
            var inspect=new Ludusavi();
            var token=System.Threading.CancellationToken.None;
            if(Agent.Read().Library.Single().Saves!=0||inspect.HistoryList(inspect.History,token).Count!=1)throw new Exception("duplicate");
            var info=(Dictionary<string,object>)inspect.HistoryList(inspect.History,token)["Fixture"];
            var v=(Dictionary<string,object>)Ludusavi.ArrayOf(info,"backups").Single();
            var plan=inspect.Preview(inspect.History,"Fixture",Ludusavi.Str(v,"name"),token);
            var area=Directory.CreateDirectory(Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"),"Test-Copies")).FullName;
            inspect.Restore(plan,Path.Combine(area,"Restored"),false,Agent.Read().Library,token);
            if(File.ReadAllText(Directory.GetFiles(area,"slot1.sav",SearchOption.AllDirectories).Single())!="finished")throw new Exception("stale");
            recovered=true;Console.WriteLine("PASS automatic Ludusavi after process exit, immediate pause, tray, 1 native version restored, 0 overlapping legacy versions");
            await Task.Delay(320);
            typeof(Dashboard).GetField("quitting",BindingFlags.Instance|BindingFlags.NonPublic).SetValue(win,true);
            win.Close();
    }
    static Dashboard win;
    static object Field(string key){return typeof(Dashboard).GetField(key,BindingFlags.Instance|BindingFlags.NonPublic).GetValue(win);}
    static IEnumerable<DependencyObject> Find(DependencyObject node){
        yield return node;
        for(int i=0;i<VisualTreeHelper.GetChildrenCount(node);i++){
            foreach(var child in Find(VisualTreeHelper.GetChild(node,i)))yield return child;
        }
    }
    static void Press(string key){
        win.UpdateLayout();
        Console.WriteLine("Activating "+key);
        var obj=Find((Grid)Field("frame")).OfType<Border>().First(b=>AutomationProperties.GetName(b)==key);
        var args=new KeyEventArgs(Keyboard.PrimaryDevice,PresentationSource.FromVisual(win),0,Key.Enter){RoutedEvent=Keyboard.KeyDownEvent};
        obj.RaiseEvent(args);
        if(!args.Handled)throw new Exception("No handler "+key);
        Console.WriteLine("Activated "+key);
    }
    static async Task Until(Func<bool> fn){
        for(int i=0;i<(checkVault?600:120);i++){
            if(fn())return;
            await Task.Delay(125);
        }
        throw new Exception("timer "+Field("error"));
    }
    static bool Idle(){return !(bool)Field("working")&&!(bool)Field("scanning")&&!(bool)Field("reading");}
    static void WhenDialog(string title,Action<Window> fn){
        win.Dispatcher.BeginInvoke(System.Windows.Threading.DispatcherPriority.ContextIdle,new Action(()=>{
            try{
                var dlg=Application.Current.Windows.OfType<Window>().Single(w=>w!=win&&w.IsVisible&&w.Title.Contains(title));
                dlg.UpdateLayout();
                Console.WriteLine("Dialog "+dlg.Title);
                fn(dlg);
            }catch(Exception e){Console.WriteLine(e.ToString());Environment.Exit(6);}
        }));
    }
    static void Select(Window dlg,string name){
        var b=Find(dlg).OfType<Border>().First(a=>AutomationProperties.GetName(a)==name);
        var args=new KeyEventArgs(Keyboard.PrimaryDevice,PresentationSource.FromVisual(dlg),0,Key.Enter){RoutedEvent=Keyboard.KeyDownEvent};
        b.RaiseEvent(args);if(!args.Handled)throw new Exception("not handled");
    }
    static async void Run(){
        try{
            await Task.Delay(200);
            await Until(()=>(bool)Field("initialized")&&Idle());
            win.Show();win.Opacity=1;win.Width=1240;win.Height=796;
            await Task.Delay(300);win.WindowState=WindowState.Maximized;await Task.Delay(450);
            if(win.WindowState!=WindowState.Maximized||win.ActualHeight>SystemParameters.WorkArea.Height+18)throw new Exception("max size "+win.ActualHeight);
            win.WindowState=WindowState.Normal;await Task.Delay(400);
            Console.WriteLine("PASS native maximize and restore "+win.ActualWidth+" x "+win.ActualHeight);
            Press("游戏库");Press("资料与进度");Press("立即检查");win.UpdateLayout();
            if(!Find(win).OfType<TextBlock>().Any(b=>b.Text.Contains("请在资料设置开启")))throw new Exception("no local check feedback");
            Press("设置");Press("帮助与关于");
            var before=File.ReadAllText(Preferences.FileName);
            WhenDialog("快捷设置",d=>Select(d,"保持当前设置"));
            Press("使用快捷设置");
            if(before!=File.ReadAllText(Preferences.FileName))throw new Exception("opened wizard changed preferences");
            WhenDialog("快捷设置",d=>{
                var box=Find(d).OfType<CheckBox>().Single(c=>c.Content is TextBlock&&((TextBlock)c.Content).Text.Contains("本机成就"));
                box.IsChecked=true;
                WhenDialog("确认设置变化",review=>Select(review,"应用所选方案"));
                Select(d,"预览变化");
            });
            Press("使用快捷设置");
            await Until(()=>Preferences.Load().ReadProgress&&Idle());
            if(Preferences.Load().Auto||Preferences.Load().Online||Preferences.Load().AutoVault)throw new Exception("unselected scope");
            Press("游戏库");Press("资料与进度");Press("立即检查");Press("立即检查");
            await Until(()=>((string)Field("checkResult")).Contains("快照")&&!(bool)Field("localBusy"));
            Console.WriteLine("PASS disabled state, optional wizard, custom selection, manual local refresh completed");
            Press("平台");if((int)Field("page")!=9||Application.Current.Windows.Count!=1)throw new Exception("platform dialog");
            Press("设置");Press("帮助与关于");Press("使用说明");Press("游戏库");Press("截图");Press("存档");Press("采集");
            WhenDialog("扫描位置与提示",d=>{if(d.Owner!=win)throw new Exception("collection parent");d.Close();});
            Press("位置与提示");
            if((int)Field("page")!=10)throw new Exception("collection lost");
            Console.WriteLine("PASS collection / locations / back");
            Press("游戏库");
            var combo=Find(win).OfType<Border>().Single(b=>AutomationProperties.GetName(b)=="全部作品");
            Press("全部作品");
            if(!combo.ContextMenu.IsOpen||(int)Field("availability")!=0)throw new Exception("opening selection mutated state");
            combo.ContextMenu.IsOpen=false;
            if((int)Field("availability")!=0)throw new Exception("cancel");
            ((MenuItem)combo.ContextMenu.Items[1]).RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            win.UpdateLayout();
            var fav=Find(win).OfType<Border>().Single(b=>AutomationProperties.GetName(b)=="收藏");
            ((MenuItem)fav.ContextMenu.Items[1]).RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            if(!(bool)Field("favourites")||(int)Field("availability")!=1)throw new Exception("combined filter");
            win.UpdateLayout();var input=Find(win).OfType<TextBox>().First();input.Focus();input.Text="测试游戏";
            if(input.Text!="测试游戏")throw new Exception("search");
            foreach(string label in new[]{"已安装","仅收藏"}){
                win.UpdateLayout();
                var target=Find(win).OfType<Border>().Single(b=>AutomationProperties.GetName(b)==label);
                ((MenuItem)target.ContextMenu.Items[0]).RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            }
            win.UpdateLayout();Find(win).OfType<TextBox>().First().Clear();
            Console.WriteLine("PASS menu cancel, installed and favourite combined, Chinese textbox");
            Press("游玩记录");Press("导出到手机");Press("设置");Press("常规与记录");await Until(Idle);
            Press("开始记录");await Until(()=>Agent.Recording&&Idle());
            await Until(()=>Agent.Read().Active.Any(g=>g.Ms>=1000));
            if(checkVault){await CheckExit();return;}
            Press("游戏库");await Task.Delay(4300);
            var first=Find(win).OfType<TextBlock>().First(x=>x.Text.StartsWith("正在记录  ")).Text;
            bool ticked=false;
            WhenDialog("Fixture",async dlg=>{
                try{
                    await Task.Delay(6100);
                    var second=Find(dlg).OfType<TextBlock>().First(x=>x.Text.StartsWith("正在记录  ")).Text;
                    if(first==second)throw new Exception("no refresh");
                    Console.WriteLine("PASS live WPF library to detail "+first+" -> "+second);
                    foreach(var k in new[]{"游玩","成就","素材","存档","来源与诊断","概览"}){Select(dlg,k);dlg.UpdateLayout();
                        var tab=Find(dlg).OfType<Border>().Single(x=>AutomationProperties.GetName(x)==k);
                        if(AutomationProperties.GetItemStatus(tab)!="已选中")throw new Exception("tab state "+k);}
                    ticked=true;dlg.Close();
                }catch(Exception ex){Console.WriteLine(ex);Environment.Exit(9);}
            });
            Press("查看档案");
            if(!ticked)throw new Exception("waiting");Press("设置");await Until(Idle);
            Press("暂停记录");await Until(()=>!Agent.Recording&&Idle());
            Press("游戏库");
            WhenDialog("Fixture",w=>{
                WhenDialog("编辑",edit=>{
                    var fields=Find(edit).OfType<TextBox>().ToArray();
                    fields[0].Text="测试作品";
                    fields[2].Text="测试别名";
                    Select(edit,"保存修改");
                });
                Select(w,"编辑作品");
            });
            Press("查看档案");await Until(()=>Idle()&&Agent.Read().Library[0].Title=="测试作品");
            var item=Agent.Read().Library.Single();
            if(DeskBook.Load().Card(item.Id).Aliases!="测试别名")throw new Exception("missing alias");
            Press("游玩记录");
            WhenDialog("本次回顾",w=>{
                Find(w).OfType<TextBox>().Single().Text="这是一条回顾";
                Find(w).OfType<CheckBox>().Single().IsChecked=true;
                Select(w,"保存回顾");
            });
            Press("本次回顾");await Until(Idle);
            var n=DeskBook.Load().Note(Agent.Read().Recent[0].Id);
            if(!n.Excluded||n.Text!="这是一条回顾")throw new Exception("missing journal");
            Press("游戏库");
            WhenDialog("测试作品",w=>{
                WhenDialog("素材",gal=>{if(gal.Owner!=w||!w.IsVisible)throw new Exception("gallery owner");gal.Close();w.Dispatcher.BeginInvoke(new Action(()=>w.Close()));});
                Select(w,"查看素材");
            });
            Press("查看档案");
            Press("导出到手机");
            WhenDialog("交换位置",w=>w.Close());
            Press("状态与重试");
            Console.WriteLine("PASS WPF title alias review exclusion gallery transfer status");
            Press("设置");await Until(Idle);
            if(Agent.Read().Total!=1||!Preferences.Load().Paused)throw new Exception("pause");
            Press("开始记录");await Until(()=>Agent.Recording&&Idle());
            await Until(()=>Agent.Read().Active.Any(g=>g.Ms>0));
            Press("完全退出");
        }catch(Exception e){
            Console.WriteLine(e.ToString());Environment.Exit(2);
        }
    }
    [STAThread]static int Main(string[] args){
        Console.OutputEncoding=System.Text.Encoding.UTF8;
        string root=Environment.GetEnvironmentVariable("LOCALAPPDATA");
        if(!File.Exists(Path.Combine(root,"fixture")))return 3;
        Agent.Verify();Agent.Cli("status").GetAwaiter().GetResult();
        Agent.Register(Path.Combine(root,"Fixture.exe")).GetAwaiter().GetResult();
        checkVault=args.Contains("--vault");
        if(checkVault)PrepareManaged(root);
        new Preferences{Auto=false,Approved=false,Resume=false,Configured=true}.Save();
        var app=new Application();win=new Dashboard();win.Loaded+=(s,e)=>Run();app.Run(win);
        var snap=Agent.Read();
        if(checkVault)return recovered&&!Agent.Recording&&snap.Active.Count==0&&snap.Total==1?0:5;
        if(Agent.Recording||snap.Total!=2||snap.Active.Count!=0||snap.Stale||snap.Recent.Any(r=>r.Ms==0))return 4;
        Console.WriteLine("WPF commands: navigation, start/pause/resume, exit during play, 2 sessions flushed PASS");
        return 0;
    }
}
