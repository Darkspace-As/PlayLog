const {test}=require("node:test");
const assert=require("node:assert/strict"),crypto=require("node:crypto"),fs=require("node:fs"),path=require("node:path"),zlib=require("node:zlib");
const core=require("../../ios/AgentExchangeCore.js");
const sha=x=>crypto.createHash("sha256").update(x).digest("hex");
function fixture(label){
  const root=path.join(__dirname,"../../ios-tests");
  const zip=Buffer.from(JSON.parse(fs.readFileSync(path.join(root,"agent-"+label+".zip.json"),"utf8")).base64,"base64");
  const marker=JSON.parse(fs.readFileSync(path.join(root,"agent-"+label+".ready.json"),"utf8"));
  assert.equal(sha(zip),marker.sha256);assert.equal(zip.length,marker.bytes);
  const central=zip.readUInt32LE(zip.length-6),n=zip.readUInt16LE(zip.length-12);
  const files={};let p=central;
  for(let i=0;i<n;i++){
    const nameLen=zip.readUInt16LE(p+28),extra=zip.readUInt16LE(p+30),comment=zip.readUInt16LE(p+32);
    const name=zip.subarray(p+46,p+46+nameLen).toString(),local=zip.readUInt32LE(p+42);
    const start=local+30+zip.readUInt16LE(local+26)+zip.readUInt16LE(local+28);
    const raw=zip.subarray(start,start+zip.readUInt32LE(p+20));
    files[name]=zip.readUInt16LE(p+10)===8?zlib.inflateRawSync(raw):raw;
    p+=46+nameLen+extra+comment;
  }
  const manifest=files["manifest.json"].toString(),records=files["records.json"].toString(),m=JSON.parse(manifest),r=JSON.parse(records);
  for(const f of m.files){assert.equal(sha(files[f.path]),f.sha256);assert.equal(files[f.path].length,f.size);}
  return {manifest,records,m,r,sha:marker.sha256};
}
const full=fixture("full"),delta=fixture("delta");
function signed(m,r,{payloads=m.files.filter(x=>x.path!=="records.json")}={}){
  const records=JSON.stringify(r);
  m={...m,package_id:"",scope_sha256:sha(JSON.stringify(m.selection)),files:[...payloads,{path:"records.json",sha256:sha(records),size:Buffer.byteLength(records)}].sort((a,b)=>a.path<b.path?-1:a.path>b.path?1:0)};
  const hex=sha(JSON.stringify(m)).slice(0,32).split("");
  hex[12]="8";hex[16]=((parseInt(hex[16],16)&3)|8).toString(16);
  const h=hex.join("");m.package_id=[h.slice(0,8),h.slice(8,12),h.slice(12,16),h.slice(16,20),h.slice(20)].join("-");
  return {manifest:JSON.stringify(m),records,m,r,sha:sha(JSON.stringify(m)+records)};
}
const plan=(ledger,p)=>core.plan(ledger?JSON.stringify(ledger):"",p.manifest,p.records,p.sha,sha);
const device=l=>Object.values(l.devices)[0];
function afterFull(){return plan(null,full).ledger;}
test("actual Rust full and delta: exact PC milliseconds, screenshot thumbnail/save, no duplicate",()=>{
  const l=afterFull(),next=plan(l,delta).ledger,dev=device(next);
  assert.equal(Object.keys(dev.sessions).length,2);
  assert.equal(Object.values(dev.sessions).reduce((n,x)=>n+x.row.observed_run_ms,0),91001);
  assert.equal(Object.values(dev.assets).filter(x=>x.row.kind==="screenshot"&&x.row.object&&x.row.thumbnail).length,1);
  assert.equal(Object.keys(dev.save_versions).length,1);
  assert.ok(plan(next,full).preview.duplicate);assert.ok(plan(next,delta).preview.duplicate);
  assert.deepEqual(plan(next,delta).ledger,next);
});
test("incremental gap and duplicate ID with conflicting ZIP digest fail closed",()=>{
  assert.throws(()=>plan(null,delta),/增量包缺少前序/);
  assert.throws(()=>plan(afterFull(),{...full,sha:"0".repeat(64)}),/ZIP 内容不同/);
});
test("same records in different export scope do not double count; full never deletes",()=>{
  const r=structuredClone(full.r),m=structuredClone(full.m);
  m.selection.game_ids=[r.games[0].id];
  const l=plan(afterFull(),signed(m,r)).ledger;
  assert.equal(Object.keys(device(l).sessions).length,1);
  assert.equal(Object.keys(l.receipts).length,2);
  const later=plan(l,delta).ledger;
  assert.equal(Object.keys(device(later).sessions).length,2);
});
test("index-only then full asset enriches without duplicate; old index never drops payload",()=>{
  const r=structuredClone(full.r),m=structuredClone(full.m);
  m.selection.thumbnails=false;m.selection.media_files=false;m.selection.save_files=false;
  r.assets.forEach(x=>{x.object=null;x.thumbnail=null;});
  const index=signed(m,r,{payloads:[]});
  const initial=plan(null,index).ledger;
  assert.ok(Object.values(device(initial).assets).every(x=>x.row.object===null));
  const merged=plan(initial,full).ledger;
  assert.equal(Object.keys(device(merged).assets).length,r.assets.length);
  assert.ok(Object.values(device(merged).assets).every(x=>x.row.object));
  assert.deepEqual(plan(merged,index).ledger,merged);
});
test("mutable metadata uses device cursor and old scope cannot overwrite",()=>{
  const r=structuredClone(full.r),m=structuredClone(full.m);
  r.games[0].title="新版名称";m.through_cursor+=20;
  const newer=plan(null,signed(m,r)).ledger;
  const old=plan(newer,full);
  assert.equal(Object.values(device(old.ledger).games)[0].row.title,"新版名称");
  assert.ok(old.preview.older>0);
});
test("same immutable session different content rejected atomically",()=>{
  const original=afterFull(),r=structuredClone(full.r),m=structuredClone(full.m);
  r.sessions[0].observed_run_ms-=1;m.through_cursor++;
  assert.throws(()=>plan(original,signed(m,r)),/同一来源记录内容冲突/);
  assert.equal(Object.values(device(original).sessions)[0].row.observed_run_ms,60000);
});
test("malformed records, unsafe values, missing media references, unsupported versions",()=>{
  const mutations=[
    r=>{r.games[0].private_path="C:/private";},
    r=>{r.sessions.push(r.sessions[0]);},
    r=>{r.sessions[0].foreground_known_ms=r.sessions[0].observed_run_ms+1;},
    r=>{r.sessions[0].observed_run_ms=Number.MAX_SAFE_INTEGER+1;},
    r=>{r.assets[0].object="../../secret";},
    r=>{r.save_versions[0].file_count++;},
    r=>{r.media_events[0].asset_id="11111111-1111-4111-8111-111111111111";},
    r=>{r.games[0].title="\u0080";},
  ];
  for(const change of mutations){const r=structuredClone(full.r);change(r);assert.throws(()=>plan(null,signed(structuredClone(full.m),r)));}
  const m=structuredClone(full.m);m.schema_version=2;
  assert.throws(()=>plan(null,signed(m,full.r)));
  assert.throws(()=>plan(null,{...full,records:full.records.replace('"games":','"games":[],"games":')}));
  assert.throws(()=>plan(null,{...full,records:full.records.replace(full.r.games[0].title,"tampered")}),/摘要/);
  assert.throws(()=>core.manifest(full.manifest.replace('"scope_sha256":"','"scope_sha256":"0'),sha));
  assert.throws(()=>core.manifest(full.manifest.replace('"package_id":','"package_id":"duplicate","package_id":'),sha));
});
test("historical cumulative, build and exact long shortcut remain separate",()=>{
  const r=structuredClone(full.r),m=structuredClone(full.m),game=r.games[0].id,profile="33333333-2222-4333-8333-333333333333";
  r.profiles.push({id:profile,provider:"Steam"});
  r.steam_history.push({game_id:game,profile_id:profile,app_id:123,cumulative_minutes:900,last_played_unix:1700000000,observed_at:1700000000});
  r.steam_builds.push({game_id:game,app_id:123,build_id:77,last_updated_unix:null,observed_at:1700000000});
  r.steam_shortcuts.push({game_id:game,profile_id:profile,shortcut_id:4294967295,shortcut_game_id:String((4294967295n<<32n)|0x02000000n),title:"Shortcut",last_played_unix:null,observed_at:1700000000});
  r.steam_details.push({game_id:game,app_id:123,title:"Game",developers:["Dev"],publishers:["Pub"],genres:["Action"],release_date:null,header_image:"https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/123/header.jpg",store_page:"https://store.steampowered.com/app/123/",source:"user_supplied_steam_store_response_unverified",observed_at:1700000000});
  const l=plan(null,signed(m,r)).ledger;
  assert.equal(Object.keys(device(l).sessions).length,1);
  assert.equal(Object.values(device(l).steam_history)[0].row.cumulative_minutes,900);
  assert.equal(Object.values(device(l).steam_shortcuts)[0].row.shortcut_game_id,"18446744069448138752");
  r.steam_details[0].header_image="https://untrusted.example/header.jpg";
  assert.throws(()=>plan(null,signed(m,r)),/商店资料无效/);
});
test("real pretty Agent JSON preview and ZIP scope overlap are idempotent",()=>{
  const raw=fs.readFileSync(path.join(__dirname,"../../ios-tests/agent-metadata.json"),"utf8");
  const p=core.previewEnvelope(raw,sha);
  const a=core.plan("",p.manifest,p.records,p.digest,sha,"json");
  assert.equal(Object.keys(device(a.ledger).sessions).length,2);
  assert.ok(Object.values(device(a.ledger).assets).every(x=>x.row.object===null));
  const b=plan(a.ledger,full).ledger,c=plan(b,delta).ledger;
  assert.equal(Object.keys(device(c).sessions).length,2);
  assert.ok(Object.values(device(c).assets).every(x=>x.row.object));
  assert.ok(core.plan(JSON.stringify(c),p.manifest,p.records,p.digest,sha,"json").preview.duplicate);
  // Same canonical metadata package via both transports can be received once.
  const z=core.plan(JSON.stringify(a.ledger),p.manifest,p.records,"9".repeat(64),sha,"zip");
  assert.ok(z.preview.duplicate);
  assert.equal(Object.keys(z.ledger.receipts).length,1);
  assert.equal(z.ledger.receipts[Object.keys(z.ledger.receipts)[0]].sha256,"9".repeat(64));
  assert.throws(()=>core.plan(JSON.stringify(z.ledger),p.manifest,p.records,"8".repeat(64),sha,"zip"));
  assert.throws(()=>core.previewEnvelope(JSON.stringify({manifest:full.m,records:full.r}),sha),/必须导出 ZIP/);
  assert.throws(()=>core.previewEnvelope(raw.replace('"manifest":','"manifest":{},"manifest":'),sha));
});


