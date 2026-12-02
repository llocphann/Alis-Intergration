use crate::config::{BookmarkEntry, home_dir};
use crate::model::{count_all_trash_items, format_size, is_trash_dir, trash_files_dir};
use crate::mounts::DriveItem;
use crate::ui::dialogs::open_confirm_dialog;
use gtk4::gdk;
use gtk4::gio;
use gtk4::glib;
use gtk4::prelude::*;
use std::cell::{Cell, RefCell};
use std::path::{Path, PathBuf};
use std::rc::Rc;

type UDisksWatch = Rc<RefCell<Option<(gio::DBusConnection, Vec<gio::SignalSubscription>)>>>;
type EvacuateCallback = Rc<RefCell<Option<Rc<dyn Fn(&Path)>>>>;
type DropCallback = Rc<RefCell<Option<Rc<dyn Fn(Vec<PathBuf>, PathBuf, gdk::DragAction)>>>>;

#[derive(Clone)]
pub struct SidebarPanel {
    pub root: gtk4::ScrolledWindow,
    places_box: gtk4::Box,
    bookmarks_box: gtk4::Box,
    drives_box: gtk4::Box,
    places_rev: gtk4::Revealer,
    bookmarks_rev: gtk4::Revealer,
    drives_rev: gtk4::Revealer,
    place_buttons: Rc<RefCell<Vec<(PathBuf, gtk4::Button)>>>,
    bookmark_buttons: Rc<RefCell<Vec<(PathBuf, gtk4::Button)>>>,
    drive_buttons: Rc<RefCell<Vec<(PathBuf, gtk4::Button)>>>,
    active_path: Rc<RefCell<PathBuf>>,
    cached_bookmarks: Rc<RefCell<Vec<BookmarkEntry>>>,
    focused_row_idx: Rc<Cell<Option<usize>>>,
    pane_focused: Rc<Cell<bool>>,
    busy_drive: Rc<RefCell<Option<String>>>,
    drives_gen: Rc<Cell<u64>>,
    on_navigate: Rc<dyn Fn(PathBuf)>,
    on_evacuate: EvacuateCallback,
    on_drop: DropCallback,
    on_remove_bookmark: Rc<dyn Fn(String)>,
    on_eject_result: Rc<dyn Fn(Result<String, String>)>,
    _volume_monitor: gio::VolumeMonitor,
    _udisks_watch: UDisksWatch,
}

impl SidebarPanel {
    pub fn new(
        on_navigate: Rc<dyn Fn(PathBuf)>,
        on_remove_bookmark: Rc<dyn Fn(String)>,
        on_eject_result: Rc<dyn Fn(Result<String, String>)>,
    ) -> Self {
        let root = gtk4::ScrolledWindow::new();
        root.set_width_request(228);
        root.set_hexpand(false);
        root.set_vexpand(true);
        root.set_hscrollbar_policy(gtk4::PolicyType::External);
        root.set_propagate_natural_width(false);
        root.add_css_class("alis-sidebar");

        let vbox = gtk4::Box::new(gtk4::Orientation::Vertical, 2);

        let places_box = gtk4::Box::new(gtk4::Orientation::Vertical, 1);
        let places_rev = gtk4::Revealer::new();
        places_rev.set_transition_type(gtk4::RevealerTransitionType::SlideDown);
        places_rev.set_reveal_child(true);
        places_rev.set_child(Some(&places_box));
        let places_hdr = collapsible_section("Places", &places_rev);

        let bookmarks_box = gtk4::Box::new(gtk4::Orientation::Vertical, 1);
        let bookmarks_rev = gtk4::Revealer::new();
        bookmarks_rev.set_transition_type(gtk4::RevealerTransitionType::SlideDown);
        bookmarks_rev.set_reveal_child(true);
        bookmarks_rev.set_child(Some(&bookmarks_box));
        let bookmarks_hdr = collapsible_section("Bookmarks", &bookmarks_rev);

        let drives_box = gtk4::Box::new(gtk4::Orientation::Vertical, 2);
        let drives_rev = gtk4::Revealer::new();
        drives_rev.set_transition_type(gtk4::RevealerTransitionType::SlideDown);
        drives_rev.set_reveal_child(true);
        drives_rev.set_child(Some(&drives_box));
        let drives_hdr = collapsible_section("Drives", &drives_rev);

        vbox.append(&places_hdr);
        vbox.append(&places_rev);
        vbox.append(&bookmarks_hdr);
        vbox.append(&bookmarks_rev);
        vbox.append(&drives_hdr);
        vbox.append(&drives_rev);

        root.set_child(Some(&vbox));

        let volume_monitor = gio::VolumeMonitor::get();

        let panel = Self {
            root,
            places_box,
            bookmarks_box,
            drives_box,
            places_rev,
            bookmarks_rev,
            drives_rev,
            place_buttons: Rc::new(RefCell::new(Vec::new())),
            bookmark_buttons: Rc::new(RefCell::new(Vec::new())),
            drive_buttons: Rc::new(RefCell::new(Vec::new())),
            active_path: Rc::new(RefCell::new(home_dir())),
            cached_bookmarks: Rc::new(RefCell::new(Vec::new())),
            focused_row_idx: Rc::new(Cell::new(None)),
            pane_focused: Rc::new(Cell::new(false)),
            busy_drive: Rc::new(RefCell::new(None)),
            drives_gen: Rc::new(Cell::new(0)),
            on_navigate,
            on_evacuate: Rc::new(RefCell::new(None)),
            on_drop: Rc::new(RefCell::new(None)),
            on_remove_bookmark,
            on_eject_result,
            _volume_monitor: volume_monitor.clone(),
            _udisks_watch: Rc::new(RefCell::new(None)),
        };

        panel.rebuild_places();
        panel.rebuild_drives();

        let pending_rebuild: Rc<RefCell<Option<glib::SourceId>>> = Rc::new(RefCell::new(None));
        let schedule_rebuild: Rc<dyn Fn()> = {
            let pending = pending_rebuild.clone();
            let p_hot = panel.clone();
            Rc::new(move || {
                if let Some(prev) = pending.borrow_mut().take() {
                    prev.remove();
                }
                let pending_clear = pending.clone();
                let p_ui = p_hot.clone();
                let sid = glib::timeout_add_local_once(
                    std::time::Duration::from_millis(180),
                    move || {
                        *pending_clear.borrow_mut() = None;
                        p_ui.rebuild_drives();
                    },
                );
                *pending.borrow_mut() = Some(sid);
            })
        };

        if let Ok(sys_bus) = gio::bus_get_sync(gio::BusType::System, gio::Cancellable::NONE) {
            let sched = schedule_rebuild.clone();
            let subs = crate::mounts::subscribe_udisks_hotplug(&sys_bus, move || sched());
            *panel._udisks_watch.borrow_mut() = Some((sys_bus, subs));
        }

        {
            let sched = schedule_rebuild.clone();
            volume_monitor.connect_mount_added(move |_, _| sched());
        }
        {
            let sched = schedule_rebuild.clone();
            volume_monitor.connect_mount_removed(move |_, _| sched());
        }
        {
            let sched = schedule_rebuild.clone();
            volume_monitor.connect_mount_changed(move |_, _| sched());
        }
        {
            let sched = schedule_rebuild.clone();
            volume_monitor.connect_volume_added(move |_, _| sched());
        }
        {
            let sched = schedule_rebuild;
            volume_monitor.connect_volume_removed(move |_, _| sched());
        }

        panel
    }

