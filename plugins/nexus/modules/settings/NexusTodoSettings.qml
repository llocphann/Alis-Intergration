import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.services.deferred
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.settings

SettingsCardSection {
    id: root
    // Additive API: legacy hosts retain the combined editor.
    property string settingsView: "all"
    objectName: "alisIntergrationNexusTodoSettings"
    settingsTaskSection: "nexus"
    expanded: true
    icon: "checklist"
    title: root.settingsView === "todo" ? Translation.tr("To-do")
        : root.settingsView === "quicknotes" ? Translation.tr("Quick Notes")
        : Translation.tr("To-do & Quick Notes")

    function _step(baseColor: color, steps: int): color {
        const c = Qt.color(baseColor)
        const stepUnit = c.hslLightness > 0.86 ? -0.022 : 0.022
        return ColorUtils.tonalStep(c, steps * stepUnit)
    }

    readonly property color _baseSurface: Appearance.colors.colLayer1Base ?? Appearance.colors.colLayer1
    readonly property color _tonalCard: _step(_baseSurface, 1)
    readonly property color _tonalSubCard: _step(_baseSurface, 2)
    readonly property color _tonalHover: _step(_baseSurface, 3)
    readonly property color _accentBadgeBg: ColorUtils.mix(Appearance.colors.colPrimary, _tonalSubCard, 0.22)
    readonly property color _accentBadgeFg: ColorUtils.ensureReadable(Appearance.colors.colPrimary, _tonalSubCard, 4.8)

    GridLayout {
        Layout.fillWidth: true
        columns: root.settingsView === "all" && width >= 620 ? 2 : 1
        columnSpacing: 12
        rowSpacing: 10

        SettingsGroup {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.alignment: Qt.AlignTop
            visible: root.settingsView !== "quicknotes"

            ContentSubsection {
                title: Translation.tr("To-do")
                tooltip: Translation.tr("Tasks are stored natively inside your Nexus vault.")

                Rectangle {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: storedRow.implicitHeight + 14
                    radius: Appearance.rounding.small
                    color: root._tonalCard

                    RowLayout {
                        id: storedRow
                        anchors.fill: parent
                        anchors.margins: 7
                        Layout.minimumWidth: 0
                        spacing: 10

                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            width: 30
                            height: 30
                            radius: 8
                            color: root._accentBadgeBg
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "description"
                                iconSize: 17
                                color: root._accentBadgeFg
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 2

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: Translation.tr("Stored in Nexus")
                                color: Appearance.colors.colOnSurface
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: (Todo.list?.length ?? 0) + " " + Translation.tr("tasks") + " · " + Todo.sourceLabel
                                color: Appearance.colors.colOnSurfaceVariant
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Task source")
                tooltip: Todo.useLegacyManagedNote
                    ? Translation.tr("Legacy managed-note mode.")
                    : Translation.tr("Tasks are read from one Markdown file and heading.")
            }

            ConfigRow {
                uniform: false

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 2
                    spacing: 4

                    StyledText {
                        text: Translation.tr("Note path pattern")
                        color: Appearance.colors.colOnSurfaceVariant
                        font.pixelSize: Appearance.font.pixelSize.small
                    }

                    MaterialTextField {
                        id: todoMarkdownNotePattern
                        objectName: "nexusTodoNotePattern"
                        Layout.fillWidth: true
                        implicitWidth: 0
                        placeholderText: ""
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.family: Appearance.font.family.monospace
                        color: Appearance.colors.colOnSurface
                        text: {
                            const folder = String(Config.options?.todo?.nexus?.dailyNote?.folder
                                ?? "00_Capture/01_Journal").trim().replace(/^\/+|\/+$/g, "")
                            let format = String(Config.options?.todo?.nexus?.dailyNote?.format
                                ?? "YYYY/MMMM/DD-MM-YYYY-dddd").trim().replace(/^\/+|\/+$/g, "")
                            if (!format.toLowerCase().endsWith(".md"))
                                format += ".md"
                            return folder.length > 0 ? folder + "/" + format : format
                        }
                        background: Rectangle {
                            color: root._tonalCard
                            radius: Appearance.rounding.small
                            border.width: todoMarkdownNotePattern.activeFocus ? 2 : 0
                            border.color: Appearance.colors.colPrimary
                        }
                        onEditingFinished: {
                            let value = text.trim().replace(/^\/+|\/+$/g, "")
                            if (value.length === 0)
                                return
                            const parts = value.split("/").filter(seg => seg.length > 0)
                            const dateTokenRe = /YYYY|MM|DD|dd|ww|Qo|\[/
                            const firstTokenIdx = parts.findIndex(seg => dateTokenRe.test(seg))
                            let folder = ""
                            let format = ""
                            if (firstTokenIdx === 0) {
                                folder = ""
                                format = parts.join("/")
                            } else if (firstTokenIdx > 0) {
                                folder = parts.slice(0, firstTokenIdx).join("/")
                                format = parts.slice(firstTokenIdx).join("/")
                            } else {
                                const slash = value.lastIndexOf("/")
                                folder = slash >= 0 ? value.slice(0, slash) : ""
                                format = slash >= 0 ? value.slice(slash + 1) : value
                            }
                            if (format.length === 0)
                                return
                            Config.setNestedValue("todo.nexus.dailyNote.folder", folder)
                            Config.setNestedValue("todo.nexus.dailyNote.format", format)
                            if (Todo.backend === "nexus"
                                    && Todo.nexusSourceMode !== "markdown-note")
                                Config.setNestedValue("todo.nexus.sourceMode", "markdown-note")
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    spacing: 4

                    StyledText {
                        text: Translation.tr("Heading")
                        color: Appearance.colors.colOnSurfaceVariant
                        font.pixelSize: Appearance.font.pixelSize.small
                    }

                    MaterialTextField {
                        id: todoMarkdownHeading
                        objectName: "nexusTodoHeading"
                        Layout.fillWidth: true
                        implicitWidth: 0
                        placeholderText: ""
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnSurface
                        text: String(Config.options?.todo?.nexus?.dailyNote?.plannerHeading
                            ?? "Tasks")
                        background: Rectangle {
                            color: root._tonalCard
                            radius: Appearance.rounding.small
                            border.width: todoMarkdownHeading.activeFocus ? 2 : 0
                            border.color: Appearance.colors.colPrimary
                        }
                        onEditingFinished: {
                            const value = text.trim()
                            if (value.length > 0
                                    && value !== String(Config.options?.todo?.nexus?.dailyNote?.plannerHeading
                                        ?? "Tasks"))
                                Config.setNestedValue("todo.nexus.dailyNote.plannerHeading", value)
                        }
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: width >= 540 ? 2 : 1
                columnSpacing: 12
                rowSpacing: 8

                ConfigSpinBox {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    icon: "tag"
                    text: Translation.tr("Heading level")
                    value: Config.options?.todo?.nexus?.dailyNote?.plannerHeadingLevel ?? 2
                    from: 1
                    to: 6
                    stepSize: 1
                    onValueModified: value =>
                        Config.setNestedValue("todo.nexus.dailyNote.plannerHeadingLevel", value)
                }

                ConfigSpinBox {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    icon: "schedule"
                    text: Translation.tr("Default duration (min)")
                    value: Config.options?.todo?.nexus?.dailyNote?.defaultDurationMinutes ?? 30
                    from: 5
                    to: 240
                    stepSize: 5
                    onValueModified: value =>
                        Config.setNestedValue("todo.nexus.dailyNote.defaultDurationMinutes", value)
                }
            }

            Rectangle {
                id: todoNexusStatusBanner
                Layout.fillWidth: true
                readonly property bool isMissingSectionError: Todo.nexusErrorCode === "invalid_planner_section"
                    || Todo.nexusErrorCode === "daily_note_not_found"
                readonly property bool hasError: Todo.nexusErrorCode.length > 0
                    && (Todo.backend === "nexus" || Todo.nexusSetupActive || isMissingSectionError)
                implicitHeight: todoNexusStatusColumn.implicitHeight + 16
                radius: Appearance.rounding.small
                color: root._tonalCard

                ColumnLayout {
                    id: todoNexusStatusColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: 8
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            text: {
                                if (!todoNexusStatusBanner.hasError && Todo.backend !== "nexus" && !Todo.nexusSetupActive)
                                    return "database"
                                if (todoNexusStatusBanner.hasError)
                                    return todoNexusStatusBanner.isMissingSectionError ? "info" : "error"
                                if (Todo.nexusCapabilities?.richMutationAvailable === true)
                                    return "verified"
                                if (Todo.nexusReady)
                                    return "sync"
                                return "hourglass"
                            }
                            iconSize: 18
                            color: todoNexusStatusBanner.hasError && !todoNexusStatusBanner.isMissingSectionError
                                ? Appearance.colors.colError
                                : Appearance.colors.colPrimary
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                if (!todoNexusStatusBanner.hasError && Todo.backend !== "nexus" && !Todo.nexusSetupActive)
                                    return Translation.tr("Nexus setup is inactive")
                                if (todoNexusStatusBanner.hasError && Todo.nexusErrorMessage.length > 0)
                                    return Todo.nexusErrorMessage
                                if (Todo.nexusReady)
                                    return Translation.tr("Markdown task source ready")
                                return Translation.tr("Waiting for the configured Markdown note and heading")
                            }
                            color: todoNexusStatusBanner.hasError && !todoNexusStatusBanner.isMissingSectionError
                                ? Appearance.colors.colError
                                : Appearance.colors.colOnLayer1
                            font.pixelSize: Appearance.font.pixelSize.small
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }

            Flow {
                Layout.fillWidth: true
                spacing: 8
                visible: Todo.backend === "nexus"
                    || Todo.nexusSetupActive
                    || Todo.nexusErrorCode === "invalid_planner_section"
                    || Todo.nexusErrorCode === "daily_note_not_found"
                    || Todo.useLegacyManagedNote

                RippleButton {
                    objectName: "nexusTodoRefreshButton"
                    width: todoRefreshRow.implicitWidth + 24
                    implicitHeight: 34
                    buttonRadius: Appearance.rounding.small
                    colBackground: root._tonalCard
                    colBackgroundHover: root._tonalHover
                    enabled: !Todo.nexusBusy
                    onClicked: Todo.refreshNexusSetup()

                    contentItem: RowLayout {
                        id: todoRefreshRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            text: "refresh"
                            iconSize: 16
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignVCenter
                            text: Translation.tr("Refresh")
                            color: Appearance.colors.colOnLayer1
                            font.pixelSize: Appearance.font.pixelSize.small
                        }
                    }
                }

                RippleButton {
                    objectName: "nexusTodoInitSectionButton"
                    visible: !Todo.nexusReady
                        && String(Todo.sharedVaultPath ?? "").trim().length > 0
                        && (Todo.useLegacyManagedNote
                            ? String(Config.options?.todo?.nexus?.notePath ?? "").trim().length > 0
                            : (Todo.nexusErrorCode === "invalid_planner_section"
                                || Todo.nexusErrorCode === "daily_note_not_found"))
                    width: todoInitRow.implicitWidth + 24
                    implicitHeight: 34
                    buttonRadius: Appearance.rounding.small
                    colBackground: Appearance.colors.colPrimaryContainer
                    colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                    enabled: !Todo.nexusBusy
                    onClicked: Todo.initializeSection()

                    contentItem: RowLayout {
                        id: todoInitRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            text: "playlist_add"
                            iconSize: 16
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignVCenter
                            text: Translation.tr("Initialize section")
                            color: Appearance.colors.colOnPrimaryContainer
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                        }
                    }
                }

                RippleButton {
                    visible: Todo.nexusReady && Todo.backend !== "nexus"
                    width: todoOpenRow.implicitWidth + 24
                    implicitHeight: 34
                    buttonRadius: Appearance.rounding.small
                    colBackground: root._tonalCard
                    colBackgroundHover: root._tonalHover
                    onClicked: Todo.openNexusSource()

                    contentItem: RowLayout {
                        id: todoOpenRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            text: "open_in_new"
                            iconSize: 16
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignVCenter
                            text: Translation.tr("Open note")
                            color: Appearance.colors.colOnLayer1
                            font.pixelSize: Appearance.font.pixelSize.small
                        }
                    }
                }
            }
        }

        SettingsGroup {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.alignment: Qt.AlignTop
            visible: root.settingsView !== "todo"

            ContentSubsection {
                title: Translation.tr("Quick Notes")
                tooltip: Translation.tr("Capture to Zettelkasten without clearing the Notepad draft.")
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                StyledText {
                    text: Translation.tr("Zettelkasten folder")
                    color: Appearance.colors.colOnSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.small
                }

                MaterialTextField {
                    id: zettelkastenFolder
                    objectName: "nexusQuickNoteFolder"
                    Layout.fillWidth: true
                    implicitWidth: 0
                    placeholderText: ""
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.family: Appearance.font.family.monospace
                    color: Appearance.colors.colOnSurface
                    placeholderTextColor: Appearance.colors.colSubtext
                    text: String(Config.options?.notes?.zettelkasten?.folder
                        ?? "00_Capture/03_Zettelkasten")
                    background: Rectangle {
                        color: root._tonalCard
                        radius: Appearance.rounding.small
                        border.width: zettelkastenFolder.activeFocus ? 2 : 0
                        border.color: Appearance.colors.colPrimary
                    }
                    onEditingFinished: {
                        const value = text.trim()
                        if (value.length > 0
                                && value !== String(Config.options?.notes?.zettelkasten?.folder
                                    ?? "00_Capture/03_Zettelkasten"))
                            Config.setNestedValue("notes.zettelkasten.folder", value)
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Default Zettelkasten type")

                ConfigSelectionArray {
                    Layout.fillWidth: true
                    currentValue: Config.options?.notes?.zettelkasten?.defaultType ?? "Fleeting"
                    onSelected: newValue =>
                        Config.setNestedValue("notes.zettelkasten.defaultType", newValue)
                    options: [
                        {
                            displayName: Translation.tr("Fleeting"),
                            icon: "bolt",
                            value: "Fleeting"
                        },
                        {
                            displayName: Translation.tr("Literature"),
                            icon: "menu_book",
                            value: "Literature"
                        },
                        {
                            displayName: Translation.tr("Permanent"),
                            icon: "deployed_code",
                            value: "Permanent"
                        }
                    ]
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: zettelkastenStatusRow.implicitHeight + 16
                radius: Appearance.rounding.small
                color: root._tonalCard

                RowLayout {
                    id: zettelkastenStatusRow
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 8

                    MaterialSymbol {
                        text: Zettelkasten.ready ? "check_circle" : "warning"
                        iconSize: 18
                        color: Zettelkasten.ready
                            ? Appearance.colors.colPrimary
                            : Appearance.colors.colError
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Zettelkasten.ready
                            ? Translation.tr("Capture folder: %1").arg(Zettelkasten.folder)
                            : Translation.tr("Set the shared vault path above.")
                        color: Zettelkasten.ready
                            ? Appearance.colors.colOnLayer1
                            : Appearance.colors.colError
                        font.pixelSize: Appearance.font.pixelSize.small
                        wrapMode: Text.WrapAnywhere
                    }
                }
            }
        }
    }
}
