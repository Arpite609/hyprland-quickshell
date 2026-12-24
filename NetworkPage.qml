import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell.Bluetooth

Item {
    id: networkPageRoot

    property var rootPill: null

    // 0 = Wi-Fi, 1 = Bluetooth
    property int activeTab: (rootPill && rootPill.networkTabMode === "bluetooth") ? 1 : 0
    readonly property bool isWifi: activeTab === 0
    readonly property color themeColor: isWifi ? "#7aa2f7" : "#bb9af7"
    readonly property color darkSurface: "#12131a"
    readonly property color borderColor: "#24283b"

    property bool showScanOverlay: false

    // Native Quickshell Bluetooth adapter reference
    readonly property var btAdapter: Bluetooth.defaultAdapter

    function setTab(index) {
        activeTab = index;
        if (rootPill) {
            rootPill.networkTabMode = (index === 1) ? "bluetooth" : "wifi";
            rootPill.triggerSysPoll();
            if (index === 1) {
                rootPill.triggerNetworkScan();
            }
        }
    }

    Connections {
        target: rootPill
        function onNetworkTabModeChanged() {
            if (rootPill) {
                networkPageRoot.activeTab = (rootPill.networkTabMode === "bluetooth") ? 1 : 0;
            }
        }
    }

    // ---------------------------------------------------------
    // CONTINUOUS ULTRA-SLOW ORBIT & ELECTRIC OSCILLATOR
    // ---------------------------------------------------------
    property real orbitAngle: 0.0
    property real electricPhase: 0.0

    NumberAnimation on orbitAngle {
        from: 0.0
        to: Math.PI * 2
        duration: 90000
        loops: Animation.Infinite
        running: networkPageRoot.visible && (!rootPill || rootPill.isExpanded)
    }

    NumberAnimation on electricPhase {
        from: 0.0
        to: Math.PI * 2
        duration: 2200
        loops: Animation.Infinite
        running: networkPageRoot.visible && (!rootPill || rootPill.isExpanded)
    }

    readonly property real hubCenterX: radialCanvas.width / 2
    readonly property real hubCenterY: 135
    readonly property real hubRadius: 60

    function getOrbitX(baseAngleRad, orbitR) {
        return hubCenterX + Math.cos(baseAngleRad + orbitAngle * 0.4) * orbitR;
    }
    function getOrbitY(baseAngleRad, orbitR) {
        return hubCenterY + Math.sin(baseAngleRad + orbitAngle * 0.4) * orbitR;
    }

    function getHubRimX(itemX, itemY) {
        let dx = itemX - hubCenterX;
        let dy = itemY - hubCenterY;
        let angle = Math.atan2(dy, dx);
        return hubCenterX + Math.cos(angle) * (hubRadius + 4);
    }
    function getHubRimY(itemX, itemY) {
        let dx = itemX - hubCenterX;
        let dy = itemY - hubCenterY;
        let angle = Math.atan2(dy, dx);
        return hubCenterY + Math.sin(angle) * (hubRadius + 4);
    }

    function getWaveOffset(index, phaseShift) {
        return Math.sin(electricPhase + index * 1.3 + phaseShift) * 9.5;
    }

    // Helper for Bluetooth device icons based on name/class
    function getBtDeviceIcon(name) {
        let n = (name || "").toLowerCase();
        if (n.includes("tune") || n.includes("headset") || n.includes("wh-") || n.includes("airpod") || n.includes("buds") || n.includes("freebuds")) return "󰋋";
        if (n.includes("speaker") || n.includes("soundbar") || n.includes("jbl") || n.includes("boom")) return "󰓃";
        if (n.includes("phone") || n.includes("galaxy") || n.includes("pixel") || n.includes("iphone")) return "󰄡";
        if (n.includes("mouse") || n.includes("keyboard") || n.includes("keychron") || n.includes("logi")) return "󰍽";
        if (n.includes("controller") || n.includes("gamepad") || n.includes("xbox") || n.includes("dualsense")) return "󰊴";
        return "󰂯";
    }

    // =========================================================
    // 1. RADIAL SATELLITE CANVAS
    // =========================================================
    Item {
        id: radialCanvas
        anchors.fill: parent
        anchors.bottomMargin: 60

        // Pulsing Soft Glowing Halo Ring behind Planetary Hub
        Rectangle {
            id: pulseHalo
            x: hubCenterCircle.x + (hubCenterCircle.width - width) / 2
            y: hubCenterCircle.y + (hubCenterCircle.height - height) / 2
            width: 142
            height: 142
            radius: width / 2
            color: "transparent"
            border.color: networkPageRoot.themeColor
            border.width: 1.5
            opacity: 0.0
            z: 1

            SequentialAnimation {
                running: networkPageRoot.visible && (networkPageRoot.isWifi ? (rootPill && rootPill.wifiConnected) : (rootPill && rootPill.btConnected))
                loops: Animation.Infinite
                ParallelAnimation {
                    NumberAnimation { target: pulseHalo; property: "width"; from: 134; to: 195; duration: 2400; easing.type: Easing.OutQuad }
                    NumberAnimation { target: pulseHalo; property: "height"; from: 134; to: 195; duration: 2400; easing.type: Easing.OutQuad }
                    NumberAnimation { target: pulseHalo; property: "radius"; from: 67; to: 97.5; duration: 2400; easing.type: Easing.OutQuad }
                    SequentialAnimation {
                        NumberAnimation { target: pulseHalo; property: "opacity"; from: 0.0; to: 0.45; duration: 600 }
                        NumberAnimation { target: pulseHalo; property: "opacity"; from: 0.45; to: 0.0; duration: 1800 }
                    }
                }
                PauseAnimation { duration: 400 }
            }
        }

        // Planetary Outer Eclipse Halo
        Rectangle {
            x: hubCenterCircle.x - 14
            y: hubCenterCircle.y - 14
            width: hubCenterCircle.width + 28
            height: hubCenterCircle.height + 28
            radius: width / 2
            color: "#16161e"
            opacity: 0.90
            z: 1
        }

        // =========================================================
        // DISTINCT ELECTRIC STRINGS & LIVING CONNECTIONS
        // =========================================================
        Shape {
            anchors.fill: parent
            z: 2
            layer.enabled: networkPageRoot.visible
            layer.samples: 4

            // --- Wire 1: Top Badge (Scan) ---
            ShapePath {
                strokeColor: "#7dcfff"
                strokeWidth: 1.8
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                startX: badgeScan.x + (badgeScan.width / 2)
                startY: badgeScan.y + badgeScan.height
                PathCubic {
                    control1X: badgeScan.x + (badgeScan.width / 2) + getWaveOffset(1, 0.0)
                    control1Y: badgeScan.y + badgeScan.height + 15
                    control2X: getHubRimX(badgeScan.x + (badgeScan.width / 2), badgeScan.y + badgeScan.height) - getWaveOffset(1, 1.5)
                    control2Y: getHubRimY(badgeScan.x + (badgeScan.width / 2), badgeScan.y + badgeScan.height) - 14
                    x: getHubRimX(badgeScan.x + (badgeScan.width / 2), badgeScan.y + badgeScan.height)
                    y: getHubRimY(badgeScan.x + (badgeScan.width / 2), badgeScan.y + badgeScan.height)
                }
            }

            // --- Wire 2: Top-Left Badge (Unpair / Freq) ---
            ShapePath {
                strokeColor: "#7dcfff"
                strokeWidth: 1.8
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                startX: badgeTopLeft.x + badgeTopLeft.width
                startY: badgeTopLeft.y + (badgeTopLeft.height / 2)
                PathCubic {
                    control1X: badgeTopLeft.x + badgeTopLeft.width + 16
                    control1Y: badgeTopLeft.y + (badgeTopLeft.height / 2) + getWaveOffset(2, 0.5)
                    control2X: getHubRimX(badgeTopLeft.x + badgeTopLeft.width, badgeTopLeft.y + (badgeTopLeft.height / 2)) - 14
                    control2Y: getHubRimY(badgeTopLeft.x + badgeTopLeft.width, badgeTopLeft.y + (badgeTopLeft.height / 2)) - getWaveOffset(2, 2.0)
                    x: getHubRimX(badgeTopLeft.x + badgeTopLeft.width, badgeTopLeft.y + (badgeTopLeft.height / 2))
                    y: getHubRimY(badgeTopLeft.x + badgeTopLeft.width, badgeTopLeft.y + (badgeTopLeft.height / 2))
                }
            }
            ShapePath {
                strokeColor: "#bb9af7"
                strokeWidth: 1.4
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                startX: badgeTopLeft.x + badgeTopLeft.width
                startY: badgeTopLeft.y + (badgeTopLeft.height / 2) + 3
                PathCubic {
                    control1X: badgeTopLeft.x + badgeTopLeft.width + 12
                    control1Y: badgeTopLeft.y + (badgeTopLeft.height / 2) + getWaveOffset(2, 1.2)
                    control2X: getHubRimX(badgeTopLeft.x + badgeTopLeft.width, badgeTopLeft.y + (badgeTopLeft.height / 2)) - 16
                    control2Y: getHubRimY(badgeTopLeft.x + badgeTopLeft.width, badgeTopLeft.y + (badgeTopLeft.height / 2)) - getWaveOffset(2, 2.8)
                    x: getHubRimX(badgeTopLeft.x + badgeTopLeft.width, badgeTopLeft.y + (badgeTopLeft.height / 2))
                    y: getHubRimY(badgeTopLeft.x + badgeTopLeft.width, badgeTopLeft.y + (badgeTopLeft.height / 2)) + 3
                }
            }

            // --- Wire 3: Bottom-Left Badge (MAC / IP) ---
            ShapePath {
                strokeColor: "#7dcfff"
                strokeWidth: 1.8
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                startX: badgeBottomLeft.x + badgeBottomLeft.width
                startY: badgeBottomLeft.y + (badgeBottomLeft.height / 2)
                PathCubic {
                    control1X: badgeBottomLeft.x + badgeBottomLeft.width + 18
                    control1Y: badgeBottomLeft.y + (badgeBottomLeft.height / 2) - getWaveOffset(3, 0.4)
                    control2X: getHubRimX(badgeBottomLeft.x + badgeBottomLeft.width, badgeBottomLeft.y + (badgeBottomLeft.height / 2)) - 14
                    control2Y: getHubRimY(badgeBottomLeft.x + badgeBottomLeft.width, badgeBottomLeft.y + (badgeBottomLeft.height / 2)) + getWaveOffset(3, 1.8)
                    x: getHubRimX(badgeBottomLeft.x + badgeBottomLeft.width, badgeBottomLeft.y + (badgeBottomLeft.height / 2))
                    y: getHubRimY(badgeBottomLeft.x + badgeBottomLeft.width, badgeBottomLeft.y + (badgeBottomLeft.height / 2))
                }
            }
            ShapePath {
                strokeColor: "#bb9af7"
                strokeWidth: 1.4
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                startX: badgeBottomLeft.x + badgeBottomLeft.width
                startY: badgeBottomLeft.y + (badgeBottomLeft.height / 2) + 3
                PathCubic {
                    control1X: badgeBottomLeft.x + badgeBottomLeft.width + 14
                    control1Y: badgeBottomLeft.y + (badgeBottomLeft.height / 2) - getWaveOffset(3, 1.0)
                    control2X: getHubRimX(badgeBottomLeft.x + badgeBottomLeft.width, badgeBottomLeft.y + (badgeBottomLeft.height / 2)) - 12
                    control2Y: getHubRimY(badgeBottomLeft.x + badgeBottomLeft.width, badgeBottomLeft.y + (badgeBottomLeft.height / 2)) + getWaveOffset(3, 2.4)
                    x: getHubRimX(badgeBottomLeft.x + badgeBottomLeft.width, badgeBottomLeft.y + (badgeBottomLeft.height / 2))
                    y: getHubRimY(badgeBottomLeft.x + badgeBottomLeft.width, badgeBottomLeft.y + (badgeBottomLeft.height / 2)) + 3
                }
            }

            // --- Wire 4: Bottom Badge (Profile / Security) ---
            ShapePath {
                strokeColor: "#7dcfff"
                strokeWidth: 1.8
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                startX: badgeBottom.x + 36
                startY: badgeBottom.y
                PathCubic {
                    control1X: badgeBottom.x + 28 + getWaveOffset(4, 0.0)
                    control1Y: badgeBottom.y - 12
                    control2X: getHubRimX(badgeBottom.x + 36, badgeBottom.y) + getWaveOffset(4, 1.5)
                    control2Y: getHubRimY(badgeBottom.x + 36, badgeBottom.y) + 12
                    x: getHubRimX(badgeBottom.x + 36, badgeBottom.y)
                    y: getHubRimY(badgeBottom.x + 36, badgeBottom.y)
                }
            }
            ShapePath {
                strokeColor: "#bb9af7"
                strokeWidth: 1.4
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                startX: badgeBottom.x + 34
                startY: badgeBottom.y
                PathCubic {
                    control1X: badgeBottom.x + 22 + getWaveOffset(4, 0.8)
                    control1Y: badgeBottom.y - 10
                    control2X: getHubRimX(badgeBottom.x + 36, badgeBottom.y) - 6
                    control2Y: getHubRimY(badgeBottom.x + 36, badgeBottom.y) + 10
                    x: getHubRimX(badgeBottom.x + 36, badgeBottom.y) - 4
                    y: getHubRimY(badgeBottom.x + 36, badgeBottom.y)
                }
            }

            // --- Wire 5: Right Badge (Battery / Signal) ---
            ShapePath {
                strokeColor: "#7dcfff"
                strokeWidth: 1.8
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                startX: badgeRight.x
                startY: badgeRight.y + (badgeRight.height / 2)
                PathCubic {
                    control1X: badgeRight.x - 16
                    control1Y: badgeRight.y + (badgeRight.height / 2) + getWaveOffset(5, 0.0)
                    control2X: getHubRimX(badgeRight.x, badgeRight.y + (badgeRight.height / 2)) + 12
                    control2Y: getHubRimY(badgeRight.x, badgeRight.y + (badgeRight.height / 2)) - getWaveOffset(5, 1.6)
                    x: getHubRimX(badgeRight.x, badgeRight.y + (badgeRight.height / 2))
                    y: getHubRimY(badgeRight.x, badgeRight.y + (badgeRight.height / 2))
                }
            }
            ShapePath {
                strokeColor: "#bb9af7"
                strokeWidth: 1.4
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                startX: badgeRight.x
                startY: badgeRight.y + (badgeRight.height / 2) + 3
                PathCubic {
                    control1X: badgeRight.x - 12
                    control1Y: badgeRight.y + (badgeRight.height / 2) + getWaveOffset(5, 0.8)
                    control2X: getHubRimX(badgeRight.x, badgeRight.y + (badgeRight.height / 2)) + 10
                    control2Y: getHubRimY(badgeRight.x, badgeRight.y + (badgeRight.height / 2)) + 4
                    x: getHubRimX(badgeRight.x, badgeRight.y + (badgeRight.height / 2))
                    y: getHubRimY(badgeRight.x, badgeRight.y + (badgeRight.height / 2)) + 3
                }
            }
        }

        // =========================================================
        // CENTRAL PLANETARY HUB
        // =========================================================
        Rectangle {
            id: hubCenterCircle
            x: (parent.width - width) / 2
            y: 75
            width: 124
            height: 124
            radius: width / 2
            z: 5
            color: (rootPill && (networkPageRoot.isWifi ? rootPill.wifiConnected : rootPill.btConnected)) ? networkPageRoot.themeColor : ((rootPill && (networkPageRoot.isWifi ? rootPill.wifiEnabled : rootPill.btEnabled)) ? "#1f2335" : "#16161e")

            Behavior on color { ColorAnimation { duration: 200 } }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (!rootPill) return;
                    if (networkPageRoot.isWifi) {
                        rootPill.toggleWifiPower();
                    } else {
                        rootPill.toggleBtPower();
                    }
                }
            }

            Column {
                anchors.centerIn: parent
                spacing: 4
                width: parent.width - 24

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: {
                        if (networkPageRoot.isWifi) return "󰖩";
                        return (rootPill && rootPill.btConnected) ? networkPageRoot.getBtDeviceIcon(rootPill.btDeviceName) : "󰂯";
                    }
                    font.pixelSize: 26
                    font.family: "JetBrains Mono"
                    color: (rootPill && (networkPageRoot.isWifi ? rootPill.wifiConnected : rootPill.btConnected)) ? "#000000" : networkPageRoot.themeColor
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: {
                        if (!rootPill) return "";
                        if (networkPageRoot.isWifi) {
                            return rootPill.wifiConnected ? rootPill.wifiSsid : (rootPill.wifiEnabled ? "No Connection" : "Wi-Fi Off");
                        } else {
                            return rootPill.btConnected ? rootPill.btDeviceName : (rootPill.btEnabled ? "Ready" : "BT Off");
                        }
                    }
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.family: "JetBrains Mono"
                    color: (rootPill && (networkPageRoot.isWifi ? rootPill.wifiConnected : rootPill.btConnected)) ? "#000000" : "#c0caf5"
                    elide: Text.ElideRight
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: {
                        if (!rootPill) return "";
                        if (networkPageRoot.isWifi) {
                            return rootPill.wifiConnected ? "Connected" : (rootPill.wifiEnabled ? "Tap to Disable" : "Tap to Enable");
                        } else {
                            return rootPill.btConnected ? "Connected" : (rootPill.btEnabled ? "Tap to Disable" : "Tap to Enable");
                        }
                    }
                    font.pixelSize: 9
                    font.family: "JetBrains Mono"
                    color: (rootPill && (networkPageRoot.isWifi ? rootPill.wifiConnected : rootPill.btConnected)) ? "#16161e" : "#565f89"
                }
            }
        }

        // =========================================================
        // ORBITING SATELLITE 1: TOP (SCAN)
        // =========================================================
        Rectangle {
            id: badgeScan
            x: networkPageRoot.getOrbitX(-Math.PI / 2 + 0.35, 114) - width / 2
            y: networkPageRoot.getOrbitY(-Math.PI / 2 + 0.35, 114) - height / 2
            width: 96
            height: 32
            radius: 9
            color: networkPageRoot.showScanOverlay ? networkPageRoot.themeColor : (scanMouseArea.containsMouse ? "#1f2335" : networkPageRoot.darkSurface)
            border.color: networkPageRoot.borderColor
            border.width: 1
            z: 6

            Row {
                anchors.centerIn: parent
                spacing: 6
                Text {
                    text: (rootPill && rootPill.isScanningNetwork) ? "󰑮" : (networkPageRoot.showScanOverlay ? "󰅖" : "")
                    font.pixelSize: 11
                    font.family: "JetBrains Mono"
                    color: networkPageRoot.showScanOverlay ? "#000000" : networkPageRoot.themeColor

                    RotationAnimation on rotation {
                        running: rootPill && rootPill.isScanningNetwork
                        from: 0; to: 360; duration: 800; loops: Animation.Infinite
                    }
                }
                Text {
                    text: networkPageRoot.showScanOverlay ? "Close" : "Scan"
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    font.family: "JetBrains Mono"
                    color: networkPageRoot.showScanOverlay ? "#000000" : "#c0caf5"
                }
            }

            MouseArea {
                id: scanMouseArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    networkPageRoot.showScanOverlay = !networkPageRoot.showScanOverlay;
                    if (networkPageRoot.showScanOverlay && rootPill) rootPill.triggerNetworkScan();
                }
            }
        }

        // =========================================================
        // ORBITING SATELLITE 2: TOP-LEFT (UNPAIR / FREQ)
        // =========================================================
        Rectangle {
            id: badgeTopLeft
            x: networkPageRoot.getOrbitX(-Math.PI * 0.82, 134) - width / 2
            y: networkPageRoot.getOrbitY(-Math.PI * 0.82, 110) - height / 2
            width: 86
            height: 32
            radius: 9
            color: topLeftMouse.containsMouse ? "#1f2335" : networkPageRoot.darkSurface
            border.color: networkPageRoot.borderColor
            border.width: 1
            z: 6

            Row {
                anchors.centerIn: parent
                spacing: 6
                Text {
                    text: networkPageRoot.isWifi ? "󱛃" : ""
                    font.pixelSize: 11
                    font.family: "JetBrains Mono"
                    color: networkPageRoot.isWifi ? "#ffc777" : "#f7768e"
                }
                Text {
                    text: {
                        if (!rootPill) return "";
                        if (networkPageRoot.isWifi) {
                            return rootPill.wifiConnected ? rootPill.wifiFreq : "Off";
                        } else {
                            return (rootPill.btConnected && rootPill.btDeviceMac) ? "Unpair" : "Ready";
                        }
                    }
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    font.family: "JetBrains Mono"
                    color: "#c0caf5"
                }
            }

            MouseArea {
                id: topLeftMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (!rootPill) return;
                    if (!networkPageRoot.isWifi && rootPill.btConnected && rootPill.btDeviceMac) {
                        rootPill.unpairBt(rootPill.btDeviceMac);
                    }
                }
            }
        }

        // =========================================================
        // ORBITING SATELLITE 3: BOTTOM-LEFT (MAC / IP)
        // =========================================================
        Rectangle {
            id: badgeBottomLeft
            x: networkPageRoot.getOrbitX(Math.PI * 0.88, 142) - width / 2
            y: networkPageRoot.getOrbitY(Math.PI * 0.88, 98) - height / 2
            width: 120
            height: 32
            radius: 9
            color: bottomLeftMouse.containsMouse ? "#1f2335" : networkPageRoot.darkSurface
            border.color: networkPageRoot.borderColor
            border.width: 1
            z: 6

            Row {
                anchors.centerIn: parent
                spacing: 6
                Text {
                    text: ""
                    font.pixelSize: 11
                    font.family: "JetBrains Mono"
                    color: networkPageRoot.themeColor
                }
                Text {
                    text: {
                        if (!rootPill) return "";
                        if (networkPageRoot.isWifi) {
                            return rootPill.wifiConnected ? rootPill.wifiIp : "No IP";
                        } else {
                            return rootPill.btConnected ? rootPill.btDeviceMac : (rootPill.btEnabled ? rootPill.btDeviceMac : "Disabled");
                        }
                    }
                    font.pixelSize: 10
                    font.family: "JetBrains Mono"
                    color: "#c0caf5"
                    elide: Text.ElideRight
                    Layout.maximumWidth: 88
                }
            }

            MouseArea {
                id: bottomLeftMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (!rootPill) return;
                    let target = networkPageRoot.isWifi ? rootPill.wifiIp : rootPill.btDeviceMac;
                    if (target) rootPill.copyToClipboard(target);
                }
            }
        }

        // =========================================================
        // ORBITING SATELLITE 4: BOTTOM (PROFILE / WPA)
        // =========================================================
        Rectangle {
            id: badgeBottom
            x: networkPageRoot.getOrbitX(Math.PI / 2 + 0.2, 114) - width / 2
            y: networkPageRoot.getOrbitY(Math.PI / 2 + 0.2, 114) - height / 2
            width: 104
            height: 32
            radius: 9
            color: networkPageRoot.darkSurface
            border.color: networkPageRoot.borderColor
            border.width: 1
            z: 6

            Row {
                anchors.centerIn: parent
                spacing: 6
                Text {
                    text: networkPageRoot.isWifi ? "󰌾" : "󰓃"
                    font.pixelSize: 11
                    font.family: "JetBrains Mono"
                    color: "#9ece6a"
                }
                Text {
                    text: {
                        if (!rootPill) return "";
                        if (networkPageRoot.isWifi) {
                            return rootPill.wifiConnected ? rootPill.wifiSecurity : "None";
                        } else {
                            return rootPill.btConnected ? rootPill.btAudioProfile : (rootPill.btEnabled ? "Pairable" : "Off");
                        }
                    }
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    font.family: "JetBrains Mono"
                    color: "#c0caf5"
                }
            }
        }

        // =========================================================
        // ORBITING SATELLITE 5: RIGHT (BATTERY % / SIGNAL %)
        // =========================================================
        Rectangle {
            id: badgeRight
            x: networkPageRoot.getOrbitX(-0.08, 140) - width / 2
            y: networkPageRoot.getOrbitY(-0.08, 96) - height / 2
            width: 82
            height: 32
            radius: 9
            color: networkPageRoot.darkSurface
            border.color: networkPageRoot.borderColor
            border.width: 1
            z: 6

            Row {
                anchors.centerIn: parent
                spacing: 6
                Text {
                    text: networkPageRoot.isWifi ? "󰖩" : "󰥉"
                    font.pixelSize: 12
                    font.family: "JetBrains Mono"
                    color: networkPageRoot.themeColor
                }
                Text {
                    text: {
                        if (!rootPill) return "";
                        if (networkPageRoot.isWifi) {
                            return rootPill.wifiConnected ? (rootPill.wifiSignalPercent + "%") : "0%";
                        } else {
                            return (rootPill.btConnected && rootPill.btBatteryLevel >= 0) ? (rootPill.btBatteryLevel + "%") : (rootPill.btEnabled ? "Active" : "Off");
                        }
                    }
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    font.family: "JetBrains Mono"
                    color: "#c0caf5"
                }
            }
        }

        // =========================================================
        // FULL-SURFACE NETWORK / BLUETOOTH POLISHED SCAN DRAWER
        // =========================================================
        Rectangle {
            id: scanDrawer
            anchors.fill: parent
            anchors.margins: 10
            radius: 18
            color: "#08090d"
            border.color: networkPageRoot.themeColor
            border.width: 1.2
            z: 25
            clip: true

            // Fluid modal appearance animation
            visible: opacity > 0.01
            opacity: networkPageRoot.showScanOverlay ? 1.0 : 0.0
            scale: networkPageRoot.showScanOverlay ? 1.0 : 0.94
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutQuad } }
            Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack; easing.overshoot: 1.05 } }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                // Header & Action Bar
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        width: 28
                        height: 28
                        radius: 14
                        color: "#16161e"
                        border.color: networkPageRoot.borderColor

                        Text {
                            anchors.centerIn: parent
                            text: networkPageRoot.isWifi ? "󰖩" : "󰂯"
                            font.pixelSize: 13
                            color: networkPageRoot.themeColor
                        }
                    }

                    Column {
                        Layout.fillWidth: true
                        spacing: 1

                        Text {
                            text: networkPageRoot.isWifi ? "Available Wi-Fi Networks" : "Discovered Bluetooth Devices"
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            font.family: "JetBrains Mono"
                            color: "#ffffff"
                        }
                        Text {
                            text: {
                                let count = networkPageRoot.isWifi
                                    ? (rootPill ? rootPill.scannedWifiList.length : 0)
                                    : (rootPill ? rootPill.scannedBtList.length : 0);
                                return (rootPill && rootPill.isScanningNetwork)
                                    ? "Scanning spectrum..."
                                    : (count + " targets detected");
                            }
                            font.pixelSize: 9
                            font.family: "JetBrains Mono"
                            color: (rootPill && rootPill.isScanningNetwork) ? networkPageRoot.themeColor : "#565f89"
                        }
                    }

                    // Refresh Button
                    Rectangle {
                        width: 28
                        height: 28
                        radius: 8
                        color: refreshMouseArea.containsMouse ? "#1f2335" : "#16161e"
                        border.color: networkPageRoot.borderColor

                        Text {
                            anchors.centerIn: parent
                            text: "󰑮"
                            font.pixelSize: 12
                            color: (rootPill && rootPill.isScanningNetwork) ? networkPageRoot.themeColor : "#c0caf5"

                            RotationAnimation on rotation {
                                running: rootPill && rootPill.isScanningNetwork
                                from: 0; to: 360; duration: 750; loops: Animation.Infinite
                            }
                        }

                        MouseArea {
                            id: refreshMouseArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (rootPill) rootPill.triggerNetworkScan()
                        }
                    }

                    // Close Button
                    Rectangle {
                        width: 28
                        height: 28
                        radius: 8
                        color: closeMouseArea.containsMouse ? "#f7768e" : "#16161e"
                        border.color: networkPageRoot.borderColor

                        Text {
                            anchors.centerIn: parent
                            text: "󰅖"
                            font.pixelSize: 11
                            color: closeMouseArea.containsMouse ? "#000000" : "#c0caf5"
                        }

                        MouseArea {
                            id: closeMouseArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: networkPageRoot.showScanOverlay = false
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: "#1a1b26"
                }

                // Device List View
                ListView {
                    id: scanListView
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 6
                    model: networkPageRoot.isWifi ? (rootPill ? rootPill.scannedWifiList : []) : (rootPill ? rootPill.scannedBtList : [])

                    delegate: Rectangle {
                        width: ListView.view.width
                        height: 42
                        radius: 10
                        color: modelData.active ? "#1f2335" : (itemMouseArea.containsMouse ? "#16161e" : "#0f1015")
                        border.color: modelData.active ? networkPageRoot.themeColor : (itemMouseArea.containsMouse ? "#24283b" : "transparent")
                        border.width: 1

                        Behavior on color { ColorAnimation { duration: 120 } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10

                            // Leading status icon / device class
                            Rectangle {
                                width: 24
                                height: 24
                                radius: 12
                                color: modelData.active ? networkPageRoot.themeColor : "#16161e"

                                Text {
                                    anchors.centerIn: parent
                                    text: {
                                        if (networkPageRoot.isWifi) {
                                            return modelData.active ? "󰖩" : "󱚵";
                                        } else {
                                            return modelData.active ? "󰂱" : networkPageRoot.getBtDeviceIcon(modelData.name);
                                        }
                                    }
                                    font.pixelSize: 12
                                    color: modelData.active ? "#000000" : "#565f89"
                                }
                            }

                            // Device & Network Metadata
                            Column {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    width: parent.width
                                    text: networkPageRoot.isWifi ? modelData.ssid : modelData.name
                                    font.pixelSize: 11
                                    font.weight: modelData.active ? Font.Bold : Font.DemiBold
                                    font.family: "JetBrains Mono"
                                    color: modelData.active ? "#ffffff" : "#c0caf5"
                                    elide: Text.ElideRight
                                }

                                Row {
                                    spacing: 8
                                    Text {
                                        text: networkPageRoot.isWifi ? (modelData.security || "Open") : modelData.mac
                                        font.pixelSize: 9
                                        font.family: "JetBrains Mono"
                                        color: "#565f89"
                                    }
                                    Text {
                                        visible: !networkPageRoot.isWifi && modelData.paired
                                        text: "• Paired"
                                        font.pixelSize: 9
                                        font.family: "JetBrains Mono"
                                        color: "#7aa2f7"
                                    }
                                }
                            }

                            // Action Tag / Connect Button
                            Rectangle {
                                width: networkPageRoot.isWifi ? 46 : 74
                                height: 24
                                radius: 6
                                color: {
                                    if (networkPageRoot.isWifi) {
                                        return modelData.active ? "#7aa2f7" : "#16161e";
                                    } else {
                                        return modelData.active ? "#f7768e" : (modelData.paired ? "#7aa2f7" : "#bb9af7");
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: {
                                        if (networkPageRoot.isWifi) {
                                            return modelData.active ? "ACTIVE" : (modelData.signal + "%");
                                        } else {
                                            return modelData.active ? "Disconnect" : (modelData.paired ? "Connect" : "Pair");
                                        }
                                    }
                                    font.pixelSize: 9
                                    font.weight: Font.Bold
                                    font.family: "JetBrains Mono"
                                    color: (networkPageRoot.isWifi && !modelData.active) ? "#565f89" : "#000000"
                                }
                            }
                        }

                        MouseArea {
                            id: itemMouseArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!rootPill) return;
                                if (networkPageRoot.isWifi) {
                                    rootPill.connectWifi(modelData.ssid);
                                    networkPageRoot.showScanOverlay = false;
                                } else {
                                    if (modelData.active) {
                                        rootPill.disconnectBt(modelData.mac);
                                    } else {
                                        rootPill.connectBt(modelData.mac);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // =========================================================
    // 2. BOTTOM TOGGLE CONTROLLER & DEDICATED RADIO POWER SWITCHES
    // =========================================================
    RowLayout {
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width - 24
        spacing: 8
        z: 100

        // View Tab Switcher (Wi-Fi vs Bluetooth View)
        Rectangle {
            id: modeSwitcherPill
            Layout.fillWidth: true
            height: 38
            radius: 11
            color: networkPageRoot.darkSurface
            border.color: networkPageRoot.borderColor
            border.width: 1

            readonly property real maxX: (width - 4) / 2
            property real handleX: networkPageRoot.activeTab === 0 ? 2 : (2 + maxX)
            property bool isDragging: false

            onHandleXChanged: {
                if (!isDragging) return;
                let ratio = (handleX - 2) / maxX;
                if (ratio < 0.35 && networkPageRoot.activeTab !== 0) {
                    networkPageRoot.setTab(0);
                } else if (ratio > 0.65 && networkPageRoot.activeTab !== 1) {
                    networkPageRoot.setTab(1);
                }
            }

            // Sliding Active Indicator
            Rectangle {
                id: slidingIndicator
                x: modeSwitcherPill.handleX
                y: 2
                width: modeSwitcherPill.maxX
                height: parent.height - 4
                radius: 9
                color: networkPageRoot.themeColor

                Behavior on x {
                    enabled: !modeSwitcherPill.isDragging
                    NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                }
                Behavior on color {
                    ColorAnimation { duration: 160 }
                }
            }

            Row {
                anchors.fill: parent
                anchors.margins: 2
                z: 1

                // Wi-Fi Tab Label
                Item {
                    width: parent.width / 2
                    height: parent.height
                    Row {
                        anchors.centerIn: parent
                        spacing: 6
                        Text {
                            text: "󰖩"
                            font.pixelSize: 13
                            font.family: "JetBrains Mono"
                            color: networkPageRoot.activeTab === 0 ? "#000000" : "#a9b1d6"
                        }
                        Text {
                            text: "Wi-Fi"
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            font.family: "JetBrains Mono"
                            color: networkPageRoot.activeTab === 0 ? "#000000" : "#a9b1d6"
                        }
                    }
                }

                // Bluetooth Tab Label
                Item {
                    width: parent.width / 2
                    height: parent.height
                    Row {
                        anchors.centerIn: parent
                        spacing: 6
                        Text {
                            text: "󰂯"
                            font.pixelSize: 13
                            font.family: "JetBrains Mono"
                            color: networkPageRoot.activeTab === 1 ? "#000000" : "#a9b1d6"
                        }
                        Text {
                            text: "Bluetooth"
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            font.family: "JetBrains Mono"
                            color: networkPageRoot.activeTab === 1 ? "#000000" : "#a9b1d6"
                        }
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                z: 10
                cursorShape: modeSwitcherPill.isDragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                hoverEnabled: true

                drag.target: slidingIndicator
                drag.axis: Drag.XAxis
                drag.minimumX: 2
                drag.maximumX: 2 + modeSwitcherPill.maxX

                onPressed: modeSwitcherPill.isDragging = true
                onPositionChanged: if (modeSwitcherPill.isDragging) modeSwitcherPill.handleX = slidingIndicator.x
                onReleased: {
                    modeSwitcherPill.isDragging = false;
                    let midPoint = modeSwitcherPill.width / 2;
                    if (slidingIndicator.x + (slidingIndicator.width / 2) < midPoint) {
                        networkPageRoot.setTab(0);
                        modeSwitcherPill.handleX = 2;
                    } else {
                        networkPageRoot.setTab(1);
                        modeSwitcherPill.handleX = 2 + modeSwitcherPill.maxX;
                    }
                }
                onClicked: (mouse) => {
                    let midPoint = modeSwitcherPill.width / 2;
                    if (mouse.x < midPoint) {
                        networkPageRoot.setTab(0);
                        modeSwitcherPill.handleX = 2;
                    } else {
                        networkPageRoot.setTab(1);
                        modeSwitcherPill.handleX = 2 + modeSwitcherPill.maxX;
                    }
                }
            }
        }

        // Dedicated Wi-Fi Power Module
        Rectangle {
            height: 38
            width: 72
            radius: 11
            color: networkPageRoot.darkSurface
            border.color: (rootPill && rootPill.wifiEnabled) ? "#7aa2f7" : networkPageRoot.borderColor
            border.width: 1

            Behavior on border.color { ColorAnimation { duration: 160 } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 6
                anchors.rightMargin: 6
                spacing: 4

                Text {
                    text: "󰖩"
                    font.pixelSize: 12
                    font.family: "JetBrains Mono"
                    color: (rootPill && rootPill.wifiEnabled) ? "#7aa2f7" : "#565f89"
                }

                FluidToggle {
                    id: wifiToggleSwitch
                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 20
                    checked: rootPill ? rootPill.wifiEnabled : true
                    activeColor: "#7aa2f7"

                    onToggled: {
                        if (rootPill) rootPill.toggleWifiPower();
                    }
                }
            }
        }

        // Dedicated Bluetooth Power Module
        Rectangle {
            height: 38
            width: 72
            radius: 11
            color: networkPageRoot.darkSurface
            border.color: (rootPill && rootPill.btEnabled) ? "#bb9af7" : networkPageRoot.borderColor
            border.width: 1

            Behavior on border.color { ColorAnimation { duration: 160 } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 6
                anchors.rightMargin: 6
                spacing: 4

                Text {
                    text: "󰂯"
                    font.pixelSize: 12
                    font.family: "JetBrains Mono"
                    color: (rootPill && rootPill.btEnabled) ? "#bb9af7" : "#565f89"
                }

                FluidToggle {
                    id: btToggleSwitch
                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 20
                    checked: rootPill ? rootPill.btEnabled : false
                    activeColor: "#bb9af7"

                    onToggled: {
                        if (rootPill) rootPill.toggleBtPower();
                    }
                }
            }
        }
    }
}