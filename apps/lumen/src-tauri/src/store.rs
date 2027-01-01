//! Local SQLite database at `~/.local/share/lumen/lumen.db`.
//! Holds the usage log and the chat history. The two aren't linked,
//! so deleting history never loses stats.

use rusqlite::{params, Connection};
use serde::Serialize;
use std::path::{Path, PathBuf};

/// One finished (or stopped, or failed) turn's spend. Not linked to history,
/// so clearing history never loses stats.
#[derive(Debug, Clone, PartialEq)]
pub struct UsageRow {
    /// Unix seconds.
    pub at: i64,
    pub is_follow_up: bool,
    pub search_provider: String,
    pub answer_provider: String,
    pub model: String,
    pub searches: u32,
    pub pages: u32,
    pub tokens_in: u64,
    pub tokens_out: u64,
    pub cached_tokens: u64,
    /// Token counts were guessed from text length (the answer was stopped early).
    pub estimated: bool,
    /// `None` when a price wasn't known.
    pub cost_usd: Option<f64>,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize)]
pub struct Period {
    pub cost_usd: f64,
    pub searches: u64,
    /// Some rows in this period had no known price, so `cost_usd` is a floor.
    pub missing_prices: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize)]
pub struct Stats {
    pub today: Period,
    pub month: Period,
    pub all_time: Period,
    pub follow_ups: u64,
    pub tokens_in: u64,
    pub tokens_out: u64,
    pub estimated: bool,
    /// Searches per search provider, most first.
    pub by_provider: Vec<(String, u64)>,
}

pub fn path() -> PathBuf {
    dirs::data_dir()
        .unwrap_or_else(|| PathBuf::from("."))
        .join("lumen")
        .join("lumen.db")
}

pub fn open(path: &Path) -> rusqlite::Result<Connection> {
    if let Some(dir) = path.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    let conn = Connection::open(path)?;
    // WAL plus a busy timeout: the window and a `lumen ask` may write at the same time.
    conn.query_row("PRAGMA journal_mode = WAL", [], |_| Ok(()))?;
    conn.busy_timeout(std::time::Duration::from_millis(5000))?;
    conn.execute_batch("PRAGMA foreign_keys = ON;")?;
    migrate(&conn)?;
    Ok(conn)
}

/// Marks turns left `streaming` by a crash or quit as `stopped`. Only the window
/// calls this, at startup: a `lumen ask` never leaves a `streaming` row, but the
/// window may be streaming one while a `lumen ask` opens the database.
pub fn recover_streaming(conn: &Connection) -> rusqlite::Result<usize> {
    conn.execute(
        "UPDATE turns SET status = 'stopped' WHERE status = 'streaming'",
        [],
    )
}

fn migrate(conn: &Connection) -> rusqlite::Result<()> {
    let version: i64 = conn.query_row("PRAGMA user_version", [], |r| r.get(0))?;
    if version < 1 {
        conn.execute_batch(
            "BEGIN;
             CREATE TABLE usage (
               id INTEGER PRIMARY KEY,
               at INTEGER NOT NULL,
               is_follow_up INTEGER NOT NULL,
               search_provider TEXT NOT NULL,
               answer_provider TEXT NOT NULL,
               model TEXT NOT NULL,
               searches INTEGER NOT NULL,
               pages INTEGER NOT NULL,
               tokens_in INTEGER NOT NULL,
               tokens_out INTEGER NOT NULL,
               cached_tokens INTEGER NOT NULL,
               estimated INTEGER NOT NULL,
               cost_usd REAL
             );
             CREATE INDEX usage_at ON usage(at);
             PRAGMA user_version = 1;
             COMMIT;",
        )?;
    }
    if version < 2 {
        conn.execute_batch(
            "BEGIN;
             CREATE TABLE conversations (
               id INTEGER PRIMARY KEY,
               title TEXT NOT NULL,
               created_at INTEGER NOT NULL,
               updated_at INTEGER NOT NULL
             );
             CREATE INDEX conversations_updated ON conversations(updated_at);
             CREATE TABLE turns (
               id INTEGER PRIMARY KEY,
               conversation_id INTEGER NOT NULL
                 REFERENCES conversations(id) ON DELETE CASCADE,
               position INTEGER NOT NULL,
               question TEXT NOT NULL,
               answer TEXT NOT NULL DEFAULT '',
               sources TEXT NOT NULL DEFAULT '[]',
               status TEXT NOT NULL,
               error_kind TEXT,
               error_message TEXT,
               created_at INTEGER NOT NULL
             );
             CREATE INDEX turns_conversation ON turns(conversation_id, position);
             PRAGMA user_version = 2;
             COMMIT;",
        )?;
    }
    if version < 3 {
        conn.execute_batch(
            "BEGIN;
             ALTER TABLE turns ADD COLUMN files TEXT NOT NULL DEFAULT '[]';
             PRAGMA user_version = 3;
             COMMIT;",
        )?;
    }
    Ok(())
}

