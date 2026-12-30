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
    readonly property bool isBatteryExpanded: popupMode === "battery"
    readonly property bool isVerticallyExpanded: isHourlyExpanded || isVolumeExpanded || isBrightnessExpanded || isLockExpanded || isBatteryExpanded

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

    // Battery / Charging Ticker State
    property int batteryLevel: 100
    property bool isCharging: false
    property string batteryEventReason: "plugged" // "plugged" | "unplugged" | "low"
    property string batteryStatusText: ""
    readonly property bool isLowBatteryPill: !isCharging && batteryLevel < 30

    // Hourly State Guard
    property int lastTriggeredHour: -1

    // Clock wing measurements
    readonly property real leftWingContentWidth: dayText.implicitWidth + 8
    readonly property real rightWingContentWidth: dateText.implicitWidth + 8
    readonly property real maxWingWidth: Math.max(leftWingContentWidth, rightWingContentWidth)

    // Baseline clock width
    readonly property real defaultClockWidth: clockCenterRow.implicitWidth + (clockRoot.isExpanded ? ((maxWingWidth + 6) * 2 + 18) : 22)
    
    // Dynamic width calculation
    readonly property real popupWidth: {
        if (popupMode === "volume") return 305;
        if (popupMode === "brightness") return 305;
        if (popupMode === "lock") return 230;
        if (popupMode === "battery") return 265;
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
    property bool suppressOsdBars: false
    onSuppressOsdBarsChanged: {
        if (suppressOsdBars && (popupMode === "volume" || popupMode === "brightness")) {
            popupDismissTimer.stop();
            popupMode = "none";
        }
    }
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
        if (suppressOsdBars) {
            volumeContainer.displayVol = currentVolume;
            return;
        }
        popupMode = "volume";
        popupDismissTimer.interval = 2200;
        popupDismissTimer.restart();
    }

    function showBrightness(level) {
        currentBrightness = Math.max(0, Math.min(100, level));
        if (suppressOsdBars) {
            brightnessContainer.displayBright = currentBrightness;
            return;
        }
        popupMode = "brightness";
        popupDismissTimer.interval = 2200;
        popupDismissTimer.restart();
    }

    function drawSplitSlider(ctx, w, h, norm, activeColor, inactiveColor, handleColor) {
        ctx.clearRect(0, 0, w, h);
        if (w <= 0 || h <= 0) return;

        const trackH = Math.max(18, h - 10);
        const trackY = (h - trackH) / 2;
        const rOuter = trackH / 2;
        const rInner = 6;
        const gap = 6;
        const handleW = 4.5;
        const edgePad = Math.max(10, handleW / 2 + 6);

        const clamped = Math.max(0.0, Math.min(1.0, norm));
        const handleX = edgePad + clamped * (w - edgePad * 2);

        function roundedRect(x, y, rw, rh, tl, tr, br, bl) {
            if (rw <= 0.5 || rh <= 0.5) return;
            const maxR = Math.min(rw / 2, rh / 2);
            tl = Math.min(tl, maxR); tr = Math.min(tr, maxR);
            br = Math.min(br, maxR); bl = Math.min(bl, maxR);
            ctx.beginPath();
            ctx.moveTo(x + tl, y);
            ctx.lineTo(x + rw - tr, y);
            ctx.arcTo(x + rw, y, x + rw, y + tr, tr);
            ctx.lineTo(x + rw, y + rh - br);
            ctx.arcTo(x + rw, y + rh, x + rw - br, y + rh, br);
            ctx.lineTo(x + bl, y + rh);
            ctx.arcTo(x, y + rh, x, y + rh - bl, bl);
            ctx.lineTo(x, y + tl);
            ctx.arcTo(x, y, x + tl, y, tl);
            ctx.closePath();
        }

        ctx.save();
        roundedRect(0, trackY, w, trackH, rOuter, rOuter, rOuter, rOuter);
        ctx.clip();

        // Left (active) segment
        const leftW = handleX - handleW / 2 - gap;
        if (clamped > 0.001 && leftW > 1) {
            roundedRect(0, trackY, leftW, trackH, rOuter, rInner, rInner, rOuter);
            ctx.fillStyle = activeColor;
            ctx.fill();
        }

        // Right (inactive or underlying base) segment
        const rightX = handleX + handleW / 2 + gap;
        const rightW = w - rightX;
        if (clamped < 0.999 && rightW > 1) {
            roundedRect(rightX, trackY, rightW, trackH, rInner, rOuter, rOuter, rInner);
            ctx.fillStyle = inactiveColor;
            ctx.fill();
        }
        ctx.restore();

        // Adaptive handle height: full height in the middle, smoothly decreasing near the rounded caps
        const distEdge = Math.min(handleX, w - handleX);
        const taperZone = rOuter + 12;
        const t = Math.max(0.0, Math.min(1.0, (distEdge - edgePad) / Math.max(1.0, taperZone - edgePad)));
        const ease = Math.sin(t * Math.PI * 0.5);
        const minHandleH = trackH * 0.62;
        const curHandleH = minHandleH + (h - minHandleH) * ease;
        const handleY = (h - curHandleH) / 2;

        roundedRect(handleX - handleW / 2, handleY, handleW, curHandleH, handleW / 2, handleW / 2, handleW / 2, handleW / 2);
        ctx.fillStyle = handleColor;
        ctx.fill();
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

    function showBattery(level, charging, reason, statusText) {
        batteryLevel = Math.max(0, Math.min(100, Math.round(level)));
        isCharging = !!charging;
        batteryEventReason = reason || (charging ? "plugged" : (batteryLevel < 30 ? "low" : "unplugged"));
        batteryStatusText = statusText || "";
        popupMode = "battery";
        popupDismissTimer.interval = (batteryEventReason === "low") ? 3400 : 2800;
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

        Row {
            id: clockCenterRow
            anchors.centerIn: parent
            spacing: 7
            z: 10

            Text {
                id: clockText
                anchors.verticalCenter: parent.verticalCenter
                text: clockRoot.timeStr
                font.pixelSize: 17
                font.weight: Font.Bold
                font.family: "JetBrains Mono"
                color: "#ffffff"
            }

            Row {
                id: lowBatteryBadge
                visible: clockRoot.isLowBatteryPill && !clockRoot.isExpanded
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰂃"
                    font.pixelSize: 13
                    font.family: "JetBrains Mono"
                    color: "#f7768e"
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: clockRoot.batteryLevel + "%"
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.family: "JetBrains Mono"
                    color: "#f7768e"
                }
            }
        }

        Item {
            id: leftWing
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: clockCenterRow.left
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
            anchors.left: clockCenterRow.right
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
    // 2. EXPRESSIVE SPLIT-TRACK VOLUME OSD (LIQUID FLOW + OVERDRIVE)
    // ---------------------------------------------------------
    Item {
        id: volumeContainer
        anchors.fill: parent
        visible: clockRoot.isVolumeExpanded && !clockRoot.suppressOsdBars
        clip: true

        readonly property bool isOverdrive: !clockRoot.isMuted && displayVol > 100.0
        readonly property real baseNorm: Math.max(0.0, Math.min(1.0, displayVol / 100.0))
        readonly property real overdriveNorm: isOverdrive
            ? Math.max(0.0, Math.min(1.0, (displayVol - 100.0) / 50.0))
            : 0.0

        readonly property color activeCol: clockRoot.isMuted
            ? "#f7768e"
            : (isOverdrive ? "#bb9af7" : "#7aa2f7")
        readonly property color rightTrackCol: isOverdrive ? "#7aa2f7" : "#1a1d2e"

        onVisibleChanged: if (visible) volPillCanvas.requestPaint()
        onActiveColChanged: if (visible) volPillCanvas.requestPaint()
        onRightTrackColChanged: if (visible) volPillCanvas.requestPaint()

        property real displayVol: 100.0
        property real volVel: 0.0
        Component.onCompleted: displayVol = clockRoot.currentVolume
        onDisplayVolChanged: if (visible) volPillCanvas.requestPaint()

        FrameAnimation {
            running: volumeContainer.visible
                    && (Math.abs(clockRoot.currentVolume - volumeContainer.displayVol) > 0.05
                        || Math.abs(volumeContainer.volVel) > 0.2)
            onTriggered: {
                let dt = Math.min(0.05, Math.max(0.001, frameTime));
                let omega = 14.0;
                let x = volumeContainer.displayVol - clockRoot.currentVolume;
                let temp = (volumeContainer.volVel + omega * x) * dt;
                let exp = Math.exp(-omega * dt);
                volumeContainer.volVel = (volumeContainer.volVel - omega * temp) * exp;
                volumeContainer.displayVol = clockRoot.currentVolume + (x + temp) * exp;

                if (Math.abs(clockRoot.currentVolume - volumeContainer.displayVol) <= 0.05
                        && Math.abs(volumeContainer.volVel) <= 0.2) {
                    volumeContainer.displayVol = clockRoot.currentVolume;
                    volumeContainer.volVel = 0.0;
                }
                volPillCanvas.requestPaint();
            }
        }

        Item {
            anchors.centerIn: parent
            width: parent.width - 22
            height: 54

            scale: volumeContainer.visible ? 1.0 : 0.94
            opacity: volumeContainer.visible ? 1.0 : 0.0
            Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.Linear } }

            Canvas {
                id: volPillCanvas
                anchors.fill: parent
                antialiasing: true
                onWidthChanged: if (volumeContainer.visible) requestPaint()
                onHeightChanged: if (volumeContainer.visible) requestPaint()
                onPaint: {
                    let ctx = getContext("2d");
                    let norm = volumeContainer.isOverdrive
                        ? volumeContainer.overdriveNorm
                        : volumeContainer.baseNorm;
                    clockRoot.drawSplitSlider(
                        ctx, width, height,
                        norm,
                        volumeContainer.activeCol,
                        volumeContainer.rightTrackCol,
                        volumeContainer.activeCol
                    );
                }
            }

            Text {
                anchors.left: parent.left
                anchors.leftMargin: 24
                anchors.verticalCenter: parent.verticalCenter
                text: clockRoot.isMuted ? "MUTE" : Math.round(volumeContainer.displayVol) + "%"
                font.pixelSize: 14
                font.weight: Font.Bold
                font.family: "JetBrains Mono"
                color: (volumeContainer.isOverdrive || volumeContainer.baseNorm > 0.26) ? "#0b0d14" : "#e5e9f0"
            }

            Text {
                anchors.right: parent.right
                anchors.rightMargin: 24
                anchors.verticalCenter: parent.verticalCenter
                text: clockRoot.isMuted || clockRoot.currentVolume === 0
                    ? "󰝟"
                    : (volumeContainer.displayVol > 50 ? "󰕾" : "󰕿")
                font.pixelSize: 18
                font.family: "JetBrains Mono"
                color: (volumeContainer.isOverdrive || volumeContainer.baseNorm > 0.82) ? "#0b0d14" : volumeContainer.activeCol
            }
        }
    }

    // ---------------------------------------------------------
    // 3. EXPRESSIVE SPLIT-TRACK BRIGHTNESS OSD (LIQUID FLOW)
    // ---------------------------------------------------------
    Item {
        id: brightnessContainer
        anchors.fill: parent
        visible: clockRoot.isBrightnessExpanded && !clockRoot.suppressOsdBars
        clip: true

        readonly property real displayNorm: Math.max(0.0, Math.min(1.0, displayBright / 100.0))

        onVisibleChanged: if (visible) brightPillCanvas.requestPaint()

        property real displayBright: 100.0
        property real brightVel: 0.0
        Component.onCompleted: displayBright = clockRoot.currentBrightness
        onDisplayBrightChanged: if (visible) brightPillCanvas.requestPaint()

        FrameAnimation {
            running: brightnessContainer.visible
                    && (Math.abs(clockRoot.currentBrightness - brightnessContainer.displayBright) > 0.05
                        || Math.abs(brightnessContainer.brightVel) > 0.2)
            onTriggered: {
                let dt = Math.min(0.05, Math.max(0.001, frameTime));
                let omega = 14.0;
                let x = brightnessContainer.displayBright - clockRoot.currentBrightness;
                let temp = (brightnessContainer.brightVel + omega * x) * dt;
                let exp = Math.exp(-omega * dt);
                brightnessContainer.brightVel = (brightnessContainer.brightVel - omega * temp) * exp;
                brightnessContainer.displayBright = clockRoot.currentBrightness + (x + temp) * exp;

                if (Math.abs(clockRoot.currentBrightness - brightnessContainer.displayBright) <= 0.05
                        && Math.abs(brightnessContainer.brightVel) <= 0.2) {
                    brightnessContainer.displayBright = clockRoot.currentBrightness;
                    brightnessContainer.brightVel = 0.0;
                }
                brightPillCanvas.requestPaint();
            }
        }

        Item {
            anchors.centerIn: parent
            width: parent.width - 22
            height: 54

            scale: brightnessContainer.visible ? 1.0 : 0.94
            opacity: brightnessContainer.visible ? 1.0 : 0.0
            Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.Linear } }

            Canvas {
                id: brightPillCanvas
                anchors.fill: parent
                antialiasing: true
                onWidthChanged: if (brightnessContainer.visible) requestPaint()
                onHeightChanged: if (brightnessContainer.visible) requestPaint()
                onPaint: {
                    let ctx = getContext("2d");
                    clockRoot.drawSplitSlider(
                        ctx, width, height,
                        brightnessContainer.displayNorm,
                        "#ffc777",
                        "#1a1d2e",
                        "#ffc777"
                    );
                }
            }

            Text {
                anchors.left: parent.left
                anchors.leftMargin: 24
                anchors.verticalCenter: parent.verticalCenter
                text: Math.round(brightnessContainer.displayBright) + "%"
                font.pixelSize: 14
                font.weight: Font.Bold
                font.family: "JetBrains Mono"
                color: brightnessContainer.displayNorm > 0.26 ? "#0b0d14" : "#e5e9f0"
            }

            Text {
                anchors.right: parent.right
                anchors.rightMargin: 24
                anchors.verticalCenter: parent.verticalCenter
                text: brightnessContainer.displayBright < 35 ? "󰃞" : (brightnessContainer.displayBright < 70 ? "󰃟" : "󰃠")
                font.pixelSize: 18
                font.family: "JetBrains Mono"
                color: brightnessContainer.displayNorm > 0.82 ? "#0b0d14" : "#ffc777"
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
    
    // ---------------------------------------------------------
    // 7. FULL-PILL COLORED BUBBLES BATTERY / CHARGING TICKER
    // ---------------------------------------------------------
    Item {
        id: batteryContainer
        anchors.fill: parent
        visible: clockRoot.isBatteryExpanded
        clip: true

        readonly property bool isLow: clockRoot.batteryEventReason === "low" || (!clockRoot.isCharging && clockRoot.batteryLevel < 30)
        readonly property color accentColor: clockRoot.isCharging
            ? "#9ece6a"
            : (isLow ? "#f7768e" : "#ffc777")
        readonly property string headerLabel: clockRoot.isCharging
            ? (clockRoot.batteryLevel >= 100 ? "CHARGED" : "CHARGING")
            : (isLow ? "LOW POWER" : "UNPLUGGED")

        // Full-pill flowing colored bubbles strictly clipped to the rounded pill
        // Full-pill bright colored bubbles concentrated on the left, clipped to the rounded pill
        Canvas {
            id: batteryBubbleCanvas
            anchors.fill: parent
            antialiasing: true
            z: 1

            property var bubbles: []
            property real animPhase: 0.0

            Component.onCompleted: {
                let list = [];
                for (let i = 0; i < 34; i++) {
                    let isSoft = i < 10;
                    list.push({
                        // Dynamic stream state (charging: emerges from center-left)
                        x: Math.random(),
                        targetY: 0.12 + Math.random() * 0.76,
                        // Static resting layout biased to the left side (unplugged / low battery)
                        staticX: 0.04 + Math.pow(Math.random(), 1.85) * 0.56,
                        staticY: 0.14 + Math.random() * 0.72,
                        r: isSoft ? (4.5 + Math.random() * 5.0) : (2.2 + Math.random() * 4.0),
                        speed: isSoft ? (0.20 + Math.random() * 0.22) : (0.34 + Math.random() * 0.44),
                        wobbleAmp: isSoft ? (1.5 + Math.random() * 2.2) : (2.0 + Math.random() * 3.8),
                        wobbleFreq: 1.8 + Math.random() * 2.6,
                        phase: Math.random() * Math.PI * 2.0,
                        colorIdx: i % 4,
                        isSoft: isSoft,
                        alpha: isSoft ? (0.45 + Math.random() * 0.25) : (0.72 + Math.random() * 0.26)
                    });
                }
                bubbles = list;
            }

            onWidthChanged: if (clockRoot.isBatteryExpanded) requestPaint()
            onHeightChanged: if (clockRoot.isBatteryExpanded) requestPaint()

            Connections {
                target: clockRoot
                function onIsBatteryExpandedChanged() {
                    if (clockRoot.isBatteryExpanded) batteryBubbleCanvas.requestPaint();
                }
                function onIsChargingChanged() {
                    if (clockRoot.isBatteryExpanded) batteryBubbleCanvas.requestPaint();
                }
                function onBatteryLevelChanged() {
                    if (clockRoot.isBatteryExpanded) batteryBubbleCanvas.requestPaint();
                }
            }

            function capsulePath(ctx, x, y, w, h) {
                let r = Math.min(w * 0.5, h * 0.5);
                ctx.beginPath();
                ctx.moveTo(x + r, y);
                ctx.lineTo(x + w - r, y);
                ctx.arc(x + w - r, y + r, r, -Math.PI * 0.5, Math.PI * 0.5, false);
                ctx.lineTo(x + r, y + h);
                ctx.arc(x + r, y + r, r, Math.PI * 0.5, Math.PI * 1.5, false);
                ctx.closePath();
            }

            onPaint: {
                if (width <= 2 || height <= 2) return;
                let ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);

                let charging = clockRoot.isCharging;
                let low = batteryContainer.isLow;

                // Bright high-luminance bubble palettes
                let palette = charging
                    ? [
                        [80, 255, 160],  // neon mint
                        [175, 255, 95],  // electric lime
                        [70, 245, 255],  // bright aqua
                        [120, 255, 130]  // vivid spring green
                    ]
                    : (low
                        ? [
                            [255, 80, 120],  // bright coral-red
                            [255, 115, 170], // luminous hot pink
                            [255, 168, 85],  // bright tangerine
                            [255, 135, 155]  // bright rose
                        ]
                        : [
                            [255, 220, 100], // bright gold
                            [255, 170, 95],  // vivid peach
                            [120, 195, 255], // bright sky blue
                            [210, 155, 255]  // bright lavender
                        ]);

                ctx.save();
                capsulePath(ctx, 0, 0, width, height);
                ctx.fillStyle = "#000000";
                ctx.fill();
                ctx.clip();

                for (let i = 0; i < bubbles.length; i++) {
                    let b = bubbles[i];
                    let bx, by, br, a;

                    if (charging) {
                        // Emerge from center-left and cluster richly on the left side
                        let prog = Math.max(0.0, Math.min(1.0, b.x));
                        let leftWeightedX = Math.pow(prog, 1.55) * 0.68;
                        let spread = Math.pow(Math.min(1.0, prog * 1.45), 0.72);
                        let normY = 0.50 + (b.targetY - 0.50) * spread;

                        bx = leftWeightedX * width;
                        by = (normY * height) + Math.sin(animPhase * b.wobbleFreq + b.phase) * b.wobbleAmp * spread;
                        br = b.r * (0.30 + 0.70 * Math.min(1.0, prog * 2.5));

                        let fadeIn = Math.min(1.0, prog * 5.0);
                        let fadeOut = Math.min(1.0, (1.0 - prog) * 2.8);
                        a = b.alpha * fadeIn * fadeOut;
                    } else {
                        // Completely static bright bubbles biased toward the left side
                        bx = b.staticX * width;
                        by = b.staticY * height;
                        br = b.r;
                        a = b.alpha;
                    }

                    by = Math.max(br + 2, Math.min(height - br - 2, by));
                    if (a <= 0.02 || br <= 0.4) continue;

                    let col = palette[b.colorIdx];
                    let g = ctx.createRadialGradient(
                        bx - br * 0.28, by - br * 0.28, br * 0.06,
                        bx, by, br
                    );

                    if (b.isSoft) {
                        g.addColorStop(0.0, "rgba(255,255,255," + (a * 0.75) + ")");
                        g.addColorStop(0.45, "rgba(" + col[0] + "," + col[1] + "," + col[2] + "," + (a * 0.85) + ")");
                        g.addColorStop(1.0, "rgba(" + col[0] + "," + col[1] + "," + col[2] + ",0.0)");
                    } else {
                        g.addColorStop(0.0, "rgba(255,255,255," + (a * 0.95) + ")");
                        g.addColorStop(0.38, "rgba(" + col[0] + "," + col[1] + "," + col[2] + "," + (a * 0.95) + ")");
                        g.addColorStop(0.85, "rgba(" + col[0] + "," + col[1] + "," + col[2] + "," + (a * 0.45) + ")");
                        g.addColorStop(1.0, "rgba(" + col[0] + "," + col[1] + "," + col[2] + ",0.0)");
                    }

                    ctx.beginPath();
                    ctx.arc(bx, by, br, 0, Math.PI * 2);
                    ctx.fillStyle = g;
                    ctx.fill();

                    if (!b.isSoft) {
                        ctx.strokeStyle = "rgba(255,255,255," + (a * 0.45) + ")";
                        ctx.lineWidth = 0.75;
                        ctx.stroke();
                    }
                }

                ctx.restore();
            }

            // Only animates while charging; stays completely still when unplugged or low battery
            FrameAnimation {
                id: bubbleTicker
                running: clockRoot.isBatteryExpanded && clockRoot.isCharging
                property double lastMs: Date.now()

                onRunningChanged: {
                    lastMs = Date.now();
                    if (clockRoot.isBatteryExpanded) batteryBubbleCanvas.requestPaint();
                }

                onTriggered: {
                    let now = Date.now();
                    let dt = Math.min(0.05, Math.max(0.001, (now - lastMs) / 1000.0));
                    lastMs = now;

                    batteryBubbleCanvas.animPhase += dt;
                    let arr = batteryBubbleCanvas.bubbles;
                    for (let i = 0; i < arr.length; i++) {
                        arr[i].x += arr[i].speed * 1.15 * dt;
                        if (arr[i].x > 1.04) {
                            arr[i].x = 0.0;
                            arr[i].targetY = 0.12 + Math.random() * 0.76;
                        }
                    }
                    batteryBubbleCanvas.requestPaint();
                }
            }
        }

        // Stylized foreground typography (no battery icon)
        RowLayout {
            anchors.centerIn: parent
            width: parent.width - 44
            spacing: 10
            z: 2

            scale: clockRoot.isBatteryExpanded ? 1.0 : 0.80
            opacity: clockRoot.isBatteryExpanded ? 1.0 : 0.0
            transformOrigin: Item.Center

            Behavior on scale {
                NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
            }
            Behavior on opacity {
                NumberAnimation { duration: 160; easing.type: Easing.Linear }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 1

                Text {
                    text: batteryContainer.headerLabel
                    font.pixelSize: 13
                    font.weight: Font.Black
                    font.letterSpacing: 2.2
                    color: batteryContainer.accentColor
                }

                Text {
                    visible: clockRoot.batteryStatusText !== ""
                             && clockRoot.batteryStatusText !== "Charging"
                             && clockRoot.batteryStatusText !== "On Battery"
                    text: clockRoot.batteryStatusText
                    font.pixelSize: 10
                    font.italic: true
                    font.weight: Font.Medium
                    font.letterSpacing: 0.4
                    color: "#a9b1d6"
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            Row {
                Layout.alignment: Qt.AlignVCenter
                spacing: 2

                Text {
                    text: clockRoot.batteryLevel
                    font.pixelSize: 28
                    font.weight: Font.ExtraBold
                    font.letterSpacing: -0.8
                    color: "#ffffff"
                    anchors.baseline: pctSymbol.baseline
                }

                Text {
                    id: pctSymbol
                    text: "%"
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    color: batteryContainer.accentColor
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: 3
                }
            }
        }
    }
}