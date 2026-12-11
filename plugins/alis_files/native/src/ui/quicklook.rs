use crate::model::{FileEntry, FileKind, format_size, format_time};
use gtk4::gdk;
use gtk4::glib;
use gtk4::prelude::*;
use std::cell::{Cell, RefCell};
use std::fs;
use std::io::Read;
use std::path::Path;
use std::rc::Rc;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

pub type QuickLookIndexCallback = Rc<dyn Fn(&FileEntry)>;

/// Open instant `inir-files`-style Quick Look cinema overlay (`Space`):
/// dark `#0b0b0d` canvas, minimal 56px header, Left/Right stepping across items in the folder,
/// multi-page document stepping (PDF/DOCX/PPTX/XLSX/ODT/RTF), video/audio playback, and text preview.
#[allow(dead_code)]
pub fn open_quicklook_items(
    parent: &gtk4::ApplicationWindow,
    items: Vec<FileEntry>,
    initial_idx: usize,
    on_index_changed: Option<QuickLookIndexCallback>,
) {
    open_quicklook_items_at_page(parent, items, initial_idx, 1, on_index_changed);
}

pub fn open_quicklook_items_at_page(
    parent: &gtk4::ApplicationWindow,
    items: Vec<FileEntry>,
    initial_idx: usize,
    initial_doc_page: u32,
    on_index_changed: Option<QuickLookIndexCallback>,
) {
    if items.is_empty() {
        return;
    }
    let idx = Rc::new(Cell::new(initial_idx.min(items.len() - 1)));
    let items_rc = Rc::new(items);

    let win = gtk4::Window::builder()
        .title("Quick Look")
        .transient_for(parent)
        .modal(true)
        .default_width(880)
        .default_height(660)
        .build();
    win.set_decorated(false);
    win.add_css_class("alis-quicklook-surface");

    let root = gtk4::Box::new(gtk4::Orientation::Vertical, 0);

    // 56px Minimal Top Bar inside WindowHandle
    let handle = gtk4::WindowHandle::new();
    let top = gtk4::Box::new(gtk4::Orientation::Horizontal, 10);
    top.set_size_request(-1, 56);
    top.set_margin_start(20);
    top.set_margin_end(14);

    let title_col = gtk4::Box::new(gtk4::Orientation::Vertical, 2);
    title_col.set_valign(gtk4::Align::Center);
    title_col.set_hexpand(true);
    let title = gtk4::Label::new(None);
    title.set_xalign(0.0);
    title.set_ellipsize(gtk4::pango::EllipsizeMode::Middle);
    title.add_css_class("title-4");
    let meta_lbl = gtk4::Label::new(None);
    meta_lbl.set_xalign(0.0);
    meta_lbl.set_opacity(0.65);
    title_col.append(&title);
    title_col.append(&meta_lbl);
    top.append(&title_col);

    let open_btn = gtk4::Button::from_icon_name("document-open-symbolic");
    open_btn.add_css_class("alis-act-btn");
    open_btn.add_css_class("round");
    open_btn.set_focus_on_click(false);
    open_btn.set_tooltip_text(Some("Open"));
    {
        let items_c = items_rc.clone();
        let idx_c = idx.clone();
        let w = win.clone();
        open_btn.connect_clicked(move |_| {
            let entry = &items_c[idx_c.get()];
            let in_trash = crate::model::is_in_any_trash(&entry.path);
            if entry.is_executable() && !in_trash {
                let _ = crate::alis_actions::execute_file(&entry.path);
            } else {
                let _ = crate::alis_actions::open_with_default_app(&entry.path);
            }
            w.close();
        });
    }
    top.append(&open_btn);

    let close_btn = gtk4::Button::from_icon_name("window-close-symbolic");
    close_btn.add_css_class("alis-act-btn");
    close_btn.add_css_class("round");
    close_btn.set_focus_on_click(false);
    close_btn.set_tooltip_text(Some("Close (Space / Esc)"));
    {
        let w = win.clone();
        close_btn.connect_clicked(move |_| w.close());
    }
    top.append(&close_btn);
    handle.set_child(Some(&top));
    root.append(&handle);

    // Center stage with Left / Right step chevrons overlaid
    let overlay = gtk4::Overlay::new();
    overlay.set_hexpand(true);
    overlay.set_vexpand(true);

    let body_box = gtk4::Box::new(gtk4::Orientation::Vertical, 0);
    body_box.set_hexpand(true);
    body_box.set_vexpand(true);
    body_box.set_margin_start(56);
    body_box.set_margin_end(56);
    body_box.set_margin_bottom(24);
    overlay.set_child(Some(&body_box));

    let prev_item_btn = gtk4::Button::from_icon_name("go-previous-symbolic");
    prev_item_btn.add_css_class("alis-act-btn");
    prev_item_btn.add_css_class("round");
    prev_item_btn.set_halign(gtk4::Align::Start);
    prev_item_btn.set_valign(gtk4::Align::Center);
    prev_item_btn.set_margin_start(14);
    prev_item_btn.set_focus_on_click(false);
    overlay.add_overlay(&prev_item_btn);

    let next_item_btn = gtk4::Button::from_icon_name("go-next-symbolic");
    next_item_btn.add_css_class("alis-act-btn");
    next_item_btn.add_css_class("round");
    next_item_btn.set_halign(gtk4::Align::End);
    next_item_btn.set_valign(gtk4::Align::Center);
    next_item_btn.set_margin_end(14);
    next_item_btn.set_focus_on_click(false);
    overlay.add_overlay(&next_item_btn);

    root.append(&overlay);

    type DocNavStepSlot = Rc<RefCell<Option<Rc<dyn Fn(i32)>>>>;
    let active_video: Rc<RefCell<Option<gtk4::Video>>> = Rc::new(RefCell::new(None));
    let active_doc_cancel: Rc<RefCell<Option<Arc<AtomicBool>>>> = Rc::new(RefCell::new(None));
    let doc_nav_step: DocNavStepSlot = Rc::new(RefCell::new(None));
    let initial_page_slot = Rc::new(Cell::new(Some(initial_doc_page.max(1))));

    let render_current = {
        let items_c = items_rc.clone();
        let idx_c = idx.clone();
        let title_c = title.clone();
        let meta_c = meta_lbl.clone();
        let body_c = body_box.clone();
        let prev_c = prev_item_btn.clone();
        let next_c = next_item_btn.clone();
        let vid_slot = active_video.clone();
        let cancel_slot = active_doc_cancel.clone();
        let nav_slot = doc_nav_step.clone();
        let init_pg = initial_page_slot.clone();
        let w_c = win.clone();
        let open_c = open_btn.clone();
        let cb_opt = on_index_changed.clone();
        Rc::new(move || {
            if let Some(prev_vid) = vid_slot.borrow_mut().take() {
                prev_vid.set_file(gtk4::gio::File::NONE);
            }
            if let Some(prev_cancel) = cancel_slot.borrow_mut().take() {
                prev_cancel.store(true, Ordering::Relaxed);
            }
            *nav_slot.borrow_mut() = None;
            while let Some(child) = body_c.first_child() {
                body_c.remove(&child);
            }
            let cur_i = idx_c.get().min(items_c.len() - 1);
            let entry = &items_c[cur_i];
            let exec_ready = entry.is_executable() && !crate::model::is_in_any_trash(&entry.path);
            open_c.set_icon_name(if exec_ready {
                "media-playback-start-symbolic"
            } else {
                "document-open-symbolic"
            });
            open_c.set_tooltip_text(Some(if exec_ready { "Execute" } else { "Open" }));
            if let Some(ref cb) = cb_opt {
                cb(entry);
            }
            w_c.set_title(Some(&format!("Quick Look — {}", entry.name)));
            title_c.set_text(&entry.name);
            meta_c.set_text(&format!(
                "{}  •  {}  •  {}  •  {} / {}",
                entry.kind_label(),
                if entry.is_dir {
                    "Folder".into()
                } else {
                    format_size(entry.size)
                },
                format_time(entry.modified),
                cur_i + 1,
                items_c.len()
            ));
            prev_c.set_visible(cur_i > 0);
            next_c.set_visible(cur_i + 1 < items_c.len());

            let doc_start_page = init_pg.take().unwrap_or(1);

            if entry.kind == FileKind::Image {
                build_image_preview(&body_c, &entry.path);
            } else if crate::doc_preview::supports_document_preview(&entry.path) {
                let step_fn = build_document_preview(&body_c, &entry.path, doc_start_page, &cancel_slot);
                *nav_slot.borrow_mut() = Some(step_fn);
            } else if matches!(entry.kind, FileKind::Video | FileKind::Audio) {
                let v = build_video_preview(&body_c, &entry.path);
                *vid_slot.borrow_mut() = Some(v);
            } else if crate::doc_preview::is_text_snippet_path(&entry.path) {
                build_text_preview(&body_c, &entry.path);
            } else {
                build_generic_preview(&body_c, entry);
            }
        })
    };

    render_current();

    {
        let idx_c = idx.clone();
        let rc_render = render_current.clone();
        prev_item_btn.connect_clicked(move |_| {
            let cur = idx_c.get();
            if cur > 0 {
                idx_c.set(cur - 1);
                rc_render();
            }
        });
    }
    {
        let idx_c = idx.clone();
        let len = items_rc.len();
        let rc_render = render_current.clone();
        next_item_btn.connect_clicked(move |_| {
            let cur = idx_c.get();
            if cur + 1 < len {
                idx_c.set(cur + 1);
                rc_render();
            }
        });
    }
    {
        let vid_slot = active_video.clone();
        let cancel_slot = active_doc_cancel.clone();
        win.connect_close_request(move |_| {
            if let Some(v) = vid_slot.borrow_mut().take() {
                v.set_file(gtk4::gio::File::NONE);
            }
            if let Some(c) = cancel_slot.borrow_mut().take() {
                c.store(true, Ordering::Relaxed);
            }
            glib::Propagation::Proceed
        });
    }

    // Capture phase keyboard handling: Space/Esc closes, Left/Up & Right/Down step items, PageUp/Down/[ / ] step document pages
    let key_ctrl = gtk4::EventControllerKey::new();
    key_ctrl.set_propagation_phase(gtk4::PropagationPhase::Capture);
    {
        let w = win.clone();
        let idx_c = idx.clone();
        let items_c = items_rc.clone();
        let rc_render = render_current.clone();
        let nav_c = doc_nav_step.clone();
        key_ctrl.connect_key_pressed(move |_, key, _, _| match key {
            gdk::Key::Escape | gdk::Key::space => {
                w.close();
                glib::Propagation::Stop
            }
            gdk::Key::Page_Up | gdk::Key::bracketleft => {
                if let Some(ref step_fn) = *nav_c.borrow() {
                    step_fn(-1);
                    glib::Propagation::Stop
                } else {
                    glib::Propagation::Proceed
                }
            }
            gdk::Key::Page_Down | gdk::Key::bracketright => {
                if let Some(ref step_fn) = *nav_c.borrow() {
                    step_fn(1);
                    glib::Propagation::Stop
                } else {
                    glib::Propagation::Proceed
                }
            }
            gdk::Key::Left | gdk::Key::Up => {
                let cur = idx_c.get();
                if cur > 0 {
                    idx_c.set(cur - 1);
                    rc_render();
                }
                glib::Propagation::Stop
            }
            gdk::Key::Right | gdk::Key::Down => {
                let cur = idx_c.get();
                if cur + 1 < items_c.len() {
                    idx_c.set(cur + 1);
                    rc_render();
                }
                glib::Propagation::Stop
            }
            gdk::Key::Return | gdk::Key::KP_Enter => {
                let entry = &items_c[idx_c.get()];
                let in_trash = crate::model::is_in_any_trash(&entry.path);
                if entry.is_executable() && !in_trash {
                    let _ = crate::alis_actions::execute_file(&entry.path);
                } else {
                    let _ = crate::alis_actions::open_with_default_app(&entry.path);
                }
                w.close();
                glib::Propagation::Stop
            }
            _ => glib::Propagation::Proceed,
        });
    }
    win.add_controller(key_ctrl);

    win.set_child(Some(&root));
    win.present();
}

