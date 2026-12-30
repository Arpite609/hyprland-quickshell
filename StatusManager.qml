import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: statusManagerRoot
    visible: false
    width: 0
    height: 0

    // ---------------------------------------------------------
    // SIGNALS FOR EVENT-DRIVEN HARDWARE & SUBSYSTEM UPDATES
    // ---------------------------------------------------------
    signal brightnessHardwareChanged(int level)
    signal lockKeyChanged(string keyName, bool active)
    signal batteryEventTriggered(int level, bool charging, string reason, string statusText)
    signal mediaUpdated()
    signal lyricsReceived(var payload)
    signal weatherReceived(var payload)
    signal wallFoldersReceived(var payload)
    signal wallImagesReceived(var payload)

    // ---------------------------------------------------------
    // SYSTEM STATES: POWER & BATTERY
    // ---------------------------------------------------------
    property int batteryLevel: 100
    property bool isCharging: false
    property string statusText: "Calculating..."
    property string powerProfile: "balanced"
    property bool idleInhibited: false
    property bool batterySaverActive: false
    property bool _batteryInitialized: false
    property int _lastLowBatAlertTier: 100

    // ---------------------------------------------------------
    // SYSTEM STATES: HARDWARE & AUDIO
    // ---------------------------------------------------------
    property int brightnessLevel: 100
    property int volumeLevel: 100
    property bool isMuted: false
    readonly property int maxVolumeLevel: 150
    readonly property bool isVolZeroOrMuted: isMuted || volumeLevel <= 0
    property double lastVolumeAdjustTime: 0
    property string defaultAudioSinkName: "Default Speaker"
    property var audioStreamsList: []

    // ---------------------------------------------------------
    // SYSTEM STATES: LOCK KEYS
    // ---------------------------------------------------------
    property bool capsLockActive: false
    property bool numLockActive: false

    // ---------------------------------------------------------
    // SYSTEM STATES: NETWORK & BLUETOOTH
    // ---------------------------------------------------------
    property bool wifiConnected: false
    property bool wifiEnabled: true
    property string wifiSsid: ""
    property string wifiIp: "127.0.0.1"
    property string wifiFreq: "2412.0"
    property string wifiSecurity: "WPA2"
    property int wifiSignalPercent: 0
    property var scannedWifiList: []

    property bool btEnabled: false
    property bool btConnected: false
    property string btDeviceName: ""
    property string btDeviceMac: ""
    property int btBatteryLevel: -1
    property string btAudioProfile: "Hi-Fi (A2DP)"
    property var scannedBtList: []

    property bool isExpanded: false
    property string activeCard: "network"
    property string networkTabMode: "wifi"
    property bool isScanningNetwork: false

    // ---------------------------------------------------------
    // SYSTEM STATES: HYPRLAND MONITOR
    // ---------------------------------------------------------
    property string monitorName: "eDP-1"
    property string monitorResolution: "1920x1080"
    property string monitorRefresh: "60Hz"
    property real monitorScale: 1.0

    // ---------------------------------------------------------
    // SYSTEM STATES: MEDIA (MPRIS) & WEATHER
    // ---------------------------------------------------------
    property var mediaPlayers: []
    property var mediaAppCounts: ({})
    property int mediaPlayingCount: 0
    readonly property bool hasActiveMedia: mediaPlayers.length > 0
    readonly property bool isAnyMediaPlaying: mediaPlayingCount > 0
    property var weatherData: null

    // Notify Rust backend when active card/expansion changes so it gates heavy queries
    onIsExpandedChanged: notifyViewState()
    onActiveCardChanged: notifyViewState()

    function notifyViewState() {
        sendCmd({
            cmd: "set_view",
            view: activeCard || "collapsed",
            expanded: isExpanded
        });
    }

    // ---------------------------------------------------------
    // SINGLE PERSISTENT RUST BACKEND DAEMON (NDJSON STDIO)
    // ---------------------------------------------------------
    readonly property string configDir: {
        let u = Qt.resolvedUrl(".").toString();
        return u.startsWith("file://") ? u.substring(7) : u;
    }

    Process {
        id: rustDaemon
        running: true
        stdinEnabled: true
        command: [
            "sh", "-c",
            "DIR=\"" + statusManagerRoot.configDir + "\"; " +
            "if [ -x \"$DIR/bin/qs-shell-daemon\" ]; then exec \"$DIR/bin/qs-shell-daemon\"; " +
            "elif [ -x \"$DIR/backend/target/release/qs-shell-daemon\" ]; then exec \"$DIR/backend/target/release/qs-shell-daemon\"; " +
            "elif command -v qs-shell-daemon >/dev/null 2>&1; then exec qs-shell-daemon; " +
            "else echo '{\"type\":\"error\",\"msg\":\"qs-shell-daemon not built\"}' >&2; exit 1; fi"
        ]

        stdout: SplitParser {
            onRead: (line) => {
                let raw = line ? line.trim() : "";
                if (!raw) return;
                try {
                    let ev = JSON.parse(raw);
                    statusManagerRoot.handleDaemonEvent(ev);
                } catch (e) {}
            }
        }

        onExited: (code) => {
            if (code !== 0) {
                daemonRestartTimer.restart();
            }
        }
    }

    Timer {
        id: daemonRestartTimer
        interval: 2500
        repeat: false
        onTriggered: {
            if (!rustDaemon.running) rustDaemon.running = true;
        }
    }

    function sendCmd(obj) {
        if (!rustDaemon.running) return;
        try {
            rustDaemon.write(JSON.stringify(obj) + "\n");
        } catch (e) {}
    }

    function handleDaemonEvent(ev) {
        if (!ev || !ev.type) return;

        switch (ev.type) {
        case "brightness":
            if (ev.level !== brightnessLevel) {
                brightnessLevel = ev.level;
            }
            if (ev.user_triggered) {
                brightnessHardwareChanged(ev.level);
            }
            break;

        case "lock_state":
            if (ev.initial) {
                capsLockActive = !!ev.caps;
                numLockActive = !!ev.num;
            } else {
                if (!!ev.caps !== capsLockActive) {
                    capsLockActive = !!ev.caps;
                    lockKeyChanged("caps", capsLockActive);
                } else if (!!ev.num !== numLockActive) {
                    numLockActive = !!ev.num;
                    lockKeyChanged("num", numLockActive);
                }
            }
            break;

        case "audio":
            if (Date.now() - lastVolumeAdjustTime >= 90) {
                volumeLevel = Math.max(0, Math.min(maxVolumeLevel, ev.volume));
                isMuted = !!ev.muted;
            }
            if (ev.sink_name) defaultAudioSinkName = ev.sink_name;
            break;

        case "audio_streams":
            audioStreamsList = ev.streams || [];
            break;

        case "battery": {
            let newLevel = Math.max(0, Math.min(100, ev.level));
            let newCharging = !!ev.charging;
            let newStatus = ev.status_text || (newCharging ? "Charging" : "On Battery");

            let prevCharging = isCharging;
            let prevLevel = batteryLevel;

            batteryLevel = newLevel;
            isCharging = newCharging;
            statusText = newStatus;
            if (ev.power_profile) powerProfile = ev.power_profile;

            if (!_batteryInitialized) {
                _batteryInitialized = true;
                if (!newCharging && newLevel < 30) {
                    _lastLowBatAlertTier = newLevel <= 10 ? 10 : (newLevel <= 20 ? 20 : 30);
                    batteryEventTriggered(newLevel, false, "low", newStatus);
                }
            } else if (newCharging !== prevCharging) {
                if (newCharging) {
                    _lastLowBatAlertTier = 100;
                    batteryEventTriggered(newLevel, true, "plugged", newStatus);
                } else {
                    let reason = newLevel < 30 ? "low" : "unplugged";
                    if (newLevel < 30) {
                        _lastLowBatAlertTier = newLevel <= 10 ? 10 : (newLevel <= 20 ? 20 : 30);
                    }
                    batteryEventTriggered(newLevel, false, reason, newStatus);
                }
            } else if (!newCharging && newLevel < 30) {
                let tier = newLevel <= 10 ? 10 : (newLevel <= 20 ? 20 : 30);
                if (prevLevel >= 30 || tier < _lastLowBatAlertTier) {
                    _lastLowBatAlertTier = tier;
                    batteryEventTriggered(newLevel, false, "low", newStatus);
                }
            } else if (newLevel >= 30) {
                _lastLowBatAlertTier = 100;
            }
            break;
        }

        case "network_status":
            wifiEnabled = !!ev.wifi_enabled;
            wifiConnected = !!ev.wifi_connected;
            wifiSsid = ev.wifi_ssid || "";
            wifiSignalPercent = ev.wifi_signal || 0;
            wifiFreq = ev.wifi_freq || "2412.0";
            wifiSecurity = ev.wifi_security || "WPA2";
            wifiIp = ev.wifi_ip || "127.0.0.1";
            btEnabled = !!ev.bt_enabled;
            btConnected = !!ev.bt_connected;
            btDeviceName = ev.bt_device_name || "";
            btDeviceMac = ev.bt_device_mac || "No Device";
            btBatteryLevel = (typeof ev.bt_battery === "number") ? ev.bt_battery : -1;
            break;

        case "network_scan":
            isScanningNetwork = !!ev.scanning;
            if (ev.wifi_list !== null && ev.wifi_list !== undefined) {
                scannedWifiList = ev.wifi_list;
            }
            if (ev.bt_list !== null && ev.bt_list !== undefined) {
                scannedBtList = ev.bt_list;
            }
            break;

        case "monitor":
            if (ev.name) monitorName = ev.name;
            if (ev.resolution) monitorResolution = ev.resolution;
            if (ev.refresh) monitorRefresh = ev.refresh;
            if (typeof ev.scale === "number") monitorScale = ev.scale;
            break;

        case "media":
            mediaPlayers = ev.players || [];
            mediaAppCounts = ev.app_counts || ({});
            mediaPlayingCount = ev.playing_count || 0;
            mediaUpdated();
            break;

        case "lyrics":
            lyricsReceived(ev);
            break;

        case "weather":
            weatherData = ev;
            weatherReceived(ev);
            break;

        case "wall_folders":
            wallFoldersReceived(ev);
            break;

        case "wall_images":
            wallImagesReceived(ev);
            break;
        }
    }

    // ---------------------------------------------------------
    // PUBLIC ACTION API (ZERO SHELL FORKS FROM QML)
    // ---------------------------------------------------------
    function adjustVolume(deltaPercent) {
        lastVolumeAdjustTime = Date.now();
        let target = Math.max(0, Math.min(maxVolumeLevel, volumeLevel + deltaPercent));
        volumeLevel = target;
        sendCmd({ cmd: "set_volume", value: target, max: maxVolumeLevel });
    }

    function toggleMute() {
        lastVolumeAdjustTime = Date.now();
        isMuted = !isMuted;
        sendCmd({ cmd: "toggle_mute" });
    }

    function adjustBrightness(deltaPercent) {
        let target = Math.max(1, Math.min(100, brightnessLevel + deltaPercent));
        brightnessLevel = target;
        sendCmd({ cmd: "adjust_brightness", delta: deltaPercent });
    }

    function setBrightness(target) {
        let clamped = Math.max(1, Math.min(100, Math.round(target)));
        brightnessLevel = clamped;
        sendCmd({ cmd: "set_brightness", value: clamped });
    }

    function setPowerProfile(profile) {
        powerProfile = profile;
        sendCmd({ cmd: "set_power_profile", profile: profile });
    }

    function toggleIdleInhibitor() {
        idleInhibited = !idleInhibited;
        sendCmd({ cmd: "toggle_idle_inhibitor", enabled: idleInhibited });
    }

    function toggleBatterySaver() {
        batterySaverActive = !batterySaverActive;
        powerProfile = batterySaverActive ? "power-saver" : "balanced";
        sendCmd({ cmd: "toggle_battery_saver", enabled: batterySaverActive });
    }

    function toggleWifiPower() {
        wifiEnabled = !wifiEnabled;
        sendCmd({ cmd: "toggle_wifi", enabled: wifiEnabled });
    }

    function toggleBtPower() {
        let nextState = !btEnabled;
        btEnabled = nextState;
        sendCmd({ cmd: "toggle_bt", enabled: nextState });
        if (nextState) {
            triggerNetworkScan();
        }
    }

    function connectWifi(ssid) {
        sendCmd({ cmd: "connect_wifi", ssid: ssid });
    }

    function connectBt(mac) {
        sendCmd({ cmd: "connect_bt", mac: mac });
    }

    function disconnectBt(mac) {
        sendCmd({ cmd: "disconnect_bt", mac: mac });
    }

    function unpairBt(mac) {
        sendCmd({ cmd: "unpair_bt", mac: mac });
    }

    function triggerNetworkScan() {
        sendCmd({ cmd: "scan_network", mode: networkTabMode || "wifi" });
    }

    function triggerSysPoll() {
        sendCmd({ cmd: "poll_system" });
    }

    function copyToClipboard(text) {
        sendCmd({ cmd: "copy_clipboard", text: text });
    }

    function playSound(filePath, fallbackEvent) {
        sendCmd({
            cmd: "play_sound",
            file: filePath || "",
            fallback_event: fallbackEvent || "button-toggle-on"
        });
    }

    // Hyprland IPC actions
    function dispatchWorkspace(id) {
        sendCmd({ cmd: "hypr_workspace", id: id });
    }

    function setMonitorScale(monitor, scale) {
        monitorScale = scale;
        sendCmd({ cmd: "hypr_monitor_scale", monitor: monitor, scale: scale });
    }

    function setNightLight(enabled) {
        sendCmd({ cmd: "hypr_night_light", enabled: enabled });
    }

    function queryMonitor() {
        sendCmd({ cmd: "hypr_query_monitor" });
    }

    // Media actions
    function mediaAction(player, action) {
        sendCmd({ cmd: "media_action", player: player, action: action });
    }

    function mediaSeek(player, positionSec) {
        sendCmd({ cmd: "media_seek", player: player, position: positionSec });
    }

    function mediaRefresh() {
        sendCmd({ cmd: "media_refresh" });
    }

    // Lyrics & Weather
    function fetchLyrics(title, artist, duration) {
        sendCmd({
            cmd: "fetch_lyrics",
            title: title || "",
            artist: artist || "",
            duration: (typeof duration === "number" && duration > 0) ? duration : 0
        });
    }

    function fetchWeather(force) {
        sendCmd({ cmd: "fetch_weather", force: !!force });
    }

    // Wallpapers
    function scanWallFolders(dir) {
        sendCmd({ cmd: "wall_scan_folders", dir: dir || "~/Pictures/Wall/walls" });
    }

    function scanWallImages(folder) {
        sendCmd({ cmd: "wall_scan_images", folder: folder || "" });
    }

    function applyWallpaper(path) {
        sendCmd({ cmd: "wall_apply", path: path || "" });
    }
}
