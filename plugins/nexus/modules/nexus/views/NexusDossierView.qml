import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.widgets
import qs.services as HostServices
import ".." as NexusComponents

ColumnLayout {
    property var hostRoot: null
    readonly property var root: hostRoot
    component OrnamentalDivider: NexusComponents.NexusSeparator {
        Layout.fillWidth: true
        accentColor: root.accentColor
        mutedColor: root.textMuted
    }
    readonly property var dossierBodyEditor: dossierBodyEditor
    spacing: root ? root.sectionSpacing : 14

Rectangle {
id: dossierBannerCard
Layout.minimumWidth: 0
Layout.fillWidth: true
implicitHeight: dossierBannerCol.implicitHeight + 32
radius: 10
color: root.cardBg
border.width: 1
border.color: root.borderAccent
clip: true

Image {
anchors.fill: parent
source: visible ? String(root.dossier.backdropUrl || root.dossier.posterUrl || "") : ""
sourceSize: Qt.size(960, 540)
fillMode: Image.PreserveAspectCrop
opacity: status === Image.Ready ? 0.18 : 0.0
visible: String(source).length > 0
asynchronous: true
cache: false
}

Rectangle {
anchors.fill: parent
gradient: Gradient {
    orientation: Gradient.Horizontal
    GradientStop { position: 0.0; color: Qt.rgba(root.cardDeepBg.r, root.cardDeepBg.g, root.cardDeepBg.b, 0.94) }
    GradientStop { position: 0.55; color: Qt.rgba(root.cardBg.r, root.cardBg.g, root.cardBg.b, 0.86) }
    GradientStop { position: 1.0; color: Qt.rgba(root.cardBg.r, root.cardBg.g, root.cardBg.b, 0.95) }
}
}

ColumnLayout {
id: dossierBannerCol
anchors.left: parent.left
anchors.right: parent.right
anchors.top: parent.top
anchors.margins: 16
spacing: 12

GridLayout {
    id: dossierHeroGrid
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    columns: width >= 600 ? 3 : 1
    columnSpacing: 18
    rowSpacing: 14

    // Poster / Cover thumbnail
    Rectangle {
        objectName: root.noteKind === "book" ? "nexusBookCoverArtCard" : "nexusDossierPosterCard"
        visible: String(root.dossier.posterUrl ?? "").length > 0 || root.noteKind === "movie" || root.noteKind === "tvseries" || root.noteKind === "book"
        Layout.preferredWidth: root.noteKind === "book" ? 180 : (root.noteKind === "place" || root.noteKind === "clipping" ? 136 : 104)
        Layout.preferredHeight: root.noteKind === "book" ? 268 : (root.noteKind === "place" || root.noteKind === "clipping" ? 100 : 150)
        Layout.alignment: Qt.AlignTop
        radius: root.noteKind === "book" ? 10 : 8
        color: root.cardRaisedBg
        border.width: 1
        border.color: root.borderSubtle
        clip: true

        Image {
            id: dossierPosterImg
            anchors.fill: parent
            source: visible ? String(root.dossier.posterUrl ?? "") : ""
            sourceSize: Qt.size(540, 800)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            visible: String(source).length > 0
        }

        Text {
            anchors.centerIn: parent
            visible: !dossierPosterImg.visible || dossierPosterImg.status !== Image.Ready
            text: root.noteKind === "book" ? "No Cover" : "No Poster"
            font.family: Appearance.font.family.monospace
            font.pixelSize: 10
            color: root.textMuted
        }
    }

    // Main hero copy column
    ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        spacing: 7

        Flow {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 6

            Rectangle {
                radius: 4
                color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16)
                border.width: 1
                border.color: root.accentColor
                implicitWidth: kindBadgeText.implicitWidth + 12
                implicitHeight: 20
                Text {
                    id: kindBadgeText
                    anchors.centerIn: parent
                    text: root.noteKind === "tvseries" ? "TV SERIES"
                        : root.noteKind === "book" ? "BOOK DOSSIER"
                        : root.noteKind === "clipping" ? "WEB CLIPPING"
                        : root.noteKind.toUpperCase()
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    font.letterSpacing: 1.1
                    color: root.accentColor
                }
            }

            Rectangle {
                visible: String(root.dossier.year ?? "").length > 0
                radius: 4
                color: root.cardRaisedBg
                implicitWidth: yearBadgeText.implicitWidth + 10
                implicitHeight: 20
                Text {
                    id: yearBadgeText
                    anchors.centerIn: parent
                    text: String(root.dossier.year ?? "")
                    font.pixelSize: 10
                    font.family: Appearance.font.family.monospace
                    color: root.textSecondary
                }
            }

            Rectangle {
                visible: String(root.dossier.rating ?? "").length > 0
                radius: 4
                color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.18)
                border.width: 1
                border.color: root.borderAccent
                implicitWidth: ratingBadgeText.implicitWidth + 12
                implicitHeight: 20
                Text {
                    id: ratingBadgeText
                    anchors.centerIn: parent
                    text: "★ " + String(root.dossier.rating ?? "")
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: root.accentColor
                }
            }

            Rectangle {
                visible: String(root.dossier.status ?? "").length > 0
                radius: 4
                color: root.cardRaisedBg
                border.width: 1
                border.color: root.borderSubtle
                implicitWidth: statusBadgeText.implicitWidth + 12
                implicitHeight: 20
                Text {
                    id: statusBadgeText
                    anchors.centerIn: parent
                    text: String(root.dossier.status ?? "")
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    color: root.textPrimary
                }
            }

            Item { Layout.fillWidth: true }

            // Interactive Auto-Extract / API Fetch button for Media, Games, Books, Places
            Rectangle {
                objectName: "nexusDossierSyncApiButton"
                visible: root.noteKind === "movie" || root.noteKind === "tvseries" || root.noteKind === "game" || root.noteKind === "book" || root.noteKind === "place"
                radius: 5
                color: apiFetchHover.containsMouse ? root.cardHoverBg : root.cardRaisedBg
                border.width: 1
                border.color: root.borderAccent
                implicitWidth: apiFetchRow.implicitWidth + 14
                implicitHeight: 24

                RowLayout {
                    id: apiFetchRow
                    anchors.centerIn: parent
                    spacing: 4
                    MaterialSymbol { text: "cloud_download"; iconSize: 13; color: root.accentColor }
                    Text {
                        text: root.noteKind === "movie" || root.noteKind === "tvseries" ? "Sync TMDB/OMDb"
                            : root.noteKind === "game" ? "Sync Steam/RAWG"
                            : root.noteKind === "book" ? "Sync Book Info"
                            : root.noteKind === "place" ? "Sync Place Info" : "Sync Metadata"
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        color: root.accentColor
                    }
                }
                MouseArea {
                    id: apiFetchHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.service)
                            root.service.fetchMediaMetadataForCurrentNote();
                    }
                }
            }
        }

        Text {
            Layout.fillWidth: true
            text: String(root.doc?.title ?? root.dossier.title ?? "")
            font.family: root.serifFontFamily
            font.pixelSize: 24
            font.weight: Font.Bold
            color: root.textStrong
            wrapMode: Text.Wrap
        }

        Text {
            visible: String(root.dossier.subtitle || root.dossier.author || "").length > 0
            Layout.fillWidth: true
            text: root.noteKind === "book" && String(root.dossier.author ?? "").length > 0
                ? ("by " + String(root.dossier.author).replace(/^\[\[|\]\]$/g, ""))
                : String(root.dossier.subtitle ?? "")
            font.family: root.serifFontFamily
            font.pixelSize: 13
            font.italic: root.noteKind !== "book"
            color: root.textSecondary
            wrapMode: Text.Wrap
        }

        // Genre chips (Media / Book)
        Flow {
            visible: String(root.dossier.genre ?? "").length > 0
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: {
                    const g = String(root.dossier.genre ?? "");
                    if (!g.trim().length)
                        return [];
                    return g.split(/[,;/]/).map(s => s.replace(/^\[\[|\]\]$/g, "").trim()).filter(s => s.length > 0).slice(0, 6);
                }
                delegate: Rectangle {
                    required property string modelData
                    radius: 4
                    color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.1)
                    border.width: 1
                    border.color: root.borderAccent
                    implicitWidth: gChipTxt.implicitWidth + 12
                    implicitHeight: 20
                    Text {
                        id: gChipTxt
                        anchors.centerIn: parent
                        text: modelData
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 9
                        color: root.accentColor
                    }
                }
            }
        }

        // Plot / Description callout inside Hero (matching Media.html / Book.html)
        Rectangle {
            objectName: "nexusDossierSynopsisBox"
            visible: String(root.dossier.plot ?? root.doc?.frontmatter?.plot ?? root.doc?.frontmatter?.description ?? "").length > 0
            Layout.fillWidth: true
            implicitHeight: plotTxt.implicitHeight + 16
            radius: 6
            color: root.cardRaisedBg
            border.width: 1
            border.color: root.borderSubtle

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 3
                radius: 2
                color: root.accentColor
            }

            Text {
                id: plotTxt
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 10
                anchors.topMargin: 8
                anchors.bottomMargin: 8
                text: String(root.dossier.plot ?? root.doc?.frontmatter?.plot ?? root.doc?.frontmatter?.description ?? "")
                font.family: root.serifFontFamily
                font.pixelSize: 12
                font.italic: true
                color: root.textPrimary
                wrapMode: Text.Wrap
            }
        }

        // Domain-specific quick controls bar
        Flow {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: {
                    if (root.noteKind === "movie" || root.noteKind === "tvseries")
                        return ["Queue", "Watching", "Finished", "Watched"];
                    if (root.noteKind === "game")
                        return ["Playing", "Completed", "Backlog", "Dropped"];
                    if (root.noteKind === "book")
                        return ["Reading", "Completed", "To Read", "Abandoned"];
                    if (root.noteKind === "place")
                        return ["Visited", "Bucket List", "Planned"];
                    return [];
                }
                delegate: Rectangle {
                    required property string modelData
                    readonly property bool active: String(root.dossier.status ?? "").toLowerCase() === modelData.toLowerCase()
                                                   || ((modelData === "Watched" || modelData === "Finished") && Boolean(root.dossier.watched))
                                                   || (modelData === "Visited" && Boolean(root.dossier.visited))
                    radius: 5
                    color: active ? root.accentColor : (statusChipMouse.containsMouse ? root.cardHoverBg : root.cardRaisedBg)
                    border.width: 1
                    border.color: active ? root.accentColor : root.borderSubtle
                    implicitWidth: statusChipLbl.implicitWidth + 14
                    implicitHeight: 22

                    Text {
                        id: statusChipLbl
                        anchors.centerIn: parent
                        text: modelData
                        font.pixelSize: 10
                        font.weight: active ? Font.Bold : Font.Medium
                        color: active ? root.onAccentColor : root.textSecondary
                    }
                    MouseArea {
                        id: statusChipMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!root.service)
                                return;
                            const patch = { "status": modelData };
                            if (root.noteKind === "movie" || root.noteKind === "tvseries")
                                patch["watched"] = (modelData === "Watched" || modelData === "Finished");
                            if (root.noteKind === "place")
                                patch["visited"] = (modelData === "Visited");
                            root.service.updateNoteFrontmatter(patch);
                        }
                    }
                }
            }

            // Favorite heart toggle
            Rectangle {
                visible: root.noteKind === "movie" || root.noteKind === "tvseries" || root.noteKind === "game" || root.noteKind === "place" || root.noteKind === "book"
                radius: 5
                color: Boolean(root.dossier.favorite) ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.22) : root.cardRaisedBg
                border.width: 1
                border.color: Boolean(root.dossier.favorite) ? root.accentColor : root.borderSubtle
                implicitWidth: favRow.implicitWidth + 12
                implicitHeight: 22

                RowLayout {
                    id: favRow
                    anchors.centerIn: parent
                    spacing: 4
                    Text {
                        text: Boolean(root.dossier.favorite) ? "♥ Favorite" : "♡ Favorite"
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        color: Boolean(root.dossier.favorite) ? root.accentColor : root.textSecondary
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.service)
                            root.service.updateNoteFrontmatter({ "favorite": !Boolean(root.dossier.favorite) });
                    }
                }
            }
        }
    }

    // Right Hero Aside Card: Media STATISTICS (`Media.html`)
    Rectangle {
        objectName: "nexusMediaStatsCard"
        Layout.fillWidth: dossierHeroGrid.columns === 1
        Layout.minimumWidth: 0
        visible: root.noteKind === "movie" || root.noteKind === "tvseries"
        Layout.preferredWidth: 230
        Layout.alignment: Qt.AlignTop
        implicitHeight: mediaStatsAsideCol.implicitHeight + 24
        radius: 8
        color: root.cardSubtleBg
        border.width: 1
        border.color: root.borderSubtle

        ColumnLayout {
            id: mediaStatsAsideCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "STATISTICS"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: root.accentColor
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: root.noteKind === "tvseries" ? "Series" : "Movie"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 9
                    color: root.textMuted
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                Text {
                    text: String(root.dossier.score || root.dossier.onlineRating || root.dossier.rating || "—")
                    font.family: root.serifFontFamily
                    font.pixelSize: 28
                    font.weight: Font.Bold
                    color: root.accentColor
                }
                Text {
                    text: "/10"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 11
                    color: root.textMuted
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: 4
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: "Score"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 9
                    color: root.textMuted
                }
            }

            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.borderSubtle }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 8
                rowSpacing: 6

                Repeater {
                    model: {
                        const fm = root.doc?.frontmatter ?? ({});
                        if (root.noteKind === "tvseries") {
                            return [
                                { label: "AIRED", val: String(root.dossier.year || fm.firstAired || fm.aired || "—") },
                                { label: "SEASONS", val: String(root.dossier.seasons || fm.seasons || fm.totalSeasons || "—") },
                                { label: "EPISODES", val: String(root.dossier.episodes || fm.episodes || fm.totalEpisodes || "—") },
                                { label: "NETWORK", val: String(root.dossier.network || fm.network || fm.studio || root.dossier.status || "—").replace(/^\[\[|\]\]$/g, "") }
                            ];
                        }
                        return [
                            { label: "RELEASE", val: String(root.dossier.year || fm.released || fm.year || "—") },
                            { label: "RUNTIME", val: String(root.dossier.runtime || fm.runtime || fm.length || "—") },
                            { label: "DIRECTOR", val: String(root.dossier.director || fm.director || "—").replace(/^\[\[|\]\]$/g, "") },
                            { label: "STATUS", val: String(root.dossier.status || (root.dossier.watched ? "Finished" : "Queue")) }
                        ];
                    }
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 38
                        radius: 5
                        color: root.cardRaisedBg
                        border.width: 1
                        border.color: root.borderSubtle

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 5
                            spacing: 1
                            Text {
                                text: modelData.label
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: 8
                                color: root.textMuted
                            }
                            Text {
                                Layout.fillWidth: true
                                text: modelData.val
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                color: root.textPrimary
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }

    // Right Hero Aside Card: Book READING LOG (`Book.html`)
    Rectangle {
        objectName: "nexusBookReadingCard"
        Layout.fillWidth: dossierHeroGrid.columns === 1
        Layout.minimumWidth: 0
        visible: root.noteKind === "book"
        Layout.preferredWidth: 245
        Layout.alignment: Qt.AlignTop
        implicitHeight: bookReadingAsideCol.implicitHeight + 24
        radius: 8
        color: root.cardSubtleBg
        border.width: 1
        border.color: root.borderSubtle

        ColumnLayout {
            id: bookReadingAsideCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "READING LOG"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: root.accentColor
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: String(root.dossier.status || "Queued")
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 9
                    color: root.accentColor
                }
            }

            RowLayout {
                Layout.fillWidth: true
                readonly property int curP: Number(root.dossier.currentPage ?? 0)
                readonly property int totP: Math.max(1, Number(root.dossier.pages ?? 1))
                readonly property int pctVal: Number(root.dossier.pages ?? 0) > 0 ? Math.min(100, Math.round((curP / totP) * 100)) : 0
                Text {
                    text: parent.pctVal + "%"
                    font.family: root.serifFontFamily
                    font.pixelSize: 26
                    font.weight: Font.Bold
                    color: root.accentColor
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: parent.curP + " / " + Number(root.dossier.pages ?? 0) + " pages"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 10
                    color: root.textSecondary
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 6
                radius: 3
                color: root.cardDeepBg
                Rectangle {
                    readonly property real pct: Math.max(0, Math.min(1, Number(root.dossier.currentPage ?? 0) / Math.max(1, Number(root.dossier.pages ?? 1))))
                    width: parent.width * pct
                    height: parent.height
                    radius: 3
                    color: root.accentColor
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Rectangle {
                    radius: 4
                    color: root.cardRaisedBg
                    border.width: 1
                    border.color: root.borderSubtle
                    implicitWidth: 42
                    implicitHeight: 20
                    Text { anchors.centerIn: parent; text: "-10p"; font.family: Appearance.font.family.monospace; font.pixelSize: 9; color: root.textSecondary }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!root.service)
                                return;
                            const cur = Number(root.dossier.currentPage ?? 0);
                            root.service.updateNoteFrontmatter({ "CurrentPage": Math.max(0, cur - 10) });
                        }
                    }
                }
                Rectangle {
                    radius: 4
                    color: root.cardRaisedBg
                    border.width: 1
                    border.color: root.borderSubtle
                    implicitWidth: 42
                    implicitHeight: 20
                    Text { anchors.centerIn: parent; text: "+10p"; font.family: Appearance.font.family.monospace; font.pixelSize: 9; color: root.textPrimary }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!root.service)
                                return;
                            const cur = Number(root.dossier.currentPage ?? 0);
                            const tot = Number(root.dossier.pages ?? 9999);
                            root.service.updateNoteFrontmatter({ "CurrentPage": Math.min(tot > 0 ? tot : 9999, cur + 10) });
                        }
                    }
                }
                Item { Layout.fillWidth: true }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 8
                rowSpacing: 6

                Repeater {
                    model: {
                        const fm = root.doc?.frontmatter ?? ({});
                        return [
                            { label: "STARTED", val: String(fm.startDate || fm["Date Started"] || fm.started || "—") },
                            { label: "FINISHED", val: String(fm.finishDate || fm["Date Finished"] || fm.finished || "—") },
                            { label: "RATING", val: String(root.dossier.rating || fm.Rating || fm.rating || "—") },
                            { label: "ISBN", val: String(root.dossier.isbn || fm.ISBN || fm.isbn || "—") }
                        ];
                    }
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 36
                        radius: 5
                        color: root.cardRaisedBg
                        border.width: 1
                        border.color: root.borderSubtle

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 5
                            spacing: 1
                            Text {
                                text: modelData.label
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: 8
                                color: root.textMuted
                            }
                            Text {
                                Layout.fillWidth: true
                                text: modelData.val
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                color: root.textPrimary
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }
}
}
}

