"""PlayLog desktop configuration and recording window."""
import sqlite3,datetime
import os,sys,json,subprocess,threading,queue,shutil,webbrowser
from pathlib import Path
import tkinter as tk
from tkinter import ttk,filedialog,messagebox
from urllib.parse import urlsplit
from tracker import discover, merge_discovered, recorder_lock, RecorderBusy
import tracker_store

os.chdir(Path(__file__).resolve().parent)
root=tk.Tk()
root.title('PlayLog · 游迹')
root.geometry('760x620')
frame=ttk.Frame(root,padding=22)
frame.pack(fill='both',expand=True)
config=Path('games.json')
games=json.loads(config.read_text(encoding='utf-8-sig')) if config.exists() else []
proc=None
recording_db=None
sync_busy=False
sync_results=queue.Queue()
ttk.Label(frame,text='PlayLog   /   电脑记录器',font=('',18,'bold')).pack(anchor='w')
settings=tk.Toplevel(root)
settings.withdraw()
settings.title('高级设置')
settings.geometry('460x380')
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
def migrate_legacy():
    if proc and proc.poll() is None:
        return messagebox.showinfo('迁移旧记录','请先停止记录器。',parent=settings)
    try:
        target=tracker_store.destination(url.get())
        if not key.get(): raise ValueError()
        if not messagebox.askyesno('迁移旧记录','请确认旧版未绑定身份队列的所有记录原本就属于此服务器。迁移将保留原文件，并在开始记录后同步。',parent=settings):return
        archive=tracker_store.archive_identity(target,key.get())
        known=tracker_store.binding(target)
        if known and archive!=known:raise tracker_store.ArchiveChanged('档案已变化')
        tracker_store.recover_legacy(target,archive)
        tracker_store.remember_binding(target,archive)
        messagebox.showinfo('迁移旧记录','已迁移到当前服务器专属队列；原文件保留。',parent=settings)
    except (OSError,ValueError,sqlite3.Error): messagebox.showerror('迁移旧记录','请检查连接地址；只可恢复一次，且旧队列不能与当前队列冲突。原档案不会被覆盖。',parent=settings)
def pending_sync():
    if not url.get().strip():return messagebox.showinfo('待同步记录','本机记录不需要上传。',parent=settings)
    try:
        path=recording_db if proc and proc.poll() is None else tracker_store.database(url.get(),tracker_store.binding(url.get()))
        choices=[p for p in [path,*tracker_store.archived_queues(url.get())] if p.exists()]
        choices=list(dict.fromkeys(choices))
        if not choices:
            return messagebox.showinfo('待同步记录','当前没有待同步档案。',parent=settings)
        win=tk.Toplevel(settings);win.title('待同步记录');win.geometry('610x390')
        labels=['当前记录队列' if p==path else f'保留的旧档案 {i+1}' for i,p in enumerate(choices)]
        selected_archive=ttk.Combobox(win,values=labels,state='readonly')
        selected_archive.current(0);selected_archive.pack(fill='x',padx=14,pady=8)
        def selected_path():return choices[selected_archive.current()]
        view=tk.Listbox(win);view.pack(fill='both',expand=True,padx=14,pady=8)
        def reload():
            view.delete(0,'end')
            ids.clear()
            with tracker_store.open_db(selected_path()) as db:
                for ident,body,code in db.execute('SELECT q.id,q.body,e.code FROM queue q LEFT JOIN sync_errors e ON q.id=e.id ORDER BY q.rowid'):
                    row=json.loads(body);ids.append(ident)
                    text='待修正或冲突' if code else '等待上传'
                    view.insert('end',row['title']+' · '+row['platform']+' · '+text)
            if not ids:view.insert('end','所有记录已上传')
        def retry():
            selected=view.curselection()
            if not selected or selected[0]>=len(ids):return
            with tracker_store.open_db(selected_path()) as db:db.execute('DELETE FROM sync_errors WHERE id=?',(ids[selected[0]],))
            reload()
        ids=[]
        selected_archive.bind('<<ComboboxSelected>>',lambda _:reload())
        ttk.Button(win,text='刷新',command=reload).pack(side='left',padx=8,pady=8)
        ttk.Button(win,text='重试所选',command=retry).pack(side='right',padx=8,pady=8)
        reload()
    except (OSError,ValueError,sqlite3.Error):messagebox.showerror('待同步记录','暂时无法读取当前队列。',parent=settings)
