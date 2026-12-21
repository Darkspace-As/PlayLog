// Optional real-browser smoke (Playwright + system Chromium), testing local UI only.
// Run against an isolated static server: python -m http.server 8788 --bind 127.0.0.1 --directory web
// PLAYLOG_TEST_URL=http://127.0.0.1:8788 node web-theme-browser.smoke.js
const assert=require('node:assert/strict')
const {chromium}=require('playwright')
const origin=process.env.PLAYLOG_TEST_URL||'http://127.0.0.1:8788'
const layouts=['journal','arena','focus','stream','cinema','studio']
const time=Math.floor(Date.now()/1000)
const data=Object.fromEntries(['山脊远行','星海旅途','静夜回声'].map((title,i)=>['demo'+i,{id:'demo'+i,title,platform:['Steam','Epic','GOG'][i],appId:String(10+i),device:'Fixture PC',start:time-(i+1)*90000,end:time-(i+1)*90000+5400,rev:0,note:'浏览器测试'}]))
const saved=JSON.stringify({data,queue:{},cursor:0})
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
    await page.locator('[data-game]').first().click()
    assert.equal(await page.locator('nav').isVisible(),false)
    await page.locator('main [data-tab="1"]').click()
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
   assert.equal(await root.getAttribute('data-layout'),'focus')
   assert.equal(await root.getAttribute('data-appearance'),'dark')
   assert.equal(await root.getAttribute('data-palette'),'jade')
   assert.equal(await root.getAttribute('data-glass'),'off')
   assert.equal(await page.evaluate(()=>localStorage.playlogLocal),saved,'appearance must not mutate records')
   assert.deepEqual(failures,[])
   await context.close()
   console.log('PASS: '+width+'px, six layouts, shelf preference, navigation, persistence and record isolation')
  }
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1})
