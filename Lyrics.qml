import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects

Item {
    id: lyricsRoot

    property var backend: (typeof statusManager !== "undefined") ? statusManager : null
    property string trackTitle: ""
    property string trackArtist: ""
    property real currentPositionSec: 0
    property real trackDurationSec: 0
    property bool isPlaying: false
    property real anchorPos: 0
    property double anchorTime: 0

    signal seekRequested(real positionSec)

    // Lead offset in milliseconds for vocal transient sync (fine-tunable on hover)
    property int syncOffsetMs: 140

    readonly property bool hasLyrics: lyricsList.length > 0
    property bool isLoading: false
    property bool isSynced: false
    property bool isWordSynced: false
    property string statusMessage: "No lyrics available"

    property var lyricsList: []
    property int activeIndex: -1
    property real livePositionSec: 0
    property string lastRequestedKey: ""
    property bool userScrolling: false

    function computeLivePos() {
        let raw = currentPositionSec;
        if (isPlaying && anchorTime > 0) {
            let elapsed = Math.max(0.0, (Date.now() - anchorTime) / 1000.0);
            raw = anchorPos + elapsed;
            if (trackDurationSec > 0) {
                raw = Math.min(trackDurationSec, raw);
            }
        }
        return Math.max(0.0, raw);
    }

    function buildTimedWords(lineText, lineStart, lineEnd, rawWords) {
        if (rawWords && rawWords.length > 0) {
            let out = [];
            for (let i = 0; i < rawWords.length; i++) {
                let w = rawWords[i];
                let txt = (w.text || "").trim();
                if (!txt) continue;
                let s = Number(w.time);
                let e = Number(w.end);
                if (isNaN(s)) s = lineStart;
                if (isNaN(e) || e <= s) {
                    e = (i + 1 < rawWords.length && !isNaN(Number(rawWords[i + 1].time)))
                        ? Number(rawWords[i + 1].time)
                        : Math.max(s + 0.18, lineEnd);
                }
                let dur = Math.max(0.06, e - s);
                out.push({
                    text: txt,
                    start: s,
                    end: s + dur,
                    sweepEnd: s + dur
                });
            }
            if (out.length > 0) return out;
        }

        let trimmed = (lineText || "").trim();
        if (!trimmed) return [];
        let tokens = trimmed.split(/\s+/);
        if (tokens.length === 0) return [];

        let rawGap = (lineEnd > lineStart) ? (lineEnd - lineStart) : 0;
        let maxNaturalDur = Math.max(2.4, trimmed.length * 0.145 + tokens.length * 0.20);
        let activeDur;
        if (rawGap > 0) {
            let leadOut = Math.min(0.20, rawGap * 0.08);
            activeDur = Math.max(0.45, Math.min(rawGap - leadOut, maxNaturalDur));
        } else {
            activeDur = Math.max(2.0, Math.min(5.5, trimmed.length * 0.085));
        }

        let wordWeights = [];
        let pauseWeights = [];
        let totalWeight = 0;

        for (let i = 0; i < tokens.length; i++) {
            let tok = tokens[i];
            let cleanLen = tok.replace(/[^A-Za-z0-9\u00C0-\u024F\u0900-\u097F]/g, "").length;
            let wWeight = Math.max(1.25, cleanLen * 0.92 + 0.65);

            let lastChar = tok.charAt(tok.length - 1);
            let pWeight = 0.0;
            if (i < tokens.length - 1) {
                if (lastChar === "," || lastChar === ";" || lastChar === ":") {
                    pWeight = 1.35;
                } else if (lastChar === "." || lastChar === "!" || lastChar === "?" || lastChar === "—" || lastChar === "-") {
                    pWeight = 1.85;
                }
            }

            wordWeights.push(wWeight);
            pauseWeights.push(pWeight);
            totalWeight += wWeight + pWeight;
        }

        if (totalWeight <= 0) totalWeight = 1;

        let result = [];
        let cursor = lineStart;
        for (let i = 0; i < tokens.length; i++) {
            let sweepDur = Math.max(0.06, activeDur * (wordWeights[i] / totalWeight));
            let pauseDur = activeDur * (pauseWeights[i] / totalWeight);
            result.push({
                text: tokens[i],
                start: cursor,
                sweepEnd: cursor + sweepDur,
                end: cursor + sweepDur + pauseDur
            });
            cursor += sweepDur + pauseDur;
        }
        return result;
    }

    function prepareLyrics(incoming, synced) {
        let prepared = [];
        let hasNativeWords = false;

        for (let i = 0; i < incoming.length; i++) {
            let item = incoming[i];
            let start = Number(item.time);
            let nextStart = (i + 1 < incoming.length) ? Number(incoming[i + 1].time) : -1;

            let endTime = -1;
            if (item.end_time !== undefined && item.end_time !== null && Number(item.end_time) > start) {
                endTime = Number(item.end_time);
            } else if (nextStart > start) {
                endTime = nextStart;
            } else if (trackDurationSec > start) {
                endTime = trackDurationSec;
            } else {
                endTime = start + 4.2;
            }

            let rawWords = (item.words && item.words.length > 0) ? item.words : null;
            if (rawWords) hasNativeWords = true;

            let words = synced ? buildTimedWords(item.lyric, start, endTime, rawWords) : [];
            prepared.push({
                time: start,
                endTime: endTime,
                lyric: item.lyric || "",
                words: words
            });
        }

        isWordSynced = hasNativeWords;
        return prepared;
    }

    function requestLyricsIfVisible() {
        if (!visible) return;
        let key = (trackTitle || "") + "::" + (trackArtist || "");
        if (key === lastRequestedKey && (lyricsList.length > 0 || isLoading)) return;
        lastRequestedKey = key;

        lyricsList = [];
        activeIndex = -1;
        isSynced = false;
        isWordSynced = false;
        userScrolling = false;

        if (!trackTitle || trackTitle === "No Media Playing") {
            isLoading = false;
            statusMessage = "No media playing";
            return;
        }

        isLoading = true;
        statusMessage = "Searching lyrics...";
        if (backend && backend.fetchLyrics) {
            backend.fetchLyrics(trackTitle, trackArtist, trackDurationSec);
        }
    }

    function getActiveLineIndex(timeSec) {
        let n = lyricsList.length;
        if (n === 0 || !isSynced) return -1;

        let target = timeSec + (syncOffsetMs / 1000.0);
        if (target < lyricsList[0].time - 0.25) return -1;
        if (target < lyricsList[0].time) return 0;

        let low = 0;
        let high = n - 1;
        let best = 0;

        while (low <= high) {
            let mid = (low + high) >> 1;
            if (lyricsList[mid].time <= target) {
                best = mid;
                low = mid + 1;
            } else {
                high = mid - 1;
            }
        }
        return best;
    }

    function syncActiveLine(timeSec) {
        if (!visible || !isSynced || lyricsList.length === 0) return;
        let foundIdx = getActiveLineIndex(timeSec);
        if (foundIdx !== activeIndex) {
            activeIndex = foundIdx;
        }
    }

    function updateLivePosition() {
        let pos = computeLivePos();
        livePositionSec = pos;
        syncActiveLine(pos);
    }

    onVisibleChanged: {
        if (visible) {
            userScrolling = false;
            updateLivePosition();
            requestLyricsIfVisible();
        }
    }
    onTrackTitleChanged: {
        lastRequestedKey = "";
        if (visible) requestLyricsIfVisible();
    }
    onTrackArtistChanged: {
        lastRequestedKey = "";
        if (visible) requestLyricsIfVisible();
    }
    onCurrentPositionSecChanged: {
        if (visible) updateLivePosition();
    }
    onAnchorPosChanged: {
        if (visible) updateLivePosition();
    }
    onAnchorTimeChanged: {
        if (visible) updateLivePosition();
    }
    onIsPlayingChanged: {
        if (visible) updateLivePosition();
    }
    onSyncOffsetMsChanged: {
        if (visible) syncActiveLine(livePositionSec);
    }

    Component.onCompleted: {
        if (visible) {
            updateLivePosition();
            requestLyricsIfVisible();
        }
    }

    // VSync-locked 60/120fps ticker for smooth character-level word tracing while Lyrics is visible
    FrameAnimation {
        id: lyricsClockTicker
        running: lyricsRoot.visible && lyricsRoot.isPlaying && lyricsRoot.isSynced && lyricsRoot.hasLyrics
        onTriggered: {
            lyricsRoot.updateLivePosition();
        }
    }

    Timer {
        id: resumeAutoScrollTimer
        interval: 3200
        repeat: false
        onTriggered: {
            lyricsRoot.userScrolling = false;
            if (lyricsRoot.activeIndex >= 0 && lyricsRoot.activeIndex < listView.count) {
                listView.currentIndex = lyricsRoot.activeIndex;
            }
        }
    }

    Connections {
        target: lyricsRoot.backend
        function onLyricsReceived(payload) {
            if (!payload) return;
            if (payload.title !== lyricsRoot.trackTitle) return;

            lyricsRoot.isLoading = !!payload.loading;
            if (payload.status) lyricsRoot.statusMessage = payload.status;
            if (payload.loading) return;

            let incoming = payload.lines || [];
            lyricsRoot.isSynced = !!payload.synced && incoming.length > 0;
            lyricsRoot.lyricsList = lyricsRoot.prepareLyrics(incoming, lyricsRoot.isSynced);

            if (incoming.length === 0 && !payload.status) {
                lyricsRoot.statusMessage = "No lyrics found";
            } else if (lyricsRoot.isSynced) {
                lyricsRoot.updateLivePosition();
                let targetIdx = lyricsRoot.activeIndex >= 0 ? lyricsRoot.activeIndex : 0;
                listView.positionViewAtIndex(targetIdx, ListView.Beginning);
            }
        }
    }

    // Empty / Loading State
    Column {
        anchors.centerIn: parent
        spacing: 8
        visible: !lyricsRoot.hasLyrics

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: lyricsRoot.isLoading ? "Searching synced lyrics..." : lyricsRoot.statusMessage
            font.pixelSize: 14
            font.weight: Font.DemiBold
            color: "#7f849c"
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: lyricsRoot.trackTitle !== "" && lyricsRoot.trackTitle !== "No Media Playing"
            text: lyricsRoot.trackTitle + (lyricsRoot.trackArtist ? "  •  " + lyricsRoot.trackArtist : "")
            font.pixelSize: 11
            font.family: "JetBrains Mono"
            color: "#45475a"
            elide: Text.ElideRight
            width: Math.min(implicitWidth, lyricsRoot.width - 64)
        }
    }

    // ---------------------------------------------------------
    // APPLE MUSIC-STYLE DEPTH-BLUR & WORD-TRACING VIEWPORT
    // ---------------------------------------------------------
    ListView {
        id: listView
        anchors.fill: parent
        clip: true
        model: lyricsRoot.lyricsList
        spacing: 14
        topMargin: 28
        bottomMargin: Math.max(88, height * 0.45)
        visible: lyricsRoot.hasLyrics
        interactive: true
        boundsBehavior: Flickable.StopAtBounds

        preferredHighlightBegin: 34
        preferredHighlightEnd: Math.max(78, height * 0.48)
        highlightRangeMode: (lyricsRoot.isSynced && !lyricsRoot.userScrolling)
            ? ListView.StrictlyEnforceRange
            : ListView.NoHighlightRange
        highlightMoveDuration: 340
        highlightMoveVelocity: -1

        currentIndex: lyricsRoot.isSynced
            ? (lyricsRoot.activeIndex >= 0 ? lyricsRoot.activeIndex : 0)
            : -1

        onMovementStarted: {
            if (lyricsRoot.isSynced) {
                lyricsRoot.userScrolling = true;
                resumeAutoScrollTimer.restart();
            }
        }

        delegate: Item {
            id: delegateRoot
            width: listView.width

            readonly property var lineData: modelData
            readonly property bool isCurrentLine: lyricsRoot.isSynced && (index === lyricsRoot.activeIndex)
            readonly property int lineDist: lyricsRoot.isSynced
                ? (lyricsRoot.activeIndex < 0 ? index + 1 : Math.abs(index - lyricsRoot.activeIndex))
                : 0
            readonly property bool isPastLine: lyricsRoot.isSynced && lyricsRoot.activeIndex >= 0 && index < lyricsRoot.activeIndex
            readonly property bool isHovered: lineMouse.containsMouse

            readonly property real targetBlur: (!lyricsRoot.isSynced || isCurrentLine || isHovered)
                ? 0.0
                : (lineDist === 1 ? 7.5 : 13.5)
            property real blurVal: targetBlur

            readonly property real targetOpacity: !lyricsRoot.isSynced
                ? 0.85
                : (isCurrentLine
                    ? 1.0
                    : (isHovered ? 0.88 : (lineDist === 1 ? (isPastLine ? 0.34 : 0.46) : 0.22)))

            Behavior on blurVal {
                NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
            }

            readonly property real horizontalPad: 28
            readonly property real textMaxWidth: Math.max(120, width - horizontalPad * 2)

            height: Math.max(
                36,
                (isCurrentLine ? activeWordFlow.implicitHeight : inactiveText.implicitHeight) + 6
            )

            // -------------------------------------------------
            // 1. ACTIVE LINE: PROGRESSIVE WORD & CHARACTER TRACE + GLOW
            // -------------------------------------------------
            Flow {
                id: activeWordFlow
                visible: delegateRoot.isCurrentLine
                anchors.left: parent.left
                anchors.leftMargin: delegateRoot.horizontalPad
                anchors.verticalCenter: parent.verticalCenter
                width: delegateRoot.textMaxWidth
                spacing: 7

                Repeater {
                    model: delegateRoot.isCurrentLine ? delegateRoot.lineData.words : []

                    Item {
                        id: wordDelegate
                        readonly property string wordText: modelData.text
                        readonly property real wordStart: modelData.start
                        readonly property real wordSweepEnd: modelData.sweepEnd
                        readonly property real syncedNow: lyricsRoot.livePositionSec + (lyricsRoot.syncOffsetMs / 1000.0)

                        readonly property real wordProgress: {
                            if (syncedNow <= wordStart) return 0.0;
                            if (syncedNow >= wordSweepEnd) return 1.0;
                            let span = Math.max(0.05, wordSweepEnd - wordStart);
                            return Math.max(0.0, Math.min(1.0, (syncedNow - wordStart) / span));
                        }

                        readonly property bool isSingingWord: wordProgress > 0.005 && wordProgress < 0.995

                        width: baseWordText.implicitWidth
                        height: baseWordText.implicitHeight

                        // Subtle Apple Music-style upward float on the actively traced word
                        y: isSingingWord ? -1.2 : 0.0
                        Behavior on y {
                            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                        }

                        // Layer 1: Dimmed unsung word base
                        Text {
                            id: baseWordText
                            text: wordDelegate.wordText
                            font.pixelSize: 22
                            font.weight: Font.Bold
                            color: Qt.rgba(1.0, 1.0, 1.0, 0.34)
                            topPadding: 4
                            bottomPadding: 4
                            leftPadding: 1
                            rightPadding: 1
                            renderType: Text.NativeRendering
                        }

                        // Layer 2: Soft luminous glow blooming around the actively traced portion
                        Glow {
                            anchors.fill: glowSource
                            source: glowSource
                            visible: wordDelegate.isSingingWord
                            radius: 10
                            samples: 21
                            spread: 0.14
                            color: Qt.rgba(1.0, 1.0, 1.0, 0.58)
                            transparentBorder: true
                            z: 1
                        }

                        // Layer 3: Progressive pixel-level white wipe across the word
                        Item {
                            id: glowSource
                            anchors.fill: baseWordText
                            z: 2

                            Item {
                                id: litClip
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: Math.ceil(baseWordText.implicitWidth * wordDelegate.wordProgress)
                                clip: true
                                visible: wordDelegate.wordProgress > 0.001

                                Text {
                                    id: litWordText
                                    text: wordDelegate.wordText
                                    font: baseWordText.font
                                    color: "#ffffff"
                                    topPadding: baseWordText.topPadding
                                    bottomPadding: baseWordText.bottomPadding
                                    leftPadding: baseWordText.leftPadding
                                    rightPadding: baseWordText.rightPadding
                                    renderType: Text.NativeRendering
                                }
                            }
                        }
                    }
                }
            }

            // -------------------------------------------------
            // 2. INACTIVE / UPCOMING LINES: DEPTH-OF-FIELD BLUR
            // -------------------------------------------------
            Item {
                id: inactiveContainer
                visible: !delegateRoot.isCurrentLine
                anchors.left: parent.left
                anchors.leftMargin: delegateRoot.horizontalPad
                anchors.verticalCenter: parent.verticalCenter
                width: delegateRoot.textMaxWidth
                height: inactiveText.implicitHeight
                opacity: delegateRoot.targetOpacity

                Behavior on opacity {
                    NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
                }

                Text {
                    id: inactiveText
                    width: parent.width
                    text: delegateRoot.lineData.lyric
                    wrapMode: Text.WordWrap
                    font.pixelSize: lyricsRoot.isSynced ? 19 : 16
                    font.weight: Font.Bold
                    color: "#ffffff"
                    topPadding: 3
                    bottomPadding: 3
                    visible: delegateRoot.blurVal < 0.4
                    renderType: Text.NativeRendering
                }

                FastBlur {
                    anchors.fill: inactiveText
                    source: inactiveText
                    radius: delegateRoot.blurVal
                    transparentBorder: true
                    visible: delegateRoot.blurVal >= 0.4
                }
            }

            // Click any synced line to seek media directly to that lyric
            MouseArea {
                id: lineMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: lyricsRoot.isSynced ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                    if (lyricsRoot.isSynced && delegateRoot.lineData.time >= 0) {
                        lyricsRoot.userScrolling = false;
                        resumeAutoScrollTimer.stop();
                        lyricsRoot.activeIndex = index;
                        lyricsRoot.seekRequested(delegateRoot.lineData.time);
                    }
                }
            }
        }
    }

    // Subtle AMOLED pitch-black top/bottom edge fades
    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 24
        z: 10
        visible: lyricsRoot.hasLyrics
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#000000" }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    Rectangle {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: 30
        z: 10
        visible: lyricsRoot.hasLyrics
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: "#000000" }
        }
    }

    // Unobtrusive hover-only sync offset fine-tuner (top-right)
    MouseArea {
        id: offsetHoverZone
        anchors.top: parent.top
        anchors.right: parent.right
        width: 148
        height: 36
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        z: 25
        visible: lyricsRoot.isSynced && lyricsRoot.hasLyrics

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.top: parent.top
            anchors.topMargin: 6
            spacing: 4
            opacity: offsetHoverZone.containsMouse ? 0.92 : 0.0
            visible: opacity > 0.01

            Behavior on opacity {
                NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
            }

            Rectangle {
                width: 22
                height: 20
                radius: 6
                color: minusMouse.containsMouse ? "#24283b" : "#14151e"
                Text {
                    anchors.centerIn: parent
                    text: "−"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: "#c0caf5"
                }
                MouseArea {
                    id: minusMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: lyricsRoot.syncOffsetMs = Math.max(-2000, lyricsRoot.syncOffsetMs - 100)
                }
            }

            Rectangle {
                width: offsetLabel.implicitWidth + 12
                height: 20
                radius: 6
                color: "#14151e"
                Text {
                    id: offsetLabel
                    anchors.centerIn: parent
                    text: (lyricsRoot.syncOffsetMs >= 0 ? "+" : "") + (lyricsRoot.syncOffsetMs / 1000.0).toFixed(1) + "s"
                    font.pixelSize: 10
                    font.family: "JetBrains Mono"
                    color: "#a9b1d6"
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: lyricsRoot.syncOffsetMs = 140
                }
            }

            Rectangle {
                width: 22
                height: 20
                radius: 6
                color: plusMouse.containsMouse ? "#24283b" : "#14151e"
                Text {
                    anchors.centerIn: parent
                    text: "+"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: "#c0caf5"
                }
                MouseArea {
                    id: plusMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: lyricsRoot.syncOffsetMs = Math.min(2000, lyricsRoot.syncOffsetMs + 100)
                }
            }
        }
    }
}