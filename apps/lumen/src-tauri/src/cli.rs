//! `lumen ask` and `lumen open`: the command line Spotlight (or any launcher) talks to.

use crate::pipeline::{PastTurn, Transcript, TurnEvent};
use crate::{store, turn};
use futures_util::future::AbortHandle;
use serde::Serialize;
use std::io::Write;

pub const USAGE: &str = "Usage:
  lumen                          open the window
  lumen ask <question>           answer on stdout as JSON lines, and save the chat
  lumen ask --in <id> <question> ask a follow-up in a saved chat
  lumen open <conversation-id>   show a saved chat in the window
  lumen open --ask <question>    ask a question in the window
  lumen open --settings          open the window's settings";

/// What the command line asks for.
#[derive(Debug, PartialEq)]
pub enum Command {
    /// Run (or focus) the window, then show something in it.
    Window(Option<Launch>),
    /// Answer headless with JSON lines, as a new chat or a follow-up in `conversation`.
    Ask {
        question: String,
        conversation: Option<i64>,
    },
}

/// What the window should show once it's up. Sent to the window as is.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum Launch {
    Open { id: i64 },
    Ask { question: String },
    Settings,
}

/// Parses the arguments after the program name.
pub fn parse(args: &[String]) -> Result<Command, String> {
    let question = |words: &[String]| words.join(" ").trim().to_string();
    let Some((command, rest)) = args.split_first() else {
        return Ok(Command::Window(None));
    };
    match command.as_str() {
        "ask" => {
            let (conversation, words) = match rest {
                [flag, id, words @ ..] if flag == "--in" => (Some(conversation_id(id)?), words),
                [flag] if flag == "--in" => {
                    return Err("lumen ask --in needs a conversation id".into())
                }
                words => (None, words),
            };
            match question(words) {
                q if q.is_empty() => Err("lumen ask needs a question".into()),
                q => Ok(Command::Ask {
                    question: q,
                    conversation,
                }),
            }
        }
        "open" => match rest {
            [flag] if flag == "--settings" => Ok(Command::Window(Some(Launch::Settings))),
            [flag, words @ ..] if flag == "--ask" => match question(words) {
                q if q.is_empty() => Err("lumen open --ask needs a question".into()),
                q => Ok(Command::Window(Some(Launch::Ask { question: q }))),
            },
            [id] => conversation_id(id).map(|id| Command::Window(Some(Launch::Open { id }))),
            _ => Err("lumen open needs a conversation id, --ask <question> or --settings".into()),
        },
        other => Err(format!("Unknown command: {other}")),
    }
}

fn conversation_id(id: &str) -> Result<i64, String> {
    id.parse::<i64>()
        .ok()
        .filter(|&n| n > 0)
        .ok_or_else(|| format!("Not a conversation id: {id}"))
}

/// The earlier turns a follow-up sends as history: answered ones, the last four,
/// as the window sends them.
pub fn past_turns(saved: &[store::SavedTurn]) -> Vec<PastTurn> {
    let answered: Vec<_> = saved
        .iter()
        .filter(|t| !t.answer.trim().is_empty() && (t.status == "done" || t.status == "stopped"))
        .collect();
    answered[answered.len().saturating_sub(4)..]
        .iter()
        .map(|t| PastTurn {
            question: t.question.clone(),
            answer: t.answer.clone(),
            sources: serde_json::from_value(t.sources.clone()).unwrap_or_default(),
        })
        .collect()
}

/// Writes a turn's events as JSON lines, one per line and flushed, and
/// remembers what they showed so the turn can be saved.
pub struct Lines<W: Write> {
    out: W,
    pub transcript: Transcript,
}

#[derive(Serialize)]
struct Saved {
    r#type: &'static str,
    conversation: Option<i64>,
}

impl<W: Write> Lines<W> {
    pub fn new(out: W) -> Self {
        Self {
            out,
            transcript: Transcript::default(),
        }
    }

