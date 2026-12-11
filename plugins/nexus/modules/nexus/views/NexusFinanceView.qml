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
    id: financeCustomView
    readonly property var financeBodyEditor: financeBodyEditor
    implicitHeight: Math.max(root.minDocumentSurfaceHeight, finCol.implicitHeight + 36)
radius: 10
color: root.cardBg
border.width: 1
border.color: root.borderAccent

function parseIsoDayMs(dateStr): real {
const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(dateStr ?? "").trim());
if (!m)
    return NaN;
return Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
}

readonly property var allTransactions: root.fSummary.transactions ?? []
readonly property var activeTransactions: {
const all = allTransactions;
if (!Array.isArray(all) || all.length === 0)
    return [];
let anchorMs = NaN;
for (let i = 0; i < all.length; ++i) {
    const ms = parseIsoDayMs(all[i]?.date);
    if (Number.isFinite(ms) && (!Number.isFinite(anchorMs) || ms > anchorMs))
        anchorMs = ms;
}
if (!Number.isFinite(anchorMs))
    return all;
const rng = String(root.financeActiveRange || "monthly").toLowerCase();
const windowDays = rng === "weekly" ? 7 : (rng === "quarterly" ? 92 : (rng === "yearly" ? 366 : 31));
const filtered = [];
for (let i = 0; i < all.length; ++i) {
    const ms = parseIsoDayMs(all[i]?.date);
    if (!Number.isFinite(ms)) {
        filtered.push(all[i]);
        continue;
    }
    const diffDays = (anchorMs - ms) / 86400000;
    if (diffDays >= -1 && diffDays <= windowDays)
        filtered.push(all[i]);
}
return filtered.length > 0 ? filtered : all;
}

readonly property string currencyStr: String(root.fSummary.currency || root.doc?.frontmatter?.bookcurrency || root.doc?.frontmatter?.BookCurrency || root.doc?.frontmatter?.currency || "VND")
readonly property real totalIncomeVal: {
const txs = activeTransactions;
if (txs.length === 0)
    return Number(root.fSummary.totalIncome ?? 0);
let sum = 0;
for (let i = 0; i < txs.length; ++i) {
    if (String(txs[i]?.type ?? "").toLowerCase() === "income")
        sum += Number(txs[i]?.amount ?? 0);
}
return sum;
}
readonly property real totalExpenseVal: {
const txs = activeTransactions;
if (txs.length === 0)
    return Number(root.fSummary.totalExpense ?? 0);
let sum = 0;
for (let i = 0; i < txs.length; ++i) {
    if (String(txs[i]?.type ?? "").toLowerCase() !== "income")
        sum += Number(txs[i]?.amount ?? 0);
}
return sum;
}
readonly property real netCashflowVal: activeTransactions.length > 0
? (totalIncomeVal - totalExpenseVal)
: Number(root.fSummary.netCashflow ?? (totalIncomeVal - totalExpenseVal))
readonly property real accountsBalanceVal: {
const accts = root.fSummary.accounts ?? [];
if (accts.length > 0) {
    let sum = 0;
    for (let i = 0; i < accts.length; ++i)
        sum += Number(accts[i]?.balance ?? 0);
    return sum;
}
return Number(root.fSummary.openingBalance ?? 0);
}
readonly property real closingBalanceVal: accountsBalanceVal + netCashflowVal
readonly property int savingsRatePct: totalIncomeVal > 0
? Math.round(((totalIncomeVal - totalExpenseVal) / totalIncomeVal) * 100)
: 0
readonly property var activeCategories: {
const txs = activeTransactions;
if (txs.length > 0) {
    const byCat = ({});
    for (let i = 0; i < txs.length; ++i) {
        if (String(txs[i]?.type ?? "").toLowerCase() === "income")
            continue;
        const cat = String(txs[i]?.category || "General");
        const amt = Number(txs[i]?.amount ?? 0);
        if (amt > 0)
            byCat[cat] = (byCat[cat] || 0) + amt;
    }
    const keys = Object.keys(byCat);
    if (keys.length > 0) {
        const list = keys.map(k => ({ "category": k, "amount": byCat[k] }));
        list.sort((a, b) => b.amount - a.amount);
        return list;
    }
}
return root.fSummary.categories ?? root.fSummary.categoryBreakdown ?? [];
}
readonly property color incomeColor: Qt.tint(Qt.color("#73daca"), Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.25))
readonly property color expenseColor: Qt.tint(Qt.color("#f7768e"), Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.18))