fn build_image_preview(container: &gtk4::Box, path: &Path) {
    let pic = gtk4::Picture::new();
    pic.set_hexpand(true);
    pic.set_vexpand(true);
    pic.set_can_shrink(true);
    pic.set_content_fit(gtk4::ContentFit::Contain);
    container.append(&pic);

    let p = path.to_path_buf();
    let pic_ui = pic.clone();
    let (tx, rx) = std::sync::mpsc::channel();
    std::thread::spawn(move || {
        let decoded = crate::thumbnails::decode_scaled_image_buffer(&p, 2048);
        let _ = tx.send((decoded, p));
    });
    glib::timeout_add_local(std::time::Duration::from_millis(20), move || match rx.try_recv() {
        Ok((Some(buf), _)) => {
            if pic_ui.root().is_some() {
                let tex = crate::thumbnails::texture_from_scaled_buffer(buf);
                pic_ui.set_paintable(Some(&tex));
            }
            glib::ControlFlow::Break
        }
        Ok((None, fallback_path)) => {
            if pic_ui.root().is_some()
                && let Some(tex) = crate::thumbnails::load_texture_from_path(&fallback_path)
            {
                pic_ui.set_paintable(Some(&tex));
            }
            glib::ControlFlow::Break
        }
        Err(std::sync::mpsc::TryRecvError::Disconnected) => glib::ControlFlow::Break,
        Err(std::sync::mpsc::TryRecvError::Empty) => {
            if pic_ui.root().is_none() {
                glib::ControlFlow::Break
            } else {
                glib::ControlFlow::Continue
            }
        }
    });
}