/// Longest conversation title, in characters, taken from the first question.
const TITLE_CHARS: usize = 80;

fn title_from(question: &str) -> String {
    let flat = question.split_whitespace().collect::<Vec<_>>().join(" ");
    if flat.chars().count() <= TITLE_CHARS {
        return flat;
    }
    let cut: String = flat.chars().take(TITLE_CHARS - 1).collect();
    format!("{}…", cut.trim_end())
}

/// One row in the history list.
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Conversation {
    pub id: i64,
    pub title: String,
    /// Unix seconds.
    pub created_at: i64,
    pub updated_at: i64,
    pub turns: u32,
}

/// A saved turn as the window gets it back.
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct SavedTurn {
    pub position: u32,
    pub question: String,
    pub answer: String,
    /// The numbered sources as JSON, `sources[0]` is [1].
    pub sources: serde_json::Value,
    /// Files attached to this turn as JSON, `[{name, text}]`.
    pub files: serde_json::Value,
    /// `streaming`, `done`, `stopped` or `error`.
    pub status: String,
    pub error_kind: Option<String>,
    pub error_message: Option<String>,
    pub created_at: i64,
}

/// How a turn ended, to save over its `streaming` row.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct TurnEnd {
    pub answer: String,
    pub sources_json: String,
    /// `done`, `stopped` or `error`.
    pub status: &'static str,
    pub error_kind: Option<String>,
    pub error_message: Option<String>,
}

/// Saves a new turn as `streaming` at `position` and returns its row id.
/// Creates the conversation, titled from the question, if this is its first turn.
/// Turns already at or after `position` are replaced (a retry asks again in place).
pub fn begin_turn(
    conn: &mut Connection,
    conversation_id: i64,
    position: u32,
    question: &str,
    at: i64,
) -> rusqlite::Result<i64> {
    let tx = conn.transaction()?;
    let id = insert_turn(&tx, conversation_id, position, question, at)?;
    tx.commit()?;
    Ok(id)
}

fn insert_turn(
    tx: &Connection,
    conversation_id: i64,
    position: u32,
    question: &str,
    at: i64,
) -> rusqlite::Result<i64> {
    tx.execute(
        "INSERT INTO conversations (id, title, created_at, updated_at) VALUES (?1, ?2, ?3, ?3)
         ON CONFLICT(id) DO UPDATE SET updated_at = excluded.updated_at",
        params![conversation_id, title_from(question), at],
    )?;
    tx.execute(
        "DELETE FROM turns WHERE conversation_id = ?1 AND position >= ?2",
        params![conversation_id, position],
    )?;
    tx.execute(
        "INSERT INTO turns (conversation_id, position, question, status, created_at)
         VALUES (?1, ?2, ?3, 'streaming', ?4)",
        params![conversation_id, position, question, at],
    )?;
    Ok(tx.last_insert_rowid())
}

/// Saves a turn that has already ended at `position`, plus its usage row, in one
/// transaction, creating the conversation if needed. `lumen ask` uses this, so it
/// never leaves a `streaming` row.
pub fn save_finished_turn(
    conn: &mut Connection,
    conversation_id: i64,
    position: u32,
    question: &str,
    at: i64,
    end: &TurnEnd,
    usage: Option<&UsageRow>,
) -> rusqlite::Result<()> {
    let tx = conn.transaction()?;
    let turn = insert_turn(&tx, conversation_id, position, question, at)?;
    finish_turn(&tx, turn, end)?;
    if let Some(row) = usage {
        record(&tx, row)?;
    }
    tx.commit()
}

