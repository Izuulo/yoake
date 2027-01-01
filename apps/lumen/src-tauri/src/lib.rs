pub mod answer;
pub mod cli;
pub mod error;
pub mod files;
pub mod keys;
pub mod pipeline;
pub mod search;
pub mod settings;
pub mod store;
#[cfg(test)]
mod test_server;
mod theme;
pub mod turn;

use futures_util::future::{AbortHandle, AbortRegistration};
use std::collections::{BTreeMap, HashMap};
use std::sync::Mutex;
use tauri::{AppHandle, Emitter, Manager};

fn provider(id: &str) -> Result<keys::Provider, String> {
    keys::Provider::from_id(id).ok_or_else(|| format!("Unknown provider {id}"))
}

/// Where each provider's key comes from. Never returns the keys themselves.
#[tauri::command]
fn key_status() -> BTreeMap<&'static str, keys::KeySource> {
    keys::Provider::ALL
        .into_iter()
        .map(|p| (p.id(), keys::resolve(&keys::SystemKeyring, p).1))
        .collect()
}

#[tauri::command]
fn set_key(provider_id: String, key: String) -> Result<(), String> {
    let key = keys::ApiKey::new(key).ok_or("The key is empty")?;
    keys::KeyStore::set(&keys::SystemKeyring, provider(&provider_id)?, &key)
        .map_err(|e| format!("Couldn't save to the system keyring: {e}"))
}

#[tauri::command]
fn clear_key(provider_id: String) -> Result<(), String> {
    keys::KeyStore::delete(&keys::SystemKeyring, provider(&provider_id)?)
        .map_err(|e| format!("Couldn't remove from the system keyring: {e}"))
}

#[tauri::command]
fn get_settings() -> settings::Settings {
    settings::load(&settings::path())
}

#[tauri::command]
fn set_settings(new: settings::Settings) -> Result<settings::Settings, String> {
    let new = new.sanitized();
    settings::save(&settings::path(), &new).map_err(|e| format!("Couldn't save settings: {e}"))?;
    Ok(new)
}

/// Perplexity Orchestrator models this key can call, with prices.
#[tauri::command]
async fn list_models() -> Result<Vec<answer::orchestrator::ModelInfo>, String> {
    let key = keys::resolve(&keys::SystemKeyring, keys::Provider::Perplexity)
        .0
        .ok_or("Add a Perplexity key first")?;
    answer::orchestrator::Orchestrator::new(reqwest::Client::new(), key)
        .list_models()
        .await
        .map_err(|e| e.to_string())
}

/// Reads an attached file sent as raw bytes, its name URL-encoded in `x-name`.
/// Runs off the main thread: big PDFs take a moment.
#[tauri::command]
async fn read_attachment(request: tauri::ipc::Request<'_>) -> Result<files::Extracted, String> {
    let tauri::ipc::InvokeBody::Raw(bytes) = request.body() else {
        return Err("Expected the file's bytes".into());
    };
    let name = request
        .headers()
        .get("x-name")
        .and_then(|v| v.to_str().ok())
        .map(|v| percent_decode(v))
        .unwrap_or_else(|| "file".into());
    let bytes = bytes.clone();
    tauri::async_runtime::spawn_blocking(move || files::extract(&name, &bytes))
        .await
        .map_err(|e| e.to_string())?
}

/// Files the user chose in the system file chooser that haven't been read yet.
/// `read_picked` only reads paths from here, so the page can't name any other file.
#[derive(Default)]
struct Picked(Mutex<std::collections::HashSet<std::path::PathBuf>>);

#[derive(serde::Serialize)]
struct PickedFile {
    name: String,
    path: String,
}