ColumnLayout {
id: finCol
anchors.left: parent.left
anchors.right: parent.right
anchors.top: parent.top
anchors.margins: 18
spacing: 16

// ── 6.1 Header (`cv-finance-header`: Eyebrow + Title + Range Switcher) ──
GridLayout {
    columns: width < 660 ? 1 : 2
    columnSpacing: 14
    rowSpacing: 14
    // finance responsive header
    Layout.fillWidth: true

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 4

        RowLayout {
            spacing: 8
            Text {
                text: "PERSONAL FINANCE"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.8
                color: root.accentColor
            }
            Rectangle {
                objectName: "nexusFinanceCurrencyBadge"
                radius: 4
                color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16)
                border.width: 1
                border.color: root.accentColor
                implicitWidth: finCurTxt.implicitWidth + 10
                implicitHeight: 18
                Text {
                    id: finCurTxt
                    anchors.centerIn: parent
                    text: financeCustomView.currencyStr
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    color: root.accentColor
                }
            }
        }

        Text {
            objectName: "nexusFinanceTitleLabel"
            Layout.fillWidth: true
            text: String(root.doc?.title || "Financial Overview")
            font.pixelSize: 22
            font.weight: Font.Bold
            color: root.textStrong
            elide: Text.ElideRight
        }

        Text {
            Layout.fillWidth: true
            text: String(root.fSummary.subtitle || "Balance trajectory · cash flow · category breakdown · ledger")
            font.pixelSize: 12
            color: root.textSecondary
            elide: Text.ElideRight
        }
    }

    // Range Switcher (`Weekly`, `Monthly`, `Quarterly`, `Yearly`)
    Rectangle {
        objectName: "nexusFinanceRangeGroup"
        Layout.alignment: Qt.AlignTop
        implicitWidth: finRangeRow.implicitWidth + 8
        implicitHeight: 32
        radius: 7
        color: root.cardDeepBg
        border.width: 1
        border.color: root.borderSubtle

        RowLayout {
            id: finRangeRow
            anchors.centerIn: parent
            spacing: 4

            Repeater {
                model: [
                    { "id": "weekly", "label": "Weekly" },
                    { "id": "monthly", "label": "Monthly" },
                    { "id": "quarterly", "label": "Quarterly" },
                    { "id": "yearly", "label": "Yearly" }
                ]
                delegate: Rectangle {
                    required property var modelData
                    objectName: "nexusFinanceRangeBtn_" + modelData.id
                    readonly property bool active: root.financeActiveRange === modelData.id
                    implicitWidth: rangeBtnTxt.implicitWidth + 14
                    implicitHeight: 24
                    radius: 5
                    color: active ? root.accentColor : (rangeBtnMouse.containsMouse ? root.cardHoverBg : "transparent")
                    Text {
                        id: rangeBtnTxt
                        anchors.centerIn: parent
                        text: modelData.label
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 10
                        font.weight: active ? Font.Bold : Font.Medium
                        color: active ? root.onAccentColor : root.textSecondary
                    }
                    MouseArea {
                        id: rangeBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.financeActiveRange = modelData.id;
                            if (root.service)
                                root.service.updateNoteFrontmatter({ "period": modelData.label });
                        }
                    }
                }
            }
        }
    }
}

