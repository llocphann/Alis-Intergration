pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

Item {
    property var hostRoot: null
    readonly property var root: hostRoot
    objectName: "bodyBeforeAfterPanel"
    visible: root.bodyGalleryMode === "compare"
    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.minimumHeight: 140

    StyledText {
        anchors.centerIn: parent
        visible: root.checkins.length === 0
        text: Translation.tr("Add at least two check-ins to compare progress.")
        font.pixelSize: Appearance.font.pixelSize.small
        color: root.colSubtext
    }

    RowLayout {
        anchors.fill: parent
        visible: root.checkins.length > 0
        spacing: 8

        Repeater {
            model: root.checkins.length > 0
                ? [
                    { tag: Translation.tr("Baseline"), data: root.baselineCheckin },
                    { tag: Translation.tr("Latest"), data: root.latestCheckin }
                ]
                : []
            delegate: Rectangle {
                id: cmpCard
                required property var modelData
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0
                radius: Appearance.rounding.small
                color: root.colCardElevated
                border.width: 0
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6

                    StyledText {
                        Layout.fillWidth: true
                        text: cmpCard.modelData.tag + " · " + (cmpCard.modelData.data?.date ?? "")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: root.colText
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 8
                        color: root.colCard
                        clip: true

                        Image {
                            anchors.fill: parent
                            visible: Boolean(cmpCard.modelData.data?.hasPhoto)
                            asynchronous: true
                            cache: false
                            sourceSize: Qt.size(480, 480)
                            fillMode: Image.PreserveAspectCrop
                            source: cmpCard.modelData.data?.photoUrl ?? ""
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            visible: !cmpCard.modelData.data?.hasPhoto
                            text: "hide_image"
                            iconSize: 28
                            color: root.colSubtext
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: ((cmpCard.modelData.data?.weightKg ?? 0) > 0 ? root.formatWeightDisplay(cmpCard.modelData.data.weightKg, 1) : "—")
                            + ((cmpCard.modelData.data?.bodyFatPct ?? 0) > 0 ? (" · " + cmpCard.modelData.data.bodyFatPct + "% BF") : "")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: root.colAccent
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
