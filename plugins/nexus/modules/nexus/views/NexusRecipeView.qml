import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.widgets
import qs.services as HostServices
import ".." as NexusComponents

Rectangle {
    property var hostRoot: null
    readonly property var root: hostRoot
    id: recipeCustomView
    readonly property var recipeDescEditor: recipeDescEditor
    readonly property var recipePersonalNoteEditor: recipePersonalNoteEditor
    implicitHeight: Math.max(root.minDocumentSurfaceHeight, recipeSheetCol.implicitHeight + 48)
radius: 22
color: root.cardSubtleBg
border.width: 1
border.color: root.borderAccent
clip: true

// Top 5px gradient highlight bar (`.cv-recipe-sheet::before`)
Rectangle {
anchors.top: parent.top
anchors.left: parent.left
anchors.right: parent.right
height: 5
color: root.accentColor
opacity: 0.85
}

ColumnLayout {
id: recipeSheetCol
anchors.left: parent.left
anchors.right: parent.right
anchors.top: parent.top
anchors.margins: 24
anchors.topMargin: 26
spacing: 22

// -------------------------------------------------------------
// 5.1 HERO (`.cv-recipe-hero`: Left Polaroid Photo Card + Right Title & Section Nav)
// -------------------------------------------------------------
GridLayout {
    id: nexusRecipeHero
    columns: width >= 740 ? 3 : 1
    columnSpacing: 24
    rowSpacing: 16
    Layout.minimumWidth: 0
    objectName: "nexusRecipeHero"
    Layout.fillWidth: true

    // Left: Tilted Polaroid Photo Card (`.cv-recipe-photo-card`)
    Item {
        Layout.preferredWidth: 270
        Layout.minimumWidth: 0
        Layout.maximumWidth: 300
        Layout.fillWidth: nexusRecipeHero.columns === 1
        Layout.preferredHeight: 280
        Layout.alignment: Qt.AlignTop

        Rectangle {
            id: recipePhotoCard
            objectName: "nexusRecipePhotoCard"
            anchors.fill: parent
            anchors.topMargin: 8
            radius: 16
            rotation: -1.1
            color: root.journalSubSurfaceBg
            border.width: 1
            border.color: root.borderSubtle

            // Inner photo frame
            Rectangle {
                id: recipePhotoFrame
                anchors.fill: parent
                anchors.margins: 12
                radius: 12
                color: root.cardDeepBg
                border.width: 1
                border.color: root.borderSubtle
                clip: true

                Image {
                    id: recipeHeroImg
                    objectName: "nexusRecipeHeroImage"
                    readonly property string rawUrl: String(root.rView.coverUrl || root.dossier.posterUrl || "")
                    anchors.fill: parent
                    visible: rawUrl.length > 0
                    source: parent.visible ? rawUrl : ""
                    opacity: status === Image.Ready ? 1 : 0
                    sourceSize: Qt.size(960, 540)
                    fillMode: Image.PreserveAspectCrop
                    scale: rawUrl.indexOf("spoonacular-") !== -1 ? 1.18 : 1.02
                    asynchronous: true
                    cache: false
                }

                // Placeholder when image is missing or loading
                ColumnLayout {
                    anchors.centerIn: parent
                    visible: recipeHeroImg.status !== Image.Ready
                    spacing: 6
                    MaterialSymbol {
                        Layout.alignment: Qt.AlignHCenter
                        text: "restaurant"
                        iconSize: 34
                        color: root.accentColor
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Add dish photo"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 1.2
                        color: root.textMuted
                    }
                }

                // Bottom gradient vignette for badge/action legibility
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 68
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 1.0; color: Qt.rgba(root.cardDeepBg.r, root.cardDeepBg.g, root.cardDeepBg.b, 0.86) }
                    }
                }

                // Top-left Pennant Category Ribbon Badge (`.cv-recipe-photo-label` / `.cv-recipe-badge`)
                Rectangle {
                    id: recipeCategoryBadge
                    objectName: "nexusRecipeCategoryBadge"
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.leftMargin: 16
                    topLeftRadius: 0
                    topRightRadius: 0
                    bottomLeftRadius: 8
                    bottomRightRadius: 8
                    color: root.accentColor
                    implicitWidth: Math.min(165, Math.max(82, recipeBadgeTxt.implicitWidth + 24))
                    implicitHeight: 32

                    Text {
                        id: recipeBadgeTxt
                        anchors.centerIn: parent
                        width: parent.width - 14
                        horizontalAlignment: Text.AlignHCenter
                        text: String(root.rView.recipeCategory || root.dossier.category || "RECIPE").toUpperCase()
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        font.letterSpacing: 1.4
                        color: root.onAccentColor
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.recipeDraftTextA = String(root.rView.recipeCategory || root.dossier.category || "");
                            root.recipeEditingField = "recipe_category";
                            root.recipeEditingIndex = -1;
                        }
                    }
                }

                // Bottom-right Favorite & Bookmark circular action buttons (`.cv-recipe-photo-actions`)
                RowLayout {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: 12
                    anchors.bottomMargin: 12
                    spacing: 8

                    // Favorite Heart Button (`data-recipe-toggle="favorite"`)
                    Rectangle {
                        id: recipeFavBtn
                        objectName: "nexusRecipeFavoriteButton"
                        width: 36
                        height: 36
                        radius: 18
                        color: root.recipeIsFavorite ? root.accentColor : Qt.rgba(root.cardBg.r, root.cardBg.g, root.cardBg.b, 0.88)
                        border.width: 1
                        border.color: root.recipeIsFavorite ? root.accentColor : root.borderSubtle

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: root.recipeIsFavorite ? "favorite" : "favorite_border"
                            iconSize: 17
                            color: root.recipeIsFavorite ? root.onAccentColor : root.textPrimary
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const nextFav = !root.recipeIsFavorite;
                                root.recipeFavoriteOverride = nextFav ? 1 : 0;
                                if (root.service)
                                    root.service.updateNoteFrontmatter({ "favorite": nextFav });
                            }
                        }
                    }

                    // Bookmark Button (`data-recipe-toggle="bookmarked"`)
                    Rectangle {
                        id: recipeBookmarkBtn
                        objectName: "nexusRecipeBookmarkButton"
                        width: 36
                        height: 36
                        radius: 18
                        color: root.recipeIsBookmarked ? root.accentColor : Qt.rgba(root.cardBg.r, root.cardBg.g, root.cardBg.b, 0.88)
                        border.width: 1
                        border.color: root.recipeIsBookmarked ? root.accentColor : root.borderSubtle

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: root.recipeIsBookmarked ? "bookmark" : "bookmark_border"
                            iconSize: 17
                            color: root.recipeIsBookmarked ? root.onAccentColor : root.textPrimary
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const nextBm = !root.recipeIsBookmarked;
                                root.recipeBookmarkOverride = nextBm ? 1 : 0;
                                if (root.service)
                                    root.service.updateNoteFrontmatter({ "bookmarked": nextBm });
                            }
                        }
                    }
                }
            }
        }

        // Top Translucent Tape Strip (`.cv-recipe-photo-card::before`)
        Rectangle {
            id: recipeHeroTape
            objectName: "nexusRecipeHeroTape"
            width: 112
            height: 22
            anchors.horizontalCenter: parent.horizontalCenter
            y: 0
            rotation: -3
            radius: 3
            color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.20)
            border.width: 1
            border.color: Qt.rgba(root.textStrong.r, root.textStrong.g, root.textStrong.b, 0.25)
            z: 5
        }
    }

    // Middle: Title Block (`.cv-recipe-title-block`)
    ColumnLayout {
        id: recipeTitleBlock
        objectName: "nexusRecipeTitleBlock"
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        spacing: 10

        // Eyebrow (`RECIPE_CATEGORY · CUISINE`) + Inline editor for category/cuisine
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                id: recipeEyebrowText
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            wrapMode: Text.Wrap
                objectName: "nexusRecipeEyebrow"
                visible: root.recipeEditingField !== "recipe_category" && root.recipeEditingField !== "cuisine"
                text: {
                    const cat = String(root.rView.recipeCategory || root.dossier.category || "Recipe").trim();
                    const cui = String(root.rView.cuisine || root.dossier.cuisine || "").trim();
                    return (cui.length > 0 ? (cat + " · " + cui) : cat).toUpperCase();
                }
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.8
                color: root.accentColor

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.recipeDraftTextA = String(root.rView.cuisine || root.dossier.cuisine || "");
                        root.recipeEditingField = "cuisine";
                        root.recipeEditingIndex = -1;
                    }
                }
            }

            Rectangle {
                objectName: "nexusRecipeSyncApiButton"
                visible: root.recipeEditingField !== "recipe_category"
                    && root.recipeEditingField !== "cuisine"
                    && Boolean(root.service?.metadataSyncFailedByPath?.[String(root.doc?.relPath ?? "")])
                radius: 5
                color: recipeApiFetchHover.containsMouse ? root.cardHoverBg : root.cardRaisedBg
                border.width: 1
                border.color: root.borderAccent
                implicitWidth: recipeApiFetchRow.implicitWidth + 14
                implicitHeight: 24

                RowLayout {
                    id: recipeApiFetchRow
                    anchors.centerIn: parent
                    spacing: 4
                    MaterialSymbol { text: "cloud_download"; iconSize: 13; color: root.accentColor }
                    Text {
                        text: "Sync Recipe"
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        color: root.accentColor
                    }
                }
                MouseArea {
                    id: recipeApiFetchHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.service)
                            root.service.fetchMediaMetadataForCurrentNote();
                    }
                }
            }

            RowLayout {
                visible: root.recipeEditingField === "recipe_category" || root.recipeEditingField === "cuisine"
                Layout.fillWidth: true
                spacing: 6
                TextField {
                    id: recipeEyebrowEditor
                    Layout.preferredWidth: 180
                    implicitHeight: 26
                    placeholderText: root.recipeEditingField === "recipe_category" ? "Category (e.g. Street Food)" : "Cuisine (e.g. Vietnamese)"
                    placeholderTextColor: root.textMuted
                    font.pixelSize: 11
                    color: root.textPrimary
                    background: Rectangle {
                        radius: 5
                        color: root.cardDeepBg
                        border.width: 1
                        border.color: root.accentColor
                    }
                    onVisibleChanged: {
                        if (visible) {
                            text = String(root.recipeDraftTextA ?? "");
                            forceActiveFocus();
                        } else if (inputMethodComposing) {
                            Qt.inputMethod.commit();
                        }
                    }
                    onAccepted: {
                        if (inputMethodComposing)
                            Qt.inputMethod.commit();
                        if (root.service) {
                            const patch = ({});
                            patch[root.recipeEditingField] = text.trim();
                            root.service.updateNoteFrontmatter(patch);
                        }
                        root.recipeEditingField = "";
                        root.restoreWorkspaceFocus();
                    }
                    Keys.onEscapePressed: event => {
                        if (inputMethodComposing) {
                            event.accepted = false;
                            return;
                        }
                        root.recipeEditingField = "";
                        root.restoreWorkspaceFocus();
                        event.accepted = true;
                    }
                    Keys.onPressed: event => root.forwardWorkspaceShortcut(event, recipeEyebrowEditor)
                }
                Rectangle {
                    radius: 5
                    color: root.accentColor
                    implicitWidth: 44
                    implicitHeight: 26
                    Text { anchors.centerIn: parent; text: "Save"; font.pixelSize: 10; font.weight: Font.Bold; color: root.onAccentColor }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: recipeEyebrowEditor.accepted()
                    }
                }
            }
        }

        // Dish Title (`.cv-recipe-title`)
        Text {
            id: recipeTitleText
            objectName: "nexusRecipeTitle"
            Layout.fillWidth: true
            text: String(root.doc?.title || root.dossier.title || "Untitled Recipe")
            font.pixelSize: 34
            font.weight: Font.Bold
            color: root.textStrong
            wrapMode: Text.Wrap
        }

        // Tagline (`.cv-recipe-tagline` — click to edit `tagline` frontmatter)
        Text {
            id: recipeTaglineText
            objectName: "nexusRecipeTagline"
            visible: root.recipeEditingField !== "tagline"
            Layout.fillWidth: true
            readonly property string rawTagline: String(root.rView.tagline || root.dossier.subtitle || "").trim()
            text: rawTagline.length > 0 ? rawTagline : "Click to add a short culinary tagline..."
            font.pixelSize: 14
            font.italic: true
            color: rawTagline.length > 0 ? root.textSecondary : root.textMuted
            wrapMode: Text.Wrap

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.IBeamCursor
                onClicked: {
                    root.recipeDraftTextA = String(root.rView.tagline || root.dossier.subtitle || "");
                    root.recipeEditingField = "tagline";
                    root.recipeEditingIndex = -1;
                }
            }
        }

        RowLayout {
            visible: root.recipeEditingField === "tagline"
            Layout.fillWidth: true
            spacing: 6
            TextField {
                id: recipeTaglineEditor
                objectName: "nexusRecipeTaglineEditor"
                Layout.fillWidth: true
                implicitHeight: 28
                placeholderText: "Short tagline for this dish..."
                placeholderTextColor: root.textMuted
                font.pixelSize: 12
                font.italic: true
                color: root.textPrimary
                background: Rectangle {
                    radius: 6
                    color: root.cardDeepBg
                    border.width: 1
                    border.color: root.accentColor
                }
                onVisibleChanged: {
                    if (visible) {
                        text = String(root.recipeDraftTextA ?? "");
                        forceActiveFocus();
                    } else if (inputMethodComposing) {
                        Qt.inputMethod.commit();
                    }
                }
                onAccepted: {
                    if (inputMethodComposing)
                        Qt.inputMethod.commit();
                    if (root.service)
                        root.service.updateNoteFrontmatter({ "tagline": text.trim() });
                    root.recipeEditingField = "";
                    root.restoreWorkspaceFocus();
                }
                Keys.onEscapePressed: event => {
                    if (inputMethodComposing) {
                        event.accepted = false;
                        return;
                    }
                    root.recipeEditingField = "";
                    root.restoreWorkspaceFocus();
                    event.accepted = true;
                }
                Keys.onPressed: event => root.forwardWorkspaceShortcut(event, recipeTaglineEditor)
            }
            Rectangle {
                radius: 5
                color: root.accentColor
                implicitWidth: 46
                implicitHeight: 28
                Text { anchors.centerIn: parent; text: "Save"; font.pixelSize: 10; font.weight: Font.Bold; color: root.onAccentColor }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: recipeTaglineEditor.accepted()
                }
            }
        }

        // Edit-state hint caption (`.cv-recipe-edit-state`)
        Text {
            objectName: "nexusRecipeEditStateHint"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            wrapMode: Text.Wrap
            text: "Click text to edit · Click active section pill again to show all"
            font.pixelSize: 10
            font.family: Appearance.font.family.monospace
            color: root.textMuted
        }
    }

    // Right: Vertical Section Navigation Pills (`Overview`, `Method`, `Personal note` — `.cv-recipe-section-nav`)
    ColumnLayout {
        id: recipeSectionNav
        objectName: "nexusRecipeSectionNav"
        Layout.preferredWidth: 158
        Layout.fillWidth: nexusRecipeHero.columns === 1
        Layout.minimumWidth: 0
        Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
        spacing: 10

        Repeater {
            model: [
                { "id": "overview", "label": "Overview" },
                { "id": "method",   "label": "Method" },
                { "id": "notes",    "label": "Personal note" }
            ]
            delegate: Rectangle {
                required property var modelData
                required property int index
                objectName: "nexusRecipeSectionPill_" + String(modelData.id)
                readonly property bool isActive: root.recipeActiveSection === modelData.id
                Layout.fillWidth: true
                implicitHeight: 38
                radius: 19
                color: isActive
                    ? root.accentColor
                    : (secPillMouse.containsMouse ? root.cardHoverBg : root.cardRaisedBg)
                border.width: 1
                border.color: isActive ? root.accentColor : root.borderSubtle

                Text {
                    id: secPillLbl
                    anchors.centerIn: parent
                    text: modelData.label
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: isActive ? root.onAccentColor : root.textPrimary
                }

                MouseArea {
                    id: secPillMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.recipeActiveSection = (root.recipeActiveSection === modelData.id ? "all" : modelData.id);
                    }
                }
            }
        }
    }
}