// ── 6.2 4 KPI Cards (`cv-finance-kpi-grid`) ──
GridLayout {
    columns: width < 600 ? 2 : 4
    columnSpacing: 10
    rowSpacing: 10
    objectName: "nexusFinanceKpiGrid"
    Layout.fillWidth: true

    Repeater {
        model: [
            {
                "label": "CLOSING BALANCE",
                "value": financeCustomView.closingBalanceVal.toLocaleString() + " " + financeCustomView.currencyStr,
                "sub": "Net " + (financeCustomView.netCashflowVal >= 0 ? "+" : "") + financeCustomView.netCashflowVal.toLocaleString(),
                "color": root.textStrong
            },
            {
                "label": "INCOME",
                "value": financeCustomView.totalIncomeVal.toLocaleString() + " " + financeCustomView.currencyStr,
                "sub": root.financeActiveRange.toUpperCase() + " INFLOW",
                "color": financeCustomView.incomeColor
            },
            {
                "label": "EXPENSES",
                "value": financeCustomView.totalExpenseVal.toLocaleString() + " " + financeCustomView.currencyStr,
                "sub": String(financeCustomView.activeTransactions.length) + " transactions",
                "color": financeCustomView.expenseColor
            },
            {
                "label": "SAVINGS RATE",
                "value": String(financeCustomView.savingsRatePct) + "%",
                "sub": financeCustomView.savingsRatePct >= 20 ? "On target (≥20%)" : "Below 20% target",
                "color": root.accentColor
            }
        ]
        delegate: Rectangle {
            required property var modelData
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            implicitHeight: 68
            radius: 8
            color: root.cardDeepBg
            border.width: 1
            border.color: root.borderSubtle

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 2
                Text {
                    text: modelData.label
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    font.letterSpacing: 1.2
                    color: root.textMuted
                }
                Text {
                    Layout.fillWidth: true
                    text: modelData.value
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: modelData.color
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: modelData.sub
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 9
                    color: root.textSecondary
                    elide: Text.ElideRight
                }
            }
        }
    }
}

// ── 6.3 Balance Movement Area+Line Chart (`cv-finance-chart-panel`) ──
Rectangle {
    Layout.fillWidth: true
    implicitHeight: 196
    radius: 8
    color: root.cardDeepBg
    border.width: 1
    border.color: root.borderSubtle

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                spacing: 1
                Text {
                    text: "REPORT"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: root.accentColor
                }
                Text {
                    text: "Balance movement"
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: root.textStrong
                }
            }
            Item { Layout.fillWidth: true }
            Text {
                text: "Delta " + (financeCustomView.netCashflowVal >= 0 ? "+" : "") + financeCustomView.netCashflowVal.toLocaleString() + " " + financeCustomView.currencyStr
                font.family: Appearance.font.family.monospace
                font.pixelSize: 11
                font.weight: Font.DemiBold
                color: financeCustomView.netCashflowVal >= 0 ? financeCustomView.incomeColor : financeCustomView.expenseColor
            }
        }

        Canvas {
            id: finBalanceCanvas
            objectName: "nexusFinanceBalanceCanvas"
            Layout.fillWidth: true
            Layout.fillHeight: true
            readonly property string _themeSig: root.themeSignature
            readonly property var txList: financeCustomView.activeTransactions
            on_ThemeSigChanged: if (visible) requestPaint()
            onTxListChanged: if (visible) requestPaint()
            onWidthChanged: if (visible) requestPaint()
            onHeightChanged: if (visible) requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const w = width;
                const h = height;
                if (w <= 10 || h <= 10)
                    return;

                // Subtle horizontal grid lines
                ctx.strokeStyle = Qt.rgba(root.borderSubtle.r, root.borderSubtle.g, root.borderSubtle.b, 0.45);
                ctx.lineWidth = 1;
                for (let g = 0; g < 4; ++g) {
                    const gy = 10 + ((h - 24) * g) / 3;
                    ctx.beginPath();
                    ctx.moveTo(8, gy);
                    ctx.lineTo(w - 8, gy);
                    ctx.stroke();
                }

                // Compute cumulative balance points from transactions (oldest to newest)
                const rawTxs = (txList ?? []).slice().reverse();
                const pts = [];
                let running = financeCustomView.accountsBalanceVal;
                pts.push(running);
                for (let i = 0; i < rawTxs.length; ++i) {
                    const tx = rawTxs[i];
                    const amt = Number(tx?.amount ?? 0);
                    const isInc = String(tx?.type ?? "").toLowerCase() === "income";
                    running += isInc ? amt : -amt;
                    pts.push(running);
                }
                if (pts.length < 2) {
                    pts.push(running + financeCustomView.netCashflowVal);
                }

                let minV = pts[0];
                let maxV = pts[0];
                for (let i = 1; i < pts.length; ++i) {
                    if (pts[i] < minV) minV = pts[i];
                    if (pts[i] > maxV) maxV = pts[i];
                }
                const span = Math.max(1, maxV - minV);
                const padX = 14;
                const padY = 14;
                const plotW = Math.max(1, w - padX * 2);
                const plotH = Math.max(1, h - padY * 2);

                const coords = [];
                for (let i = 0; i < pts.length; ++i) {
                    const cx = padX + (plotW * i) / Math.max(1, pts.length - 1);
                    const cy = padY + plotH * (1 - (pts[i] - minV) / span);
                    coords.push({ "x": cx, "y": cy });
                }

                // Area fill
                const grad = ctx.createLinearGradient(0, padY, 0, h - padY);
                grad.addColorStop(0.0, Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.34));
                grad.addColorStop(1.0, Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.02));
                ctx.fillStyle = grad;
                ctx.beginPath();
                ctx.moveTo(coords[0].x, h - padY);
                for (let i = 0; i < coords.length; ++i)
                    ctx.lineTo(coords[i].x, coords[i].y);
                ctx.lineTo(coords[coords.length - 1].x, h - padY);
                ctx.closePath();
                ctx.fill();

                // Line stroke
                ctx.strokeStyle = root.accentColor;
                ctx.lineWidth = 2.2;
                ctx.beginPath();
                for (let i = 0; i < coords.length; ++i) {
                    if (i === 0) ctx.moveTo(coords[i].x, coords[i].y);
                    else ctx.lineTo(coords[i].x, coords[i].y);
                }
                ctx.stroke();

                // Point markers
                ctx.fillStyle = root.textStrong;
                for (let i = 0; i < coords.length; ++i) {
                    ctx.beginPath();
                    ctx.arc(coords[i].x, coords[i].y, 3, 0, Math.PI * 2);
                    ctx.fill();
                }
            }
        }
    }
}

