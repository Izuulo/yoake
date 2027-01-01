//! Minimal live check of Lumen's Perplexity providers.
//! Uses the key saved in Lumen (keyring) or PERPLEXITY_API_KEY, and never prints it.
//!
//!     cargo run --example perplexity_smoke
//!     cargo run --example perplexity_smoke -- openai/gpt-6-luna   # pick a model

use lumen_lib::answer::orchestrator::Orchestrator;
use lumen_lib::answer::{AnswerProvider, AnswerRequest, Message, Role};
use lumen_lib::keys::{resolve, Provider, SystemKeyring};
use lumen_lib::search::perplexity::PerplexitySearch;
use lumen_lib::search::{Depth, SearchProvider, SearchRequest};

const DEFAULT_MODEL: &str = "google/gemini-3.5-flash";

#[tokio::main]
async fn main() {
    let Some(key) = resolve(&SystemKeyring, Provider::Perplexity).0 else {
        eprintln!("No Perplexity key in the keyring or PERPLEXITY_API_KEY. Create a key at https://console.perplexity.ai and export it in your terminal.");
        std::process::exit(2);
    };
    let client = reqwest::Client::new();
    let search = PerplexitySearch::new(client.clone(), key.clone());
    let outcome = search
        .search(&SearchRequest {
            query: "boiling point of water at 3000 m",
            results: 3,
            depth: Depth::Fast,
        })
        .await
        .unwrap_or_else(|err| fail("search", err));
    println!(
        "search: 200, {} results, cost ${:.3}",
        outcome.sources.len(),
        outcome.cost_usd.unwrap_or(0.0)
    );
    for source in &outcome.sources {
        println!("  - {} ({} chars)", source.url, source.excerpt.len());
    }

    let orchestrator = Orchestrator::new(client, key);

    let models = match orchestrator.list_models().await {
        Ok(models) => models,
        Err(err) => fail("models", err),
    };
    println!("models: 200, {} available to this key", models.len());

    let wanted = std::env::args()
        .nth(1)
        .unwrap_or_else(|| DEFAULT_MODEL.to_string());
    let Some(model) = models.iter().find(|m| m.id == wanted) else {
        eprintln!("{wanted} is not in this key's catalog; pass one of the listed ids");
        std::process::exit(1);
    };
    println!(
        "model: {} (input ${}/1M, output ${}/1M)",
        model.id,
        model.input.unwrap_or(f64::NAN),
        model.output.unwrap_or(f64::NAN)
    );

    let messages = [
        Message {
            role: Role::System,
            content: "Reply in five words or fewer.".into(),
        },
        Message {
            role: Role::User,
            content: "Say hello to Lumen.".into(),
        },
    ];
    let mut chunks = 0;
    let mut text = String::new();
    let usage = orchestrator
        .stream(
            &AnswerRequest {
                model: &model.id,
                messages: &messages,
                max_tokens: Some(1024),
            },
            &mut |t| {
                chunks += 1;
                text.push_str(t);
            },
        )
        .await
        .unwrap_or_else(|err| fail("chat/completions", err));
    println!(
        "chat/completions: 200, {chunks} chunks, answer: {:?}",
        text.trim()
    );
    if let Some(usage) = usage {
        let cost = lumen_lib::answer::orchestrator::cost(&usage, model);
        println!(
            "usage: {} in ({} cached), {} out, cost ${:.6}",
            usage.tokens_in,
            usage.cached_tokens,
            usage.tokens_out,
            cost.unwrap_or(0.0)
        );
    }
}

fn fail(step: &str, err: lumen_lib::error::ProviderError) -> ! {
    eprintln!("{step}: {err}");
    if let lumen_lib::error::ProviderError::RateLimited {
        retry_after: Some(wait),
        ..
    } = err
    {
        eprintln!("retry after {}s", wait.as_secs());
    }
    std::process::exit(1);
}
