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
import "../../../services/BodyMetricsEngine.js" as BodyMetrics

Item {
    id: cmpRoot
    property var hostRoot: null
    readonly property var root: hostRoot
    component PillButton: LocalComp.ExercisesPillButton { hostRoot: cmpRoot.hostRoot }

    objectName: "bodyBeforeAfterPanel"
    visible: root.bodyGalleryMode === "compare"
    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.minimumHeight: 160

    readonly property var allCheckins: root.checkins ?? []
    property int baselineIndex: Math.max(0, allCheckins.length - 1)
    property int latestIndex: 0

    onAllCheckinsChanged: {
        const n = allCheckins.length
        if (n <= 0) {
            baselineIndex = 0
            latestIndex = 0
        } else {
            if (baselineIndex >= n)
                baselineIndex = n - 1
            if (latestIndex >= n)
                latestIndex = 0
        }
    }

    readonly property var leftItem: allCheckins.length > 0 ? allCheckins[Math.min(allCheckins.length - 1, Math.max(0, baselineIndex))] : null
    readonly property var rightItem: allCheckins.length > 0 ? allCheckins[Math.min(allCheckins.length - 1, Math.max(0, latestIndex))] : null
    readonly property bool leftIsEarlier: {
        if (!leftItem || !rightItem)
            return true
        const sameDay = String(leftItem.date || "") === String(rightItem.date || "")
        const leftMs = BodyMetrics.parseDateMs(sameDay ? (leftItem.createdAt || leftItem.date) : (leftItem.date || leftItem.createdAt))
        const rightMs = BodyMetrics.parseDateMs(sameDay ? (rightItem.createdAt || rightItem.date) : (rightItem.date || rightItem.createdAt))
        if (Number.isFinite(leftMs) && Number.isFinite(rightMs)) {
            if (leftMs !== rightMs)
                return leftMs < rightMs
            return baselineIndex >= latestIndex
        }
        const ld = String(leftItem.date || "")
        const rd = String(rightItem.date || "")
        return ld !== rd ? (ld < rd) : (baselineIndex >= latestIndex)
    }
    readonly property var pairTrend: {
        if (!leftItem || !rightItem || !root.backend?.analyzeBodyTrend)
            return ({ available: false })
        return cmpRoot.leftIsEarlier
            ? root.backend.analyzeBodyTrend(leftItem, rightItem)
            : root.backend.analyzeBodyTrend(rightItem, leftItem)
    }

    StyledText {
        anchors.centerIn: parent
        visible: cmpRoot.allCheckins.length === 0
        text: Translation.tr("Add at least two check-ins to compare progress.")
        font.pixelSize: Appearance.font.pixelSize.small
        color: root.colSubtext
    }

    ColumnLayout {
        anchors.fill: parent
        visible: cmpRoot.allCheckins.length > 0
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8

            Repeater {
                model: cmpRoot.allCheckins.length > 0
                    ? [
                        { side: "left", tag: Translation.tr("Earlier"), data: cmpRoot.leftItem, idx: cmpRoot.baselineIndex },
                        { side: "right", tag: Translation.tr("Latest"), data: cmpRoot.rightItem, idx: cmpRoot.latestIndex }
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

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 4

                            RippleButton {
                                visible: cmpRoot.allCheckins.length > 1
                                implicitWidth: 22
                                implicitHeight: 22
                                buttonRadius: 6
                                colBackground: root.colInputBg
                                colBackgroundHover: root.colCardHover
                                onClicked: {
                                    const n = cmpRoot.allCheckins.length
                                    if (cmpCard.modelData.side === "left")
                                        cmpRoot.baselineIndex = Math.min(n - 1, cmpRoot.baselineIndex + 1)
                                    else
                                        cmpRoot.latestIndex = Math.min(n - 1, cmpRoot.latestIndex + 1)
                                }
                                contentItem: Item {
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "chevron_left"
                                        iconSize: 14
                                        color: root.colText
                                    }
                                }
                                StyledToolTip { text: Translation.tr("Older check-in") }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                horizontalAlignment: Text.AlignHCenter
                                text: cmpCard.modelData.tag + " · " + (cmpCard.modelData.data?.date ?? "")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: root.colText
                                elide: Text.ElideRight
                            }

                            RippleButton {
                                visible: cmpRoot.allCheckins.length > 1
                                implicitWidth: 22
                                implicitHeight: 22
                                buttonRadius: 6
                                colBackground: root.colInputBg
                                colBackgroundHover: root.colCardHover
                                onClicked: {
                                    if (cmpCard.modelData.side === "left")
                                        cmpRoot.baselineIndex = Math.max(0, cmpRoot.baselineIndex - 1)
                                    else
                                        cmpRoot.latestIndex = Math.max(0, cmpRoot.latestIndex - 1)
                                }
                                contentItem: Item {
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "chevron_right"
                                        iconSize: 14
                                        color: root.colText
                                    }
                                }
                                StyledToolTip { text: Translation.tr("Newer check-in") }
                            }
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
                            text: {
                                const d = cmpCard.modelData.data
                                const parts = []
                                parts.push((d?.weightKg ?? 0) > 0 ? root.formatWeightDisplay(d.weightKg, 1) : "—")
                                if ((d?.waistCm ?? 0) > 0)
                                    parts.push(Translation.tr("Waist") + " " + d.waistCm + " cm")
                                if ((d?.bodyFatPct ?? 0) > 0)
                                    parts.push(d.bodyFatPct + "% BF")
                                return parts.join(" · ")
                            }
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: root.colAccent
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        // Comparison Delta Strip (Weight, Waist & 9-State Interpretation)
        Rectangle {
            visible: cmpRoot.leftItem !== null && cmpRoot.rightItem !== null
            Layout.fillWidth: true
            implicitHeight: cmpSummaryTxt.implicitHeight + 10
            radius: 8
            color: root.colCardElevated

            StyledText {
                id: cmpSummaryTxt
                objectName: "bodyBeforeAfterSummaryText"
                anchors.fill: parent
                anchors.margins: 5
                wrapMode: Text.WordWrap
                font.pixelSize: 10
                color: cmpRoot.pairTrend.available ? root.colText : root.colSubtext
                text: {
                    if (cmpRoot.pairTrend.available) {
                        const dw = root.kgToDisplayWeight(cmpRoot.pairTrend.deltaWeightKg, 1)
                        const dwa = Number(cmpRoot.pairTrend.deltaWaistCm) || 0
                        return String(cmpRoot.pairTrend.title) + " (" + (dw > 0 ? "+" : "") + dw.toFixed(1)
                            + " " + root.preferredWeightUnit + ", " + (dwa > 0 ? "+" : "") + dwa.toFixed(1)
                            + " cm · " + cmpRoot.pairTrend.daysBetween + "d)"
                    }
                    const earlierW = Number((cmpRoot.leftIsEarlier ? cmpRoot.leftItem : cmpRoot.rightItem)?.weightKg || 0)
                    const laterW = Number((cmpRoot.leftIsEarlier ? cmpRoot.rightItem : cmpRoot.leftItem)?.weightKg || 0)
                    if (earlierW > 0 && laterW > 0) {
                        const deltaW = root.kgToDisplayWeight(laterW - earlierW, 1)
                        return Translation.tr("Weight delta:") + " " + (deltaW > 0 ? "+" : "") + deltaW.toFixed(1) + " " + root.preferredWeightUnit
                    }
                    return Translation.tr("Use < > to compare any two check-in dates.")
                }
            }
        }
    }
}