ttk.Button(options,text='待同步记录',command=pending_sync).pack(pady=4)
ttk.Button(options,text='迁移旧版队列',command=migrate_legacy).pack(pady=4)
ttk.Button(options,text='完成',command=settings.withdraw).pack()
ttk.Label(options,text='留空时仅记录到本机。连接设置仅本次有效。').pack()
def platform_accounts():
    from heroic_library import catalog
    from library_sync import records,upload_snapshot
    win=tk.Toplevel(root);win.title('游戏账号 · Heroic')
    win.geometry('500x440')
    box=ttk.Frame(win,padding=18);box.pack(fill='both',expand=True)
    ttk.Label(box,text='同步 Epic、GOG、Amazon Games 游戏库',font=('',13,'bold')).pack(anchor='w')
    ttk.Label(box,wraplength=455,text='在 Heroic 完成官方账户登录并刷新游戏库后，PlayLog 可直接读取当前档案的游戏元数据，不读取登录凭据。').pack(anchor='w',pady=8)
    alias=field('档案名称','Heroic 当前库',parent=box)
    counts=ttk.Label(box,text='');counts.pack(anchor='w',pady=8)
    items=[]
    outcome=queue.Queue()
    def open_heroic():
        found=shutil.which('heroic') or shutil.which('heroic-games-launcher')
        if sys.platform=='win32' and not found:
            for parent in ('LOCALAPPDATA','ProgramFiles'):
                if os.getenv(parent):
                    candidate=Path(os.environ[parent])/('Programs/Heroic/Heroic.exe' if parent=='LOCALAPPDATA' else 'Heroic/Heroic.exe')
                    if candidate.is_file():found=str(candidate);break
        try:
            if found:subprocess.Popen([found])
            elif sys.platform=='darwin' and Path('/Applications/Heroic.app').is_dir():subprocess.Popen(['open','-a','Heroic'])
            else:webbrowser.open('https://heroicgameslauncher.com/')
        except OSError:webbrowser.open('https://heroicgameslauncher.com/')
    def read():
        items[:]=catalog()
        if not items:counts.config(text='未找到游戏库。请先在 Heroic 登录账号并刷新。')
        else:counts.config(text=' · '.join(f'{p} {sum(g["platform"]==p for g in items)} 款' for p in ('Epic','GOG','Amazon Games')))
        sync_button.config(state='normal' if items else 'disabled')
    def send():
        if not items or not alias.get().strip():return
        label=alias.get().strip();host=url.get().strip();secret=key.get()
        try:batch=records(items,label)
        except ValueError:counts.config(text='游戏库格式异常，请重新读取。');return
        if host and secret:
            if not messagebox.askyesno('同步游戏库',f'将 {len(batch)} 款游戏同步到个人服务器。确认这是同一个 Heroic 档案？',parent=win):return
        elif host or secret:
            counts.config(text='请先在高级设置完成连接，或清空连接使用本机存档。');return
        sync_button.config(state='disabled');counts.config(text='正在保存…')
        def worker():
            try:
                if host:
                    archive=tracker_store.resolve_archive(host,secret)
                    if not archive:raise ValueError('档案未验证')
                    receipt=upload_snapshot(batch,label,'heroic',host,secret,archive=archive)
                    outcome.put(f'已同步 {receipt["games"]} 款游戏，本次更新 {receipt["changed"]} 款。')
                else:
                    target=Path('local-library.json')
                    existing=json.loads(target.read_text(encoding='utf-8')) if target.exists() else []
                    index={g['id']:g for g in existing};index.update({g['id']:g for g in batch})
                    temp=target.with_suffix('.tmp');temp.write_text(json.dumps(list(index.values()),ensure_ascii=False),encoding='utf-8');temp.replace(target)
                    outcome.put(f'已保存 {len(batch)} 款游戏到本机库；未上传。')
            except Exception:outcome.put('同步未确认，请检查服务器连接后重试；原数据保留。')
        threading.Thread(target=worker,daemon=True).start()
    def check():
        if not win.winfo_exists():return
        if not outcome.empty():
            counts.config(text=outcome.get());sync_button.config(state='normal')
        win.after(150,check)
    ttk.Button(box,text='打开 Heroic / 获取 Heroic',command=open_heroic).pack(fill='x',pady=4)
    ttk.Button(box,text='重新读取已登录游戏库',command=read).pack(fill='x',pady=4)
    sync_button=ttk.Button(box,text='同步当前游戏库',command=send);sync_button.pack(fill='x',pady=4)
    ttk.Label(box,wraplength=455,text='游戏缓存仅代表当前可读取列表，不等同正式账号授权。切换 Heroic 账号后请使用不同档案名；不导入平台历史时长或成就。').pack(anchor='w',pady=10)
    read();check()

