//! Minimal native Windows controller; core recorder remains a separate CLI
//! child with its own data lock. No renderer, launcher or webview.
use anyhow::{bail, Result};
use serde::Serialize;
use std::path::Path;
#[derive(Serialize)]
pub struct Startup {
    pub enabled: bool,
    pub matches_current: bool,
}
/// Windows CommandLineToArgvW-compatible quoting, including trailing slashes.
#[cfg(any(windows, test))]
fn quote_windows(arg: &str) -> String {
    let mut out = String::from("\"");
    let mut slashes = 0;
    for ch in arg.chars() {
        if ch == '\\' {
            slashes += 1;
            continue;
        }
        if ch == '"' {
            out.push_str(&"\\".repeat(slashes * 2 + 1));
            out.push('"')
        } else {
            out.push_str(&"\\".repeat(slashes));
            out.push(ch)
        }
        slashes = 0;
    }
    out.push_str(&"\\".repeat(slashes * 2));
    out.push('"');
    out
}
#[cfg(not(windows))]
pub fn autostart(_: &Path, _: Option<bool>) -> Result<Startup> {
    bail!("Windows current-user autostart only")
}
#[cfg(not(windows))]
pub fn tray(_: &Path) -> Result<()> {
    bail!("native Windows tray only")
}
#[cfg(windows)]
pub use windows::{autostart, startup_error, tray};
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn quotes_spaces_and_trailing_slashes() {
        assert_eq!(quote_windows("a b"), "\"a b\"");
        assert_eq!(quote_windows("a\\"), "\"a\\\\\"");
        assert_eq!(quote_windows("a\"b"), "\"a\\\"b\"");
    }
}

pub fn request_stop(dir: &Path) -> Result<()> {
    use anyhow::Context;
    use fs2::FileExt;
    use std::fs::{self, OpenOptions};
    use uuid::Uuid;
    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .open(dir.join("recorder.lock"))
        .context("no recorder lock found")?;
    // If we can take the lock the recorder is not running. Only an actual
    // contention error indicates a live owner; permissions are not evidence.
    match FileExt::try_lock_exclusive(&file) {
        Ok(()) => {
            FileExt::unlock(&file)?;
            bail!("recorder is not running");
        }
        Err(e)
            if e.kind() == std::io::ErrorKind::WouldBlock
                || e.raw_os_error() == fs2::lock_contended_error().raw_os_error() => {}
        Err(e) => return Err(e).context("cannot inspect recorder lock"),
    }
    let raw =
        fs::read_to_string(dir.join("run.state")).context("recorder is starting; retry shortly")?;
    let generation = Uuid::parse_str(raw.trim()).context("recorder is starting; retry shortly")?;
    let path = dir.join(format!("stop-{generation}.request"));
    match OpenOptions::new().write(true).create_new(true).open(path) {
        // Also called from the Win32 window procedure after FreeConsole.
        // Standard handles can be closed. Printing here can panic across FFI.
        Ok(_) => {}
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {}
        Err(e) => return Err(e.into()),
    }
    Ok(())
}

