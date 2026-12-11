import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services as HostServices
import "NexusPlannerProjection.js" as PlannerProjection
import "NexusExerciseAnatomyData.js" as ExerciseAnatomyData

Item {
    id: root
    objectName: "nexusCustomViewsRoot"
    property var nexus: null
    property var workspace: null
    property var service: nexus
    property var doc: service ? service.currentDoc : null
    property int plannerRevision: workspace?.plannerRevision ?? 0
    readonly property string noteKind: String(doc?.noteKind ?? "standard")
    readonly property var dossier: doc?.dossier ?? ({})
    readonly property var jView: doc?.journalView ?? ({})
    readonly property var jSchedule: {
        const s = jView?.schedule;
        if (s && (s.available || (s.exerciseRows?.length ?? 0) > 0 || (s.cardioRows?.length ?? 0) > 0 || (s.scheduleRows?.length ?? 0) > 0))
            return s;
        const snap = jView?.snapshotSchedule;
        if (snap && (snap.available || (snap.exerciseRows?.length ?? 0) > 0 || (snap.cardioRows?.length ?? 0) > 0 || (snap.scheduleRows?.length ?? 0) > 0))
            return snap;
        return service?.dailySchedule ?? snap ?? s ?? ({});
    }
    readonly property var jPlannerRows: {
        const _rev = root.plannerRevision;
        const targetDate = String(root.jView?.dateStr || root.service?.selectedDateStr || "");
        const localEvs = HostServices.Events?.list ?? [];
        const extEvs = (root.workspace && typeof root.workspace.mergedPlannerExternalEvents === "function")
            ? root.workspace.mergedPlannerExternalEvents()
            : (HostServices.CalendarSync?.events ?? []);
        const projected = PlannerProjection.projectDay(localEvs, extEvs, targetDate, 1);
        const items = projected?.allItems ?? [];
        const rows = [];
        for (let i = 0; i < items.length; ++i) {
            const it = items[i];
            rows.push({
                "time": String(it.timeRange || it.time || "All day"),
                "activity": String(it.title || "Untitled"),
                "color": String(it.color || (typeof it.swatch === "string" ? it.swatch : it.swatch?.accent) || "#648392")
            });
        }
        return rows;
    }
    readonly property var cView: doc?.cornellView ?? ({})
    readonly property var zView: doc?.zettelkastenView ?? ({})
    readonly property var rView: doc?.recipeView ?? ({})
    readonly property var eView: doc?.exerciseView ?? ({})
    readonly property var sView: doc?.settingsView ?? ({})
    readonly property var fSummary: doc?.financeSummary ?? service?.financeSummary ?? ({})

    function _decodeWikilinkHref(href: string): string {
        let wl = String(href ?? "");
        if (wl.startsWith("wikilink:"))
            wl = wl.substring("wikilink:".length);
        if (wl.startsWith("//"))
            wl = wl.substring(2);
        try {
            return decodeURIComponent(wl);
        } catch (_e) {
            return wl;
        }
    }

    function ccStop(idx): color {
        if (root.workspace && typeof root.workspace.ccStop === "function")
            return Qt.color(root.workspace.ccStop(idx));
        const l0 = Appearance.colors.colLayer0 ?? "#0c1113";
        const l1 = Appearance.colors.colLayer1 ?? "#10181b";
        const l2 = Appearance.colors.colLayer2 ?? "#162024";
        const acc = Appearance.colors.colPrimary ?? "#a0cddf";
        const txt = Appearance.colors.colOnLayer1 ?? "#c6d6dc";
        const sub = Appearance.colors.colSubtext ?? "#a0bac5";
        switch (idx) {
        case 0: return Qt.darker(l0, 1.18);
        case 1: return l0;
        case 2: return l1;
        case 3: return l2;
        case 4: return Appearance.colors.colLayer2Hover ?? Qt.lighter(l2, 1.15);
        case 5: return Appearance.colors.colLayer2Active ?? Qt.lighter(l2, 1.28);
        case 6: return Qt.tint(l2, Qt.rgba(acc.r, acc.g, acc.b, 0.28));
        case 7: return Qt.tint(l2, Qt.rgba(acc.r, acc.g, acc.b, 0.40));
        case 8: return Qt.tint(l2, Qt.rgba(acc.r, acc.g, acc.b, 0.52));
        case 9: return Qt.rgba(sub.r, sub.g, sub.b, 0.72);
        case 10: return Qt.rgba(sub.r, sub.g, sub.b, 0.86);
        case 11: return sub;
        case 12: return txt;
        case 13: return Appearance.colors.colOnLayer0 ?? Qt.lighter(txt, 1.12);
        default: return l1;
        }
    }

    readonly property int sectionSpacing: 14
    property int viewportHeight: 0
    property int topBannerHeight: 0
    readonly property int minDocumentSurfaceHeight: Math.max(520, viewportHeight - topBannerHeight)

    readonly property color accentColor: root.workspace ? Qt.color(root.workspace._settledPrimary) : (Appearance.colors.colPrimary ?? "#a0cddf")
    readonly property color onAccentColor: root.workspace ? Qt.color(root.workspace._settledOnPrimary) : (Appearance.colors.colOnPrimary ?? ccStop(0))
    readonly property color cardDeepBg: ccStop(0)
    readonly property color cardSubtleBg: ccStop(1)
    readonly property color cardBg: ccStop(2)
    readonly property color cardRaisedBg: ccStop(3)
    readonly property color cardHoverBg: ccStop(4)
    readonly property color journalSubSurfaceBg: Qt.tint(
        Qt.lighter(root.cardDeepBg, 1.28),
        Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.08)
    )
    readonly property color journalSubSurfaceHoverBg: Qt.tint(
        Qt.lighter(root.cardDeepBg, 1.42),
        Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16)
    )
    readonly property color borderSubtle: Qt.rgba(ccStop(6).r, ccStop(6).g, ccStop(6).b, 0.55)
    readonly property color borderAccent: Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.36)
    readonly property color textStrong: ccStop(13)
    readonly property color textPrimary: ccStop(12)
    readonly property color textSecondary: ccStop(11)
    readonly property color textMuted: ccStop(9)
    readonly property string serifFontFamily: Appearance.font?.family?.main ?? "Noto Serif"
    readonly property string themeSignature: root.workspace ? root.workspace.themeSignature : [
        String(root.accentColor),
        String(root.borderSubtle),
        String(root.cardBg),
        String(root.textStrong)
    ].join("|")

    function _opaqueHex(c, fallback): string {
        const col = Qt.color(c ?? fallback ?? "#334155");
        if (!col || isNaN(col.r) || isNaN(col.g) || isNaN(col.b))
            return String(fallback ?? "#334155");
        const toHex = v => Math.max(0, Math.min(255, Math.round(v * 255))).toString(16).padStart(2, "0");
        return "#" + toHex(col.r) + toHex(col.g) + toHex(col.b);
    }

    function themeRichHtml(rawHtml): string {
        const s = String(rawHtml ?? "");
        if (s.length === 0)
            return "";
        const accHex = root._opaqueHex(root.accentColor, "#82c2cf");
        const codeBgHex = root._opaqueHex(root.cardRaisedBg, "#162024");
        const codeFgHex = root._opaqueHex(root.textStrong, "#eaf1f2");
        const bodyFgHex = root._opaqueHex(root.textPrimary, "#d9e1e3");
        const borderHex = root._opaqueHex(root.ccStop(6), "#334155");
        const markBgHex = root._opaqueHex(Qt.tint(root.cardRaisedBg, Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.32)), "#1f3338");
        const subHex = root._opaqueHex(root.textSecondary, "#8f9d9f");
        const themedHr = "<table width='100%' cellspacing='0' cellpadding='0' style='margin-top:8px;margin-bottom:8px;'><tr><td height='1' style='background-color:" + borderHex + ";font-size:1px;line-height:1px;'></td></tr></table>";
        return s
            .replace(/<hr\b[^>]*\/?>/gi, themedHr)
            .replace(/#38bdf8/gi, accHex)
            .replace(/#7dd3fc/gi, accHex)
            .replace(/#7dcfff/gi, accHex)
            .replace(/#1e293b/gi, codeBgHex)
            .replace(/#334155/gi, borderHex)
            .replace(/#e2e8f0/gi, bodyFgHex)
            .replace(/#f8fafc/gi, codeFgHex)
            .replace(/#94a3b8/gi, subHex)
            .replace(/#422006/gi, markBgHex)
            .replace(/#fde047/gi, accHex)
            .replace(/#c084fc/gi, subHex);
    }

    function escapeHtmlText(raw): string {
        return String(raw ?? "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;");
    }

    function renderInlineMarkdownHtml(rawText): string {
        const s = String(rawText ?? "");
        if (!s)
            return "";
        const accHex = String(root.accentColor);
        const codeBgHex = String(root.cardRaisedBg);
        const codeFgHex = String(root.textStrong);
        const subHex = String(root.textSecondary);
        const markBgHex = String(Qt.tint(root.cardRaisedBg, Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.32)));

        // Strip HTML comments before escaping inline tokens
        const stripped = s.replace(/<!--[\s\S]*?-->/g, "").trim();
        let out = root.escapeHtmlText(stripped);
        // Preserve <br>, <br/>, <br /> line breaks
        out = out.replace(/&lt;br\s*\/?&gt;/gi, "<br/>");
        // Inline code `code`
        out = out.replace(/`([^`\n]+)`/g, (_m, c) =>
            "<span style='background-color:" + codeBgHex + ";color:" + codeFgHex + ";font-family:monospace;'>&nbsp;" + c + "&nbsp;</span>"
        );
        // Wikilinks [[target|alias]] or [[ ]]
        out = out.replace(/!?\[\[([^\[\]\n]*)\]\]/g, (_m, inner) => {
            const trimmed = String(inner ?? "").trim();
            if (!trimmed) {
                return "<span style='background-color:" + codeBgHex + ";color:" + subHex + ";font-style:italic;padding:1px 6px;'>&nbsp;Related note&nbsp;</span>";
            }
            const pipeIdx = trimmed.indexOf("|");
            const target = (pipeIdx >= 0 ? trimmed.slice(0, pipeIdx) : trimmed).trim();
            const label = (pipeIdx >= 0 ? trimmed.slice(pipeIdx + 1) : trimmed).trim() || target;
            return "<a href=\"wikilink:" + encodeURIComponent(target) + "\" style=\"color:" + accHex + ";text-decoration:none;font-weight:600;\">" + label + "</a>";
        });
        // Markdown links [label](url) including empty [Title]( ) placeholders
        out = out.replace(/\[([^\]]+)\]\(([^)]*)\)/g, (_m, lbl, url) => {
            const cleanUrl = String(url ?? "").trim();
            if (!cleanUrl) {
                return "<span style='background-color:" + codeBgHex + ";color:" + subHex + ";font-style:italic;padding:1px 6px;'>&nbsp;" + String(lbl ?? "Source").trim() + "&nbsp;</span>";
            }
            return "<a href=\"" + cleanUrl + "\" style=\"color:" + accHex + ";text-decoration:underline;\">" + lbl + "</a>";
        });
        // Highlights ==text==
        out = out.replace(/==([^=\n]+)==/g, (_m, h) =>
            "<span style='background-color:" + markBgHex + ";color:" + accHex + ";font-weight:600;'>&nbsp;" + h + "&nbsp;</span>"
        );
        // Bold **text**
        out = out.replace(/\*\*([^*\n]+)\*\*/g, "<b>$1</b>");
        // Italic *text* and _text_
        out = out.replace(/(^|[^*])\*([^*\n]+)\*(?!\*)/g, "$1<i>$2</i>");
        out = out.replace(/(^|[\s(>\[])_([^_\n]+)_(?=$|[\s.,;:!?)\]<])/g, "$1<i>$2</i>");
        // Tags #tag
        out = out.replace(/(^|\s)#([A-Za-z0-9_\/-]+)/g, (_m, pre, tag) =>
            pre + "<span style='color:" + subHex + ";font-weight:600;'>#" + tag + "</span>"
        );
        return out;
    }

    function cornellCueAccentColor(cueType): color {
        const t = String(cueType ?? "").toUpperCase();
        if (t === "CORNELL_IMPORTANT")
            return Qt.rgba(0.953, 0.545, 0.659, 1.0); // #f38ba8
        if (t === "CORNELL_KEYPOINT" || t === "CORNELL_KEY")
            return Qt.rgba(0.976, 0.886, 0.686, 1.0); // #f9e2af
        if (t === "CORNELL_EXAMPLE")
            return Qt.rgba(0.651, 0.890, 0.631, 1.0); // #a6e3a1
        if (t === "CORNELL_VERIFIED" || t === "CORNELL_VOCAB")
            return Qt.rgba(0.580, 0.886, 0.835, 1.0); // #94e2d5
        if (t === "CORNELL_MISTAKE" || t === "CORNELL_REF")
            return Qt.rgba(0.980, 0.702, 0.529, 1.0); // #fab387
        if (t === "CORNELL_RELATED" || t === "CORNELL_RESEARCH")
            return Qt.rgba(0.706, 0.745, 0.996, 1.0); // #b4befe
        if (t === "CORNELL_FEYNMAN" || t === "CORNELL_GENERAL")
            return Qt.rgba(0.796, 0.651, 0.969, 1.0); // #cba6f7
        return root.accentColor;
    }

    function renderMarkdownBlocksHtml(rawMd): string {
        const raw = String(rawMd ?? "").replace(/<!--[\s\S]*?-->/g, "").trim();
        if (!raw)
            return "";
        const accHex = String(root.accentColor);
        const strongHex = String(root.textStrong);
        const bodyHex = String(root.textPrimary);
        const subHex = String(root.textSecondary);
        const mutedHex = String(root.textMuted);
        const codeBgHex = String(root.cardRaisedBg);
        const borderHex = String(root.borderSubtle);
        const lines = raw.split(/\r?\n/);
        const blocks = [];

        for (let i = 0; i < lines.length; ++i) {
            const line = lines[i];
            const t = line.trim();
            if (!t)
                continue;
            if (t.startsWith("![[") && t.indexOf("Custom_Views/") >= 0)
                continue;
            if (t.toLowerCase() === "<center>end</center>")
                continue;
            if (t.startsWith("|") && t.endsWith("|") && t.length > 2) {
                const tableRows = [];
                while (i < lines.length) {
                    const rt = lines[i].trim();
                    if (rt.startsWith("|") && rt.endsWith("|") && rt.length > 2) {
                        tableRows.push(rt);
                        i++;
                    } else {
                        break;
                    }
                }
                i--;
                if (tableRows.length > 0) {
                    let tbl = "<table width='100%' cellspacing='0' cellpadding='6' style='border-collapse:collapse;margin:6px 0;border:1px solid " + borderHex + ";'>";
                    let isHeader = true;
                    for (let r = 0; r < tableRows.length; ++r) {
                        const rowStr = tableRows[r].slice(1, -1);
                        const cells = rowStr.split("|").map(c => c.trim());
                        const isSep = cells.every(c => c.length > 0 && /^[-:\s]+$/.test(c));
                        if (isSep) {
                            isHeader = false;
                            continue;
                        }
                        tbl += "<tr>";
                        for (let c = 0; c < cells.length; ++c) {
                            if (isHeader) {
                                tbl += "<th align='left' style='background-color:" + codeBgHex + ";color:" + accHex + ";font-weight:700;padding:6px 8px;border:1px solid " + borderHex + ";'>" + root.renderInlineMarkdownHtml(cells[c]) + "</th>";
                            } else {
                                tbl += "<td style='color:" + bodyHex + ";padding:5px 8px;border:1px solid " + borderHex + ";'>" + root.renderInlineMarkdownHtml(cells[c]) + "</td>";
                            }
                        }
                        tbl += "</tr>";
                        isHeader = false;
                    }
                    tbl += "</table>";
                    blocks.push(tbl);
                    continue;
                }
            }
            if (t === "---" || t === "***" || t === "___") {
                const sepHex = root._opaqueHex(root.ccStop(6), "#334155");
                blocks.push("<table width='100%' cellspacing='0' cellpadding='0' style='margin-top:8px;margin-bottom:8px;'><tr><td height='1' style='background-color:" + sepHex + ";font-size:1px;line-height:1px;'></td></tr></table>");
                continue;
            }
            const hMatch = t.match(/^(#{1,6})\s+(.*)$/);
            if (hMatch) {
                const lvl = hMatch[1].length;
                const hText = hMatch[2].trim();
                const sz = lvl === 1 ? "large" : (lvl === 2 ? "medium" : "small");
                const col = lvl <= 2 ? accHex : strongHex;
                blocks.push("<div style='margin-top:6px;margin-bottom:3px;font-weight:700;font-size:" + sz + ";color:" + col + ";'>" + root.renderInlineMarkdownHtml(hText) + "</div>");
                continue;
            }
            if (t.startsWith(">")) {
                let q = t.replace(/^>+\s*/, "").trim();
                if (q.startsWith("[!")) {
                    const closeIdx = q.indexOf("]");
                    if (closeIdx >= 0) {
                        const cType = q.slice(2, closeIdx).trim();
                        const cTitle = q.slice(closeIdx + 1).trim() || cType;
                        blocks.push("<div style='margin:4px 0 2px 0;padding-left:8px;border-left:2px solid " + accHex + ";color:" + accHex + ";font-weight:700;'>" + root.renderInlineMarkdownHtml(cTitle) + "</div>");
                        continue;
                    }
                }
                if (q.length > 0) {
                    blocks.push("<div style='margin:2px 0;padding-left:8px;border-left:2px solid " + accHex + ";color:" + subHex + ";font-style:italic;'>" + root.renderInlineMarkdownHtml(q) + "</div>");
                }
                continue;
            }
            const taskMatch = t.match(/^[-*+]\s+\[([ xX])\]\s*(.*)$/);
            if (taskMatch) {
                const done = taskMatch[1].toLowerCase() === "x";
                const body = taskMatch[2].trim();
                if (!body && !done)
                    continue;
                const box = done
                    ? "<span style='color:" + accHex + ";font-weight:700;'>☑</span> "
                    : "<span style='color:" + mutedHex + ";'>☐</span> ";
                const rendered = done ? ("<s>" + root.renderInlineMarkdownHtml(body) + "</s>") : root.renderInlineMarkdownHtml(body);
                blocks.push("<div style='margin:2px 0;'>" + box + rendered + "</div>");
                continue;
            }
            if (t === "-" || t === "*" || t === "+") {
                blocks.push("<div style='margin:2px 0;'><span style='color:" + accHex + ";font-weight:700;'>•</span></div>");
                continue;
            }
            const bulletMatch = t.match(/^[-*+]\s+(.*)$/);
            if (bulletMatch) {
                const body = bulletMatch[1].trim();
                if (!body)
                    continue;
                blocks.push("<div style='margin:2px 0;'><span style='color:" + accHex + ";font-weight:700;'>•</span>&nbsp;" + root.renderInlineMarkdownHtml(body) + "</div>");
                continue;
            }
            const numMatch = t.match(/^(\d+)[.)]\s+(.*)$/);
            if (numMatch) {
                const num = numMatch[1];
                const body = numMatch[2].trim();
                if (!body)
                    continue;
                blocks.push("<div style='margin:2px 0;'><span style='color:" + accHex + ";font-weight:600;'>" + num + ".</span>&nbsp;" + root.renderInlineMarkdownHtml(body) + "</div>");
                continue;
            }
            blocks.push("<div style='margin:2px 0;'>" + root.renderInlineMarkdownHtml(t) + "</div>");
        }
        return blocks.join("");
    }

    readonly property string cleanNoteBodyMarkdown: {
        const _docRef = root.doc;
        void(_docRef);
        const raw = root.service ? String(root.service.getNoteBodyMarkdown() ?? "").replace(/<!--[\s\S]*?-->/g, "") : "";
        if (!raw)
            return "";
        const lines = raw.split(/\r?\n/);
        const filtered = [];
        for (let i = 0; i < lines.length; ++i) {
            const t = lines[i].trim();
            if (t.startsWith("![[") && t.indexOf("Custom_Views/") >= 0)
                continue;
            filtered.push(lines[i]);
        }
        return filtered.join("\n").trim();
    }

    readonly property var mediaCastList: {
        const rawVal = root.dossier?.cast ?? root.dossier?.actors ?? root.doc?.frontmatter?.cast ?? root.doc?.frontmatter?.actors ?? "";
        const parts = Array.isArray(rawVal)
            ? rawVal
            : String(rawVal ?? "").split(",");
        const out = [];
        for (let i = 0; i < parts.length; ++i) {
            const name = String(parts[i] ?? "").replace(/^\[\[|\]\]$/g, "").trim();
            if (name.length > 0)
                out.push(name);
        }
        return out;
    }

    readonly property bool isDossierBannerNote: noteKind === "movie" || noteKind === "tvseries" || noteKind === "game"
                                                || noteKind === "website" || noteKind === "place" || noteKind === "book"
                                                || noteKind === "clipping" || noteKind === "settings"
                                                || noteKind === "contact" || noteKind === "teaching"
    readonly property bool isCustomViewNote: isDossierBannerNote || noteKind === "journal" || noteKind === "cornell"
                                             || noteKind === "zettelkasten" || noteKind === "recipe" || noteKind === "finance"
                                             || noteKind === "exercise" || noteKind === "vocabulary"

    property string cornellTypeFilter: "ALL"
    property bool cornellStudyMode: false
    property var cornellRevealedRows: ({})
    property string mediaActiveTab: "journal"
    property string financeActiveRange: "monthly"
    property int financeVisibleTransactionCount: 12
    onFinanceActiveRangeChanged: financeVisibleTransactionCount = 12
    property bool exerciseShowAnimation: false
    property int exerciseStepProgress: -1
    property string exerciseLevelOverride: ""
    property var checkedIngredients: ({})
    property bool editingPlaytime: false
    property bool editingCompletion: false

    // Inline Click-to-Edit state (all notes/custom views default to Reading mode)
    property bool journalEditingDailyLog: false
    property bool journalEditingWeight: false
    property string journalWeightOverride: ""
    property bool journalWeightHasOverride: false
    readonly property string journalEffectiveWeight: root.journalWeightHasOverride
        ? root.journalWeightOverride
        : String(root.jView?.weight ?? "")
    property bool journalEditingReflection: false
    property bool editingNoteBody: false

    // Recipe Custom View state (`Custom_Views/Recipe/Recipe.{html,js,css}`)
    property string recipeActiveSection: "overview"
    property string recipeEditingField: ""
    property int recipeEditingIndex: -1
    property string recipeDraftTextA: ""
    property string recipeDraftTextB: ""
    property bool recipeEditingPersonalNote: false
    property int recipeStepProgressOverride: -1
    property int recipeFavoriteOverride: -1
    property int recipeBookmarkOverride: -1

    readonly property bool hasActiveInlineEditor: root.journalEditingDailyLog
        || root.journalEditingWeight
        || root.journalEditingReflection
        || root.editingNoteBody
        || root.recipeEditingField.length > 0
        || root.recipeEditingIndex >= 0
        || root.recipeEditingPersonalNote
        || root.editingPlaytime
        || root.editingCompletion
    onHasActiveInlineEditorChanged: {
        if (!hasActiveInlineEditor)
            root.restoreWorkspaceFocus();
    }

    function restoreWorkspaceFocus(): void {
        if (root.workspace && typeof root.workspace.restoreWorkspaceFocus === "function") {
            root.workspace.restoreWorkspaceFocus();
            Qt.callLater(root.workspace.restoreWorkspaceFocus);
        } else if (root.workspace && typeof root.workspace.focusPrimarySurface === "function") {
            root.workspace.focusPrimarySurface();
            Qt.callLater(root.workspace.focusPrimarySurface);
        }
    }

    function forwardWorkspaceShortcut(event, inputItem = null): bool {
        if (!event || event.key === 0 || event.key === Qt.Key_unknown)
            return false;
        const activeInp = inputItem || Window.activeFocusItem;
        if (activeInp && activeInp.inputMethodComposing === true)
            return false;
        if ((event.modifiers & (Qt.AltModifier | Qt.ControlModifier | Qt.MetaModifier)) !== 0
            && root.service
            && typeof root.service.handleKeyEvent === "function"
            && root.service.handleKeyEvent(event)) {
            event.accepted = true;
            return true;
        }
        return false;
    }

    function stripPlainMarkdown(raw): string {
        let s = String(raw ?? "").trim();
        if (!s)
            return "";
        s = s.replace(/!\[\[[^\]]*\]\]/g, "");
        s = s.replace(/\[\[([^\]|#]+)(?:#[^\]|]+)?\|([^\]]+)\]\]/g, "$2");
        s = s.replace(/\[\[([^\]|#]+)(?:#[^\]]+)?\]\]/g, "$1");
        s = s.replace(/\[([^\]]+)\]\([^)]+\)/g, "$1");
        s = s.replace(/\*\*([^*]+)\*\*/g, "$1");
        s = s.replace(/__([^_]+)__/g, "$1");
        s = s.replace(/\*([^*\n]+)\*/g, "$1");
        s = s.replace(/`([^`]+)`/g, "$1");
        return s.replace(/\s+/g, " ").trim();
    }

    function isExerciseTipsHeading(headingText): bool {
        const h = String(headingText ?? "").trim().toLowerCase();
        return h.indexOf("tip") >= 0
            || h.indexOf("note") >= 0
            || h.indexOf("cue") >= 0
            || h.indexOf("variation") >= 0
            || h.indexOf("caution") >= 0
            || h.indexOf("mistake") >= 0;
    }

    function parseLiveExerciseSteps(rawMd): var {
        const s = String(rawMd ?? "").replace(/\r\n/g, "\n");
        const lines = s.split("\n");
        const steps = [];
        let inTipsSection = false;
        for (let i = 0; i < lines.length; ++i) {
            const t = lines[i].trim();
            if (!t || t.startsWith("```") || (t.startsWith("![[") && t.indexOf("Custom_Views/") >= 0))
                continue;
            const mHead = /^#{1,6}\s+(.*)$/.exec(t);
            if (mHead) {
                inTipsSection = root.isExerciseTipsHeading(mHead[1]);
                continue;
            }
            if (inTipsSection)
                continue;
            const mNum = /^\d+[.)]\s+(.*)$/.exec(t);
            if (mNum && mNum[1].trim().length > 0) {
                steps.push(mNum[1].trim());
                continue;
            }
            const mBul = /^[-*+]\s+(.*)$/.exec(t);
            if (mBul && mBul[1].trim().length > 0) {
                steps.push(mBul[1].trim());
                continue;
            }
            if (steps.length > 0)
                steps[steps.length - 1] += " " + t;
            else
                steps.push(t);
        }
        return steps;
    }

    function parseLiveExerciseTips(rawMd): var {
        const s = String(rawMd ?? "").replace(/\r\n/g, "\n");
        const lines = s.split("\n");
        const tips = [];
        let inTipsSection = false;
        for (let i = 0; i < lines.length; ++i) {
            const t = lines[i].trim();
            if (!t || t.startsWith("```") || (t.startsWith("![[") && t.indexOf("Custom_Views/") >= 0))
                continue;
            const mHead = /^#{1,6}\s+(.*)$/.exec(t);
            if (mHead) {
                inTipsSection = root.isExerciseTipsHeading(mHead[1]);
                continue;
            }
            if (!inTipsSection)
                continue;
            const mBul = /^[-*+]\s+(.*)$/.exec(t);
            if (mBul && mBul[1].trim().length > 0) {
                tips.push(mBul[1].trim());
                continue;
            }
            const mNum = /^\d+[.)]\s+(.*)$/.exec(t);
            if (mNum && mNum[1].trim().length > 0) {
                tips.push(mNum[1].trim());
                continue;
            }
            if (tips.length > 0)
                tips[tips.length - 1] += " " + t;
            else
                tips.push(t);
        }
        return tips;
    }

    readonly property var gameBodyEditor: gameCustomViewLoader.item?.gameBodyEditor ?? null
    readonly property var dossierBodyEditor: dossierCustomViewLoader.item?.dossierBodyEditor ?? null
    readonly property var exBodyEditor: exerciseCustomViewLoader.item?.exBodyEditor ?? null
    readonly property var weightInputField: journalCustomViewLoader.item?.weightInputField ?? null
    readonly property var dailyLogEditor: journalCustomViewLoader.item?.dailyLogEditor ?? null
    readonly property var cornellBodyEditor: cornellCustomViewLoader.item?.cornellBodyEditor ?? null
    readonly property var zettelBodyEditor: zettelkastenCustomViewLoader.item?.zettelBodyEditor ?? null
    readonly property var recipeDescEditor: recipeCustomViewLoader.item?.recipeDescEditor ?? null
    readonly property var recipePersonalNoteEditor: recipeCustomViewLoader.item?.recipePersonalNoteEditor ?? null
    readonly property var financeBodyEditor: financeCustomViewLoader.item?.financeBodyEditor ?? null

    function commitActiveNoteBodyEdit(): void {
        if (!root.service)
            return;
        if (root.noteKind === "game" && root.gameBodyEditor) {
            root.service.saveNoteBodyMarkdown(root.gameBodyEditor.text);
        } else if (root.noteKind === "exercise" && root.exBodyEditor) {
            root.service.saveNoteBodyMarkdown(root.exBodyEditor.text);
        } else if (root.noteKind === "cornell" && root.cornellBodyEditor) {
            root.service.saveNoteBodyMarkdown(root.cornellBodyEditor.text);
        } else if (root.noteKind === "zettelkasten" && root.zettelBodyEditor) {
            root.service.saveNoteBodyMarkdown(root.zettelBodyEditor.text);
        } else if (root.noteKind === "finance" && root.financeBodyEditor) {
            root.service.saveNoteBodyMarkdown(root.financeBodyEditor.text);
        } else if (root.dossierBodyEditor) {
            root.service.saveNoteBodyMarkdown(root.dossierBodyEditor.text);
        }
    }

    function startPrimaryInlineEdit(): bool {
        if (!root.isCustomViewNote)
            return false;
        if (root.noteKind === "journal") {
            if (root.dailyLogEditor)
                root.dailyLogEditor.text = String(root.jView?.dailyLogText ?? "");
            root.journalEditingDailyLog = true;
            return true;
        }
        if (root.noteKind === "recipe") {
            if (root.recipePersonalNoteEditor)
                root.recipePersonalNoteEditor.text = String(root.rView?.personalNotes ?? "");
            root.recipeActiveSection = "notes";
            root.recipeEditingPersonalNote = true;
            return true;
        }
        if (root.noteKind === "settings") {
            if (root.service)
                root.service.setEditorMode("raw");
            return true;
        }
        const mdBody = root.service ? root.service.getNoteBodyMarkdown() : "";
        if (root.noteKind === "game" && root.gameBodyEditor)
            root.gameBodyEditor.text = mdBody;
        else if (root.noteKind === "exercise" && root.exBodyEditor)
            root.exBodyEditor.text = mdBody;
        else if (root.noteKind === "cornell" && root.cornellBodyEditor)
            root.cornellBodyEditor.text = mdBody;
        else if (root.noteKind === "zettelkasten" && root.zettelBodyEditor)
            root.zettelBodyEditor.text = mdBody;
        else if (root.noteKind === "finance" && root.financeBodyEditor)
            root.financeBodyEditor.text = mdBody;
        else if (root.dossierBodyEditor)
            root.dossierBodyEditor.text = mdBody;
        root.editingNoteBody = true;
        return true;
    }

    function finishOrCancelInlineEditing(): bool {
        let handled = false;
        if (root.journalEditingDailyLog) {
            if (root.service && root.dailyLogEditor && root.dailyLogEditor.text !== String(root.jView?.dailyLogText ?? ""))
                root.service.saveJournalDailyLog(root.dailyLogEditor.text);
            root.journalEditingDailyLog = false;
            handled = true;
        }
        if (root.journalEditingWeight) {
            if (root.weightInputField && typeof root.weightInputField.commitWeight === "function")
                root.weightInputField.commitWeight();
            else
                root.journalEditingWeight = false;
            handled = true;
        }
        if (root.journalEditingReflection) {
            root.journalEditingReflection = false;
            handled = true;
        }
        if (root.editingNoteBody) {
            root.commitActiveNoteBodyEdit();
            root.editingNoteBody = false;
            handled = true;
        }
        if (root.recipeEditingField === "description") {
            if (root.service && root.recipeDescEditor)
                root.service.updateNoteFrontmatter({ "description": root.recipeDescEditor.text.trim() });
            root.recipeEditingField = "";
            root.recipeEditingIndex = -1;
            handled = true;
        } else if (root.recipeEditingField.length > 0 || root.recipeEditingIndex >= 0) {
            root.recipeEditingField = "";
            root.recipeEditingIndex = -1;
            handled = true;
        }
        if (root.recipeEditingPersonalNote) {
            if (root.service && root.recipePersonalNoteEditor && root.recipePersonalNoteEditor.text !== String(root.rView?.personalNotes ?? ""))
                root.service.saveRecipePersonalNotes(root.recipePersonalNoteEditor.text);
            root.recipeEditingPersonalNote = false;
            handled = true;
        }
        if (root.editingPlaytime) {
            root.editingPlaytime = false;
            handled = true;
        }
        if (root.editingCompletion) {
            root.editingCompletion = false;
            handled = true;
        }
        if (handled) {
            root.restoreWorkspaceFocus();
        }
        return handled;
    }

    function isSyntheticSynopsisBlock(blk): bool {
        if (!blk)
            return false;
        if (Number(blk.id ?? -1) === 0 && String(blk.kind ?? "") === "callout" && String(blk.title ?? "") === "Synopsis")
            return true;
        const plotStr = String(root.dossier?.plot ?? root.doc?.frontmatter?.plot ?? root.doc?.frontmatter?.description ?? "").trim();
        const blkStr = String(blk.text ?? "").trim();
        if (plotStr.length > 0 && blkStr === plotStr)
            return true;
        return false;
    }

    // Journal Mood & Energy scales: strictly Low-to-High from Left to Right (`thấp đến cao`)
    readonly property var journalMoodOptions: [
        { "value": "terrible", "label": "Awful", "icon": "sentiment_very_dissatisfied", "aliases": ["terrible", "rough", "awful", "1"] },
        { "value": "bad",      "label": "Low",   "icon": "sentiment_dissatisfied",      "aliases": ["bad", "low", "2"] },
        { "value": "okay",     "label": "Okay",  "icon": "sentiment_neutral",           "aliases": ["okay", "ok", "neutral", "3"] },
        { "value": "good",     "label": "Good",  "icon": "sentiment_satisfied",         "aliases": ["good", "4"] },
        { "value": "great",    "label": "Great", "icon": "sentiment_very_satisfied",    "aliases": ["great", "excellent", "5"] }
    ]

    readonly property var journalEnergyOptions: [
        { "value": "drained", "label": "Drained", "icon": "battery_0_bar", "num": 2,  "aliases": ["drained", "exhausted", "1", "2"] },
        { "value": "low",     "label": "Low",     "icon": "battery_2_bar", "num": 4,  "aliases": ["low", "tired", "3", "4"] },
        { "value": "medium",  "label": "Mid",     "icon": "battery_4_bar", "num": 6,  "aliases": ["medium", "mid", "moderate", "5", "6"] },
        { "value": "high",    "label": "High",    "icon": "battery_5_bar", "num": 8,  "aliases": ["high", "energized", "7", "8"] },
        { "value": "peak",    "label": "Peak",    "icon": "bolt",          "num": 10, "aliases": ["peak", "full", "9", "10"] }
    ]

    function journalCanonicalMood(rawVal): string {
        const s = String(rawVal ?? "").trim().toLowerCase();
        if (!s)
            return "";
        for (let i = 0; i < root.journalMoodOptions.length; ++i) {
            const opt = root.journalMoodOptions[i];
            if (opt.value === s || opt.label.toLowerCase() === s || opt.aliases.indexOf(s) >= 0)
                return opt.value;
        }
        return s;
    }

    function journalMoodDisplayLabel(rawVal): string {
        const canon = root.journalCanonicalMood(rawVal);
        for (let i = 0; i < root.journalMoodOptions.length; ++i) {
            if (root.journalMoodOptions[i].value === canon)
                return root.journalMoodOptions[i].label;
        }
        const raw = String(rawVal ?? "").trim();
        return raw.length > 0 ? raw : "Not set";
    }

    function journalCanonicalEnergy(rawVal): string {
        const s = String(rawVal ?? "").trim().toLowerCase();
        if (!s || s === "0")
            return "";
        for (let i = 0; i < root.journalEnergyOptions.length; ++i) {
            const opt = root.journalEnergyOptions[i];
            if (opt.value === s || opt.label.toLowerCase() === s || opt.aliases.indexOf(s) >= 0)
                return opt.value;
        }
        const n = Number(s);
        if (Number.isFinite(n) && n > 0) {
            if (n <= 2) return "drained";
            if (n <= 4) return "low";
            if (n <= 6) return "medium";
            if (n <= 8) return "high";
            return "peak";
        }
        return s;
    }

    function journalEnergyDisplayLabel(rawVal): string {
        const canon = root.journalCanonicalEnergy(rawVal);
        for (let i = 0; i < root.journalEnergyOptions.length; ++i) {
            if (root.journalEnergyOptions[i].value === canon)
                return root.journalEnergyOptions[i].label;
        }
        const raw = String(rawVal ?? "").trim();
        return (raw.length > 0 && raw !== "0") ? raw : "Not set";
    }

    // Recipe helpers (`Custom_Views/Recipe/Recipe.js`)
    readonly property int recipeActiveStepProgress: {
        const stepsCount = (root.rView?.instructions ?? []).length;
        if (root.recipeStepProgressOverride >= 0)
            return Math.min(stepsCount, root.recipeStepProgressOverride);
        const sp = Number(root.rView?.stepsProgress ?? -1);
        if (Number.isFinite(sp) && sp >= 0)
            return Math.min(stepsCount, sp);
        const doneArr = root.rView?.instructionDone ?? [];
        let prog = 0;
        for (let i = 0; i < stepsCount && i < doneArr.length; ++i) {
            const ok = doneArr[i] === true || String(doneArr[i]).toLowerCase() === "true";
            if (!ok) break;
            prog = i + 1;
        }
        return prog;
    }

    function isRecipeIngredientChecked(idx: int): bool {
        if (root.checkedIngredients[idx] !== undefined)
            return Boolean(root.checkedIngredients[idx]);
        const done = root.rView?.ingredientsDone ?? [];
        if (!Array.isArray(done))
            return false;
        for (let i = 0; i < done.length; ++i) {
            if (Number(done[i]) === idx)
                return true;
        }
        return false;
    }

    readonly property bool recipeIsFavorite: root.recipeFavoriteOverride >= 0
        ? (root.recipeFavoriteOverride === 1)
        : Boolean(root.rView?.favorite ?? root.dossier?.favorite ?? false)

    readonly property bool recipeIsBookmarked: root.recipeBookmarkOverride >= 0
        ? (root.recipeBookmarkOverride === 1)
        : Boolean(root.rView?.bookmarked ?? root.dossier?.bookmarked ?? false)

    function setRecipeStepProgress(nextProg: int) {
        const count = (root.rView?.instructions ?? []).length;
        const bounded = Math.max(0, Math.min(count, Number(nextProg) || 0));
        root.recipeStepProgressOverride = bounded;
        const snapshot = [];
        for (let i = 0; i < count; ++i)
            snapshot.push(i < bounded);
        if (root.service)
            root.service.updateNoteFrontmatter({ "steps_progress": bounded, "instruction_done": snapshot });
    }

    function formatRecipeScalar(key: string, rawVal): string {
        let s = String(rawVal ?? "").trim();
        if ((!s || s === "—" || s === "0") && key === "cook_time") {
            const totalRaw = String(root.rView?.totalTime || root.dossier?.runtime || "").trim();
            if (totalRaw && totalRaw !== "0" && totalRaw !== "—") {
                s = totalRaw;
            } else {
                const desc = String(root.rView?.description || root.dossier?.plot || "");
                const mMin = /(?:takes?\s+(?:around|about)|in\s+(?:around|about)|ready\s+in)\s+(\d+)\s*(?:minutes|mins|min)\b/i.exec(desc);
                if (mMin && mMin[1])
                    s = mMin[1] + " min";
            }
        }
        if (!s || s === "—")
            return "—";
        if ((key === "prep_time" || key === "cook_time") && /^\d+(?:\.\d+)?$/.test(s))
            return s + " min";
        return s;
    }

    function extractRecipeNutrition(): var {
        const rv = root.rView ?? ({});
        const ds = root.dossier ?? ({});
        const fm = root.doc?.frontmatter ?? ({});
        const desc = String(rv.description || ds.plot || fm.description || "");

        const parseNum = (v) => {
            if (v === undefined || v === null)
                return 0;
            const m = /(\d+(?:\.\d+)?)/.exec(String(v));
            return m ? parseFloat(m[1]) : 0;
        };

        let calNum = parseNum(rv.calories ?? ds.calories ?? fm.calories);
        if (calNum <= 0) {
            const mCal = /(\d+(?:\.\d+)?)\s*(?:calories|kcal)\b/i.exec(desc);
            if (mCal)
                calNum = parseFloat(mCal[1]);
        }

        let protNum = parseNum(fm.protein ?? rv.protein ?? ds.protein);
        if (protNum <= 0) {
            const mProt = /(\d+(?:\.\d+)?)\s*g\s+(?:of\s+)?protein\b/i.exec(desc)
                || /protein\s*[:=-]\s*(\d+(?:\.\d+)?)/i.exec(desc);
            if (mProt)
                protNum = parseFloat(mProt[1]);
        }

        let fatNum = parseNum(fm.fat ?? rv.fat ?? ds.fat);
        if (fatNum <= 0) {
            const mFat = /(\d+(?:\.\d+)?)\s*g\s+(?:of\s+)?fat\b/i.exec(desc)
                || /fat\s*[:=-]\s*(\d+(?:\.\d+)?)/i.exec(desc);
            if (mFat)
                fatNum = parseFloat(mFat[1]);
        }

        let carbsNum = parseNum(fm.carbs ?? fm.carbohydrates ?? rv.carbs ?? ds.carbs);
        let carbsEstimated = false;
        if (carbsNum <= 0) {
            const mCarbs = /(\d+(?:\.\d+)?)\s*g\s+(?:of\s+)?(?:carbs|carbohydrates)\b/i.exec(desc)
                || /(?:carbs|carbohydrates)\s*[:=-]\s*(\d+(?:\.\d+)?)/i.exec(desc);
            if (mCarbs) {
                carbsNum = parseFloat(mCarbs[1]);
            } else if (calNum > 0 && (protNum > 0 || fatNum > 0)) {
                const remCal = calNum - (protNum * 4.0 + fatNum * 9.0);
                if (remCal > 4) {
                    carbsNum = Math.round(remCal / 4.0);
                    carbsEstimated = true;
                }
            }
        }

        let costStr = String(fm.cost_per_serving ?? fm.costPerServing ?? "").trim();
        if (!costStr) {
            const mCost = /(\$\d+(?:\.\d+)?)\s*(?:per\s+serving)/i.exec(desc);
            if (mCost)
                costStr = mCost[1] + " / serving";
        }

        let scoreStr = "";
        const mScore = /spoonacular\s+score\s+of\s+(\d+%)/i.exec(desc);
        if (mScore)
            scoreStr = mScore[1];
        else if (Number(rv.rating || ds.score || 0) > 0)
            scoreStr = String(rv.rating || ds.score) + " / 5";

        const protCal = Math.max(0, protNum * 4.0);
        const fatCal = Math.max(0, fatNum * 9.0);
        const carbCal = Math.max(0, carbsNum * 4.0);
        const macroTotalCal = Math.max(1, protCal + fatCal + carbCal);

        return {
            "hasAny": calNum > 0 || protNum > 0 || fatNum > 0 || carbsNum > 0,
            "calories": calNum > 0 ? (String(Math.round(calNum)) + " kcal") : "—",
            "caloriesNum": calNum,
            "protein": protNum > 0 ? (String(Math.round(protNum)) + "g") : "—",
            "proteinNum": protNum,
            "proteinRatio": protNum > 0 ? Math.min(1, protCal / macroTotalCal) : 0,
            "fat": fatNum > 0 ? (String(Math.round(fatNum)) + "g") : "—",
            "fatNum": fatNum,
            "fatRatio": fatNum > 0 ? Math.min(1, fatCal / macroTotalCal) : 0,
            "carbs": carbsNum > 0 ? ((carbsEstimated ? "~" : "") + String(Math.round(carbsNum)) + "g") : "—",
            "carbsNum": carbsNum,
            "carbsRatio": carbsNum > 0 ? Math.min(1, carbCal / macroTotalCal) : 0,
            "costPerServing": costStr,
            "scoreLabel": scoreStr
        };
    }

    function splitRecipeIngredient(rawText): var {
        const cleaned = String(rawText ?? "").trim().replace(/^[-*+]\s+/, "");
        if (!cleaned)
            return { "name": "", "amount": "" };
        const pipeIdx = cleaned.indexOf("|");
        if (pipeIdx >= 0) {
            return {
                "name": cleaned.slice(0, pipeIdx).trim(),
                "amount": cleaned.slice(pipeIdx + 1).trim()
            };
        }
        const dashIdx = cleaned.indexOf(" — ");
        if (dashIdx > 0) {
            return {
                "name": cleaned.slice(0, dashIdx).trim(),
                "amount": cleaned.slice(dashIdx + 3).trim()
            };
        }
        return { "name": cleaned, "amount": "" };
    }

    function joinRecipeIngredient(nameStr, amountStr): string {
        const cleanName = String(nameStr ?? "").trim();
        const cleanAmount = String(amountStr ?? "").trim();
        if (cleanName && cleanAmount)
            return cleanName + " | " + cleanAmount;
        return cleanName || cleanAmount;
    }

    function updateRecipeListItem(fmKey: string, sourceList, itemIndex: int, nextValue: string) {
        if (!root.service)
            return;
        const arr = [];
        const src = sourceList ?? [];
        for (let i = 0; i < src.length; ++i)
            arr.push(String(src[i] ?? ""));
        const trimmed = String(nextValue ?? "").trim();
        if (itemIndex >= 0 && itemIndex < arr.length) {
            if (trimmed.length === 0)
                arr.splice(itemIndex, 1);
            else
                arr[itemIndex] = trimmed;
        } else if (trimmed.length > 0) {
            arr.push(trimmed);
        }
        const patch = ({});
        patch[fmKey] = arr;
        root.service.updateNoteFrontmatter(patch);
        root.recipeEditingField = "";
        root.recipeEditingIndex = -1;
        root.restoreWorkspaceFocus();
    }

    function appendRecipeListItem(fmKey: string, sourceList, defaultVal: string, editFieldKey: string) {
        if (!root.service)
            return;
        const arr = [];
        const src = sourceList ?? [];
        for (let i = 0; i < src.length; ++i)
            arr.push(String(src[i] ?? ""));
        arr.push(defaultVal);
        const newIdx = arr.length - 1;
        const patch = ({});
        patch[fmKey] = arr;
        root.service.updateNoteFrontmatter(patch);
        if (editFieldKey === "ingredient") {
            const parts = root.splitRecipeIngredient(defaultVal);
            root.recipeDraftTextA = parts.name;
            root.recipeDraftTextB = parts.amount === "To taste" ? "" : parts.amount;
        } else {
            root.recipeDraftTextA = defaultVal;
            root.recipeDraftTextB = "";
        }
        root.recipeEditingField = editFieldKey;
        root.recipeEditingIndex = newIdx;
    }

    readonly property color exerciseBeginnerColor: root.accentColor
    readonly property color exerciseIntermediateColor: Qt.tint(Qt.color("#e0af68"), Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16))
    readonly property color exerciseAdvancedColor: Qt.tint(Qt.color("#f7768e"), Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.14))
    readonly property color exerciseSecondaryMuscleColor: root.exerciseIntermediateColor

    function exerciseDisplayText(val, fallback = "—"): string {
        const text = String(val ?? "").trim();
        if (!text || text.toLowerCase() === "none") return fallback;
        return text.replace(/_/g, " ").replace(/\b\w/g, ch => ch.toUpperCase());
    }

    function exerciseListText(val, fallback = "—"): string {
        const arr = Array.isArray(val) ? val : (val ? String(val).split(",") : []);
        const out = [];
        for (let i = 0; i < arr.length; ++i) {
            const t = root.exerciseDisplayText(arr[i], "");
            if (t) out.push(t);
        }
        return out.length > 0 ? out.join(", ") : fallback;
    }

    function exerciseCanonicalLevel(val): string {
        const lvl = String(val ?? "").trim().toLowerCase();
        if (lvl === "expert" || lvl === "advanced") return "expert";
        if (lvl === "intermediate") return "intermediate";
        return "beginner";
    }

    function exerciseLevelLabel(val): string {
        const lvl = root.exerciseCanonicalLevel(val);
        return lvl === "expert" ? "Advanced" : root.exerciseDisplayText(lvl, "Beginner");
    }

    function exerciseLevelColor(val): color {
        const lvl = root.exerciseCanonicalLevel(val);
        if (lvl === "expert") return root.exerciseAdvancedColor;
        if (lvl === "intermediate") return root.exerciseIntermediateColor;
        return root.exerciseBeginnerColor;
    }

    readonly property string exerciseActiveLevel: root.exerciseLevelOverride.length > 0
        ? root.exerciseCanonicalLevel(root.exerciseLevelOverride)
        : root.exerciseCanonicalLevel(root.eView?.level || root.dossier?.level || "beginner")

    readonly property int exerciseActiveProgress: {
        const stepsCount = (root.eView?.steps ?? []).length;
        if (root.exerciseStepProgress >= 0)
            return Math.min(stepsCount, root.exerciseStepProgress);
        const doneArr = root.eView?.instructionDone ?? [];
        let prog = 0;
        for (let i = 0; i < stepsCount && i < doneArr.length; ++i) {
            const ok = doneArr[i] === true || String(doneArr[i]).toLowerCase() === "true";
            if (!ok) break;
            prog = i + 1;
        }
        return prog;
    }

    readonly property string exerciseTapeSide: {
        const seed = String(root.doc?.relPath || root.doc?.title || "exercise-note");
        let hash = 0;
        for (let i = 0; i < seed.length; ++i)
            hash = ((hash * 31) + seed.charCodeAt(i)) | 0;
        return (Math.abs(hash) % 2) ? "right" : "left";
    }

    function setExerciseStepProgress(nextProg: int) {
        const count = (root.eView?.steps ?? []).length;
        const bounded = Math.max(0, Math.min(count, Number(nextProg) || 0));
        root.exerciseStepProgress = bounded;
        const snapshot = [];
        for (let i = 0; i < count; ++i)
            snapshot.push(i < bounded);
        if (root.service)
            root.service.updateNoteFrontmatter({ "instruction_done": snapshot });
    }

    function setExerciseLevel(nextLevel: string) {
        const canon = root.exerciseCanonicalLevel(nextLevel);
        root.exerciseLevelOverride = canon;
        if (root.service)
            root.service.updateNoteFrontmatter({ "level": canon });
    }

    function gamePlatformList(rawPlatform) {
        const s = String(rawPlatform || "").toLowerCase();
        const out = [];
        const add = (id, label, icon) => {
            for (let i = 0; i < out.length; i++) if (out[i].id === id) return;
            out.push({ id: id, label: label, icon: icon });
        };
        if (s.includes("win") || s.includes("pc")) add("windows", "Windows / PC", "desktop_windows");
        if (s.includes("mac") || s.includes("osx") || s.includes("apple")) add("macos", "macOS", "laptop_mac");
        if (s.includes("linux") || s.includes("steam deck") || s.includes("deck")) add("linux", "Linux", "terminal");
        if (s.includes("steam")) add("steam", "Steam", "sports_esports");
        if (s.includes("ps") || s.includes("playstation")) add("playstation", "PlayStation", "videogame_asset");
        if (s.includes("xbox")) add("xbox", "Xbox", "gamepad");
        if (s.includes("switch") || s.includes("nintendo")) add("switch", "Nintendo Switch", "joystick");
        if (out.length === 0 && String(rawPlatform || "").trim().length > 0) {
            add("default", String(rawPlatform).trim(), "sports_esports");
        }
        return out;
    }

    implicitWidth: parent ? parent.width : 0
    implicitHeight: mainCol.implicitHeight
    visible: isCustomViewNote

    readonly property bool activeViewReady: {
        if (!root.isCustomViewNote && !root.isDossierBannerNote)
            return true;
        let ldr = null;
        if (root.noteKind === "vocabulary") ldr = vocabUnitCustomViewLoader;
        else if (root.noteKind === "journal") ldr = journalCustomViewLoader;
        else if (root.noteKind === "exercise") ldr = exerciseCustomViewLoader;
        else if (root.noteKind === "cornell") ldr = cornellCustomViewLoader;
        else if (root.noteKind === "zettelkasten") ldr = zettelkastenCustomViewLoader;
        else if (root.noteKind === "recipe") ldr = recipeCustomViewLoader;
        else if (root.noteKind === "finance") ldr = financeCustomViewLoader;
        else if (root.noteKind === "game") ldr = gameCustomViewLoader;
        else if (root.noteKind === "settings") ldr = settingsCustomViewLoader;
        else if (root.isDossierBannerNote) ldr = dossierCustomViewLoader;
        else return true;
        return Boolean(ldr && ldr.status === Loader.Ready && ldr.item && ldr.item.width > 120);
    }

    property string _lastDocPath: ""
    onDocChanged: {
        const nextPath = String(root.doc?.relPath ?? "");
        const isDifferentDoc = nextPath !== root._lastDocPath;
        root._lastDocPath = nextPath;
        if (isDifferentDoc) {
            root.financeVisibleTransactionCount = 12;
            root.checkedIngredients = ({});
            root.editingPlaytime = false;
            root.editingCompletion = false;
            root.exerciseShowAnimation = false;
            root.exerciseStepProgress = -1;
            root.exerciseLevelOverride = "";
            root.journalEditingDailyLog = false;
            root.journalEditingWeight = false;
            root.journalWeightOverride = "";
            root.journalWeightHasOverride = false;
            root.journalEditingReflection = false;
            root.editingNoteBody = false;
            root.recipeActiveSection = "overview";
            root.recipeEditingField = "";
            root.recipeEditingIndex = -1;
            root.recipeEditingPersonalNote = false;
            root.recipeStepProgressOverride = -1;
            root.recipeFavoriteOverride = -1;
            root.recipeBookmarkOverride = -1;
        } else if (root.journalWeightHasOverride && String(root.jView?.weight ?? "") === root.journalWeightOverride) {
            root.journalWeightHasOverride = false;
        }
    }

    Connections {
        target: root.service
        ignoreUnknownSignals: true
        function onFileRead(relPath) {
            if (root.noteKind === "recipe" && String(relPath || "") !== root._lastDocPath) {
                root.recipeActiveSection = "overview";
                root.recipeEditingField = "";
                root.recipeEditingIndex = -1;
                root.recipeEditingPersonalNote = false;
            }
        }
        function onFileOpened(relPath, category) {
            if (String(relPath || "") !== root._lastDocPath) {
                root.recipeActiveSection = "overview";
            }
        }
    }

    component OrnamentalDivider: NexusSeparator {
        Layout.fillWidth: true
        accentColor: root.accentColor
        mutedColor: root.textMuted
    }

    ColumnLayout {
        id: mainCol
        width: parent.width
        spacing: 14

        // =====================================================================
        Loader {
            id: gameCustomViewLoader
            objectName: "nexusGameCustomView"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: visible && item ? item.implicitHeight : 0
            readonly property bool _wantActive: root.noteKind === "game"
            property bool _activated: false
            function _ensureSource() {
                _activated = true;
                if (status === Loader.Null)
                    setSource("views/NexusGameView.qml", { hostRoot: root });
            }
            on_WantActiveChanged: if (_wantActive) _ensureSource()
            Component.onCompleted: if (_wantActive) _ensureSource()
            onLoaded: if (item) item.width = Qt.binding(() => gameCustomViewLoader.width)
            active: _activated
            visible: _wantActive
            opacity: (status === Loader.Ready && item && item.width > 120) ? 1 : 0
            asynchronous: status !== Loader.Ready && Quickshell.env("QT_QUICK_BACKEND") !== "software"
        }

        Loader {
            id: dossierCustomViewLoader
            objectName: "nexusDocumentDossierBanner"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: visible && item ? item.implicitHeight : 0
            readonly property bool _wantActive: root.isDossierBannerNote && root.noteKind !== "game" && root.noteKind !== "exercise"
            property bool _activated: false
            function _ensureSource() {
                _activated = true;
                if (status === Loader.Null)
                    setSource("views/NexusDossierView.qml", { hostRoot: root });
            }
            on_WantActiveChanged: if (_wantActive) _ensureSource()
            Component.onCompleted: if (_wantActive) _ensureSource()
            onLoaded: if (item) item.width = Qt.binding(() => dossierCustomViewLoader.width)
            active: _activated
            visible: _wantActive
            opacity: (status === Loader.Ready && item && item.width > 120) ? 1 : 0
            asynchronous: status !== Loader.Ready && Quickshell.env("QT_QUICK_BACKEND") !== "software"
        }

        Loader {
            id: exerciseCustomViewLoader
            objectName: "nexusExerciseCustomView"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: visible && item ? item.implicitHeight : 0
            readonly property bool _wantActive: root.noteKind === "exercise"
            property bool _activated: false
            function _ensureSource() {
                _activated = true;
                if (status === Loader.Null)
                    setSource("views/NexusExerciseView.qml", { hostRoot: root });
            }
            on_WantActiveChanged: if (_wantActive) _ensureSource()
            Component.onCompleted: if (_wantActive) _ensureSource()
            onLoaded: if (item) item.width = Qt.binding(() => exerciseCustomViewLoader.width)
            active: _activated
            visible: _wantActive
            opacity: (status === Loader.Ready && item && item.width > 120) ? 1 : 0
            asynchronous: status !== Loader.Ready && Quickshell.env("QT_QUICK_BACKEND") !== "software"
        }

        Loader {
            id: settingsCustomViewLoader
            objectName: "nexusSettingsCustomView"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: visible && item ? item.implicitHeight : 0
            readonly property bool _wantActive: root.noteKind === "settings"
            property bool _activated: false
            function _ensureSource() {
                _activated = true;
                if (status === Loader.Null)
                    setSource("views/NexusSettingsNoteView.qml", { hostRoot: root });
            }
            on_WantActiveChanged: if (_wantActive) _ensureSource()
            Component.onCompleted: if (_wantActive) _ensureSource()
            onLoaded: if (item) item.width = Qt.binding(() => settingsCustomViewLoader.width)
            active: _activated
            visible: _wantActive
            opacity: (status === Loader.Ready && item && item.width > 120) ? 1 : 0
            asynchronous: status !== Loader.Ready && Quickshell.env("QT_QUICK_BACKEND") !== "software"
        }

        Loader {
            id: journalCustomViewLoader
            objectName: "nexusJournalCustomView"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: visible && item ? item.implicitHeight : 0
            readonly property bool _wantActive: root.noteKind === "journal"
            property bool _activated: false
            function _ensureSource() {
                _activated = true;
                if (status === Loader.Null)
                    setSource("views/NexusJournalView.qml", { hostRoot: root });
            }
            on_WantActiveChanged: if (_wantActive) _ensureSource()
            Component.onCompleted: if (_wantActive) _ensureSource()
            onLoaded: if (item) item.width = Qt.binding(() => journalCustomViewLoader.width)
            active: _activated
            visible: _wantActive
            opacity: (status === Loader.Ready && item && item.width > 120) ? 1 : 0
            asynchronous: status !== Loader.Ready && Quickshell.env("QT_QUICK_BACKEND") !== "software"
        }

        Loader {
            id: cornellCustomViewLoader
            objectName: "nexusCornellCustomView"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: visible && item ? item.implicitHeight : 0
            readonly property bool _wantActive: root.noteKind === "cornell"
            property bool _activated: false
            function _ensureSource() {
                _activated = true;
                if (status === Loader.Null)
                    setSource("views/NexusCornellView.qml", { hostRoot: root });
            }
            on_WantActiveChanged: if (_wantActive) _ensureSource()
            Component.onCompleted: if (_wantActive) _ensureSource()
            onLoaded: if (item) item.width = Qt.binding(() => cornellCustomViewLoader.width)
            active: _activated
            visible: _wantActive
            opacity: (status === Loader.Ready && item && item.width > 120) ? 1 : 0
            asynchronous: status !== Loader.Ready && Quickshell.env("QT_QUICK_BACKEND") !== "software"
        }

        Loader {
            id: zettelkastenCustomViewLoader
            objectName: "nexusZettelkastenCustomView"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: visible && item ? item.implicitHeight : 0
            readonly property bool _wantActive: root.noteKind === "zettelkasten"
            property bool _activated: false
            function _ensureSource() {
                _activated = true;
                if (status === Loader.Null)
                    setSource("views/NexusZettelkastenView.qml", { hostRoot: root });
            }
            on_WantActiveChanged: if (_wantActive) _ensureSource()
            Component.onCompleted: if (_wantActive) _ensureSource()
            onLoaded: if (item) item.width = Qt.binding(() => zettelkastenCustomViewLoader.width)
            active: _activated
            visible: _wantActive
            opacity: (status === Loader.Ready && item && item.width > 120) ? 1 : 0
            asynchronous: status !== Loader.Ready && Quickshell.env("QT_QUICK_BACKEND") !== "software"
        }

        Loader {
            id: recipeCustomViewLoader
            objectName: "nexusRecipeCustomView"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: visible && item ? item.implicitHeight : 0
            readonly property bool _wantActive: root.noteKind === "recipe"
            property bool _activated: false
            function _ensureSource() {
                _activated = true;
                if (status === Loader.Null)
                    setSource("views/NexusRecipeView.qml", { hostRoot: root });
            }
            on_WantActiveChanged: if (_wantActive) _ensureSource()
            Component.onCompleted: if (_wantActive) _ensureSource()
            onLoaded: if (item) item.width = Qt.binding(() => recipeCustomViewLoader.width)
            active: _activated
            visible: _wantActive
            opacity: (status === Loader.Ready && item && item.width > 120) ? 1 : 0
            asynchronous: status !== Loader.Ready && Quickshell.env("QT_QUICK_BACKEND") !== "software"
        }

        Loader {
            id: financeCustomViewLoader
            objectName: "nexusFinanceCustomView"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: visible && item ? item.implicitHeight : 0
            readonly property bool _wantActive: root.noteKind === "finance"
            property bool _activated: false
            function _ensureSource() {
                _activated = true;
                if (status === Loader.Null)
                    setSource("views/NexusFinanceView.qml", { hostRoot: root });
            }
            on_WantActiveChanged: if (_wantActive) _ensureSource()
            Component.onCompleted: if (_wantActive) _ensureSource()
            onLoaded: if (item) item.width = Qt.binding(() => financeCustomViewLoader.width)
            active: _activated
            visible: _wantActive
            opacity: (status === Loader.Ready && item && item.width > 120) ? 1 : 0
            asynchronous: status !== Loader.Ready && Quickshell.env("QT_QUICK_BACKEND") !== "software"
            readonly property var activeCategories: item ? item.activeCategories : []
            readonly property var activeTransactions: item ? item.activeTransactions : []
        }

        Loader {
            id: vocabUnitCustomViewLoader
            objectName: "nexusVocabUnitCustomView"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: visible && item ? item.implicitHeight : 0
            readonly property bool _wantActive: root.noteKind === "vocabulary"
            property bool _activated: false
            function _ensureSource() {
                _activated = true;
                if (status === Loader.Null)
                    setSource("views/NexusVocabUnitView.qml", { hostRoot: root });
            }
            on_WantActiveChanged: if (_wantActive) _ensureSource()
            Component.onCompleted: if (_wantActive) _ensureSource()
            onLoaded: if (item) item.width = Qt.binding(() => vocabUnitCustomViewLoader.width)
            active: _activated
            visible: _wantActive
            opacity: (status === Loader.Ready && item && item.width > 120) ? 1 : 0
            asynchronous: status !== Loader.Ready && Quickshell.env("QT_QUICK_BACKEND") !== "software"
        }

    }
}