def local_library():
    win=tk.Toplevel(root);win.title('本机游戏库');win.geometry('620x420')
    view=ttk.Treeview(win,columns=('name','platform','account'),show='headings')
    for key,label,width in [('name','游戏',270),('platform','平台',125),('account','账号',150)]:
        view.heading(key,text=label);view.column(key,width=width)
    view.pack(fill='both',expand=True)
    try:
        target=Path('local-library.json')
        for row in sorted(json.loads(target.read_text(encoding='utf-8')) if target.exists() else [],key=lambda x:(x['platform'],x['title'])):
            view.insert('','end',values=(row['title'],row['platform'],row.get('account','')))
        if not view.get_children():ttk.Label(win,text='尚未保存本机游戏库。可在「游戏账号」读取。').pack(pady=10)
    except (OSError,ValueError,TypeError,KeyError):
        ttk.Label(win,text='暂时无法读取本机游戏库，原文件未修改。').pack(pady=10)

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
def merge_local():
    try:
        target=tracker_store.destination(url.get())
        credential=key.get()
        if not credential:raise ValueError()
        rows=tracker_store.local_archive()
    except (OSError,ValueError,TypeError,KeyError,sqlite3.Error):
        return messagebox.showinfo('合并本机档案','请确认已设置同步连接且本机档案可读取。原文件不受影响。')
    if not rows:return messagebox.showinfo('合并本机档案','暂无已保存的本机记录。')
    if not messagebox.askyesno('合并本机档案',f'将 {len(rows)} 条本机游戏与游玩记录添加到 {urlsplit(target).hostname} 的同步档案？服务器已有的记录不会被覆盖，本机原件保留。'):return
    local_merge_button.config(state='disabled')
    results=queue.Queue()
    def worker():
        try:
            receipt=tracker_store.merge_local_archive(target,credential,rows)
            results.put(('合并完成',f"新增 {receipt['added']} 条，已存在 {receipt['existing']} 条，保留服务器版本 {receipt['retained']} 条。"))
        except Exception:
            results.put(('未确认合并','请检查连接后重试；原始档案保留，不会重复覆盖。'))
    def check():
        if results.empty():root.after(150,check);return
        local_merge_button.config(state='normal')
        heading,detail=results.get()
        messagebox.showinfo(heading,detail)
    threading.Thread(target=worker,daemon=True).start()
    check()

tools=ttk.Frame(frame)
tools.pack(fill='x')
ttk.Button(tools,text='高级设置',command=settings.deiconify).pack(side='right')
ttk.Button(tools,text='本机足迹',command=history).pack(side='right')
ttk.Button(tools,text='游戏账号',command=platform_accounts).pack(side='left')
ttk.Button(tools,text='本机游戏库',command=local_library).pack(side='left')
local_merge_button=ttk.Button(tools,text='合并本机档案',command=merge_local)
local_merge_button.pack(side='left')
gamesbox=tk.Listbox(frame,height=7,exportselection=False)
gamesbox.pack(fill='both',expand=True,pady=6)
editbox=ttk.Frame(frame)
def edit_game():
    editbox.pack(before=bar,fill='x')
title=field('游戏名',parent=editbox)
platform=field('平台','本地',parent=editbox)
account=field('账号别名',parent=editbox)
exe=field('程序路径',parent=editbox)
status=tk.StringVar(value='点击开始记录，自动识别已安装游戏。')
def render():
    gamesbox.delete(0,'end')
    for g in games:
        gamesbox.insert('end',g['platform']+'    '+g['title']+'   '+g.get('account','')+(' · 已暂停追踪' if g.get('enabled',True) is False else (' · 自动识别' if g.get('installations') else ' · 暂未发现安装') if g.get('autoDetected') else ' · 指定程序' if g.get('exe') else ' · 自动识别' if g.get('folder') else ' · 需要选择程序'))
