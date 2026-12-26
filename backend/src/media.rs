use crate::protocol::{Emitter, Event, MediaPlayerInfo};
use std::collections::HashMap;
use std::io::{BufRead, BufReader};
use std::process::{Command as ProcCommand, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

fn extract_base_app(raw: &str) -> String {
    raw.split('.').next().unwrap_or("").to_lowercase()
}

fn format_player_badge(raw: &str) -> String {
    let base = extract_base_app(raw);
    match base.as_str() {
        "" => String::new(),
        "firefox" => "Firefox".to_string(),
        "chromium" => "Chromium".to_string(),
        "chrome" => "Chrome".to_string(),
        "brave" => "Brave".to_string(),
        "zen" => "Zen".to_string(),
        "vivaldi" => "Vivaldi".to_string(),
        "opera" => "Opera".to_string(),
        "edge" => "Edge".to_string(),
        "spotify" => "Spotify".to_string(),
        "vlc" => "VLC".to_string(),
        "mpv" => "mpv".to_string(),
        other => {
            let mut chars = other.chars();
            match chars.next() {
                Some(c) => c.to_uppercase().collect::<String>() + chars.as_str(),
                None => String::new(),
            }
        }
    }
}

fn sanitize_art_url(raw: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        String::new()
    } else if trimmed.starts_with('/') {
        format!("file://{}", trimmed)
    } else {
        trimmed.to_string()
    }
}

/// Fetches a single consolidated MPRIS snapshot across all players and emits structured JSON.
pub fn query_and_emit_media(emitter: &Emitter, has_playing: &Arc<AtomicBool>) {
    let out = ProcCommand::new("playerctl")
        .args([
            "-a",
            "metadata",
            "--format",
            "{{playerName}}#|#{{status}}#|#{{position}}#|#{{mpris:length}}#|#{{title}}#|#{{artist}}#|#{{mpris:artUrl}}",
        ])
        .stderr(Stdio::null())
        .output();

    let raw = match out {
        Ok(o) if o.status.success() => String::from_utf8_lossy(&o.stdout).trim().to_string(),
        _ => String::new(),
    };

    if raw.is_empty() {
        has_playing.store(false, Ordering::Relaxed);
        emitter.emit(&Event::Media {
            players: Vec::new(),
            app_counts: HashMap::new(),
            playing_count: 0,
        });
        return;
    }

    let lines: Vec<&str> = raw.lines().filter(|l| !l.trim().is_empty()).collect();
    let mut active = Vec::new();
    let mut paused = Vec::new();
    let mut stopped = Vec::new();
    let mut counts: HashMap<String, usize> = HashMap::new();

    for line in &lines {
        let parts: Vec<&str> = line.split("#|#").collect();
        if parts.len() < 3 {
            continue;
        }
        let inst = parts[0].trim();
        if inst.is_empty() {
            continue;
        }
        let status = parts[1].trim();
        let raw_pos = parts[2].trim().parse::<f64>().unwrap_or(0.0).max(0.0);
        let pos = if raw_pos > 100_000.0 {
            raw_pos / 1_000_000.0
        } else {
            raw_pos
        };
        let raw_len = parts
            .get(3)
            .and_then(|s| s.trim().parse::<f64>().ok())
            .unwrap_or(0.0)
            .max(0.0);
        let length = if raw_len > 100_000.0 {
            raw_len / 1_000_000.0
        } else {
            raw_len
        };
        let pos = if length > 0.0 { pos.min(length) } else { pos };
        let raw_title = parts.get(4).map(|s| s.trim()).unwrap_or("");
        let raw_artist = parts.get(5).map(|s| s.trim()).unwrap_or("");
        let raw_art = parts.get(6).map(|s| s.trim()).unwrap_or("");

        if status == "Stopped" && raw_title.is_empty() && raw_artist.is_empty() && lines.len() > 1 {
            continue;
        }

        let base_app = extract_base_app(inst);
        let count_entry = counts.entry(base_app.clone()).or_insert(0);
        *count_entry += 1;
        let app_idx = *count_entry;
        let badge = format_player_badge(inst);

        let info = MediaPlayerInfo {
            instance: inst.to_string(),
            base_app,
            badge_name: badge.clone(),
            app_instance_index: app_idx,
            app_total_count: 1,
            status: status.to_string(),
            pos,
            length,
            title: if raw_title.is_empty() {
                format!("{} Media", badge)
            } else {
                raw_title.to_string()
            },
            artist: if raw_artist.is_empty() {
                badge
            } else {
                raw_artist.to_string()
            },
            art_url: sanitize_art_url(raw_art),
        };

        match status {
            "Playing" => active.push(info),
            "Paused" => paused.push(info),
            _ => stopped.push(info),
        }
    }

    let playing_count = active.len();
    has_playing.store(playing_count > 0, Ordering::Relaxed);

    let mut combined = Vec::with_capacity(active.len() + paused.len() + stopped.len());
    combined.extend(active);
    combined.extend(paused);
    combined.extend(stopped);

    for p in &mut combined {
        p.app_total_count = *counts.get(&p.base_app).unwrap_or(&1);
    }

    emitter.emit(&Event::Media {
        players: combined,
        app_counts: counts,
        playing_count,
    });
}

