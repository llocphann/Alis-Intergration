import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

Rectangle {
    id: pdfRoot
    objectName: "nexusPdfViewer"
    property var nexus: null
    property var settledColors: null

    property bool showTextDrawer: false
    property bool searchOpen: false
    property bool searchAllPages: false
    property string searchQuery: ""
    property bool _programmaticScroll: false
    property bool forceToolbarVisible: false
    property bool _toolbarPeekActive: true
    readonly property bool _toolbarShouldStayOpen: pdfRoot.forceToolbarVisible
        || pdfRoot._toolbarPeekActive
        || pdfTopHover.hovered
        || pdfToolbarHover.hovered
        || jumpPageField.activeFocus
        || pdfRoot.searchOpen
    property bool toolbarRevealed: true
    on_ToolbarShouldStayOpenChanged: {
        if (_toolbarShouldStayOpen) {
            toolbarHideTimer.stop();
            pdfRoot.toolbarRevealed = true;
        } else {
            toolbarHideTimer.restart();
        }
    }
    readonly property int totalPages: Math.max(1, Number(nexus?.pdfInfo?.pages ?? 1))
    readonly property int curPage: Math.max(1, Number(nexus?.pdfCurrentPage ?? 1))

    Timer {
        id: initialPeekTimer
        interval: 1400
        running: true
        repeat: false
        onTriggered: pdfRoot._toolbarPeekActive = false
    }

    Timer {
        id: toolbarHideTimer
        interval: 950
        repeat: false
        onTriggered: if (!pdfRoot._toolbarShouldStayOpen) pdfRoot.toolbarRevealed = false
    }

    function _step(c: color): color {
        return ColorUtils.tonalStep(c, c.hslLightness > 0.86 ? -0.022 : 0.022);
    }

    readonly property color bgBase: settledColors?.colLayer0 ?? Appearance.colors.colLayer0
    readonly property color toolbarBg: settledColors?.colLayer1 ?? Appearance.colors.colLayer1
    readonly property color controlBg: _step(toolbarBg)
    readonly property color controlHoverBg: _step(controlBg)
    readonly property color accentBg: ColorUtils.ensureContrastSurface(
        settledColors?.colPrimary ?? Appearance.colors.colPrimary,
        bgBase.hslLightness < 0.5,
        5.1
    )
    readonly property color accentFg: ColorUtils.ensureReadable(
        settledColors?.colOnPrimary ?? Appearance.colors.colOnPrimary,
        accentBg,
        5.1
    )
    readonly property color pillBg: settledColors?.colSecondaryContainer ?? Appearance.colors.colSecondaryContainer
    readonly property color textPrimary: ColorUtils.ensureReadable(
        settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1,
        toolbarBg,
        5.2
    )
    readonly property color textMuted: ColorUtils.ensureReadable(
        settledColors?.colSubtext ?? Appearance.colors.colSubtext,
        toolbarBg,
        4.2
    )

    function _scrollToPageIndex(page: int): void {
        if (pdfRoot.totalPages <= 0)
            return;
        const idx = Math.max(0, Math.min(pdfRoot.totalPages - 1, Math.round(Number(page) || 1) - 1));
        if (pdfPageList.count <= idx)
            return;
        pageSyncTimer.stop();
        pdfRoot._programmaticScroll = true;
        pdfPageList.positionViewAtIndex(idx, ListView.Beginning);
        clearProgrammaticTimer.restart();
    }

    function _zoomToDpi(nextDpi: int): void {
        if (!pdfRoot.nexus)
            return;
        const clamped = Math.max(90, Math.min(270, Math.round(nextDpi)));
        if (clamped === Number(pdfRoot.nexus.pdfDpi ?? 150))
            return;
        pdfRoot.nexus.pdfLoadPage(pdfRoot.curPage, clamped);
    }

    Timer {
        id: clearProgrammaticTimer
        interval: 240
        repeat: false
        onTriggered: pdfRoot._programmaticScroll = false
    }

    Timer {
        id: pageSyncTimer
        interval: 65
        repeat: false
        onTriggered: {
            if (!pdfRoot.nexus || pdfRoot._programmaticScroll || pdfPageList.count <= 0)
                return;
            const probeX = pdfPageList.contentX + Math.max(24, pdfPageList.width * 0.5);
            const probeY = pdfPageList.contentY + Math.min(220, Math.max(40, pdfPageList.height * 0.35));
            const stride = Math.max(1, pdfPageList.pageTargetHeight + pdfPageList.spacing);
            const estIdx = Math.max(0, Math.min(pdfPageList.count - 1, Math.floor(Math.max(0, probeY) / stride)));
            let idx = pdfPageList.indexAt(probeX, probeY);
            if (idx < 0 || Math.abs(idx - estIdx) > 1)
                idx = estIdx;
            if (idx >= 0 && typeof pdfRoot.nexus.pdfSyncVisiblePage === "function")
                pdfRoot.nexus.pdfSyncVisiblePage(idx + 1);
        }
    }

    onCurPageChanged: {
        if (pdfRoot.showTextDrawer && pdfRoot.nexus)
            pdfRoot.nexus.pdfExtractPageText(pdfRoot.curPage);
    }

    Connections {
        target: pdfRoot.nexus
        ignoreUnknownSignals: true
        function onPdfLastTargetChanged(): void {
            pdfRoot._toolbarPeekActive = true;
            toolbarHideTimer.stop();
            pdfRoot.toolbarRevealed = true;
            initialPeekTimer.restart();
        }
        function onPdfScrollToPageRequested(page: int): void {
            pdfRoot._scrollToPageIndex(page);
        }
        function onPdfFindRequested(): void {
            pdfRoot.searchOpen = true;
            pdfRoot.showTextDrawer = true;
            if (pdfRoot.nexus)
                pdfRoot.nexus.pdfExtractPageText(pdfRoot.curPage);
            Qt.callLater(() => pdfSearchField.forceActiveFocus());
        }
    }

    focus: true
    Keys.onPressed: event => {
        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_F) {
            pdfRoot.searchOpen = !pdfRoot.searchOpen;
            if (pdfRoot.searchOpen) {
                pdfRoot.showTextDrawer = true;
                if (pdfRoot.nexus) pdfRoot.nexus.pdfExtractPageText(pdfRoot.curPage);
                Qt.callLater(() => pdfSearchField.forceActiveFocus());
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Escape && pdfRoot.searchOpen) {
            pdfRoot.searchOpen = false;
            pdfRoot.searchQuery = "";
            event.accepted = true;
        } else if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Equal || event.key === Qt.Key_Plus)) {
            pdfRoot._zoomToDpi(Number(pdfRoot.nexus?.pdfDpi ?? 150) + 30);
            event.accepted = true;
        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_Minus) {
            pdfRoot._zoomToDpi(Number(pdfRoot.nexus?.pdfDpi ?? 150) - 30);
            event.accepted = true;
        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_0) {
            pdfRoot._zoomToDpi(150);
            event.accepted = true;
        } else if (!pdfSearchField.activeFocus && !jumpPageField.activeFocus && !extractedArea.activeFocus) {
            if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
                const maxY = Math.max(0, pdfPageList.contentHeight - pdfPageList.height);
                pdfPageList.contentY = Math.min(maxY, pdfPageList.contentY + 96);
                event.accepted = true;
            } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
                pdfPageList.contentY = Math.max(0, pdfPageList.contentY - 96);
                event.accepted = true;
            } else if (event.key === Qt.Key_Home) {
                if (pdfRoot.nexus) pdfRoot.nexus.pdfLoadPage(1);
                event.accepted = true;
            } else if (event.key === Qt.Key_End) {
                if (pdfRoot.nexus) pdfRoot.nexus.pdfLoadPage(pdfRoot.totalPages);
                event.accepted = true;
            } else if (event.key === Qt.Key_Left || event.key === Qt.Key_PageUp) {
                if (pdfRoot.nexus && pdfRoot.curPage > 1) pdfRoot.nexus.pdfLoadPage(pdfRoot.curPage - 1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Right || event.key === Qt.Key_PageDown) {
                if (pdfRoot.nexus && pdfRoot.curPage < pdfRoot.totalPages) pdfRoot.nexus.pdfLoadPage(pdfRoot.curPage + 1);
                event.accepted = true;
            }
        }
    }

    color: pdfRoot.bgBase
    radius: 10
    clip: true

    Item {
        id: pdfViewportHost
        anchors.fill: parent
        anchors.margins: 10
        clip: true

        // Top proximity hover zone (non-blocking so wheel scroll and clicks pass straight through)
        Item {
            id: pdfToolbarHoverZone
            objectName: "nexusPdfToolbarHoverZone"
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: pdfRoot.toolbarRevealed ? 68 : 48
            z: 9
            HoverHandler {
                id: pdfTopHover
                acceptedDevices: PointerDevice.Mouse | PointerDevice.Stylus
            }
        }

        // Subtle top-center peek indicator when toolbar is auto-hidden
        Rectangle {
            objectName: "nexusPdfToolbarPeekPill"
            z: 8
            anchors.top: parent.top
            anchors.topMargin: 4
            anchors.horizontalCenter: parent.horizontalCenter
            width: 44
            height: 4
            radius: 2
            color: Qt.alpha(pdfRoot.textMuted, 0.36)
            opacity: pdfRoot.toolbarRevealed ? 0.0 : 1.0
            Behavior on opacity {
                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }
        }

        // Floating sliding PDF Controls bar (auto-hides upward; slides down cleanly on hover/focus)
        Rectangle {
            id: pdfToolbar
            objectName: "nexusPdfToolbar"
            readonly property bool compactToolbar: width > 0 && width < 560
            readonly property bool iconOnlyActions: width > 0 && width < 440
            z: 10
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            y: pdfRoot.toolbarRevealed ? 6 : -(height + 14)
            height: 42
            radius: 10
            color: Qt.alpha(pdfRoot.toolbarBg, 0.96)
            border.width: 1
            border.color: Qt.alpha(pdfRoot.textMuted, 0.18)
            opacity: pdfRoot.toolbarRevealed ? 1.0 : 0.0
            enabled: pdfRoot.toolbarRevealed

            Behavior on y {
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
            Behavior on opacity {
                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }

            HoverHandler {
                id: pdfToolbarHover
                acceptedDevices: PointerDevice.Mouse | PointerDevice.Stylus
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: pdfToolbar.compactToolbar ? 6 : 10
                anchors.rightMargin: pdfToolbar.compactToolbar ? 6 : 10
                spacing: pdfToolbar.compactToolbar ? 3 : 6

                MaterialSymbol {
                    visible: !pdfToolbar.compactToolbar
                    text: "picture_as_pdf"
                    iconSize: 18
                    color: pdfRoot.accentBg
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: {
                        const raw = String(
                            String(pdfRoot.nexus?.pdfInfo?.title ?? "").trim()
                            || String(pdfRoot.nexus?.currentDoc?.title ?? "").trim()
                            || "PDF Document"
                        );
                        return (raw.indexOf(" ") < 0 && raw.indexOf("_") >= 0) ? raw.replace(/_/g, " ").replace(/\.pdf$/i, "") : raw;
                    }
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: pdfRoot.textPrimary
                    elide: Text.ElideRight
                }

                // Prev Page
                Rectangle {
                    implicitHeight: 28; implicitWidth: pdfToolbar.compactToolbar ? 24 : 28; radius: 7
                    color: prevHover.containsMouse ? pdfRoot.controlHoverBg : pdfRoot.controlBg
                    MaterialSymbol { anchors.centerIn: parent; text: "chevron_left"; iconSize: 16; color: pdfRoot.textPrimary }
                    MouseArea {
                        id: prevHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (pdfRoot.nexus && pdfRoot.curPage > 1) pdfRoot.nexus.pdfLoadPage(pdfRoot.curPage - 1)
                    }
                    StyledToolTip { text: Translation.tr("Previous page (PageUp / Left)") }
                }

                TextField {
                    id: jumpPageField
                    objectName: "nexusPdfJumpPageField"
                    Layout.preferredWidth: pdfToolbar.compactToolbar ? 34 : 46
                    implicitHeight: 28
                    horizontalAlignment: TextInput.AlignHCenter
                    verticalAlignment: TextInput.AlignVCenter
                    selectByMouse: true
                    validator: IntValidator { bottom: 1; top: pdfRoot.totalPages }
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: pdfRoot.textPrimary
                    Component.onCompleted: text = String(pdfRoot.curPage)
                    onActiveFocusChanged: {
                        if (!activeFocus)
                            text = String(pdfRoot.curPage);
                    }
                    Connections {
                        target: pdfRoot
                        function onCurPageChanged(): void {
                            if (!jumpPageField.activeFocus)
                                jumpPageField.text = String(pdfRoot.curPage);
                        }
                    }
                    background: Rectangle {
                        radius: 7
                        color: pdfRoot.controlBg
                        border.width: jumpPageField.activeFocus ? 2 : 0
                        border.color: pdfRoot.accentBg
                    }
                    onAccepted: {
                        const targetP = parseInt(text.trim(), 10);
                        if (Number.isFinite(targetP) && pdfRoot.nexus)
                            pdfRoot.nexus.pdfLoadPage(Math.max(1, Math.min(pdfRoot.totalPages, targetP)));
                        pdfRoot.forceActiveFocus();
                    }
                }

                StyledText {
                    text: "/ " + pdfRoot.totalPages
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: pdfRoot.textMuted
                }

                // Next Page
                Rectangle {
                    implicitHeight: 28; implicitWidth: pdfToolbar.compactToolbar ? 24 : 28; radius: 7
                    color: nextHover.containsMouse ? pdfRoot.controlHoverBg : pdfRoot.controlBg
                    MaterialSymbol { anchors.centerIn: parent; text: "chevron_right"; iconSize: 16; color: pdfRoot.textPrimary }
                    MouseArea {
                        id: nextHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (pdfRoot.nexus && pdfRoot.curPage < pdfRoot.totalPages) pdfRoot.nexus.pdfLoadPage(pdfRoot.curPage + 1)
                    }
                    StyledToolTip { text: Translation.tr("Next page (PageDown / Right)") }
                }

                // Zoom Out
                Rectangle {
                    implicitHeight: 28; implicitWidth: pdfToolbar.compactToolbar ? 24 : 28; radius: 7
                    color: zoomOutHover.containsMouse ? pdfRoot.controlHoverBg : pdfRoot.controlBg
                    StyledText { anchors.centerIn: parent; text: "-"; horizontalAlignment: Text.AlignHCenter; font.pixelSize: Appearance.font.pixelSize.normal; color: pdfRoot.textPrimary }
                    MouseArea {
                        id: zoomOutHover
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: pdfRoot._zoomToDpi(Number(pdfRoot.nexus?.pdfDpi ?? 150) - 30)
                    }
                }

                StyledText {
                    visible: !pdfToolbar.compactToolbar
                    text: String(Math.round((pdfRoot.nexus?.pdfDpi ?? 150) / 1.5)) + "%"
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: pdfRoot.textMuted
                }

                // Zoom In
                Rectangle {
                    implicitHeight: 28; implicitWidth: pdfToolbar.compactToolbar ? 24 : 28; radius: 7
                    color: zoomInHover.containsMouse ? pdfRoot.controlHoverBg : pdfRoot.controlBg
                    StyledText { anchors.centerIn: parent; text: "+"; horizontalAlignment: Text.AlignHCenter; font.pixelSize: Appearance.font.pixelSize.normal; color: pdfRoot.textPrimary }
                    MouseArea {
                        id: zoomInHover
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: pdfRoot._zoomToDpi(Number(pdfRoot.nexus?.pdfDpi ?? 150) + 30)
                    }
                }

                // Search button (Ctrl+F)
                Rectangle {
                    objectName: "nexusPdfSearchToggleButton"
                    implicitHeight: 28; implicitWidth: pdfToolbar.compactToolbar ? 24 : 28; radius: 7
                    color: pdfRoot.searchOpen ? pdfRoot.accentBg : (searchBtnHover.containsMouse ? pdfRoot.controlHoverBg : pdfRoot.controlBg)
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "search"
                        iconSize: 16
                        color: pdfRoot.searchOpen ? pdfRoot.accentFg : pdfRoot.textPrimary
                    }
                    MouseArea {
                        id: searchBtnHover
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            pdfRoot.searchOpen = !pdfRoot.searchOpen;
                            if (pdfRoot.searchOpen) {
                                pdfRoot.showTextDrawer = true;
                                if (pdfRoot.nexus) pdfRoot.nexus.pdfExtractPageText(pdfRoot.curPage);
                                Qt.callLater(() => pdfSearchField.forceActiveFocus());
                            }
                        }
                    }
                    StyledToolTip { text: Translation.tr("Find in PDF (Ctrl+F)") }
                }

                // Highlight Text button
                Rectangle {
                    objectName: "nexusPdfHighlightTextButton"
                    implicitHeight: 28
                    implicitWidth: pdfToolbar.iconOnlyActions ? 26 : (hlBtnRow.implicitWidth + (pdfToolbar.compactToolbar ? 12 : 18))
                    radius: 7
                    color: pdfRoot.showTextDrawer
                        ? pdfRoot.accentBg
                        : (hlHover.containsMouse ? pdfRoot.controlHoverBg : pdfRoot.controlBg)
                    RowLayout {
                        id: hlBtnRow
                        anchors.centerIn: parent
                        spacing: pdfToolbar.iconOnlyActions ? 0 : (pdfToolbar.compactToolbar ? 3 : 5)
                        MaterialSymbol {
                            text: "ink_highlighter"
                            iconSize: 14
                            color: pdfRoot.showTextDrawer ? pdfRoot.accentFg : pdfRoot.accentBg
                        }
                        StyledText {
                            visible: !pdfToolbar.iconOnlyActions
                            text: Translation.tr("Highlight Text")
                            horizontalAlignment: Text.AlignHCenter
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: pdfRoot.showTextDrawer ? pdfRoot.accentFg : pdfRoot.textPrimary
                        }
                    }
                    MouseArea {
                        id: hlHover
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            pdfRoot.showTextDrawer = !pdfRoot.showTextDrawer;
                            if (pdfRoot.showTextDrawer && pdfRoot.nexus)
                                pdfRoot.nexus.pdfExtractPageText(pdfRoot.curPage);
                        }
                    }
                    StyledToolTip { text: Translation.tr("Highlight Text") }
                }

                // External open button
                Rectangle {
                    objectName: "nexusPdfExternalButton"
                    implicitHeight: 28
                    implicitWidth: pdfToolbar.iconOnlyActions ? 26 : (extBtnRow.implicitWidth + (pdfToolbar.compactToolbar ? 10 : 16))
                    radius: 7
                    color: extHover.containsMouse ? pdfRoot.controlHoverBg : pdfRoot.controlBg
                    RowLayout {
                        id: extBtnRow
                        anchors.centerIn: parent
                        spacing: pdfToolbar.iconOnlyActions ? 0 : (pdfToolbar.compactToolbar ? 3 : 4)
                        MaterialSymbol {
                            text: "open_in_new"
                            iconSize: 14
                            color: pdfRoot.textMuted
                        }
                        StyledText {
                            visible: !pdfToolbar.iconOnlyActions
                            text: Translation.tr("External")
                            horizontalAlignment: Text.AlignHCenter
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: pdfRoot.textPrimary
                        }
                    }
                    MouseArea {
                        id: extHover
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: if (pdfRoot.nexus && pdfRoot.nexus.currentDoc?.absPath) pdfRoot.nexus.openExternally(String(pdfRoot.nexus.currentDoc.absPath))
                    }
                    StyledToolTip { text: Translation.tr("Open externally") }
                }
            }
        }

        // Continuous multi-page scroll view + optional Highlight drawer (full-height under floating bar)
        SplitView {
            z: 1
            anchors.fill: parent
            orientation: Qt.Horizontal
            handle: Rectangle {
                implicitWidth: 4
                implicitHeight: 4
                color: SplitHandle.hovered || SplitHandle.pressed
                    ? Qt.alpha(pdfRoot.accentBg, 0.45)
                    : Qt.alpha(pdfRoot.textMuted, 0.14)
            }

            ListView {
                id: pdfPageList
                objectName: "nexusPdfPageList"
                SplitView.fillWidth: true
                SplitView.fillHeight: true
                clip: true
                spacing: 14
                topMargin: 8
                bottomMargin: 16
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.AutoFlickIfNeeded
                cacheBuffer: Math.max(900, Math.round(height * 1.5))
                model: pdfRoot.totalPages

                readonly property real pageTargetWidth: {
                    const dpi = Math.max(72, Math.min(288, Number(pdfRoot.nexus?.pdfDpi ?? 150)));
                    const baseFitW = Math.max(220, pdfPageList.width - 36);
                    return Math.max(220, Math.round(baseFitW * (dpi / 150.0)));
                }
                readonly property real pageTargetHeight: {
                    const aspect = Math.max(0.5, Math.min(2.4, Number(pdfRoot.nexus?.pdfPageAspect ?? 1.414)));
                    return Math.max(240, Math.round(pageTargetWidth * aspect));
                }
                contentWidth: Math.max(width, pageTargetWidth + 32)

                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }

                onContentYChanged: if (!pdfRoot._programmaticScroll) pageSyncTimer.restart()

                WheelHandler {
                    acceptedModifiers: Qt.ControlModifier
                    onWheel: wheel => {
                        if (!pdfRoot.nexus)
                            return;
                        const curDpi = Number(pdfRoot.nexus.pdfDpi ?? 150);
                        const nextDpi = wheel.angleDelta.y > 0
                            ? Math.min(270, curDpi + 30)
                            : Math.max(90, curDpi - 30);
                        pdfRoot._zoomToDpi(nextDpi);
                        wheel.accepted = true;
                    }
                }

                delegate: Item {
                    id: pdfPageDelegate
                    required property int index
                    readonly property int pageNum: index + 1
                    readonly property int _cacheRev: Number(pdfRoot.nexus?.pdfCacheRevision ?? 0)
                    readonly property int _activeDpi: Number(pdfRoot.nexus?.pdfDpi ?? 150)
                    readonly property string pageUrl: {
                        void(_cacheRev);
                        void(_activeDpi);
                        if (!pdfRoot.nexus)
                            return "";
                        if (typeof pdfRoot.nexus.pdfPageUrlFor === "function") {
                            const hit = String(pdfRoot.nexus.pdfPageUrlFor(pdfPageDelegate.pageNum) ?? "");
                            if (hit.length > 0)
                                return hit;
                        }
                        if (pdfPageDelegate.pageNum === pdfRoot.curPage)
                            return String(pdfRoot.nexus.pdfPageImageUrl ?? "");
                        return "";
                    }

                    width: Math.max(pdfPageList.width, pdfPageList.pageTargetWidth + 32)
                    height: pdfPageList.pageTargetHeight

                    function _ensureRendered(): void {
                        if (pdfRoot.nexus && typeof pdfRoot.nexus.pdfRequestPageRender === "function" && pageUrl.length === 0) {
                            pdfRoot.nexus.pdfRequestPageRender(pdfPageDelegate.pageNum, pdfPageDelegate.pageNum === pdfRoot.curPage);
                        }
                    }

                    Component.onCompleted: _ensureRendered()
                    on_ActiveDpiChanged: _ensureRendered()
                    Connections {
                        target: pdfRoot.nexus
                        ignoreUnknownSignals: true
                        function onPdfLastTargetChanged(): void {
                            pdfPageDelegate._ensureRendered();
                        }
                    }

                    Rectangle {
                        id: pageFrame
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        width: pdfPageList.pageTargetWidth
                        height: pdfPageList.pageTargetHeight
                        radius: 6
                        color: pdfRoot.toolbarBg
                        clip: true

                        StyledText {
                            visible: pageImg.status !== Image.Ready
                            anchors.centerIn: parent
                            text: Translation.tr("Rendering page %1…").arg(pdfPageDelegate.pageNum)
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: pdfRoot.textMuted
                        }

                        Image {
                            id: pageImg
                            anchors.fill: parent
                            source: pdfPageDelegate.pageUrl
                            sourceSize.width: Math.max(64, Math.min(2400, Math.ceil((Math.max(1, pageFrame.width) * 2) / 64) * 64))
                            asynchronous: true
                            cache: false
                            smooth: true
                            mipmap: true
                            fillMode: Image.PreserveAspectFit
                        }

                        Rectangle {
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 8
                            height: 20
                            implicitWidth: pgNumChip.implicitWidth + 12
                            radius: 10
                            color: Qt.alpha(pdfRoot.bgBase, 0.82)
                            StyledText {
                                id: pgNumChip
                                anchors.centerIn: parent
                                text: String(pdfPageDelegate.pageNum)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: pdfRoot.textPrimary
                            }
                        }
                    }
                }
            }

            Rectangle {
                visible: pdfRoot.showTextDrawer
                SplitView.preferredWidth: 320
                SplitView.minimumWidth: 220
                SplitView.fillHeight: true
                radius: 10
                color: pdfRoot.toolbarBg

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 8

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Page %1 Text · Select & Capture Highlight").arg(pdfRoot.curPage)
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: pdfRoot.textPrimary
                        elide: Text.ElideRight
                    }

                    RowLayout {
                        visible: pdfRoot.searchOpen
                        Layout.fillWidth: true
                        spacing: 6

                        TextField {
                            id: pdfSearchField
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            implicitHeight: 28
                            placeholderText: Translation.tr("Find in PDF (Enter for all pages)...")
                            color: pdfRoot.textPrimary
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            onTextChanged: pdfRoot.searchQuery = text
                            onAccepted: {
                                const q = String(pdfRoot.searchQuery ?? "").trim();
                                if (q.length === 0)
                                    return;
                                pdfRoot.searchAllPages = true;
                                if (pdfRoot.nexus && typeof pdfRoot.nexus.pdfSearchDocument === "function")
                                    pdfRoot.nexus.pdfSearchDocument(q);
                            }
                            background: Rectangle { radius: 7; color: pdfRoot.bgBase }
                        }

                        Rectangle {
                            height: 28
                            implicitWidth: allPagesLabel.implicitWidth + 16
                            radius: 7
                            color: pdfRoot.searchAllPages ? pdfRoot.accentBg : pdfRoot.controlBg
                            StyledText {
                                id: allPagesLabel
                                anchors.centerIn: parent
                                text: Translation.tr("All Pages")
                                horizontalAlignment: Text.AlignHCenter
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: pdfRoot.searchAllPages ? Font.DemiBold : Font.Normal
                                color: pdfRoot.searchAllPages ? pdfRoot.accentFg : pdfRoot.textPrimary
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    pdfRoot.searchAllPages = !pdfRoot.searchAllPages;
                                    if (pdfRoot.searchAllPages && pdfRoot.nexus && typeof pdfRoot.nexus.pdfSearchDocument === "function")
                                        pdfRoot.nexus.pdfSearchDocument(pdfRoot.searchQuery);
                                }
                            }
                        }
                    }

                    ListView {
                        visible: pdfRoot.searchOpen && pdfRoot.searchAllPages && (pdfRoot.nexus?.pdfSearchResults?.length ?? 0) > 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(160, contentHeight)
                        clip: true
                        spacing: 4
                        model: pdfRoot.nexus?.pdfSearchResults ?? []
                        delegate: Rectangle {
                            required property var modelData
                            width: ListView.view.width
                            implicitHeight: hitCol.implicitHeight + 10
                            radius: 6
                            color: pdfRoot.bgBase
                            ColumnLayout {
                                id: hitCol
                                anchors.fill: parent
                                anchors.margins: 5
                                spacing: 2
                                StyledText {
                                    text: Translation.tr("Page %1").arg(modelData.page)
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: Font.Bold
                                    color: pdfRoot.accentBg
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: String(modelData.snippet ?? "")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: pdfRoot.textPrimary
                                    wrapMode: Text.WordWrap
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (pdfRoot.nexus) pdfRoot.nexus.pdfLoadPage(Number(modelData.page))
                            }
                        }
                    }

                    ScrollView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        TextArea {
                            id: extractedArea
                            readonly property string matchedContent: {
                                const raw = String(pdfRoot.nexus?.pdfExtractedText ?? "");
                                const q = String(pdfRoot.searchQuery ?? "").trim().toLowerCase();
                                if (!q || pdfRoot.searchAllPages)
                                    return raw;
                                const matched = raw.split("\n").filter(ln => ln.toLowerCase().includes(q));
                                return matched.join("\n");
                            }
                            readonly property bool hasRealMatches: matchedContent.trim().length > 0
                            readOnly: true
                            selectByMouse: true
                            wrapMode: TextEdit.Wrap
                            text: {
                                const q = String(pdfRoot.searchQuery ?? "").trim();
                                if (q && !pdfRoot.searchAllPages && !hasRealMatches)
                                    return Translation.tr("No matches on page %1").arg(pdfRoot.curPage);
                                return matchedContent;
                            }
                            color: pdfRoot.textPrimary
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            background: Rectangle { radius: 7; color: pdfRoot.bgBase }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            objectName: "nexusPdfCaptureHighlightButton"
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            height: 32; radius: 8
                            color: pdfRoot.accentBg
                            StyledText {
                                anchors.centerIn: parent
                                text: Translation.tr("Highlight -> Note")
                                horizontalAlignment: Text.AlignHCenter
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: pdfRoot.accentFg
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!pdfRoot.nexus || !extractedArea.hasRealMatches) return;
                                    const sel = extractedArea.selectedText.trim() || extractedArea.matchedContent.trim().slice(0, 320);
                                    if (sel)
                                        pdfRoot.nexus.capturePdfHighlight(sel, "", pdfRoot.curPage);
                                }
                            }
                        }

                        Rectangle {
                            objectName: "nexusPdfToFlashcardButton"
                            height: 32
                            implicitWidth: flashBtnTxt.implicitWidth + 20
                            radius: 8
                            color: pdfRoot.controlBg
                            StyledText {
                                id: flashBtnTxt
                                anchors.centerIn: parent
                                text: Translation.tr("-> Flashcard")
                                horizontalAlignment: Text.AlignHCenter
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: pdfRoot.textPrimary
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!pdfRoot.nexus || !extractedArea.hasRealMatches || typeof pdfRoot.nexus.sendTextToSpacedRepetition !== "function")
                                        return;
                                    const sel = extractedArea.selectedText.trim() || extractedArea.matchedContent.trim().slice(0, 240);
                                    if (sel)
                                        pdfRoot.nexus.sendTextToSpacedRepetition(sel, "", sel.indexOf("{{c") !== -1);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
