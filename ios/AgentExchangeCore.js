/* Agent v1 portable verifier and merge planner. Shared pure JS, executed by
 * JavaScriptCore in iOS and Node in regression tests. All file I/O and SHA-256
 * are supplied by the native adapter; no network, HTML, eval or external code. */
(function (root) {
  "use strict";
  const MAX = 100000, LIM = 2147483648, JSON_LIMIT = 33554432;
  const fail = (msg) => { throw new Error(msg); };
  const check = (ok, msg) => { if (!ok) fail(msg); };
  const uuid = v => typeof v === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v);
  const hash = v => typeof v === "string" && /^[0-9a-f]{64}$/.test(v);
  const num = (v, max = Number.MAX_SAFE_INTEGER) => Number.isSafeInteger(v) && v >= 0 && v <= max;
  const str = (v, max = 2000) => {
    if (typeof v !== "string" || !v.trim() || v.length>max || /[\x00-\x1f\x7f-\x9f]/.test(v)) return false;
    let n=0;
    for(const c of v) {const u=c.codePointAt(0);if(u>=0xd800&&u<=0xdfff)return false;n+=u<128?1:u<2048?2:u<65536?3:4;}
    return n<=max;
  };
  const opt = (v, f) => v === null || f(v);
  const keys = (o, fields) => o && typeof o === "object" && !Array.isArray(o) && Object.keys(o).length === fields.length && fields.every(k => Object.prototype.hasOwnProperty.call(o,k));
  const arr = (v, max = MAX) => Array.isArray(v) && v.length <= max;
  const date = (s, v) => (s.from_unix === null || v >= s.from_unix) && (s.to_unix === null || v < s.to_unix);
  const gameIn = (s, id) => !s.game_ids.length || s.game_ids.includes(id);
  const canonical = (o, fields) => JSON.stringify(Object.fromEntries(fields.map(k => [k,o[k]])));
  const compact = raw => {
    const v = JSON.parse(raw);
    // Producer's compact UTF-8 JSON; reject duplicate keys and non-canonical
    // escaping/numbers; JS numbers must remain exact (safe integers).
    check(JSON.stringify(v) === raw, "JSON 非标准紧凑格式或包含重复字段");
    return v;
  };
  const selKeys = ["game_ids","from_unix","to_unix","sessions","media","saves","history","thumbnails","media_files","save_files"];
  const manifestKeys = ["format","schema_version","package_id","device_id","snapshot_at_unix","kind","scope_sha256","selection","from_cursor","through_cursor","files"];
  const fileKeys = ["path","sha256","size"];
  const allowedPath = p => {
    if (p === "records.json") return true;
    if (typeof p !== "string") return false;
    const a=p.split("/");
    return a.length===3 && uuid(a[1]) && ((a[0]==="objects" && hash(a[2])) ||
      (a[0]==="thumbnails" && a[2].endsWith(".jpg") && hash(a[2].slice(0,-4))));
  };
  function manifest(raw, sha) {
    const m=compact(raw), s=m.selection;
    check([1,2].includes(m.schema_version),"请升级 PlayLog 或改用 PC 导出的 v1 兼容包");
    check(keys(m,manifestKeys) && m.format==="playlog.agent.exchange" && [1,2].includes(m.schema_version) &&
      uuid(m.device_id) && uuid(m.package_id) && num(m.snapshot_at_unix) && num(m.through_cursor) &&
      opt(m.from_cursor,v=>num(v,m.through_cursor)) && m.kind===(m.from_cursor===null?"full":"delta"),"不支持的包格式、身份或游标");
    check(keys(s,selKeys) && arr(s.game_ids,1024) && s.game_ids.every((v,i,a)=>uuid(v) && (!i || a[i-1]<v)) &&
      opt(s.from_unix,num) && opt(s.to_unix,num) && (s.from_unix===null || s.to_unix===null || s.from_unix<s.to_unix) &&
      selKeys.slice(3).every(k=>typeof s[k]==="boolean") &&
      ((!s.thumbnails&&!s.media_files)||s.media) && (!s.save_files||s.saves),"导出选择范围不合法");
    const scope=sha(canonical(s,selKeys));
    check((m.schema_version===2?sha("v2:"+scope):scope)===m.scope_sha256,"范围摘要不匹配");
    check(arr(m.files,19999) && m.files.length>0 && m.files.every((f,i,a)=>keys(f,fileKeys)&&allowedPath(f.path)&&hash(f.sha256)&&num(f.size,1073741824)&&f.size>0&&(!i||a[i-1].path<f.path)) &&
      m.files.reduce((n,x)=>n+x.size,0)<=LIM-2*JSON_LIMIT && m.files.some(f=>f.path==="records.json"&&f.size<=JSON_LIMIT),"文件清单无效");
    const v={...m,package_id:"",selection:Object.fromEntries(selKeys.map(k=>[k,s[k]])),files:m.files.map(f=>Object.fromEntries(fileKeys.map(k=>[k,f[k]])))};
    let hex=sha(canonical(v,manifestKeys)).slice(0,32).split("");
    hex[12]="8";hex[16]=((parseInt(hex[16],16)&3)|8).toString(16);
    hex=hex.join("");
    check([hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join("-")===m.package_id,"包 ID 摘要不匹配");
    return m;
  }
  const fields={
    games:["id","title","platform","enabled"],
    installations:["id","game_id","profile_id"],
    profiles:["id","provider"],
    products:["provider","product_id","profile_id","game_id"],
    sessions:["id","game_id","installation_id","start_ms","end_ms","observed_run_ms","foreground_observed_ms","foreground_known_ms","end_reason"],
    assets:["id","game_id","kind","sha256","bytes","created_at","file_ext","installation_id","profile_id","session_id","object","thumbnail"],
    media_events:["id","game_id","asset_id","captured_at","time_source","observed_at"],
    save_versions:["id","game_id","source_id","profile_id","installation_id","created_at","file_count","total_bytes","files"],
    steam_history:["game_id","profile_id","app_id","cumulative_minutes","last_played_unix","observed_at"],
    steam_builds:["game_id","app_id","build_id","last_updated_unix","observed_at"],
    steam_shortcuts:["game_id","profile_id","shortcut_id","shortcut_game_id","title","last_played_unix","observed_at"],
    steam_details:["game_id","app_id","title","developers","publishers","genres","release_date","header_image","store_page","source","observed_at"],
    legacy:["id","game_id","kind","title","platform","product_id","profile_id","start_unix","end_unix","cumulative_minutes","revision","imported_at"]
  };
  const baseCategories=Object.keys(fields);
  fields.achievements=["game_id","product_id","profile_id","source","observed_at","read_at","earned","total","complete","entries"];
  const medalFields=["id","name","description","hidden","state","unlocked_at","progress","observed_at"];
  const groups=v=>v===2?[...baseCategories,"achievements"]:baseCategories;
  const stored=v=>groups(Object.prototype.hasOwnProperty.call(v,"achievements")?2:1);
  const entriesCount=d=>(d.achievements??[]).reduce((n,r)=>n+r.entries.length,0);
  function validateMedals(m,d){
    const products=new Set(d.products.filter(x=>x.provider==="Steam").map(x=>x.game_id+":"+x.product_id));
    for(const r of d.achievements??[]){
      check(uuid(r.game_id)&&uuid(r.profile_id)&&str(r.product_id,10)&&/^[1-9][0-9]*$/.test(r.product_id)&&Number(r.product_id)<=4294967295&&
        products.has(r.game_id+":"+r.product_id)&&["cache","server"].includes(r.source)&&num(r.read_at,253402300799)&&r.read_at>0&&
        r.read_at<=(m.snapshot_at_unix??253402300799)&&date(m.selection,r.read_at)&&num(r.observed_at,r.read_at+86400)&&
        num(r.total,100000)&&num(r.earned,r.total)&&typeof r.complete==="boolean"&&arr(r.entries,20000),"成就档案身份、范围或时间无效");
      const ids=new Set(),safe=(v,n)=>str(v,n)&&!v.includes("\\")&&!v.includes("://");
      for(const e of r.entries){
        check(keys(e,medalFields)&&safe(e.id,160)&&!/[\/;:<>"\u200b-\u200f]/.test(e.id)&&!/^\d{15,}$/.test(e.id)&&!ids.has(e.id)&&safe(e.name,640)&&
          (e.description===""||safe(e.description,4096))&&typeof e.hidden==="boolean"&&["unknown","locked","unlocked"].includes(e.state)&&
          num(e.observed_at,r.read_at+86400)&&opt(e.unlocked_at,x=>e.state==="unlocked"&&num(x,r.read_at+86400)&&x>0)&&
          (e.progress===""||e.state==="locked"&&typeof e.progress==="string"&&/^[0-9., /]{1,64}$/.test(e.progress)),"成就定义或个人状态无效");
        ids.add(e.id);
      }
      check(!r.complete||(r.entries.length===r.total&&r.entries.every(e=>e.state!=="unknown")&&r.entries.filter(e=>e.state==="unlocked").length===r.earned),"成就完整度与明细不符");
    }
  }
  function mergeSheet(old,next){
    const byId=new Map(old.entries.map(e=>[e.id,e]));
    for(const e of next.entries){
      const prior=byId.get(e.id);
      if(!prior||prior.state==="unknown"||e.state!=="unknown"&&e.observed_at>=prior.observed_at)byId.set(e.id,e);
    }
    const entries=[...byId.values()];
    const complete=next.complete&&entries.length===next.total&&entries.filter(e=>e.state==="unlocked").length===next.earned;
    return {...next,complete,entries};
  }
  const keyOf=(k,r)=>JSON.stringify(k==="achievements"?[r.game_id,r.product_id,r.profile_id]:k==="products"?[r.provider,r.profile_id,r.product_id]:
    k==="steam_history"?[r.profile_id,r.app_id]:k==="steam_shortcuts"?[r.profile_id,r.shortcut_id]:
    k==="steam_builds"||k==="steam_details"?[r.app_id]:[r.id]);
  const media = a => ["screenshot","recording","artwork"].includes(a.kind);
  const saves = a => ["save","config"].includes(a.kind);
  function records(m, raw, sha) {
    const d=compact(raw),s=m.selection,categories=groups(m.schema_version);
    check(sha(raw)===m.files.find(f=>f.path==="records.json").sha256,"记录摘要不匹配");
    check(keys(d,categories) && categories.every(k=>arr(d[k])&&d[k].every(r=>keys(r,fields[k]))) &&
      d.save_versions.every(v=>arr(v.files,2048)) && (d.achievements??[]).every(r=>arr(r.entries,20000)) &&
      entriesCount(d)+categories.reduce((n,k)=>n+d[k].length,0)+d.save_versions.reduce((n,v)=>n+v.files.length,0)<=MAX,"记录结构或数量不合法");
    for(const k of categories) check(new Set(d[k].map(r=>keyOf(k,r))).size===d[k].length,"重复记录 "+k);
    const map=k=>new Map(d[k].map(r=>[r.id,r]));
    const g=map("games"),i=map("installations"),p=map("profiles"),se=map("sessions"),a=map("assets"),f=new Map(m.files.map(x=>[x.path,x]));
    const game=id=>g.has(id),profile=id=>opt(id,x=>p.has(x)),inst=(id,gid)=>opt(id,x=>i.get(x)?.game_id===gid);
    const histGame=id=>id===null?s.game_ids.length===0:game(id);
    const dateOK=v=>num(v)&&date(s,v), u32=v=>num(v,4294967295), app=v=>u32(v)&&v>0;
    const used=new Set(["records.json"]);
    for(const r of d.games) check(uuid(r.id)&&gameIn(s,r.id)&&str(r.title)&&str(r.platform)&&typeof r.enabled==="boolean","游戏无效");
    check(s.game_ids.every(game),"缺少已选游戏");
    for(const r of d.profiles) check(uuid(r.id)&&str(r.provider),"档案身份无效");
    for(const r of d.installations) check(uuid(r.id)&&game(r.game_id)&&profile(r.profile_id),"安装身份无效");
    for(const r of d.products) check(game(r.game_id)&&str(r.provider)&&str(r.product_id,256)&&profile(r.profile_id),"商品身份无效");
    validateMedals(m,d);
    for(const r of d.sessions) check(s.sessions&&uuid(r.id)&&game(r.game_id)&&i.get(r.installation_id)?.game_id===r.game_id &&
      num(r.start_ms)&&num(r.end_ms)&&r.end_ms>=r.start_ms&&num(r.observed_run_ms)&&num(r.foreground_known_ms,r.observed_run_ms)&&
      num(r.foreground_observed_ms,r.foreground_known_ms)&&str(r.end_reason,128)&&dateOK(Math.floor(r.start_ms/1000)),"场次无效");
    for(const r of d.assets) {
      check(uuid(r.id)&&game(r.game_id)&&hash(r.sha256)&&num(r.bytes)&&r.bytes>0&&num(r.created_at)&&
        typeof r.file_ext==="string"&&/^[A-Za-z0-9]{0,16}$/.test(r.file_ext)&&profile(r.profile_id)&&inst(r.installation_id,r.game_id)&&
        (r.installation_id===null||i.get(r.installation_id).profile_id===null||i.get(r.installation_id).profile_id===r.profile_id)&&
        opt(r.session_id,x=>uuid(x)&&(!se.has(x)||(se.get(x).game_id===r.game_id&&se.get(x).installation_id===r.installation_id)))&&
        ((media(r)&&s.media)||(saves(r)&&s.saves)),"媒体或存档索引无效");
      if(r.object!==null) {
        check((media(r)?s.media_files:s.save_files)&&r.object==="objects/"+r.game_id+"/"+r.sha256&&f.get(r.object)?.sha256===r.sha256&&f.get(r.object)?.size===r.bytes,"原件引用无效");
        used.add(r.object);
      }
      if(r.thumbnail!==null) {
        check(s.thumbnails&&r.kind==="screenshot"&&r.thumbnail==="thumbnails/"+r.game_id+"/"+r.sha256+".jpg"&&f.has(r.thumbnail)&&f.get(r.thumbnail).size<=524288,"缩略图引用无效");
        used.add(r.thumbnail);
      }
    }
    for(const r of d.media_events) check(s.media&&uuid(r.id)&&a.has(r.asset_id)&&media(a.get(r.asset_id))&&a.get(r.asset_id).game_id===r.game_id&&
      opt(r.captured_at,num)&&["file_modified","steam_index"].includes(r.time_source)&&dateOK(r.observed_at),"媒体事件无效");
    const saveAssets=new Set();
    for(const v of d.save_versions) {
      check(s.saves&&uuid(v.id)&&uuid(v.source_id)&&game(v.game_id)&&profile(v.profile_id)&&inst(v.installation_id,v.game_id)&&dateOK(v.created_at)&&
        v.file_count===v.files.length&&v.file_count>0&&num(v.total_bytes)&&new Set(v.files.map(x=>x.id)).size===v.files.length,"存档版本无效");
      let total=0;
      for(const x of v.files) {
        const asset=a.get(x.asset_id);
        check(keys(x,["id","asset_id"])&&uuid(x.id)&&asset&&saves(asset)&&asset.game_id===v.game_id&&asset.profile_id===v.profile_id&&asset.installation_id===v.installation_id,"存档文件引用无效");
        saveAssets.add(x.asset_id);total+=asset.bytes;
      }
      check(total===v.total_bytes,"存档大小不匹配");
    }
    check(d.assets.every(x=>!saves(x)||saveAssets.has(x.id))&&used.size===m.files.length,"存在未引用的存档或包文件");
    check(s.history||categories.slice(8).every(k=>d[k].length===0),"未选定历史类别");
    for(const x of d.steam_history) check(histGame(x.game_id)&&p.has(x.profile_id)&&app(x.app_id)&&opt(x.cumulative_minutes,num)&&opt(x.last_played_unix,num)&&num(x.observed_at)&&dateOK(x.last_played_unix??x.observed_at),"Steam 累计历史无效");
    for(const x of d.steam_builds) check(histGame(x.game_id)&&app(x.app_id)&&opt(x.build_id,num)&&opt(x.last_updated_unix,num)&&num(x.observed_at)&&dateOK(x.last_updated_unix??x.observed_at),"Steam 构建历史无效");
    for(const x of d.steam_shortcuts) check(histGame(x.game_id)&&p.has(x.profile_id)&&u32(x.shortcut_id)&&
      x.shortcut_game_id===String((BigInt(x.shortcut_id)<<32n)|0x02000000n)&&str(x.title)&&opt(x.last_played_unix,num)&&num(x.observed_at)&&dateOK(x.last_played_unix??x.observed_at),"快捷方式历史无效");
    for(const x of d.steam_details) check(histGame(x.game_id)&&app(x.app_id)&&str(x.title,512)&&
      [x.developers,x.publishers,x.genres].every(y=>arr(y,64)&&y.every(z=>str(z,256)))&&opt(x.release_date,y=>str(y,128))&&
      x.store_page==="https://store.steampowered.com/app/"+x.app_id+"/"&&x.source==="user_supplied_steam_store_response_unverified"&&
      opt(x.header_image,y=>typeof y==="string"&&new RegExp("^https://(?:shared\\.(?:akamai|fastly)\\.steamstatic\\.com|cdn\\.(?:akamai|cloudflare|fastly)\\.steamstatic\\.com|shared\\.steamstatic\\.com)/(?:store_item_assets/)?steam/apps/"+x.app_id+"/[^%\\\\@?#]+\\.(?:jpg|jpeg|png|webp)$","i").test(y))&&dateOK(x.observed_at),"商店资料无效");
    for(const x of d.legacy) check(str(x.id,80)&&/^[A-Za-z0-9-]+$/.test(x.id)&&histGame(x.game_id)&&str(x.title)&&str(x.platform)&&opt(x.product_id,y=>str(y,256))&&profile(x.profile_id)&&
      num(x.revision)&&num(x.imported_at)&&opt(x.start_unix,num)&&opt(x.end_unix,num)&&opt(x.cumulative_minutes,num)&&
      (x.kind==="session"?x.start_unix!==null&&x.end_unix!==null&&x.end_unix>=x.start_unix&&x.cumulative_minutes===null:x.kind==="library"&&x.start_unix===null&&x.end_unix===null)&&dateOK(x.start_unix??x.imported_at),"旧历史无效");
    return d;
  }
  // package-preview writes a pretty serde_json::Value, whose keys may
  // be sorted. Canonicalize to the Rust struct order before comparing SHA.
  // Only records-only envelopes are importable; a preview cannot stand in
  // for absent binary payloads.
  function previewEnvelope(raw,sha) {
    if(raw.charCodeAt(0)===0xfeff)raw=raw.slice(1); // UTF-8 BOM from some shells
    let compressed="",quoted=false,escaped=false,start=0;
    // Strip JSON whitespace outside strings without accepting duplicate
    // properties, non-canonical numbers or arbitrary escape encodings.
    for(let i=0;i<raw.length;i++) {
      const c=raw[i];
      if(quoted) {
        if(escaped)escaped=false;else if(c==="\\")escaped=true;else if(c==='"')quoted=false;
      } else if(c==='"')quoted=true;
      else if(c===" "||c==="\n"||c==="\r"||c==="\t") {compressed+=raw.slice(start,i);start=i+1;}
    }
    compressed+=raw.slice(start);
    const envelope=compact(compressed);
    check(keys(envelope,["manifest","records"]),"不是 Agent JSON 预览");
    const m=envelope.manifest,d=envelope.records,categories=groups(m?.schema_version);
    check(keys(m,manifestKeys)&&keys(m.selection,selKeys)&&arr(m.files,19999)&&m.files.length===1&&keys(m.files[0],fileKeys)&&m.files[0].path==="records.json","包含原文件的 Agent 预览必须导出 ZIP");
    check(keys(d,categories)&&categories.every(k=>arr(d[k])&&d[k].every(x=>keys(x,fields[k]))),"Agent JSON 记录结构异常");
    const canonicalRecord={};
    for(const k of categories) canonicalRecord[k]=d[k].map(x=>{
      const r=Object.fromEntries(fields[k].map(f=>[f,x[f]]));
      if(k==="achievements"){
        check(arr(r.entries,20000)&&r.entries.every(e=>keys(e,medalFields)),"成就明细结构异常");
        r.entries=r.entries.map(e=>Object.fromEntries(medalFields.map(key=>[key,e[key]])));
      }
      if(k==="save_versions"){
        check(arr(r.files,2048)&&r.files.every(f=>keys(f,["id","asset_id"])),"存档文件结构异常");
        r.files=r.files.map(f=>({id:f.id,asset_id:f.asset_id}));
      }
      return r;
    });
    const mText=canonical({...m,selection:Object.fromEntries(selKeys.map(k=>[k,m.selection[k]])),files:m.files.map(f=>Object.fromEntries(fileKeys.map(k=>[k,f[k]])))},manifestKeys);
    const rText=JSON.stringify(canonicalRecord);
    const validated=manifest(mText,sha);
    records(validated,rText,sha);
    return {manifest:mText,records:rText,digest:sha(mText+"\n"+rText)};
  }
  const empty=()=>({version:1,receipts:{},cursors:{},devices:{},projected:{}});
  // No local user rows or account state are touched. One persistent atomic
  // ledger update, immutable source records; mutable metadata follows cursor.
  function plan(ledgerRaw,mRaw,rRaw,digest,sha,transport="zip") {
    const l=ledgerRaw?JSON.parse(ledgerRaw):empty(),m=manifest(mRaw,sha),d=records(m,rRaw,sha);
    check(l.version===1&&hash(digest)&&["zip","json"].includes(transport),"本地 Agent 索引或包摘要无效");
    check(transport!=="json"||(m.files.length===1&&digest===sha(mRaw+"\n"+rRaw)),"纯 JSON 包必须为已验证的索引");
    const categories=groups(m.schema_version);
    const receiptKey=transport==="zip"?"sha256":"json_sha256";
    const pk=m.device_id+":"+m.package_id, sk=m.device_id+":"+m.scope_sha256, previous=l.cursors[sk];
    const existing=l.receipts[pk];
    if(existing) {
      check(!existing[receiptKey]||existing[receiptKey]===digest,"同一包 ID 的 ZIP 内容不同，已保留原件");
      existing[receiptKey]=digest;
      return {ledger:l,preview:{duplicate:true,added:0,updated:0,older:0,games:d.games.length,sessions:d.sessions.length,media:d.assets.filter(media).length,saves:d.save_versions.length,achievements:entriesCount(d),history:baseCategories.slice(8).reduce((n,k)=>n+d[k].length,0),files:m.files.length-1}};
    }
    check(m.kind==="full"||(previous!==undefined&&m.from_cursor<=previous),"增量包缺少前序，请先导入此前的包或全量包");
    const dev=l.devices[m.device_id]??Object.fromEntries(categories.map(k=>[k,{}]));
    if(m.schema_version===2&&!dev.achievements)dev.achievements={};
    const immutable=new Set(["sessions","media_events","save_versions"]);
    let added=0,updated=0,older=0;
    const refs=new Map(m.files.map(x=>[x.path,x]));
    for(const k of categories) for(const row of d[k]) {
      const key=keyOf(k,row),old=dev[k][key];
      const value=k==="assets"?{...row,object:row.object?refs.get(row.object).sha256:null,thumbnail:row.thumbnail?refs.get(row.thumbnail).sha256:null}:row;
      let next=value;
      if(old) {
        if(k==="achievements"){
          const prior=old.row;
          if(prior.observed_at>row.observed_at||prior.observed_at===row.observed_at&&prior.read_at>row.read_at){older++;continue;}
          if(prior.observed_at===row.observed_at&&prior.read_at===row.read_at)
            check(JSON.stringify(prior)===JSON.stringify(row),"同一成就快照发生冲突");
          next=mergeSheet(prior,row);
        } else if(k==="assets") {
          const plain=x=>{const q={...x};delete q.object;delete q.thumbnail;return q;};
          check(JSON.stringify(plain(old.row))===JSON.stringify(plain(value)),"资源索引冲突，保留已接收版本");
          check(!old.row.object||!value.object||old.row.object===value.object,"原件冲突");
          check(!old.row.thumbnail||!value.thumbnail||old.row.thumbnail===value.thumbnail,"缩略图冲突");
          next={...value,object:value.object??old.row.object,thumbnail:value.thumbnail??old.row.thumbnail};
        } else if(JSON.stringify(old.row)!==JSON.stringify(value)) {
          check(!immutable.has(k),"同一来源记录内容冲突，保留已接收版本");
          if(old.cursor>m.through_cursor){older++;continue;}
          check(old.cursor!==m.through_cursor,"同一游标的记录内容冲突");
        }
        if(JSON.stringify(old.row)!==JSON.stringify(next)) updated++;
        dev[k][key]={cursor:Math.max(old.cursor,m.through_cursor),row:next};
      } else {dev[k][key]={cursor:m.through_cursor,row:next};added++;}
    }
    l.devices[m.device_id]=dev;l.cursors[sk]=Math.max(previous??0,m.through_cursor);
    l.receipts[pk]={[receiptKey]:digest,cursor:m.through_cursor,scope:m.scope_sha256};
    check(Object.keys(l.receipts).length<=10000&&Object.values(l.devices).reduce((n,v)=>n+stored(v).reduce((s,k)=>s+Object.keys(v[k]).length,0)+Object.values(v.achievements??{}).reduce((s,i)=>s+i.row.entries.length,0),0)<=MAX,"本地 Agent 档案已达记录上限");
    return {ledger:l,preview:{duplicate:false,added,updated,older,games:d.games.length,sessions:d.sessions.length,media:d.assets.filter(media).length,saves:d.save_versions.length,achievements:entriesCount(d),history:baseCategories.slice(8).reduce((n,k)=>n+d[k].length,0),files:m.files.length-1}};
  }
  // A vault backup is an aggregate ledger, not a producer exchange package.
  // Validate its complete structure and references before empty-vault restore.
  // The outer native adapter checks the actual file hashes and sizes.
  function validateBackup(raw,objectRaw,sha) {
    const l=compact(raw), objects=JSON.parse(objectRaw);
    const dict=v=>v!==null&&typeof v==="object"&&!Array.isArray(v);
    check(keys(l,["version","receipts","cursors","devices","projected"])&&l.version===1&&
      [l.receipts,l.cursors,l.devices,l.projected].every(dict)&&Object.keys(l.projected).length===0,
      "备份索引结构无效");
    check(arr(objects,20000),"备份对象列表无效");
    const sizes=new Map();
    for(const item of objects) {
      check(keys(item,["digest","bytes"])&&hash(item.digest)&&num(item.bytes,1073741824)&&item.bytes>0&&!sizes.has(item.digest),"备份对象无效");
      sizes.set(item.digest,item.bytes);
    }
    const receipts=Object.entries(l.receipts), scopes=new Map(), revisions=new Map();
    check(receipts.length>0&&receipts.length<=10000,"备份回执数量无效");
    for(const [id,r] of receipts) {
      const p=id.split(":");
      check(p.length===2&&p.every(uuid)&&Object.prototype.hasOwnProperty.call(l.devices,p[0])&&dict(r)&&
        Object.keys(r).every(k=>["sha256","json_sha256","cursor","scope"].includes(k))&&
        hash(r.scope)&&num(r.cursor)&&
        (hash(r.sha256)||hash(r.json_sha256))&&
        (!Object.prototype.hasOwnProperty.call(r,"sha256")||hash(r.sha256))&&(!Object.prototype.hasOwnProperty.call(r,"json_sha256")||hash(r.json_sha256)),
        "备份回执身份无效");
      const scope=p[0]+":"+r.scope;
      scopes.set(scope,Math.max(scopes.get(scope)??0,r.cursor));
      if(!revisions.has(p[0]))revisions.set(p[0],new Set());
      revisions.get(p[0]).add(r.cursor);
    }
    check(Object.keys(l.cursors).length===scopes.size&&Object.entries(l.cursors).every(([k,v])=>scopes.has(k)&&num(v)&&v===scopes.get(k)),"备份游标与回执不一致");
    const used=new Set();
    let count=0;
    for(const [id,dev] of Object.entries(l.devices)) {
      const categories=stored(dev);
      check(uuid(id)&&revisions.has(id)&&keys(dev,categories)&&categories.every(k=>dict(dev[k])),"备份设备索引无效");
      const d={};
      for(const k of categories) {
        d[k]=[];
        for(const [key,item] of Object.entries(dev[k])) {
          check(++count<=MAX&&keys(item,["cursor","row"])&&num(item.cursor)&&revisions.get(id).has(item.cursor)&&
            keys(item.row,fields[k])&&key===keyOf(k,item.row),"备份记录身份或游标无效");
          const row={...item.row};
          if(k==="achievements")check(arr(row.entries,20000)&&(count+=row.entries.length)<=MAX,"备份成就过多");
          if(k==="assets") {
            if(row.object!==null) {
              check(hash(row.object)&&row.object===row.sha256&&sizes.get(row.object)===row.bytes,"备份原件引用无效");
              used.add(row.object);
            }
            if(row.thumbnail!==null) {
              check(row.kind==="screenshot"&&hash(row.thumbnail)&&sizes.has(row.thumbnail)&&sizes.get(row.thumbnail)<=524288,"备份缩略图引用无效");
              used.add(row.thumbnail);
            }
            // Different accepted packages can have different thumbnail bytes
            // for the same source hash. Validate digest references above, then
            // reuse the exchange metadata validator without virtual paths.
            row.object=null;row.thumbnail=null;
          }
          d[k].push(row);
        }
      }
      const recordRaw=JSON.stringify(d);
      records({schema_version:dev.achievements?2:1,selection:{game_ids:[],from_unix:null,to_unix:null,sessions:true,media:true,saves:true,history:true,
        thumbnails:false,media_files:false,save_files:false},files:[{path:"records.json",sha256:sha(recordRaw)}]},recordRaw,sha);
    }
    check(used.size===sizes.size,"备份含未引用对象");
    return true;
  }
  const api={manifest,records,plan,previewEnvelope,empty,allowedPath,validateBackup};
  if(typeof module!=="undefined"&&module.exports)module.exports=api;
  else root.AgentExchangeCore=api;
})(this);
