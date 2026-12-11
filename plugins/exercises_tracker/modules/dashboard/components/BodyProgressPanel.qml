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
import "." as LocalComp

Flickable {
    id: progressPanel
    property var hostRoot: null
    readonly property var root: hostRoot
    component PillButton: LocalComp.ExercisesPillButton { hostRoot: progressPanel.hostRoot }
    objectName: "bodyProgressPanel"
    visible: root.bodyGalleryMode === "progress"
    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.minimumHeight: 160
    contentWidth: width
    contentHeight: progressPanelCol.implicitHeight + 8
    boundsBehavior: Flickable.StopAtBounds
    clip: true

    property string activeCircMetric: "waistCm" // "waistCm" | "chestCm" | "hipCm" | "armCm" | "thighCm"
    property int visibleTimelineCount: 25

    function _paintTrendLine(ctx, w, h, vals, labels, lineCol, gridCol, textCol) {
        ctx.clearRect(0, 0, w, h)
        if (!vals || vals.length === 0 || w <= 20 || h <= 20)
            return
        const padL = 8
        const padR = 8
        const padT = 14
        const padB = 18
        const plotW = Math.max(20, w - padL - padR)
        const plotH = Math.max(20, h - padT - padB)
        let minV = vals[0]
        let maxV = vals[0]
        for (let i = 1; i < vals.length; i++) {
            minV = Math.min(minV, vals[i])
            maxV = Math.max(maxV, vals[i])
        }
        const span = Math.max(1.0, maxV - minV)
        minV = minV - span * 0.15
        maxV = maxV + span * 0.15

        // Grid baselines
        ctx.save()
        ctx.strokeStyle = Qt.rgba(gridCol.r, gridCol.g, gridCol.b, 0.25).toString()
        ctx.lineWidth = 1
        for (let g = 0; g <= 2; g++) {
            const gy = padT + (plotH * g / 2)
            ctx.beginPath()
            ctx.moveTo(padL, gy)
            ctx.lineTo(w - padR, gy)
            ctx.stroke()
        }

        const pts = []
        for (let i = 0; i < vals.length; i++) {
            const x = vals.length === 1 ? (padL + plotW * 0.5) : (padL + plotW * (i / (vals.length - 1)))
            const y = padT + plotH * (1 - (vals[i] - minV) / Math.max(0.001, maxV - minV))
            pts.push({ x: x, y: y, v: vals[i], label: labels[i] || "" })
        }

        // Translucent fill area under line (no Gradient!)
        if (pts.length >= 2) {
            ctx.beginPath()
            ctx.moveTo(pts[0].x, padT + plotH)
            for (let i = 0; i < pts.length; i++)
                ctx.lineTo(pts[i].x, pts[i].y)
            ctx.lineTo(pts[pts.length - 1].x, padT + plotH)
            ctx.closePath()
            ctx.fillStyle = Qt.rgba(Math.min(0.9, lineCol.r), Math.min(0.9, lineCol.g), Math.min(0.9, lineCol.b), 0.16).toString()
            ctx.fill()

            ctx.beginPath()
            ctx.moveTo(pts[0].x, pts[0].y)
            for (let i = 1; i < pts.length; i++)
                ctx.lineTo(pts[i].x, pts[i].y)
            ctx.strokeStyle = Qt.rgba(Math.min(0.9, lineCol.r), Math.min(0.9, lineCol.g), Math.min(0.9, lineCol.b), 0.92).toString()
            ctx.lineWidth = 2.2
            ctx.stroke()
        }

        ctx.font = "600 9px sans-serif"
        ctx.textAlign = "center"
        for (let i = 0; i < pts.length; i++) {
            ctx.beginPath()
            ctx.arc(pts[i].x, pts[i].y, 3.2, 0, Math.PI * 2)
            ctx.fillStyle = Qt.rgba(Math.min(0.9, lineCol.r), Math.min(0.9, lineCol.g), Math.min(0.9, lineCol.b), 0.98).toString()
            ctx.fill()

            if (i === 0 || i === pts.length - 1 || (pts.length <= 6 && i % 2 === 0)) {
                ctx.fillStyle = Qt.rgba(Math.min(0.88, textCol.r), Math.min(0.88, textCol.g), Math.min(0.88, textCol.b), 0.92).toString()
                ctx.fillText(pts[i].v.toFixed(1), Math.max(18, Math.min(w - 18, pts[i].x)), Math.max(10, pts[i].y - 6))
                ctx.fillStyle = Qt.rgba(Math.min(0.85, gridCol.r), Math.min(0.85, gridCol.g), Math.min(0.85, gridCol.b), 0.90).toString()
                ctx.fillText(pts[i].label, Math.max(18, Math.min(w - 18, pts[i].x)), h - 4)
            }
        }
        ctx.restore()
    }

    ColumnLayout {
        id: progressPanelCol
        width: progressPanel.width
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

                Canvas {
                    id: weightChartCanvas
                    objectName: "bodyWeightTrendCanvas"
                    visible: wtTrendCol.parent.wtPoints.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: 92
                    readonly property var pts: wtTrendCol.parent.wtPoints
                    onPtsChanged: if (visible) requestPaint()
                    onWidthChanged: if (visible) requestPaint()
                    onVisibleChanged: if (visible) requestPaint()
                    onPaint: {
                        const ctx = getContext("2d")
                        const vals = pts.map(p => Number(root.kgToDisplayWeight(p.weightKg, 1)) || 0)
                        const labels = pts.map(p => String(p.date || "").slice(5))
                        progressPanel._paintTrendLine(ctx, width, height, vals, labels, root.colAccent, root.colSubtext, root.colText)
                    }
                }

                Flow {
                    visible: wtTrendCol.parent.wtPoints.length > 0
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: wtTrendCol.parent.wtPoints.slice(-6)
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

        // Circumference Trend Chart
        Rectangle {
            objectName: "bodyCircumferenceTrendCard"
            Layout.fillWidth: true
            implicitHeight: circTrendCol.implicitHeight + 16
            radius: Appearance.rounding.small
            color: root.colCardElevated

            readonly property var rawCircPts: root.backend?.circumferenceTrend ?? []
            readonly property var filteredCircPts: rawCircPts.filter(p => Number(p?.[progressPanel.activeCircMetric] ?? 0) > 0)

            ColumnLayout {
                id: circTrendCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Circumference Trend (cm)")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: root.colText
                    }
                    StyledText {
                        visible: circTrendCol.parent.filteredCircPts.length >= 2
                        text: {
                            const arr = circTrendCol.parent.filteredCircPts
                            if (!Array.isArray(arr) || arr.length < 2)
                                return ""
                            const k = progressPanel.activeCircMetric
                            const d = Math.round((Number(arr[arr.length - 1]?.[k]) - Number(arr[0]?.[k])) * 10) / 10
                            return (d > 0 ? "+" : "") + d.toFixed(1) + " cm"
                        }
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: root.colSecondaryMuscleText
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 4
                    Repeater {
                        model: [
                            { key: "waistCm", label: "Waist" },
                            { key: "neckCm", label: "Neck" },
                            { key: "chestCm", label: "Chest" },
                            { key: "shouldersCm", label: "Shoulders" },
                            { key: "hipCm", label: "Hip" },
                            { key: "armCm", label: "Arm" },
                            { key: "thighCm", label: "Thigh" },
                            { key: "calfCm", label: "Calf" }
                        ]
                        delegate: PillButton {
                            required property var modelData
                            implicitHeight: 24
                            toggled: progressPanel.activeCircMetric === modelData.key
                            label: Translation.tr(modelData.label)
                            onClicked: progressPanel.activeCircMetric = modelData.key
                        }
                    }
                }

                StyledText {
                    visible: circTrendCol.parent.filteredCircPts.length === 0
                    text: Translation.tr("Log waist or circumference check-ins to chart measurement changes.")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: root.colSubtext
                }

                Canvas {
                    id: circChartCanvas
                    objectName: "bodyCircumferenceTrendCanvas"
                    visible: circTrendCol.parent.filteredCircPts.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: 88
                    readonly property var pts: circTrendCol.parent.filteredCircPts
                    readonly property string metricKey: progressPanel.activeCircMetric
                    onPtsChanged: if (visible) requestPaint()
                    onMetricKeyChanged: if (visible) requestPaint()
                    onWidthChanged: if (visible) requestPaint()
                    onVisibleChanged: if (visible) requestPaint()
                    onPaint: {
                        const ctx = getContext("2d")
                        const vals = pts.map(p => Number(p[metricKey]) || 0)
                        const labels = pts.map(p => String(p.date || "").slice(5))
                        progressPanel._paintTrendLine(ctx, width, height, vals, labels, root.colSecondaryMuscle, root.colSubtext, root.colText)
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

        // Combined Check-in Timeline
        Rectangle {
            id: timelineCard
            objectName: "bodyCheckinsListView"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: timelineCol.implicitHeight + 16
            radius: Appearance.rounding.small
            color: root.colCardElevated
            border.width: 0

            ColumnLayout {
                id: timelineCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 6

                    MaterialSymbol {
                        text: "view_agenda"
                        iconSize: 15
                        color: root.colAccent
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: Translation.tr("Check-in Timeline")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: root.colText
                        elide: Text.ElideRight
                    }

                    StyledText {
                        visible: (root.checkins?.length ?? 0) > 0
                        text: String(root.checkins?.length ?? 0)
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: root.colSubtext
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 8
                    Layout.bottomMargin: 8
                    visible: (root.checkins?.length ?? 0) === 0
                    spacing: 6

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignHCenter
                        text: "portrait"
                        iconSize: 28
                        color: root.colSubtext
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: Translation.tr("Upload a post-workout photo or log body weight to track progress.")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: root.colSubtext
                    }
                }

                Repeater {
                    model: (root.checkins ?? []).slice(0, progressPanel.visibleTimelineCount)
                    delegate: Rectangle {
                        id: bcCard
                        required property var modelData
                        objectName: "bodyCheckinCard_" + modelData.id
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: Math.max(76, bcRow.implicitHeight + 16)
                        radius: 8
                        color: root.colCard
                        border.width: 0

                        RowLayout {
                            id: bcRow
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 10

                            Rectangle {
                                visible: bcCard.modelData.hasPhoto
                                Layout.preferredWidth: 64
                                Layout.preferredHeight: 64
                                radius: 8
                                color: root.colInputBg
                                border.width: 0
                                clip: true

                                Image {
                                    objectName: "bodyCheckinThumbnail_" + bcCard.modelData.id
                                    anchors.fill: parent
                                    asynchronous: true
                                    cache: false
                                    sourceSize: Qt.size(280, 280)
                                    fillMode: Image.PreserveAspectCrop
                                    source: bcCard.modelData.photoUrl
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.previewCheckin = bcCard.modelData
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 3

                                Flow {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 6

                                    StyledText {
                                        height: Math.max(implicitHeight, 18)
                                        verticalAlignment: Text.AlignVCenter
                                        text: bcCard.modelData.date
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.DemiBold
                                        color: root.colText
                                    }

                                    StyledText {
                                        height: Math.max(implicitHeight, 18)
                                        verticalAlignment: Text.AlignVCenter
                                        visible: bcCard.modelData.weightKg > 0
                                        text: {
                                            const unitStr = root.preferredWeightUnit === "lb" ? "lb" : "kg"
                                            const deltaDisp = root.kgToDisplayWeight(bcCard.modelData.weightDeltaKg, 1)
                                            return root.formatWeightDisplay(bcCard.modelData.weightKg, 1)
                                                + (bcCard.modelData.hasWeightDelta
                                                    ? (" (" + (deltaDisp > 0 ? "+" : "") + deltaDisp.toFixed(1) + " " + unitStr + ")")
                                                    : "")
                                        }
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Medium
                                        color: root.colAccent
                                    }

                                    StyledText {
                                        height: Math.max(implicitHeight, 18)
                                        verticalAlignment: Text.AlignVCenter
                                        visible: bcCard.modelData.bodyFatPct > 0
                                        text: bcCard.modelData.bodyFatPct + "% BF"
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: root.colSubtext
                                    }

                                    StyledText {
                                        height: Math.max(implicitHeight, 18)
                                        verticalAlignment: Text.AlignVCenter
                                        visible: (bcCard.modelData.waistCm ?? 0) > 0
                                        text: Translation.tr("Waist") + " " + bcCard.modelData.waistCm + " cm"
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: root.colSubtext
                                    }

                                    StyledText {
                                        height: Math.max(implicitHeight, 18)
                                        verticalAlignment: Text.AlignVCenter
                                        visible: (bcCard.modelData.hipCm ?? 0) > 0
                                        text: Translation.tr("Hip") + " " + bcCard.modelData.hipCm + " cm"
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: root.colSubtext
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    visible: String(bcCard.modelData.note ?? "").length > 0
                                    text: bcCard.modelData.note
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: root.colSubtext
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                            }

                            PillButton {
                                objectName: "bodyEditCheckin_" + bcCard.modelData.id
                                iconName: "edit"
                                implicitHeight: 28
                                onClicked: root.beginEditBodyCheckin(bcCard.modelData)
                                StyledToolTip { text: Translation.tr("Edit metrics or note") }
                            }

                            PillButton {
                                objectName: "bodyDeleteCheckin_" + bcCard.modelData.id
                                subtleDanger: root.confirmDeleteCheckinId === bcCard.modelData.id
                                iconName: "delete_outline"
                                label: root.confirmDeleteCheckinId === bcCard.modelData.id
                                    ? Translation.tr("Confirm")
                                    : ""
                                implicitHeight: 28
                                onClicked: {
                                    if (root.confirmDeleteCheckinId === bcCard.modelData.id) {
                                        root.confirmDeleteCheckinId = ""
                                        root.backend?.deleteBodyCheckin(bcCard.modelData.id)
                                    } else {
                                        root.confirmDeleteCheckinId = bcCard.modelData.id
                                    }
                                }
                            }
                        }
                    }
                }

                PillButton {
                    objectName: "bodyTimelineShowMoreButton"
                    visible: (root.checkins?.length ?? 0) > progressPanel.visibleTimelineCount
                    Layout.alignment: Qt.AlignHCenter
                    implicitHeight: 28
                    iconName: "expand_more"
                    label: Translation.tr("Show more (%1 remaining)").arg(
                        Math.max(0, (root.checkins?.length ?? 0) - progressPanel.visibleTimelineCount)
                    )
                    onClicked: progressPanel.visibleTimelineCount += 25
                }
            }
        }
    }
}
