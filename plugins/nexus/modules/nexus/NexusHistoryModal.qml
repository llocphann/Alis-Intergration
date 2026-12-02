import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: historyRoot
    property var nexus: null
    property var settledColors: null
    property string confirmRestoreRevId: ""

    visible: Boolean(nexus?.historyModalOpen ?? false)
    focus: visible
    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, 0.52)
    z: 96

    onVisibleChanged: {
        confirmRestoreRevId = ""
        if (visible)
            forceActiveFocus()
    }

    Keys.onEscapePressed: event => {
        if (historyRoot.confirmRestoreRevId.length > 0) {
            historyRoot.confirmRestoreRevId = ""
            event.accepted = true
            return
        }
        if (historyRoot.nexus)
            historyRoot.nexus.historyModalOpen = false
        event.accepted = true
    }

    readonly property var diffLines: {
        const raw = String(historyRoot.nexus?.historyDiffText ?? "")
        if (!raw.length)
            return []
        return raw.split(/\r?\n/)
    }

    MouseArea {
        anchors.fill: parent
        onClicked: if (historyRoot.nexus) historyRoot.nexus.historyModalOpen = false
    }

    Rectangle {
        id: modalBox
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 920)
        height: Math.min(parent.height - 48, 640)
        radius: 14
        color: historyRoot.settledColors?.colLayer1 ?? Appearance.colors.colLayer1

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                MaterialSymbol {
                    text: "history"
                    iconSize: 18
                    color: historyRoot.settledColors?.colPrimary ?? Appearance.colors.colPrimary
                }

                StyledText {
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    text: Translation.tr("Version History") + " · " + String(historyRoot.nexus?.currentPath ?? "")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: historyRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1
                    elide: Text.ElideRight
                }

                Rectangle {
                    height: 28; width: Math.max(96, snapBtnText.implicitWidth + 20); radius: 8
                    color: historyRoot.settledColors?.colSecondaryContainer ?? Appearance.colors.colSecondaryContainer
                    StyledText {
                        id: snapBtnText
                        anchors.centerIn: parent
                        text: Translation.tr("Take Snapshot")
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: historyRoot.settledColors?.colPrimary ?? Appearance.colors.colPrimary
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: if (historyRoot.nexus) historyRoot.nexus.snapshotCurrentNote("Manual snapshot")
                    }
                }

                Rectangle {
                    readonly property string activeRev: String(historyRoot.nexus?.historySelectedRevId ?? "")
                    readonly property bool armed: activeRev.length > 0 && historyRoot.confirmRestoreRevId === activeRev
                    visible: activeRev.length > 0
                    height: 28; width: Math.max(108, restoreBtnText.implicitWidth + 20); radius: 8
                    color: armed
                        ? Appearance.colors.colError
                        : (historyRoot.settledColors?.colPrimary ?? Appearance.colors.colPrimary)
                    StyledText {
                        id: restoreBtnText
                        anchors.centerIn: parent
                        text: parent.armed ? Translation.tr("Confirm Restore?") : Translation.tr("Restore Revision")
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: parent.armed
                            ? Appearance.colors.colOnError
                            : (historyRoot.settledColors?.colOnPrimary ?? Appearance.colors.colOnPrimary)
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!historyRoot.nexus)
                                return
                            const rev = String(historyRoot.nexus.historySelectedRevId ?? "")
                            if (!rev.length)
                                return
                            if (historyRoot.confirmRestoreRevId !== rev) {
                                historyRoot.confirmRestoreRevId = rev
                                return
                            }
                            historyRoot.confirmRestoreRevId = ""
                            historyRoot.nexus.restoreNoteRevision(rev)
                        }
                    }
                }

                Rectangle {
                    visible: historyRoot.confirmRestoreRevId.length > 0
                    height: 28; width: 64; radius: 8
                    color: historyRoot.settledColors?.colLayer2 ?? Appearance.colors.colLayer2
                    StyledText {
                        anchors.centerIn: parent
                        text: Translation.tr("Cancel")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: historyRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: historyRoot.confirmRestoreRevId = ""
                    }
                }

                Rectangle {
                    height: 28; width: 28; radius: 8
                    color: historyRoot.settledColors?.colLayer0 ?? Appearance.colors.colLayer0
                    MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 16; color: historyRoot.settledColors?.colSubtext ?? Appearance.colors.colSubtext }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (historyRoot.nexus) historyRoot.nexus.historyModalOpen = false }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 10

                // Revision List
                Rectangle {
                    Layout.preferredWidth: Math.min(260, Math.max(170, Math.round(modalBox.width * 0.30)))
                    Layout.fillHeight: true
                    radius: 8
                    color: historyRoot.settledColors?.colLayer0 ?? Appearance.colors.colLayer0

                    ListView {
                        anchors.fill: parent; anchors.margins: 6
                        clip: true
                        spacing: 4
                        model: historyRoot.nexus?.historyRevisions ?? []
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool selected: String(historyRoot.nexus?.historySelectedRevId ?? "") === String(modelData.revId ?? "")
                            width: ListView.view.width
                            height: 50; radius: 6
                            color: selected
                                ? (historyRoot.settledColors?.colSecondaryContainer ?? Appearance.colors.colSecondaryContainer)
                                : (historyRoot.settledColors?.colLayer1 ?? Appearance.colors.colLayer1)
                            ColumnLayout {
                                anchors.fill: parent; anchors.margins: 6; spacing: 2
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 6
                                    StyledText {
                                        text: String(modelData.source ?? "") === "git" ? "GIT" : "SNAP"
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Bold
                                        color: historyRoot.settledColors?.colPrimary ?? Appearance.colors.colPrimary
                                    }
                                    StyledText {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0
                                        text: String(modelData.displayTime ?? modelData.timestamp ?? "")
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: historyRoot.settledColors?.colSubtext ?? Appearance.colors.colSubtext
                                        elide: Text.ElideRight
                                    }
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: String(modelData.summary ?? "")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: historyRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1
                                    elide: Text.ElideRight
                                }
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    historyRoot.confirmRestoreRevId = ""
                                    if (historyRoot.nexus && modelData.revId)
                                        historyRoot.nexus.diffNoteRevision(String(modelData.revId))
                                }
                            }
                        }
                    }
                }

                // Color-coded Unified Diff Viewer
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 8
                    color: historyRoot.settledColors?.colLayer0 ?? Appearance.colors.colLayer0
                    clip: true

                    ListView {
                        id: diffLinesView
                        anchors.fill: parent
                        anchors.margins: 8
                        clip: true
                        visible: historyRoot.diffLines.length > 0
                        model: historyRoot.diffLines
                        delegate: Rectangle {
                            required property var modelData
                            readonly property string lineStr: String(modelData ?? "")
                            readonly property bool isAdd: lineStr.startsWith("+") && !lineStr.startsWith("+++")
                            readonly property bool isDel: lineStr.startsWith("-") && !lineStr.startsWith("---")
                            readonly property bool isHunk: lineStr.startsWith("@@") || lineStr.startsWith("+++") || lineStr.startsWith("---")
                            width: Math.max(120, diffLinesView.width)
                            height: Math.max(19, lineText.contentHeight + 4)
                            color: isAdd ? Qt.rgba(0.18, 0.72, 0.36, 0.14)
                                : isDel ? Qt.rgba(0.88, 0.25, 0.25, 0.14)
                                : isHunk ? Qt.alpha(historyRoot.settledColors?.colPrimary ?? Appearance.colors.colPrimary, 0.10)
                                : "transparent"

                            TextEdit {
                                id: lineText
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 4
                                anchors.rightMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                readOnly: true
                                selectByMouse: true
                                wrapMode: TextEdit.WrapAnywhere
                                text: parent.lineStr
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: parent.isAdd ? "#4ade80"
                                    : parent.isDel ? "#f87171"
                                    : parent.isHunk ? (historyRoot.settledColors?.colPrimary ?? Appearance.colors.colPrimary)
                                    : (historyRoot.settledColors?.colOnLayer1 ?? Appearance.colors.colOnLayer1)
                            }
                        }
                    }

                    StyledText {
                        anchors.centerIn: parent
                        visible: historyRoot.diffLines.length === 0
                        text: historyRoot.nexus?.historyLoading
                            ? Translation.tr("Loading revision diff...")
                            : Translation.tr("Select a snapshot or commit on the left to inspect diff.")
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: historyRoot.settledColors?.colSubtext ?? Appearance.colors.colSubtext
                    }
                }
            }
        }
    }
}
