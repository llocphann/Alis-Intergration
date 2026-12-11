#!/usr/bin/env python3
"""Exercise live AlisFilesService + AlisFilesOverlayWorkspace against real alis-files daemon in private Wayland."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
from integration_test_host import resolve_host_root

HOST = Path(os.environ.get("ALIS_ROOT", str(resolve_host_root(ROOT))))
PLUGIN = Path(os.environ.get("ALIS_FILES_PLUGIN", str(ROOT))).resolve()
sys.path.insert(0, str(HOST / "scripts"))
from native_test_session import private_wayland, run_qs


def resolve_alis_files_bin(cargo_target: Path) -> Path:
    candidates = [
        cargo_target / "release" / "alis-files",
        cargo_target / "debug" / "alis-files",
    ]
    existing = [p for p in candidates if p.is_file() and os.access(p, os.X_OK)]
    if existing:
        existing.sort(key=lambda p: p.stat().st_mtime, reverse=True)
        return existing[0]
    manifest = PLUGIN / "plugins/alis_files/native/Cargo.toml"
    build_env = dict(os.environ, CARGO_TARGET_DIR=str(cargo_target))
    subprocess.run(
        ["cargo", "build", "--manifest-path", str(manifest), "--locked"],
        env=build_env,
        check=True,
    )
    built = cargo_target / "debug" / "alis-files"
    if not built.is_file():
        raise SystemExit(f"Expected built alis-files binary at {built}")
    return built


def qml_quote(text: str) -> str:
    return json.dumps(text)


def main() -> int:
    cargo_target = Path(
        os.environ.get("CARGO_TARGET_DIR")
        or (Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "alis" / "cargo-target")
    )
    bin_source = resolve_alis_files_bin(cargo_target)

    with tempfile.TemporaryDirectory(prefix="alis-files-overlay-") as name:
        private = Path(name)
        shell = private / "shell"
        shell.mkdir()
        for entry in ("services", "modules", "GlobalStates.qml", "qmldir", "scripts", "defaults", "translations", "assets"):
            (shell / entry).symlink_to(HOST / entry)

        bin_dir = private / "bin"
        bin_dir.mkdir()
        local_bin = bin_dir / "alis-files"
        local_bin.symlink_to(bin_source)

        fixture_dir = private / "workspace"
        (fixture_dir / "sub").mkdir(parents=True)
        (fixture_dir / "alpha.txt").write_text("alpha payload\n", encoding="utf-8")
        (fixture_dir / "beta.md").write_text("# Beta Note\n", encoding="utf-8")
        (fixture_dir / "sub" / "nested.txt").write_text("nested payload\n", encoding="utf-8")

        # 2-page PDF fixture
        pdf_objs = [
            b"1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n",
            b"2 0 obj\n<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>\nendobj\n",
            b"3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 260] >>\nendobj\n",
            b"4 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 260] >>\nendobj\n",
        ]
        pdf_buf = bytearray(b"%PDF-1.4\n")
        pdf_offs = []
        for obj in pdf_objs:
            pdf_offs.append(len(pdf_buf))
            pdf_buf.extend(obj)
        xref_pos = len(pdf_buf)
        pdf_buf.extend(f"xref\n0 {len(pdf_objs) + 1}\n0000000000 65535 f \n".encode("ascii"))
        for off in pdf_offs:
            pdf_buf.extend(f"{off:010d} 00000 n \n".encode("ascii"))
        pdf_buf.extend(
            f"trailer\n<< /Size {len(pdf_objs) + 1} /Root 1 0 R >>\nstartxref\n{xref_pos}\n%%EOF\n".encode("ascii")
        )
        (fixture_dir / "sample.pdf").write_bytes(bytes(pdf_buf))

        # 2-page DOCX fixture
        with zipfile.ZipFile(fixture_dir / "report.docx", "w", compression=zipfile.ZIP_STORED) as zf:
            zf.writestr(
                "[Content_Types].xml",
                '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
                '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
                '<Default Extension="xml" ContentType="application/xml"/>'
                '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
                "</Types>",
            )
            zf.writestr(
                "_rels/.rels",
                '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
                "</Relationships>",
            )
            zf.writestr(
                "word/document.xml",
                '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
                "<w:body>"
                "<w:p><w:r><w:t>Alis Runtime DOCX Page 1</w:t></w:r></w:p>"
                '<w:p><w:r><w:br w:type="page"/></w:r></w:p>'
                "<w:p><w:r><w:t>Alis Runtime DOCX Page 2</w:t></w:r></w:p>"
                '<w:sectPr><w:pgSz w:w="12240" w:h="15840"/></w:sectPr>'
                "</w:body>"
                "</w:document>",
            )
        has_soffice = bool(shutil.which("soffice") or shutil.which("libreoffice"))

        options = json.loads((HOST / "defaults/config.json").read_text(encoding="utf-8"))
        options["bar"]["weather"]["enable"] = False
        for rel in ("config/alis", "config/quickshell/alis"):
            folder = private / rel
            folder.mkdir(parents=True, exist_ok=True)
            (folder / "config.json").write_text(json.dumps(options), encoding="utf-8")

        qml = r'''import QtQuick
import QtTest
import Quickshell
import qs
import qs.services
import qs.modules.common

ShellRoot {
    Component.onCompleted: Quickshell.watchFiles = false
    FloatingWindow {
        visible: true
        implicitWidth: 1280
        implicitHeight: 820
        Loader {
            id: svc
            source: __PLUGIN__ + "/plugins/alis_files/services/AlisFilesService.qml"
        }
        Loader {
            id: ws
            anchors.fill: parent
            source: __PLUGIN__ + "/plugins/alis_files/modules/files/AlisFilesOverlayWorkspace.qml"
            onLoaded: item.files = svc.item
        }
    }
    TestCase {
        id: tc
        when: false
        optional: true
        function check(name, pass, value) {
            console.info("FILES_CHECK", JSON.stringify({ name: name, status: pass ? "PASS" : "FAIL", actual: value }));
            if (!pass)
                throw Error(name + ": " + JSON.stringify(value));
        }
        function run() {
            try {
                tryCompare(Config, "ready", true, 6000);
                tryCompare(svc, "status", Loader.Ready, 6000);
                tryCompare(ws, "status", Loader.Ready, 6000);
                const f = svc.item;
                const w = ws.item;
                w.files = f;
                f.binaryPath = __BIN_PATH__;

                f.openOverlay(__FIXTURE_DIR__);
                tryCompare(f, "isOpen", true, 3000);
                tryCompare(f, "daemonReady", true, 8000);
                tryCompare(f, "currentPath", __FIXTURE_DIR__, 5000);
                tryVerify(() => (f.entries?.length ?? 0) >= 3, 5000);
                check("daemon-ready-and-listed", f.daemonReady && f.entries.length >= 3, {
                    ready: f.daemonReady,
                    count: f.entries.length,
                    path: f.currentPath
                });

                const srvBtn = findChild(w, "alisFilesConnectServerBtn");
                check("connect-server-button-present", Boolean(srvBtn && srvBtn.visible), { found: Boolean(srvBtn) });
                w.beginPrompt("connectServer", "", "");
                tryCompare(w, "promptMode", "connectServer", 2000);
                check("connect-server-prompt-escape", w.handleEscape() && w.promptMode === "", { mode: w.promptMode });

                f.toggleSplitView();
                tryCompare(f, "splitOpen", true, 5000);
                tryVerify(() => (f.secondaryEntries?.length ?? 0) >= 3, 5000);
                check("split-view-opened", f.splitOpen && f.secondaryEntries.length >= 3, {
                    splitOpen: f.splitOpen,
                    secCount: f.secondaryEntries.length
                });
                f.toggleSplitView();
                tryCompare(f, "splitOpen", false, 5000);
                check("split-view-closed", !f.splitOpen, { splitOpen: f.splitOpen });

                f.analyzeDiskUsage(__FIXTURE_DIR__);
                tryVerify(() => Boolean(f.diskUsageBusy || f.diskUsageData), 4000);
                f.cancelDiskUsage();
                wait(80);
                check("disk-usage-cancel-rpc-safe", true, { busy: f.diskUsageBusy });

                f.passwordPromptArchivePath = __FIXTURE_DIR__ + "/locked.zip";
                f.passwordPromptIntoSubfolder = true;
                f.passwordPromptWrongPassword = true;
                f.passwordPromptNonce += 1;
                tryCompare(w, "promptMode", "extractPassword", 2000);
                check("password-prompt-opened", w.promptMode === "extractPassword", { mode: w.promptMode });
                w.handleEscape();
                tryCompare(w, "promptMode", "", 2000);
                tryCompare(f, "passwordPromptArchivePath", "", 2000);
                check("password-prompt-escaped", w.promptMode === "" && f.passwordPromptArchivePath === "", {});

                f.lastOcrSourcePath = __FIXTURE_DIR__ + "/alpha.txt";
                f.lastOcrText = "Sample OCR text";
                f.ocrResultOpen = true;
                const ocrModal = findChild(w, "alisFilesOcrModal");
                tryVerify(() => Boolean(ocrModal && ocrModal.visible), 2000);
                check("ocr-modal-visible", Boolean(ocrModal && ocrModal.visible), {});
                w.handleEscape();
                tryCompare(f, "ocrResultOpen", false, 2000);
                check("ocr-modal-escaped", !f.ocrResultOpen, {});

                // Multi-page Inspector Document Preview & QuickLook Handoff (PDF + Boundary Widths)
                f.setInspectorOpen(true);
                tryCompare(f, "inspectorOpen", true, 3000);
                const pdfEntry = f.entries.find(e => String(e.name) === "sample.pdf");
                check("pdf-entry-supports-doc-preview", Boolean(pdfEntry && pdfEntry.supports_doc_preview), { pdfEntry });
                f.setPaneSelectedPaths(false, [String(pdfEntry.path)]);
                tryVerify(() => f.inspectorPreviewMode === "doc" && f.inspectorDocPages === 2 && !f.inspectorDocLoading && f.inspectorDocImagePath.length > 0, 10000);
                const pdfPage1Img = f.inspectorDocImagePath;
                check("inspector-pdf-page1-loaded", f.inspectorDocPage === 1 && f.inspectorDocPages === 2 && pdfPage1Img.endsWith(".png"), {
                    page: f.inspectorDocPage,
                    pages: f.inspectorDocPages,
                    img: pdfPage1Img
                });

                const stage = findChild(w, "alisFilesInspectorPreviewStage");
                const prevBtn = findChild(w, "alisFilesInspectorPrevPageBtn");
                const nextBtn = findChild(w, "alisFilesInspectorNextPageBtn");
                const pagePill = findChild(w, "alisFilesInspectorPagePill");
                check("inspector-doc-nav-controls-visible",
                    Boolean(stage && prevBtn && nextBtn && pagePill && prevBtn.visible && nextBtn.visible && pagePill.visible),
                    { stage: Boolean(stage), prev: Boolean(prevBtn?.visible), next: Boolean(nextBtn?.visible), pill: Boolean(pagePill?.visible) });

                f.stepInspectorDocPage(1);
                tryVerify(() => f.inspectorDocPage === 2 && !f.inspectorDocLoading && f.inspectorDocImagePath !== pdfPage1Img && f.inspectorDocImagePath.length > 0, 8000);
                check("inspector-pdf-stepped-page2", f.inspectorDocPage === 2 && f.inspectorDocImagePath !== pdfPage1Img, {
                    page: f.inspectorDocPage,
                    img2: f.inspectorDocImagePath
                });

                // Boundary width geometry verification across min (200), default (296), max (560)
                const widthsOk = [];
                for (const wPx of [200, 296, 560]) {
                    f.setInspectorWidth(wPx);
                    wait(90);
                    const pPos = stage.mapFromItem(prevBtn, 0, 0);
                    const nPos = stage.mapFromItem(nextBtn, 0, 0);
                    const pillPos = stage.mapFromItem(pagePill, 0, 0);
                    const inside = pPos.x >= 0 && nPos.x + nextBtn.width <= stage.width
                        && pillPos.x >= 0 && pillPos.x + pagePill.width <= stage.width
                        && pillPos.y + pagePill.height <= stage.height;
                    const nonOverlapping = pillPos.y >= Math.max(pPos.y + prevBtn.height, nPos.y + nextBtn.height) - 1
                        || (pillPos.x >= pPos.x + prevBtn.width && pillPos.x + pagePill.width <= nPos.x);
                    widthsOk.push({ wPx, stageW: stage.width, stageH: stage.height, inside, nonOverlapping, pillW: pagePill.width });
                    if (!inside || !nonOverlapping)
                        throw Error("Inspector boundary geometry failure at width " + wPx + ": " + JSON.stringify(widthsOk[widthsOk.length - 1]));
                }
                check("inspector-boundary-widths-200-296-560", true, widthsOk);
                f.setInspectorWidth(296);

                // QuickLook opens on the active Inspector page (page 2) and steps cleanly
                f.openQuickLook(pdfEntry, f.inspectorDocPage);
                tryVerify(() => Boolean(f.quickLookEntry) && f.quickLookIsDoc && f.quickLookPdfPages === 2 && f.quickLookPdfPage === 2 && !f.quickLookLoading && f.quickLookPdfImagePath.length > 0, 8000);
                check("quicklook-pdf-opened-at-page2", f.quickLookPdfPage === 2 && f.quickLookPdfPages === 2, {
                    qlPage: f.quickLookPdfPage,
                    qlPages: f.quickLookPdfPages
                });
                f.stepQuickLookPdfPage(-1);
                tryVerify(() => f.quickLookPdfPage === 1 && !f.quickLookLoading, 8000);
                check("quicklook-pdf-stepped-page1", f.quickLookPdfPage === 1, { qlPage: f.quickLookPdfPage });
                f.closeQuickLook();
                tryCompare(f, "quickLookEntry", null, 2000);

                // Office DOCX conversion & multi-page preview in Inspector + QuickLook (when libreoffice present)
                if (__HAS_SOFFICE__) {
                    const docxEntry = f.entries.find(e => String(e.name) === "report.docx");
                    check("docx-entry-supports-doc-preview", Boolean(docxEntry && docxEntry.supports_doc_preview), { docxEntry });
                    f.setPaneSelectedPaths(false, [String(docxEntry.path)]);
                    tryVerify(() => f.inspectorPreviewMode === "doc" && f.inspectorPreviewPath === String(docxEntry.path) && f.inspectorDocPages === 2 && !f.inspectorDocLoading && f.inspectorDocImagePath.length > 0, 20000);
                    const docxPage1Img = f.inspectorDocImagePath;
                    f.stepInspectorDocPage(1);
                    tryVerify(() => f.inspectorDocPage === 2 && !f.inspectorDocLoading && f.inspectorDocImagePath !== docxPage1Img && f.inspectorDocImagePath.length > 0, 8000);
                    check("inspector-docx-multipage-preview", f.inspectorDocPage === 2 && f.inspectorDocPages === 2, {
                        page: f.inspectorDocPage,
                        pages: f.inspectorDocPages,
                        img1: docxPage1Img,
                        img2: f.inspectorDocImagePath
                    });
                    f.openQuickLook(docxEntry, 1);
                    tryVerify(() => Boolean(f.quickLookEntry) && f.quickLookIsDoc && f.quickLookPdfPages === 2 && !f.quickLookLoading && f.quickLookPdfImagePath.length > 0, 8000);
                    check("quicklook-docx-preview", f.quickLookPdfPages === 2 && f.quickLookPdfImagePath.length > 0, {
                        qlPages: f.quickLookPdfPages,
                        img: f.quickLookPdfImagePath
                    });
                    f.closeQuickLook();
                }

                f.setInspectorOpen(false);
                f.close();
                tryCompare(f, "isOpen", false, 2000);
                check("overlay-closed-cleanly", !f.isOpen, {});

                f.navigate(__FIXTURE_DIR__ + "/sub");
                tryCompare(f, "currentPath", __FIXTURE_DIR__ + "/sub", 3000);
                let pickerRes = null;
                const startedPick = f.openFilePicker({
                    title: "Choose files for Pocket",
                    acceptLabel: "Add to Pocket",
                    multiple: true,
                    startDir: __FIXTURE_DIR__
                }, (paths, cancelled) => {
                    pickerRes = { paths: Array.isArray(paths) ? paths.slice() : [], cancelled: Boolean(cancelled) };
                });
                check("in-process-picker-started", Boolean(startedPick), { startedPick });
                tryCompare(f, "portalActive", true, 3000);
                tryCompare(f, "isOpen", true, 3000);
                check("in-process-picker-request-metadata",
                    f.portalRequest?.title === "Choose files for Pocket"
                    && f.portalRequest?.accept_label === "Add to Pocket"
                    && f.currentPath === __FIXTURE_DIR__,
                    { title: f.portalRequest?.title, accept: f.portalRequest?.accept_label, path: f.currentPath });
                const pickedPath = __FIXTURE_DIR__ + "/alpha.txt";
                f.submitPortalSelection([pickedPath]);
                tryCompare(f, "portalActive", false, 3000);
                tryCompare(f, "isOpen", false, 3000);
                check("in-process-picker-submit-callback",
                    Boolean(pickerRes && !pickerRes.cancelled && pickerRes.paths.length === 1 && pickerRes.paths[0] === pickedPath && f.currentPath === __FIXTURE_DIR__ + "/sub"),
                    { pickerRes, restoredPath: f.currentPath });

                let cancelRes = null;
                f.openFilePicker({
                    title: "Attach files to Companion",
                    acceptLabel: "Attach",
                    multiple: true,
                    startDir: __FIXTURE_DIR__
                }, (paths, cancelled) => {
                    cancelRes = { paths: Array.isArray(paths) ? paths.slice() : [], cancelled: Boolean(cancelled) };
                });
                tryCompare(f, "portalActive", true, 3000);
                f.cancelPortalPicker();
                tryCompare(f, "portalActive", false, 3000);
                tryCompare(f, "isOpen", false, 3000);
                check("in-process-picker-cancel-callback",
                    Boolean(cancelRes && cancelRes.cancelled && cancelRes.paths.length === 0 && f.currentPath === __FIXTURE_DIR__ + "/sub"),
                    { cancelRes, restoredPath: f.currentPath });

                // Multi-option portal choices in real Qt6 AlisFilesPortalBar + wasOpen:true + splitOpen:true restore
                f.openOverlay(__FIXTURE_DIR__ + "/sub");
                tryCompare(f, "isOpen", true, 3000);
                tryVerify(() => f.currentPath === __FIXTURE_DIR__ + "/sub" && f.entries.length > 0, 3000);
                f.setSplitOpen(true);
                tryCompare(f, "splitOpen", true, 3000);
                f.setActivePane(true);
                f.navigate(__FIXTURE_DIR__);
                f.setActivePane(false);
                tryVerify(() => f.secondaryPath === __FIXTURE_DIR__ && f.secondaryEntries.some(e => e.name === "alpha.txt"), 3000);

                f._beginPortalRequest({
                    request_id: "req-multi-choice",
                    kind: "save_file",
                    title: "Save with choices",
                    accept_label: "Save",
                    current_name: "out.txt",
                    start_dir: __FIXTURE_DIR__,
                    filters: [{ name: "Text", patterns: [[0, "*.txt"]] }],
                    choices: [
                        { id: "meta", label: "Keep EXIF", options: [], initial: "true" },
                        { id: "enc", label: "Encoding", options: [{ id: "utf8", label: "UTF-8" }, { id: "latin1", label: "Latin-1" }], initial: "utf8" }
                    ]
                }, (paths, cancelled) => {});
                tryCompare(f, "portalActive", true, 3000);
                const portalBar = findChild(w, "alisFilesPortalBar");
                let optButtons = [];
                function collectOptBtns(node) {
                    if (!node) return;
                    if (node.hasOwnProperty && node.hasOwnProperty("optId")) optButtons.push(node);
                    const ch = node.children || [];
                    for (let i = 0; i < ch.length; i++) collectOptBtns(ch[i]);
                }
                tryVerify(() => {
                    optButtons = [];
                    collectOptBtns(portalBar);
                    return optButtons.length === 2;
                }, 3000);
                const optSummary = optButtons.map(b => b.optId + ":" + b.optLabel);
                const latinBtn = optButtons.find(b => b.optId === "latin1");
                if (latinBtn) latinBtn.clicked();
                check("portal-multi-option-choice-pills-qt6",
                    optButtons.length === 2 && optSummary.includes("utf8:UTF-8") && optSummary.includes("latin1:Latin-1") && f.portalChoiceValues["enc"] === "latin1",
                    { count: optButtons.length, optSummary, encVal: f.portalChoiceValues["enc"] });

                f.cancelPortalPicker();
                tryCompare(f, "portalActive", false, 3000);
                tryVerify(() => f.currentPath === __FIXTURE_DIR__ + "/sub" && !f.entries.some(e => e.name === "alpha.txt") && f.secondaryEntries.some(e => e.name === "alpha.txt"), 3000);
                check("portal-wasopen-split-restore",
                    f.isOpen === true && f.splitOpen === true && f.currentPath === __FIXTURE_DIR__ + "/sub" && f.secondaryPath === __FIXTURE_DIR__,
                    { isOpen: f.isOpen, splitOpen: f.splitOpen, path: f.currentPath, secPath: f.secondaryPath, entries: f.entries.map(e => e.name), secCount: f.secondaryEntries.length });

                // Portal file filter (QVariantList filters/patterns) must actually filter listed entries & restore splitOpen
                let filterCbCalled = false;
                f.openFilePicker({
                    title: "Filter PDFs Only",
                    startDir: __FIXTURE_DIR__,
                    filters: [{ name: "PDF files", patterns: [[0, "*.pdf"]] }]
                }, (_paths, _cancelled) => { filterCbCalled = true; });
                tryCompare(f, "portalActive", true, 3000);
                tryVerify(() => !f.loadingDir && f.currentPath === __FIXTURE_DIR__ && f.entries.some(e => e.name === "sample.pdf"), 3000);
                const nonDirNames = f.entries.filter(e => !e.is_dir).map(e => e.name);
                check("portal-filter-qvariantlist-filters-entries",
                    nonDirNames.length === 1 && nonDirNames[0] === "sample.pdf",
                    { nonDirNames });
                f.setSplitOpen(false);
                f.cancelPortalPicker();
                tryCompare(f, "portalActive", false, 3000);
                tryVerify(() => filterCbCalled && f.splitOpen === true && f.currentPath === __FIXTURE_DIR__ + "/sub", 3000);
                check("portal-exit-restores-splitopen-before-close",
                    f.splitOpen === true && f.currentPath === __FIXTURE_DIR__ + "/sub",
                    { splitOpen: f.splitOpen, path: f.currentPath });

                // Heavy root dir ($HOME) must gate recursive du behind explicit demand
                f.loadProperties(f.homePath, "");
                tryVerify(() => !f.propsLoading && Boolean(f.propsData), 4000);
                check("heavy-home-dir-requires-demand-du",
                    f.propsDirRequiresDemand === true && f.propsDirLoading === false && f.propsDirTotals === null,
                    { reqDemand: f.propsDirRequiresDemand, dirLoading: f.propsDirLoading, hasTotals: Boolean(f.propsDirTotals) });

                f.setSplitOpen(false);
                f.close();
                console.info("FILES_OVERLAY_DONE");
                Qt.quit();
            } catch (error) {
                console.error("FILES_OVERLAY_ABORT", error.message, error.stack);
                Qt.exit(1);
            }
        }
    }
    Timer { interval: 600; running: true; onTriggered: tc.run() }
}
'''
        qml = (
            qml.replace("__PLUGIN__", qml_quote(str(PLUGIN)))
            .replace("__BIN_PATH__", qml_quote(str(local_bin)))
            .replace("__FIXTURE_DIR__", qml_quote(str(fixture_dir)))
            .replace("__HAS_SOFFICE__", "true" if has_soffice else "false")
        )
        (shell / "shell.qml").write_text(qml, encoding="utf-8")

        with private_wayland(private) as env:
            if env is None:
                raise SystemExit("SKIP: private native compositor unavailable")
            env = dict(
                env,
                QT_QUICK_BACKEND="software",
                ALIS_DISABLE_XDG_OPEN="1",
                PATH=f"{bin_dir}{os.pathsep}{env.get('PATH', os.environ.get('PATH', ''))}",
            )
            result = run_qs(shell, env, timeout=45)

        checks = [json.loads(s) for s in re.findall(r"FILES_CHECK (\{[^\n]+\})", result.stdout)]
        receipt = {
            "scope": "Real AlisFilesService + AlisFilesOverlayWorkspace + alis-files daemon in private native Wayland",
            "exit": result.returncode,
            "complete": "FILES_OVERLAY_DONE" in result.stdout,
            "checks": checks,
        }
        print(json.dumps(receipt, indent=2))
        if (
            result.returncode != 0
            or not receipt["complete"]
            or not checks
            or any(c["status"] != "PASS" for c in checks)
        ):
            print(result.stdout, file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
