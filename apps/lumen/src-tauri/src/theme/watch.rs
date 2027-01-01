use notify::{RecommendedWatcher, RecursiveMode, Watcher};
use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::Mutex;

/// Keeps the watcher alive for as long as the app runs.
pub struct ThemeWatcher {
    _watcher: Mutex<RecommendedWatcher>,
}

impl ThemeWatcher {
    pub fn new(watcher: RecommendedWatcher) -> Self {
        Self {
            _watcher: Mutex::new(watcher),
        }
    }
}

pub fn kitty_conf_path() -> PathBuf {
    dirs::config_dir()
        .unwrap_or_default()
        .join("kitty")
        .join("kitty.conf")
}

/// Watches kitty's config folder and calls `on_change` with the new CSS variables
/// whenever they change.
pub fn watch(
    conf: PathBuf,
    on_change: impl Fn(BTreeMap<String, String>) + Send + 'static,
) -> notify::Result<RecommendedWatcher> {
    let dir = conf.parent().map(PathBuf::from).unwrap_or_default();
    let mut last = super::load(&conf).css_vars();
    let mut watcher = notify::recommended_watcher(move |res: notify::Result<notify::Event>| {
        if res.is_err() {
            return;
        }
        let vars = super::load(&conf).css_vars();
        if vars != last {
            last = vars.clone();
            on_change(vars);
        }
    })?;
    watcher.watch(&dir, RecursiveMode::NonRecursive)?;
    Ok(watcher)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{fs, sync::mpsc, time::Duration};

    #[test]
    fn reports_new_colours_when_an_included_file_changes() {
        let dir = tempfile::tempdir().unwrap();
        let conf = dir.path().join("kitty.conf");
        fs::write(&conf, "include colors.conf\n").unwrap();
        fs::write(dir.path().join("colors.conf"), "foreground #111111\n").unwrap();

        let (tx, rx) = mpsc::channel();
        let _watcher = watch(conf, move |vars| {
            let _ = tx.send(vars);
        })
        .unwrap();
        std::thread::sleep(Duration::from_millis(200));
        fs::write(dir.path().join("colors.conf"), "foreground #222222\n").unwrap();

        let vars = rx
            .recv_timeout(Duration::from_secs(5))
            .expect("no theme event");
        assert_eq!(vars["--fg"], "#222222");
    }
}
