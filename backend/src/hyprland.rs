use crate::protocol::{Emitter, Event};
use serde_json::Value;
use std::env;
use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::process::{Command as ProcCommand, Stdio};
use std::thread;
use std::time::Duration;

fn hypr_socket_path(socket_name: &str) -> Option<PathBuf> {
    let sig = env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    let runtime = env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".to_string());
    let primary = PathBuf::from(&runtime)
        .join("hypr")
        .join(&sig)
        .join(socket_name);
    if primary.exists() {
        return Some(primary);
    }
    let fallback = PathBuf::from("/tmp")
        .join("hypr")
        .join(&sig)
        .join(socket_name);
    if fallback.exists() {
        return Some(fallback);
    }
    None
}

/// Sends a raw command directly over Hyprland's `.socket.sock` (zero `hyprctl` forks).
pub fn send_command(cmd: &str) -> Option<String> {
    let path = hypr_socket_path(".socket.sock")?;
    let mut stream = UnixStream::connect(path).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_millis(800)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(800)));
    stream.write_all(cmd.as_bytes()).ok()?;
    let mut resp = String::new();
    let _ = stream.read_to_string(&mut resp);
    Some(resp)
}

pub fn dispatch_workspace(id: i32) {
    if !(1..=10).contains(&id) {
        return;
    }
    let _ = send_command(&format!("dispatch workspace {}", id));
}

pub fn set_monitor_scale(monitor: &str, scale: f64) {
    if monitor.is_empty() {
        return;
    }
    let _ = send_command(&format!(
        "keyword monitor {},preferred,auto,{:.2}",
        monitor, scale
    ));
}

pub fn set_battery_saver_visuals(enabled: bool) {
    if enabled {
        let _ = send_command("[[BATCH]]keyword decoration:blur:enabled 0;keyword animations:enabled 0");
    } else {
        let _ = send_command("reload");
    }
}

pub fn set_night_light(enabled: bool) {
    thread::spawn(move || {
        if enabled {
            let status = ProcCommand::new("hyprshade")
                .args(["on", "blue-light-filter"])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
            if status.map(|s| !s.success()).unwrap_or(true) {
                let _ = ProcCommand::new("gammastep")
                    .args(["-O", "4200"])
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .spawn();
            }
        } else {
            let _ = ProcCommand::new("hyprshade")
                .arg("off")
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
            let _ = ProcCommand::new("pkill")
                .args(["-x", "gammastep"])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
    });
}

pub fn query_and_emit_monitor(emitter: &Emitter) {
    let raw = match send_command("j/monitors") {
        Some(r) if !r.trim().is_empty() => r,
        _ => return,
    };
    let Ok(Value::Array(monitors)) = serde_json::from_str::<Value>(&raw) else {
        return;
    };
    if monitors.is_empty() {
        return;
    }
    let focused = monitors
        .iter()
        .find(|m| m.get("focused").and_then(|v| v.as_bool()).unwrap_or(false))
        .unwrap_or(&monitors[0]);

    let name = focused
        .get("name")
        .and_then(|v| v.as_str())
        .unwrap_or("eDP-1")
        .to_string();
    let width = focused.get("width").and_then(|v| v.as_i64()).unwrap_or(1920);
    let height = focused.get("height").and_then(|v| v.as_i64()).unwrap_or(1080);
    let refresh = focused
        .get("refreshRate")
        .and_then(|v| v.as_f64())
        .unwrap_or(60.0)
        .round() as i64;
    let scale = focused
        .get("scale")
        .and_then(|v| v.as_f64())
        .unwrap_or(1.0);

    emitter.emit(&Event::Monitor {
        name,
        resolution: format!("{}x{}", width, height),
        refresh: format!("{}Hz", refresh),
        scale,
    });
}

/// Event-driven Hyprland `.socket2.sock` listener for monitor changes.
pub fn spawn_monitor_watcher(emitter: Emitter) {
    thread::spawn(move || {
        query_and_emit_monitor(&emitter);

        loop {
            let Some(path) = hypr_socket_path(".socket2.sock") else {
                thread::sleep(Duration::from_secs(5));
                continue;
            };
            let Ok(stream) = UnixStream::connect(&path) else {
                thread::sleep(Duration::from_secs(2));
                continue;
            };
            let reader = BufReader::new(stream);
            for line in reader.lines().map_while(Result::ok) {
                if line.starts_with("focusedmon>>")
                    || line.starts_with("monitoradded>>")
                    || line.starts_with("monitorremoved>>")
                    || line.starts_with("configreloaded>>")
                {
                    query_and_emit_monitor(&emitter);
                }
            }
            thread::sleep(Duration::from_secs(1));
        }
    });
}
