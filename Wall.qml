import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects

FocusScope {
    id: wallPickerRoot
    anchors.fill: parent
    focus: true
    clip: false

    property var backend: (typeof statusManager !== "undefined") ? statusManager : null
    property string wallpaperDir: "~/Pictures/Wall/walls"
    property bool isInitialized: false

    // Navigation State: "folders" | "wallpapers"
    property string viewState: "folders"
    property string selectedFolder: ""

    // ---------------------------------------------------------
    // COORDINATES & PHYSICS (WALLPAPERS)
    // ---------------------------------------------------------
    property real scrollPos: 0.0
    property real targetPos: 0.0
    property int activeIndex: wallpaperListModel.count > 0
        ? ((Math.round(scrollPos) % wallpaperListModel.count) + wallpaperListModel.count) % wallpaperListModel.count
        : 0

    // ---------------------------------------------------------
    // COORDINATES & PHYSICS (FOLDERS)
    // ---------------------------------------------------------
    property real folderScrollPos: 0.0
    property real folderTargetPos: 0.0
    property int activeFolderIndex: folderListModel.count > 0
        ? ((Math.round(folderScrollPos) % folderListModel.count) + folderListModel.count) % folderListModel.count
        : 0

    readonly property bool needsSpringTick:
        Math.abs(targetPos - scrollPos) > 0.0005 || Math.abs(folderTargetPos - folderScrollPos) > 0.0005

    ListModel { id: folderListModel }
    ListModel { id: wallpaperListModel }

    function ensureLoaded() {
        if (!isInitialized && backend && backend.scanWallFolders) {
            isInitialized = true;
            backend.scanWallFolders(wallpaperDir);
        }
    }

    onVisibleChanged: {
        if (visible) {
            ensureLoaded();
            wallPickerRoot.forceActiveFocus();
        }
    }

    Component.onCompleted: {
        if (visible) ensureLoaded();
    }

    function applyWallpaper(filePath) {
        if (!filePath || !backend || !backend.applyWallpaper) return;
        backend.applyWallpaper(filePath);
    }

    function loadWallpapers(folderPath) {
        wallpaperListModel.clear();
        wallPickerRoot.selectedFolder = folderPath;
        wallPickerRoot.scrollPos = 0;
        wallPickerRoot.targetPos = 0;
        if (backend && backend.scanWallImages) {
            backend.scanWallImages(folderPath);
        }
    }

    // ---------------------------------------------------------
    // RUST FILESYSTEM SCANNER EVENTS (ZERO SHELL FORKS, ZERO LEAKS)
    // ---------------------------------------------------------
    Connections {
        target: wallPickerRoot.backend
        function onWallFoldersReceived(payload) {
            if (!payload) return;
            folderListModel.clear();
            let list = payload.folders || [];
            if (list.length === 0) {
                wallPickerRoot.loadWallpapers(payload.base_dir || wallPickerRoot.wallpaperDir);
                return;
            }
            for (let i = 0; i < list.length; i++) {
                folderListModel.append({
                    "path": list[i].path,
                    "name": list[i].name,
                    "preview": list[i].preview || ""
                });
            }
            let mid = Math.floor(folderListModel.count / 2);
            wallPickerRoot.folderScrollPos = mid;
            wallPickerRoot.folderTargetPos = mid;
            if (wallPickerRoot.visible) wallPickerRoot.forceActiveFocus();
        }

        function onWallImagesReceived(payload) {
            if (!payload) return;
            wallpaperListModel.clear();
            let imgs = payload.images || [];
            for (let i = 0; i < imgs.length; i++) {
                wallpaperListModel.append({ "path": imgs[i] });
            }
            if (wallpaperListModel.count > 0) {
                let mid = Math.floor(wallpaperListModel.count / 2);
                wallPickerRoot.scrollPos = mid;
                wallPickerRoot.targetPos = mid;
                wallPickerRoot.viewState = "wallpapers";
                if (wallPickerRoot.visible) wallPickerRoot.forceActiveFocus();
            }
        }
    }

    // ---------------------------------------------------------
    // SELF-STOPPING 60 FPS SPRING PHYSICS (0% CPU WHEN SETTLED OR HIDDEN)
    // ---------------------------------------------------------
    FrameAnimation {
        running: wallPickerRoot.visible && wallPickerRoot.needsSpringTick
        onTriggered: {
            let diff = wallPickerRoot.targetPos - wallPickerRoot.scrollPos;
            if (Math.abs(diff) > 0.0005) {
                wallPickerRoot.scrollPos += diff * 0.16;
            } else {
                wallPickerRoot.scrollPos = wallPickerRoot.targetPos;
            }
            let fDiff = wallPickerRoot.folderTargetPos - wallPickerRoot.folderScrollPos;
            if (Math.abs(fDiff) > 0.0005) {
                wallPickerRoot.folderScrollPos += fDiff * 0.16;
            } else {
                wallPickerRoot.folderScrollPos = wallPickerRoot.folderTargetPos;
            }
        }
    }

    // ---------------------------------------------------------
    // KEYBOARD NAVIGATION
    // ---------------------------------------------------------
    Keys.onLeftPressed: (event) => {
        if (wallPickerRoot.viewState === "folders") {
            wallPickerRoot.folderTargetPos = Math.round(wallPickerRoot.folderTargetPos) - 1;
        } else {
            wallPickerRoot.targetPos = Math.round(wallPickerRoot.targetPos) - 1;
        }
        event.accepted = true;
    }

    Keys.onRightPressed: (event) => {
        if (wallPickerRoot.viewState === "folders") {
            wallPickerRoot.folderTargetPos = Math.round(wallPickerRoot.folderTargetPos) + 1;
        } else {
            wallPickerRoot.targetPos = Math.round(wallPickerRoot.targetPos) + 1;
        }
        event.accepted = true;
    }

    Keys.onReturnPressed: (event) => {
        if (wallPickerRoot.viewState === "folders") {
            if (folderListModel.count > 0) {
                wallPickerRoot.loadWallpapers(folderListModel.get(wallPickerRoot.activeFolderIndex).path);
            }
        } else {
            if (wallpaperListModel.count > 0) {
                wallPickerRoot.applyWallpaper(wallpaperListModel.get(wallPickerRoot.activeIndex).path);
            }
        }
        event.accepted = true;
    }

    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Backspace && wallPickerRoot.viewState === "wallpapers" && folderListModel.count > 0) {
            wallPickerRoot.viewState = "folders";
            event.accepted = true;
        }
    }

    // ---------------------------------------------------------
    // TOP NAVIGATION BREADCRUMB
    // ---------------------------------------------------------
    Item {
        anchors.top: parent.top
        anchors.topMargin: 2
        anchors.horizontalCenter: parent.horizontalCenter
        height: 24
        z: 100

        Row {
            anchors.centerIn: parent
            spacing: 8

            Text {
                text: wallPickerRoot.viewState === "folders" ? "📁 Collections" : "← Back to Collections"
                color: "#cdd6f4"
                font.pixelSize: 11
                font.weight: Font.DemiBold
                font.family: "JetBrains Mono"
                opacity: 0.85

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (wallPickerRoot.viewState === "wallpapers" && folderListModel.count > 0) {
                            wallPickerRoot.viewState = "folders";
                        }
                    }
                }
            }

            Text {
                text: wallPickerRoot.viewState === "wallpapers" ? (" / " + wallPickerRoot.selectedFolder.substring(wallPickerRoot.selectedFolder.lastIndexOf("/") + 1)) : ""
                color: "#89b4fa"
                font.pixelSize: 11
                font.weight: Font.Bold
                font.family: "JetBrains Mono"
                visible: wallPickerRoot.viewState === "wallpapers"
            }
        }
    }

    Text {
        anchors.centerIn: parent
        text: wallPickerRoot.viewState === "folders" ? "No collections found" : "No wallpapers in this collection"
        color: "#6c7086"
        font.pixelSize: 12
        font.family: "JetBrains Mono"
        visible: (wallPickerRoot.viewState === "folders" && folderListModel.count === 0) ||
                 (wallPickerRoot.viewState === "wallpapers" && wallpaperListModel.count === 0)
    }

    // ---------------------------------------------------------
    // VIEW 1: FOLDER / COLLECTION CAROUSEL
    // ---------------------------------------------------------
    Item {
        id: folderCarouselContainer
        anchors.fill: parent
        visible: wallPickerRoot.viewState === "folders" && folderListModel.count > 0

        Repeater {
            model: folderListModel

            delegate: Item {
                id: folderCardRoot
                width: 175
                height: 150

                readonly property real rawDiff: {
                    if (!folderListModel.count) return 0;
                    let n = folderListModel.count;
                    let diff = (index - (wallPickerRoot.folderScrollPos % n)) % n;
                    if (diff > n / 2) diff -= n;
                    if (diff < -n / 2) diff += n;
                    return diff;
                }

                readonly property real dist: Math.abs(rawDiff)
                readonly property bool isVisibleSlot: dist < 5.0
                readonly property bool isHero: index === wallPickerRoot.activeFolderIndex

                visible: isVisibleSlot

                x: (folderCarouselContainer.width / 2) - (width / 2) + (rawDiff * 160) * (1.0 - Math.min(dist, 4.0) * 0.07)
                y: (folderCarouselContainer.height / 2) - (height / 2) + 8

                scale: Math.max(0.68, 1.12 - (dist * 0.12))
                opacity: Math.max(0.0, Math.min(1.0, 1.0 - (dist * 0.18)))
                z: Math.round(1000 - (dist * 100))

                transform: [
                    Rotation {
                        origin.x: folderCardRoot.width / 2
                        origin.y: folderCardRoot.height / 2
                        axis { x: 0; y: 1; z: 0 }
                        angle: Math.max(-38, Math.min(38, -rawDiff * 16))
                    }
                ]

                Item {
                    anchors.fill: parent

                    Rectangle {
                        anchors.fill: parent
                        radius: 16
                        color: "#121214"
                        border.color: folderCardRoot.isHero ? "#89b4fa" : "#2e2e38"
                        border.width: folderCardRoot.isHero ? 2 : 1
                        clip: true

                        // Bounded sourceSize prevents decoding full 4K wallpapers into RAM!
                        Image {
                            anchors.fill: parent
                            source: (folderCardRoot.isVisibleSlot && model.preview) ? ("file://" + model.preview) : ""
                            fillMode: Image.PreserveAspectCrop
                            opacity: folderCardRoot.isHero ? 0.45 : 0.25
                            asynchronous: true
                            cache: true
                            sourceSize.width: 350
                            sourceSize.height: 300
                        }

                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#40000000" }
                                GradientStop { position: 1.0; color: "#e0000000" }
                            }
                        }

                        Column {
                            anchors.centerIn: parent
                            spacing: 6

                            Text {
                                text: "📁"
                                font.pixelSize: folderCardRoot.isHero ? 26 : 22
                                anchors.horizontalCenter: parent.horizontalCenter
                            }

                            Text {
                                text: model.name
                                color: folderCardRoot.isHero ? "#ffffff" : "#a6adc8"
                                font.pixelSize: folderCardRoot.isHero ? 13 : 11
                                font.weight: Font.Bold
                                font.family: "JetBrains Mono"
                                anchors.horizontalCenter: parent.horizontalCenter
                                elide: Text.ElideRight
                                width: folderCardRoot.width - 24
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (folderCardRoot.isHero) {
                            wallPickerRoot.loadWallpapers(model.path);
                        } else {
                            wallPickerRoot.folderTargetPos = Math.round(wallPickerRoot.folderTargetPos) + folderCardRoot.rawDiff;
                        }
                    }
                }
            }
        }
    }

    // ---------------------------------------------------------
    // VIEW 2: WALLPAPERS CAROUSEL
    // ---------------------------------------------------------
    Item {
        id: carouselContainer
        anchors.fill: parent
        visible: wallPickerRoot.viewState === "wallpapers" && wallpaperListModel.count > 0

        Repeater {
            model: wallpaperListModel

            delegate: Item {
                id: cardRoot
                width: 165
                height: 150

                readonly property real rawDiff: {
                    if (!wallpaperListModel.count) return 0;
                    let n = wallpaperListModel.count;
                    let diff = (index - (wallPickerRoot.scrollPos % n)) % n;
                    if (diff > n / 2) diff -= n;
                    if (diff < -n / 2) diff += n;
                    return diff;
                }

                readonly property real dist: Math.abs(rawDiff)
                readonly property bool isVisibleSlot: dist < 5.5
                readonly property bool isHero: index === wallPickerRoot.activeIndex

                visible: isVisibleSlot

                x: (carouselContainer.width / 2) - (width / 2) + (rawDiff * 165) * (1.0 - Math.min(dist, 4.0) * 0.07)
                y: (carouselContainer.height / 2) - (height / 2) + 8

                scale: Math.max(0.65, 1.15 - (dist * 0.12))
                opacity: Math.max(0.0, Math.min(1.0, 1.0 - (dist * 0.18)))
                z: Math.round(1000 - (dist * 100))

                transform: [
                    Rotation {
                        origin.x: cardRoot.width / 2
                        origin.y: cardRoot.height / 2
                        axis { x: 0; y: 1; z: 0 }
                        angle: Math.max(-42, Math.min(42, -rawDiff * 18))
                    }
                ]

                Item {
                    id: cardVisual
                    anchors.fill: parent

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -2
                        radius: 16
                        color: "#000000"
                        opacity: 0.70
                        z: -1
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 16
                        color: "#181818"
                    }

                    Image {
                        id: imgSource
                        anchors.fill: parent
                        source: (cardRoot.isVisibleSlot && wallPickerRoot.visible) ? ("file://" + model.path) : ""
                        fillMode: Image.PreserveAspectCrop
                        visible: false
                        asynchronous: true
                        cache: true
                        sourceSize.width: 330
                        sourceSize.height: 300
                    }

                    Rectangle {
                        id: imgMask
                        anchors.fill: parent
                        radius: 16
                        color: "#ffffff"
                        visible: false
                    }

                    OpacityMask {
                        anchors.fill: parent
                        source: imgSource
                        maskSource: imgMask
                        visible: cardRoot.isVisibleSlot && wallPickerRoot.visible
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 16
                        color: "transparent"
                        border.color: cardRoot.isHero ? "#89b4fa" : "#333333"
                        border.width: cardRoot.isHero ? 2 : 1
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (cardRoot.isHero) {
                            wallPickerRoot.applyWallpaper(model.path);
                        } else {
                            wallPickerRoot.targetPos = Math.round(wallPickerRoot.targetPos) + cardRoot.rawDiff;
                        }
                    }
                }
            }
        }
    }

    // ---------------------------------------------------------
    // CONTINUOUS TOUCHPAD & WHEEL GESTURE CONTROLLER
    // ---------------------------------------------------------
    MouseArea {
        id: trackpadArea
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        z: 0

        Timer {
            id: snapTimer
            interval: 110
            repeat: false
            onTriggered: {
                if (wallPickerRoot.viewState === "folders") {
                    wallPickerRoot.folderTargetPos = Math.round(wallPickerRoot.folderTargetPos);
                } else {
                    wallPickerRoot.targetPos = Math.round(wallPickerRoot.targetPos);
                }
            }
        }

        onWheel: (wheel) => {
            snapTimer.restart();

            let delta = 0;
            if (Math.abs(wheel.angleDelta.x) > 0) {
                delta = -wheel.angleDelta.x;
            } else if (Math.abs(wheel.angleDelta.y) > 0) {
                delta = -wheel.angleDelta.y;
            }

            if (Math.abs(delta) === 0) return;

            if (wallPickerRoot.viewState === "folders") {
                wallPickerRoot.folderTargetPos += (delta / 380.0);
            } else {
                wallPickerRoot.targetPos += (delta / 380.0);
            }
        }
    }
}