/// Event-driven MPRIS follower (`playerctl -a -F`) — zero 1-second polling when idle!
pub fn spawn_media_watcher(emitter: Emitter, has_playing: Arc<AtomicBool>) {
    let emitter_sync = emitter.clone();
    let playing_sync = has_playing.clone();

    // Gentle 5s drift-correction sync ONLY when a player is actively Playing
    thread::spawn(move || loop {
        thread::sleep(Duration::from_secs(2));
        if playing_sync.load(Ordering::Relaxed) {
            query_and_emit_media(&emitter_sync, &playing_sync);
        }
    });

    // Primary event-driven follower
    thread::spawn(move || {
        query_and_emit_media(&emitter, &has_playing);

        loop {
            let child = ProcCommand::new("playerctl")
                .args([
                    "-a",
                    "-F",
                    "metadata",
                    "--format",
                    "{{playerName}}|{{status}}|{{title}}|{{artist}}",
                ])
                .stdout(Stdio::piped())
                .stderr(Stdio::null())
                .spawn();

            match child {
                Ok(mut proc_child) => {
                    if let Some(stdout) = proc_child.stdout.take() {
                        let reader = BufReader::new(stdout);
                        let mut last_emit = Instant::now() - Duration::from_secs(1);

                        for _line in reader.lines().map_while(Result::ok) {
                            if last_emit.elapsed() >= Duration::from_millis(90) {
                                last_emit = Instant::now();
                                query_and_emit_media(&emitter, &has_playing);
                            }
                        }
                    }
                    let _ = proc_child.kill();
                    let _ = proc_child.wait();
                }
                Err(_) => {
                    thread::sleep(Duration::from_secs(5));
                }
            }
            thread::sleep(Duration::from_secs(1));
        }
    });
}

pub fn media_action(player: String, action: String, emitter: Emitter, has_playing: Arc<AtomicBool>) {
    thread::spawn(move || {
        if player.is_empty() {
            return;
        }
        let _ = ProcCommand::new("playerctl")
            .args(["-p", &player, &action])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        thread::sleep(Duration::from_millis(80));
        query_and_emit_media(&emitter, &has_playing);
    });
}

pub fn media_seek(player: String, position: f64, emitter: Emitter, has_playing: Arc<AtomicBool>) {
    thread::spawn(move || {
        if player.is_empty() {
            return;
        }
        let _ = ProcCommand::new("playerctl")
            .args(["-p", &player, "position", &format!("{:.2}", position.max(0.0))])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        thread::sleep(Duration::from_millis(120));
        query_and_emit_media(&emitter, &has_playing);
    });
}
