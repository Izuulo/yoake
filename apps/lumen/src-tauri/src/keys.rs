use std::fmt;

/// The services Lumen holds keys for.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Provider {
    Perplexity,
}

impl Provider {
    pub fn name(self) -> &'static str {
        match self {
            Provider::Perplexity => "Perplexity",
        }
    }

    pub fn env_var(self) -> &'static str {
        match self {
            Provider::Perplexity => "PERPLEXITY_API_KEY",
        }
    }
}

/// An API key. Its `Debug` output never shows the key.
#[derive(Clone, PartialEq, Eq)]
pub struct ApiKey(String);

impl ApiKey {
    pub fn new(key: impl Into<String>) -> Option<Self> {
        let key = key.into().trim().to_string();
        (!key.is_empty()).then_some(Self(key))
    }

    pub fn expose(&self) -> &str {
        &self.0
    }
}

impl fmt::Debug for ApiKey {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("ApiKey(…)")
    }
}

/// The key from the provider's environment variable, if set.
pub fn env_key(provider: Provider) -> Option<ApiKey> {
    std::env::var(provider.env_var()).ok().and_then(ApiKey::new)
}

impl Provider {
    pub const ALL: [Provider; 1] = [Provider::Perplexity];

    /// Lower-case id used by the window ("perplexity").
    pub fn id(self) -> &'static str {
        match self {
            Provider::Perplexity => "perplexity",
        }
    }

    pub fn from_id(id: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|p| p.id() == id)
    }
}

/// Where keys are saved. The real one is the system keyring; tests use memory.
pub trait KeyStore: Send + Sync {
    fn get(&self, provider: Provider) -> Result<Option<ApiKey>, String>;
    fn set(&self, provider: Provider, key: &ApiKey) -> Result<(), String>;
    fn delete(&self, provider: Provider) -> Result<(), String>;
}

/// The Secret Service keyring (KWallet on KDE). Keys never touch disk in Lumen.
pub struct SystemKeyring;

const SERVICE: &str = "lumen";

impl SystemKeyring {
    fn entry(provider: Provider) -> Result<keyring::Entry, String> {
        keyring::Entry::new(SERVICE, provider.id()).map_err(|e| e.to_string())
    }
}

impl KeyStore for SystemKeyring {
    fn get(&self, provider: Provider) -> Result<Option<ApiKey>, String> {
        match Self::entry(provider)?.get_password() {
            Ok(key) => Ok(ApiKey::new(key)),
            Err(keyring::Error::NoEntry) => Ok(None),
            Err(e) => Err(e.to_string()),
        }
    }

    fn set(&self, provider: Provider, key: &ApiKey) -> Result<(), String> {
        Self::entry(provider)?
            .set_password(key.expose())
            .map_err(|e| e.to_string())
    }

    fn delete(&self, provider: Provider) -> Result<(), String> {
        match Self::entry(provider)?.delete_credential() {
            Ok(()) | Err(keyring::Error::NoEntry) => Ok(()),
            Err(e) => Err(e.to_string()),
        }
    }
}

/// Where a provider's key comes from, as shown in the Keys tab.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize)]
#[serde(rename_all = "snake_case")]
pub enum KeySource {
    Keyring,
    Env,
    NotSet,
    /// The keyring could not be read and there is no environment variable.
    Unavailable,
}

/// The key to use: the keyring first, then the environment variable.
pub fn resolve(store: &dyn KeyStore, provider: Provider) -> (Option<ApiKey>, KeySource) {
    match store.get(provider) {
        Ok(Some(key)) => (Some(key), KeySource::Keyring),
        stored => match env_key(provider) {
            Some(key) => (Some(key), KeySource::Env),
            None if stored.is_err() => (None, KeySource::Unavailable),
            None => (None, KeySource::NotSet),
        },
    }
}

/// In-memory store for tests.
#[cfg(test)]
#[derive(Default)]
pub struct MemoryStore(
    pub std::sync::Mutex<std::collections::HashMap<&'static str, String>>,
    pub bool,
);

#[cfg(test)]
impl KeyStore for MemoryStore {
    fn get(&self, provider: Provider) -> Result<Option<ApiKey>, String> {
        if self.1 {
            return Err("locked".into());
        }
        Ok(self
            .0
            .lock()
            .unwrap()
            .get(provider.id())
            .cloned()
            .and_then(ApiKey::new))
    }
    fn set(&self, provider: Provider, key: &ApiKey) -> Result<(), String> {
        self.0
            .lock()
            .unwrap()
            .insert(provider.id(), key.expose().to_string());
        Ok(())
    }
    fn delete(&self, provider: Provider) -> Result<(), String> {
        self.0.lock().unwrap().remove(provider.id());
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn debug_hides_the_key() {
        let key = ApiKey::new("pplx-secret").unwrap();
        assert_eq!(format!("{key:?}"), "ApiKey(…)");
        assert_eq!(key.expose(), "pplx-secret");
    }

    // These skip themselves if PERPLEXITY_API_KEY happens to be set in the shell.
    fn env_unset() -> bool {
        env_key(Provider::Perplexity).is_none()
    }

    #[test]
    fn keyring_wins_and_delete_falls_back() {
        if !env_unset() {
            return;
        }
        let store = MemoryStore::default();
        assert_eq!(resolve(&store, Provider::Perplexity).1, KeySource::NotSet);
        store
            .set(Provider::Perplexity, &ApiKey::new("pplx-1").unwrap())
            .unwrap();
        let (key, source) = resolve(&store, Provider::Perplexity);
        assert_eq!(
            (key.unwrap().expose(), source),
            ("pplx-1", KeySource::Keyring)
        );
        store.delete(Provider::Perplexity).unwrap();
        assert_eq!(resolve(&store, Provider::Perplexity).1, KeySource::NotSet);
    }

    #[test]
    fn locked_keyring_is_unavailable() {
        if !env_unset() {
            return;
        }
        let store = MemoryStore(Default::default(), true);
        assert_eq!(
            resolve(&store, Provider::Perplexity).1,
            KeySource::Unavailable
        );
    }

    #[test]
    fn ids_round_trip() {
        for p in Provider::ALL {
            assert_eq!(Provider::from_id(p.id()), Some(p));
        }
        assert_eq!(Provider::from_id("exa"), None);
    }

    #[test]
    fn blank_keys_are_none() {
        assert!(ApiKey::new("   ").is_none());
        assert_eq!(ApiKey::new(" k \n").unwrap().expose(), "k");
    }
}
