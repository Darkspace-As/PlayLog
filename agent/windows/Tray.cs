using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Interop;
using System.Threading;
using System.Threading.Tasks;
using System.Diagnostics;
using System.Runtime.InteropServices;
using Forms=System.Windows.Forms;
using G=System.Drawing;
using Microsoft.Win32;

public partial class Dashboard {
    bool quitting,registered,taking;
    static readonly string ShowEvent=@"Local\PlayLogAutoDesktopShow2-"+AppKey;
    static string AppKey {
        get{using(var hash=System.Security.Cryptography.SHA256.Create())
            return BitConverter.ToString(hash.ComputeHash(System.Text.Encoding.UTF8.GetBytes(Agent.Root.ToUpperInvariant())),0,10);}
    }
    const string Startup=@"Software\Microsoft\Windows\CurrentVersion\Run",StartName="PlayLogDesktop";
    const int HotId=0x4C47;
    static string LoginValue{get{return "\""+typeof(Dashboard).Assembly.Location+"\" --background";}}
    bool loginMoved;
    public static bool StartsThisCopy(string value){
        return string.Equals((value??"").Trim(),LoginValue,StringComparison.OrdinalIgnoreCase);
    }
    bool LoginStatus(){
        using(var key=Registry.CurrentUser.OpenSubKey(Startup)){
            var entry=key==null?null:key.GetValue(StartName);
            loginMoved=entry!=null&&!StartsThisCopy(entry as string);
            return entry!=null;
        }
    }
    async Task ChangeLogin(){
        if(login&&!LoginStatus()){await Agent.Cli("autostart-disable");return;}
        using(var k=Registry.CurrentUser.CreateSubKey(Startup)){
            if(login)k.DeleteValue(StartName,false);
            else {
                if(LoginValue.Length>259)throw new Exception("文件路径太长，请将 EXE 移到较短的固定路径。");
                k.SetValue(StartName,LoginValue,RegistryValueKind.String);
            }
        }
    }
    EventWaitHandle showHandle;
    RegisteredWaitHandle wait;
    Forms.NotifyIcon tray;
    HwndSource hwnd;
    void RestoreWindow(){Opacity=1;ShowInTaskbar=true;Show();if(WindowState==WindowState.Minimized)WindowState=WindowState.Normal;Activate();Refresh();}
    void HideToTray(){if(tray!=null&&tray.Visible)Hide();}
    void Hint(string s){if(tray!=null)tray.ShowBalloonTip(3000,"PlayLog",s,Forms.ToolTipIcon.Info);}
    async void ExitAll(){
        if(working||scanning||taking){Hint("请等待扫描或归档完成，再点完全退出。");return;}
        if(!FinishVault())return;
        bool legacy=Agent.Held("tray.lock");
        if(legacy&&!Ask("另一版托盘记录器仍在运行。只退出当前窗口？请在旧版托盘中停止记录。"))return;
        working=true;
        try{
            if(!legacy&&!await FinishProtection())return;
            if(!legacy&&Agent.Recording)await Agent.SetRecording(false);
            quitting=true;
        }catch(Exception e){RestoreWindow();Fail(e);}
        finally{working=false;}
        if(quitting)Close();
    }
    void Hook(){
        hwnd=HwndSource.FromHwnd(new WindowInteropHelper(this).Handle);
        hwnd.AddHook(Message);
        tray=new Forms.NotifyIcon{Text="PlayLog · 游戏档案"};
        using(var stream=typeof(Dashboard).Assembly.GetManifestResourceStream("PlayLog.ico"))
            tray.Icon=new G.Icon(stream,32,32);
        tray.DoubleClick+=(o,e)=>RestoreWindow();
        var menu=new Forms.ContextMenuStrip();
        var summary=menu.Items.Add("读取状态…");
        summary.Enabled=false;
        menu.Opening+=async(o,e)=>{
            summary.Text="读取状态…";
            try{
                var snap=await Task.Run(()=>Agent.Read());
                if(menu.IsDisposed)return;
                string info=!snap.Running?"已暂停":snap.Active.Count==0?"正在等待游戏":"记录中 · "+snap.Active[0].Game.Title+"  "+TimeCode(snap.Active[0].Ms)+(snap.Active.Count>1?" 等 "+snap.Active.Count+" 款":"");
                summary.Text=info.Length>58?info.Substring(0,55)+"…":info.Replace("&","&&");
            }catch{if(!menu.IsDisposed)summary.Text="档案暂不可读，打开窗口查看";}
        };
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add("打开 PlayLog",null,(o,e)=>RestoreWindow());
        menu.Items.Add("开始 / 暂停记录",null,(o,e)=>{RestoreWindow();Toggle();});
        menu.Items.Add("完全退出",null,(o,e)=>ExitAll());
        tray.ContextMenuStrip=menu;tray.Visible=true;
        showHandle=new EventWaitHandle(false,EventResetMode.AutoReset,ShowEvent);
        wait=ThreadPool.RegisterWaitForSingleObject(showHandle,(state,t)=>Dispatcher.BeginInvoke(new Action(RestoreWindow)),null,-1,false);
        SetHotkey();
        if(Environment.GetCommandLineArgs().Contains("--background"))HideToTray();
    }
    void Unhook(){
        if(wait!=null)wait.Unregister(null);
        if(showHandle!=null)showHandle.Dispose();
        if(hwnd!=null){if(registered)UnregisterHotKey(hwnd.Handle,HotId);hwnd.RemoveHook(Message);}
        if(tray!=null){tray.Visible=false;tray.ContextMenuStrip.Dispose();tray.Icon.Dispose();tray.Dispose();tray=null;}
    }
    [DllImport("user32.dll")]static extern bool RegisterHotKey(IntPtr w,int id,uint mod,uint key);
    [DllImport("user32.dll")]static extern bool UnregisterHotKey(IntPtr w,int id);
    [DllImport("user32.dll")]static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")]static extern uint GetWindowThreadProcessId(IntPtr window,out int pid);
    [DllImport("user32.dll")]static extern bool GetClientRect(IntPtr w,out G.Rectangle rect);
    [DllImport("user32.dll")]static extern bool ClientToScreen(IntPtr w,ref G.Point pos);
    void SetHotkey(){
        if(hwnd==null)return;
        if(registered&&!prefs.Hotkey){UnregisterHotKey(hwnd.Handle,HotId);registered=false;}
        if(prefs.Hotkey&&!registered){
            registered=RegisterHotKey(hwnd.Handle,HotId,0x4001,0x79);
            if(!registered){prefs.Hotkey=false;prefs.Save();Hint("Alt + F10 已被其他软件占用，截图热键未启用。");}
        }
    }
    IntPtr Message(IntPtr h,int code,IntPtr w,IntPtr l,ref bool handled){
        if(code==0x24)handled=FitMonitor(h,l);
        if(code==0x1A||code==0x31A)Dispatcher.BeginInvoke(new Action(()=>{if(!quitting){Remember();Draw();}}));
        if(code==0x312&&w.ToInt32()==HotId&&registered){handled=true;CaptureGame();}
        return IntPtr.Zero;
    }
    async void CaptureGame(){
        if(taking||working||!ready)return;
        taking=true;
        try{
            var w=GetForegroundWindow();int pid;
            if(w==IntPtr.Zero||GetWindowThreadProcessId(w,out pid)==0||!Agent.Recording)throw new Exception("请先开始记录并切到游戏窗口。");
            string exe;
            using(var proc=Process.GetProcessById(pid))exe=proc.MainModule.FileName;
            var snap=Agent.Read();
            var round=snap.Active.SingleOrDefault(a=>a.Game.Enabled&&a.Game.ObservedBy.ContainsKey(exe)&&a.Game.ObservedBy[exe]==a.Install);
            var game=round==null?null:round.Game;
            if(game==null)throw new Exception("当前窗口没有已确认的活动游戏场次。请等记录开始再试。");
            G.Rectangle r;var pos=new G.Point();
            if(!GetClientRect(w,out r)||!ClientToScreen(w,ref pos)||r.Width<1||r.Height<1||
               (long)r.Width*r.Height>36000000||!Forms.SystemInformation.VirtualScreen.Contains(new G.Rectangle(pos,r.Size)))
                throw new Exception("请将游戏窗口完整放在屏幕内。");
            string folder=Organizer.PictureFolder(game.Id);
            Directory.CreateDirectory(folder);
            if(Libraries.Folder(folder)=="")throw new Exception("请检查图片目录权限。");
            string dest=Path.Combine(folder,DateTime.Now.ToString("yyyyMMdd-HHmmss-fff")+".png");
            using(var bmp=new G.Bitmap(r.Width,r.Height)){
                if(GetForegroundWindow()!=w)return;
                using(var graphics=G.Graphics.FromImage(bmp))graphics.CopyFromScreen(pos,G.Point.Empty,r.Size);
                if(GetForegroundWindow()!=w)return;
                using(var output=new FileStream(dest,FileMode.CreateNew,FileAccess.Write,FileShare.None))
                    bmp.Save(output,G.Imaging.ImageFormat.Png);
            }
            Hint("已保存到 图片\\PlayLog\\Highlights\\"+game.Id);
            await Agent.Cli("archive-add","--kind","screenshot","--game-id",game.Id,"--session-id",round.Id,"--file",dest);
        }catch(Exception e){Hint(e.Message);}
        finally{taking=false;}
    }
}