// -------------------------------------------------------------
// 5.2 OVERVIEW SECTION (`Stats Bar` + `Description` + `Ingredients`)
// -------------------------------------------------------------
ColumnLayout {
    id: recipeOverviewSection
    objectName: "nexusRecipeOverviewSection"
    visible: root.recipeActiveSection === "all" || root.recipeActiveSection === "overview"
    Layout.fillWidth: true
    spacing: 18

    // 4-Column Stats Bar (`SERVINGS`, `PREP TIME`, `COOK TIME`, `DIFFICULTY` — `.cv-recipe-stats`)
    Rectangle {
        id: recipeStatsBar
        objectName: "nexusRecipeStatsBar"
        Layout.fillWidth: true
        implicitHeight: recipeStatsGrid.implicitHeight + 20
        radius: 14
        color: root.cardBg
        border.width: 1
        border.color: root.borderSubtle

        GridLayout {
            id: recipeStatsGrid
            anchors.fill: parent
            anchors.margins: 10
            columns: width >= 480 ? 4 : 2
            columnSpacing: 10
            rowSpacing: 10

            Repeater {
                model: [
                    { "key": "servings",   "label": "SERVINGS",   "raw": String(root.rView.servings || root.dossier.servings || ""),     "value": root.formatRecipeScalar("servings", root.rView.servings || root.dossier.servings) },
                    { "key": "prep_time",  "label": "PREP TIME",  "raw": String(root.rView.prepTime || root.dossier.prepTime || ""),     "value": root.formatRecipeScalar("prep_time", root.rView.prepTime || root.dossier.prepTime) },
                    { "key": "cook_time",  "label": "COOK TIME",  "raw": String(root.rView.cookTime || root.dossier.cookTime || ""),     "value": root.formatRecipeScalar("cook_time", root.rView.cookTime || root.dossier.cookTime) },
                    { "key": "difficulty", "label": "DIFFICULTY", "raw": String(root.rView.difficulty || root.dossier.difficulty || ""), "value": root.formatRecipeScalar("difficulty", root.rView.difficulty || root.dossier.difficulty) }
                ]
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    objectName: "nexusRecipeStatCard_" + String(modelData.key)
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: 54
                    readonly property bool isEditingThisStat: root.recipeEditingField === modelData.key
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 10
                    color: statCardMouse.containsMouse || isEditingThisStat ? root.cardRaisedBg : root.cardDeepBg
                    border.width: 1
                    border.color: isEditingThisStat ? root.accentColor : root.borderSubtle

                    ColumnLayout {
                        visible: !isEditingThisStat
                        anchors.centerIn: parent
                        spacing: 3
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: modelData.label
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            font.letterSpacing: 1.5
                            color: root.textMuted
                        }
                        Text {
                            objectName: "nexusRecipeStatValue_" + String(modelData.key)
                            Layout.alignment: Qt.AlignHCenter
                            text: modelData.value
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            color: root.textStrong
                        }
                    }

                    MouseArea {
                        id: statCardMouse
                        visible: !isEditingThisStat
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.recipeDraftTextA = modelData.raw || (modelData.value === "—" ? "" : modelData.value);
                            root.recipeEditingField = modelData.key;
                            root.recipeEditingIndex = -1;
                        }
                    }

                    RowLayout {
                        visible: isEditingThisStat
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 4
                        TextField {
                            id: statInput
                            objectName: "nexusRecipeStatInput_" + String(modelData.key)
                            Layout.fillWidth: true
                            implicitHeight: 28
                            placeholderText: modelData.label
                            placeholderTextColor: root.textMuted
                            font.pixelSize: 12
                            color: root.textPrimary
                            background: Rectangle {
                                radius: 5
                                color: root.cardBg
                                border.width: 1
                                border.color: root.accentColor
                            }
                            onVisibleChanged: {
                                if (visible) {
                                    text = String(root.recipeDraftTextA ?? "");
                                    forceActiveFocus();
                                    selectAll();
                                } else if (inputMethodComposing) {
                                    Qt.inputMethod.commit();
                                }
                            }
                            function commitStat() {
                                if (inputMethodComposing)
                                    Qt.inputMethod.commit();
                                if (root.service) {
                                    const patch = ({});
                                    patch[modelData.key] = statInput.text.trim();
                                    root.service.updateNoteFrontmatter(patch);
                                }
                                root.recipeEditingField = "";
                                root.restoreWorkspaceFocus();
                            }
                            onAccepted: commitStat()
                            Keys.onEscapePressed: event => {
                                if (inputMethodComposing) {
                                    event.accepted = false;
                                    return;
                                }
                                root.recipeEditingField = "";
                                root.restoreWorkspaceFocus();
                                event.accepted = true;
                            }
                            Keys.onPressed: event => root.forwardWorkspaceShortcut(event, statInput)
                        }
                        Rectangle {
                            objectName: "nexusRecipeStatSave_" + String(modelData.key)
                            radius: 5
                            color: root.accentColor
                            implicitWidth: 38
                            implicitHeight: 28
                            Text { anchors.centerIn: parent; text: "OK"; font.pixelSize: 9; font.weight: Font.Bold; color: root.onAccentColor }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: statInput.commitStat()
                            }
                        }
                    }
                }
            }
        }
    }

    // 2-Column Side-by-Side Overview Grid (`Description` on left, `Ingredients` card on right — `.cv-recipe-overview-grid`)
    GridLayout {
        id: recipeOverviewGrid
        objectName: "nexusRecipeOverviewGrid"
        Layout.fillWidth: true
        columns: width >= 680 ? 2 : 1
        columnSpacing: 22
        rowSpacing: 18

        // Left Column: Description Prose Card + Nutrition & Macros Breakdown Card
        ColumnLayout {
            id: recipeOverviewLeftCol
            Layout.fillWidth: true
            Layout.preferredWidth: 560
            Layout.alignment: Qt.AlignTop
            spacing: 16

            readonly property var nutritionInfo: root.extractRecipeNutrition()

            Rectangle {
                id: recipeDescriptionBox
                objectName: "nexusRecipeDescriptionBox"
                Layout.fillWidth: true
                readonly property int minOverviewDescHeight: root.recipeActiveSection === "overview"
                    ? Math.max(180, root.minDocumentSurfaceHeight - nexusRecipeHero.implicitHeight - recipeStatsBar.implicitHeight - recipeNutritionCard.implicitHeight - 110)
                    : 96
                implicitHeight: Math.max(
                    minOverviewDescHeight,
                    (root.recipeEditingField === "description" ? recipeDescEditCol.implicitHeight : recipeDescTxt.implicitHeight) + 32
                )
                radius: 12
                color: root.cardBg
                border.width: 1
                border.color: root.recipeEditingField === "description" ? root.accentColor : root.borderSubtle

                // Left 3px accent bar (`.cv-recipe-description` border-left)
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: 3
                    radius: 1.5
                    color: root.accentColor
                }

                Text {
                    id: recipeDescTxt
                    objectName: "nexusRecipeDescriptionText"
                    visible: root.recipeEditingField !== "description"
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 16
                    anchors.leftMargin: 20
                    readonly property string rawDesc: String(root.rView.description || root.dossier.plot || "").trim()
                    text: rawDesc.length > 0 ? rawDesc : "Click to add a description of this recipe..."
                    font.pixelSize: 13
                    font.italic: rawDesc.length === 0
                    lineHeight: 1.45
                    color: rawDesc.length > 0 ? root.textPrimary : root.textMuted
                    wrapMode: Text.Wrap

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.IBeamCursor
                        onClicked: {
                            root.recipeDraftTextA = String(root.rView.description || root.dossier.plot || "");
                            root.recipeEditingField = "description";
                            root.recipeEditingIndex = -1;
                        }
                    }
                }

                ColumnLayout {
                    id: recipeDescEditCol
                    visible: root.recipeEditingField === "description"
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    anchors.leftMargin: 16
                    spacing: 8

                    TextArea {
                        id: recipeDescEditor
                        objectName: "nexusRecipeDescriptionEditor"
                        Layout.fillWidth: true
                        Layout.minimumHeight: 72
                        placeholderText: "Describe the dish, flavor profile, or origin..."
                        placeholderTextColor: root.textMuted
                        font.pixelSize: 13
                        color: root.textPrimary
                        wrapMode: TextEdit.Wrap
                        inputMethodHints: Qt.ImhMultiLine
                        background: Item {}
                        onVisibleChanged: {
                            if (visible) {
                                text = String(root.recipeDraftTextA ?? "");
                                Qt.callLater(() => { if (recipeDescEditor.visible) recipeDescEditor.forceActiveFocus(); });
                            } else if (inputMethodComposing) {
                                Qt.inputMethod.commit();
                            }
                        }
                        onActiveFocusChanged: {
                            if (!activeFocus && visible && !inputMethodComposing && root.recipeEditingField === "description" && root.noteKind === "recipe" && !recipeDescCancelMouse.containsMouse && !recipeDescCancelMouse.pressed) {
                                if (root.service)
                                    root.service.updateNoteFrontmatter({ "description": recipeDescEditor.text.trim() });
                                root.recipeEditingField = "";
                            }
                        }
                        Keys.onEscapePressed: event => {
                            if (inputMethodComposing) {
                                event.accepted = false;
                                return;
                            }
                            Qt.inputMethod.commit();
                            if (root.service)
                                root.service.updateNoteFrontmatter({ "description": recipeDescEditor.text.trim() });
                            root.recipeEditingField = "";
                            root.restoreWorkspaceFocus();
                            event.accepted = true;
                        }
                        Keys.onPressed: event => {
                            if (inputMethodComposing || event.key === 0 || event.key === Qt.Key_unknown) {
                                event.accepted = false;
                                return;
                            }
                            if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_S)) {
                                Qt.inputMethod.commit();
                                if (root.service)
                                    root.service.updateNoteFrontmatter({ "description": recipeDescEditor.text.trim() });
                                root.recipeEditingField = "";
                                root.restoreWorkspaceFocus();
                                event.accepted = true;
                                return;
                            }
                            root.forwardWorkspaceShortcut(event, recipeDescEditor);
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            radius: 5
                            color: root.cardRaisedBg
                            border.width: 1
                            border.color: root.borderSubtle
                            implicitWidth: 52
                            implicitHeight: 24
                            Text { anchors.centerIn: parent; text: "Cancel"; font.pixelSize: 10; color: root.textSecondary }
                            MouseArea {
                                id: recipeDescCancelMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.recipeEditingField = "";
                                    root.restoreWorkspaceFocus();
                                }
                            }
                        }
                        Rectangle {
                            objectName: "nexusRecipeDescriptionSaveButton"
                            radius: 5
                            color: root.accentColor
                            implicitWidth: 52
                            implicitHeight: 24
                            Text { anchors.centerIn: parent; text: "Save"; font.pixelSize: 10; font.weight: Font.Bold; color: root.onAccentColor }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.service)
                                        root.service.updateNoteFrontmatter({ "description": recipeDescEditor.text.trim() });
                                    root.recipeEditingField = "";
                                    root.restoreWorkspaceFocus();
                                }
                            }
                        }
                    }
                }
            }

            // Nutrition & Macros Breakdown Card (Auto-Themed 4-Tile Macro Card)
            Rectangle {
                id: recipeNutritionCard
                objectName: "nexusRecipeNutritionCard"
                Layout.fillWidth: true
                implicitHeight: recipeNutritionCol.implicitHeight + 28
                radius: 14
                color: root.cardBg
                border.width: 1
                border.color: root.borderSubtle

                ColumnLayout {
                    id: recipeNutritionCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        ColumnLayout {
                            spacing: 1
                            Text {
                                text: "NUTRITION & MACROS"
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: 9
                                font.weight: Font.Bold
                                font.letterSpacing: 1.5
                                color: root.accentColor
                            }
                            Text {
                                text: "Per serving breakdown"
                                font.pixelSize: 15
                                font.weight: Font.Bold
                                color: root.textStrong
                            }
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            visible: String(recipeOverviewLeftCol.nutritionInfo.costPerServing ?? "").length > 0
                            radius: 10
                            implicitHeight: 22
                            implicitWidth: costBadgeTxt.implicitWidth + 14
                            color: root.journalSubSurfaceBg
                            border.width: 1
                            border.color: root.borderSubtle
                            Text {
                                id: costBadgeTxt
                                objectName: "nexusRecipeCostBadgeText"
                                anchors.centerIn: parent
                                text: String(recipeOverviewLeftCol.nutritionInfo.costPerServing ?? "")
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: 10
                                color: root.textSecondary
                            }
                        }

                        Rectangle {
                            visible: String(recipeOverviewLeftCol.nutritionInfo.scoreLabel ?? "").length > 0
                            radius: 10
                            implicitHeight: 22
                            implicitWidth: scoreBadgeTxt.implicitWidth + 14
                            color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.14)
                            border.width: 1
                            border.color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.45)
                            Text {
                                id: scoreBadgeTxt
                                objectName: "nexusRecipeScoreBadgeText"
                                anchors.centerIn: parent
                                text: "Score " + String(recipeOverviewLeftCol.nutritionInfo.scoreLabel ?? "")
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: root.accentColor
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Repeater {
                            model: [
                                {
                                    "key": "calories",
                                    "label": "CALORIES",
                                    "value": String(recipeOverviewLeftCol.nutritionInfo.calories ?? "—"),
                                    "ratio": recipeOverviewLeftCol.nutritionInfo.caloriesNum > 0 ? Math.min(1, recipeOverviewLeftCol.nutritionInfo.caloriesNum / 850.0) : 0,
                                    "barColor": root.accentColor
                                },
                                {
                                    "key": "protein",
                                    "label": "PROTEIN",
                                    "value": String(recipeOverviewLeftCol.nutritionInfo.protein ?? "—"),
                                    "ratio": Number(recipeOverviewLeftCol.nutritionInfo.proteinRatio ?? 0),
                                    "barColor": root.accentColor
                                },
                                {
                                    "key": "fat",
                                    "label": "FAT",
                                    "value": String(recipeOverviewLeftCol.nutritionInfo.fat ?? "—"),
                                    "ratio": Number(recipeOverviewLeftCol.nutritionInfo.fatRatio ?? 0),
                                    "barColor": root.exerciseSecondaryMuscleColor
                                },
                                {
                                    "key": "carbs",
                                    "label": "CARBS",
                                    "value": String(recipeOverviewLeftCol.nutritionInfo.carbs ?? "—"),
                                    "ratio": Number(recipeOverviewLeftCol.nutritionInfo.carbsRatio ?? 0),
                                    "barColor": Qt.lighter(root.accentColor, 1.25)
                                }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                objectName: "nexusRecipeMacroTile_" + String(modelData.key)
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                implicitHeight: 62
                                radius: 10
                                color: root.cardDeepBg
                                border.width: 1
                                border.color: root.borderSubtle

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 9
                                    spacing: 3

                                    Text {
                                        text: modelData.label
                                        font.family: Appearance.font.family.monospace
                                        font.pixelSize: 9
                                        font.weight: Font.Bold
                                        font.letterSpacing: 1.2
                                        color: root.textMuted
                                    }

                                    Text {
                                        objectName: "nexusRecipeMacroValue_" + String(modelData.key)
                                        Layout.fillWidth: true
                                        text: modelData.value
                                        font.family: Appearance.font.family.monospace
                                        font.pixelSize: 14
                                        font.weight: Font.Bold
                                        color: modelData.value === "—" ? root.textMuted : root.textStrong
                                        elide: Text.ElideRight
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 4
                                        radius: 2
                                        color: root.journalSubSurfaceBg

                                        Rectangle {
                                            width: parent.width * Math.max(0, Math.min(1, Number(modelData.ratio ?? 0)))
                                            height: parent.height
                                            radius: 2
                                            color: modelData.barColor
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Right Column: Ingredients Card (`.cv-recipe-card--ingredients` with `Name | Amount` split rows + `+ Ingredient`)
        Rectangle {
            id: recipeIngredientsCard
            objectName: "nexusRecipeIngredientsCard"
            Layout.fillWidth: true
            Layout.preferredWidth: 410
            Layout.alignment: Qt.AlignTop
            implicitHeight: recipeIngredientsCol.implicitHeight + 36
            radius: 16
            color: root.cardBg
            border.width: 1
            border.color: root.borderSubtle

            ColumnLayout {
                id: recipeIngredientsCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 18
                spacing: 12

                // Header (`WHAT YOU NEED` / `Ingredients` + `+ Ingredient`)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    ColumnLayout {
                        spacing: 2
                        Text {
                            text: "WHAT YOU NEED"
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            font.letterSpacing: 1.6
                            color: root.accentColor
                        }
                        Text {
                            text: "Ingredients"
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            color: root.textStrong
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        id: addIngredientBtn
                        objectName: "nexusRecipeAddIngredientButton"
                        radius: 14
                        implicitHeight: 28
                        implicitWidth: addIngLbl.implicitWidth + 22
                        color: addIngMouse.containsMouse ? root.accentColor : Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.14)
                        border.width: 1
                        border.color: root.accentColor
                        Text {
                            id: addIngLbl
                            anchors.centerIn: parent
                            text: "+ Ingredient"
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: addIngMouse.containsMouse ? root.onAccentColor : root.accentColor
                        }
                        MouseArea {
                            id: addIngMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.appendRecipeListItem("ingredients", root.rView.ingredients, "New ingredient | 1 tbsp", "ingredient");
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.borderSubtle }

                // Ingredients List (`Name` on left, optional `Amount` on right when `|` present, matching `.cv-recipe-ingredients`)
                ColumnLayout {
                    id: recipeIngredientList
                    objectName: "nexusRecipeIngredientList"
                    Layout.fillWidth: true
                    spacing: 0

                    Repeater {
                        model: root.rView.ingredients ?? []
                        delegate: Item {
                            id: ingRowItem
                            required property string modelData
                            required property int index
                            objectName: "nexusRecipeIngredientRow_" + String(index)
                            readonly property var splitParts: root.splitRecipeIngredient(modelData)
                            readonly property bool hasAmount: String(splitParts.amount ?? "").length > 0
                            readonly property bool isChecked: root.isRecipeIngredientChecked(index)
                            readonly property bool isEditingThisRow: root.recipeEditingField === "ingredient" && root.recipeEditingIndex === index
                            Layout.fillWidth: true
                            implicitHeight: isEditingThisRow ? 44 : Math.max(40, ingNameTxt.implicitHeight + 16)

                            // Reading Row
                            RowLayout {
                                visible: !ingRowItem.isEditingThisRow
                                anchors.fill: parent
                                spacing: 10

                                // Checkbox
                                Rectangle {
                                    objectName: "nexusRecipeIngredientCheckbox_" + String(ingRowItem.index)
                                    width: 18
                                    height: 18
                                    radius: 5
                                    color: ingRowItem.isChecked ? root.accentColor : "transparent"
                                    border.width: 1.5
                                    border.color: ingRowItem.isChecked ? root.accentColor : root.borderAccent

                                    MaterialSymbol {
                                        visible: ingRowItem.isChecked
                                        anchors.centerIn: parent
                                        text: "check"
                                        iconSize: 13
                                        color: root.onAccentColor
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            const next = Object.assign({}, root.checkedIngredients);
                                            next[ingRowItem.index] = !ingRowItem.isChecked;
                                            root.checkedIngredients = next;
                                            const ingList = root.rView?.ingredients ?? [];
                                            const doneIndices = [];
                                            for (let i = 0; i < ingList.length; ++i) {
                                                if (root.isRecipeIngredientChecked(i))
                                                    doneIndices.push(i);
                                            }
                                            if (root.service)
                                                root.service.updateNoteFrontmatter({ "ingredients_done": doneIndices });
                                        }
                                    }
                                }

                                // Ingredient Name (`.cv-recipe-ingredient-name`)
                                Text {
                                    id: ingNameTxt
                                    objectName: "nexusRecipeIngredientName_" + String(ingRowItem.index)
                                    Layout.fillWidth: true
                                    text: String(ingRowItem.splitParts.name || ingRowItem.modelData)
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    font.strikeout: ingRowItem.isChecked
                                    color: ingRowItem.isChecked ? root.textMuted : root.textPrimary
                                    wrapMode: Text.Wrap

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.IBeamCursor
                                        onClicked: {
                                            root.recipeDraftTextA = String(ingRowItem.splitParts.name || "");
                                            root.recipeDraftTextB = String(ingRowItem.splitParts.amount || "");
                                            root.recipeEditingField = "ingredient";
                                            root.recipeEditingIndex = ingRowItem.index;
                                        }
                                    }
                                }

                                // Ingredient Amount (`.cv-recipe-ingredient-amount` — only shown when `|` amount exists)
                                Text {
                                    id: ingAmountTxt
                                    objectName: "nexusRecipeIngredientAmount_" + String(ingRowItem.index)
                                    visible: ingRowItem.hasAmount
                                    text: String(ingRowItem.splitParts.amount ?? "")
                                    font.pixelSize: 12
                                    font.family: Appearance.font.family.monospace
                                    font.weight: Font.DemiBold
                                    font.strikeout: ingRowItem.isChecked
                                    color: ingRowItem.isChecked ? root.textMuted : root.accentColor

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.IBeamCursor
                                        onClicked: {
                                            root.recipeDraftTextA = String(ingRowItem.splitParts.name || "");
                                            root.recipeDraftTextB = String(ingRowItem.splitParts.amount || "");
                                            root.recipeEditingField = "ingredient";
                                            root.recipeEditingIndex = ingRowItem.index;
                                        }
                                    }
                                }
                            }

                            // Inline Split Editor (`Name` + `Amount`)
                            RowLayout {
                                visible: ingRowItem.isEditingThisRow
                                anchors.fill: parent
                                anchors.topMargin: 4
                                anchors.bottomMargin: 4
                                spacing: 6

                                TextField {
                                    id: ingNameInput
                                    objectName: "nexusRecipeIngredientNameInput_" + String(ingRowItem.index)
                                    Layout.fillWidth: true
                                    implicitHeight: 30
                                    placeholderText: "Ingredient name"
                                    placeholderTextColor: root.textMuted
                                    font.pixelSize: 12
                                    color: root.textPrimary
                                    background: Rectangle {
                                        radius: 5
                                        color: root.cardDeepBg
                                        border.width: 1
                                        border.color: root.accentColor
                                    }
                                    onVisibleChanged: {
                                        if (visible) {
                                            text = String(root.recipeDraftTextA ?? "");
                                            forceActiveFocus();
                                        } else if (inputMethodComposing) {
                                            Qt.inputMethod.commit();
                                        }
                                    }
                                    onAccepted: {
                                        if (inputMethodComposing)
                                            Qt.inputMethod.commit();
                                        ingSaveBtn.commitIng();
                                    }
                                    Keys.onEscapePressed: event => {
                                        if (inputMethodComposing) {
                                            event.accepted = false;
                                            return;
                                        }
                                        root.recipeEditingField = "";
                                        root.recipeEditingIndex = -1;
                                        root.restoreWorkspaceFocus();
                                        event.accepted = true;
                                    }
                                    Keys.onPressed: event => root.forwardWorkspaceShortcut(event, ingNameInput)
                                }

                                TextField {
                                    id: ingAmountInput
                                    objectName: "nexusRecipeIngredientAmountInput_" + String(ingRowItem.index)
                                    Layout.preferredWidth: 130
                                    implicitHeight: 30
                                    placeholderText: "Amount (optional)"
                                    placeholderTextColor: root.textMuted
                                    font.pixelSize: 12
                                    font.family: Appearance.font.family.monospace
                                    color: root.textPrimary
                                    background: Rectangle {
                                        radius: 5
                                        color: root.cardDeepBg
                                        border.width: 1
                                        border.color: root.accentColor
                                    }
                                    onVisibleChanged: {
                                        if (visible)
                                            text = String(root.recipeDraftTextB ?? "");
                                        else if (inputMethodComposing)
                                            Qt.inputMethod.commit();
                                    }
                                    onAccepted: {
                                        if (inputMethodComposing)
                                            Qt.inputMethod.commit();
                                        ingSaveBtn.commitIng();
                                    }
                                    Keys.onEscapePressed: event => {
                                        if (inputMethodComposing) {
                                            event.accepted = false;
                                            return;
                                        }
                                        root.recipeEditingField = "";
                                        root.recipeEditingIndex = -1;
                                        root.restoreWorkspaceFocus();
                                        event.accepted = true;
                                    }
                                    Keys.onPressed: event => root.forwardWorkspaceShortcut(event, ingAmountInput)
                                }

                                Rectangle {
                                    id: ingSaveBtn
                                    objectName: "nexusRecipeIngredientSave_" + String(ingRowItem.index)
                                    radius: 5
                                    color: root.accentColor
                                    implicitWidth: 44
                                    implicitHeight: 30
                                    function commitIng() {
                                        const joined = root.joinRecipeIngredient(ingNameInput.text, ingAmountInput.text);
                                        root.updateRecipeListItem("ingredients", root.rView.ingredients, ingRowItem.index, joined);
                                    }
                                    Text { anchors.centerIn: parent; text: "Save"; font.pixelSize: 10; font.weight: Font.Bold; color: root.onAccentColor }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: ingSaveBtn.commitIng()
                                    }
                                }
                            }

                            Rectangle {
                                visible: ingRowItem.index < ((root.rView.ingredients ?? []).length - 1)
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 1
                                color: Qt.rgba(root.borderSubtle.r, root.borderSubtle.g, root.borderSubtle.b, 0.55)
                            }
                        }
                    }
                }
            }
        }
    }
}

