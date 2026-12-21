// Appearance is device-local. Layout, color and transparency never change archive state.
const playlogThemes={
 sea:['海盐青','#087d80','#78dfd1','#122f40','#2b807d'],
 blue:['深海蓝','#245baf','#92bfff','#172a46','#3666a0'],
 violet:['暮色紫','#7853b4','#c9abff','#282244','#7455a9'],
 amber:['暖砂橙','#9a541a','#f6bf88','#38291d','#a56a43'],
 graphite:['石墨灰','#424951','#d1d6de','#242a32','#535f6b'],
 sky:['晴空蓝','#1269a7','#8bd3ff','#153049','#397aab'],
 jade:['翡翠绿','#176d4e','#80ddb2','#17352d','#327d5a'],
 rose:['绯红','#a32f54','#ffabc1','#402336','#945170']
}
const playlogLayouts={
 journal:{name:'游迹经典',description:'均衡卡片与悬浮导航',grid:true},
 arena:{name:'游戏聚合',description:'紧凑数据、横向封面、排行',grid:false},
 focus:{name:'静谧极简',description:'留白、纯净背景、轻量列表',grid:false},
 stream:{name:'时间信息流',description:'按日分组、连续足迹、平铺列表',grid:false},
 cinema:{name:'光影展厅',description:'大幅封面、沉浸展示',grid:true},
 studio:{name:'数据工作台',description:'整齐指标、细分数据与大屏导航',grid:false}
}
function appearance(){
 const mode=['system','light','dark'].includes(localStorage.plThemeMode)?localStorage.plThemeMode:'system'
 const color=Object.hasOwn(playlogThemes,localStorage.plThemeColor)?localStorage.plThemeColor:'sea'
 const layout=Object.hasOwn(playlogLayouts,localStorage.plThemeLayout)?localStorage.plThemeLayout:'arena'
 return {mode,color,layout,glass:localStorage.plThemeGlass!=='off'}
}
function layoutShelfGrid(){
 return localStorage.shelfGrid==='grid'?true:localStorage.shelfGrid==='list'?false:playlogLayouts[appearance().layout].grid
}
function applyAppearance(){
 const {mode,color,layout,glass}=appearance(),root=document.documentElement
 root.dataset.appearance=mode;root.dataset.palette=color;root.dataset.layout=layout;root.dataset.glass=glass?'on':'off'
 const [,light,dark,hero,glow]=playlogThemes[color]
 for(const [k,v] of Object.entries({'--accent-light':light,'--accent-dark':dark,'--hero-base':hero,'--hero-glow':glow}))root.style.setProperty(k,v)
}
function layoutMini(layout){
 // Meaningful miniature of the layout, no external artwork or logos.
 return '<div class="layoutMini mini-'+layout+'" aria-hidden="true"><div class="miniTop"><i></i><i></i></div><div class="miniBody"><div class="miniHero"><i></i><i></i><div>'+[2,4,3,6,4].map(n=>'<span style="--h:'+n*3+'px"></span>').join('')+'</div></div><div class="miniRows">'+[1,2,3].map(()=>'<div><i></i><span><b></b><b></b></span></div>').join('')+'</div></div><div class="miniNav"><i></i><i></i><i></i><i></i><i></i></div></div>'
}
function appearancePanel(){
 const a=appearance()
 return '<div class="prefBlock"><h2>界面风格</h2><div class="layoutChoices">'+Object.entries(playlogLayouts).map(([value,p])=>'<button type="button" class="layoutChoice" data-theme-layout="'+value+'" aria-pressed="'+(a.layout===value)+'">'+layoutMini(value)+'<strong>'+p.name+'</strong><small>'+p.description+'</small></button>').join('')+'</div></div><div class="prefBlock"><h2>显示模式</h2><div class="themeChoices">'+[['system','跟随系统'],['light','浅色'],['dark','深色']].map(([val,label])=>'<button data-theme-mode="'+val+'" aria-pressed="'+(a.mode===val)+'">'+label+'</button>').join('')+'</div></div><div class="prefBlock"><h2>主题配色</h2><div class="themeChoices themeColors">'+Object.entries(playlogThemes).map(([val,[label,light,dark]])=>'<button data-theme-color="'+val+'" aria-pressed="'+(a.color===val)+'"><span style="--swatch-light:'+light+';--swatch-dark:'+dark+'"></span>'+label+'</button>').join('')+'</div></div><div class="prefBlock appearanceOptions"><label class="togglePref"><span><strong>液态模糊</strong><small>顶部栏与底部导航使用半透明材质</small></span><input type="checkbox" data-theme-glass '+(a.glass?'checked':'')+'></label><button class="row" data-theme-shelf>游戏库布局 <small>'+(localStorage.shelfGrid==='list'?'固定列表':localStorage.shelfGrid==='grid'?'固定封面墙':'跟随风格')+' · 恢复跟随 ›</small></button></div><section class="hero themeExample"><small>预览 · 近七天</small><b>12h 30m</b><div class="bars">'+[25,48,20,64,42,28,50].map((h,i)=>'<span><i style="height:'+h+'px"></i>'+'一二三四五六日'[i]+'</span>').join('')+'</div></section>'
}
document.addEventListener('click',e=>{
 const b=e.target.closest('button[data-theme-mode],button[data-theme-color],button[data-theme-layout],button[data-theme-shelf]');if(!b)return
 const {themeMode,themeColor,themeLayout}=b.dataset
 if(['system','light','dark'].includes(themeMode))localStorage.plThemeMode=themeMode
 if(Object.hasOwn(playlogThemes,themeColor))localStorage.plThemeColor=themeColor
 if(Object.hasOwn(playlogLayouts,themeLayout))localStorage.plThemeLayout=themeLayout
 if(b.hasAttribute('data-theme-shelf'))delete localStorage.shelfGrid
 if(typeof shelfGrid!=='undefined')shelfGrid=layoutShelfGrid()
 applyAppearance()
 if(typeof draw==='function'){
  const field=themeMode?'mode':themeColor?'color':themeLayout?'layout':'shelf'
  const value=themeMode||themeColor||themeLayout
  draw()
  const selected=document.querySelector('[data-theme-'+field+(value?'="'+value+'"':'')+']')
  if(selected?.focus)selected.focus({preventScroll:true})
 }
})
document.addEventListener('change',e=>{
 if(!e.target.hasAttribute('data-theme-glass'))return
 localStorage.plThemeGlass=e.target.checked?'on':'off';applyAppearance()
})
applyAppearance()
