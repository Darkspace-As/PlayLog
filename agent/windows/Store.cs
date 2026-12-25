using System;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.RegularExpressions;
using System.Linq;
using System.Collections;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;
using System.Globalization;
using Map=System.Collections.Generic.Dictionary<string,object>;

// All lookups produce optional presentation data. Never create a product, account or rule here.
public sealed class Listing {
    public string Id="",Name="";
}
public sealed class StoreRecord {
    public string Banner="";
    public string App="",Name="",Chinese="",Wiki="",About="",Studio="",Publisher="",Genres="",Released="",Cover="",Basis="",Search="";
    public long At,Next;
    public int Total;
    public string Warning="";
    public List<Listing> Choices=new List<Listing>();
    public string Display {get{return Chinese!=""?Chinese:Name;}}
}
public static class ReadFields {
    public static object Field(object source,string key){
        var m=source as Map;object v;return m!=null&&m.TryGetValue(key,out v)?v:null;
    }
    public static string Clean(object value,int limit=160){
        var s=value as string;if(string.IsNullOrWhiteSpace(s))return "";
        if(s.Length>16000)s=s.Substring(0,16000);
        s=Regex.Replace(WebUtility.HtmlDecode(Regex.Replace(s,"<[^>]{0,500}>"," ")),@"[\s\p{Cc}\p{Cf}]+"," ").Trim();
        return s.Length>limit?s.Substring(0,limit).TrimEnd():""+s;
    }
    public static string Str(object m,string key,int limit=160){return Clean(Field(m,key),limit);}
    public static IEnumerable<object> ArrayOf(object v){return v as object[]??new object[0];}
    public static long Int(object m,string key,long unknown=-1){
        object v=Field(m,key);long n;
        return (v is int||v is long||v is string)&&long.TryParse(Convert.ToString(v,CultureInfo.InvariantCulture),NumberStyles.None,CultureInfo.InvariantCulture,out n)?n:unknown;
    }
    public static bool Id(string v){uint n;return uint.TryParse(v,NumberStyles.None,CultureInfo.InvariantCulture,out n)&&n>0&&n<=int.MaxValue&&n.ToString(CultureInfo.InvariantCulture)==v;}
    public static bool Han(string s){return !string.IsNullOrEmpty(s)&&Regex.IsMatch(s,@"[\u3400-\u9fff]");}
    public static long Now {get{return (long)(DateTime.UtcNow-Agent.Epoch).TotalSeconds;}}
    public static string Date(long seconds){return seconds>0&&seconds<253402214400?Agent.LocalTime(seconds).ToString("yyyy-MM-dd HH:mm"):"时间未知";}
    public static object Json(byte[] data){return Preferences.Serializer().DeserializeObject(new UTF8Encoding(false,true).GetString(data).TrimStart('\ufeff'));}
}
public static class LocalExtras {
    public static string Root{get{return Path.Combine(Agent.Root,"desktop-insights");}}
    public static void Ensure(){
        if((Directory.CreateDirectory(Root).Attributes&FileAttributes.ReparsePoint)!=0)throw new IOException("资料目录被重定向。");
    }
    public static byte[] Read(string p,int limit){
        if((File.GetAttributes(p)&FileAttributes.ReparsePoint)!=0)throw new IOException("资料文件被重定向。");
        using(var f=new FileStream(p,FileMode.Open,FileAccess.Read,FileShare.Read)){
            if(f.Length<1||f.Length>limit)throw new InvalidDataException("文件大小超限。");
            var bytes=new byte[(int)f.Length];
            int i=0,n;while(i<bytes.Length&&(n=f.Read(bytes,i,bytes.Length-i))!=0)i+=n;
            if(i!=bytes.Length)throw new IOException("文件正在变化。");
            return bytes;
        }
    }
    static string FileFor(string id){return Path.Combine(Root,Guid.Parse(id).ToString("N")+".json");}
    public static StoreRecord Load(string id){
        try{
            var f=FileFor(id);if(!File.Exists(f))return new StoreRecord();
            Ensure();
            var row=Preferences.Serializer().Deserialize<StoreRecord>(Encoding.UTF8.GetString(Read(f,1048576)));
            if(row==null||row.Choices==null||row.Choices.Count>12||row.Choices.Any(x=>x==null||!ReadFields.Id(x.Id))||
               (row.App!=""&&!ReadFields.Id(row.App))||row.Display==null||row.Warning==null||row.Next>ReadFields.Now+8*86400)throw new InvalidDataException();
            return row;
        }catch{return new StoreRecord{Warning="资料缓存不可读，可重试更新。"};}
    }
    public static void Write(string id,StoreRecord record){
        Ensure();Atomic(FileFor(id),Encoding.UTF8.GetBytes(Preferences.Serializer().Serialize(record)),false);
    }
    public static string Art(string id,StoreRecord row){
        Guid token;
        if(!Guid.TryParseExact(row.Cover,"N",out token))return "";
        var p=Path.Combine(Root,Guid.Parse(id).ToString("N")+"-"+token.ToString("N")+".jpg");
        return File.Exists(p)&&(File.GetAttributes(Root)&FileAttributes.ReparsePoint)==0?p:"";
    }
    public static string SaveArt(string id,byte[] bytes){
        if(bytes.Length<32||bytes.Length>4*1024*1024||bytes[0]!=255||bytes[1]!=216||bytes[2]!=255)throw new InvalidDataException();
        Ensure();
        string token;
        using(var hash=System.Security.Cryptography.SHA256.Create())
            token=BitConverter.ToString(hash.ComputeHash(bytes)).Replace("-","").Substring(0,32).ToLowerInvariant();
        string path=Path.Combine(Root,Guid.Parse(id).ToString("N")+"-"+token+".jpg");
        if(File.Exists(path)&&Read(path,4194304).SequenceEqual(bytes))return token;
        Atomic(path,bytes,true);
        return token;
    }
    public static void Atomic(string path,byte[] bytes,bool image){
        string temp=path+"."+Guid.NewGuid().ToString("N")+".tmp";
        try{
            using(var f=new FileStream(temp,FileMode.CreateNew,FileAccess.Write,FileShare.None)){f.Write(bytes,0,bytes.Length);f.Flush(true);}
            if(image){
                var d=Covers.Read(temp,400);
                if(d.PixelHeight<60||d.PixelWidth<60)throw new InvalidDataException();
            }
            if(File.Exists(path))File.Replace(temp,path,null);else File.Move(temp,path);
        }finally{if(File.Exists(temp))File.Delete(temp);}
    }
}
public sealed class StoreClient {
    static readonly HttpClient Client=CreateClient();
    static HttpClient CreateClient(){
        // The inbox Framework compiler can otherwise default to legacy protocols.
        ServicePointManager.SecurityProtocol=SecurityProtocolType.Tls12;
        var http=new HttpClient(new HttpClientHandler{UseCookies=false,AllowAutoRedirect=false,UseDefaultCredentials=false,AutomaticDecompression=DecompressionMethods.GZip|DecompressionMethods.Deflate});
        http.DefaultRequestHeaders.UserAgent.ParseAdd("PlayLogAgent/0.3 (+https://github.com/Darkspace-As/PlayLog)");
        http.Timeout=TimeSpan.FromSeconds(14);
        return http;
    }
    public static bool ArtworkUrl(string url,string id){
        Uri u;
        if(!ReadFields.Id(id)||!Uri.TryCreate(url,UriKind.Absolute,out u)||u.Scheme!="https"||!u.IsDefaultPort||u.UserInfo!=""||u.Fragment!=""||
           !Regex.IsMatch(u.Host,@"^(shared|cdn)(\.(akamai|fastly|cloudflare))?\.steamstatic\.com$"))return false;
        return Regex.IsMatch(u.AbsolutePath,@"^/(store_item_assets/)?steam/apps/"+id+@"/([0-9a-fA-F]{20,80}/)?(header|library_600x900)(_[a-zA-Z0-9-]+)?\.jpg$");
    }
    static long blocked;
    internal static async Task<byte[]> Download(string url,int max,CancellationToken token){
        if(Interlocked.Read(ref blocked)>ReadFields.Now)throw new IOException("服务限流，请稍后重试。");
        using(var timeout=CancellationTokenSource.CreateLinkedTokenSource(token)){
            timeout.CancelAfter(14000);
            using(var response=await Client.GetAsync(url,HttpCompletionOption.ResponseHeadersRead,timeout.Token).ConfigureAwait(false)){
                if((int)response.StatusCode==429){
                    var wait=response.Headers.RetryAfter;
                    long delay=wait!=null&&wait.Delta.HasValue?(long)wait.Delta.Value.TotalSeconds:600;
                    if(wait!=null&&wait.Date.HasValue)delay=(long)(wait.Date.Value-DateTimeOffset.UtcNow).TotalSeconds;
                    Interlocked.Exchange(ref blocked,ReadFields.Now+Math.Max(600,delay));
                }
                if(response.StatusCode!=HttpStatusCode.OK||response.Content.Headers.ContentLength>max)throw new IOException("服务未返回有效资料。");
                using(var input=await response.Content.ReadAsStreamAsync().ConfigureAwait(false))
                using(var output=new MemoryStream()){
                    byte[] buf=new byte[16384];int n;
                    while((n=await input.ReadAsync(buf,0,buf.Length,timeout.Token).ConfigureAwait(false))>0){
                        if(output.Length+n>max)throw new InvalidDataException();
                        output.Write(buf,0,n);
                    }
                    return output.ToArray();
                }
            }
        }
    }
    readonly Func<string,int,CancellationToken,Task<byte[]>> fetch;
    public StoreClient(Func<string,int,CancellationToken,Task<byte[]>> get=null){fetch=get??Download;}
    async Task<object> Json(string url,CancellationToken token){
        token.ThrowIfCancellationRequested();
        return ReadFields.Json(await fetch(url,2097152,token).ConfigureAwait(false));
    }
    static string Join(object data,string field,string inner=null){
        return string.Join("、",ReadFields.ArrayOf(ReadFields.Field(data,field)).Select(x=>inner==null?ReadFields.Clean(x):ReadFields.Str(x,inner)).Where(x=>x!="").Distinct().Take(8));
    }
    public static string Key(string word){
        return Regex.Replace((word??"").Replace("™","").Replace("®","").Normalize(NormalizationForm.FormKC),@"\s+"," ").Trim().ToLowerInvariant();
    }
    public static bool SafeName(string word){
        return !string.IsNullOrWhiteSpace(word)&&word.Length<=120&&!Regex.IsMatch(word,@"[\\/@\p{Cc}]|^[A-Za-z]:|\.exe$|^(game|main|client|start|launcher|shipping|win64|unknown|test|demo)$",RegexOptions.IgnoreCase);
    }
    static string ProductTitle(Item game){
        // Consult only the product resource of an already registered executable.
        var found=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach(var path in game.Paths.Take(8)){
            try{
                string exe=Libraries.Clean(path);if(exe==""||!File.Exists(exe))continue;
                var title=System.Diagnostics.FileVersionInfo.GetVersionInfo(exe).ProductName;
                if(SafeName(title)&&!Regex.IsMatch(title,@"(Microsoft|Windows|Unreal Engine|Unity Player|Epic Games Launcher|Steam Client|^UE[45]|^Default)",RegexOptions.IgnoreCase))found.Add(title.Trim());
            }catch(IOException){}catch(UnauthorizedAccessException){}catch(System.ComponentModel.Win32Exception){}
        }
        return found.Count==1?found.Single():"";
    }
    public async Task<List<Listing>> Find(string word,CancellationToken token){
        if(!SafeName(word))return new List<Listing>();
        string lang=ReadFields.Han(word)?"schinese&cc=cn":"english&cc=us";
        var reply=await Json("https://store.steampowered.com/api/storesearch/?term="+Uri.EscapeDataString(word)+"&l="+lang,token).ConfigureAwait(false);
        return ReadFields.ArrayOf(ReadFields.Field(reply,"items")).Where(x=>ReadFields.Str(x,"type")=="app").Select(x=>
            new Listing{Id=ReadFields.Int(x,"id").ToString(CultureInfo.InvariantCulture),Name=ReadFields.Str(x,"name")}).Where(x=>x.Name!=""&&ReadFields.Id(x.Id)).GroupBy(x=>x.Id).Select(x=>x.First()).Take(10).ToList();
    }
    async Task Chinese(StoreRecord info,CancellationToken token){
        const string site="https://www.wikidata.org/w/api.php?";
        var data=ReadFields.Field(await Json(site+"action=query&list=search&srsearch=haswbstatement%3AP1733%3D"+info.App+"&format=json&srlimit=2&srnamespace=0",token).ConfigureAwait(false),"query");
        if(ReadFields.Int(ReadFields.Field(data,"searchinfo"),"totalhits")!=1)return;
        string q=ReadFields.Str(ReadFields.ArrayOf(ReadFields.Field(data,"search")).Single(),"title");
        if(!Regex.IsMatch(q,"^Q[1-9][0-9]{0,14}$"))return;
        var reply=await Json(site+"action=wbgetentities&ids="+q+"&props=labels&languages=zh-hans%7Czh-cn%7Czh&format=json",token).ConfigureAwait(false);
        var entity=ReadFields.Field(ReadFields.Field(reply,"entities"),q);
        var labels=ReadFields.Field(entity,"labels");
        foreach(var lang in new[]{"zh-hans","zh-cn","zh"}){
            var s=ReadFields.Str(ReadFields.Field(labels,lang),"value");
            if(ReadFields.Han(s)){info.Chinese=s;info.Wiki=q;return;}
        }
    }
    public async Task<StoreRecord> Resolve(Item g,string pin,bool names,StoreRecord prior,CancellationToken token){
        string basis=ReadFields.Id(g.SteamId)?"Steam":ReadFields.Id(pin)?"指定编号":"名称候选";
        string id=basis=="Steam"?g.SteamId:basis=="指定编号"?pin:"";
        var info=new StoreRecord{Basis=basis,Next=ReadFields.Now+86400};
        if(id==""){
            if(!names||!SafeName(g.Title))throw new InvalidOperationException("没有可查询的已授权名称。");
            info.Search=g.Title;
            string word=g.Title;
            // A registered executable often uses the unspaced product name.
            if(!word.Contains(" "))word=Regex.Replace(word,@"(?<=[a-z])(?=[A-Z])"," ");
            info.Choices=await Find(word,token).ConfigureAwait(false);
            var exact=info.Choices.Where(x=>Key(x.Name)==Key(g.Title)||Key(x.Name)==Key(word)).ToList();
            if(exact.Count==0&&g.Source=="Local"){
                string product=ProductTitle(g);
                if(Key(product).Length>2&&Key(product)!=Key(word)){
                    var more=await Find(product,token).ConfigureAwait(false);
                    exact=more.Where(x=>Key(x.Name)==Key(product)).ToList();
                    info.Choices=more.Concat(info.Choices).GroupBy(x=>x.Id).Select(x=>x.First()).Take(10).ToList();
                    if(exact.Count==1)info.Basis="程序产品名匹配";
                }
            }
            if(exact.Count!=1||Key(g.Title).Length<2){
                info.Warning=info.Choices.Count==0?"无精确匹配，可指定商品编号。":"请选择对应的游戏。";
                return info;
            }
            id=exact[0].Id;if(info.Basis=="名称候选")info.Basis="同名匹配";
        }
        if(prior.At>0&&basis=="名称候选"&&prior.App!=id){
            info.Warning="与上次的匹配不同，请重新选择。";return info;
        }
        info.App=id;
        var root=await Json("https://store.steampowered.com/api/appdetails?appids="+id+"&l=schinese&cc=cn",token).ConfigureAwait(false);
        var reply=ReadFields.Field(root,id);var data=ReadFields.Field(reply,"data");
        if(!object.Equals(ReadFields.Field(reply,"success"),true)||ReadFields.Int(data,"steam_appid").ToString(CultureInfo.InvariantCulture)!=id||ReadFields.Str(data,"type")!="game")
            throw new InvalidDataException("商店编号不符或不是游戏。");
        info.Name=ReadFields.Str(data,"name");
        if(info.Name=="")throw new InvalidDataException();
        info.About=ReadFields.Str(data,"short_description",1500);
        info.Studio=Join(data,"developers");info.Publisher=Join(data,"publishers");info.Genres=Join(data,"genres","description");
        info.Released=ReadFields.Str(ReadFields.Field(data,"release_date"),"date");
        long count=ReadFields.Int(ReadFields.Field(data,"achievements"),"total");
        if(count>0&&count<=100000)info.Total=(int)count;
        if(!ReadFields.Han(info.Name))try{await Chinese(info,token).ConfigureAwait(false);}catch{token.ThrowIfCancellationRequested();}
        if(prior.App==id){
            if(info.About=="")info.About=prior.About;
            if(info.Studio=="")info.Studio=prior.Studio;
            if(info.Publisher=="")info.Publisher=prior.Publisher;
            if(info.Genres=="")info.Genres=prior.Genres;
            if(info.Released=="")info.Released=prior.Released;
        }
        if(prior.App==id&&info.Chinese==""&&!ReadFields.Han(info.Name)){info.Chinese=prior.Chinese;info.Wiki=prior.Wiki;}
        string header=ReadFields.Str(data,"header_image",1024);
        string art="https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/"+id+"/library_600x900.jpg";
        foreach(var url in new[]{art,header}.Distinct()){
            if(!ArtworkUrl(url,id))continue;
            token.ThrowIfCancellationRequested();
            try{
                var jpg=await fetch(url,4194304,token).ConfigureAwait(false);
                token.ThrowIfCancellationRequested();
                if(url==art)info.Cover=LocalExtras.SaveArt(g.Id,jpg);else info.Banner=LocalExtras.SaveArt(g.Id,jpg);
            }catch{token.ThrowIfCancellationRequested();}
        }
        if(info.Cover==""&&prior.App==id)info.Cover=prior.Cover;
        if(info.Banner==""&&prior.App==id)info.Banner=prior.Banner;
        info.At=ReadFields.Now;
        if(LocalExtras.Art(g.Id,info)=="")info.Warning=info.Banner!=""?"仅有商店横图，竖版封面暂不可用。":"文字已更新，封面暂不可用。";
        info.Next=info.At+(info.Warning==""?7:1)*86400;
        return info;
    }
}
