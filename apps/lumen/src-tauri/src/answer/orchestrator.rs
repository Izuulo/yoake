//! Perplexity Orchestrator: frontier models through one key, using the
//! OpenAI-compatible Chat Completions schema.
//! Docs: https://docs.perplexity.ai/api-reference/gateway-chat-completions-post

use super::{AnswerProvider, AnswerRequest, Usage};
use crate::error::{self, ProviderError};
use crate::keys::ApiKey;
use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::time::Duration;

pub const BASE_URL: &str = "https://api.perplexity.ai/orchestrator/v1";
const PROVIDER: &str = "Perplexity";
/// Longest wait for the response headers or the next piece of the stream.
const CHUNK_TIMEOUT: Duration = Duration::from_secs(60);
const LIST_TIMEOUT: Duration = Duration::from_secs(20);

pub struct Orchestrator {
    client: reqwest::Client,
    key: ApiKey,
    base_url: String,
}

/// A model the key can call, with its prices in USD per 1M tokens.
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct ModelInfo {
    pub id: String,
    pub input: Option<f64>,
    pub output: Option<f64>,
    pub cache_read: Option<f64>,
}

impl Orchestrator {
    pub fn new(client: reqwest::Client, key: ApiKey) -> Self {
        Self::with_base_url(client, key, BASE_URL)
    }

    pub fn with_base_url(
        client: reqwest::Client,
        key: ApiKey,
        base_url: impl Into<String>,
    ) -> Self {
        Self {
            client,
            key,
            base_url: base_url.into(),
        }
    }

    /// The models this key may call (`GET /models`); the catalog is tier-aware.
    pub async fn list_models(&self) -> Result<Vec<ModelInfo>, ProviderError> {
        let response = self
            .client
            .get(format!("{}/models", self.base_url))
            .bearer_auth(self.key.expose())
            .timeout(LIST_TIMEOUT)
            .send()
            .await
            .map_err(|e| error::from_transport(PROVIDER, &e))?;
        let response = error::check(PROVIDER, response).await?;
        let body = response
            .text()
            .await
            .map_err(|e| error::from_transport(PROVIDER, &e))?;
        parse_models(&body)
    }
}

impl AnswerProvider for Orchestrator {
    async fn stream(
        &self,
        request: &AnswerRequest<'_>,
        on_text: &mut (dyn FnMut(&str) + Send),
    ) -> Result<Option<Usage>, ProviderError> {
        let send = self
            .client
            .post(format!("{}/chat/completions", self.base_url))
            .bearer_auth(self.key.expose())
            .json(&request_body(request))
            .send();
        let response = tokio::time::timeout(CHUNK_TIMEOUT, send)
            .await
            .map_err(|_| ProviderError::Timeout(PROVIDER))?
            .map_err(|e| error::from_transport(PROVIDER, &e))?;
        let response = error::check(PROVIDER, response).await?;

        let mut body = response.bytes_stream();
        let mut lines = SseLines::default();
        let mut usage = None;
        let mut wrote = false;
        let mut hit_limit = false;
        loop {
            let next = tokio::time::timeout(CHUNK_TIMEOUT, body.next())
                .await
                .map_err(|_| ProviderError::Timeout(PROVIDER))?;
            let Some(Ok(bytes)) = next else {
                // Connection closed or broke before `[DONE]`.
                return Err(ProviderError::CutOff);
            };
            for payload in lines.push(&bytes) {
                let parsed = parse_data(&payload)?;
                if let Some(text) = parsed.text.as_deref() {
                    wrote = true;
                    on_text(text);
                }
                hit_limit |= parsed.hit_limit;
                if parsed.usage.is_some() {
                    usage = parsed.usage;
                }
                if parsed.done {
                    if hit_limit && !wrote {
                        return Err(ProviderError::OutOfTokens(PROVIDER));
                    }
                    return Ok(usage);
                }
            }
        }
    }
}

pub fn request_body(request: &AnswerRequest<'_>) -> Value {
    let mut body = json!({
        "model": request.model,
        "messages": request.messages,
        "stream": true,
        "stream_options": { "include_usage": true },
    });
    if let Some(max) = request.max_tokens {
        body["max_completion_tokens"] = json!(max);
    }
    body
}

/// Splits a server-sent event stream into `data:` payloads. Buffers bytes so a
/// line (or a multi-byte character) split across network chunks stays whole.
#[derive(Default)]
pub struct SseLines {
    buf: Vec<u8>,
}

