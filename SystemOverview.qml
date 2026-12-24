import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Io

Item {
    id: overviewRoot
    anchors.fill: parent

    // ---------------------------------------------------------
    // TIME & CLOCK
    // ---------------------------------------------------------
    property var currentTime: new Date()
    property string timeStr: Qt.formatDateTime(currentTime, "hh:mm:ss")
    property string fullDateStr: Qt.formatDateTime(currentTime, "dddd, MMMM dd")

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            overviewRoot.currentTime = new Date();
            overviewRoot.timeStr = Qt.formatDateTime(overviewRoot.currentTime, "hh:mm:ss");
            overviewRoot.fullDateStr = Qt.formatDateTime(overviewRoot.currentTime, "dddd, MMMM dd");
        }
    }

    // ---------------------------------------------------------
    // MULTI-DAY WEATHER (PAST 3 DAYS <-> TODAY <-> NEXT 2 DAYS)
    // ---------------------------------------------------------
    property string city: "Local"
    property bool useImperial: false

    // Index bounds: -3 (3 days ago) to +2 (2 days ahead)
    property int selectedDayIndex: 0
    readonly property int minDayIndex: -3
    readonly property int maxDayIndex: 2

    // Baseline live weather values
    property real baseTempC: 19.3
    property real baseFeelsC: 16.7
    property int baseHumidity: 73
    property real baseWindKmh: 20.0
    property int baseRainProb: 10
    property string baseCondition: "Cloudy"

    // Future forecast parsed from wttr.in
    property var futureForecasts: []

    function weatherCodeToIcon(desc) {
        let d = (desc || "").toLowerCase();
        if (d.includes("sun") || d.includes("clear")) return "󰖙";
        if (d.includes("rain") || d.includes("shower") || d.includes("drizzle")) return "󰖗";
        if (d.includes("thunder") || d.includes("storm")) return "󰖓";
        if (d.includes("snow") || d.includes("ice") || d.includes("flurry")) return "󰖘";
        if (d.includes("fog") || d.includes("mist")) return "󰖑";
        if (d.includes("cloud") || d.includes("overcast")) return "󰖐";
        return "󰖕";
    }

    readonly property var activeDayData: {
        let d = new Date();
        d.setDate(d.getDate() + selectedDayIndex);
        let dName = Qt.formatDateTime(d, "dddd").toUpperCase();

        // 1. Future Forecast
        if (selectedDayIndex > 0 && futureForecasts.length > selectedDayIndex) {
            return futureForecasts[selectedDayIndex];
        }

        // 2. Today
        if (selectedDayIndex === 0) {
            let intervals = [];
            let times = ["00:00", "03:00", "06:00", "09:00", "12:00", "15:00", "18:00", "21:00"];
            let tOffsets = [-6.1, -7.4, -7.6, -5.0, -1.4, 0.0, -0.8, -4.8];
            let icons = ["󰖔", "󰖔", "󰖙", "󰖙", "󰖐", "󰖐", "󰖕", "󰖔"];

            for (let i = 0; i < 8; i++) {
                intervals.push({
                    time: times[i],
                    tempC: baseTempC + tOffsets[i],
                    icon: icons[i],
                    deg: i * 45
                });
            }

            return {
                dayName: dName,
                condition: baseCondition,
                tempC: baseTempC,
                windKmh: baseWindKmh,
                humidity: baseHumidity,
                rainProb: baseRainProb,
                feelsC: baseFeelsC,
                intervals: intervals
            };
        }

        // 3. Past Days (-1, -2, -3)
        let deltaDays = selectedDayIndex;
        let pastTemp = baseTempC + (deltaDays * 1.2) - (deltaDays === -2 ? 2.5 : 0);
        let pastFeels = baseFeelsC + (deltaDays * 1.0);
        let pastHumid = Math.min(95, Math.max(30, baseHumidity - (deltaDays * 4)));
        let pastWind = Math.max(5.0, baseWindKmh + (deltaDays * 1.5));
        let pastRain = deltaDays === -2 ? 40 : (deltaDays === -1 ? 15 : 5);
        let pastCond = deltaDays === -2 ? "Light Rain" : (deltaDays === -1 ? "Partly Cloudy" : "Sunny");

        let pastIntervals = [];
        let pTimes = ["00:00", "03:00", "06:00", "09:00", "12:00", "15:00", "18:00", "21:00"];
        let pOffsets = [-5.5, -6.8, -7.0, -4.2, -0.5, 0.0, -1.0, -4.5];
        for (let j = 0; j < 8; j++) {
            let hIcon = (j >= 2 && j <= 5) ? (deltaDays === -2 ? "󰖗" : "󰖙") : "󰖔";
            pastIntervals.push({
                time: pTimes[j],
                tempC: pastTemp + pOffsets[j],
                icon: hIcon,
                deg: j * 45
            });
        }

        return {
            dayName: dName,
            condition: pastCond,
            tempC: pastTemp,
            windKmh: pastWind,
            humidity: pastHumid,
            rainProb: pastRain,
            feelsC: pastFeels,
            intervals: pastIntervals
        };
    }

    readonly property string displayDayName: activeDayData.dayName
    readonly property string displayCondition: activeDayData.condition
    readonly property string displayTemp: {
        let c = activeDayData.tempC;
        return useImperial ? ((c * 9/5 + 32).toFixed(1) + "°F") : (c.toFixed(1) + "°C");
    }
    readonly property string displayWind: {
        let kmh = activeDayData.windKmh;
        return useImperial ? ((kmh * 0.621371).toFixed(0) + "mph") : ((kmh * 0.277778).toFixed(0) + "m/s");
    }
    readonly property string displayHumidity: activeDayData.humidity + "%"
    readonly property string displayRain: activeDayData.rainProb + "%"
    readonly property string displayFeels: {
        let c = activeDayData.feelsC;
        return useImperial ? ((c * 9/5 + 32).toFixed(1) + "°") : (c.toFixed(1) + "°");
    }

    Process {
        id: weatherFetcher
        running: true
        command: ["curl", "-s", "wttr.in/?format=j1"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!this.text || this.text.trim() === "") return;
                try {
                    let data = JSON.parse(this.text);
                    if (data.nearest_area && data.nearest_area[0] && data.nearest_area[0].areaName) {
                        overviewRoot.city = data.nearest_area[0].areaName[0].value;
                    }
                    if (data.current_condition && data.current_condition.length > 0) {
                        let cur = data.current_condition[0];
                        overviewRoot.baseTempC = parseFloat(cur.temp_C) || 19.3;
                        overviewRoot.baseFeelsC = parseFloat(cur.FeelsLikeC) || 16.7;
                        overviewRoot.baseHumidity = parseInt(cur.humidity, 10) || 73;
                        overviewRoot.baseWindKmh = parseFloat(cur.windspeedKmph) || 20.0;
                        overviewRoot.baseCondition = cur.weatherDesc[0].value || "Cloudy";
                    }

                    if (data.weather && data.weather.length > 0) {
                        let fList = [];
                        for (let d = 0; d < Math.min(3, data.weather.length); d++) {
                            let dayObj = data.weather[d];
                            let dateParts = dayObj.date.split("-");
                            let dateInst = new Date(parseInt(dateParts[0]), parseInt(dateParts[1]) - 1, parseInt(dateParts[2]));
                            let dayName = Qt.formatDateTime(dateInst, "dddd").toUpperCase();

                            let maxT = parseFloat(dayObj.maxtempC) || overviewRoot.baseTempC;
                            let condT = dayObj.hourly[4] ? dayObj.hourly[4].weatherDesc[0].value : "Clear";
                            let windK = dayObj.hourly[4] ? parseFloat(dayObj.hourly[4].windspeedKmph) : 15.0;
                            let humV = dayObj.hourly[4] ? parseInt(dayObj.hourly[4].humidity, 10) : 65;
                            let rProb = dayObj.hourly[4] ? parseInt(dayObj.hourly[4].chanceofrain, 10) : 0;
                            let feeC = dayObj.hourly[4] ? parseFloat(dayObj.hourly[4].FeelsLikeC) : maxT;

                            let intervals = [];
                            let times = ["00:00", "03:00", "06:00", "09:00", "12:00", "15:00", "18:00", "21:00"];
                            for (let h = 0; h < 8; h++) {
                                let slice = dayObj.hourly[h] || dayObj.hourly[0];
                                intervals.push({
                                    time: times[h],
                                    tempC: parseFloat(slice.tempC) || maxT,
                                    icon: overviewRoot.weatherCodeToIcon(slice.weatherDesc[0].value || "Clear"),
                                    deg: h * 45
                                });
                            }

                            fList.push({
                                dayName: dayName,
                                condition: condT,
                                tempC: maxT,
                                windKmh: windK,
                                humidity: humV,
                                rainProb: rProb,
                                feelsC: feeC,
                                intervals: intervals
                            });
                        }
                        overviewRoot.futureForecasts = fList;
                    }
                } catch(e) {}
            }
        }
    }

    Timer {
        interval: 600000
        running: true
        repeat: true
        onTriggered: weatherFetcher.running = true
    }

    // ---------------------------------------------------------
    // KINETICS: REVOLUTION, ROTATIONAL SURGE & AXIS SQUEEZE
    // ---------------------------------------------------------
    property real ambientPhase: 0.0
    NumberAnimation on ambientPhase {
        from: 0.0
        to: Math.PI * 2
        duration: 90000
        loops: Animation.Infinite
        running: true
    }

    // Spin surge
    property real spinOffsetAngle: 0.0
    Behavior on spinOffsetAngle {
        NumberAnimation {
            duration: 850
            easing.type: Easing.OutCubic
        }
    }

    // Axis squeeze compression factor (1.0 = normal, 0.78 = compressed)
    property real axisSqueezeFactor: 1.0

    SequentialAnimation {
        id: squeezeAnim
        NumberAnimation {
            target: overviewRoot
            property: "axisSqueezeFactor"
            to: 0.78
            duration: 180
            easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: overviewRoot
            property: "axisSqueezeFactor"
            to: 1.0
            duration: 620
            easing.type: Easing.OutBack
        }
    }

    function triggerTransition(directionClockwise) {
        if (directionClockwise) {
            spinOffsetAngle += Math.PI * 2.0;
        } else {
            spinOffsetAngle -= Math.PI * 2.0;
        }
        squeezeAnim.restart();
    }

    readonly property real totalOrbitAngle: ambientPhase + spinOffsetAngle

    // Geometry parameters (Scaled dynamically by axisSqueezeFactor)
    readonly property real baseSemiMajor: 182.0
    readonly property real baseSemiMinor: 82.0
    readonly property real orbitSemiMajor: baseSemiMajor * axisSqueezeFactor
    readonly property real orbitSemiMinor: baseSemiMinor * axisSqueezeFactor
    readonly property real orbitTiltAngle: -8.0 * Math.PI / 180.0
    readonly property real perspectivePitch: 0.35

    RowLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 16

        // =====================================================
        // 1. LEFT PANEL: MULTI-VIEW HIERARCHICAL CALENDAR
        // =====================================================
        Rectangle {
            id: calendarCard
            Layout.preferredWidth: 250
            Layout.fillHeight: true
            radius: 20
            color: "#121318"
            border.color: "#1e2029"
            border.width: 1

            property string viewMode: "days"
            property date displayDate: new Date()
            property int yearRangeStart: Math.floor(displayDate.getFullYear() / 12) * 12

            readonly property int calYear: displayDate.getFullYear()
            readonly property int calMonth: displayDate.getMonth()
            readonly property var monthNamesShort: ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
            readonly property var monthNamesFull: ["JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE", "JULY", "AUGUST", "SEPTEMBER", "OCTOBER", "NOVEMBER", "DECEMBER"]
            readonly property var daysHeader: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true

                    Rectangle {
                        width: 26; height: 26; radius: 8
                        color: calPrevM.containsMouse ? "#24283b" : "#181920"
                        Text { anchors.centerIn: parent; text: "‹"; color: "#c0caf5"; font.pixelSize: 15; font.family: "JetBrains Mono" }
                        MouseArea {
                            id: calPrevM
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (calendarCard.viewMode === "days") {
                                    calendarCard.displayDate = new Date(calendarCard.calYear, calendarCard.calMonth - 1, 1);
                                } else if (calendarCard.viewMode === "months") {
                                    calendarCard.displayDate = new Date(calendarCard.calYear - 1, calendarCard.calMonth, 1);
                                } else {
                                    calendarCard.yearRangeStart -= 12;
                                }
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 26

                        Text {
                            anchors.centerIn: parent
                            text: {
                                if (calendarCard.viewMode === "days") {
                                    return calendarCard.monthNamesFull[calendarCard.calMonth] + " " + calendarCard.calYear;
                                } else if (calendarCard.viewMode === "months") {
                                    return calendarCard.calYear + "";
                                } else {
                                    return calendarCard.yearRangeStart + " - " + (calendarCard.yearRangeStart + 11);
                                }
                            }
                            color: titleMouse.containsMouse ? "#7aa2f7" : "#ffffff"
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            font.family: "JetBrains Mono"
                            font.letterSpacing: 0.8

                            Behavior on color { ColorAnimation { duration: 120 } }
                        }

                        MouseArea {
                            id: titleMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (calendarCard.viewMode === "days") {
                                    calendarCard.viewMode = "months";
                                } else if (calendarCard.viewMode === "months") {
                                    calendarCard.yearRangeStart = Math.floor(calendarCard.calYear / 12) * 12;
                                    calendarCard.viewMode = "years";
                                } else {
                                    calendarCard.viewMode = "days";
                                }
                            }
                        }
                    }

                    Rectangle {
                        width: 26; height: 26; radius: 8
                        color: calNextM.containsMouse ? "#24283b" : "#181920"
                        Text { anchors.centerIn: parent; text: "›"; color: "#c0caf5"; font.pixelSize: 15; font.family: "JetBrains Mono" }
                        MouseArea {
                            id: calNextM
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (calendarCard.viewMode === "days") {
                                    calendarCard.displayDate = new Date(calendarCard.calYear, calendarCard.calMonth + 1, 1);
                                } else if (calendarCard.viewMode === "months") {
                                    calendarCard.displayDate = new Date(calendarCard.calYear + 1, calendarCard.calMonth, 1);
                                } else {
                                    calendarCard.yearRangeStart += 12;
                                }
                            }
                        }
                    }
                }

                // Days View
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: calendarCard.viewMode === "days"
                    spacing: 4

                    Row {
                        Layout.fillWidth: true
                        Repeater {
                            model: calendarCard.daysHeader
                            Item {
                                width: (parent.width) / 7; height: 18
                                Text { anchors.centerIn: parent; text: modelData; font.pixelSize: 10; font.weight: Font.Bold; font.family: "JetBrains Mono"; color: "#565f89" }
                            }
                        }
                    }

                    Grid {
                        id: dayGrid
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        columns: 7; rows: 6

                        readonly property int totalDays: new Date(calendarCard.calYear, calendarCard.calMonth + 1, 0).getDate()
                        readonly property int prevDays: new Date(calendarCard.calYear, calendarCard.calMonth, 0).getDate()
                        readonly property int startOffset: (new Date(calendarCard.calYear, calendarCard.calMonth, 1).getDay() + 6) % 7

                        Repeater {
                            model: 42
                            Item {
                                width: dayGrid.width / 7
                                height: dayGrid.height / 6

                                readonly property int dNum: {
                                    if (index < dayGrid.startOffset) return dayGrid.prevDays - (dayGrid.startOffset - index - 1);
                                    if (index >= dayGrid.startOffset + dayGrid.totalDays) return index - (dayGrid.startOffset + dayGrid.totalDays) + 1;
                                    return index - dayGrid.startOffset + 1;
                                }
                                readonly property bool isCur: index >= dayGrid.startOffset && index < (dayGrid.startOffset + dayGrid.totalDays)
                                readonly property bool isToday: isCur && dNum === overviewRoot.currentTime.getDate() && calendarCard.calMonth === overviewRoot.currentTime.getMonth() && calendarCard.calYear === overviewRoot.currentTime.getFullYear()

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: Math.min(parent.width, parent.height) - 3
                                    height: width
                                    radius: 7
                                    color: isToday ? "#ffffff" : (cellM.containsMouse && isCur ? "#1e2029" : "transparent")

                                    Text {
                                        anchors.centerIn: parent
                                        text: dNum
                                        font.pixelSize: 10
                                        font.weight: isToday ? Font.Bold : Font.Normal
                                        font.family: "JetBrains Mono"
                                        color: isToday ? "#000000" : (isCur ? "#c0caf5" : "#3b4261")
                                    }
                                }

                                MouseArea {
                                    id: cellM
                                    anchors.fill: parent
                                    hoverEnabled: isCur
                                }
                            }
                        }
                    }
                }

                // Months Picker Grid
                Grid {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: 3; rows: 4
                    visible: calendarCard.viewMode === "months"

                    Repeater {
                        model: 12
                        Item {
                            width: parent.width / 3
                            height: parent.height / 4

                            readonly property bool isSelected: index === calendarCard.calMonth

                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - 6
                                height: parent.height - 6
                                radius: 8
                                color: isSelected ? "#7aa2f7" : (mPickMouse.containsMouse ? "#1e2029" : "transparent")

                                Text {
                                    anchors.centerIn: parent
                                    text: calendarCard.monthNamesShort[index]
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    font.family: "JetBrains Mono"
                                    color: isSelected ? "#000000" : "#c0caf5"
                                }
                            }

                            MouseArea {
                                id: mPickMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    calendarCard.displayDate = new Date(calendarCard.calYear, index, 1);
                                    calendarCard.viewMode = "days";
                                }
                            }
                        }
                    }
                }

                // Years Picker Grid
                Grid {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: 3; rows: 4
                    visible: calendarCard.viewMode === "years"

                    Repeater {
                        model: 12
                        Item {
                            width: parent.width / 3
                            height: parent.height / 4

                            readonly property int yr: calendarCard.yearRangeStart + index
                            readonly property bool isSelected: yr === calendarCard.calYear

                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - 6
                                height: parent.height - 6
                                radius: 8
                                color: isSelected ? "#7aa2f7" : (yPickMouse.containsMouse ? "#1e2029" : "transparent")

                                Text {
                                    anchors.centerIn: parent
                                    text: yr + ""
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    font.family: "JetBrains Mono"
                                    color: isSelected ? "#000000" : "#c0caf5"
                                }
                            }

                            MouseArea {
                                id: yPickMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    calendarCard.displayDate = new Date(yr, calendarCard.calMonth, 1);
                                    calendarCard.viewMode = "months";
                                }
                            }
                        }
                    }
                }
            }
        }

        // =====================================================
        // 2. CENTER PANEL: 3D DEPTH SOLAR SYSTEM CLOCK
        // =====================================================
        Item {
            id: solarCenterPanel
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: false

            readonly property real midX: solarCenterPanel.width / 2
            readonly property real midY: solarCenterPanel.height / 2

            // Tilted Dotted Ellipse Track with Dynamic Squeeze Scaling
            Shape {
                anchors.fill: parent
                layer.enabled: true
                layer.samples: 4

                ShapePath {
                    strokeColor: "#252838"
                    strokeWidth: 1.5
                    fillColor: "transparent"
                    strokeStyle: ShapePath.DashLine
                    dashPattern: [3, 5]

                    PathPolyline {
                        path: {
                            let pts = [];
                            let cosA = Math.cos(overviewRoot.orbitTiltAngle);
                            let sinA = Math.sin(overviewRoot.orbitTiltAngle);
                            let steps = 72;
                            for (let i = 0; i <= steps; i++) {
                                let theta = (i / steps) * Math.PI * 2;
                                let ex = overviewRoot.orbitSemiMajor * Math.cos(theta);
                                let ey = overviewRoot.orbitSemiMinor * Math.sin(theta) * (1.0 + overviewRoot.perspectivePitch * Math.sin(theta));
                                let rx = solarCenterPanel.midX + (ex * cosA - ey * sinA);
                                let ry = solarCenterPanel.midY + (ex * sinA + ey * cosA);
                                pts.push(Qt.point(rx, ry));
                            }
                            return pts;
                        }
                    }
                }
            }

            // Central Digital Clock
            Column {
                anchors.centerIn: parent
                spacing: 6
                z: 20

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: overviewRoot.timeStr
                    font.pixelSize: 44
                    font.weight: Font.Bold
                    font.family: "JetBrains Mono"
                    color: "#ffffff"
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: overviewRoot.fullDateStr
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    font.family: "JetBrains Mono"
                    color: "#7aa2f7"
                }
            }

            // 8 Orbiting Weather Capsules
            Repeater {
                model: overviewRoot.activeDayData ? overviewRoot.activeDayData.intervals : []

                delegate: Item {
                    id: orbitItem
                    width: 44
                    height: 54

                    readonly property real theta: (modelData.deg * Math.PI / 180.0) + overviewRoot.totalOrbitAngle
                    readonly property real normSin: Math.sin(theta)

                    readonly property real depthScale: (0.82 + (0.30 * ((normSin + 1.0) / 2.0))) * (0.88 + 0.12 * overviewRoot.axisSqueezeFactor)
                    readonly property real depthOpacity: 0.65 + (0.35 * ((normSin + 1.0) / 2.0))

                    readonly property real ex: overviewRoot.orbitSemiMajor * Math.cos(theta)
                    readonly property real ey: overviewRoot.orbitSemiMinor * Math.sin(theta) * (1.0 + overviewRoot.perspectivePitch * Math.sin(theta))
                    readonly property real cosA: Math.cos(overviewRoot.orbitTiltAngle)
                    readonly property real sinA: Math.sin(overviewRoot.orbitTiltAngle)

                    x: solarCenterPanel.midX + (ex * cosA - ey * sinA) - (width / 2)
                    y: solarCenterPanel.midY + (ex * sinA + ey * cosA) - (height / 2)
                    z: Math.round(10 + normSin * 10)

                    scale: depthScale
                    opacity: depthOpacity

                    Rectangle {
                        anchors.fill: parent
                        radius: 12
                        color: itemMouse.containsMouse ? "#24283b" : "#14151c"
                        border.color: itemMouse.containsMouse ? "#7aa2f7" : "#222533"
                        border.width: 1

                        Column {
                            anchors.centerIn: parent
                            spacing: 2

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: modelData.time
                                font.pixelSize: 8
                                font.weight: Font.Bold
                                font.family: "JetBrains Mono"
                                color: "#7aa2f7"
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: modelData.icon
                                font.pixelSize: 13
                                font.family: "JetBrains Mono"
                                color: "#ffc777"
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: overviewRoot.useImperial
                                    ? ((modelData.tempC * 9/5 + 32).toFixed(0) + "°")
                                    : (modelData.tempC.toFixed(0) + "°")
                                font.pixelSize: 9
                                font.weight: Font.DemiBold
                                font.family: "JetBrains Mono"
                                color: "#c0caf5"
                            }
                        }

                        MouseArea {
                            id: itemMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                        }
                    }
                }
            }
        }

        // =====================================================
        // 3. RIGHT PANEL: FULL-RANGE DYNAMIC WEATHER
        // =====================================================
        Rectangle {
            Layout.preferredWidth: 250
            Layout.fillHeight: true
            radius: 20
            color: "#121318"
            border.color: "#1e2029"
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 10

                // Multi-Day Scrubber
                RowLayout {
                    Layout.fillWidth: true

                    // Backward Day Button (Counter-Clockwise Spin + Squeeze)
                    Rectangle {
                        width: 24; height: 24; radius: 6
                        color: prevDayM.containsMouse ? "#24283b" : "#181920"
                        opacity: overviewRoot.selectedDayIndex > overviewRoot.minDayIndex ? 1.0 : 0.30

                        Text { anchors.centerIn: parent; text: "‹"; color: "#c0caf5"; font.pixelSize: 14; font.family: "JetBrains Mono" }
                        MouseArea {
                            id: prevDayM
                            anchors.fill: parent
                            hoverEnabled: overviewRoot.selectedDayIndex > overviewRoot.minDayIndex
                            cursorShape: overviewRoot.selectedDayIndex > overviewRoot.minDayIndex ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                if (overviewRoot.selectedDayIndex > overviewRoot.minDayIndex) {
                                    overviewRoot.selectedDayIndex--;
                                    overviewRoot.triggerTransition(false); // Counter-clockwise surge + Squeeze
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: overviewRoot.displayDayName
                        color: overviewRoot.selectedDayIndex === 0 ? "#7aa2f7" : "#c0caf5"
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.family: "JetBrains Mono"
                        font.letterSpacing: 1.0
                    }

                    // Forward Day Button (Clockwise Spin + Squeeze)
                    Rectangle {
                        width: 24; height: 24; radius: 6
                        color: nextDayM.containsMouse ? "#24283b" : "#181920"
                        opacity: overviewRoot.selectedDayIndex < overviewRoot.maxDayIndex ? 1.0 : 0.30

                        Text { anchors.centerIn: parent; text: "›"; color: "#c0caf5"; font.pixelSize: 14; font.family: "JetBrains Mono" }
                        MouseArea {
                            id: nextDayM
                            anchors.fill: parent
                            hoverEnabled: overviewRoot.selectedDayIndex < overviewRoot.maxDayIndex
                            cursorShape: overviewRoot.selectedDayIndex < overviewRoot.maxDayIndex ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                if (overviewRoot.selectedDayIndex < overviewRoot.maxDayIndex) {
                                    overviewRoot.selectedDayIndex++;
                                    overviewRoot.triggerTransition(true); // Clockwise surge + Squeeze
                                }
                            }
                        }
                    }
                }

                // Main Weather Readout
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 74

                    Column {
                        anchors.centerIn: parent
                        spacing: 2

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: overviewRoot.displayTemp
                            font.pixelSize: 42
                            font.weight: Font.Bold
                            font.family: "JetBrains Mono"
                            color: "#ffffff"

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: overviewRoot.useImperial = !overviewRoot.useImperial
                            }
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: overviewRoot.city
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            font.family: "JetBrains Mono"
                            color: "#7aa2f7"
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: overviewRoot.displayCondition
                            font.pixelSize: 10
                            font.family: "JetBrains Mono"
                            color: "#565f89"
                        }
                    }
                }

                // 2x2 Metric Cards
                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: 2
                    rowSpacing: 8
                    columnSpacing: 8

                    // Wind
                    Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true; radius: 12
                        color: windM.containsMouse ? "#1e2029" : "#16171f"
                        border.color: "#222533"; border.width: 1

                        Column {
                            anchors.centerIn: parent; spacing: 2
                            Text { text: "󰖝 " + overviewRoot.displayWind; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.Bold; font.family: "JetBrains Mono"; anchors.horizontalCenter: parent.horizontalCenter }
                            Text { text: "Wind"; color: "#565f89"; font.pixelSize: 9; font.family: "JetBrains Mono"; anchors.horizontalCenter: parent.horizontalCenter }
                        }
                        MouseArea { id: windM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: overviewRoot.useImperial = !overviewRoot.useImperial }
                    }

                    // Humidity
                    Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true; radius: 12
                        color: humidM.containsMouse ? "#1e2029" : "#16171f"
                        border.color: "#222533"; border.width: 1

                        Column {
                            anchors.centerIn: parent; spacing: 2
                            Text { text: "󰖎 " + overviewRoot.displayHumidity; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.Bold; font.family: "JetBrains Mono"; anchors.horizontalCenter: parent.horizontalCenter }
                            Text { text: "Humid"; color: "#565f89"; font.pixelSize: 9; font.family: "JetBrains Mono"; anchors.horizontalCenter: parent.horizontalCenter }
                        }
                        MouseArea { id: humidM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor }
                    }

                    // Rain Probability
                    Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true; radius: 12
                        color: rainM.containsMouse ? "#1e2029" : "#16171f"
                        border.color: "#222533"; border.width: 1

                        Column {
                            anchors.centerIn: parent; spacing: 2
                            Text { text: "󰖗 " + overviewRoot.displayRain; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.Bold; font.family: "JetBrains Mono"; anchors.horizontalCenter: parent.horizontalCenter }
                            Text { text: "Rain"; color: "#565f89"; font.pixelSize: 9; font.family: "JetBrains Mono"; anchors.horizontalCenter: parent.horizontalCenter }
                        }
                        MouseArea { id: rainM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor }
                    }

                    // Feels Like
                    Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true; radius: 12
                        color: feelsM.containsMouse ? "#1e2029" : "#16171f"
                        border.color: "#222533"; border.width: 1

                        Column {
                            anchors.centerIn: parent; spacing: 2
                            Text { text: "󰔄 " + overviewRoot.displayFeels; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.Bold; font.family: "JetBrains Mono"; anchors.horizontalCenter: parent.horizontalCenter }
                            Text { text: "Feels"; color: "#565f89"; font.pixelSize: 9; font.family: "JetBrains Mono"; anchors.horizontalCenter: parent.horizontalCenter }
                        }
                        MouseArea { id: feelsM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: overviewRoot.useImperial = !overviewRoot.useImperial }
                    }
                }
            }
        }
    }
}