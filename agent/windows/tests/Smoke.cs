using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Reflection;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

class Smoke {
    [STAThread] static int Main(string[] args){
        try{
            Console.OutputEncoding=new UTF8Encoding(false);
            if(!File.Exists(Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"),"synthetic-test")))return 2;
            Agent.Verify();
            switch(args[0]){
                case "init": Agent.Cli("status").GetAwaiter().GetResult();break;
                case "scan":
                    var prefs=Preferences.Load();
                    prefs.Roots=args.Skip(2).ToList();
                    prefs.Approved=prefs.History=prefs.Media=args[1]=="yes";
                    prefs.Auto=false;
                    var catalog=Organizer.Run(prefs,false).GetAwaiter().GetResult();
                    if(prefs.Media)Organizer.Shared(Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"),"Captures"),catalog,prefs,Agent.WatchList(),Agent.Read()).GetAwaiter().GetResult();
                    prefs.Save();
                    Console.WriteLine(Preferences.Serializer().Serialize(new {games=catalog.Games,issues=catalog.Issues,watches=Agent.WatchList()}));
                    return 0;
                case "start": Agent.SetRecording(true).GetAwaiter().GetResult();break;
                case "stop": Agent.SetRecording(false).GetAwaiter().GetResult();break;
                case "archive":
                    var g=Agent.Read().Library.Single(a=>a.Source=="Steam");
                    var objects=Agent.Archive(g.Id);
                    var shot=objects.First(a=>a.Kind=="screenshot");
                    Agent.CopyAsset(shot,args[1]+"."+shot.Ext);
                    var save=objects.First(a=>a.Kind=="save");
                    Agent.Cli("restore-preview","--version",save.Id).GetAwaiter().GetResult();
                    Agent.Cli("restore-copy","--version",save.Id,"--destination",args[2]).GetAwaiter().GetResult();
                    break;
                case "export":Agent.Export(args[1],args[2]).GetAwaiter().GetResult();break;
                case "draw":
                    var snapshot=Agent.Read();
                    var settings=Preferences.Load();
                    var fixture=Organizer.Run(settings,false).GetAwaiter().GetResult();
                    var app=new Application();var d=new Dashboard(true);
                    typeof(Dashboard).GetField("catalog",BindingFlags.Instance|BindingFlags.NonPublic).SetValue(d,fixture);
                    typeof(Dashboard).GetField("prefs",BindingFlags.Instance|BindingFlags.NonPublic).SetValue(d,settings);
                    for(int i=0;i<8;i++){
                        var node=d.RenderPreview(snapshot,i);
                        var bmp=new RenderTargetBitmap(1240,796,96,96,PixelFormats.Pbgra32);bmp.Render(node);
                        if(args.Length>1){
                            var png=new PngBitmapEncoder();png.Frames.Add(BitmapFrame.Create(bmp));using(var f=File.Create(Path.Combine(args[1],"screen"+i+".png")))png.Save(f);
                        }
                    }
                    break;
                case "read":break;
                default:Console.WriteLine(Agent.Cli(args).GetAwaiter().GetResult());return 0;
            }
            Console.WriteLine(Preferences.Serializer().Serialize(Agent.Read()));
            return 0;
        }catch(Exception e){Console.Error.WriteLine(e.ToString());return 1;}
    }
}
