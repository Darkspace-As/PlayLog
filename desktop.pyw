"""PlayLog desktop configuration and recording window."""
import sqlite3,datetime
import os,sys,json,subprocess
from pathlib import Path
import tkinter as tk
from tkinter import ttk,filedialog,messagebox
from urllib.parse import urlsplit
from tracker import discover

os.chdir(Path(__file__).resolve().parent)
root=tk.Tk()
root.title('PlayLog · 游迹')
root.geometry('760x620')
frame=ttk.Frame(root,padding=22)
frame.pack(fill='both',expand=True)
config=Path('games.json')
games=json.loads(config.read_text(encoding='utf-8-sig')) if config.exists() else []
proc=None
ttk.Label(frame,text='PlayLog   /   电脑记录器',font=('',18,'bold')).pack(anchor='w')
settings=tk.Toplevel(root)
settings.withdraw()
settings.title('高级设置')
settings.geometry('460x285')
settings.protocol('WM_DELETE_WINDOW',settings.withdraw)
options=ttk.Frame(settings,padding=18)
options.pack(fill='both',expand=True)
def field(label,default='',secret=False,parent=frame):
    line=ttk.Frame(parent)
    line.pack(fill='x',pady=4)
    ttk.Label(line,text=label,width=14).pack(side='left')
    value=tk.StringVar(value=default)
    ttk.Entry(line,textvariable=value,show='●' if secret else '').pack(side='left',fill='x',expand=True)
    return value
url=field('服务器',os.getenv('PLAYLOG_URL',''),parent=options)
key=field('同步密钥',os.getenv('PLAYLOG_KEY',''),True,options)
device=field('设备名',os.getenv('PLAYLOG_DEVICE','我的电脑'),parent=options)
ttk.Button(options,text='手动导入游戏库',command=lambda:subprocess.Popen([sys.executable,'library_sync.py'])).pack(pady=8)
ttk.Button(options,text='完成',command=settings.withdraw).pack()
ttk.Label(options,text='留空时仅记录到本机。连接设置仅本次有效。').pack()
def history():
    win=tk.Toplevel(root)
    win.title('本机游玩记录')
    view=tk.Listbox(win,width=76,height=18)
    view.pack(fill='both',expand=True)
    if Path('local-tracker.db').exists():
        with sqlite3.connect('local-tracker.db') as db:
            if db.execute("select 1 from sqlite_master where name='queue'").fetchone():
                for body, in db.execute('select body from queue order by rowid desc'):
                    row=json.loads(body)
                    when=datetime.datetime.fromtimestamp(row['start']).strftime('%Y-%m-%d %H:%M')
                    view.insert('end',f"{when}    {row['title']}   {row['platform']}   {(row['end']-row['start'])//60} 分钟")
    if not view.size():view.insert('end','游戏结束后，记录会出现在这里。')
tools=ttk.Frame(frame)
tools.pack(fill='x')
ttk.Button(tools,text='高级设置',command=settings.deiconify).pack(side='right')
ttk.Button(tools,text='本机足迹',command=history).pack(side='right')
gamesbox=tk.Listbox(frame,height=7,exportselection=False)
gamesbox.pack(fill='both',expand=True,pady=6)
editbox=ttk.Frame(frame)
def edit_game():
    editbox.pack(before=bar,fill='x')
title=field('游戏名',parent=editbox)
platform=field('平台','本地',parent=editbox)
account=field('账号别名',parent=editbox)
exe=field('程序路径',parent=editbox)
status=tk.StringVar(value='选择游戏主程序，保存后开始记录。')
def render():
    gamesbox.delete(0,'end')
    for g in games:
        gamesbox.insert('end',g['platform']+'    '+g['title']+'   '+g.get('account','')+('' if g.get('exe') else ' · 需要选择程序'))
def pick(event):
    if gamesbox.curselection():
        edit_game()
        g=games[gamesbox.curselection()[0]]
        for v,k in [(title,'title'),(platform,'platform'),(exe,'exe'),(account,'account')]: v.set(g.get(k,''))
def scan():
    for g in discover():
        if not any((x['title'],x['platform'])==(g['title'],g['platform']) for x in games): games.append(g)
    render()
    status.set('核对游戏列表后点击开始记录。未识别的游戏可手动选择程序。')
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
    editbox.pack_forget()
def remove():
    if gamesbox.curselection() and messagebox.askyesno('移除','仅移除本地映射，保留游玩历史？'):
        games.pop(gamesbox.curselection()[0]);persist()
def new():
    edit_game()
    platform.set('本地')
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
    local=not key.get() and not url.get()
    if not local and (not host.hostname or (host.scheme!='https' and not (host.scheme=='http' and host.hostname in ['127.0.0.1','localhost'])) or len(key.get())<24 or not device.get().strip()):
        return status.set('请检查高级设置中的多端同步信息。')
    ready=[g for g in games if g.get('exe') and Path(g['exe']).is_file()]
    if not ready:return status.set('请先扫描游戏，或选择游戏程序并保存。')
    if not local and not messagebox.askyesno('多端同步','将向 '+host.hostname+' 发送游玩记录，确认开始？'):return
    persist()
    Path('stop.flag').unlink(missing_ok=True)
    proc=subprocess.Popen([sys.executable,'tracker.py'],env=dict(os.environ,PLAYLOG_LOCAL='1' if local else '0',PLAYLOG_KEY=key.get(),PLAYLOG_URL=url.get(),PLAYLOG_DEVICE=device.get(),PLAYLOG_STOP='stop.flag'))
    status.set('本机记录中 · 可最小化窗口' if local else '记录中 · 退出游戏后同步')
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
def choose():
    path=filedialog.askopenfilename()
    if path:
        exe.set(path)
        if not title.get():title.set(Path(path).stem)
for label,fn in [('选程序',choose),('保存',save),('取消',editbox.pack_forget)]:
    ttk.Button(editbox,text=label,command=fn).pack(side='left')
for label,fn in [('开始记录',start),('停止',stop),('扫描',scan),('新增',new),('移除',remove)]:
    ttk.Button(bar,text=label,command=fn,width=10).pack(side='left',padx=2)
ttk.Label(frame,textvariable=status).pack(anchor='w')
gamesbox.bind('<<ListboxSelect>>',pick)
root.protocol('WM_DELETE_WINDOW',close)
render();poll()
if not games:root.after(100,scan)
root.mainloop()
