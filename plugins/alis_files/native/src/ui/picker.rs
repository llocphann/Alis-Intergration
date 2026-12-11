use crate::config::{AppConfig, ViewMode, home_dir};
use crate::model::{FileEntry, is_trash_dir};
use crate::portal::{
    PortalChooserRequest, PortalChooserResult, PortalFileFilter, PortalKind, RESPONSE_CANCELLED,
    RESPONSE_OK, default_accept_label_for_request, default_title_for_request, is_path_writable,
    paths_to_file_uris, resolve_effective_filters, resolve_initial_dir,
    resolve_save_files_targets,
};
use crate::ui::SharedState;
use crate::ui::dialogs::{open_confirm_dialog, open_name_prompt};
use crate::ui::pane::{BrowserPane, PaneCallbacks};
use crate::ui::sidebar::SidebarPanel;
use gtk4::gdk;
use gtk4::glib;
use gtk4::prelude::*;
use std::cell::{Cell, RefCell};
use std::ffi::CString;
use std::path::{Path, PathBuf};
use std::rc::Rc;

type CompleteCallback = Rc<RefCell<Option<Box<dyn FnOnce(u32, PortalChooserResult)>>>>;

#[derive(Clone)]
pub struct PickerHandle {
    window: gtk4::ApplicationWindow,
    on_complete: CompleteCallback,
    closing_internally: Rc<Cell<bool>>,
}

impl PickerHandle {
    /// Closes the chooser window when cancelled externally via `org.freedesktop.impl.portal.Request.Close`.
    pub fn close_from_portal(&self) {
        self.on_complete.borrow_mut().take();
        self.closing_internally.set(true);
        self.window.close();
    }
}

enum ChoiceControl {
    Toggle {
        id: String,
        check: gtk4::CheckButton,
    },
    Combo {
        id: String,
        option_ids: Vec<String>,
        dropdown: gtk4::DropDown,
    },
}

fn dir_display_name(dir: &Path) -> String {
    if *dir == home_dir() {
        return "Home".to_string();
    }
    if dir == Path::new("/") {
        return "Computer".to_string();
    }
    dir.file_name()
        .map(|n| n.to_string_lossy().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| dir.to_string_lossy().to_string())
}

fn icon_btn(icon: &str, tooltip: &str) -> gtk4::Button {
    let btn = gtk4::Button::from_icon_name(icon);
    btn.add_css_class("alis-act-btn");
    btn.set_focus_on_click(false);
    btn.set_tooltip_text(Some(tooltip));
    btn
}

fn seg_btn(icon: &str, tooltip: &str) -> gtk4::Button {
    let btn = gtk4::Button::from_icon_name(icon);
    btn.add_css_class("alis-seg-btn");
    btn.set_focus_on_click(false);
    btn.set_tooltip_text(Some(tooltip));
    btn
}

type DeferredActionSlot = Rc<RefCell<Option<Rc<dyn Fn()>>>>;

fn make_entry_predicate(
    directory_only: bool,
    filter: Option<PortalFileFilter>,
) -> Option<crate::ui::pane::EntryFilterFn> {
    if directory_only {
        Some(Rc::new(|e: &FileEntry| e.is_dir))
    } else {
        filter.map(|f| {
            let pred: crate::ui::pane::EntryFilterFn = Rc::new(move |e: &FileEntry| f.matches_entry(e));
            pred
        })
    }
}

fn rebuild_breadcrumbs(breadcrumb_box: &gtk4::Box, path: &Path, pane: &BrowserPane) {
    while let Some(c) = breadcrumb_box.first_child() {
        breadcrumb_box.remove(&c);
    }
    let home = home_dir();
    let mut segments: Vec<(String, PathBuf)> = Vec::new();
    if is_trash_dir(path) {
        segments.push(("Trash".into(), path.to_path_buf()));
    } else if path == home || path.starts_with(&home) {
        segments.push(("Home".into(), home.clone()));
        let rel = path.strip_prefix(&home).unwrap_or(Path::new(""));
        let mut acc = home.clone();
        for comp in rel.components() {
            acc.push(comp);
            segments.push((comp.as_os_str().to_string_lossy().to_string(), acc.clone()));
        }
    } else {
        let mut acc = PathBuf::new();
        for comp in path.components() {
            acc.push(comp);
            let label = match comp {
                std::path::Component::RootDir => "Computer".into(),
                _ => comp.as_os_str().to_string_lossy().to_string(),
            };
            segments.push((label, acc.clone()));
        }
    }
    let last_idx = segments.len().saturating_sub(1);
    for (i, (label, target)) in segments.into_iter().enumerate() {
        if i > 0 {
            let sep = gtk4::Label::new(Some("›"));
            sep.add_css_class("alis-crumb-sep");
            breadcrumb_box.append(&sep);
        }
        let btn = gtk4::Button::with_label(&label);
        btn.add_css_class("alis-crumb-btn");
        btn.set_focus_on_click(false);
        if i == last_idx {
            btn.add_css_class("crumb-current");
        }
        let p = pane.clone();
        let target_click = target.clone();
        btn.connect_clicked(move |_| p.navigate_to(target_click.clone()));
        breadcrumb_box.append(&btn);
    }
}

