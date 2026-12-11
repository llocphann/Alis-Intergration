mod alis_actions;
mod archive;
mod config;
mod dbus;
mod disk_usage;
mod doc_preview;
mod fs_ops;
mod git;
mod model;
mod mounts;
mod overlay_daemon;
mod portal;
mod properties;
mod search;
mod theme;
mod thumbnails;
mod ui;

use crate::config::{AppConfig, home_dir};
use crate::dbus::{FileManagerRequest, register_file_manager1, uri_to_path};
use crate::theme::LiveThemeHandle;
use crate::ui::SharedState;
use crate::ui::window::AlisFilesWindow;
use gtk4::gio;
use gtk4::glib;
use gtk4::prelude::*;
use std::cell::{Cell, RefCell};
use std::ffi::{OsStr, OsString};
use std::os::unix::ffi::OsStrExt;
use std::path::PathBuf;
use std::rc::Rc;

pub const APP_ID: &str = "org.alis.Files";

#[derive(Debug, Default, PartialEq, Eq)]
struct ParsedArgs {
    help: bool,
    version: bool,
    overlay_daemon: bool,
    new_window: bool,
    dbus_service: bool,
    portal_service: bool,
    select_path: Option<PathBuf>,
    properties_path: Option<PathBuf>,
    paths: Vec<PathBuf>,
}

fn parse_cli_args(args: &[OsString], cwd: Option<&std::path::Path>) -> ParsedArgs {
    let mut parsed = ParsedArgs::default();
    let mut i = 1usize; // skip argv[0]
    while i < args.len() {
        let arg = args[i].as_os_str();
        match arg.to_str() {
            Some("--help" | "-h") => parsed.help = true,
            Some("--version" | "-V") => parsed.version = true,
            Some("--overlay-daemon") => parsed.overlay_daemon = true,
            Some("--new" | "--new-window" | "-n") => parsed.new_window = true,
            Some("--dbus-service" | "--gapplication-service") => parsed.dbus_service = true,
            Some("--portal-service") => parsed.portal_service = true,
            Some("--select") => {
                if let Some(next) = args.get(i + 1) {
                    parsed.select_path = resolve_arg_path(next, cwd);
                    i += 1;
                }
            }
            Some("--properties") => {
                if let Some(next) = args.get(i + 1) {
                    parsed.properties_path = resolve_arg_path(next, cwd);
                    i += 1;
                }
            }
            Some("--") => {
                for rest in &args[i + 1..] {
                    if let Some(p) = resolve_arg_path(rest, cwd) {
                        parsed.paths.push(p);
                    }
                }
                break;
            }
            _ => {
                if !arg.as_bytes().starts_with(b"-")
                    && let Some(p) = resolve_arg_path(arg, cwd)
                {
                    parsed.paths.push(p);
                }
            }
        }
        i += 1;
    }
    parsed
}

fn resolve_arg_path(raw: &OsStr, cwd: Option<&std::path::Path>) -> Option<PathBuf> {
    if raw.is_empty() {
        return None;
    }
    if let Some(s) = raw.to_str() {
        if s.starts_with("file://") {
            return uri_to_path(s);
        }
        if let Some(rest) = s.strip_prefix("~/") {
            return Some(home_dir().join(rest));
        }
        if s == "~" {
            return Some(home_dir());
        }
    }
    let p = PathBuf::from(raw);
    let pb = if p.is_absolute() {
        p
    } else {
        let base = cwd
            .map(PathBuf::from)
            .or_else(|| std::env::current_dir().ok())
            .unwrap_or_else(home_dir);
        let joined = base.join(p);
        joined.canonicalize().unwrap_or(joined)
    };
    Some(pb)
}

fn print_usage() {
    println!(
        "\
Alis Files ({}) — Native GTK4 & Abyss Overlay file manager for Alis

Usage: alis-files [OPTIONS] [PATH...]

Options:
  -n, --new, --new-window   Open a new standalone window
      --select PATH         Reveal and select PATH inside its folder
      --properties PATH     Open Properties dialog for PATH
      --dbus-service        Run headless org.freedesktop.FileManager1 service
      --portal-service      Run XDG Desktop Portal FileChooser backend
      --overlay-daemon      Run stdio JSON-RPC bridge for Alis Abyss Overlay
  -V, --version             Print version and exit
  -h, --help                Print help and exit",
        env!("CARGO_PKG_VERSION")
    );
}