impl SseLines {
    pub fn push(&mut self, bytes: &[u8]) -> Vec<String> {
        self.buf.extend_from_slice(bytes);
        let mut payloads = Vec::new();
        while let Some(end) = self.buf.iter().position(|&b| b == b'\n') {
            let line: Vec<u8> = self.buf.drain(..=end).collect();
            let line = String::from_utf8_lossy(&line);
            let line = line.trim_end_matches(['\r', '\n']);
            if let Some(data) = line.strip_prefix("data:") {
                payloads.push(data.strip_prefix(' ').unwrap_or(data).to_string());
            }
        }
        payloads
    }
}

#[derive(Debug, Default, PartialEq)]
pub struct Parsed {
    pub text: Option<String>,
    pub usage: Option<Usage>,
    pub done: bool,
    /// `finish_reason: "length"`: the token budget ran out.
    pub hit_limit: bool,
}

#[derive(Deserialize)]
struct Chunk {
    #[serde(default)]
    choices: Vec<Choice>,
    usage: Option<RawUsage>,
    error: Option<Value>,
}

#[derive(Deserialize)]
struct Choice {
    delta: Option<Delta>,
    finish_reason: Option<String>,
}

#[derive(Deserialize)]
struct Delta {
    content: Option<String>,
}

#[derive(Deserialize)]
struct RawUsage {
    prompt_tokens: u64,
    completion_tokens: u64,
    prompt_tokens_details: Option<PromptDetails>,
}

#[derive(Deserialize)]
struct PromptDetails {
    cached_tokens: Option<u64>,
}

/// Reads one `data:` payload of a Chat Completions stream.
pub fn parse_data(payload: &str) -> Result<Parsed, ProviderError> {
    if payload.trim() == "[DONE]" {
        return Ok(Parsed {
            done: true,
            ..Parsed::default()
        });
    }
    let chunk: Chunk = serde_json::from_str(payload).map_err(|_| ProviderError::BadResponse {
        provider: PROVIDER,
        detail: "unreadable stream chunk".into(),
    })?;
    if let Some(err) = chunk.error {
        let message = err
            .get("message")
            .and_then(Value::as_str)
            .unwrap_or("stream error");
        return Err(ProviderError::BadResponse {
            provider: PROVIDER,
            detail: message.chars().take(200).collect(),
        });
    }
    let hit_limit = chunk
        .choices
        .iter()
        .any(|c| c.finish_reason.as_deref() == Some("length"));
    let text = chunk
        .choices
        .into_iter()
        .filter_map(|c| c.delta.and_then(|d| d.content))
        .filter(|t| !t.is_empty())
        .reduce(|a, b| a + &b);
    let usage = chunk.usage.map(|u| Usage {
        tokens_in: u.prompt_tokens,
        tokens_out: u.completion_tokens,
        cached_tokens: u
            .prompt_tokens_details
            .and_then(|d| d.cached_tokens)
            .unwrap_or(0),
    });
    Ok(Parsed {
        text,
        usage,
        done: false,
        hit_limit,
    })
}

#[derive(Deserialize)]
struct ModelList {
    data: Vec<RawModel>,
}

#[derive(Deserialize)]
struct RawModel {
    id: String,
    #[serde(default)]
    pricing: Value,
}

pub fn parse_models(body: &str) -> Result<Vec<ModelInfo>, ProviderError> {
    let list: ModelList = serde_json::from_str(body).map_err(|_| ProviderError::BadResponse {
        provider: PROVIDER,
        detail: "unreadable model list".into(),
    })?;
    Ok(list
        .data
        .into_iter()
        .map(|m| ModelInfo {
            input: price(&m.pricing, "input"),
            output: price(&m.pricing, "output"),
            cache_read: price(&m.pricing, "cache_read"),
            id: m.id,
        })
        .collect())
}

/// A price that may be sent as a number or a numeric string.
fn price(pricing: &Value, field: &str) -> Option<f64> {
    match pricing.get(field)? {
        Value::Number(n) => n.as_f64(),
        Value::String(s) => s.trim().parse().ok(),
        _ => None,
    }
}