fn attach_wayland_parent(window: &gtk4::ApplicationWindow, parent_window: &str) {
    let Some(exported) = parent_window.strip_prefix("wayland:") else {
        return;
    };
    let exported = exported.trim();
    if exported.is_empty() {
        return;
    }
    let Ok(c_handle) = CString::new(exported) else {
        return;
    };
    window.connect_realize(move |win| {
        let Some(surface) = win.surface() else {
            return;
        };
        unsafe extern "C" {
            fn gdk_wayland_toplevel_get_type() -> glib::ffi::GType;
            fn g_type_check_instance_is_a(
                instance: *mut std::ffi::c_void,
                iface_type: glib::ffi::GType,
            ) -> glib::ffi::gboolean;
            fn gdk_wayland_toplevel_set_transient_for_exported(
                toplevel: *mut std::ffi::c_void,
                parent_handle_str: *const std::ffi::c_char,
            ) -> glib::ffi::gboolean;
        }
        let surf_ptr: *mut std::ffi::c_void = surface.as_ptr().cast();
        if surf_ptr.is_null() {
            return;
        }
        unsafe {
            let wl_ty = gdk_wayland_toplevel_get_type();
            if wl_ty != 0 && g_type_check_instance_is_a(surf_ptr, wl_ty) != 0 {
                gdk_wayland_toplevel_set_transient_for_exported(surf_ptr, c_handle.as_ptr());
            }
        }
    });
}

fn validate_save_filename(raw: &str) -> Option<String> {
    if raw.trim().is_empty()
        || raw == "."
        || raw == ".."
        || raw.contains('/')
        || raw.contains('\0')
        || raw.contains('\r')
        || raw.contains('\n')
        || raw.len() > 255
    {
        return None;
    }
    Some(raw.to_string())
}

