use crate::protocol::{AudioStream, Emitter, Event};
use std::env;
use std::io::{BufRead, BufReader};
use std::path::PathBuf;
use std::process::{Command as ProcCommand, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

#[derive(Default, PartialEq)]
struct LastAudio {
    volume: i32,
    muted: bool,
    sink_name: String,
    initialized: bool,
}

fn query_volume_and_sink() -> Option<(i32, bool, String)> {
    let out = ProcCommand::new("wpctl")
        .env("LC_ALL", "C")
        .args(["get-volume", "@DEFAULT_AUDIO_SINK@"])
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&out.stdout);
    // Expected format: "Volume: 0.65" or "Volume: 0.65 [MUTED]"
    let muted = text.to_ascii_uppercase().contains("[MUTED]");
    let vol_float = text
        .split_whitespace()
        .nth(1)
        .and_then(|s| s.parse::<f64>().ok())
        .unwrap_or(0.0);
    let volume = (vol_float * 100.0).round() as i32;

    let sink_name = ProcCommand::new("wpctl")
        .env("LC_ALL", "C")
        .args(["inspect", "@DEFAULT_AUDIO_SINK@"])
        .output()
        .ok()
        .and_then(|o| {
            let s = String::from_utf8_lossy(&o.stdout);
            for line in s.lines() {
                if line.contains("node.description") {
                    if let Some(first_q) = line.find('"') {
                        let rest = &line[first_q + 1..];
                        if let Some(end_q) = rest.find('"') {
                            return Some(rest[..end_q].trim().to_string());
                        }
                    }
                }
            }
            None
        })
        .unwrap_or_else(|| "Default Speaker".to_string());

    Some((volume.clamp(0, 150), muted, sink_name))
}

pub fn query_audio_streams(emitter: &Emitter) {
    let Ok(out) = ProcCommand::new("wpctl")
        .env("LC_ALL", "C")
        .arg("status")
        .output()
    else {
        return;
    };
    let text = String::from_utf8_lossy(&out.stdout);
    let mut in_audio = false;
    let mut section = "";
    let mut streams = Vec::new();

    for line in text.lines() {
        let trimmed = line.trim();

        if trimmed == "Audio" {
            in_audio = true;
            section = "";
            continue;
        }
        if !in_audio {
            continue;
        }
        if trimmed == "Video" || trimmed == "Settings" {
            break;
        }

        if trimmed.ends_with("Sinks:") {
            section = "sinks";
            continue;
        } else if trimmed.ends_with("Streams:") {
            section = "streams";
            continue;
        } else if trimmed.ends_with("Sources:")
            || trimmed.ends_with("Devices:")
            || trimmed.ends_with("Filters:")
        {
            section = "";
            continue;
        }

        if section.is_empty() {
            continue;
        }

        // Skip tree-only lines or PipeWire port routing lines (e.g. "output_FL > ...")
        if trimmed.is_empty() || trimmed == "│" || trimmed.contains('>') || trimmed.contains('<') {
            continue;
        }

        let is_default = section == "sinks" && trimmed.contains('*');
        let cleaned = trimmed.trim_start_matches(|c: char| !c.is_ascii_digit());
        if let Some(dot) = cleaned.find('.') {
            let id = cleaned[..dot].trim();
            let rest = cleaned[dot + 1..].trim();
            let name = rest.split('[').next().unwrap_or(rest).trim();
            if !id.is_empty() && !name.is_empty() && id.chars().all(|c| c.is_ascii_digit()) {
                let prefix = if section == "sinks" {
                    if is_default { "★ " } else { "󰓃 " }
                } else {
                    "󰋋 "
                };
                streams.push(AudioStream {
                    id: id.to_string(),
                    name: format!("{}{}", prefix, name),
                });
            }
        }
    }

    emitter.emit(&Event::AudioStreams { streams });
}

fn emit_if_changed(emitter: &Emitter, last: &Arc<Mutex<LastAudio>>, force: bool) {
    if let Some((volume, muted, sink_name)) = query_volume_and_sink() {
        if let Ok(mut guard) = last.lock() {
            if force
                || !guard.initialized
                || guard.volume != volume
                || guard.muted != muted
                || guard.sink_name != sink_name
            {
                guard.volume = volume;
                guard.muted = muted;
                guard.sink_name = sink_name.clone();
                guard.initialized = true;
                emitter.emit(&Event::Audio {
                    volume,
                    muted,
                    sink_name,
                });
            }
        }
    }
}

