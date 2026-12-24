import QtQuick
import QtQuick.Layouts

Item {
    id: calendarRoot
    anchors.fill: parent

    property date currentDate: new Date()
    property date viewDate: new Date()

    readonly property int viewYear: viewDate.getFullYear()
    readonly property int viewMonth: viewDate.getMonth()

    readonly property var monthNames: [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"
    ]
    readonly property var dayHeaders: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

    function changeMonth(delta) {
        let d = new Date(viewYear, viewMonth + delta, 1);
        viewDate = d;
    }

    function resetToToday() {
        viewDate = new Date();
    }

    function daysInMonth(year, month) {
        return new Date(year, month + 1, 0).getDate();
    }

    // Monday-based offset (0 = Monday, 6 = Sunday)
    function startDayOffset(year, month) {
        let firstDay = new Date(year, month, 1).getDay();
        return (firstDay + 6) % 7;
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 10

        // Calendar Header (Month Year + Navigation)
        RowLayout {
            Layout.fillWidth: true

            Text {
                text: calendarRoot.monthNames[calendarRoot.viewMonth] + " " + calendarRoot.viewYear
                font.pixelSize: 15
                font.weight: Font.Bold
                font.family: "JetBrains Mono"
                color: "#ffffff"
                Layout.alignment: Qt.AlignVCenter
            }

            Item { Layout.fillWidth: true }

            // Today jump button
            Rectangle {
                width: 54
                height: 24
                radius: 6
                color: todayMouse.containsMouse ? "#2e3440" : "#1e1e2e"
                border.color: "#45475a"
                border.width: 1

                Text {
                    anchors.centerIn: parent
                    text: "Today"
                    font.pixelSize: 10
                    font.family: "JetBrains Mono"
                    font.weight: Font.DemiBold
                    color: "#89b4fa"
                }

                MouseArea {
                    id: todayMouse
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    onClicked: calendarRoot.resetToToday()
                }
            }

            // Prev Month
            Rectangle {
                width: 24
                height: 24
                radius: 6
                color: prevMonthMouse.containsMouse ? "#2e3440" : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "‹"
                    font.pixelSize: 16
                    font.family: "JetBrains Mono"
                    color: "#cdd6f4"
                }

                MouseArea {
                    id: prevMonthMouse
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    onClicked: calendarRoot.changeMonth(-1)
                }
            }

            // Next Month
            Rectangle {
                width: 24
                height: 24
                radius: 6
                color: nextMonthMouse.containsMouse ? "#2e3440" : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "›"
                    font.pixelSize: 16
                    font.family: "JetBrains Mono"
                    color: "#cdd6f4"
                }

                MouseArea {
                    id: nextMonthMouse
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    onClicked: calendarRoot.changeMonth(1)
                }
            }
        }

        // Days of the Week Header
        Row {
            Layout.fillWidth: true
            spacing: 0

            Repeater {
                model: calendarRoot.dayHeaders

                Item {
                    width: (calendarRoot.width - 28) / 7
                    height: 20

                    Text {
                        anchors.centerIn: parent
                        text: modelData
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.family: "JetBrains Mono"
                        color: "#6c7086"
                    }
                }
            }
        }

        // Days Grid (42 cells: 6 weeks x 7 days)
        Grid {
            id: daysGrid
            Layout.fillWidth: true
            Layout.fillHeight: true
            columns: 7
            rows: 6

            readonly property real cellW: (calendarRoot.width - 28) / 7
            readonly property real cellH: (height) / 6

            readonly property int totalDaysThisMonth: calendarRoot.daysInMonth(calendarRoot.viewYear, calendarRoot.viewMonth)
            readonly property int prevMonthDays: calendarRoot.daysInMonth(calendarRoot.viewYear, calendarRoot.viewMonth - 1)
            readonly property int startOffset: calendarRoot.startDayOffset(calendarRoot.viewYear, calendarRoot.viewMonth)

            Repeater {
                model: 42

                Item {
                    width: daysGrid.cellW
                    height: daysGrid.cellH

                    readonly property int dayNumber: {
                        if (index < daysGrid.startOffset) {
                            return daysGrid.prevMonthDays - (daysGrid.startOffset - index - 1);
                        } else if (index >= daysGrid.startOffset + daysGrid.totalDaysThisMonth) {
                            return index - (daysGrid.startOffset + daysGrid.totalDaysThisMonth) + 1;
                        } else {
                            return index - daysGrid.startOffset + 1;
                        }
                    }

                    readonly property bool isCurrentMonth: index >= daysGrid.startOffset && index < (daysGrid.startOffset + daysGrid.totalDaysThisMonth)
                    readonly property bool isToday: isCurrentMonth 
                        && dayNumber === calendarRoot.currentDate.getDate()
                        && calendarRoot.viewMonth === calendarRoot.currentDate.getMonth()
                        && calendarRoot.viewYear === calendarRoot.currentDate.getFullYear()

                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height) - 4
                        height: width
                        radius: width / 2
                        color: isToday ? "#7aa2f7" : (dayMouse.containsMouse && isCurrentMonth ? "#24283b" : "transparent")
                        border.color: isToday ? "#7aa2f7" : "transparent"
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: dayNumber
                            font.pixelSize: 11
                            font.weight: isToday ? Font.Bold : Font.Normal
                            font.family: "JetBrains Mono"
                            color: isToday ? "#1a1b26" : (isCurrentMonth ? "#c0caf5" : "#414868")
                        }
                    }

                    MouseArea {
                        id: dayMouse
                        anchors.fill: parent
                        hoverEnabled: isCurrentMonth
                    }
                }
            }
        }
    }
}