/// Keeps the files attached to a turn, as JSON `[{name, text}]`.
pub fn set_turn_files(conn: &Connection, turn: i64, files_json: &str) -> rusqlite::Result<()> {
    conn.execute(
        "UPDATE turns SET files = ?2 WHERE id = ?1",
        params![turn, files_json],
    )?;
    Ok(())
}

/// Saves how a turn ended. Does nothing if its conversation was deleted meanwhile.
pub fn finish_turn(conn: &Connection, turn: i64, end: &TurnEnd) -> rusqlite::Result<()> {
    conn.execute(
        "UPDATE turns SET answer = ?2, sources = ?3, status = ?4, error_kind = ?5, error_message = ?6
         WHERE id = ?1",
        params![
            turn,
            end.answer,
            end.sources_json,
            end.status,
            end.error_kind,
            end.error_message
        ],
    )?;
    Ok(())
}

/// Every conversation, most recently active first.
pub fn list_conversations(conn: &Connection) -> rusqlite::Result<Vec<Conversation>> {
    let mut q = conn.prepare(
        "SELECT c.id, c.title, c.created_at, c.updated_at,
                (SELECT COUNT(*) FROM turns t WHERE t.conversation_id = c.id)
         FROM conversations c ORDER BY c.updated_at DESC, c.id DESC",
    )?;
    let rows = q.query_map([], |r| {
        Ok(Conversation {
            id: r.get(0)?,
            title: r.get(1)?,
            created_at: r.get(2)?,
            updated_at: r.get(3)?,
            turns: r.get(4)?,
        })
    })?;
    rows.collect()
}

/// One row of the Ctrl+K palette: a chat and the question that matched.
#[derive(Debug, Clone, serde::Serialize)]
pub struct HistoryRow {
    pub id: i64,
    pub title: String,
    /// The first question in the chat that matches, or the title when that matched
    /// (or the filter is blank).
    pub question: String,
    /// Unix seconds.
    pub updated_at: i64,
    pub turns: u32,
}

#[derive(Debug, Clone, serde::Serialize)]
pub struct HistoryPage {
    pub rows: Vec<HistoryRow>,
    /// Every saved chat, matching or not, for the "3 of 651" count.
    pub total: u32,
}

/// Most rows the palette shows at once.
const HISTORY_LIMIT: u32 = 200;

/// Chats whose questions or title contain `filter` (case-insensitive), newest activity first.
pub fn search_history(conn: &Connection, filter: &str) -> rusqlite::Result<HistoryPage> {
    let total: u32 = conn.query_row("SELECT COUNT(*) FROM conversations", [], |r| r.get(0))?;
    let filter = filter.trim();
    let row = |r: &rusqlite::Row| {
        Ok(HistoryRow {
            id: r.get(0)?,
            title: r.get(1)?,
            question: r.get(2)?,
            updated_at: r.get(3)?,
            turns: r.get(4)?,
        })
    };
    let rows = if filter.is_empty() {
        let mut q = conn.prepare(
            "SELECT c.id, c.title, c.title, c.updated_at,
                    (SELECT COUNT(*) FROM turns t WHERE t.conversation_id = c.id)
             FROM conversations c ORDER BY c.updated_at DESC, c.id DESC LIMIT ?1",
        )?;
        let rows = q.query_map(params![HISTORY_LIMIT], row)?;
        rows.collect::<rusqlite::Result<Vec<_>>>()?
    } else {
        let escaped = filter
            .replace('\\', "\\\\")
            .replace('%', "\\%")
            .replace('_', "\\_");
        let pattern = format!("%{escaped}%");
        let mut q = conn.prepare(
            "SELECT c.id, c.title,
                    COALESCE(
                      (SELECT t.question FROM turns t
                       WHERE t.conversation_id = c.id AND t.question LIKE ?1 ESCAPE '\\'
                       ORDER BY t.position LIMIT 1),
                      CASE WHEN c.title LIKE ?1 ESCAPE '\\' THEN c.title END
                    ) AS hit,
                    c.updated_at,
                    (SELECT COUNT(*) FROM turns t WHERE t.conversation_id = c.id)
             FROM conversations c WHERE hit IS NOT NULL
             ORDER BY c.updated_at DESC, c.id DESC LIMIT ?2",
        )?;
        let rows = q.query_map(params![pattern, HISTORY_LIMIT], row)?;
        rows.collect::<rusqlite::Result<Vec<_>>>()?
    };
    Ok(HistoryPage { rows, total })
}

