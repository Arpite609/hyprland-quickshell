import QtQuick
import QtQuick.Layouts

Item {
    id: powerPageRoot

    property var rootPill: null

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "⚡ Battery & Power"
                font.pixelSize: 13
                font.weight: Font.Bold
                font.family: "JetBrains Mono"
                color: "#ffffff"
            }
            Item { Layout.fillWidth: true }
            Text {
                text: rootPill ? (rootPill.batteryLevel + "% • " + rootPill.statusText) : "100%"
                font.pixelSize: 11
                font.family: "JetBrains Mono"
                color: "#9ece6a"
            }
        }

        // Power Profiles Selector Pills
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Repeater {
                model: [
                    { id: "power-saver", label: "Saver", icon: "" },
                    { id: "balanced", label: "Balanced", icon: "󰾅" },
                    { id: "performance", label: "Perform", icon: "" }
                ]
                Rectangle {
                    Layout.fillWidth: true
                    height: 38
                    radius: 12
                    color: (rootPill && rootPill.powerProfile === modelData.id) ? "#7aa2f7" : "#16161e"
                    border.color: "#24283b"
                    border.width: 1

                    Row {
                        anchors.centerIn: parent
                        spacing: 6
                        Text {
                            text: modelData.icon
                            font.pixelSize: 12
                            font.family: "JetBrains Mono"
                            color: (rootPill && rootPill.powerProfile === modelData.id) ? "#000000" : "#ffffff"
                        }
                        Text {
                            text: modelData.label
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            font.family: "JetBrains Mono"
                            color: (rootPill && rootPill.powerProfile === modelData.id) ? "#000000" : "#ffffff"
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (rootPill) rootPill.setPowerProfile(modelData.id)
                    }
                }
            }
        }

        // Idle Machine Inhibitor with Fluid Draggable Toggle
        Rectangle {
            Layout.fillWidth: true
            height: 46
            radius: 12
            color: "#16161e"
            border.color: "#24283b"
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 12

                Text {
                    text: "󰅶 Idle Inhibitor"
                    font.pixelSize: 12
                    font.family: "JetBrains Mono"
                    color: "#ffffff"
                }

                Item { Layout.fillWidth: true }

                FluidToggle {
                    checked: rootPill ? rootPill.idleInhibited : false
                    activeColor: "#bb9af7"
                    soundThemeEvent: "button-toggle-on"
                    onToggled: {
                        if (rootPill) rootPill.toggleIdleInhibitor();
                    }
                }
            }
        }

        // Battery Saver with Fluid Draggable Toggle
        Rectangle {
            Layout.fillWidth: true
            height: 46
            radius: 12
            color: "#16161e"
            border.color: "#24283b"
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 12

                Text {
                    text: "󰂑 Battery Saver (Disable Effects)"
                    font.pixelSize: 12
                    font.family: "JetBrains Mono"
                    color: "#ffffff"
                }

                Item { Layout.fillWidth: true }

                FluidToggle {
                    checked: rootPill ? rootPill.batterySaverActive : false
                    activeColor: "#9ece6a"
                    soundThemeEvent: "button-toggle-on"
                    onToggled: {
                        if (rootPill) rootPill.toggleBatterySaver();
                    }
                }
            }
        }
    }
}