    pub fn event(&mut self, event: &TurnEvent) {
        self.transcript.observe(event);
        self.write(event);
    }

    /// The last line: which conversation the turn was saved as, if any.
    pub fn saved(&mut self, conversation: Option<i64>) {
        self.write(&Saved {
            r#type: "saved",
            conversation,
        });
    }

    pub fn into_inner(self) -> W {
        self.out
    }

    fn write(&mut self, value: &impl Serialize) {
        // If the launcher went away, keep going: the turn still gets saved.
        if let Ok(line) = serde_json::to_string(value) {
            let _ = writeln!(self.out, "{line}");
            let _ = self.out.flush();
        }
    }
}

/// Saves the ended turn at `position` in the conversation, with its usage.
/// None when there's no database or it couldn't be written.
pub fn save(
    conn: Option<&mut rusqlite::Connection>,
    conversation_id: i64,
    position: u32,
    question: &str,
    at: i64,
    transcript: &Transcript,
    usage: Option<&store::UsageRow>,
) -> Option<i64> {
    let end = transcript.turn_end();
    match store::save_finished_turn(conn?, conversation_id, position, question, at, &end, usage) {
        Ok(()) => Some(conversation_id),
        Err(err) => {
            let _ = writeln!(std::io::stderr(), "lumen: couldn't save the chat: {err}");
            None
        }
    }
}

/// `lumen ask`: answers on stdout as JSON lines, then saves the chat. With a
/// `conversation`, it's a follow-up: the saved turns go along as history and the
/// new turn is added after them.
/// SIGTERM or Ctrl+C stops the turn, which is then saved as `stopped`.
/// Returns the exit code.
pub fn ask(question: String, conversation: Option<i64>) -> i32 {
    let runtime = match tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()
    {
        Ok(rt) => rt,
        Err(err) => {
            let _ = writeln!(std::io::stderr(), "lumen: couldn't start: {err}");
            return 1;
        }
    };
    runtime.block_on(async move {
        let (handle, stop) = AbortHandle::new_pair();
        tokio::spawn(async move {
            stop_signal().await;
            handle.abort();
        });
        let mut conn = store::open(&store::path())
            .map_err(|err| {
                let _ = writeln!(
                    std::io::stderr(),
                    "lumen: couldn't open the database: {err}"
                );
            })
            .ok();
        let at = turn::now();
        let conversation_id = conversation.unwrap_or_else(now_ms);
        let earlier = match (&conn, conversation) {
            (Some(c), Some(id)) => store::load_conversation(c, id).unwrap_or_default(),
            _ => Vec::new(),
        };
        let history = past_turns(&earlier);
        // Asking again after an error replaces the error turn, as a retry in the window does.
        let position = match earlier.last() {
            Some(last) if last.status == "error" && last.question == question => earlier.len() - 1,
            _ => earlier.len(),
        };
        let prices = turn::PriceCache::default();
        let mut lines = Lines::new(std::io::stdout());
        let usage = {
            let mut emit = |event: TurnEvent| lines.event(&event);
            turn::answer(&question, &history, &[], None, stop, &prices, &mut emit).await
        };
        let saved = save(
            conn.as_mut(),
            conversation_id,
            position as u32,
            &question,
            at,
            &lines.transcript,
            usage.as_ref(),
        );
        lines.saved(saved);
        // A new chat's first answer: swap its first-question title for a short one.
        // Spotlight is already done with the turn by now, so this doesn't hold it up.
        let end = lines.transcript.turn_end();
        if let (Some(id), Some(c), 0, "done") = (saved, conn.as_ref(), position, end.status) {
            if let Some(title) = turn::title(&question, &end.answer).await {
                if let Err(err) = store::set_auto_title(c, id, &question, &title) {
                    let _ = writeln!(std::io::stderr(), "lumen: couldn't title the chat: {err}");
                }
            }
        }
        0
    })
}

/// A new conversation id: unix milliseconds, as the window makes them.
fn now_ms() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

