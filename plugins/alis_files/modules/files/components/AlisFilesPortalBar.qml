pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Rectangle {
    id: portalBarRoot

    property var hostRoot: null
    readonly property var root: hostRoot
    readonly property var files: root?.files ?? null
    readonly property var req: files?.portalRequest ?? null
    readonly property string portalKind: String(req?.kind ?? "open_file")
    function _toArray(v): var {
        if (!v)
            return [];
        if (Array.isArray(v))
            return v;
        if (typeof v.length === "number")
            return Array.from(v);
        return [];
    }

    readonly property var portalFilters: portalBarRoot._toArray(files?.portalFilters)
    readonly property int activeFilterIndex: Number(files?.portalActiveFilterIndex ?? 0)
    readonly property var activeFilter: (portalFilters.length > 0 && activeFilterIndex >= 0 && activeFilterIndex < portalFilters.length)
        ? portalFilters[activeFilterIndex]
        : null
    readonly property var portalChoices: portalBarRoot._toArray(req?.choices)
    property alias saveNameField: portalSaveField

    objectName: "alisFilesPortalBar"
    visible: Boolean(root?.portalActive)
    Layout.fillWidth: true
    implicitHeight: visible ? (barCol.implicitHeight + 16) : 0
    height: implicitHeight
    color: Qt.alpha(Appearance.colors.colLayer0, 0.52)

    ColumnLayout {
        id: barCol
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        anchors.topMargin: 8
        anchors.bottomMargin: 8
        spacing: 8

        RowLayout {
            visible: portalBarRoot.portalKind === "save_file"
            Layout.fillWidth: true
            spacing: 10

            StyledText {
                text: Translation.tr("Save as")
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
                color: Appearance.colors.colSubtext
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                radius: 10
                color: Appearance.colors.colLayer0
                border.width: 1
                border.color: portalSaveField.activeFocus
                    ? Appearance.colors.colPrimary
                    : Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)

                TextField {
                    id: portalSaveField
                    objectName: "alisFilesPortalSaveInput"
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    background: null
                    verticalAlignment: Text.AlignVCenter
                    color: Appearance.colors.colOnSurface
                    font.pixelSize: Appearance.font.pixelSize.small
                    selectByMouse: true
                    placeholderText: Translation.tr("Enter file name…")
                    placeholderTextColor: Appearance.colors.colSubtext

                    function _syncFromService(): void {
                        const next = String(portalBarRoot.files?.portalSaveName ?? "");
                        if (text !== next)
                            text = next;
                    }

                    Component.onCompleted: _syncFromService()

                    Connections {
                        target: portalBarRoot.files
                        function onPortalSaveNameChanged(): void {
                            portalSaveField._syncFromService();
                        }
                        function onPortalActiveChanged(): void {
                            portalSaveField._syncFromService();
                        }
                    }

                    onTextEdited: {
                        if (portalBarRoot.files && portalBarRoot.files.portalSaveName !== text)
                            portalBarRoot.files.portalSaveName = text;
                    }

                    onAccepted: {
                        if (portalBarRoot.root && portalBarRoot.root.portalCanConfirm)
                            portalBarRoot.root.confirmPortalSelection();
                    }

                    Keys.onEscapePressed: event => {
                        if (portalBarRoot.root && portalBarRoot.root.handleEscape())
                            event.accepted = true;
                    }
                }
            }
        }

        Flow {
            visible: portalBarRoot.portalChoices.length > 0
            Layout.fillWidth: true
            spacing: 10

            Repeater {
                model: portalBarRoot.portalChoices
                delegate: RowLayout {
                    id: choiceGroup
                    required property int index
                    required property var modelData
                    readonly property string choiceId: String(choiceGroup.modelData?.id ?? "")
                    readonly property string choiceLabel: String(choiceGroup.modelData?.label ?? choiceId)
                    readonly property var choiceOptions: portalBarRoot._toArray(choiceGroup.modelData?.options)
                    readonly property string currentVal: String(
                        portalBarRoot.files?.portalChoiceValues?.[choiceId]
                        ?? (choiceGroup.modelData?.initial ?? "")
                    )
                    spacing: 6

                    RippleButton {
                        visible: choiceGroup.choiceOptions.length === 0
                        implicitHeight: 28
                        implicitWidth: toggleRow.implicitWidth + 18
                        buttonRadius: 9
                        toggled: choiceGroup.currentVal === "true"
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        colBackgroundToggled: Appearance.colors.colSecondaryContainer
                        colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                        onClicked: {
                            if (portalBarRoot.files)
                                portalBarRoot.files.setPortalChoiceValue(
                                    choiceGroup.choiceId,
                                    choiceGroup.currentVal === "true" ? "false" : "true"
                                );
                        }
                        contentItem: RowLayout {
                            id: toggleRow
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol {
                                text: choiceGroup.currentVal === "true" ? "check_box" : "check_box_outline_blank"
                                iconSize: 16
                                color: choiceGroup.currentVal === "true"
                                    ? Appearance.colors.colPrimary
                                    : Appearance.colors.colSubtext
                            }
                            StyledText {
                                text: choiceGroup.choiceLabel
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: choiceGroup.currentVal === "true"
                                    ? Appearance.colors.colOnSecondaryContainer
                                    : Appearance.colors.colOnSurface
                            }
                        }
                    }

                    StyledText {
                        visible: choiceGroup.choiceOptions.length > 0
                        text: choiceGroup.choiceLabel + ":"
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }

                    Repeater {
                        model: choiceGroup.choiceOptions
                        delegate: RippleButton {
                            id: optBtn
                            required property int index
                            required property var modelData
                            readonly property string optId: {
                                const d = optBtn.modelData;
                                if (d && typeof d === "object" && d.id !== undefined)
                                    return String(d.id ?? "");
                                if (d && typeof d.length === "number" && d.length >= 1)
                                    return String(d[0] ?? "");
                                return "";
                            }
                            readonly property string optLabel: {
                                const d = optBtn.modelData;
                                if (d && typeof d === "object" && d.label !== undefined)
                                    return String(d.label ?? optId);
                                if (d && typeof d.length === "number" && d.length >= 2)
                                    return String(d[1] ?? optId);
                                return String(d ?? optId);
                            }
                            implicitHeight: 28
                            implicitWidth: optText.implicitWidth + 18
                            buttonRadius: 9
                            toggled: optId === choiceGroup.currentVal
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            colBackgroundToggled: Appearance.colors.colSecondaryContainer
                            colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                            onClicked: {
                                if (portalBarRoot.files)
                                    portalBarRoot.files.setPortalChoiceValue(choiceGroup.choiceId, optBtn.optId);
                            }
                            contentItem: StyledText {
                                id: optText
                                anchors.centerIn: parent
                                text: optBtn.optLabel
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: optBtn.toggled ? Font.DemiBold : Font.Normal
                                color: optBtn.toggled
                                    ? Appearance.colors.colOnSecondaryContainer
                                    : Appearance.colors.colOnSurface
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                elide: Text.ElideMiddle
                text: String(portalBarRoot.root?.portalSummaryText ?? "")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            RippleButton {
                visible: portalBarRoot.portalFilters.length > 0
                implicitHeight: 32
                implicitWidth: Math.min(240, filterRow.implicitWidth + 20)
                buttonRadius: 10
                toggled: Boolean(portalBarRoot.root?.portalFilterMenuOpen)
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colBackgroundToggled: Appearance.colors.colSecondaryContainer
                colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                onClicked: {
                    if (portalBarRoot.root) {
                        portalBarRoot.root.sortMenuOpen = false;
                        portalBarRoot.root.driveMenuOpen = false;
                        portalBarRoot.root.contextMenuOpen = false;
                        portalBarRoot.root.portalFilterMenuOpen = !portalBarRoot.root.portalFilterMenuOpen;
                    }
                }
                StyledToolTip { text: Translation.tr("Choose file filter") }
                contentItem: RowLayout {
                    id: filterRow
                    anchors.centerIn: parent
                    spacing: 5
                    MaterialSymbol {
                        text: "filter_list"
                        iconSize: 15
                        color: Appearance.colors.colOnSurfaceVariant
                    }
                    StyledText {
                        Layout.maximumWidth: 165
                        elide: Text.ElideRight
                        text: String(portalBarRoot.activeFilter?.name ?? Translation.tr("All Files"))
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnSurface
                    }
                    MaterialSymbol {
                        text: "expand_more"
                        iconSize: 15
                        color: Appearance.colors.colSubtext
                    }
                }
            }

            DialogButton {
                implicitHeight: 32
                padding: 16
                buttonRadius: 10
                buttonText: Translation.tr("Cancel")
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colEnabled: Appearance.colors.colOnSurface
                onClicked: if (portalBarRoot.files) portalBarRoot.files.cancelPortalPicker()
            }

            DialogButton {
                id: portalAcceptBtn
                objectName: "alisFilesPortalAcceptButton"
                implicitHeight: 32
                padding: 18
                buttonRadius: 10
                enabled: Boolean(portalBarRoot.root?.portalCanConfirm)
                buttonText: String(portalBarRoot.root?.portalAcceptLabel ?? Translation.tr("Open"))
                colBackground: enabled
                    ? Appearance.colors.colPrimary
                    : Qt.alpha(Appearance.colors.colLayer2, 0.72)
                colBackgroundHover: enabled
                    ? Appearance.colors.colPrimaryHover
                    : Qt.alpha(Appearance.colors.colLayer2, 0.72)
                colRipple: Appearance.colors.colLayer3Active
                colEnabled: ColorUtils.ensureReadable(
                    Appearance.colors.colOnPrimary,
                    Appearance.colors.colPrimary,
                    4.5
                )
                colDisabled: Qt.alpha(Appearance.colors.colSubtext, 0.65)
                onClicked: {
                    if (portalBarRoot.root && portalBarRoot.root.portalCanConfirm)
                        portalBarRoot.root.confirmPortalSelection();
                }
            }
        }
    }
}
