import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Io

Item {
    id: playerRoot
    anchors.fill: parent

    // ---------------------------------------------------------
    // CORE MEDIA & MULTI-PLAYER STATE
    // ---------------------------------------------------------
    property string trackTitle: "No Media Playing"
    property string trackArtist: "Unknown Artist"
    property string trackArtUrl: ""
    property string statusStr: "Stopped"
    property string activePlayerName: ""
    property string activeBaseApp: ""
    property int activeAppInstanceCount: 1

    property var playerList: []
    property var playersData: []
    property var appInstanceCounts: ({})
    property int playingCount: 0
    property int currentPlayerIndex: 0
    property bool userPinnedPlayer: false
    property int switchAnimDir: 1

    property real lengthSec: 0
    readonly property bool isPlaying: statusStr === "Playing"

    // ---------------------------------------------------------
    // REWRITTEN MONOTONIC SEEKING & CLOCK SYSTEM
    // ---------------------------------------------------------
    property bool isDragging: false
    property real dragRatio: 0.0
    property real positionSec: 0.0

    // Monotonic reference point
    property real anchorPos: 0.0
    property double anchorTime: 0.0

    // Seek epoch & settle guard
    property int seekEpoch: 0
    property double lastSeekTimestamp: 0
    property real targetSeekSec: -1
    readonly property int seekCooldownMs: 1800
    property double lastActionTime: 0

    // Translucent Sand Dunes Palette (used when no art or low-saturation art is present)
    readonly property var sandDuneFallbacks: [
        [194, 155, 97],  // Deep distant dune shadow
        [214, 178, 124], // Midground warm golden sand mountain
        [230, 200, 150], // Foreground sunlit dune ridge
        [242, 217, 174]  // Bright desert crest line
    ]
    readonly property var sandDuneAlphas: [0.20, 0.30, 0.42, 0.92]

    property var waveColors: [
        "rgba(194, 155, 97, 0.20)",
        "rgba(214, 178, 124, 0.30)",
        "rgba(230, 200, 150, 0.42)",
        "rgba(242, 217, 174, 0.92)"
    ]

    // ---------------------------------------------------------
    // WINDOW OPEN HOOKS
    // ---------------------------------------------------------
    onVisibleChanged: {
        if (visible) {
            refreshImmediate();
        }
    }

    onWidthChanged: {
        if (width > 20) {
            waveCanvas.requestPaint();
        }
    }

    function computeLivePosition(nowMs) {
        if (isDragging && lengthSec > 0) {
            return Math.max(0.0, Math.min(lengthSec, dragRatio * lengthSec));
        }
        if (isPlaying && anchorTime > 0) {
            let elapsed = Math.max(0.0, (nowMs - anchorTime) / 1000.0);
            let raw = anchorPos + elapsed;
            return lengthSec > 0 ? Math.min(lengthSec, raw) : raw;
        }
        return anchorPos;
    }

    function setClockAnchor(sec, nowMs) {
        let ts = nowMs || Date.now();
        let maxLen = lengthSec > 0 ? lengthSec : 999999;
        let clamped = Math.max(0.0, Math.min(maxLen, isNaN(sec) ? 0.0 : sec));
        anchorPos = clamped;
        anchorTime = ts;
        if (!isDragging) {
            positionSec = clamped;
        }
        waveCanvas.requestPaint();
    }

    function performSeek(targetSec) {
        if (lengthSec <= 0 || activePlayerName === "") return;

        let now = Date.now();
        let clamped = Math.max(0.0, Math.min(lengthSec, targetSec));

        seekEpoch += 1;
        lastSeekTimestamp = now;
        targetSeekSec = clamped;

        setClockAnchor(clamped, now);
        positionSec = clamped;
        waveCanvas.requestPaint();

        let secFormatted = clamped.toFixed(2);
        playerctlSeekProc.exec([
            "sh", "-c",
            "playerctl -p \"" + activePlayerName + "\" position " + secFormatted + " 2>/dev/null"
        ]);

        seekVerifyTimer.restart();
    }

    function seekRelative(deltaSec) {
        if (lengthSec <= 0 || activePlayerName === "") return;
        let baseSec = isDragging ? (dragRatio * lengthSec) : positionSec;
        performSeek(baseSec + deltaSec);
    }

    function refreshImmediate() {
        fastSnapshotProc.exec([
            "sh", "-c",
            "playerctl -a metadata --format '{{playerName}}#|#{{status}}#|#{{position}}#|#{{mpris:length}}#|#{{title}}#|#{{artist}}#|#{{mpris:artUrl}}' 2>/dev/null"
        ]);

        positionSec = computeLivePosition(Date.now());
        waveCanvas.requestPaint();

        if (albumImage.status === Image.Ready && trackArtUrl !== "") {
            artColorSampler.requestPaint();
        }
    }

    onIsPlayingChanged: {
        let now = Date.now();
        frameTicker.lastFrameTime = now;
        if (isPlaying) {
            anchorTime = now;
        } else {
            anchorPos = positionSec;
            anchorTime = now;
        }
        waveCanvas.requestPaint();
    }

    function extractBaseApp(rawName) {
        if (!rawName) return "";
        return rawName.split(".")[0].toLowerCase();
    }

    function formatPlayerBadge(rawName) {
        let base = extractBaseApp(rawName);
        if (!base) return "";
        const prettyMap = {
            "firefox": "Firefox",
            "chromium": "Chromium",
            "chrome": "Chrome",
            "brave": "Brave",
            "zen": "Zen",
            "vivaldi": "Vivaldi",
            "opera": "Opera",
            "edge": "Edge",
            "spotify": "Spotify",
            "vlc": "VLC",
            "mpv": "mpv"
        };
        if (prettyMap[base]) return prettyMap[base];
        return base.charAt(0).toUpperCase() + base.slice(1);
    }

    function sanitizeArtUrl(rawUrl) {
        if (!rawUrl || rawUrl.trim() === "") return "";
        let url = rawUrl.trim();
        if (url.startsWith("/")) return "file://" + url;
        return url;
    }

    function formatTime(totalSecs) {
        if (!totalSecs || totalSecs <= 0 || isNaN(totalSecs)) return "0:00";
        let total = Math.floor(totalSecs);
        let mins = Math.floor(total / 60);
        let secs = total % 60;
        return mins + ":" + (secs < 10 ? "0" : "") + secs;
    }

    // ---------------------------------------------------------
    // STATE SYNCHRONIZATION
    // ---------------------------------------------------------
    function syncSelectedPlayerUI(forcePosReset) {
        let now = Date.now();
        let inSeekGuard = (now - lastSeekTimestamp) < seekCooldownMs;

        if (playersData.length === 0 || currentPlayerIndex < 0 || currentPlayerIndex >= playersData.length) {
            if (inSeekGuard || isDragging) return;
            activePlayerName = "";
            activeBaseApp = "";
            activeAppInstanceCount = 1;
            statusStr = "Stopped";
            trackTitle = "No Media Playing";
            trackArtist = "Unknown Artist";
            trackArtUrl = "";
            lengthSec = 0;
            setClockAnchor(0, now);
            return;
        }

        let p = playersData[currentPlayerIndex];
        let playerChanged = (activePlayerName !== p.instance);
        let trackChanged = (trackTitle !== p.title);
        let inActionGuard = (now - lastActionTime) < 500;

        activePlayerName = p.instance;
        activeBaseApp = p.baseApp;
        activeAppInstanceCount = p.appTotalCount || 1;

        if (!inActionGuard || playerChanged) {
            statusStr = p.status;
        }

        if (p.title && p.title !== "") trackTitle = p.title;
        if (p.artist && p.artist !== "") trackArtist = p.artist;
        if (p.artUrl && p.artUrl !== "") trackArtUrl = p.artUrl;
        if (p.length > 0) lengthSec = p.length;

        if (playerChanged || trackChanged) {
            targetSeekSec = -1;
            lastSeekTimestamp = 0;
            setClockAnchor(p.pos, now);
            return;
        }

        if (isDragging) return;

        // If we recently seeked, only accept D-Bus position updates that have caught up
        if (inSeekGuard && targetSeekSec >= 0) {
            if (Math.abs(p.pos - targetSeekSec) <= 1.8) {
                targetSeekSec = -1;
                setClockAnchor(p.pos, now);
            }
            return;
        }

        let liveEst = computeLivePosition(now);
        if (forcePosReset || Math.abs(p.pos - liveEst) > 2.0) {
            setClockAnchor(p.pos, now);
        }

        waveCanvas.requestPaint();
    }

    function cyclePlayer(step) {
        if (playersData.length <= 1) return;
        userPinnedPlayer = true;
        switchAnimDir = step >= 0 ? 1 : -1;

        let nextIdx = (currentPlayerIndex + step) % playersData.length;
        if (nextIdx < 0) nextIdx += playersData.length;

        currentPlayerIndex = nextIdx;
        playerSwitchAnim.restart();
        syncSelectedPlayerUI(true);
    }

    // ---------------------------------------------------------
    // ATOMIC COMMAND EXECUTION
    // ---------------------------------------------------------
    Process { id: playerctlActionProc }
    Process { id: playerctlSeekProc }

    function runPlayerctl(action) {
        if (playerRoot.activePlayerName === "") return;
        playerRoot.lastActionTime = Date.now();
        let cmd = ["playerctl", "-p", playerRoot.activePlayerName];
        if (Array.isArray(action)) {
            cmd.push(...action);
        } else {
            cmd.push(action);
        }
        playerctlActionProc.exec(cmd);
        pollTriggerTimer.restart();
    }

    Timer {
        id: pollTriggerTimer
        interval: 120
        repeat: false
        onTriggered: {
            playerRoot.refreshImmediate();
        }
    }

    Timer {
        id: seekVerifyTimer
        interval: 450
        repeat: false
        onTriggered: {
            playerRoot.refreshImmediate();
        }
    }

    // High-performance snapshot processor
    Process {
        id: fastSnapshotProc
        stdout: StdioCollector {
            onStreamFinished: {
                let raw = this.text ? this.text.trim() : "";
                let now = Date.now();
                let inSeekGuard = (now - playerRoot.lastSeekTimestamp) < playerRoot.seekCooldownMs;

                if (!raw) {
                    if (inSeekGuard || playerRoot.isDragging) return;
                    playerRoot.playersData = [];
                    playerRoot.playerList = [];
                    playerRoot.appInstanceCounts = ({});
                    playerRoot.playingCount = 0;
                    playerRoot.currentPlayerIndex = 0;
                    playerRoot.userPinnedPlayer = false;
                    playerRoot.syncSelectedPlayerUI(true);
                    return;
                }

                let lines = raw.split("\n");
                let activeOnes = [];
                let pausedOnes = [];
                let stoppedOnes = [];
                let countsByApp = {};

                for (let i = 0; i < lines.length; i++) {
                    let line = lines[i].trim();
                    if (!line) continue;
                    let parts = line.split("#|#");
                    if (parts.length < 3) continue;

                    let inst = parts[0] ? parts[0].trim() : "";
                    if (!inst) continue;

                    let st = parts[1] ? parts[1].trim() : "Stopped";
                    let rawPos = parseFloat(parts[2]);
                    if (isNaN(rawPos) || rawPos < 0) rawPos = 0;
                    let parsedPos = rawPos > 100000 ? (rawPos / 1000000.0) : rawPos;

                    let rawLen = parts.length > 3 ? parseFloat(parts[3]) : 0;
                    if (isNaN(rawLen) || rawLen < 0) rawLen = 0;
                    let parsedLen = rawLen > 100000 ? (rawLen / 1000000.0) : rawLen;

                    let rawTitle = parts.length > 4 && parts[4] ? parts[4].trim() : "";
                    let rawArtist = parts.length > 5 && parts[5] ? parts[5].trim() : "";
                    let rawArt = parts.length > 6 && parts[6] ? parts[6].trim() : "";

                    if (st === "Stopped" && rawTitle === "" && rawArtist === "" && lines.length > 1) {
                        continue;
                    }

                    let baseApp = playerRoot.extractBaseApp(inst);
                    countsByApp[baseApp] = (countsByApp[baseApp] || 0) + 1;

                    let cleanBadge = playerRoot.formatPlayerBadge(inst);
                    let item = {
                        instance: inst,
                        baseApp: baseApp,
                        badgeName: cleanBadge,
                        appInstanceIndex: countsByApp[baseApp],
                        appTotalCount: 1,
                        status: st,
                        pos: parsedPos,
                        length: parsedLen,
                        title: rawTitle !== "" ? rawTitle : (cleanBadge + " Media"),
                        artist: rawArtist !== "" ? rawArtist : cleanBadge,
                        artUrl: playerRoot.sanitizeArtUrl(rawArt)
                    };

                    if (st === "Playing") {
                        activeOnes.push(item);
                    } else if (st === "Paused") {
                        pausedOnes.push(item);
                    } else {
                        stoppedOnes.push(item);
                    }
                }

                let combined = activeOnes.concat(pausedOnes, stoppedOnes);
                let names = [];
                for (let j = 0; j < combined.length; j++) {
                    let appKey = combined[j].baseApp;
                    combined[j].appTotalCount = countsByApp[appKey] || 1;
                    names.push(combined[j].instance);
                }

                playerRoot.appInstanceCounts = countsByApp;
                playerRoot.playingCount = activeOnes.length;
                playerRoot.playersData = combined;
                playerRoot.playerList = names;

                if (combined.length === 0) {
                    if (!inSeekGuard && !playerRoot.isDragging) {
                        playerRoot.currentPlayerIndex = 0;
                        playerRoot.userPinnedPlayer = false;
                        playerRoot.syncSelectedPlayerUI(true);
                    }
                    return;
                }

                let existingIdx = names.indexOf(playerRoot.activePlayerName);

                if (existingIdx === -1) {
                    playerRoot.userPinnedPlayer = false;
                    playerRoot.currentPlayerIndex = 0;
                    playerRoot.syncSelectedPlayerUI(true);
                } else if (activeOnes.length > 0 && combined[existingIdx].status !== "Playing") {
                    if (!playerRoot.userPinnedPlayer) {
                        playerRoot.currentPlayerIndex = 0;
                        playerRoot.syncSelectedPlayerUI(true);
                    } else {
                        playerRoot.currentPlayerIndex = existingIdx;
                        playerRoot.syncSelectedPlayerUI(false);
                    }
                } else {
                    if (combined[existingIdx].status === "Playing" && existingIdx === 0) {
                        playerRoot.userPinnedPlayer = false;
                    }
                    playerRoot.currentPlayerIndex = existingIdx;
                    playerRoot.syncSelectedPlayerUI(false);
                }
            }
        }
    }

    // Periodic Background Poller
    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!playerRoot.isDragging) {
                playerRoot.refreshImmediate();
            }
        }
    }

    // Continuous Frame Interpolation & Unbounded Wave Phase Ticker
    Timer {
        id: frameTicker
        interval: 16
        running: playerRoot.isPlaying || seekTrack.waveAmplitude > 0.01
        repeat: true

        property double lastFrameTime: Date.now()

        onRunningChanged: {
            lastFrameTime = Date.now();
        }

        onTriggered: {
            let now = Date.now();
            let dt = Math.min(0.1, Math.max(0.001, (now - lastFrameTime) / 1000.0));
            lastFrameTime = now;

            // Advance wave phase continuously without ever wrapping or snapping
            if (playerRoot.isPlaying) {
                seekTrack.wavePhase = (seekTrack.wavePhase + dt * 3.2) % (Math.PI * 2000.0);
            }

            if (playerRoot.isPlaying && !playerRoot.isDragging && playerRoot.lengthSec > 0) {
                playerRoot.positionSec = playerRoot.computeLivePosition(now);
            }

            if (playerRoot.width > 20) {
                waveCanvas.requestPaint();
            }
        }
    }

    Component.onCompleted: {
        refreshImmediate();
    }

    SequentialAnimation {
        id: playerSwitchAnim
        ParallelAnimation {
            NumberAnimation {
                target: contentColumn
                property: "slideOffsetY"
                from: playerRoot.switchAnimDir * 14
                to: 0
                duration: 240
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: contentColumn
                property: "opacity"
                from: 0.25
                to: 1.0
                duration: 220
                easing.type: Easing.OutQuad
            }
        }
    }

    // Left-edge vertical pagination indicator
    Column {
        id: playerDotsIndicator
        visible: playerRoot.playerList.length > 1
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 5
        z: 30

        Repeater {
            model: playerRoot.playersData.length
            Rectangle {
                readonly property bool isCurrent: index === playerRoot.currentPlayerIndex
                readonly property bool isItemPlaying: (playerRoot.playersData[index] && playerRoot.playersData[index].status === "Playing")
                width: 4
                height: isCurrent ? 14 : 4
                radius: 2
                color: isCurrent
                    ? (playerRoot.isPlaying ? "#bb9af7" : "#7aa2f7")
                    : (isItemPlaying ? "#9ece6a" : "#3b4261")

                Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                Behavior on color { ColorAnimation { duration: 180 } }

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -3
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (index !== playerRoot.currentPlayerIndex) {
                            playerRoot.cyclePlayer(index - playerRoot.currentPlayerIndex);
                        }
                    }
                }
            }
        }
    }

    // ---------------------------------------------------------
    // MAIN CONTENT COLUMN
    // ---------------------------------------------------------
    ColumnLayout {
        id: contentColumn
        anchors.fill: parent
        anchors.leftMargin: playerRoot.playerList.length > 1 ? 12 : 0
        spacing: 10

        property real slideOffsetY: 0
        transform: Translate { y: contentColumn.slideOffsetY }

        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Item {
                id: albumArtContainer
                width: 52
                height: 52

                Rectangle {
                    id: albumBase
                    anchors.fill: parent
                    radius: 12
                    color: "#1c1c1c"

                    Text {
                        anchors.centerIn: parent
                        text: ""
                        font.family: "JetBrains Mono"
                        font.pixelSize: 20
                        color: "#d6b27c"
                        opacity: (albumImage.status === Image.Ready && playerRoot.trackArtUrl !== "") ? 0.0 : 0.65
                        Behavior on opacity { NumberAnimation { duration: 150 } }
                    }
                }

                Image {
                    id: albumImage
                    anchors.fill: parent
                    source: playerRoot.trackArtUrl
                    fillMode: Image.PreserveAspectCrop
                    visible: false
                    asynchronous: false
                    cache: true
                    smooth: true
                    mipmap: true
                    onStatusChanged: {
                        if (status === Image.Ready && playerRoot.trackArtUrl !== "") {
                            artColorSampler.requestPaint();
                        } else if (status === Image.Null || status === Image.Error || playerRoot.trackArtUrl === "") {
                            playerRoot.waveColors = [
                                "rgba(194, 155, 97, 0.20)",
                                "rgba(214, 178, 124, 0.30)",
                                "rgba(230, 200, 150, 0.42)",
                                "rgba(242, 217, 174, 0.92)"
                            ];
                            waveCanvas.requestPaint();
                        }
                    }
                }

                // ---------------------------------------------------------
                // COLOR EXTRACTOR WITH TRANSLUCENT SAND DUNES FALLBACK
                // ---------------------------------------------------------
                Canvas {
                    id: artColorSampler
                    width: 16
                    height: 16
                    visible: false

                    onPaint: {
                        if (albumImage.status !== Image.Ready || playerRoot.trackArtUrl === "") return;
                        let ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        ctx.drawImage(albumImage, 0, 0, width, height);

                        let imgData = ctx.getImageData(0, 0, width, height).data;
                        let buckets = [[], [], [], []];
                        let lowColorSamples = 0;
                        let validSamples = 0;

                        for (let i = 0; i < imgData.length; i += 4) {
                            let r = imgData[i];
                            let g = imgData[i + 1];
                            let b = imgData[i + 2];
                            let a = imgData[i + 3];
                            if (a < 128) continue;

                            let max = Math.max(r, g, b);
                            let min = Math.min(r, g, b);
                            let lum = (max + min) / 2;
                            if (lum < 28 || lum > 244) continue;

                            validSamples++;
                            let chroma = max - min;

                            // Low-colored / desaturated pixels are steered toward Translucent Sand Dunes
                            if (chroma < 26) {
                                lowColorSamples++;
                                continue;
                            }

                            let avg = (r + g + b) / 3;
                            let boost = 1.38;
                            let br = Math.min(255, Math.max(65, Math.round(avg + (r - avg) * boost)));
                            let bg = Math.min(255, Math.max(65, Math.round(avg + (g - avg) * boost)));
                            let bb = Math.min(255, Math.max(65, Math.round(avg + (b - avg) * boost)));

                            let bIdx = 0;
                            if (br >= bg && br >= bb) {
                                bIdx = (bg >= bb) ? 0 : 1;
                            } else if (bg >= br && bg >= bb) {
                                bIdx = 2;
                            } else {
                                bIdx = 3;
                            }
                            buckets[bIdx].push([br, bg, bb]);
                        }

                        buckets.sort((a, b) => a.length - b.length);

                        let vibrantAlphas = [0.22, 0.34, 0.48, 0.95];
                        let duneAlphas = playerRoot.sandDuneAlphas;
                        let dunes = playerRoot.sandDuneFallbacks;

                        // Ratio of desaturated pixels determines how strongly we blend in translucent Sand Dunes
                        let desatRatio = validSamples > 0 ? (lowColorSamples / validSamples) : 1.0;

                        let extracted = [];
                        for (let idx = 0; idx < 4; idx++) {
                            let list = buckets[idx];
                            let duneRgb = dunes[idx];

                            if (list.length > 0 && desatRatio < 0.82) {
                                let sr = 0, sg = 0, sb = 0;
                                for (let k = 0; k < list.length; k++) {
                                    sr += list[k][0];
                                    sg += list[k][1];
                                    sb += list[k][2];
                                }
                                sr = Math.round(sr / list.length);
                                sg = Math.round(sg / list.length);
                                sb = Math.round(sb / list.length);

                                // Blend color & translucency toward Sand Dunes when bucket has few vibrant pixels
                                let duneWeight = (list.length < 6) ? 0.55 : (desatRatio * 0.45);
                                let fr = Math.round(sr * (1.0 - duneWeight) + duneRgb[0] * duneWeight);
                                let fg = Math.round(sg * (1.0 - duneWeight) + duneRgb[1] * duneWeight);
                                let fb = Math.round(sb * (1.0 - duneWeight) + duneRgb[2] * duneWeight);
                                let fa = (vibrantAlphas[idx] * (1.0 - duneWeight) + duneAlphas[idx] * duneWeight).toFixed(2);

                                extracted.push("rgba(" + fr + "," + fg + "," + fb + "," + fa + ")");
                            } else {
                                // Less-colored / monochrome fallback -> Translucent Sand Dunes
                                extracted.push("rgba(" + duneRgb[0] + "," + duneRgb[1] + "," + duneRgb[2] + "," + duneAlphas[idx] + ")");
                            }
                        }

                        playerRoot.waveColors = extracted;
                        waveCanvas.requestPaint();
                    }
                }

                Rectangle {
                    id: albumMask
                    anchors.fill: parent
                    radius: 12
                    color: "#ffffff"
                    visible: false
                }

                OpacityMask {
                    anchors.fill: parent
                    source: albumImage
                    maskSource: albumMask
                    visible: albumImage.status === Image.Ready && playerRoot.trackArtUrl !== ""
                    opacity: visible ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: 150 } }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: 12
                    color: "transparent"
                    border.color: "#ffffff"
                    border.width: 1
                    opacity: 0.08
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        Layout.fillWidth: true
                        text: playerRoot.trackTitle
                        color: "#ffffff"
                        font.pixelSize: 15
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }

                    Rectangle {
                        id: playerSourceBadge
                        visible: playerRoot.activePlayerName !== ""
                        height: 18
                        radius: 9
                        color: badgeMouseArea.containsMouse
                            ? "#2f3549"
                            : (playerRoot.isPlaying ? "#24283b" : "#181920")
                        border.color: playerRoot.isPlaying ? "#d6b27c" : "#414868"
                        border.width: 1
                        implicitWidth: badgeRow.implicitWidth + 12

                        Behavior on color { ColorAnimation { duration: 140 } }
                        Behavior on border.color { ColorAnimation { duration: 140 } }

                        Row {
                            id: badgeRow
                            anchors.centerIn: parent
                            spacing: 4

                            Rectangle {
                                width: 5
                                height: 5
                                radius: 2.5
                                anchors.verticalCenter: parent.verticalCenter
                                color: playerRoot.isPlaying ? "#9ece6a" : "#565f89"
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: {
                                    let baseLabel = playerRoot.formatPlayerBadge(playerRoot.activePlayerName).toUpperCase();
                                    if (playerRoot.activeAppInstanceCount > 1 && playerRoot.playersData[playerRoot.currentPlayerIndex]) {
                                        let tabIdx = playerRoot.playersData[playerRoot.currentPlayerIndex].appInstanceIndex || 1;
                                        baseLabel += " (" + tabIdx + "/" + playerRoot.activeAppInstanceCount + ")";
                                    }
                                    if (playerRoot.playerList.length > 1) {
                                        baseLabel += " • " + (playerRoot.currentPlayerIndex + 1) + "/" + playerRoot.playerList.length;
                                    }
                                    return baseLabel;
                                }
                                color: playerRoot.isPlaying ? "#c0caf5" : "#787c99"
                                font.pixelSize: 9
                                font.weight: Font.Bold
                                font.family: "JetBrains Mono"
                            }
                        }

                        MouseArea {
                            id: badgeMouseArea
                            anchors.fill: parent
                            anchors.margins: -4
                            hoverEnabled: true
                            cursorShape: playerRoot.playerList.length > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                if (playerRoot.playerList.length > 1) {
                                    playerRoot.cyclePlayer(1);
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        Layout.fillWidth: true
                        text: playerRoot.trackArtist
                        color: "#d6b27c"
                        font.pixelSize: 12
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }

                    Text {
                        visible: playerRoot.playingCount > 1
                        text: playerRoot.playingCount + " ACTIVE"
                        color: "#9ece6a"
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        font.family: "JetBrains Mono"
                    }
                }
            }

            // Visualizer Bars
            Item {
                width: 32
                height: 24
                Layout.alignment: Qt.AlignVCenter | Qt.AlignRight

                Row {
                    anchors.centerIn: parent
                    spacing: 3

                    Repeater {
                        model: [
                            { maxH: 18, speed: 120, fall: 240 },
                            { maxH: 24, speed: 100, fall: 280 },
                            { maxH: 16, speed: 140, fall: 220 },
                            { maxH: 22, speed: 95,  fall: 300 },
                            { maxH: 14, speed: 130, fall: 230 }
                        ]

                        Rectangle {
                            id: cavaBar
                            width: 3
                            radius: 1.5
                            color: playerRoot.waveColors[3] || "rgba(242, 217, 174, 0.92)"
                            anchors.verticalCenter: parent.verticalCenter

                            property real currentH: 3
                            height: playerRoot.isPlaying ? currentH : 3

                            Behavior on height {
                                NumberAnimation {
                                    duration: cavaBar.currentH > cavaBar.height ? modelData.speed : modelData.fall
                                    easing.type: cavaBar.currentH > cavaBar.height ? Easing.OutCubic : Easing.InQuad
                                }
                            }

                            Timer {
                                interval: modelData.speed + (index * 18)
                                running: playerRoot.isPlaying
                                repeat: true
                                onTriggered: {
                                    let rnd = 0.35 + Math.random() * 0.65;
                                    cavaBar.currentH = Math.max(3, modelData.maxH * rnd);
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---------------------------------------------------------
        // SAND MOUNTAIN DUNES & CONTINUOUS BACKWARD SEEKBAR SYSTEM
        // ---------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                text: {
                    if (playerRoot.isDragging && playerRoot.lengthSec > 0) {
                        return playerRoot.formatTime(playerRoot.dragRatio * playerRoot.lengthSec);
                    }
                    return playerRoot.formatTime(playerRoot.positionSec);
                }
                color: playerRoot.isDragging ? "#ffffff" : "#d6b27c"
                font.pixelSize: 11
                font.family: "JetBrains Mono"
                Layout.minimumWidth: 32
                Behavior on color { ColorAnimation { duration: 120 } }
            }

            Item {
                id: seekTrack
                Layout.fillWidth: true
                Layout.preferredHeight: 24

                readonly property real effectiveRatio: {
                    if (playerRoot.lengthSec <= 0) return 0.0;
                    if (playerRoot.isDragging) return Math.max(0.0, Math.min(1.0, playerRoot.dragRatio));
                    return Math.max(0.0, Math.min(1.0, playerRoot.positionSec / playerRoot.lengthSec));
                }

                onWidthChanged: {
                    if (width > 0) waveCanvas.requestPaint();
                }

                // Continuous, non-resetting phase variable driven by frameTicker
                property real wavePhase: 0.0
                property real waveAmplitude: playerRoot.isPlaying && !playerRoot.isDragging ? 1.0 : 0.0
                Behavior on waveAmplitude { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }

                // Unplayed background rail
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width
                    height: 4
                    radius: 2
                    color: "#2b2b2b"
                }

                // Hover preview ghost indicator
                Rectangle {
                    visible: seekArea.containsMouse && !playerRoot.isDragging && playerRoot.lengthSec > 0
                    y: (parent.height - height) / 2
                    x: 0
                    width: Math.max(0, Math.min(parent.width, seekArea.hoverX))
                    height: 4
                    radius: 2
                    color: "#ffffff"
                    opacity: 0.12
                }

                Canvas {
                    id: waveCanvas
                    anchors.fill: parent
                    renderTarget: Canvas.FramebufferObject
                    renderStrategy: Canvas.Threaded

                    property real progressRatio: seekTrack.effectiveRatio

                    onProgressRatioChanged: requestPaint()
                    onWidthChanged: requestPaint()

                    Connections {
                        target: seekTrack
                        function onWaveAmplitudeChanged() { waveCanvas.requestPaint(); }
                    }
                    Connections {
                        target: playerRoot
                        function onWaveColorsChanged() { waveCanvas.requestPaint(); }
                    }

                    onPaint: {
                        let ctx = getContext("2d");
                        ctx.reset();

                        let totalW = seekTrack.width;
                        if (totalW <= 0) return;

                        let activeW = totalW * progressRatio;
                        let midY = height / 2;

                        if (activeW <= 1) return;

                        ctx.lineCap = "round";
                        ctx.lineJoin = "round";

                        // ---------------------------------------------------------
                        // 1. TRANSLUCENT SAND MOUNTAINS / DUNES (FILLED SILHOUETTES)
                        // ---------------------------------------------------------
                        let duneBaseY = midY + (3.2 * seekTrack.waveAmplitude) + 1.8;
                        let duneLayers = [
                            // Distant tall desert mountains (slow parallax drift backward)
                            { span: 96.0, speed: 0.35, phaseOff: 0.4, maxH: 10.5, skew: 0.38 },
                            // Midground wind-swept sand dunes
                            { span: 64.0, speed: 0.62, phaseOff: 2.3, maxH: 8.2,  skew: 0.45 },
                            // Foreground low dune ridges
                            { span: 42.0, speed: 0.92, phaseOff: 4.5, maxH: 6.0,  skew: 0.32 }
                        ];

                        let step = 1.5;

                        for (let d = 0; d < duneLayers.length; d++) {
                            let dune = duneLayers[d];
                            ctx.fillStyle = playerRoot.waveColors[d] || "rgba(214, 178, 124, 0.28)";

                            ctx.beginPath();
                            ctx.moveTo(0, duneBaseY);

                            for (let x = 0; x <= activeW; x += step) {
                                // Smooth taper at left origin and right scrub thumb
                                let edgeTaper = Math.min(1.0, Math.min(x / 14.0, (activeW - x) / 14.0));
                                let theta = (x / dune.span) * (Math.PI * 2) + (seekTrack.wavePhase * dune.speed) + dune.phaseOff;

                                // Asymmetric sand mountain profile: gentle windward climb + steeper leeward slip-face
                                let primaryPeak = Math.pow(0.5 + 0.5 * Math.sin(theta), 1.45);
                                let ridgeCrest = Math.pow(0.5 + 0.5 * Math.sin(theta * 2.0 - 0.75), 1.8) * dune.skew;
                                let normalizedHeight = (primaryPeak + ridgeCrest) / (1.0 + dune.skew);

                                let mountainHeight = (1.5 + (dune.maxH * seekTrack.waveAmplitude * normalizedHeight)) * edgeTaper;
                                let y = duneBaseY - mountainHeight;
                                ctx.lineTo(x, y);
                            }

                            ctx.lineTo(activeW, duneBaseY);
                            ctx.closePath();
                            ctx.fill();
                        }

                        // ---------------------------------------------------------
                        // 2. PRIMARY FOREGROUND CREST SQUIGGLE (CONTINUOUS LINE)
                        // ---------------------------------------------------------
                        ctx.lineWidth = 2.8;
                        ctx.strokeStyle = playerRoot.waveColors[3] || "rgba(242, 217, 174, 0.92)";

                        ctx.beginPath();
                        ctx.moveTo(0, midY);

                        let crestWl = 32.0;
                        let crestSpeed = 1.25;
                        let crestAmp = 2.8 * seekTrack.waveAmplitude;

                        for (let x = 0; x <= activeW; x += step) {
                            let edgeDamp = Math.min(1.0, Math.min(x / 12.0, (activeW - x) / 12.0));
                            let theta = (x / crestWl) * (Math.PI * 2) + (seekTrack.wavePhase * crestSpeed);
                            let y = midY + Math.sin(theta) * (crestAmp * edgeDamp);
                            ctx.lineTo(x, y);
                        }

                        ctx.lineTo(activeW, midY);
                        ctx.stroke();
                    }
                }

                Rectangle {
                    id: scrubThumb
                    width: 10
                    height: 10
                    radius: 5
                    color: "#ffffff"
                    anchors.verticalCenter: parent.verticalCenter
                    z: 5

                    x: {
                        if (seekTrack.width <= 0) return 0;
                        return Math.max(0, Math.min(seekTrack.width - width, (seekTrack.width * seekTrack.effectiveRatio) - (width / 2)));
                    }

                    scale: playerRoot.isDragging ? 1.35 : (seekArea.containsMouse ? 1.15 : (playerRoot.isPlaying ? 1.0 : 0.85))
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutQuint } }
                }

                MouseArea {
                    id: seekArea
                    anchors.fill: parent
                    anchors.topMargin: -6
                    anchors.bottomMargin: -6
                    hoverEnabled: true
                    cursorShape: playerRoot.lengthSec > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                    preventStealing: true
                    enabled: playerRoot.lengthSec > 0

                    property real hoverX: 0

                    function ratioFromMouse(mouseX) {
                        if (seekTrack.width <= 0) return 0.0;
                        let clampedX = Math.max(0.0, Math.min(mouseX, seekTrack.width));
                        return clampedX / seekTrack.width;
                    }

                    onPressed: (mouse) => {
                        if (playerRoot.lengthSec <= 0) return;
                        playerRoot.isDragging = true;
                        playerRoot.dragRatio = ratioFromMouse(mouse.x);
                        playerRoot.positionSec = playerRoot.dragRatio * playerRoot.lengthSec;
                        waveCanvas.requestPaint();
                    }

                    onPositionChanged: (mouse) => {
                        hoverX = mouse.x;
                        if (pressed && playerRoot.isDragging) {
                            playerRoot.dragRatio = ratioFromMouse(mouse.x);
                            playerRoot.positionSec = playerRoot.dragRatio * playerRoot.lengthSec;
                            waveCanvas.requestPaint();
                        }
                    }

                    onReleased: (mouse) => {
                        if (!playerRoot.isDragging) return;
                        let finalRatio = ratioFromMouse(mouse.x);
                        playerRoot.dragRatio = finalRatio;
                        playerRoot.isDragging = false;
                        playerRoot.performSeek(finalRatio * playerRoot.lengthSec);
                    }

                    onCanceled: {
                        playerRoot.isDragging = false;
                        playerRoot.positionSec = playerRoot.computeLivePosition(Date.now());
                        waveCanvas.requestPaint();
                    }

                    onWheel: (wheel) => {
                        if (playerRoot.lengthSec <= 0) return;
                        let delta = (wheel.angleDelta.y > 0 || wheel.angleDelta.x > 0) ? 5.0 : -5.0;
                        playerRoot.seekRelative(delta);
                        wheel.accepted = true;
                    }
                }
            }

            Text {
                text: playerRoot.lengthSec > 0 ? playerRoot.formatTime(playerRoot.lengthSec) : "--:--"
                color: "#565f89"
                font.pixelSize: 11
                font.family: "JetBrains Mono"
                horizontalAlignment: Text.AlignRight
                Layout.minimumWidth: 32
            }
        }

        // ---------------------------------------------------------
        // TRANSPORT CONTROLS
        // ---------------------------------------------------------
        RowLayout {
            id: controlsRow
            Layout.alignment: Qt.AlignHCenter
            spacing: 38

            readonly property bool hasActiveMedia: playerRoot.activePlayerName !== ""

            // Prev Button
            Item {
                id: prevBtn
                width: 28
                height: 28

                Item {
                    id: prevJellyContainer
                    anchors.centerIn: parent
                    width: 22
                    height: 20

                    property real squashX: 1.0
                    property real squashY: 1.0
                    property real offsetX: 0.0

                    transform: [
                        Scale {
                            origin.x: 11; origin.y: 10
                            xScale: prevJellyContainer.squashX
                            yScale: prevJellyContainer.squashY
                        },
                        Translate {
                            x: prevJellyContainer.offsetX
                        }
                    ]

                    SequentialAnimation {
                        id: prevLiquidAnim
                        ParallelAnimation {
                            NumberAnimation { target: prevJellyContainer; property: "squashX"; to: 1.25; duration: 110; easing.type: Easing.OutQuad }
                            NumberAnimation { target: prevJellyContainer; property: "squashY"; to: 0.80; duration: 110; easing.type: Easing.OutQuad }
                            NumberAnimation { target: prevJellyContainer; property: "offsetX"; to: -3.0; duration: 110; easing.type: Easing.OutQuad }
                        }
                        ParallelAnimation {
                            NumberAnimation { target: prevJellyContainer; property: "squashX"; to: 1.0; duration: 260; easing.type: Easing.OutQuint }
                            NumberAnimation { target: prevJellyContainer; property: "squashY"; to: 1.0; duration: 260; easing.type: Easing.OutQuint }
                            NumberAnimation { target: prevJellyContainer; property: "offsetX"; to: 0.0; duration: 260; easing.type: Easing.OutQuint }
                        }
                    }

                    Rectangle {
                        id: prevDroplet
                        anchors.centerIn: parent
                        width: 6; height: 6; radius: width / 2
                        color: playerRoot.waveColors[3] || "rgba(242, 217, 174, 0.92)"
                        opacity: 0.0

                        ParallelAnimation {
                            id: prevDropletAnim
                            NumberAnimation { target: prevDroplet; property: "width"; from: 6; to: 30; duration: 380; easing.type: Easing.OutCubic }
                            NumberAnimation { target: prevDroplet; property: "opacity"; from: 0.35; to: 0.0; duration: 380; easing.type: Easing.OutCubic }
                        }
                    }

                    Rectangle {
                        width: 3.5; height: 16; radius: 1.75
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        color: (prevArea.containsMouse && controlsRow.hasActiveMedia) ? "#ffffff" : "#c5c5c5"
                        opacity: controlsRow.hasActiveMedia ? 1.0 : 0.35
                        Behavior on color { ColorAnimation { duration: 150 } }
                        Behavior on opacity { NumberAnimation { duration: 150 } }
                    }

                    Shape {
                        anchors.fill: parent
                        layer.enabled: true
                        layer.samples: 4
                        opacity: controlsRow.hasActiveMedia ? 1.0 : 0.35
                        Behavior on opacity { NumberAnimation { duration: 150 } }

                        ShapePath {
                            strokeWidth: 0
                            fillColor: (prevArea.containsMouse && controlsRow.hasActiveMedia) ? "#ffffff" : "#c5c5c5"
                            Behavior on fillColor { ColorAnimation { duration: 150 } }

                            startX: 12.5; startY: 2.5
                            PathArc { x: 11.5; y: 3.2; radiusX: 1.5; radiusY: 1.5 }
                            PathLine { x: 5.5; y: 8.8 }
                            PathArc { x: 5.5; y: 11.2; radiusX: 1.5; radiusY: 1.5 }
                            PathLine { x: 11.5; y: 16.8 }
                            PathArc { x: 12.5; y: 17.5; radiusX: 1.5; radiusY: 1.5 }
                            PathArc { x: 13.5; y: 16.5; radiusX: 1.5; radiusY: 1.5 }
                            PathLine { x: 13.5; y: 3.5 }
                            PathArc { x: 12.5; y: 2.5; radiusX: 1.5; radiusY: 1.5 }
                        }

                        ShapePath {
                            strokeWidth: 0
                            fillColor: (prevArea.containsMouse && controlsRow.hasActiveMedia) ? "#ffffff" : "#c5c5c5"
                            Behavior on fillColor { ColorAnimation { duration: 150 } }

                            startX: 20.5; startY: 2.5
                            PathArc { x: 19.5; y: 3.2; radiusX: 1.5; radiusY: 1.5 }
                            PathLine { x: 13.5; y: 8.8 }
                            PathArc { x: 13.5; y: 11.2; radiusX: 1.5; radiusY: 1.5 }
                            PathLine { x: 19.5; y: 16.8 }
                            PathArc { x: 20.5; y: 17.5; radiusX: 1.5; radiusY: 1.5 }
                            PathArc { x: 21.5; y: 16.5; radiusX: 1.5; radiusY: 1.5 }
                            PathLine { x: 21.5; y: 3.5 }
                            PathArc { x: 20.5; y: 2.5; radiusX: 1.5; radiusY: 1.5 }
                        }
                    }
                }

                MouseArea {
                    id: prevArea
                    anchors.fill: parent
                    anchors.margins: -12
                    hoverEnabled: controlsRow.hasActiveMedia
                    cursorShape: controlsRow.hasActiveMedia ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        if (!controlsRow.hasActiveMedia) return;
                        prevLiquidAnim.restart();
                        prevDropletAnim.restart();
                        playerRoot.lastSeekTimestamp = Date.now();
                        playerRoot.targetSeekSec = 0;
                        playerRoot.setClockAnchor(0, Date.now());
                        playerRoot.runPlayerctl(["previous"]);
                    }
                }
            }

            // Play/Pause Button
            Item {
                id: playPauseBtn
                width: 28
                height: 28

                Item {
                    id: jellyContainer
                    anchors.centerIn: parent
                    width: 24
                    height: 24
                    opacity: controlsRow.hasActiveMedia ? 1.0 : 0.35
                    Behavior on opacity { NumberAnimation { duration: 150 } }

                    property real squashX: 1.0
                    property real squashY: 1.0

                    transform: Scale {
                        origin.x: 12; origin.y: 12
                        xScale: jellyContainer.squashX
                        yScale: jellyContainer.squashY
                    }

                    SequentialAnimation {
                        id: liquidSquashAnim
                        ParallelAnimation {
                            NumberAnimation { target: jellyContainer; property: "squashX"; to: 1.22; duration: 100; easing.type: Easing.OutQuad }
                            NumberAnimation { target: jellyContainer; property: "squashY"; to: 0.82; duration: 100; easing.type: Easing.OutQuad }
                        }
                        ParallelAnimation {
                            NumberAnimation { target: jellyContainer; property: "squashX"; to: 1.0; duration: 280; easing.type: Easing.OutQuint }
                            NumberAnimation { target: jellyContainer; property: "squashY"; to: 1.0; duration: 280; easing.type: Easing.OutQuint }
                        }
                    }

                    Rectangle {
                        id: liquidDroplet
                        anchors.centerIn: parent
                        width: 8; height: 8; radius: width / 2
                        color: playerRoot.waveColors[3] || "rgba(242, 217, 174, 0.92)"
                        opacity: 0.0

                        ParallelAnimation {
                            id: dropletRippleAnim
                            NumberAnimation { target: liquidDroplet; property: "width"; from: 6; to: 32; duration: 400; easing.type: Easing.OutCubic }
                            NumberAnimation { target: liquidDroplet; property: "opacity"; from: 0.35; to: 0.0; duration: 400; easing.type: Easing.OutCubic }
                        }
                    }

                    // Pause Icon
                    Item {
                        anchors.fill: parent
                        opacity: playerRoot.isPlaying ? 1.0 : 0.0
                        scale: playerRoot.isPlaying ? 1.0 : 0.65
                        visible: opacity > 0

                        Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutQuad } }
                        Behavior on scale   { NumberAnimation { duration: 280; easing.type: Easing.OutQuint } }

                        Row {
                            anchors.centerIn: parent
                            spacing: playerRoot.isPlaying ? 5.5 : 2.0
                            Behavior on spacing { NumberAnimation { duration: 260; easing.type: Easing.OutQuint } }

                            Rectangle {
                                width: 4.5; height: 17; radius: 2.25
                                color: (playArea.containsMouse && controlsRow.hasActiveMedia) ? "#ffffff" : "#ececec"
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                            Rectangle {
                                width: 4.5; height: 17; radius: 2.25
                                color: (playArea.containsMouse && controlsRow.hasActiveMedia) ? "#ffffff" : "#ececec"
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }
                    }

                    // Play Icon
                    Item {
                        anchors.fill: parent
                        opacity: !playerRoot.isPlaying ? 1.0 : 0.0
                        scale: !playerRoot.isPlaying ? 1.0 : 0.65
                        visible: opacity > 0

                        Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutQuad } }
                        Behavior on scale   { NumberAnimation { duration: 280; easing.type: Easing.OutQuint } }

                        Shape {
                            anchors.centerIn: parent
                            width: 18; height: 18
                            layer.enabled: true; layer.samples: 4

                            ShapePath {
                                strokeWidth: 0
                                fillColor: (playArea.containsMouse && controlsRow.hasActiveMedia) ? "#ffffff" : "#ececec"
                                Behavior on fillColor { ColorAnimation { duration: 150 } }

                                startX: 3.0; startY: 2.5
                                PathArc { x: 4.8; y: 1.8; radiusX: 2.0; radiusY: 2.0 }
                                PathLine { x: 15.5; y: 8.0 }
                                PathArc { x: 15.5; y: 10.0; radiusX: 2.0; radiusY: 2.0 }
                                PathLine { x: 4.8; y: 16.2 }
                                PathArc { x: 3.0; y: 15.5; radiusX: 2.0; radiusY: 2.0 }
                                PathLine { x: 3.0; y: 2.5 }
                            }
                        }
                    }
                }

                MouseArea {
                    id: playArea
                    anchors.fill: parent
                    anchors.margins: -12
                    hoverEnabled: controlsRow.hasActiveMedia
                    cursorShape: controlsRow.hasActiveMedia ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        if (!controlsRow.hasActiveMedia) return;
                        liquidSquashAnim.restart();
                        dropletRippleAnim.restart();
                        playerRoot.statusStr = playerRoot.isPlaying ? "Paused" : "Playing";
                        playerRoot.runPlayerctl(["play-pause"]);
                    }
                }
            }

            // Next Button
            Item {
                id: nextBtn
                width: 28
                height: 28

                Item {
                    id: nextJellyContainer
                    anchors.centerIn: parent
                    width: 22
                    height: 20

                    property real squashX: 1.0
                    property real squashY: 1.0
                    property real offsetX: 0.0

                    transform: [
                        Scale {
                            origin.x: 11; origin.y: 10
                            xScale: nextJellyContainer.squashX
                            yScale: nextJellyContainer.squashY
                        },
                        Translate {
                            x: nextJellyContainer.offsetX
                        }
                    ]

                    SequentialAnimation {
                        id: nextLiquidAnim
                        ParallelAnimation {
                            NumberAnimation { target: nextJellyContainer; property: "squashX"; to: 1.25; duration: 110; easing.type: Easing.OutQuad }
                            NumberAnimation { target: nextJellyContainer; property: "squashY"; to: 0.80; duration: 110; easing.type: Easing.OutQuad }
                            NumberAnimation { target: nextJellyContainer; property: "offsetX"; to: 3.0; duration: 110; easing.type: Easing.OutQuad }
                        }
                        ParallelAnimation {
                            NumberAnimation { target: nextJellyContainer; property: "squashX"; to: 1.0; duration: 260; easing.type: Easing.OutQuint }
                            NumberAnimation { target: nextJellyContainer; property: "squashY"; to: 1.0; duration: 260; easing.type: Easing.OutQuint }
                            NumberAnimation { target: nextJellyContainer; property: "offsetX"; to: 0.0; duration: 260; easing.type: Easing.OutQuint }
                        }
                    }

                    Rectangle {
                        id: nextDroplet
                        anchors.centerIn: parent
                        width: 6; height: 6; radius: width / 2
                        color: playerRoot.waveColors[3] || "rgba(242, 217, 174, 0.92)"
                        opacity: 0.0

                        ParallelAnimation {
                            id: nextDropletAnim
                            NumberAnimation { target: nextDroplet; property: "width"; from: 6; to: 30; duration: 380; easing.type: Easing.OutCubic }
                            NumberAnimation { target: nextDroplet; property: "opacity"; from: 0.35; to: 0.0; duration: 380; easing.type: Easing.OutCubic }
                        }
                    }

                    Shape {
                        anchors.fill: parent
                        layer.enabled: true
                        layer.samples: 4
                        opacity: controlsRow.hasActiveMedia ? 1.0 : 0.35
                        Behavior on opacity { NumberAnimation { duration: 150 } }

                        ShapePath {
                            strokeWidth: 0
                            fillColor: (nextArea.containsMouse && controlsRow.hasActiveMedia) ? "#ffffff" : "#c5c5c5"
                            Behavior on fillColor { ColorAnimation { duration: 150 } }

                            startX: 1.5; startY: 2.5
                            PathArc { x: 2.5; y: 3.2; radiusX: 1.5; radiusY: 1.5 }
                            PathLine { x: 8.5; y: 8.8 }
                            PathArc { x: 8.5; y: 11.2; radiusX: 1.5; radiusY: 1.5 }
                            PathLine { x: 2.5; y: 16.8 }
                            PathArc { x: 1.5; y: 17.5; radiusX: 1.5; radiusY: 1.5 }
                            PathArc { x: 0.5; y: 16.5; radiusX: 1.5; radiusY: 1.5 }
                            PathLine { x: 0.5; y: 3.5 }
                            PathArc { x: 1.5; y: 2.5; radiusX: 1.5; radiusY: 1.5 }
                        }

                        ShapePath {
                            strokeWidth: 0
                            fillColor: (nextArea.containsMouse && controlsRow.hasActiveMedia) ? "#ffffff" : "#c5c5c5"
                            Behavior on fillColor { ColorAnimation { duration: 150 } }

                            startX: 9.5; startY: 2.5
                            PathArc { x: 10.5; y: 3.2; radiusX: 1.5; radiusY: 1.5 }
                            PathLine { x: 16.5; y: 8.8 }
                            PathArc { x: 16.5; y: 11.2; radiusX: 1.5; radiusY: 1.5 }
                            PathLine { x: 10.5; y: 16.8 }
                            PathArc { x: 9.5; y: 17.5; radiusX: 1.5; radiusY: 1.5 }
                            PathArc { x: 8.5; y: 16.5; radiusX: 1.5; radiusY: 1.5 }
                            PathLine { x: 8.5; y: 3.5 }
                            PathArc { x: 9.5; y: 2.5; radiusX: 1.5; radiusY: 1.5 }
                        }
                    }

                    Rectangle {
                        width: 3.5; height: 16; radius: 1.75
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        color: (nextArea.containsMouse && controlsRow.hasActiveMedia) ? "#ffffff" : "#c5c5c5"
                        opacity: controlsRow.hasActiveMedia ? 1.0 : 0.35
                        Behavior on color { ColorAnimation { duration: 150 } }
                        Behavior on opacity { NumberAnimation { duration: 150 } }
                    }
                }

                MouseArea {
                    id: nextArea
                    anchors.fill: parent
                    anchors.margins: -12
                    hoverEnabled: controlsRow.hasActiveMedia
                    cursorShape: controlsRow.hasActiveMedia ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        if (!controlsRow.hasActiveMedia) return;
                        nextLiquidAnim.restart();
                        nextDropletAnim.restart();
                        playerRoot.lastSeekTimestamp = Date.now();
                        playerRoot.targetSeekSec = 0;
                        playerRoot.setClockAnchor(0, Date.now());
                        playerRoot.runPlayerctl(["next"]);
                    }
                }
            }
        }
    }
}