// -------------------------------------------------------------
// 5.3 METHOD SECTION (`Instructions` Connected Step Rail + `Tips` & `Pairs Well With`)
// -------------------------------------------------------------
ColumnLayout {
    id: recipeMethodSection
    objectName: "nexusRecipeMethodSection"
    visible: root.recipeActiveSection === "all" || root.recipeActiveSection === "method"
    Layout.fillWidth: true
    spacing: 18

    // Instructions Card (`.cv-recipe-card--instructions`)
    Rectangle {
        id: recipeInstructionsCard
        objectName: "nexusRecipeInstructionsCard"
        Layout.fillWidth: true
        readonly property int minMethodCardHeight: root.recipeActiveSection === "method"
            ? Math.max(260, root.minDocumentSurfaceHeight - nexusRecipeHero.implicitHeight - 210)
            : 0
        implicitHeight: Math.max(minMethodCardHeight, recipeInstructionsCol.implicitHeight + 36)
        radius: 16
        color: root.cardBg
        border.width: 1
        border.color: root.borderSubtle

        ColumnLayout {
            id: recipeInstructionsCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 14

            // Header (`STEP BY STEP` / `Instructions` + Step Progress Counter + `+ Step`)
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Item {
                    implicitWidth: recipeInstTitleCol.implicitWidth
                    implicitHeight: recipeInstTitleCol.implicitHeight
                    ColumnLayout {
                        id: recipeInstTitleCol
                        spacing: 2
                        Text {
                            text: "STEP BY STEP"
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            font.letterSpacing: 1.6
                            color: root.accentColor
                        }
                        Text {
                            objectName: "nexusRecipeInstructionsHeaderTitle"
                            text: "Instructions"
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            color: recipeInstTitleMouse.containsMouse ? root.accentColor : root.textStrong
                        }
                    }
                    MouseArea {
                        id: recipeInstTitleMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const steps = root.rView?.instructions ?? [];
                            if (steps.length > 0) {
                                const idx = Math.min(steps.length - 1, Math.max(0, root.recipeActiveStepProgress));
                                root.recipeDraftTextA = String(steps[idx] ?? "");
                                root.recipeEditingField = "instruction";
                                root.recipeEditingIndex = idx;
                            } else {
                                root.appendRecipeListItem("instructions", steps, "Describe the next cooking step.", "instruction");
                            }
                        }
                    }
                }
                Item { Layout.fillWidth: true }
                Text {
                    id: recipeStepCounter
                    objectName: "nexusRecipeStepCounter"
                    readonly property int totalSteps: (root.rView.instructions ?? []).length
                    readonly property int doneSteps: root.recipeActiveStepProgress
                    text: totalSteps <= 0
                        ? "No steps yet"
                        : (doneSteps >= totalSteps ? ("All " + String(totalSteps) + " steps complete") : (String(doneSteps) + " of " + String(totalSteps) + " complete"))
                    font.pixelSize: 10
                    font.family: Appearance.font.family.monospace
                    font.weight: Font.Bold
                    color: doneSteps > 0 ? root.accentColor : root.textMuted
                }
                Rectangle {
                    id: addStepBtn
                    objectName: "nexusRecipeAddStepButton"
                    radius: 14
                    implicitHeight: 28
                    implicitWidth: addStepLbl.implicitWidth + 22
                    color: addStepMouse.containsMouse ? root.accentColor : Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.14)
                    border.width: 1
                    border.color: root.accentColor
                    Text {
                        id: addStepLbl
                        anchors.centerIn: parent
                        text: "+ Step"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: addStepMouse.containsMouse ? root.onAccentColor : root.accentColor
                    }
                    MouseArea {
                        id: addStepMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.appendRecipeListItem("instructions", root.rView.instructions, "Describe the next cooking step.", "instruction");
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.borderSubtle }

            // Connected Sequential Step Checklist (`.cv-recipe-steps`)
            ColumnLayout {
                id: recipeInstructionList
                objectName: "nexusRecipeInstructionList"
                Layout.fillWidth: true
                spacing: 0

                Repeater {
                    model: root.rView.instructions ?? []
                    delegate: Item {
                        id: stepRowItem
                        required property string modelData
                        required property int index
                        objectName: "nexusRecipeStepRow_" + String(index)
                        readonly property bool isStepDone: index < root.recipeActiveStepProgress
                        readonly property bool isNextConnectorFilled: (index + 1) < root.recipeActiveStepProgress
                        readonly property bool isLastStep: index === ((root.rView.instructions ?? []).length - 1)
                        readonly property bool isEditingThisStep: root.recipeEditingField === "instruction" && root.recipeEditingIndex === index
                        Layout.fillWidth: true
                        implicitHeight: isEditingThisStep
                            ? Math.max(72, stepEditRow.implicitHeight + 20)
                            : Math.max(60, stepBodyTxt.implicitHeight + 26)

                        // Vertical 8px Connector Rail between rounded-square step buttons (`.cv-recipe-step-check::after`)
                        Rectangle {
                            id: stepConnectorRail
                            objectName: "nexusRecipeStepRail_" + String(stepRowItem.index)
                            visible: !stepRowItem.isLastStep
                            width: 8
                            x: 11 // Centered under 30px button (15 - 4)
                            anchors.top: stepCircleBtn.bottom
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: -13
                            color: stepRowItem.isNextConnectorFilled
                                ? root.accentColor
                                : Qt.rgba(root.borderAccent.r, root.borderAccent.g, root.borderAccent.b, 0.35)
                            z: 1
                        }

                        // 30x30 Rounded-Square Step Checkbox (`.cv-recipe-step-check` in `Recipe.css`)
                        Rectangle {
                            id: stepCircleBtn
                            objectName: "nexusRecipeStepButton_" + String(stepRowItem.index)
                            width: 30
                            height: 30
                            x: 0
                            y: 13
                            radius: 10
                            z: 2
                            color: stepRowItem.isStepDone
                                ? root.accentColor
                                : (stepCircleMouse.containsMouse ? root.cardHoverBg : root.cardDeepBg)
                            border.width: 2
                            border.color: stepRowItem.isStepDone || stepCircleMouse.containsMouse
                                ? root.accentColor
                                : root.borderAccent

                            Text {
                                anchors.centerIn: parent
                                text: stepRowItem.isStepDone ? "✓" : String(stepRowItem.index + 1)
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                color: stepRowItem.isStepDone ? root.onAccentColor : root.accentColor
                            }

                            MouseArea {
                                id: stepCircleMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    const nextProg = stepRowItem.isStepDone ? stepRowItem.index : (stepRowItem.index + 1);
                                    root.setRecipeStepProgress(nextProg);
                                }
                            }
                        }

                        // Step Text in Reading mode (click to edit)
                        Text {
                            id: stepBodyTxt
                            objectName: "nexusRecipeStepText_" + String(stepRowItem.index)
                            visible: !stepRowItem.isEditingThisStep
                            anchors.left: parent.left
                            anchors.leftMargin: 46
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: stepRowItem.modelData
                            font.pixelSize: 13
                            lineHeight: 1.35
                            font.strikeout: stepRowItem.isStepDone
                            color: stepRowItem.isStepDone ? root.textMuted : root.textPrimary
                            wrapMode: Text.Wrap

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.IBeamCursor
                                onClicked: {
                                    root.recipeDraftTextA = stepRowItem.modelData;
                                    root.recipeEditingField = "instruction";
                                    root.recipeEditingIndex = stepRowItem.index;
                                }
                            }
                        }

                        // Step Inline Editor
                        RowLayout {
                            id: stepEditRow
                            visible: stepRowItem.isEditingThisStep
                            anchors.left: parent.left
                            anchors.leftMargin: 46
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            TextArea {
                                id: stepInput
                                objectName: "nexusRecipeStepInput_" + String(stepRowItem.index)
                                Layout.fillWidth: true
                                Layout.minimumHeight: 54
                                font.pixelSize: 13
                                color: root.textPrimary
                                wrapMode: TextEdit.Wrap
                                inputMethodHints: Qt.ImhMultiLine
                                background: Rectangle {
                                    radius: 6
                                    color: root.cardDeepBg
                                    border.width: 1
                                    border.color: root.accentColor
                                }
                                onVisibleChanged: {
                                    if (visible) {
                                        text = String(root.recipeDraftTextA ?? "");
                                        forceActiveFocus();
                                    } else if (inputMethodComposing) {
                                        Qt.inputMethod.commit();
                                    }
                                }
                                Keys.onEscapePressed: event => {
                                    if (inputMethodComposing) {
                                        event.accepted = false;
                                        return;
                                    }
                                    root.recipeEditingField = "";
                                    root.recipeEditingIndex = -1;
                                    root.restoreWorkspaceFocus();
                                    event.accepted = true;
                                }
                                Keys.onPressed: event => {
                                    if (inputMethodComposing || event.key === 0 || event.key === Qt.Key_unknown) {
                                        event.accepted = false;
                                        return;
                                    }
                                    if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_S)) {
                                        Qt.inputMethod.commit();
                                        root.updateRecipeListItem("instructions", root.rView.instructions, stepRowItem.index, stepInput.text);
                                        event.accepted = true;
                                        return;
                                    }
                                    root.forwardWorkspaceShortcut(event, stepInput);
                                }
                            }

                            Rectangle {
                                objectName: "nexusRecipeStepSave_" + String(stepRowItem.index)
                                radius: 5
                                color: root.accentColor
                                implicitWidth: 46
                                implicitHeight: 30
                                Text { anchors.centerIn: parent; text: "Save"; font.pixelSize: 10; font.weight: Font.Bold; color: root.onAccentColor }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.updateRecipeListItem("instructions", root.rView.instructions, stepRowItem.index, stepInput.text);
                                    }
                                }
                            }
                        }

                        Rectangle {
                            visible: !stepRowItem.isLastStep
                            anchors.left: parent.left
                            anchors.leftMargin: 46
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 1
                            color: Qt.rgba(root.borderSubtle.r, root.borderSubtle.g, root.borderSubtle.b, 0.5)
                        }
                    }
                }
            }
        }
    }

    // 2-Column Taped Lined-Paper Support Grid (`Tips` & `Pairs Well With` — `.cv-recipe-support-grid`)
    GridLayout {
        columns: width >= 600 ? 2 : 1
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        columnSpacing: 16
        rowSpacing: 16

        // Left: KITCHEN NOTES / Tips (`.cv-recipe-card--tips`)
        Item {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.alignment: Qt.AlignTop
            implicitHeight: tipsCardRect.implicitHeight + 10

            Rectangle {
                id: tipsCardRect
                objectName: "nexusRecipeTipsCard"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.topMargin: 8
                implicitHeight: Math.max(170, tipsCol.implicitHeight + 32)
                radius: 9
                color: root.cardSubtleBg
                border.width: 1
                border.color: root.borderSubtle
                clip: true

                // Subtle notebook lines matching Viewing Notes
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
                    id: tipsCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 16
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        ColumnLayout {
                            spacing: 1
                            Text { text: "KITCHEN NOTES"; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 1.5; color: root.accentColor }
                            Text { text: "Tips"; font.pixelSize: 17; font.weight: Font.Bold; color: root.textStrong }
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            objectName: "nexusRecipeAddTipButton"
                            radius: 12
                            implicitHeight: 24
                            implicitWidth: addTipTxt.implicitWidth + 16
                            color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.14)
                            border.width: 1
                            border.color: root.accentColor
                            Text { id: addTipTxt; anchors.centerIn: parent; text: "+ Tip"; font.pixelSize: 9; font.weight: Font.Bold; color: root.accentColor }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.appendRecipeListItem("tips", root.rView.tips, "New kitchen tip.", "tip")
                            }
                        }
                    }

                    Repeater {
                        model: root.rView.tips ?? []
                        delegate: Item {
                            required property string modelData
                            required property int index
                            readonly property bool isEditingTip: root.recipeEditingField === "tip" && root.recipeEditingIndex === index
                            Layout.fillWidth: true
                            implicitHeight: isEditingTip ? 34 : Math.max(24, tipTxt.implicitHeight + 6)

                            Text {
                                id: tipTxt
                                visible: !parent.isEditingTip
                                anchors.fill: parent
                                text: "•  " + modelData
                                font.pixelSize: 12
                                color: root.textPrimary
                                wrapMode: Text.Wrap
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.IBeamCursor
                                    onClicked: {
                                        root.recipeDraftTextA = modelData;
                                        root.recipeEditingField = "tip";
                                        root.recipeEditingIndex = index;
                                    }
                                }
                            }

                            RowLayout {
                                visible: parent.isEditingTip
                                anchors.fill: parent
                                spacing: 4
                                TextField {
                                    id: tipEditField
                                    Layout.fillWidth: true
                                    implicitHeight: 28
                                    font.pixelSize: 11
                                    color: root.textPrimary
                                    background: Rectangle { radius: 4; color: root.cardBg; border.width: 1; border.color: root.accentColor }
                                    onVisibleChanged: {
                                        if (visible) {
                                            text = String(root.recipeDraftTextA ?? "");
                                            forceActiveFocus();
                                        } else if (inputMethodComposing) {
                                            Qt.inputMethod.commit();
                                        }
                                    }
                                    onAccepted: {
                                        if (inputMethodComposing)
                                            Qt.inputMethod.commit();
                                        root.updateRecipeListItem("tips", root.rView.tips, index, text);
                                    }
                                    Keys.onEscapePressed: event => {
                                        if (inputMethodComposing) {
                                            event.accepted = false;
                                            return;
                                        }
                                        root.recipeEditingField = "";
                                        root.recipeEditingIndex = -1;
                                        root.restoreWorkspaceFocus();
                                        event.accepted = true;
                                    }
                                    Keys.onPressed: event => root.forwardWorkspaceShortcut(event, tipEditField)
                                }
                                Rectangle {
                                    radius: 4
                                    color: root.accentColor
                                    implicitWidth: 42
                                    implicitHeight: 26
                                    Text { anchors.centerIn: parent; text: "Save"; font.pixelSize: 10; font.weight: Font.Bold; color: root.onAccentColor }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.updateRecipeListItem("tips", root.rView.tips, index, tipEditField.text)
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        visible: (root.rView.tips ?? []).length === 0
                        text: "Add prep shortcuts, heat control notes, or storage advice."
                        font.pixelSize: 11
                        font.italic: true
                        color: root.textMuted
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }
                }
            }

            // Top-right angled corner tape strip (`.cv-recipe-card--tips::before`)
            Rectangle {
                width: 88
                height: 18
                anchors.right: parent.right
                anchors.rightMargin: 18
                y: 2
                rotation: 26
                radius: 3
                color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.20)
                border.width: 1
                border.color: Qt.rgba(root.textStrong.r, root.textStrong.g, root.textStrong.b, 0.22)
            }
        }

        // Right: SERVE IT WITH / Pairs Well With (`.cv-recipe-card--pairings`)
        Item {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.alignment: Qt.AlignTop
            implicitHeight: pairingsCardRect.implicitHeight + 10

            Rectangle {
                id: pairingsCardRect
                objectName: "nexusRecipePairingsCard"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.topMargin: 8
                implicitHeight: Math.max(170, pairingsCol.implicitHeight + 32)
                radius: 9
                color: root.cardSubtleBg
                border.width: 1
                border.color: root.borderSubtle
                clip: true

                // Subtle notebook lines matching Viewing Notes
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
                    id: pairingsCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 16
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        ColumnLayout {
                            spacing: 1
                            Text { text: "SERVE IT WITH"; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 1.5; color: root.accentColor }
                            Text { text: "Pairs Well With"; font.pixelSize: 17; font.weight: Font.Bold; color: root.textStrong }
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            objectName: "nexusRecipeAddPairingButton"
                            radius: 12
                            implicitHeight: 24
                            implicitWidth: addPairTxt.implicitWidth + 16
                            color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.14)
                            border.width: 1
                            border.color: root.accentColor
                            Text { id: addPairTxt; anchors.centerIn: parent; text: "+ Pairing"; font.pixelSize: 9; font.weight: Font.Bold; color: root.accentColor }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.appendRecipeListItem("pairs_well_with", root.rView.pairings, "New pairing suggestion.", "pairing")
                            }
                        }
                    }

                    Repeater {
                        model: root.rView.pairings ?? []
                        delegate: Item {
                            required property string modelData
                            required property int index
                            readonly property bool isEditingPairing: root.recipeEditingField === "pairing" && root.recipeEditingIndex === index
                            Layout.fillWidth: true
                            implicitHeight: isEditingPairing ? 34 : Math.max(24, pairTxt.implicitHeight + 6)

                            Text {
                                id: pairTxt
                                visible: !parent.isEditingPairing
                                anchors.fill: parent
                                text: "•  " + modelData
                                font.pixelSize: 12
                                color: root.textPrimary
                                wrapMode: Text.Wrap
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.IBeamCursor
                                    onClicked: {
                                        root.recipeDraftTextA = modelData;
                                        root.recipeEditingField = "pairing";
                                        root.recipeEditingIndex = index;
                                    }
                                }
                            }

                            RowLayout {
                                visible: parent.isEditingPairing
                                anchors.fill: parent
                                spacing: 4
                                TextField {
                                    id: pairingEditField
                                    Layout.fillWidth: true
                                    implicitHeight: 28
                                    font.pixelSize: 11
                                    color: root.textPrimary
                                    background: Rectangle { radius: 4; color: root.cardBg; border.width: 1; border.color: root.accentColor }
                                    onVisibleChanged: {
                                        if (visible) {
                                            text = String(root.recipeDraftTextA ?? "");
                                            forceActiveFocus();
                                        } else if (inputMethodComposing) {
                                            Qt.inputMethod.commit();
                                        }
                                    }
                                    onAccepted: {
                                        if (inputMethodComposing)
                                            Qt.inputMethod.commit();
                                        root.updateRecipeListItem("pairs_well_with", root.rView.pairings, index, text);
                                    }
                                    Keys.onEscapePressed: event => {
                                        if (inputMethodComposing) {
                                            event.accepted = false;
                                            return;
                                        }
                                        root.recipeEditingField = "";
                                        root.recipeEditingIndex = -1;
                                        root.restoreWorkspaceFocus();
                                        event.accepted = true;
                                    }
                                    Keys.onPressed: event => root.forwardWorkspaceShortcut(event, pairingEditField)
                                }
                                Rectangle {
                                    radius: 4
                                    color: root.accentColor
                                    implicitWidth: 42
                                    implicitHeight: 26
                                    Text { anchors.centerIn: parent; text: "Save"; font.pixelSize: 10; font.weight: Font.Bold; color: root.onAccentColor }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.updateRecipeListItem("pairs_well_with", root.rView.pairings, index, pairingEditField.text)
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        visible: (root.rView.pairings ?? []).length === 0
                        text: "Add side dishes, drinks, or condiments that complement this dish."
                        font.pixelSize: 11
                        font.italic: true
                        color: root.textMuted
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }
                }
            }

            // Top-left angled corner tape strip (`.cv-recipe-card--pairings::before`)
            Rectangle {
                width: 88
                height: 18
                anchors.left: parent.left
                anchors.leftMargin: 18
                y: 2
                rotation: -26
                radius: 3
                color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.20)
                border.width: 1
                border.color: Qt.rgba(root.textStrong.r, root.textStrong.g, root.textStrong.b, 0.22)
            }
        }
    }
}