/// Opens the system file chooser (the XDG desktop portal on Linux, so KDE and GNOME
/// show their own dialog). `extensions` fill the first filter; "All files" follows.
/// Returns nothing when the user cancels.
#[tauri::command]
async fn pick_attachments(
    window: tauri::WebviewWindow,
    picked: tauri::State<'_, Picked>,
    extensions: Vec<String>,
) -> Result<Vec<PickedFile>, String> {
    use tauri_plugin_dialog::DialogExt;
    // Portal globs are case-sensitive, so offer `PDF` as well as `pdf`.
    let mut exts: Vec<String> = Vec::with_capacity(extensions.len() * 2);
    for e in extensions {
        let e = e.trim_start_matches('.').to_string();
        let upper = e.to_uppercase();
        if upper != e {
            exts.push(upper);
        }
        exts.push(e);
    }
    let exts: Vec<&str> = exts.iter().map(String::as_str).collect();
    let dialog = window
        .dialog()
        .file()
        .set_title("Attach files")
        .set_parent(&window)
        .add_filter("Supported files", &exts)
        .add_filter("All files", &["*"]);
    let chosen = tauri::async_runtime::spawn_blocking(move || dialog.blocking_pick_files())
        .await
        .map_err(|e| e.to_string())?
        .unwrap_or_default();
    let mut set = picked.0.lock().unwrap();
    let mut out = Vec::new();
    for file in chosen {
        let path = file.into_path().map_err(|e| e.to_string())?;
        let name = path
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_else(|| "file".into());
        out.push(PickedFile {
            name,
            path: path.to_string_lossy().into_owned(),
        });
        set.insert(path);
    }
    Ok(out)
}

/// Reads a file `pick_attachments` returned, once. Too-big files are turned away
/// before they're read.
#[tauri::command]
async fn read_picked(
    picked: tauri::State<'_, Picked>,
    path: String,
) -> Result<files::Extracted, String> {
    let path = std::path::PathBuf::from(path);
    if !picked.0.lock().unwrap().remove(&path) {
        return Err("That file wasn't picked".into());
    }
    tauri::async_runtime::spawn_blocking(move || {
        let name = path
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_else(|| "file".into());
        let size = std::fs::metadata(&path).map_err(|e| format!("{name}: {e}"))?.len();
        if size > files::MAX_BYTES as u64 {
            return Err(format!("{name} is over {} MB", files::MAX_BYTES / 1024 / 1024));
        }
        let bytes = std::fs::read(&path).map_err(|e| format!("{name}: {e}"))?;
        files::extract(&name, &bytes)
    })
    .await
    .map_err(|e| e.to_string())?
}

