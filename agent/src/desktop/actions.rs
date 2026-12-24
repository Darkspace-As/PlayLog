//! Native commands are deliberately explicit. Files and paths shown here stay local.
use super::*;
use crate::discovery::{catalog, steam::Accounts};
use crate::exchange;
use crate::storage::GameInfo;
use windows_sys::Win32::UI::Controls::Dialogs::{
    CommDlgExtendedError, GetSaveFileNameW, OFN_DONTADDTORECENT,
};

pub(super) fn question(hwnd: HWND, text: &str) -> bool {
    unsafe {
        MessageBoxW(
            hwnd,
            wide(text).as_ptr(),
            wide("PlayLog Agent").as_ptr(),
            MB_YESNO | MB_DEFBUTTON2 | MB_ICONQUESTION,
        ) == IDYES
    }
}

fn select_file(hwnd: HWND, save: bool) -> Result<Option<PathBuf>> {
    let mut buffer = vec![0u16; 32768];
    let filter = wide(if save {
        "iPhone PC 档案\0*.zip\0\0"
    } else {
        "Windows 游戏程序\0*.exe\0\0"
    });
    let title = wide(if save {
        "保存到数据目录以外的新 ZIP"
    } else {
        "选择游戏本体，跳过启动器和辅助程序"
    });
    let extension = wide(if save { "zip" } else { "exe" });
    let mut ofn: OPENFILENAMEW = unsafe { zeroed() };
    ofn.lStructSize = size_of::<OPENFILENAMEW>() as u32;
    ofn.hwndOwner = hwnd;
    ofn.lpstrFilter = filter.as_ptr();
    ofn.lpstrFile = buffer.as_mut_ptr();
    ofn.nMaxFile = buffer.len() as u32;
    ofn.lpstrTitle = title.as_ptr();
    ofn.lpstrDefExt = extension.as_ptr();
    ofn.Flags = OFN_DONTADDTORECENT | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
    let ok = unsafe {
        if save {
            let name = wide("PlayLog-PC.zip");
            buffer[..name.len()].copy_from_slice(&name);
            GetSaveFileNameW(&mut ofn)
        } else {
            ofn.Flags |= OFN_FILEMUSTEXIST;
            GetOpenFileNameW(&mut ofn)
        }
    };
    if ok == 0 {
        ensure!(unsafe { CommDlgExtendedError() } == 0, "无法打开文件选择器");
        return Ok(None);
    }
    let len = buffer.iter().position(|&x| x == 0).context("路径过长")?;
    Ok(Some(PathBuf::from(String::from_utf16(&buffer[..len])?)))
}

// Bound the menu height even for large libraries. Cancel never selects a default.
fn choose(hwnd: HWND, labels: &[String]) -> Option<usize> {
    const PAGE: usize = 16;
    let mut start = 0usize;
    loop {
        let id = unsafe {
            let m = CreatePopupMenu();
            if m.is_null() {
                return None;
            }
            if start > 0 {
                AppendMenuW(m, MF_STRING, PAGE + 1, wide("上一页").as_ptr());
            }
            for (i, label) in labels.iter().skip(start).take(PAGE).enumerate() {
                let label = label
                    .chars()
                    .take(96)
                    .collect::<String>()
                    .replace('&', "&&");
                AppendMenuW(m, MF_STRING, i + 1, wide(&label).as_ptr());
            }
            if labels.len() > start + PAGE {
                AppendMenuW(m, MF_STRING, PAGE + 2, wide("下一页").as_ptr());
            }
            let mut p = zeroed();
            GetCursorPos(&mut p);
            SetForegroundWindow(hwnd);
            let id = TrackPopupMenu(
                m,
                TPM_RETURNCMD | TPM_RIGHTBUTTON,
                p.x,
                p.y,
                0,
                hwnd,
                null(),
            ) as usize;
            DestroyMenu(m);
            id
        };
        match id {
            0 => return None,
            1..=PAGE => return Some(start + id - 1),
            x if x == PAGE + 1 => start = start.saturating_sub(PAGE),
            _ => start += PAGE,
        }
    }
}

pub(super) fn add_game(hwnd: HWND, s: &State, existing: Option<&GameInfo>) -> Result<()> {
    let Some(path) = select_file(hwnd, false)? else {
        return Ok(());
    };
    let key = process::registered_executable(&path)
        .context("无法确认游戏。请选择可读取的游戏本体 EXE，避开平台、安装器和启动器。")?;
    let title = path
        .file_stem()
        .and_then(|x| x.to_str())
        .context("文件名无法识别")?;
    let display = existing.map_or(title, |g| g.title.as_str());
    if !question(
        hwnd,
        &format!(
            "将以下程序登记为「{display}」？\n\n{key}\n\n仅观察这个路径。请按平常方式启动游戏。"
        ),
    ) {
        return Ok(());
    }
    let mut db = Database::open(&s.root.join("agent.db"))?;
    if let Some(g) = existing {
        db.attach_installation(&g.game_id, &g.installation_id, &key)?;
    } else {
        db.register(Some(title), Some("Local"), None, &key)?;
    }
    message(
        hwnd,
        "已登记。请确认记录器正在运行，结束后可导出已保存的场次。",
    );
    Ok(())
}

