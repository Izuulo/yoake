//! Choices from the Settings screen, saved as JSON in ~/.config/lumen/settings.json.
//! Keys are not settings: they live in the keyring.

use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Settings {
    /// Perplexity Orchestrator model id, checked against the key's catalogue.
    pub perplexity_model: String,
    /// 3 to 5
    pub results: u8,
    /// "fast" or "deep"
    pub depth: String,
    /// The user's own instructions, sent with every question; empty for none.
    pub personality: String,
}

/// Longest personality kept, in characters.
pub const PERSONALITY_MAX: usize = 4000;

impl Default for Settings {
    fn default() -> Self {
        Self {
            perplexity_model: "google/gemini-3.5-flash".into(),
            results: 4,
            depth: "fast".into(),
            personality: String::new(),
        }
    }
}

impl Settings {
    /// Replace anything out of range with the default, so a hand-edited file can't break a turn.
    pub fn sanitized(mut self) -> Self {
        let d = Self::default();
        if !matches!(self.depth.as_str(), "fast" | "deep") {
            self.depth = d.depth;
        }
        if !(3..=5).contains(&self.results) {
            self.results = d.results;
        }
        if self.personality.chars().count() > PERSONALITY_MAX {
            self.personality = self.personality.chars().take(PERSONALITY_MAX).collect();
        }
        if self.perplexity_model.trim().is_empty() {
            self.perplexity_model = d.perplexity_model;
        }
        self
    }
}

pub fn path() -> PathBuf {
    dirs::config_dir()
        .unwrap_or_else(|| PathBuf::from("."))
        .join("lumen/settings.json")
}

/// Missing or unreadable files give the defaults.
pub fn load(path: &Path) -> Settings {
    std::fs::read_to_string(path)
        .ok()
        .and_then(|text| serde_json::from_str::<Settings>(&text).ok())
        .unwrap_or_default()
        .sanitized()
}

pub fn save(path: &Path, settings: &Settings) -> std::io::Result<()> {
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    let tmp = path.with_extension("json.tmp");
    std::fs::write(&tmp, serde_json::to_string_pretty(settings)?)?;
    std::fs::rename(tmp, path)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn missing_file_gives_defaults() {
        let dir = tempfile::tempdir().unwrap();
        assert_eq!(load(&dir.path().join("nope.json")), Settings::default());
    }

    #[test]
    fn save_then_load_round_trips() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("lumen/settings.json");
        let s = Settings {
            perplexity_model: "openai/gpt-6-luna".into(),
            results: 5,
            depth: "deep".into(),
            personality: "Be terse.".into(),
        };
        save(&file, &s).unwrap();
        assert_eq!(load(&file), s);
    }

    #[test]
    fn bad_values_fall_back_and_missing_fields_default() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("settings.json");
        std::fs::write(&file, r#"{"results":40,"depth":"deep"}"#).unwrap();
        let s = load(&file);
        assert_eq!(s.results, 4);
        assert_eq!(s.depth, "deep");
        assert_eq!(s.perplexity_model, Settings::default().perplexity_model);
        std::fs::write(
            &file,
            format!(r#"{{"personality":"{}"}}"#, "p".repeat(5000)),
        )
        .unwrap();
        assert_eq!(load(&file).personality.chars().count(), PERSONALITY_MAX);
        std::fs::write(&file, "not json").unwrap();
        assert_eq!(load(&file), Settings::default());
    }

    #[test]
    fn old_files_with_exa_and_gemini_fields_still_load() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("settings.json");
        std::fs::write(
            &file,
            r#"{"search_provider":"exa","answer_provider":"gemini","gemini_model":"gemini-3.5-flash","perplexity_model":"openai/gpt-6-luna","results":5}"#,
        )
        .unwrap();
        let s = load(&file);
        assert_eq!(s.perplexity_model, "openai/gpt-6-luna");
        assert_eq!(s.results, 5);
    }
}