#[cfg(windows)]
#[path = "desktop"]
mod windows {
    mod actions;
    use super::*;
    use crate::{process, storage::Database, sync};
    use anyhow::{ensure, Context};
    use fs2::FileExt;
    use std::{
        fs::{self, File, OpenOptions},
        mem::{size_of, zeroed},
        os::windows::{ffi::OsStrExt, process::CommandExt},
        path::PathBuf,
        process::{Child, Command, Stdio},
        ptr::{null, null_mut},
    };
    use windows_sys::Win32::{
        Foundation::{ERROR_FILE_NOT_FOUND, ERROR_SUCCESS, HWND, LPARAM, LRESULT, POINT, WPARAM},
        System::{
            Console::FreeConsole, LibraryLoader::GetModuleHandleW, Registry::*,
            Threading::CREATE_NO_WINDOW,
        },
        UI::{
            Controls::Dialogs::{
                GetOpenFileNameW, OFN_FILEMUSTEXIST, OFN_NOCHANGEDIR, OFN_PATHMUSTEXIST,
                OPENFILENAMEW,
            },
            Shell::{
                ShellExecuteW, Shell_NotifyIconW, NIF_ICON, NIF_MESSAGE, NIF_TIP, NIM_ADD,
                NIM_DELETE, NIM_MODIFY, NOTIFYICONDATAW,
            },
            WindowsAndMessaging::*,
        },
    };
    fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(Some(0)).collect()
    }
    fn wide_path(p: &Path) -> Vec<u16> {
        p.as_os_str().encode_wide().chain(Some(0)).collect()
    }
    struct Key(HKEY);
    impl Drop for Key {
        fn drop(&mut self) {
            unsafe {
                RegCloseKey(self.0);
            }
        }
    }
    fn startup_key(write: bool) -> Result<Option<Key>> {
        let path = wide("Software\\Microsoft\\Windows\\CurrentVersion\\Run");
        let mut key: HKEY = null_mut();
        let status = unsafe {
            if write {
                RegCreateKeyExW(
                    HKEY_CURRENT_USER,
                    path.as_ptr(),
                    0,
                    null(),
                    REG_OPTION_NON_VOLATILE,
                    KEY_READ | KEY_SET_VALUE,
                    null(),
                    &mut key,
                    null_mut(),
                )
            } else {
                RegOpenKeyExW(HKEY_CURRENT_USER, path.as_ptr(), 0, KEY_READ, &mut key)
            }
        };
        if status == ERROR_FILE_NOT_FOUND && !write {
            return Ok(None);
        }
        ensure!(
            status == ERROR_SUCCESS && !key.is_null(),
            "current-user startup registry unavailable"
        );
        Ok(Some(Key(key)))
    }
    fn startup_value(key: &Key, name: &[u16]) -> Result<Option<String>> {
        let mut len = 0u32;
        let mut typ = 0u32;
        let status = unsafe {
            RegQueryValueExW(key.0, name.as_ptr(), null(), &mut typ, null_mut(), &mut len)
        };
        if status == ERROR_FILE_NOT_FOUND {
            return Ok(None);
        }
        ensure!(
            status == ERROR_SUCCESS
                && typ == REG_SZ
                && len > 0
                && len <= 65536
                && len.is_multiple_of(2),
            "invalid existing startup value"
        );
        let mut data = vec![0u16; (len / 2) as usize];
        let status = unsafe {
            RegQueryValueExW(
                key.0,
                name.as_ptr(),
                null(),
                &mut typ,
                data.as_mut_ptr().cast(),
                &mut len,
            )
        };
        ensure!(
            status == ERROR_SUCCESS && typ == REG_SZ,
            "startup value changed"
        );
        if data.last() == Some(&0) {
            data.pop();
        }
        Ok(Some(String::from_utf16(&data)?))
    }
    pub fn autostart(root: &Path, set: Option<bool>) -> Result<Startup> {
        fs::create_dir_all(root)?;
        let root = root.canonicalize()?;
        let db = Database::open(&root.join("agent.db"))?;
        let exe = std::env::current_exe()?.canonicalize()?;
        let expected = format!(
            "{} --data-dir {} tray",
            quote_windows(exe.to_str().context("non-UTF8 exe path")?),
            quote_windows(root.to_str().context("non-UTF8 data path")?)
        );
        let name = wide(&format!("PlayLogAgent-{}", db.device_id()));
        let Some(key) = startup_key(set.is_some())? else {
            return Ok(Startup {
                enabled: false,
                matches_current: false,
            });
        };
        let existing = startup_value(&key, &name)?;
        match set {
            Some(true) => {
                ensure!(
                    existing.as_deref().is_none_or(|v| v == expected),
                    "different startup command registered; disable first"
                );
                let data = wide(&expected);
                ensure!(
                    data.len() <= 260,
                    "登录启动命令过长，请将程序放在更短的本地路径。"
                );
                let status = unsafe {
                    RegSetValueExW(
                        key.0,
                        name.as_ptr(),
                        0,
                        REG_SZ,
                        data.as_ptr().cast(),
                        (data.len() * 2) as u32,
                    )
                };
                ensure!(status == ERROR_SUCCESS, "cannot enable startup");
            }
            Some(false) if existing.is_some() => {
                let status = unsafe { RegDeleteValueW(key.0, name.as_ptr()) };
                ensure!(status == ERROR_SUCCESS, "cannot disable startup");
            }
            _ => {}
        }
        let value = startup_value(&key, &name)?;
        Ok(Startup {
            enabled: value.is_some(),
            matches_current: value.as_deref() == Some(expected.as_str()),
        })
    }
    const TRAY_MESSAGE: u32 = WM_APP + 31;
    const MENU_STATUS: usize = 1;
    const MENU_START: usize = 2;
    const MENU_STOP: usize = 3;
    const MENU_ADD: usize = 4;
    const MENU_DISCOVER: usize = 5;
    const MENU_SYNC: usize = 6;
    const MENU_FOLDER: usize = 7;
    const MENU_SETTINGS: usize = 8;
    const MENU_AUTOSTART: usize = 9;
    const MENU_EXIT: usize = 10;
    const MENU_EXPORT: usize = 11;
    const MENU_MANAGE: usize = 12;
    const WELCOME: u32 = WM_APP + 32;
    // Modal dialogs run a nested message loop. Keep close intent outside the
    // mutable state so the nested window procedure can safely defer a close.
    struct Controller {
        state: std::cell::RefCell<State>,
        close_pending: std::cell::Cell<bool>,
    }
    struct State {
        root: PathBuf,
        child: Option<Child>,
        icon_added: bool,
        sync_job: Option<Child>,
        stopping: bool,
        quitting: bool,
        stop_attempts: u32,
        error: Option<String>,
    }
    fn lock_file(root: &Path, name: &str) -> Result<File> {
        let path = root.join(name);
        if let Ok(m) = fs::symlink_metadata(&path) {
            ensure!(
                m.is_file() && !m.file_type().is_symlink(),
                "invalid lock file"
            )
        }
        let f = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(path)?;
        FileExt::try_lock_exclusive(&f).context("tray already running")?;
        Ok(f)
    }
    fn active(root: &Path) -> Result<bool> {
        let path = root.join("recorder.lock");
        let f = match OpenOptions::new().read(true).write(true).open(path) {
            Ok(f) => f,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(false),
            Err(e) => return Err(e.into()),
        };
        match FileExt::try_lock_exclusive(&f) {
            Ok(()) => {
                FileExt::unlock(&f)?;
                Ok(false)
            }
            Err(e)
                if e.kind() == std::io::ErrorKind::WouldBlock
                    || e.raw_os_error() == fs2::lock_contended_error().raw_os_error() =>
            {
                Ok(true)
            }
            Err(e) => Err(e.into()),
        }
    }
    fn spawn(root: &Path, args: &[&str]) -> Result<Child> {
        Ok(Command::new(std::env::current_exe()?)
            .arg("--data-dir")
            .arg(root)
            .args(args)
            .creation_flags(CREATE_NO_WINDOW)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()?)
    }
    fn start(s: &mut State) -> Result<()> {
        ensure!(!s.stopping, "正在保存，请稍候。");
        s.error = None;
        if !active(&s.root)? {
            if let Some(c) = s.child.as_mut() {
                if c.try_wait()?.is_none() {
                    return Ok(());
                }
            }
            s.child = Some(spawn(&s.root, &["run"])?);
        }
        Ok(())
    }
    fn stop(s: &mut State, quit: bool) {
        s.quitting |= quit;
        s.stopping = true;
        s.stop_attempts = 0;
    }

    // Recheck on the UI timer. Closing during startup must also wait for
    // the generation marker. Never terminate an in-flight backup or upload.
    fn tick(s: &mut State) -> Result<bool> {
        for slot in [&mut s.child, &mut s.sync_job] {
            if let Some(child) = slot.as_mut() {
                if let Some(exit) = child.try_wait()? {
                    *slot = None;
                    if !exit.success() {
                        s.error = Some(
                            "后台任务异常退出。请检查文件权限、磁盘空间及日志，重新开始记录。"
                                .into(),
                        );
                    }
                }
            }
        }
        if s.stopping {
            if active(&s.root)? {
                if request_stop(&s.root).is_err() {
                    s.stop_attempts += 1;
                    ensure!(
                        s.stop_attempts < 30,
                        "无法通知记录器退出。请检查数据目录写权限，稍后重试。"
                    );
                }
            } else if s.child.is_none() && s.sync_job.is_none() {
                s.stopping = false;
                return Ok(s.quitting);
            }
        }
        Ok(false)
    }

    pub fn startup_error(detail: &str) {
        message(null_mut(), &format!("无法打开 PlayLog Agent。请检查是否已在托盘运行，或检查本地数据目录权限。\n{detail}"));
    }

    fn status(s: &State) -> String {
        let running = active(&s.root).ok();
        let state = match running {
            _ if s.stopping => "正在停止，等待保存和同步完成",
            Some(true) => "记录器运行中",
            Some(false) => "已暂停",
            None => "状态未知",
        };
        let result = (|| -> Result<String> {
            let db = Database::open(&s.root.join("agent.db"))?;
            let stats = db.status()?;
            let mut q=db.connection().prepare("SELECT DISTINCT g.title FROM sessions s JOIN games g ON g.id=s.game_id WHERE s.end_reason IS NULL ORDER BY g.title LIMIT 4")?;
            let titles = q
                .query_map([], |r| r.get::<_, String>(0))?
                .collect::<rusqlite::Result<Vec<_>>>()?;
            let syncs = sync::list(&db)?;
            let enabled = syncs.iter().filter(|t| t.enabled).count();
            let errors = syncs.iter().filter(|t| t.status == "retry_needed").count();
            let startup = match autostart(&s.root, None) {
                Ok(v) if v.matches_current => "已启用",
                Ok(v) if v.enabled => "路径已更改，请先关闭再开启",
                Ok(_) => "已关闭",
                Err(_) => "读取失败",
            };
            let warning = fs::read_to_string(s.root.join("logs/events.log"))
                .ok()
                .and_then(|log| {
                    log.lines().rev().find_map(|line| {
                        let (time, event) = line.split_once(' ')?;
                        let detail = match event {
                            "process_warning" => "无法读取进程，未确认的时间不会计入",
                            "capture_warning" => "文件采集未完成，请检查来源和空间",
                            "recorder_error" => "记录器异常停止",
                            _ => return None,
                        };
                        Some(format!("{detail}（UTC 秒 {time}）"))
                    })
                });
            Ok(format!("{state}\n当前游戏：{}\n启用游戏：{} · 已结束：{} 场\n观察运行合计：{} 秒（含未结束）\n登录自启动：{startup}\n同步目标：{enabled} · 待重试：{errors}\n最近异常：{}",
                if titles.is_empty()||running!=Some(true){"无".into()}else{titles.join("、")},
                stats.enabled_games, stats.closed_sessions,stats.observed_run_ms/1000,
                s.error.as_deref().or(warning.as_deref()).unwrap_or("无")))
        })();
        result.unwrap_or_else(|_| format!("{state}\n无法读取本地状态"))
    }
    fn message(hwnd: HWND, text: &str) {
        let text = wide(text);
        let title = wide("PlayLog Agent");
        unsafe {
            MessageBoxW(
                hwnd,
                text.as_ptr(),
                title.as_ptr(),
                MB_OK | MB_ICONINFORMATION,
            );
        }
    }
    unsafe fn icon(hwnd: HWND, s: &mut State, remove: bool) {
        let mut n: NOTIFYICONDATAW = zeroed();
        n.cbSize = size_of::<NOTIFYICONDATAW>() as u32;
        n.hWnd = hwnd;
        n.uID = 1;
        if remove {
            if s.icon_added {
                Shell_NotifyIconW(NIM_DELETE, &n);
            }
            s.icon_added = false;
            return;
        }
        n.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
        n.uCallbackMessage = TRAY_MESSAGE;
        n.hIcon = LoadIconW(null_mut(), IDI_APPLICATION);
        let running = active(&s.root).unwrap_or(false);
        let tip = wide(if s.stopping {
            "PlayLog Agent · 正在保存"
        } else if s.error.is_some() {
            "PlayLog Agent · 左键查看异常"
        } else if running {
            "PlayLog Agent · 记录与同步后台运行"
        } else {
            "PlayLog Agent · 已暂停（右键控制）"
        });
        let len = tip.len().min(n.szTip.len());
        n.szTip[..len].copy_from_slice(&tip[..len]);
        if s.icon_added && Shell_NotifyIconW(NIM_MODIFY, &n) != 0 {
            return;
        }
        s.icon_added = Shell_NotifyIconW(NIM_ADD, &n) != 0;
    }
    unsafe fn menu(hwnd: HWND, s: &mut State) {
        let m = CreatePopupMenu();
        if m.is_null() {
            return;
        }
        for (id, label) in [
            (MENU_STATUS, "查看采集状态"),
            (MENU_START, "开始 / 继续记录"),
            (MENU_STOP, "暂停记录与自动同步"),
            (MENU_ADD, "添加本地游戏 EXE"),
            (MENU_DISCOVER, "扫描平台并确认游戏…"),
            (MENU_MANAGE, "管理游戏与追加 EXE…"),
            (MENU_EXPORT, "导出 iPhone 档案 ZIP…"),
            (MENU_SYNC, "立即同步已启用目标"),
            (MENU_FOLDER, "打开本地数据目录"),
            (MENU_SETTINGS, "查看配置帮助"),
            (MENU_AUTOSTART, "切换登录自启动"),
            (MENU_EXIT, "退出 Agent"),
        ] {
            AppendMenuW(m, MF_STRING, id, wide(label).as_ptr());
        }
        let mut point: POINT = zeroed();
        GetCursorPos(&mut point);
        SetForegroundWindow(hwnd);
        let id = TrackPopupMenu(
            m,
            TPM_RETURNCMD | TPM_RIGHTBUTTON,
            point.x,
            point.y,
            0,
            hwnd,
            null(),
        ) as usize;
        DestroyMenu(m);
        PostMessageW(hwnd, WM_NULL, 0, 0);
        let result: Result<()> = match id {
            MENU_STATUS => {
                message(hwnd, &status(s));
                Ok(())
            }
            MENU_START => start(s),
            MENU_STOP => {
                stop(s, false);
                Ok(())
            }
            MENU_ADD => actions::add_game(hwnd, s, None),
            MENU_MANAGE => actions::manage(hwnd, s),
            MENU_DISCOVER => actions::discover(hwnd, s),
            MENU_EXPORT => actions::export(hwnd, s),
            MENU_SYNC => (|| {
                ensure!(
                    !s.stopping && s.sync_job.is_none(),
                    "已有任务在运行，请稍候。"
                );
                let db = Database::open(&s.root.join("agent.db"))?;
                ensure!(
                    sync::list(&db)?.iter().any(|t| t.enabled),
                    "尚未启用同步目标。可直接导出 iPhone 档案。"
                );
                s.sync_job = Some(spawn(&s.root, &["sync-now-all"])?);
                message(hwnd, "已请求同步。查看状态可了解完成情况。");
                Ok(())
            })(),
            MENU_FOLDER => {
                let opened = ShellExecuteW(
                    hwnd,
                    wide("open").as_ptr(),
                    wide_path(&s.root).as_ptr(),
                    null(),
                    null(),
                    SW_SHOWNORMAL,
                );
                if opened as isize > 32 {
                    Ok(())
                } else {
                    Err(anyhow::anyhow!("无法打开数据目录"))
                }
            }
            MENU_SETTINGS => {
                message(hwnd,"在解压目录的 PowerShell 运行 .\\playlog-agent.exe --help。\n用 capture-add 配置媒体与存档；sync-config / sync-enable 配置同步范围；archive-policy 配置配额；identities 确认游戏。\n托盘不保存密码、不直接操作手机。");
                Ok(())
            }
            MENU_AUTOSTART => (|| {
                let old = autostart(&s.root, None)?;
                if !actions::question(
                    hwnd,
                    if old.enabled {
                        "关闭当前用户的登录自启动？"
                    } else {
                        "登录 Windows 后自动运行并开始记录？"
                    },
                ) {
                    return Ok(());
                }
                let new = autostart(&s.root, Some(!old.enabled))?;
                message(
                    hwnd,
                    if new.enabled {
                        "登录自启动已启用。"
                    } else {
                        "登录自启动已禁用。"
                    },
                );
                Ok(())
            })(),
            MENU_EXIT => {
                PostMessageW(hwnd, WM_CLOSE, 0, 0);
                Ok(())
            }
            _ => Ok(()),
        };
        if let Err(e) = result {
            s.error = Some(e.to_string());
            message(hwnd, &format!("操作未完成。\n{e}"))
        }
    }
    unsafe extern "system" fn wnd(hwnd: HWND, msg: u32, w: WPARAM, l: LPARAM) -> LRESULT {
        // Modal Windows calls may pump nested messages. RefCell prevents
        // reentrant mutable access and WM_DESTROY needs no State borrow.
        if msg == WM_DESTROY {
            KillTimer(hwnd, 1);
            let mut n: NOTIFYICONDATAW = zeroed();
            n.cbSize = size_of::<NOTIFYICONDATAW>() as u32;
            n.hWnd = hwnd;
            n.uID = 1;
            Shell_NotifyIconW(NIM_DELETE, &n);
            PostQuitMessage(0);
            return 0;
        }
        let ptr = GetWindowLongPtrW(hwnd, GWLP_USERDATA) as *const Controller;
        if ptr.is_null() {
            return DefWindowProcW(hwnd, msg, w, l);
        }
        let controller = &*ptr;
        let Ok(mut guard) = controller.state.try_borrow_mut() else {
            if msg == WM_CLOSE {
                // DefWindowProc would destroy this window and orphan the worker.
                controller.close_pending.set(true);
                return 0;
            }
            return DefWindowProcW(hwnd, msg, w, l);
        };
        let s = &mut *guard;
        match msg {
            TRAY_MESSAGE if l as u32 == WM_RBUTTONUP => {
                menu(hwnd, s);
                0
            }
            TRAY_MESSAGE if l as u32 == WM_LBUTTONUP => {
                message(hwnd, &status(s));
                0
            }
            WELCOME => {
                if actions::question(hwnd, "欢迎使用 PlayLog Agent\n\n右键托盘图标可确认游戏、暂停、导出或退出。只记录确认过的游戏，默认离线。\n\n现在选择一款游戏的 EXE 吗？") {
                    if let Err(e) = actions::add_game(hwnd, s, None) { message(hwnd, &e.to_string()); }
                }
                0
            }
            WM_TIMER => {
                if controller.close_pending.replace(false) {
                    stop(s, true);
                }
                match tick(s) {
                    Ok(true) => {
                        drop(guard);
                        DestroyWindow(hwnd);
                        return 0;
                    }
                    Err(e) => {
                        s.stopping = false;
                        s.quitting = false;
                        if s.error.as_ref() != Some(&e.to_string()) {
                            message(hwnd, &e.to_string());
                        }
                        s.error = Some(e.to_string());
                    }
                    _ => {}
                }
                icon(hwnd, s, false);
                0
            }
            WM_CLOSE => {
                stop(s, true);
                PostMessageW(hwnd, WM_TIMER, 1, 0);
                0
            }
            _ => DefWindowProcW(hwnd, msg, w, l),
        }
    }
    pub fn tray(root: &Path) -> Result<()> {
        fs::create_dir_all(root)?;
        let root = std::path::absolute(root)?;
        let _lock = lock_file(&root, "tray.lock")?;
        let welcome = Database::open(&root.join("agent.db"))?.games()?.is_empty();
        let s = Box::new(Controller {
            close_pending: std::cell::Cell::new(false),
            state: std::cell::RefCell::new(State {
                root,
                child: None,
                icon_added: false,
                sync_job: None,
                stopping: false,
                quitting: false,
                stop_attempts: 0,
                error: None,
            }),
        });
        let class = wide("PlayLogAgentTrayWindow");
        unsafe {
            let h = GetModuleHandleW(null());
            ensure!(!h.is_null(), "module handle unavailable");
            let mut wc: WNDCLASSW = zeroed();
            wc.hInstance = h;
            wc.lpfnWndProc = Some(wnd);
            wc.lpszClassName = class.as_ptr();
            ensure!(RegisterClassW(&wc) != 0, "register tray window failed");
            let hwnd = CreateWindowExW(
                0,
                class.as_ptr(),
                wide("PlayLog Agent").as_ptr(),
                0,
                0,
                0,
                0,
                0,
                null_mut(),
                null_mut(),
                h,
                null(),
            );
            ensure!(!hwnd.is_null(), "create tray window failed");
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, (&*s as *const Controller) as isize);
            icon(hwnd, &mut s.state.borrow_mut(), false);
            if !s.state.borrow().icon_added {
                DestroyWindow(hwnd);
                bail!("tray notification icon unavailable")
            }
            FreeConsole();
            ensure!(SetTimer(hwnd, 1, 1000, None) != 0, "无法启动托盘计时器");
            start(&mut s.state.borrow_mut())?;
            if welcome {
                PostMessageW(hwnd, WELCOME, 0, 0);
            }
            let mut msg: MSG = zeroed();
            loop {
                let r = GetMessageW(&mut msg, null_mut(), 0, 0);
                if r == 0 {
                    break;
                }
                if r < 0 {
                    let _ = request_stop(&s.state.borrow().root);
                    DestroyWindow(hwnd);
                    bail!("tray message loop failed")
                }
                TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }
        }
        Ok(())
    }
}
