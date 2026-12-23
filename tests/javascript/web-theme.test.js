// Pure presentation and interaction regressions. The optional real-browser
// smoke lives in web-theme-browser.smoke.js.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict')
const main={innerHTML:''},nav={innerHTML:'',hidden:false},editor={},sync={}
const root={dataset:{},style:{values:{},setProperty(k,v){this.values[k]=v}}}
const handlers={}
const context=vm.createContext({
 document:{documentElement:root,querySelector:s=>({main,nav,'#editor':editor,'#sync':sync,'dialog':{}}[s]||null),
 querySelectorAll:()=>[],addEventListener:(type,fn)=>{(handlers[type]??=[]).push(fn)}},
 localStorage:{},sessionStorage:{},navigator:{},window:{addEventListener:()=>{}},setInterval:()=>{},scrollTo:()=>{},
 alert:m=>{throw Error(m)},confirm:()=>true,crypto:{randomUUID:()=>'fixture'},console
})
const run=source=>vm.runInContext(source,context)
run("function playlogIcon(){return ''}")
for(const file of ['theme','identity','stats','core','sync','personal','profile','pages','app'])run(fs.readFileSync('web/'+file+'.js','utf8'))
const layouts=['journal','arena','focus','stream','cinema','studio']
assert.deepEqual(Array.from(run('Object.keys(playlogLayouts)')),layouts)
assert.equal(run('Object.keys(playlogThemes).length'),8)
const set=(kind,value)=>{
 const dataset={[kind]:value}
 handlers.click[0]({target:{closest:()=>({dataset,hasAttribute:attr=>attr==='data-theme-shelf'&&kind==='themeShelf'})}})
}
const stamp=Math.floor(Date.now()/1000)-86400
run(`state.data={a:{id:'a',title:'Fixture A',platform:'Steam',appId:'12',device:'PC',start:${stamp},end:${stamp+3600},rev:0},b:{id:'b',title:'Fixture B',platform:'Epic',appId:'34',device:'PC',start:${stamp-86400},end:${stamp-82800},rev:0}}
tab=3;profilePane='appearance';draw()`)
const before=run('JSON.stringify(state)')
for(const layout of layouts){
 set('themeLayout',layout)
 assert.equal(root.dataset.layout,layout)
 assert(main.innerHTML.includes('data-theme-layout="'+layout+'" aria-pressed="true"'))
 assert.equal(nav.hidden,true)
 assert.equal(run('shelfGrid'),['journal','cinema'].includes(layout))
 run("tab=0;profilePane='';draw()")
 assert.equal(main.innerHTML.includes('dashboardMetrics'),['arena','studio'].includes(layout))
 assert.equal(main.innerHTML.includes('streamDate'),layout==='stream')
 assert(main.innerHTML.includes('Fixture A'))
 assert.equal(nav.hidden,false)
 run("tab=1;draw()")
 assert.equal(main.innerHTML.includes('class="tiles"'),['journal','cinema'].includes(layout))
 assert(main.innerHTML.includes('Fixture B'))
 run("tab=3;profilePane='appearance';draw()")
}
set('themeMode','dark');set('themeColor','rose')
handlers.change[0]({target:{hasAttribute:a=>a==='data-theme-glass',checked:false}})
assert.equal(root.dataset.appearance,'dark')
assert.equal(root.dataset.palette,'rose')
assert.equal(root.dataset.glass,'off')
assert(root.style.values['--accent-dark'])
run("localStorage.shelfGrid='grid';shelfGrid=true")
set('themeLayout','focus');assert.equal(run('shelfGrid'),true)
set('themeShelf','');assert.equal(run('shelfGrid'),false)
assert.equal(run('JSON.stringify(state)'),before)
set('themeLayout','invalid');assert.equal(root.dataset.layout,'focus')
run("localStorage.plThemeLayout='bad';localStorage.plThemeMode='bad';localStorage.plThemeColor='bad';applyAppearance()")
assert.equal(root.dataset.layout,'arena')
assert.equal(root.dataset.appearance,'system')
assert.equal(root.dataset.palette,'sea')
const css=fs.readFileSync('web/style.css','utf8')
for(const layout of layouts.filter(x=>x!=='journal'))assert(css.includes('[data-layout='+layout+']'))
assert(css.includes('nav[hidden]{display:none!important}'))
assert(css.includes('prefers-reduced-transparency'))
console.log('Six layouts, appearance controls, library override, secondary navigation, invalid preference fallback and archive integrity passed')