/// A conversation's turns in order; empty if it doesn't exist.
pub fn load_conversation(conn: &Connection, id: i64) -> rusqlite::Result<Vec<SavedTurn>> {
    let mut q = conn.prepare(
        "SELECT position, question, answer, sources, status, error_kind, error_message, created_at,
                files
         FROM turns WHERE conversation_id = ?1 ORDER BY position",
    )?;
    let rows = q.query_map(params![id], |r| {
        let sources: String = r.get(3)?;
        let files: String = r.get(8)?;
        Ok(SavedTurn {
            position: r.get(0)?,
            question: r.get(1)?,
            answer: r.get(2)?,
            sources: serde_json::from_str(&sources).unwrap_or(serde_json::Value::Array(vec![])),
            status: r.get(4)?,
            error_kind: r.get(5)?,
            error_message: r.get(6)?,
            created_at: r.get(7)?,
            files: serde_json::from_str(&files).unwrap_or(serde_json::Value::Array(vec![])),
        })
    })?;
    rows.collect()
}

/// Deletes a conversation and its turns. Usage rows stay.
pub fn delete_conversation(conn: &Connection, id: i64) -> rusqlite::Result<()> {
    conn.execute("DELETE FROM conversations WHERE id = ?1", params![id])?;
    Ok(())
}

/// Renames a conversation. A blank title is ignored.
pub fn rename_conversation(conn: &Connection, id: i64, title: &str) -> rusqlite::Result<()> {
    let title = title_from(title);
    if !title.is_empty() {
        conn.execute(
            "UPDATE conversations SET title = ?2 WHERE id = ?1",
            params![id, title],
        )?;
    }
    Ok(())
}

/// Gives a chat the title Lumen made for it, unless its title was changed from the
/// first question meanwhile (renamed by hand). True if the title changed.
pub fn set_auto_title(
    conn: &Connection,
    id: i64,
    first_question: &str,
    title: &str,
) -> rusqlite::Result<bool> {
    let title = title_from(title);
    if title.is_empty() {
        return Ok(false);
    }
    let changed = conn.execute(
        "UPDATE conversations SET title = ?3 WHERE id = ?1 AND title = ?2",
        params![id, title_from(first_question), title],
    )?;
    Ok(changed > 0)
}

pub fn record(conn: &Connection, row: &UsageRow) -> rusqlite::Result<()> {
    conn.execute(
        "INSERT INTO usage (at, is_follow_up, search_provider, answer_provider, model, searches,
           pages, tokens_in, tokens_out, cached_tokens, estimated, cost_usd)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12)",
        params![
            row.at,
            row.is_follow_up,
            row.search_provider,
            row.answer_provider,
            row.model,
            row.searches,
            row.pages,
            row.tokens_in as i64,
            row.tokens_out as i64,
            row.cached_tokens as i64,
            row.estimated,
            row.cost_usd
        ],
    )?;
    Ok(())
}