// -------------------------------------------------------------
// 5.4 PERSONAL NOTE SECTION (`YOUR VARIATION` / `Personal Note` Lined Paper Card)
// -------------------------------------------------------------
Item {
    id: recipeNotesSection
    objectName: "nexusRecipeNotesSection"
    visible: root.recipeActiveSection === "all" || root.recipeActiveSection === "notes"
    Layout.fillWidth: true
    implicitHeight: recipePersonalNoteCard.implicitHeight + 10

    Rectangle {
        id: recipePersonalNoteCard
        objectName: "nexusRecipePersonalNoteCard"
        readonly property int minPersonalNoteHeight: Math.max(
            220,
            root.minDocumentSurfaceHeight
                - nexusRecipeHero.implicitHeight
                - (recipeOverviewSection.visible ? recipeOverviewSection.implicitHeight + 22 : 0)
                - (recipeMethodSection.visible ? recipeMethodSection.implicitHeight + 22 : 0)
                - 84
        )
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: 8
        implicitHeight: Math.max(minPersonalNoteHeight, recipePersonalNoteCol.implicitHeight + 36)
        radius: 9
        color: root.cardSubtleBg
        border.width: 1
        border.color: root.recipeEditingPersonalNote ? root.accentColor : root.borderSubtle
        clip: true

        // Subtle notebook lines matching Viewing Notes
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
            id: recipePersonalNoteCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    spacing: 1
                    Text { text: "YOUR VARIATION"; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 1.5; color: root.accentColor }
                    Text { text: "Personal Note"; font.pixelSize: 19; font.weight: Font.Bold; color: root.textStrong }
                }
                Item { Layout.fillWidth: true }
                Text {
                    objectName: "nexusRecipeEditPersonalNotePrompt"
                    text: root.recipeEditingPersonalNote ? "Editing · Esc to finish" : "Click note to edit"
                    font.pixelSize: 10
                    font.family: Appearance.font.family.monospace
                    color: (recipePersonalNoteHeaderMouse.containsMouse || root.recipeEditingPersonalNote) ? root.accentColor : root.textMuted
                    MouseArea {
                        id: recipePersonalNoteHeaderMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.recipeEditingPersonalNote) {
                                if (root.service)
                                    root.service.saveRecipePersonalNotes(recipePersonalNoteEditor.text);
                                root.recipeEditingPersonalNote = false;
                                root.restoreWorkspaceFocus();
                            } else {
                                recipePersonalNoteEditor.text = String(root.rView.personalNotes ?? "");
                                root.recipeEditingPersonalNote = true;
                            }
                        }
                    }
                }
            }

            // Reading Mode (Default): Click to switch to Editing Mode
            Item {
                id: recipePersonalNoteReadingArea
                objectName: "nexusRecipePersonalNoteReadingArea"
                visible: !root.recipeEditingPersonalNote
                Layout.fillWidth: true
                implicitHeight: Math.max(90, recipePersonalNoteCard.minPersonalNoteHeight - 86, recipePersonalNoteTxt.implicitHeight + 16)

                Text {
                    id: recipePersonalNoteTxt
                    objectName: "nexusRecipePersonalNoteText"
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    readonly property bool hasNote: String(root.rView.personalNotes ?? "").trim().length > 0
                    text: hasNote
                        ? (String(root.rView.personalNotesHtml ?? "").length > 0
                            ? root.themeRichHtml(root.rView.personalNotesHtml)
                            : root.renderMarkdownBlocksHtml(root.rView.personalNotes ?? ""))
                        : "Click to record how your batch turned out, adjustments to seasoning, or what you want to try next time..."
                    textFormat: hasNote ? Text.RichText : Text.PlainText
                    font.pixelSize: 13
                    font.italic: !hasNote
                    lineHeight: 28
                    lineHeightMode: Text.FixedHeight
                    color: hasNote ? root.textPrimary : root.textMuted
                    wrapMode: Text.Wrap
                    onLinkActivated: link => {
                        if (root.service && link.startsWith("wikilink:"))
                            root.service.followWikilink(root._decodeWikilinkHref(link));
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    z: -1
                    cursorShape: Qt.IBeamCursor
                    onClicked: {
                        recipePersonalNoteEditor.text = String(root.rView.personalNotes ?? "");
                        root.recipeEditingPersonalNote = true;
                    }
                }
            }

            // Editing Mode (Activated on Click)
            ColumnLayout {
                visible: root.recipeEditingPersonalNote && root.noteKind === "recipe"
                Layout.fillWidth: true
                spacing: 8

                TextArea {
                    id: recipePersonalNoteEditor
                    objectName: "nexusRecipePersonalNoteEditor"
                    property bool _cancelingPersonalNote: false
                    Layout.fillWidth: true
                    Layout.minimumHeight: 110
                    placeholderText: "Write your personal cooking notes here..."
                    placeholderTextColor: root.textMuted
                    font.pixelSize: 13
                    color: root.textPrimary
                    wrapMode: TextEdit.Wrap
                    inputMethodHints: Qt.ImhMultiLine
                    background: Item {}
                    Component.onCompleted: text = String(root.rView.personalNotes ?? "")
                    onVisibleChanged: {
                        if (visible) {
                            text = String(root.rView.personalNotes ?? "");
                            Qt.callLater(() => { if (recipePersonalNoteEditor.visible) recipePersonalNoteEditor.forceActiveFocus(); });
                        } else if (inputMethodComposing) {
                            Qt.inputMethod.commit();
                        }
                    }
                    onActiveFocusChanged: {
                        if (!activeFocus && visible && !inputMethodComposing && root.recipeEditingPersonalNote && root.noteKind === "recipe" && !_cancelingPersonalNote && !recipePersonalNoteCancelMouse.containsMouse && !recipePersonalNoteCancelMouse.pressed) {
                            if (root.service && recipePersonalNoteEditor.text !== String(root.rView.personalNotes ?? ""))
                                root.service.saveRecipePersonalNotes(recipePersonalNoteEditor.text);
                            root.recipeEditingPersonalNote = false;
                        }
                    }
                    Keys.onEscapePressed: event => {
                        if (inputMethodComposing) {
                            event.accepted = false;
                            return;
                        }
                        Qt.inputMethod.commit();
                        if (root.service)
                            root.service.saveRecipePersonalNotes(recipePersonalNoteEditor.text);
                        root.recipeEditingPersonalNote = false;
                        root.restoreWorkspaceFocus();
                        event.accepted = true;
                    }
                    Keys.onPressed: event => {
                        if (inputMethodComposing || event.key === 0 || event.key === Qt.Key_unknown) {
                            event.accepted = false;
                            return;
                        }
                        if (root.forwardWorkspaceShortcut(event, recipePersonalNoteEditor))
                            return;
                        if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_S)) {
                            Qt.inputMethod.commit();
                            if (root.service)
                                root.service.saveRecipePersonalNotes(recipePersonalNoteEditor.text);
                            root.recipeEditingPersonalNote = false;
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
                        objectName: "nexusRecipePersonalNoteCancelButton"
                        radius: 5
                        color: root.cardRaisedBg
                        border.width: 1
                        border.color: root.borderSubtle
                        implicitWidth: 54
                        implicitHeight: 24
                        Text { anchors.centerIn: parent; text: "Cancel"; font.pixelSize: 10; color: root.textSecondary }
                        MouseArea {
                            id: recipePersonalNoteCancelMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                recipePersonalNoteEditor._cancelingPersonalNote = true;
                                recipePersonalNoteEditor.text = String(root.rView.personalNotes ?? "");
                                root.recipeEditingPersonalNote = false;
                                recipePersonalNoteEditor._cancelingPersonalNote = false;
                                root.restoreWorkspaceFocus();
                            }
                        }
                    }
                    Rectangle {
                        objectName: "nexusRecipePersonalNoteSaveButton"
                        radius: 5
                        color: root.accentColor
                        implicitWidth: 68
                        implicitHeight: 24
                        Text { anchors.centerIn: parent; text: "Save Note"; font.pixelSize: 10; font.weight: Font.Bold; color: root.onAccentColor }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.service)
                                    root.service.saveRecipePersonalNotes(recipePersonalNoteEditor.text);
                                root.recipeEditingPersonalNote = false;
                                root.restoreWorkspaceFocus();
                            }
                        }
                    }
                }
            }
        }
    }

    // Top translucent tape strip
    Rectangle {
        width: 104
        height: 19
        anchors.horizontalCenter: parent.horizontalCenter
        y: 0
        rotation: -1.6
        radius: 3
        color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.20)
        border.width: 1
        border.color: Qt.rgba(root.textStrong.r, root.textStrong.g, root.textStrong.b, 0.22)
    }
}
}
}