    pub fn set_on_evacuate(&self, cb: Rc<dyn Fn(&Path)>) {
        *self.on_evacuate.borrow_mut() = Some(cb);
    }

    pub fn set_on_drop(&self, cb: Rc<dyn Fn(Vec<PathBuf>, PathBuf, gdk::DragAction)>) {
        *self.on_drop.borrow_mut() = Some(cb);
    }

    pub fn set_active_path(&self, path: &Path) {
        let changed = *self.active_path.borrow() != path;
        *self.active_path.borrow_mut() = path.to_path_buf();
        if changed {
            for list in [
                self.place_buttons.borrow(),
                self.bookmark_buttons.borrow(),
                self.drive_buttons.borrow(),
            ] {
                for (btn_path, btn) in list.iter() {
                    if btn_path == path {
                        btn.add_css_class("active-place");
                    } else {
                        btn.remove_css_class("active-place");
                    }
                }
            }
        }
    }

    pub fn rebuild_places(&self) {
        clear_box(&self.places_box);
        self.place_buttons.borrow_mut().clear();
        let active = self.active_path.borrow().clone();
        let home = home_dir();
        let trash_dir = trash_files_dir();
        let trash_count = count_all_trash_items();

        let places: Vec<(&str, &str, PathBuf, Option<String>)> = vec![
            ("Home", "user-home-symbolic", home.clone(), None),
            ("Desktop", "user-desktop-symbolic", home.join("Desktop"), None),
            ("Documents", "folder-documents-symbolic", home.join("Documents"), None),
            ("Downloads", "folder-download-symbolic", home.join("Downloads"), None),
            ("Pictures", "folder-pictures-symbolic", home.join("Pictures"), None),
            ("Music", "folder-music-symbolic", home.join("Music"), None),
            ("Videos", "folder-videos-symbolic", home.join("Videos"), None),
            (
                "Trash",
                if trash_count > 0 {
                    "user-trash-full-symbolic"
                } else {
                    "user-trash-symbolic"
                },
                trash_dir.clone(),
                if trash_count > 0 {
                    Some(trash_count.to_string())
                } else {
                    None
                },
            ),
        ];

        for (label, icon, path, badge) in places {
            if !is_trash_dir(&path) && path != home && !path.is_dir() {
                continue;
            }
            let btn = make_place_button(
                label,
                icon,
                &path,
                active == path,
                badge.as_deref(),
                self.on_navigate.clone(),
                &self.on_drop,
            );
            self.place_buttons.borrow_mut().push((path, btn.clone()));
            self.places_box.append(&btn);
        }
    }

