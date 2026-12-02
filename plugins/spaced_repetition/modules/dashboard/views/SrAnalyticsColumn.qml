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
import "../components" as SrComp

Rectangle {
    id: srStudyTrackerAnalyticsColumn
    property var hostRoot: null
    readonly property var root: hostRoot
    anchors.fill: parent
    objectName: "srStudyTrackerAnalyticsColumn"
    radius: Appearance.rounding.small
    color: root.colAnalyticsColumnBg
    border.width: 0
    clip: true

    Flickable {
        id: srAnalyticsFlick
        anchors.fill: parent
        anchors.margins: 10
        contentWidth: width
        contentHeight: srAnalyticsCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: srAnalyticsCol
            width: srAnalyticsFlick.width
            height: Math.max(srAnalyticsFlick.height, srAnalyticsCol.implicitHeight)
            spacing: 8

            // Header Row: Analytics + Streak Badge
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                StyledText {
                    text: Translation.tr("Analytics")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.Bold
                    color: root.colText
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    implicitWidth: srStreakBadgeRow.implicitWidth + 10
                    implicitHeight: 20
                    radius: 10
                    color: Qt.alpha(Appearance.colors.colPrimary, 0.14)

                    RowLayout {
                        id: srStreakBadgeRow
                        anchors.centerIn: parent
                        spacing: 4
                        MaterialSymbol {
                            text: "local_fire_department"
                            iconSize: 13
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            text: Translation.tr("%1d streak").arg(root.backend.analytics?.streakDays ?? 0)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Bold
                            color: Appearance.colors.colPrimary
                        }
                    }
                }
            }

            // 1. CONSISTENCY TRACKER CARD (Study-Tracker adaptation)
            Rectangle {
                id: srConsistencyCard
                objectName: "srConsistencyCard"
                Layout.fillWidth: true
                implicitHeight: srConsistencyCol.implicitHeight + 12
                radius: Appearance.rounding.small
                color: root.colAnalyticsCardBg
                border.width: 1
                border.color: root.colAnalyticsBorder

                ColumnLayout {
                    id: srConsistencyCol
                    anchors { fill: parent; margins: 6 }
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        StyledText {
                            text: Translation.tr("CONSISTENCY")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                            color: root.colSubtext
                        }

                        Item { Layout.fillWidth: true }

                        // Target badge
                        Rectangle {
                            implicitWidth: targetGoalRow.implicitWidth + 10
                            implicitHeight: 18
                            radius: 9
                            color: Qt.alpha(Appearance.colors.colPrimary, 0.14)

                            RowLayout {
                                id: targetGoalRow
                                anchors.centerIn: parent
                                spacing: 3
                                StyledText {
                                    text: `🎯 ${root.backend.analytics?.consistency?.goalCards ?? 20}/d`
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colPrimary
                                }
                            }
                        }

                        // Settings gear toggle
                        Rectangle {
                            width: 20
                            height: 20
                            radius: 10
                            color: root.consistencySettingsOpen
                                ? Qt.alpha(Appearance.colors.colPrimary, 0.22)
                                : consistencyGearMouse.containsMouse ? root.colAnalyticsSubBoxBg : "transparent"

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "settings"
                                iconSize: 13
                                color: root.consistencySettingsOpen ? Appearance.colors.colPrimary : root.colSubtext
                            }

                            MouseArea {
                                id: consistencyGearMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.consistencySettingsOpen = !root.consistencySettingsOpen
                            }
                        }
                    }

                    // Collapsible Inline Consistency Settings (Daily Goal + Weekends)
                    Rectangle {
                        visible: root.consistencySettingsOpen
                        Layout.fillWidth: true
                        implicitHeight: consistencyConfigCol.implicitHeight + 12
                        radius: 6
                        color: root.colAnalyticsSubBoxBg
                        border.width: 1
                        border.color: root.colAnalyticsBorder

                        ColumnLayout {
                            id: consistencyConfigCol
                            anchors { fill: parent; margins: 6 }
                            spacing: 5

                            RowLayout {
                                Layout.fillWidth: true
                                StyledText {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Daily Goal")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: root.colSubtext
                                }
                                Rectangle {
                                    width: 20; height: 20; radius: 5
                                    color: Qt.alpha(Appearance.colors.colPrimary, 0.14)
                                    StyledText { anchors.centerIn: parent; text: "-"; color: root.colText; font.weight: Font.Bold }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            const cur = root.backend.analytics?.consistency?.goalCards ?? 20
                                            Config.setNestedValue("dashboard.spacedRepetition.dailyGoalCards", Math.max(5, cur - 5))
                                        }
                                    }
                                }
                                StyledText {
                                    text: `${root.backend.analytics?.consistency?.goalCards ?? 20}`
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: Font.Bold
                                    color: root.colText
                                }
                                Rectangle {
                                    width: 20; height: 20; radius: 5
                                    color: Qt.alpha(Appearance.colors.colPrimary, 0.14)
                                    StyledText { anchors.centerIn: parent; text: "+"; color: root.colText; font.weight: Font.Bold }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            const cur = root.backend.analytics?.consistency?.goalCards ?? 20
                                            Config.setNestedValue("dashboard.spacedRepetition.dailyGoalCards", Math.min(300, cur + 5))
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                StyledText {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Weekends")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: root.colSubtext
                                }
                                Rectangle {
                                    readonly property bool wkEnabled: root.backend.analytics?.consistency?.weekendsEnabled ?? true
                                    implicitWidth: wkText.implicitWidth + 12
                                    implicitHeight: 20
                                    radius: 10
                                    color: wkEnabled ? Qt.alpha(Appearance.colors.colPrimary, 0.18) : root.colAnalyticsCardBg
                                    StyledText {
                                        id: wkText
                                        anchors.centerIn: parent
                                        text: parent.wkEnabled ? Translation.tr("Mon–Sun") : Translation.tr("Mon–Fri")
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.DemiBold
                                        color: parent.wkEnabled ? Appearance.colors.colPrimary : root.colSubtext
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            const cur = root.backend.analytics?.consistency?.weekendsEnabled ?? true
                                            Config.setNestedValue("dashboard.spacedRepetition.weekendsEnabled", !cur)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // THIS WEEK Header
                    RowLayout {
                        Layout.fillWidth: true
                        StyledText {
                            text: Translation.tr("THIS WEEK")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: root.colSubtext
                        }
                        Item { Layout.fillWidth: true }
                        StyledText {
                            text: `${root.backend.analytics?.consistency?.weeklyMet ?? 0} / ${root.backend.analytics?.consistency?.weeklyTarget ?? 7} Days ✓`
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Bold
                            color: (root.backend.analytics?.consistency?.weeklyMet ?? 0) >= (root.backend.analytics?.consistency?.weeklyTarget ?? 7)
                                ? "#10b981" : Appearance.colors.colPrimary
                        }
                    }

                    // 7-Day Strip (Mon..Sun)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        Repeater {
                            model: root.backend.analytics?.consistency?.weeklyDays ?? []
                            delegate: ColumnLayout {
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                spacing: 2

                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: (modelData.label ?? "").slice(0, 1)
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: modelData.isToday ? Font.Bold : Font.Medium
                                    color: modelData.isToday ? Appearance.colors.colPrimary : root.colSubtext
                                }

                                Rectangle {
                                    objectName: "srConsistencyDayCell-" + index
                                    Layout.fillWidth: true
                                    implicitHeight: 19
                                    radius: 5
                                    color: modelData.met
                                        ? ColorUtils.mix(root.colAnalyticsSubBoxBg, "#10b981", 0.84)
                                        : modelData.active
                                            ? ColorUtils.mix(root.colAnalyticsSubBoxBg, Appearance.colors.colPrimary, 0.86)
                                            : root.colAnalyticsSubBoxBg
                                    border.width: modelData.isToday ? 1 : 0
                                    border.color: Appearance.colors.colPrimary

                                    StyledText {
                                        anchors.centerIn: parent
                                        text: modelData.met ? "✓"
                                            : modelData.active ? String(modelData.reviewed)
                                            : modelData.isRestDay ? "–" : ""
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Bold
                                        color: modelData.met ? "#10b981"
                                            : modelData.active ? Appearance.colors.colPrimary
                                            : root.colSubtext
                                    }
                                }
                            }
                        }
                    }

                    // Footer: Goal Streak & 30d Hit Rate
                    RowLayout {
                        Layout.fillWidth: true
                        StyledText {
                            text: Translation.tr("Goal Streak: %1d").arg(root.backend.analytics?.consistency?.goalStreak ?? 0)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: root.colSubtext
                        }
                        Item { Layout.fillWidth: true }
                        StyledText {
                            text: Translation.tr("30d Hit: %1%").arg(root.backend.analytics?.consistency?.hitRate30d ?? 0)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: root.colText
                        }
                    }
                }
            }

            // 2. ACTIVITY HEATMAP CARD (Study-Tracker adaptation)
            Rectangle {
                id: srHeatmapCard
                objectName: "srActivityHeatmapCard"
                Layout.fillWidth: true
                implicitHeight: srHeatmapCol.implicitHeight + 12
                radius: Appearance.rounding.small
                color: root.colAnalyticsCardBg
                border.width: 1
                border.color: root.colAnalyticsBorder

                ColumnLayout {
                    id: srHeatmapCol
                    anchors { fill: parent; margins: 6 }
                    spacing: 4

                    // Heatmap Header + Year Navigation
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        StyledText {
                            text: Translation.tr("ACTIVITY %1").arg(root.heatmapYear)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                            color: root.colSubtext
                        }

                        Item { Layout.fillWidth: true }

                        // Prev Year
                        Rectangle {
                            width: 18; height: 18; radius: 4
                            color: prevYearMouse.containsMouse ? root.colAnalyticsSubBoxBg : "transparent"
                            StyledText { anchors.centerIn: parent; text: "‹"; color: root.colText; font.weight: Font.Bold }
                            MouseArea {
                                id: prevYearMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.heatmapYear -= 1
                            }
                        }

                        // Today / Current Year reset
                        Rectangle {
                            visible: root.heatmapYear !== (new Date()).getFullYear()
                            implicitWidth: todayYrTxt.implicitWidth + 8
                            implicitHeight: 18
                            radius: 4
                            color: Qt.alpha(Appearance.colors.colPrimary, 0.16)
                            StyledText {
                                id: todayYrTxt
                                anchors.centerIn: parent
                                text: Translation.tr("Now")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colPrimary
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    srHeatmapFlick._userScrolledYear = false
                                    root.heatmapYear = (new Date()).getFullYear()
                                    Qt.callLater(() => srHeatmapFlick.scrollToFocusWeek(true))
                                }
                            }
                        }

                        // Next Year
                        Rectangle {
                            width: 18; height: 18; radius: 4
                            enabled: root.heatmapYear < (new Date()).getFullYear()
                            opacity: enabled ? 1.0 : 0.35
                            color: nextYearMouse.containsMouse && enabled ? root.colAnalyticsSubBoxBg : "transparent"
                            StyledText { anchors.centerIn: parent; text: "›"; color: root.colText; font.weight: Font.Bold }
                            MouseArea {
                                id: nextYearMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: if (parent.enabled) root.heatmapYear += 1
                            }
                        }
                    }

                    // Heatmap Grid (Day labels + Horizontally scrollable weeks)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Column {
                            Layout.alignment: Qt.AlignTop
                            Layout.topMargin: 13
                            spacing: 2
                            Repeater {
                                model: ["M", "", "W", "", "F", "", "S"]
                                delegate: Item {
                                    required property string modelData
                                    width: 10
                                    height: 8
                                    StyledText {
                                        anchors.centerIn: parent
                                        text: modelData
                                        font.pixelSize: 7
                                        color: root.colSubtext
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3

                            Flickable {
                                id: srHeatmapFlick
                                objectName: "srHeatmapFlickable"
                                Layout.fillWidth: true
                                implicitHeight: 82
                                contentWidth: Math.max(1, (root.currentHeatmapData?.weeks?.length ?? 0) * 10 + 10)
                                contentHeight: 82
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                property bool _userScrolledYear: false

                                Timer {
                                    id: srHeatmapScrollTimer
                                    interval: 0
                                    repeat: false
                                    property bool pendingForce: false
                                    onTriggered: {
                                        const force = pendingForce
                                        pendingForce = false
                                        srHeatmapFlick.scrollToFocusWeek(force)
                                    }
                                }

                                function scheduleScrollToFocusWeek(force = false): void {
                                    if (force)
                                        srHeatmapScrollTimer.pendingForce = true
                                    srHeatmapScrollTimer.restart()
                                }

                                function scrollToFocusWeek(force = false): void {
                                    if (!root)
                                        return
                                    if (!force && srHeatmapFlick._userScrolledYear)
                                        return
                                    if (srHeatmapFlick.width <= 0 || srHeatmapFlick.contentWidth <= srHeatmapFlick.width) {
                                        srHeatmapFlick.contentX = 0
                                        return
                                    }
                                    const weeks = root.currentHeatmapData?.weeks ?? []
                                    let focusWeek = -1
                                    for (let w = 0; w < weeks.length; w++) {
                                        const days = weeks[w]?.days ?? []
                                        for (let d = 0; d < days.length; d++) {
                                            if (days[d]?.isToday) {
                                                focusWeek = w
                                                break
                                            }
                                        }
                                        if (focusWeek >= 0)
                                            break
                                    }
                                    if (focusWeek < 0) {
                                        for (let w = weeks.length - 1; w >= 0; w--) {
                                            const days = weeks[w]?.days ?? []
                                            if (days.some(c => c?.inYear && (Number(c?.reviewed) || 0) > 0)) {
                                                focusWeek = w
                                                break
                                            }
                                        }
                                    }
                                    const maxX = Math.max(0, srHeatmapFlick.contentWidth - srHeatmapFlick.width)
                                    if (focusWeek >= 0) {
                                        const rightEdgePx = (focusWeek + 2) * 10
                                        srHeatmapFlick.contentX = Math.max(0, Math.min(maxX, rightEdgePx - srHeatmapFlick.width))
                                    } else {
                                        srHeatmapFlick.contentX = maxX
                                    }
                                }

                                function updateHoverAt(px: real, py: real): void {
                                    if (!root)
                                        return
                                    if (!srHeatmapHover.hovered || px < 0 || py < 13 || px > srHeatmapFlick.width) {
                                        if (root.hoveredHeatmapCell !== null)
                                            root.hoveredHeatmapCell = null
                                        return
                                    }
                                    const rx = px + srHeatmapFlick.contentX
                                    const weekIdx = Math.floor(rx / 10)
                                    const dayIdx = Math.floor((py - 13) / 10)
                                    const weeks = root.currentHeatmapData?.weeks ?? []
                                    if (weekIdx < 0 || weekIdx >= weeks.length || dayIdx < 0 || dayIdx >= 7 || (rx - weekIdx * 10) > 8.5) {
                                        if (root.hoveredHeatmapCell !== null)
                                            root.hoveredHeatmapCell = null
                                        return
                                    }
                                    const cell = weeks[weekIdx]?.days?.[dayIdx] ?? null
                                    const nextCell = (cell && cell.inYear) ? cell : null
                                    if (root.hoveredHeatmapCell?.dateStr !== nextCell?.dateStr
                                            || root.hoveredHeatmapCell?.reviewed !== nextCell?.reviewed) {
                                        root.hoveredHeatmapCell = nextCell
                                    }
                                }

                                onMovementStarted: srHeatmapFlick._userScrolledYear = true
                                onWidthChanged: srHeatmapFlick.scheduleScrollToFocusWeek(false)
                                onContentWidthChanged: srHeatmapFlick.scheduleScrollToFocusWeek(false)
                                onVisibleChanged: {
                                    if (visible)
                                        srHeatmapFlick.scheduleScrollToFocusWeek(false)
                                    else if (root)
                                        root.hoveredHeatmapCell = null
                                }
                                Component.onCompleted: srHeatmapFlick.scheduleScrollToFocusWeek(false)

                                Connections {
                                    target: root
                                    function onPresentationActiveChanged(): void {
                                        if (root.presentationActive)
                                            srHeatmapFlick.scheduleScrollToFocusWeek(false)
                                        else
                                            root.hoveredHeatmapCell = null
                                    }
                                    function onHeatmapYearChanged(): void {
                                        root.hoveredHeatmapCell = null
                                        srHeatmapFlick._userScrolledYear = false
                                        srHeatmapFlick.scheduleScrollToFocusWeek(true)
                                    }
                                    function onCurrentHeatmapDataChanged(): void {
                                        if (!srHeatmapHover.hovered)
                                            root.hoveredHeatmapCell = null
                                        else
                                            srHeatmapFlick.updateHoverAt(srHeatmapHover.point.position.x, srHeatmapHover.point.position.y)
                                        srHeatmapFlick.scheduleScrollToFocusWeek(false)
                                    }
                                }

                                HoverHandler {
                                    id: srHeatmapHover
                                    onPointChanged: srHeatmapFlick.updateHoverAt(point.position.x, point.position.y)
                                    onHoveredChanged: {
                                        if (!root)
                                            return
                                        if (!hovered)
                                            root.hoveredHeatmapCell = null
                                        else
                                            srHeatmapFlick.updateHoverAt(point.position.x, point.position.y)
                                    }
                                }

                                WheelHandler {
                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                    onWheel: event => {
                                        const maxX = Math.max(0, srHeatmapFlick.contentWidth - srHeatmapFlick.width)
                                        if (maxX <= 0)
                                            return
                                        const rawDelta = Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y)
                                            ? event.angleDelta.x
                                            : event.angleDelta.y
                                        if (rawDelta === 0)
                                            return
                                        srHeatmapFlick._userScrolledYear = true
                                        srHeatmapFlick.contentX = Math.max(0, Math.min(maxX, srHeatmapFlick.contentX - (rawDelta / 120) * 40))
                                        if (srHeatmapHover.hovered)
                                            srHeatmapFlick.updateHoverAt(srHeatmapHover.point.position.x, srHeatmapHover.point.position.y)
                                        event.accepted = true
                                    }
                                }

                                Canvas {
                                    id: srHeatmapCanvas
                                    width: Math.max(1, (root.currentHeatmapData?.weeks?.length ?? 0) * 10 + 10)
                                    height: 82
                                    renderStrategy: Canvas.Cooperative

                                    readonly property var heatmapData: root.currentHeatmapData
                                    readonly property color todayBorderColor: Appearance.colors.colPrimary
                                    readonly property color labelColor: root.colSubtext
                                    readonly property color futureColor: root._heatFutureColor
                                    readonly property color emptyColor: root._heatEmptyColor
                                    readonly property color level1Color: root._heatLevel1Color
                                    readonly property color level2Color: root._heatLevel2Color
                                    readonly property color level3Color: root._heatLevel3Color
                                    readonly property color level4Color: root._heatLevel4Color

                                    readonly property bool paintReady: available && root._canvasesSettled && visible
                                    onPaintReadyChanged: if (paintReady) requestPaint()
                                    onHeatmapDataChanged: if (paintReady) requestPaint()
                                    onTodayBorderColorChanged: if (paintReady) requestPaint()
                                    onLabelColorChanged: if (paintReady) requestPaint()
                                    onFutureColorChanged: if (paintReady) requestPaint()
                                    onEmptyColorChanged: if (paintReady) requestPaint()
                                    onLevel1ColorChanged: if (paintReady) requestPaint()
                                    onLevel2ColorChanged: if (paintReady) requestPaint()
                                    onLevel3ColorChanged: if (paintReady) requestPaint()
                                    onLevel4ColorChanged: if (paintReady) requestPaint()

                                    onPaint: {
                                        const ctx = getContext("2d")
                                        ctx.clearRect(0, 0, width, height)
                                        const weeks = heatmapData?.weeks ?? []
                                        if (!weeks.length)
                                            return
                                        ctx.font = `7px ${Appearance.font.family.main}`
                                        ctx.textBaseline = "top"
                                        const buckets = new Map()
                                        let todayRect = null
                                        ctx.fillStyle = labelColor
                                        for (let w = 0; w < weeks.length; w++) {
                                            const wk = weeks[w]
                                            if (!wk) continue
                                            const x = w * 10
                                            const monthLabel = String(wk.monthLabel ?? "")
                                            if (monthLabel.length > 0)
                                                ctx.fillText(monthLabel, x, 0)
                                            const days = wk.days ?? []
                                            for (let d = 0; d < days.length; d++) {
                                                const cell = days[d]
                                                if (!cell || !cell.inYear)
                                                    continue
                                                const y = 13 + d * 10
                                                const cKey = root.heatmapCellColor(cell).toString()
                                                let arr = buckets.get(cKey)
                                                if (!arr) {
                                                    arr = []
                                                    buckets.set(cKey, arr)
                                                }
                                                arr.push(x, y)
                                                if (cell.isToday)
                                                    todayRect = [x + 0.5, y + 0.5]
                                            }
                                        }
                                        buckets.forEach((coords, colorStr) => {
                                            ctx.fillStyle = colorStr
                                            ctx.beginPath()
                                            for (let i = 0; i < coords.length; i += 2) {
                                                ctx.roundedRect(coords[i], coords[i + 1], 8, 8, 2, 2)
                                            }
                                            ctx.fill()
                                        })
                                        if (todayRect) {
                                            ctx.strokeStyle = todayBorderColor
                                            ctx.lineWidth = 1
                                            ctx.beginPath()
                                            ctx.roundedRect(todayRect[0], todayRect[1], 7, 7, 2, 2)
                                            ctx.stroke()
                                        }
                                    }
                                }
                            }

                            // Subtle horizontal scroll indicator + click-to-seek track
                            Rectangle {
                                visible: srHeatmapFlick.contentWidth > srHeatmapFlick.width + 4
                                Layout.fillWidth: true
                                implicitHeight: 3
                                radius: 1.5
                                color: root.colAnalyticsSubBoxBg

                                Rectangle {
                                    readonly property real viewRatio: Math.max(0.12, Math.min(1, srHeatmapFlick.width / Math.max(1, srHeatmapFlick.contentWidth)))
                                    readonly property real maxScroll: Math.max(1, srHeatmapFlick.contentWidth - srHeatmapFlick.width)
                                    readonly property real scrollFrac: Math.max(0, Math.min(1, srHeatmapFlick.contentX / maxScroll))
                                    width: Math.round(parent.width * viewRatio)
                                    height: parent.height
                                    radius: 1.5
                                    x: Math.round((parent.width - width) * scrollFrac)
                                    color: Qt.alpha(Appearance.colors.colPrimary, 0.55)
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    anchors.topMargin: -3
                                    anchors.bottomMargin: -3
                                    cursorShape: Qt.PointingHandCursor
                                    function seekAt(mx: real): void {
                                        const maxScroll = Math.max(0, srHeatmapFlick.contentWidth - srHeatmapFlick.width)
                                        if (maxScroll <= 0 || width <= 0)
                                            return
                                        srHeatmapFlick._userScrolledYear = true
                                        const frac = Math.max(0, Math.min(1, mx / width))
                                        srHeatmapFlick.contentX = Math.round(frac * maxScroll)
                                    }
                                    onPressed: mouse => seekAt(mouse.x)
                                    onPositionChanged: mouse => {
                                        if (pressed)
                                            seekAt(mouse.x)
                                    }
                                }
                            }
                        }
                    }

                    // Heatmap Footer: Hover Readout & Less..More Legend
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: root.hoveredHeatmapCell
                                ? `${root.hoveredHeatmapCell.dateStr}: ${root.hoveredHeatmapCell.reviewed} cards`
                                : Translation.tr("%1 active days · %2 reviews")
                                    .arg(root.currentHeatmapData?.activeDays ?? 0)
                                    .arg(root.currentHeatmapData?.totalReviewedYear ?? 0)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: root.colSubtext
                        }

                        Row {
                            spacing: 2
                            Repeater {
                                model: [0, 1, 2, 3, 4]
                                delegate: Rectangle {
                                    required property int modelData
                                    objectName: "srHeatmapLegendCell-" + modelData
                                    width: 7
                                    height: 7
                                    radius: 1.5
                                    color: root.heatmapCellColor({ inYear: true, isFuture: false, level: modelData })
                                }
                            }
                        }
                    }
                }
            }

            // 3. SCOPED ANALYTICS + DONUT & MEMORY QUALITY (Study-Tracker adaptation)
            Rectangle {
                id: srBreakdownCard
                objectName: "srAnalyticsBreakdownCard"
                Layout.fillWidth: true
                implicitHeight: srBreakdownCol.implicitHeight + 12
                radius: Appearance.rounding.small
                color: root.colAnalyticsCardBg
                border.width: 1
                border.color: root.colAnalyticsBorder

                ColumnLayout {
                    id: srBreakdownCol
                    anchors { fill: parent; margins: 7 }
                    spacing: 6

                    // Scope Filter Pill Bar (Today | Week | Month | Total)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        Repeater {
                            model: [
                                { id: "today", label: Translation.tr("Today") },
                                { id: "week", label: Translation.tr("Week") },
                                { id: "month", label: Translation.tr("Month") },
                                { id: "total", label: Translation.tr("Total") }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool isScopeActive: root.analyticsScope === modelData.id
                                Layout.fillWidth: true
                                implicitHeight: 21
                                radius: 6
                                color: isScopeActive
                                    ? Appearance.colors.colPrimary
                                    : scopeBtnMouse.containsMouse
                                        ? root.colBoxHover
                                        : root.colAnalyticsSubBoxBg

                                StyledText {
                                    anchors.centerIn: parent
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: modelData.label
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: isScopeActive ? Font.Bold : Font.Medium
                                    color: isScopeActive ? root.colActivePillInk : root.colSubtext
                                }

                                MouseArea {
                                    id: scopeBtnMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.analyticsScope = modelData.id
                                }
                            }
                        }
                    }

                    // Scoped KPI Mini Tiles (Reviews, New, Retention)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Rectangle {
                            objectName: "srAnalyticsReviewsTile"
                            Layout.fillWidth: true
                            implicitHeight: 36
                            radius: 6
                            color: root.colAnalyticsSubBoxBg
                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 0
                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: String(root.activeScopeStats?.reviewed ?? 0)
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Bold
                                    color: root.colText
                                }
                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: Translation.tr("Reviews")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: root.colSubtext
                                }
                            }
                        }

                        Rectangle {
                            objectName: "srAnalyticsNewTile"
                            Layout.fillWidth: true
                            implicitHeight: 36
                            radius: 6
                            color: root.colAnalyticsSubBoxBg
                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 0
                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: String(root.activeScopeStats?.newStudied ?? 0)
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colPrimary
                                }
                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: Translation.tr("New")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: root.colSubtext
                                }
                            }
                        }

                        Rectangle {
                            objectName: "srAnalyticsRetentionTile"
                            Layout.fillWidth: true
                            implicitHeight: 36
                            radius: 6
                            color: root.colAnalyticsSubBoxBg
                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 0
                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: `${root.activeScopeStats?.retention ?? 100}%`
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Bold
                                    color: "#10b981"
                                }
                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: Translation.tr("Retention")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: root.colSubtext
                                }
                            }
                        }
                    }

                    // Study-Tracker Donut Chart + Interactive CEFR Distribution Legend
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Item {
                            width: 78
                            height: 78

                            Canvas {
                                id: srDonutCanvas
                                anchors.fill: parent
                                property var cefrData: root.backend.analytics?.cefrCounts ?? ({})
                                property int totalCards: root.backend.analytics?.total ?? 0
                                property string hoveredLvl: root.hoveredCefrLevel
                                readonly property bool paintReady: available && root._canvasesSettled && visible
                                onPaintReadyChanged: if (paintReady) requestPaint()
                                onCefrDataChanged: if (paintReady) requestPaint()
                                onTotalCardsChanged: if (paintReady) requestPaint()
                                onHoveredLvlChanged: if (paintReady) requestPaint()

                                onPaint: {
                                    var ctx = getContext("2d")
                                    ctx.reset()
                                    var cx = width / 2
                                    var cy = height / 2
                                    var r = Math.min(width, height) / 2 - 6
                                    var levels = ["A1", "A2", "B1", "B2", "C1", "C2"]
                                    var sum = 0
                                    for (var i = 0; i < levels.length; i++) {
                                        sum += Number(cefrData[levels[i]] || 0)
                                    }
                                    if (sum <= 0) {
                                        ctx.beginPath()
                                        ctx.arc(cx, cy, r, 0, Math.PI * 2)
                                        ctx.lineWidth = 8
                                        ctx.strokeStyle = Qt.rgba(0.5, 0.5, 0.5, 0.2)
                                        ctx.stroke()
                                        return
                                    }
                                    var startAngle = -Math.PI / 2
                                    for (var j = 0; j < levels.length; j++) {
                                        var lv = levels[j]
                                        var cnt = Number(cefrData[lv] || 0)
                                        if (cnt <= 0) continue
                                        var slice = (cnt / sum) * Math.PI * 2
                                        var isHov = (hoveredLvl === lv)
                                        ctx.beginPath()
                                        ctx.arc(cx, cy, isHov ? r + 1.5 : r, startAngle, startAngle + slice)
                                        ctx.lineWidth = isHov ? 10 : 8
                                        ctx.strokeStyle = root.cefrColor(lv).toString()
                                        ctx.globalAlpha = (hoveredLvl !== "" && !isHov) ? 0.35 : 1.0
                                        ctx.stroke()
                                        startAngle += slice
                                    }
                                    ctx.globalAlpha = 1.0
                                }
                            }

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 0
                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: root.hoveredCefrLevel !== ""
                                        ? String(root.backend.analytics?.cefrCounts?.[root.hoveredCefrLevel] ?? 0)
                                        : String(root.backend.analytics?.total ?? 0)
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Bold
                                    color: root.hoveredCefrLevel !== ""
                                        ? root.cefrColor(root.hoveredCefrLevel)
                                        : root.colText
                                }
                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: root.hoveredCefrLevel !== "" ? root.hoveredCefrLevel : Translation.tr("cards")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: root.colSubtext
                                }
                            }
                        }

                        // Compact 2-column CEFR Breakdown Legend
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            rowSpacing: 2
                            columnSpacing: 6

                            Repeater {
                                model: ["A1", "A2", "B1", "B2", "C1", "C2"]
                                delegate: Rectangle {
                                    required property string modelData
                                    readonly property int cCount: root.backend.analytics?.cefrCounts?.[modelData] ?? 0
                                    Layout.fillWidth: true
                                    implicitHeight: 18
                                    radius: 4
                                    color: root.hoveredCefrLevel === modelData
                                        ? Qt.alpha(root.cefrColor(modelData), 0.16)
                                        : "transparent"

                                    RowLayout {
                                        anchors { fill: parent; leftMargin: 4; rightMargin: 4 }
                                        spacing: 4
                                        Rectangle {
                                            width: 6; height: 6; radius: 3
                                            color: root.cefrColor(modelData)
                                        }
                                        StyledText {
                                            text: modelData
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: Font.Bold
                                            color: root.colText
                                        }
                                        Item { Layout.fillWidth: true }
                                        StyledText {
                                            text: String(cCount)
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            color: root.colSubtext
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onEntered: if (root) root.hoveredCefrLevel = modelData
                                        onExited: if (root && root.hoveredCefrLevel === modelData) root.hoveredCefrLevel = ""
                                    }
                                }
                            }
                        }
                    }

                    // Memory Depth / Session Quality Distribution Bar (Mature / Young / Learning)
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        StyledText {
                            text: Translation.tr("MEMORY MATURITY")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                            color: root.colSubtext
                        }

                        Rectangle {
                            objectName: "srAnalyticsMaturityTrack"
                            Layout.fillWidth: true
                            height: 5
                            radius: 2.5
                            color: root.colAnalyticsSubBoxBg
                            clip: true

                            Row {
                                anchors.fill: parent
                                Rectangle {
                                    height: parent.height
                                    width: parent.width * ((root.backend.analytics?.maturityTiers?.mature?.pct ?? 0) / 100.0)
                                    color: "#10b981"
                                }
                                Rectangle {
                                    height: parent.height
                                    width: parent.width * ((root.backend.analytics?.maturityTiers?.young?.pct ?? 0) / 100.0)
                                    color: Appearance.colors.colPrimary
                                }
                                Rectangle {
                                    height: parent.height
                                    width: Math.max(0, parent.width
                                        - parent.width * ((root.backend.analytics?.maturityTiers?.mature?.pct ?? 0) / 100.0)
                                        - parent.width * ((root.backend.analytics?.maturityTiers?.young?.pct ?? 0) / 100.0))
                                    color: "#f59e0b"
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            StyledText {
                                text: Translation.tr("Mature %1%").arg(root.backend.analytics?.maturityTiers?.mature?.pct ?? 0)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: "#10b981"
                            }
                            Item { Layout.fillWidth: true }
                            StyledText {
                                text: Translation.tr("Young %1%").arg(root.backend.analytics?.maturityTiers?.young?.pct ?? 0)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colPrimary
                            }
                            Item { Layout.fillWidth: true }
                            StyledText {
                                text: Translation.tr("New/Learn %1%").arg(root.backend.analytics?.maturityTiers?.learning?.pct ?? 0)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: "#f59e0b"
                            }
                        }
                    }
                }
            }

            // 4. 7-DAY REVIEW FORECAST & EASE HEALTH CARD (fills exact remaining bottom space without scrolling)
            Rectangle {
                id: srForecastCard
                objectName: "srAnalyticsForecastCard"
                Layout.fillWidth: true
                Layout.minimumHeight: 62
                implicitHeight: srForecastCol.implicitHeight + 12
                radius: Appearance.rounding.small
                color: root.colAnalyticsCardBg
                border.width: 1
                border.color: root.colAnalyticsBorder

                ColumnLayout {
                    id: srForecastCol
                    anchors { fill: parent; margins: 6 }
                    spacing: 3

                    // Header Row: 7D FORECAST + 7d Load + Avg Ease Pill
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        StyledText {
                            text: Translation.tr("7D FORECAST")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                            color: root.colSubtext
                        }

                        StyledText {
                            text: `· ${root.upcomingForecast7d.total7d ?? 0}`
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: root.colText
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            implicitWidth: easePillRow.implicitWidth + 8
                            implicitHeight: 16
                            radius: 8
                            color: Qt.alpha(Appearance.colors.colPrimary, 0.14)

                            RowLayout {
                                id: easePillRow
                                anchors.centerIn: parent
                                spacing: 2
                                MaterialSymbol {
                                    text: "bolt"
                                    iconSize: 11
                                    color: Appearance.colors.colPrimary
                                }
                                StyledText {
                                    text: Translation.tr("Ease %1%").arg(root.backend.analytics?.averageEase ?? 250)
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colPrimary
                                }
                            }
                        }
                    }

                    // 7-Day Vertical Bar Strip (Today + Next 6 Days)
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.minimumHeight: 34
                        spacing: 4

                        Repeater {
                            model: root.upcomingForecast7d.days ?? []
                            delegate: ColumnLayout {
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                spacing: 1

                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: String(modelData.count ?? 0)
                                    font.pixelSize: 9
                                    font.weight: modelData.count > 0 ? Font.Bold : Font.Normal
                                    color: modelData.isToday
                                        ? Appearance.colors.colPrimary
                                        : modelData.count > 0 ? root.colText : root.colSubtext
                                }

                                Rectangle {
                                    objectName: "srForecastBarTrack-" + index
                                    Layout.fillWidth: true
                                    Layout.minimumHeight: 10
                                    radius: 3
                                    color: root.colAnalyticsSubBoxBg

                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: modelData.count > 0
                                            ? Math.max(4, Math.round((modelData.count / Math.max(1, root.upcomingForecast7d.maxCount)) * parent.height))
                                            : 2
                                        radius: 3
                                        color: modelData.isToday
                                            ? Appearance.colors.colPrimary
                                            : modelData.count > 0
                                                ? Qt.alpha(Appearance.colors.colPrimary, 0.62)
                                                : ColorUtils.mix(root.colAnalyticsSubBoxBg, Appearance.colors.colPrimary, 0.86)
                                    }
                                }

                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: modelData.label ?? ""
                                    font.pixelSize: 9
                                    font.weight: modelData.isToday ? Font.Bold : Font.Medium
                                    color: modelData.isToday ? Appearance.colors.colPrimary : root.colSubtext
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
