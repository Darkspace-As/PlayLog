using System;
using System.IO;
using System.Text;
using System.Linq;
using System.Collections.Generic;

// Local metadata only. Decode requested installed app IDs, never execute commands or parse arguments.
// File layout reference https://github.com/xPaw/SteamAppInfo#appinfovdf
public sealed class SteamInfo {
    public string Type="",Title="",Developer="",Publisher="";
    public HashSet<string> Targets=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    public bool Game {get{return Type=="game"||Type=="demo";}}
    static void Require(bool ok){if(!ok)throw new InvalidDataException();}
    static string CString(BinaryReader reader,long end){
        var buffer=new List<byte>();
        while(reader.BaseStream.Position<end&&buffer.Count<65536){
            byte b=reader.ReadByte();if(b==0)return Encoding.UTF8.GetString(buffer.ToArray());
            buffer.Add(b);
        }
        throw new InvalidDataException();
    }
    static string[] Table(BinaryReader input,uint count,long end){
        Require(count<=500000&&end<=input.BaseStream.Length&&end-input.BaseStream.Position<=32*1024*1024);
        var table=new string[count];
        for(int i=0;i<table.Length;i++)table[i]=CString(input,end);
        return table;
    }
    static SteamInfo Entry(BinaryReader reader,long end,string[] table){
        var result=new SteamInfo();var parts=new List<string>();
        Require(end-reader.BaseStream.Position<=8*1024*1024);
        int fields=0;
        while(reader.BaseStream.Position<end){
            Require(++fields<150000);
            byte code=reader.ReadByte();
            if(code==8||code==11){
                if(parts.Count==0)break;
                parts.RemoveAt(parts.Count-1);continue;
            }
            string key;
            if(table==null)key=CString(reader,end);
            else{uint index=reader.ReadUInt32();Require(index<table.Length);key=table[index];}
            key=key.ToLowerInvariant();
            if(code==0){Require(parts.Count<48);parts.Add(key);continue;}
            if(code!=1){
                if(code==7||code==10)reader.ReadUInt64();
                else if(code==2||code==3||code==4||code==6)reader.ReadUInt32();
                else throw new InvalidDataException();
                continue;
            }
            string value=CString(reader,end).Trim();
            if(value.Length>512||value.Any(char.IsControl)||parts.Count==0)continue;
            string section=parts[parts.Count-1];
            if(section=="common"&&key=="type")result.Type=value.ToLowerInvariant();
            if(section=="name_localized"&&key=="schinese")result.Title=value;
            if(section=="extended"&&key=="developer")result.Developer=value;
            if(section=="extended"&&key=="publisher")result.Publisher=value;
            if(key=="executable"&&parts.Count>=3&&parts[parts.Count-2]=="launch"&&parts[parts.Count-3]=="config"&&value.EndsWith(".exe",StringComparison.OrdinalIgnoreCase))
                result.Targets.Add(value);
        }
        Require(parts.Count==0&&reader.BaseStream.Position==end);
        return result;
    }
    static void Parse(BinaryReader input,HashSet<string> requested,Dictionary<string,SteamInfo> result){
        var stream=input.BaseStream;
        uint header=input.ReadUInt32(),version=header&255;
        Require((header>>8)==0x075644&&version>=39&&version<=42&&stream.Length<=1073741824);
        input.ReadUInt32();
        long end=stream.Length;string[] keys=null;
        if(version==42){
            input.ReadUInt32();input.ReadUInt32();
            uint count=input.ReadUInt32();long indexEnd=44L+input.ReadUInt32();
            uint strings=input.ReadUInt32();long data=indexEnd+input.ReadUInt32();
            Require(count<=100000&&indexEnd<=data&&data+input.ReadUInt32()<=end);
            stream.Position=indexEnd;
            keys=Table(input,strings,data);
            stream.Position=44;
            for(int i=0;i<count;i++){
                string id=input.ReadUInt32().ToString();
                long start=data+input.ReadUInt32(),stop=start+input.ReadUInt32();
                long next=stream.Position+4+input.ReadUInt32();
                Require(next<=indexEnd&&stop<=end&&start+20<=stop);
                if(requested.Contains(id)){
                    stream.Position=start+20;
                    result[id]=Entry(input,stop,keys);
                }
                stream.Position=next;
            }
            return;
        }
        if(version==41){
            end=input.ReadInt64();Require(end>=16&&end<=stream.Length-4);
            stream.Position=end;keys=Table(input,input.ReadUInt32(),stream.Length);stream.Position=16;
        }
        for(int i=0;i<500000&&stream.Position<end;i++){
            uint id=input.ReadUInt32();if(id==0)break;
            long size=input.ReadUInt32(),next=stream.Position+size,skip=version>=40?60:40;
            Require(next<=end&&size>=skip);
            if(requested.Contains(id.ToString())){
                stream.Position+=skip;result[id.ToString()]=Entry(input,next,keys);
            }
            stream.Position=next;
        }
    }
    public static Dictionary<string,SteamInfo> Load(string root,IEnumerable<string> products,Catalog catalog){
        var result=new Dictionary<string,SteamInfo>();
        var wanted=new HashSet<string>(products);
        if(wanted.Count==0)return result;
        string cache=Libraries.Folder(Path.Combine(root,"appcache"));
        if(cache=="")return result;
        var files=new List<string>();
        string shards=Libraries.Folder(Path.Combine(cache,"appinfo"));
        if(shards!="")try{files.AddRange(Directory.EnumerateFiles(shards,"appinfo_??.vdf").Take(256));}catch{catalog.Warn("无法读取 Steam 分片缓存");}
        if(files.Count==0)files.Add(Path.Combine(cache,"appinfo.vdf"));
        foreach(string path in files){
            if(Libraries.Clean(path)=="")continue;
            try{
                using(var file=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete))
                using(var input=new BinaryReader(file))Parse(input,wanted,result);
            }catch{catalog.Warn("部分 Steam 缓存不可读，改用安装清单和游戏目录");}
        }
        return result;
    }
}
