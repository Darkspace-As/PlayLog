//! Read-only adapters. No injection, memory reads, key logging or credentials.
use crate::core::{ObservedProcess, ProcessKey, Rules, Snapshot};
use std::path::Path;

/// Normalize the same absolute Windows native path spelling returned by
/// QueryFullProcessImageNameW and std::fs::canonicalize. Do not match basename.
pub fn executable_key(path: &Path) -> Option<String> {
    if !path.is_absolute() {
        return None;
    }
    let value = path.to_str()?;
    #[cfg(windows)]
    {
        let normalized = if let Some(unc) = value.strip_prefix(r"\\?\UNC\") {
            format!(r"\\{unc}")
        } else {
            value.strip_prefix(r"\\?\").unwrap_or(value).to_owned()
        };
        Some(normalized.to_lowercase())
    }
    #[cfg(not(windows))]
    {
        Some(value.to_owned())
    }
}

/// Registration is explicit and normalized to the actual existing file.
pub fn registered_executable(path: &Path) -> anyhow::Result<String> {
    let canonical = path.canonicalize()?;
    anyhow::ensure!(canonical.is_file(), "selected executable is not a file");
    #[cfg(windows)]
    anyhow::ensure!(
        crate::discovery::catalog::allowed_exe(&canonical),
        "choose the game EXE, not a launcher, installer or helper"
    );
    executable_key(&canonical)
        .ok_or_else(|| anyhow::anyhow!("unsupported executable path encoding"))
}

#[cfg(windows)]
mod native {
    use super::*;
    use std::{ffi::OsString, mem::size_of, os::windows::ffi::OsStringExt, path::PathBuf};
    use windows_sys::Win32::{
        Foundation::{
            CloseHandle, GetLastError, ERROR_NO_MORE_FILES, FILETIME, HANDLE, INVALID_HANDLE_VALUE,
        },
        System::{
            Diagnostics::ToolHelp::{
                CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, PROCESSENTRY32W,
                TH32CS_SNAPPROCESS,
            },
            Threading::{
                GetProcessTimes, OpenProcess, QueryFullProcessImageNameW,
                PROCESS_QUERY_LIMITED_INFORMATION,
            },
        },
        UI::WindowsAndMessaging::{GetForegroundWindow, GetWindowThreadProcessId},
    };

    struct Handle(HANDLE);
    impl Drop for Handle {
        fn drop(&mut self) {
            // Handle is constructed only after checking both invalid values.
            unsafe {
                CloseHandle(self.0);
            }
        }
    }

    fn query(pid: u32) -> Option<ObservedProcess> {
        let raw = unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid) };
        if raw.is_null() || raw == INVALID_HANDLE_VALUE {
            return None;
        }
        let h = Handle(raw);
        let zero = FILETIME {
            dwLowDateTime: 0,
            dwHighDateTime: 0,
        };
        let (mut creation, mut exit, mut kernel, mut user) = (zero, zero, zero, zero);
        if unsafe { GetProcessTimes(h.0, &mut creation, &mut exit, &mut kernel, &mut user) } == 0 {
            return None;
        }
        let created =
            (u64::from(creation.dwHighDateTime) << 32) | u64::from(creation.dwLowDateTime);
        let mut buffer = vec![0u16; 32768];
        let mut n = buffer.len() as u32;
        if unsafe { QueryFullProcessImageNameW(h.0, 0, buffer.as_mut_ptr(), &mut n) } == 0 {
            return None;
        }
        if usize::try_from(n).ok()? > buffer.len() {
            return None;
        }
        let path = PathBuf::from(OsString::from_wide(&buffer[..n as usize]));
        Some(ObservedProcess {
            key: ProcessKey { pid, created },
            executable_key: executable_key(&path)?,
        })
    }

    pub fn snapshot(rules: &Rules) -> Snapshot {
        let names: std::collections::BTreeSet<_> = rules
            .keys()
            .filter_map(|s| Path::new(s).file_name()?.to_str())
            .collect();
        use windows_sys::Win32::System::RemoteDesktop::ProcessIdToSessionId;
        let mut current = 0;
        if unsafe { ProcessIdToSessionId(std::process::id(), &mut current) } == 0 {
            return Snapshot::default();
        }
        let raw = unsafe { CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) };
        if raw.is_null() || raw == INVALID_HANDLE_VALUE {
            return Snapshot::default();
        }
        let h = Handle(raw);
        let mut entry: PROCESSENTRY32W = unsafe { std::mem::zeroed() };
        entry.dwSize = size_of::<PROCESSENTRY32W>() as u32;
        if unsafe { Process32FirstW(h.0, &mut entry) } == 0 {
            return Snapshot::default();
        }
        let mut result = Snapshot::default();
        loop {
            let pid = entry.th32ProcessID;
            // ToolHelp basenames only prefilter. Never open unrelated
            // processes to read their paths. Only full path matches count.
            let n = entry
                .szExeFile
                .iter()
                .position(|c| *c == 0)
                .unwrap_or(entry.szExeFile.len());
            let name = String::from_utf16_lossy(&entry.szExeFile[..n]).to_lowercase();
            if names.contains(name.as_str()) {
                let mut session = 0;
                if unsafe { ProcessIdToSessionId(pid, &mut session) } == 0 {
                    result.unresolved_pids.insert(pid);
                } else if session == current {
                    if let Some(mut p) = query(pid) {
                        // A shortcut may refer to a short DOS directory name.
                        if !rules.contains_key(&p.executable_key) {
                            if let Ok(actual) = registered_executable(Path::new(&p.executable_key))
                            {
                                p.executable_key = actual;
                            }
                        }
                        if rules.contains_key(&p.executable_key) {
                            result.processes.push(p);
                        }
                    } else {
                        result.unresolved_pids.insert(pid);
                    }
                }
            }
            if unsafe { Process32NextW(h.0, &mut entry) } == 0 {
                // Check failure immediately, before another OS call changes the error.
                result.complete = unsafe { GetLastError() } == ERROR_NO_MORE_FILES;
                break;
            }
        }
        // Lock screen / secure desktop: process identity is still observable,
        // but the foreground must not be credited to the last game window.
        use windows_sys::Win32::System::StationsAndDesktops::{
            CloseDesktop, OpenInputDesktop, DESKTOP_READOBJECTS,
        };
        let desktop = unsafe { OpenInputDesktop(0, 0, DESKTOP_READOBJECTS) };
        if desktop.is_null() {
            return result;
        }
        unsafe {
            CloseDesktop(desktop);
        }
        let hwnd = unsafe { GetForegroundWindow() };
        let mut foreground = 0u32;
        if !hwnd.is_null() && unsafe { GetWindowThreadProcessId(hwnd, &mut foreground) } != 0 {
            if foreground != 0 {
                result.foreground_pid = Some(foreground);
            }
        }
        result
    }
}

