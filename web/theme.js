// Device-local appearance; no private preference data sent to Steam.
const playlogThemes={
 sea:['海盐青','#087d80','#78dfd1','#122f40','#2b807d'],
 blue:['深海蓝','#245baf','#92bfff','#172a46','#3666a0'],
 violet:['暮色紫','#7853b4','#c9abff','#282244','#7455a9'],
 amber:['暖砂橙','#9a541a','#f6bf88','#38291d','#a56a43']
}
function appearance(){
 const mode=['system','light','dark'].includes(localStorage.plThemeMode)?localStorage.plThemeMode:'system'
 const color=Object.hasOwn(playlogThemes,localStorage.plThemeColor)?localStorage.plThemeColor:'sea'
 return {mode,color,glass:localStorage.plThemeGlass!=='off'}
}
function applyAppearance(){
 const {mode,color,glass}=appearance(),root=document.documentElement
 root.dataset.appearance=mode;root.dataset.palette=color;root.dataset.glass=glass?'on':'off'
 const [,light,dark,hero,glow]=playlogThemes[color]
 for(const [k,v] of Object.entries({'--accent-light':light,'--accent-dark':dark,'--hero-base':hero,'--hero-glow':glow}))root.style.setProperty(k,v)
}
function appearancePanel(){
 const a=appearance()
 return '<div class="prefBlock"><h2>显示模式</h2><div class="themeChoices">'+[['system','跟随系统'],['light','浅色'],['dark','深色']].map(([val,label])=>'<button data-theme-mode="'+val+'" aria-pressed="'+(a.mode===val)+'">'+label+'</button>').join('')+'</div></div><div class="prefBlock"><h2>主题配色</h2><div class="themeChoices themeColors">'+Object.entries(playlogThemes).map(([val,[label,light,dark]])=>'<button data-theme-color="'+val+'" aria-pressed="'+(a.color===val)+'"><span style="--swatch-light:'+light+';--swatch-dark:'+dark+'"></span>'+label+'</button>').join('')+'</div></div><div class="prefBlock"><label class="togglePref"><span><strong>液态模糊</strong><small>顶部栏与悬浮底栏使用系统材质感</small></span><input type="checkbox" data-theme-glass '+(a.glass?'checked':'')+'></label></div><section class="hero themeExample"><small>主题预览 · 近七天</small><b>12h 30m</b><div class="bars">'+[25,48,20,64,42,28,50].map((h,i)=>'<span><i style="height:'+h+'px"></i>'+'一二三四五六日'[i]+'</span>').join('')+'</div></section>'
}
document.addEventListener('click',e=>{
 const b=e.target.closest('button[data-theme-mode],button[data-theme-color]');if(!b)return
 if(b.dataset.themeMode)localStorage.plThemeMode=b.dataset.themeMode
 if(b.dataset.themeColor)localStorage.plThemeColor=b.dataset.themeColor
 applyAppearance();if(typeof draw==='function')draw()
})
document.addEventListener('change',e=>{
 if(!e.target.hasAttribute('data-theme-glass'))return
 localStorage.plThemeGlass=e.target.checked?'on':'off';applyAppearance()
})
applyAppearance()