    pub fn rebuild_bookmarks(&self, bookmarks: &[BookmarkEntry]) {
        *self.cached_bookmarks.borrow_mut() = bookmarks.to_vec();
        clear_box(&self.bookmarks_box);
        self.bookmark_buttons.borrow_mut().clear();
        if bookmarks.is_empty() {
            let empty = gtk4::Label::new(Some("No bookmarks yet"));
            empty.add_css_class("alis-muted");
            empty.set_xalign(0.0);
            empty.set_width_chars(1);
            empty.set_ellipsize(gtk4::pango::EllipsizeMode::End);
            empty.set_margin_start(14);
            empty.set_margin_top(4);
            empty.set_margin_bottom(4);
            self.bookmarks_box.append(&empty);
            return;
        }
        let active = self.active_path.borrow().clone();
        for bm in bookmarks {
            let row = gtk4::Box::new(gtk4::Orientation::Horizontal, 2);
            let target = PathBuf::from(&bm.path);
            let btn = make_place_button(
                &bm.name,
                "user-bookmarks-symbolic",
                &target,
                active == target,
                None,
                self.on_navigate.clone(),
                &self.on_drop,
            );
            btn.set_hexpand(true);

            let del = gtk4::Button::from_icon_name("window-close-symbolic");
            del.add_css_class("alis-tab-close");
            del.set_focus_on_click(false);
            del.set_valign(gtk4::Align::Center);
            del.set_margin_end(6);
            del.set_tooltip_text(Some("Remove bookmark"));
            {
                let path_str = bm.path.clone();
                let cb = self.on_remove_bookmark.clone();
                del.connect_clicked(move |_| cb(path_str.clone()));
            }
            self.bookmark_buttons
                .borrow_mut()
                .push((target, btn.clone()));
            row.append(&btn);
            row.append(&del);
            self.bookmarks_box.append(&row);
        }
    }

