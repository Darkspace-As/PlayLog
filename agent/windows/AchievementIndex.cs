using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

// Definitions are shared by product. State is scoped to a game, product and opaque profile.
// Raw account numbers never leave this local file.
public sealed class MedalDefinition {
    public string Id,Name,Description,Icon,Source;
    public bool Hidden;
    public long Seen;
}
public sealed class MedalState {
    public string Id,State,Goal;
    public long When,Observed;
}
public sealed class MedalSnapshot {
    public string Game,Product,Profile,Account,Source;
    public long Seen,ReadAt;
    public int Total,Earned;
    public List<MedalState> Entries=new List<MedalState>();
}
public sealed class AchievementIndex {
    public static readonly string PathName=Path.Combine(Agent.Root,"desktop-achievements.json");
    static readonly object Sync=new object();
    public Dictionary<string,string> Profiles=new Dictionary<string,string>();
    public Dictionary<string,Dictionary<string,MedalDefinition>> Catalog=new Dictionary<string,Dictionary<string,MedalDefinition>>();
    public Dictionary<string,MedalSnapshot> Snapshots=new Dictionary<string,MedalSnapshot>();
    public static bool ValidId(string id){
        return !String.IsNullOrWhiteSpace(id)&&Encoding.UTF8.GetByteCount(id)<=160&&!id.Contains(";")&&!Regex.IsMatch(id,@"[\\/:<>""\p{C}]")&&!Regex.IsMatch(id,@"^\d{15,}$");
    }
    public static string Icon(string url){
        return Regex.IsMatch(url??"",@"^https://(?:cdn\.akamai\.steamstatic\.com|cdn\.cloudflare\.steamstatic\.com|shared\.fastly\.steamstatic\.com|steamcdn-a\.akamaihd\.net|steamcommunity-a\.akamaihd\.net|community\.fastly\.steamstatic\.com)/steamcommunity/public/images/apps/[0-9]+/[a-fA-F0-9]{40}\.(?:jpg|png)$")?url:"";
    }
    static JavaScriptSerializer Json(){return new JavaScriptSerializer{MaxJsonLength=64*1024*1024};}
    public static AchievementIndex Load(){
        lock(Sync){
            if(!File.Exists(PathName))return new AchievementIndex();
            var db=Json().Deserialize<AchievementIndex>(new UTF8Encoding(false,true).GetString(LocalExtras.Read(PathName,64*1024*1024)));
            if(db==null||db.Profiles==null||db.Snapshots==null||db.Catalog==null)throw new InvalidDataException("成就索引损坏，保留原文件。");
            return db;
        }
    }
    public void Merge(string game,Score score){
        string account;
        if(!Profiles.TryGetValue(score.Profile,out account))Profiles[score.Profile]=account=Guid.NewGuid().ToString();
        string key=game+":"+score.Product+":"+account;
        MedalSnapshot old;
        Snapshots.TryGetValue(key,out old);
        if(old!=null&&old.Seen>score.Seen)return;
        Dictionary<string,MedalDefinition> defs;
        if(!Catalog.TryGetValue(score.Product,out defs))Catalog[score.Product]=defs=new Dictionary<string,MedalDefinition>();
        var snapshot=new MedalSnapshot{Game=game,Product=score.Product,Profile=account,Account=score.Account,
            Source=score.Source,Seen=score.Seen,ReadAt=score.ReadAt,Total=score.Total,Earned=score.Earned};
        var states=old==null?new Dictionary<string,MedalState>():old.Entries.ToDictionary(x=>x.Id);
        foreach(var m in score.Details){
            MedalDefinition def;
            if(!defs.TryGetValue(m.Id,out def)||def.Seen<=m.Observed){
                defs[m.Id]=new MedalDefinition{Id=m.Id,Name=def!=null&&m.Name==m.Id?def.Name:m.Name,
                    Description=m.Description==""&&def!=null?def.Description:m.Description,
                    Icon=m.Icon==""&&def!=null?def.Icon:m.Icon,Source=score.Source,Hidden=m.Hidden||(def!=null&&def.Hidden),Seen=m.Observed};
            }
            MedalState previous;
            states.TryGetValue(m.Id,out previous);
            if(previous!=null&&(m.Unknown||previous.Observed>m.Observed))continue;
            states[m.Id]=new MedalState{Id=m.Id,State=m.Unknown?"unknown":m.Unlocked?"unlocked":"locked",Goal=m.Goal,
                When=m.When==0&&m.Unlocked&&previous!=null?previous.When:m.When,Observed=m.Observed};
        }
        snapshot.Entries=states.Values.OrderBy(x=>x.Id,StringComparer.Ordinal).ToList();
        Snapshots[key]=snapshot;
    }
    public Score View(MedalSnapshot row){
        var states=row.Entries.ToDictionary(s=>s.Id);
        var result=new Score{Product=row.Product,Profile=row.Profile,Account=row.Account+"   /   "+row.Profile.Substring(0,6),
            Earned=row.Earned,Total=row.Total,Seen=row.Seen,ReadAt=row.ReadAt,Source=row.Source};
        foreach(var d in Catalog[row.Product].Values){
            MedalState s;states.TryGetValue(d.Id,out s);
            result.Details.Add(new Medal{Id=d.Id,Name=d.Name,Description=d.Description,Hidden=d.Hidden,Icon=d.Icon,
                Unknown=s==null||s.State=="unknown",Unlocked=s!=null&&s.State=="unlocked",Goal=s==null?"":s.Goal,
                When=s==null?0:s.When,Observed=s==null?0:s.Observed});
        }
        return result;
    }
    public static GameProgress SaveOfficial(Item game,Score score){
        lock(Sync){
            var db=Load();db.Merge(game.Id,score);
            var data=new GameProgress();
            foreach(var row in db.Snapshots.Values.Where(x=>x.Game==game.Id&&(game.SteamId==x.Product||game.SteamIds.Contains(x.Product))))data.Accounts.Add(db.View(row));
            LocalExtras.Atomic(PathName,Encoding.UTF8.GetBytes(Json().Serialize(db)),false);return data;
        }
    }
    public static void Update(Dictionary<string,GameProgress> found,List<Item> games,CancellationToken token){
        lock(Sync){
            var db=Load();bool write=false;
            var fresh=new HashSet<string>();
            foreach(var pair in found){
                foreach(var score in pair.Value.Accounts){token.ThrowIfCancellationRequested();db.Merge(pair.Key,score);write=true;fresh.Add(pair.Key);}
                pair.Value.Accounts.Clear();
            }
            var ids=games.ToDictionary(g=>g.Id);
            foreach(var row in db.Snapshots.Values){
                GameProgress dest;Item game;
                if(!found.TryGetValue(row.Game,out dest)||!ids.TryGetValue(row.Game,out game)||!(game.SteamId==row.Product||game.SteamIds.Contains(row.Product)))continue;
                if(!fresh.Contains(row.Game)&&dest.Note=="")dest.Note="本次没有新数据，显示已保存快照。";
                dest.Accounts.Add(db.View(row));
            }
            token.ThrowIfCancellationRequested();
            if(write)LocalExtras.Atomic(PathName,Encoding.UTF8.GetBytes(Json().Serialize(db)),false);
        }
    }
}
