pragma ComponentBehavior: Bound

import QtQuick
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
    property int _frameIdx: 5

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
            }
            if (exEntry.femaleSheet && archEntry.femaleSheet && exEntry.femaleSheet !== archEntry.femaleSheet) {
                merged.femaleAtlasGrid = Array.isArray(exEntry.femaleAtlasGrid) ? exEntry.femaleAtlasGrid : undefined
                merged.femaleRowOffset = (exEntry.femaleRowOffset !== undefined) ? exEntry.femaleRowOffset : 0
            }
            return merged
        }
        return exEntry || archEntry
    }

    readonly property bool _useFemaleSheet: root._normalizedGender === "female"
        && Boolean(root._activeEntry && typeof root._activeEntry.femaleSheet === "string" && root._activeEntry.femaleSheet.length > 0)
    readonly property string _sheetRel: !root._activeEntry
        ? ""
        : (root._useFemaleSheet ? String(root._activeEntry.femaleSheet) : String(root._activeEntry.sheet || ""))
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
        ? Math.max(60, Number(root._activeEntry.frameMs) || 115)
        : 115
    readonly property int _previewFrameIdx: {
        const idx = Number(root._activeEntry?.previewIdx ?? 5)
        return Number.isFinite(idx) ? Math.max(0, Math.min(root._frames - 1, Math.round(idx))) : Math.min(5, root._frames - 1)
    }
    readonly property int _activeFrameIdx: root.playing
        ? ((root._frameIdx % root._frames) + root._frames) % root._frames
        : root._previewFrameIdx
    readonly property int _col: root._activeFrameIdx % root._sheetCols
    readonly property int _row: root._atlasRowOffset + Math.floor(root._activeFrameIdx / root._sheetCols)
    readonly property bool hasSheet: root._sheetUrl.length > 0 && thumbImg.status === Image.Ready

    readonly property var _tileRect: {
        const w = Math.max(1, root.width)
        const h = Math.max(1, root.height)
        const aspect = root._tileW / Math.max(1, root._tileH)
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

    onPlayingChanged: {
        if (!playing)
            root._frameIdx = root._previewFrameIdx
    }
    on_ActiveEntryChanged: root._frameIdx = root._previewFrameIdx

    Timer {
        id: playTimer
        interval: root._frameMs
        repeat: true
        running: root.visible && root.playing && root.hasSheet && root._frames > 1
        onTriggered: root._frameIdx = (root._frameIdx + 1) % root._frames
    }

    Item {
        id: tileClip
        x: root._tileRect.x
        y: root._tileRect.y
        width: root._tileRect.w
        height: root._tileRect.h
        clip: true
        visible: root._sheetUrl.length > 0 && thumbImg.status === Image.Ready

        Image {
            id: thumbImg
            x: -root._col * tileClip.width
            y: -root._row * tileClip.height
            width: tileClip.width * root._atlasCols
            height: tileClip.height * root._atlasRows
            source: root._sheetUrl
            asynchronous: true
            cache: true
            smooth: true
            mipmap: true
            sourceSize: Qt.size(
                Math.min(1536, Math.round(root._atlasCols * root._tileW / (root.cropFill ? 4 : 2))),
                Math.min(1800, Math.round(root._atlasRows * root._tileH / (root.cropFill ? 4 : 2)))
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
