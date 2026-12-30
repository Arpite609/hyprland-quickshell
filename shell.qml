import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    property string lastSeenTrackKey: ""

    // Headless background service provider
    StatusManager {
        id: statusManager
        isExpanded: islandRoot.isExpanded
        activeCard: islandRoot.mode
    }

    // ---------------------------------------------------------
    // 1. UNIFIED HARDWARE EVENT MONITOR (FED BY RUST DAEMON)
    // ---------------------------------------------------------
    Connections {
        target: statusManager
        function onVolumeLevelChanged() {
            if (islandRoot.autoHideMode && !islandRoot.isExpanded) {
                islandRoot.showTemporaryPill(2200);
            }
            clockWidget.showVolume(statusManager.volumeLevel, statusManager.isMuted);
        }
        function onIsMutedChanged() {
            if (islandRoot.autoHideMode && !islandRoot.isExpanded) {
                islandRoot.showTemporaryPill(2200);
            }
            clockWidget.showVolume(statusManager.volumeLevel, statusManager.isMuted);
        }
        function onBrightnessHardwareChanged(level) {
            if (level !== clockWidget.currentBrightness) {
                if (islandRoot.autoHideMode && !islandRoot.isExpanded) {
                    islandRoot.showTemporaryPill(2200);
                }
                clockWidget.showBrightness(level);
            }
        }
        function onLockKeyChanged(keyName, active) {
            islandRoot.showTemporaryPill(1100);
            clockWidget.showLock(keyName, active);
        }
        function onBatteryEventTriggered(level, charging, reason, statusText) {
            if (islandRoot.autoHideMode && !islandRoot.isExpanded) {
                islandRoot.showTemporaryPill(reason === "low" ? 3600 : 3000);
            }
            clockWidget.showBattery(level, charging, reason, statusText);
        }
    }

    // ---------------------------------------------------------
    // IPC HANDLER FOR HYPRLAND SHORTCUTS
    // ---------------------------------------------------------
    IpcHandler {
        function adjustVolume(step) {
            let str = (step + "").trim();
            let delta = str.startsWith("-") ? -5 : 5;
            statusManager.adjustVolume(delta);
            islandRoot.showTemporaryPill(2200);
            clockWidget.showVolume(statusManager.volumeLevel, statusManager.isMuted);
        }

        function toggleMute() {
            statusManager.toggleMute();
            islandRoot.showTemporaryPill(2200);
            clockWidget.showVolume(statusManager.volumeLevel, statusManager.isMuted);
        }

        function adjustBrightness(step) {
            let str = (step + "").trim();
            let delta = str.startsWith("-") ? -5 : 5;
            statusManager.adjustBrightness(delta);
            islandRoot.showTemporaryPill(2200);
            clockWidget.showBrightness(statusManager.brightnessLevel);
        }

        function toggleHide() {
            islandRoot.autoHideMode = !islandRoot.autoHideMode;
            islandRoot.isHoverRevealed = false;
            if (islandRoot.autoHideMode) {
                islandRoot.collapseIsland();
            }
        }

        function toggleStatus() {
            if (islandRoot.mode === "network" || islandRoot.mode === "hardware" || islandRoot.mode === "power") {
                islandRoot.collapseIsland();
            } else {
                islandRoot.isHoverRevealed = true;
                islandRoot.mode = "network";
            }
        }

        function toggleApps() {
            islandRoot.triggerSource = "keyboard";
            if (islandRoot.mode === "apps") {
                islandRoot.collapseIsland();
            } else {
                islandRoot.isHoverRevealed = true;
                islandRoot.mode = "apps";
                islandRoot.routeImmediateFocus("apps");
            }
        }

        function toggleCycle() {
            islandRoot.triggerSource = "keyboard";
            if (islandRoot.mode === "collapsed" || islandRoot.mode === "wallpaper" || islandRoot.mode === "calendar") {
                islandRoot.isHoverRevealed = true;
                islandRoot.mode = "music";
                islandRoot.routeImmediateFocus("music");
            } else if (islandRoot.mode === "music") {
                islandRoot.isHoverRevealed = true;
                islandRoot.mode = "lyrics";
                islandRoot.routeImmediateFocus("lyrics");
            } else {
                islandRoot.collapseIsland();
            }
        }

        function toggleMusic() {
            islandRoot.triggerSource = "keyboard";
            if (islandRoot.mode === "music") {
                islandRoot.collapseIsland();
            } else {
                islandRoot.isHoverRevealed = true;
                islandRoot.mode = "music";
                islandRoot.routeImmediateFocus("music");
            }
        }

        function toggleWallpaper() {
            islandRoot.triggerSource = "keyboard";
            if (islandRoot.mode === "wallpaper") {
                islandRoot.collapseIsland();
            } else {
                islandRoot.isHoverRevealed = true;
                islandRoot.mode = "wallpaper";
                islandRoot.routeImmediateFocus("wallpaper");
            }
        }

        function toggleCalendar() {
            islandRoot.triggerSource = "keyboard";
            if (islandRoot.mode === "calendar") {
                islandRoot.collapseIsland();
            } else {
                islandRoot.isHoverRevealed = true;
                islandRoot.mode = "calendar";
            }
        }

        function toggleLyrics() {
            islandRoot.triggerSource = "keyboard";
            if (islandRoot.mode === "lyrics") {
                islandRoot.collapseIsland();
            } else {
                islandRoot.isHoverRevealed = true;
                islandRoot.mode = "lyrics";
                islandRoot.routeImmediateFocus("lyrics");
            }
        }

        target: "island"
    }

    // =========================================================
    // DYNAMIC ISLAND WINDOW (CENTERED)
    // =========================================================
    PanelWindow {
        id: dynamicIslandWindow

        width: 1100
        height: (screen) ? Math.round(screen.height * 0.55) : 550
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusiveZone: islandRoot.autoHideMode ? 0 : 42

        WlrLayershell.keyboardFocus: (islandRoot.isExpanded && islandRoot.triggerSource === "keyboard")
            ? WlrKeyboardFocus.Exclusive
            : WlrKeyboardFocus.None

        anchors {
            top: true
        }

        Item {
            id: activeHitbox
            anchors.horizontalCenter: parent.horizontalCenter
            y: 0
            width: islandRoot.isExpanded 
                ? dynamicIslandWindow.width 
                : Math.max(singularityPill.width + (musicCirclePill.hasActivePlayer ? 60 : 0) + 120, clockWidget.contentWidth + 120, 420)
            height: islandRoot.isVisuallyHidden 
                ? 8 
                : (islandRoot.isExpanded ? dynamicIslandWindow.height : (clockWidget.isVerticallyExpanded ? 80 : 52))

            Behavior on height {
                NumberAnimation { duration: 280; easing.type: Easing.OutCubic }
            }
        }

        MouseArea {
            id: topEdgeSensor
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.max(singularityPill.width + 80, 360)
            height: 8
            hoverEnabled: true
            z: 999
            enabled: islandRoot.autoHideMode && islandRoot.isVisuallyHidden
            onEntered: {
                hideRetreatTimer.stop();
                islandRoot.isHoverRevealed = true;
            }
        }

        FocusScope {
            id: islandRoot

            property bool autoHideMode: false
            property bool isHoverRevealed: false
            readonly property bool isVisuallyHidden: autoHideMode && !isHoverRevealed && !isExpanded && !clockWidget.isShowingPopup
            property string mode: "collapsed"
            property string activeView: "none"
            property string triggerSource: "keyboard"
            readonly property bool isExpanded: mode !== "collapsed"
            readonly property bool isClockActive: mode === "calendar"

            function showTemporaryPill(customInterval) {
                if (autoHideMode) {
                    isHoverRevealed = true;
                    hideRetreatTimer.interval = customInterval || 4200;
                    hideRetreatTimer.restart();
                }
            }

            function collapseIsland() {
                if (islandRoot.isExpanded) islandRoot.mode = "collapsed";
                if (islandRoot.autoHideMode) islandRoot.isHoverRevealed = false;
            }

            function routeImmediateFocus(targetMode) {
                islandRoot.forceActiveFocus();
                if (targetMode === "apps") {
                    appsContainer.forceActiveFocus();
                    if (appLoader.item) appLoader.item.resetAndFocus();
                } else if (targetMode === "wallpaper") {
                    wallpaperContainer.forceActiveFocus();
                    if (wallLoader.item) wallLoader.item.forceActiveFocus();
                } else if (targetMode === "music" || targetMode === "lyrics") {
                    musicContainer.forceActiveFocus();
                    mainPlayer.forceActiveFocus();
                    mainPlayer.refreshImmediate();
                }
            }

            onModeChanged: {
                if (mode !== "collapsed") {
                    activeView = mode;
                    if (triggerSource === "keyboard") {
                        routeImmediateFocus(mode);
                        focusRoutingTimer.restart();
                    }
                }
            }

            anchors.fill: parent
            focus: true
            y: 0
            opacity: 1

            Keys.onPressed: (event) => {
                if (event.key === Qt.Key_Escape) {
                    islandRoot.collapseIsland();
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_Backslash) {
                    toggleStatus();
                    event.accepted = true;
                    return;
                }
                if (islandRoot.mode === "music" || islandRoot.mode === "lyrics") {
                    if (event.key === Qt.Key_Space) {
                        mainPlayer.runPlayerctl(["play-pause"]);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Left) {
                        mainPlayer.runPlayerctl(["previous"]);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Right) {
                        mainPlayer.runPlayerctl(["next"]);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Up) {
                        mainPlayer.cyclePlayer(-1);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Down) {
                        mainPlayer.cyclePlayer(1);
                        event.accepted = true;
                    }
                }
            }

            Timer {
                id: hideRetreatTimer
                interval: 4200
                repeat: false
                onTriggered: {
                    if (!pillMouseArea.containsMouse && !musicCircleMouseArea.containsMouse && !topEdgeSensor.containsMouse && !islandRoot.isExpanded && !clockWidget.isShowingPopup)
                        islandRoot.isHoverRevealed = false;
                }
            }

            Timer {
                id: focusRoutingTimer
                interval: 16
                repeat: false
                onTriggered: {
                    if (islandRoot.triggerSource === "keyboard" && islandRoot.isExpanded) {
                        islandRoot.routeImmediateFocus(islandRoot.mode);
                    }
                }
            }

            MouseArea {
                id: outsideDismissArea
                anchors.fill: parent
                z: 1
                enabled: islandRoot.isExpanded && !islandRoot.isVisuallyHidden
                onPressed: (mouse) => {
                    islandRoot.collapseIsland();
                }
            }

            // ---------------------------------------------------------
            // REACTIVE CURSOR STATE CONTROLLERS
            // ---------------------------------------------------------
            property real cursorNormX: 0.0
            property real cursorNormY: 0.0

            // ---------------------------------------------------------
            // METABALL BRIDGE (WITH DYNAMIC SURFACE TENSION)
            // ---------------------------------------------------------
            Shape {
                id: liquidBridge
                anchors.verticalCenter: singularityPill.verticalCenter
                anchors.left: musicCirclePill.horizontalCenter
                anchors.right: singularityPill.left
                anchors.rightMargin: -6
                height: 40
                layer.enabled: visible
                layer.samples: 4
                z: 18

                visible: musicCirclePill.shouldDisplay 
                         && musicCirclePill.liquidProgress >= 0.08 
                         && musicCirclePill.liquidProgress < 0.96 
                         && !islandRoot.isVisuallyHidden

                readonly property real t: Math.max(0.0, Math.min(1.0, (musicCirclePill.liquidProgress - 0.08) / 0.88))
                readonly property real hNeck: Math.max(1.2, 19.5 - (t * 18.2))

                ShapePath {
                    strokeWidth: 0
                    fillColor: "#000000"

                    startX: 0
                    startY: 0

                    PathCubic {
                        x: liquidBridge.width
                        y: 0
                        control1X: liquidBridge.width * 0.35
                        control1Y: 20.0 - liquidBridge.hNeck
                        control2X: liquidBridge.width * 0.65
                        control2Y: 20.0 - liquidBridge.hNeck
                    }

                    PathLine {
                        x: liquidBridge.width
                        y: 40
                    }

                    PathCubic {
                        x: 0
                        y: 40
                        control1X: liquidBridge.width * 0.65
                        control1Y: 20.0 + liquidBridge.hNeck
                        control2X: liquidBridge.width * 0.35
                        control2Y: 20.0 + liquidBridge.hNeck
                    }

                    PathLine {
                        x: 0
                        y: 0
                    }
                }
            }

            // ---------------------------------------------------------
            // LEFT CIRCULAR MUSIC PILL
            // ---------------------------------------------------------
            Rectangle {
                id: musicCirclePill

                readonly property bool hasActivePlayer: mainPlayer.playerList.length > 0
                readonly property bool shouldDisplay: hasActivePlayer
                property real liquidProgress: shouldDisplay ? 1.0 : 0.0

                property real magX: 0.0
                property real magY: 0.0

                Behavior on liquidProgress {
                    NumberAnimation { duration: 460; easing.type: Easing.InOutCubic }
                }

                anchors.top: parent.top
                anchors.topMargin: islandRoot.isVisuallyHidden ? -44 : (2 + magY)
                anchors.right: singularityPill.left
                anchors.rightMargin: -20 + (liquidProgress * 24) - magX

                width: liquidProgress * 40
                height: 40
                radius: 20
                antialiasing: true
                opacity: 1.0

                transform: [
                    Scale {
                        origin.x: 20
                        origin.y: 20
                        xScale: (Math.max(0.0, musicCirclePill.liquidProgress) 
                                * (1.0 + Math.sin(Math.min(1.0, musicCirclePill.liquidProgress / 0.95) * Math.PI) * 0.20))
                                * (musicCircleMouseArea.pressed ? 0.90 : (musicCircleMouseArea.containsMouse ? 1.08 : 1.0))
                        yScale: (Math.max(0.0, musicCirclePill.liquidProgress) 
                                * (1.0 - Math.sin(Math.min(1.0, musicCirclePill.liquidProgress / 0.95) * Math.PI) * 0.14))
                                * (musicCircleMouseArea.pressed ? 0.90 : (musicCircleMouseArea.containsMouse ? 1.08 : 1.0))

                        Behavior on xScale { NumberAnimation { duration: 240; easing.type: Easing.OutBack } }
                        Behavior on yScale { NumberAnimation { duration: 240; easing.type: Easing.OutBack } }
                    },
                    Translate {
                        x: musicCirclePill.magX
                        y: musicCirclePill.magY
                        Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    }
                ]

                color: (islandRoot.mode === "music" || islandRoot.mode === "lyrics") ? "#1a1b26" : "#000000"
                border.color: (islandRoot.mode === "music" || islandRoot.mode === "lyrics") 
                    ? "#bb9af7" 
                    : (musicCircleMouseArea.containsMouse ? "#414868" : "transparent")
                border.width: ((islandRoot.mode === "music" || islandRoot.mode === "lyrics") && liquidProgress > 0.98) ? 1.5 : (musicCircleMouseArea.containsMouse ? 1.0 : 0)
                clip: true

                visible: liquidProgress > 0.001
                z: 19

                Behavior on anchors.topMargin { NumberAnimation { duration: 180; easing.type: Easing.OutQuad } }
                Behavior on border.color { ColorAnimation { duration: 180 } }

                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    color: "transparent"
                    border.color: Qt.rgba(1.0, 1.0, 1.0, musicCircleMouseArea.containsMouse ? 0.14 : 0.0)
                    border.width: 1
                    Behavior on border.color { ColorAnimation { duration: 200 } }
                }

                Item {
                    anchors.centerIn: parent
                    width: 24
                    height: 20
                    opacity: musicCirclePill.liquidProgress > 0.85 ? 1.0 : 0.0
                    scale: (0.5 + (0.5 * musicCirclePill.liquidProgress)) * (musicCircleMouseArea.containsMouse ? 1.15 : 1.0)
                    visible: opacity > 0.0

                    Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }

                    Row {
                        id: miniCavaRow
                        anchors.centerIn: parent
                        spacing: 1.8

                        // Single consolidated timer instead of 5 separate timers, gated on visibility!
                        Timer {
                            interval: 110
                            running: mainPlayer.isPlaying && musicCirclePill.shouldDisplay && !islandRoot.isVisuallyHidden
                            repeat: true
                            onTriggered: {
                                for (let i = 0; i < miniCavaRepeater.count; i++) {
                                    let bar = miniCavaRepeater.itemAt(i);
                                    if (bar) {
                                        let rnd = 0.30 + Math.random() * 0.70;
                                        bar.currentH = Math.max(2.8, bar.maxBarH * rnd);
                                    }
                                }
                            }
                        }

                        Repeater {
                            id: miniCavaRepeater
                            model: [
                                { maxH: 12, speed: 110, fall: 200, color: "#7aa2f7" },
                                { maxH: 17, speed: 90,  fall: 240, color: "#bb9af7" },
                                { maxH: 19, speed: 80,  fall: 260, color: "#ab67ff" },
                                { maxH: 16, speed: 95,  fall: 220, color: "#bb9af7" },
                                { maxH: 11, speed: 115, fall: 190, color: "#7aa2f7" }
                            ]

                            Rectangle {
                                id: miniCava
                                readonly property real maxBarH: modelData.maxH
                                width: 2.2
                                radius: 1.1
                                color: (islandRoot.mode === "music" || islandRoot.mode === "lyrics")
                                    ? "#bb9af7"
                                    : (mainPlayer.isPlaying ? modelData.color : "#565f89")
                                anchors.verticalCenter: parent.verticalCenter

                                property real currentH: 2.8
                                height: mainPlayer.isPlaying ? currentH : 2.8

                                Behavior on height {
                                    NumberAnimation {
                                        duration: miniCava.currentH > miniCava.height ? modelData.speed : modelData.fall
                                        easing.type: miniCava.currentH > miniCava.height ? Easing.OutCubic : Easing.InQuad
                                    }
                                }
                                Behavior on color { ColorAnimation { duration: 160 } }
                            }
                        }
                    }
                }

                MouseArea {
                    id: musicCircleMouseArea
                    anchors.fill: parent
                    anchors.margins: -4
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    hoverEnabled: true
                    preventStealing: true
                    enabled: musicCirclePill.liquidProgress > 0.88 && !islandRoot.isVisuallyHidden
                    z: 50

                    onPositionChanged: (mouse) => {
                        let cx = width / 2.0;
                        let cy = height / 2.0;
                        musicCirclePill.magX = Math.max(-4.0, Math.min(4.0, (mouse.x - cx) * 0.35));
                        musicCirclePill.magY = Math.max(-3.0, Math.min(3.0, (mouse.y - cy) * 0.35));
                    }
                    onEntered: {
                        hideRetreatTimer.stop();
                    }
                    onExited: {
                        musicCirclePill.magX = 0;
                        musicCirclePill.magY = 0;
                        if (islandRoot.autoHideMode && !islandRoot.isExpanded && !clockWidget.isShowingPopup)
                            hideRetreatTimer.restart();
                    }
                    onClicked: (mouse) => {
                        hideRetreatTimer.stop();
                        if (mouse.button === Qt.MiddleButton) {
                            mainPlayer.runPlayerctl(["play-pause"]);
                            return;
                        }
                        islandRoot.triggerSource = "mouse";
                        islandRoot.mode = (islandRoot.mode === "music" || islandRoot.mode === "lyrics") ? "collapsed" : "music";
                    }
                    onWheel: (wheel) => {
                        if (!playerVerticalScrollCooldown.running && mainPlayer.playerList.length > 1) {
                            playerVerticalScrollCooldown.restart();
                            mainPlayer.cyclePlayer(wheel.angleDelta.y < 0 ? 1 : -1);
                        }
                        wheel.accepted = true;
                    }
                }
            }

            // ---------------------------------------------------------
            // CENTER CLOCK HOST PILL (SMOOTH VERTICAL SCALE EXPANSION)
            // ---------------------------------------------------------
            Rectangle {
                id: singularityPill

                readonly property real baseWidth: clockWidget.contentWidth
                readonly property real targetHeight: clockWidget.isVerticallyExpanded ? 70 : 40

                property real clockBounceX: 0.0
                property real magneticPullX: 0.0
                property real magneticPullY: 0.0

                Connections {
                    target: musicCirclePill
                    function onLiquidProgressChanged() {
                        let p = musicCirclePill.liquidProgress;
                        if (p > 0.01 && p < 0.99) {
                            singularityPill.clockBounceX = -Math.sin(p * Math.PI) * 8.5;
                        } else {
                            singularityPill.clockBounceX = 0.0;
                        }
                    }
                }

                Behavior on clockBounceX {
                    NumberAnimation { duration: 380; easing.type: Easing.OutBack }
                }

                anchors.top: parent.top
                anchors.topMargin: islandRoot.isVisuallyHidden ? -44 : 2
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.horizontalCenterOffset: singularityPill.clockBounceX

                width: baseWidth + (pillMouseArea.containsMouse ? 8 : 0)
                height: targetHeight + (pillMouseArea.containsMouse ? 2 : 0)
                radius: height / 2
                antialiasing: true

                color: islandRoot.isClockActive ? "#1a1b26" : "#000000"
                border.color: islandRoot.isClockActive 
                    ? "#7aa2f7" 
                    : (pillMouseArea.containsMouse ? "#2f3549" : "transparent")
                border.width: islandRoot.isClockActive ? 1.5 : (pillMouseArea.containsMouse ? 1.0 : 0)
                clip: true
                opacity: 1.0
                z: 20

                transform: [
                    Translate {
                        x: singularityPill.magneticPullX
                        y: singularityPill.magneticPullY
                        Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    },
                    Scale {
                        origin.x: singularityPill.width / 2
                        origin.y: singularityPill.height / 2
                        xScale: pillMouseArea.pressed ? 1.04 : (pillMouseArea.containsMouse ? 1.015 : 1.0)
                        yScale: pillMouseArea.pressed ? 0.92 : (pillMouseArea.containsMouse ? 1.025 : 1.0)

                        Behavior on xScale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
                        Behavior on yScale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
                    }
                ]

                Behavior on anchors.topMargin { NumberAnimation { duration: 220; easing.type: Easing.Linear } }
                Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
                Behavior on height { NumberAnimation { duration: 280; easing.type: Easing.OutBack } }
                Behavior on radius { NumberAnimation { duration: 280; easing.type: Easing.OutBack } }
                Behavior on border.color { ColorAnimation { duration: 180 } }

                // Interactive Edge Specular Rim
                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    color: "transparent"
                    border.width: 1
                    opacity: pillMouseArea.containsMouse ? 1.0 : 0.0

                    border.color: Qt.rgba(1.0, 1.0, 1.0, 0.08 + (Math.abs(islandRoot.cursorNormX) * 0.12))
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                }

                // Interactive Glow Accent when hovering
                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    opacity: pillMouseArea.containsMouse ? 0.24 : 0.0
                    visible: opacity > 0

                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Qt.rgba(0.48, 0.64, 0.97, 0.20) }
                        GradientStop { position: 0.5; color: Qt.rgba(0.73, 0.60, 0.97, 0.35) }
                        GradientStop { position: 1.0; color: Qt.rgba(0.48, 0.64, 0.97, 0.20) }
                    }

                    Behavior on opacity { NumberAnimation { duration: 200 } }
                }

                // Inner Content
                Item {
                    id: clockInnerContent
                    anchors.fill: parent
                    clip: true
                    z: 1

                    Clock {
                        id: clockWidget
                        anchors.fill: parent
                        isExpanded: islandRoot.isClockActive
                        batteryLevel: statusManager.batteryLevel
                        isCharging: statusManager.isCharging
                        suppressOsdBars: islandRoot.mode === "hardware"

                        onIsVerticallyExpandedChanged: {
                            if (isVerticallyExpanded && islandRoot.autoHideMode) {
                                islandRoot.showTemporaryPill(2200);
                            }
                        }

                        onVolumeAdjustRequested: (step) => {
                            statusManager.adjustVolume(step);
                            islandRoot.showTemporaryPill(2200);
                            clockWidget.showVolume(statusManager.volumeLevel, statusManager.isMuted);
                        }

                        onBrightnessAdjustRequested: (step) => {
                            statusManager.adjustBrightness(step);
                            islandRoot.showTemporaryPill(2200);
                            clockWidget.showBrightness(statusManager.brightnessLevel);
                        }
                    }
                }

                // Top-Layer Hover & Magnetic Sensor
                MouseArea {
                    id: pillMouseArea
                    anchors.fill: parent
                    anchors.margins: -4
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    hoverEnabled: true
                    preventStealing: true
                    z: 99
                    enabled: !islandRoot.isVisuallyHidden

                    onWheel: (wheel) => {
                        if (clockWidget.isVolumeExpanded || clockWidget.isBrightnessExpanded) {
                            clockWidget.handleScrollAdjust(wheel.angleDelta.y);
                            wheel.accepted = true;
                            return;
                        }
                        wheel.accepted = false;
                    }

                    onPositionChanged: (mouse) => {
                        let cx = width / 2.0;
                        let cy = height / 2.0;
                        islandRoot.cursorNormX = Math.max(-1.0, Math.min(1.0, (mouse.x - cx) / cx));
                        islandRoot.cursorNormY = Math.max(-1.0, Math.min(1.0, (mouse.y - cy) / cy));

                        singularityPill.magneticPullX = islandRoot.cursorNormX * 5.0;
                        singularityPill.magneticPullY = islandRoot.cursorNormY * 3.5;
                    }

                    onEntered: {
                        hideRetreatTimer.stop();
                    }

                    onExited: {
                        islandRoot.cursorNormX = 0;
                        islandRoot.cursorNormY = 0;
                        singularityPill.magneticPullX = 0;
                        singularityPill.magneticPullY = 0;

                        if (islandRoot.autoHideMode && !islandRoot.isExpanded && !clockWidget.isShowingPopup)
                            hideRetreatTimer.restart();
                    }

                    onClicked: (mouse) => {
                        hideRetreatTimer.stop();
                        islandRoot.triggerSource = "mouse";
                        if (mouse.button === Qt.RightButton) {
                            islandRoot.mode = (islandRoot.mode === "wallpaper") ? "collapsed" : "wallpaper";
                        } else {
                            islandRoot.mode = (islandRoot.mode === "calendar") ? "collapsed" : "calendar";
                        }
                    }
                }
            }

            // ---------------------------------------------------------
            // EXPANDING DROPDOWN CARD
            // ---------------------------------------------------------
            Rectangle {
                id: eventHorizonCard

                readonly property bool isMusicOrigin: (islandRoot.mode === "music" || islandRoot.mode === "lyrics")
                    || (islandRoot.mode === "collapsed" && (islandRoot.activeView === "music" || islandRoot.activeView === "lyrics"))

                property real screenH: dynamicIslandWindow.screen ? dynamicIslandWindow.screen.height : 1080

                property real targetW: {
                    if (islandRoot.mode === "wallpaper") return 940;
                    if (islandRoot.mode === "apps") return 680;
                    if (islandRoot.mode === "lyrics") return 760;
                    if (islandRoot.mode === "music") return 370;
                    if (islandRoot.mode === "calendar") return 1040;
                    if (islandRoot.mode === "network") return 430; // <--- Expanded from 385 to 430
                    if (islandRoot.mode === "hardware") return 360;
                    if (islandRoot.mode === "power") return 360;
                    return 0;
                }

                property real targetH: {
                    if (!islandRoot.isExpanded) return 0;
                    if (islandRoot.mode === "wallpaper") return 215;
                    if (islandRoot.mode === "apps") return Math.round(screenH * 0.5) - 62;
                    if (islandRoot.mode === "lyrics") return 215;
                    if (islandRoot.mode === "music") return 175;
                    if (islandRoot.mode === "calendar") return 310;
                    if (islandRoot.mode === "network") return 350; // <--- Expanded from 365 to 410
                    if (islandRoot.mode === "hardware") return 350;
                    if (islandRoot.mode === "power") return 250;
                    return 0;
                }

                anchors.top: isMusicOrigin ? musicCirclePill.bottom : singularityPill.bottom
                anchors.topMargin: islandRoot.isExpanded ? 10 : 0
                anchors.horizontalCenter: isMusicOrigin ? musicCirclePill.horizontalCenter : singularityPill.horizontalCenter

                width: targetW
                height: targetH
                radius: 24
                antialiasing: true
                color: "#000000"
                border.width: 0
                border.color: "transparent"

                clip: true
                opacity: (islandRoot.isExpanded || height > 0) ? 1 : 0
                z: 10

                Timer {
                    id: globalCardSwipeCooldown
                    interval: 320
                    repeat: false
                }

                MouseArea {
                    anchors.fill: parent
                    z: 90
                    acceptedButtons: Qt.NoButton
                    propagateComposedEvents: true

                    readonly property var navFlow: ["calendar", "network", "hardware", "power"]

                    onWheel: (wheel) => {
                        let dx = wheel.angleDelta.x;
                        if (wheel.modifiers & Qt.ShiftModifier && Math.abs(wheel.angleDelta.y) > 0) {
                            dx = wheel.angleDelta.y;
                        }

                        let curIdx = navFlow.indexOf(islandRoot.mode);
                        if (curIdx === -1 || Math.abs(dx) < 20) {
                            wheel.accepted = false;
                            return;
                        }

                        if (globalCardSwipeCooldown.running) {
                            wheel.accepted = true;
                            return;
                        }

                        if (dx < -20) {
                            if (curIdx < navFlow.length - 1) {
                                globalCardSwipeCooldown.restart();
                                let nextMode = navFlow[curIdx + 1];
                                islandRoot.mode = nextMode;
                                if (nextMode === "network") {
                                    statusManager.triggerSysPoll();
                                    statusManager.triggerNetworkScan();
                                }
                                wheel.accepted = true;
                            }
                        } else if (dx > 20) {
                            if (curIdx > 0) {
                                globalCardSwipeCooldown.restart();
                                islandRoot.mode = navFlow[curIdx - 1];
                                wheel.accepted = true;
                            }
                        }
                    }
                }

                // 1. Calendar / System Overview View (Lazy Loader)
                Item {
                    id: calendarContainer
                    anchors.fill: parent
                    clip: true
                    z: 15
                    visible: (islandRoot.mode === "calendar") || (islandRoot.activeView === "calendar" && eventHorizonCard.height > 0)

                    Loader {
                        id: systemOverviewLoader
                        anchors.fill: parent
                        active: calendarContainer.visible
                        source: "SystemOverview.qml"
                    }
                }

                // 2. Apps View (Lazy Loader)
                Item {
                    id: appsContainer
                    focus: true
                    anchors.fill: parent
                    anchors.margins: 14
                    clip: true
                    z: 15
                    visible: (islandRoot.mode === "apps") || (islandRoot.activeView === "apps" && eventHorizonCard.height > 0)
                    onVisibleChanged: {
                        if (visible && islandRoot.mode === "apps" && appLoader.item) {
                            appLoader.item.resetAndFocus();
                        }
                    }

                    Loader {
                        id: appLoader
                        anchors.fill: parent
                        active: appsContainer.visible
                        source: "App.qml"
                        onLoaded: {
                            item.focus = true;
                            item.appLaunched.connect(islandRoot.collapseIsland);
                            if (islandRoot.mode === "apps") item.resetAndFocus();
                        }
                    }
                }

                // 3. Music View (Unified Source of Truth for MPRIS — Rust-backed, 0% idle CPU)
                Item {
                    id: musicContainer
                    focus: true
                    anchors.centerIn: parent
                    width: parent.width - 28
                    height: parent.height - 24
                    clip: true
                    z: 15
                    visible: (islandRoot.mode === "music") || (islandRoot.activeView === "music" && eventHorizonCard.height > 0)

                    Player {
                        id: mainPlayer
                        anchors.fill: parent
                        focus: true
                        backend: statusManager

                        function evaluateTrackPopup() {
                            if (mainPlayer.trackTitle !== "" && mainPlayer.trackTitle !== "No Media Playing") {
                                let trackKey = mainPlayer.activePlayerName + "::" + mainPlayer.trackTitle + " - " + mainPlayer.trackArtist;
                                if (root.lastSeenTrackKey === "") {
                                    root.lastSeenTrackKey = trackKey;
                                } else if (trackKey !== root.lastSeenTrackKey) {
                                    root.lastSeenTrackKey = trackKey;
                                    if (!islandRoot.isExpanded && mainPlayer.isPlaying) {
                                        islandRoot.showTemporaryPill();
                                        clockWidget.showTrack(mainPlayer.trackTitle, mainPlayer.trackArtist);
                                    }
                                }
                            }
                        }

                        onTrackTitleChanged: evaluateTrackPopup()
                        onActivePlayerNameChanged: evaluateTrackPopup()
                    }

                    Timer {
                        id: playerVerticalScrollCooldown
                        interval: 220
                        repeat: false
                    }

                    MouseArea {
                        anchors.fill: parent
                        z: 100
                        acceptedButtons: Qt.NoButton
                        propagateComposedEvents: true
                        onWheel: (wheel) => {
                            let isShiftScroll = (wheel.modifiers & Qt.ShiftModifier);
                            let isLeftSwipe = wheel.angleDelta.x < -15 || (isShiftScroll && wheel.angleDelta.y < -15);

                            if (isLeftSwipe) {
                                islandRoot.mode = "lyrics";
                                wheel.accepted = true;
                                return;
                            }

                            if (!isShiftScroll && Math.abs(wheel.angleDelta.y) >= 15 && Math.abs(wheel.angleDelta.y) > Math.abs(wheel.angleDelta.x)) {
                                if (!playerVerticalScrollCooldown.running && mainPlayer.playerList.length > 1) {
                                    playerVerticalScrollCooldown.restart();
                                    mainPlayer.cyclePlayer(wheel.angleDelta.y < 0 ? 1 : -1);
                                }
                                wheel.accepted = true;
                                return;
                            }

                            wheel.accepted = false;
                        }
                    }
                }

                // 4. Lyrics View (Lazy Loader)
                Item {
                    id: lyricsContainer
                    anchors.centerIn: parent
                    width: parent.width - 24
                    height: parent.height - 20
                    clip: true
                    z: 15
                    visible: (islandRoot.mode === "lyrics") || (islandRoot.activeView === "lyrics" && eventHorizonCard.height > 0)

                    Loader {
                        id: lyricsLoader
                        anchors.fill: parent
                        active: lyricsContainer.visible
                        sourceComponent: Lyrics {
                            backend: statusManager
                            trackTitle: mainPlayer.trackTitle
                            trackArtist: mainPlayer.trackArtist
                            trackDurationSec: mainPlayer.lengthSec
                            currentPositionSec: mainPlayer.positionSec
                            isPlaying: mainPlayer.isPlaying
                            anchorPos: mainPlayer.anchorPos
                            anchorTime: mainPlayer.anchorTime
                            onSeekRequested: (sec) => mainPlayer.performSeek(sec)
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        z: 100
                        acceptedButtons: Qt.NoButton
                        propagateComposedEvents: true
                        onWheel: (wheel) => {
                            let isRightSwipe = wheel.angleDelta.x > 15 || (wheel.modifiers & Qt.ShiftModifier && wheel.angleDelta.y > 15);
                            if (isRightSwipe) {
                                islandRoot.mode = "music";
                                wheel.accepted = true;
                            } else {
                                wheel.accepted = false;
                            }
                        }
                    }
                }

                // 5. Wallpaper View (Lazy Loader — releases all thumbnail textures when closed!)
                Item {
                    id: wallpaperContainer
                    focus: true
                    anchors.centerIn: parent
                    width: parent.width - 20
                    height: parent.height - 18
                    clip: true
                    z: 15
                    visible: (islandRoot.mode === "wallpaper") || (islandRoot.activeView === "wallpaper" && eventHorizonCard.height > 0)

                    Loader {
                        id: wallLoader
                        anchors.fill: parent
                        active: wallpaperContainer.visible
                        sourceComponent: Wall {
                            focus: true
                            backend: statusManager
                        }
                    }
                }

                // 6. Merged Network View (Lazy Loader)
                Item {
                    id: networkContainer
                    anchors.fill: parent
                    clip: true
                    z: 15
                    visible: (islandRoot.mode === "network") || (islandRoot.activeView === "network" && eventHorizonCard.height > 0)
                    onVisibleChanged: {
                        if (visible) {
                            statusManager.triggerSysPoll();
                            statusManager.triggerNetworkScan();
                        }
                    }

                    Loader {
                        id: networkLoader
                        anchors.fill: parent
                        active: networkContainer.visible
                        sourceComponent: NetworkPage {
                            rootPill: statusManager
                        }
                    }
                }

                // 7. Merged Hardware & Audio View (Lazy Loader)
                Item {
                    id: hardwareContainer
                    anchors.fill: parent
                    clip: true
                    z: 15
                    visible: (islandRoot.mode === "hardware") || (islandRoot.activeView === "hardware" && eventHorizonCard.height > 0)

                    Loader {
                        id: hardwareLoader
                        anchors.fill: parent
                        active: hardwareContainer.visible
                        sourceComponent: HardwarePage {
                            rootPill: statusManager
                        }
                    }
                }

                // 8. Merged Battery & Power View (Lazy Loader)
                Item {
                    id: powerContainer
                    anchors.fill: parent
                    clip: true
                    z: 15
                    visible: (islandRoot.mode === "power") || (islandRoot.activeView === "power" && eventHorizonCard.height > 0)

                    Loader {
                        id: powerLoader
                        anchors.fill: parent
                        active: powerContainer.visible
                        sourceComponent: PowerPage {
                            rootPill: statusManager
                        }
                    }
                }

                Behavior on height { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                Behavior on width { NumberAnimation { duration: 340; easing.type: Easing.OutCubic } }
                Behavior on anchors.topMargin { NumberAnimation { duration: 340; easing.type: Easing.OutCubic } }
            }

            Behavior on y {
                NumberAnimation { duration: 220; easing.type: Easing.Linear }
            }
        }

        mask: Region {
            item: activeHitbox
        }
    }
}