    pub fn rebuild_drives(&self) {
        let seq = self.drives_gen.get().wrapping_add(1);
        self.drives_gen.set(seq);
        let non_block = crate::mounts::collect_non_block_gio_mounts();
        let (tx, rx) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let (root_total, root_used) = crate::mounts::filesystem_space(Path::new("/"));
            let drives = crate::mounts::list_drives_with_non_block_mounts(non_block, false);
            let _ = tx.send((root_total, root_used, drives));
        });
        let panel = self.clone();
        let gen_cell = self.drives_gen.clone();
        glib::timeout_add_local(std::time::Duration::from_millis(25), move || {
            if gen_cell.get() != seq {
                return glib::ControlFlow::Break;
            }
            match rx.try_recv() {
                Ok((root_total, root_used, drives)) => {
                    panel.apply_drives_ui(root_total, root_used, drives);
                    glib::ControlFlow::Break
                }
                Err(std::sync::mpsc::TryRecvError::Disconnected) => glib::ControlFlow::Break,
                Err(std::sync::mpsc::TryRecvError::Empty) => glib::ControlFlow::Continue,
            }
        });
    }

    fn apply_drives_ui(&self, root_total: u64, root_used: u64, drives: Vec<DriveItem>) {
        clear_box(&self.drives_box);
        self.drive_buttons.borrow_mut().clear();
        let active = self.active_path.borrow().clone();

        // Always include Computer (/) at top of Drives matching inir-files Rail.qml
        let comp_card = gtk4::Box::new(gtk4::Orientation::Vertical, 2);
        let comp_btn = make_place_button(
            "Computer",
            "computer-symbolic",
            Path::new("/"),
            active == Path::new("/"),
            None,
            self.on_navigate.clone(),
            &self.on_drop,
        );
        self.drive_buttons
            .borrow_mut()
            .push((PathBuf::from("/"), comp_btn.clone()));
        comp_card.append(&comp_btn);
        if root_total > 0 {
            let bar = gtk4::ProgressBar::new();
            bar.add_css_class("alis-drive-bar");
            bar.set_fraction((root_used as f64 / root_total as f64).clamp(0.0, 1.0));
            bar.set_margin_start(14);
            bar.set_margin_end(14);
            let free = root_total.saturating_sub(root_used);
            bar.set_tooltip_text(Some(&format!(
                "{} free of {}",
                format_size(free),
                format_size(root_total)
            )));
            comp_card.append(&bar);
        }
        self.drives_box.append(&comp_card);

        for drive in drives {
            if drive.mount_point.as_deref() == Some(Path::new("/")) {
                continue;
            }
            let card = gtk4::Box::new(gtk4::Orientation::Vertical, 2);

            let top = gtk4::Box::new(gtk4::Orientation::Horizontal, 2);
            let row_btn: gtk4::Button;
            if let Some(ref mp) = drive.mount_point {
                let btn = make_place_button(
                    &drive.name,
                    &drive.icon_name,
                    mp,
                    active == *mp,
                    None,
                    self.on_navigate.clone(),
                    &self.on_drop,
                );
                btn.set_hexpand(true);
                self.drive_buttons
                    .borrow_mut()
                    .push((mp.clone(), btn.clone()));
                row_btn = btn.clone();
                top.append(&btn);

                if drive.can_eject {
                    let eject_btn = gtk4::Button::from_icon_name("media-eject-symbolic");
                    eject_btn.add_css_class("alis-tab-close");
                    eject_btn.set_focus_on_click(false);
                    eject_btn.set_valign(gtk4::Align::Center);
                    eject_btn.set_tooltip_text(Some("Unmount"));
                    let mp_c = mp.clone();
                    let dev = drive.block_device.clone();
                    let panel_clone = self.clone();
                    eject_btn.connect_clicked(move |_| {
                        panel_clone.run_unmount_op(&mp_c, dev.as_deref());
                    });
                    top.append(&eject_btn);
                }
            } else if let Some(ref dev) = drive.block_device {
                let hbox = gtk4::Box::new(gtk4::Orientation::Horizontal, 10);
                let img = gtk4::Image::from_icon_name(&drive.icon_name);
                img.set_pixel_size(17);
                img.set_opacity(0.65);
                let lbl = gtk4::Label::new(Some(&drive.name));
                lbl.set_xalign(0.0);
                lbl.set_width_chars(1);
                lbl.set_ellipsize(gtk4::pango::EllipsizeMode::End);
                lbl.set_hexpand(true);
                let hint = gtk4::Label::new(Some("Mount"));
                hint.add_css_class("alis-muted");
                hbox.append(&img);
                hbox.append(&lbl);
                hbox.append(&hint);

                let btn = gtk4::Button::new();
                btn.set_child(Some(&hbox));
                btn.set_has_frame(false);
                btn.set_focus_on_click(false);
                btn.add_css_class("alis-sidebar-row");
                btn.set_hexpand(true);
                btn.set_tooltip_text(Some(&format!("Mount {dev}")));

                let dev_c = dev.clone();
                let fs_c = drive.fs_type.clone();
                let can_rep = drive.can_repair;
                let panel_clone = self.clone();
                btn.connect_clicked(move |_| {
                    panel_clone.run_mount_op(&dev_c, fs_c.as_deref(), can_rep);
                });
                row_btn = btn.clone();
                top.append(&btn);
            } else {
                continue;
            }

            if drive.block_device.is_some() {
                let opts_btn = gtk4::Button::from_icon_name("view-more-symbolic");
                opts_btn.add_css_class("alis-tab-close");
                opts_btn.set_focus_on_click(false);
                opts_btn.set_valign(gtk4::Align::Center);
                opts_btn.set_margin_end(4);
                opts_btn.set_tooltip_text(Some("Partition options (Check / Repair)"));

                let p_click = self.clone();
                let d_click = drive.clone();
                let anchor_btn = opts_btn.clone();
                opts_btn.connect_clicked(move |_| {
                    p_click.show_drive_menu(&anchor_btn, &d_click, None);
                });
                top.append(&opts_btn);

                let right_click = gtk4::GestureClick::builder().button(3).build();
                let p_rc = self.clone();
                let d_rc = drive.clone();
                let target_widget: gtk4::Widget = row_btn.upcast();
                let anchor_w = target_widget.clone();
                right_click.connect_pressed(move |gesture, _, x, y| {
                    gesture.set_state(gtk4::EventSequenceState::Claimed);
                    let rect = gtk4::gdk::Rectangle::new(x as i32, y as i32, 1, 1);
                    p_rc.show_drive_menu(&anchor_w, &d_rc, Some(rect));
                });
                target_widget.add_controller(right_click);
            }
            card.append(&top);

            if drive.total_bytes > 0 {
                let bar = gtk4::ProgressBar::new();
                bar.add_css_class("alis-drive-bar");
                bar.set_fraction(drive.usage_fraction());
                bar.set_margin_start(14);
                bar.set_margin_end(14);
                let free = drive.total_bytes.saturating_sub(drive.used_bytes);
                bar.set_tooltip_text(Some(&format!(
                    "{} free of {}",
                    format_size(free),
                    format_size(drive.total_bytes)
                )));
                card.append(&bar);
            }
            self.drives_box.append(&card);
        }
        self.apply_kbd_focus_visual();
    }

    fn visible_row_buttons(&self) -> Vec<gtk4::Button> {
        let mut out = Vec::new();
        for (rev, bx) in [
            (&self.places_rev, &self.places_box),
            (&self.bookmarks_rev, &self.bookmarks_box),
            (&self.drives_rev, &self.drives_box),
        ] {
            if rev.reveals_child() {
                collect_sidebar_row_buttons(bx.upcast_ref(), &mut out);
            }
        }
        out
    }

    fn apply_kbd_focus_visual(&self) {
        let rows = self.visible_row_buttons();
        for b in &rows {
            b.remove_css_class("rail-kbd-focus");
        }
        if !self.pane_focused.get() || rows.is_empty() {
            return;
        }
        let active = self.active_path.borrow().clone();
        let idx = self.focused_row_idx.get().unwrap_or_else(|| {
            let active_idx = self
                .place_buttons
                .borrow()
                .iter()
                .position(|(p, _)| *p == active)
                .unwrap_or(0);
            active_idx.min(rows.len().saturating_sub(1))
        });
        let clamped = idx.min(rows.len() - 1);
        self.focused_row_idx.set(Some(clamped));
        rows[clamped].add_css_class("rail-kbd-focus");
    }

    pub fn set_pane_focused(&self, focused: bool) {
        self.pane_focused.set(focused);
        if focused {
            self.root.add_css_class("pane-focused");
        } else {
            self.root.remove_css_class("pane-focused");
        }
        self.apply_kbd_focus_visual();
    }

    pub fn move_keyboard_focus(&self, delta: i32) {
        let rows = self.visible_row_buttons();
        if rows.is_empty() {
            return;
        }
        let cur = self.focused_row_idx.get().unwrap_or(0) as isize;
        let next = (cur + delta as isize).clamp(0, rows.len() as isize - 1) as usize;
        self.focused_row_idx.set(Some(next));
        self.apply_kbd_focus_visual();
        rows[next].grab_focus();
    }

    pub fn activate_focused_row(&self) -> bool {
        let rows = self.visible_row_buttons();
        if rows.is_empty() {
            return false;
        }
        let idx = self.focused_row_idx.get().unwrap_or(0).min(rows.len() - 1);
        rows[idx].emit_clicked();
        true
    }

    fn evacuate_if_inside(&self, mp: &Path) {
        if let Some(cb) = self.on_evacuate.borrow().as_ref().cloned() {
            cb(mp);
            return;
        }
        let active = self.active_path.borrow().clone();
        if active == mp || active.starts_with(mp) {
            (self.on_navigate)(home_dir());
        }
    }

    fn run_mount_op(&self, dev: &str, fs_type: Option<&str>, can_repair: bool) {
        if self.busy_drive.borrow().is_some() {
            (self.on_eject_result)(Err("Another drive operation is already in progress".into()));
            return;
        }
        *self.busy_drive.borrow_mut() = Some(dev.to_string());
        let dev_bg = dev.to_string();
        let dev_ui = dev.to_string();
        let fs_ui = fs_type.map(str::to_string);
        let nav_ui = self.on_navigate.clone();
        let res_ui = self.on_eject_result.clone();
        let p_ui = self.clone();
        let (tx, rx) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let res = crate::mounts::mount_volume(&dev_bg);
            let _ = tx.send(res);
        });
        glib::timeout_add_local(std::time::Duration::from_millis(60), move || match rx.try_recv() {
            Ok(Ok(mounted_path)) => {
                *p_ui.busy_drive.borrow_mut() = None;
                p_ui.rebuild_drives();
                nav_ui(mounted_path);
                glib::ControlFlow::Break
            }
            Ok(Err(err)) => {
                *p_ui.busy_drive.borrow_mut() = None;
                res_ui(Err(crate::mounts::format_mount_error_guidance(
                    &dev_ui,
                    &err,
                    fs_ui.as_deref(),
                    can_repair,
                )));
                glib::ControlFlow::Break
            }
            Err(std::sync::mpsc::TryRecvError::Disconnected) => {
                *p_ui.busy_drive.borrow_mut() = None;
                glib::ControlFlow::Break
            }
            Err(std::sync::mpsc::TryRecvError::Empty) => glib::ControlFlow::Continue,
        });
    }

    fn run_unmount_op(&self, mp: &Path, dev: Option<&str>) {
        if self.busy_drive.borrow().is_some() {
            (self.on_eject_result)(Err("Another drive operation is already in progress".into()));
            return;
        }
        self.evacuate_if_inside(mp);
        *self.busy_drive.borrow_mut() = Some(
            dev.map(str::to_string)
                .unwrap_or_else(|| mp.to_string_lossy().to_string()),
        );
        let mp_bg = mp.to_path_buf();
        let dev_bg = dev.map(str::to_string);
        let cb_ui = self.on_eject_result.clone();
        let p_ui = self.clone();
        let (tx, rx) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let res = crate::mounts::unmount_volume(&mp_bg, dev_bg.as_deref());
            let _ = tx.send(res);
        });
        glib::timeout_add_local(std::time::Duration::from_millis(60), move || match rx.try_recv() {
            Ok(res) => {
                *p_ui.busy_drive.borrow_mut() = None;
                cb_ui(res);
                p_ui.rebuild_drives();
                glib::ControlFlow::Break
            }
            Err(std::sync::mpsc::TryRecvError::Disconnected) => {
                *p_ui.busy_drive.borrow_mut() = None;
                glib::ControlFlow::Break
            }
            Err(std::sync::mpsc::TryRecvError::Empty) => glib::ControlFlow::Continue,
        });
    }

    fn run_safely_remove_op(&self, drive: &DriveItem) {
        let Some(ref dev) = drive.block_device else {
            return;
        };
        if self.busy_drive.borrow().is_some() {
            (self.on_eject_result)(Err("Another drive operation is already in progress".into()));
            return;
        }
        if let Some(ref mp) = drive.mount_point {
            self.evacuate_if_inside(mp);
        }
        *self.busy_drive.borrow_mut() = Some(dev.clone());
        let dev_bg = dev.clone();
        let name_bg = drive.name.clone();
        let cb_ui = self.on_eject_result.clone();
        let p_ui = self.clone();
        let (tx, rx) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let res = crate::mounts::safely_remove_drive(&dev_bg, Some(&name_bg));
            let _ = tx.send(res);
        });
        glib::timeout_add_local(std::time::Duration::from_millis(60), move || match rx.try_recv() {
            Ok(res) => {
                *p_ui.busy_drive.borrow_mut() = None;
                cb_ui(res);
                p_ui.rebuild_drives();
                glib::ControlFlow::Break
            }
            Err(std::sync::mpsc::TryRecvError::Disconnected) => {
                *p_ui.busy_drive.borrow_mut() = None;
                glib::ControlFlow::Break
            }
            Err(std::sync::mpsc::TryRecvError::Empty) => glib::ControlFlow::Continue,
        });
    }

    fn run_partition_op(&self, drive: &DriveItem, repair: bool) {
        let Some(ref dev) = drive.block_device else {
            return;
        };
        if self.busy_drive.borrow().is_some() {
            (self.on_eject_result)(Err("Another drive operation is already in progress".into()));
            return;
        }
        if let Some(ref mp) = drive.mount_point {
            self.evacuate_if_inside(mp);
        }
        *self.busy_drive.borrow_mut() = Some(dev.clone());
        let label = drive.name.clone();
        (self.on_eject_result)(Ok(if repair {
            format!("Repairing {label}…")
        } else {
            format!("Checking {label}…")
        }));

        let dev_bg = dev.clone();
        let name_bg = drive.name.clone();
        let uuid_bg = drive.uuid.clone();
        let fs_bg = drive.fs_type.clone();
        let panel_ui = self.clone();
        let res_cb = self.on_eject_result.clone();
        let (tx, rx) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let res = if repair {
                crate::mounts::repair_filesystem(
                    &dev_bg,
                    Some(&name_bg),
                    uuid_bg.as_deref(),
                    fs_bg.as_deref(),
                )
            } else {
                crate::mounts::check_filesystem(
                    &dev_bg,
                    Some(&name_bg),
                    uuid_bg.as_deref(),
                    fs_bg.as_deref(),
                )
                .map(|r| r.message)
            };
            let _ = tx.send(res);
        });
        glib::timeout_add_local(std::time::Duration::from_millis(60), move || match rx.try_recv() {
            Ok(res) => {
                *panel_ui.busy_drive.borrow_mut() = None;
                res_cb(res);
                panel_ui.rebuild_drives();
                glib::ControlFlow::Break
            }
            Err(std::sync::mpsc::TryRecvError::Disconnected) => {
                *panel_ui.busy_drive.borrow_mut() = None;
                glib::ControlFlow::Break
            }
            Err(std::sync::mpsc::TryRecvError::Empty) => glib::ControlFlow::Continue,
        });
    }

    fn show_drive_menu(
        &self,
        anchor: &impl IsA<gtk4::Widget>,
        drive: &DriveItem,
        pointing_to: Option<gtk4::gdk::Rectangle>,
    ) {
        let Some(ref dev) = drive.block_device else {
            return;
        };
        let pop = gtk4::Popover::new();
        pop.set_parent(anchor);
        pop.set_has_arrow(false);
        pop.add_css_class("alis-context-popover");
        if let Some(rect) = pointing_to {
            pop.set_pointing_to(Some(&rect));
        }
        let pop_destroy = pop.clone();
        pop.connect_closed(move |_| {
            let p = pop_destroy.clone();
            glib::idle_add_local_once(move || p.unparent());
        });

        let vbox = gtk4::Box::new(gtk4::Orientation::Vertical, 2);
        vbox.set_margin_top(6);
        vbox.set_margin_bottom(6);
        vbox.set_margin_start(6);
        vbox.set_margin_end(6);

        let hdr = gtk4::Box::new(gtk4::Orientation::Vertical, 1);
        hdr.set_margin_start(8);
        hdr.set_margin_end(8);
        hdr.set_margin_bottom(4);
        let title_lbl = gtk4::Label::new(Some(&drive.name));
        title_lbl.set_xalign(0.0);
        let sub_text = match &drive.fs_type {
            Some(fs) if !fs.is_empty() => format!("{dev} · {}", fs.to_uppercase()),
            _ => dev.clone(),
        };
        let sub_lbl = gtk4::Label::new(Some(&sub_text));
        sub_lbl.set_xalign(0.0);
        sub_lbl.add_css_class("alis-muted");
        hdr.append(&title_lbl);
        hdr.append(&sub_lbl);
        vbox.append(&hdr);
        vbox.append(&gtk4::Separator::new(gtk4::Orientation::Horizontal));

        let add_item = |label: &str, danger: bool, muted: bool, tooltip: Option<&str>, action: Box<dyn FnOnce()>| {
            let b = gtk4::Button::with_label(label);
            b.set_has_frame(false);
            b.add_css_class("alis-menu-row");
            if danger && !muted {
                b.add_css_class("alis-menu-danger");
            }
            if muted {
                b.add_css_class("alis-muted");
            }
            if let Some(tip) = tooltip {
                b.set_tooltip_text(Some(tip));
            }
            if let Some(c) = b.child().and_then(|w| w.downcast::<gtk4::Label>().ok()) {
                c.set_xalign(0.0);
            }
            let p = pop.clone();
            let act_cell = Rc::new(RefCell::new(Some(action)));
            b.connect_clicked(move |_| {
                p.popdown();
                if let Some(f) = act_cell.borrow_mut().take() {
                    f();
                }
            });
            vbox.append(&b);
        };

        if let Some(ref mp) = drive.mount_point {
            let nav_cb = self.on_navigate.clone();
            let mp_open = mp.clone();
            add_item("Open", false, false, None, Box::new(move || nav_cb(mp_open)));

            if drive.can_eject {
                let p_unmount = self.clone();
                let mp_u = mp.clone();
                let dev_u = dev.clone();
                add_item(
                    "Unmount",
                    false,
                    false,
                    None,
                    Box::new(move || p_unmount.run_unmount_op(&mp_u, Some(&dev_u))),
                );
            }
        } else {
            let p_mount = self.clone();
            let dev_m = dev.clone();
            let fs_m = drive.fs_type.clone();
            let can_rep = drive.can_repair;
            add_item(
                "Mount",
                false,
                false,
                None,
                Box::new(move || p_mount.run_mount_op(&dev_m, fs_m.as_deref(), can_rep)),
            );
        }

        if drive.is_removable && drive.can_power_off {
            let p_rem = self.clone();
            let d_rem = drive.clone();
            add_item(
                "Safely Remove Drive",
                false,
                false,
                Some("Unmount all partitions on this device and power it off safely"),
                Box::new(move || p_rem.run_safely_remove_op(&d_rem)),
            );
        }

        vbox.append(&gtk4::Separator::new(gtk4::Orientation::Horizontal));

        let app_win = self
            .root
            .root()
            .and_then(|r| r.downcast::<gtk4::ApplicationWindow>().ok());

        {
            let p_chk = self.clone();
            let d_chk = drive.clone();
            let win_chk = app_win.clone();
            let chk_reason = drive.check_unavailable_reason.clone();
            let chk_available = drive.can_check;
            add_item(
                "Check Filesystem",
                false,
                !chk_available,
                drive.check_unavailable_reason.as_deref(),
                Box::new(move || {
                    if !chk_available {
                        let msg = chk_reason.unwrap_or_else(|| {
                            "Filesystem check is unavailable for this partition".into()
                        });
                        (p_chk.on_eject_result)(Err(msg));
                        return;
                    }
                    if d_chk.is_mounted {
                        let Some(ref win) = win_chk else {
                            (p_chk.on_eject_result)(Err(
                                "Cannot open confirmation dialog to unmount and check partition"
                                    .into(),
                            ));
                            return;
                        };
                        let dev_str = d_chk.block_device.as_deref().unwrap_or("");
                        let msg = format!(
                            "Unmount \"{}\" ({dev_str}) and run a read-only filesystem check?",
                            d_chk.name
                        );
                        let p2 = p_chk.clone();
                        let d2 = d_chk.clone();
                        open_confirm_dialog(
                            win,
                            "Check Filesystem",
                            &msg,
                            "Check",
                            false,
                            move || p2.run_partition_op(&d2, false),
                        );
                    } else {
                        p_chk.run_partition_op(&d_chk, false);
                    }
                }),
            );
        }

        {
            let p_rep = self.clone();
            let d_rep = drive.clone();
            let win_rep = app_win;
            let rep_reason = drive.repair_unavailable_reason.clone();
            let rep_available = drive.can_repair;
            add_item(
                "Repair Filesystem…",
                true,
                !rep_available,
                drive.repair_unavailable_reason.as_deref(),
                Box::new(move || {
                    if !rep_available {
                        let msg = rep_reason.unwrap_or_else(|| {
                            "Filesystem repair is unavailable for this partition".into()
                        });
                        (p_rep.on_eject_result)(Err(msg));
                        return;
                    }
                    let Some(ref win) = win_rep else {
                        (p_rep.on_eject_result)(Err(
                            "Cannot open confirmation dialog; repair canceled for safety".into(),
                        ));
                        return;
                    };
                    let msg = format_repair_confirm_message(&d_rep);
                    let p2 = p_rep.clone();
                    let d2 = d_rep.clone();
                    open_confirm_dialog(
                        win,
                        "Repair Filesystem",
                        &msg,
                        "Repair",
                        true,
                        move || p2.run_partition_op(&d2, true),
                    );
                }),
            );
        }

        pop.set_child(Some(&vbox));
        pop.popup();
    }
}