// =====================================================================
// 1B. FULL 2-COLUMN BODY FOR DOSSIER CUSTOM VIEWS
//     (Place, Movie, TVSeries, Book, Clipping, Website, Contact, etc.)
// =====================================================================
GridLayout {
id: dossierBodyGrid
columns: width >= 620 ? 2 : 1
columnSpacing: 14
rowSpacing: 14
Layout.minimumWidth: 0
visible: root.isDossierBannerNote && root.noteKind !== "settings" && root.noteKind !== "exercise" && root.noteKind !== "game"
Layout.fillWidth: true

// Left Column: Editorial / Ruled-Paper Notes & Media Tabs (`Journal`, `Videos`, `Cast`)
Rectangle {
id: dossierLeftCard
objectName: "nexusDossierLeftCard"
readonly property int minNoteCardHeight: Math.max(200, Math.min(340, root.minDocumentSurfaceHeight - dossierBannerCard.implicitHeight - 24))
Layout.fillWidth: true
Layout.preferredWidth: 620
Layout.minimumWidth: 0
Layout.alignment: Qt.AlignTop
implicitHeight: Math.max(minNoteCardHeight, dossierLeftCol.implicitHeight + 36)
radius: 9
color: root.cardSubtleBg
border.width: 1
border.color: root.borderSubtle
clip: true

// Subtle notebook lines for Place / Book / Media review notes
Canvas {
    anchors.fill: parent
    opacity: 0.25
    readonly property color _ruleColor: root.borderSubtle
    on_RuleColorChanged: if (visible) requestPaint()
    onWidthChanged: if (visible) requestPaint()
    onHeightChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        ctx.strokeStyle = root.borderSubtle;
        ctx.lineWidth = 1;
        for (let y = 52; y < height - 12; y += 26) {
            ctx.beginPath();
            ctx.moveTo(14, y);
            ctx.lineTo(width - 14, y);
            ctx.stroke();
        }
    }
}

ColumnLayout {
    id: dossierLeftCol
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: 16
    spacing: 10

    // Media Tabs (`Journal` / `Videos` / `Cast` from `Media.html`)
    RowLayout {
        visible: root.noteKind === "movie" || root.noteKind === "tvseries"
        Layout.fillWidth: true
        spacing: 6

        Repeater {
            model: [
                { id: "journal", label: "Journal" },
                { id: "videos", label: "Videos" },
                { id: "cast", label: "Cast" }
            ]
            delegate: Rectangle {
                required property var modelData
                objectName: "nexusMediaTab_" + modelData.id
                readonly property bool active: root.mediaActiveTab === modelData.id
                radius: 5
                color: active ? root.accentColor : (mTabMouse.containsMouse ? root.cardHoverBg : root.cardRaisedBg)
                border.width: 1
                border.color: active ? root.accentColor : root.borderSubtle
                implicitWidth: mTabLbl.implicitWidth + 18
                implicitHeight: 24

                Text {
                    id: mTabLbl
                    anchors.centerIn: parent
                    text: modelData.label
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 10
                    font.weight: active ? Font.Bold : Font.Medium
                    color: active ? root.onAccentColor : root.textSecondary
                }
                MouseArea {
                    id: mTabMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.mediaActiveTab = modelData.id
                }
            }
        }

        Item { Layout.fillWidth: true }
    }

    GridLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        columns: width >= 440 ? 3 : 1
        columnSpacing: 6
        rowSpacing: 6
        Text {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            wrapMode: Text.Wrap
            text: root.noteKind === "place" ? "TRAVEL LOG & IMPRESSIONS"
                : root.noteKind === "book" ? "READING NOTES"
                : root.noteKind === "clipping" ? "ARTICLE READER & ANNOTATIONS"
                : ((root.noteKind === "movie" || root.noteKind === "tvseries") && root.mediaActiveTab === "videos") ? "TRAILERS & VIDEOS"
                : ((root.noteKind === "movie" || root.noteKind === "tvseries") && root.mediaActiveTab === "cast") ? "CAST & CREW"
                : "VIEWING NOTES"
            font.pixelSize: 10
            font.weight: Font.Bold
            font.letterSpacing: 1.4
            color: root.accentColor
        }
        Item { Layout.fillWidth: true }
        Text {
            visible: root.editingNoteBody && (!(root.noteKind === "movie" || root.noteKind === "tvseries") || root.mediaActiveTab === "journal")
            Layout.fillWidth: false
            text: "Editing · Esc to finish"
            font.family: Appearance.font.family.monospace
            font.pixelSize: 10
            color: root.accentColor
            MouseArea {
                id: dossierEditHintMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (root.editingNoteBody) {
                        if (root.service)
                            root.service.saveNoteBodyMarkdown(dossierBodyEditor.text);
                        root.editingNoteBody = false;
                        root.restoreWorkspaceFocus();
                    }
                }
            }
        }
    }

    OrnamentalDivider {}

    // Media Videos Tab (`Media.html`)
    ColumnLayout {
        visible: (root.noteKind === "movie" || root.noteKind === "tvseries") && root.mediaActiveTab === "videos"
        Layout.fillWidth: true
        spacing: 8

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 96
            radius: 7
            color: root.cardRaisedBg
            border.width: 1
            border.color: root.borderSubtle

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 4
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: String(root.doc?.frontmatter?.trailer || root.doc?.frontmatter?.videoUrl || "").length > 0
                        ? ("Trailer: " + String(root.doc?.frontmatter?.trailer || root.doc?.frontmatter?.videoUrl))
                        : "No trailer URL linked in frontmatter (`trailer:`)"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 11
                    color: root.textSecondary
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Use Sync TMDB/OMDb in the header to populate media trailers & metadata."
                    font.pixelSize: 11
                    font.italic: true
                    color: root.textMuted
                }
            }
        }
    }

    // Media Cast Tab (`Media.html`)
    Flow {
        visible: (root.noteKind === "movie" || root.noteKind === "tvseries") && root.mediaActiveTab === "cast"
        Layout.fillWidth: true
        spacing: 8

        Repeater {
            model: root.mediaCastList
            delegate: Rectangle {
                required property string modelData
                radius: 6
                color: root.cardRaisedBg
                border.width: 1
                border.color: root.borderSubtle
                implicitWidth: castChipRow.implicitWidth + 18
                implicitHeight: 32

                RowLayout {
                    id: castChipRow
                    anchors.centerIn: parent
                    spacing: 6
                    MaterialSymbol { text: "person"; iconSize: 14; color: root.accentColor }
                    Text {
                        text: modelData
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: root.textPrimary
                    }
                }
            }
        }

        Text {
            visible: root.mediaCastList.length === 0
            text: "No cast members listed in frontmatter (`actors:` / `cast:`)."
            font.pixelSize: 12
            font.italic: true
            color: root.textMuted
        }
    }

    // Reading Mode (Default): Render document body markdown with rich HTML
    Item {
        id: dossierBodyReadingArea
        objectName: "nexusDossierBodyReadingArea"
        visible: !root.editingNoteBody && (!(root.noteKind === "movie" || root.noteKind === "tvseries") || root.mediaActiveTab === "journal")
        Layout.fillWidth: true
        implicitHeight: Math.max(160, dossierLeftCard.minNoteCardHeight - 96, dossierReadingBlocksCol.implicitHeight + 12)

        ColumnLayout {
            id: dossierReadingBlocksCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 6

            Text {
                id: dossierRichMarkdownText
                objectName: "nexusDossierRichMarkdownText"
                visible: root.cleanNoteBodyMarkdown.length > 0
                Layout.fillWidth: true
                text: root.renderMarkdownBlocksHtml(root.cleanNoteBodyMarkdown)
                textFormat: Text.RichText
                font.family: root.serifFontFamily
                font.pixelSize: 13
                color: root.textPrimary
                wrapMode: Text.Wrap
                onLinkActivated: link => {
                    if (root.service && link.startsWith("wikilink:"))
                        root.service.followWikilink(root._decodeWikilinkHref(link));
                }
            }

            Text {
                objectName: "nexusDossierBodyEmptyHint"
                visible: root.cleanNoteBodyMarkdown.length === 0
                Layout.fillWidth: true
                Layout.topMargin: 8
                text: root.noteKind === "book"
                    ? "Click here to capture thesis, arguments, memorable quotes, and takeaways..."
                    : "Click here to write your personal review & notes..."
                font.pixelSize: 12
                font.italic: true
                color: root.textMuted
                wrapMode: Text.Wrap
            }
        }

        MouseArea {
            anchors.fill: parent
            z: -1
            cursorShape: Qt.IBeamCursor
            onClicked: {
                dossierBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                root.editingNoteBody = true;
            }
        }
    }

    // Editing Mode (Activated on Click)
    ColumnLayout {
        visible: root.editingNoteBody && root.isDossierBannerNote && root.noteKind !== "settings" && root.noteKind !== "exercise" && root.noteKind !== "game"
        Layout.fillWidth: true
        spacing: 8

        TextArea {
            id: dossierBodyEditor
            objectName: "nexusDossierBodyEditor"
            Layout.fillWidth: true
            Layout.minimumHeight: Math.max(220, dossierLeftCard.minNoteCardHeight - 136)
            placeholderText: "Write your personal review & notes here..."
            placeholderTextColor: root.textMuted
            color: root.textPrimary
            font.family: Appearance.font.family.main
            font.pixelSize: 13
            wrapMode: TextEdit.Wrap
            inputMethodHints: Qt.ImhMultiLine
            background: Item {}
            Component.onCompleted: text = root.service ? root.service.getNoteBodyMarkdown() : ""
            onVisibleChanged: {
                if (visible) {
                    text = root.service ? root.service.getNoteBodyMarkdown() : "";
                    Qt.callLater(() => { if (dossierBodyEditor.visible) dossierBodyEditor.forceActiveFocus(); });
                } else if (inputMethodComposing) {
                    Qt.inputMethod.commit();
                }
            }
            onActiveFocusChanged: {
                if (!activeFocus && visible && !inputMethodComposing && root.editingNoteBody && root.isDossierBannerNote && root.noteKind !== "settings" && root.noteKind !== "exercise" && root.noteKind !== "game" && !dossierCancelBtnMouse.containsMouse && !dossierCancelBtnMouse.pressed) {
                    if (root.service)
                        root.service.saveNoteBodyMarkdown(dossierBodyEditor.text);
                    root.editingNoteBody = false;
                }
            }
            Keys.onEscapePressed: event => {
                if (inputMethodComposing) {
                    event.accepted = false;
                    return;
                }
                Qt.inputMethod.commit();
                if (root.service)
                    root.service.saveNoteBodyMarkdown(dossierBodyEditor.text);
                root.editingNoteBody = false;
                root.restoreWorkspaceFocus();
                event.accepted = true;
            }
            Keys.onPressed: event => {
                if (inputMethodComposing || event.key === 0 || event.key === Qt.Key_unknown) {
                    event.accepted = false;
                    return;
                }
                if (root.forwardWorkspaceShortcut(event, dossierBodyEditor))
                    return;
                if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_S)) {
                    Qt.inputMethod.commit();
                    if (root.service)
                        root.service.saveNoteBodyMarkdown(dossierBodyEditor.text);
                    root.editingNoteBody = false;
                    root.restoreWorkspaceFocus();
                    event.accepted = true;
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Item { Layout.fillWidth: true }
            Rectangle {
                radius: 5
                color: root.cardRaisedBg
                border.width: 1
                border.color: root.borderSubtle
                implicitWidth: dossierCancelBtnTxt.implicitWidth + 16
                implicitHeight: 24
                Text {
                    id: dossierCancelBtnTxt
                    anchors.centerIn: parent
                    text: "Cancel"
                    font.pixelSize: 10
                    color: root.textSecondary
                }
                MouseArea {
                    id: dossierCancelBtnMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.editingNoteBody = false;
                        root.restoreWorkspaceFocus();
                    }
                }
            }
            Rectangle {
                objectName: "nexusDossierBodySaveButton"
                radius: 5
                color: root.accentColor
                implicitWidth: dossierSaveBtnTxt.implicitWidth + 16
                implicitHeight: 24
                Text {
                    id: dossierSaveBtnTxt
                    anchors.centerIn: parent
                    text: "Save Notes"
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: root.onAccentColor
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.service)
                            root.service.saveNoteBodyMarkdown(dossierBodyEditor.text);
                        root.editingNoteBody = false;
                        root.restoreWorkspaceFocus();
                    }
                }
            }
        }
    }
}
}

