import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: statusManagerRoot
    visible: false
    width: 0
    height: 0

    // ---------------------------------------------------------
    // SYSTEM STATES: POWER & BATTERY
    // ---------------------------------------------------------
    property int batteryLevel: 100
    property bool isCharging: false
    property string statusText: "Calculating..."
    property string powerProfile: "balanced"
    property bool idleInhibited: false
    property bool batterySaverActive: false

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
    // Add around line 50 in StatusManager.qml:
    property bool isExpanded: false
    property string activeCard: "network"
    
    property string networkTabMode: "wifi"
    readonly property bool isScanningNetwork: scanNetworkProc.running || btScanActionProc.running

    // ---------------------------------------------------------
    // HARDWARE & NETWORK ACTION PROCESSES
    // ---------------------------------------------------------
    Process { id: brightActionProc }
    Process { id: volActionProc }
    Process { id: shellActionProc }
    Process { id: wifiToggleProc }
    Process { id: btToggleProc }
    Process { id: btScanActionProc }

    Timer {
        id: volumeSyncTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (!volQueryProc.running) volQueryProc.running = true;
        }
    }

    function adjustVolume(deltaPercent) {
        lastVolumeAdjustTime = Date.now();
        let target = Math.max(0, Math.min(maxVolumeLevel, volumeLevel + deltaPercent));
        volumeLevel = target;
        let fraction = (target / 100.0).toFixed(2);
        let maxLimitFraction = (maxVolumeLevel / 100.0).toFixed(2);

        volActionProc.command = [
            "sh", "-c",
            "export LC_ALL=C; wpctl set-volume -l " + maxLimitFraction + " @DEFAULT_AUDIO_SINK@ " + fraction
        ];
        volActionProc.running = true;
        volumeSyncTimer.restart();
    }

    function toggleMute() {
        lastVolumeAdjustTime = Date.now();
        volActionProc.command = ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"];
        volActionProc.running = true;
        volumeSyncTimer.restart();
    }

    function adjustBrightness(deltaPercent) {
        let op = deltaPercent >= 0 ? "+" : "-";
        let step = Math.abs(deltaPercent);
        brightActionProc.command = ["brightnessctl", "set", step + "%" + op];
        brightActionProc.running = true;
    }

    function setBrightness(target) {
        brightnessLevel = target;
        brightActionProc.exec(["brightnessctl", "set", target + "%"]);
    }

    function setPowerProfile(profile) {
        powerProfile = profile;
        shellActionProc.exec(["powerprofilesctl", "set", profile]);
    }

    function toggleIdleInhibitor() {
        idleInhibited = !idleInhibited;
        if (idleInhibited) {
            shellActionProc.exec(["sh", "-c", "hypridle_pid=$(pidof hypridle); if [ -n \"$hypridle_pid\" ]; then killall -STOP hypridle; fi"]);
        } else {
            shellActionProc.exec(["sh", "-c", "killall -CONT hypridle 2>/dev/null"]);
        }
    }

    function toggleBatterySaver() {
        batterySaverActive = !batterySaverActive;
        if (batterySaverActive) {
            shellActionProc.exec(["sh", "-c", "hyprctl keyword decoration:blur:enabled 0; hyprctl keyword animations:enabled 0"]);
            setPowerProfile("power-saver");
        } else {
            shellActionProc.exec(["sh", "-c", "hyprctl reload"]);
            setPowerProfile("balanced");
        }
    }

    function toggleWifiPower() {
        wifiEnabled = !wifiEnabled;
        wifiToggleProc.command = ["nmcli", "radio", "wifi", wifiEnabled ? "on" : "off"];
        wifiToggleProc.running = true;
        scanNetworkProc.running = true;
        sysProc.running = true;
    }

    function toggleBtPower() {
        let nextState = !btEnabled;
        btEnabled = nextState;
        let cmd = nextState
            ? "rfkill unblock bluetooth 2>/dev/null; bluetoothctl power on"
            : "bluetoothctl power off";

        btToggleProc.command = ["sh", "-c", cmd];
        btToggleProc.running = true;

        if (nextState) {
            triggerNetworkScan();
        }
        sysProc.running = true;
    }

    function connectWifi(ssid) {
        shellActionProc.exec(["nmcli", "dev", "wifi", "connect", ssid]);
        sysProc.running = true;
    }

    function connectBt(mac) {
        shellActionProc.exec(["sh", "-c", "bluetoothctl pair " + mac + " 2>/dev/null; bluetoothctl trust " + mac + " 2>/dev/null; bluetoothctl connect " + mac]);
        sysProc.running = true;
        scanNetworkProc.running = true;
    }

    function disconnectBt(mac) {
        shellActionProc.exec(["bluetoothctl", "disconnect", mac]);
        sysProc.running = true;
        scanNetworkProc.running = true;
    }

    function triggerNetworkScan() {
        if (networkTabMode === "bluetooth" && btEnabled) {
            btScanActionProc.command = ["sh", "-c", "bluetoothctl --timeout 5 scan on 2>/dev/null"];
            btScanActionProc.running = true;
        }
        scanNetworkProc.running = true;
    }

    function unpairBt(mac) {
        shellActionProc.exec(["bluetoothctl", "remove", mac]);
        sysProc.running = true;
        scanNetworkProc.running = true;
    }

    function triggerSysPoll() {
        sysProc.running = true;
    }

    function copyToClipboard(text) {
        shellActionProc.exec(["sh", "-c", "echo -n '" + text + "' | wl-copy 2>/dev/null || echo -n '" + text + "' | xclip -sel clip 2>/dev/null"]);
    }

    // ---------------------------------------------------------
    // BACKGROUND MONITORS & POLLERS
    // ---------------------------------------------------------
    Process {
        id: audioEventMonitor
        running: true
        command: ["sh", "-c", "pactl subscribe 2>/dev/null | grep --line-buffered \"change\" || while true; do sleep 0.4; echo 'poll'; done"]
        stdout: SplitParser {
            onRead: (line) => {
                if (Date.now() - statusManagerRoot.lastVolumeAdjustTime > 120) {
                    if (!volQueryProc.running) volQueryProc.running = true;
                }
            }
        }
    }

    Process {
        id: volQueryProc
        command: [
            "sh", "-c",
            "export LC_ALL=C; " +
            "raw=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null); " +
            "v=$(echo \"$raw\" | awk '{print int($2 * 100 + 0.5)}'); " +
            "m='0'; if echo \"$raw\" | grep -qi '\\[MUTED\\]'; then m='1'; fi; " +
            "sink=$(wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | awk -F '\"' '/node.description/ {print $2}' | head -n1); " +
            "echo \"${v:-0}|$m|${sink:-Default Speaker}\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                if (Date.now() - statusManagerRoot.lastVolumeAdjustTime < 120) return;
                let out = this.text ? this.text.trim() : "";
                if (!out) return;
                let parts = out.split("|");
                let v = parseInt(parts[0], 10);
                if (!isNaN(v)) statusManagerRoot.volumeLevel = Math.max(0, Math.min(statusManagerRoot.maxVolumeLevel, v));
                statusManagerRoot.isMuted = (parts[1] === "1");
                if (parts[2]) statusManagerRoot.defaultAudioSinkName = parts[2].trim();
            }
        }
    }

    Process {
        id: queryMixerProc
        command: [
            "sh", "-c",
            "wpctl status 2>/dev/null | awk '/Streams:/,/^$/' | grep -E '[0-9]+\\.' | sed -E 's/^[ *]*([0-9]+)\\.[ ]*([^[]+).*/\\1|\\2/'"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                let lines = (this.text || "").trim().split("\n");
                let arr = [];
                for (let i = 0; i < lines.length; i++) {
                    let parts = lines[i].split("|");
                    if (parts.length >= 2 && parts[0].trim() !== "") {
                        arr.push({ id: parts[0].trim(), name: parts[1].trim() });
                    }
                }
                statusManagerRoot.audioStreamsList = arr;
            }
        }
    }

    Process {
        id: brightnessFollower
        running: true
        command: [
            "sh", "-c",
            "BACK=$(ls -d /sys/class/backlight/* 2>/dev/null | head -n1); " +
            "get_pct() { brightnessctl -m 2>/dev/null | cut -d, -f4 | tr -d '%'; }; " +
            "get_pct; " +
            "if [ -n \"$BACK\" ] && command -v inotifywait >/dev/null 2>&1; then " +
            "  inotifywait -m -q -e modify \"$BACK/actual_brightness\" 2>/dev/null | while read -r _; do get_pct; done; " +
            "else while true; do get_pct; sleep 0.25; done; fi"
        ]
        stdout: SplitParser {
            onRead: (line) => {
                let p = parseInt(line.trim(), 10);
                if (!isNaN(p)) statusManagerRoot.brightnessLevel = p;
            }
        }
    }

    Timer {
        id: statusPoller
        interval: 2000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!sysProc.running) sysProc.running = true;
        }
    }

    Process {
        id: sysProc
        command: [
            "sh", "-c",
            "BAT=$(upower -e 2>/dev/null | grep -m1 'battery'); " +
            "if [ -n \"$BAT\" ]; then " +
            "  perc=$(upower -i \"$BAT\" | awk '/percentage:/ {print $2}' | tr -d '%'); " +
            "  state=$(upower -i \"$BAT\" | awk '/state:/ {print $2}'); " +
            "  time=$(upower -i \"$BAT\" | awk '/time to (empty|full):/ {print $4,$5}'); " +
            "else " +
            "  perc=$(cat /sys/class/power_supply/BAT*/capacity 2>/dev/null | head -n1); " +
            "  state=$(cat /sys/class/power_supply/BAT*/status 2>/dev/null | head -n1); " +
            "  time=''; " +
            "fi; " +
            "w_on=$(nmcli radio wifi 2>/dev/null); " +
            "w_line=$(nmcli -t -f in-use,ssid,signal,freq,security dev wifi 2>/dev/null | grep -E '^\\*:' | head -n1); " +
            "w_ip=$(ip -4 addr show up scope global 2>/dev/null | awk '/inet / {print $2}' | cut -d/ -f1 | head -n1); " +
            "b_powered=$(bluetoothctl show 2>/dev/null | awk '/Powered:/ {print $2}'); " +
            "b_dev_mac=$(bluetoothctl devices Connected 2>/dev/null | head -n1 | awk '{print $2}'); " +
            "b_dev_name=$(bluetoothctl devices Connected 2>/dev/null | head -n1 | cut -d' ' -f3-); " +
            "b_ctrl_mac=$(bluetoothctl show 2>/dev/null | head -n1 | awk '{print $2}'); " +
            "b_batt=$(bluetoothctl info \"$b_dev_mac\" 2>/dev/null | awk -F '[()]' '/Battery Percentage/ {print $2}'); " +
            "if [ -z \"$b_batt\" ]; then b_batt=$(upower -e 2>/dev/null | grep -i 'headset\\|headphone\\|bluez' | head -n1 | xargs upower -i 2>/dev/null | awk '/percentage:/ {print $2}' | tr -d '%'); fi; " +
            "prof=$(powerprofilesctl get 2>/dev/null || echo 'balanced'); " +
            "echo \"${perc:-100}|${state:-Discharging}|${time:-}|$w_on|$w_line|$w_ip|${b_powered:-no}|$b_dev_mac|$b_dev_name|$b_ctrl_mac|${b_batt:-60}|$prof\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                let out = this.text ? this.text.trim() : "";
                if (!out) return;
                let parts = out.split("|");
                let lvl = parseInt(parts[0], 10);
                if (!isNaN(lvl)) statusManagerRoot.batteryLevel = Math.max(0, Math.min(100, lvl));
                let state = (parts[1] || "").toLowerCase().trim();
                statusManagerRoot.isCharging = (state === "charging" || state === "fully-charged" || state === "pending-charge" || state === "full");
                statusManagerRoot.statusText = (parts[2] && parts[2].trim() !== "") ? parts[2].trim() : (statusManagerRoot.isCharging ? "Charging" : "On Battery");

                statusManagerRoot.wifiEnabled = ((parts[3] || "").trim().toLowerCase() === "enabled");

                let wParts = (parts[4] || "").split(":");
                if (wParts.length >= 2 && wParts[0] === "*") {
                    statusManagerRoot.wifiConnected = true;
                    statusManagerRoot.wifiSsid = wParts[1] || "Wi-Fi";
                    statusManagerRoot.wifiSignalPercent = parseInt(wParts[2], 10) || 78;
                    let freqNum = (wParts[3] || "2412").replace(/MHz/i, "").trim();
                    statusManagerRoot.wifiFreq = (freqNum.indexOf(".") !== -1) ? freqNum : (freqNum + ".0");
                    let sec = (wParts[4] && wParts[4].trim() !== "") ? wParts[4].trim() : "WPA2";
                    statusManagerRoot.wifiSecurity = sec.split(" ")[0];
                } else {
                    statusManagerRoot.wifiConnected = false;
                    statusManagerRoot.wifiSsid = "";
                    statusManagerRoot.wifiSignalPercent = 0;
                }

                statusManagerRoot.wifiIp = (parts[5] && parts[5].trim() !== "") ? parts[5].trim() : "127.0.0.1";

                let bPow = (parts[6] || "").toLowerCase().trim();
                statusManagerRoot.btEnabled = (bPow === "yes");

                let bMac = (parts[7] || "").trim();
                let bName = (parts[8] || "").trim();
                let bCtrlMac = (parts[9] || "").trim();
                let bBatt = parseInt(parts[10], 10);

                if (bMac !== "") {
                    statusManagerRoot.btConnected = true;
                    statusManagerRoot.btDeviceMac = bMac;
                    statusManagerRoot.btDeviceName = (bName !== "") ? bName : bMac;
                    statusManagerRoot.btBatteryLevel = !isNaN(bBatt) ? bBatt : 60;
                } else {
                    statusManagerRoot.btConnected = false;
                    statusManagerRoot.btDeviceName = "";
                    statusManagerRoot.btDeviceMac = bCtrlMac !== "" ? bCtrlMac : "No Device";
                    statusManagerRoot.btBatteryLevel = -1;
                }

                if (parts[11]) statusManagerRoot.powerProfile = parts[11].trim();
            }
        }
    }

    Process {
        id: scanNetworkProc
        command: [
            "sh", "-c",
            "wl=$(nmcli -t -f in-use,ssid,signal,bars,security dev wifi list --rescan yes 2>/dev/null | head -n 14); " +
            "bl_paired=$(bluetoothctl devices Paired 2>/dev/null); " +
            "bl_all=$(bluetoothctl devices 2>/dev/null); " +
            "echo \"$wl%%%$$$%%%${bl_paired}___${bl_all}\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                let text = this.text || "";
                let halves = text.split("%%%$$$%%%");
                let wlines = (halves[0] || "").trim().split("\n");
                let wList = [];
                for (let i = 0; i < wlines.length; i++) {
                    let p = wlines[i].split(":");
                    if (p.length >= 3 && p[1].trim() !== "") {
                        wList.push({
                            active: p[0] === "*",
                            ssid: p[1].trim(),
                            signal: parseInt(p[2], 10) || 70,
                            bars: p[3] || "▂▄▆_",
                            security: p[4] || "WPA2"
                        });
                    }
                }
                statusManagerRoot.scannedWifiList = wList;

                let btPayload = halves[1] || "";
                let btParts = btPayload.split("___");
                let pairedLines = (btParts[0] || "").trim().split("\n");
                let pairedMacs = {};
                for (let pIdx = 0; pIdx < pairedLines.length; pIdx++) {
                    let pp = pairedLines[pIdx].trim().split(" ");
                    if (pp.length >= 2 && pp[0] === "Device") {
                        pairedMacs[pp[1]] = true;
                    }
                }

                let blines = ((btParts[0] || "") + "\n" + (btParts[1] || "")).trim().split("\n");
                let bList = [];
                let seen = {};

                for (let j = 0; j < blines.length; j++) {
                    let line = blines[j].trim();
                    if (!line) continue;
                    let bp = line.split(" ");
                    if (bp.length >= 3 && bp[0] === "Device") {
                        let mac = bp[1];
                        if (seen[mac]) continue;
                        seen[mac] = true;
                        let name = line.substring(line.indexOf(bp[2])).trim();
                        if (name === mac.replace(/:/g, "-")) continue;
                        bList.push({
                            mac: mac,
                            name: name || mac,
                            paired: !!pairedMacs[mac],
                            active: (mac === statusManagerRoot.btDeviceMac && statusManagerRoot.btConnected)
                        });
                    }
                }
                statusManagerRoot.scannedBtList = bList;
            }
        }
    }
}