// ── 6.4 2-Column Analysis Grid (`Cash flow` & `Expense categories`) ──
GridLayout {
    columns: width < 600 ? 1 : 2
    columnSpacing: 12
    rowSpacing: 12
    Layout.fillWidth: true

    // Left: Cash Flow (Income vs Expense Comparison)
    Rectangle {
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.alignment: Qt.AlignTop
        implicitHeight: Math.max(170, finCashflowCol.implicitHeight + 24)
        radius: 8
        color: root.cardDeepBg
        border.width: 1
        border.color: root.borderSubtle

        ColumnLayout {
            id: finCashflowCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 8

            Text {
                text: "ANALYSIS · CASH FLOW"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 9
                font.weight: Font.Bold
                font.letterSpacing: 1.4
                color: root.accentColor
            }
            Text {
                text: "Income vs Expenses"
                font.pixelSize: 14
                font.weight: Font.Bold
                color: root.textStrong
            }

            Repeater {
                model: [
                    {
                        "label": "Income",
                        "amount": financeCustomView.totalIncomeVal,
                        "ratio": financeCustomView.totalIncomeVal / Math.max(1, Math.max(financeCustomView.totalIncomeVal, financeCustomView.totalExpenseVal)),
                        "color": financeCustomView.incomeColor
                    },
                    {
                        "label": "Expenses",
                        "amount": financeCustomView.totalExpenseVal,
                        "ratio": financeCustomView.totalExpenseVal / Math.max(1, Math.max(financeCustomView.totalIncomeVal, financeCustomView.totalExpenseVal)),
                        "color": financeCustomView.expenseColor
                    }
                ]
                delegate: ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 4
                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: modelData.label; font.family: Appearance.font.family.monospace; font.pixelSize: 11; color: root.textPrimary }
                        Item { Layout.fillWidth: true }
                        Text { text: Number(modelData.amount).toLocaleString() + " " + financeCustomView.currencyStr; font.family: Appearance.font.family.monospace; font.pixelSize: 11; font.weight: Font.Bold; color: modelData.color }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 8
                        radius: 4
                        color: root.cardRaisedBg
                        Rectangle {
                            width: parent.width * Math.max(0.04, Math.min(1, Number(modelData.ratio || 0)))
                            height: parent.height
                            radius: 4
                            color: modelData.color
                        }
                    }
                }
            }
        }
    }

    // Right: Expense Categories Breakdown
    Rectangle {
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.alignment: Qt.AlignTop
        implicitHeight: Math.max(170, finCatCol.implicitHeight + 24)
        radius: 8
        color: root.cardDeepBg
        border.width: 1
        border.color: root.borderSubtle

        ColumnLayout {
            id: finCatCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 8

            Text {
                text: "ANALYSIS · BREAKDOWN"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 9
                font.weight: Font.Bold
                font.letterSpacing: 1.4
                color: root.accentColor
            }
            Text {
                text: "Expense categories"
                font.pixelSize: 14
                font.weight: Font.Bold
                color: root.textStrong
            }

            Repeater {
                model: financeCustomView.activeCategories.slice(0, 6)
                delegate: ColumnLayout {
                    required property var modelData
                    objectName: "nexusFinanceCategoryRow_" + String(modelData.category || "General")
                    Layout.fillWidth: true
                    spacing: 3
                    readonly property real catAmt: Number(modelData.amount ?? 0)
                    readonly property int catPct: financeCustomView.totalExpenseVal > 0
                        ? Math.round((catAmt / financeCustomView.totalExpenseVal) * 100)
                        : 0
                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: String(modelData.category || "General")
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 11
                            color: root.textPrimary
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: catAmt.toLocaleString() + " (" + String(catPct) + "%)"
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 10
                            color: root.accentColor
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 6
                        radius: 3
                        color: root.cardRaisedBg
                        Rectangle {
                            width: parent.width * Math.max(0.04, Math.min(1, catPct / 100.0))
                            height: parent.height
                            radius: 3
                            color: root.accentColor
                        }
                    }
                }
            }

            Text {
                visible: financeCustomView.activeCategories.length === 0
                text: "No categorized expenses recorded yet."
                font.pixelSize: 11
                font.italic: true
                color: root.textMuted
            }
        }
    }
}

