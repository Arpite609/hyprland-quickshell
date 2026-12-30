use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::io::{self, Write};
use std::sync::{Arc, Mutex};

/// Outgoing NDJSON events from Rust daemon -> Quickshell QML (stdout)
#[derive(Debug, Clone, Serialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum Event {
    Brightness {
        level: i32,
        user_triggered: bool,
    },
    LockState {
        caps: bool,
        num: bool,
        initial: bool,
    },
    Audio {
        volume: i32,
        muted: bool,
        sink_name: String,
    },
    AudioStreams {
        streams: Vec<AudioStream>,
    },
    Battery {
        level: i32,
        charging: bool,
        status_text: String,
        power_profile: String,
    },
    NetworkStatus {
        wifi_enabled: bool,
        wifi_connected: bool,
        wifi_ssid: String,
        wifi_signal: i32,
        wifi_freq: String,
        wifi_security: String,
        wifi_ip: String,
        bt_enabled: bool,
        bt_connected: bool,
        bt_device_name: String,
        bt_device_mac: String,
        bt_battery: i32,
    },
    NetworkScan {
        scanning: bool,
        wifi_list: Option<Vec<WifiEntry>>,
        bt_list: Option<Vec<BtEntry>>,
    },
    Monitor {
        name: String,
        resolution: String,
        refresh: String,
        scale: f64,
    },
    Media {
        players: Vec<MediaPlayerInfo>,
        app_counts: HashMap<String, usize>,
        playing_count: usize,
    },
    Lyrics {
        title: String,
        artist: String,
        loading: bool,
        status: String,
        synced: bool,
        lines: Vec<LyricLine>,
    },
    Weather {
        city: String,
        temp_c: f64,
        feels_c: f64,
        humidity: i32,
        wind_kmh: f64,
        condition: String,
        forecasts: Vec<WeatherForecastDay>,
    },
    WallFolders {
        base_dir: String,
        folders: Vec<WallFolder>,
    },
    WallImages {
        folder: String,
        images: Vec<String>,
    },
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct AudioStream {
    pub id: String,
    pub name: String,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct WifiEntry {
    pub active: bool,
    pub ssid: String,
    pub signal: i32,
    pub bars: String,
    pub security: String,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct BtEntry {
    pub mac: String,
    pub name: String,
    pub paired: bool,
    pub active: bool,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct MediaPlayerInfo {
    pub instance: String,
    #[serde(rename = "baseApp")]
    pub base_app: String,
    #[serde(rename = "badgeName")]
    pub badge_name: String,
    #[serde(rename = "appInstanceIndex")]
    pub app_instance_index: usize,
    #[serde(rename = "appTotalCount")]
    pub app_total_count: usize,
    pub status: String,
    pub pos: f64,
    pub length: f64,
    pub title: String,
    pub artist: String,
    #[serde(rename = "artUrl")]
    pub art_url: String,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
    pub struct LyricWord {
        pub time: f64,
        pub end: f64,
        pub text: String,
    }

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct LyricLine {
    pub time: f64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub end_time: Option<f64>,
    pub lyric: String,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub words: Vec<LyricWord>,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct WeatherInterval {
    pub time: String,
    #[serde(rename = "tempC")]
    pub temp_c: f64,
    pub icon: String,
    pub deg: i32,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct WeatherForecastDay {
    #[serde(rename = "dayName")]
    pub day_name: String,
    pub condition: String,
    #[serde(rename = "tempC")]
    pub temp_c: f64,
    #[serde(rename = "windKmh")]
    pub wind_kmh: f64,
    pub humidity: i32,
    #[serde(rename = "rainProb")]
    pub rain_prob: i32,
    #[serde(rename = "feelsC")]
    pub feels_c: f64,
    pub intervals: Vec<WeatherInterval>,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct WallFolder {
    pub path: String,
    pub name: String,
    pub preview: String,
}

/// Incoming NDJSON commands from Quickshell QML -> Rust daemon (stdin)
#[derive(Debug, Deserialize)]
#[serde(tag = "cmd", rename_all = "snake_case")]
pub enum Command {
    SetView {
        view: String,
        expanded: bool,
    },
    AdjustVolume {
        delta: i32,
        max: Option<i32>,
    },
    SetVolume {
        value: i32,
        max: Option<i32>,
    },
    ToggleMute,
    AdjustBrightness {
        delta: i32,
    },
    SetBrightness {
        value: i32,
    },
    SetPowerProfile {
        profile: String,
    },
    ToggleIdleInhibitor {
        enabled: bool,
    },
    ToggleBatterySaver {
        enabled: bool,
    },
    ToggleWifi {
        enabled: bool,
    },
    ToggleBt {
        enabled: bool,
    },
    ConnectWifi {
        ssid: String,
    },
    ConnectBt {
        mac: String,
    },
    DisconnectBt {
        mac: String,
    },
    UnpairBt {
        mac: String,
    },
    ScanNetwork {
        mode: String,
    },
    PollSystem,
    CopyClipboard {
        text: String,
    },
    PlaySound {
        file: String,
        fallback_event: Option<String>,
    },
    HyprWorkspace {
        id: i32,
    },
    HyprMonitorScale {
        monitor: String,
        scale: f64,
    },
    HyprNightLight {
        enabled: bool,
    },
    HyprQueryMonitor,
    MediaAction {
        player: String,
        action: String,
    },
    MediaSeek {
        player: String,
        position: f64,
    },
    MediaRefresh,
    FetchLyrics {
        title: String,
        artist: String,
        #[serde(default)]
        duration: Option<f64>,
    },
    FetchWeather {
        force: Option<bool>,
    },
    WallScanFolders {
        dir: String,
    },
    WallScanImages {
        folder: String,
    },
    WallApply {
        path: String,
    },
}

/// Thread-safe stdout NDJSON emitter
#[derive(Clone)]
pub struct Emitter {
    out: Arc<Mutex<io::BufWriter<io::Stdout>>>,
}

impl Emitter {
    pub fn new() -> Self {
        Self {
            out: Arc::new(Mutex::new(io::BufWriter::new(io::stdout()))),
        }
    }

    pub fn emit(&self, event: &Event) {
        if let Ok(line) = serde_json::to_string(event) {
            if let Ok(mut guard) = self.out.lock() {
                let _ = guard.write_all(line.as_bytes());
                let _ = guard.write_all(b"\n");
                let _ = guard.flush();
            }
        }
    }
}
