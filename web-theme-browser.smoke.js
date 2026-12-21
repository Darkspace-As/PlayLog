// Optional real-browser smoke (Playwright + system Chromium), testing local UI only.
// Run against an isolated static server: python -m http.server 8788 --bind 127.0.0.1 --directory web
// PLAYLOG_TEST_URL=http://127.0.0.1:8788 node web-theme-browser.smoke.js
const assert=require('node:assert/strict')
const {chromium}=require('playwright')
const origin=new URL(process.env.PLAYLOG_TEST_URL||'http://127.0.0.1:8788').origin
assert(['127.0.0.1','localhost','[::1]'].includes(new URL(origin).hostname),'Use an isolated loopback static server, never a real deployment')
const layouts=['journal','arena','focus','stream','cinema','studio']
const time=Math.floor(Date.now()/1000)
const data=Object.fromEntries(['山脊远行','星海旅途','静夜回声'].map((title,i)=>['demo'+i,{id:'demo'+i,title,platform:['Steam','Epic','GOG'][i],appId:String(10+i),device:'Fixture PC',start:time-(i+1)*90000,end:time-(i+1)*90000+5400,rev:0,note:'浏览器测试'}]))
const saved=JSON.stringify({data,queue:{},cursor:0})
// Separate isolated browser context for the real Web Locks and storage path.
async function runContention(browser){
 const context=await browser.newContext({viewport:{width:390,height:844},serviceWorkers:'block'})
 try{
  await context.route('**/*',route=>route.request().url().startsWith(origin+'/')?route.continue():route.abort())
  const first=await context.newPage(),second=await context.newPage(),errors=[]
  for(const page of [first,second])page.on('pageerror',error=>errors.push(error.message))
  await first.goto(origin+'/')
  await first.locator('#emptyAdd').waitFor()
  assert(await first.evaluate(()=>typeof navigator.locks?.request==='function'),'Web Locks unavailable; cannot validate exclusive mode')
  await first.locator('nav [data-tab="1"]').click()
  assert.equal(await first.getByText('游戏库还是空的').isVisible(),true)
  await first.locator('nav [data-tab="0"]').click()
  await second.goto(origin+'/')
  await second.getByRole('heading',{name:'此页面已暂停'}).waitFor()
  assert.equal(await second.locator('#add').isDisabled(),true)
  assert.equal(await second.locator('nav').isVisible(),false)
  await first.locator('#emptyAdd').click()
  await first.locator('dialog input[name="title"]').fill('Browser lock fixture')
  await first.locator('dialog button.primary').click()
  await first.locator('.sessionRow').filter({hasText:'Browser lock fixture'}).waitFor()
  const saved=await first.evaluate(()=>localStorage.playlogLocal)
  assert.equal(Object.values(JSON.parse(saved).data).length,1)
  assert.equal(await second.evaluate(()=>localStorage.playlogLocal),saved)
  await first.close()
  await second.waitForFunction(async()=>!(await navigator.locks.query()).held.some(lock=>lock.name==='playlog-archive-writer-v1'))
  await second.locator('#reloadWriter').click()
  await second.locator('.sessionRow').filter({hasText:'Browser lock fixture'}).waitFor()
  assert.equal(await second.locator('#add').isEnabled(),true)
  assert.equal(await second.evaluate(()=>localStorage.playlogLocal),saved)
  assert.deepEqual(errors,[])
  console.log('PASS: real two-page Web Locks, empty-state recording and handoff')
 }finally{await context.close()}
}
async function run(){
 const browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH||'/usr/bin/chromium',headless:true,args:['--no-sandbox']})
 try{
  for(const width of [320,390,1120]){
   const context=await browser.newContext({viewport:{width,height:860},colorScheme:'light',serviceWorkers:'block'})
   await context.route('**/*',route=>route.request().url().startsWith(origin+'/')?route.continue():route.abort())
   await context.addInitScript(value=>{
    if(!localStorage.playlogScoped){
     localStorage.playlogScoped='1'
     localStorage.playlogLocal=value
    }
   },saved)
   const page=await context.newPage()
   const failures=[];page.on('pageerror',error=>failures.push(error.message))
   const root=page.locator('html')
   async function nav(tab){await page.locator('nav [data-tab="'+tab+'"]').click()}
   async function settings(){await nav(3);await page.locator('[data-profile-pane="appearance"]').click();assert.equal(await page.locator('nav').isVisible(),false)}
   async function noOverflow(label){
    const size=await page.evaluate(()=>({width:window.innerWidth,scroll:document.documentElement.scrollWidth}))
    assert(size.scroll<=size.width+1,label+' '+JSON.stringify(size))
   }
   await page.goto(origin+'/');await page.locator('nav [data-tab="3"]').waitFor()
   await settings()
   assert.equal(await page.locator('[data-theme-layout]').count(),6)
   assert.equal(await page.locator('[data-theme-color]').count(),8)
   for(const layout of layouts){
    await page.locator('[data-theme-layout="'+layout+'"]').click()
    assert.equal(await root.getAttribute('data-layout'),layout)
    assert.equal(await page.locator('[data-theme-layout="'+layout+'"]').getAttribute('aria-pressed'),'true')
    await noOverflow(width+' '+layout+' settings')
    await page.locator('[data-profile-pane="home"]').click()
    await nav(0)
    assert.equal(await page.locator('.dashboardMetrics').count(),['arena','studio'].includes(layout)?1:0)
    assert.equal(await page.locator('.streamDate').count()>0,layout==='stream')
    assert.equal(await page.locator('.sessionRow').count(),3)
    await noOverflow(width+' '+layout+' today')
    if(layout==='studio'&&width>=1000)assert.equal(await page.locator('nav').evaluate(n=>getComputedStyle(n).flexDirection),'column')
    await nav(1)
    assert.equal(await page.locator('.tiles').count(),['journal','cinema'].includes(layout)?1:0)
    await noOverflow(width+' '+layout+' library')
    // Check rendered visibility, not just HTML hidden attributes.
    await page.locator('#q').fill('  GOG  ')
    assert.equal(await page.locator('#shelfResults [data-game]:visible').count(),1)
    assert.equal(await page.locator('#shelfResultCount').innerText(),'1 / 3 款')
    await page.locator('#clearShelfSearch').click()
    assert.equal(await page.locator('#shelfResults [data-game]:visible').count(),3)
    await page.locator('#shelfPlatform').selectOption('GOG')
    await page.locator('#q').fill('missing result')
    assert.equal(await page.locator('#shelfResults [data-game]:visible').count(),0)
    assert.equal(await page.locator('#shelfNoResults').isVisible(),true)
    await noOverflow(width+' '+layout+' empty search')
    await page.locator('#clearShelfFilters').click()
    assert.equal(await page.locator('#shelfResults [data-game]:visible').count(),3)
    assert.equal(await page.locator('#shelfPlatform').inputValue(),'')
    assert.equal(await page.locator('#shelfNoResults').isVisible(),false)
    await page.locator('[data-game]').first().click()
    assert.equal(await page.locator('nav').isVisible(),false)
    assert.equal(await page.locator('.gameDetailMetrics').count(),1)
    await noOverflow(width+' '+layout+' game detail')
    await page.locator('#personalSummary').click()
    await page.locator('#personalForm textarea[name="note"]').fill('Unsaved browser fixture')
    await noOverflow(width+' '+layout+' profile form')
    page.once('dialog',dialog=>dialog.dismiss())
    await page.locator('main [data-tab="1"]').click()
    assert.equal(await page.locator('#personalForm textarea[name="note"]').inputValue(),'Unsaved browser fixture')
    page.once('dialog',dialog=>dialog.accept())
    await page.locator('main [data-tab="1"]').click()
    assert.equal(await page.locator('nav').isVisible(),true)
    await settings()
   }
   await page.locator('[data-theme-mode="dark"]').click()
   await page.locator('[data-theme-color="jade"]').click()
   await page.locator('[data-theme-glass]').uncheck()
   assert.equal(await root.getAttribute('data-appearance'),'dark')
   assert.equal(await root.getAttribute('data-palette'),'jade')
   assert.equal(await root.getAttribute('data-glass'),'off')
   await page.locator('[data-profile-pane="home"]').click()
   await nav(1)
   await page.locator('#toggleShelf').click()
   assert.equal(await page.locator('.tiles').count(),1)
   await settings()
   await page.locator('[data-theme-layout="focus"]').click()
   await page.locator('[data-profile-pane="home"]').click()
   await nav(1)
   assert.equal(await page.locator('.tiles').count(),1,'explicit override respected')
   await settings();await page.locator('[data-theme-shelf]').click()
   await page.locator('[data-profile-pane="home"]').click();await nav(1)
   assert.equal(await page.locator('.shelfList').count(),1,'restore layout default')
   await page.reload()
   await page.locator('nav [data-tab="1"]').waitFor()
   assert.equal(await root.getAttribute('data-layout'),'focus')
   assert.equal(await root.getAttribute('data-appearance'),'dark')
   assert.equal(await root.getAttribute('data-palette'),'jade')
   assert.equal(await root.getAttribute('data-glass'),'off')
   assert.equal(await page.evaluate(()=>localStorage.playlogLocal),saved,'appearance must not mutate records')
   assert.deepEqual(failures,[])
   await context.close()
   console.log('PASS: '+width+'px, six layouts, shelf preference, navigation, persistence and record isolation')
  }
  await runContention(browser)
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1})
