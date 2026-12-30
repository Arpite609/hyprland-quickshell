import QtQuick
import QtQuick.Layouts

Item {
    id: hardwarePageRoot

    property var rootPill: null

    // Palette tokens
    readonly property color trackBg: "#1e2030"
    readonly property color surfaceBg: "#14151e"
    readonly property color borderColor: "#24283b"
    readonly property color brightAccent: "#ffc777"
    readonly property color volAccent: (!rootPill || rootPill.isMuted) ? "#f7768e" : (rootPill.volumeLevel > 100 ? "#bb9af7" : "#7aa2f7")

    function drawSplitSlider(ctx, w, h, trackH, thumbX, thumbW, gap, activeColor, inactiveColor) {
        if (w <= 4 || h <= 4) return;
        ctx.clearRect(0, 0, w, h);

        let trackY = (h - trackH) * 0.5;
        let rOuter = Math.min(trackH * 0.5, w * 0.5);
        let rInner = 5;

        // Helper: rounded rect with per-corner radii [tl, tr, br, bl]
        function rRect(x, y, rw, rh, tl, tr, br, bl) {
            if (rw <= 0.5 || rh <= 0.5) return false;
            let maxR = Math.min(rw * 0.5, rh * 0.5);
            tl = Math.min(tl, maxR);
            tr = Math.min(tr, maxR);
            br = Math.min(br, maxR);
            bl = Math.min(bl, maxR);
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
            return true;
        }

        // Clip both segments strictly inside the outer pill capsule
        ctx.save();
        ctx.beginPath();
        ctx.moveTo(rOuter, trackY);
        ctx.lineTo(w - rOuter, trackY);
        ctx.arc(w - rOuter, trackY + rOuter, rOuter, -Math.PI * 0.5, Math.PI * 0.5, false);
        ctx.lineTo(rOuter, trackY + trackH);
        ctx.arc(rOuter, trackY + rOuter, rOuter, Math.PI * 0.5, Math.PI * 1.5, false);
        ctx.closePath();
        ctx.clip();

        // Left active segment
        let leftW = Math.max(0, Math.min(w, thumbX - thumbW * 0.5 - gap));
        if (leftW > 1 && rRect(0, trackY, leftW, trackH, rOuter, rInner, rInner, rOuter)) {
            ctx.fillStyle = activeColor;
            ctx.fill();
        }

        // Right inactive segment
        let rightX = Math.max(0, Math.min(w, thumbX + thumbW * 0.5 + gap));
        let rightW = Math.max(0, w - rightX);
        if (rightW > 1 && rRect(rightX, trackY, rightW, trackH, rInner, rOuter, rOuter, rInner)) {
            ctx.fillStyle = inactiveColor;
            ctx.fill();
        }

        ctx.restore();
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 10

        // Top Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                width: 24
                height: 24
                radius: 12
                color: "#1f2335"

                Text {
                    anchors.centerIn: parent
                    text: "󰓃"
                    font.pixelSize: 12
                    color: "#7aa2f7"
                }
            }

            Text {
                text: "Audio & Display"
                font.pixelSize: 13
                font.weight: Font.Bold
                font.family: "JetBrains Mono"
                color: "#ffffff"
            }

            Item { Layout.fillWidth: true }

            Text {
                text: rootPill ? rootPill.defaultAudioSinkName : "Default Speaker"
                font.pixelSize: 10
                font.family: "JetBrains Mono"
                color: "#7aa2f7"
                elide: Text.ElideRight
                Layout.maximumWidth: 150
            }
        }

        // =========================================================
        // 1. EXPRESSIVE SPLIT-TRACK BRIGHTNESS SLIDER
        // =========================================================
        Item {
            id: brightSliderBlock
            Layout.fillWidth: true
            Layout.preferredHeight: 50

            readonly property real trackH: 40
            readonly property real thumbW: 4.5
            readonly property real splitGap: 6
            readonly property real edgePad: thumbW * 0.5 + 3

            property bool isDragging: false
            property real dragNorm: 1.0
            property int pendingBrightness: -1

            readonly property real backendNorm: rootPill ? Math.max(0.0, Math.min(1.0, rootPill.brightnessLevel / 100.0)) : 1.0
            readonly property real displayNorm: isDragging ? dragNorm : backendNorm
            readonly property int displayPct: Math.max(1, Math.min(100, Math.round(displayNorm * 100)))

            readonly property real targetThumbX: {
                let minX = edgePad;
                let maxX = Math.max(minX, width - edgePad);
                return minX + (maxX - minX) * displayNorm;
            }

            property real animThumbX: targetThumbX
            Behavior on animThumbX {
                enabled: !brightSliderBlock.isDragging
                NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
            }

            onAnimThumbXChanged: brightCanvas.requestPaint()
            onWidthChanged: brightCanvas.requestPaint()

            Timer {
                id: brightCommitTimer
                interval: 40
                repeat: false
                onTriggered: {
                    if (rootPill && brightSliderBlock.pendingBrightness >= 1) {
                        rootPill.setBrightness(brightSliderBlock.pendingBrightness);
                        brightSliderBlock.pendingBrightness = -1;
                    }
                }
            }

            Canvas {
                id: brightCanvas
                anchors.fill: parent
                antialiasing: true
                onPaint: {
                    let ctx = getContext("2d");
                    hardwarePageRoot.drawSplitSlider(
                        ctx, width, height,
                        brightSliderBlock.trackH,
                        brightSliderBlock.animThumbX,
                        brightSliderBlock.thumbW,
                        brightSliderBlock.splitGap,
                        hardwarePageRoot.brightAccent.toString(),
                        hardwarePageRoot.trackBg.toString()
                    );
                }
            }

            // Tall slim vertical pill thumb strictly clamped inside bounds
            Rectangle {
                x: Math.max(2, Math.min(parent.width - width - 2, brightSliderBlock.animThumbX - width * 0.5))
                anchors.verticalCenter: parent.verticalCenter
                width: brightSliderBlock.isDragging ? 5.5 : brightSliderBlock.thumbW
                height: brightSliderBlock.trackH + 10
                radius: width * 0.5
                color: hardwarePageRoot.brightAccent
                z: 4
                Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            }

            // Left percentage readout
            Text {
                anchors.left: parent.left
                anchors.leftMargin: 24
                anchors.verticalCenter: parent.verticalCenter
                text: brightSliderBlock.displayPct + "%"
                font.pixelSize: 11
                font.weight: Font.Bold
                font.family: "JetBrains Mono"
                color: (brightSliderBlock.animThumbX - brightSliderBlock.splitGap) > 36 ? "#11121a" : "#c0caf5"
                z: 5
                Behavior on color { ColorAnimation { duration: 140 } }
            }

            // Right-end sun icon
            Text {
                anchors.right: parent.right
                anchors.rightMargin: 24
                anchors.verticalCenter: parent.verticalCenter
                text: brightSliderBlock.displayPct < 30 ? "󰃞" : (brightSliderBlock.displayPct < 70 ? "󰃟" : "󰃠")
                font.pixelSize: 17
                font.family: "JetBrains Mono"
                color: (parent.width - (brightSliderBlock.animThumbX + brightSliderBlock.splitGap)) < 26 ? "#11121a" : "#c0caf5"
                z: 5
                Behavior on color { ColorAnimation { duration: 140 } }
            }

            MouseArea {
                id: brightMouseArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                z: 6

                function applyDrag(mx, immediate) {
                    let minX = brightSliderBlock.edgePad;
                    let maxX = Math.max(minX + 1, width - brightSliderBlock.edgePad);
                    let norm = Math.max(0.0, Math.min(1.0, (mx - minX) / (maxX - minX)));
                    brightSliderBlock.dragNorm = norm;
                    brightSliderBlock.animThumbX = minX + (maxX - minX) * norm;

                    let target = Math.max(1, Math.min(100, Math.round(norm * 100)));
                    brightSliderBlock.pendingBrightness = target;
                    if (immediate) {
                        brightCommitTimer.stop();
                        if (rootPill) rootPill.setBrightness(target);
                        brightSliderBlock.pendingBrightness = -1;
                    } else if (!brightCommitTimer.running) {
                        brightCommitTimer.start();
                    }
                }

                onPressed: (mouse) => {
                    brightSliderBlock.isDragging = true;
                    applyDrag(mouse.x, true);
                }
                onPositionChanged: (mouse) => {
                    if (pressed) applyDrag(mouse.x, false);
                }
                onReleased: (mouse) => {
                    applyDrag(mouse.x, true);
                    brightSliderBlock.isDragging = false;
                }
                onCanceled: {
                    brightSliderBlock.isDragging = false;
                }
            }
        }

        // =========================================================
        // 2. EXPRESSIVE SPLIT-TRACK VOLUME SLIDER (0–150%)
        // =========================================================
        Item {
            id: volSliderBlock
            Layout.fillWidth: true
            Layout.preferredHeight: 50

            readonly property real trackH: 40
            readonly property real thumbW: 4.5
            readonly property real splitGap: 6
            readonly property real edgePad: thumbW * 0.5 + 3

            property bool isDragging: false
            property real dragNorm: 0.66
            property int pendingVolume: -1

            readonly property real backendNorm: rootPill ? Math.max(0.0, Math.min(1.0, rootPill.volumeLevel / 150.0)) : 0.66
            readonly property real displayNorm: isDragging ? dragNorm : backendNorm
            readonly property int displayVol: Math.max(0, Math.min(150, Math.round(displayNorm * 150)))
            readonly property color activeVolColor: (!rootPill || rootPill.isMuted)
                ? "#f7768e"
                : (displayVol > 100 ? "#bb9af7" : "#7aa2f7")

            readonly property real targetThumbX: {
                let minX = edgePad;
                let maxX = Math.max(minX, width - edgePad);
                return minX + (maxX - minX) * displayNorm;
            }

            property real animThumbX: targetThumbX
            Behavior on animThumbX {
                enabled: !volSliderBlock.isDragging
                NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
            }

            onAnimThumbXChanged: volCanvas.requestPaint()
            onWidthChanged: volCanvas.requestPaint()
            onActiveVolColorChanged: volCanvas.requestPaint()

            Timer {
                id: volCommitTimer
                interval: 40
                repeat: false
                onTriggered: {
                    if (rootPill && volSliderBlock.pendingVolume >= 0) {
                        rootPill.adjustVolume(volSliderBlock.pendingVolume - rootPill.volumeLevel);
                        volSliderBlock.pendingVolume = -1;
                    }
                }
            }

            Canvas {
                id: volCanvas
                anchors.fill: parent
                antialiasing: true
                onPaint: {
                    let ctx = getContext("2d");
                    hardwarePageRoot.drawSplitSlider(
                        ctx, width, height,
                        volSliderBlock.trackH,
                        volSliderBlock.animThumbX,
                        volSliderBlock.thumbW,
                        volSliderBlock.splitGap,
                        volSliderBlock.activeVolColor.toString(),
                        hardwarePageRoot.trackBg.toString()
                    );
                }
            }

            // Tall slim vertical pill thumb strictly clamped inside bounds
            Rectangle {
                x: Math.max(2, Math.min(parent.width - width - 2, volSliderBlock.animThumbX - width * 0.5))
                anchors.verticalCenter: parent.verticalCenter
                width: volSliderBlock.isDragging ? 5.5 : volSliderBlock.thumbW
                height: volSliderBlock.trackH + 10
                radius: width * 0.5
                color: volSliderBlock.activeVolColor
                z: 4
                Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 140 } }
            }

            // Left percentage / MUTE readout
            Text {
                anchors.left: parent.left
                anchors.leftMargin: 24
                anchors.verticalCenter: parent.verticalCenter
                text: (!rootPill || rootPill.isMuted) ? "MUTE" : (volSliderBlock.displayVol + "%")
                font.pixelSize: 11
                font.weight: Font.Bold
                font.family: "JetBrains Mono"
                color: (volSliderBlock.animThumbX - volSliderBlock.splitGap) > 36 ? "#11121a" : "#c0caf5"
                z: 5
                Behavior on color { ColorAnimation { duration: 140 } }
            }

            MouseArea {
                id: volMouseArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                z: 6

                function applyDrag(mx, immediate) {
                    let minX = volSliderBlock.edgePad;
                    let maxX = Math.max(minX + 1, width - volSliderBlock.edgePad);
                    let norm = Math.max(0.0, Math.min(1.0, (mx - minX) / (maxX - minX)));
                    volSliderBlock.dragNorm = norm;
                    volSliderBlock.animThumbX = minX + (maxX - minX) * norm;

                    let target = Math.max(0, Math.min(150, Math.round(norm * 150)));
                    volSliderBlock.pendingVolume = target;
                    if (immediate) {
                        volCommitTimer.stop();
                        if (rootPill) rootPill.adjustVolume(target - rootPill.volumeLevel);
                        volSliderBlock.pendingVolume = -1;
                    } else if (!volCommitTimer.running) {
                        volCommitTimer.start();
                    }
                }

                onPressed: (mouse) => {
                    volSliderBlock.isDragging = true;
                    applyDrag(mouse.x, true);
                }
                onPositionChanged: (mouse) => {
                    if (pressed) applyDrag(mouse.x, false);
                }
                onReleased: (mouse) => {
                    applyDrag(mouse.x, true);
                    volSliderBlock.isDragging = false;
                }
                onCanceled: {
                    volSliderBlock.isDragging = false;
                }
            }

            // Right-end speaker icon (click to mute/unmute)
            Text {
                anchors.right: parent.right
                anchors.rightMargin: 25
                anchors.verticalCenter: parent.verticalCenter
                text: (!rootPill || rootPill.isMuted) ? "󰝟" : (volSliderBlock.displayVol > 100 ? "󰕾" : "󰕿")
                font.pixelSize: 17
                font.family: "JetBrains Mono"
                color: (parent.width - (volSliderBlock.animThumbX + volSliderBlock.splitGap)) < 26 ? "#11121a" : "#c0caf5"
                z: 7
                Behavior on color { ColorAnimation { duration: 140 } }

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -6
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (rootPill) rootPill.toggleMute();
                    }
                }
            }
        }

        // =========================================================
        // 3. MUTE / UNMUTE FLUID TOGGLE BAR
        // =========================================================
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            radius: 12
            color: hardwarePageRoot.surfaceBg
            border.color: hardwarePageRoot.borderColor
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 10

                Text {
                    text: (rootPill && rootPill.isMuted) ? "󰝟 Audio Muted" : "󰕾 Audio Active"
                    font.pixelSize: 11
                    font.family: "JetBrains Mono"
                    color: (rootPill && rootPill.isMuted) ? "#f7768e" : "#c0caf5"
                }

                Item { Layout.fillWidth: true }

                FluidToggle {
                    checked: rootPill ? !rootPill.isMuted : true
                    activeColor: "#7aa2f7"
                    soundThemeEvent: "button-toggle-on"
                    onToggled: {
                        if (rootPill) rootPill.toggleMute();
                    }
                }
            }
        }

        // =========================================================
        // 4. ACTIVE SINKS & APP STREAMS
        // =========================================================
        Text {
            text: "Active Sinks & App Streams"
            font.pixelSize: 10
            font.weight: Font.Bold
            font.family: "JetBrains Mono"
            color: "#565f89"
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 96

            Text {
                anchors.centerIn: parent
                visible: !rootPill || !rootPill.audioStreamsList || rootPill.audioStreamsList.length === 0
                text: "No active sinks or streams"
                font.pixelSize: 11
                font.family: "JetBrains Mono"
                color: "#565f89"
            }

            ListView {
                anchors.fill: parent
                clip: true
                model: rootPill ? rootPill.audioStreamsList : []
                spacing: 6
                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    width: ListView.view.width
                    height: 30
                    radius: 8
                    color: hardwarePageRoot.surfaceBg
                    border.color: hardwarePageRoot.borderColor
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 6

                        Text {
                            text: modelData.name
                            font.pixelSize: 11
                            font.family: "JetBrains Mono"
                            color: modelData.name.startsWith("★") ? "#9ece6a" : "#c0caf5"
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Text {
                            text: "#" + modelData.id
                            font.pixelSize: 10
                            font.family: "JetBrains Mono"
                            color: "#565f89"
                        }
                    }
                }
            }
        }
    }
}