/// Totals as of `now` (unix seconds). Today and this month follow local time.
pub fn stats(conn: &Connection, now: i64) -> rusqlite::Result<Stats> {
    let period = |filter: &str| -> rusqlite::Result<Period> {
        conn.query_row(
            &format!(
                "SELECT COALESCE(SUM(cost_usd), 0), COALESCE(SUM(searches), 0),
                        COALESCE(SUM(cost_usd IS NULL), 0) > 0
                 FROM usage WHERE {filter}"
            ),
            params![now],
            |r| {
                Ok(Period {
                    cost_usd: r.get(0)?,
                    searches: r.get::<_, i64>(1)? as u64,
                    missing_prices: r.get(2)?,
                })
            },
        )
    };
    let day = "date(at, 'unixepoch', 'localtime') = date(?1, 'unixepoch', 'localtime')";
    let month = "strftime('%Y-%m', at, 'unixepoch', 'localtime') = strftime('%Y-%m', ?1, 'unixepoch', 'localtime')";
    let mut stats = Stats {
        today: period(day)?,
        month: period(month)?,
        all_time: period("?1 = ?1")?,
        ..Stats::default()
    };
    (
        stats.follow_ups,
        stats.tokens_in,
        stats.tokens_out,
        stats.estimated,
    ) = conn.query_row(
        "SELECT COALESCE(SUM(is_follow_up), 0), COALESCE(SUM(tokens_in), 0),
                COALESCE(SUM(tokens_out), 0), COALESCE(MAX(estimated), 0)
         FROM usage",
        [],
        |r| {
            Ok((
                r.get::<_, i64>(0)? as u64,
                r.get::<_, i64>(1)? as u64,
                r.get::<_, i64>(2)? as u64,
                r.get(3)?,
            ))
        },
    )?;
    let mut by = conn.prepare(
        "SELECT search_provider, SUM(searches) AS n FROM usage
         GROUP BY search_provider ORDER BY n DESC, search_provider",
    )?;
    stats.by_provider = by
        .query_map([], |r| Ok((r.get(0)?, r.get::<_, i64>(1)? as u64)))?
        .collect::<Result<_, _>>()?;
    Ok(stats)
}

#[cfg(test)]
mod tests {
    use super::*;

    const DAY: i64 = 86_400;

    fn row(at: i64, cost: Option<f64>) -> UsageRow {
        UsageRow {
            at,
            is_follow_up: false,
            search_provider: "perplexity".into(),
            answer_provider: "perplexity".into(),
            model: "m".into(),
            searches: 1,
            pages: 4,
            tokens_in: 100,
            tokens_out: 20,
            cached_tokens: 0,
            estimated: false,
            cost_usd: cost,
        }
    }

    #[test]
    fn empty_database_has_zero_stats() {
        let dir = tempfile::tempdir().unwrap();
        let conn = open(&dir.path().join("sub/lumen.db")).unwrap();
        assert_eq!(stats(&conn, 1_000_000).unwrap(), Stats::default());
    }

    #[test]
    fn migration_runs_once() {
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join("lumen.db");
        record(&open(&p).unwrap(), &row(5, Some(0.001))).unwrap();
        let conn = open(&p).unwrap();
        assert_eq!(stats(&conn, 5).unwrap().all_time.searches, 1);
    }

    #[test]
    fn sums_by_period_and_provider() {
        let dir = tempfile::tempdir().unwrap();
        let conn = open(&dir.path().join("db")).unwrap();
        // Midday, so "today" doesn't depend on the test machine's timezone.
        let now = 1_796_000_000 - 1_796_000_000 % DAY + DAY / 2;
        record(&conn, &row(now, Some(0.001))).unwrap();
        record(
            &conn,
            &UsageRow {
                is_follow_up: true,
                estimated: true,
                ..row(now - 60, None)
            },
        )
        .unwrap();
        record(&conn, &row(now - 400 * DAY, Some(0.5))).unwrap();
        record(
            &conn,
            &UsageRow {
                search_provider: "exa".into(),
                ..row(now - 400 * DAY, Some(0.25))
            },
        )
        .unwrap();

        let s = stats(&conn, now).unwrap();
        assert_eq!(
            s.today,
            Period {
                cost_usd: 0.001,
                searches: 2,
                missing_prices: true
            }
        );
        assert_eq!(s.month.searches, 2);
        assert_eq!(s.all_time.searches, 4);
        assert!((s.all_time.cost_usd - 0.751).abs() < 1e-9);
        assert_eq!(
            (s.follow_ups, s.tokens_in, s.tokens_out, s.estimated),
            (1, 400, 80, true)
        );
        assert_eq!(
            s.by_provider,
            vec![("perplexity".into(), 3), ("exa".into(), 1)]
        );
    }

    fn done(answer: &str) -> TurnEnd {
        TurnEnd {
            answer: answer.into(),
            sources_json: r#"[{"url":"https://a.example","title":"A","excerpt":"","date":null}]"#
                .into(),
            status: "done",
            ..TurnEnd::default()
        }
    }

