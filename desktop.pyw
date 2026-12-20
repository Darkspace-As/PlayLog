"""PlayLog desktop configuration and recording window."""
import os,sys,json,subprocess
from pathlib import Path
import tkinter as tk
from tkinter import ttk,filedialog,messagebox
from urllib.parse import urlsplit
from tracker import discover

os.chdir(Path(__file__).resolve().parent)
root=tk.Tk()
root.title('PlayLog · 游迹')
root.geometry('760x550')
frame=ttk.Frame(root,padding=22)
frame.pack(fill='both',expand=True)
config=Path('games.json')
games=json.loads(config.read_text(encoding='utf-8-sig')) if config.exists() else []
proc=None
ttk.Label(frame,text='PlayLog   /   电脑记录器',font=('',18,'bold')).pack(anchor='w')
def field(label,default='',secret=False):
    line=ttk.Frame(frame)
    line.pack(fill='x',pady=4)
    ttk.Label(line,text=label,width=14).pack(side='left')
    value=tk.StringVar(value=default)
    ttk.Entry(line,textvariable=value,show='●' if secret else '').pack(side='left',fill='x',expand=True)
    return value
url=field('服务器',os.getenv('PLAYLOG_URL','http://127.0.0.1:8787'))
key=field('同步密钥',os.getenv('PLAYLOG_KEY',''),True)
device=field('设备名',os.getenv('PLAYLOG_DEVICE','我的电脑'))
gamesbox=tk.Listbox(frame,height=7,exportselection=False)
gamesbox.pack(fill='both',expand=True,pady=6)
title=field('游戏名')
platform=field('平台','Amazon Games')
account=field('账号别名')
exe=field('程序路径')
status=tk.StringVar(value='选择游戏主程序，保存后开始记录。')
def render():
    gamesbox.delete(0,'end')
    for g in games:
        gamesbox.insert('end',g['platform']+'    '+g['title']+'   '+g.get('account','')+('' if g.get('exe') else ' · 需要选择程序'))
def pick(event):
    if gamesbox.curselection():
        g=games[gamesbox.curselection()[0]]
        for v,k in [(title,'title'),(platform,'platform'),(exe,'exe'),(account,'account')]: v.set(g.get(k,''))
def scan():
    for g in discover():
        if not any((x['title'],x['platform'])==(g['title'],g['platform']) for x in games): games.append(g)
    render()
    status.set('扫描结果暂存于窗口，选择条目核实后保存。')
def persist():
    tmp=config.with_suffix('.tmp')
    tmp.write_text(json.dumps(games,ensure_ascii=False,indent=2),encoding='utf-8')
    tmp.replace(config)
    render()
    status.set('已保存，重新开始记录后生效。')
def save():
    if not title.get().strip() or not platform.get().strip() or not Path(exe.get()).is_file():
        return status.set('请填写名称、平台并选取有效的游戏程序。')
    item=dict(title=title.get().strip(),platform=platform.get().strip(),account=account.get(),exe=exe.get())
    if gamesbox.curselection(): games[gamesbox.curselection()[0]].update(item)
    else: games.append(item)
    persist()
def remove():
    if gamesbox.curselection() and messagebox.askyesno('移除','仅移除本地映射，保留游玩历史？'):
        games.pop(gamesbox.curselection()[0]);persist()
def new():
    gamesbox.selection_clear(0,'end')
    for v in [title,account,exe]: v.set('')
def stop():
    global proc
    if proc and proc.poll() is None:
        Path('stop.flag').touch()
        status.set('正在结算并保存场次…')
def start():
    global proc
    if proc and proc.poll() is None:return
    host=urlsplit(url.get())
    if not host.hostname or (host.scheme!='https' and not (host.scheme=='http' and host.hostname in ['127.0.0.1','localhost'])) or len(key.get())<24 or not device.get().strip():
        return status.set('请检查 HTTPS 地址、设备名和密钥。')
    if not config.exists():return status.set('请先保存游戏。')
    Path('stop.flag').unlink(missing_ok=True)
    proc=subprocess.Popen([sys.executable,'tracker.py'],env=dict(os.environ,PLAYLOG_KEY=key.get(),PLAYLOG_URL=url.get(),PLAYLOG_DEVICE=device.get(),PLAYLOG_STOP='stop.flag'))
    status.set('记录中 · 可最小化窗口，退出游戏后同步')
def poll():
    global proc
    if proc and proc.poll() is not None:
        status.set('记录器已停止' if proc.returncode==0 else '启动失败，请检查配置和 psutil 依赖')
        proc=None
    root.after(1000,poll)
def close():
    if proc and proc.poll() is None:
        stop();root.after(500,close)
    else:root.destroy()
bar=ttk.Frame(frame);bar.pack(fill='x',pady=6)
for label,fn in [('导入库',lambda:subprocess.Popen([sys.executable,'library_sync.py'])),('扫描',scan),('新增',new),('选程序',lambda:exe.set(filedialog.askopenfilename() or exe.get())),('保存',save),('移除',remove),('开始记录',start),('停止',stop)]:
    ttk.Button(bar,text=label,command=fn,width=8).pack(side='left',padx=2)
ttk.Label(frame,textvariable=status).pack(anchor='w')
gamesbox.bind('<<ListboxSelect>>',pick)
root.protocol('WM_DELETE_WINDOW',close)
render();poll();root.mainloop()
