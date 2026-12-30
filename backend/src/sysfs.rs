use crate::protocol::{Emitter, Event};
use std::ffi::CString;
use std::fs::{self, File};
use std::io::{Read, Seek, SeekFrom};
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::process::{Command as ProcCommand, Stdio};
use std::sync::atomic::{AtomicI32, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::Duration;

fn find_backlight_dir() -> Option<PathBuf> {
    let entries = fs::read_dir("/sys/class/backlight").ok()?;
    let mut dirs: Vec<PathBuf> = entries
        .filter_map(|e| e.ok().map(|x| x.path()))
        .collect();
    dirs.sort();
    dirs.into_iter().next()
}

fn read_int_file(path: &Path) -> Option<i64> {
    fs::read_to_string(path).ok()?.trim().parse::<i64>().ok()
}

fn read_brightness_pct(dir: &Path, max_brightness: i64) -> Option<i32> {
    let actual = read_int_file(&dir.join("actual_brightness"))
        .or_else(|| read_int_file(&dir.join("brightness")))?;
    if max_brightness <= 0 {
        return None;
    }
    let pct = ((actual as f64 / max_brightness as f64) * 100.0).round() as i32;
    Some(pct.clamp(0, 100))
}

/// Zero-fork, Linux `inotify`-driven backlight watcher.
pub fn spawn_brightness_watcher(emitter: Emitter) {
    thread::spawn(move || {
        let Some(dir) = find_backlight_dir() else {
            return;
        };
        let max_b = read_int_file(&dir.join("max_brightness")).unwrap_or(100);
        let mut last_pct = -1;

        if let Some(p) = read_brightness_pct(&dir, max_b) {
            last_pct = p;
            emitter.emit(&Event::Brightness {
                level: p,
                user_triggered: false,
            });
        }

        let target_path = if dir.join("actual_brightness").exists() {
            dir.join("actual_brightness")
        } else {
            dir.join("brightness")
        };

        // Use native Linux inotify_init1(IN_CLOEXEC)
        let fd = unsafe { libc::inotify_init1(libc::IN_CLOEXEC) };
        if fd < 0 {
            // Fallback: low-overhead in-process sysfs read (zero forks)
            loop {
                thread::sleep(Duration::from_millis(500));
                if let Some(p) = read_brightness_pct(&dir, max_b) {
                    if p != last_pct {
                        last_pct = p;
                        emitter.emit(&Event::Brightness {
                            level: p,
                            user_triggered: true,
                        });
                    }
                }
            }
        }

        let c_path = CString::new(target_path.as_os_str().as_bytes()).ok();
        let wd = match c_path {
            Some(cp) => unsafe {
                libc::inotify_add_watch(
                    fd,
                    cp.as_ptr(),
                    libc::IN_MODIFY | libc::IN_CLOSE_WRITE,
                )
            },
            None => -1,
        };

        if wd < 0 {
            unsafe { libc::close(fd) };
            return;
        }

        let mut buf = [0u8; 512];
        loop {
            let n = unsafe {
                libc::read(fd, buf.as_mut_ptr() as *mut libc::c_void, buf.len())
            };
            if n <= 0 {
                thread::sleep(Duration::from_millis(200));
                continue;
            }
            if let Some(p) = read_brightness_pct(&dir, max_b) {
                if p != last_pct {
                    last_pct = p;
                    emitter.emit(&Event::Brightness {
                        level: p,
                        user_triggered: true,
                    });
                }
            }
        }
    });
}

pub fn set_brightness(target: i32, emitter: &Emitter) {
    let clamped = target.clamp(1, 100);
    let _ = ProcCommand::new("brightnessctl")
        .args(["set", &format!("{}%", clamped)])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
    if let Some(dir) = find_backlight_dir() {
        let max_b = read_int_file(&dir.join("max_brightness")).unwrap_or(100);
        if let Some(p) = read_brightness_pct(&dir, max_b) {
            emitter.emit(&Event::Brightness {
                level: p,
                user_triggered: true,
            });
        }
    }
}

pub fn adjust_brightness(delta: i32, emitter: &Emitter) {
    let op = if delta >= 0 { "+" } else { "-" };
    let step = delta.unsigned_abs();
    let _ = ProcCommand::new("brightnessctl")
        .args(["set", &format!("{}%{}", step, op)])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
    if let Some(dir) = find_backlight_dir() {
        let max_b = read_int_file(&dir.join("max_brightness")).unwrap_or(100);
        if let Some(p) = read_brightness_pct(&dir, max_b) {
            emitter.emit(&Event::Brightness {
                level: p,
                user_triggered: true,
            });
        }
    }
}

fn find_led_brightness(suffix: &str) -> Option<PathBuf> {
    let entries = fs::read_dir("/sys/class/leds").ok()?;
    for entry in entries.flatten() {
        let name = entry.file_name();
        let s = name.to_string_lossy();
        if s.ends_with(suffix) {
            let p = entry.path().join("brightness");
            if p.exists() {
                return Some(p);
            }
        }
    }
    None
}

fn read_open_led(file: &mut File) -> bool {
    let mut buf = [0u8; 8];
    if file.seek(SeekFrom::Start(0)).is_err() {
        return false;
    }
    match file.read(&mut buf) {
        Ok(n) if n > 0 => buf[0] != b'0',
        _ => false,
    }
}

/// Zero-fork CapsLock / NumLock watcher using persistent open sysfs FDs (~1µs per check).
pub fn spawn_lock_watcher(emitter: Emitter) {
    thread::spawn(move || {
        let mut caps_file = find_led_brightness("::capslock").and_then(|p| File::open(p).ok());
        let mut num_file = find_led_brightness("::numlock").and_then(|p| File::open(p).ok());

        if caps_file.is_none() && num_file.is_none() {
            return;
        }

        let mut last_caps = caps_file.as_mut().map(read_open_led).unwrap_or(false);
        let mut last_num = num_file.as_mut().map(read_open_led).unwrap_or(false);

        emitter.emit(&Event::LockState {
            caps: last_caps,
            num: last_num,
            initial: true,
        });

        loop {
            thread::sleep(Duration::from_millis(200));
            let caps = caps_file.as_mut().map(read_open_led).unwrap_or(false);
            let num = num_file.as_mut().map(read_open_led).unwrap_or(false);
            if caps != last_caps || num != last_num {
                last_caps = caps;
                last_num = num;
                emitter.emit(&Event::LockState {
                    caps,
                    num,
                    initial: false,
                });
            }
        }
    });
}

fn find_battery_dir() -> Option<PathBuf> {
    let entries = fs::read_dir("/sys/class/power_supply").ok()?;
    for entry in entries.flatten() {
        let p = entry.path();
        if let Ok(t) = fs::read_to_string(p.join("type")) {
            if t.trim().eq_ignore_ascii_case("battery") {
                return Some(p);
            }
        }
    }
    None
}

fn format_hours(hours: f64) -> String {
    if !hours.is_finite() || hours <= 0.0 || hours > 99.0 {
        return String::new();
    }
    let total_mins = (hours * 60.0).round() as i64;
    let h = total_mins / 60;
    let m = total_mins % 60;
    if h > 0 {
        format!("{}h {}m", h, m)
    } else {
        format!("{}m", m)
    }
}

fn get_power_profile() -> String {
    ProcCommand::new("powerprofilesctl")
        .arg("get")
        .output()
        .ok()
        .and_then(|o| {
            if o.status.success() {
                let s = String::from_utf8_lossy(&o.stdout).trim().to_string();
                if !s.is_empty() { Some(s) } else { None }
            } else {
                None
            }
        })
        .unwrap_or_else(|| "balanced".to_string())
}

pub fn set_power_profile(profile: &str, emitter: &Emitter, last_profile: &Arc<std::sync::Mutex<String>>) {
    let _ = ProcCommand::new("powerprofilesctl")
        .args(["set", profile])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
    read_and_emit_battery(emitter, last_profile);
}

pub fn set_idle_inhibited(inhibit: bool) {
    let sig = if inhibit { "-STOP" } else { "-CONT" };
    let _ = ProcCommand::new("pkill")
        .args([sig, "-x", "hypridle"])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

fn find_ac_online() -> Option<bool> {
    let entries = fs::read_dir("/sys/class/power_supply").ok()?;
    let mut found_mains = false;
    for entry in entries.flatten() {
        let p = entry.path();
        if let Ok(t) = fs::read_to_string(p.join("type")) {
            if t.trim().eq_ignore_ascii_case("mains") {
                found_mains = true;
                if read_int_file(&p.join("online")).unwrap_or(0) != 0 {
                    return Some(true);
                }
            }
        }
    }
    if found_mains { Some(false) } else { None }
}

fn emit_battery_with_profile(emitter: &Emitter, profile: String) {
    let Some(bat_dir) = find_battery_dir() else {
        emitter.emit(&Event::Battery {
            level: 100,
            charging: true,
            status_text: "AC Power".to_string(),
            power_profile: profile,
        });
        return;
    };

    let level = read_int_file(&bat_dir.join("capacity"))
        .unwrap_or(100)
        .clamp(0, 100) as i32;
    let status_raw = fs::read_to_string(bat_dir.join("status"))
        .unwrap_or_else(|_| "Discharging".to_string())
        .trim()
        .to_lowercase();

    // Mains `online` flips instantly in sysfs, avoiding EC status lag on USB-C PD
    let charging = match find_ac_online() {
        Some(online) => online,
        None => matches!(
            status_raw.as_str(),
            "charging" | "full" | "fully-charged" | "not charging"
        ),
    };

    let mut time_str = String::new();
    let energy_now = read_int_file(&bat_dir.join("energy_now"))
        .or_else(|| read_int_file(&bat_dir.join("charge_now")));
    let energy_full = read_int_file(&bat_dir.join("energy_full"))
        .or_else(|| read_int_file(&bat_dir.join("charge_full")));
    let power_now = read_int_file(&bat_dir.join("power_now"))
        .or_else(|| read_int_file(&bat_dir.join("current_now")));

    if let (Some(now), Some(full), Some(rate)) = (energy_now, energy_full, power_now) {
        if rate > 0 {
            if !charging {
                let hrs = now as f64 / rate as f64;
                let f = format_hours(hrs);
                if !f.is_empty() {
                    time_str = format!("{} left", f);
                }
            } else if full > now {
                let hrs = (full - now) as f64 / rate as f64;
                let f = format_hours(hrs);
                if !f.is_empty() {
                    time_str = format!("{} to full", f);
                }
            }
        }
    }

    let status_text = if !time_str.is_empty() {
        time_str
    } else if status_raw == "full" || (charging && level >= 100) {
        "Full".to_string()
    } else if charging {
        "Charging".to_string()
    } else {
        "On Battery".to_string()
    };

    emitter.emit(&Event::Battery {
        level,
        charging,
        status_text,
        power_profile: profile,
    });
}

pub fn read_and_emit_battery(emitter: &Emitter, last_profile: &Arc<std::sync::Mutex<String>>) {
    let profile = get_power_profile();
    if let Ok(mut guard) = last_profile.lock() {
        *guard = profile.clone();
    }
    emit_battery_with_profile(emitter, profile);
}

fn read_cached_profile(last_profile: &Arc<std::sync::Mutex<String>>) -> String {
    last_profile
        .lock()
        .map(|g| g.clone())
        .unwrap_or_else(|_| "balanced".to_string())
}

fn open_uevent_socket() -> Option<i32> {
    unsafe {
        let fd = libc::socket(
            libc::AF_NETLINK,
            libc::SOCK_RAW | libc::SOCK_CLOEXEC,
            libc::NETLINK_KOBJECT_UEVENT,
        );
        if fd < 0 {
            return None;
        }
        let mut addr: libc::sockaddr_nl = std::mem::zeroed();
        addr.nl_family = libc::AF_NETLINK as libc::sa_family_t;
        addr.nl_pid = std::process::id();
        addr.nl_groups = 1; // kernel uevent broadcast group

        if libc::bind(
            fd,
            &addr as *const libc::sockaddr_nl as *const libc::sockaddr,
            std::mem::size_of::<libc::sockaddr_nl>() as libc::socklen_t,
        ) < 0
        {
            libc::close(fd);
            return None;
        }
        Some(fd)
    }
}

/// Instant kernel uevent-driven battery & AC watcher (zero-fork on plug/unplug).
pub fn spawn_battery_watcher(
    emitter: Emitter,
    poll_trigger: Arc<AtomicI32>,
    last_profile: Arc<std::sync::Mutex<String>>,
) {
    thread::spawn(move || {
        read_and_emit_battery(&emitter, &last_profile);
        let uevent_fd = open_uevent_socket();
        let mut buf = [0u8; 4096];
        let mut ticks = 0u32;

        loop {
            let mut got_power_uevent = false;

            if let Some(fd) = uevent_fd {
                let mut pfd = libc::pollfd {
                    fd,
                    events: libc::POLLIN,
                    revents: 0,
                };
                let ret = unsafe { libc::poll(&mut pfd, 1, 1000) };
                if ret > 0 && (pfd.revents & libc::POLLIN) != 0 {
                    let n = unsafe {
                        libc::recv(fd, buf.as_mut_ptr() as *mut libc::c_void, buf.len(), 0)
                    };
                    if n > 0 {
                        let slice = &buf[..n as usize];
                        if slice.windows(12).any(|w| w == b"power_supply") {
                            got_power_uevent = true;
                        }
                    }
                } else {
                    ticks += 1;
                }
            } else {
                thread::sleep(Duration::from_secs(1));
                ticks += 1;
            }

            let forced = poll_trigger.swap(0, Ordering::Relaxed) > 0;

            if got_power_uevent {
                // Emit immediately using cached profile (zero subprocess fork delay)
                emit_battery_with_profile(&emitter, read_cached_profile(&last_profile));
                ticks = 0;
            } else if forced || ticks >= 15 {
                ticks = 0;
                read_and_emit_battery(&emitter, &last_profile);
            }
        }
    });
}