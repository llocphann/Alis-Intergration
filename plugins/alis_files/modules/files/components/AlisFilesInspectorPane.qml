pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "." as LocalComp

Item {
    id: inspectorPaneRoot
    property var hostRoot: null
    readonly property var root: hostRoot
    property alias previewFlick: previewFlick
    property alias propsScroll: propsScroll
    property alias verifyHashField: verifyHashField
    property alias companionAsidePane: companionAsidePane
    property alias companionAsideLoader: companionAsideLoader
    property alias companionFallbackInput: companionFallbackInput
    component HeadToolButton: LocalComp.AlisFilesHeadToolButton {}
    component AlisFileArt: LocalComp.AlisFilesFileArt {}
    component PropsRow: RowLayout {
        id: prRow
        property string labelText: ""
        property string valueText: ""
        property bool copyable: false
        property string copyValue: ""
        property var filesRef: null
        Layout.fillWidth: true
        spacing: 6
        StyledText {
            Layout.preferredWidth: 58
            Layout.alignment: Qt.AlignTop
            text: prRow.labelText
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
            elide: Text.ElideRight
        }
        StyledText {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            wrapMode: Text.WrapAnywhere
            text: prRow.valueText
            font.pixelSize: Appearance.font.pixelSize.smaller
        }
        HeadToolButton {
            visible: prRow.copyable && prRow.copyValue.length > 0
            implicitWidth: 22
            implicitHeight: 22
            buttonRadius: 6
            iconName: "content_copy"
            btnIconSize: 13
            StyledToolTip { text: Translation.tr("Copy path") }
            onClicked: {
                Quickshell.clipboardText = prRow.copyValue;
                if (prRow.filesRef) prRow.filesRef.showToast("Copied path", false);
            }
        }
    }

    anchors.fill: parent

    onVisibleChanged: {
        if (visible)
            if (root) root.schedulePropsLoad();
    }

    Item {
        id: inspSplitCol
        anchors.fill: parent

        // Top Independent Card: Preview Pane
        Rectangle {
            id: previewHalf
            visible: root.activePropsTab !== "companion"
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            radius: 16
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: root.focusedRegion === "preview"
                ? Qt.alpha(Appearance.colors.colOnSurface, 0.14)
                : "transparent"
            clip: true

            TapHandler {
                onTapped: root.focusRegion("preview")
            }
            readonly property int minTopH: 164
            readonly property int minBotH: 180
            readonly property int availH: Math.max(minTopH + minBotH, inspSplitCol.height - inspVertDivider.height)
            readonly property int maxTopH: Math.max(minTopH, availH - minBotH)
            height: Math.max(minTopH, Math.min(maxTopH, Math.round(availH * (root.files?.inspectorPreviewRatio ?? 0.38))))

            Flickable {
                id: previewFlick
                anchors.fill: parent
                anchors.margins: 10
                contentHeight: previewCol.implicitHeight
                clip: true

                ColumnLayout {
                    id: previewCol
                    width: previewFlick.width
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.max(72, Math.min(144, previewHalf.height - 108))
                        radius: 12
                        color: Appearance.colors.colLayer2
                        clip: true
                        readonly property string previewPath: root.activeEntry ? String(root.files?.thumbMap?.[String(root.activeEntry.path)] ?? "") : ""

                        Image {
                            anchors.fill: parent
                            visible: parent.previewPath.length > 0
                            source: parent.previewPath.length > 0 ? root._pathToFileUrl(parent.previewPath) : ""
                            autoTransform: true
                            sourceSize.width: 512
                            sourceSize.height: 512
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: false
                        }
                        AlisFileArt {
                            anchors.centerIn: parent
                            visible: parent.previewPath.length === 0
                            entry: root.activeEntry ?? ({
                                is_dir: true,
                                is_broken_symlink: false,
                                name: root._tabTitleForInspector(),
                                path: root.activePath
                            })
                            artSize: Math.max(44, Math.min(92, Math.round(parent.height * 0.72)))
                            kindIcon: root.activeEntry ? root.iconForEntry(root.activeEntry) : "folder"
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.activeEntry ? String(root.activeEntry.name)
                            : (root.selectedPaths.length > 1 ? (root.selectedPaths.length + " items selected") : root._tabTitleForInspector())
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        wrapMode: Text.Wrap
                    }
                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.activeEntry
                            ? (String(root.activeEntry.kind_label) + (root.activeEntry.is_dir ? "" : (" · " + String(root.activeEntry.size_label))))
                            : (root.selectedPaths.length > 1
                                ? (root.selectedPaths.length + " items selected")
                                : ("Folder  •  " + root.entries.length + (root.entries.length === 1 ? " item" : " items")))
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                        elide: Text.ElideRight
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        enabled: root.inspectEntry !== null

                        Repeater {
                            model: [
                                { label: root.entryIsExecutable(root.inspectEntry) ? Translation.tr("Execute") : Translation.tr("Open"), action: "open" },
                                { label: Translation.tr("Preview"), action: "preview" }
                            ]
                            delegate: RippleButton {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                implicitHeight: 28
                                buttonRadius: 14
                                colBackground: Appearance.colors.colLayer2
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                contentItem: Item {
                                    anchors.fill: parent
                                    StyledText {
                                        anchors.centerIn: parent
                                        width: parent.width - 8
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: modelData.label
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        color: Appearance.colors.colOnSurface
                                        elide: Text.ElideRight
                                    }
                                }
                                onClicked: {
                                    if (!root.inspectEntry) return;
                                    if (modelData.action === "open")
                                        root.activateItem(root.inspectEntry);
                                    else if (modelData.action === "preview" && root.files)
                                        root.files.openQuickLook(root.inspectEntry);
                                }
                            }
                        }
                    }
                }
            }
        }

        // Clean Card Gap & Vertical Drag Handle
        Item {
            id: inspVertDivider
            visible: root.activePropsTab !== "companion"
            anchors.top: previewHalf.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 8
            z: 15

            Rectangle {
                anchors.centerIn: parent
                width: 42
                height: 3
                radius: 2
                opacity: (inspVertMouse.containsMouse || inspVertMouse.pressed) ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 130 } }
                color: Appearance.colors.colPrimary
            }
            MouseArea {
                id: inspVertMouse
                anchors.fill: parent
                anchors.topMargin: -3
                anchors.bottomMargin: -3
                hoverEnabled: true
                cursorShape: Qt.SplitVCursor
                property real _startRatio: 0.38
                property real _startY: 0
                onPressed: mouse => {
                    _startRatio = root.files?.inspectorPreviewRatio ?? 0.38;
                    _startY = mapToItem(inspSplitCol, 0, mouse.y).y;
                }
                onPositionChanged: mouse => {
                    if (!pressed || !root.files || inspSplitCol.height <= 120)
                        return;
                    const curY = mapToItem(inspSplitCol, 0, mouse.y).y;
                    const avail = Math.max(120, inspSplitCol.height - inspVertDivider.height);
                    root.files.setInspectorPreviewRatio(_startRatio + (curY - _startY) / avail);
                }
                onDoubleClicked: {
                    if (root.files)
                        root.files.setInspectorPreviewRatio(0.38);
                }
            }
        }

        // Bottom Independent Card: Always-Visible Live Properties Pane
        Rectangle {
            id: propsHalf
            anchors.top: root.activePropsTab === "companion" ? parent.top : inspVertDivider.bottom
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            radius: 16
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: root.focusedRegion === "properties"
                ? Qt.alpha(Appearance.colors.colOnSurface, 0.14)
                : "transparent"
            clip: true

            TapHandler {
                onTapped: root.focusRegion("properties")
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8

                // Responsive 4-tab bar
                Rectangle {
                    Layout.fillWidth: true
                    height: 30
                    radius: 10
                    color: Appearance.colors.colLayer0

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 3
                        spacing: 2

                        Repeater {
                            model: [
                                { id: "general", full: "General", short: "General", icon: "info" },
                                { id: "permissions", full: "Permissions", short: "Perms", icon: "lock" },
                                { id: "checksums", full: "Checksums", short: "Hash", icon: "fingerprint" },
                                { id: "details", full: "Details", short: "Details", icon: "list_alt" },
                                { id: "companion", full: "Companion", short: "AI", icon: "auto_awesome" }
                            ]
                            delegate: Rectangle {
                                id: propsTabBtn
                                required property var modelData
                                readonly property bool isTabActive: root.activePropsTab === propsTabBtn.modelData.id
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.minimumWidth: 0
                                radius: 7
                                color: propsTabBtn.isTabActive
                                    ? Appearance.colors.colLayer2
                                    : (propsTabMouse.containsMouse ? Qt.alpha(Appearance.colors.colLayer2, 0.5) : "transparent")

                                MaterialSymbol {
                                    visible: propsHalf.width < 245
                                    anchors.centerIn: parent
                                    text: propsTabBtn.modelData.icon
                                    iconSize: 15
                                    color: propsTabBtn.isTabActive ? Appearance.colors.colPrimary : Appearance.colors.colOnSurfaceVariant
                                }
                                StyledText {
                                    visible: propsHalf.width >= 245
                                    anchors.centerIn: parent
                                    width: parent.width - 4
                                    horizontalAlignment: Text.AlignHCenter
                                    text: propsHalf.width >= 330 ? Translation.tr(propsTabBtn.modelData.full) : Translation.tr(propsTabBtn.modelData.short)
                                    font.pixelSize: 11
                                    font.weight: propsTabBtn.isTabActive ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                    color: propsTabBtn.isTabActive ? Appearance.colors.colOnSurface : Appearance.colors.colOnSurfaceVariant
                                }
                                border.width: companionTabDropArea.containsDrag ? 1.5 : 0
                                border.color: Appearance.colors.colPrimary
                                Timer {
                                    id: companionTabSpringTimer
                                    interval: 300
                                    repeat: false
                                    onTriggered: {
                                        if (companionTabDropArea.containsDrag && propsTabBtn.modelData.id === "companion")
                                            root.activePropsTab = "companion";
                                    }
                                }
                                DropArea {
                                    id: companionTabDropArea
                                    objectName: "alisFilesCompanionTabDropArea"
                                    anchors.fill: parent
                                    enabled: propsTabBtn.modelData.id === "companion"
                                    onEntered: drag => {
                                        drag.accepted = false;
                                        if (root._extractDropPaths(drag).length > 0 && (drag.supportedActions & Qt.CopyAction) !== 0) {
                                            drag.accept(Qt.CopyAction);
                                            root.fileDragHoverTarget = "companion";
                                            companionTabSpringTimer.restart();
                                        }
                                    }
                                    onPositionChanged: drag => {
                                        drag.accepted = false;
                                        if (root._extractDropPaths(drag).length > 0 && (drag.supportedActions & Qt.CopyAction) !== 0)
                                            drag.accept(Qt.CopyAction);
                                    }
                                    onExited: {
                                        companionTabSpringTimer.stop();
                                        if (root.fileDragHoverTarget === "companion")
                                            root.fileDragHoverTarget = "";
                                    }
                                    onDropped: drop => {
                                        companionTabSpringTimer.stop();
                                        if (root.fileDragHoverTarget === "companion")
                                            root.fileDragHoverTarget = "";
                                        drop.accepted = false;
                                        const ps = root._extractDropPaths(drop);
                                        if (ps.length > 0 && root.files) {
                                            root.openCompanionAside(false, false);
                                            root.files.attachFilesToCompanionChat(ps, false);
                                            drop.accept(Qt.CopyAction);
                                        }
                                    }
                                }
                                MouseArea {
                                    id: propsTabMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.activePropsTab = propsTabBtn.modelData.id
                                }
                                StyledToolTip {
                                    useParentHover: false
                                    externalHoverState: propsTabMouse.containsMouse
                                    externalPressedState: propsTabMouse.pressed
                                    text: Translation.tr(propsTabBtn.modelData.full)
                                }
                            }
                        }
                    }
                }

                Flickable {
                    id: propsScroll
                    visible: root.activePropsTab !== "companion"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentHeight: propsBodyCol.implicitHeight
                    clip: true

                    ColumnLayout {
                        id: propsBodyCol
                        width: propsScroll.width
                        spacing: 8

                        // Multi-selection fallback note for Perms / Checksums / Details
                        StyledText {
                            visible: root.selectedPaths.length > 1 && root.activePropsTab !== "general"
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                            text: Translation.tr("Select a single item to view this tab.")
                        }

                        // Multi-selection summary in General
                        ColumnLayout {
                            visible: root.selectedPaths.length > 1 && root.activePropsTab === "general"
                            Layout.fillWidth: true
                            spacing: 6
                            StyledText {
                                text: Translation.tr("Selection")
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: Appearance.colors.colSubtext
                            }
                            PropsRow {
                                labelText: Translation.tr("Items")
                                valueText: String(root.selectedPaths.length)
                            }
                        }

                        // ── GENERAL TAB ────────────────────────────────────
                        ColumnLayout {
                            visible: root.selectedPaths.length <= 1 && root.activePropsTab === "general" && root.inspectEntry !== null
                            Layout.fillWidth: true
                            spacing: 6

                            PropsRow {
                                labelText: Translation.tr("Type")
                                valueText: String(root.liveProps?.type_description ?? root.inspectEntry?.kind_label ?? "—")
                            }
                            PropsRow {
                                visible: Boolean(root.liveProps?.mime_type)
                                labelText: Translation.tr("Content")
                                valueText: String(root.liveProps?.mime_type ?? "")
                            }

                            // Open with + inline Change... app picker
                            RowLayout {
                                visible: Boolean(root.liveProps) && !Boolean(root.liveProps?.is_dir) && !Boolean(root.liveProps?.is_broken_symlink)
                                Layout.fillWidth: true
                                spacing: 6
                                StyledText {
                                    Layout.preferredWidth: 58
                                    text: Translation.tr("Open with")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colSubtext
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: String(root.liveProps?.default_app_name ?? Translation.tr("Not set"))
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    elide: Text.ElideRight
                                }
                                RippleButton {
                                    visible: (root.liveProps?.available_apps ?? []).length > 0
                                    implicitHeight: 24
                                    implicitWidth: changeLbl.implicitWidth + 14
                                    buttonRadius: 12
                                    toggled: root.openWithPickerOpen
                                    colBackground: Appearance.colors.colLayer2
                                    colBackgroundHover: Appearance.colors.colLayer2Hover
                                    colBackgroundToggled: Appearance.colors.colSecondaryContainer
                                    colBackgroundToggledHover: Qt.lighter(Appearance.colors.colSecondaryContainer, 1.12)
                                    contentItem: Item {
                                        anchors.fill: parent
                                        StyledText {
                                            id: changeLbl
                                            anchors.centerIn: parent
                                            text: Translation.tr("Change…")
                                            font.pixelSize: 11
                                            font.weight: root.openWithPickerOpen ? Font.DemiBold : Font.Normal
                                            color: root.openWithPickerOpen ? Appearance.colors.colPrimary : Appearance.colors.colOnSurface
                                        }
                                    }
                                    onClicked: root.openWithPickerOpen = !root.openWithPickerOpen
                                }
                            }

                            Rectangle {
                                visible: root.openWithPickerOpen && (root.liveProps?.available_apps ?? []).length > 0
                                Layout.fillWidth: true
                                implicitHeight: appPickerCol.implicitHeight + 10
                                radius: 10
                                color: Appearance.colors.colLayer2
                                border.width: 1
                                border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.35)

                                ColumnLayout {
                                    id: appPickerCol
                                    anchors.fill: parent
                                    anchors.margins: 5
                                    spacing: 2
                                    Repeater {
                                        model: root.liveProps?.available_apps ?? []
                                        delegate: RippleButton {
                                            id: appChoiceBtn
                                            required property var modelData
                                            readonly property bool isDefApp: String(root.liveProps?.default_app_id ?? "") === String(appChoiceBtn.modelData.id ?? "")
                                            Layout.fillWidth: true
                                            implicitHeight: 26
                                            buttonRadius: 7
                                            toggled: appChoiceBtn.isDefApp
                                            colBackground: "transparent"
                                            colBackgroundHover: Appearance.colors.colLayer2Hover
                                            colBackgroundToggled: Appearance.colors.colSecondaryContainer
                                            colBackgroundToggledHover: Qt.lighter(Appearance.colors.colSecondaryContainer, 1.12)
                                            contentItem: StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.left: parent.left
                                                anchors.leftMargin: 8
                                                width: parent.width - 14
                                                elide: Text.ElideRight
                                                text: (appChoiceBtn.isDefApp ? "✓ " : "") + String(appChoiceBtn.modelData.name ?? "")
                                                font.pixelSize: 11
                                                font.weight: appChoiceBtn.isDefApp ? Font.DemiBold : Font.Normal
                                                color: appChoiceBtn.isDefApp ? Appearance.colors.colPrimary : Appearance.colors.colOnSurface
                                            }
                                            onClicked: {
                                                root.openWithPickerOpen = false;
                                                if (root.files && root.liveProps) {
                                                    root.files.setDefaultApp(
                                                        String(root.liveProps.mime_type ?? ""),
                                                        String(appChoiceBtn.modelData.id ?? ""),
                                                        String(appChoiceBtn.modelData.name ?? "")
                                                    );
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            PropsRow {
                                labelText: Translation.tr("Location")
                                valueText: String(root.liveProps?.location ?? root.activePath)
                                copyable: true
                                copyValue: root.inspectPath
                                filesRef: root.files
                            }
                            PropsRow {
                                labelText: Translation.tr("Size")
                                valueText: {
                                    if (Boolean(root.inspectEntry?.is_dir)) {
                                        if (root.files?.propsDirLoading)
                                            return Translation.tr("Calculating…");
                                        const tot = root.files?.propsDirTotals;
                                        if (tot)
                                            return String(tot.size_label ?? "—") + " (" + String(tot.item_count ?? 0) + " items)";
                                        return Translation.tr("Calculating…");
                                    }
                                    const sLabel = String(root.liveProps?.size_label ?? root.inspectEntry?.size_label ?? "—");
                                    const sBytes = Number(root.liveProps?.size ?? root.inspectEntry?.size ?? 0);
                                    return sLabel + " (" + sBytes + " B)";
                                }
                            }
                            PropsRow {
                                visible: Boolean(root.liveProps)
                                labelText: Translation.tr("On disk")
                                valueText: {
                                    if (Boolean(root.inspectEntry?.is_dir)) {
                                        if (root.files?.propsDirLoading)
                                            return Translation.tr("Calculating…");
                                        const tot = root.files?.propsDirTotals;
                                        if (tot)
                                            return String(tot.size_on_disk_label ?? "—") + " (" + String(tot.size_on_disk ?? 0) + " B)";
                                        return "—";
                                    }
                                    return String(root.liveProps?.size_on_disk_label ?? "—") + " (" + String(root.liveProps?.size_on_disk ?? 0) + " B)";
                                }
                            }

                            StyledText {
                                Layout.topMargin: 4
                                text: Translation.tr("Dates")
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: Appearance.colors.colSubtext
                            }
                            PropsRow {
                                visible: Boolean(root.liveProps?.created_label)
                                labelText: Translation.tr("Created")
                                valueText: String(root.liveProps?.created_label ?? "—")
                            }
                            PropsRow {
                                labelText: Translation.tr("Modified")
                                valueText: String(root.liveProps?.modified_label ?? root.inspectEntry?.modified_label ?? "—")
                            }
                            PropsRow {
                                visible: Boolean(root.liveProps?.accessed_label)
                                labelText: Translation.tr("Accessed")
                                valueText: String(root.liveProps?.accessed_label ?? "—")
                            }
                        }

                        // ── PERMISSIONS TAB ────────────────────────────────
                        ColumnLayout {
                            visible: root.selectedPaths.length <= 1 && root.activePropsTab === "permissions" && root.inspectEntry !== null
                            Layout.fillWidth: true
                            spacing: 8

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: permSummaryCol.implicitHeight + 14
                                radius: 10
                                color: Appearance.colors.colLayer2
                                ColumnLayout {
                                    id: permSummaryCol
                                    anchors.fill: parent
                                    anchors.margins: 7
                                    spacing: 4
                                    PropsRow {
                                        labelText: Translation.tr("Owner")
                                        valueText: root.liveProps ? (String(root.liveProps.owner ?? "—") + ":" + String(root.liveProps.group ?? "—")) : "—"
                                    }
                                    PropsRow {
                                        labelText: Translation.tr("Mode")
                                        valueText: String(root.liveProps?.permissions_label ?? root.inspectEntry?.permissions ?? "—")
                                    }
                                }
                            }

                            Repeater {
                                model: [
                                    { name: "Owner", r: 256, w: 128, x: 64 },
                                    { name: "Group", r: 32, w: 16, x: 8 },
                                    { name: "Others", r: 4, w: 2, x: 1 }
                                ]
                                delegate: RowLayout {
                                    id: permRoleRow
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 4
                                    StyledText {
                                        Layout.preferredWidth: 46
                                        text: Translation.tr(permRoleRow.modelData.name)
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                        elide: Text.ElideRight
                                    }
                                    Repeater {
                                        model: [
                                            { ch: "R", bit: permRoleRow.modelData.r, tip: "Read" },
                                            { ch: "W", bit: permRoleRow.modelData.w, tip: "Write" },
                                            { ch: "X", bit: permRoleRow.modelData.x, tip: "Execute" }
                                        ]
                                        delegate: RippleButton {
                                            id: permBitBtn
                                            required property var modelData
                                            readonly property int bitMask: Number(permBitBtn.modelData.bit)
                                            readonly property int curMode: Number(root.liveProps?.mode ?? 0) & 511
                                            readonly property bool bitOn: (curMode & bitMask) !== 0
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            implicitHeight: 26
                                            buttonRadius: 7
                                            enabled: Boolean(root.liveProps?.can_chmod)
                                            toggled: permBitBtn.bitOn
                                            colBackground: Appearance.colors.colLayer2
                                            colBackgroundHover: Appearance.colors.colLayer2Hover
                                            colBackgroundToggled: Appearance.colors.colSecondaryContainer
                                            colBackgroundToggledHover: Qt.lighter(Appearance.colors.colSecondaryContainer, 1.15)
                                            contentItem: Item {
                                                anchors.fill: parent
                                                StyledText {
                                                    anchors.centerIn: parent
                                                    horizontalAlignment: Text.AlignHCenter
                                                    verticalAlignment: Text.AlignVCenter
                                                    text: String(permBitBtn.modelData.ch)
                                                    font.pixelSize: 11
                                                    font.weight: Font.DemiBold
                                                    color: permBitBtn.bitOn ? Appearance.colors.colPrimary : Appearance.colors.colOnSurfaceVariant
                                                }
                                            }
                                            StyledToolTip { text: Translation.tr(permBitBtn.modelData.tip) }
                                            onClicked: {
                                                if (!root.files || !root.liveProps) return;
                                                const nextMode = permBitBtn.bitOn
                                                    ? (permBitBtn.curMode & ~permBitBtn.bitMask)
                                                    : (permBitBtn.curMode | permBitBtn.bitMask);
                                                root.files.setItemPermissions(String(root.liveProps.path), nextMode);
                                            }
                                        }
                                    }
                                }
                            }

                            RippleButton {
                                id: execToggleBtn
                                visible: Boolean(root.liveProps) && !Boolean(root.liveProps?.is_dir)
                                Layout.fillWidth: true
                                implicitHeight: 30
                                buttonRadius: 8
                                enabled: Boolean(root.liveProps?.can_chmod)
                                toggled: Boolean(root.liveProps?.is_executable)
                                colBackground: Appearance.colors.colLayer2
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                colBackgroundToggled: Appearance.colors.colSecondaryContainer
                                colBackgroundToggledHover: Qt.lighter(Appearance.colors.colSecondaryContainer, 1.15)
                                contentItem: Item {
                                    anchors.fill: parent
                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 6
                                        MaterialSymbol {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "terminal"
                                            iconSize: 15
                                            color: execToggleBtn.toggled ? Appearance.colors.colPrimary : Appearance.colors.colOnSurface
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: Translation.tr("Executable")
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            color: execToggleBtn.toggled ? Appearance.colors.colPrimary : Appearance.colors.colOnSurface
                                        }
                                    }
                                }
                                onClicked: {
                                    if (!root.files || !root.liveProps) return;
                                    const cur = Number(root.liveProps.mode ?? 0) & 511;
                                    const next = Boolean(root.liveProps.is_executable) ? (cur & ~73) : (cur | 73);
                                    root.files.setItemPermissions(String(root.liveProps.path), next);
                                }
                            }

                            StyledText {
                                visible: Boolean(root.liveProps) && !Boolean(root.liveProps?.can_chmod)
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                font.pixelSize: 11
                                color: Appearance.colors.colSubtext
                                text: Boolean(root.liveProps?.is_symlink)
                                    ? Translation.tr("Permissions are managed on the link target.")
                                    : Translation.tr("Only the file owner can modify permissions.")
                            }
                        }

                        // ── CHECKSUMS TAB ──────────────────────────────────
                        ColumnLayout {
                            visible: root.selectedPaths.length <= 1 && root.activePropsTab === "checksums" && root.inspectEntry !== null
                            Layout.fillWidth: true
                            spacing: 6

                            StyledText {
                                visible: Boolean(root.inspectEntry?.is_dir) || Boolean(root.inspectEntry?.is_broken_symlink)
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                                text: Translation.tr("Checksums are available for regular files.")
                            }

                            Repeater {
                                model: (!Boolean(root.inspectEntry?.is_dir) && !Boolean(root.inspectEntry?.is_broken_symlink)) ? [
                                    { label: "MD5", algo: "md5" },
                                    { label: "SHA-1", algo: "sha1" },
                                    { label: "SHA-256", algo: "sha256" },
                                    { label: "SHA-512", algo: "sha512" }
                                ] : []
                                delegate: Rectangle {
                                    id: sumCard
                                    required property var modelData
                                    readonly property string digest: String(root.files?.propsChecksums?.[sumCard.modelData.algo] ?? "")
                                    readonly property bool busy: Boolean(root.files?.propsChecksumBusy?.[sumCard.modelData.algo])
                                    Layout.fillWidth: true
                                    implicitHeight: sumCol.implicitHeight + 12
                                    radius: 10
                                    color: Appearance.colors.colLayer2

                                    ColumnLayout {
                                        id: sumCol
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        spacing: 4

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 4
                                            StyledText {
                                                Layout.fillWidth: true
                                                text: sumCard.modelData.label
                                                font.pixelSize: 11
                                                font.weight: Font.DemiBold
                                            }
                                            HeadToolButton {
                                                visible: sumCard.digest.length > 0
                                                implicitWidth: 22
                                                implicitHeight: 22
                                                buttonRadius: 6
                                                iconName: "content_copy"
                                                btnIconSize: 13
                                                onClicked: {
                                                    Quickshell.clipboardText = sumCard.digest;
                                                    if (root.files) root.files.showToast("Copied " + sumCard.modelData.label + " checksum", false);
                                                }
                                            }
                                            RippleButton {
                                                implicitHeight: 24
                                                implicitWidth: calcTxt.implicitWidth + 14
                                                buttonRadius: 12
                                                enabled: !sumCard.busy
                                                colBackground: Appearance.colors.colLayer1
                                                colBackgroundHover: Appearance.colors.colLayer1Hover
                                                contentItem: Item {
                                                    anchors.fill: parent
                                                    StyledText {
                                                        id: calcTxt
                                                        anchors.centerIn: parent
                                                        text: sumCard.busy ? "…" : (sumCard.digest.length > 0 ? Translation.tr("Re-calc") : Translation.tr("Calculate"))
                                                        font.pixelSize: 11
                                                        color: Appearance.colors.colOnSurface
                                                    }
                                                }
                                                onClicked: if (root.files && root.inspectPath.length > 0) root.files.computeChecksum(root.inspectPath, sumCard.modelData.algo)
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            wrapMode: Text.WrapAnywhere
                                            font.family: Appearance.font.family.monospace
                                            font.pixelSize: 10
                                            color: sumCard.digest.length > 0 ? Appearance.colors.colOnSurface : Appearance.colors.colSubtext
                                            text: sumCard.busy ? Translation.tr("Calculating…") : (sumCard.digest.length > 0 ? sumCard.digest : Translation.tr("Not calculated"))
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                visible: !Boolean(root.inspectEntry?.is_dir) && !Boolean(root.inspectEntry?.is_broken_symlink)
                                Layout.fillWidth: true
                                height: 30
                                radius: 8
                                color: Appearance.colors.colLayer0
                                border.width: 1
                                border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.35)
                                TextField {
                                    id: verifyHashField
                                    objectName: "alisFilesVerifyHashInput"
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    background: null
                                    placeholderText: Translation.tr("Verify hash…")
                                    color: Appearance.colors.colOnSurface
                                    font.pixelSize: 11
                                    text: root.verifyHashInput
                                    Keys.onEscapePressed: event => {
                                        if (root.handleEscape())
                                            event.accepted = true;
                                    }
                                    onTextChanged: root.verifyHashInput = text
                                }
                            }

                            StyledText {
                                id: verifyResultText
                                readonly property string needle: root.verifyHashInput.trim().toLowerCase()
                                readonly property string matchedAlgo: {
                                    if (verifyResultText.needle.length === 0 || !root.files) return "";
                                    const map = root.files.propsChecksums ?? ({});
                                    for (const k in map) {
                                        if (String(map[k]).toLowerCase() === verifyResultText.needle)
                                            return k.toUpperCase();
                                    }
                                    return "";
                                }
                                readonly property bool hasAnySum: {
                                    const map = root.files?.propsChecksums ?? ({});
                                    return Object.keys(map).length > 0;
                                }
                                visible: verifyResultText.needle.length > 0 && !Boolean(root.inspectEntry?.is_dir)
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                color: verifyResultText.matchedAlgo.length > 0 ? Appearance.colors.colPrimary : (verifyResultText.hasAnySum ? Appearance.colors.colError : Appearance.colors.colSubtext)
                                text: verifyResultText.matchedAlgo.length > 0
                                    ? Translation.tr("Matches %1").arg(verifyResultText.matchedAlgo)
                                    : (verifyResultText.hasAnySum ? Translation.tr("No computed hash matches") : Translation.tr("Calculate a checksum first"))
                            }
                        }

                        // ── DETAILS TAB ────────────────────────────────────
                        ColumnLayout {
                            visible: root.selectedPaths.length <= 1 && root.activePropsTab === "details" && root.inspectEntry !== null
                            Layout.fillWidth: true
                            spacing: 6

                            PropsRow {
                                labelText: Translation.tr("MIME")
                                valueText: String(root.liveProps?.mime_type ?? root.inspectEntry?.kind_label ?? "—")
                            }
                            PropsRow {
                                visible: Boolean(root.liveProps?.image_dimensions)
                                labelText: Translation.tr("Dims")
                                valueText: String(root.liveProps?.image_dimensions ?? "")
                            }
                            PropsRow {
                                visible: Boolean(root.liveProps?.trash_original_path)
                                labelText: Translation.tr("From")
                                valueText: String(root.liveProps?.trash_original_path ?? "")
                            }
                            PropsRow {
                                visible: Boolean(root.liveProps?.symlink_target)
                                labelText: Translation.tr("Target")
                                valueText: String(root.liveProps?.symlink_target ?? "")
                            }
                            PropsRow {
                                id: gitDetailRow
                                readonly property var gb: root.inspectEntry ? (root.files?.activeGitBadges?.[String(root.inspectEntry.path)] ?? null) : null
                                visible: gitDetailRow.gb !== null || Boolean(root.liveProps?.git_status)
                                labelText: Translation.tr("Git")
                                valueText: String(root.liveProps?.git_status ?? gitDetailRow.gb?.desc ?? "")
                            }
                            PropsRow {
                                visible: root.liveProps?.direct_children !== null && root.liveProps?.direct_children !== undefined
                                labelText: Translation.tr("Direct")
                                valueText: String(root.liveProps?.direct_children ?? 0) + " items"
                            }
                            PropsRow {
                                visible: Boolean(root.liveProps)
                                labelText: Translation.tr("Inode")
                                valueText: String(root.liveProps?.inode ?? 0) + " (" + String(root.liveProps?.hard_links ?? 1) + " links)"
                            }
                            PropsRow {
                                visible: Boolean(root.liveProps)
                                labelText: Translation.tr("Device")
                                valueText: String(root.liveProps?.device_id ?? 0)
                            }
                            PropsRow {
                                labelText: Translation.tr("Path")
                                valueText: root.inspectPath
                                copyable: true
                                copyValue: root.inspectPath
                                filesRef: root.files
                            }
                        }
                    }
                }

                // Embedded Alis Companion Right-Aside Copilot Tab (Ctrl+K)
                FocusScope {
                    id: companionAsidePane
                    objectName: "alisFilesCompanionAsidePane"
                    visible: root.activePropsTab === "companion"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    DropArea {
                        anchors.fill: parent
                        enabled: root.files !== null
                        onEntered: drag => {
                            drag.accepted = false;
                            if (root._extractDropPaths(drag).length > 0 && (drag.supportedActions & Qt.CopyAction) !== 0) {
                                drag.accept(Qt.CopyAction);
                                const isPocket = Boolean(companionAsideLoader.item?.cloud?.pocketOpen);
                                root.fileDragHoverTarget = isPocket ? "pocket" : "chat";
                            }
                        }
                        onPositionChanged: drag => {
                            drag.accepted = false;
                            if (root._extractDropPaths(drag).length > 0 && (drag.supportedActions & Qt.CopyAction) !== 0)
                                drag.accept(Qt.CopyAction);
                        }
                        onExited: {
                            if (root.fileDragHoverTarget === "chat" || root.fileDragHoverTarget === "pocket")
                                root.fileDragHoverTarget = "";
                        }
                        onDropped: drop => {
                            drop.accepted = false;
                            root.fileDragHoverTarget = "";
                            const ps = root._extractDropPaths(drop);
                            if (ps.length === 0 || !root.files)
                                return;
                            if (companionAsideLoader.item?.cloud?.pocketOpen) {
                                const filePs = root._extractDropFilePaths(drop);
                                if (filePs.length > 0) {
                                    root.files.sendFilesToCompanionPocket(filePs, false);
                                    drop.accept(Qt.CopyAction);
                                } else {
                                    root.files.showToast("Companion Pocket stores regular files only", false, true);
                                }
                            } else {
                                root.files.attachFilesToCompanionChat(ps, false);
                                drop.accept(Qt.CopyAction);
                            }
                        }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 6

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: copilotCtxRow.implicitHeight + 10
                            radius: 10
                            color: Appearance.colors.colLayer2

                            RowLayout {
                                id: copilotCtxRow
                                anchors.fill: parent
                                anchors.margins: 5
                                spacing: 6

                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    elide: Text.ElideMiddle
                                    font.pixelSize: 11
                                    color: Appearance.colors.colOnSurfaceVariant
                                    text: root.selectedPaths.length > 0
                                        ? Translation.tr("Selected: ") + root.selectedPaths.length + " · " + root._tabTitleForInspector()
                                        : Translation.tr("Folder: ") + root._tabTitleForInspector()
                                }
                                RippleButton {
                                    implicitHeight: 22
                                    implicitWidth: attachCtxLbl.implicitWidth + 12
                                    buttonRadius: 11
                                    enabled: root.selectedPaths.length > 0
                                    colBackground: Appearance.colors.colSecondaryContainer
                                    colBackgroundHover: Qt.lighter(Appearance.colors.colSecondaryContainer, 1.1)
                                    onClicked: {
                                        const ps = root.actionPaths();
                                        if (ps.length > 0 && root.files) {
                                            root.files.attachFilesToCompanionChat(ps, false);
                                            if (companionAsideLoader.item?.cloud)
                                                companionAsideLoader.item.cloud.embeddedPocketOpen = false;
                                        }
                                    }
                                    contentItem: Item {
                                        anchors.fill: parent
                                        StyledText {
                                            id: attachCtxLbl
                                            anchors.centerIn: parent
                                            text: Translation.tr("Attach")
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                            color: Appearance.colors.colOnSecondaryContainer
                                        }
                                    }
                                }
                                RippleButton {
                                    implicitHeight: 22
                                    implicitWidth: pocketCtxLbl.implicitWidth + 12
                                    buttonRadius: 11
                                    enabled: root.selectedPaths.length > 0
                                    colBackground: Appearance.colors.colLayer1
                                    colBackgroundHover: Appearance.colors.colLayer1Hover
                                    onClicked: {
                                        const filePs = root._regularFilePaths(root.actionPaths(), root.entries);
                                        if (filePs.length > 0 && root.files) {
                                            root.files.sendFilesToCompanionPocket(filePs, false);
                                            if (companionAsideLoader.item?.cloud && typeof companionAsideLoader.item.cloud.openPocket === "function")
                                                companionAsideLoader.item.cloud.openPocket();
                                        } else if (root.files) {
                                            root.files.showToast("Companion Pocket stores regular files only", false, true);
                                        }
                                    }
                                    contentItem: Item {
                                        anchors.fill: parent
                                        StyledText {
                                            id: pocketCtxLbl
                                            anchors.centerIn: parent
                                            text: Translation.tr("Pocket")
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                            color: Appearance.colors.colOnSurface
                                        }
                                    }
                                }
                                RippleButton {
                                    implicitHeight: 22
                                    implicitWidth: askFolderLbl.implicitWidth + 12
                                    buttonRadius: 11
                                    colBackground: Appearance.colors.colLayer1
                                    colBackgroundHover: Appearance.colors.colLayer1Hover
                                    onClicked: {
                                        const ps = root.selectedPaths.length > 0 ? root.actionPaths() : [root.activePath];
                                        if (root.files)
                                            root.files.askCompanionWithFiles(ps, "Summarize and help me organize these files.");
                                    }
                                    contentItem: Item {
                                        anchors.fill: parent
                                        StyledText {
                                            id: askFolderLbl
                                            anchors.centerIn: parent
                                            text: Translation.tr("Organize")
                                            font.pixelSize: 10
                                            color: Appearance.colors.colOnSurface
                                        }
                                    }
                                }
                            }
                        }

                        Loader {
                            id: companionAsideLoader
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            active: Boolean(root.files?.isOpen)
                                && (root.files?.inspectorOpen ?? false)
                                && root.activePropsTab === "companion"
                                && (AlisCompanion?.available ?? false)
                                && String(AlisCompanion?.chatViewSource ?? "").length > 0
                            asynchronous: true
                            source: active ? AlisCompanion.chatViewSource : ""
                            onLoaded: {
                                if (item && item.ownerKey !== undefined)
                                    item.ownerKey = "alis-files-copilot";
                            }
                        }

                        ColumnLayout {
                            visible: !companionAsideLoader.active
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 8

                            StyledText {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                font.pixelSize: 11
                                color: Appearance.colors.colSubtext
                                text: AlisCompanion?.available
                                    ? Translation.tr("Loading Companion chat view…")
                                    : Translation.tr("Alis-Companion is unavailable in this panel family. Send a quick question via IPC:")
                            }

                            TextField {
                                id: companionFallbackInput
                                Layout.fillWidth: true
                                placeholderText: Translation.tr("Ask Companion about this folder…")
                                color: Appearance.colors.colOnSurface
                                onAccepted: {
                                    const q = text.trim();
                                    if (!q || !root.files)
                                        return;
                                    const ps = root.selectedPaths.length > 0 ? root.actionPaths() : [root.activePath];
                                    root.files.askCompanionWithFiles(ps, q);
                                    text = "";
                                }
                            }
                            Item { Layout.fillHeight: true }
                        }
                    }
                }
            }
        }
    }
}
