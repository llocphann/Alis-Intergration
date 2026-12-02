pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    id: art
    property var entry: null
    property int artSize: 72
    property string kindIcon: "draft"

    readonly property bool isBroken: Boolean(art.entry?.is_broken_symlink)
    readonly property bool isDir: !art.isBroken && Boolean(art.entry ? art.entry.is_dir : true)
    readonly property string entryName: String(art.entry?.name ?? "")
    readonly property string entryPath: String(art.entry?.path ?? "")
    readonly property string roleIcon: {
        if (!art.isDir) return "";
        const n = art.entryName;
        const p = art.entryPath;
        if (p.endsWith("/.local/share/Trash/files")) return "delete";
        if (n === "Home" || p === String(Quickshell.env("HOME") || "")) return "home";
        if (n === "Downloads") return "download";
        if (n === "Documents") return "description";
        if (n === "Pictures") return "photo_library";
        if (n === "Music") return "library_music";
        if (n === "Videos") return "video_library";
        return "";
    }
    readonly property string shortExt: {
        if (art.isDir || art.isBroken) return "";
        const dot = art.entryName.lastIndexOf(".");
        if (dot <= 0 || dot >= art.entryName.length - 1) return "";
        const ext = art.entryName.slice(dot + 1).toUpperCase();
        return ext.length <= 5 ? ext : "";
    }

    implicitWidth: art.artSize
    implicitHeight: art.artSize

    MaterialSymbol {
        anchors.centerIn: parent
        visible: art.isBroken
        text: "link_off"
        textRenderType: Text.CurveRendering
        iconSize: Math.max(20, Math.round(art.artSize * 0.56))
        color: Appearance.colors.colError
    }

    // Layered vector Folder matching inir-files / Window mode file_art.rs
    Item {
        anchors.fill: parent
        visible: art.isDir && !art.isBroken

        Rectangle {
            x: Math.round(art.artSize * 0.06)
            y: Math.round(art.artSize * 0.13)
            width: Math.round(art.artSize * 0.40)
            height: Math.round(art.artSize * 0.18)
            radius: Math.max(3, Math.round(art.artSize * 0.07))
            color: Qt.darker(Appearance.colors.colPrimary, 1.38)
            antialiasing: true
        }
        Rectangle {
            x: Math.round(art.artSize * 0.06)
            y: Math.round(art.artSize * 0.20)
            width: Math.round(art.artSize * 0.88)
            height: Math.round(art.artSize * 0.67)
            radius: Math.max(4, Math.round(art.artSize * 0.11))
            color: Qt.darker(Appearance.colors.colPrimary, 1.38)
            antialiasing: true
        }
        Rectangle {
            visible: art.artSize >= 26
            x: Math.round(art.artSize * 0.13)
            y: Math.round(art.artSize * 0.22)
            width: Math.round(art.artSize * 0.74)
            height: Math.round(art.artSize * 0.34)
            radius: Math.max(2, Math.round(art.artSize * 0.06))
            rotation: -2.6
            color: Qt.alpha(Appearance.colors.colOnSurface, 0.24)
            antialiasing: true
        }
        Rectangle {
            x: Math.round(art.artSize * 0.06)
            y: Math.round(art.artSize * 0.31)
            width: Math.round(art.artSize * 0.88)
            height: Math.round(art.artSize * 0.56)
            radius: Math.max(3, Math.round(art.artSize * 0.11))
            color: Appearance.colors.colPrimary
            antialiasing: true
            clip: true

            Rectangle {
                visible: art.artSize >= 26
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 1
                color: Qt.rgba(1, 1, 1, 0.28)
            }

            MaterialSymbol {
                anchors.centerIn: parent
                visible: art.roleIcon.length > 0 && art.artSize >= 40
                text: art.roleIcon
                textRenderType: Text.CurveRendering
                iconSize: Math.max(16, Math.round(art.artSize * 0.28))
                color: Appearance.colors.colOnPrimary
                opacity: 0.82
            }
        }
    }

    // Vector File page + kind symbol + extension badge matching file_art.rs
    Item {
        anchors.fill: parent
        visible: !art.isDir && !art.isBroken

        Rectangle {
            anchors.centerIn: parent
            width: Math.round(art.artSize * 0.72)
            height: Math.round(art.artSize * 0.88)
            radius: Math.max(3, Math.round(art.artSize * 0.09))
            color: Appearance.colors.colLayer3
            border.width: 1
            border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)
            antialiasing: true

            MaterialSymbol {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: art.shortExt.length > 0 && art.artSize >= 48 ? -Math.round(art.artSize * 0.06) : 0
                text: art.kindIcon
                textRenderType: Text.CurveRendering
                iconSize: Math.max(11, Math.round(art.artSize * (art.artSize >= 26 ? 0.34 : 0.46)))
                color: Appearance.colors.colPrimary
            }
        }

        Rectangle {
            visible: art.artSize >= 48 && art.shortExt.length > 0
            x: Math.round(art.artSize * 0.10)
            y: Math.round(art.artSize * 0.65)
            width: extLbl.implicitWidth + Math.max(8, Math.round(art.artSize * 0.12))
            height: Math.max(14, Math.round(art.artSize * 0.18))
            radius: Math.max(3, Math.round(height * 0.34))
            color: Appearance.colors.colSecondaryContainer
            antialiasing: true

            StyledText {
                id: extLbl
                anchors.centerIn: parent
                text: art.shortExt
                font.pixelSize: Math.max(8, Math.round(art.artSize * 0.105))
                font.weight: Font.Bold
                color: Appearance.colors.colOnSecondaryContainer
            }
        }
    }
}
