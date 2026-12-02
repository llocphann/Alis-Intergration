import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: pdfRoot
    property var nexus: null
    property var settledColors: null

    property bool showTextDrawer: false
    property bool searchOpen: false
    property bool searchAllPages: false
    property string searchQuery: ""
    readonly property int totalPages: Math.max(1, Number(nexus?.pdfInfo?.pages ?? 1))
    readonly property int curPage: Math.max(1, Number(nexus?.pdfCurrentPage ?? 1))

    onCurPageChanged: {
        if (pdfRoot.showTextDrawer && pdfRoot.nexus)
            pdfRoot.nexus.pdfExtractPageText(pdfRoot.curPage);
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
        } else if (!pdfSearchField.activeFocus && !jumpPageField.activeFocus && (event.key === Qt.Key_Left || event.key === Qt.Key_PageUp)) {
            if (pdfRoot.nexus && pdfRoot.curPage > 1) pdfRoot.nexus.pdfLoadPage(pdfRoot.curPage - 1);
            event.accepted = true;
        } else if (!pdfSearchField.activeFocus && !jumpPageField.activeFocus && (event.key === Qt.Key_Right || event.key === Qt.Key_PageDown)) {
            if (pdfRoot.nexus && pdfRoot.curPage < pdfRoot.totalPages) pdfRoot.nexus.pdfLoadPage(pdfRoot.curPage + 1);
            event.accepted = true;
        }
    }

    color: settledColors?.colLayer0 ?? Appearance.colors.colLayer0
    radius: 10
    clip: true

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        // PDF Controls bar
        Rectangle {
            Layout.fillWidth: true
            height: 40
            radius: 8
            color: pdfRoot.settledColors?.colLayer1 ?? Appearance.colors.colLayer1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 8

                MaterialSymbol {
                    text: "picture_as_pdf"
                    iconSize: 18
                    color: pdfRoot.settledColors?.colPrimary ?? Appearance.colors.colPrimary
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: String(pdfRoot.nexus?.pdfInfo?.title ?? pdfRoot.nexus?.currentDoc?.title ?? "PDF Document")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: pdfRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1
                    elide: Text.ElideRight
                }

                Rectangle {
                    height: 26; width: 28; radius: 6
                    color: pdfRoot.settledColors?.colLayer0 ?? Appearance.colors.colLayer0
                    MaterialSymbol { anchors.centerIn: parent; text: "chevron_left"; iconSize: 16; color: pdfRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1 }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (pdfRoot.nexus && pdfRoot.curPage > 1) pdfRoot.nexus.pdfLoadPage(pdfRoot.curPage - 1)
                    }
                }

                TextField {
                    id: jumpPageField
                    objectName: "nexusPdfJumpPageField"
                    Layout.preferredWidth: 44
                    implicitHeight: 26
                    horizontalAlignment: TextInput.AlignHCenter
                    selectByMouse: true
                    validator: IntValidator { bottom: 1; top: pdfRoot.totalPages }
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: pdfRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1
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
                        radius: 6
                        color: pdfRoot.settledColors?.colLayer0 ?? Appearance.colors.colLayer0
                        border.width: jumpPageField.activeFocus ? 1 : 0
                        border.color: pdfRoot.settledColors?.colPrimary ?? Appearance.colors.colPrimary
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
                    color: pdfRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1
                }

                Rectangle {
                    height: 26; width: 28; radius: 6
                    color: pdfRoot.settledColors?.colLayer0 ?? Appearance.colors.colLayer0
                    MaterialSymbol { anchors.centerIn: parent; text: "chevron_right"; iconSize: 16; color: pdfRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1 }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (pdfRoot.nexus && pdfRoot.curPage < pdfRoot.totalPages) pdfRoot.nexus.pdfLoadPage(pdfRoot.curPage + 1)
                    }
                }

                Rectangle {
                    height: 26; width: 26; radius: 6
                    color: pdfRoot.settledColors?.colLayer0 ?? Appearance.colors.colLayer0
                    StyledText { anchors.centerIn: parent; text: "-"; horizontalAlignment: Text.AlignHCenter; font.pixelSize: Appearance.font.pixelSize.normal; color: pdfRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1 }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: if (pdfRoot.nexus) pdfRoot.nexus.pdfLoadPage(pdfRoot.curPage, Math.max(90, pdfRoot.nexus.pdfDpi - 30))
                    }
                }

                StyledText {
                    text: String(Math.round((pdfRoot.nexus?.pdfDpi ?? 150) / 1.5)) + "%"
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: pdfRoot.settledColors?.colSubtext ?? Appearance.colors.colSubtext
                }

                Rectangle {
                    height: 26; width: 26; radius: 6
                    color: pdfRoot.settledColors?.colLayer0 ?? Appearance.colors.colLayer0
                    StyledText { anchors.centerIn: parent; text: "+"; horizontalAlignment: Text.AlignHCenter; font.pixelSize: Appearance.font.pixelSize.normal; color: pdfRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1 }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: if (pdfRoot.nexus) pdfRoot.nexus.pdfLoadPage(pdfRoot.curPage, Math.min(270, pdfRoot.nexus.pdfDpi + 30))
                    }
                }

                Rectangle {
                    height: 26; width: 92; radius: 6
                    color: pdfRoot.showTextDrawer
                        ? (pdfRoot.settledColors?.colPrimary ?? Appearance.colors.colPrimary)
                        : (pdfRoot.settledColors?.colSecondaryContainer ?? Appearance.colors.colSecondaryContainer)
                    StyledText {
                        anchors.centerIn: parent
                        text: Translation.tr("Highlight Text")
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: pdfRoot.showTextDrawer
                            ? (pdfRoot.settledColors?.colOnPrimary ?? Appearance.colors.colOnPrimary)
                            : (pdfRoot.settledColors?.colPrimary ?? Appearance.colors.colPrimary)
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            pdfRoot.showTextDrawer = !pdfRoot.showTextDrawer;
                            if (pdfRoot.showTextDrawer && pdfRoot.nexus)
                                pdfRoot.nexus.pdfExtractPageText(pdfRoot.curPage);
                        }
                    }
                }

                Rectangle {
                    height: 26; width: 64; radius: 6
                    color: pdfRoot.settledColors?.colLayer0 ?? Appearance.colors.colLayer0
                    StyledText {
                        anchors.centerIn: parent
                        text: Translation.tr("External")
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: pdfRoot.settledColors?.colSubtext ?? Appearance.colors.colSubtext
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: if (pdfRoot.nexus && pdfRoot.nexus.currentDoc?.absPath) pdfRoot.nexus.openExternally(String(pdfRoot.nexus.currentDoc.absPath))
                    }
                }
            }
        }

        // Page image + optional Highlight drawer
        SplitView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            orientation: Qt.Horizontal

            ScrollView {
                id: pdfScroll
                SplitView.fillWidth: true
                SplitView.fillHeight: true
                clip: true

                Item {
                    readonly property real viewportW: Math.max(200, pdfScroll.availableWidth)
                    readonly property real viewportH: Math.max(200, pdfScroll.availableHeight)
                    readonly property real targetPageW: {
                        const dpi = Math.max(60, Math.min(360, Number(pdfRoot.nexus?.pdfDpi ?? 150)))
                        const baseFitW = Math.max(200, viewportW - 24)
                        return Math.max(200, Math.round(baseFitW * (dpi / 150.0)))
                    }
                    readonly property real targetPageH: (pageImage.sourceSize.width > 0 && pageImage.sourceSize.height > 0)
                        ? Math.round(targetPageW * (pageImage.sourceSize.height / pageImage.sourceSize.width))
                        : Math.max(200, pageImage.implicitHeight)
                    width: Math.max(viewportW, targetPageW + 24)
                    height: Math.max(viewportH, targetPageH + 24)

                    WheelHandler {
                        acceptedModifiers: Qt.ControlModifier
                        onWheel: wheel => {
                            if (!pdfRoot.nexus) return;
                            const curDpi = Number(pdfRoot.nexus.pdfDpi ?? 150);
                            const nextDpi = wheel.angleDelta.y > 0
                                ? Math.min(270, curDpi + 30)
                                : Math.max(90, curDpi - 30);
                            if (nextDpi !== curDpi)
                                pdfRoot.nexus.pdfLoadPage(pdfRoot.curPage, nextDpi);
                            wheel.accepted = true;
                        }
                    }

                    Image {
                        id: pageImage
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.topMargin: 12
                        source: String(pdfRoot.nexus?.pdfPageImageUrl ?? "")
                        asynchronous: true
                        cache: false
                        smooth: true
                        fillMode: Image.PreserveAspectFit
                        width: parent.targetPageW
                        height: parent.targetPageH
                    }

                    StyledText {
                        visible: Boolean(pdfRoot.nexus?.pdfBusy) && !pdfRoot.nexus?.pdfPageImageUrl
                        anchors.centerIn: parent
                        text: "Rendering PDF page…"
                        color: pdfRoot.settledColors?.colSubtext ?? Appearance.colors.colSubtext
                    }
                }
            }

            Rectangle {
                visible: pdfRoot.showTextDrawer
                SplitView.preferredWidth: 320
                SplitView.minimumWidth: 220
                SplitView.fillHeight: true
                radius: 8
                color: pdfRoot.settledColors?.colLayer1 ?? Appearance.colors.colLayer1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6

                    StyledText {
                        text: Translation.tr("Page %1 Text · Select & Capture Highlight").arg(pdfRoot.curPage)
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: pdfRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1
                    }

                    RowLayout {
                        visible: pdfRoot.searchOpen
                        Layout.fillWidth: true
                        spacing: 6

                        TextField {
                            id: pdfSearchField
                            Layout.fillWidth: true
                            implicitHeight: 28
                            placeholderText: Translation.tr("Find in PDF (Enter for all pages)...")
                            color: pdfRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            onTextChanged: pdfRoot.searchQuery = text
                            onAccepted: {
                                if (pdfRoot.searchAllPages && pdfRoot.nexus && typeof pdfRoot.nexus.pdfSearchDocument === "function")
                                    pdfRoot.nexus.pdfSearchDocument(pdfRoot.searchQuery);
                            }
                            background: Rectangle { radius: 6; color: pdfRoot.settledColors?.colLayer0 ?? Appearance.colors.colLayer0 }
                        }

                        Rectangle {
                            height: 28; width: 68; radius: 6
                            color: pdfRoot.searchAllPages
                                ? (pdfRoot.settledColors?.colPrimary ?? Appearance.colors.colPrimary)
                                : (pdfRoot.settledColors?.colLayer0 ?? Appearance.colors.colLayer0)
                            StyledText {
                                anchors.centerIn: parent
                                text: Translation.tr("All Pages")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: pdfRoot.searchAllPages ? Font.DemiBold : Font.Normal
                                color: pdfRoot.searchAllPages
                                    ? (pdfRoot.settledColors?.colOnPrimary ?? Appearance.colors.colOnPrimary)
                                    : (pdfRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1)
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
                            color: pdfRoot.settledColors?.colLayer0 ?? Appearance.colors.colLayer0
                            ColumnLayout {
                                id: hitCol
                                anchors.fill: parent
                                anchors.margins: 5
                                spacing: 2
                                StyledText {
                                    text: Translation.tr("Page %1").arg(modelData.page)
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: Font.Bold
                                    color: pdfRoot.settledColors?.colPrimary ?? Appearance.colors.colPrimary
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: String(modelData.snippet ?? "")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: pdfRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1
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
                            color: pdfRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            background: Rectangle { radius: 6; color: pdfRoot.settledColors?.colLayer0 ?? Appearance.colors.colLayer0 }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            Layout.fillWidth: true
                            height: 30; radius: 8
                            color: pdfRoot.settledColors?.colPrimary ?? Appearance.colors.colPrimary
                            StyledText {
                                anchors.centerIn: parent
                                text: Translation.tr("Highlight -> Note")
                                horizontalAlignment: Text.AlignHCenter
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: pdfRoot.settledColors?.colOnPrimary ?? Appearance.colors.colOnPrimary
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
                            Layout.preferredWidth: 108
                            height: 30; radius: 8
                            color: pdfRoot.settledColors?.colSecondaryContainer ?? Appearance.colors.colSecondaryContainer
                            StyledText {
                                anchors.centerIn: parent
                                text: Translation.tr("-> Flashcard")
                                horizontalAlignment: Text.AlignHCenter
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: pdfRoot.settledColors?.colPrimary ?? Appearance.colors.colPrimary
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
