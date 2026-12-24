import QtQuick
import QtQuick.Layouts

Item {
    id: lyricsRoot

    property var backend: (typeof statusManager !== "undefined") ? statusManager : null
    property string trackTitle: ""
    property string trackArtist: ""
    property real currentPositionSec: 0
    property real trackDurationSec: 0

    // Lead offset in milliseconds for vocal transient sync
    property int syncOffsetMs: 180

    readonly property bool hasLyrics: lyricsModel.count > 0
    property bool isLoading: false
    property string statusMessage: "No lyrics available"

    property var lyricsList: []
    property int activeIndex: -1
    property string lastRequestedKey: ""

    function requestLyricsIfVisible() {
        if (!visible) return;
        let key = (trackTitle || "") + "::" + (trackArtist || "");
        if (key === lastRequestedKey && (lyricsModel.count > 0 || isLoading)) return;
        lastRequestedKey = key;

        lyricsList = [];
        activeIndex = -1;
        lyricsModel.clear();

        if (!trackTitle || trackTitle === "No Media Playing") {
            isLoading = false;
            statusMessage = "No media playing";
            return;
        }

        isLoading = true;
        statusMessage = "Searching lyrics...";
        if (backend && backend.fetchLyrics) {
            backend.fetchLyrics(trackTitle, trackArtist);
        }
    }

    onVisibleChanged: {
        if (visible) requestLyricsIfVisible();
    }
    onTrackTitleChanged: {
        lastRequestedKey = "";
        if (visible) requestLyricsIfVisible();
    }
    onTrackArtistChanged: {
        lastRequestedKey = "";
        if (visible) requestLyricsIfVisible();
    }
    Component.onCompleted: {
        if (visible) requestLyricsIfVisible();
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
            lyricsModel.clear();
            if (payload.synced) {
                lyricsRoot.lyricsList = incoming;
            } else {
                lyricsRoot.lyricsList = [];
            }
            for (let i = 0; i < incoming.length; i++) {
                lyricsModel.append({ "time": incoming[i].time, "lyric": incoming[i].lyric });
            }
            if (incoming.length === 0 && !payload.status) {
                lyricsRoot.statusMessage = "No lyrics found";
            } else if (payload.synced && incoming.length > 0) {
                let idx = lyricsRoot.getActiveLineIndex(lyricsRoot.currentPositionSec);
                if (idx >= 0) {
                    lyricsRoot.activeIndex = idx;
                    listView.positionViewAtIndex(idx, ListView.Center);
                }
            }
        }
    }

    function getActiveLineIndex(timeSec) {
        let n = lyricsList.length;
        if (n === 0) return -1;

        let target = timeSec + (lyricsRoot.syncOffsetMs / 1000.0);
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

    onCurrentPositionSecChanged: {
        if (!visible || lyricsList.length === 0) return;

        let foundIdx = getActiveLineIndex(currentPositionSec);
        if (foundIdx !== -1 && foundIdx !== activeIndex) {
            activeIndex = foundIdx;
            listView.positionViewAtIndex(activeIndex, ListView.Center);
        }
    }

    ListModel {
        id: lyricsModel
    }

    Text {
        anchors.centerIn: parent
        visible: lyricsModel.count === 0
        text: lyricsRoot.isLoading ? "Loading lyrics..." : lyricsRoot.statusMessage
        font.pixelSize: 13
        font.family: "JetBrains Mono"
        color: "#6c7086"
    }

    // ---------------------------------------------------------
    // 3-LINE VIEWPORT
    // ---------------------------------------------------------
    ListView {
        id: listView
        anchors.centerIn: parent
        width: parent.width
        height: 120
        clip: true
        model: lyricsModel
        spacing: 0
        interactive: false
        visible: lyricsModel.count > 0

        preferredHighlightBegin: 40
        preferredHighlightEnd: 80
        highlightRangeMode: ListView.StrictlyEnforceRange
        highlightMoveDuration: 180

        delegate: Item {
            id: delegateRoot
            width: listView.width
            height: 40

            readonly property bool isCurrentLine: index === lyricsRoot.activeIndex
            readonly property bool overflows: lyricText.implicitWidth > textViewport.width

            Item {
                id: textViewport
                anchors.centerIn: parent
                width: parent.width - 32
                height: parent.height
                clip: true

                Text {
                    id: lyricText
                    y: (parent.height - implicitHeight) / 2
                    text: model.lyric
                    verticalAlignment: Text.AlignVCenter

                    font.pixelSize: delegateRoot.isCurrentLine ? 17 : 13
                    font.weight: delegateRoot.isCurrentLine ? Font.Bold : Font.DemiBold
                    font.family: "JetBrains Mono"
                    font.letterSpacing: delegateRoot.isCurrentLine ? 0.6 : 0.3

                    color: delegateRoot.isCurrentLine ? "#ffffff" : "#a6adc8"
                    opacity: delegateRoot.isCurrentLine ? 1.0 : 0.35
                    scale: delegateRoot.isCurrentLine ? 1.04 : 0.94

                    x: delegateRoot.overflows ? 0 : ((textViewport.width - implicitWidth) / 2)

                    SequentialAnimation on x {
                        running: lyricsRoot.visible && delegateRoot.isCurrentLine && delegateRoot.overflows
                        loops: Animation.Infinite

                        PauseAnimation { duration: 900 }
                        NumberAnimation {
                            to: -(lyricText.implicitWidth - textViewport.width + 8)
                            duration: Math.max(1600, (lyricText.implicitWidth - textViewport.width) * 22)
                            easing.type: Easing.InOutSine
                        }
                        PauseAnimation { duration: 1200 }
                        NumberAnimation {
                            to: 0
                            duration: Math.max(1600, (lyricText.implicitWidth - textViewport.width) * 22)
                            easing.type: Easing.InOutSine
                        }
                    }

                    Behavior on font.pixelSize { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.InOutSine } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 140 } }
                }
            }
        }
    }
}