/// Resolves on SIGTERM (Spotlight's Esc) or SIGINT (Ctrl+C in a terminal).
async fn stop_signal() {
    use tokio::signal::unix::{signal, SignalKind};
    match signal(SignalKind::terminate()) {
        Ok(mut term) => tokio::select! {
            _ = term.recv() => {}
            _ = tokio::signal::ctrl_c() => {}
        },
        Err(_) => {
            let _ = tokio::signal::ctrl_c().await;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn args(a: &[&str]) -> Vec<String> {
        a.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn no_arguments_opens_the_window() {
        assert_eq!(parse(&[]), Ok(Command::Window(None)));
    }

    #[test]
    fn ask_joins_the_words_of_the_question() {
        assert_eq!(
            parse(&args(&["ask", "how", "tall", "is everest"])),
            Ok(Command::Ask {
                question: "how tall is everest".into(),
                conversation: None
            })
        );
    }

    #[test]
    fn ask_in_continues_a_saved_chat() {
        assert_eq!(
            parse(&args(&["ask", "--in", "1733400000000", "and", "k2?"])),
            Ok(Command::Ask {
                question: "and k2?".into(),
                conversation: Some(1733400000000)
            })
        );
        for bad in [
            &["ask", "--in"][..],
            &["ask", "--in", "7"],
            &["ask", "--in", "abc", "q"],
            &["ask", "--in", "0", "q"],
        ] {
            assert!(parse(&args(bad)).is_err(), "{bad:?} should be rejected");
        }
    }

    fn saved_turn(question: &str, answer: &str, status: &str) -> crate::store::SavedTurn {
        crate::store::SavedTurn {
            position: 0,
            question: question.into(),
            answer: answer.into(),
            sources: serde_json::json!([{"url": "https://a.com", "title": "A"}]),
            files: serde_json::json!([]),
            status: status.into(),
            error_kind: None,
            error_message: None,
            created_at: 0,
        }
    }

    #[test]
    fn history_is_the_last_four_answered_turns() {
        let saved = vec![
            saved_turn("q1", "a1", "done"),
            saved_turn("q2", "a2", "stopped"),
            saved_turn("q3", "", "error"),
            saved_turn("q4", "a4", "done"),
            saved_turn("q5", "a5", "done"),
            saved_turn("q6", "a6", "done"),
        ];
        let past = past_turns(&saved);
        let questions: Vec<_> = past.iter().map(|t| t.question.as_str()).collect();
        assert_eq!(questions, ["q2", "q4", "q5", "q6"]);
        assert_eq!(past[0].sources[0].url, "https://a.com");
    }

    #[test]
    fn ask_needs_a_question() {
        assert!(parse(&args(&["ask"])).is_err());
        assert!(parse(&args(&["ask", "  "])).is_err());
    }

    #[test]
    fn open_takes_an_id_a_question_or_settings() {
        assert_eq!(
            parse(&args(&["open", "1733400000000"])),
            Ok(Command::Window(Some(Launch::Open { id: 1733400000000 })))
        );
        assert_eq!(
            parse(&args(&["open", "--ask", "why", "is the sky blue"])),
            Ok(Command::Window(Some(Launch::Ask {
                question: "why is the sky blue".into()
            })))
        );
        assert_eq!(
            parse(&args(&["open", "--settings"])),
            Ok(Command::Window(Some(Launch::Settings)))
        );
    }

    #[test]
    fn open_rejects_bad_ids_and_unknown_flags() {
        for bad in [
            &["open"][..],
            &["open", "abc"],
            &["open", "0"],
            &["open", "-5"],
            &["open", "--bogus"],
            &["open", "--ask"],
            &["open", "--settings", "x"],
            &["open", "1", "2"],
        ] {
            assert!(parse(&args(bad)).is_err(), "{bad:?} should be rejected");
        }
    }

    #[test]
    fn unknown_commands_are_rejected() {
        assert!(parse(&args(&["frobnicate"])).is_err());
    }

    #[test]
    fn launches_serialise_with_a_kind_tag() {
        let json = |l: Launch| serde_json::to_string(&l).unwrap();
        assert_eq!(json(Launch::Open { id: 7 }), r#"{"kind":"open","id":7}"#);
        assert_eq!(
            json(Launch::Ask {
                question: "q".into()
            }),
            r#"{"kind":"ask","question":"q"}"#
        );
        assert_eq!(json(Launch::Settings), r#"{"kind":"settings"}"#);
    }

    use crate::pipeline::TurnEvent;
    use crate::search::Source;
    use futures_util::future::{AbortHandle, Abortable};

    fn source() -> Source {
        Source {
            url: "https://a.com".into(),
            title: "A".into(),
            excerpt: "x".into(),
            date: None,
        }
    }

    #[test]
    fn writes_events_then_saved_as_json_lines() {
        let mut lines = Lines::new(Vec::new());
        lines.event(&TurnEvent::Searching);
        lines.event(&TurnEvent::Sources {
            sources: vec![source()],
        });
        lines.event(&TurnEvent::Chunk {
            text: "Hi [1]".into(),
        });
        lines.event(&TurnEvent::Done {
            answer: "Hi [1].".into(),
            usage: None,
        });
        lines.saved(Some(7));
        let out = String::from_utf8(lines.into_inner()).unwrap();
        let types: Vec<String> = out
            .lines()
            .map(|l| {
                serde_json::from_str::<serde_json::Value>(l).unwrap()["type"]
                    .as_str()
                    .unwrap()
                    .to_string()
            })
            .collect();
        assert_eq!(types, ["searching", "sources", "chunk", "done", "saved"]);
        assert!(out.ends_with("{\"type\":\"saved\",\"conversation\":7}\n"));
    }

    #[test]
    fn saved_line_has_a_null_conversation_when_unsaved() {
        let mut lines = Lines::new(Vec::new());
        lines.saved(None);
        assert_eq!(
            String::from_utf8(lines.into_inner()).unwrap(),
            "{\"type\":\"saved\",\"conversation\":null}\n"
        );
    }

    #[test]
    fn a_closed_stdout_does_not_stop_the_turn() {
        struct Closed;
        impl std::io::Write for Closed {
            fn write(&mut self, _: &[u8]) -> std::io::Result<usize> {
                Err(std::io::ErrorKind::BrokenPipe.into())
            }
            fn flush(&mut self) -> std::io::Result<()> {
                Err(std::io::ErrorKind::BrokenPipe.into())
            }
        }
        let mut lines = Lines::new(Closed);
        lines.event(&TurnEvent::Chunk {
            text: "still here".into(),
        });
        assert_eq!(lines.transcript.text, "still here");
    }

    #[tokio::test]
    async fn stopping_saves_the_partial_answer_as_stopped() {
        let dir = tempfile::tempdir().unwrap();
        let mut conn = crate::store::open(&dir.path().join("db")).unwrap();
        let mut lines = Lines::new(Vec::new());
        let (handle, stop) = AbortHandle::new_pair();
        let turn = async {
            lines.event(&TurnEvent::Searching);
            lines.event(&TurnEvent::Sources {
                sources: vec![source()],
            });
            lines.event(&TurnEvent::Chunk {
                text: "Half an".into(),
            });
            handle.abort(); // what SIGTERM does
            std::future::pending::<()>().await
        };
        assert!(Abortable::new(turn, stop).await.is_err());
        assert_eq!(
            save(Some(&mut conn), 42, 0, "q", 10, &lines.transcript, None),
            Some(42)
        );
        let saved = crate::store::load_conversation(&conn, 42).unwrap();
        assert_eq!(
            (saved[0].status.as_str(), saved[0].answer.as_str()),
            ("stopped", "Half an")
        );
    }

    #[test]
    fn no_database_means_no_conversation() {
        assert_eq!(
            save(
                None,
                42,
                0,
                "q",
                10,
                &crate::pipeline::Transcript::default(),
                None
            ),
            None
        );
    }
}