fn format_repair_confirm_message(drive: &DriveItem) -> String {
    let dev_str = drive.block_device.as_deref().unwrap_or("");
    let is_ntfs = drive
        .fs_type
        .as_deref()
        .is_some_and(|f| f.eq_ignore_ascii_case("ntfs"));
    let unmount_note = if drive.is_mounted {
        " The partition will be unmounted first."
    } else {
        ""
    };
    if is_ntfs {
        format!(
            "Confirm repair of NTFS partition \"{}\" ({dev_str})? This runs ntfsfix (resets the NTFS journal and clears the dirty flag). Do NOT run this on a hibernated or Fast-Startup Windows partition — shut down Windows completely and use Windows chkdsk instead. Repairing a severely damaged filesystem may result in data loss.{unmount_note}",
            drive.name
        )
    } else {
        let fs_label = drive
            .fs_type
            .as_deref()
            .map(str::to_uppercase)
            .unwrap_or_else(|| "filesystem".into());
        format!(
            "Confirm repair of {fs_label} partition \"{}\" ({dev_str})? A repair may result in data loss if the filesystem is severely damaged.{unmount_note}",
            drive.name
        )
    }
}

fn collect_sidebar_row_buttons(widget: &gtk4::Widget, out: &mut Vec<gtk4::Button>) {
    if !widget.is_visible() {
        return;
    }
    if let Ok(btn) = widget.clone().downcast::<gtk4::Button>()
        && btn.has_css_class("alis-sidebar-row")
    {
        out.push(btn);
        return;
    }
    let mut child = widget.first_child();
    while let Some(c) = child {
        collect_sidebar_row_buttons(&c, out);
        child = c.next_sibling();
    }
}

