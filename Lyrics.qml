import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

Item {
    id: lyricsRoot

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

    function cleanQuery(str) {
        if (!str) return "";
        return str
            .replace(/\s*[\(\[](feat\.|ft\.|official|video|audio|remastered|lyrics|remix|version).*?[\)\]]/gi, "")
            .replace(/ - .*$/, "")
            .trim();
    }

    function fetchLyrics() {
        lyricsList = [];
        activeIndex = -1;
        lyricsModel.clear();

        let cleanTitle = cleanQuery(trackTitle);
        let cleanArtist = (trackArtist === "Unknown Artist" || !trackArtist) ? "" : cleanQuery(trackArtist);

        if (!cleanTitle || cleanTitle === "No Media Playing") {
            statusMessage = "No media playing";
            return;
        }

        isLoading = true;
        statusMessage = "Searching lyrics...";

        // Step 1: First check if the player happens to supply embedded lyrics (local files/custom players)
        localCheckProc.command = [
            "playerctl", "metadata", "--format", "{{xesam:comment}}\n{{mpris:lyrics}}"
        ];
        localCheckProc.running = true;
    }

    onTrackTitleChanged: fetchLyrics()
    onTrackArtistChanged: fetchLyrics()
    Component.onCompleted: fetchLyrics()

    // 1. Check local player metadata first
    Process {
        id: localCheckProc

        stdout: StdioCollector {
            onStreamFinished: {
                let out = this.text ? this.text.trim() : "";
                if (/\[\d{2}:\d{2}\.\d{2,3}\]/.test(out)) {
                    lyricsRoot.isLoading = false;
                    lyricsRoot.parseLrc(out);
                } else {
                    // Fallback to web search if player doesn't broadcast lyrics
                    lyricsRoot.fetchFromWeb();
                }
            }
        }
    }

    // 2. Fetch from LRCLIB using cleaned title & artist
    function fetchFromWeb() {
        let cleanTitle = cleanQuery(trackTitle);
        let cleanArtist = (trackArtist === "Unknown Artist" || !trackArtist) ? "" : cleanQuery(trackArtist);
        let query = cleanTitle + (cleanArtist !== "" ? (" " + cleanArtist) : "");
        let url = "https://lrclib.net/api/search?q=" + encodeURIComponent(query);

        webProc.command = ["curl", "-s", "-A", "Mozilla/5.0", url];
        webProc.running = true;
    }

    Process {
        id: webProc

        stdout: StdioCollector {
            onStreamFinished: {
                lyricsRoot.isLoading = false;
                let payload = this.text ? this.text.trim() : "";

                if (payload === "") {
                    lyricsRoot.statusMessage = "No lyrics found";
                    return;
                }

                try {
                    let results = JSON.parse(payload);
                    if (!Array.isArray(results) || results.length === 0) {
                        lyricsRoot.statusMessage = "No lyrics found";
                        return;
                    }

                    // Look for synced lyrics first
                    let bestTrack = results.find(item => item.syncedLyrics && item.syncedLyrics.length > 0);

                    if (bestTrack && bestTrack.syncedLyrics) {
                        lyricsRoot.parseLrc(bestTrack.syncedLyrics);
                    } else if (results[0].plainLyrics) {
                        lyricsRoot.parsePlain(results[0].plainLyrics);
                    } else {
                        lyricsRoot.statusMessage = "No lyrics found";
                    }
                } catch (e) {
                    lyricsRoot.statusMessage = "Failed to parse lyrics";
                }
            }
        }
    }

    function parseLrc(lrcText) {
        let lines = lrcText.split("\n");
        let parsed = [];
        let reg = /\[(\d{2}):(\d{2})\.(\d{2,3})\](.*)/;

        for (let i = 0; i < lines.length; i++) {
            let match = lines[i].match(reg);
            if (match) {
                let mins = parseInt(match[1], 10);
                let secs = parseInt(match[2], 10);
                let fraction = parseFloat("0." + match[3]);
                let total = (mins * 60) + secs + fraction;
                let text = match[4].trim();

                if (text.length > 0 && !/^(\*|\~|\♫|\♪|\-)+$/.test(text)) {
                    parsed.push({ time: total, lyric: text });
                }
            }
        }

        parsed.sort((a, b) => a.time - b.time);

        let deduped = [];
        for (let i = 0; i < parsed.length; i++) {
            if (deduped.length === 0 || Math.abs(deduped[deduped.length - 1].time - parsed[i].time) > 0.05) {
                deduped.push(parsed[i]);
            }
        }

        lyricsList = deduped;
        lyricsModel.clear();
        for (let j = 0; j < deduped.length; j++) {
            lyricsModel.append({ "time": deduped[j].time, "lyric": deduped[j].lyric });
        }

        if (deduped.length === 0) {
            statusMessage = "No synced lines found";
        }
    }

    function parsePlain(plainText) {
        lyricsModel.clear();
        lyricsList = [];
        let lines = plainText.split("\n");
        for (let i = 0; i < lines.length; i++) {
            let trimmed = lines[i].trim();
            if (trimmed !== "") {
                lyricsModel.append({ "time": -1, "lyric": trimmed });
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
        if (lyricsList.length === 0) return;

        let foundIdx = getActiveLineIndex(currentPositionSec);
        if (foundIdx !== -1 && foundIdx !== activeIndex) {
            activeIndex = foundIdx;
            listView.positionViewAtIndex(activeIndex, ListView.Center);
        }
    }

    ListModel {
        id: lyricsModel
    }

    // Status label when empty or loading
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
                        running: delegateRoot.isCurrentLine && delegateRoot.overflows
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