pub(super) fn manage(hwnd: HWND, s: &State) -> Result<()> {
    let mut db = Database::open(&s.root.join("agent.db"))?;
    let games = db.games()?;
    if games.is_empty() {
        return add_game(hwnd, s, None);
    }
    let labels = games
        .iter()
        .map(|g| {
            format!(
                "{} · {} · {} · {}",
                g.title,
                g.platform,
                if g.enabled { "已启用" } else { "已停用" },
                g.installation_id.chars().take(8).collect::<String>()
            )
        })
        .collect::<Vec<_>>();
    let Some(index) = choose(hwnd, &labels) else {
        return Ok(());
    };
    let g = &games[index];
    let action = if g.enabled {
        "停用这款游戏的记录"
    } else {
        "启用这款游戏的记录"
    };
    match choose(hwnd, &[action.into(), "为此次安装追加游戏 EXE".into()]) {
        Some(0) if question(hwnd, &format!("{} · {action}？\n保留历史场次。", g.title)) => {
            db.set_enabled(&g.game_id, !g.enabled)
        }
        Some(1) => add_game(hwnd, s, Some(g)),
        _ => Ok(()),
    }
}

pub(super) fn discover(hwnd: HWND, s: &State) -> Result<()> {
    let found = catalog::scan("auto", None, Accounts::None, None, None)?;
    let mut db = Database::open(&s.root.join("agent.db"))?;
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)?
        .as_secs() as i64;
    db.import_candidates(&found, now)?;
    let list = db
        .candidates()?
        .into_iter()
        .filter(|c| c.confirmed_installation.is_none() && c.last_seen_unix == now)
        .collect::<Vec<_>>();
    if list.is_empty() {
        message(hwnd, "标准平台目录没有新的可用候选。非 Steam、自定义目录或未识别游戏请用「添加本地游戏 EXE」。");
        return Ok(());
    }
    let labels = list
        .iter()
        .map(|c| {
            format!(
                "{} · {} · {}{}",
                c.title,
                c.provider,
                c.executable_name,
                if c.ambiguous { "（有歧义）" } else { "" }
            )
        })
        .collect::<Vec<_>>();
    let Some(index) = choose(hwnd, &labels) else {
        return Ok(());
    };
    let c = &list[index];
    let path: String =
        db.connection()
            .query_row("SELECT exe_key FROM candidates WHERE id=?1", [&c.id], |r| {
                r.get(0)
            })?;
    if question(
        hwnd,
        &format!(
            "{}确认登记「{}」？\n来源：{} · {}\n{}\n\n不会更改平台所有权。",
            if c.ambiguous {
                "多个来源指向同一 EXE，请核实归属。\n"
            } else {
                ""
            },
            c.title,
            c.provider,
            c.product_id.as_deref().unwrap_or("本地"),
            path
        ),
    ) {
        db.confirm_candidate(&c.id, None, None)?;
        message(hwnd, "已绑定此 EXE，其他候选保持未确认。");
    }
    Ok(())
}

pub(super) fn export(hwnd: HWND, s: &State) -> Result<()> {
    let db = Database::open(&s.root.join("agent.db"))?;
    let stats = db.status()?;
    if !question(hwnd, &format!("导出所有游戏及 {} 场已结束记录？\n尚在记录的 {} 场不包含在内。\n\n包含媒体和存档索引、已导入的平台历史，不含原件。ZIP 未加密，请仅发送给自己的 iPhone。",stats.closed_sessions,stats.open_sessions)) { return Ok(()); }
    let Some(path) = select_file(hwnd, true)? else {
        return Ok(());
    };
    ensure!(
        path.extension()
            .is_some_and(|v| v.eq_ignore_ascii_case("zip"))
            && !path.exists(),
        "请输入新的 .zip 文件名，已有文件会保留。"
    );
    let selection = exchange::Selection {
        media: true,
        saves: true,
        history: true,
        ..Default::default()
    };
    let report = exchange::export(&db, &s.root, &path, selection, None)
        .context("导出失败。请选择数据目录外的可写目录和新文件名，检查空间和档案完整性。")?;
    message(hwnd, &format!("已校验 {} 场记录，{} 个存档版本。\n{}\n\n在 iPhone「文件」保存此包，再到 PlayLog 的「PC 游戏档案」预览并导入。",report.sessions,report.save_versions,path.display()));
    Ok(())
}
