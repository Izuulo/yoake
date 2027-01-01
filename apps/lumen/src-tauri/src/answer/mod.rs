pub mod orchestrator;

use crate::error::ProviderError;
use serde::Serialize;
use std::future::Future;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Role {
    System,
    User,
    Assistant,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Message {
    pub role: Role,
    pub content: String,
}

#[derive(Debug, Clone)]
pub struct AnswerRequest<'a> {
    pub model: &'a str,
    pub messages: &'a [Message],
    pub max_tokens: Option<u32>,
}

/// Token counts for one answer. `tokens_in` includes `cached_tokens`.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize)]
pub struct Usage {
    pub tokens_in: u64,
    pub tokens_out: u64,
    pub cached_tokens: u64,
}

pub trait AnswerProvider {
    /// Streams the answer, calling `on_text` for each piece of text as it arrives.
    /// Returns the usage the provider reported, if any. Dropping the future stops the request.
    fn stream(
        &self,
        request: &AnswerRequest<'_>,
        on_text: &mut (dyn FnMut(&str) + Send),
    ) -> impl Future<Output = Result<Option<Usage>, ProviderError>> + Send;
}