// Right Column: YOUR LOG (`Media.html`), EDITION DETAILS + NOTEBOOK MAP (`Book.html`), Coordinates (`Places`)
Rectangle {
id: dossierRightCard
objectName: "nexusDossierRightCard"
Layout.preferredWidth: 285
Layout.fillWidth: dossierBodyGrid.columns === 1
Layout.minimumWidth: 0
Layout.maximumWidth: dossierBodyGrid.columns === 1 ? Infinity : 325
Layout.alignment: Qt.AlignTop
implicitHeight: dossierRightCol.implicitHeight + 28
radius: 9
color: root.cardBg
border.width: 1
border.color: root.borderSubtle

ColumnLayout {
    id: dossierRightCol
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: 14
    spacing: 10

    // Media YOUR LOG panel (`Media.html`: Status + 1..10 Star Rating)
    ColumnLayout {
        visible: root.noteKind === "movie" || root.noteKind === "tvseries"
        Layout.fillWidth: true
        spacing: 8

        Text {
            text: "YOUR LOG"
            font.pixelSize: 10
            font.weight: Font.Bold
            font.letterSpacing: 1.4
            color: root.accentColor
        }

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "Rating"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 9
                color: root.textMuted
            }
            Item { Layout.fillWidth: true }
            Text {
                text: String(root.dossier.rating ?? "").length > 0 ? (String(root.dossier.rating) + " / 10") : "Unrated"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 10
                color: root.accentColor
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 2
            Repeater {
                model: 10
                delegate: Rectangle {
                    required property int index
                    readonly property int starVal: index + 1
                    readonly property bool filled: Number(root.dossier.rating ?? 0) >= starVal
                    Layout.fillWidth: true
                    implicitHeight: 22
                    radius: 3
                    color: starMouse.containsMouse ? root.cardHoverBg : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: filled ? "★" : "☆"
                        font.pixelSize: 13
                        color: filled ? root.accentColor : root.textMuted
                    }
                    MouseArea {
                        id: starMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.service)
                                root.service.updateNoteFrontmatter({ "rating": starVal, "personalRating": starVal });
                        }
                    }
                }
            }
        }

        OrnamentalDivider {}
    }

    Text {
        text: root.noteKind === "place" ? "LOCATION & COORDINATES"
            : root.noteKind === "book" ? "EDITION DETAILS"
            : (root.noteKind === "movie" || root.noteKind === "tvseries") ? "CREDITS & DETAILS"
            : "DOSSIER SPECIFICATIONS"
        font.pixelSize: 10
        font.weight: Font.Bold
        font.letterSpacing: 1.4
        color: root.accentColor
    }

    OrnamentalDivider {}

    // Place mini-map coordinate visualizer
    Rectangle {
        visible: root.noteKind === "place"
        Layout.fillWidth: true
        implicitHeight: 110
        radius: 6
        color: root.cardDeepBg
        border.width: 1
        border.color: root.borderAccent
        clip: true

        Canvas {
            anchors.fill: parent
            readonly property string _themeSig: root.themeSignature
            on_ThemeSigChanged: if (visible) requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                ctx.strokeStyle = Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.14);
                ctx.lineWidth = 1;
                for (let x = 20; x < width; x += 28) {
                    ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, height); ctx.stroke();
                }
                for (let y = 18; y < height; y += 24) {
                    ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(width, y); ctx.stroke();
                }
                const cx = width * 0.52;
                const cy = height * 0.48;
                ctx.fillStyle = Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.22);
                ctx.beginPath(); ctx.arc(cx, cy, 16, 0, Math.PI * 2); ctx.fill();
                ctx.fillStyle = root.accentColor;
                ctx.beginPath(); ctx.arc(cx, cy, 5, 0, Math.PI * 2); ctx.fill();
            }
        }

        ColumnLayout {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.margins: 8
            spacing: 2
            Text {
                text: String(root.dossier.location || root.doc?.frontmatter?.country || "Coordinates")
                font.pixelSize: 11
                font.weight: Font.Bold
                color: root.textPrimary
            }
            Text {
                text: String(root.dossier.latitude ?? "") + (String(root.dossier.longitude ?? "").length > 0 ? ", " + String(root.dossier.longitude ?? "") : "")
                font.pixelSize: 9
                font.family: Appearance.font.family.monospace
                color: root.accentColor
            }
        }
    }

    // Key-value metadata rows
    Repeater {
        model: {
            const rows = [];
            const fm = root.doc?.frontmatter ?? ({});
            const addRow = (lbl, val) => {
                const clean = String(val ?? "").replace(/^\[\[|\]\]$/g, "").trim();
                if (clean.length > 0)
                    rows.push({ "label": lbl, "value": clean });
            };
            addRow("Category", root.dossier.category || fm.category || fm.categories);
            addRow("Full Name", root.dossier.fullName || fm["full name"]);
            addRow("Company", root.dossier.company || fm.company);
            addRow("Phone", root.dossier.phone || fm.phone);
            addRow("Email", root.dossier.email || fm.email);
            addRow("Birthday", root.dossier.birthday || fm.birthday);
            addRow("Course", root.dossier.course || fm.course);
            addRow("Session", root.dossier.session || fm.session);
            addRow("Topic", root.dossier.topic || fm.topic);
            addRow("Schedule", root.dossier.time || fm.time);
            addRow("Unit", root.dossier.unit || fm.unit);
            addRow("Source", root.dossier.source || fm.source);
            addRow("Genre", root.dossier.genre || fm.genre);
            addRow("Director", root.dossier.director || fm.director);
            addRow("Writer", fm.writer || fm.writers);
            addRow("Cast", root.dossier.actors || fm.actors || fm.cast);
            addRow("Studio", root.dossier.studio || fm.studio || fm.production);
            addRow("Author", root.dossier.author || fm.author || fm.Author);
            addRow("Publisher", root.dossier.publisher || fm.Publisher || fm.publisher);
            addRow("ISBN", root.dossier.isbn || fm.ISBN || fm.isbn);
            addRow("Language", fm.language || fm.Language);
            addRow("Developer", root.dossier.developer || fm.developer);
            addRow("Platform", root.dossier.platform || fm.platforms);
            addRow("Location", root.dossier.location || fm.city || fm.country);
            addRow("Runtime", fm.runtime || fm.length);
            addRow("Released", root.dossier.year || fm.year || fm.released || fm.publishDate);
            addRow("URL", root.dossier.url || fm.url || fm.url_onion);
            return rows;
        }
        delegate: ColumnLayout {
            required property var modelData
            Layout.fillWidth: true
            spacing: 2
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: modelData.label.toUpperCase()
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    color: root.textMuted
                }
                Item { Layout.fillWidth: true }
                Text {
                    Layout.maximumWidth: 175
                    text: modelData.value
                    font.pixelSize: 11
                    color: root.textPrimary
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignRight
                }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.borderSubtle }
        }
    }

    // Book NOTEBOOK MAP (`Book.html`: 01..05 prompts)
    ColumnLayout {
        objectName: "nexusBookNotebookMap"
        visible: root.noteKind === "book"
        Layout.fillWidth: true
        Layout.topMargin: 6
        spacing: 6

        Text {
            text: "NOTEBOOK MAP · WHAT TO CAPTURE"
            font.pixelSize: 9
            font.weight: Font.Bold
            font.letterSpacing: 1.2
            color: root.accentColor
        }

        OrnamentalDivider {}

        Repeater {
            model: [
                { num: "01", text: "Core thesis in your own words" },
                { num: "02", text: "Key arguments & mental models" },
                { num: "03", text: "Memorable quotes with page numbers" },
                { num: "04", text: "Questions, critiques, counterexamples" },
                { num: "05", text: "Actionable takeaways or links to notes" }
            ]
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: modelData.num
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: root.accentColor
                }
                Text {
                    Layout.fillWidth: true
                    text: modelData.text
                    font.pixelSize: 11
                    color: root.textSecondary
                    wrapMode: Text.Wrap
                }
            }
        }
    }
}
}
}
}
