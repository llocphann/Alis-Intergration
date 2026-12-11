#!/usr/bin/env python3
"""Silent offscreen runtime check for Nexus Graph 4-mode expanded Vault Graph."""
from __future__ import annotations

import json
import os
from pathlib import Path
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from integration_test_host import resolve_host_root

HOST = Path(os.environ.get("ALIS_GRAPH_HOST", str(resolve_host_root(ROOT))))
sys.path.insert(0, str(HOST / "scripts"))
from native_test_session import private_wayland, run_qs

GRAPH = ROOT / "plugins/nexus/modules/nexus/NexusGraphCanvas.qml"

HARNESS_QML = """import QtQuick
import QtTest
import Quickshell

ShellRoot {
    Component.onCompleted: Quickshell.watchFiles = false

    QtObject {
        id: nexusObj
        property bool isOpen: true
        property var savedGraphPresets: []
        property var flatFiles: [
            { relPath: "notes/alpha.md", mtimeSecs: 1700000100 },
            { relPath: "notes/beta.md", mtimeSecs: 1700000400 },
            { relPath: "projects/gamma.md", mtimeSecs: 1700000900 },
            { relPath: "projects/delta.md", mtimeSecs: 1700001600 },
            { relPath: "journal/2026-01-01.md", mtimeSecs: 1700002500 },
            { relPath: "journal/2026-02-01.md", mtimeSecs: 1700003600 }
        ]
        function saveGraphPreset(preset) {
            const next = savedGraphPresets.slice()
            next.push(preset)
            savedGraphPresets = next
        }
        function deleteGraphPreset(idx) {
            const next = savedGraphPresets.slice()
            next.splice(idx, 1)
            savedGraphPresets = next
        }
    }

    QtObject {
        id: owner
        property var nexus: nexusObj
        property bool transitionSettled: true
        property bool surfaceActive: true
        property string themeSignature: "modes-test"
        property string _settledPrimary: "#22bb88"
        property string _settledOnLayer1: "#eeeeee"
        property string _settledSubtext: "#aaaaaa"
        property string _settledBorder: "#333333"
        property string _settledLayer1: "#111111"
    }

    FloatingWindow {
        id: win
        visible: true
        implicitWidth: 1000
        implicitHeight: 720
        color: "#111111"

        Loader {
            id: fullLoader
            x: 0; y: 0; width: 920; height: 620
            source: "__GRAPH_PATH__"
            onLoaded: {
                item.workspace = owner
                item.allow3D = true
                item.compact = false
                item.isLocal = false
                item.graphData = tc.sampleData()
            }
        }

        Loader {
            id: compactLoader
            x: 0; y: 0; width: 340; height: 420
            visible: false
            source: "__GRAPH_PATH__"
            onLoaded: {
                item.workspace = owner
                item.allow3D = true
                item.compact = true
                item.isLocal = false
                item.graphData = tc.sampleData()
            }
        }

        Loader {
            id: localLoader
            x: 0; y: 0; width: 700; height: 500
            visible: false
            source: "__GRAPH_PATH__"
            onLoaded: {
                item.workspace = owner
                item.allow3D = true
                item.compact = false
                item.isLocal = true
                item.currentPath = "notes/alpha.md"
                item.graphData = tc.sampleData()
            }
        }
    }

    TestCase {
        id: tc
        when: false
        optional: true

        function sampleData() {
            return {
                nodes: [
                    { id: "notes/alpha.md", relPath: "notes/alpha.md", title: "Alpha", x: 0.15, y: 0.25, clusterId: 0, folder: "notes", mtimeSecs: 1700000100 },
                    { id: "notes/beta.md", relPath: "notes/beta.md", title: "Beta", x: 0.35, y: 0.45, clusterId: 0, folder: "notes", mtimeSecs: 1700000400 },
                    { id: "projects/gamma.md", relPath: "projects/gamma.md", title: "Gamma", x: 0.65, y: 0.35, clusterId: 1, folder: "projects", mtimeSecs: 1700000900 },
                    { id: "projects/delta.md", relPath: "projects/delta.md", title: "Delta", x: 0.80, y: 0.60, clusterId: 1, folder: "projects", mtimeSecs: 1700001600 },
                    { id: "journal/2026-01-01.md", relPath: "journal/2026-01-01.md", title: "Jan", x: 0.45, y: 0.78, clusterId: 2, folder: "journal", mtimeSecs: 1700002500 },
                    { id: "journal/2026-02-01.md", relPath: "journal/2026-02-01.md", title: "Feb", x: 0.75, y: 0.82, clusterId: 2, folder: "journal", mtimeSecs: 1700003600 }
                ],
                edges: [
                    { source: "notes/alpha.md", target: "notes/beta.md" },
                    { source: "notes/beta.md", target: "projects/gamma.md" },
                    { source: "projects/gamma.md", target: "projects/delta.md" },
                    { source: "projects/gamma.md", target: "journal/2026-01-01.md" },
                    { source: "journal/2026-01-01.md", target: "journal/2026-02-01.md" }
                ],
                groups: [
                    { id: 0, label: "notes" },
                    { id: 1, label: "projects" },
                    { id: 2, label: "journal" }
                ]
            }
        }

        function syntheticVault(nCount, bursty) {
            const folders = ["01_Journal", "10_Projects", "20_Areas", "30_Resources", "40_Knowledge", "50_Archive"]
            const nodes = []
            const edges = []
            const baseTs = 1704067200 // 2024-01-01
            for (let i = 0; i < nCount; ++i) {
                const f = folders[i % folders.length]
                const frac = i / Math.max(1, nCount - 1)
                // Bursty vault clusters 75% of notes near the end to test anti-clump de-skewing
                const ts = bursty
                    ? Math.round(baseTs + (frac < 0.25 ? frac * 0.2 : (0.82 + (frac - 0.25) * 0.24)) * 365 * 86400)
                    : Math.round(baseTs + frac * 365 * 86400)
                const makeOrphan = (i > 0 && nCount > 100 && i % 11 === 0)
                nodes.push({
                    id: f + "/note_" + i + ".md",
                    relPath: f + "/note_" + i + ".md",
                    title: "Note " + i,
                    x: 0.1 + ((i * 37) % 80) / 100.0,
                    y: 0.1 + ((i * 53) % 80) / 100.0,
                    clusterId: makeOrphan ? -1 : (i % folders.length),
                    isOrphan: makeOrphan,
                    folder: f,
                    mtimeSecs: ts
                })
                if (i > 0 && !makeOrphan) {
                    const hub = Math.floor(i / 8) * 8
                    edges.push({ source: nodes[hub].id, target: nodes[i].id })
                    if (i % 3 === 0)
                        edges.push({ source: nodes[i - 1].id, target: nodes[i].id })
                }
            }
            return { nodes: nodes, edges: edges, groups: [] }
        }

        function findChild(item, name) {
            if (!item) return null
            if (item.objectName === name) return item
            const kids = item.children || []
            for (let i = 0; i < kids.length; ++i) {
                const found = findChild(kids[i], name)
                if (found) return found
            }
            return null
        }

        function hasText(item, needle) {
            if (!item) return false
            if (typeof item.text === "string" && item.text.indexOf(needle) !== -1)
                return true
            const kids = item.children || []
            for (let i = 0; i < kids.length; ++i) {
                if (hasText(kids[i], needle))
                    return true
            }
            return false
        }

        function check(cond, msg) {
            if (!cond)
                throw Error(msg)
        }

        function snapshot2D(g) {
            const arr = []
            for (let i = 0; i < g._active2DXBuf.length; ++i)
                arr.push(Number(g._active2DXBuf[i].toFixed(4)), Number(g._active2DYBuf[i].toFixed(4)))
            return JSON.stringify(arr)
        }

        function maybeCapture(item, filename) {
            const capDir = "__CAPTURE_DIR__"
            if (!capDir)
                return
            let done = false
            item.grabToImage(function(res) {
                res.saveToFile(capDir + "/" + filename)
                done = true
            })
            tryVerify(() => done, 4000)
        }

        function run() {
            try {
                tryCompare(fullLoader, "status", Loader.Ready, 5000)
                tryCompare(compactLoader, "status", Loader.Ready, 5000)
                tryCompare(localLoader, "status", Loader.Ready, 5000)

                const g = fullLoader.item
                const compactG = compactLoader.item
                const localG = localLoader.item
                compactLoader.visible = true
                localLoader.visible = true
                tryVerify(() => g.paintCount > 0 && compactG.paintCount > 0 && localG.paintCount > 0, 5000)
                compactLoader.visible = false
                localLoader.visible = false
                wait(60)

                // 1. Strict multiModeEnabled gating
                check(g.multiModeEnabled === true, "expanded vault graph must enable multiMode")
                check(compactG.multiModeEnabled === false, "compact sidebar graph must NOT enable multiMode")
                check(localG.multiModeEnabled === false, "local graph must NOT enable multiMode")

                const fullBar = findChild(g, "nexusGraphLayoutModeBar")
                const fullInsight = findChild(g, "nexusGraphInsightPill")
                const compactBar = findChild(compactG, "nexusGraphLayoutModeBar")
                const localBar = findChild(localG, "nexusGraphLayoutModeBar")
                check(fullBar && fullBar.visible === true, "expanded graph mode bar must be visible")
                check(fullInsight && fullInsight.visible === true, "expanded graph insight pill must be visible")
                check(compactBar && compactBar.visible === false, "compact graph mode bar must stay hidden")
                check(localBar && localBar.visible === false, "local graph mode bar must stay hidden")

                compactG.setLayoutMode("cortex")
                localG.setLayoutMode("timeline")
                check(compactG.layoutMode === "constellation", "compact graph must lock to constellation")
                check(localG.layoutMode === "constellation", "local graph must lock to constellation")

                // 2. Narrow bar label hiding (< 760px)
                check(fullBar.showLabels === true, "wide mode bar should show labels")
                fullLoader.width = 560
                wait(30)
                check(fullBar.showLabels === false && fullBar.visible === true, "medium width must show compact icons")
                fullLoader.width = 920
                wait(30)

                // 3. Clusters removed cleanly -> legacy "clusters" normalizes to "constellation"
                g.setLayoutMode("clusters")
                check(g.layoutMode === "constellation", "clusters must fall back to constellation, got " + g.layoutMode)
                const modeRow = fullBar.children[0]
                let pillCount = 0
                for (let ci = 0; ci < modeRow.children.length; ++ci) {
                    const ch = modeRow.children[ci]
                    if (ch && ch.hasOwnProperty("modelData"))
                        pillCount += 1
                }
                check(pillCount === 4, "expected 4 mode pills without Clusters, got " + pillCount)

                // 4. Strict dimension capabilities across all 4 modes:
                //    - Constellation: 2D + 3D (toggle visible)
                //    - Cortex: 3D-only (2D removed, toggle hidden, Auto Orbit visible)
                //    - Radial: 2D-only (3D removed, toggle hidden, Auto Orbit hidden)
                //    - Timeline: 2D-only (3D removed, toggle hidden, Auto Orbit hidden)
                const renderSwitcher = findChild(g, "nexusGraphRenderModeSwitcher")
                const autoOrbit = findChild(g, "nexusGraphAutoOrbitToggle")
                check(renderSwitcher !== null && autoOrbit !== null, "missing renderModeSwitcher / autoOrbitToggle")

                const modes = ["constellation", "cortex", "radial", "timeline"]
                const sigs = {}
                for (let mi = 0; mi < modes.length; ++mi) {
                    const m = modes[mi]
                    g.setLayoutMode(m)
                    check(g.layoutMode === m, "layoutMode mismatch for " + m)
                    tryVerify(() => !g._morphActive, 1500)
                    wait(50)
                    check(g._active2DXBuf && g._active2DXBuf.length === 6, "missing _active2DXBuf for " + m)
                    for (let i = 0; i < 6; ++i) {
                        check(Number.isFinite(g._active2DXBuf[i]) && Number.isFinite(g._active2DYBuf[i]), "non-finite 2D coords in " + m)
                        check(Number.isFinite(g._active3DXBuf[i]) && Number.isFinite(g._active3DYBuf[i]) && Number.isFinite(g._active3DZBuf[i]), "non-finite 3D coords in " + m)
                    }
                    sigs[m] = snapshot2D(g)

                    if (m === "constellation") {
                        check(g.showRenderModeToggle === true && renderSwitcher.visible === true, "constellation must show 2D/3D switcher")
                        g.setRenderMode("3d")
                        check(g.renderMode === "3d" && g.is3D === true && autoOrbit.visible === true, "constellation must enter 3D cleanly")
                        g.setRenderMode("2d")
                        check(g.renderMode === "2d" && g.is3D === false, "constellation must return to 2D cleanly")
                    } else if (m === "cortex") {
                        check(g.renderMode === "3d" && g.is3D === true, "cortex must lock to 3D")
                        check(g.showRenderModeToggle === false && renderSwitcher.visible === false, "cortex (3D-only) must hide 2D/3D toggle")
                        check(autoOrbit.visible === true, "cortex (3D-only) must keep Auto Orbit visible")
                        g.setRenderMode("2d")
                        check(g.renderMode === "3d" && g.is3D === true, "cortex must reject manual setRenderMode('2d')")
                        check(Array.isArray(g._layoutGuides?.hemi3D) && g._layoutGuides.hemi3D.length === 2, "cortex must precompute hemi3D wireframe guides")
                        check(g._layoutGuides?.hemi2D === undefined, "cortex must NOT carry legacy 2D hemi2D silhouettes")
                        check(Array.isArray(g._layoutGuides?.callosum) && g._layoutGuides.callosum.length >= 10, "cortex must precompute 3D callosum bridge")
                        const before3D = g.paintCount
                        g.requestPaint()
                        tryVerify(() => g.paintCount > before3D, 1500)
                        check(Array.isArray(g._lastGuidePillBoxes) && g._lastGuidePillBoxes.length === 3,
                            "sparse cortex must render all 3 outer perimeter lobe pills, got " + (g._lastGuidePillBoxes ? g._lastGuidePillBoxes.length : 0))
                        maybeCapture(g, "cortex_sparse.png")
                    } else if (m === "radial") {
                        check(g.renderMode === "2d" && g.is3D === false, "radial must lock to 2D")
                        check(g.showRenderModeToggle === false && renderSwitcher.visible === false && autoOrbit.visible === false,
                            "radial (2D-only) must hide 2D/3D toggle and Auto Orbit")
                        g.setRenderMode("3d")
                        check(g.renderMode === "2d" && g.is3D === false, "radial must reject manual setRenderMode('3d')")
                        // Sparse 6-note radial must adapt to 2 crisp rings AND populate inner core ring!
                        check(g._layoutGuides.ringMeta.length === 2, "sparse 6-note radial should adapt to 2 rings, got " + g._layoutGuides.ringMeta.length)
                        let hasInnerCoreNode = false
                        for (let k = 0; k < 6; ++k) {
                            const distC = Math.hypot(g._active2DXBuf[k] - 0.5, g._active2DYBuf[k] - 0.5)
                            if (distC < 0.17)
                                hasInnerCoreNode = true
                        }
                        check(hasInnerCoreNode, "sparse radial must populate inner Core ring using relative degree")
                        maybeCapture(g, "radial_sparse.png")
                    } else if (m === "timeline") {
                        check(g.renderMode === "2d" && g.is3D === false, "timeline must lock to 2D")
                        check(g.showRenderModeToggle === false && renderSwitcher.visible === false && autoOrbit.visible === false,
                            "timeline (2D-only) must hide 2D/3D toggle and Auto Orbit")
                        g.setRenderMode("3d")
                        check(g.renderMode === "2d" && g.is3D === false, "timeline must reject manual setRenderMode('3d')")
                        check(g._active2DXBuf[0] < g._active2DXBuf[5],
                            "timeline must order earlier alpha before later journal note: " + g._active2DXBuf[0] + " vs " + g._active2DXBuf[5])
                        // Verify short-span sparse timeline has zero duplicate tick labels
                        const spTicks = g._layoutGuides.ticks || []
                        check(spTicks.length >= 2, "sparse timeline must emit >= 2 ticks")
                        for (let tk = 1; tk < spTicks.length; ++tk) {
                            check(spTicks[tk].label !== spTicks[tk - 1].label,
                                "duplicate adjacent sparse timeline tick label: " + spTicks[tk].label)
                        }
                        maybeCapture(g, "timeline_sparse.png")
                    }
                }

                for (let i = 0; i < modes.length; ++i) {
                    for (let j = i + 1; j < modes.length; ++j) {
                        check(sigs[modes[i]] !== sigs[modes[j]],
                            "modes produced identical layout: " + modes[i] + " vs " + modes[j])
                    }
                }

                // 5. Restoring dual-mode constellation remembers prior 2D/3D choice cleanly across single-dim locks
                g.setLayoutMode("constellation")
                tryVerify(() => !g._morphActive, 1500)
                g.setRenderMode("2d")
                check(g.renderMode === "2d", "constellation set to 2d")
                g.setLayoutMode("cortex")
                tryVerify(() => !g._morphActive, 1500)
                check(g.renderMode === "3d" && g.is3D === true, "entering cortex from 2d must force 3d")
                g.setLayoutMode("constellation")
                tryVerify(() => !g._morphActive, 1500)
                check(g.renderMode === "2d" && g.is3D === false, "returning from cortex to constellation must restore saved 2d preference")

                g.setRenderMode("3d")
                g.setLayoutMode("radial")
                tryVerify(() => !g._morphActive, 1500)
                check(g.renderMode === "2d" && g.is3D === false, "entering radial from 3d must force 2d")
                g.setLayoutMode("timeline")
                tryVerify(() => !g._morphActive, 1500)
                check(g.renderMode === "2d" && g.is3D === false, "switching radial -> timeline keeps 2d")
                g.setLayoutMode("constellation")
                tryVerify(() => !g._morphActive, 1500)
                check(g.renderMode === "3d" && g.is3D === true, "returning from timeline to constellation must restore saved 3d preference")

                // 6. Preset restore clamps capability cleanly
                g.applyFilterPreset({ renderMode: "2d", layoutMode: "cortex", zoom: 1.1 })
                tryVerify(() => !g._morphActive, 1500)
                check(g.layoutMode === "cortex" && g.renderMode === "3d" && renderSwitcher.visible === false,
                    "preset with cortex+2d must clamp cleanly to 3D")
                g.applyFilterPreset({ renderMode: "3d", layoutMode: "radial", zoom: 1.15 })
                tryVerify(() => !g._morphActive, 1500)
                check(g.layoutMode === "radial" && g.renderMode === "2d" && renderSwitcher.visible === false,
                    "preset with radial+3d must clamp cleanly to 2D")
                g.applyFilterPreset({ renderMode: "3d", layoutMode: "timeline", zoom: 1.1 })
                tryVerify(() => !g._morphActive, 1500)
                check(g.layoutMode === "timeline" && g.renderMode === "2d" && renderSwitcher.visible === false,
                    "preset with timeline+3d must clamp cleanly to 2D")

                // 7. Adaptive scaling across sparse (6) -> medium (48) -> dense (260) vaults
                const sparseScale = g._viewportMetrics().sizeScale
                const sparseNodeMul = g._layoutGuides.density.nodeScaleMul
                const sparseEdgeMul = g._layoutGuides.density.edgeAlphaMul
                check(g._layoutGuides.density.tier === "sparse" && g._layoutGuides.density.showDensityBars === false,
                    "6-note graph must classify as sparse without density sparkbars")

                // Medium vault (48 notes)
                g.graphData = syntheticVault(48, false)
                wait(40)
                g.setLayoutMode("cortex")
                tryVerify(() => !g._morphActive, 1500)
                wait(40)
                const medNodeMul = g._layoutGuides.density.nodeScaleMul
                const medEdgeMul = g._layoutGuides.density.edgeAlphaMul
                check(g._layoutGuides.density.tier === "medium", "48-note graph must classify as medium")
                check(medNodeMul < sparseNodeMul && medEdgeMul < sparseEdgeMul,
                    "medium vault must scale down node/edge boost vs sparse: " + medNodeMul + " vs " + sparseNodeMul)
                check(Array.isArray(g._lastGuidePillBoxes) && g._lastGuidePillBoxes.length === 6,
                    "medium cortex must place all 6 outer lobe pills cleanly, got " + (g._lastGuidePillBoxes ? g._lastGuidePillBoxes.length : 0))
                for (let pi = 0; pi < g._lastGuidePillBoxes.length; ++pi) {
                    const pb = g._lastGuidePillBoxes[pi]
                    const cx = 0.5 * (pb.x0 + pb.x1)
                    const cy = 0.5 * (pb.y0 + pb.y1)
                    // Every Cortex lobe pill must sit outside the central cranial core (|cx - width/2| > 160px) & inside safe vertical bounds!
                    check(Math.abs(cx - g.width * 0.5) > 160,
                        "cortex medium lobe pill overlapped central node cloud: cx=" + cx + " mid=" + (g.width * 0.5))
                    check(pb.y0 >= 56 && pb.y1 <= g.height - 46,
                        "cortex medium lobe pill outside safe top/bottom bars: y=[" + pb.y0 + "," + pb.y1 + "]")
                }
                maybeCapture(g, "cortex_medium.png")

                g.setLayoutMode("radial")
                tryVerify(() => !g._morphActive, 1500)
                wait(40)
                check(g._layoutGuides.ringMeta.length === 3, "48-note radial must adapt to 3 rings")
                maybeCapture(g, "radial_medium.png")

                g.setLayoutMode("timeline")
                tryVerify(() => !g._morphActive, 1500)
                wait(40)
                check(g._layoutGuides.density.showDensityBars === true, "48-note timeline must enable activity sparkbars")
                maybeCapture(g, "timeline_medium.png")

                // Dense bursty vault (260 notes with orphans)
                g.graphData = syntheticVault(260, true)
                wait(40)
                g.setLayoutMode("cortex")
                tryVerify(() => !g._morphActive, 1500)
                wait(40)
                const denseNodeMul = g._layoutGuides.density.nodeScaleMul
                const denseEdgeMul = g._layoutGuides.density.edgeAlphaMul
                check(g._layoutGuides.density.tier === "dense", "260-note graph must classify as dense")
                check(denseNodeMul < medNodeMul && denseEdgeMul < medEdgeMul,
                    "dense vault must adapt further down vs medium: " + denseNodeMul + " vs " + medNodeMul)
                check(Array.isArray(g._lastGuidePillBoxes) && g._lastGuidePillBoxes.length === 6,
                    "dense cortex must place all 6 outer lobe pills cleanly, got " + (g._lastGuidePillBoxes ? g._lastGuidePillBoxes.length : 0))
                for (let pi2 = 0; pi2 < g._lastGuidePillBoxes.length; ++pi2) {
                    const pb2 = g._lastGuidePillBoxes[pi2]
                    const cx2 = 0.5 * (pb2.x0 + pb2.x1)
                    check(Math.abs(cx2 - g.width * 0.5) > 160,
                        "cortex dense lobe pill overlapped central node cloud: cx=" + cx2 + " mid=" + (g.width * 0.5))
                    check(pb2.x0 >= 6 && pb2.x1 <= g.width - 6 && pb2.y0 >= 56 && pb2.y1 <= g.height - 46,
                        "cortex dense lobe pill clipped viewport edge: " + JSON.stringify(pb2))
                }
                maybeCapture(g, "cortex_dense.png")

                // Boundary-size & orbit/zoom check for Cortex lobe pills (narrow 540px, side orbit yaw=1.57, zoom=1.45)
                const origW = fullLoader.width
                const origYaw = g.rotYaw
                const origZoom = g.zoom
                const cortexChecks = [
                    [540, origYaw, 1.0],
                    [origW, 1.57, 1.0],
                    [origW, origYaw, 1.45]
                ]
                for (let cci = 0; cci < cortexChecks.length; ++cci) {
                    fullLoader.width = cortexChecks[cci][0]
                    g.rotYaw = cortexChecks[cci][1]
                    g.zoom = cortexChecks[cci][2]
                    g._projCacheValid = false
                    const bpCount = g.paintCount
                    g.requestPaint()
                    tryVerify(() => g.paintCount > bpCount, 1500)
                    check(Array.isArray(g._lastGuidePillBoxes) && g._lastGuidePillBoxes.length === 6,
                        "cortex stress [" + cortexChecks[cci].join(",") + "] dropped pills: " + (g._lastGuidePillBoxes ? g._lastGuidePillBoxes.length : 0))
                    for (let pbi = 0; pbi < g._lastGuidePillBoxes.length; ++pbi) {
                        const bx = g._lastGuidePillBoxes[pbi]
                        check(bx.x0 >= 6 && bx.x1 <= g.width - 6 && bx.y0 >= 56 && bx.y1 <= g.height - 46,
                            "cortex stress [" + cortexChecks[cci].join(",") + "] clipped pill: " + JSON.stringify(bx))
                    }
                }
                fullLoader.width = origW
                g.rotYaw = origYaw
                g.zoom = origZoom
                g._projCacheValid = false
                wait(30)

                g.setLayoutMode("radial")
                tryVerify(() => !g._morphActive, 1500)
                wait(40)
                check(g._layoutGuides.ringMeta.length === 4, "dense radial with orphans must adapt to 4 rings (including Orphans)")
                // In 4-ring dense mode, orphans belong to their parent sector's outer 4th ring (zero separate Orphans sliver sector!)
                const denseSectors = g._layoutGuides.sectors || []
                for (let ds = 0; ds < denseSectors.length; ++ds) {
                    check(denseSectors[ds].label !== "Orphans",
                        "4-ring dense radial must not double-isolate Orphans into a separate sliver sector")
                }
                maybeCapture(g, "radial_dense.png")

                g.setLayoutMode("timeline")
                tryVerify(() => !g._morphActive, 1500)
                wait(40)
                check(g._active2DXBuf[0] < g._active2DXBuf[259], "dense bursty timeline must preserve chronological order")
                // Verify anti-clump de-skewing: median X must de-clump smoothly
                const xQ50 = g._active2DXBuf[130]
                check(xQ50 > 0.35 && xQ50 < 0.85, "bursty timeline median X must de-clump smoothly, got " + xQ50)
                // Verify warped X-axis ticks are strictly chronological, unique, AND match actual note timestamps above them!
                const dnTicks = g._layoutGuides.ticks || []
                check(dnTicks.length >= 4, "dense timeline must emit >= 4 ticks")
                for (let tk2 = 1; tk2 < dnTicks.length; ++tk2) {
                    check(dnTicks[tk2].label !== dnTicks[tk2 - 1].label,
                        "duplicate adjacent dense timeline tick label: " + dnTicks[tk2].label)
                    check(dnTicks[tk2].ts >= dnTicks[tk2 - 1].ts,
                        "dense timeline ticks must be monotonically non-decreasing in timestamp")
                }
                // Tick near middle of bursty timeline (around normX ~0.50) must reflect actual Oct/Nov burst, NOT linear Aug!
                let midTick = dnTicks[Math.floor(dnTicks.length / 2)]
                check(midTick && midTick.label.indexOf("2024-08") === -1,
                    "warped dense timeline tick must match actual burst timestamp, got " + (midTick ? midTick.label : "none"))
                maybeCapture(g, "timeline_dense.png")

                // 7b. Structured modes disable idle drift + By Cluster button removed + halt/reopen must NEVER break morph binding
                check(!hasText(g, "By Cluster") && !hasText(g, "By Folder"),
                    "By Cluster / By Folder button must be removed from NexusGraphCanvas")

                g.setLayoutMode("constellation")
                tryVerify(() => !g._morphActive, 1500)
                g.setRenderMode("3d")
                g.autoRotate3D = true
                wait(30)
                // Simulate host settle & close/reopen lifecycle (previously broke _layoutMorphAnim.running binding!)
                owner.transitionSettled = false
                wait(20)
                owner.transitionSettled = true
                wait(20)
                nexusObj.isOpen = false
                wait(20)
                nexusObj.isOpen = true
                wait(20)

                g.setLayoutMode("radial")
                tryVerify(() => !g._morphActive, 1500)
                wait(40)
                check(g.layoutMode === "radial" && g.is3D === false && g._ambientDriftActive === false,
                    "radial after halt/reopen must stay 2D with zero idle drift")
                let sumDelta = 0
                for (let k = 0; k < 260; ++k)
                    sumDelta += Math.hypot(g._active2DXBuf[k] - g._normXBuf[k], g._active2DYBuf[k] - g._normYBuf[k])
                const meanDelta = sumDelta / 260.0
                check(meanDelta > 0.05,
                    "radial nodes froze in constellation after 3D+halt lifecycle (meanDelta=" + meanDelta.toFixed(4) + ")")

                g.setLayoutMode("timeline")
                tryVerify(() => !g._morphActive, 1500)
                wait(40)
                check(g.layoutMode === "timeline" && g.is3D === false && g._ambientDriftActive === false,
                    "timeline after radial must complete morph and keep zero idle drift")
                check(g._active2DXBuf[0] < g._active2DXBuf[259], "timeline after halt/reopen must preserve chronological order")

                g.setLayoutMode("cortex")
                tryVerify(() => !g._morphActive, 1500)
                wait(40)
                check(g.layoutMode === "cortex" && g.is3D === true && g._ambientDriftActive === false,
                    "cortex after timeline must lock 3D and keep zero idle drift")

                // 8. Edge cases: 1-note vault & identical-timestamp vault must never crash or produce NaN/duplicate ticks
                g.graphData = {
                    nodes: [
                        { id: "solo.md", relPath: "solo.md", title: "Solo", x: 0.5, y: 0.5, clusterId: 0, folder: "Root", mtimeSecs: 1710000000 }
                    ],
                    edges: [],
                    groups: []
                }
                wait(30)
                for (let em = 0; em < modes.length; ++em) {
                    g.setLayoutMode(modes[em])
                    tryVerify(() => !g._morphActive, 1500)
                    wait(30)
                    check(Number.isFinite(g._active2DXBuf[0]) && Number.isFinite(g._active2DYBuf[0]), "1-note non-finite 2D in " + modes[em])
                    check(Number.isFinite(g._active3DXBuf[0]) && Number.isFinite(g._active3DYBuf[0]) && Number.isFinite(g._active3DZBuf[0]), "1-note non-finite 3D in " + modes[em])
                }
                g.graphData = {
                    nodes: [
                        { id: "a.md", relPath: "a.md", title: "A", x: 0.3, y: 0.4, clusterId: 0, folder: "Root", mtimeSecs: 1710000000 },
                        { id: "b.md", relPath: "b.md", title: "B", x: 0.7, y: 0.6, clusterId: 0, folder: "Root", mtimeSecs: 1710000000 }
                    ],
                    edges: [{ source: "a.md", target: "b.md" }],
                    groups: []
                }
                wait(30)
                g.setLayoutMode("timeline")
                tryVerify(() => !g._morphActive, 1500)
                wait(30)
                const eqTicks = g._layoutGuides.ticks || []
                check(eqTicks.length === 1 && eqTicks[0].label === "2024-03-09",
                    "identical-timestamp timeline must emit single clean date tick, got " + JSON.stringify(eqTicks))

                console.info("NEXUS_GRAPH_MODES_PASS")
                Qt.quit()
            } catch (err) {
                console.error("NEXUS_GRAPH_MODES_FAIL", err.message)
                Qt.exit(1)
            }
        }
    }

    Timer { interval: 200; running: true; onTriggered: tc.run() }
}
"""


