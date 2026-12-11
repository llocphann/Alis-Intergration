pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import "." as MusicComp

Flickable {
    id: homeGridFlickable
    required property var hostRoot
    readonly property var root: hostRoot

    clip: true
    contentWidth: width
    contentHeight: homeGridContent.implicitHeight + 12
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: MusicComp.MusicScrollBar {
        hostRoot: homeGridFlickable.root
        orientation: Qt.Vertical
    }

    ColumnLayout {
        id: homeGridContent
        width: homeGridFlickable.width - (root.showMusicScrollbars ? 8 : 0)
        spacing: 14

        // Welcome Hero strip in Home view
        Rectangle {
            visible: root.viewMode === "home"
            Layout.fillWidth: true
            implicitHeight: homeHeroRow.implicitHeight + 20
            radius: 8
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: ColorUtils.applyAlpha(root.accent, 0.24) }
                GradientStop { position: 1.0; color: root.colSurface }
            }
            border.width: 1
            border.color: ColorUtils.applyAlpha(root.colBorder, 0.35)

            RowLayout {
                id: homeHeroRow
                anchors.fill: parent
                anchors.margins: 10
                spacing: 12

                MusicComp.MusicCoverArtBox {
                    hostRoot: homeGridFlickable.root
                    implicitWidth: 58
                    implicitHeight: 58
                    artSource: root.currentTrackArt || (root.libraryTracks.length > 0 ? root.trackArt(root.libraryTracks[0]) : "")
                    fallbackIcon: "library_music"
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 2
                    StyledText {
                        text: Translation.tr("LOCAL MUSIC LIBRARY")
                        font.family: root.uiFont
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: root.accent
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("%1 Songs · %2 Albums · %3 Artists")
                            .arg(root.libraryTracks.length)
                            .arg(root.albums.length)
                            .arg(root.artists.length)
                        font.family: root.uiFont
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: root.colText
                        elide: Text.ElideRight
                    }
                    RowLayout {
                        spacing: 6
                        MusicComp.MusicPillButton {
                            hostRoot: homeGridFlickable.root
                            iconName: "play_arrow"
                            labelText: Translation.tr("Play All")
                            primaryFill: true
                            enabled: root.libraryTracks.length > 0
                            onClicked: root._safePlayQueue(root.libraryTracks, root.shuffleActive ? -1 : 0, Translation.tr("Library"))
                        }
                        MusicComp.MusicPillButton {
                            hostRoot: homeGridFlickable.root
                            iconName: "queue_music"
                            labelText: Translation.tr("Browse Songs")
                            onClicked: root.openAllSongs()
                        }
                    }
                }
            }
        }

        // Albums Section (Home or Albums tab)
        ColumnLayout {
            Layout.fillWidth: true
            visible: (root.viewMode === "home" || root.viewMode === "albums") && root.albums.length > 0
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                StyledText {
                    Layout.fillWidth: true
                    text: root.viewMode === "albums" ? Translation.tr("Albums") : Translation.tr("Local Albums")
                    font.family: root.uiFont
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: root.colText
                }
                RippleButton {
                    visible: root.viewMode === "home" && root.albums.length > Math.max(4, Math.min(12, albumGrid.cols * 2))
                    implicitHeight: 24
                    implicitWidth: showAllAlbTxt.implicitWidth + 12
                    buttonRadius: Appearance.rounding.full
                    colBackground: "transparent"
                    colBackgroundHover: root.colSurfaceHover
                    onClicked: root.openAlbumsGrid()
                    contentItem: StyledText {
                        id: showAllAlbTxt
                        anchors.centerIn: parent
                        text: Translation.tr("Show all")
                        font.family: root.uiFont
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: root.colSubtext
                    }
                }
            }

            GridLayout {
                id: albumGrid
                Layout.fillWidth: true
                readonly property int cols: Math.max(2, Math.floor((width + 10) / 146))
                columns: cols
                uniformCellWidths: true
                columnSpacing: 10
                rowSpacing: 10

                Repeater {
                    model: root.viewMode === "albums" ? root.albums : root.albums.slice(0, Math.max(4, Math.min(12, albumGrid.cols * 2)))
                    delegate: Rectangle {
                        id: albumCard
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: albumCardCol.implicitHeight + 16
                        radius: 8
                        color: albumCardMa.containsMouse ? root.colSurfaceHover : root.colSurface
                        border.width: root.isWaffle ? 1 : 0
                        border.color: root.colBorder

                        ColumnLayout {
                            id: albumCardCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6
                            MusicComp.MusicCoverArtBox {
                                hostRoot: homeGridFlickable.root
                                Layout.fillWidth: true
                                implicitHeight: Math.max(88, Math.min(130, width))
                                artSource: root.resolveArt(albumCard.modelData.artUrl || albumCard.modelData.art || "")
                                fallbackIcon: "album"
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: albumCard.modelData.name
                                font.family: root.uiFont
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: root.colText
                                elide: Text.ElideRight
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: `${albumCard.modelData.artist} · ${albumCard.modelData.trackCount}`
                                font.family: root.uiFont
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.colSubtext
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: albumCardMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openAlbum(albumCard.modelData.key)
                        }
                    }
                }
            }
        }

        // Artists Section (Home or Artists tab)
        ColumnLayout {
            Layout.fillWidth: true
            visible: (root.viewMode === "home" || root.viewMode === "artists") && root.artists.length > 0
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Artists")
                font.family: root.uiFont
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.DemiBold
                color: root.colText
            }

            GridLayout {
                Layout.fillWidth: true
                readonly property int cols: Math.max(2, Math.floor((width + 10) / 138))
                columns: cols
                uniformCellWidths: true
                columnSpacing: 10
                rowSpacing: 10

                Repeater {
                    model: root.viewMode === "artists" ? root.artists : root.artists.slice(0, 8)
                    delegate: Rectangle {
                        id: artistCard
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: artistCardCol.implicitHeight + 16
                        radius: 8
                        color: artistCardMa.containsMouse ? root.colSurfaceHover : root.colSurface
                        border.width: root.isWaffle ? 1 : 0
                        border.color: root.colBorder

                        ColumnLayout {
                            id: artistCardCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6
                            MusicComp.MusicCoverArtBox {
                                hostRoot: homeGridFlickable.root
                                Layout.alignment: Qt.AlignHCenter
                                implicitWidth: 82
                                implicitHeight: 82
                                circular: true
                                artSource: root.resolveArt(artistCard.modelData.artUrl || artistCard.modelData.art || "")
                                fallbackIcon: "person"
                            }
                            StyledText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: artistCard.modelData.name
                                font.family: root.uiFont
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: root.colText
                                elide: Text.ElideRight
                            }
                            StyledText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: Translation.tr("%1 songs").arg(artistCard.modelData.trackCount)
                                font.family: root.uiFont
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.colSubtext
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: artistCardMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openArtist(artistCard.modelData.key)
                        }
                    }
                }
            }
        }

        // Empty Library Hint
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 28
            visible: root.libraryTracks.length === 0
            spacing: 6
            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                text: "music_off"
                iconSize: 36
                color: root.colSubtext
            }
            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Translation.tr("No local audio tracks indexed yet")
                font.family: root.uiFont
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.Medium
                color: root.colText
            }
            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Translation.tr("Configure your Music folder in Settings → Local Music or click Refresh.")
                font.family: root.uiFont
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.colSubtext
            }
        }
    }
}
