pub mod perplexity;

use crate::error::ProviderError;
use serde::Serialize;
use std::future::Future;

/// One web page found for a question.
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Source {
    pub url: String,
    pub title: String,
    /// Page text or query-relevant snippet the answer is written from.
    pub excerpt: String,
    /// Publication date as `YYYY-MM-DD`, when known.
    pub date: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Depth {
    Fast,
    Deep,
}

#[derive(Debug, Clone)]
pub struct SearchRequest<'a> {
    pub query: &'a str,
    pub results: u8,
    pub depth: Depth,
}

#[derive(Debug, Clone, PartialEq)]
pub struct SearchOutcome {
    pub sources: Vec<Source>,
    /// What this search cost, when the provider's price is known without user input.
    pub cost_usd: Option<f64>,
}

pub trait SearchProvider {
    fn search(
        &self,
        request: &SearchRequest<'_>,
    ) -> impl Future<Output = Result<SearchOutcome, ProviderError>> + Send;
}
