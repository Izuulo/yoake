//! One question answered with Perplexity: search, then the Orchestrator.
//! Shared by the window and `lumen ask`.

use crate::answer::orchestrator::{ModelInfo, Orchestrator};
use crate::{error, keys, pipeline, search, settings, store};
use futures_util::future::{AbortRegistration, Abortable};
use std::sync::Mutex;
use std::time::Duration;

/// Orchestrator prices, fetched once per process for working out turn costs.
#[derive(Default)]
pub struct PriceCache(Mutex<Option<Vec<ModelInfo>>>);

impl PriceCache {
    /// The model's prices, fetching the catalogue once if it isn't cached yet.
    async fn price_of(&self, answer: &Orchestrator, model: &str) -> Option<ModelInfo> {
        let find = |list: &Vec<ModelInfo>| list.iter().find(|m| m.id == model).cloned();
        if let Some(list) = self.0.lock().unwrap().as_ref() {
            return find(list);
        }
        let list = answer.list_models().await.ok()?;
        let found = find(&list);
        *self.0.lock().unwrap() = Some(list);
        found
    }
}

/// How long a turn waits for model prices before saving its cost as unknown.
const PRICE_TIMEOUT: Duration = Duration::from_secs(3);

/// A price lookup that gives up after `limit`, as if it had failed.
async fn price_within(
    limit: Duration,
    lookup: impl std::future::Future<Output = Option<ModelInfo>>,
) -> Option<ModelInfo> {
    tokio::time::timeout(limit, lookup).await.ok().flatten()
}

pub fn key_for(p: keys::Provider) -> Result<keys::ApiKey, error::ProviderError> {
    keys::resolve(&keys::SystemKeyring, p)
        .0
        .ok_or(error::ProviderError::MissingKey(p.name()))
}

/// Unix seconds.
pub fn now() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

/// The search depth for a turn: a one-off `over` ("fast"/"deep") if valid, else the saved one.
pub fn pick_depth(saved: &str, over: Option<&str>) -> search::Depth {
    let parse = |s: &str| match s {
        "deep" => Some(search::Depth::Deep),
        "fast" => Some(search::Depth::Fast),
        _ => None,
    };
    over.and_then(parse)
        .or_else(|| parse(saved))
        .unwrap_or(search::Depth::Fast)
}

/// Searches and answers with Perplexity, emitting the turn's events. Returns
/// what it used once it has searched or asked the model (small talk skips the
/// search), whether it finished, failed or was stopped.
pub async fn answer(
    question: &str,
    history: &[pipeline::PastTurn],
    files: &[pipeline::Attachment],
    depth: Option<&str>,
    stop: AbortRegistration,
    prices: &PriceCache,
    emit: &mut (dyn FnMut(pipeline::TurnEvent) + Send),
) -> Option<store::UsageRow> {
    let s = settings::load(&settings::path());
    let key = match key_for(keys::Provider::Perplexity) {
        Ok(key) => key,
        Err(err) => {
            emit(pipeline::TurnEvent::from_error(&err));
            return None;
        }
    };
    let client = reqwest::Client::new();
    let search = search::perplexity::PerplexitySearch::new(client.clone(), key.clone());
    let answer = Orchestrator::new(client, key);
    let config = pipeline::TurnConfig {
        model: &s.perplexity_model,
        results: s.results,
        depth: pick_depth(&s.depth, depth),
        personality: &s.personality,
        files,
    };
    let mut record = pipeline::TurnRecord::default();
    let turn = pipeline::run_turn(
        &search,
        &answer,
        &config,
        history,
        question,
        &mut record,
        emit,
    );
    let stopped = Abortable::new(turn, stop).await.is_err();

    if !record.searched && record.prompt_chars == 0 {
        return None;
    }
    // Small talk costs nothing to search.
    let search_cost = if record.searched {
        record.search_cost
    } else {
        Some(0.0)
    };
    let usage = record.usage_or_estimate();
    let answer_cost = match &usage {
        None => Some(0.0),
        // A stopped turn doesn't wait on the network for prices.
        Some(_) if stopped => None,
        Some((u, _)) => price_within(PRICE_TIMEOUT, prices.price_of(&answer, &s.perplexity_model))
            .await
            .and_then(|m| crate::answer::orchestrator::cost(u, &m)),
    };
    let (u, estimated) = usage.unwrap_or_default();
    Some(store::UsageRow {
        at: now(),
        is_follow_up: !history.is_empty(),
        search_provider: "perplexity".into(),
        answer_provider: "perplexity".into(),
        model: s.perplexity_model.clone(),
        searches: record.searched as u32,
        pages: record.pages,
        tokens_in: u.tokens_in,
        tokens_out: u.tokens_out,
        cached_tokens: u.cached_tokens,
        estimated,
        cost_usd: search_cost.zip(answer_cost).map(|(a, b)| a + b),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_override_beats_the_saved_depth() {
        assert_eq!(pick_depth("fast", Some("deep")), search::Depth::Deep);
        assert_eq!(pick_depth("deep", Some("fast")), search::Depth::Fast);
        assert_eq!(pick_depth("deep", None), search::Depth::Deep);
        assert_eq!(pick_depth("fast", Some("bogus")), search::Depth::Fast);
    }

    #[tokio::test]
    async fn a_stalled_price_lookup_counts_as_failed() {
        let stalled = std::future::pending::<Option<ModelInfo>>();
        assert!(price_within(Duration::from_millis(20), stalled)
            .await
            .is_none());
    }

    #[tokio::test]
    async fn a_quick_failed_lookup_is_still_none() {
        assert!(price_within(Duration::from_secs(1), async { None })
            .await
            .is_none());
    }
}

/// A short title for a new chat from its first question and answer, made by the
/// answer model. `None` without a key or when the model doesn't give one.
pub async fn title(question: &str, first_answer: &str) -> Option<String> {
    let s = settings::load(&settings::path());
    let key = key_for(keys::Provider::Perplexity).ok()?;
    let answer = Orchestrator::new(reqwest::Client::new(), key);
    pipeline::make_title(&answer, &s.perplexity_model, question, first_answer).await
}