/// Undoes `encodeURIComponent`.
fn percent_decode(s: &str) -> String {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'%' && i + 2 < b.len() {
            let hex = std::str::from_utf8(&b[i + 1..i + 3]).unwrap_or("");
            if let Ok(v) = u8::from_str_radix(hex, 16) {
                out.push(v);
                i += 3;
                continue;
            }
        }
        out.push(b[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

#[cfg(test)]
#[test]
fn percent_decode_undoes_encode_uri_component() {
    assert_eq!(percent_decode("caf%C3%A9%20notes.pdf"), "café notes.pdf");
    assert_eq!(percent_decode("100%"), "100%");
    assert_eq!(percent_decode("a%zzb"), "a%zzb");
}

#[tauri::command]
fn get_theme() -> BTreeMap<String, String> {
    theme::load(&theme::watch::kitty_conf_path()).css_vars()
}

/// Turns in flight, so the window can stop one.
#[derive(Default)]
struct Turns {
    running: Mutex<HashMap<u64, AbortHandle>>,
}

/// The usage and history database, if it could be opened.
struct Db(Mutex<Option<rusqlite::Connection>>);

#[derive(Clone, serde::Serialize)]
struct TurnMessage {
    turn_id: u64,
    #[serde(flatten)]
    event: pipeline::TurnEvent,
}

/// Runs `f` on the database, if it's open, logging failures as `what`.
fn with_db<T>(
    app: &AppHandle,
    what: &str,
    f: impl FnOnce(&mut rusqlite::Connection) -> rusqlite::Result<T>,
) -> Option<T> {
    let state = app.state::<Db>();
    let mut conn = state.0.lock().unwrap();
    match f(conn.as_mut()?) {
        Ok(v) => Some(v),
        Err(err) => {
            eprintln!("lumen: couldn't {what}: {err}");
            None
        }
    }
}

/// Runs one turn of a conversation, emitting `turn` events, and saves it to
/// history: as `streaming` when it starts, then however it ended.
async fn run_turn(
    app: AppHandle,
    turn_id: u64,
    chat: ChatPlace,
    question: String,
    history: Vec<pipeline::PastTurn>,
    files: TurnFiles,
    depth: Option<String>,
    stop: AbortRegistration,
) {
    let row = with_db(&app, "save the turn", |c| {
        let id = store::begin_turn(
            c,
            chat.conversation_id,
            chat.position,
            &question,
            turn::now(),
        )?;
        if !files.new.is_empty() {
            let json = serde_json::to_string(&files.new).unwrap_or_else(|_| "[]".into());
            store::set_turn_files(c, id, &json)?;
        }
        Ok(id)
    });
    let all = files.all();
    let mut transcript = pipeline::Transcript::default();
    let mut emit = |event: pipeline::TurnEvent| {
        transcript.observe(&event);
        let _ = app.emit("turn", TurnMessage { turn_id, event });
    };
    let prices = app.state::<turn::PriceCache>();
    let usage = turn::answer(
        &question,
        &history,
        &all,
        depth.as_deref(),
        stop,
        prices.inner(),
        &mut emit,
    )
    .await;
    if let Some(usage) = usage {
        with_db(&app, "log usage", |c| store::record(c, &usage));
    }
    let Some(row) = row else { return };
    let end = transcript.turn_end();
    with_db(&app, "save the answer", |c| {
        store::finish_turn(c, row, &end)
    });
    // A new chat's first answer: swap its first-question title for a short one.
    if chat.position == 0 && end.status == "done" {
        if let Some(title) = turn::title(&question, &end.answer).await {
            let changed = with_db(&app, "title the chat", |c| {
                store::set_auto_title(c, chat.conversation_id, &question, &title)
            });
            if changed == Some(true) {
                let _ = app.emit("titled", chat.conversation_id);
            }
        }
    }
}

/// Files for a turn: `new` ones attached to this question (saved with it) and
/// `earlier` ones still in the conversation from before (sent again, not saved again).
struct TurnFiles {
    new: Vec<pipeline::Attachment>,
    earlier: Vec<pipeline::Attachment>,
}

impl TurnFiles {
    fn all(&self) -> Vec<pipeline::Attachment> {
        self.earlier.iter().chain(&self.new).cloned().collect()
    }
}

/// Where a turn goes in history: its conversation (chosen by the window,
/// created on its first turn) and its index there.
struct ChatPlace {
    conversation_id: i64,
    position: u32,
}

/// Starts a turn under the window-chosen `turn_id`; progress arrives as `turn` events.
/// The turn is saved at `position` in `conversation_id`, replacing any turns from there on.
#[tauri::command]
fn ask(
    app: AppHandle,
    turns: tauri::State<'_, Turns>,
    turn_id: u64,
    conversation_id: i64,
    position: u32,
    question: String,
    history: Vec<pipeline::PastTurn>,
    files: Option<Vec<pipeline::Attachment>>,
    earlier_files: Option<Vec<pipeline::Attachment>>,
    depth: Option<String>,
) {
    let files = TurnFiles {
        new: files.unwrap_or_default(),
        earlier: earlier_files.unwrap_or_default(),
    };
    let (handle, stop) = AbortHandle::new_pair();
    turns.running.lock().unwrap().insert(turn_id, handle);
    let chat = ChatPlace {
        conversation_id,
        position,
    };
    tauri::async_runtime::spawn(async move {
        run_turn(
            app.clone(),
            turn_id,
            chat,
            question,
            history,
            files,
            depth,
            stop,
        )
        .await;
        app.state::<Turns>()
            .running
            .lock()
            .unwrap()
            .remove(&turn_id);
    });
}

/// Stops a turn. Text already streamed stays in the window; usage so far is logged.
#[tauri::command]
fn cancel(turns: tauri::State<'_, Turns>, turn_id: u64) {
    if let Some(handle) = turns.running.lock().unwrap().remove(&turn_id) {
        handle.abort();
    }
}

/// Runs `f` on the database for a command, turning failures into a message for the window.
fn db_call<T>(
    db: &tauri::State<'_, Db>,
    what: &str,
    f: impl FnOnce(&rusqlite::Connection) -> rusqlite::Result<T>,
) -> Result<T, String> {
    let conn = db.0.lock().unwrap();
    let conn = conn.as_ref().ok_or("The database couldn't be opened")?;
    f(conn).map_err(|e| format!("Couldn't {what}: {e}"))
}

#[tauri::command]
fn get_stats(db: tauri::State<'_, Db>) -> Result<store::Stats, String> {
    db_call(&db, "read usage", |c| store::stats(c, turn::now()))
}

/// Saved conversations, most recently active first.
#[tauri::command]
fn list_conversations(db: tauri::State<'_, Db>) -> Result<Vec<store::Conversation>, String> {
    db_call(&db, "read history", store::list_conversations)
}

/// Chats matching the Ctrl+K filter, with the total count.
#[tauri::command]
fn search_history(db: tauri::State<'_, Db>, filter: String) -> Result<store::HistoryPage, String> {
    db_call(&db, "search history", |c| store::search_history(c, &filter))
}

#[tauri::command]
fn load_conversation(db: tauri::State<'_, Db>, id: i64) -> Result<Vec<store::SavedTurn>, String> {
    db_call(&db, "open the chat", |c| store::load_conversation(c, id))
}

/// Deletes a conversation. Its usage stays in stats.
#[tauri::command]
fn delete_conversation(db: tauri::State<'_, Db>, id: i64) -> Result<(), String> {
    db_call(&db, "delete the chat", |c| {
        store::delete_conversation(c, id)
    })
}

#[tauri::command]
fn rename_conversation(db: tauri::State<'_, Db>, id: i64, title: String) -> Result<(), String> {
    db_call(&db, "rename the chat", |c| {
        store::rename_conversation(c, id, &title)
    })
}

/// A launch (`lumen open …`) waiting for the window to take it.
#[derive(Default)]
struct PendingLaunch(Mutex<Option<cli::Launch>>);

/// The launch waiting for the window, if any. Taking it clears it.
#[tauri::command]
fn take_launch(pending: tauri::State<'_, PendingLaunch>) -> Option<cli::Launch> {
    pending.0.lock().unwrap().take()
}

/// Brings the window forward and, if there's a launch, parks it and tells the window.
fn deliver(app: &AppHandle, launch: Option<cli::Launch>) {
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.unminimize();
        let _ = window.show();
        let _ = window.set_focus();
    }
    if let Some(launch) = launch {
        *app.state::<PendingLaunch>().0.lock().unwrap() = Some(launch);
        let _ = app.emit("launch", ());
    }
}

pub fn run(launch: Option<cli::Launch>) {
    tauri::Builder::default()
        // A second `lumen` or `lumen open …` hands its arguments to this one and exits.
        .plugin(tauri_plugin_single_instance::init(
            |app, argv, _cwd| match cli::parse(argv.get(1..).unwrap_or_default()) {
                Ok(cli::Command::Window(launch)) => deliver(app, launch),
                _ => deliver(app, None),
            },
        ))
        .invoke_handler(tauri::generate_handler![
            get_theme,
            key_status,
            set_key,
            clear_key,
            get_settings,
            read_attachment,
            pick_attachments,
            read_picked,
            set_settings,
            list_models,
            ask,
            cancel,
            get_stats,
            list_conversations,
            search_history,
            load_conversation,
            delete_conversation,
            rename_conversation,
            take_launch
        ])
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_dialog::init())
        .manage(Picked::default())
        .manage(Turns::default())
        .manage(turn::PriceCache::default())
        .manage(PendingLaunch(Mutex::new(launch)))
        .setup(|app| {
            // The database is opened here, not while the builder is built: that runs in
            // every process, including a second `lumen` that single-instance exits. Its
            // recovery would flip a turn the real window is still streaming to stopped.
            let db = match store::open(&store::path()) {
                Ok(conn) => {
                    if let Err(err) = store::recover_streaming(&conn) {
                        eprintln!("lumen: couldn't tidy up unfinished turns: {err}");
                    }
                    Some(conn)
                }
                Err(err) => {
                    eprintln!(
                        "lumen: no history or usage stats, couldn't open the database: {err}"
                    );
                    None
                }
            };
            app.manage(Db(Mutex::new(db)));
            let handle = app.handle().clone();
            match theme::watch::watch(theme::watch::kitty_conf_path(), move |vars| {
                let _ = handle.emit("theme", vars);
            }) {
                Ok(watcher) => {
                    app.manage(theme::watch::ThemeWatcher::new(watcher));
                }
                Err(err) => eprintln!("lumen: not watching kitty colours: {err}"),
            }
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running Lumen");
}