fn collapsible_section(text: &str, revealer: &gtk4::Revealer) -> gtk4::Button {
    let hbox = gtk4::Box::new(gtk4::Orientation::Horizontal, 4);
    let lbl = gtk4::Label::new(Some(text));
    lbl.set_xalign(0.0);
    lbl.set_width_chars(1);
    lbl.set_ellipsize(gtk4::pango::EllipsizeMode::End);
    lbl.set_hexpand(true);
    let chev = gtk4::Image::from_icon_name("pan-down-symbolic");
    chev.set_pixel_size(14);
    hbox.append(&lbl);
    hbox.append(&chev);

    let btn = gtk4::Button::new();
    btn.set_child(Some(&hbox));
    btn.set_has_frame(false);
    btn.set_can_focus(false);
    btn.set_focus_on_click(false);
    btn.add_css_class("alis-sidebar-section-btn");

    let expanded = Rc::new(Cell::new(true));
    let rev = revealer.clone();
    btn.connect_clicked(move |_| {
        let next = !expanded.get();
        expanded.set(next);
        rev.set_reveal_child(next);
        chev.set_icon_name(Some(if next {
            "pan-down-symbolic"
        } else {
            "pan-end-symbolic"
        }));
    });
    btn
}

fn make_place_button(
    label: &str,
    icon_name: &str,
    target: &Path,
    is_active: bool,
    badge: Option<&str>,
    on_navigate: Rc<dyn Fn(PathBuf)>,
    on_drop: &DropCallback,
) -> gtk4::Button {
    let hbox = gtk4::Box::new(gtk4::Orientation::Horizontal, 10);
    let img = gtk4::Image::from_icon_name(icon_name);
    img.set_pixel_size(17);
    let lbl = gtk4::Label::new(Some(label));
    lbl.set_xalign(0.0);
    lbl.set_width_chars(1);
    lbl.set_ellipsize(gtk4::pango::EllipsizeMode::End);
    lbl.set_hexpand(true);
    hbox.append(&img);
    hbox.append(&lbl);

    if let Some(b) = badge {
        let count_lbl = gtk4::Label::new(Some(b));
        count_lbl.add_css_class("alis-muted");
        hbox.append(&count_lbl);
    }

    let btn = gtk4::Button::new();
    btn.set_child(Some(&hbox));
    btn.set_has_frame(false);
    btn.set_focus_on_click(false);
    btn.add_css_class("alis-sidebar-row");
    if is_active {
        btn.add_css_class("active-place");
    }
    let path = target.to_path_buf();
    btn.connect_clicked(move |_| on_navigate(path.clone()));
    attach_sidebar_drop_target(&btn, target.to_path_buf(), on_drop);
    btn
}

