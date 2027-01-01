use std::time::Duration;

/// Why a search or answer request failed, in terms the window can show.
/// Messages never contain keys or request headers.
#[derive(Debug, Clone, PartialEq, thiserror::Error)]
pub enum ProviderError {
    #[error("no {0} key")]
    MissingKey(&'static str),
    #[error("{0} rejected the key")]
    Rejected(&'static str),
    /// 403 with a reason, e.g. the Orchestrator needing paid credits. The key itself works.
    #[error("{provider} won't allow this: {message}")]
    Forbidden {
        provider: &'static str,
        message: String,
    },
    #[error("this model needs a higher {0} usage tier")]
    TierTooLow(&'static str),
    #[error("{0} doesn't offer that model for this key")]
    UnknownModel(&'static str),
    #[error("{provider} is rate-limiting")]
    RateLimited {
        provider: &'static str,
        retry_after: Option<Duration>,
    },
    #[error("{provider} refused the request: {message}")]
    BadRequest {
        provider: &'static str,
        message: String,
    },
    #[error("couldn't reach {0}")]
    Unreachable(&'static str),
    #[error("{0} timed out")]
    Timeout(&'static str),
    #[error("{provider} had a server error ({status})")]
    Server { provider: &'static str, status: u16 },
    #[error("answer cut off")]
    CutOff,
    /// The model spent the whole token budget (often on thinking) and wrote nothing.
    #[error("{0} ran out of tokens before writing an answer; raise the token limit")]
    OutOfTokens(&'static str),
    #[error("unexpected response from {provider}: {detail}")]
    BadResponse {
        provider: &'static str,
        detail: String,
    },
}

const MAX_MESSAGE: usize = 200;

/// Maps a non-success HTTP response to an error.
/// `retry_after` is the raw `Retry-After` header; `body` is the response text.
pub fn from_status(
    provider: &'static str,
    status: u16,
    retry_after: Option<&str>,
    body: &str,
) -> ProviderError {
    let message = error_message(body);
    match status {
        403 if !message.is_empty() => ProviderError::Forbidden { provider, message },
        401 | 403 => ProviderError::Rejected(provider),
        402 => ProviderError::TierTooLow(provider),
        404 => ProviderError::UnknownModel(provider),
        400 if mentions_model(body, &message) => ProviderError::UnknownModel(provider),
        400 | 422 => ProviderError::BadRequest { provider, message },
        429 => ProviderError::RateLimited {
            provider,
            retry_after: retry_after
                .and_then(|v| v.trim().parse::<u64>().ok())
                .map(Duration::from_secs),
        },
        500..=599 => ProviderError::Server { provider, status },
        _ => ProviderError::BadResponse {
            provider,
            detail: format!("HTTP {status}"),
        },
    }
}

/// Passes 2xx responses through; turns anything else into an error.
pub async fn check(
    provider: &'static str,
    response: reqwest::Response,
) -> Result<reqwest::Response, ProviderError> {
    let status = response.status();
    if status.is_success() {
        return Ok(response);
    }
    let retry_after = response
        .headers()
        .get(reqwest::header::RETRY_AFTER)
        .and_then(|v| v.to_str().ok())
        .map(str::to_owned);
    let body = response.text().await.unwrap_or_default();
    Err(from_status(
        provider,
        status.as_u16(),
        retry_after.as_deref(),
        &body,
    ))
}

/// Maps a transport error (no HTTP response) to an error.
pub fn from_transport(provider: &'static str, err: &reqwest::Error) -> ProviderError {
    if err.is_timeout() {
        ProviderError::Timeout(provider)
    } else {
        ProviderError::Unreachable(provider)
    }
}

/// `error.message` from a JSON error body, else a short slice of the text.
fn error_message(body: &str) -> String {
    let parsed = serde_json::from_str::<serde_json::Value>(body).ok();
    let message = parsed
        .as_ref()
        .and_then(|v| v.pointer("/error/message"))
        .and_then(|m| m.as_str())
        .unwrap_or(body)
        .trim();
    message.chars().take(MAX_MESSAGE).collect()
}

fn mentions_model(body: &str, message: &str) -> bool {
    let param_is_model = serde_json::from_str::<serde_json::Value>(body)
        .ok()
        .and_then(|v| {
            v.pointer("/error/param")
                .and_then(|p| p.as_str())
                .map(|p| p == "model")
        })
        .unwrap_or(false);
    param_is_model || message.starts_with("Invalid model")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_statuses() {
        assert_eq!(
            from_status("P", 401, None, ""),
            ProviderError::Rejected("P")
        );
        assert_eq!(
            from_status("P", 402, None, "requires usage tier 2 or higher"),
            ProviderError::TierTooLow("P")
        );
        assert_eq!(
            from_status("P", 404, None, ""),
            ProviderError::UnknownModel("P")
        );
        assert_eq!(
            from_status("P", 503, None, ""),
            ProviderError::Server {
                provider: "P",
                status: 503
            }
        );
    }

    #[test]
    fn forbidden_with_reason_is_not_a_bad_key() {
        let body = r#"{"error":{"message":"The Orchestrator API requires paid credits.","type":"restricted_api_key","code":403}}"#;
        assert_eq!(
            from_status("Perplexity", 403, None, body),
            ProviderError::Forbidden {
                provider: "Perplexity",
                message: "The Orchestrator API requires paid credits.".into()
            }
        );
        assert_eq!(
            from_status("P", 403, None, ""),
            ProviderError::Rejected("P")
        );
    }

    #[test]
    fn rate_limit_reads_retry_after() {
        assert_eq!(
            from_status("P", 429, Some("7"), ""),
            ProviderError::RateLimited {
                provider: "P",
                retry_after: Some(Duration::from_secs(7))
            }
        );
        assert_eq!(
            from_status("P", 429, Some("soon"), ""),
            ProviderError::RateLimited {
                provider: "P",
                retry_after: None
            }
        );
    }

    #[test]
    fn bad_model_on_400_is_unknown_model() {
        let body = r#"{"error":{"code":null,"message":"Invalid model 'x/y'. Permitted models…","param":"model","type":"invalid_request_error"}}"#;
        assert_eq!(
            from_status("P", 400, None, body),
            ProviderError::UnknownModel("P")
        );
    }

    #[test]
    fn other_400_keeps_short_message() {
        let body = format!(
            r#"{{"error":{{"message":"{}","param":"temperature"}}}}"#,
            "x".repeat(500)
        );
        match from_status("P", 400, None, &body) {
            ProviderError::BadRequest { message, .. } => assert_eq!(message.len(), MAX_MESSAGE),
            other => panic!("got {other:?}"),
        }
    }
}
