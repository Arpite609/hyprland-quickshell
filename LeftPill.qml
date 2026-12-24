import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Item {
    id: leftPill

    property bool autoHideMode: false
    property bool isHoverRevealed: false
    property bool isExpanded: activeCard !== "none"
    property string activeCard: "none"
    property bool isHovered: pillMouseArea.containsMouse || wsTrackHover.containsMouse

    readonly property bool isVisuallyHidden: autoHideMode && !isHoverRevealed && !isExpanded

    signal triggerRetreatTimer()
    signal cancelRetreatTimer()

    readonly property real pillWidth: 242
    readonly property real pillHeight: 40

    implicitWidth: Math.max(pillWidth, eventCard.width)
    implicitHeight: pillHeight + (isExpanded ? eventCard.height + 10 : 0)

    // -------------------------------------------------------------
    // HYPRLAND WORKSPACE ENGINE
    // -------------------------------------------------------------
    readonly property var workspacesList: [1, 2, 3, 4, 5]

    readonly property int hyprWsId: {
        try {
            if (Hyprland.focusedWorkspace) return Hyprland.focusedWorkspace.id;
            if (Hyprland.focusedMonitor && Hyprland.focusedMonitor.activeWorkspace) {
                return Hyprland.focusedMonitor.activeWorkspace.id;
            }
        } catch(e) {}
        return currentWsId;
    }

    property int currentWsId: 1

    onHyprWsIdChanged: {
        if (!dragSensor.pressed) {
            currentWsId = hyprWsId;
        }
    }

    // Workaround for Quickshell Process reuse bug: Pool of processes to execute synchronously
    Process { id: p1 }
    Process { id: p2 }
    Process { id: p3 }
    property int procTurn: 0

    function changeWorkspace(target) {
        let n = parseInt(target, 10);
        if (isNaN(n) || n < 1 || n > 5) return;

        leftPill.currentWsId = n;

        // 1. Quickshell native dispatcher
        try {
            Hyprland.dispatch("workspace", n.toString());
        } catch(e1) {
            try {
                Hyprland.dispatch("workspace " + n);
            } catch(e2) {}
        }

        // 2. Direct alternating processes execution (avoids Process reuse dropouts)
        let procs = [p1, p2, p3];
        let p = procs[procTurn % procs.length];
        procTurn++;
        
        p.command = ["hyprctl", "dispatch", "workspace", n.toString()];
        p.running = true;
    }

    // -------------------------------------------------------------
    // DISPLAY METRICS
    // -------------------------------------------------------------
    property string currentMonitorName: Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "eDP-1"
    property string currentResolution: "1920x1080"
    property string currentRefresh: "60Hz"
    property real displayScale: 1.0
    property bool nightLightEnabled: false

    Process {
        id: monitorQueryProc
        running: true
        command: ["sh", "-c", "hyprctl monitors -j 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let data = JSON.parse(this.text);
                    if (data && data.length > 0) {
                        let focused = data.find(m => m.focused) || data[0];
                        leftPill.currentMonitorName = focused.name;
                        leftPill.currentResolution = focused.width + "x" + focused.height;
                        leftPill.currentRefresh = Math.round(focused.refreshRate) + "Hz";
                        leftPill.displayScale = focused.scale;
                    }
                } catch(e) {}
            }
        }
    }

    Process {
        id: genericCmd
    }

    // -------------------------------------------------------------
    // MAIN SURFACE
    // -------------------------------------------------------------
    Rectangle {
        id: pillSurface
        anchors.top: parent.top
        anchors.left: parent.left
        width: leftPill.pillWidth
        height: leftPill.pillHeight
        radius: 20
        color: leftPill.isExpanded ? "#1a1b26" : "#000000"
        border.color: leftPill.isExpanded ? "#7aa2f7" : "transparent"
        border.width: leftPill.isExpanded ? 1.5 : 0
        clip: true
        z: 20

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 8

            // SECTION 1: DISPLAY INFO (LEFT)
            Rectangle {
                Layout.preferredWidth: 68
                Layout.fillHeight: true
                color: "transparent"

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 6

                    Text {
                        text: "󰍹"
                        font.pixelSize: 18
                        color: leftPill.isExpanded ? "#7aa2f7" : "#a9b1d6"
                        verticalAlignment: Text.AlignVCenter
                    }

                    Text {
                        text: leftPill.currentRefresh
                        font.pixelSize: 13
                        font.weight: Font.Bold
                        font.family: "JetBrains Mono Nerd Font, Noto Sans, sans-serif"
                        color: "#c0caf5"
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                MouseArea {
                    id: pillMouseArea
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    onEntered: leftPill.cancelRetreatTimer()
                    onExited: {
                        if (leftPill.autoHideMode && !leftPill.isExpanded)
                            leftPill.triggerRetreatTimer();
                    }
                    onClicked: {
                        leftPill.activeCard = (leftPill.activeCard === "display") ? "none" : "display";
                    }
                }
            }

            // Divider
            Rectangle {
                Layout.preferredWidth: 1.5
                Layout.preferredHeight: 18
                color: "#24283b"
                Layout.alignment: Qt.AlignVCenter
            }

            // SECTION 2: WORKSPACES (INDEPENDENT HIT TARGETS + LIQUID DRAG)
            Item {
                id: wsTrackContainer
                Layout.fillWidth: true
                Layout.fillHeight: true

                readonly property real totalSlots: 5
                readonly property real slotSpacing: 6
                readonly property real slotW: (width - ((totalSlots - 1) * slotSpacing)) / totalSlots
                readonly property real stepSize: slotW + slotSpacing

                MouseArea {
                    id: wsTrackHover
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton
                    onEntered: leftPill.cancelRetreatTimer()
                    onExited: {
                        if (leftPill.autoHideMode && !leftPill.isExpanded)
                            leftPill.triggerRetreatTimer();
                    }
                }

                // 1. Sliding Liquid Capsule
                Rectangle {
                    id: liquidPill
                    anchors.verticalCenter: parent.verticalCenter
                    height: 14
                    radius: 7
                    color: "#7aa2f7"
                    z: 5

                    readonly property real restingX: (leftPill.currentWsId - 1) * wsTrackContainer.stepSize
                    x: dragSensor.pressed ? dragSensor.clampedDragX : restingX
                    width: dragSensor.pressed ? (wsTrackContainer.slotW + 8) : (wsTrackContainer.slotW + 2)

                    Behavior on x {
                        enabled: !dragSensor.pressed
                        NumberAnimation { duration: 200; easing.type: Easing.OutBack; easing.overshoot: 1.15 }
                    }

                    Behavior on width {
                        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                    }
                }

                // 2. Direct Workspace Click Targets & Inactive Dots
                Row {
                    anchors.fill: parent
                    spacing: wsTrackContainer.slotSpacing
                    z: 10

                    Repeater {
                        model: leftPill.workspacesList

                        Item {
                            id: slotItem
                            required property int modelData
                            required property int index

                            width: wsTrackContainer.slotW
                            height: parent.height

                            readonly property bool isSelected: leftPill.currentWsId === modelData
                            readonly property bool isOccupied: {
                                try {
                                    if (Hyprland.workspaces && Hyprland.workspaces.values) {
                                        let ws = Hyprland.workspaces.values.find(w => w.id === modelData);
                                        return ws && ws.windows > 0;
                                    }
                                } catch(e) {}
                                return false;
                            }

                            // Dot representation
                            Rectangle {
                                anchors.centerIn: parent
                                width: slotItem.isSelected ? 0 : (slotItem.isOccupied ? 8 : 6)
                                height: width
                                radius: width / 2
                                color: slotItem.isOccupied ? "#c0caf5" : "#414868"
                                opacity: slotItem.isSelected ? 0.0 : 1.0

                                Behavior on opacity { NumberAnimation { duration: 160 } }
                                Behavior on width { NumberAnimation { duration: 160 } }
                            }

                            // Explicit Mouse Target for Immediate Clicks
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton
                                z: 12
                                onClicked: {
                                    leftPill.changeWorkspace(slotItem.modelData);
                                }
                            }
                        }
                    }
                }

                // 3. Underlying Drag Controller
                MouseArea {
                    id: dragSensor
                    anchors.fill: parent
                    z: 2
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.ArrowCursor
                    preventStealing: true

                    property real clampedDragX: 0

                    onPressed: (mouse) => {
                        let trackX = Math.max(0, Math.min(mouse.x, wsTrackContainer.width));
                        clampedDragX = Math.max(0, Math.min(trackX - (liquidPill.width / 2), wsTrackContainer.width - liquidPill.width));
                    }

                    onPositionChanged: (mouse) => {
                        if (pressed) {
                            let trackX = Math.max(0, Math.min(mouse.x, wsTrackContainer.width));
                            clampedDragX = Math.max(0, Math.min(trackX - (liquidPill.width / 2), wsTrackContainer.width - liquidPill.width));

                            let rawIdx = Math.round(trackX / wsTrackContainer.stepSize);
                            let target = Math.max(1, Math.min(5, rawIdx + 1));
                            if (target !== leftPill.currentWsId) {
                                leftPill.changeWorkspace(target);
                            }
                        }
                    }

                    onReleased: (mouse) => {
                        let trackX = Math.max(0, Math.min(mouse.x, wsTrackContainer.width));
                        let rawIdx = Math.round(trackX / wsTrackContainer.stepSize);
                        let target = Math.max(1, Math.min(5, rawIdx + 1));
                        leftPill.changeWorkspace(target);

                        if (leftPill.autoHideMode && !leftPill.isExpanded) {
                            leftPill.triggerRetreatTimer();
                        }
                    }
                }
            }
        }
    }

    // -------------------------------------------------------------
    // DISPLAY SETTINGS CARD
    // -------------------------------------------------------------
    Rectangle {
        id: eventCard
        anchors.top: pillSurface.bottom
        anchors.topMargin: leftPill.isExpanded ? 10 : 0
        anchors.left: pillSurface.left

        width: leftPill.isExpanded ? 340 : 0
        height: leftPill.isExpanded ? 240 : 0
        radius: 20
        color: "#000000"
        clip: true
        opacity: leftPill.isExpanded ? 1.0 : 0.0
        z: 10

        Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Behavior on height { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 180 } }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12
            visible: eventCard.height > 20

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Display & Layout"
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    color: "#c0caf5"
                }
                Item { Layout.fillWidth: true }
                Rectangle {
                    color: "#1f2335"
                    radius: 6
                    implicitWidth: monTag.implicitWidth + 10
                    implicitHeight: monTag.implicitHeight + 4
                    Text {
                        id: monTag
                        anchors.centerIn: parent
                        text: leftPill.currentMonitorName + " • " + leftPill.currentResolution
                        font.pixelSize: 9
                        font.family: "JetBrains Mono Nerd Font, monospace"
                        color: "#7aa2f7"
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: "#1a1b26" }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                Text {
                    text: "Display Scale (" + Math.round(leftPill.displayScale * 100) + "%)"
                    font.pixelSize: 11
                    color: "#9ece6a"
                }
                RowLayout {
                    spacing: 8
                    Repeater {
                        model: [1.0, 1.25, 1.5, 1.75]
                        Rectangle {
                            required property real modelData
                            implicitWidth: 64
                            implicitHeight: 28
                            radius: 6
                            color: leftPill.displayScale === modelData ? "#7aa2f7" : "#1a1b26"

                            Text {
                                anchors.centerIn: parent
                                text: Math.round(modelData * 100) + "%"
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: leftPill.displayScale === modelData ? "#15161e" : "#c0caf5"
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    leftPill.displayScale = parent.modelData;
                                    genericCmd.command = ["hyprctl", "keyword", "monitor", leftPill.currentMonitorName + ",preferred,auto," + parent.modelData];
                                    genericCmd.running = true;
                                }
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    Layout.fillWidth: true
                    height: 38
                    radius: 10
                    color: leftPill.nightLightEnabled ? "#ff9e64" : "#1f2335"

                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 8
                        Text {
                            text: leftPill.nightLightEnabled ? "󱩌" : "󱩍"
                            font.pixelSize: 14
                            color: leftPill.nightLightEnabled ? "#15161e" : "#c0caf5"
                        }
                        Text {
                            text: "Night Light"
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: leftPill.nightLightEnabled ? "#15161e" : "#c0caf5"
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            leftPill.nightLightEnabled = !leftPill.nightLightEnabled;
                            let cmd = leftPill.nightLightEnabled
                                ? "hyprshade on blue-light-filter 2>/dev/null || gammastep -O 4200 &"
                                : "hyprshade off 2>/dev/null || pkill -9 gammastep 2>/dev/null";
                            genericCmd.command = ["sh", "-c", cmd];
                            genericCmd.running = true;
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 38
                    radius: 10
                    color: "#1f2335"

                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 8
                        Text {
                            text: "󱤪"
                            font.pixelSize: 14
                            color: "#bb9af7"
                        }
                        Text {
                            text: "Reload Sync"
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: "#c0caf5"
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (monitorQueryProc.running) monitorQueryProc.running = false;
                            monitorQueryProc.running = true;
                        }
                    }
                }
            }
        }
    }
}