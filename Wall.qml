import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io

FocusScope {
    id: wallPickerRoot
    anchors.fill: parent
    focus: true
    clip: false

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

    ListModel {
        id: folderListModel
    }

    ListModel {
        id: wallpaperListModel
    }

    onVisibleChanged: {
        if (visible) {
            wallPickerRoot.forceActiveFocus();
        }
    }

    // Direct wallpaper apply process
    Process {
        id: applyWallpaperProc
    }

    function applyWallpaper(filePath) {
        if (!filePath) return;
        applyWallpaperProc.exec(["awww", "img", filePath, "--transition-type", "grow", "--transition-pos", "top", "--transition-fps", "60"]);
    }

    // ---------------------------------------------------------
    // 1. FOLDER DISCOVERY LOADER
    // ---------------------------------------------------------
    Process {
        id: folderLoader
        running: true
        command: [
            "bash", "-c",
            "DIR=" + wallPickerRoot.wallpaperDir + "; [ ! -d \"$DIR\" ] && DIR=~/Pictures; " +
            "find \"$DIR\" -mindepth 1 -maxdepth 1 -type d | sort"
        ]

        stdout: SplitParser {
            splitMarker: "\n"
            onRead: (line) => {
                let p = line.trim();
                if (p.length > 0) {
                    let name = p.substring(p.lastIndexOf("/") + 1);
                    folderListModel.append({ "path": p, "name": name, "preview": "" });
                }
            }
        }

        onExited: {
            if (folderListModel.count === 0) {
                // If no subfolders exist, fallback directly to flat wallpaper loading
                wallPickerRoot.loadWallpapers(wallPickerRoot.wallpaperDir);
            } else {
                let mid = Math.floor(folderListModel.count / 2);
                wallPickerRoot.folderScrollPos = mid;
                wallPickerRoot.folderTargetPos = mid;
                wallPickerRoot.forceActiveFocus();

                // Fetch 1 preview thumbnail per folder
                for (let i = 0; i < folderListModel.count; i++) {
                    wallPickerRoot.fetchFolderThumbnail(i, folderListModel.get(i).path);
                }
            }
        }
    }

    function fetchFolderThumbnail(idx, dirPath) {
        let proc = Qt.createQmlObject('import Quickshell.Io; Process {}', wallPickerRoot);
        proc.command = [
            "bash", "-c",
            "find \"" + dirPath + "\" -maxdepth 1 -type f \\( -iname \"*.png\" -o -iname \"*.jpg\" -o -iname \"*.jpeg\" -o -iname \"*.webp\" \\) | head -n 1"
        ];
        proc.stdout = Qt.createQmlObject('import Quickshell.Io; SplitParser { splitMarker: "\\n" }', proc);
        proc.stdout.onRead.connect((thumb) => {
            let t = thumb.trim();
            if (t.length > 0 && idx < folderListModel.count) {
                folderListModel.setProperty(idx, "preview", t);
            }
        });
        proc.running = true;
    }

    // ---------------------------------------------------------
    // 2. WALLPAPERS SCANNER (Within selected folder)
    // ---------------------------------------------------------
    function loadWallpapers(folderPath) {
        wallpaperListModel.clear();
        wallPickerRoot.selectedFolder = folderPath;
        wallPickerRoot.scrollPos = 0;
        wallPickerRoot.targetPos = 0;

        imageLoader.command = [
            "bash", "-c",
            "find \"" + folderPath + "\" -maxdepth 1 -type f \\( -iname \"*.png\" -o -iname \"*.jpg\" -o -iname \"*.jpeg\" -o -iname \"*.webp\" \\) | sort"
        ];
        imageLoader.running = true;
    }

    Process {
        id: imageLoader
        running: false
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: (line) => {
                let p = line.trim();
                if (p.length > 0) {
                    wallpaperListModel.append({ "path": p });
                }
            }
        }

        onExited: {
            if (wallpaperListModel.count > 0) {
                let mid = Math.floor(wallpaperListModel.count / 2);
                wallPickerRoot.scrollPos = mid;
                wallPickerRoot.targetPos = mid;
                wallPickerRoot.viewState = "wallpapers";
                wallPickerRoot.forceActiveFocus();
            }
        }
    }

    // ---------------------------------------------------------
    // 60 FPS FLUID DYNAMICS (Critically-damped spring physics)
    // ---------------------------------------------------------
    FrameAnimation {
        running: true
        onTriggered: {
            // Spring for wallpapers view
            let diff = wallPickerRoot.targetPos - wallPickerRoot.scrollPos;
            if (Math.abs(diff) > 0.0002) {
                wallPickerRoot.scrollPos += diff * 0.16;
            } else {
                wallPickerRoot.scrollPos = wallPickerRoot.targetPos;
            }
            // Spring for folders view
            let fDiff = wallPickerRoot.folderTargetPos - wallPickerRoot.folderScrollPos;
            if (Math.abs(fDiff) > 0.0002) {
                wallPickerRoot.folderScrollPos += fDiff * 0.16;
            } else {
                wallPickerRoot.folderScrollPos = wallPickerRoot.folderTargetPos;
            }
        }
    }
    // ---------------------------------------------------------
    // KEYBOARD NAVIGATION (Level-aware)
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

    // Keys.onEscapePressed: (event) => {
    //     if (wallPickerRoot.viewState === "wallpapers" && folderListModel.count > 0) {
    //         wallPickerRoot.viewState = "folders";
    //         event.accepted = true;
    //     }
    // }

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

                        // Folder thumbnail background
                        Image {
                            anchors.fill: parent
                            source: model.preview ? ("file://" + model.preview) : ""
                            fillMode: Image.PreserveAspectCrop
                            opacity: folderCardRoot.isHero ? 0.45 : 0.25
                            asynchronous: true
                            cache: true
                        }

                        // Gradient protection overlay
                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#40000000" }
                                GradientStop { position: 1.0; color: "#e0000000" }
                            }
                        }

                        // Folder title content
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
                        source: "file://" + model.path
                        fillMode: Image.PreserveAspectCrop
                        visible: false
                        asynchronous: true
                        cache: true
                        sourceSize.width: 360
                        sourceSize.height: 340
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