// ── 6.5 Transactions Ledger Table (`cv-finance-ledger-panel`) ──
Rectangle {
    objectName: "nexusFinanceLedgerCard"
    Layout.fillWidth: true
    implicitHeight: finLedgerCol.implicitHeight + 24
    radius: 8
    color: root.cardDeepBg
    border.width: 1
    border.color: root.borderSubtle

    ColumnLayout {
        id: finLedgerCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                spacing: 1
                Text {
                    text: "LEDGER"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: root.accentColor
                }
                Text {
                    text: "Transactions"
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: root.textStrong
                }
            }
            Item { Layout.fillWidth: true }
            Rectangle {
                radius: 4
                color: root.cardRaisedBg
                implicitWidth: txCountLbl.implicitWidth + 12
                implicitHeight: 20
                Text {
                    id: txCountLbl
                    objectName: "nexusFinanceTxCountLabel"
                    anchors.centerIn: parent
                    text: String(financeCustomView.activeTransactions.length) + " entries"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 10
                    color: root.textSecondary
                }
            }
        }

        Flickable {
            id: financeLedgerScroll
            objectName: "nexusFinanceLedgerScroll"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: financeLedgerTable.implicitHeight
            contentWidth: Math.max(width, 650)
            contentHeight: financeLedgerTable.implicitHeight
            flickableDirection: Flickable.HorizontalFlick
            clip: true
            ScrollBar.horizontal: ScrollBar {}
            ColumnLayout {
                id: financeLedgerTable
                width: financeLedgerScroll.contentWidth
                spacing: 8
        // Table Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Text { Layout.preferredWidth: 90; text: "DATE"; font.family: Appearance.font.family.monospace; font.pixelSize: 9; font.weight: Font.Bold; color: root.textMuted }
            Text { Layout.fillWidth: true; text: "DESCRIPTION"; font.family: Appearance.font.family.monospace; font.pixelSize: 9; font.weight: Font.Bold; color: root.textMuted }
            Text { Layout.preferredWidth: 110; text: "CATEGORY"; font.family: Appearance.font.family.monospace; font.pixelSize: 9; font.weight: Font.Bold; color: root.textMuted }
            Text { Layout.preferredWidth: 70; text: "TYPE"; font.family: Appearance.font.family.monospace; font.pixelSize: 9; font.weight: Font.Bold; color: root.textMuted }
            Text { objectName: "nexusFinanceLedgerAmountHeader"; Layout.preferredWidth: 110; horizontalAlignment: Text.AlignRight; text: "AMOUNT"; font.family: Appearance.font.family.monospace; font.pixelSize: 9; font.weight: Font.Bold; color: root.textMuted }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.borderSubtle }

        Repeater {
            model: financeCustomView.activeTransactions.slice(0, root.financeVisibleTransactionCount)
            delegate: Rectangle {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 28
                radius: 5
                color: txRowMouse.containsMouse ? root.cardHoverBg : "transparent"

                readonly property bool isIncome: String(modelData.type ?? "").toLowerCase() === "income"

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 4
                    anchors.rightMargin: 4
                    spacing: 8
                    Text {
                        Layout.preferredWidth: 90
                        text: String(modelData.date || "—")
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 11
                        color: root.textSecondary
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: String(modelData.title || modelData.merchant || "Transaction")
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: root.textPrimary
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.preferredWidth: 110
                        text: String(modelData.category || "General")
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 11
                        color: root.textSecondary
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.preferredWidth: 70
                        text: isIncome ? "Income" : "Expense"
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 10
                        color: isIncome ? financeCustomView.incomeColor : financeCustomView.expenseColor
                    }
                    Text {
                        Layout.preferredWidth: 110
                        horizontalAlignment: Text.AlignRight
                        text: (isIncome ? "+" : "-") + Number(modelData.amount ?? 0).toLocaleString()
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: isIncome ? financeCustomView.incomeColor : financeCustomView.expenseColor
                    }
                }

                MouseArea {
                    id: txRowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: String(modelData.relPath ?? "").length > 0
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        if (root.service && modelData.relPath)
                            root.service.openFile(String(modelData.relPath), true);
                    }
                }
            }
        }
            }
        }

        Rectangle {
            objectName: "nexusFinanceShowMoreTransactions"
            Layout.fillWidth: true
            implicitHeight: 32
            visible: financeCustomView.activeTransactions.length > root.financeVisibleTransactionCount
            radius: 5
            color: moreTransactionsMouse.containsMouse ? root.cardHoverBg : root.cardDeepBg
            border.width: 1
            border.color: root.borderSubtle
            Text {
                anchors.centerIn: parent
                text: "Show " + Math.min(12, financeCustomView.activeTransactions.length - root.financeVisibleTransactionCount) + " more transactions"
                font.pixelSize: 11
                color: root.textPrimary
            }
            MouseArea {
                id: moreTransactionsMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.financeVisibleTransactionCount += 12
            }
        }
    }
}

