import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs
import qs.services
import qs.services as HostServices
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import ".." as NexusComponents

ColumnLayout {
    id: vocabUnitRoot
    objectName: "nexusVocabUnitView"
    property var hostRoot: null
    readonly property var root: hostRoot
    spacing: 14

    readonly property var srService: HostServices.AlisIntergration?.spacedRepetition
        ?? HostServices.AlisIntergration?.session?.spacedRepetition
        ?? null
    readonly property int _srRevision: Number(srService?._dataRevision ?? 0)
    readonly property int _srReadyFlag: Boolean(srService?.ready) ? 1 : 0

    property bool studyMode: false
    property bool revealAllInStudy: false
    property var revealedTerms: ({})
    property var expandedRatings: ({})
    property string searchQuery: ""
    property string levelFilter: "ALL"
    property string statusFilter: "ALL"
    property string densityMode: "cards" // "cards" | "compact"
    property bool addWordOpen: false
    property bool workbookExpanded: false

    function _step(c: color): color {
        return ColorUtils.tonalStep(c, c.hslLightness > 0.86 ? -0.022 : 0.022);
    }
    readonly property color layer1Color: root.cardBg
    readonly property color layer2Color: _step(layer1Color)
    readonly property color layer3Color: _step(layer2Color)
    readonly property color heroAccentTint: ColorUtils.mix(root.accentColor, layer1Color, 0.14)
    readonly property color toggledBg: ColorUtils.ensureContrastSurface(ColorUtils.mix(root.accentColor, layer2Color, 0.85), layer1Color.hslLightness < 0.5, 5.1)
    readonly property color toggledFg: ColorUtils.ensureReadable(root.onAccentColor, toggledBg, 5.1)
    readonly property color chipTextCol: ColorUtils.ensureReadable(root.textPrimary, layer2Color, 4.8)

    function levelBadgeColor(lvl: string): color {
        const up = String(lvl ?? "").toUpperCase();
        if (up === "A1" || up === "A2")
            return ColorUtils.ensureReadable(Qt.color("#73daca"), layer2Color, 4.5);
        if (up === "B1" || up === "B2")
            return ColorUtils.ensureReadable(Qt.color("#7aa2f7"), layer2Color, 4.5);
        if (up === "C1" || up === "C2")
            return ColorUtils.ensureReadable(Qt.color("#bb9af7"), layer2Color, 4.5);
        return ColorUtils.ensureReadable(root.accentColor, layer2Color, 4.5);
    }

    function openSourcePdf(): void {
        const raw = String(vocabUnitRoot.parsedUnit.sourceTarget ?? "").replace(/^\[\[|\]\]$/g, "").trim();
        if (!raw || !root?.service)
            return;
        const lowerRaw = raw.toLowerCase();
        const noPdf = lowerRaw.replace(/\.pdf$/i, "");
        const files = root.service.flatFiles ?? [];
        for (let i = 0; i < files.length; ++i) {
            const f = files[i];
            if (!f)
                continue;
            const relL = String(f.relPath ?? "").toLowerCase();
            const stemL = String(f.stem ?? "").toLowerCase();
            if (relL === lowerRaw || relL.endsWith("/" + lowerRaw) || stemL === noPdf) {
                root.service.openFile(f.relPath, true);
                return;
            }
        }
        if (typeof root.service.followWikilink === "function")
            root.service.followWikilink(raw);
    }

    function openInSpacedRepetition(): void {
        const sr = vocabUnitRoot.srService;
        if (sr && typeof sr.ensureLoaded === "function")
            sr.ensureLoaded();
        if (root?.workspace && typeof root.workspace.openSpacedRepetitionDashboard === "function") {
            root.workspace.openSpacedRepetitionDashboard();
            return;
        }
        GlobalStates.dashboardPageId = "spacedRepetition";
        GlobalStates.nexusOpen = false;
        GlobalStates.dashboardOpen = true;
    }

    function toggleCardRevealed(termKey: string): void {
        const next = Object.assign({}, vocabUnitRoot.revealedTerms);
        next[termKey] = !Boolean(next[termKey]);
        vocabUnitRoot.revealedTerms = next;
    }

    function isCardRevealed(termKey: string): bool {
        if (!vocabUnitRoot.studyMode || vocabUnitRoot.revealAllInStudy)
            return true;
        return Boolean(vocabUnitRoot.revealedTerms[termKey]);
    }

    function toggleRatingDrawer(termKey: string): void {
        const next = Object.assign({}, vocabUnitRoot.expandedRatings);
        next[termKey] = !Boolean(next[termKey]);
        vocabUnitRoot.expandedRatings = next;
    }

    function _shortDayIso(): string {
        return new Date().toISOString().slice(0, 10);
    }

    function _parseUnitMarkdown(rawContent: string, docObj: var): var {
        const text = String(rawContent ?? "");
        const relPath = String(docObj?.relPath ?? "");
        let body = text.replace(/^---\r?\n[\s\S]*?\r?\n---\r?\n?/, "");

        const fm = docObj?.frontmatter ?? ({});
        const ds = docObj?.dossier ?? ({});
        let bookLabel = String(fm.book ?? ds.book ?? "").replace(/^\[\[|\]\]$/g, "").trim();
        if (!bookLabel && relPath.length > 0) {
            const parts = relPath.split("/");
            if (parts.length >= 2)
                bookLabel = parts[parts.length - 2].replace(/_/g, " ");
        }
        let unitLabel = String(ds.unit ?? fm.unit ?? docObj?.title ?? "").replace(/^\[\[|\]\]$/g, "").trim();
        unitLabel = unitLabel.replace(/_/g, " ");
        const sourceTarget = String(fm.source ?? ds.source ?? "").replace(/^\[\[|\]\]$/g, "").trim();

        const lines = body.split(/\r?\n/);
        let practiceIdx = lines.length;
        for (let i = 0; i < lines.length; ++i) {
            const tr = lines[i].trim();
            if (/^Exercise\s+1\b/i.test(tr) || /^\*\*Reading Comprehension\*\*/i.test(tr)) {
                practiceIdx = i;
                break;
            }
        }
        const cardLines = lines.slice(0, practiceIdx);
        const practiceMarkdown = lines.slice(practiceIdx).join("\n").trim();

        const cards = [];
        const levelCounts = {};
        let i = 0;
        while (i < cardLines.length) {
            const cur = cardLines[i].trim();
            if ((cur === "?" || cur === "??") && i > 0 && i + 1 < cardLines.length) {
                const headLine = cardLines[i + 1].trim();
                const mHead = /^\*\*(.+?)\*\*(?:\s*\(([A-C][12])\))?(?:\s*\(([^)]+)\))?\s*$/i.exec(headLine);
                if (mHead) {
                    const term = mHead[1].trim();
                    const level = String(mHead[2] ?? "").toUpperCase();
                    const phonetic = String(mHead[3] ?? "").trim();

                    let s = i - 1;
                    while (s > 0) {
                        const prevT = cardLines[s - 1].trim();
                        if (!prevT || prevT.startsWith("<!--SR:") || prevT.startsWith("📝") || prevT.startsWith("📥") || prevT.startsWith("ℹ️"))
                            break;
                        s--;
                    }
                    const frontRaw = cardLines.slice(s, i).map(l => l.trim()).filter(Boolean).join(" ");

                    let e = i + 2;
                    let meaningEn = "";
                    let meaningVi = "";
                    const collocations = [];
                    let morphology = "";
                    let synonyms = [];
                    let antonyms = [];
                    let notes = "";
                    let srSchedule = null;
                    let inCollocs = false;

                    while (e < cardLines.length) {
                        const bl = cardLines[e].trim();
                        if (!bl || bl === "---")
                            break;
                        const mSr = /<!--\s*SR:!(\d{4}-\d{2}-\d{2}),(\d+),(\d+)\s*-->/.exec(bl);
                        if (mSr) {
                            srSchedule = {
                                dueDate: mSr[1],
                                interval: parseInt(mSr[2], 10) || 1,
                                ease: parseInt(mSr[3], 10) || 250
                            };
                            e++;
                            break;
                        }
                        let m = null;
                        if ((m = /^[-*•]\s*\*\*Meaning\s*(?:\(EN\))?\s*:\*\*\s*(.+)$/i.exec(bl))) {
                            meaningEn = m[1].trim();
                            inCollocs = false;
                        } else if ((m = /^[-*•]\s*\*\*(?:Nghĩa|Meaning|Definition)\s*:\*\*\s*(.+)$/i.exec(bl))) {
                            meaningVi = m[1].trim();
                            inCollocs = false;
                        } else if (/^[-*•]\s*\*\*Collocations\s*:\*\*/i.test(bl)) {
                            inCollocs = true;
                        } else if ((m = /^[-*•]\s*\*\*Morphology\s*:\*\*\s*(.+)$/i.exec(bl))) {
                            morphology = m[1].trim();
                            inCollocs = false;
                        } else if ((m = /^[-*•]\s*\*\*Synonyms\s*:\*\*\s*(.+)$/i.exec(bl))) {
                            synonyms = m[1].split(",").map(x => x.trim()).filter(Boolean);
                            inCollocs = false;
                        } else if ((m = /^[-*•]\s*\*\*Antonyms\s*:\*\*\s*(.+)$/i.exec(bl))) {
                            antonyms = m[1].split(",").map(x => x.trim()).filter(Boolean);
                            inCollocs = false;
                        } else if ((m = /^[-*•]\s*\*\*Notes?\s*:\*\*\s*(.+)$/i.exec(bl))) {
                            notes = m[1].trim();
                            inCollocs = false;
                        } else if (inCollocs && /^[-*•]\s+(.+)$/.test(bl)) {
                            collocations.push(bl.replace(/^[-*•]\s+/, "").trim());
                        }
                        e++;
                    }

                    let pos = "";
                    let shortHint = "";
                    let frontBefore = frontRaw;
                    let frontAfter = "";
                    let blankInside = "";
                    const mBlank = /\*\*____\*\*\s*(?:\(([^)]+)\))?/.exec(frontRaw);
                    if (mBlank) {
                        frontBefore = frontRaw.slice(0, mBlank.index);
                        frontAfter = frontRaw.slice(mBlank.index + mBlank[0].length);
                        blankInside = String(mBlank[1] ?? "").trim();
                        const hintParts = blankInside.split(/\s*(?:—|–|-)\s*/);
                        if (hintParts.length >= 2) {
                            pos = hintParts[0].trim();
                            shortHint = hintParts.slice(1).join(" — ").trim();
                        } else {
                            shortHint = blankInside;
                        }
                    }

                    const viFull = (shortHint && meaningVi && meaningVi.toLowerCase().indexOf(shortHint.toLowerCase()) < 0 && meaningVi.indexOf("—") < 0)
                        ? (shortHint + " — " + meaningVi)
                        : (meaningVi || shortHint);

                    if (level)
                        levelCounts[level] = (levelCounts[level] || 0) + 1;

                    cards.push({
                        index: cards.length + 1,
                        term: term,
                        termKey: term.toLowerCase(),
                        level: level,
                        phonetic: phonetic,
                        pos: pos,
                        shortHint: shortHint,
                        blankInside: blankInside,
                        frontBefore: frontBefore,
                        frontAfter: frontAfter,
                        frontRaw: frontRaw,
                        meaningEn: meaningEn,
                        meaningVi: viFull,
                        collocations: collocations,
                        morphology: morphology,
                        synonyms: synonyms,
                        antonyms: antonyms,
                        notes: notes,
                        mdSchedule: srSchedule
                    });
                    i = e;
                    continue;
                }
            }
            i++;
        }

        const levelsOrdered = ["A1", "A2", "B1", "B2", "C1", "C2"].filter(l => (levelCounts[l] || 0) > 0);
        return {
            bookLabel: bookLabel || "Vocabulary Unit",
            unitLabel: unitLabel || "Vocabulary List",
            sourceTarget: sourceTarget,
            cards: cards,
            levelsOrdered: levelsOrdered,
            levelCounts: levelCounts,
            practiceMarkdown: practiceMarkdown
        };
    }

    readonly property var parsedUnit: vocabUnitRoot._parseUnitMarkdown(root.doc?.content ?? "", root.doc)

    readonly property var srCardsByTerm: {
        const _rev = vocabUnitRoot._srRevision;
        const _rdy = vocabUnitRoot._srReadyFlag;
        void(_rev);
        void(_rdy);
        const unitCards = vocabUnitRoot.parsedUnit.cards;
        if (!vocabUnitRoot.srService || !Array.isArray(vocabUnitRoot.srService.cards) || unitCards.length === 0)
            return ({});
        const needed = Object.create(null);
        for (let i = 0; i < unitCards.length; ++i)
            needed[unitCards[i].termKey] = true;
        const rel = String(root.doc?.relPath ?? "").trim();
        const found = Object.create(null);
        const allSr = vocabUnitRoot.srService.cards;
        for (let j = 0; j < allSr.length; ++j) {
            const c = allSr[j];
            if (!c)
                continue;
            const tk = String(c.term ?? c.headword ?? c.front ?? "").trim().toLowerCase();
            if (!needed[tk])
                continue;
            if (!found[tk] || (rel && String(c.sourceRelPath ?? "") === rel))
                found[tk] = c;
        }
        return found;
    }

    readonly property var enrichedCards: {
        const unitCards = vocabUnitRoot.parsedUnit.cards;
        const srMap = vocabUnitRoot.srCardsByTerm;
        const nowMs = Date.now();
        const todayIso = vocabUnitRoot._shortDayIso();
        const out = [];
        for (let i = 0; i < unitCards.length; ++i) {
            const c = unitCards[i];
            const live = srMap[c.termKey] ?? null;
            let statusKey = "new";
            let statusLabel = Translation.tr("New");
            let dueInfo = "";
            let liveId = live ? String(live.id ?? "") : "";
            let effectivePos = c.pos || String(live?.pos ?? "");
            let effectiveEn = c.meaningEn || String(live?.definitionEn ?? live?.meaning ?? "");
            let effectiveMorph = c.morphology || String(live?.morphologyText ?? "");
            let effectiveSyns = (c.synonyms && c.synonyms.length > 0) ? c.synonyms : (Array.isArray(live?.synonyms) ? live.synonyms : []);
            let effectiveAnts = (c.antonyms && c.antonyms.length > 0) ? c.antonyms : (Array.isArray(live?.antonyms) ? live.antonyms : []);
            let effectiveNotes = c.notes || String(live?.notes ?? "");

            if (live) {
                const st = String(live.state ?? "new").toLowerCase();
                const reps = Number(live.reps) || 0;
                const interval = Number(live.interval) || 0;
                const dueAt = Number(live.dueAt) || 0;
                const dueD = String(live.dueDate ?? "");
                if (st === "new" && reps === 0) {
                    statusKey = "new";
                    statusLabel = Translation.tr("New");
                } else if (dueAt > 0 && dueAt <= nowMs) {
                    statusKey = "due";
                    statusLabel = Translation.tr("Due");
                    dueInfo = dueD;
                } else if (st === "mature" || interval >= 21) {
                    statusKey = "mastered";
                    statusLabel = interval > 0 ? (Translation.tr("Mastered") + " · " + interval + "d") : Translation.tr("Mastered");
                    dueInfo = dueD;
                } else {
                    statusKey = "learning";
                    statusLabel = interval > 0 ? (Translation.tr("In ") + interval + "d") : Translation.tr("Learning");
                    dueInfo = dueD;
                }
            } else if (c.mdSchedule) {
                const md = c.mdSchedule;
                if (md.dueDate <= todayIso) {
                    statusKey = "due";
                    statusLabel = Translation.tr("Due");
                } else if (md.interval >= 21) {
                    statusKey = "mastered";
                    statusLabel = Translation.tr("Mastered") + " · " + md.interval + "d";
                } else {
                    statusKey = "learning";
                    statusLabel = Translation.tr("In ") + md.interval + "d";
                }
                dueInfo = md.dueDate;
            }

            out.push(Object.assign({}, c, {
                liveId: liveId,
                liveCard: live,
                statusKey: statusKey,
                statusLabel: statusLabel,
                dueInfo: dueInfo,
                effectivePos: effectivePos,
                effectiveEn: effectiveEn,
                effectiveMorph: effectiveMorph,
                effectiveSyns: effectiveSyns,
                effectiveAnts: effectiveAnts,
                effectiveNotes: effectiveNotes
            }));
        }
        return out;
    }

    readonly property var progressSummary: {
        const list = vocabUnitRoot.enrichedCards;
        let mastered = 0, learning = 0, due = 0, fresh = 0;
        for (let i = 0; i < list.length; ++i) {
            const k = list[i].statusKey;
            if (k === "mastered") mastered++;
            else if (k === "due") due++;
            else if (k === "learning") learning++;
            else fresh++;
        }
        const total = list.length;
        const pct = total > 0 ? Math.round(((mastered + learning * 0.5) / total) * 100) : 0;
        return { total: total, mastered: mastered, learning: learning, due: due, fresh: fresh, pct: pct };
    }

    readonly property var filteredCards: {
        const list = vocabUnitRoot.enrichedCards;
        const q = vocabUnitRoot.searchQuery.trim().toLowerCase();
        const lvl = vocabUnitRoot.levelFilter;
        const st = vocabUnitRoot.statusFilter;
        const out = [];
        for (let i = 0; i < list.length; ++i) {
            const item = list[i];
            if (lvl !== "ALL" && item.level !== lvl)
                continue;
            if (st !== "ALL" && item.statusKey !== st)
                continue;
            if (q.length > 0) {
                const hay = (item.term + " " + item.meaningVi + " " + item.effectiveEn + " " + item.frontRaw + " " + item.collocations.join(" ")).toLowerCase();
                if (hay.indexOf(q) < 0)
                    continue;
            }
            out.push(item);
        }
        return out;
    }

    function addQuickWordToNote(): void {
        const term = newTermField.text.trim();
        const pos = newPosField.text.trim() || "Verb";
        const lvl = newLevelField.text.trim().toUpperCase() || "B2";
        const ipa = newIpaField.text.trim();
        const vi = newViField.text.trim();
        const en = newEnField.text.trim();
        let ex = newExField.text.trim();
        if (!term)
            return;
        const hintStr = vi ? `${pos} — ${vi}` : pos;
        const blankToken = `**____** (${hintStr})`;
        if (!ex) {
            ex = `Practice using ${blankToken} naturally in context.`;
        } else {
            const reWord = new RegExp("\\b" + term.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "\\b", "i");
            if (reWord.test(ex))
                ex = ex.replace(reWord, blankToken);
            else if (ex.indexOf("**____**") < 0)
                ex = ex + ` (${blankToken})`;
        }
        const blkLines = [ex, "?"];
        blkLines.push(`**${term}**` + (lvl ? ` (${lvl})` : "") + (ipa ? ` (${ipa.startsWith("(") ? ipa.slice(1, -1) : ipa})` : ""));
        if (en)
            blkLines.push(`* **Meaning (EN):** ${en}`);
        if (vi)
            blkLines.push(`* **Nghĩa:** ${vi}`);
        const newBlock = blkLines.join("\n");

        if (root?.service) {
            const curBody = String(root.service.getNoteBodyMarkdown() ?? "");
            const lines = curBody.split(/\r?\n/);
            let insertAt = lines.length;
            for (let i = 0; i < lines.length; ++i) {
                const tr = lines[i].trim();
                if (/^Exercise\s+1\b/i.test(tr) || /^\*\*Reading Comprehension/i.test(tr)) {
                    insertAt = i;
                    break;
                }
            }
            const before = lines.slice(0, insertAt).join("\n").replace(/\n+$/, "");
            const after = lines.slice(insertAt).join("\n").replace(/^\n+/, "");
            const nextBody = [before, newBlock, after].filter(Boolean).join("\n\n");
            root.service.saveNoteBodyMarkdown(nextBody);
        }
        if (vocabUnitRoot.srService && typeof vocabUnitRoot.srService.addCard === "function") {
            vocabUnitRoot.srService.addCard({
                category: "vocabulary",
                deck: "English Vocabulary",
                language: "en",
                term: term,
                pos: pos.toLowerCase(),
                level: lvl,
                phonetic: ipa,
                meaning: en || vi,
                definitionEn: en,
                meaningVi: vi,
                example: ex.replace(/\*\*____\*\*\s*(?:\([^)]+\))?/g, term),
                sourceRelPath: String(root.doc?.relPath ?? "")
            });
        }
        newTermField.text = "";
        newIpaField.text = "";
        newViField.text = "";
        newEnField.text = "";
        newExField.text = "";
        vocabUnitRoot.addWordOpen = false;
    }

    // ── 1. EDITORIAL VOCABULARY UNIT HERO CARD ──
    Rectangle {
        id: unitHeroCard
        objectName: "nexusVocabUnitHeroCard"
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: heroCol.implicitHeight + 28
        radius: 12
        color: vocabUnitRoot.layer1Color

        ColumnLayout {
            id: heroCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14
            spacing: 12

            // Top eyebrow + Book & PDF Source pill
            Flow {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 8

                Rectangle {
                    height: 22
                    implicitWidth: eyebrowRow.implicitWidth + 14
                    radius: 11
                    color: ColorUtils.mix(root.accentColor, vocabUnitRoot.layer2Color, 0.22)
                    RowLayout {
                        id: eyebrowRow
                        anchors.centerIn: parent
                        spacing: 5
                        MaterialSymbol {
                            text: "auto_stories"
                            iconSize: 13
                            color: ColorUtils.ensureReadable(root.accentColor, vocabUnitRoot.layer2Color, 4.5)
                        }
                        StyledText {
                            text: String(vocabUnitRoot.parsedUnit.bookLabel).toUpperCase()
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: ColorUtils.ensureReadable(root.accentColor, vocabUnitRoot.layer2Color, 4.5)
                        }
                    }
                }

                RippleButton {
                    visible: String(vocabUnitRoot.parsedUnit.sourceTarget).length > 0
                    implicitHeight: 22
                    implicitWidth: pdfPillRow.implicitWidth + 14
                    buttonRadius: 11
                    colBackground: vocabUnitRoot.layer2Color
                    colBackgroundHover: vocabUnitRoot.layer3Color
                    onClicked: vocabUnitRoot.openSourcePdf()
                    contentItem: Item {
                        RowLayout {
                            id: pdfPillRow
                            anchors.centerIn: parent
                            spacing: 4
                            MaterialSymbol {
                                text: "picture_as_pdf"
                                iconSize: 12
                                color: vocabUnitRoot.chipTextCol
                            }
                            StyledText {
                                text: String(vocabUnitRoot.parsedUnit.sourceTarget).replace(/\.pdf$/i, "")
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                color: vocabUnitRoot.chipTextCol
                            }
                        }
                    }
                    StyledToolTip { text: Translation.tr("Open source PDF inside Alis Nexus") }
                }
            }

            // Title + Stats Grid (responsive left/right)
            GridLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                columns: vocabUnitRoot.width >= 660 ? 2 : 1
                columnSpacing: 16
                rowSpacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 4

                    StyledText {
                        objectName: "nexusVocabUnitTitleLabel"
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: vocabUnitRoot.parsedUnit.unitLabel
                        font.pixelSize: 22
                        font.weight: Font.Bold
                        color: root.textStrong
                        wrapMode: Text.Wrap
                    }

                    Flow {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 6

                        StyledText {
                            text: vocabUnitRoot.progressSummary.total + " " + Translation.tr("words")
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            color: root.textSecondary
                        }

                        Repeater {
                            model: vocabUnitRoot.parsedUnit.levelsOrdered
                            delegate: Rectangle {
                                required property string modelData
                                height: 20
                                implicitWidth: lvlChipLbl.implicitWidth + 12
                                radius: 10
                                color: vocabUnitRoot.layer2Color
                                StyledText {
                                    id: lvlChipLbl
                                    anchors.centerIn: parent
                                    text: modelData + " · " + String(vocabUnitRoot.parsedUnit.levelCounts[modelData] || 0)
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: vocabUnitRoot.levelBadgeColor(modelData)
                                }
                            }
                        }
                    }
                }

                // Segmented Mastery Progress Widget
                Rectangle {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: 300
                    implicitHeight: progCol.implicitHeight + 16
                    radius: 10
                    color: vocabUnitRoot.layer2Color

                    ColumnLayout {
                        id: progCol
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Unit Mastery")
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                color: root.textPrimary
                            }
                            StyledText {
                                text: vocabUnitRoot.progressSummary.pct + "%"
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: ColorUtils.ensureReadable(root.accentColor, vocabUnitRoot.layer2Color, 4.5)
                            }
                        }

                        // Visual 3-segment progress bar
                        Rectangle {
                            Layout.fillWidth: true
                            height: 7
                            radius: 4
                            color: vocabUnitRoot.layer3Color
                            clip: true

                            Row {
                                anchors.fill: parent
                                readonly property int tot: Math.max(1, vocabUnitRoot.progressSummary.total)
                                Rectangle {
                                    height: parent.height
                                    width: parent.width * (vocabUnitRoot.progressSummary.mastered / parent.tot)
                                    color: Qt.color("#73daca")
                                }
                                Rectangle {
                                    height: parent.height
                                    width: parent.width * (vocabUnitRoot.progressSummary.learning / parent.tot)
                                    color: root.accentColor
                                }
                                Rectangle {
                                    height: parent.height
                                    width: parent.width * (vocabUnitRoot.progressSummary.due / parent.tot)
                                    color: Qt.color("#e0af68")
                                }
                            }
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 10
                            StyledText {
                                text: vocabUnitRoot.progressSummary.mastered + " " + Translation.tr("mastered")
                                font.pixelSize: 10
                                color: ColorUtils.ensureReadable(Qt.color("#73daca"), vocabUnitRoot.layer2Color, 4.2)
                            }
                            StyledText {
                                text: vocabUnitRoot.progressSummary.learning + " " + Translation.tr("learning")
                                font.pixelSize: 10
                                color: ColorUtils.ensureReadable(root.accentColor, vocabUnitRoot.layer2Color, 4.2)
                            }
                            StyledText {
                                text: vocabUnitRoot.progressSummary.due + " " + Translation.tr("due")
                                font.pixelSize: 10
                                color: ColorUtils.ensureReadable(Qt.color("#e0af68"), vocabUnitRoot.layer2Color, 4.2)
                            }
                            StyledText {
                                text: vocabUnitRoot.progressSummary.fresh + " " + Translation.tr("new")
                                font.pixelSize: 10
                                color: root.textMuted
                            }
                        }
                    }
                }
            }

            // Action Buttons Strip (Clean centered icon + label pills, zero overlap)
            Flow {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 8

                RippleButton {
                    objectName: "nexusVocabStudyModeButton"
                    implicitHeight: 32
                    implicitWidth: studyRow.implicitWidth + 22
                    buttonRadius: 8
                    toggled: vocabUnitRoot.studyMode
                    colBackground: vocabUnitRoot.layer2Color
                    colBackgroundHover: vocabUnitRoot.layer3Color
                    colBackgroundToggled: vocabUnitRoot.toggledBg
                    colBackgroundToggledHover: vocabUnitRoot._step(vocabUnitRoot.toggledBg)
                    onClicked: {
                        vocabUnitRoot.studyMode = !vocabUnitRoot.studyMode;
                        vocabUnitRoot.revealAllInStudy = false;
                        vocabUnitRoot.revealedTerms = ({});
                    }
                    contentItem: Item {
                        RowLayout {
                            id: studyRow
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol {
                                text: vocabUnitRoot.studyMode ? "visibility_off" : "psychology"
                                iconSize: 15
                                color: parent.parent.parent.toggled ? vocabUnitRoot.toggledFg : vocabUnitRoot.chipTextCol
                            }
                            StyledText {
                                text: vocabUnitRoot.studyMode ? Translation.tr("Study · Active") : Translation.tr("Study Mode")
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                horizontalAlignment: Text.AlignHCenter
                                color: parent.parent.parent.toggled ? vocabUnitRoot.toggledFg : vocabUnitRoot.chipTextCol
                            }
                        }
                    }
                    StyledToolTip { text: Translation.tr("Hide target words in sentences for Active Recall practice") }
                }

                RippleButton {
                    visible: vocabUnitRoot.studyMode
                    implicitHeight: 32
                    implicitWidth: revAllRow.implicitWidth + 20
                    buttonRadius: 8
                    toggled: vocabUnitRoot.revealAllInStudy
                    colBackground: vocabUnitRoot.layer2Color
                    colBackgroundHover: vocabUnitRoot.layer3Color
                    colBackgroundToggled: vocabUnitRoot.toggledBg
                    colBackgroundToggledHover: vocabUnitRoot._step(vocabUnitRoot.toggledBg)
                    onClicked: vocabUnitRoot.revealAllInStudy = !vocabUnitRoot.revealAllInStudy
                    contentItem: Item {
                        RowLayout {
                            id: revAllRow
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol {
                                text: vocabUnitRoot.revealAllInStudy ? "visibility" : "flash_on"
                                iconSize: 15
                                color: parent.parent.parent.toggled ? vocabUnitRoot.toggledFg : vocabUnitRoot.chipTextCol
                            }
                            StyledText {
                                text: vocabUnitRoot.revealAllInStudy ? Translation.tr("Hide All") : Translation.tr("Reveal All")
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                horizontalAlignment: Text.AlignHCenter
                                color: parent.parent.parent.toggled ? vocabUnitRoot.toggledFg : vocabUnitRoot.chipTextCol
                            }
                        }
                    }
                }

                RippleButton {
                    objectName: "nexusVocabAddWordButton"
                    implicitHeight: 32
                    implicitWidth: addWordRow.implicitWidth + 20
                    buttonRadius: 8
                    toggled: vocabUnitRoot.addWordOpen
                    colBackground: vocabUnitRoot.layer2Color
                    colBackgroundHover: vocabUnitRoot.layer3Color
                    colBackgroundToggled: vocabUnitRoot.toggledBg
                    colBackgroundToggledHover: vocabUnitRoot._step(vocabUnitRoot.toggledBg)
                    onClicked: vocabUnitRoot.addWordOpen = !vocabUnitRoot.addWordOpen
                    contentItem: Item {
                        RowLayout {
                            id: addWordRow
                            anchors.centerIn: parent
                            spacing: 5
                            MaterialSymbol {
                                text: "add"
                                iconSize: 15
                                color: parent.parent.parent.toggled ? vocabUnitRoot.toggledFg : vocabUnitRoot.chipTextCol
                            }
                            StyledText {
                                text: Translation.tr("Add Word")
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                horizontalAlignment: Text.AlignHCenter
                                color: parent.parent.parent.toggled ? vocabUnitRoot.toggledFg : vocabUnitRoot.chipTextCol
                            }
                        }
                    }
                }

                RippleButton {
                    objectName: "nexusVocabOpenSrButton"
                    implicitHeight: 32
                    implicitWidth: openSrRow.implicitWidth + 20
                    buttonRadius: 8
                    colBackground: vocabUnitRoot.layer2Color
                    colBackgroundHover: vocabUnitRoot.layer3Color
                    onClicked: vocabUnitRoot.openInSpacedRepetition()
                    contentItem: Item {
                        RowLayout {
                            id: openSrRow
                            anchors.centerIn: parent
                            spacing: 5
                            MaterialSymbol {
                                text: "school"
                                iconSize: 15
                                color: ColorUtils.ensureReadable(root.accentColor, vocabUnitRoot.layer2Color, 4.5)
                            }
                            StyledText {
                                text: Translation.tr("Open in SR")
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                horizontalAlignment: Text.AlignHCenter
                                color: vocabUnitRoot.chipTextCol
                            }
                        }
                    }
                    StyledToolTip { text: Translation.tr("Launch full Spaced Repetition trainer in Dashboard") }
                }

                RippleButton {
                    objectName: "nexusVocabEditMarkdownButton"
                    implicitHeight: 32
                    implicitWidth: editMdRow.implicitWidth + 20
                    buttonRadius: 8
                    toggled: Boolean(root?.editingNoteBody && root?.noteKind === "vocabulary")
                    colBackground: vocabUnitRoot.layer2Color
                    colBackgroundHover: vocabUnitRoot.layer3Color
                    colBackgroundToggled: vocabUnitRoot.toggledBg
                    colBackgroundToggledHover: vocabUnitRoot._step(vocabUnitRoot.toggledBg)
                    onClicked: {
                        if (!(root.editingNoteBody && root.noteKind === "vocabulary")) {
                            vocabMdEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                            root.editingNoteBody = true;
                        } else {
                            if (root.service)
                                root.service.saveNoteBodyMarkdown(vocabMdEditor.text);
                            root.editingNoteBody = false;
                            root.restoreWorkspaceFocus();
                        }
                    }
                    contentItem: Item {
                        RowLayout {
                            id: editMdRow
                            anchors.centerIn: parent
                            spacing: 5
                            MaterialSymbol {
                                text: (root?.editingNoteBody && root?.noteKind === "vocabulary") ? "check" : "edit_note"
                                iconSize: 15
                                color: parent.parent.parent.toggled ? vocabUnitRoot.toggledFg : vocabUnitRoot.chipTextCol
                            }
                            StyledText {
                                text: (root?.editingNoteBody && root?.noteKind === "vocabulary") ? Translation.tr("Save Markdown") : Translation.tr("Edit Markdown")
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                horizontalAlignment: Text.AlignHCenter
                                color: parent.parent.parent.toggled ? vocabUnitRoot.toggledFg : vocabUnitRoot.chipTextCol
                            }
                        }
                    }
                }
            }

            // Inline Quick-Add Vocabulary Card Composer
            Rectangle {
                visible: vocabUnitRoot.addWordOpen
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: addComposerCol.implicitHeight + 20
                radius: 10
                color: vocabUnitRoot.layer2Color

                ColumnLayout {
                    id: addComposerCol
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 8

                    StyledText {
                        text: Translation.tr("Add word to Unit & sync with Spaced Repetition")
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: root.textStrong
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: vocabUnitRoot.width >= 600 ? 4 : 2
                        columnSpacing: 8
                        rowSpacing: 8

                        MaterialTextField {
                            id: newTermField
                            Layout.fillWidth: true
                            placeholderText: Translation.tr("Word / Term *")
                            background: Rectangle { radius: 6; color: vocabUnitRoot.layer1Color }
                        }
                        MaterialTextField {
                            id: newPosField
                            Layout.fillWidth: true
                            placeholderText: Translation.tr("POS (Verb, Noun...)")
                            background: Rectangle { radius: 6; color: vocabUnitRoot.layer1Color }
                        }
                        MaterialTextField {
                            id: newLevelField
                            Layout.fillWidth: true
                            placeholderText: Translation.tr("CEFR (B2, C1...)")
                            background: Rectangle { radius: 6; color: vocabUnitRoot.layer1Color }
                        }
                        MaterialTextField {
                            id: newIpaField
                            Layout.fillWidth: true
                            placeholderText: Translation.tr("IPA (/ˈ.../)")
                            background: Rectangle { radius: 6; color: vocabUnitRoot.layer1Color }
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: vocabUnitRoot.width >= 600 ? 2 : 1
                        columnSpacing: 8
                        rowSpacing: 8

                        MaterialTextField {
                            id: newViField
                            Layout.fillWidth: true
                            placeholderText: Translation.tr("Nghĩa tiếng Việt...")
                            background: Rectangle { radius: 6; color: vocabUnitRoot.layer1Color }
                        }
                        MaterialTextField {
                            id: newEnField
                            Layout.fillWidth: true
                            placeholderText: Translation.tr("English definition...")
                            background: Rectangle { radius: 6; color: vocabUnitRoot.layer1Color }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        MaterialTextField {
                            id: newExField
                            Layout.fillWidth: true
                            placeholderText: Translation.tr("Example sentence (optional)...")
                            background: Rectangle { radius: 6; color: vocabUnitRoot.layer1Color }
                        }
                        RippleButton {
                            implicitHeight: 34
                            implicitWidth: saveNewWordTxt.implicitWidth + 24
                            buttonRadius: 8
                            colBackground: vocabUnitRoot.toggledBg
                            colBackgroundHover: vocabUnitRoot._step(vocabUnitRoot.toggledBg)
                            onClicked: vocabUnitRoot.addQuickWordToNote()
                            contentItem: Item {
                                StyledText {
                                    id: saveNewWordTxt
                                    anchors.centerIn: parent
                                    text: Translation.tr("Save Word")
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: vocabUnitRoot.toggledFg
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Inline Raw Markdown Editor (when Edit Markdown toggled) ──
    Rectangle {
        visible: Boolean(root?.editingNoteBody && root?.noteKind === "vocabulary")
        Layout.fillWidth: true
        implicitHeight: Math.max(260, vocabMdEditor.implicitHeight + 24)
        radius: 10
        color: vocabUnitRoot.layer1Color
        border.width: 1
        border.color: root.accentColor

        TextArea {
            id: vocabMdEditor
            objectName: "nexusVocabUnitMarkdownEditor"
            anchors.fill: parent
            anchors.margins: 12
            color: root.textPrimary
            font.family: Appearance.font.family.monospace
            font.pixelSize: 12
            wrapMode: TextEdit.Wrap
            background: Item {}
            onVisibleChanged: {
                if (visible) {
                    text = root.service ? root.service.getNoteBodyMarkdown() : "";
                    Qt.callLater(() => { if (vocabMdEditor.visible) vocabMdEditor.forceActiveFocus(); });
                } else if (inputMethodComposing) {
                    Qt.inputMethod.commit();
                }
            }
            Keys.onEscapePressed: event => {
                if (inputMethodComposing) { event.accepted = false; return; }
                Qt.inputMethod.commit();
                if (root.service)
                    root.service.saveNoteBodyMarkdown(vocabMdEditor.text);
                vocabMdEditor.focus = false;
                root.editingNoteBody = false;
                root.restoreWorkspaceFocus();
                event.accepted = true;
            }
            Keys.onPressed: event => {
                if (inputMethodComposing || event.key === 0 || event.key === Qt.Key_unknown) {
                    event.accepted = false;
                    return;
                }
                if (root.forwardWorkspaceShortcut(event, vocabMdEditor))
                    return;
                if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_S)) {
                    Qt.inputMethod.commit();
                    if (root.service)
                        root.service.saveNoteBodyMarkdown(vocabMdEditor.text);
                    vocabMdEditor.focus = false;
                    root.editingNoteBody = false;
                    root.restoreWorkspaceFocus();
                    event.accepted = true;
                }
            }
        }
    }

    // ── 2. SEARCH, CEFR & SR STATUS FILTER TOOLBAR ──
    Rectangle {
        visible: !(root?.editingNoteBody && root?.noteKind === "vocabulary")
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: filterBarCol.implicitHeight + 20
        radius: 10
        color: vocabUnitRoot.layer1Color

        ColumnLayout {
            id: filterBarCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: 34
                    radius: 8
                    color: vocabUnitRoot.layer2Color

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 6

                        MaterialSymbol {
                            text: "search"
                            iconSize: 16
                            color: root.textMuted
                        }
                        TextInput {
                            id: unitSearchInput
                            objectName: "nexusVocabUnitSearchInput"
                            Layout.fillWidth: true
                            color: root.textPrimary
                            font.pixelSize: 12
                            clip: true
                            onTextChanged: vocabUnitRoot.searchQuery = text
                            Text {
                                visible: unitSearchInput.text.length === 0
                                text: Translation.tr("Filter words, Vietnamese/English meaning, or collocation...")
                                font.pixelSize: 12
                                color: root.textMuted
                                elide: Text.ElideRight
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                    }
                }

                // Density switcher (Cards | Compact)
                Rectangle {
                    implicitHeight: 34
                    implicitWidth: densityRow.implicitWidth + 6
                    radius: 8
                    color: vocabUnitRoot.layer2Color
                    RowLayout {
                        id: densityRow
                        anchors.centerIn: parent
                        spacing: 3
                        Repeater {
                            model: [
                                { id: "cards", label: Translation.tr("Cards"), icon: "grid_view" },
                                { id: "compact", label: Translation.tr("Compact"), icon: "view_list" }
                            ]
                            delegate: RippleButton {
                                required property var modelData
                                implicitHeight: 28
                                implicitWidth: densBtnRow.implicitWidth + 14
                                buttonRadius: 6
                                toggled: vocabUnitRoot.densityMode === modelData.id
                                colBackground: "transparent"
                                colBackgroundHover: vocabUnitRoot.layer3Color
                                colBackgroundToggled: vocabUnitRoot.toggledBg
                                colBackgroundToggledHover: vocabUnitRoot._step(vocabUnitRoot.toggledBg)
                                onClicked: vocabUnitRoot.densityMode = modelData.id
                                contentItem: Item {
                                    RowLayout {
                                        id: densBtnRow
                                        anchors.centerIn: parent
                                        spacing: 4
                                        MaterialSymbol {
                                            text: modelData.icon
                                            iconSize: 13
                                            color: parent.parent.parent.toggled ? vocabUnitRoot.toggledFg : vocabUnitRoot.chipTextCol
                                        }
                                        StyledText {
                                            text: modelData.label
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            color: parent.parent.parent.toggled ? vocabUnitRoot.toggledFg : vocabUnitRoot.chipTextCol
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Flow {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 6

                Repeater {
                    model: [
                        { id: "ALL", label: Translation.tr("All") },
                        { id: "due", label: Translation.tr("Due") },
                        { id: "learning", label: Translation.tr("Learning") },
                        { id: "mastered", label: Translation.tr("Mastered") },
                        { id: "new", label: Translation.tr("New") }
                    ]
                    delegate: RippleButton {
                        required property var modelData
                        implicitHeight: 24
                        implicitWidth: stLbl.implicitWidth + 16
                        buttonRadius: 12
                        toggled: vocabUnitRoot.statusFilter === modelData.id
                        colBackground: vocabUnitRoot.layer2Color
                        colBackgroundHover: vocabUnitRoot.layer3Color
                        colBackgroundToggled: vocabUnitRoot.toggledBg
                        colBackgroundToggledHover: vocabUnitRoot._step(vocabUnitRoot.toggledBg)
                        onClicked: vocabUnitRoot.statusFilter = modelData.id
                        contentItem: Item {
                            StyledText {
                                id: stLbl
                                anchors.centerIn: parent
                                text: modelData.label
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                horizontalAlignment: Text.AlignHCenter
                                color: parent.parent.toggled ? vocabUnitRoot.toggledFg : vocabUnitRoot.chipTextCol
                            }
                        }
                    }
                }

                Rectangle {
                    visible: vocabUnitRoot.parsedUnit.levelsOrdered.length > 0
                    width: 1; height: 18; color: root.borderSubtle
                }

                Repeater {
                    model: ["ALL"].concat(vocabUnitRoot.parsedUnit.levelsOrdered)
                    delegate: RippleButton {
                        required property string modelData
                        implicitHeight: 24
                        implicitWidth: lvBtnLbl.implicitWidth + 16
                        buttonRadius: 12
                        toggled: vocabUnitRoot.levelFilter === modelData
                        colBackground: vocabUnitRoot.layer2Color
                        colBackgroundHover: vocabUnitRoot.layer3Color
                        colBackgroundToggled: vocabUnitRoot.toggledBg
                        colBackgroundToggledHover: vocabUnitRoot._step(vocabUnitRoot.toggledBg)
                        onClicked: vocabUnitRoot.levelFilter = modelData
                        contentItem: Item {
                            StyledText {
                                id: lvBtnLbl
                                anchors.centerIn: parent
                                text: modelData === "ALL" ? Translation.tr("Any CEFR") : modelData
                                font.family: modelData === "ALL" ? Appearance.font.family.main : Appearance.font.family.monospace
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                horizontalAlignment: Text.AlignHCenter
                                color: parent.parent.toggled ? vocabUnitRoot.toggledFg : vocabUnitRoot.chipTextCol
                            }
                        }
                    }
                }
            }
        }
    }

    // ── 3. LEXICON CARDS GRID / COMPACT LIST ──
    GridLayout {
        visible: !(root?.editingNoteBody && root?.noteKind === "vocabulary")
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        columns: (vocabUnitRoot.densityMode === "cards" && vocabUnitRoot.width >= 740) ? 2 : 1
        columnSpacing: 12
        rowSpacing: 12

        Repeater {
            model: vocabUnitRoot.filteredCards
            delegate: Rectangle {
                id: wordCard
                required property var modelData
                objectName: "nexusVocabWordCard_" + modelData.index
                readonly property bool isRevealed: vocabUnitRoot.isCardRevealed(modelData.termKey)
                readonly property bool isRatingOpen: Boolean(vocabUnitRoot.expandedRatings[modelData.termKey]) || (vocabUnitRoot.studyMode && isRevealed)
                readonly property color lvlCol: vocabUnitRoot.levelBadgeColor(modelData.level)
                readonly property color statusFg: {
                    const k = modelData.statusKey;
                    if (k === "due") return ColorUtils.ensureReadable(Qt.color("#e0af68"), vocabUnitRoot.layer2Color, 4.5);
                    if (k === "mastered") return ColorUtils.ensureReadable(Qt.color("#73daca"), vocabUnitRoot.layer2Color, 4.5);
                    if (k === "learning") return ColorUtils.ensureReadable(root.accentColor, vocabUnitRoot.layer2Color, 4.5);
                    return root.textMuted;
                }

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0
                implicitHeight: cardInnerCol.implicitHeight + 24
                radius: 12
                color: vocabUnitRoot.layer1Color

                ColumnLayout {
                    id: cardInnerCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 8

                    // Header Row: #Index + Word (or Blanks) + CEFR + IPA + Pronounce + SR Pill
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 6

                        Rectangle {
                            width: 24; height: 24; radius: 7
                            color: vocabUnitRoot.layer2Color
                            StyledText {
                                anchors.centerIn: parent
                                text: modelData.index < 10 ? ("0" + modelData.index) : String(modelData.index)
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: root.textMuted
                            }
                        }

                        Flow {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 6

                            StyledText {
                                text: wordCard.isRevealed ? modelData.term : "••••••"
                                font.pixelSize: 17
                                font.weight: Font.Bold
                                color: wordCard.isRevealed ? root.textStrong : root.textMuted
                            }

                            StyledText {
                                visible: wordCard.isRevealed && modelData.phonetic.length > 0
                                text: modelData.phonetic
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: 12
                                color: root.textSecondary
                            }

                            Rectangle {
                                visible: modelData.level.length > 0
                                height: 20
                                implicitWidth: cLvlTxt.implicitWidth + 10
                                radius: 6
                                color: vocabUnitRoot.layer2Color
                                StyledText {
                                    id: cLvlTxt
                                    anchors.centerIn: parent
                                    text: modelData.level
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: wordCard.lvlCol
                                }
                            }

                            Rectangle {
                                visible: modelData.effectivePos.length > 0
                                height: 20
                                implicitWidth: posTxt.implicitWidth + 10
                                radius: 6
                                color: vocabUnitRoot.layer2Color
                                StyledText {
                                    id: posTxt
                                    anchors.centerIn: parent
                                    text: modelData.effectivePos
                                    font.pixelSize: 10
                                    font.weight: Font.Medium
                                    color: root.textSecondary
                                }
                            }
                        }

                        // Pronounce word (edge-tts via SpacedRepetition)
                        RippleButton {
                            visible: Boolean(vocabUnitRoot.srService)
                            implicitWidth: 28; implicitHeight: 28; buttonRadius: 7
                            colBackground: vocabUnitRoot.layer2Color
                            colBackgroundHover: vocabUnitRoot.layer3Color
                            onClicked: vocabUnitRoot.srService.pronounceWord(modelData.term, "en")
                            contentItem: Item {
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "volume_up"
                                    iconSize: 15
                                    color: vocabUnitRoot.chipTextCol
                                }
                            }
                            StyledToolTip { text: Translation.tr("Pronounce word") }
                        }

                        // Live SR Status Pill (click to rate directly in note!)
                        RippleButton {
                            implicitHeight: 24
                            implicitWidth: srPillRow.implicitWidth + 14
                            buttonRadius: 12
                            colBackground: vocabUnitRoot.layer2Color
                            colBackgroundHover: vocabUnitRoot.layer3Color
                            onClicked: {
                                if (modelData.liveId.length > 0)
                                    vocabUnitRoot.toggleRatingDrawer(modelData.termKey);
                            }
                            contentItem: Item {
                                RowLayout {
                                    id: srPillRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    Rectangle {
                                        width: 6; height: 6; radius: 3
                                        color: wordCard.statusFg
                                    }
                                    StyledText {
                                        text: modelData.statusLabel
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        color: wordCard.statusFg
                                    }
                                }
                            }
                            StyledToolTip {
                                text: modelData.liveId.length > 0
                                    ? Translation.tr("Click to rate this word right inside the note")
                                    : Translation.tr("Schedule status from Markdown")
                            }
                        }
                    }

                    // Context Example Box with left accent bar & interactive Study Cloze click
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: exBoxRow.implicitHeight + 14
                        radius: 8
                        color: vocabUnitRoot.layer2Color

                        RowLayout {
                            id: exBoxRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 8
                            spacing: 8

                            Rectangle {
                                width: 3
                                Layout.fillHeight: true
                                radius: 2
                                color: wordCard.isRevealed ? root.accentColor : wordCard.lvlCol
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                textFormat: Text.RichText
                                wrapMode: Text.WordWrap
                                font.pixelSize: 13
                                color: root.textPrimary
                                readonly property string accHex: root._opaqueHex(root.accentColor, "#7dcfff")
                                readonly property string pillBgHex: root._opaqueHex(vocabUnitRoot.layer3Color, "#1d2a2f")
                                text: {
                                    const before = root.escapeHtmlText(modelData.frontBefore);
                                    const after = root.escapeHtmlText(modelData.frontAfter);
                                    if (!modelData.blankInside && !modelData.frontBefore)
                                        return root.renderInlineMarkdownHtml(modelData.frontRaw);
                                    if (wordCard.isRevealed) {
                                        const wordEsc = root.escapeHtmlText(modelData.term);
                                        return before + "<span style='color:" + accHex + ";font-weight:700;'>" + wordEsc + "</span>" + after;
                                    }
                                    const hintTxt = modelData.blankInside ? ("&nbsp;·&nbsp;" + root.escapeHtmlText(modelData.blankInside)) : "";
                                    return before + "<span style='background-color:" + pillBgHex + ";color:" + accHex + ";font-weight:700;'>&nbsp;[ ____" + hintTxt + " ]&nbsp;</span>" + after;
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            visible: vocabUnitRoot.studyMode && !vocabUnitRoot.revealAllInStudy
                            cursorShape: Qt.PointingHandCursor
                            onClicked: vocabUnitRoot.toggleCardRevealed(modelData.termKey)
                        }
                    }

                    // Meanings (hidden until revealed when Study Mode is active)
                    ColumnLayout {
                        visible: wordCard.isRevealed && (modelData.meaningVi.length > 0 || modelData.effectiveEn.length > 0)
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 3

                        StyledText {
                            visible: modelData.meaningVi.length > 0
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: modelData.meaningVi
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: root.textStrong
                            wrapMode: Text.WordWrap
                        }

                        StyledText {
                            visible: modelData.effectiveEn.length > 0 && vocabUnitRoot.densityMode === "cards"
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: modelData.effectiveEn
                            font.pixelSize: 12
                            color: root.textSecondary
                            wrapMode: Text.WordWrap
                        }
                    }

                    // Collocation Pills (Cards mode & revealed)
                    Flow {
                        visible: wordCard.isRevealed && vocabUnitRoot.densityMode === "cards" && modelData.collocations.length > 0
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 5

                        Repeater {
                            model: modelData.collocations
                            delegate: Rectangle {
                                required property string modelData
                                height: collLbl.implicitHeight + 8
                                width: Math.min(parent.width, collLbl.implicitWidth + 14)
                                radius: 7
                                color: vocabUnitRoot.layer2Color
                                StyledText {
                                    id: collLbl
                                    anchors.centerIn: parent
                                    width: Math.min(implicitWidth, parent.width - 12)
                                    text: modelData
                                    font.pixelSize: 11
                                    color: vocabUnitRoot.chipTextCol
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }

                    // Linguistics Strip: Morphology · Synonyms · Antonyms · Notes
                    ColumnLayout {
                        visible: wordCard.isRevealed && vocabUnitRoot.densityMode === "cards"
                            && (modelData.effectiveMorph.length > 0 || modelData.effectiveSyns.length > 0 || modelData.effectiveAnts.length > 0 || modelData.effectiveNotes.length > 0)
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 2

                        StyledText {
                            visible: modelData.effectiveMorph.length > 0
                            Layout.fillWidth: true
                            text: "Morph: " + modelData.effectiveMorph
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 11
                            color: root.textMuted
                            wrapMode: Text.WordWrap
                        }

                        Flow {
                            visible: modelData.effectiveSyns.length > 0 || modelData.effectiveAnts.length > 0
                            Layout.fillWidth: true
                            spacing: 10
                            StyledText {
                                visible: modelData.effectiveSyns.length > 0
                                text: "Syn: " + modelData.effectiveSyns.join(", ")
                                font.pixelSize: 11
                                color: ColorUtils.ensureReadable(Qt.color("#73daca"), vocabUnitRoot.layer1Color, 4.2)
                            }
                            StyledText {
                                visible: modelData.effectiveAnts.length > 0
                                text: "Ant: " + modelData.effectiveAnts.join(", ")
                                font.pixelSize: 11
                                color: ColorUtils.ensureReadable(Qt.color("#f7768e"), vocabUnitRoot.layer1Color, 4.2)
                            }
                        }

                        StyledText {
                            visible: modelData.effectiveNotes.length > 0
                            Layout.fillWidth: true
                            text: modelData.effectiveNotes
                            font.pixelSize: 11
                            font.italic: true
                            color: root.textSecondary
                            wrapMode: Text.WordWrap
                        }
                    }

                    // Reveal button when unrevealed in Study Mode
                    RippleButton {
                        visible: !wordCard.isRevealed
                        Layout.fillWidth: true
                        implicitHeight: 28
                        buttonRadius: 7
                        colBackground: vocabUnitRoot.layer2Color
                        colBackgroundHover: vocabUnitRoot.layer3Color
                        onClicked: vocabUnitRoot.toggleCardRevealed(modelData.termKey)
                        contentItem: Item {
                            StyledText {
                                anchors.centerIn: parent
                                text: Translation.tr("Reveal answer")
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                horizontalAlignment: Text.AlignHCenter
                                color: vocabUnitRoot.chipTextCol
                            }
                        }
                    }

                    // Live In-Note SM-2 Rating Row (updates DB + writes <!--SR:--> back to Unit file!)
                    RowLayout {
                        visible: wordCard.isRatingOpen && modelData.liveId.length > 0 && Boolean(vocabUnitRoot.srService)
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: [
                                { key: "again", label: Translation.tr("Again"), tint: "#f7768e" },
                                { key: "hard",  label: Translation.tr("Hard"),  tint: "#e0af68" },
                                { key: "good",  label: Translation.tr("Good"),  tint: "#7aa2f7" },
                                { key: "easy",  label: Translation.tr("Easy"),  tint: "#73daca" }
                            ]
                            delegate: RippleButton {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 26
                                buttonRadius: 7
                                colBackground: vocabUnitRoot.layer2Color
                                colBackgroundHover: ColorUtils.mix(Qt.color(modelData.tint), vocabUnitRoot.layer2Color, 0.25)
                                onClicked: {
                                    vocabUnitRoot.srService.rateCardById(wordCard.modelData.liveId, modelData.key, false);
                                    const next = Object.assign({}, vocabUnitRoot.expandedRatings);
                                    next[wordCard.modelData.termKey] = false;
                                    vocabUnitRoot.expandedRatings = next;
                                }
                                contentItem: Item {
                                    StyledText {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        horizontalAlignment: Text.AlignHCenter
                                        color: ColorUtils.ensureReadable(Qt.color(modelData.tint), vocabUnitRoot.layer2Color, 4.5)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── 4. COLLAPSIBLE WORKBOOK & READING COMPREHENSION SECTION (Unit 1–4 etc.) ──
    Rectangle {
        visible: !(root?.editingNoteBody && root?.noteKind === "vocabulary") && vocabUnitRoot.parsedUnit.practiceMarkdown.length > 0
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: wbCol.implicitHeight + 24
        radius: 12
        color: vocabUnitRoot.layer1Color

        ColumnLayout {
            id: wbCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                MaterialSymbol {
                    text: "assignment"
                    iconSize: 18
                    color: ColorUtils.ensureReadable(root.accentColor, vocabUnitRoot.layer1Color, 4.5)
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Unit Exercises & Reading Comprehension")
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    color: root.textStrong
                }

                RippleButton {
                    implicitHeight: 28
                    implicitWidth: wbBtnRow.implicitWidth + 18
                    buttonRadius: 7
                    colBackground: vocabUnitRoot.layer2Color
                    colBackgroundHover: vocabUnitRoot.layer3Color
                    onClicked: vocabUnitRoot.workbookExpanded = !vocabUnitRoot.workbookExpanded
                    contentItem: Item {
                        RowLayout {
                            id: wbBtnRow
                            anchors.centerIn: parent
                            spacing: 4
                            MaterialSymbol {
                                text: vocabUnitRoot.workbookExpanded ? "expand_less" : "expand_more"
                                iconSize: 15
                                color: vocabUnitRoot.chipTextCol
                            }
                            StyledText {
                                text: vocabUnitRoot.workbookExpanded ? Translation.tr("Hide Answers") : Translation.tr("Show Workbook")
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                color: vocabUnitRoot.chipTextCol
                            }
                        }
                    }
                }
            }

            StyledText {
                visible: vocabUnitRoot.workbookExpanded
                Layout.fillWidth: true
                textFormat: Text.RichText
                wrapMode: Text.WordWrap
                font.pixelSize: 13
                color: root.textPrimary
                text: root.renderMarkdownBlocksHtml(vocabUnitRoot.parsedUnit.practiceMarkdown)
            }
        }
    }
}
