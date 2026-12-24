use crate::protocol::{Emitter, Event, WallFolder};
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command as ProcCommand, Stdio};
use std::thread;

fn expand_dir(raw: &str) -> PathBuf {
    let resolved = if let Some(rest) = raw.strip_prefix("~/") {
        if let Ok(home) = env::var("HOME") {
            PathBuf::from(home).join(rest)
        } else {
            PathBuf::from(raw)
        }
    } else {
        PathBuf::from(raw)
    };

    if resolved.is_dir() {
        return resolved;
    }
    if let Ok(home) = env::var("HOME") {
        let fallback = PathBuf::from(home).join("Pictures");
        if fallback.is_dir() {
            return fallback;
        }
    }
    resolved
}

fn is_image_file(path: &Path) -> bool {
    if !path.is_file() {
        return false;
    }
    let Some(ext) = path.extension().and_then(|e| e.to_str()) else {
        return false;
    };
    matches!(
        ext.to_ascii_lowercase().as_str(),
        "png" | "jpg" | "jpeg" | "webp" | "avif"
    )
}

fn first_image_in_dir(dir: &Path) -> String {
    let Ok(entries) = fs::read_dir(dir) else {
        return String::new();
    };
    let mut imgs: Vec<PathBuf> = entries
        .flatten()
        .map(|e| e.path())
        .filter(|p| is_image_file(p))
        .collect();
    imgs.sort();
    imgs.into_iter()
        .next()
        .map(|p| p.to_string_lossy().to_string())
        .unwrap_or_default()
}

/// Instant native `std::fs` folder + preview scanner (replaces `bash -c find` + leaking QML Process loop).
pub fn scan_folders(raw_dir: String, emitter: Emitter) {
    thread::spawn(move || {
        let base = expand_dir(&raw_dir);
        let mut dirs: Vec<PathBuf> = fs::read_dir(&base)
            .ok()
            .into_iter()
            .flatten()
            .flatten()
            .map(|e| e.path())
            .filter(|p| p.is_dir())
            .collect();
        dirs.sort();

        let folders: Vec<WallFolder> = dirs
            .into_iter()
            .map(|d| {
                let name = d
                    .file_name()
                    .map(|n| n.to_string_lossy().to_string())
                    .unwrap_or_default();
                let preview = first_image_in_dir(&d);
                WallFolder {
                    path: d.to_string_lossy().to_string(),
                    name,
                    preview,
                }
            })
            .collect();

        emitter.emit(&Event::WallFolders {
            base_dir: base.to_string_lossy().to_string(),
            folders,
        });
    });
}

/// Instant native `std::fs` image scanner for a selected folder.
pub fn scan_images(folder: String, emitter: Emitter) {
    thread::spawn(move || {
        let dir = expand_dir(&folder);
        let mut imgs: Vec<String> = fs::read_dir(&dir)
            .ok()
            .into_iter()
            .flatten()
            .flatten()
            .map(|e| e.path())
            .filter(|p| is_image_file(p))
            .map(|p| p.to_string_lossy().to_string())
            .collect();
        imgs.sort();

        emitter.emit(&Event::WallImages {
            folder: dir.to_string_lossy().to_string(),
            images: imgs,
        });
    });
}

/// Applies wallpaper via `awww` (with `swww` fallback) asynchronously.
pub fn apply_wallpaper(path: String) {
    if path.is_empty() {
        return;
    }
    thread::spawn(move || {
        let args = [
            "img",
            path.as_str(),
            "--transition-type",
            "grow",
            "--transition-pos",
            "top",
            "--transition-fps",
            "60",
        ];
        let ok = ProcCommand::new("awww")
            .args(args)
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .map(|s| s.success())
            .unwrap_or(false);

        if !ok {
            let _ = ProcCommand::new("swww")
                .args(args)
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
    });
}
