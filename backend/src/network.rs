use crate::protocol::{BtEntry, Emitter, Event, WifiEntry};
use std::collections::HashSet;
use std::io::Write;
use std::process::{Command as ProcCommand, Stdio};
use std::sync::atomic::{AtomicBool, AtomicI32, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

fn run_cmd_stdout(bin: &str, args: &[&str]) -> String {
    ProcCommand::new(bin)
        .args(args)
        .stderr(Stdio::null())
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).to_string())
        .unwrap_or_default()
}

pub fn query_and_emit_network_status(emitter: &Emitter, last_bt_mac: &Arc<Mutex<String>>) {
    let wifi_radio = run_cmd_stdout("nmcli", &["radio", "wifi"]).trim().to_lowercase();
    let wifi_enabled = wifi_radio == "enabled";

    let mut wifi_connected = false;
    let mut wifi_ssid = String::new();
    let mut wifi_signal = 0;
    let mut wifi_freq = "2412.0".to_string();
    let mut wifi_security = "WPA2".to_string();

    if wifi_enabled {
        // NOTE: `--rescan no` ensures zero active radio scans during background status checks!
        let wifi_out = run_cmd_stdout(
            "nmcli",
            &[
                "-t",
                "-f",
                "in-use,ssid,signal,freq,security",
                "dev",
                "wifi",
                "list",
                "--rescan",
                "no",
            ],
        );
        for line in wifi_out.lines() {
            if let Some(rest) = line.strip_prefix("*:") {
                let parts: Vec<&str> = rest.split(':').collect();
                if !parts.is_empty() {
                    wifi_connected = true;
                    wifi_ssid = if parts[0].is_empty() {
                        "Wi-Fi".to_string()
                    } else {
                        parts[0].to_string()
                    };
                    wifi_signal = parts.get(1).and_then(|s| s.parse::<i32>().ok()).unwrap_or(78);
                    let freq_raw = parts
                        .get(2)
                        .unwrap_or(&"2412")
                        .replace("MHz", "")
                        .replace("mhz", "")
                        .trim()
                        .to_string();
                    wifi_freq = if freq_raw.contains('.') {
                        freq_raw
                    } else {
                        format!("{}.0", freq_raw)
                    };
                    let sec_raw = parts.get(3).unwrap_or(&"WPA2").trim();
                    wifi_security = if sec_raw.is_empty() {
                        "WPA2".to_string()
                    } else {
                        sec_raw.split_whitespace().next().unwrap_or("WPA2").to_string()
                    };
                    break;
                }
            }
        }
    }

    let ip_out = run_cmd_stdout("ip", &["-4", "-o", "addr", "show", "up", "scope", "global"]);
    let wifi_ip = ip_out
        .lines()
        .next()
        .and_then(|l| l.split_whitespace().nth(3))
        .and_then(|cidr| cidr.split('/').next())
        .unwrap_or("127.0.0.1")
        .to_string();

    // Bluetooth status
    let bt_show = run_cmd_stdout("bluetoothctl", &["show"]);
    let bt_enabled = bt_show
        .lines()
        .any(|l| l.trim().eq_ignore_ascii_case("Powered: yes"));
    let bt_ctrl_mac = bt_show
        .lines()
        .next()
        .and_then(|l| l.split_whitespace().nth(1))
        .unwrap_or("No Device")
        .to_string();

    let mut bt_connected = false;
    let mut bt_device_mac = bt_ctrl_mac;
    let mut bt_device_name = String::new();
    let mut bt_battery = -1;

    if bt_enabled {
        let conn = run_cmd_stdout("bluetoothctl", &["devices", "Connected"]);
        if let Some(first) = conn.lines().next() {
            let mut parts = first.split_whitespace();
            if parts.next() == Some("Device") {
                if let Some(mac) = parts.next() {
                    let name: String = parts.collect::<Vec<&str>>().join(" ");
                    bt_connected = true;
                    bt_device_mac = mac.to_string();
                    bt_device_name = if name.is_empty() {
                        mac.to_string()
                    } else {
                        name
                    };

                    let info = run_cmd_stdout("bluetoothctl", &["info", mac]);
                    for line in info.lines() {
                        if line.contains("Battery Percentage:") {
                            if let (Some(l), Some(r)) = (line.find('('), line.find(')')) {
                                if r > l + 1 {
                                    if let Ok(b) = line[l + 1..r].trim().parse::<i32>() {
                                        bt_battery = b;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    if let Ok(mut guard) = last_bt_mac.lock() {
        *guard = if bt_connected {
            bt_device_mac.clone()
        } else {
            String::new()
        };
    }

    emitter.emit(&Event::NetworkStatus {
        wifi_enabled,
        wifi_connected,
        wifi_ssid,
        wifi_signal,
        wifi_freq,
        wifi_security,
        wifi_ip,
        bt_enabled,
        bt_connected,
        bt_device_name,
        bt_device_mac,
        bt_battery,
    });
}

/// On-demand Wi-Fi / Bluetooth scan (ONLY invoked when NetworkPage is open or user clicks Scan).
pub fn run_network_scan_async(
    emitter: Emitter,
    mode: String,
    last_bt_mac: Arc<Mutex<String>>,
    scanning_flag: Arc<AtomicBool>,
) {
    if scanning_flag.swap(true, Ordering::SeqCst) {
        return; // Scan already in progress
    }
    thread::spawn(move || {
        emitter.emit(&Event::NetworkScan {
            scanning: true,
            wifi_list: None,
            bt_list: None,
        });

        let mut wifi_list = Vec::new();
        let mut bt_list = Vec::new();

        if mode == "wifi" || mode == "all" {
            let out = run_cmd_stdout(
                "nmcli",
                &[
                    "-t",
                    "-f",
                    "in-use,ssid,signal,bars,security",
                    "dev",
                    "wifi",
                    "list",
                    "--rescan",
                    "yes",
                ],
            );
            for line in out.lines().take(14) {
                let p: Vec<&str> = line.split(':').collect();
                if p.len() >= 3 && !p[1].trim().is_empty() {
                    wifi_list.push(WifiEntry {
                        active: p[0] == "*",
                        ssid: p[1].trim().to_string(),
                        signal: p[2].parse::<i32>().unwrap_or(70),
                        bars: p.get(3).unwrap_or(&"▂▄▆_").to_string(),
                        security: p.get(4).unwrap_or(&"WPA2").to_string(),
                    });
                }
            }
        }

        if mode == "bluetooth" || mode == "all" {
            let _ = ProcCommand::new("bluetoothctl")
                .args(["--timeout", "4", "scan", "on"])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();

            let paired_out = run_cmd_stdout("bluetoothctl", &["devices", "Paired"]);
            let all_out = run_cmd_stdout("bluetoothctl", &["devices"]);
            let active_mac = last_bt_mac.lock().map(|g| g.clone()).unwrap_or_default();

            let mut paired_set = HashSet::new();
            for line in paired_out.lines() {
                let mut parts = line.split_whitespace();
                if parts.next() == Some("Device") {
                    if let Some(mac) = parts.next() {
                        paired_set.insert(mac.to_string());
                    }
                }
            }

            let mut seen = HashSet::new();
            for line in paired_out.lines().chain(all_out.lines()) {
                let mut parts = line.split_whitespace();
                if parts.next() != Some("Device") {
                    continue;
                }
                let Some(mac) = parts.next() else { continue };
                if !seen.insert(mac.to_string()) {
                    continue;
                }
                let name = parts.collect::<Vec<&str>>().join(" ");
                if name.is_empty() || name == mac.replace(':', "-") {
                    continue;
                }
                bt_list.push(BtEntry {
                    mac: mac.to_string(),
                    name,
                    paired: paired_set.contains(mac),
                    active: !active_mac.is_empty() && mac == active_mac,
                });
            }
        }

        query_and_emit_network_status(&emitter, &last_bt_mac);
        emitter.emit(&Event::NetworkScan {
            scanning: false,
            wifi_list: if mode == "wifi" || mode == "all" {
                Some(wifi_list)
            } else {
                None
            },
            bt_list: if mode == "bluetooth" || mode == "all" {
                Some(bt_list)
            } else {
                None
            },
        });
        scanning_flag.store(false, Ordering::SeqCst);
    });
}

pub fn toggle_wifi(enabled: bool, emitter: &Emitter, last_bt_mac: &Arc<Mutex<String>>) {
    let _ = ProcCommand::new("nmcli")
        .args(["radio", "wifi", if enabled { "on" } else { "off" }])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
    query_and_emit_network_status(emitter, last_bt_mac);
}

pub fn toggle_bt(enabled: bool, emitter: &Emitter, last_bt_mac: &Arc<Mutex<String>>) {
    if enabled {
        let _ = ProcCommand::new("rfkill")
            .args(["unblock", "bluetooth"])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
    let _ = ProcCommand::new("bluetoothctl")
        .args(["power", if enabled { "on" } else { "off" }])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
    query_and_emit_network_status(emitter, last_bt_mac);
}

pub fn connect_wifi(ssid: String, emitter: Emitter, last_bt_mac: Arc<Mutex<String>>) {
    thread::spawn(move || {
        let _ = ProcCommand::new("nmcli")
            .args(["dev", "wifi", "connect", &ssid])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        query_and_emit_network_status(&emitter, &last_bt_mac);
    });
}

pub fn connect_bt(mac: String, emitter: Emitter, last_bt_mac: Arc<Mutex<String>>) {
    thread::spawn(move || {
        let _ = ProcCommand::new("bluetoothctl")
            .args(["pair", &mac])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        let _ = ProcCommand::new("bluetoothctl")
            .args(["trust", &mac])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        let _ = ProcCommand::new("bluetoothctl")
            .args(["connect", &mac])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        query_and_emit_network_status(&emitter, &last_bt_mac);
    });
}

pub fn disconnect_bt(mac: String, emitter: Emitter, last_bt_mac: Arc<Mutex<String>>) {
    thread::spawn(move || {
        let _ = ProcCommand::new("bluetoothctl")
            .args(["disconnect", &mac])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        query_and_emit_network_status(&emitter, &last_bt_mac);
    });
}

pub fn unpair_bt(mac: String, emitter: Emitter, last_bt_mac: Arc<Mutex<String>>) {
    thread::spawn(move || {
        let _ = ProcCommand::new("bluetoothctl")
            .args(["remove", &mac])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        query_and_emit_network_status(&emitter, &last_bt_mac);
    });
}

pub fn copy_clipboard(text: String) {
    thread::spawn(move || {
        if let Ok(mut child) = ProcCommand::new("wl-copy")
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
        {
            if let Some(mut stdin) = child.stdin.take() {
                let _ = stdin.write_all(text.as_bytes());
            }
            let _ = child.wait();
        }
    });
}

/// Low-frequency background network status watcher (15s idle, immediate when NetworkPage opens).
pub fn spawn_network_watcher(
    emitter: Emitter,
    poll_trigger: Arc<AtomicI32>,
    last_bt_mac: Arc<Mutex<String>>,
) {
    thread::spawn(move || {
        query_and_emit_network_status(&emitter, &last_bt_mac);
        let mut ticks = 0u32;
        loop {
            thread::sleep(Duration::from_secs(1));
            ticks += 1;
            let forced = poll_trigger.swap(0, Ordering::Relaxed) > 0;
            if forced || ticks >= 15 {
                ticks = 0;
                query_and_emit_network_status(&emitter, &last_bt_mac);
            }
        }
    });
}
