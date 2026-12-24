import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

Item {
    id: clockRoot

    // ---------------------------------------------------------
    // SIGNALS FOR VERTICAL SCROLL ADJUSTMENT
    // ---------------------------------------------------------
    signal volumeAdjustRequested(int step)
    signal brightnessAdjustRequested(int step)

    // ---------------------------------------------------------
    // POPUP OVERLAY STATE
    // ---------------------------------------------------------
    property string popupMode: "none"
    readonly property bool isShowingPopup: popupMode !== "none"
    readonly property bool isHourlyExpanded: popupMode === "hourly"
    readonly property bool isVolumeExpanded: popupMode === "volume"
    readonly property bool isBrightnessExpanded: popupMode === "brightness"
    readonly property bool isLockExpanded: popupMode === "lock"
    readonly property bool isVerticallyExpanded: isHourlyExpanded || isVolumeExpanded || isBrightnessExpanded || isLockExpanded

    // Volume State (Extended to 150%)
    property real currentVolume: 100
    property bool isMuted: false

    // Brightness State
    property real currentBrightness: 100

    // Lock State
    property string activeLockKey: ""
    property bool isLockActive: false

    // Music State
    property string currentTrackTitle: ""
    property string currentTrackArtist: ""

    // Hourly State Guard
    property int lastTriggeredHour: -1

    // Clock wing measurements
    readonly property real leftWingContentWidth: dayText.implicitWidth + 8
    readonly property real rightWingContentWidth: dateText.implicitWidth + 8
    readonly property real maxWingWidth: Math.max(leftWingContentWidth, rightWingContentWidth)

    // Baseline clock width
    readonly property real defaultClockWidth: clockText.implicitWidth + (clockRoot.isExpanded ? ((maxWingWidth + 6) * 2 + 18) : 22)

    
    // Dynamic width calculation
    readonly property real popupWidth: {
        if (popupMode === "volume") return 260;
        if (popupMode === "brightness") return 260;
        if (popupMode === "lock") return 230;
        if (popupMode === "hourly") return 280;
        if (popupMode === "track") {
            let titleW = tickerTitleText.implicitWidth;
            let artistW = currentTrackArtist !== "" ? (tickerArtistText.implicitWidth + 14) : 0;
            let totalW = titleW + artistW + 56;
            return Math.min(460, Math.max(200, totalW));
        }
        return defaultClockWidth;
    }

    readonly property real contentWidth: isShowingPopup ? popupWidth : defaultClockWidth

    anchors.fill: parent

    property bool isExpanded: false
    property string timeStr: Qt.formatDateTime(new Date(), "hh:mm")
    property string dayStr: Qt.formatDateTime(new Date(), "dddd")
    property string dateStr: Qt.formatDateTime(new Date(), "MMMM dd")

    function syncClock() {
        const now = new Date();
        clockRoot.timeStr = Qt.formatDateTime(now, "hh:mm");
        clockRoot.dayStr = Qt.formatDateTime(now, "dddd");
        clockRoot.dateStr = Qt.formatDateTime(now, "MMMM dd");

        if (now.getMinutes() === 0 && clockRoot.lastTriggeredHour !== now.getHours()) {
            clockRoot.lastTriggeredHour = now.getHours();
            clockRoot.triggerHourly();
        }
        // Align next wakeup precisely to the start of the next minute (60x fewer CPU wakeups!)
        let msUntilNextMin = (60 - now.getSeconds()) * 1000 - now.getMilliseconds() + 60;
        minuteClockTimer.interval = Math.max(500, msUntilNextMin);
        minuteClockTimer.restart();
    }

    Timer {
        id: minuteClockTimer
        interval: 1000
        running: true
        repeat: false
        onTriggered: clockRoot.syncClock()
    }

    Component.onCompleted: syncClock()

    Timer {
        id: popupDismissTimer
        interval: 2200
        repeat: false
        onTriggered: {
            clockRoot.popupMode = "none";
        }
    }

    function triggerHourly() {
        popupMode = "hourly";
        popupDismissTimer.interval = 3200;
        popupDismissTimer.restart();
    }

    function showVolume(level, muted) {
        currentVolume = Math.max(0, Math.min(150, level));
        isMuted = muted;
        popupMode = "volume";
        popupDismissTimer.interval = 2200;
        popupDismissTimer.restart();
    }

    function showBrightness(level) {
        currentBrightness = Math.max(0, Math.min(100, level));
        popupMode = "brightness";
        popupDismissTimer.interval = 2200;
        popupDismissTimer.restart();
    }

    function showLock(keyName, active) {
        activeLockKey = keyName;
        isLockActive = active;
        popupMode = "lock";
        popupDismissTimer.interval = 900;
        popupDismissTimer.restart();
    }

    function showTrack(title, artist) {
        let cleanT = (title || "").trim();
        if (!cleanT || cleanT === "No Media Playing") return;
        currentTrackTitle = cleanT;
        currentTrackArtist = (artist || "").trim();
        popupMode = "track";
        popupDismissTimer.interval = 4000;
        popupDismissTimer.restart();
    }

    // ---------------------------------------------------------
    // SCROLL ACCUMULATOR & STEP SENSITIVITY
    // ---------------------------------------------------------
    property real wheelAccumulatorY: 0.0

    Timer {
        id: scrollResetTimer
        interval: 350
        repeat: false
        onTriggered: {
            clockRoot.wheelAccumulatorY = 0;
        }
    }

    function handleScrollAdjust(dy) {
        popupDismissTimer.restart();
        scrollResetTimer.restart();

        wheelAccumulatorY += dy;

        // Standard mouse notch / gesture step threshold (120 units)
        const stepThreshold = 120.0;

        if (Math.abs(wheelAccumulatorY) >= stepThreshold) {
            let stepsCount = Math.trunc(wheelAccumulatorY / stepThreshold);
            wheelAccumulatorY -= (stepsCount * stepThreshold);

            // Change exactly 5% per standard mouse wheel click/detent
            let stepDelta = stepsCount * 5;

            if (isVolumeExpanded) {
                volumeAdjustRequested(stepDelta);
            } else if (isBrightnessExpanded) {
                brightnessAdjustRequested(stepDelta);
            }
        }
    }

    // ---------------------------------------------------------
    // 1. DEFAULT CLOCK & WINGS
    // ---------------------------------------------------------
    Item {
        id: defaultClockContainer
        anchors.fill: parent
        visible: !clockRoot.isShowingPopup
        opacity: clockRoot.isVerticallyExpanded ? 0.0 : (clockRoot.isShowingPopup ? 0.0 : 1.0)

        Behavior on opacity {
            enabled: !clockRoot.isVerticallyExpanded
            NumberAnimation { duration: 180; easing.type: Easing.Linear }
        }

        Text {
            id: clockText
            anchors.centerIn: parent
            text: clockRoot.timeStr
            font.pixelSize: 17
            font.weight: Font.Bold
            font.family: "JetBrains Mono"
            color: "#ffffff"
            z: 10
        }

        Item {
            id: leftWing
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: clockText.left
            anchors.rightMargin: clockRoot.isExpanded ? 6 : 0
            height: dayText.implicitHeight
            width: clockRoot.isExpanded ? clockRoot.maxWingWidth : 0
            clip: true
            opacity: clockRoot.isExpanded ? 1.0 : 0.0

            Behavior on anchors.rightMargin { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.InOutSine } }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                Text {
                    id: dayText
                    anchors.verticalCenter: parent.verticalCenter
                    text: clockRoot.dayStr
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    font.family: "JetBrains Mono"
                    color: "#9ca3af"
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 3.5; height: 3.5; radius: 1.75
                    color: "#4b5563"
                }
            }
        }

        Item {
            id: rightWing
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: clockText.right
            anchors.leftMargin: clockRoot.isExpanded ? 6 : 0
            height: dateText.implicitHeight
            width: clockRoot.isExpanded ? clockRoot.maxWingWidth : 0
            clip: true
            opacity: clockRoot.isExpanded ? 1.0 : 0.0

            Behavior on anchors.leftMargin { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.InOutSine } }

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 3.5; height: 3.5; radius: 1.75
                    color: "#4b5563"
                }

                Text {
                    id: dateText
                    anchors.verticalCenter: parent.verticalCenter
                    text: clockRoot.dateStr
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    font.family: "JetBrains Mono"
                    color: "#9ca3af"
                }
            }
        }
    }

    // ---------------------------------------------------------
    // 2. THICK INSET VOLUME CONTAINER (WITH OVERDRIVE)
    // ---------------------------------------------------------
    Item {
        id: volumeContainer
        anchors.fill: parent
        visible: clockRoot.isVolumeExpanded
        clip: true

        ColumnLayout {
            anchors.centerIn: parent
            width: parent.width - 24
            spacing: 5

            scale: clockRoot.isVolumeExpanded ? 1.0 : 0.35
            opacity: clockRoot.isVolumeExpanded ? 1.0 : 0.0
            transformOrigin: Item.Center

            Behavior on scale {
                NumberAnimation { duration: 280; easing.type: Easing.OutBack }
            }
            Behavior on opacity {
                NumberAnimation { duration: 160 }
            }

            // Top Header Info
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: clockRoot.isMuted || clockRoot.currentVolume === 0 ? "󰝟" : (clockRoot.currentVolume > 100 ? "󰕾" : (clockRoot.currentVolume > 50 ? "󰕾" : "󰕿"))
                    font.pixelSize: 15
                    font.family: "JetBrains Mono"
                    color: clockRoot.isMuted ? "#f7768e" : (clockRoot.currentVolume > 100 ? "#bb9af7" : "#7aa2f7")
                    Layout.alignment: Qt.AlignVCenter
                }

                Text {
                    text: clockRoot.currentVolume > 100 ? "OVERDRIVE" : "VOLUME"
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.family: "JetBrains Mono"
                    font.letterSpacing: 0.8
                    color: clockRoot.currentVolume > 100 ? "#bb9af7" : "#9ca3af"
                    Layout.alignment: Qt.AlignVCenter
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: clockRoot.isMuted ? "MUTED" : Math.round(clockRoot.currentVolume) + "%"
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    font.family: "JetBrains Mono"
                    color: clockRoot.isMuted ? "#f7768e" : (clockRoot.currentVolume > 100 ? "#bb9af7" : "#ffffff")
                    Layout.alignment: Qt.AlignVCenter
                }
            }

            // Thick Capsule Fill Track (26px height)
            Rectangle {
                Layout.fillWidth: true
                height: 26
                radius: 13
                color: "#181926"
                border.color: clockRoot.currentVolume > 100 ? "#483b63" : "#24283b"
                border.width: 1
                clip: true

                // Base Fill (0 to 100%)
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width * Math.max(0.0, Math.min(1.0, clockRoot.currentVolume / 100.0))
                    radius: 13
                    color: clockRoot.isMuted ? "#f7768e" : "#7aa2f7"

                    Behavior on width {
                        NumberAnimation { duration: 120; easing.type: Easing.OutQuad }
                    }
                    Behavior on color {
                        ColorAnimation { duration: 120 }
                    }
                }

                // Overdrive Boost Fill (100 to 150%)
                Rectangle {
                    visible: !clockRoot.isMuted && clockRoot.currentVolume > 100
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width * Math.max(0.0, Math.min(1.0, (clockRoot.currentVolume - 100.0) / 50.0))
                    radius: 13
                    color: "#bb9af7"

                    Behavior on width {
                        NumberAnimation { duration: 120; easing.type: Easing.OutQuad }
                    }
                }
            }
        }
    }

    // ---------------------------------------------------------
    // 3. THICK INSET BRIGHTNESS CONTAINER
    // ---------------------------------------------------------
    Item {
        id: brightnessContainer
        anchors.fill: parent
        visible: clockRoot.isBrightnessExpanded
        clip: true

        ColumnLayout {
            anchors.centerIn: parent
            width: parent.width - 24
            spacing: 5

            scale: clockRoot.isBrightnessExpanded ? 1.0 : 0.35
            opacity: clockRoot.isBrightnessExpanded ? 1.0 : 0.0
            transformOrigin: Item.Center

            Behavior on scale {
                NumberAnimation { duration: 280; easing.type: Easing.OutBack }
            }
            Behavior on opacity {
                NumberAnimation { duration: 160 }
            }

            // Top Header Info
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: clockRoot.currentBrightness < 35 ? "󰃞" : (clockRoot.currentBrightness < 70 ? "󰃟" : "󰃠")
                    font.pixelSize: 15
                    font.family: "JetBrains Mono"
                    color: "#ffc777"
                    Layout.alignment: Qt.AlignVCenter
                }

                Text {
                    text: "BRIGHTNESS"
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.family: "JetBrains Mono"
                    font.letterSpacing: 0.8
                    color: "#9ca3af"
                    Layout.alignment: Qt.AlignVCenter
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: Math.round(clockRoot.currentBrightness) + "%"
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    font.family: "JetBrains Mono"
                    color: "#ffffff"
                    Layout.alignment: Qt.AlignVCenter
                }
            }

            // Thick Capsule Fill Track (26px height)
            Rectangle {
                Layout.fillWidth: true
                height: 26
                radius: 13
                color: "#181926"
                border.color: "#24283b"
                border.width: 1
                clip: true

                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width * Math.max(0.0, Math.min(1.0, clockRoot.currentBrightness / 100.0))
                    radius: 13
                    color: "#ffc777"

                    Behavior on width {
                        NumberAnimation { duration: 120; easing.type: Easing.OutQuad }
                    }
                }
            }
        }
    }

    // ---------------------------------------------------------
    // 4. LOCK KEY INDICATOR CONTAINER (FAST 900ms POPUP)
    // ---------------------------------------------------------
    Item {
        id: lockStatusContainer
        anchors.fill: parent
        visible: clockRoot.isLockExpanded
        clip: true

        RowLayout {
            anchors.centerIn: parent
            spacing: 12

            scale: clockRoot.isLockExpanded ? 1.0 : 0.25
            opacity: clockRoot.isLockExpanded ? 1.0 : 0.0
            transformOrigin: Item.Center

            Behavior on scale {
                NumberAnimation { duration: 240; easing.type: Easing.OutBack }
            }
            Behavior on opacity {
                NumberAnimation { duration: 150 }
            }

            Rectangle {
                width: 36; height: 36; radius: 18
                color: clockRoot.isLockActive ? Qt.rgba(0.62, 0.81, 0.42, 0.20) : Qt.rgba(0.97, 0.46, 0.56, 0.20)
                border.color: clockRoot.isLockActive ? "#9ece6a" : "#f7768e"
                border.width: 1.5

                Text {
                    anchors.centerIn: parent
                    text: clockRoot.activeLockKey === "caps" ? "󰪛" : "󰎠"
                    font.pixelSize: 19
                    font.family: "JetBrains Mono"
                    color: clockRoot.isLockActive ? "#9ece6a" : "#f7768e"
                }
            }

            ColumnLayout {
                spacing: 2
                Layout.alignment: Qt.AlignVCenter

                Text {
                    text: clockRoot.activeLockKey === "caps" ? "CAPS LOCK" : "NUM LOCK"
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    font.family: "JetBrains Mono"
                    color: "#ffffff"
                }

                RowLayout {
                    spacing: 5
                    Rectangle {
                        width: 5; height: 5; radius: 2.5
                        color: clockRoot.isLockActive ? "#9ece6a" : "#f7768e"
                    }
                    Text {
                        text: clockRoot.isLockActive ? "ACTIVATED" : "DEACTIVATED"
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                        font.family: "JetBrains Mono"
                        color: clockRoot.isLockActive ? "#9ece6a" : "#9ca3af"
                    }
                }
            }
        }
    }

    // ---------------------------------------------------------
    // 5. MUSIC TRACK TICKER CONTAINER
    // ---------------------------------------------------------
    Item {
        id: musicTickerContainer
        anchors.fill: parent
        opacity: clockRoot.popupMode === "track" ? 1.0 : 0.0
        visible: opacity > 0

        Behavior on opacity {
            NumberAnimation { duration: 180; easing.type: Easing.Linear }
        }

        RowLayout {
            anchors.centerIn: parent
            spacing: 6
            width: parent.width - 20

            Text {
                text: ""
                font.pixelSize: 13
                font.family: "JetBrains Mono"
                color: "#bb9af7"
                Layout.alignment: Qt.AlignVCenter
            }

            Text {
                id: tickerTitleText
                text: clockRoot.currentTrackTitle
                font.pixelSize: 11
                font.weight: Font.Bold
                font.family: "JetBrains Mono"
                color: "#ffffff"
                Layout.alignment: Qt.AlignVCenter
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            Text {
                text: "•"
                font.pixelSize: 9
                color: "#565f89"
                visible: clockRoot.currentTrackArtist !== ""
                Layout.alignment: Qt.AlignVCenter
            }

            Text {
                id: tickerArtistText
                text: clockRoot.currentTrackArtist
                font.pixelSize: 11
                font.weight: Font.Medium
                font.family: "JetBrains Mono"
                color: "#7aa2f7"
                visible: clockRoot.currentTrackArtist !== ""
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
    }

    // ---------------------------------------------------------
    // 6. HOURLY EXPANDED CONTAINER
    // ---------------------------------------------------------
    Item {
        id: hourlyContainer
        anchors.fill: parent
        visible: clockRoot.isHourlyExpanded
        clip: true

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 2

            scale: clockRoot.isHourlyExpanded ? 1.0 : 0.25
            opacity: clockRoot.isHourlyExpanded ? 1.0 : 0.0
            transformOrigin: Item.Center

            Behavior on scale {
                NumberAnimation { duration: 320; easing.type: Easing.OutBack }
            }
            Behavior on opacity {
                NumberAnimation { duration: 180 }
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 8

                Text {
                    text: "󱑊"
                    font.pixelSize: 18
                    font.family: "JetBrains Mono"
                    color: "#7aa2f7"
                    Layout.alignment: Qt.AlignVCenter
                }

                Text {
                    id: hourlyTimeText
                    text: clockRoot.timeStr
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    font.family: "JetBrains Mono"
                    color: "#ffffff"
                    Layout.alignment: Qt.AlignVCenter
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: clockRoot.dayStr.toUpperCase() + "  •  " + clockRoot.dateStr
                font.pixelSize: 10
                font.weight: Font.DemiBold
                font.family: "JetBrains Mono"
                font.letterSpacing: 0.8
                color: "#9ca3af"
            }
        }
    }
}