pub fn spawn_audio_watcher(emitter: Emitter, hardware_open: Arc<AtomicBool>) {
    let last = Arc::new(Mutex::new(LastAudio::default()));
    thread::spawn(move || {
        emit_if_changed(&emitter, &last, true);

        loop {
            let child = ProcCommand::new("pactl")
                .arg("subscribe")
                .stdout(Stdio::piped())
                .stderr(Stdio::null())
                .spawn();

            match child {
                Ok(mut proc_child) => {
                    if let Some(stdout) = proc_child.stdout.take() {
                        let reader = BufReader::new(stdout);
                        let mut last_query = Instant::now() - Duration::from_secs(1);
                        let mut last_streams_query = Instant::now() - Duration::from_secs(1);

                        for line in reader.lines().map_while(Result::ok) {
                            if (line.contains("sink") || line.contains("server"))
                                && (line.contains("change") || line.contains("new") || line.contains("remove"))
                            {
                                if last_query.elapsed() >= Duration::from_millis(16) {
                                    last_query = Instant::now();
                                    emit_if_changed(&emitter, &last, false);
                                    if hardware_open.load(Ordering::Relaxed)
                                        && last_streams_query.elapsed() >= Duration::from_millis(500)
                                    {
                                        last_streams_query = Instant::now();
                                        query_audio_streams(&emitter);
                                    }
                                }
                            }
                        }
                    }
                    let _ = proc_child.kill();
                    let _ = proc_child.wait();
                }
                Err(_) => {
                    // Fallback if pactl isn't installed
                    thread::sleep(Duration::from_secs(2));
                    emit_if_changed(&emitter, &last, false);
                }
            }
            thread::sleep(Duration::from_secs(1));
        }
    });
}

pub fn adjust_volume(delta: i32, max: i32, emitter: &Emitter) {
    let max_limit = format!("{:.2}", (max.clamp(100, 200) as f64) / 100.0);
    let step = if delta >= 0 {
        format!("{}%+", delta)
    } else {
        format!("{}%-", delta.unsigned_abs())
    };
    let _ = ProcCommand::new("wpctl")
        .env("LC_ALL", "C")
        .args(["set-volume", "-l", &max_limit, "@DEFAULT_AUDIO_SINK@", &step])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();

    if let Some((volume, muted, sink_name)) = query_volume_and_sink() {
        emitter.emit(&Event::Audio {
            volume,
            muted,
            sink_name,
        });
    }
}

pub fn set_volume(value: i32, max: i32, emitter: &Emitter) {
    let clamped = value.clamp(0, max.clamp(100, 200));
    let frac = format!("{:.2}", clamped as f64 / 100.0);
    let max_limit = format!("{:.2}", (max.clamp(100, 200) as f64) / 100.0);
    let _ = ProcCommand::new("wpctl")
        .env("LC_ALL", "C")
        .args(["set-volume", "-l", &max_limit, "@DEFAULT_AUDIO_SINK@", &frac])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();

    if let Some((volume, muted, sink_name)) = query_volume_and_sink() {
        emitter.emit(&Event::Audio {
            volume,
            muted,
            sink_name,
        });
    }
}

pub fn toggle_mute(emitter: &Emitter) {
    let _ = ProcCommand::new("wpctl")
        .env("LC_ALL", "C")
        .args(["set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();

    if let Some((volume, muted, sink_name)) = query_volume_and_sink() {
        emitter.emit(&Event::Audio {
            volume,
            muted,
            sink_name,
        });
    }
}

fn expand_tilde(path: &str) -> PathBuf {
    if let Some(stripped) = path.strip_prefix("~/") {
        if let Ok(home) = env::var("HOME") {
            return PathBuf::from(home).join(stripped);
        }
    }
    PathBuf::from(path)
}

/// Non-blocking sound playback for FluidToggle bubble-pop effect (replaces per-toggle `sh -c`).
pub fn play_sound_async(file: String, fallback_event: Option<String>) {
    thread::spawn(move || {
        let resolved = expand_tilde(&file);
        if resolved.is_file() {
            let path_str = resolved.to_string_lossy().to_string();
            for (bin, args) in [
                ("pw-play", vec![path_str.as_str()]),
                ("paplay", vec![path_str.as_str()]),
                ("mpv", vec!["--no-video", "--really-quiet", path_str.as_str()]),
                ("ffplay", vec!["-nodisp", "-autoexit", "-loglevel", "quiet", path_str.as_str()]),
            ] {
                if let Ok(status) = ProcCommand::new(bin)
                    .args(&args)
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .status()
                {
                    if status.success() {
                        return;
                    }
                }
            }
        }
        if let Some(ev) = fallback_event {
            let _ = ProcCommand::new("canberra-gtk-play")
                .args(["-i", &ev])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
    });
}
