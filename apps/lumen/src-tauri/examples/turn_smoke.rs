//! Live end-to-end turn against Perplexity (search + Orchestrator), with the
//! model from settings. Prints events with the answer text; never the key.
//! Run: cargo run --example turn_smoke -- "your question"

use lumen_lib::keys::{resolve, Provider, SystemKeyring};
use lumen_lib::pipeline::{run_turn, TurnConfig, TurnEvent, TurnRecord};
use lumen_lib::{
    answer::orchestrator::Orchestrator, search::perplexity::PerplexitySearch, search::Depth,
    settings,
};

#[tokio::main]
async fn main() {
    let question = std::env::args()
        .nth(1)
        .unwrap_or("What is the boiling point of water at 3000 m?".into());
    let (Some(key), source) = resolve(&SystemKeyring, Provider::Perplexity) else {
        eprintln!("No Perplexity key in the keyring or PERPLEXITY_API_KEY");
        std::process::exit(1);
    };
    eprintln!("key from {source:?}");
    let s = settings::load(&settings::path());
    let client = reqwest::Client::new();
    let search = PerplexitySearch::new(client.clone(), key.clone());
    let answer = Orchestrator::new(client, key);
    let config = TurnConfig {
        model: &s.perplexity_model,
        results: s.results,
        depth: Depth::Fast,
        personality: &s.personality,
        files: &[],
    };
    eprintln!("model {}", s.perplexity_model);
    let start = std::time::Instant::now();
    let mut chunks = 0;
    let mut record = TurnRecord::default();
    run_turn(
        &search,
        &answer,
        &config,
        &[],
        &question,
        &mut record,
        &mut |e| match e {
            TurnEvent::Chunk { .. } => chunks += 1,
            TurnEvent::Sources { sources } => {
                eprintln!("{:?} sources:", start.elapsed());
                for s in sources {
                    eprintln!("  {} ({} chars)", s.url, s.excerpt.len());
                }
            }
            TurnEvent::Done { answer, usage } => {
                eprintln!(
                    "{:?} done after {chunks} chunks, usage {usage:?}\n\n{answer}",
                    start.elapsed()
                );
            }
            other => eprintln!("{:?} {other:?}", start.elapsed()),
        },
    )
    .await;
    eprintln!("record {record:?}");
}
