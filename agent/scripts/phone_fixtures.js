// Exercise the unmodified phone-side protocol module without a device or a network.
const assert = require('node:assert/strict');
const core = require('../../ios/AgentExchangeCore.js');
const hash = v => require('node:crypto').createHash('sha256').update(v).digest('hex');
const files = JSON.parse(require('node:fs').readFileSync(0, 'utf8'));
function merge(ledger, label) {
    const raw = files[label];
    const json = typeof raw === 'string';
    const v = json ? core.previewEnvelope(raw, hash) : null;
    const args = json ? [v.manifest, v.records, v.digest] : raw;
    return core.plan(ledger ? JSON.stringify(ledger) : '', ...args, hash, json ? 'json' : 'zip');
}
function inspect(l, v2) {
    const d = Object.values(l.devices)[0];
    const rows = key => Object.values(d[key]).map(x => x.row);
    assert.equal(rows('games').length, 2);
    assert.equal(rows('sessions').length, 2);
    assert.equal(rows('sessions').reduce((sum, s) => sum+s.observed_run_ms, 0), 91001);
    assert.equal(rows('media_events').length, 2);
    assert.equal(rows('save_versions').length, 2);
    assert.equal(rows('steam_details')[0].developers[0], 'Demo Studio');
    if (v2) {
        const profiles = rows('achievements');
        assert.equal(new Set(profiles.map(s => s.profile_id)).size, 2);
        assert.equal(profiles.find(s => s.complete).earned, 0);
        const partial = profiles.find(s => !s.complete);
        assert.equal(partial.earned, 2);
        assert.equal(partial.entries[3].state, 'unknown');
    } else assert.equal(d.achievements, undefined);
}
for (const ext of ['.json', '.zip']) {
    const load = (l, name) => merge(l, name + ext).ledger;
    for (const v of ['v1','v2']) {
        assert.throws(() => load(null, v+'-delta'));
        let l = load(null, v+'-full');
        l = load(l, v+'-delta');
        assert.ok(merge(l, v+'-delta'+ext).preview.duplicate);
        inspect(l, v==='v2');
    }
    assert.equal(merge(null, 'v2-one-game'+ext).preview.games, 1);
    inspect(load(load(load(null,'v2-current'),'v2-full'),'v1-full'),true);
}
inspect(merge(merge(null,'ready-full').ledger,'ready-delta').ledger,false);
console.log('PASS v1/v2 full and incremental ZIP/JSON, device and store IDs, two profiles, selection, replay, stale, ready');