    #[test]
    fn upgrades_a_version_1_database() {
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join("lumen.db");
        {
            let conn = Connection::open(&p).unwrap();
            conn.execute_batch(
                "CREATE TABLE usage (id INTEGER PRIMARY KEY, at INTEGER NOT NULL,
                   is_follow_up INTEGER NOT NULL, search_provider TEXT NOT NULL,
                   answer_provider TEXT NOT NULL, model TEXT NOT NULL, searches INTEGER NOT NULL,
                   pages INTEGER NOT NULL, tokens_in INTEGER NOT NULL, tokens_out INTEGER NOT NULL,
                   cached_tokens INTEGER NOT NULL, estimated INTEGER NOT NULL, cost_usd REAL);
                 PRAGMA user_version = 1;",
            )
            .unwrap();
            record(&conn, &row(5, Some(0.001))).unwrap();
        }
        let mut conn = open(&p).unwrap();
        let v: i64 = conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .unwrap();
        assert_eq!(v, 3);
        assert_eq!(stats(&conn, 5).unwrap().all_time.searches, 1);
        let t = begin_turn(&mut conn, 1, 0, "q", 5).unwrap();
        assert_eq!(list_conversations(&conn).unwrap().len(), 1);
        assert_eq!(
            load_conversation(&conn, 1).unwrap()[0].files,
            serde_json::json!([])
        );
        set_turn_files(&conn, t, r#"[{"name":"a.txt","text":"hi"}]"#).unwrap();
        assert_eq!(
            load_conversation(&conn, 1).unwrap()[0].files,
            serde_json::json!([{"name": "a.txt", "text": "hi"}])
        );
    }

    #[test]
    fn saves_and_loads_a_conversation() {
        let dir = tempfile::tempdir().unwrap();
        let mut conn = open(&dir.path().join("db")).unwrap();
        let t1 = begin_turn(&mut conn, 7, 0, "  How tall is\n Everest? ", 100).unwrap();
        finish_turn(&conn, t1, &done("8849 m [1]")).unwrap();
        let t2 = begin_turn(&mut conn, 7, 1, "and K2?", 200).unwrap();
        finish_turn(
            &conn,
            t2,
            &TurnEnd {
                answer: "K2 is".into(),
                sources_json: "[]".into(),
                status: "error",
                error_kind: Some("cut_off".into()),
                error_message: Some("Answer cut off".into()),
            },
        )
        .unwrap();

        let list = list_conversations(&conn).unwrap();
        assert_eq!(
            list,
            vec![Conversation {
                id: 7,
                title: "How tall is Everest?".into(),
                created_at: 100,
                updated_at: 200,
                turns: 2
            }]
        );
        let turns = load_conversation(&conn, 7).unwrap();
        assert_eq!(turns.len(), 2);
        assert_eq!(turns[0].question, "  How tall is\n Everest? ");
        assert_eq!(turns[0].answer, "8849 m [1]");
        assert_eq!(turns[0].status, "done");
        assert_eq!(turns[0].sources[0]["url"], "https://a.example");
        assert_eq!(turns[1].status, "error");
        assert_eq!(turns[1].error_kind.as_deref(), Some("cut_off"));
        assert!(load_conversation(&conn, 99).unwrap().is_empty());
    }

    #[test]
    fn lists_newest_activity_first() {
        let dir = tempfile::tempdir().unwrap();
        let mut conn = open(&dir.path().join("db")).unwrap();
        begin_turn(&mut conn, 1, 0, "old", 10).unwrap();
        begin_turn(&mut conn, 2, 0, "new", 20).unwrap();
        begin_turn(&mut conn, 1, 1, "old follow-up", 30).unwrap();
        let ids: Vec<i64> = list_conversations(&conn)
            .unwrap()
            .iter()
            .map(|c| c.id)
            .collect();
        assert_eq!(ids, vec![1, 2]);
        assert_eq!(list_conversations(&conn).unwrap()[0].title, "old");
    }