// ── 6.6 Financial Notes (`cv-finance-notes-panel` with Click-to-Edit Rich Markdown) ──
Rectangle {
    objectName: "nexusFinanceNotesCard"
    Layout.fillWidth: true
    implicitHeight: Math.max(180, finNotesCol.implicitHeight + 24)
    radius: 8
    color: root.cardDeepBg
    border.width: 1
    border.color: root.editingNoteBody ? root.accentColor : root.borderSubtle

    ColumnLayout {
        id: finNotesCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 8

        GridLayout {
    columns: width < 360 ? 1 : 3
    columnSpacing: 6
    rowSpacing: 6
            Layout.fillWidth: true
            ColumnLayout {
                spacing: 1
                Text {
                    text: "REVIEW"
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: root.accentColor
                }
                Text {
                    text: "Financial notes"
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: root.textStrong
                }
            }
            Item { Layout.fillWidth: true }
            Text {
                text: root.editingNoteBody ? "Editing · Esc to finish" : "Click to edit · Markdown supported"
                font.family: Appearance.font.family.monospace
                font.pixelSize: 10
                color: root.editingNoteBody ? root.accentColor : root.textMuted
            }
        }

        Item {
            id: financeBodyReadingArea
            objectName: "nexusFinanceBodyReadingArea"
            visible: !root.editingNoteBody
            Layout.fillWidth: true
            implicitHeight: Math.max(44, finNotesTxt.implicitHeight + 10)

            Text {
                id: finNotesTxt
                objectName: "nexusFinanceNotesReadingText"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                readonly property string rawNotes: String(root.fSummary.notesText || root.cleanNoteBodyMarkdown || "").trim()
                text: {
                    const _sig = root.themeSignature;
                    if (rawNotes.length === 0)
                        return "<span style='color:" + String(root.textMuted) + ";'><i>Click to add monthly financial review notes, budget reflections, or goals...</i></span>";
                    const nHtml = String(root.fSummary.notesRichHtml ?? "").trim();
                    if (nHtml.length > 0 && !/(^|>|\n)\s*#{1,6}\s+/m.test(nHtml) && !/\[\[/.test(nHtml))
                        return root.themeRichHtml(nHtml);
                    return root.renderMarkdownBlocksHtml(rawNotes);
                }
                textFormat: Text.RichText
                font.pixelSize: 13
                color: root.textPrimary
                wrapMode: Text.Wrap
                onLinkActivated: link => {
                    if (root.service && link.startsWith("wikilink:"))
                        root.service.followWikilink(root._decodeWikilinkHref(link));
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.IBeamCursor
                onClicked: {
                    financeBodyEditor.text = root.service ? root.service.getNoteBodyMarkdown() : "";
                    root.editingNoteBody = true;
                }
            }
        }

        ColumnLayout {
            visible: root.editingNoteBody && root.noteKind === "finance"
            Layout.fillWidth: true
            spacing: 6

            TextArea {
                id: financeBodyEditor
                objectName: "nexusFinanceBodyEditor"
                Layout.fillWidth: true
                Layout.minimumHeight: 160
                placeholderText: "Write your financial review notes & markdown tables..."
                placeholderTextColor: root.textMuted
                font.pixelSize: 12
                color: root.textPrimary
                wrapMode: TextEdit.Wrap
                inputMethodHints: Qt.ImhMultiLine
                background: Rectangle { radius: 6; color: root.cardBg; border.width: 1; border.color: root.accentColor }
                Component.onCompleted: text = root.service ? root.service.getNoteBodyMarkdown() : ""
                onVisibleChanged: {
                    if (visible) {
                        text = root.service ? root.service.getNoteBodyMarkdown() : "";
                        Qt.callLater(() => { if (financeBodyEditor.visible) financeBodyEditor.forceActiveFocus(); });
                    } else if (inputMethodComposing) {
                        Qt.inputMethod.commit();
                    }
                }
                Keys.onEscapePressed: event => {
                    if (inputMethodComposing) {
                        event.accepted = false;
                        return;
                    }
                    Qt.inputMethod.commit();
                    if (root.service)
                        root.service.saveNoteBodyMarkdown(financeBodyEditor.text);
                    financeBodyEditor.focus = false;
                    root.editingNoteBody = false;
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
                            root.service.saveNoteBodyMarkdown(financeBodyEditor.text);
                        financeBodyEditor.focus = false;
                        root.editingNoteBody = false;
                        root.restoreWorkspaceFocus();
                        event.accepted = true;
                        return;
                    }
                    root.forwardWorkspaceShortcut(event, financeBodyEditor);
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
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.editingNoteBody = false;
                            if (root.workspace && typeof root.workspace.focusPrimarySurface === "function")
                                Qt.callLater(root.workspace.focusPrimarySurface);
                        }
                    }
                }
                Rectangle {
                    objectName: "nexusFinanceBodySaveButton"
                    radius: 5
                    color: root.accentColor
                    implicitWidth: 56
                    implicitHeight: 24
                    Text { anchors.centerIn: parent; text: "Save"; font.pixelSize: 10; font.weight: Font.Bold; color: root.onAccentColor }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.service)
                                root.service.saveNoteBodyMarkdown(financeBodyEditor.text);
                            root.editingNoteBody = false;
                            if (root.workspace && typeof root.workspace.focusPrimarySurface === "function")
                                Qt.callLater(root.workspace.focusPrimarySurface);
                        }
                    }
                }
            }
        }
    }
}
}
}