pub fn open_file_chooser_window<F>(
    app: &gtk4::Application,
    req: PortalChooserRequest,
    on_complete: F,
) -> PickerHandle
where
    F: FnOnce(u32, PortalChooserResult) + 'static,
{
    let start_dir = resolve_initial_dir(&req);
    let mut cfg = AppConfig::load();
    cfg.split_view_default = false;
    cfg.inspector_open_default = false;
    let init_w = cfg.window_width.clamp(760, 1120);
    let init_h = cfg.window_height.clamp(520, 720);
    let bookmarks = cfg.bookmarks.clone();
    let state = SharedState::new(cfg);

    let default_title = default_title_for_request(&req);
    let window_title = if req.title.trim().is_empty() {
        default_title.to_string()
    } else {
        req.title.trim().to_string()
    };
    let accept_text = req
        .accept_label
        .clone()
        .unwrap_or_else(|| default_accept_label_for_request(&req).to_string());

    let window = gtk4::ApplicationWindow::builder()
        .application(app)
        .title(&window_title)
        .default_width(init_w)
        .default_height(init_h)
        .modal(req.modal)
        .build();
    window.set_decorated(false);
    window.add_css_class("alis-files-window");
    window.add_css_class("alis-picker-window");
    attach_wayland_parent(&window, &req.parent_window);

    let on_complete_rc: CompleteCallback = Rc::new(RefCell::new(Some(Box::new(on_complete))));
    let closing_internally = Rc::new(Cell::new(false));
    let (filters, initial_filter_idx) = resolve_effective_filters(&req);
    let filters_rc = Rc::new(filters);
    let active_filter_idx = Rc::new(Cell::new(initial_filter_idx));

    let pane_slot: Rc<RefCell<Option<BrowserPane>>> = Rc::new(RefCell::new(None));
    let sync_ui_cb: DeferredActionSlot = Rc::new(RefCell::new(None));
    let confirm_cb: DeferredActionSlot = Rc::new(RefCell::new(None));

    let outer = gtk4::Box::new(gtk4::Orientation::Horizontal, 0);
    outer.set_hexpand(true);
    outer.set_vexpand(true);

    // ── Left Sidebar Rail ─────────────────────────────────────────────
    let sidebar = {
        let p_slot = pane_slot.clone();
        let sb = SidebarPanel::new(
            Rc::new(move |dir| {
                if let Some(ref pane) = *p_slot.borrow() {
                    pane.navigate_to(dir);
                }
            }),
            Rc::new(|_| {}),
            Rc::new(|_| {}),
        );
        sb.root.set_width_request(216);
        sb.rebuild_bookmarks(&bookmarks);
        sb
    };
    outer.append(&sidebar.root);

    // ── Right Rounded Canvas Card ─────────────────────────────────────
    let canvas_card = gtk4::Box::new(gtk4::Orientation::Vertical, 0);
    canvas_card.add_css_class("alis-canvas-card");
    canvas_card.set_overflow(gtk4::Overflow::Hidden);
    canvas_card.set_hexpand(true);
    canvas_card.set_vexpand(true);
    canvas_card.set_margin_top(8);
    canvas_card.set_margin_bottom(8);
    canvas_card.set_margin_end(8);

    // 1. Draggable Title Strip
    let title_handle = gtk4::WindowHandle::new();
    let title_bar = gtk4::Box::new(gtk4::Orientation::Horizontal, 8);
    title_bar.add_css_class("alis-picker-title-bar");

    let title_vbox = gtk4::Box::new(gtk4::Orientation::Vertical, 1);
    title_vbox.set_hexpand(true);
    let title_lbl = gtk4::Label::new(Some(&window_title));
    title_lbl.add_css_class("alis-picker-title");
    title_lbl.set_xalign(0.0);
    title_lbl.set_ellipsize(gtk4::pango::EllipsizeMode::End);
    title_vbox.append(&title_lbl);

    let sub_text = if !req.app_id.trim().is_empty() {
        format!("Alis Files · {}", req.app_id.trim())
    } else {
        "Alis Files".to_string()
    };
    let sub_lbl = gtk4::Label::new(Some(&sub_text));
    sub_lbl.add_css_class("alis-picker-subtitle");
    sub_lbl.set_xalign(0.0);
    sub_lbl.set_ellipsize(gtk4::pango::EllipsizeMode::End);
    title_vbox.append(&sub_lbl);

    let win_close_btn = icon_btn("window-close-symbolic", "Cancel (Esc)");
    title_bar.append(&title_vbox);
    title_bar.append(&win_close_btn);
    title_handle.set_child(Some(&title_bar));
    canvas_card.append(&title_handle);

    // 2. Navigation & Toolbar Strip
    let nav_handle = gtk4::WindowHandle::new();
    let head = gtk4::Box::new(gtk4::Orientation::Horizontal, 8);
    head.add_css_class("alis-head");

    let nav_box = gtk4::Box::new(gtk4::Orientation::Horizontal, 2);
    let back_btn = icon_btn("go-previous-symbolic", "Back (Alt+Left)");
    let fwd_btn = icon_btn("go-next-symbolic", "Forward (Alt+Right)");
    let up_btn = icon_btn("go-up-symbolic", "Enclosing folder (Alt+Up)");
    nav_box.append(&back_btn);
    nav_box.append(&fwd_btn);
    nav_box.append(&up_btn);
    head.append(&nav_box);

    let path_inset = gtk4::Box::new(gtk4::Orientation::Horizontal, 2);
    path_inset.add_css_class("alis-inset");
    path_inset.set_hexpand(true);
    path_inset.set_valign(gtk4::Align::Center);

    let path_stack = gtk4::Stack::new();
    path_stack.set_hexpand(true);

    let crumb_row = gtk4::Box::new(gtk4::Orientation::Horizontal, 2);
    let breadcrumb_scroll = gtk4::ScrolledWindow::new();
    breadcrumb_scroll.set_hexpand(true);
    breadcrumb_scroll.set_vscrollbar_policy(gtk4::PolicyType::Never);
    breadcrumb_scroll.set_hscrollbar_policy(gtk4::PolicyType::Automatic);
    let breadcrumb_box = gtk4::Box::new(gtk4::Orientation::Horizontal, 2);
    breadcrumb_scroll.set_child(Some(&breadcrumb_box));
    let edit_path_btn = icon_btn("document-edit-symbolic", "Edit location (Ctrl+L)");
    crumb_row.append(&breadcrumb_scroll);
    crumb_row.append(&edit_path_btn);

    let path_entry = gtk4::Entry::new();
    path_entry.add_css_class("alis-path-entry");
    path_entry.set_hexpand(true);

    path_stack.add_named(&crumb_row, Some("crumbs"));
    path_stack.add_named(&path_entry, Some("entry"));
    path_stack.set_visible_child_name("crumbs");
    path_inset.append(&path_stack);
    head.append(&path_inset);

    let tools_box = gtk4::Box::new(gtk4::Orientation::Horizontal, 4);
    tools_box.set_valign(gtk4::Align::Center);
    let search_btn = icon_btn("system-search-symbolic", "Filter folder (Ctrl+F)");
    let new_folder_btn = icon_btn("folder-new-symbolic", "New Folder (Ctrl+Shift+N)");
    let hidden_btn = gtk4::ToggleButton::new();
    hidden_btn.set_icon_name("view-reveal-symbolic");
    hidden_btn.add_css_class("alis-act-btn");
    hidden_btn.set_focus_on_click(false);
    hidden_btn.set_tooltip_text(Some("Show hidden files (Ctrl+H)"));
    let init_hidden = state.borrow().config.show_hidden;
    hidden_btn.set_active(init_hidden);
    if init_hidden {
        hidden_btn.add_css_class("toggled");
    }

    let seg_box = gtk4::Box::new(gtk4::Orientation::Horizontal, 2);
    seg_box.add_css_class("alis-segments");
    seg_box.set_valign(gtk4::Align::Center);
    let seg_grid_btn = seg_btn("view-grid-symbolic", "Grid view");
    let seg_list_btn = seg_btn("view-list-symbolic", "List view");
    let seg_gallery_btn = seg_btn("folder-pictures-symbolic", "Gallery view");
    seg_box.append(&seg_grid_btn);
    seg_box.append(&seg_list_btn);
    seg_box.append(&seg_gallery_btn);

    tools_box.append(&search_btn);
    tools_box.append(&new_folder_btn);
    tools_box.append(&hidden_btn);
    tools_box.append(&seg_box);
    head.append(&tools_box);
    nav_handle.set_child(Some(&head));
    canvas_card.append(&nav_handle);

    // 3. Browser Pane (Reuses Virtualized List/Grid/Gallery + Thumbnails)
    let save_name_entry: Option<gtk4::Entry> = if req.kind == PortalKind::SaveFile {
        let initial_name = req
            .current_name
            .clone()
            .or_else(|| {
                req.current_file
                    .as_deref()
                    .and_then(|p| p.file_name())
                    .map(|n| n.to_string_lossy().to_string())
            })
            .unwrap_or_default();
        let entry = gtk4::Entry::new();
        entry.set_text(&initial_name);
        entry.set_placeholder_text(Some("Enter file name…"));
        entry.add_css_class("alis-path-entry");
        entry.set_hexpand(true);
        Some(entry)
    } else {
        None
    };

    let req_kind = req.kind;
    let req_dir_mode = req.directory;
    let sync_sel = sync_ui_cb.clone();
    let sync_state = sync_ui_cb.clone();
    let confirm_open = confirm_cb.clone();
    let name_entry_sel = save_name_entry.clone();
    let name_entry_act = save_name_entry.clone();

    let pane = BrowserPane::new(
        start_dir.clone(),
        state.clone(),
        PaneCallbacks {
            on_focus: Rc::new(|| {}),
            on_state_changed: Rc::new(move || {
                if let Some(ref f) = *sync_state.borrow() {
                    f();
                }
            }),
            on_selection_changed: Rc::new(move |entries| {
                if req_kind == PortalKind::SaveFile
                    && entries.len() == 1
                    && !entries[0].is_dir
                    && let Some(ref entry) = name_entry_sel
                    && entry.text().as_str() != entries[0].name
                {
                    entry.set_text(&entries[0].name);
                }
                if let Some(ref f) = *sync_sel.borrow() {
                    f();
                }
            }),
            on_context_menu: Rc::new(|_, _, _, _, _| {}),
            on_drop_files: Rc::new(|_, _, _| {}),
            on_open_file: Rc::new(move |entry| match req_kind {
                PortalKind::OpenFile if !req_dir_mode => {
                    if let Some(ref confirm) = *confirm_open.borrow() {
                        confirm();
                    }
                }
                PortalKind::SaveFile => {
                    if let Some(ref e) = name_entry_act {
                        e.set_text(&entry.name);
                    }
                    if let Some(ref confirm) = *confirm_open.borrow() {
                        confirm();
                    }
                }
                _ => {}
            }),
            on_open_new_tab: Rc::new(|_| {}),
        },
    );
    pane.set_active(true);
    pane.set_single_selection_only(!(req.kind == PortalKind::OpenFile && req.multiple));

    let init_filter = filters_rc.get(initial_filter_idx).cloned();
    pane.set_entry_predicate(make_entry_predicate(req.directory, init_filter));

    if let Some(ref cf) = req.current_file
        && cf.parent() == Some(start_dir.as_path())
        && (cf.exists() || cf.symlink_metadata().is_ok())
    {
        pane.reload_and_select(Some(cf.clone()));
    }
    *pane_slot.borrow_mut() = Some(pane.clone());
    canvas_card.append(&pane.root);

    // 4. Save Filename Bar (SaveFile only)
    if let Some(ref name_entry) = save_name_entry {
        let save_bar = gtk4::Box::new(gtk4::Orientation::Horizontal, 10);
        save_bar.add_css_class("alis-picker-save-bar");
        let lbl = gtk4::Label::new(Some("Name"));
        lbl.add_css_class("alis-dim");
        save_bar.append(&lbl);
        save_bar.append(name_entry);
        canvas_card.append(&save_bar);
    }

    // 5. Portal Choices Bar (Boolean toggles & combo dropdowns)
    let mut choice_controls: Vec<ChoiceControl> = Vec::new();
    if !req.choices.is_empty() {
        let choices_bar = gtk4::FlowBox::new();
        choices_bar.add_css_class("alis-picker-choices-bar");
        choices_bar.set_selection_mode(gtk4::SelectionMode::None);
        choices_bar.set_homogeneous(false);
        choices_bar.set_row_spacing(6);
        choices_bar.set_column_spacing(14);

        for ch in &req.choices {
            if ch.options.is_empty() {
                let check = gtk4::CheckButton::with_label(&ch.label);
                check.set_active(ch.initial == "true");
                choices_bar.insert(&check, -1);
                choice_controls.push(ChoiceControl::Toggle {
                    id: ch.id.clone(),
                    check,
                });
            } else {
                let row = gtk4::Box::new(gtk4::Orientation::Horizontal, 6);
                let lbl = gtk4::Label::new(Some(&ch.label));
                lbl.add_css_class("alis-dim");
                let labels: Vec<&str> = ch.options.iter().map(|(_, l)| l.as_str()).collect();
                let dd = gtk4::DropDown::from_strings(&labels);
                dd.add_css_class("alis-picker-dropdown");
                if let Some(pos) = ch.options.iter().position(|(id, _)| id == &ch.initial) {
                    dd.set_selected(pos as u32);
                }
                row.append(&lbl);
                row.append(&dd);
                choices_bar.insert(&row, -1);
                choice_controls.push(ChoiceControl::Combo {
                    id: ch.id.clone(),
                    option_ids: ch.options.iter().map(|(id, _)| id.clone()).collect(),
                    dropdown: dd,
                });
            }
        }
        canvas_card.append(&choices_bar);
    }
    let choice_controls_rc = Rc::new(choice_controls);

    // 6. Footer Bar (Summary + Filter Dropdown + Cancel + Primary Action)
    let footer = gtk4::Box::new(gtk4::Orientation::Horizontal, 10);
    footer.add_css_class("alis-picker-footer");

    let summary_lbl = gtk4::Label::new(Some(""));
    summary_lbl.add_css_class("alis-subtext");
    summary_lbl.set_hexpand(true);
    summary_lbl.set_xalign(0.0);
    summary_lbl.set_width_chars(1);
    summary_lbl.set_ellipsize(gtk4::pango::EllipsizeMode::Middle);
    footer.append(&summary_lbl);

    if !filters_rc.is_empty() {
        let names: Vec<&str> = filters_rc.iter().map(|f| f.name.as_str()).collect();
        let filter_dd = gtk4::DropDown::from_strings(&names);
        filter_dd.add_css_class("alis-picker-dropdown");
        filter_dd.set_selected(initial_filter_idx as u32);
        let p_flt = pane.clone();
        let flts = filters_rc.clone();
        let act_idx = active_filter_idx.clone();
        filter_dd.connect_selected_notify(move |dd| {
            let idx = dd.selected() as usize;
            act_idx.set(idx);
            let f = flts.get(idx).cloned();
            p_flt.set_entry_predicate(make_entry_predicate(false, f));
        });
        footer.append(&filter_dd);
    }

    let cancel_btn = gtk4::Button::with_label("Cancel");
    cancel_btn.add_css_class("alis-flat-btn");
    cancel_btn.set_focus_on_click(false);

    let accept_btn = gtk4::Button::with_label(&accept_text);
    accept_btn.add_css_class("alis-accent-btn");
    accept_btn.set_focus_on_click(false);

    footer.append(&cancel_btn);
    footer.append(&accept_btn);
    canvas_card.append(&footer);

    outer.append(&canvas_card);
    window.set_child(Some(&outer));

    // ── Shared Completion & UI Sync Helpers ───────────────────────────
    let collect_choices = {
        let ctrls = choice_controls_rc.clone();
        Rc::new(move || -> Vec<(String, String)> {
            ctrls
                .iter()
                .map(|c| match c {
                    ChoiceControl::Toggle { id, check } => (
                        id.clone(),
                        if check.is_active() { "true" } else { "false" }.to_string(),
                    ),
                    ChoiceControl::Combo {
                        id,
                        option_ids,
                        dropdown,
                    } => {
                        let sel = option_ids
                            .get(dropdown.selected() as usize)
                            .cloned()
                            .unwrap_or_default();
                        (id.clone(), sel)
                    }
                })
                .collect()
        })
    };

    let finish_with = {
        let cb_slot = on_complete_rc.clone();
        let internal = closing_internally.clone();
        let w = window.clone();
        Rc::new(move |code: u32, result: PortalChooserResult| {
            if let Some(cb) = cb_slot.borrow_mut().take() {
                cb(code, result);
            }
            internal.set(true);
            w.close();
        })
    };

    let finish_ok_paths = {
        let fin = finish_with.clone();
        let flts = filters_rc.clone();
        let act_idx = active_filter_idx.clone();
        let ch_fn = collect_choices.clone();
        Rc::new(move |paths: Vec<PathBuf>| {
            let uris = paths_to_file_uris(&paths);
            let writable = (req.kind == PortalKind::OpenFile && !paths.is_empty())
                .then(|| paths.iter().all(|p| is_path_writable(p)));
            let current_filter = flts.get(act_idx.get()).cloned();
            let choices = ch_fn();
            fin(
                RESPONSE_OK,
                PortalChooserResult {
                    uris,
                    writable,
                    current_filter,
                    choices,
                },
            );
        })
    };

    let apply_seg_highlight = {
        let st = state.clone();
        let g = seg_grid_btn.clone();
        let l = seg_list_btn.clone();
        let p = seg_gallery_btn.clone();
        Rc::new(move || {
            let mode = st.borrow().config.view_mode;
            for (btn, active) in [
                (&g, mode == ViewMode::Grid),
                (&l, mode == ViewMode::List),
                (&p, mode == ViewMode::Gallery),
            ] {
                if active {
                    btn.add_css_class("active");
                } else {
                    btn.remove_css_class("active");
                }
            }
        })
    };
    apply_seg_highlight();

    let last_crumb_dir: Rc<RefCell<Option<PathBuf>>> = Rc::new(RefCell::new(None));
    let sync_ui = {
        let p = pane.clone();
        let sb = sidebar.clone();
        let b_btn = back_btn.clone();
        let f_btn = fwd_btn.clone();
        let u_btn = up_btn.clone();
        let crumbs = breadcrumb_box.clone();
        let last_dir = last_crumb_dir.clone();
        let sum = summary_lbl.clone();
        let ok_btn = accept_btn.clone();
        let name_e = save_name_entry.clone();
        let save_names = req.save_files.clone();
        Rc::new(move || {
            let cur = p.current_dir();
            b_btn.set_sensitive(p.can_go_back());
            f_btn.set_sensitive(p.can_go_forward());
            u_btn.set_sensitive(cur.parent().is_some());
            sb.set_active_path(&cur);
            if last_dir.borrow().as_ref() != Some(&cur) {
                rebuild_breadcrumbs(&crumbs, &cur, &p);
                *last_dir.borrow_mut() = Some(cur.clone());
            }

            let sel = p.selected_entries();
            match req.kind {
                PortalKind::OpenFile if req.directory => {
                    let dirs: Vec<&FileEntry> = sel.iter().filter(|e| e.is_dir).collect();
                    ok_btn.set_sensitive(true);
                    if dirs.len() == 1 {
                        sum.set_text(&format!("Folder: {}", dirs[0].name));
                    } else if dirs.len() > 1 {
                        sum.set_text(&format!("{} folders selected", dirs.len()));
                    } else {
                        sum.set_text(&format!("Current folder: {}", dir_display_name(&cur)));
                    }
                }
                PortalKind::OpenFile => {
                    let files: Vec<&FileEntry> = sel.iter().filter(|e| !e.is_dir).collect();
                    let dirs: Vec<&FileEntry> = sel.iter().filter(|e| e.is_dir).collect();
                    ok_btn.set_sensitive(!files.is_empty() || dirs.len() == 1);
                    if files.len() == 1 {
                        sum.set_text(&files[0].name);
                    } else if files.len() > 1 {
                        sum.set_text(&format!("{} files selected", files.len()));
                    } else if dirs.len() == 1 {
                        sum.set_text(&format!("Open folder \"{}\"", dirs[0].name));
                    } else {
                        let count = p.visible_count();
                        sum.set_text(&format!(
                            "{count} {} in {}",
                            if count == 1 { "item" } else { "items" },
                            dir_display_name(&cur)
                        ));
                    }
                }
                PortalKind::SaveFile => {
                    let valid_name = name_e
                        .as_ref()
                        .and_then(|e| validate_save_filename(e.text().as_str()));
                    ok_btn.set_sensitive(valid_name.is_some());
                    if let Some(name) = valid_name {
                        sum.set_text(&format!("Save as {} in {}", name, dir_display_name(&cur)));
                    } else {
                        sum.set_text(&format!("Save in {}", dir_display_name(&cur)));
                    }
                }
                PortalKind::SaveFiles => {
                    let dirs: Vec<&FileEntry> = sel.iter().filter(|e| e.is_dir).collect();
                    let target_dir = if dirs.len() == 1 {
                        dirs[0].path.clone()
                    } else {
                        cur.clone()
                    };
                    let n = save_names.len();
                    ok_btn.set_sensitive(n > 0);
                    sum.set_text(&format!(
                        "Save {n} {} in {}",
                        if n == 1 { "file" } else { "files" },
                        dir_display_name(&target_dir)
                    ));
                }
            }
        })
    };
    *sync_ui_cb.borrow_mut() = Some(sync_ui.clone());
    sync_ui();

    // ── Primary Accept Action ─────────────────────────────────────────
    let do_accept = {
        let p = pane.clone();
        let w = window.clone();
        let ok_paths = finish_ok_paths.clone();
        let name_e = save_name_entry.clone();
        let save_names = req.save_files.clone();
        Rc::new(move || match req.kind {
            PortalKind::OpenFile if req.directory => {
                let mut dirs: Vec<PathBuf> = p
                    .selected_entries()
                    .into_iter()
                    .filter(|e| e.is_dir)
                    .map(|e| e.path)
                    .collect();
                if !req.multiple && dirs.len() > 1 {
                    dirs.truncate(1);
                }
                if dirs.is_empty() {
                    dirs.push(p.current_dir());
                }
                ok_paths(dirs);
            }
            PortalKind::OpenFile => {
                let sel = p.selected_entries();
                let mut files: Vec<PathBuf> = sel
                    .iter()
                    .filter(|e| !e.is_dir)
                    .map(|e| e.path.clone())
                    .collect();
                if files.is_empty() {
                    let dirs: Vec<&FileEntry> = sel.iter().filter(|e| e.is_dir).collect();
                    if dirs.len() == 1 {
                        p.navigate_to(dirs[0].path.clone());
                    }
                    return;
                }
                if !req.multiple && files.len() > 1 {
                    files.truncate(1);
                }
                ok_paths(files);
            }
            PortalKind::SaveFile => {
                let Some(ref entry) = name_e else {
                    return;
                };
                let Some(filename) = validate_save_filename(entry.text().as_str()) else {
                    return;
                };
                let cur = p.current_dir();
                let target = cur.join(&filename);
                if target.is_dir() {
                    p.navigate_to(target);
                    return;
                }
                if target.exists() || target.symlink_metadata().is_ok() {
                    let ok = ok_paths.clone();
                    let msg = format!(
                        "\"{filename}\" already exists in {}. Replacing it will overwrite its contents.",
                        dir_display_name(&cur)
                    );
                    open_confirm_dialog(&w, "Replace existing file?", &msg, "Replace", true, move || {
                        ok(vec![target]);
                    });
                } else {
                    ok_paths(vec![target]);
                }
            }
            PortalKind::SaveFiles => {
                if save_names.is_empty() {
                    return;
                }
                let dirs: Vec<PathBuf> = p
                    .selected_entries()
                    .into_iter()
                    .filter(|e| e.is_dir)
                    .map(|e| e.path)
                    .collect();
                let target_dir = if dirs.len() == 1 {
                    dirs[0].clone()
                } else {
                    p.current_dir()
                };
                let targets = resolve_save_files_targets(&target_dir, &save_names);
                let existing_count = targets
                    .iter()
                    .filter(|t| t.exists() || t.symlink_metadata().is_ok())
                    .count();
                if existing_count > 0 {
                    let ok = ok_paths.clone();
                    let msg = format!(
                        "{existing_count} {} already exist in {}. Replace them?",
                        if existing_count == 1 { "file" } else { "files" },
                        dir_display_name(&target_dir)
                    );
                    open_confirm_dialog(
                        &w,
                        "Replace existing files?",
                        &msg,
                        "Replace",
                        true,
                        move || ok(targets),
                    );
                } else {
                    ok_paths(targets);
                }
            }
        })
    };
    *confirm_cb.borrow_mut() = Some(do_accept.clone());

    // ── Signal Wiring ─────────────────────────────────────────────────
    {
        let p = pane.clone();
        back_btn.connect_clicked(move |_| p.go_back());
    }
    {
        let p = pane.clone();
        fwd_btn.connect_clicked(move |_| p.go_forward());
    }
    {
        let p = pane.clone();
        up_btn.connect_clicked(move |_| p.go_parent());
    }
    {
        let p = pane.clone();
        search_btn.connect_clicked(move |_| {
            if p.filter_revealer.reveals_child() {
                p.hide_filter();
            } else {
                p.show_filter();
            }
        });
    }
    {
        let w = window.clone();
        let p = pane.clone();
        new_folder_btn.connect_clicked(move |_| {
            let cur = p.current_dir();
            let p_done = p.clone();
            open_name_prompt(&w, "New Folder", "Folder name", "", "Create", move |name| {
                if let Ok(created) = crate::fs_ops::create_folder(&cur, &name) {
                    p_done.reload_and_select(Some(created));
                }
            });
        });
    }
    {
        let st = state.clone();
        let p = pane.clone();
        hidden_btn.connect_toggled(move |btn| {
            let show = btn.is_active();
            if show {
                btn.add_css_class("toggled");
            } else {
                btn.remove_css_class("toggled");
            }
            st.borrow_mut().config.show_hidden = show;
            p.reload();
        });
    }
    for (btn, mode) in [
        (&seg_grid_btn, ViewMode::Grid),
        (&seg_list_btn, ViewMode::List),
        (&seg_gallery_btn, ViewMode::Gallery),
    ] {
        let st = state.clone();
        let p = pane.clone();
        let hl = apply_seg_highlight.clone();
        btn.connect_clicked(move |_| {
            if st.borrow().config.view_mode != mode {
                st.borrow_mut().config.view_mode = mode;
                hl();
                p.render_entries();
            }
        });
    }

    let open_path_entry = {
        let stack = path_stack.clone();
        let pe = path_entry.clone();
        let p = pane.clone();
        Rc::new(move || {
            pe.set_text(&p.current_dir().to_string_lossy());
            stack.set_visible_child_name("entry");
            pe.grab_focus();
            pe.select_region(0, -1);
        })
    };
    {
        let open_pe = open_path_entry.clone();
        edit_path_btn.connect_clicked(move |_| open_pe());
    }
    {
        let stack = path_stack.clone();
        let p = pane.clone();
        path_entry.connect_activate(move |entry| {
            let raw = entry.text().trim().to_string();
            let expanded = if raw == "~" {
                home_dir()
            } else if let Some(rest) = raw.strip_prefix("~/") {
                home_dir().join(rest)
            } else {
                PathBuf::from(raw)
            };
            if expanded.is_dir() {
                p.navigate_to(expanded);
            }
            stack.set_visible_child_name("crumbs");
        });
    }

    if let Some(ref entry) = save_name_entry {
        let s = sync_ui.clone();
        entry.connect_changed(move |_| s());
        let acc = do_accept.clone();
        entry.connect_activate(move |_| acc());
    }

    {
        let acc = do_accept.clone();
        accept_btn.connect_clicked(move |_| acc());
    }
    {
        let fin = finish_with.clone();
        cancel_btn.connect_clicked(move |_| fin(RESPONSE_CANCELLED, PortalChooserResult::default()));
    }
    {
        let fin = finish_with.clone();
        win_close_btn
            .connect_clicked(move |_| fin(RESPONSE_CANCELLED, PortalChooserResult::default()));
    }

    // Cancel portal request if closed via WM/Escape before completion.
    {
        let cb_slot = on_complete_rc.clone();
        let internal = closing_internally.clone();
        window.connect_close_request(move |_| {
            if !internal.get()
                && let Some(cb) = cb_slot.borrow_mut().take()
            {
                cb(RESPONSE_CANCELLED, PortalChooserResult::default());
            }
            glib::Propagation::Proceed
        });
    }

    // Break Rc<RefCell<Option<...>>> cycles on window destroy so persistent portal daemon never leaks.
    {
        let p_slot = pane_slot.clone();
        let s_cb = sync_ui_cb.clone();
        let c_cb = confirm_cb.clone();
        window.connect_destroy(move |_| {
            *p_slot.borrow_mut() = None;
            *s_cb.borrow_mut() = None;
            *c_cb.borrow_mut() = None;
        });
    }

    // Window keyboard shortcuts
    {
        let key_ctrl = gtk4::EventControllerKey::new();
        key_ctrl.set_propagation_phase(gtk4::PropagationPhase::Capture);
        let p = pane.clone();
        let stack = path_stack.clone();
        let open_pe = open_path_entry.clone();
        let h_btn = hidden_btn.clone();
        let nf_btn = new_folder_btn.clone();
        let fin = finish_with.clone();
        let acc = do_accept.clone();
        let name_e = save_name_entry.clone();
        key_ctrl.connect_key_pressed(move |_, key, _, mods| {
            let ctrl = mods.contains(gdk::ModifierType::CONTROL_MASK);
            let shift = mods.contains(gdk::ModifierType::SHIFT_MASK);
            let alt = mods.contains(gdk::ModifierType::ALT_MASK);
            if key == gdk::Key::Escape {
                if stack.visible_child_name().as_deref() == Some("entry") {
                    stack.set_visible_child_name("crumbs");
                    p.focus_view();
                    return glib::Propagation::Stop;
                }
                if p.filter_revealer.reveals_child() {
                    p.hide_filter();
                    p.focus_view();
                    return glib::Propagation::Stop;
                }
                fin(RESPONSE_CANCELLED, PortalChooserResult::default());
                return glib::Propagation::Stop;
            }
            if ctrl && (key == gdk::Key::l || key == gdk::Key::L) {
                open_pe();
                return glib::Propagation::Stop;
            }
            if ctrl && (key == gdk::Key::f || key == gdk::Key::F) {
                p.show_filter();
                return glib::Propagation::Stop;
            }
            if ctrl && (key == gdk::Key::h || key == gdk::Key::H) {
                h_btn.set_active(!h_btn.is_active());
                return glib::Propagation::Stop;
            }
            if ctrl && shift && (key == gdk::Key::N || key == gdk::Key::n) {
                nf_btn.emit_clicked();
                return glib::Propagation::Stop;
            }
            if alt && key == gdk::Key::Left {
                p.go_back();
                return glib::Propagation::Stop;
            }
            if alt && key == gdk::Key::Right {
                p.go_forward();
                return glib::Propagation::Stop;
            }
            if alt && key == gdk::Key::Up {
                p.go_parent();
                return glib::Propagation::Stop;
            }
            if (key == gdk::Key::Return || key == gdk::Key::KP_Enter)
                && !ctrl
                && !alt
                && name_e.as_ref().is_none_or(|e| !e.has_focus())
                && stack.visible_child_name().as_deref() != Some("entry")
                && !p.filter_entry.has_focus()
            {
                let sel = p.selected_entries();
                let files_count = sel.iter().filter(|e| !e.is_dir).count();
                if req.kind == PortalKind::OpenFile && !req.directory && files_count > 1 {
                    acc();
                    return glib::Propagation::Stop;
                }
                if req.kind == PortalKind::OpenFile && req.directory && sel.is_empty() {
                    acc();
                    return glib::Propagation::Stop;
                }
                if req.kind == PortalKind::SaveFiles && !sel.iter().any(|e| e.is_dir) {
                    acc();
                    return glib::Propagation::Stop;
                }
            }
            glib::Propagation::Proceed
        });
        window.add_controller(key_ctrl);
    }

    window.present();
    if let Some(ref entry) = save_name_entry {
        let initial_len = entry.text().chars().count();
        entry.grab_focus();
        if initial_len > 0 {
            let (stem, _) = crate::fs_ops::split_name_ext(&entry.text());
            let end_pos = stem.chars().count() as i32;
            if end_pos > 0 {
                entry.select_region(0, end_pos);
            } else {
                entry.select_region(0, -1);
            }
        }
    } else {
        pane.focus_view();
    }

    PickerHandle {
        window,
        on_complete: on_complete_rc,
        closing_internally,
    }
}
