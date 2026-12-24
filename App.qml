import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

FocusScope {
    id: appPickerRoot

    signal appLaunched()

    property string searchFilter: ""
    property int selectedIndex: 0
    property var filteredList: []

    // 6 columns across the card
    readonly property int columnsCount: 6

    function updateApps() {
        let rawEntries = DesktopEntries.applications.values;
        if (!rawEntries || rawEntries.length === 0) {
            filteredList = [];
            return;
        }

        let query = searchFilter.trim().toLowerCase();
        let matches = [];

        for (let i = 0; i < rawEntries.length; i++) {
            let app = rawEntries[i];
            if (!app || app.noDisplay || !app.name || app.name.trim() === "")
                continue;

            let name = app.name || "";
            let comment = app.comment || "";
            let idStr = app.id || "";

            let matchesQuery = (query === "") 
                || name.toLowerCase().includes(query) 
                || comment.toLowerCase().includes(query) 
                || idStr.toLowerCase().includes(query);

            if (matchesQuery) {
                matches.push({
                    entry: app,
                    name: name,
                    comment: comment,
                    icon: app.icon ? app.icon : "application-x-executable"
                });
            }
        }

        matches.sort((a, b) => a.name.localeCompare(b.name));
        filteredList = matches;

        if (selectedIndex >= filteredList.length) {
            selectedIndex = Math.max(0, filteredList.length - 1);
        }
        if (filteredList.length > 0 && selectedIndex === 0) {
            appGridView.positionViewAtIndex(0, GridView.Beginning);
        }
    }

    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() {
            appPickerRoot.updateApps();
        }
    }

    onSearchFilterChanged: updateApps()
    Component.onCompleted: updateApps()

    function resetAndFocus() {
        searchFilter = "";
        searchField.text = "";
        selectedIndex = 0;
        updateApps();
        searchField.forceActiveFocus();
    }

    function launchCurrent() {
        if (filteredList.length > 0 && selectedIndex >= 0 && selectedIndex < filteredList.length) {
            let item = filteredList[selectedIndex];
            if (item && item.entry) {
                item.entry.execute();
                appPickerRoot.appLaunched();
            }
        }
    }

    // Replace ColumnLayout with an Item having fixed top alignment
    Item {
        anchors.fill: parent
        clip: true

        // Top Search Input Bar
        Rectangle {
            id: searchBarContainer
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 38
            radius: 12
            color: "#16161e"
            border.color: searchField.activeFocus ? "#7aa2f7" : "#24283b"
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 10

                Text {
                    text: "🔍"
                    font.pixelSize: 13
                    opacity: 0.7
                    color: "#ffffff"
                }

                TextInput {
                    id: searchField
                    Layout.fillWidth: true
                    color: "#ffffff"
                    font.pixelSize: 13
                    font.family: "JetBrains Mono"
                    clip: true
                    focus: true
                    selectByMouse: true

                    onTextChanged: {
                        appPickerRoot.searchFilter = text;
                        appPickerRoot.selectedIndex = 0;
                    }

                    Text {
                        anchors.fill: parent
                        text: "Type to search applications..."
                        color: "#565f89"
                        font.pixelSize: 13
                        font.family: "JetBrains Mono"
                        visible: !searchField.text && !searchField.inputMethodComposing
                    }

                    Keys.onRightPressed: (event) => {
                        if (appPickerRoot.selectedIndex < appPickerRoot.filteredList.length - 1) {
                            appPickerRoot.selectedIndex++;
                            appGridView.positionViewAtIndex(appPickerRoot.selectedIndex, GridView.Contain);
                        }
                        event.accepted = true;
                    }

                    Keys.onLeftPressed: (event) => {
                        if (appPickerRoot.selectedIndex > 0) {
                            appPickerRoot.selectedIndex--;
                            appGridView.positionViewAtIndex(appPickerRoot.selectedIndex, GridView.Contain);
                        }
                        event.accepted = true;
                    }

                    Keys.onDownPressed: (event) => {
                        let nextIdx = appPickerRoot.selectedIndex + appPickerRoot.columnsCount;
                        if (nextIdx < appPickerRoot.filteredList.length) {
                            appPickerRoot.selectedIndex = nextIdx;
                            appGridView.positionViewAtIndex(appPickerRoot.selectedIndex, GridView.Contain);
                        }
                        event.accepted = true;
                    }

                    Keys.onUpPressed: (event) => {
                        let prevIdx = appPickerRoot.selectedIndex - appPickerRoot.columnsCount;
                        if (prevIdx >= 0) {
                            appPickerRoot.selectedIndex = prevIdx;
                            appGridView.positionViewAtIndex(appPickerRoot.selectedIndex, GridView.Contain);
                        }
                        event.accepted = true;
                    }

                    Keys.onReturnPressed: (event) => {
                        appPickerRoot.launchCurrent();
                        event.accepted = true;
                    }
                }
            }
        }

        // Status empty placeholder
        Text {
            anchors.centerIn: parent
            visible: appPickerRoot.filteredList.length === 0
            text: appPickerRoot.searchFilter === "" ? "Loading applications..." : "No applications found"
            color: "#565f89"
            font.pixelSize: 13
            font.family: "JetBrains Mono"
        }

        // Applications Grid View anchored cleanly below the search bar
        GridView {
            id: appGridView
            anchors.top: searchBarContainer.bottom
            anchors.topMargin: 12
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            clip: true
            model: appPickerRoot.filteredList
            visible: appPickerRoot.filteredList.length > 0

            cellWidth: width / appPickerRoot.columnsCount
            cellHeight: 96

            delegate: Item {
                width: appGridView.cellWidth
                height: appGridView.cellHeight

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 4
                    radius: 12
                    color: (index === appPickerRoot.selectedIndex || cellMouse.containsMouse) ? "#24283b" : "transparent"
                    border.color: index === appPickerRoot.selectedIndex ? "#7aa2f7" : "transparent"
                    border.width: 1

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 6
                        width: parent.width - 8

                        Item {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 48
                            Layout.preferredHeight: 48

                            Image {
                                id: mainIcon
                                anchors.fill: parent
                                sourceSize.width: 48
                                sourceSize.height: 48
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                smooth: true

                                source: {
                                    let ic = modelData.icon;
                                    if (!ic) return "image://icon/application-x-executable";
                                    if (ic.startsWith("/") || ic.startsWith("file://")) {
                                        return ic.startsWith("file://") ? ic : ("file://" + ic);
                                    }
                                    return "image://icon/" + ic;
                                }

                                onStatusChanged: {
                                    if (status === Image.Error && source !== "image://icon/application-x-executable") {
                                        source = "image://icon/application-x-executable";
                                    }
                                }
                            }

                            Text {
                                anchors.centerIn: parent
                                text: "📦"
                                font.pixelSize: 26
                                visible: mainIcon.status === Image.Error || mainIcon.status === Image.Null
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: modelData.name
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            font.family: "JetBrains Mono"
                            color: index === appPickerRoot.selectedIndex ? "#ffffff" : "#c0caf5"
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        id: cellMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            appPickerRoot.selectedIndex = index;
                            appPickerRoot.launchCurrent();
                        }
                    }
                }
            }
        }
    }
}