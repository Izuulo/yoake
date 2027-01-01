// Prevents an extra console window on Windows in release builds.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use lumen_lib::cli;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match cli::parse(&args) {
        Ok(cli::Command::Ask {
            question,
            conversation,
        }) => std::process::exit(cli::ask(question, conversation)),
        Ok(cli::Command::Window(launch)) => lumen_lib::run(launch),
        Err(message) => {
            eprintln!("{message}\n\n{}", cli::USAGE);
            std::process::exit(2);
        }
    }
}
