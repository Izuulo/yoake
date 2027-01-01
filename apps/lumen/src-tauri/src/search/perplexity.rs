//! Perplexity Search API: ranked web results with query-relevant snippets.
//! Docs: https://docs.perplexity.ai/api-reference/search-post

use super::{Depth, SearchOutcome, SearchProvider, SearchRequest, Source};
use crate::error::{self, ProviderError};
use crate::keys::ApiKey;
use serde::Deserialize;
use serde_json::{json, Value};
use std::time::Duration;

pub const URL: &str = "https://api.perplexity.ai/search";
const PROVIDER: &str = "Perplexity";
const TIMEOUT: Duration = Duration::from_secs(20);
/// `max_results` limit for web and fast searches.
const MAX_RESULTS: u8 = 20;

pub struct PerplexitySearch {
    client: reqwest::Client,
    key: ApiKey,
    url: String,
}

impl PerplexitySearch {
    pub fn new(client: reqwest::Client, key: ApiKey) -> Self {
        Self::with_url(client, key, URL)
    }

    pub fn with_url(client: reqwest::Client, key: ApiKey, url: impl Into<String>) -> Self {
        Self {
            client,
            key,
            url: url.into(),
        }
    }
}

impl SearchProvider for PerplexitySearch {
    async fn search(&self, request: &SearchRequest<'_>) -> Result<SearchOutcome, ProviderError> {
        let response = self
            .client
            .post(&self.url)
            .bearer_auth(self.key.expose())
            .json(&request_body(request))
            .timeout(TIMEOUT)
            .send()
            .await
            .map_err(|e| error::from_transport(PROVIDER, &e))?;
        let response = error::check(PROVIDER, response).await?;
        let body = response
            .text()
            .await
            .map_err(|e| error::from_transport(PROVIDER, &e))?;
        Ok(SearchOutcome {
            sources: parse_response(&body)?,
            cost_usd: Some(price(request.depth)),
        })
    }
}

pub fn request_body(request: &SearchRequest<'_>) -> Value {
    json!({
        "query": request.query,
        "max_results": request.results.clamp(1, MAX_RESULTS),
        "search_type": match request.depth {
            Depth::Fast => "fast",
            Depth::Deep => "web",
        },
    })
}

#[derive(Deserialize)]
struct Response {
    results: Vec<RawResult>,
}

#[derive(Deserialize)]
struct RawResult {
    title: String,
    url: String,
    snippet: String,
    date: Option<String>,
}

pub fn parse_response(body: &str) -> Result<Vec<Source>, ProviderError> {
    let response: Response =
        serde_json::from_str(body).map_err(|_| ProviderError::BadResponse {
            provider: PROVIDER,
            detail: "unreadable search results".into(),
        })?;
    Ok(response
        .results
        .into_iter()
        .filter(|r| !r.snippet.trim().is_empty())
        .map(|r| Source {
            url: r.url,
            title: r.title,
            excerpt: r.snippet,
            date: r.date,
        })
        .collect())
}

/// USD per successful request: $5 per 1K for web search, $1 per 1K for fast search.
pub fn price(depth: Depth) -> f64 {
    match depth {
        Depth::Deep => 0.005,
        Depth::Fast => 0.001,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_server::{serve_once, Canned};

    fn provider(url: String) -> PerplexitySearch {
        PerplexitySearch::with_url(
            reqwest::Client::new(),
            ApiKey::new("test-key").unwrap(),
            url,
        )
    }

    #[test]
    fn body_maps_depth_and_clamps_results() {
        let fast = request_body(&SearchRequest {
            query: "boiling point at 3000m",
            results: 4,
            depth: Depth::Fast,
        });
        assert_eq!(
            fast,
            serde_json::json!({"query": "boiling point at 3000m", "max_results": 4, "search_type": "fast"})
        );
        let deep = request_body(&SearchRequest {
            query: "q",
            results: 99,
            depth: Depth::Deep,
        });
        assert_eq!(deep["max_results"], 20);
        assert_eq!(deep["search_type"], "web");
    }

    #[test]
    fn parses_results_and_skips_empty_snippets() {
        let body = r#"{"id":"s1","results":[
            {"title":"Boiling point","url":"https://example.org/a","snippet":"About 90 °C at 3000 m.","date":"2025-01-02","last_updated":null},
            {"title":"Empty","url":"https://example.org/b","snippet":"  "}
        ]}"#;
        let sources = parse_response(body).unwrap();
        assert_eq!(
            sources,
            vec![Source {
                url: "https://example.org/a".into(),
                title: "Boiling point".into(),
                excerpt: "About 90 °C at 3000 m.".into(),
                date: Some("2025-01-02".into()),
            }]
        );
    }

    #[test]
    fn price_per_request_by_depth() {
        assert_eq!(price(Depth::Deep), 0.005);
        assert_eq!(price(Depth::Fast), 0.001);
    }

    #[tokio::test]
    async fn searches_against_server() {
        let body =
            r#"{"id":"s1","results":[{"title":"T","url":"https://example.org","snippet":"S"}]}"#;
        let (url, request) = serve_once(Canned {
            status: 200,
            headers: vec![],
            body: body.into(),
        })
        .await;
        let outcome = provider(url)
            .search(&SearchRequest {
                query: "q",
                results: 3,
                depth: Depth::Fast,
            })
            .await
            .unwrap();
        assert_eq!(outcome.sources.len(), 1);
        assert_eq!(outcome.cost_usd, Some(0.001));
        let request = request.await.unwrap();
        assert!(request.starts_with("POST / "));
        assert!(request
            .to_ascii_lowercase()
            .contains("authorization: bearer test-key"));
        assert!(request.contains(r#""search_type":"fast""#));
    }

    #[tokio::test]
    async fn rate_limit_carries_retry_after() {
        let (url, _req) = serve_once(Canned {
            status: 429,
            headers: vec![("retry-after", "3".into())],
            body: "{}".into(),
        })
        .await;
        let err = provider(url)
            .search(&SearchRequest {
                query: "q",
                results: 3,
                depth: Depth::Fast,
            })
            .await
            .unwrap_err();
        assert_eq!(
            err,
            ProviderError::RateLimited {
                provider: "Perplexity",
                retry_after: Some(Duration::from_secs(3))
            }
        );
    }
}