// Linux is solely a real-process test adapter for the portable core.
// The first supported product target is Windows, not a Linux release.
#[cfg(target_os = "linux")]
mod native {
    use super::*;
    use std::fs;

    /// /proc/pid/stat has a parenthesized command that may contain spaces or ')'.
    /// Fields after the last ')' start with state (field 3). Start time is field 22.
    fn start_ticks(stat: &str) -> Option<u64> {
        stat.rsplit_once(')')?
            .1
            .split_whitespace()
            .nth(19)?
            .parse()
            .ok()
    }

    fn query(pid: u32) -> Option<ObservedProcess> {
        let base = format!("/proc/{pid}");
        let stat = fs::read_to_string(format!("{base}/stat")).ok()?;
        let created = start_ticks(&stat)?;
        let path = fs::read_link(format!("{base}/exe")).ok()?;
        // Recheck start time to avoid associating a reused PID with the old stat.
        let again = fs::read_to_string(format!("{base}/stat")).ok()?;
        if start_ticks(&again)? != created {
            return None;
        }
        Some(ObservedProcess {
            key: ProcessKey { pid, created },
            executable_key: executable_key(&path)?,
        })
    }

    pub fn snapshot() -> Snapshot {
        let Ok(entries) = fs::read_dir("/proc") else {
            return Snapshot::default();
        };
        let mut out = Snapshot {
            complete: true,
            ..Snapshot::default()
        };
        for item in entries {
            let Ok(entry) = item else {
                out.complete = false;
                break;
            };
            let Some(pid) = entry
                .file_name()
                .to_str()
                .and_then(|s| s.parse::<u32>().ok())
            else {
                continue;
            };
            if let Some(p) = query(pid) {
                out.processes.push(p);
            } else {
                out.unresolved_pids.insert(pid);
            }
        }
        out
    }

    #[cfg(test)]
    mod tests {
        use super::*;
        #[test]
        fn stat_command_can_have_parentheses() {
            let fields = (4..=21)
                .map(|n| n.to_string())
                .collect::<Vec<_>>()
                .join(" ");
            assert_eq!(
                start_ticks(&format!("123 (weird ) name) S {fields} 98765 0")),
                Some(98765)
            );
        }
    }
}

pub fn snapshot_for(rules: &Rules) -> Snapshot {
    #[cfg(windows)]
    {
        native::snapshot(rules)
    }
    #[cfg(target_os = "linux")]
    {
        let mut s = native::snapshot();
        s.processes
            .retain(|p| rules.contains_key(&p.executable_key));
        s
    }
    #[cfg(not(any(windows, target_os = "linux")))]
    {
        Snapshot::default()
    }
}
