pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtMultimedia
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "." as LocalComp

Rectangle {
    id: quickLookRoot
    property var hostRoot: null
    readonly property var root: hostRoot
    property alias quickLookTextArea: quickLookTextArea
    component AlisFileArt: LocalComp.AlisFilesFileArt {}
    visible: root.files?.quickLookEntry !== null
    anchors.fill: parent
    z: 70
    radius: 18
    color: "#f20b0b0d"

    MouseArea { anchors.fill: parent }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: String(root.files?.quickLookEntry?.name ?? "")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: "#f4f5f7"
                    elide: Text.ElideRight
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: String(root.files?.quickLookEntry?.kind_label ?? "") + "  •  " + String(root.files?.quickLookEntry?.size_label ?? "")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: "#b8bac2"
                    elide: Text.ElideRight
                }
            }
            DialogButton {
                buttonText: root.entryIsExecutable(root.files?.quickLookEntry) ? Translation.tr("Execute") : Translation.tr("Open")
                onClicked: {
                    const entry = root.files?.quickLookEntry;
                    const p = String(entry?.path ?? "");
                    if (root.files) {
                        const runExec = root.entryIsExecutable(entry);
                        root.files.closeQuickLook();
                        if (runExec)
                            root.files.executeFile(p);
                        else
                            root.files.openExternal(p);
                    }
                }
            }
            RippleButton {
                implicitWidth: 32; implicitHeight: 32; buttonRadius: 16
                colBackground: Qt.alpha("#ffffff", 0.08)
                colBackgroundHover: Qt.alpha("#ffffff", 0.16)
                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 18; color: "#f4f5f7" }
                onClicked: if (root.files) root.files.closeQuickLook()
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            readonly property string qlPath: String(root.files?.quickLookEntry?.path ?? "")
            readonly property string qlKind: String(root.files?.quickLookEntry?.kind ?? "")
            readonly property bool qlIsDoc: Boolean(root.files?.quickLookIsDoc)
            readonly property bool qlIsText: qlKind === "Text" || qlKind === "Code" || qlKind === "Markdown" || qlPath.toLowerCase().endsWith(".csv")
            readonly property string qlThumb: String(root.files?.thumbMap?.[qlPath] ?? "")
            readonly property string qlPdfImg: String(root.files?.quickLookPdfImagePath ?? "")
            readonly property bool isMedia: qlKind === "Video" || qlKind === "Audio"

            // Images & Multi-page Documents (PDF / DOCX / PPTX / XLSX / ODT / RTF)
            Image {
                anchors.fill: parent
                anchors.margins: 28
                anchors.bottomMargin: (parent.qlIsDoc && (root.files?.quickLookPdfPages ?? 1) > 1) ? 62 : 28
                visible: parent.qlKind === "Image"
                    || (parent.qlIsDoc && (parent.qlPdfImg.length > 0 || parent.qlThumb.length > 0))
                source: {
                    if (parent.qlKind === "Image")
                        return root._pathToFileUrl(parent.qlPath);
                    if (parent.qlIsDoc) {
                        const p = parent.qlPdfImg.length > 0 ? parent.qlPdfImg : parent.qlThumb;
                        return p.length > 0 ? root._pathToFileUrl(p) : "";
                    }
                    return "";
                }
                autoTransform: true
                sourceSize.width: 1600
                sourceSize.height: 1200
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                opacity: (parent.qlIsDoc && Boolean(root.files?.quickLookLoading) && parent.qlPdfImg.length > 0) ? 0.72 : 1.0
                Behavior on opacity {
                    NumberAnimation { duration: 120 }
                }
            }

            // Initial Document Conversion / Load Indicator in QuickLook
            ColumnLayout {
                anchors.centerIn: parent
                visible: parent.qlIsDoc && Boolean(root.files?.quickLookLoading) && parent.qlPdfImg.length === 0 && parent.qlThumb.length === 0
                spacing: 12
                AlisFileArt {
                    Layout.alignment: Qt.AlignHCenter
                    entry: root.files?.quickLookEntry
                    artSize: 88
                    kindIcon: root.iconForEntry(root.files?.quickLookEntry)
                    opacity: 0.7
                }
                Row {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 8
                    MaterialSymbol {
                        id: qlLoadingSpin
                        anchors.verticalCenter: parent.verticalCenter
                        text: "progress_activity"
                        iconSize: 18
                        color: Appearance.colors.colPrimary
                        onVisibleChanged: {
                            if (!visible) rotation = 0;
                        }
                        RotationAnimator on rotation {
                            from: 0
                            to: 360
                            duration: 900
                            loops: Animation.Infinite
                            running: qlLoadingSpin.visible
                        }
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Translation.tr("Rendering document preview…")
                        color: "#d4d7e0"
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }
                }
            }

            // Multi-page Document navigation bar (PDF / DOCX / PPTX / XLSX / ODT / RTF)
            Rectangle {
                objectName: "alisFilesQuickLookPageBar"
                visible: parent.qlIsDoc && (root.files?.quickLookPdfPages ?? 1) > 1
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 12
                height: 36
                width: pdfNavRow.implicitWidth + 18
                radius: 18
                color: Qt.alpha("#1b1c22", 0.92)
                border.width: 1
                border.color: Qt.alpha("#ffffff", 0.14)

                RowLayout {
                    id: pdfNavRow
                    anchors.centerIn: parent
                    spacing: 8
                    RippleButton {
                        objectName: "alisFilesQuickLookPrevPageBtn"
                        implicitWidth: 28; implicitHeight: 28; buttonRadius: 14
                        enabled: (root.files?.quickLookPdfPage ?? 1) > 1
                        colBackground: Qt.alpha("#ffffff", 0.08)
                        colBackgroundHover: Qt.alpha("#ffffff", 0.18)
                        contentItem: Item {
                            anchors.fill: parent
                            MaterialSymbol { anchors.centerIn: parent; text: "navigate_before"; iconSize: 18; color: "#f4f5f7" }
                        }
                        StyledToolTip { text: Translation.tr("Previous page (PageUp / [)") }
                        onClicked: if (root.files) root.files.stepQuickLookPdfPage(-1)
                    }
                    StyledText {
                        text: Translation.tr("Page %1 / %2").arg(root.files?.quickLookPdfPage ?? 1).arg(root.files?.quickLookPdfPages ?? 1)
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: "#f4f5f7"
                    }
                    RippleButton {
                        objectName: "alisFilesQuickLookNextPageBtn"
                        implicitWidth: 28; implicitHeight: 28; buttonRadius: 14
                        enabled: (root.files?.quickLookPdfPage ?? 1) < (root.files?.quickLookPdfPages ?? 1)
                        colBackground: Qt.alpha("#ffffff", 0.08)
                        colBackgroundHover: Qt.alpha("#ffffff", 0.18)
                        contentItem: Item {
                            anchors.fill: parent
                            MaterialSymbol { anchors.centerIn: parent; text: "navigate_next"; iconSize: 18; color: "#f4f5f7" }
                        }
                        StyledToolTip { text: Translation.tr("Next page (PageDown / ])") }
                        onClicked: if (root.files) root.files.stepQuickLookPdfPage(1)
                    }
                }
            }

            // Lazy QtMultimedia Video & Audio QuickLook Player (allocated ONLY while open)
            Loader {
                id: quickLookMediaLoader
                anchors.fill: parent
                anchors.margins: 28
                active: root.files?.quickLookEntry !== null && parent.isMedia && parent.qlPath.length > 0
                visible: active
                property string mediaSourceUrl: active ? root._pathToFileUrl(parent.qlPath) : ""
                property bool isVideoMedia: parent.qlKind === "Video"
                property string mediaTitle: String(root.files?.quickLookEntry?.name ?? "")
                sourceComponent: Item {
                    anchors.fill: parent

                    AudioOutput {
                        id: qlAudioOut
                        volume: qlMuteBtn.toggled ? 0.0 : 0.85
                    }

                    MediaPlayer {
                        id: qlPlayer
                        source: quickLookMediaLoader.mediaSourceUrl
                        audioOutput: qlAudioOut
                        videoOutput: quickLookMediaLoader.isVideoMedia ? qlVideoOut : null
                        onSourceChanged: {
                            if (String(source).length > 0)
                                play();
                        }
                        Component.onCompleted: {
                            if (String(source).length > 0)
                                play();
                        }
                        Component.onDestruction: stop()
                    }

                    VideoOutput {
                        id: qlVideoOut
                        visible: quickLookMediaLoader.isVideoMedia
                        anchors.fill: parent
                        anchors.bottomMargin: 52
                        fillMode: VideoOutput.PreserveAspectFit
                    }

                    ColumnLayout {
                        visible: !quickLookMediaLoader.isVideoMedia
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -24
                        spacing: 10
                        MaterialSymbol {
                            Layout.alignment: Qt.AlignHCenter
                            text: "music_note"
                            iconSize: 72
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: quickLookMediaLoader.mediaTitle
                            color: "#f4f5f7"
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.DemiBold
                        }
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 36
                        anchors.rightMargin: 36
                        height: 40
                        radius: 20
                        color: Qt.alpha("#1b1c22", 0.92)
                        border.width: 1
                        border.color: Qt.alpha("#ffffff", 0.14)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 12
                            spacing: 10

                            RippleButton {
                                implicitWidth: 28; implicitHeight: 28; buttonRadius: 14
                                colBackground: Appearance.colors.colPrimary
                                colBackgroundHover: Qt.lighter(Appearance.colors.colPrimary, 1.1)
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: qlPlayer.playbackState === MediaPlayer.PlayingState ? "pause" : "play_arrow"
                                    iconSize: 18
                                    color: Appearance.colors.colOnPrimary
                                }
                                onClicked: {
                                    if (qlPlayer.playbackState === MediaPlayer.PlayingState)
                                        qlPlayer.pause();
                                    else
                                        qlPlayer.play();
                                }
                            }

                            Slider {
                                id: qlSeekSlider
                                Layout.fillWidth: true
                                from: 0
                                to: Math.max(1, qlPlayer.duration)
                                onMoved: qlPlayer.setPosition(Math.round(value))
                                Connections {
                                    target: qlPlayer
                                    function onPositionChanged() {
                                        if (!qlSeekSlider.pressed)
                                            qlSeekSlider.value = qlPlayer.position;
                                    }
                                }
                            }

                            RippleButton {
                                id: qlMuteBtn
                                toggled: false
                                implicitWidth: 28; implicitHeight: 28; buttonRadius: 14
                                colBackground: Qt.alpha("#ffffff", 0.08)
                                colBackgroundHover: Qt.alpha("#ffffff", 0.16)
                                colBackgroundToggled: Qt.alpha("#ffffff", 0.22)
                                colBackgroundToggledHover: Qt.alpha("#ffffff", 0.30)
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: qlMuteBtn.toggled ? "volume_off" : "volume_up"
                                    iconSize: 16
                                    color: "#f4f5f7"
                                }
                                onClicked: qlMuteBtn.toggled = !qlMuteBtn.toggled
                            }
                        }
                    }
                }
            }

            ScrollView {
                anchors.fill: parent
                anchors.margins: 24
                visible: parent.qlIsText
                TextArea {
                    id: quickLookTextArea
                    readOnly: true
                    text: String(root.files?.quickLookText ?? "")
                    color: "#f4f5f7"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 13
                    wrapMode: TextArea.Wrap
                    background: Rectangle { radius: 12; color: "#15161a" }
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                visible: parent.qlKind !== "Image" && !parent.qlIsText && !parent.isMedia
                    && !(parent.qlIsDoc && (parent.qlPdfImg.length > 0 || parent.qlThumb.length > 0 || Boolean(root.files?.quickLookLoading)))
                spacing: 10
                AlisFileArt {
                    Layout.alignment: Qt.AlignHCenter
                    entry: root.files?.quickLookEntry
                    artSize: 88
                    kindIcon: root.iconForEntry(root.files?.quickLookEntry)
                }
                StyledText { Layout.alignment: Qt.AlignHCenter; text: String(root.files?.quickLookEntry?.name ?? ""); color: "#f4f5f7"; font.weight: Font.DemiBold }
            }

            RippleButton {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: 36; implicitHeight: 36; buttonRadius: 18
                colBackground: Qt.alpha("#ffffff", 0.08)
                colBackgroundHover: Qt.alpha("#ffffff", 0.16)
                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "chevron_left"; iconSize: 22; color: "#f4f5f7" }
                onClicked: if (root.files) root.files.stepQuickLook(-1)
            }
            RippleButton {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: 36; implicitHeight: 36; buttonRadius: 18
                colBackground: Qt.alpha("#ffffff", 0.08)
                colBackgroundHover: Qt.alpha("#ffffff", 0.16)
                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "chevron_right"; iconSize: 22; color: "#f4f5f7" }
                onClicked: if (root.files) root.files.stepQuickLook(1)
            }
        }
    }
}
