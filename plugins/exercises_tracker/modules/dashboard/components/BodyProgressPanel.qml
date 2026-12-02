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

Flickable {
    property var hostRoot: null
    readonly property var root: hostRoot
    objectName: "bodyProgressPanel"
    visible: root.bodyGalleryMode === "progress"
    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.minimumHeight: 160
    contentWidth: width
    contentHeight: progressPanelCol.implicitHeight
    clip: true

    ColumnLayout {
        id: progressPanelCol
        width: parent.width
        spacing: 10

        // 7-Day Volume Bar Chart
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: volChartCol.implicitHeight + 16
            radius: Appearance.rounding.small
            color: root.colCardElevated

            readonly property var volPoints: root.backend?.weeklyVolumeTrend ?? []
            readonly property real maxVolKg: {
                let m = 1
                for (let i = 0; i < volPoints.length; i++)
                    m = Math.max(m, Number(volPoints[i]?.volumeKg ?? 0))
                return m
            }

            ColumnLayout {
                id: volChartCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("7-Day Volume Trend")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: root.colText
                    }
                    StyledText {
                        text: root.formatWeightDisplay(root.summary.weeklyVolumeKg ?? 0, 0)
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: root.colAccent
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 68
                    spacing: 6

                    Repeater {
                        model: root.backend?.weeklyVolumeTrend ?? []
                        delegate: ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 3

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Math.min(20, parent.width - 2)
                                    height: Math.max(4, Math.round(parent.height * Math.min(1, Number(modelData.volumeKg || 0) / Math.max(1, volChartCol.parent.maxVolKg))))
                                    radius: 4
                                    color: Number(modelData.volumeKg || 0) > 0 ? root.colAccentFill : root.colTrackBg
                                }
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: String(modelData.shortLabel ?? "")
                                font.pixelSize: 10
                                color: root.colSubtext
                            }
                        }
                    }
                }
            }
        }

        // Body Weight Trend
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: wtTrendCol.implicitHeight + 16
            radius: Appearance.rounding.small
            color: root.colCardElevated

            readonly property var wtPoints: root.backend?.weightTrend ?? []
            readonly property real wtDeltaKg: wtPoints.length >= 2
                ? Math.round((Number(wtPoints[wtPoints.length - 1].weightKg) - Number(wtPoints[0].weightKg)) * 10) / 10
                : 0

            ColumnLayout {
                id: wtTrendCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Body Weight Trend")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: root.colText
                    }
                    StyledText {
                        visible: wtTrendCol.parent.wtPoints.length >= 2
                        text: (wtTrendCol.parent.wtDeltaKg > 0 ? "+" : "") + root.formatWeightDisplay(wtTrendCol.parent.wtDeltaKg, 1)
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: root.colAccent
                    }
                }

                StyledText {
                    visible: wtTrendCol.parent.wtPoints.length === 0
                    text: Translation.tr("Log weigh-ins in Body Tracker to plot your trend.")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: root.colSubtext
                }

                Flow {
                    visible: wtTrendCol.parent.wtPoints.length > 0
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: wtTrendCol.parent.wtPoints
                        delegate: Rectangle {
                            required property var modelData
                            implicitHeight: 24
                            implicitWidth: wtChipTxt.implicitWidth + 12
                            radius: 6
                            color: root.colTrackBg
                            StyledText {
                                id: wtChipTxt
                                anchors.centerIn: parent
                                text: String(modelData.date ?? "").slice(5) + " · " + root.formatWeightDisplay(modelData.weightKg, 1)
                                font.pixelSize: 10
                                color: root.colText
                            }
                        }
                    }
                }
            }
        }

        // Personal Records (PRs)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: prCol.implicitHeight + 16
            radius: Appearance.rounding.small
            color: root.colCardElevated

            readonly property var prItems: (root.backend?.personalRecords ?? []).slice(0, 8)

            ColumnLayout {
                id: prCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 5

                StyledText {
                    text: Translation.tr("Personal Records (Est. 1RM)")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                    color: root.colText
                }

                StyledText {
                    visible: prCol.parent.prItems.length === 0
                    text: Translation.tr("Complete weighted exercises to track PRs.")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: root.colSubtext
                }

                Repeater {
                    model: prCol.parent.prItems
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 6

                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: String(modelData.name ?? "")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Medium
                            color: root.colText
                            elide: Text.ElideRight
                        }

                        StyledText {
                            text: root.formatWeightDisplay(modelData.maxWeightKg, 1) + " · 1RM " + root.formatWeightDisplay(modelData.bestEstimated1RmKg, 1)
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 10
                            color: root.colAccent
                        }
                    }
                }
            }
        }
    }
}
