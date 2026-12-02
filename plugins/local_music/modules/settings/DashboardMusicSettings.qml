import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings

SettingsCardSection {
    id: root
    objectName: "alisIntergrationLocalMusicSettings"
    settingsTaskSection: "localMusic"
    expanded: true
    icon: "library_music"
    title: Translation.tr("Local Music (MPD)")

    function _demandWorker(): void {
        if (visible && typeof AlisIntergration !== "undefined" && AlisIntergration && typeof AlisIntergration.demandLocalMusic === "function")
            AlisIntergration.demandLocalMusic()
    }
    Component.onCompleted: _demandWorker()
    onVisibleChanged: _demandWorker()

    function ensureMusicInPageOrder(): void {
        const current = Array.from(Config.options?.dashboard?.pageOrder ?? ["dashboard", "music", "weeklyPlanner"])
        if (!current.includes("music")) {
            const next = current.slice()
            const dashIdx = next.indexOf("dashboard")
            next.splice(dashIdx >= 0 ? dashIdx + 1 : 0, 0, "music")
            Config.setNestedValue("dashboard.pageOrder", next)
        }
    }

    SettingsGroup {
        GridLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            columns: width >= 340 ? 2 : 1
            uniformCellWidths: columns === 2
            columnSpacing: Appearance.sizes.spacingSmall
            rowSpacing: Appearance.sizes.spacingSmall

            SettingsSwitch {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: 1
                buttonIcon: "library_music"
                text: Translation.tr("Dashboard music tab")
                autoToggle: false
                checked: Config.options?.dashboard?.music?.enable ?? true
                onToggledByUser: nextChecked => {
                    Config.setNestedValue("dashboard.music.enable", nextChecked)
                    if (nextChecked)
                        root.ensureMusicInPageOrder()
                }
            }

            SettingsSwitch {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: 1
                buttonIcon: "swap_vert"
                text: Translation.tr("Music scrollbars")
                autoToggle: false
                checked: Config.options?.dashboard?.music?.showScrollbars ?? false
                onToggledByUser: nextChecked => Config.setNestedValue("dashboard.music.showScrollbars", nextChecked)
            }
        }

        ContentSubsection {
            Layout.fillWidth: true
            title: Translation.tr("Music library folder")

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: Math.max(36, pathText.implicitHeight + 12)
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer2

                    StyledText {
                        id: pathText
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: 12
                        wrapMode: Text.Wrap
                        text: LocalMusic.libraryFolder
                        color: Appearance.colors.colSubtext
                    }
                }

                RippleButton {
                    implicitWidth: 40
                    implicitHeight: 36
                    onClicked: folder.open()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "folder_open"
                        iconSize: 20
                    }
                    StyledToolTip {
                        text: Translation.tr("Select music library folder")
                    }
                }
            }
        }

        GridLayout {
            id: mpdServerGrid
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            columns: width >= 520 * Appearance.fontSizeScale ? 2 : 1
            uniformCellWidths: columns > 1
            columnSpacing: 14
            rowSpacing: 8

            ContentSubsection {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                title: Translation.tr("MPD host")

                MaterialTextField {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    placeholderText: "127.0.0.1"
                    text: Config.options?.sidebar?.music?.mpdHost ?? "127.0.0.1"
                    onEditingFinished: {
                        const nextHost = text.trim() || "127.0.0.1"
                        Config.setNestedValue("sidebar.music.mpdHost", nextHost)
                    }
                }
            }

            ContentSubsection {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                title: Translation.tr("MPD")

                ConfigSpinBox {
                    id: portControl
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: Translation.tr("Port")
                    value: Config.options?.sidebar?.music?.mpdPort ?? 6600
                    from: 1
                    to: 65535
                    onValueModified: nextValue => Config.setNestedValue("sidebar.music.mpdPort", nextValue)
                }
            }
        }
    }

    FolderDialog {
        id: folder
        title: Translation.tr("Select music library folder")
        onAccepted: LocalMusic.setLibraryFolder(String(selectedFolder))
    }
    SettingsNativeDialogGuard {
        dialog: folder
        dialogKey: "dashboard-local-music-folder"
    }
}
