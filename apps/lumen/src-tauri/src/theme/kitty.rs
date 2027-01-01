use std::collections::HashMap;
use std::path::{Path, PathBuf};

const MAX_INCLUDE_DEPTH: u8 = 4;

/// `key value` pairs from one kitty config file, without comments or blank lines.
pub fn parse_lines(text: &str) -> Vec<(String, String)> {
    text.lines()
        .map(str::trim)
        .filter(|line| !line.is_empty() && !line.starts_with('#'))
        .filter_map(|line| {
            let (key, value) = line.split_once(char::is_whitespace)?;
            Some((key.to_string(), value.trim().to_string()))
        })
        .collect()
}

/// All settings from a kitty config, following `include` lines. Later values win, as in kitty.
pub fn read_settings(path: &Path) -> HashMap<String, String> {
    let mut settings = HashMap::new();
    read_into(path, &mut settings, 0);
    settings
}

fn read_into(path: &Path, settings: &mut HashMap<String, String>, depth: u8) {
    if depth > MAX_INCLUDE_DEPTH {
        return;
    }
    let Ok(text) = std::fs::read_to_string(path) else {
        return;
    };
    let dir = path.parent().unwrap_or(Path::new("."));
    for (key, value) in parse_lines(&text) {
        if key == "include" {
            read_into(&resolve(dir, &value), settings, depth + 1);
        } else {
            settings.insert(key, value);
        }
    }
}

fn resolve(dir: &Path, value: &str) -> PathBuf {
    if let Some(rest) = value.strip_prefix("~/") {
        if let Some(home) = std::env::var_os("HOME") {
            return PathBuf::from(home).join(rest);
        }
    }
    let path = PathBuf::from(value);
    if path.is_absolute() {
        path
    } else {
        dir.join(path)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    #[test]
    fn parses_settings_and_skips_comments() {
        let text = "# comment\n\nforeground            #e2e2e2\n  color0  #45475a  \nbad\n";
        assert_eq!(
            parse_lines(text),
            vec![
                ("foreground".to_string(), "#e2e2e2".to_string()),
                ("color0".to_string(), "#45475a".to_string()),
            ]
        );
    }

    #[test]
    fn follows_relative_includes_and_later_values_win() {
        let dir = tempfile::tempdir().unwrap();
        fs::write(
            dir.path().join("colors.conf"),
            "foreground #111111\nbackground #222222\n",
        )
        .unwrap();
        fs::write(
            dir.path().join("kitty.conf"),
            "foreground #000000\ninclude colors.conf\nbackground #333333\nbackground_opacity 0.82\n",
        )
        .unwrap();
        let s = read_settings(&dir.path().join("kitty.conf"));
        assert_eq!(s["foreground"], "#111111");
        assert_eq!(s["background"], "#333333");
        assert_eq!(s["background_opacity"], "0.82");
    }

    #[test]
    fn missing_file_gives_no_settings() {
        assert!(read_settings(Path::new("/nonexistent/kitty.conf")).is_empty());
    }

    #[test]
    fn include_loops_stop() {
        let dir = tempfile::tempdir().unwrap();
        fs::write(
            dir.path().join("kitty.conf"),
            "include kitty.conf\nforeground #123456\n",
        )
        .unwrap();
        assert_eq!(
            read_settings(&dir.path().join("kitty.conf"))["foreground"],
            "#123456"
        );
    }
}