def main() -> int:
    cap_dir = os.environ.get("ALIS_GRAPH_CAPTURE_DIR", "").strip()
    if cap_dir:
        Path(cap_dir).mkdir(parents=True, exist_ok=True)
    harness = HARNESS_QML.replace("__GRAPH_PATH__", str(GRAPH)).replace("__CAPTURE_DIR__", cap_dir)
    with tempfile.TemporaryDirectory(prefix="alis-graph-modes-") as td:
        p = Path(td)
        for item in ("services", "modules", "GlobalStates.qml", "qmldir", "scripts", "defaults", "translations", "assets"):
            (p / item).symlink_to(HOST / item)
        (p / "shell.qml").write_text(harness, encoding="utf-8")
        with private_wayland(p) as env:
            if env is None:
                print("SKIP: private compositor unavailable")
                return 0
            res = run_qs(p, env, timeout=25)
        out = res.stdout or ""
        if res.returncode != 0 or "NEXUS_GRAPH_MODES_PASS" not in out or "NEXUS_GRAPH_MODES_FAIL" in out:
            raise AssertionError(f"Nexus graph 4-mode runtime test failed (rc={res.returncode}):\n{out}")
        for bad in ("TypeError:", "ReferenceError:", "Binding loop", "Unable to assign"):
            if bad in out:
                raise AssertionError(f"QML runtime error ({bad}) in graph mode test:\n{out}")
        print("NEXUS_GRAPH_MODES_PASS")
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