    #[test]
    fn searches_history_by_question_and_title() {
        let dir = tempfile::tempdir().unwrap();
        let mut conn = open(&dir.path().join("db")).unwrap();
        begin_turn(&mut conn, 1, 0, "How tall is Everest?", 10).unwrap();
        begin_turn(&mut conn, 1, 1, "And K2?", 11).unwrap();
        begin_turn(&mut conn, 2, 0, "Rust async traits", 20).unwrap();
        begin_turn(&mut conn, 3, 0, "Best pizza in Naples", 30).unwrap();
        begin_turn(
            &mut conn,
            3,
            1,
            "Is 100% hydration dough everest-level hard?",
            31,
        )
        .unwrap();
        rename_conversation(&conn, 2, "Tokio notes").unwrap();

        let all = search_history(&conn, "  ").unwrap();
        assert_eq!(all.total, 3);
        let ids: Vec<i64> = all.rows.iter().map(|r| r.id).collect();
        assert_eq!(ids, vec![3, 2, 1]);
        assert_eq!(all.rows[1].question, "Tokio notes");
        assert_eq!(all.rows[2].turns, 2);

        // Case-insensitive, any question in the chat, newest chat first, first matching question shown.
        let hits = search_history(&conn, "EVEREST").unwrap();
        assert_eq!(hits.total, 3);
        let found: Vec<(i64, &str)> = hits
            .rows
            .iter()
            .map(|r| (r.id, r.question.as_str()))
            .collect();
        assert_eq!(
            found,
            vec![
                (3, "Is 100% hydration dough everest-level hard?"),
                (1, "How tall is Everest?")
            ]
        );

        // A renamed title matches too.
        let titled = search_history(&conn, "tokio").unwrap();
        assert_eq!(titled.rows.len(), 1);
        assert_eq!(titled.rows[0].question, "Tokio notes");

        // LIKE wildcards are literal.
        assert_eq!(search_history(&conn, "100%").unwrap().rows.len(), 1);
        assert!(search_history(&conn, "_").unwrap().rows.is_empty());
    }

    #[test]
    fn retry_replaces_the_turn_and_everything_after() {
        let dir = tempfile::tempdir().unwrap();
        let mut conn = open(&dir.path().join("db")).unwrap();
        for (i, q) in ["a", "b", "c"].iter().enumerate() {
            let t = begin_turn(&mut conn, 1, i as u32, q, 10).unwrap();
            finish_turn(&conn, t, &done(q)).unwrap();
        }
        begin_turn(&mut conn, 1, 1, "b again", 20).unwrap();
        let qs: Vec<String> = load_conversation(&conn, 1)
            .unwrap()
            .into_iter()
            .map(|t| t.question)
            .collect();
        assert_eq!(qs, vec!["a", "b again"]);
    }

    #[test]
    fn delete_removes_turns_but_keeps_usage() {
        let dir = tempfile::tempdir().unwrap();
        let mut conn = open(&dir.path().join("db")).unwrap();
        let t = begin_turn(&mut conn, 1, 0, "q", 10).unwrap();
        record(&conn, &row(10, Some(0.002))).unwrap();
        delete_conversation(&conn, 1).unwrap();
        // Finishing a turn whose chat was deleted mid-answer is harmless.
        finish_turn(&conn, t, &done("late")).unwrap();
        assert!(list_conversations(&conn).unwrap().is_empty());
        let orphans: i64 = conn
            .query_row("SELECT COUNT(*) FROM turns", [], |r| r.get(0))
            .unwrap();
        assert_eq!(orphans, 0);
        assert_eq!(stats(&conn, 10).unwrap().all_time.searches, 1);
    }

    #[test]
    fn only_recovery_marks_streaming_turns_stopped() {
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join("db");
        begin_turn(&mut open(&p).unwrap(), 1, 0, "q", 10).unwrap();
        // A second open (as `lumen ask` does) must not touch a turn the window is streaming.
        let conn = open(&p).unwrap();
        assert_eq!(load_conversation(&conn, 1).unwrap()[0].status, "streaming");
        assert_eq!(recover_streaming(&conn).unwrap(), 1);
        assert_eq!(load_conversation(&conn, 1).unwrap()[0].status, "stopped");
    }

    #[test]
    fn uses_wal_so_the_window_and_the_cli_can_share_it() {
        let dir = tempfile::tempdir().unwrap();
        let conn = open(&dir.path().join("db")).unwrap();
        let mode: String = conn
            .query_row("PRAGMA journal_mode", [], |r| r.get(0))
            .unwrap();
        assert_eq!(mode, "wal");
        let timeout: i64 = conn
            .query_row("PRAGMA busy_timeout", [], |r| r.get(0))
            .unwrap();
        assert_eq!(timeout, 5000);
    }