fn build_document_preview(
    container: &gtk4::Box,
    path: &Path,
    initial_page: u32,
    cancel_slot: &Rc<RefCell<Option<Arc<AtomicBool>>>>,
) -> Rc<dyn Fn(i32)> {
    let total_pages = Rc::new(Cell::new(1u32));
    let current_page = Rc::new(Cell::new(initial_page.max(1)));
    let is_office = crate::doc_preview::preview_kind_for_path(path)
        == Some(crate::doc_preview::DocPreviewKind::OfficeConvertible);

    let overlay = gtk4::Overlay::new();
    overlay.set_hexpand(true);
    overlay.set_vexpand(true);

    let scroll = gtk4::ScrolledWindow::new();
    scroll.set_hexpand(true);
    scroll.set_vexpand(true);
    let pic = gtk4::Picture::new();
    pic.set_hexpand(true);
    pic.set_vexpand(true);
    pic.set_can_shrink(true);
    pic.set_content_fit(gtk4::ContentFit::Contain);
    scroll.set_child(Some(&pic));
    overlay.set_child(Some(&scroll));

    let nav = gtk4::Box::new(gtk4::Orientation::Horizontal, 8);
    nav.add_css_class("alis-preview-page-pill");
    nav.set_halign(gtk4::Align::Center);
    nav.set_valign(gtk4::Align::End);
    nav.set_margin_bottom(12);

    let prev_btn = gtk4::Button::from_icon_name("go-previous-symbolic");
    prev_btn.add_css_class("alis-act-btn");
    prev_btn.add_css_class("round");
    prev_btn.set_focus_on_click(false);
    prev_btn.set_tooltip_text(Some("Previous page (PageUp / [)"));

    let spinner = gtk4::Spinner::new();
    spinner.set_size_request(14, 14);
    let page_lbl = gtk4::Label::new(Some("Loading preview…"));

    let next_btn = gtk4::Button::from_icon_name("go-next-symbolic");
    next_btn.add_css_class("alis-act-btn");
    next_btn.add_css_class("round");
    next_btn.set_focus_on_click(false);
    next_btn.set_tooltip_text(Some("Next page (PageDown / ])"));

    nav.append(&prev_btn);
    nav.append(&spinner);
    nav.append(&page_lbl);
    nav.append(&next_btn);
    overlay.add_overlay(&nav);
    container.append(&overlay);

    let render_gen = Rc::new(Cell::new(0u64));
    let sync_nav = {
        let pb = prev_btn.clone();
        let nb = next_btn.clone();
        let nv = nav.clone();
        let sp = spinner.clone();
        let lbl = page_lbl.clone();
        let cp = current_page.clone();
        let tp = total_pages.clone();
        Rc::new(move |loading: bool, err_text: Option<&str>| {
            let cur = cp.get().max(1);
            let total = tp.get().max(1);
            let multi = total > 1;
            pb.set_visible(multi);
            nb.set_visible(multi);
            pb.set_sensitive(cur > 1);
            nb.set_sensitive(cur < total);

            if let Some(msg) = err_text {
                sp.stop();
                sp.set_visible(false);
                lbl.set_text(msg);
                nv.set_visible(true);
            } else if loading {
                nv.set_visible(true);
                sp.set_visible(true);
                sp.start();
                lbl.set_text(&if multi {
                    format!("Page {cur} / {total}")
                } else if is_office {
                    "Converting document…".to_string()
                } else {
                    "Rendering page…".to_string()
                });
            } else {
                sp.stop();
                sp.set_visible(false);
                if multi {
                    lbl.set_text(&format!("Page {cur} / {total}"));
                    nv.set_visible(true);
                } else {
                    nv.set_visible(false);
                }
            }
        })
    };

    let render_page = {
        let p = path.to_path_buf();
        let pic = pic.clone();
        let rgen = render_gen.clone();
        let tp = total_pages.clone();
        let cp = current_page.clone();
        let sn = sync_nav.clone();
        let cslot = cancel_slot.clone();
        Rc::new(move |req_page: u32| {
            let seq = rgen.get().wrapping_add(1);
            rgen.set(seq);
            cp.set(req_page.max(1));
            sn(true, None);

            if let Some(prev) = cslot.borrow_mut().take() {
                prev.store(true, Ordering::Relaxed);
            }
            let cancel = Arc::new(AtomicBool::new(false));
            *cslot.borrow_mut() = Some(cancel.clone());
            let cancel_bg = cancel.clone();
            let path_bg = p.clone();
            let (tx, rx) = std::sync::mpsc::channel();
            std::thread::spawn(move || {
                let res =
                    crate::doc_preview::render_document_page(&path_bg, req_page, 1440, Some(&cancel_bg));
                let _ = tx.send(res);
            });

            let pic_ui = pic.clone();
            let rgen_ui = rgen.clone();
            let tp_ui = tp.clone();
            let cp_ui = cp.clone();
            let sn_ui = sn.clone();
            glib::timeout_add_local(std::time::Duration::from_millis(25), move || {
                if rgen_ui.get() != seq || pic_ui.root().is_none() {
                    cancel.store(true, Ordering::Relaxed);
                    return glib::ControlFlow::Break;
                }
                match rx.try_recv() {
                    Ok(Ok(res)) => {
                        tp_ui.set(res.total_pages.max(1));
                        cp_ui.set(res.page.clamp(1, res.total_pages.max(1)));
                        if let Some(tex) = crate::thumbnails::load_texture_from_path(&res.image_path) {
                            pic_ui.set_paintable(Some(&tex));
                        }
                        sn_ui(false, None);
                        glib::ControlFlow::Break
                    }
                    Ok(Err(msg)) => {
                        if msg == "cancelled" {
                            glib::ControlFlow::Break
                        } else {
                            sn_ui(false, Some("Preview unavailable"));
                            glib::ControlFlow::Break
                        }
                    }
                    Err(std::sync::mpsc::TryRecvError::Disconnected) => {
                        sn_ui(false, Some("Preview unavailable"));
                        glib::ControlFlow::Break
                    }
                    Err(std::sync::mpsc::TryRecvError::Empty) => glib::ControlFlow::Continue,
                }
            });
        })
    };

    render_page(initial_page.max(1));

    let step_fn: Rc<dyn Fn(i32)> = {
        let cp = current_page.clone();
        let tp = total_pages.clone();
        let rp = render_page.clone();
        Rc::new(move |delta: i32| {
            let total = tp.get();
            if total <= 1 {
                return;
            }
            let cur = cp.get();
            let next = (cur as i32 + delta).clamp(1, total as i32) as u32;
            if next != cur {
                rp(next);
            }
        })
    };

    {
        let sf = step_fn.clone();
        prev_btn.connect_clicked(move |_| sf(-1));
    }
    {
        let sf = step_fn.clone();
        next_btn.connect_clicked(move |_| sf(1));
    }

    step_fn
}

