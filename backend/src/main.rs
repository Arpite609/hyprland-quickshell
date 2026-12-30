mod audio;
mod hyprland;
mod media;
mod network;
mod protocol;
mod sysfs;
mod wallpaper;
mod web;

use protocol::{Command, Emitter};
use std::io::{self, BufRead};
use std::sync::atomic::{AtomicBool, AtomicI32, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;

fn main() {
    let emitter = Emitter::new();

    // Shared coordination flags
    let hardware_open = Arc::new(AtomicBool::new(false));
    let battery_poll_trigger = Arc::new(AtomicI32::new(0));
    let network_poll_trigger = Arc::new(AtomicI32::new(0));
    let network_scanning = Arc::new(AtomicBool::new(false));
    let media_has_playing = Arc::new(AtomicBool::new(false));
    let last_power_profile = Arc::new(Mutex::new("balanced".to_string()));
    let last_bt_mac = Arc::new(Mutex::new(String::new()));
    let web_cache = web::WebCache::new();

    // Spawn event-driven background watchers (zero shell loops, zero idle polling)
    sysfs::spawn_brightness_watcher(emitter.clone());
    sysfs::spawn_lock_watcher(emitter.clone());
    sysfs::spawn_battery_watcher(
        emitter.clone(),
        battery_poll_trigger.clone(),
        last_power_profile.clone(),
    );
    audio::spawn_audio_watcher(emitter.clone(), hardware_open.clone());
    network::spawn_network_watcher(
        emitter.clone(),
        network_poll_trigger.clone(),
        last_bt_mac.clone(),
    );
    hyprland::spawn_monitor_watcher(emitter.clone());
    media::spawn_media_watcher(emitter.clone(), media_has_playing.clone());

    // Read NDJSON commands from Quickshell on stdin.
    // When Quickshell closes, stdin reaches EOF and the daemon exits cleanly.
    let stdin = io::stdin();
    for line in stdin.lock().lines().map_while(Result::ok) {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let Ok(cmd) = serde_json::from_str::<Command>(trimmed) else {
            continue;
        };

        match cmd {
            Command::SetView { view, expanded } => {
                let is_hw = expanded && view == "hardware";
                hardware_open.store(is_hw, Ordering::Relaxed);
                if is_hw {
                    let e = emitter.clone();
                    thread::spawn(move || audio::query_audio_streams(&e));
                }
                if expanded && view == "power" {
                    battery_poll_trigger.store(1, Ordering::Relaxed);
                }
                if expanded && view == "network" {
                    network_poll_trigger.store(1, Ordering::Relaxed);
                }
                if expanded && view == "calendar" {
                    web::fetch_weather_async(web_cache.clone(), emitter.clone(), false);
                }
            }
            Command::AdjustVolume { delta, max } => {
                let e = emitter.clone();
                let m = max.unwrap_or(150);
                thread::spawn(move || audio::adjust_volume(delta, m, &e));
            }
            Command::SetVolume { value, max } => {
                let e = emitter.clone();
                let m = max.unwrap_or(150);
                thread::spawn(move || audio::set_volume(value, m, &e));
            }
            Command::ToggleMute => {
                let e = emitter.clone();
                thread::spawn(move || audio::toggle_mute(&e));
            }
            Command::AdjustBrightness { delta } => {
                let e = emitter.clone();
                thread::spawn(move || sysfs::adjust_brightness(delta, &e));
            }
            Command::SetBrightness { value } => {
                let e = emitter.clone();
                thread::spawn(move || sysfs::set_brightness(value, &e));
            }
            Command::SetPowerProfile { profile } => {
                let e = emitter.clone();
                let lp = last_power_profile.clone();
                thread::spawn(move || sysfs::set_power_profile(&profile, &e, &lp));
            }
            Command::ToggleIdleInhibitor { enabled } => {
                thread::spawn(move || sysfs::set_idle_inhibited(enabled));
            }
            Command::ToggleBatterySaver { enabled } => {
                let e = emitter.clone();
                let lp = last_power_profile.clone();
                thread::spawn(move || {
                    hyprland::set_battery_saver_visuals(enabled);
                    let target = if enabled { "power-saver" } else { "balanced" };
                    sysfs::set_power_profile(target, &e, &lp);
                });
            }
            Command::ToggleWifi { enabled } => {
                let e = emitter.clone();
                let mac = last_bt_mac.clone();
                thread::spawn(move || network::toggle_wifi(enabled, &e, &mac));
            }
            Command::ToggleBt { enabled } => {
                let e = emitter.clone();
                let mac = last_bt_mac.clone();
                thread::spawn(move || network::toggle_bt(enabled, &e, &mac));
            }
            Command::ConnectWifi { ssid } => {
                network::connect_wifi(ssid, emitter.clone(), last_bt_mac.clone());
            }
            Command::ConnectBt { mac } => {
                network::connect_bt(mac, emitter.clone(), last_bt_mac.clone());
            }
            Command::DisconnectBt { mac } => {
                network::disconnect_bt(mac, emitter.clone(), last_bt_mac.clone());
            }
            Command::UnpairBt { mac } => {
                network::unpair_bt(mac, emitter.clone(), last_bt_mac.clone());
            }
            Command::ScanNetwork { mode } => {
                network::run_network_scan_async(
                    emitter.clone(),
                    mode,
                    last_bt_mac.clone(),
                    network_scanning.clone(),
                );
            }
            Command::PollSystem => {
                battery_poll_trigger.store(1, Ordering::Relaxed);
                network_poll_trigger.store(1, Ordering::Relaxed);
            }
            Command::CopyClipboard { text } => {
                network::copy_clipboard(text);
            }
            Command::PlaySound {
                file,
                fallback_event,
            } => {
                audio::play_sound_async(file, fallback_event);
            }
            Command::HyprWorkspace { id } => {
                hyprland::dispatch_workspace(id);
            }
            Command::HyprMonitorScale { monitor, scale } => {
                hyprland::set_monitor_scale(&monitor, scale);
            }
            Command::HyprNightLight { enabled } => {
                hyprland::set_night_light(enabled);
            }
            Command::HyprQueryMonitor => {
                let e = emitter.clone();
                thread::spawn(move || hyprland::query_and_emit_monitor(&e));
            }
            Command::MediaAction { player, action } => {
                media::media_action(player, action, emitter.clone(), media_has_playing.clone());
            }
            Command::MediaSeek { player, position } => {
                media::media_seek(player, position, emitter.clone(), media_has_playing.clone());
            }
            Command::MediaRefresh => {
                let e = emitter.clone();
                let hp = media_has_playing.clone();
                thread::spawn(move || media::query_and_emit_media(&e, &hp));
            }
            Command::FetchLyrics {
                title,
                artist,
                duration,
            } => {
                web::fetch_lyrics_async(web_cache.clone(), emitter.clone(), title, artist, duration);
            }
            Command::FetchWeather { force } => {
                web::fetch_weather_async(
                    web_cache.clone(),
                    emitter.clone(),
                    force.unwrap_or(false),
                );
            }
            Command::WallScanFolders { dir } => {
                wallpaper::scan_folders(dir, emitter.clone());
            }
            Command::WallScanImages { folder } => {
                wallpaper::scan_images(folder, emitter.clone());
            }
            Command::WallApply { path } => {
                wallpaper::apply_wallpaper(path);
            }
        }
    }
}
