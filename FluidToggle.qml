import QtQuick

Item {
    id: toggleRoot

    property bool checked: false
    property string activeColor: "#7aa2f7"
    property string inactiveColor: "#24283b"
    property string knobColor: "#ffffff"

    // Bubble Pop Sound Effect (routed through Rust daemon — zero Process per toggle!)
    property string soundFile: "~/Downloads/soundreality-bubble-pop-reverb-424582.mp3"
    property string soundThemeEvent: "button-toggle-on"
    property var backend: (typeof statusManager !== "undefined") ? statusManager : null

    signal toggled(bool newState)

    implicitWidth: 44
    implicitHeight: 24

    function playToggleSound() {
        if (backend && backend.playSound) {
            backend.playSound(toggleRoot.soundFile, toggleRoot.soundThemeEvent);
        }
    }

    function commitState(nextState) {
        if (toggleRoot.checked !== nextState) {
            toggleRoot.checked = nextState;
            playToggleSound();
            toggleRoot.toggled(nextState);
        }
    }

    // ---------------------------------------------------------
    // TRACK BACKGROUND
    // ---------------------------------------------------------
    Rectangle {
        id: track
        anchors.fill: parent
        radius: height / 2
        color: toggleRoot.checked ? toggleRoot.activeColor : toggleRoot.inactiveColor
        border.color: toggleRoot.checked ? Qt.lighter(toggleRoot.activeColor, 1.15) : "#414868"
        border.width: 1.2
        antialiasing: true

        Behavior on color { ColorAnimation { duration: 180 } }
        Behavior on border.color { ColorAnimation { duration: 180 } }
    }

    // ---------------------------------------------------------
    // DRAGGABLE FLUID KNOB
    // ---------------------------------------------------------
    readonly property real knobTravelDistance: width - height
    property real dragFraction: checked ? 1.0 : 0.0

    Behavior on dragFraction {
        id: snapAnim
        enabled: !dragArea.drag.active
        NumberAnimation {
            duration: 260
            easing.type: Easing.OutCubic
        }
    }

    Rectangle {
        id: knob
        y: 2
        height: parent.height - 4
        radius: height / 2
        color: toggleRoot.knobColor
        antialiasing: true

        property real squishFactor: dragArea.drag.active ? 1.25 : 1.0
        Behavior on squishFactor {
            NumberAnimation { duration: 140; easing.type: Easing.OutQuad }
        }

        width: height * squishFactor
        x: 2 + (toggleRoot.dragFraction * (toggleRoot.width - width - 4))

        Rectangle {
            anchors.centerIn: parent
            width: 4
            height: 4
            radius: 2
            color: toggleRoot.checked ? toggleRoot.activeColor : "#565f89"
            Behavior on color { ColorAnimation { duration: 160 } }
        }
    }

    // ---------------------------------------------------------
    // MOUSE DRAG & CLICK CONTROLLER
    // ---------------------------------------------------------
    MouseArea {
        id: dragArea
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        hoverEnabled: true

        drag.target: knob
        drag.axis: Drag.XAxis
        drag.minimumX: 2
        drag.maximumX: toggleRoot.width - knob.width - 2

        property real startPressX: 0
        property bool didDrag: false

        onPressed: (mouse) => {
            startPressX = mouse.x;
            didDrag = false;
        }

        onPositionChanged: (mouse) => {
            if (pressed) {
                let moved = Math.abs(mouse.x - startPressX);
                if (moved > 3) {
                    didDrag = true;
                    let avail = toggleRoot.width - knob.width - 4;
                    if (avail > 0) {
                        let cur = Math.max(0, Math.min(avail, knob.x - 2));
                        toggleRoot.dragFraction = cur / avail;
                    }
                }
            }
        }

        onReleased: {
            if (!didDrag) {
                toggleRoot.commitState(!toggleRoot.checked);
            } else {
                let shouldBeChecked = toggleRoot.dragFraction >= 0.5;
                toggleRoot.commitState(shouldBeChecked);
            }
            toggleRoot.dragFraction = toggleRoot.checked ? 1.0 : 0.0;
        }
    }
}