/// Cost in USD of one answer. Cached input is billed at the cache-read rate
/// (falling back to the input rate); reasoning tokens are already in `tokens_out`.
pub fn cost(usage: &Usage, model: &ModelInfo) -> Option<f64> {
    let input = model.input?;
    let output = model.output?;
    let cache_read = model.cache_read.unwrap_or(input);
    let cached = usage.cached_tokens.min(usage.tokens_in);
    let uncached = usage.tokens_in - cached;
    Some(
        (uncached as f64 * input + cached as f64 * cache_read + usage.tokens_out as f64 * output)
            / 1e6,
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::answer::{Message, Role};
    use crate::test_server::{serve_once, Canned};

    fn key() -> ApiKey {
        ApiKey::new("test-key").unwrap()
    }

    fn messages() -> Vec<Message> {
        vec![
            Message {
                role: Role::System,
                content: "Be brief.".into(),
            },
            Message {
                role: Role::User,
                content: "Hi".into(),
            },
        ]
    }

    #[test]
    fn body_streams_with_usage() {
        let msgs = messages();
        let body = request_body(&AnswerRequest {
            model: "google/gemini-3.5-flash",
            messages: &msgs,
            max_tokens: Some(800),
        });
        assert_eq!(
            body,
            serde_json::json!({
                "model": "google/gemini-3.5-flash",
                "messages": [{"role": "system", "content": "Be brief."}, {"role": "user", "content": "Hi"}],
                "stream": true,
                "stream_options": {"include_usage": true},
                "max_completion_tokens": 800
            })
        );
    }

    #[test]
    fn sse_lines_split_across_chunks() {
        let mut lines = SseLines::default();
        assert!(lines.push(b"data: {\"a\"").is_empty());
        assert_eq!(
            lines.push(b":1}\r\n\r\n: keep-alive\ndata: [DONE]\n"),
            vec!["{\"a\":1}", "[DONE]"]
        );
    }

    #[test]
    fn sse_keeps_multibyte_text_split_across_chunks() {
        let mut lines = SseLines::default();
        let text = "data: 90 °C\n".as_bytes();
        let cut = text.iter().position(|&b| b == 0xC2).unwrap() + 1;
        assert!(lines.push(&text[..cut]).is_empty());
        assert_eq!(lines.push(&text[cut..]), vec!["90 °C"]);
    }

    #[test]
    fn parses_text_usage_and_done() {
        let text = parse_data(r#"{"id":"1","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"Hel"},"finish_reason":null}],"usage":null}"#).unwrap();
        assert_eq!(
            text,
            Parsed {
                text: Some("Hel".into()),
                usage: None,
                done: false,
                hit_limit: false
            }
        );

        let usage = parse_data(r#"{"id":"1","object":"chat.completion.chunk","choices":[],"usage":{"prompt_tokens":120,"completion_tokens":30,"total_tokens":150,"prompt_tokens_details":{"cached_tokens":100}}}"#).unwrap();
        assert_eq!(
            usage.usage,
            Some(Usage {
                tokens_in: 120,
                tokens_out: 30,
                cached_tokens: 100
            })
        );

        assert!(parse_data("[DONE]").unwrap().done);
    }

    #[test]
    fn error_event_mid_stream_is_reported() {
        let err = parse_data(r#"{"error":{"message":"upstream model is overloaded, please try again later","type":"server_error"}}"#).unwrap_err();
        assert!(matches!(err, ProviderError::BadResponse { .. }));
    }

    #[test]
    fn parses_model_catalog_with_number_or_string_prices() {
        let body = r#"{"object":"list","data":[
            {"id":"google/gemini-3.5-flash","object":"model","created":0,"owned_by":"perplexity","pricing":{"input":0.3,"output":2.5,"cache_read":0.03,"unit":"usd_per_1m_tokens"}},
            {"id":"perplexity/glm-5.3-flash","object":"model","created":0,"owned_by":"perplexity","pricing":{"input":"0","output":"0","unit":"usd_per_1m_tokens"}}
        ]}"#;
        let models = parse_models(body).unwrap();
        assert_eq!(models.len(), 2);
        assert_eq!(
            models[0],
            ModelInfo {
                id: "google/gemini-3.5-flash".into(),
                input: Some(0.3),
                output: Some(2.5),
                cache_read: Some(0.03)
            }
        );
        assert_eq!(models[1].input, Some(0.0));
        assert_eq!(models[1].cache_read, None);
    }

    #[test]
    fn cost_bills_cached_tokens_at_cache_rate() {
        let model = ModelInfo {
            id: "m".into(),
            input: Some(1.0),
            output: Some(4.0),
            cache_read: Some(0.1),
        };
        let usage = Usage {
            tokens_in: 1_000_000,
            tokens_out: 500_000,
            cached_tokens: 400_000,
        };
        // 600k × $1 + 400k × $0.1 + 500k × $4, per 1M
        assert!((cost(&usage, &model).unwrap() - 2.64).abs() < 1e-9);
        assert_eq!(
            cost(
                &usage,
                &ModelInfo {
                    input: None,
                    ..model
                }
            ),
            None
        );
    }

    #[tokio::test]
    async fn empty_answer_at_token_limit_is_an_error() {
        let sse = concat!(
            "data: {\"choices\":[{\"index\":0,\"delta\":{\"role\":\"assistant\",\"content\":\"\"}}]}\n\n",
            "data: {\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"length\"}]}\n\n",
            "data: {\"choices\":[],\"usage\":{\"prompt_tokens\":12,\"completion_tokens\":60}}\n\n",
            "data: [DONE]\n\n"
        );
        let (url, _request) = serve_once(Canned {
            status: 200,
            headers: vec![("content-type", "text/event-stream".to_string())],
            body: sse.into(),
        })
        .await;
        let o = Orchestrator::with_base_url(
            reqwest::Client::new(),
            ApiKey::new("test-key").unwrap(),
            &url,
        );
        let messages = [Message {
            role: Role::User,
            content: "hi".into(),
        }];
        let result = o
            .stream(
                &AnswerRequest {
                    model: "m",
                    messages: &messages,
                    max_tokens: Some(64),
                },
                &mut |_| {},
            )
            .await;
        assert_eq!(result, Err(ProviderError::OutOfTokens(PROVIDER)));
    }

    #[tokio::test]
    async fn streams_answer_from_server() {
        let sse = concat!(
            "data: {\"choices\":[{\"index\":0,\"delta\":{\"role\":\"assistant\",\"content\":\"About \"}}]}\n\n",
            "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"90 °C\"},\"finish_reason\":\"stop\"}]}\n\n",
            "data: {\"choices\":[],\"usage\":{\"prompt_tokens\":10,\"completion_tokens\":3,\"total_tokens\":13}}\n\n",
            "data: [DONE]\n\n"
        );
        let (url, request) = serve_once(Canned {
            status: 200,
            headers: vec![("content-type", "text/event-stream".into())],
            body: sse.into(),
        })
        .await;
        let provider = Orchestrator::with_base_url(reqwest::Client::new(), key(), url);
        let msgs = messages();
        let mut text = String::new();
        let usage = provider
            .stream(
                &AnswerRequest {
                    model: "google/gemini-3.5-flash",
                    messages: &msgs,
                    max_tokens: None,
                },
                &mut |t| text.push_str(t),
            )
            .await
            .unwrap();
        assert_eq!(text, "About 90 °C");
        assert_eq!(
            usage,
            Some(Usage {
                tokens_in: 10,
                tokens_out: 3,
                cached_tokens: 0
            })
        );
        let request = request.await.unwrap();
        assert!(request.starts_with("POST /chat/completions "));
        assert!(request
            .to_ascii_lowercase()
            .contains("authorization: bearer test-key"));
    }

    #[tokio::test]
    async fn stream_without_done_is_cut_off() {
        let sse = "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"Abo\"}}]}\n\n";
        let (url, _req) = serve_once(Canned {
            status: 200,
            headers: vec![],
            body: sse.into(),
        })
        .await;
        let provider = Orchestrator::with_base_url(reqwest::Client::new(), key(), url);
        let msgs = messages();
        let mut text = String::new();
        let err = provider
            .stream(
                &AnswerRequest {
                    model: "m/x",
                    messages: &msgs,
                    max_tokens: None,
                },
                &mut |t| text.push_str(t),
            )
            .await
            .unwrap_err();
        assert_eq!(err, ProviderError::CutOff);
        assert_eq!(text, "Abo");
    }

    #[tokio::test]
    async fn tier_error_before_stream() {
        let (url, _req) = serve_once(Canned {
            status: 402,
            headers: vec![],
            body: "requires usage tier 2 or higher".into(),
        })
        .await;
        let provider = Orchestrator::with_base_url(reqwest::Client::new(), key(), url);
        let msgs = messages();
        let err = provider
            .stream(
                &AnswerRequest {
                    model: "anthropic/x",
                    messages: &msgs,
                    max_tokens: None,
                },
                &mut |_| {},
            )
            .await
            .unwrap_err();
        assert_eq!(err, ProviderError::TierTooLow("Perplexity"));
    }

    #[tokio::test]
    async fn lists_models_from_server() {
        let body = r#"{"object":"list","data":[{"id":"google/gemini-3.5-flash","object":"model","created":0,"owned_by":"perplexity","pricing":{"input":0.3,"output":2.5,"cache_read":0.03,"unit":"usd_per_1m_tokens"}}]}"#;
        let (url, request) = serve_once(Canned {
            status: 200,
            headers: vec![],
            body: body.into(),
        })
        .await;
        let provider = Orchestrator::with_base_url(reqwest::Client::new(), key(), url);
        let models = provider.list_models().await.unwrap();
        assert_eq!(models[0].id, "google/gemini-3.5-flash");
        assert!(request.await.unwrap().starts_with("GET /models "));
    }
}
