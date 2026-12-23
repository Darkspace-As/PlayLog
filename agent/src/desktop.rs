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
pub use windows::{autostart, tray};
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

#[cfg(windows)]
mod windows {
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
            status == ERROR_SUCCESS && typ == REG_SZ && len > 0 && len <= 65536 && len % 2 == 0,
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
        let Some(key) = startup_key(set == Some(true) || set == Some(false))? else {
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
    struct State {
        root: PathBuf,
        child: Option<Child>,
        icon_added: bool,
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
    fn stop(s: &State) -> Result<()> {
        if active(&s.root)? {
            let _ = spawn(&s.root, &["stop"])?;
        }
        Ok(())
    }
    fn status(s: &State) -> String {
        let running = active(&s.root).ok();
        let state = match running {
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
            let latest = syncs.iter().filter_map(|t| t.last_success).max();
            Ok(format!("{state}\n当前游戏：{}\n已关闭场次：{}\n同步目标：{enabled} · 待重试：{errors}\n上次同步检查 UTC 秒：{}",if titles.is_empty()||running!=Some(true){"无".into()}else{titles.join("、")},stats.closed_sessions,latest.map(|x|x.to_string()).unwrap_or_else(||"无".into())))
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
        let tip = wide(if running {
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
    fn add_game(hwnd: HWND, s: &State) -> Result<()> {
        let mut buffer = vec![0u16; 32768];
        let filter = wide("Windows 游戏程序\0*.exe\0\0");
        let mut ofn: OPENFILENAMEW = unsafe { zeroed() };
        ofn.lStructSize = size_of::<OPENFILENAMEW>() as u32;
        ofn.hwndOwner = hwnd;
        ofn.lpstrFilter = filter.as_ptr();
        ofn.lpstrFile = buffer.as_mut_ptr();
        ofn.nMaxFile = buffer.len() as u32;
        ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
        if unsafe { GetOpenFileNameW(&mut ofn) } == 0 {
            return Ok(());
        }
        let len = buffer.iter().position(|&x| x == 0).unwrap_or(buffer.len());
        let path = PathBuf::from(String::from_utf16(&buffer[..len])?);
        ensure!(
            path.is_file()
                && path
                    .extension()
                    .and_then(|x| x.to_str())
                    .is_some_and(|x| x.eq_ignore_ascii_case("exe")),
            "select a valid game EXE"
        );
        let title = path
            .file_stem()
            .and_then(|x| x.to_str())
            .context("invalid executable name")?;
        let key = process::executable_key(&path).context("cannot identify executable")?;
        let prompt = wide(&format!(
            "将该 EXE 确认为游戏：{title}？\n仅观察运行时间，不会启动游戏。"
        ));
        if unsafe {
            MessageBoxW(
                hwnd,
                prompt.as_ptr(),
                wide("添加游戏").as_ptr(),
                MB_YESNO | MB_ICONQUESTION,
            )
        } != IDYES
        {
            return Ok(());
        }
        let mut db = Database::open(&s.root.join("agent.db"))?;
        db.register(Some(title), Some("Local"), None, &key)?;
        message(hwnd, "游戏已登记。后续直接运行即可记录。");
        Ok(())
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
            (MENU_DISCOVER, "重新扫描平台候选"),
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
            MENU_STOP => stop(s),
            MENU_ADD => add_game(hwnd, s),
            MENU_DISCOVER => spawn(&s.root, &["discover-save", "--source", "auto"]).map(|_| {
                message(
                    hwnd,
                    "已请求平台扫描。用 candidates 查看并 confirm 确认候选。",
                );
            }),
            MENU_SYNC => spawn(&s.root, &["sync-now-all"]).map(|_| {
                message(hwnd, "已请求同步。查看状态可了解完成情况。");
            }),
            MENU_FOLDER => {
                ShellExecuteW(
                    hwnd,
                    wide("open").as_ptr(),
                    wide_path(&s.root).as_ptr(),
                    null(),
                    null(),
                    SW_SHOWNORMAL,
                );
                Ok(())
            }
            MENU_SETTINGS => {
                message(hwnd,"在 PowerShell 运行 playlog-agent --help。\n用 capture-add 配置媒体与存档；sync-config / sync-enable 配置同步范围；archive-policy 配置配额；identities 确认游戏。\n托盘不保存密码、不直接操作手机。");
                Ok(())
            }
            MENU_AUTOSTART => (|| {
                let old = autostart(&s.root, None)?;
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
        if result.is_err() {
            message(hwnd, "操作未完成。请检查本地权限、配置或记录器状态。")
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
        let ptr = GetWindowLongPtrW(hwnd, GWLP_USERDATA) as *const std::cell::RefCell<State>;
        if ptr.is_null() {
            return DefWindowProcW(hwnd, msg, w, l);
        }
        let Ok(mut guard) = (&*ptr).try_borrow_mut() else {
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
            WM_TIMER => {
                if let Some(c) = s.child.as_mut() {
                    if c.try_wait().ok().flatten().is_some() {
                        s.child = None;
                    }
                }
                icon(hwnd, s, false);
                0
            }
            WM_CLOSE => {
                let _ = stop(s);
                drop(guard);
                DestroyWindow(hwnd);
                0
            }
            _ => DefWindowProcW(hwnd, msg, w, l),
        }
    }
    pub fn tray(root: &Path) -> Result<()> {
        fs::create_dir_all(root)?;
        let root = root.canonicalize()?;
        let _lock = lock_file(&root, "tray.lock")?;
        let _db = Database::open(&root.join("agent.db"))?;
        let s = Box::new(std::cell::RefCell::new(State {
            root,
            child: None,
            icon_added: false,
        }));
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
            SetWindowLongPtrW(
                hwnd,
                GWLP_USERDATA,
                (&*s as *const std::cell::RefCell<State>) as isize,
            );
            icon(hwnd, &mut s.borrow_mut(), false);
            if !s.borrow().icon_added {
                DestroyWindow(hwnd);
                bail!("tray notification icon unavailable")
            }
            FreeConsole();
            let _ = start(&mut s.borrow_mut());
            SetTimer(hwnd, 1, 2000, None);
            let mut msg: MSG = zeroed();
            loop {
                let r = GetMessageW(&mut msg, null_mut(), 0, 0);
                if r == 0 {
                    break;
                }
                if r < 0 {
                    let _ = stop(&s.borrow());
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
