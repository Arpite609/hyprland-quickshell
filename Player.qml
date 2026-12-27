import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

Item {
    id: playerRoot
    anchors.fill: parent
    property var backend: (typeof statusManager !== "undefined") ? statusManager : null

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
    property real lastBackendPos: 0.0
    property double lastBoundaryPollMs: 0
    // 3 vibrant [r, g, b] stops extracted from the active media thumbnail
    property var auroraPalette: [
        [255, 78, 92],   // Primary dominant accent (also drives thumb & glow)
        [244, 63, 194],  // Secondary vivid thumbnail hue
        [102, 108, 255]  // Tertiary complementary/analogous hue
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
            if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint();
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
        if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint();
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
        if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint();

        if (backend && backend.mediaSeek) {
            backend.mediaSeek(activePlayerName, clamped);
        }
    }

    function seekRelative(deltaSec) {
        if (lengthSec <= 0 || activePlayerName === "") return;
        let baseSec = isDragging ? (dragRatio * lengthSec) : positionSec;
        performSeek(baseSec + deltaSec);
    }

    function refreshImmediate() {
        if (backend && backend.mediaRefresh) {
            backend.mediaRefresh();
        }
        positionSec = computeLivePosition(Date.now());
        if (visible && width > 20) {
            if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint();
        }
        if (visible && albumImage.status === Image.Ready && trackArtUrl !== "") {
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
        if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint();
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

        let clampedPos = (lengthSec > 0) ? Math.max(0.0, Math.min(lengthSec, p.pos)) : Math.max(0.0, p.pos);
        let prevPos = lastBackendPos;
        lastBackendPos = clampedPos;

        if (playerChanged || trackChanged) {
            targetSeekSec = -1;
            lastSeekTimestamp = 0;
            setClockAnchor(clampedPos, now);
            return;
        }

        if (isDragging) return;

        // If we recently seeked, only accept D-Bus updates once caught up
        if (inSeekGuard && targetSeekSec >= 0) {
            if (Math.abs(clampedPos - targetSeekSec) <= 1.5) {
                targetSeekSec = -1;
                setClockAnchor(clampedPos, now);
            }
            return;
        }

        let liveEst = computeLivePosition(now);
        // Catch any repeat/loop wrap-around (including very short videos)
        let loopedBack = (prevPos >= 0 && (clampedPos + 0.4 < prevPos))
                      || (clampedPos + 0.6 < liveEst);

        if (forcePosReset || loopedBack || Math.abs(clampedPos - liveEst) > 1.0) {
            targetSeekSec = -1;
            lastSeekTimestamp = 0;
            setClockAnchor(clampedPos, now);
        }

        if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint();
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
    // RUST BACKEND MPRIS BRIDGE (ZERO FORKS, ZERO IDLE POLLING)
    // ---------------------------------------------------------
    function runPlayerctl(action) {
        if (playerRoot.activePlayerName === "" || !backend || !backend.mediaAction) return;
        playerRoot.lastActionTime = Date.now();
        let act = Array.isArray(action) ? action[0] : action;
        backend.mediaAction(playerRoot.activePlayerName, act);
    }

    function applyBackendMedia() {
        if (!backend) return;
        let now = Date.now();
        let inSeekGuard = (now - playerRoot.lastSeekTimestamp) < playerRoot.seekCooldownMs;
        let combined = backend.mediaPlayers || [];

        if (combined.length === 0) {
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

        let names = [];
        for (let i = 0; i < combined.length; i++) {
            names.push(combined[i].instance);
        }

        playerRoot.appInstanceCounts = backend.mediaAppCounts || ({});
        playerRoot.playingCount = backend.mediaPlayingCount || 0;
        playerRoot.playersData = combined;
        playerRoot.playerList = names;

        let existingIdx = names.indexOf(playerRoot.activePlayerName);
        if (existingIdx === -1) {
            playerRoot.userPinnedPlayer = false;
            playerRoot.currentPlayerIndex = 0;
            playerRoot.syncSelectedPlayerUI(true);
        } else if (playerRoot.playingCount > 0 && combined[existingIdx].status !== "Playing") {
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

    Connections {
        target: playerRoot.backend
        function onMediaUpdated() {
            playerRoot.applyBackendMedia();
        }
    }

    // VSync-locked FrameAnimation — ONLY runs when Player UI is actually visible!
    FrameAnimation {
        id: frameTicker
        running: playerRoot.visible && (playerRoot.isPlaying || seekTrack.waveAmplitude > 0.01)

        property double lastFrameTime: Date.now()

        onRunningChanged: {
            lastFrameTime = Date.now();
        }

        onTriggered: {
            let now = Date.now();
            let dt = Math.min(0.1, Math.max(0.001, (now - lastFrameTime) / 1000.0));
            lastFrameTime = now;

            if (playerRoot.isPlaying) {
                seekTrack.wavePhase = (seekTrack.wavePhase + dt * 3.2) % (Math.PI * 2000.0);
            }

            if (playerRoot.isPlaying && !playerRoot.isDragging && playerRoot.lengthSec > 0) {
                let rawLive = playerRoot.anchorPos + Math.max(0.0, (now - playerRoot.anchorTime) / 1000.0);
                playerRoot.positionSec = Math.min(playerRoot.lengthSec, rawLive);

                let nearEnd = rawLive >= (playerRoot.lengthSec - 0.8);
                let isShortClip = playerRoot.lengthSec <= 20.0;
                let pollMs = nearEnd ? 250 : (isShortClip ? 650 : 999999);

                if ((nearEnd || isShortClip) && (now - playerRoot.lastBoundaryPollMs) >= pollMs) {
                    playerRoot.lastBoundaryPollMs = now;
                    if (playerRoot.backend && playerRoot.backend.mediaRefresh) {
                        playerRoot.backend.mediaRefresh();
                    }
                }
            }

            if (playerRoot.visible && playerRoot.width > 20) {
                if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint();
            }
        }
    }

    Component.onCompleted: {
        applyBackendMedia();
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
        anchors.leftMargin: playerRoot.playerList.length > 1 ? 14 : 4
        anchors.rightMargin: playerRoot.playerList.length > 1 ? 14 : 4
        spacing: 0

        property real slideOffsetY: 0
        transform: Translate { y: contentColumn.slideOffsetY }

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 52
            spacing: 12

            Item {
                id: albumArtContainer
                Layout.preferredWidth: 52
                Layout.preferredHeight: 52
                Layout.alignment: Qt.AlignVCenter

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
                            if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint();
                        }
                    }
                }

                // ---------------------------------------------------------
                // COLOR EXTRACTOR WITH TRANSLUCENT SAND DUNES FALLBACK
                // ---------------------------------------------------------
                Canvas {
                    id: artColorSampler
                    width: 24
                    height: 24
                    visible: false

                    function rgbToHsl(r, g, b) {
                        r /= 255; g /= 255; b /= 255;
                        let max = Math.max(r, g, b), min = Math.min(r, g, b);
                        let h = 0, s = 0, l = (max + min) / 2;
                        if (max !== min) {
                            let d = max - min;
                            s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
                            if (max === r) h = ((g - b) / d + (g < b ? 6 : 0)) / 6;
                            else if (max === g) h = ((b - r) / d + 2) / 6;
                            else h = ((r - g) / d + 4) / 6;
                        }
                        return [h, s, l];
                    }

                    function hslToRgb(h, s, l) {
                        h = ((h % 1.0) + 1.0) % 1.0;
                        let r, g, b;
                        if (s === 0) {
                            r = g = b = l;
                        } else {
                            let q = l < 0.5 ? l * (1 + s) : l + s - l * s;
                            let p = 2 * l - q;
                            let hue2rgb = (t) => {
                                if (t < 0) t += 1;
                                if (t > 1) t -= 1;
                                if (t < 1/6) return p + (q - p) * 6 * t;
                                if (t < 1/2) return q;
                                if (t < 2/3) return p + (q - p) * (2/3 - t) * 6;
                                return p;
                            };
                            r = hue2rgb(h + 1/3);
                            g = hue2rgb(h);
                            b = hue2rgb(h - 1/3);
                        }
                        return [Math.round(r * 255), Math.round(g * 255), Math.round(b * 255)];
                    }

                    onPaint: {
                        if (albumImage.status !== Image.Ready || playerRoot.trackArtUrl === "") return;
                        let ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        ctx.drawImage(albumImage, 0, 0, width, height);

                        let imgData = ctx.getImageData(0, 0, width, height).data;

                        // 12 hue bins (30 deg each), weighted by pixel vibrancy
                        let bins = [];
                        for (let b = 0; b < 12; b++) bins.push({ score: 0, hSum: 0, sSum: 0, lSum: 0, wSum: 0 });

                        for (let i = 0; i < imgData.length; i += 4) {
                            if (imgData[i + 3] < 128) continue;
                            let hsl = rgbToHsl(imgData[i], imgData[i + 1], imgData[i + 2]);
                            let h = hsl[0], s = hsl[1], l = hsl[2];
                            if (l < 0.10 || l > 0.92 || s < 0.14) continue;

                            let idx = Math.floor(h * 12) % 12;
                            // Favor saturated, mid-bright colors that glow nicely on dark cards
                            let weight = (s * s) * (1.0 - Math.abs(l - 0.52));
                            bins[idx].score += weight;
                            bins[idx].hSum += h * weight;
                            bins[idx].sSum += s * weight;
                            bins[idx].lSum += l * weight;
                            bins[idx].wSum += weight;
                        }

                        let ranked = bins
                            .map((bin, idx) => ({ idx: idx, bin: bin }))
                            .filter(x => x.bin.wSum > 0.05)
                            .sort((a, b) => b.bin.score - a.bin.score);

                        let pickedHsl = [];
                        for (let k = 0; k < ranked.length && pickedHsl.length < 3; k++) {
                            let b = ranked[k].bin;
                            let h = b.hSum / b.wSum;
                            let s = Math.max(0.76, Math.min(0.98, (b.sSum / b.wSum) * 1.25));
                            let l = Math.max(0.50, Math.min(0.64, (b.lSum / b.wSum) * 0.6 + 0.25));

                            // Ensure distinct hue separation (>= 40 deg) for a multi-color aurora
                            let tooClose = false;
                            for (let p = 0; p < pickedHsl.length; p++) {
                                let dh = Math.abs(h - pickedHsl[p][0]);
                                if (Math.min(dh, 1.0 - dh) < 0.11) {
                                    tooClose = true;
                                    break;
                                }
                            }
                            if (!tooClose) pickedHsl.push([h, s, l]);
                        }

                        // Fill remaining slots with vibrant harmonious companion hues
                        if (pickedHsl.length === 0) {
                            pickedHsl = [[0.98, 0.88, 0.58], [0.87, 0.90, 0.60], [0.64, 0.88, 0.62]];
                        } else {
                            let base = pickedHsl[0];
                            if (pickedHsl.length === 1) {
                                pickedHsl.push([(base[0] + 0.11) % 1.0, 0.92, 0.60]);
                            }
                            if (pickedHsl.length === 2) {
                                pickedHsl.push([(base[0] + 0.86) % 1.0, 0.88, 0.62]);
                            }
                        }

                        let pal = [
                            hslToRgb(pickedHsl[0][0], pickedHsl[0][1], pickedHsl[0][2]),
                            hslToRgb(pickedHsl[1][0], pickedHsl[1][1], pickedHsl[1][2]),
                            hslToRgb(pickedHsl[2][0], pickedHsl[2][1], pickedHsl[2][2])
                        ];

                        playerRoot.auroraPalette = pal;
                        playerRoot.waveColors = [
                            "rgba(" + pal[2][0] + "," + pal[2][1] + "," + pal[2][2] + ",0.85)",
                            "rgba(" + pal[1][0] + "," + pal[1][1] + "," + pal[1][2] + ",0.90)",
                            "rgba(" + pal[0][0] + "," + pal[0][1] + "," + pal[0][2] + ",0.95)",
                            "rgba(" + pal[0][0] + "," + pal[0][1] + "," + pal[0][2] + ",1.0)"
                        ];
                        if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint();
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
                Layout.alignment: Qt.AlignVCenter
                spacing: 4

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
                        Layout.preferredHeight: 18
                        Layout.preferredWidth: badgeRow.implicitWidth + 12
                        Layout.alignment: Qt.AlignVCenter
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
                Layout.preferredWidth: 32
                Layout.preferredHeight: 24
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
                                running: playerRoot.visible && playerRoot.isPlaying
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
        Item { Layout.fillHeight: true; Layout.minimumHeight: 4 }

        // ---------------------------------------------------------
        // AURORA SEEKBAR SYSTEM (TIMESTAMPS ALIGNED TO baseY)
        // ---------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 34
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
                horizontalAlignment: Text.AlignLeft
                Layout.preferredWidth: 36
                Layout.alignment: Qt.AlignBottom
                Layout.bottomMargin: 4
                Behavior on color { ColorAnimation { duration: 120 } }
            }

            Item {
                id: seekTrack
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                Layout.alignment: Qt.AlignVCenter

                readonly property real baseY: height - 11
                readonly property real thumbSize: 16
                readonly property real thumbRadius: thumbSize / 2

                readonly property real effectiveRatio: {
                    if (playerRoot.lengthSec <= 0) return 0.0;
                    if (playerRoot.isDragging) return Math.max(0.0, Math.min(1.0, playerRoot.dragRatio));
                    return Math.max(0.0, Math.min(1.0, playerRoot.positionSec / playerRoot.lengthSec));
                }

                readonly property var c0: (playerRoot.auroraPalette && playerRoot.auroraPalette[0]) ? playerRoot.auroraPalette[0] : [255, 78, 92]
                readonly property var c1: (playerRoot.auroraPalette && playerRoot.auroraPalette[1]) ? playerRoot.auroraPalette[1] : [244, 63, 194]
                readonly property var c2: (playerRoot.auroraPalette && playerRoot.auroraPalette[2]) ? playerRoot.auroraPalette[2] : [102, 108, 255]

                function rgbaStr(rgb, a) {
                    return "rgba(" + rgb[0] + "," + rgb[1] + "," + rgb[2] + "," + a + ")";
                }

                readonly property string thumbFillColor: rgbaStr(c0, 1.0)

                onWidthChanged: {
                    if (width > 0 && playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint();
                }

                // Driven by FrameAnimation in Player.qml (only ticks while visible & playing)
                property real wavePhase: 0.0
                property real waveAmplitude: playerRoot.isPlaying && !playerRoot.isDragging ? 1.0 : 0.0
                Behavior on waveAmplitude { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }

                Canvas {
                    id: waveCanvas
                    anchors.fill: parent
                    renderTarget: Canvas.FramebufferObject
                    renderStrategy: Canvas.Threaded

                    property real progressRatio: seekTrack.effectiveRatio

                    onProgressRatioChanged: if (playerRoot.visible && playerRoot.width > 20) requestPaint()
                    onWidthChanged: if (playerRoot.visible && playerRoot.width > 20) requestPaint()

                    Connections {
                        target: seekTrack
                        function onWaveAmplitudeChanged() { if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint(); }
                    }
                    Connections {
                        target: playerRoot
                        function onAuroraPaletteChanged() { if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint(); }
                    }

                    onPaint: {
                        let ctx = getContext("2d");
                        ctx.reset();

                        let totalW = seekTrack.width;
                        if (totalW <= 0) return;

                        let baseY = seekTrack.baseY;
                        let thumbR = seekTrack.thumbRadius;
                        let thumbX = Math.max(thumbR + 2, Math.min(totalW - thumbR - 2, totalW * progressRatio));
                        let playedEnd = Math.max(0, thumbX - thumbR + 1);
                        let unplayedStart = Math.min(totalW, thumbX + thumbR + 4);
                        let amp = seekTrack.waveAmplitude;
                        let phase = seekTrack.wavePhase;

                        let c0 = seekTrack.c0;
                        let c1 = seekTrack.c1;
                        let c2 = seekTrack.c2;

                        ctx.lineCap = "round";
                        ctx.lineJoin = "round";

                        // 1. UNPLAYED TRACK RAIL (crisp rounded gray bar with gap after thumb)
                        if (unplayedStart < totalW - 2) {
                            ctx.strokeStyle = "rgba(255, 255, 255, 0.30)";
                            ctx.lineWidth = 3.2;
                            ctx.beginPath();
                            ctx.moveTo(unplayedStart, baseY);
                            ctx.lineTo(totalW - 2, baseY);
                            ctx.stroke();
                        }

                        // Subtle hover preview along unplayed rail
                        if (seekArea.containsMouse && !playerRoot.isDragging && playerRoot.lengthSec > 0 && seekArea.hoverX > unplayedStart) {
                            ctx.strokeStyle = "rgba(255, 255, 255, 0.22)";
                            ctx.lineWidth = 3.2;
                            ctx.beginPath();
                            ctx.moveTo(unplayedStart, baseY);
                            ctx.lineTo(Math.min(totalW - 2, seekArea.hoverX), baseY);
                            ctx.stroke();
                        }

                        // 2. MULTI-COLOR AURORA SILK RIBBONS (from ongoing thumbnail colors)
                        if (playedEnd > 14 && amp > 0.01) {
                            let step = 2.0;

                            // Helper to draw one smooth Gaussian-enveloped aurora ribbon
                            let drawRibbon = (fillStyle, rimStyle, maxH, span, speed, phaseOff, peakShift, skew) => {
                                let breath = 0.88 + 0.12 * Math.sin(phase * 0.95 + phaseOff);
                                let pts = [];

                                for (let x = 2; x <= playedEnd; x += step) {
                                    let t = x / playedEnd;
                                    // Smooth asymmetric bell + smoothstep taper (no corner kinks near ends)
                                    let shiftedT = Math.pow(t, peakShift);
                                    let s = Math.sin(shiftedT * Math.PI);
                                    let env = s * s * (3.0 - 2.0 * s);

                                    // `+ (phase * speed)` flows smoothly BACKWARDS (right -> left away from thumb)
                                    let theta = (x / span) * (Math.PI * 2.0) + (phase * speed) + phaseOff;
                                    let w1 = 0.5 + 0.5 * Math.sin(theta);
                                    let w2 = 0.5 + 0.5 * Math.sin(theta * 1.65 - 0.85);
                                    let wave = (Math.pow(w1, 1.35) + Math.pow(w2, 1.6) * skew) / (1.0 + skew);

                                    let h = (maxH * breath * (0.22 + 0.78 * wave)) * env * amp;
                                    pts.push([x, baseY - h]);
                                }

                                if (pts.length < 2) return;

                                // Fill with quadratic midpoint smoothing for silky anti-aliased curves
                                ctx.fillStyle = fillStyle;
                                ctx.beginPath();
                                ctx.moveTo(2, baseY);
                                ctx.lineTo(pts[0][0], pts[0][1]);

                                for (let i = 1; i < pts.length - 1; i++) {
                                    let mx = (pts[i][0] + pts[i + 1][0]) * 0.5;
                                    let my = (pts[i][1] + pts[i + 1][1]) * 0.5;
                                    ctx.quadraticCurveTo(pts[i][0], pts[i][1], mx, my);
                                }
                                let last = pts[pts.length - 1];
                                ctx.lineTo(last[0], last[1]);
                                ctx.lineTo(playedEnd, baseY);
                                ctx.closePath();
                                ctx.fill();

                                // Subtle luminous crest rim along the top curve
                                if (rimStyle) {
                                    ctx.strokeStyle = rimStyle;
                                    ctx.lineWidth = 0.9;
                                    ctx.beginPath();
                                    ctx.moveTo(pts[0][0], pts[0][1]);
                                    for (let i = 1; i < pts.length - 1; i++) {
                                        let mx = (pts[i][0] + pts[i + 1][0]) * 0.5;
                                        let my = (pts[i][1] + pts[i + 1][1]) * 0.5;
                                        ctx.quadraticCurveTo(pts[i][0], pts[i][1], mx, my);
                                    }
                                    ctx.lineTo(last[0], last[1]);
                                    ctx.stroke();
                                }
                            };

                            // Layer A (Back tall ribbon): slow deep parallax backwards (c2 -> c1 -> c0)
                            let gBack = ctx.createLinearGradient(0, 0, playedEnd, 0);
                            gBack.addColorStop(0.0, seekTrack.rgbaStr(c2, 0.84));
                            gBack.addColorStop(0.45, seekTrack.rgbaStr(c1, 0.92));
                            gBack.addColorStop(1.0, seekTrack.rgbaStr(c0, 0.96));
                            drawRibbon(gBack, "rgba(255, 255, 255, 0.14)", 16.8, 122.0, 0.70, 0.4, 0.92, 0.24);

                            // Layer B (Mid vibrant ribbon): medium backwards drift (c1 -> c0 -> c2)
                            let gMid = ctx.createLinearGradient(0, 0, playedEnd, 0);
                            gMid.addColorStop(0.0, seekTrack.rgbaStr(c1, 0.80));
                            gMid.addColorStop(0.50, seekTrack.rgbaStr(c0, 0.95));
                            gMid.addColorStop(1.0, seekTrack.rgbaStr(c1, 0.88));
                            drawRibbon(gMid, "rgba(255, 255, 255, 0.22)", 13.6, 90.0, 1.05, 2.2, 1.08, 0.30);

                            // Layer C (Front luminous white silk core): fastest foreground parallax backwards
                            let gWhite = ctx.createLinearGradient(0, baseY - 10, 0, baseY);
                            gWhite.addColorStop(0.0, "rgba(255, 255, 255, 0.97)");
                            gWhite.addColorStop(0.72, "rgba(255, 255, 255, 0.88)");
                            gWhite.addColorStop(1.0, seekTrack.rgbaStr(c0, 0.62));
                            drawRibbon(gWhite, "rgba(255, 255, 255, 0.45)", 9.4, 74.0, 1.45, 4.1, 0.96, 0.18);
                        }

                        // 3. PLAYED BASELINE BAR (subtle white-to-accent gradient anchoring the wave)
                        if (playedEnd > 2) {
                            let gLine = ctx.createLinearGradient(0, 0, playedEnd, 0);
                            gLine.addColorStop(0.0, "rgba(255, 255, 255, 0.88)");
                            gLine.addColorStop(0.7, "rgba(255, 255, 255, 0.95)");
                            gLine.addColorStop(1.0, seekTrack.rgbaStr(c0, 1.0));
                            ctx.strokeStyle = gLine;
                            ctx.lineWidth = 3.2;
                            ctx.beginPath();
                            ctx.moveTo(2, baseY);
                            ctx.lineTo(playedEnd, baseY);
                            ctx.stroke();
                        }

                        // 4. SOFT NEON RADIAL GLOW BEHIND THE THUMB (zero extra FBO/DropShadow cost)
                        let glowR = (playerRoot.isDragging ? 20 : 16) * (0.7 + 0.3 * amp);
                        let glow = ctx.createRadialGradient(thumbX, baseY, thumbR * 0.5, thumbX, baseY, glowR);
                        glow.addColorStop(0.0, seekTrack.rgbaStr(c0, 0.68));
                        glow.addColorStop(0.55, seekTrack.rgbaStr(c0, 0.24));
                        glow.addColorStop(1.0, seekTrack.rgbaStr(c0, 0.0));
                        ctx.fillStyle = glow;
                        ctx.beginPath();
                        ctx.arc(thumbX, baseY, glowR, 0, Math.PI * 2);
                        ctx.fill();
                    }
                }

                // 5. WHITE-RINGED ACCENT THUMB
                Rectangle {
                    id: scrubThumb
                    width: seekTrack.thumbSize
                    height: seekTrack.thumbSize
                    radius: width / 2
                    color: seekTrack.thumbFillColor
                    border.color: "#ffffff"
                    border.width: 2.5
                    antialiasing: true
                    z: 5

                    Behavior on color { ColorAnimation { duration: 350 } }

                    y: seekTrack.baseY - (height / 2)
                    x: {
                        if (seekTrack.width <= 0) return 0;
                        return Math.max(2, Math.min(seekTrack.width - width - 2, (seekTrack.width * seekTrack.effectiveRatio) - (width / 2)));
                    }

                    scale: playerRoot.isDragging ? 1.22 : (seekArea.containsMouse ? 1.12 : 1.0)
                    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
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
                        if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint();
                    }

                    onPositionChanged: (mouse) => {
                        hoverX = mouse.x;
                        if (pressed && playerRoot.isDragging) {
                            playerRoot.dragRatio = ratioFromMouse(mouse.x);
                            playerRoot.positionSec = playerRoot.dragRatio * playerRoot.lengthSec;
                            if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint();
                        } else if (playerRoot.visible && playerRoot.width > 20) {
                            waveCanvas.requestPaint();
                        }
                    }

                    onExited: {
                        if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint();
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
                        if (playerRoot.visible && playerRoot.width > 20) waveCanvas.requestPaint();
                    }

                    
                }
            }

            Text {
                text: playerRoot.lengthSec > 0 ? playerRoot.formatTime(playerRoot.lengthSec) : "--:--"
                color: "#565f89"
                font.pixelSize: 11
                font.family: "JetBrains Mono"
                horizontalAlignment: Text.AlignRight
                Layout.preferredWidth: 36
                Layout.alignment: Qt.AlignBottom
                Layout.bottomMargin: 4
            }
        }

        Item { Layout.fillHeight: true; Layout.minimumHeight: 4 }

        // ---------------------------------------------------------
        // TRANSPORT CONTROLS
        // ---------------------------------------------------------
        RowLayout {
            id: controlsRow
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredHeight: 30
            spacing: 38

            readonly property bool hasActiveMedia: playerRoot.activePlayerName !== ""

            // Prev Button
            Item {
                id: prevBtn
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                Layout.alignment: Qt.AlignVCenter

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
                        layer.enabled: playerRoot.visible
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
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                Layout.alignment: Qt.AlignVCenter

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
                            layer.enabled: playerRoot.visible; layer.samples: 4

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
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                Layout.alignment: Qt.AlignVCenter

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
                        layer.enabled: playerRoot.visible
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