    #[test]
    fn saves_a_finished_turn_with_its_usage_at_once() {
        let dir = tempfile::tempdir().unwrap();
        let mut conn = open(&dir.path().join("db")).unwrap();
        save_finished_turn(
            &mut conn,
            5,
            0,
            "how tall is everest",
            10,
            &done("8849 m"),
            Some(&row(10, Some(0.01))),
        )
        .unwrap();
        let turns = load_conversation(&conn, 5).unwrap();
        assert_eq!(turns.len(), 1);
        assert_eq!(
            (turns[0].status.as_str(), turns[0].answer.as_str()),
            ("done", "8849 m")
        );
        assert_eq!(
            list_conversations(&conn).unwrap()[0].title,
            "how tall is everest"
        );
        assert_eq!(stats(&conn, 10).unwrap().all_time.searches, 1);
    }

    #[test]
    fn saves_a_follow_up_after_the_earlier_turns() {
        let dir = tempfile::tempdir().unwrap();
        let mut conn = open(&dir.path().join("db")).unwrap();
        save_finished_turn(
            &mut conn,
            5,
            0,
            "how tall is everest",
            10,
            &done("8849 m"),
            None,
        )
        .unwrap();
        save_finished_turn(&mut conn, 5, 1, "and k2?", 20, &done("8611 m"), None).unwrap();
        let turns = load_conversation(&conn, 5).unwrap();
        let questions: Vec<_> = turns.iter().map(|t| t.question.as_str()).collect();
        assert_eq!(questions, ["how tall is everest", "and k2?"]);
        let c = &list_conversations(&conn).unwrap()[0];
        assert_eq!(
            (c.title.as_str(), c.updated_at),
            ("how tall is everest", 20)
        );
    }

    #[test]
    fn saves_a_finished_turn_without_usage() {
        let dir = tempfile::tempdir().unwrap();
        let mut conn = open(&dir.path().join("db")).unwrap();
        save_finished_turn(&mut conn, 6, 0, "q", 10, &done(""), None).unwrap();
        assert_eq!(load_conversation(&conn, 6).unwrap().len(), 1);
        assert_eq!(stats(&conn, 10).unwrap().all_time.searches, 0);
    }

    #[test]
    fn renames_and_shortens_titles() {
        let dir = tempfile::tempdir().unwrap();
        let mut conn = open(&dir.path().join("db")).unwrap();
        begin_turn(&mut conn, 1, 0, &"word ".repeat(40), 10).unwrap();
        let title = &list_conversations(&conn).unwrap()[0].title;
        assert_eq!(title.chars().count(), TITLE_CHARS);
        assert!(title.ends_with('…'));
        rename_conversation(&conn, 1, "  Mountains ").unwrap();
        rename_conversation(&conn, 1, "   ").unwrap();
        assert_eq!(list_conversations(&conn).unwrap()[0].title, "Mountains");
    }

    #[test]
    fn auto_title_never_replaces_a_rename() {
        let dir = tempfile::tempdir().unwrap();
        let mut conn = open(&dir.path().join("db")).unwrap();
        begin_turn(&mut conn, 1, 0, "how  hot does water boil", 10).unwrap();
        assert!(set_auto_title(&conn, 1, "how  hot does water boil", "Boiling point").unwrap());
        assert_eq!(list_conversations(&conn).unwrap()[0].title, "Boiling point");

        begin_turn(&mut conn, 2, 0, "hi", 11).unwrap();
        rename_conversation(&conn, 2, "Mine").unwrap();
        assert!(!set_auto_title(&conn, 2, "hi", "Greeting").unwrap());
        assert!(!set_auto_title(&conn, 3, "hi", "Greeting").unwrap());
        assert!(!set_auto_title(&conn, 1, "x", "  ").unwrap());
        let titles: Vec<_> = list_conversations(&conn)
            .unwrap()
            .into_iter()
            .map(|c| c.title)
            .collect();
        assert_eq!(titles, ["Mine", "Boiling point"]);
    }
}