def pick(event):
    if gamesbox.curselection():
        edit_game()
        g=games[gamesbox.curselection()[0]]
        for v,k in [(title,'title'),(platform,'platform'),(exe,'exe'),(account,'account')]: v.set(g.get(k,''))
def scan():
    games[:]=merge_discovered(games,discover())
    render()
    status.set('已识别安装游戏；开始记录后自动检测运行。个别未识别游戏可在设置中补充。')
def persist():
    tmp=config.with_suffix('.tmp')
    tmp.write_text(json.dumps(games,ensure_ascii=False,indent=2),encoding='utf-8')
    tmp.replace(config)
    render()
    status.set('已保存，重新开始记录后生效。')
def save():
    if not title.get().strip() or not platform.get().strip() or not Path(exe.get()).is_file():
        return status.set('请填写名称、平台并选取有效的游戏程序。')
    item=dict(title=title.get().strip(),platform=platform.get().strip(),account=account.get().strip(),exe=exe.get())
    if gamesbox.curselection():
        old=games[gamesbox.curselection()[0]]
        if old.get('title')!=item['title'] or old.get('platform')!=item['platform']:old.pop('appId',None)
        for fieldname in ('autoDetected','installations','folder','source'):old.pop(fieldname,None)
        old.update(item)
    else: games.append(item)
    persist()
    editbox.pack_forget()
def remove():
    if gamesbox.curselection():
        row=games[gamesbox.curselection()[0]]
        row['enabled']=not row.get('enabled',True)
        persist()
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
def sync_pending():
    global sync_busy
    if sync_busy:return
    if proc and proc.poll() is None:
        return status.set('自动记录期间会自动同步，停止后也可补传。')
    try:
        if not url.get().strip():return status.set('仅本机记录。连接同步档案后可合并本机记录。')
        target=tracker_store.destination(url.get());secret=key.get()
        archive=tracker_store.binding(target)
        if not archive or not secret:return status.set('请先连接原同步档案。')
        path=tracker_store.database(target,archive)
    except (OSError,ValueError):return status.set('无法读取同步档案，请检查连接设置。')
    sync_busy=True
    sync_button_main.configure(state='disabled')
    status.set('正在同步待传记录…')
    def run():
        try:
            with recorder_lock():
                result=tracker_store.flush_pending(path,target,secret,archive)
        except RecorderBusy:result={'status':'busy'}
        except tracker_store.ArchiveChanged:result={'status':'archive_changed'}
        except (OSError,ValueError,sqlite3.Error):result={'status':'offline'}
        sync_results.put(result)
    threading.Thread(target=run,daemon=True).start()

def sync_label(result):
    state=result['status']
    if state=='complete':return f"同步完成 · 已上传 {result['sent']} 条"
    if state=='blocked':return f"已同步 {result['sent']} 条 · {result['blocked']} 条待处理（高级设置）"
    if state=='pending':return f"已同步 {result['sent']} 条 · {result['remaining']} 条剩余，可再次同步"
    return {'busy':'已有记录器运行，请先停止。','archive_changed':'同步档案已变化，旧记录保留。',
            'history_changed':'服务器历史已回退或不同，旧记录保留。','unauthorized':'连接授权已失效，记录保留。',
            'offline':'暂时无法连接，未上传记录仍保留。'}.get(state,'记录仍保留。')

