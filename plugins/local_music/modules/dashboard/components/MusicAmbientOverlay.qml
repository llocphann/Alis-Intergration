pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.waffle.looks as Waffle
import "." as MusicComp

Rectangle {
    id: ambientOverlay
    objectName: "musicAmbientView"
    required property var hostRoot
    readonly property var root: hostRoot

    radius: root.isWaffle ? Waffle.Looks.radius.medium : Appearance.rounding.normal
    color: "#111319"
    clip: true

    Image {
        id: ambientBgSource
        anchors.fill: parent
        source: root.ambientOpen ? root.currentTrackArt : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        sourceSize: Qt.size(128, 128)
        visible: false
    }

    FastBlur {
        anchors.fill: parent
        source: ambientBgSource
        radius: 72
        visible: root.ambientOpen && root.currentTrackArt.length > 0 && Appearance.effectsEnabled
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: ColorUtils.applyAlpha(root.accent, 0.32) }
            GradientStop { position: 0.6; color: Qt.rgba(0.06, 0.07, 0.10, 0.82) }
            GradientStop { position: 1.0; color: Qt.rgba(0.04, 0.05, 0.08, 0.92) }
        }
    }

    RippleButton {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 12
        z: 5
        implicitWidth: 32
        implicitHeight: 32
        buttonRadius: Appearance.rounding.full
        colBackground: Qt.rgba(1, 1, 1, 0.12)
        colBackgroundHover: Qt.rgba(1, 1, 1, 0.22)
        onClicked: root.ambientOpen = false
        contentItem: MaterialSymbol {
            anchors.centerIn: parent
            text: "close"
            iconSize: 18
            color: "#ffffff"
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: 28
        spacing: 32

        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredWidth: 1
            Layout.alignment: Qt.AlignVCenter
            spacing: 12

            MusicComp.MusicCoverArtBox {
                hostRoot: ambientOverlay.root
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: Math.min(240, Math.max(140, root.height * 0.42))
                implicitHeight: implicitWidth
                artSource: root.currentTrackArt
                fallbackIcon: "album"
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: root.currentTrackTitle || Translation.tr("Nothing playing")
                font.family: root.uiFont
                font.pixelSize: Appearance.font.pixelSize.huge
                font.weight: Font.Bold
                color: "#ffffff"
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: root.currentTrackArtist || Translation.tr("Local MPD")
                font.family: root.uiFont
                font.pixelSize: Appearance.font.pixelSize.normal
                color: Qt.rgba(1, 1, 1, 0.72)
                elide: Text.ElideRight
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 14
                RippleButton {
                    implicitWidth: 36
                    implicitHeight: 36
                    buttonRadius: Appearance.rounding.full
                    colBackground: Qt.rgba(1, 1, 1, 0.12)
                    colBackgroundHover: Qt.rgba(1, 1, 1, 0.22)
                    onClicked: root._safePrevious()
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "skip_previous"; iconSize: 22; color: "#ffffff" }
                }
                RippleButton {
                    implicitWidth: 44
                    implicitHeight: 44
                    buttonRadius: Appearance.rounding.full
                    colBackground: "#ffffff"
                    colBackgroundHover: Qt.rgba(1, 1, 1, 0.85)
                    onClicked: root._safeTogglePlaying()
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: root.isPlaying ? "pause" : "play_arrow"; iconSize: 24; color: "#111319" }
                }
                RippleButton {
                    implicitWidth: 36
                    implicitHeight: 36
                    buttonRadius: Appearance.rounding.full
                    colBackground: Qt.rgba(1, 1, 1, 0.12)
                    colBackgroundHover: Qt.rgba(1, 1, 1, 0.22)
                    onClicked: root._safeNext()
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "skip_next"; iconSize: 22; color: "#ffffff" }
                }
            }
        }

        ListView {
            id: ambientLyricsList
            objectName: "musicAmbientLyricsList"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredWidth: 1.25
            Layout.fillHeight: true
            clip: true
            spacing: 12
            model: root.lyricsLines
            currentIndex: root.lyricsActiveIndex
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: MusicComp.MusicScrollBar {
                hostRoot: ambientOverlay.root
                orientation: Qt.Vertical
            }

            onCurrentIndexChanged: {
                if (currentIndex >= 0 && currentIndex < count)
                    positionViewAtIndex(currentIndex, ListView.Center);
            }

            delegate: Item {
                id: ambLyrDel
                required property var modelData
                required property int index
                readonly property bool isCurrent: index === root.lyricsActiveIndex
                width: ambientLyricsList.width
                height: ambLyrText.implicitHeight + 8

                StyledText {
                    id: ambLyrText
                    anchors.fill: parent
                    text: String(ambLyrDel.modelData?.text ?? "")
                    wrapMode: Text.WordWrap
                    font.family: root.uiFont
                    font.pixelSize: ambLyrDel.isCurrent ? Appearance.font.pixelSize.huge : Appearance.font.pixelSize.larger
                    font.weight: ambLyrDel.isCurrent ? Font.Bold : Font.Medium
                    color: ambLyrDel.isCurrent ? "#ffffff" : Qt.rgba(1, 1, 1, 0.42)
                }
                MouseArea {
                    anchors.fill: parent
                    readonly property var rawLyricTime: ambLyrDel.modelData?.time
                    readonly property bool canSeek: rawLyricTime !== null
                        && rawLyricTime !== undefined
                        && rawLyricTime !== ""
                        && typeof rawLyricTime !== "boolean"
                        && Number.isFinite(Number(rawLyricTime))
                        && Number(rawLyricTime) >= 0
                    cursorShape: canSeek ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        if (canSeek)
                            root._safeSeek(Number(rawLyricTime));
                    }
                }
            }

            StyledText {
                anchors.centerIn: parent
                visible: root.lyricsLines.length === 0
                text: Translation.tr("No synced lyrics available")
                font.family: root.uiFont
                font.pixelSize: Appearance.font.pixelSize.larger
                color: Qt.rgba(1, 1, 1, 0.55)
            }
        }
    }
}
