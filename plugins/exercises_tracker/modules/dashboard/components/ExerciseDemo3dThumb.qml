pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import qs
import qs.modules.common
import qs.modules.common.widgets
import "ExerciseDemoEngine.js" as DemoEngine

Item {
    id: root
    clip: true

    property var manifest: null
    property var exerciseMeta: null
    property string gender: "male"
    property bool playing: false
    property bool cropFill: false
    property color fallbackIconColor: Appearance.colors.colPrimary
    property int fallbackIconSize: 16
    property int loadDelayMs: 0
    property int _frameIdx: 5
    property bool _loadReady: loadDelayMs <= 0
    property bool _componentReady: false

    readonly property bool _ancestorsVisible: {
        let p = root.parent
        for (let i = 0; i < 16 && p; ++i) {
            if (p.visible === false)
                return false
            p = p.parent
        }
        return true
    }
    readonly property bool _effectivelyVisible: root.visible
        && root.width > 0
        && root.height > 0
        && (root.Window.window?.visible ?? true)
        && root._ancestorsVisible
    readonly property real _thumbDecodeScale: Math.max(root.width, root.height) <= 44
        ? 0.065
        : (root.cropFill ? 0.16 : 0.28)
    readonly property string _normalizedGender: String(root.gender || "").trim().toLowerCase() === "female" ? "female" : "male"
    readonly property string resolvedArchetypeKey: {
        const meta = root.exerciseMeta
        if (meta && typeof meta === "object" && Object.keys(meta).length > 0)
            return DemoEngine.resolveArchetypeKey(meta)
        return "squat"
    }

    readonly property var _activeEntry: {
        const mf = root.manifest
        if (!mf || typeof mf !== "object")
            return null
        const meta = root.exerciseMeta
        let exEntry = null
        if (meta && typeof meta === "object") {
            const explicitId = String(meta.id || meta.slug || "").trim()
            if (explicitId.length > 0 && mf.exercises && typeof mf.exercises[explicitId] === "object")
                exEntry = mf.exercises[explicitId]
        }
        let archEntry = null
        if (mf.archetypes && typeof mf.archetypes === "object") {
            const archKey = (exEntry && typeof exEntry.archetype === "string" && exEntry.archetype.length > 0)
                ? exEntry.archetype
                : root.resolvedArchetypeKey
            archEntry = (archKey && typeof mf.archetypes[archKey] === "object")
                ? mf.archetypes[archKey]
                : (mf.archetypes["squat"] || null)
        }
        if (!exEntry && !archEntry)
            return null
        if (exEntry && archEntry && exEntry !== archEntry) {
            const sameMaleSheet = !exEntry.sheet || exEntry.sheet === archEntry.sheet
            const merged = Object.assign({}, archEntry, exEntry)
            if (!sameMaleSheet) {
                merged.atlasGrid = Array.isArray(exEntry.atlasGrid) ? exEntry.atlasGrid : undefined
                merged.rowOffset = (exEntry.rowOffset !== undefined) ? exEntry.rowOffset : 0
                if (exEntry.thumbSlot === undefined) {
                    merged.thumbSheet = ""
                    merged.thumbSlot = undefined
                } else if (exEntry.thumbSheet === undefined) {
                    merged.thumbSheet = ""
                }
            }
            if (exEntry.femaleSheet && archEntry.femaleSheet && exEntry.femaleSheet !== archEntry.femaleSheet) {
                merged.femaleAtlasGrid = Array.isArray(exEntry.femaleAtlasGrid) ? exEntry.femaleAtlasGrid : undefined
                merged.femaleRowOffset = (exEntry.femaleRowOffset !== undefined) ? exEntry.femaleRowOffset : 0
                if (exEntry.femaleThumbSheet === undefined)
                    merged.femaleThumbSheet = ""
            }
            return merged
        }
        return exEntry || archEntry
    }

    readonly property bool _useFemaleSheet: root._normalizedGender === "female"
        && Boolean(root._activeEntry && typeof root._activeEntry.femaleSheet === "string" && root._activeEntry.femaleSheet.length > 0)
    readonly property string _thumbSheetRel: {
        const e = root._activeEntry
        const mf = root.manifest
        if (!e)
            return ""
        if (root._normalizedGender === "female") {
            const hasExplicitF = e.femaleThumbSheet !== undefined
            const fRel = hasExplicitF
                ? String(e.femaleThumbSheet || "")
                : String(mf?.femaleThumbSheet || "")
            if (fRel.length > 0)
                return fRel
            if (typeof e.femaleSheet === "string" && e.femaleSheet.length > 0)
                return ""
        }
        const hasExplicitM = e.thumbSheet !== undefined
        return hasExplicitM
            ? String(e.thumbSheet || "")
            : String(mf?.thumbSheet || "")
    }
    readonly property var _thumbGridArr: {
        const e = root._activeEntry
        const mf = root.manifest
        if (Array.isArray(e?.thumbGrid) && e.thumbGrid.length >= 2)
            return e.thumbGrid
        if (Array.isArray(mf?.thumbGrid) && mf.thumbGrid.length >= 2)
            return mf.thumbGrid
        return null
    }
    readonly property int _thumbCols: (Array.isArray(root._thumbGridArr) && root._thumbGridArr.length >= 2)
        ? Math.max(1, Number(root._thumbGridArr[0]) || 16)
        : 0
    readonly property int _thumbRows: (Array.isArray(root._thumbGridArr) && root._thumbGridArr.length >= 2)
        ? Math.max(1, Number(root._thumbGridArr[1]) || 10)
        : 0
    readonly property int _thumbSlot: {
        const raw = root._activeEntry?.thumbSlot
        if (raw === undefined || raw === null)
            return -1
        const idx = Number(raw)
        return Number.isFinite(idx) && idx >= 0 ? Math.floor(idx) : -1
    }
    readonly property int _thumbTileW: {
        const ts = root._activeEntry?.thumbTileSize || root.manifest?.thumbTileSize
        return (Array.isArray(ts) && ts.length >= 2) ? Math.max(1, Number(ts[0]) || 64) : 64
    }
    readonly property int _thumbTileH: {
        const ts = root._activeEntry?.thumbTileSize || root.manifest?.thumbTileSize
        return (Array.isArray(ts) && ts.length >= 2) ? Math.max(1, Number(ts[1]) || 50) : 50
    }
    readonly property bool _useThumbSheet: !root.playing
        && Math.max(root.width, root.height) > 0
        && Math.max(root.width, root.height) <= 64
        && root._thumbSheetRel.length > 0
        && root._thumbCols > 0
        && root._thumbRows > 0
        && root._thumbSlot >= 0
        && root._thumbSlot < (root._thumbCols * root._thumbRows)

    readonly property string _atlasSheetRel: !root._activeEntry
        ? ""
        : (root._useFemaleSheet ? String(root._activeEntry.femaleSheet) : String(root._activeEntry.sheet || ""))
    readonly property string _sheetRel: root._useThumbSheet ? root._thumbSheetRel : root._atlasSheetRel
    readonly property string _sheetUrl: root._sheetRel.length > 0
        ? String(Qt.resolvedUrl("demo3d/" + root._sheetRel))
        : ""

    readonly property var _gridArr: (root._useFemaleSheet && Array.isArray(root._activeEntry?.femaleGrid) && root._activeEntry.femaleGrid.length >= 2)
        ? root._activeEntry.femaleGrid
        : root._activeEntry?.grid
    readonly property var _atlasGridArr: {
        const e = root._activeEntry
        if (root._useFemaleSheet && Array.isArray(e?.femaleAtlasGrid) && e.femaleAtlasGrid.length >= 2)
            return e.femaleAtlasGrid
        if (Array.isArray(e?.atlasGrid) && e.atlasGrid.length >= 2)
            return e.atlasGrid
        return root._gridArr
    }
    readonly property int _sheetCols: (Array.isArray(root._gridArr) && root._gridArr.length >= 2)
        ? Math.max(1, Number(root._gridArr[0]) || 4)
        : 4
    readonly property int _sheetRows: (Array.isArray(root._gridArr) && root._gridArr.length >= 2)
        ? Math.max(1, Number(root._gridArr[1]) || 3)
        : 3
    readonly property int _atlasCols: (Array.isArray(root._atlasGridArr) && root._atlasGridArr.length >= 2)
        ? Math.max(root._sheetCols, Number(root._atlasGridArr[0]) || root._sheetCols)
        : root._sheetCols
    readonly property int _atlasRows: (Array.isArray(root._atlasGridArr) && root._atlasGridArr.length >= 2)
        ? Math.max(root._sheetRows, Number(root._atlasGridArr[1]) || root._sheetRows)
        : root._sheetRows
    readonly property int _atlasRowOffset: {
        if (!root._activeEntry)
            return 0
        if (root._useFemaleSheet) {
            const fo = Number(root._activeEntry.femaleRowOffset ?? 0) || 0
            return Math.max(0, Math.min(root._atlasRows - root._sheetRows, fo))
        }
        const mo = Number(root._activeEntry.rowOffset ?? 0) || 0
        return Math.max(0, Math.min(root._atlasRows - root._sheetRows, mo))
    }
    readonly property int _tileW: (Array.isArray(root._activeEntry?.tileSize) && root._activeEntry.tileSize.length >= 2)
        ? Math.max(1, Number(root._activeEntry.tileSize[0]) || 768)
        : 768
    readonly property int _tileH: (Array.isArray(root._activeEntry?.tileSize) && root._activeEntry.tileSize.length >= 2)
        ? Math.max(1, Number(root._activeEntry.tileSize[1]) || 600)
        : 600
    readonly property int _frames: root._activeEntry
        ? Math.max(1, Number(root._activeEntry.frames) || (root._sheetCols * root._sheetRows))
        : 12
    readonly property int _frameMs: root._activeEntry
        ? Math.max(32, Number(root._activeEntry.frameMs) || 58)
        : 58
    readonly property int _previewFrameIdx: {
        const idx = Number(root._activeEntry?.previewIdx ?? 5)
        return Number.isFinite(idx) ? Math.max(0, Math.min(root._frames - 1, Math.round(idx))) : Math.min(5, root._frames - 1)
    }
    readonly property int _activeFrameIdx: root.playing
        ? ((root._frameIdx % root._frames) + root._frames) % root._frames
        : root._previewFrameIdx
    readonly property int _col: root._activeFrameIdx % root._sheetCols
    readonly property int _row: root._atlasRowOffset + Math.floor(root._activeFrameIdx / root._sheetCols)
    readonly property int _renderCols: root._useThumbSheet ? root._thumbCols : root._atlasCols
    readonly property int _renderRows: root._useThumbSheet ? root._thumbRows : root._atlasRows
    readonly property int _renderCol: root._useThumbSheet ? (root._thumbSlot % root._thumbCols) : root._col
    readonly property int _renderRow: root._useThumbSheet ? Math.floor(root._thumbSlot / root._thumbCols) : root._row
    readonly property int _renderTileW: root._useThumbSheet ? root._thumbTileW : root._tileW
    readonly property int _renderTileH: root._useThumbSheet ? root._thumbTileH : root._tileH
    readonly property bool hasSheet: root._sheetUrl.length > 0 && thumbImg.status === Image.Ready

    readonly property var _tileRect: {
        const w = Math.max(1, root.width)
        const h = Math.max(1, root.height)
        const aspect = root._renderTileW / Math.max(1, root._renderTileH)
        let drawW = w
        let drawH = h
        if (root.cropFill) {
            drawH = Math.max(h, w / aspect)
            drawW = drawH * aspect
            if (drawW < w) {
                drawW = w
                drawH = drawW / aspect
            }
        } else {
            drawW = Math.min(w, h * aspect)
            drawH = drawW / aspect
            if (drawH > h) {
                drawH = h
                drawW = drawH * aspect
            }
        }
        return {
            x: (w - drawW) * 0.5,
            y: (h - drawH) * 0.5,
            w: drawW,
            h: drawH
        }
    }

    function _syncLoadDelay() {
        if (!root._componentReady)
            return
        if (root.loadDelayMs <= 0) {
            loadDelayTimer.stop()
            root._loadReady = true
            return
        }
        if (!root._effectivelyVisible || root._sheetUrl.length === 0) {
            loadDelayTimer.stop()
            root._loadReady = false
            return
        }
        if (root._loadReady && String(thumbImg.source) === root._sheetUrl) {
            loadDelayTimer.stop()
            return
        }
        root._loadReady = false
        loadDelayTimer.restart()
    }

    Component.onCompleted: {
        root._componentReady = true
        root._syncLoadDelay()
    }
    on_EffectivelyVisibleChanged: root._syncLoadDelay()
    on_SheetUrlChanged: root._syncLoadDelay()
    onLoadDelayMsChanged: root._syncLoadDelay()

    onPlayingChanged: {
        if (!playing)
            root._frameIdx = root._previewFrameIdx
    }
    on_ActiveEntryChanged: root._frameIdx = root._previewFrameIdx

    Timer {
        id: loadDelayTimer
        interval: Math.max(1, root.loadDelayMs)
        repeat: false
        onTriggered: {
            if (root._effectivelyVisible && root._sheetUrl.length > 0)
                root._loadReady = true
        }
    }

    Timer {
        id: playTimer
        interval: root._frameMs
        repeat: true
        running: root._effectivelyVisible
            && Appearance.animationsEnabled
            && !GlobalStates.screenLocked
            && root.playing
            && !root._useThumbSheet
            && root.hasSheet
            && root._frames > 1
        onTriggered: root._frameIdx = (root._frameIdx + 1) % root._frames
    }

    Item {
        id: tileClip
        x: root._tileRect.x
        y: root._tileRect.y
        width: root._tileRect.w
        height: root._tileRect.h
        clip: true
        visible: root._effectivelyVisible && root._sheetUrl.length > 0 && thumbImg.status === Image.Ready

        Image {
            id: thumbImg
            x: -root._renderCol * tileClip.width
            y: -root._renderRow * tileClip.height
            width: tileClip.width * root._renderCols
            height: tileClip.height * root._renderRows
            source: (root._effectivelyVisible && root._loadReady) ? root._sheetUrl : ""
            asynchronous: true
            cache: true
            smooth: true
            mipmap: false
            sourceSize: root._useThumbSheet
                ? Qt.size(root._thumbCols * root._thumbTileW, root._thumbRows * root._thumbTileH)
                : Qt.size(
                    Math.max(128, Math.round(root._atlasCols * root._tileW * root._thumbDecodeScale)),
                    Math.max(128, Math.round(root._atlasRows * root._tileH * root._thumbDecodeScale))
                )
        }
    }

    MaterialSymbol {
        anchors.centerIn: parent
        visible: !tileClip.visible
        text: "fitness_center"
        iconSize: root.fallbackIconSize
        color: root.fallbackIconColor
    }
}