fn nearest_existing_dir(path: &std::path::Path) -> PathBuf {
    path.ancestors()
        .find(|p| p.is_dir())
        .map(PathBuf::from)
        .unwrap_or_else(home_dir)
}

fn main() -> glib::ExitCode {
    let early_args: Vec<OsString> = std::env::args_os().collect();
    let early_parsed = parse_cli_args(&early_args, None);
    if early_parsed.help {
        print_usage();
        return glib::ExitCode::SUCCESS;
    }
    if early_parsed.version {
        println!("alis-files {}", env!("CARGO_PKG_VERSION"));
        return glib::ExitCode::SUCCESS;
    }
    if early_parsed.overlay_daemon {
        overlay_daemon::run_stdio_daemon();
        return glib::ExitCode::SUCCESS;
    }
    if early_parsed.portal_service {
        return portal::run_portal_service();
    }

    let app = gtk4::Application::builder()
        .application_id(APP_ID)
        .flags(gio::ApplicationFlags::HANDLES_COMMAND_LINE)
        .build();

    let state = SharedState::new(AppConfig::load());
    let windows: Rc<RefCell<Vec<AlisFilesWindow>>> = Rc::new(RefCell::new(Vec::new()));
    let theme_holder: Rc<RefCell<Option<LiveThemeHandle>>> = Rc::new(RefCell::new(None));
    let dbus_holder: Rc<RefCell<Option<dbus::FileManager1Registration>>> =
        Rc::new(RefCell::new(None));
    let dbus_hold_guard: Rc<RefCell<Option<gio::ApplicationHoldGuard>>> =
        Rc::new(RefCell::new(None));
    let dbus_name_lost: Rc<Cell<bool>> = Rc::new(Cell::new(false));

    let ensure_window = {
        let state = state.clone();
        let windows = windows.clone();
        Rc::new(
            move |app: &gtk4::Application,
                  start_dir: PathBuf,
                  force_new: bool,
                  restore_session: bool|
                  -> (AlisFilesWindow, bool) {
                // Prune closed windows
                windows
                    .borrow_mut()
                    .retain(|w| w.window.is_visible() || w.window.application().is_some());
                if !force_new
                    && let Some(existing) = windows.borrow().last().cloned()
                {
                    return (existing, true);
                }
                if windows.borrow().is_empty() {
                    state.borrow_mut().config = AppConfig::load();
                }
                let win = AlisFilesWindow::new(app, start_dir, state.clone(), restore_session);
                windows.borrow_mut().push(win.clone());
                let windows_rm = windows.clone();
                let win_ptr = win.window.clone();
                win.window.connect_destroy(move |_| {
                    windows_rm.borrow_mut().retain(|item| item.window != win_ptr);
                });
                (win, false)
            },
        )
    };

    {
        let theme_h = theme_holder.clone();
        let dbus_h = dbus_holder.clone();
        let ensure_w = ensure_window.clone();
        let windows_dbus = windows.clone();
        let hold_lost = dbus_hold_guard.clone();
        let name_lost_flag = dbus_name_lost.clone();
        app.connect_startup(move |app| {
            *theme_h.borrow_mut() = Some(theme::install_live_theme());
            let app_weak = app.downgrade();
            let ensure_dbus = ensure_w.clone();
            let wins_check = windows_dbus.clone();
            let hold_drop = hold_lost.clone();
            let lost_flag = name_lost_flag.clone();
            *dbus_h.borrow_mut() = register_file_manager1(
                move |req| {
                    let Some(app) = app_weak.upgrade() else {
                        return;
                    };
                    let prefer_overlay =
                        wins_check.borrow().is_empty() && AppConfig::load().overlay_mode;
                    match req {
                        FileManagerRequest::ShowFolders { paths, startup_id } => {
                            let mut iter = paths.into_iter();
                            let first = iter.next().unwrap_or_else(home_dir);
                            let dir = if first.is_dir() {
                                first
                            } else {
                                first.parent().map(PathBuf::from).unwrap_or_else(home_dir)
                            };
                            let extras: Vec<PathBuf> = iter.filter(|p| p.is_dir()).collect();
                            if prefer_overlay
                                && extras.is_empty()
                                && alis_actions::open_in_alis_overlay(&dir, false, &startup_id)
                                    .is_ok()
                            {
                                return;
                            }
                            let (win, was_reused) = ensure_dbus(&app, dir.clone(), false, false);
                            if !startup_id.trim().is_empty() {
                                win.window.set_startup_id(startup_id.trim());
                            }
                            if was_reused && win.active_pane().current_dir() != dir {
                                win.open_new_tab(dir);
                                win.window.present();
                            } else {
                                win.open_folder(dir);
                            }
                            for extra in extras {
                                win.open_new_tab(extra);
                            }
                        }
                        FileManagerRequest::ShowItems { paths, startup_id } => {
                            if paths.is_empty() {
                                return;
                            }
                            if prefer_overlay
                                && paths.len() == 1
                                && alis_actions::open_in_alis_overlay(
                                    &paths[0],
                                    true,
                                    &startup_id,
                                )
                                .is_ok()
                            {
                                return;
                            }
                            let first = paths[0].clone();
                            let start = first
                                .parent()
                                .map(PathBuf::from)
                                .unwrap_or_else(home_dir);
                            let (win, _) = ensure_dbus(&app, start, false, false);
                            if !startup_id.trim().is_empty() {
                                win.window.set_startup_id(startup_id.trim());
                            }
                            win.show_items(paths);
                        }
                        FileManagerRequest::ShowItemProperties { paths, startup_id } => {
                            if paths.is_empty() {
                                return;
                            }
                            let first = paths[0].clone();
                            let start = first
                                .parent()
                                .map(PathBuf::from)
                                .unwrap_or_else(home_dir);
                            let (win, _) = ensure_dbus(&app, start, false, false);
                            if !startup_id.trim().is_empty() {
                                win.window.set_startup_id(startup_id.trim());
                            }
                            win.show_items_properties(paths);
                        }
                    }
                },
                move || {
                    // Release headless --dbus-service hold if another service takes ownership
                    // (even if name_lost fires before connect_command_line acquires the hold).
                    lost_flag.set(true);
                    *hold_drop.borrow_mut() = None;
                },
            );
        });
    }

    {
        let ensure_w = ensure_window.clone();
        let hold_cmd = dbus_hold_guard.clone();
        let name_lost_cmd = dbus_name_lost.clone();
        app.connect_command_line(move |app, cmdline| {
            let raw_args: Vec<OsString> = cmdline.arguments();
            let remote_cwd = cmdline.cwd();
            let parsed = parse_cli_args(&raw_args, remote_cwd.as_deref());

            if parsed.dbus_service
                && parsed.paths.is_empty()
                && parsed.select_path.is_none()
                && parsed.properties_path.is_none()
            {
                // Hold the application alive as a D-Bus activatable service without opening a window yet;
                // do not hold if name ownership was already lost during startup.
                if !name_lost_cmd.get() && hold_cmd.borrow().is_none() {
                    *hold_cmd.borrow_mut() = Some(app.hold());
                }
                return glib::ExitCode::SUCCESS;
            }

            if let Some(prop_path) = parsed.properties_path {
                let dir = prop_path
                    .parent()
                    .map(PathBuf::from)
                    .unwrap_or_else(home_dir);
                let (win, _) = ensure_w(app, dir, parsed.new_window, false);
                win.show_item_properties(prop_path);
                return glib::ExitCode::SUCCESS;
            }

            if let Some(sel_path) = parsed.select_path {
                let dir = sel_path
                    .parent()
                    .map(PathBuf::from)
                    .unwrap_or_else(home_dir);
                let (win, _) = ensure_w(app, dir, parsed.new_window, false);
                win.show_item(sel_path);
                return glib::ExitCode::SUCCESS;
            }

            if parsed.paths.is_empty() {
                let (win, _) = ensure_w(app, home_dir(), parsed.new_window, true);
                win.window.present();
            } else {
                let first = parsed.paths[0].clone();
                let start = if first.is_dir() {
                    first.clone()
                } else if first.exists() {
                    first.parent().map(PathBuf::from).unwrap_or_else(home_dir)
                } else {
                    nearest_existing_dir(&first)
                };
                let (win, was_reused) = ensure_w(app, start.clone(), parsed.new_window, false);
                if first.is_dir() {
                    if was_reused && win.active_pane().current_dir() != first {
                        win.open_new_tab(first);
                        win.window.present();
                    } else {
                        win.open_folder(first);
                    }
                } else if first.exists() || first.symlink_metadata().is_ok() {
                    win.show_item(first);
                } else if was_reused && win.active_pane().current_dir() != start {
                    win.open_new_tab(start);
                    win.window.present();
                } else {
                    win.open_folder(start);
                }
                for extra in parsed.paths.into_iter().skip(1) {
                    if extra.is_dir() {
                        win.open_new_tab(extra);
                    }
                }
            }
            glib::ExitCode::SUCCESS
        });
    }

    app.run()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::ffi::OsStrExt;

    #[test]
    fn cli_parser_handles_new_select_properties_and_uris() {
        let args: Vec<OsString> = vec![
            OsString::from("alis-files"),
            OsString::from("--new"),
            OsString::from("file:///tmp/my%20dir"),
        ];
        let p = parse_cli_args(&args, None);
        assert!(p.new_window);
        assert_eq!(p.paths, vec![PathBuf::from("/tmp/my dir")]);

        let args2: Vec<OsString> = vec![
            OsString::from("alis-files"),
            OsString::from("--select"),
            OsString::from("/tmp/hello.txt"),
        ];
        let p2 = parse_cli_args(&args2, None);
        assert!(!p2.new_window);
        assert_eq!(p2.select_path, Some(PathBuf::from("/tmp/hello.txt")));

        let args3: Vec<OsString> = vec![
            OsString::from("alis-files"),
            OsString::from("--dbus-service"),
        ];
        let p3 = parse_cli_args(&args3, None);
        assert!(p3.dbus_service);

        let args4: Vec<OsString> = vec![OsString::from("alis-files"), OsString::from("sub/dir")];
        let p4 = parse_cli_args(&args4, Some(std::path::Path::new("/tmp")));
        assert_eq!(p4.paths, vec![PathBuf::from("/tmp/sub/dir")]);

        let args5: Vec<OsString> = vec![
            OsString::from("alis-files"),
            OsString::from("--help"),
            OsString::from("--version"),
            OsString::from("--overlay-daemon"),
            OsString::from("--portal-service"),
        ];
        let p5 = parse_cli_args(&args5, None);
        assert!(p5.help);
        assert!(p5.version);
        assert!(p5.overlay_daemon);
        assert!(p5.portal_service);

        // Preserve intentional leading/trailing spaces in paths
        assert_eq!(
            resolve_arg_path(
                OsStr::new(" leading/trail "),
                Some(std::path::Path::new("/tmp"))
            ),
            Some(PathBuf::from("/tmp/ leading/trail "))
        );
        assert_eq!(
            resolve_arg_path(OsStr::new("/tmp/ space "), None),
            Some(PathBuf::from("/tmp/ space "))
        );

        // Preserve raw non-UTF-8 OS path bytes without lossy replacement
        let raw_bytes = b"/tmp/nonutf8_\xff_dir";
        let raw_os = OsStr::from_bytes(raw_bytes).to_os_string();
        let args6 = vec![OsString::from("alis-files"), raw_os.clone()];
        let p6 = parse_cli_args(&args6, None);
        assert_eq!(p6.paths.len(), 1);
        assert_eq!(p6.paths[0].as_os_str().as_bytes(), raw_bytes);
    }
}
