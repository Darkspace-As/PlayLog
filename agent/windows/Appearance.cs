using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Win32;
using IO=System.IO.Path;

public partial class Dashboard {
    static BitmapSource EmbeddedImage(string name){
        using(var stream=typeof(Dashboard).Assembly.GetManifestResourceStream(name)){
            var bitmap=new BitmapImage();
            bitmap.BeginInit();bitmap.StreamSource=stream;bitmap.CacheOption=BitmapCacheOption.OnLoad;
            bitmap.EndInit();bitmap.Freeze();return bitmap;
        }
    }
    static readonly Lazy<BitmapSource> logoArt=new Lazy<BitmapSource>(()=>EmbeddedImage("brand"));
    static readonly Lazy<BitmapSource> headerArt=new Lazy<BitmapSource>(()=>EmbeddedImage("platforms"));
    static BitmapSource Brand(){return logoArt.Value;}
    void IconSetup(){base.Icon=Brand();}
    Grid Banner(Preferences settings,double w,double h){
        var host=new Grid{Height=h,ClipToBounds=true};
        var background=new Border{CornerRadius=new CornerRadius(18),Background=Grad("#122339","#125564")};
        host.Children.Add(background);
        var shade=new Border{CornerRadius=new CornerRadius(18),IsHitTestVisible=false};
        host.Children.Add(shade);
        BitmapSource src=null;
        if(settings.Backdrop==0)src=headerArt.Value;
        if(settings.Backdrop==2)background.Background=new SolidColorBrush(ColorOf("#172D42"));
        Guid key;
        if(settings.Backdrop==3&&Guid.TryParseExact(settings.Wallpaper,"N",out key)){
            try{src=Covers.Read(IO.Combine(DeskBook.Artwork,key.ToString("N")+".png"),2400);}
            catch{src=headerArt.Value;}
        }
        Action<double> paint=width=>{
            if(src==null)return;
            var image=new ImageBrush(src){Stretch=Stretch.Fill};
            if(settings.Backdrop==0){
                // Keep all five marks in the right half, including on very wide monitors.
                double height=Math.Min(h,width*280/1100);
                double dw=Math.Min(width,height*1100/280);
                image.ViewportUnits=BrushMappingMode.Absolute;
                image.Viewport=new Rect(width-dw,(h-height)*.5,dw,height);
                var layer=new DrawingGroup();
                using(var draw=layer.Open()){
                    draw.DrawRectangle(new SolidColorBrush(ColorOf("#162840")),null,new Rect(0,0,width,h));
                    draw.DrawRectangle(image,null,new Rect(0,0,width,h));
                }
                background.Background=new DrawingBrush(layer);
            }else{
                double scale=Math.Max(width/src.PixelWidth,h/src.PixelHeight);
                double ww=width/scale/src.PixelWidth,hh=h/scale/src.PixelHeight;
                image.Viewbox=new Rect((1-ww)*settings.FocusX/100,(1-hh)*settings.FocusY/100,ww,hh);
                background.Background=image;
            }
            var overlay=new LinearGradientBrush(ColorOf("#EC101E34"),ColorOf("#00101C31"),0);
            overlay.GradientStops.Add(new GradientStop(ColorOf("#A8101C31"),.29));
            overlay.GradientStops.Add(new GradientStop(ColorOf("#00101C31"),.56));
            if(settings.Backdrop==3)overlay.GradientStops.Add(new GradientStop(Color.FromArgb((byte)(Math.Min(100,Math.Max(0,settings.Shade))*2.55),5,12,25),.99));
            shade.Background=overlay;
        };
        paint(Math.Max(300,w));host.SizeChanged+=(s,e)=>paint(Math.Max(300,e.NewSize.Width));
        return host;
    }
    void ChangeLook(Action update){
        try{Remember();update();if(!preview)prefs.Save();Draw();}
        catch(Exception e){Fail(e);}
    }
    void Choices(Panel p,string name,string[] choices,int current,Action<int> apply){
        var row=Pop(p,new DockPanel{Margin=new Thickness(0,0,0,5)});
        var label=Label(row,name,14,Dim,true);label.Width=105;label.Margin=new Thickness(0,7,0,0);
        var buttons=Pop(row,new WrapPanel());
        for(int i=0;i<choices.Length;i++){
            int selected=i;Tab(buttons,choices[i],i==current,()=>ChangeLook(()=>apply(selected)));
        }
    }
    void Appearance(Panel root){
        var p=Section(root,"主题与布局");
        Choices(p,"模式",new[]{"深色","浅色","跟随系统"},prefs.Mode,i=>prefs.Mode=i);
        Choices(p,"配色",new[]{"柔和青绿","深海蓝","石墨灰"},prefs.Palette,i=>prefs.Palette=i);
        Choices(p,"密度",new[]{"舒适","紧凑"},prefs.Dense?1:0,i=>prefs.Dense=i==1);
        Choices(p,"背景材质",new[]{"纯色","系统 Mica"},prefs.Mica?1:0,i=>prefs.Mica=i==1);
        Choices(p,"动效",new[]{"跟随系统","减少动效"},prefs.ReduceMotion?1:0,i=>prefs.ReduceMotion=i==1);
        Label(p,"系统不支持材质、关闭透明或开启高对比度时使用纯色。",12);
        var art=Section(root,"首页横幅","自定义图片复制到本地外观资源中，仅影响游戏概览。");
        Choices(art,"图像",new[]{"平台组合","简洁渐变","纯色","自定义"},prefs.Backdrop,i=>prefs.Backdrop=i);
        Actions(art,Act("导入图片",ImportBanner),Act("恢复默认",()=>ChangeLook(()=>{prefs.Backdrop=0;prefs.Shade=25;prefs.FocusX=prefs.FocusY=50;})));
        var previewBox=Pop(art,new ContentControl{HorizontalContentAlignment=HorizontalAlignment.Stretch});
        Action paint=()=>{var node=Banner(prefs,contentWidth-95,206);var title=White("首页预览",24,"#FFFFFF");title.Margin=new Thickness(28,61,0,0);node.Children.Add(title);previewBox.Content=node;};
        paint();
        if(prefs.Backdrop==3){
            foreach(string prop in new[]{"左右焦点","上下焦点","明暗遮罩"}){
                var row=Pop(art,new DockPanel{Margin=new Thickness(0,8,0,0)});
                Label(row,prop,13).Width=90;
                var slide=Pop(row,new Slider{Minimum=0,Maximum=100,Value=prop=="左右焦点"?prefs.FocusX:prop=="上下焦点"?prefs.FocusY:prefs.Shade});
                slide.ValueChanged+=(o,e)=>{
                    if(prop=="左右焦点")prefs.FocusX=(int)slide.Value;else if(prop=="上下焦点")prefs.FocusY=(int)slide.Value;else prefs.Shade=(int)slide.Value;
                    paint();
                };
            }
            Actions(art,Act("保存裁切",()=>ChangeLook(()=>Tell("首页横幅已保存"))));
        }
    }
    void ImportBanner(){
        var dlg=new OpenFileDialog{Title="选择首页横幅",Filter="本机图片|*.png;*.jpg;*.jpeg;*.bmp",CheckFileExists=true};
        if(dlg.ShowDialog(this)!=true)return;
        ChangeLook(()=>{prefs.Wallpaper=Covers.Save(dlg.FileName);prefs.Backdrop=3;});
    }
}