fn build_video_preview(container: &gtk4::Box, path: &Path) -> gtk4::Video {
    let gfile = gtk4::gio::File::for_path(path);
    let video = gtk4::Video::for_file(Some(&gfile));
    video.set_hexpand(true);
    video.set_vexpand(true);
    video.set_autoplay(true);
    container.append(&video);
    video
}

fn build_text_preview(container: &gtk4::Box, path: &Path) {
    let scroll = gtk4::ScrolledWindow::new();
    scroll.set_hexpand(true);
    scroll.set_vexpand(true);

    let tv = gtk4::TextView::new();
    tv.set_editable(false);
    tv.set_cursor_visible(false);
    tv.set_monospace(true);
    tv.set_wrap_mode(gtk4::WrapMode::WordChar);
    tv.add_css_class("alis-code-view");
    tv.set_top_margin(12);
    tv.set_bottom_margin(12);
    tv.set_left_margin(14);
    tv.set_right_margin(14);

    const MAX_BYTES: usize = 256 * 1024;
    let is_regular = fs::metadata(path).map(|m| m.is_file()).unwrap_or(false);
    let content = if !is_regular {
        "Special file — preview unavailable".to_string()
    } else {
        match fs::File::open(path) {
            Ok(mut f) => {
                let mut buf = vec![0u8; MAX_BYTES];
                let n = f.read(&mut buf).unwrap_or(0);
                buf.truncate(n);
                if buf.contains(&0) {
                    "Binary file — text preview unavailable".to_string()
                } else {
                    let mut s = String::from_utf8_lossy(&buf).into_owned();
                    if n == MAX_BYTES {
                        s.push_str("\n\n— Preview truncated at 256 KB —");
                    }
                    s
                }
            }
            Err(e) => format!("Could not read file: {e}"),
        }
    };
    tv.buffer().set_text(&content);
    scroll.set_child(Some(&tv));
    container.append(&scroll);
}

fn build_generic_preview(container: &gtk4::Box, entry: &FileEntry) {
    let center = gtk4::Box::new(gtk4::Orientation::Vertical, 12);
    center.set_vexpand(true);
    center.set_valign(gtk4::Align::Center);
    center.set_halign(gtk4::Align::Center);

    let pic = gtk4::Picture::new();
    pic.set_size_request(112, 112);
    pic.set_content_fit(gtk4::ContentFit::Contain);
    if let Some(art) = crate::ui::file_art::texture_for_entry(entry, 112) {
        pic.set_paintable(Some(&art));
    }
    center.append(&pic);

    let lbl = gtk4::Label::new(Some(&entry.name));
    lbl.add_css_class("title-2");
    center.append(&lbl);

    let sub = gtk4::Label::new(Some(&format!(
        "{} — {}",
        entry.kind_label(),
        format_size(entry.size)
    )));
    sub.set_opacity(0.65);
    center.append(&sub);

    container.append(&center);
}