test("vault backup validator accepts actual full, delta, metadata and mixed ledgers",()=>{
  const a=afterFull(),b=plan(a,delta).ledger;
  const raw=fs.readFileSync(path.join(__dirname,"../../ios-tests/agent-metadata.json"),"utf8");
  const p=core.previewEnvelope(raw,sha),meta=core.plan("",p.manifest,p.records,p.digest,sha,"json").ledger;
  const mixed=plan(meta,full).ledger;
  const objects=full.m.files.filter(f=>f.path!=="records.json").map(f=>({digest:f.sha256,bytes:f.size}));
  for(const [l,o] of [[a,objects],[b,objects],[meta,[]],[mixed,objects]]) {
    assert.equal(core.validateBackup(JSON.stringify(l),JSON.stringify(o),sha),true);
  }
  assert.ok(plan(b,delta).preview.duplicate);
});

test("vault backup validator rejects altered identities, cursors and object sets",()=>{
  const original=plan(afterFull(),delta).ledger;
  const objects=full.m.files.filter(f=>f.path!=="records.json").map(f=>({digest:f.sha256,bytes:f.size}));
  const mutations=[
    l=>l.version=2,
    l=>Object.values(l.receipts)[0].sha256="invalid",
    l=>l.cursors[Object.keys(l.cursors)[0]]++,
    l=>Object.values(device(l).sessions)[0].cursor=9999,
    l=>{let x=device(l).sessions,k=Object.keys(x)[0];x.fake=x[k];delete x[k];},
    l=>Object.values(device(l).sessions)[0].row.game_id="00000000-0000-0000-0000-000000000000",
    l=>Object.values(device(l).assets)[0].row.object="f".repeat(64),
    l=>Object.values(device(l).save_versions)[0].row.total_bytes++,
    l=>Object.values(device(l).games)[0].row.private_path="private",
    l=>l.projected.foo=true,
    l=>delete device(l).profiles,
    (l,o)=>o.pop(),
    (l,o)=>o.push(o[0]),
    (l,o)=>o[0].bytes++,
    (l,o)=>o.push({digest:"e".repeat(64),bytes:1})
  ];
  for(const change of mutations){
    const l=structuredClone(original),o=structuredClone(objects);
    change(l,o);
    assert.throws(()=>core.validateBackup(JSON.stringify(l),JSON.stringify(o),sha));
  }
});