def start():
    global proc,recording_db
    if sync_busy:return status.set('正在同步，请稍候。')
    if proc and proc.poll() is None:return
    host=urlsplit(url.get())
    local=not key.get() and not url.get()
    if not local and (not host.hostname or (host.scheme!='https' and not (host.scheme=='http' and host.hostname in ['127.0.0.1','localhost'])) or len(key.get())<24 or not device.get().strip()):
        return status.set('请检查高级设置中的多端同步信息。')
    if not local:
        try:tracker_store.destination(url.get())
        except ValueError:return status.set('请检查服务器地址。')
    games[:]=merge_discovered(games,discover())
    # Keep listening even before a supported game is installed; rescan automatically.
    archive=None
    if not local:
        try:
            archive=tracker_store.resolve_archive(url.get(),key.get())
        except tracker_store.ArchiveChanged:
            try:
                candidate=tracker_store.archive_identity(url.get(),key.get())
                if not messagebox.askyesno('同步档案已变化','此服务器已经更换档案。旧记录会留在原档案的队列，不会上传到新档案。是否开始新的同步档案？'):return
                archive=tracker_store.switch_archive(url.get(),key.get(),candidate)
            except (OSError,ValueError,KeyError,TypeError):return status.set('暂时无法确认新档案，请稍后重试。')
        except (OSError,ValueError,KeyError,TypeError):return status.set('无法读取同步身份，请检查连接。')
        if not archive:
            if not messagebox.askyesno('暂时无法连接','还未确认服务器身份。先在本机记录，之后可以合并本机档案？'):return
            local=True
    persist()
    Path('stop.flag').unlink(missing_ok=True)
    recording_db=tracker_store.database(None if local else url.get(),archive if not local else None)
    proc=subprocess.Popen([sys.executable,'tracker.py'],env=dict(os.environ,PLAYLOG_LOCAL='1' if local else '0',PLAYLOG_ARCHIVE_ID=archive or '',PLAYLOG_KEY=key.get(),PLAYLOG_URL=url.get(),PLAYLOG_DEVICE=device.get(),PLAYLOG_STOP='stop.flag'))
    status.set('自动记录中 · 可最小化窗口' if local else '自动记录中 · 手机可查看状态')
def poll():
    global proc,sync_busy
    try:
        result=sync_results.get_nowait()
    except queue.Empty:pass
    else:
        sync_busy=False;sync_button_main.configure(state='normal');status.set(sync_label(result))
    if proc and proc.poll() is not None:
        status.set('记录器已停止' if proc.returncode==0 else '已有记录器运行，请先停止原记录器。' if proc.returncode==2 else '启动失败，请检查配置和 psutil 依赖')
        if proc.returncode==0 and recording_db and recording_db.name!='local-tracker.db' and recording_db.exists():
            try:
                with sqlite3.connect(recording_db,timeout=.1) as db:
                    pending,blocked=tracker_store.queue_counts(db)
                status.set(f'记录器已停止 · {pending} 条待同步' if pending else '记录器已停止 · 已同步')
            except sqlite3.Error:pass
        proc=None
    if proc and proc.poll() is None:
        try:
            database=recording_db
            if database and database.exists():
                with sqlite3.connect(database,timeout=0.1) as db:
                    names=[json.loads(row[0])['title'] for row in db.execute('select body from active')]
                    pending=db.execute('select count(*) from queue').fetchone()[0]
                    blocked=db.execute('select count(*) from sync_errors').fetchone()[0]
                    sync=db.execute("select value from tracker_meta where key='sync_status'").fetchone()
                    scan_state=db.execute("select value from tracker_meta where key='scan_status'").fetchone()
                if not Path('stop.flag').exists():
                    label='正在记录：'+'、'.join(names) if names else '自动记录中 · 等待游戏启动'
                    if scan_state and scan_state[0]=='unavailable':label='暂时无法读取运行状态 · 已保存上次记录'
                    if database.name!='local-tracker.db' and pending: label+=f' · {pending} 条待同步'+(f'，{blocked} 条待处理' if blocked else '')
                    if sync and sync[0]=='history_changed':label+=' · 同步暂停，服务器历史已回退或不同'
                    elif sync and sync[0]=='archive_changed':label+=' · 同步暂停，服务器档案已变化'
                    elif sync and sync[0]=='offline':label+=' · 离线，记录保留'
                    elif sync and sync[0]=='unauthorized':label+=' · 授权失效，记录保留'
                    status.set(label)
        except (sqlite3.Error,ValueError,KeyError):pass
    root.after(1000,poll)
def close():
    if sync_busy:return root.after(500,close)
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
for label,fn in [('开始记录',start),('停止',stop),('扫描',scan),('新增',new),('暂停/恢复',remove)]:
    ttk.Button(bar,text=label,command=fn,width=10).pack(side='left',padx=2)
sync_button_main=ttk.Button(bar,text='同步待传记录',command=sync_pending)
sync_button_main.pack(side='left',padx=2)
ttk.Label(frame,textvariable=status,wraplength=690).pack(anchor='w')
gamesbox.bind('<<ListboxSelect>>',pick)
root.protocol('WM_DELETE_WINDOW',close)
render();poll()
if not games:root.after(100,scan)
root.mainloop()
