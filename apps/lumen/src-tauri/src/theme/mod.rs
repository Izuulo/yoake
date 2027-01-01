pub mod kitty;
pub mod watch;

use std::collections::{BTreeMap, HashMap};
use std::path::Path;

/// The kitty colours Lumen uses. Each colour is a validated `#rrggbb` string.
#[derive(Debug, Clone, PartialEq)]
pub struct Palette {
    pub background: String,
    pub background_opacity: f32,
    pub foreground: String,
    pub color1: String,
    pub color6: String,
    pub color7: String,
    pub color15: String,
    pub cursor: String,
    pub cursor_text_color: String,
}

impl Default for Palette {
    fn default() -> Self {
        Self {
            background: "#131313".into(),
            background_opacity: 0.82,
            foreground: "#e2e2e2".into(),
            color1: "#f38ba8".into(),
            color6: "#94e2d5".into(),
            color7: "#bac2de".into(),
            color15: "#a6adc8".into(),
            cursor: "#ffffff".into(),
            cursor_text_color: "#1b1b1b".into(),
        }
    }
}

const SURFACE_ALPHA: f32 = 0.72;

impl Palette {
    pub fn from_settings(settings: &HashMap<String, String>) -> Self {
        let d = Self::default();
        let colour = |key: &str, fallback: String| {
            settings
                .get(key)
                .filter(|v| parse_hex(v).is_some())
                .map(|v| v.to_lowercase())
                .unwrap_or(fallback)
        };
        Self {
            background: colour("background", d.background),
            background_opacity: settings
                .get("background_opacity")
                .and_then(|v| v.parse::<f32>().ok())
                .filter(|o| (0.0..=1.0).contains(o))
                .unwrap_or(d.background_opacity),
            foreground: colour("foreground", d.foreground),
            color1: colour("color1", d.color1),
            color6: colour("color6", d.color6),
            color7: colour("color7", d.color7),
            color15: colour("color15", d.color15),
            cursor: colour("cursor", d.cursor),
            cursor_text_color: colour("cursor_text_color", d.cursor_text_color),
        }
    }

    /// CSS custom properties for the window, keyed like `--fg`.
    pub fn css_vars(&self) -> BTreeMap<String, String> {
        [
            ("--bg", rgba(&self.background, self.background_opacity)),
            ("--fg", self.foreground.clone()),
            ("--text-2", self.color7.clone()),
            ("--muted", self.color15.clone()),
            ("--link", self.color6.clone()),
            ("--danger", self.color1.clone()),
            ("--primary", self.cursor.clone()),
            ("--ink", self.cursor_text_color.clone()),
            ("--surface", rgba(&self.cursor_text_color, SURFACE_ALPHA)),
        ]
        .into_iter()
        .map(|(k, v)| (k.to_string(), v))
        .collect()
    }
}

/// Reads kitty's config (and its includes) into a palette, falling back to defaults.
pub fn load(kitty_conf: &Path) -> Palette {
    Palette::from_settings(&kitty::read_settings(kitty_conf))
}

fn parse_hex(value: &str) -> Option<(u8, u8, u8)> {
    let hex = value.strip_prefix('#')?;
    if hex.len() != 6 {
        return None;
    }
    let n = u32::from_str_radix(hex, 16).ok()?;
    Some(((n >> 16) as u8, (n >> 8) as u8, n as u8))
}

fn rgba(hex: &str, alpha: f32) -> String {
    let (r, g, b) = parse_hex(hex).unwrap_or((0, 0, 0));
    format!("rgba({r},{g},{b},{alpha})")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn settings(pairs: &[(&str, &str)]) -> HashMap<String, String> {
        pairs
            .iter()
            .map(|(k, v)| (k.to_string(), v.to_string()))
            .collect()
    }

    #[test]
    fn defaults_match_the_spec() {
        let v = Palette::default().css_vars();
        assert_eq!(v["--bg"], "rgba(19,19,19,0.82)");
        assert_eq!(v["--fg"], "#e2e2e2");
        assert_eq!(v["--text-2"], "#bac2de");
        assert_eq!(v["--muted"], "#a6adc8");
        assert_eq!(v["--link"], "#94e2d5");
        assert_eq!(v["--danger"], "#f38ba8");
        assert_eq!(v["--primary"], "#ffffff");
        assert_eq!(v["--ink"], "#1b1b1b");
        assert_eq!(v["--surface"], "rgba(27,27,27,0.72)");
    }

    #[test]
    fn kitty_values_replace_defaults() {
        let p = Palette::from_settings(&settings(&[
            ("background", "#000010"),
            ("background_opacity", "0.5"),
            ("foreground", "#fafafa"),
            ("color6", "#00ff00"),
        ]));
        let v = p.css_vars();
        assert_eq!(v["--bg"], "rgba(0,0,16,0.5)");
        assert_eq!(v["--fg"], "#fafafa");
        assert_eq!(v["--link"], "#00ff00");
        assert_eq!(v["--muted"], "#a6adc8");
    }

    #[test]
    fn bad_values_keep_defaults() {
        let p = Palette::from_settings(&settings(&[
            ("foreground", "red"),
            ("cursor", "none"),
            ("background_opacity", "1.7"),
        ]));
        let v = p.css_vars();
        assert_eq!(v["--fg"], "#e2e2e2");
        assert_eq!(v["--primary"], "#ffffff");
        assert_eq!(v["--bg"], "rgba(19,19,19,0.82)");
    }
}