fn attach_sidebar_drop_target(btn: &gtk4::Button, dest: PathBuf, on_drop: &DropCallback) {
    let drop_target = gtk4::DropTarget::new(
        glib::Type::INVALID,
        gdk::DragAction::COPY | gdk::DragAction::MOVE,
    );
    drop_target.set_types(&[gdk::FileList::static_type(), String::static_type()]);
    let btn_enter = btn.clone();
    drop_target.connect_enter(move |dt, _, _| {
        btn_enter.add_css_class("drop-hover");
        let offered = dt
            .current_drop()
            .map(|d| d.actions())
            .unwrap_or(gdk::DragAction::COPY);
        if offered.contains(gdk::DragAction::COPY) && !offered.contains(gdk::DragAction::MOVE) {
            gdk::DragAction::COPY
        } else if offered.contains(gdk::DragAction::MOVE) {
            gdk::DragAction::MOVE
        } else {
            gdk::DragAction::COPY
        }
    });
    let btn_leave = btn.clone();
    drop_target.connect_leave(move |_| {
        btn_leave.remove_css_class("drop-hover");
    });
    let btn_drop = btn.clone();
    let drop_cb = on_drop.clone();
    drop_target.connect_drop(move |dt, val, _, _| {
        btn_drop.remove_css_class("drop-hover");
        let paths: Vec<PathBuf> = if let Ok(fl) = val.get::<gdk::FileList>() {
            fl.files().into_iter().filter_map(|f| f.path()).collect()
        } else if let Ok(s) = val.get::<String>() {
            crate::dbus::parse_uri_list(&s)
        } else {
            Vec::new()
        };
        if paths.is_empty() {
            return false;
        }
        let action = dt
            .current_drop()
            .map(|d| d.actions())
            .unwrap_or(gdk::DragAction::COPY | gdk::DragAction::MOVE);
        if let Some(cb) = drop_cb.borrow().clone() {
            cb(paths, dest.clone(), action);
            true
        } else {
            false
        }
    });
    btn.add_controller(drop_target);
}

fn clear_box(b: &gtk4::Box) {
    while let Some(child) = b.first_child() {
        b.remove(&child);
    }
}
