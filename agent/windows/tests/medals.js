const assert=require('node:assert/strict');
const core=require('../../../ios/AgentExchangeCore.js');
const sha=t=>require('node:crypto').createHash('sha256').update(t).digest('hex');
const packets=JSON.parse(require('node:fs').readFileSync(0,'utf8'));
function pack(x){
  if(typeof x!=="string")return x;
  const v=core.previewEnvelope(x,sha);
  return [v.manifest,v.records,v.digest];
}
function apply(l,k){
  const [m,r,h]=pack(packets[k]);
  return core.plan(l?JSON.stringify(l):'',m,r,h,sha,k.endsWith('json')?'json':'zip');
}
assert.throws(()=>apply(null,'delta.json'));
const a=apply(null,'full.zip');
assert.equal(a.preview.achievements,10);
assert.ok(apply(a.ledger,'full.zip').preview.duplicate);
const delta=apply(a.ledger,'delta.json');
assert.ok(apply(delta.ledger,'delta.json').preview.duplicate);
const late=apply(delta.ledger,'older.json');
const versions=apply(late.ledger,'compat.zip');
const sheets=l=>Object.values(Object.values(l.devices)[0].achievements).map(x=>x.row);
const results=sheets(versions.ledger);
assert.equal(results.length,3);
assert.equal(results.filter(s=>s.product_id==='42').length,2);
const main=results.find(s=>s.earned===2);
assert.equal(main.entries.find(m=>m.id==='B').state,'unlocked');
assert.equal(main.entries.find(m=>m.id==='E').state,'unknown');
assert.equal(main.entries.find(m=>m.id==='D').hidden,true);
assert.equal(results.find(s=>s.product_id==='43').total,0);
const stale=apply(apply(null,'latest.zip').ledger,'older.json');
assert.ok(stale.preview.older>0);
assert.equal(Math.max(...sheets(stale.ledger).map(x=>x.earned)),2);
assert.ok(core.validateBackup(JSON.stringify(versions.ledger),"[]",sha));
if(process.env.PLAYLOG_TEST_LEDGER)require('node:fs').writeFileSync(process.env.PLAYLOG_TEST_LEDGER,JSON.stringify(versions.ledger));
main.entries[0].state='invalid';
assert.throws(()=>core.validateBackup(JSON.stringify(versions.ledger),"[]",sha));
const [m,r]=pack(packets['full.zip']);
assert.ok(!r.includes('101234')&&!r.includes('201234')&&!r.includes('same suffix'));
assert.throws(()=>core.records(JSON.parse(m),r+'x',sha));
console.log("PASS v2 Windows -> receiver, missing baseline, full ZIP, delta JSON, old after new, duplicate, v1, profiles and backup validator");
