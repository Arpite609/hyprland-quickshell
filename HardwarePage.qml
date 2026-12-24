import QtQuick
import QtQuick.Layouts

Item {
    id: hardwarePageRoot

    property var rootPill: null

    // Palette tokens
    readonly property color trackBg: "#1e2030"
    readonly property color surfaceBg: "#16161e"
    readonly property color borderColor: "#24283b"
    readonly property color brightAccent: "#ffc777"
    readonly property color volAccent: (!rootPill || rootPill.isMuted) ? "#f7768e" : (rootPill.volumeLevel > 100 ? "#bb9af7" : "#7aa2f7")

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 12

        // Top Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                width: 26
                height: 26
                radius: 13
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
        // 1. ANDROID EXPRESSIVE BRIGHTNESS PILL BAR
        // =========================================================
        Item {
            id: brightSliderBlock
            Layout.fillWidth: true
            height: 48

            property real currentNorm: rootPill ? (rootPill.brightnessLevel / 100.0) : 1.0
            property bool isDragging: brightMouseArea.pressed

            Rectangle {
                id: brightPillTrack
                anchors.fill: parent
                radius: 24
                color: hardwarePageRoot.trackBg
                border.color: brightMouseArea.containsMouse ? "#3b4261" : hardwarePageRoot.borderColor
                border.width: 1
                clip: true

                scale: brightMouseArea.pressed ? 0.985 : 1.0
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
                Behavior on border.color { ColorAnimation { duration: 160 } }

                // Dynamic progress active pill fill
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width * Math.max(0.04, Math.min(1.0, brightSliderBlock.currentNorm))
                    radius: 24
                    color: hardwarePageRoot.brightAccent

                    Behavior on width {
                        enabled: !brightSliderBlock.isDragging
                        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                    }
                }

                // Inset Label & Interactive Content
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 16
                    z: 5

                    Text {
                        text: {
                            let b = rootPill ? rootPill.brightnessLevel : 100;
                            if (b < 30) return "󰃞";
                            if (b < 70) return "󰃟";
                            return "󰃠";
                        }
                        font.pixelSize: 16
                        font.family: "JetBrains Mono"
                        color: brightSliderBlock.currentNorm > 0.12 ? "#16161e" : hardwarePageRoot.brightAccent
                        Behavior on color { ColorAnimation { duration: 140 } }
                    }

                    Text {
                        text: "Brightness"
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.family: "JetBrains Mono"
                        color: brightSliderBlock.currentNorm > 0.45 ? "#16161e" : "#c0caf5"
                        Behavior on color { ColorAnimation { duration: 140 } }
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        text: (rootPill ? rootPill.brightnessLevel : 100) + "%"
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        font.family: "JetBrains Mono"
                        color: brightSliderBlock.currentNorm > 0.88 ? "#16161e" : "#ffffff"
                        Behavior on color { ColorAnimation { duration: 140 } }
                    }
                }

                MouseArea {
                    id: brightMouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor

                    function updatePos(mx) {
                        if (!rootPill) return;
                        let norm = Math.max(0.02, Math.min(1.0, mx / width));
                        let target = Math.round(norm * 100);
                        rootPill.setBrightness(target);
                    }

                    onPressed: (mouse) => updatePos(mouse.x)
                    onPositionChanged: (mouse) => {
                        if (pressed) updatePos(mouse.x);
                    }
                }
            }
        }

        // =========================================================
        // 2. ANDROID EXPRESSIVE VOLUME PILL BAR (WITH 150% BOOST)
        // =========================================================
        Item {
            id: volSliderBlock
            Layout.fillWidth: true
            height: 48

            property real currentNorm: rootPill ? (rootPill.volumeLevel / 150.0) : 0.66
            property bool isDragging: volMouseArea.pressed

            Rectangle {
                id: volPillTrack
                anchors.fill: parent
                radius: 24
                color: hardwarePageRoot.trackBg
                border.color: volMouseArea.containsMouse ? "#3b4261" : hardwarePageRoot.borderColor
                border.width: 1
                clip: true

                scale: volMouseArea.pressed ? 0.985 : 1.0
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
                Behavior on border.color { ColorAnimation { duration: 160 } }

                // Regular volume fill (up to 100%)
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width * Math.max(0.04, Math.min(0.6666, (rootPill ? rootPill.volumeLevel : 100) / 150.0))
                    radius: 24
                    color: hardwarePageRoot.volAccent

                    Behavior on width {
                        enabled: !volSliderBlock.isDragging
                        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                    }
                    Behavior on color { ColorAnimation { duration: 180 } }
                }

                // Super-Amplification Overfill (100% to 150%)
                Rectangle {
                    visible: rootPill && !rootPill.isMuted && rootPill.volumeLevel > 100
                    anchors.left: parent.left
                    anchors.leftMargin: parent.width * 0.6666
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width * Math.max(0.0, Math.min(0.3334, ((rootPill ? rootPill.volumeLevel : 100) - 100) / 150.0))
                    radius: 24
                    color: "#bb9af7"

                    Behavior on width {
                        enabled: !volSliderBlock.isDragging
                        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                    }
                }

                // Inset Label & Interactive Content
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 16
                    z: 5

                    // Interactive Icon Button (Tap to toggle mute directly)
                    Rectangle {
                        width: 28
                        height: 28
                        radius: 14
                        color: "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: (!rootPill || rootPill.isMuted) ? "󰝟" : (rootPill.volumeLevel > 100 ? "󰕾" : "󰕿")
                            font.pixelSize: 16
                            font.family: "JetBrains Mono"
                            color: {
                                if (rootPill && rootPill.isMuted) return "#16161e";
                                return volSliderBlock.currentNorm > 0.12 ? "#16161e" : hardwarePageRoot.volAccent;
                            }
                            Behavior on color { ColorAnimation { duration: 140 } }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (rootPill) rootPill.toggleMute();
                            }
                        }
                    }

                    Text {
                        text: (rootPill && rootPill.isMuted) ? "Muted" : (rootPill && rootPill.volumeLevel > 100 ? "Overboost" : "Volume")
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.family: "JetBrains Mono"
                        color: volSliderBlock.currentNorm > 0.42 ? "#16161e" : "#c0caf5"
                        Behavior on color { ColorAnimation { duration: 140 } }
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        text: (!rootPill || rootPill.isMuted) ? "MUTED" : (rootPill.volumeLevel + "%")
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        font.family: "JetBrains Mono"
                        color: volSliderBlock.currentNorm > 0.88 ? "#16161e" : "#ffffff"
                        Behavior on color { ColorAnimation { duration: 140 } }
                    }
                }

                MouseArea {
                    id: volMouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor

                    function updateVolume(mx) {
                        if (!rootPill) return;
                        let norm = Math.max(0.0, Math.min(1.0, mx / width));
                        let target = Math.round(norm * 150);
                        rootPill.adjustVolume(target - rootPill.volumeLevel);
                    }

                    onPressed: (mouse) => updateVolume(mouse.x)
                    onPositionChanged: (mouse) => {
                        if (pressed) updateVolume(mouse.x);
                    }
                }
            }
        }

        // Mute / Unmute Fluid Toggle Bar
        Rectangle {
            Layout.fillWidth: true
            height: 38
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

        // Active App Streams & Mixer
        Text {
            text: "Active Sinks & App Streams"
            font.pixelSize: 10
            font.weight: Font.Bold
            font.family: "JetBrains Mono"
            color: "#565f89"
        }

        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: rootPill ? rootPill.audioStreamsList : []
            spacing: 6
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
                    Text {
                        text: "󰋋 " + modelData.name
                        font.pixelSize: 11
                        font.family: "JetBrains Mono"
                        color: "#c0caf5"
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