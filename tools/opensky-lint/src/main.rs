//! `OpenSky`'s own linter: fast checks that `SwiftFormat` and `SwiftLint` cannot do. It changes no
//! file. `docs/opensky/tools/opensky-lint.md` explains the rules and how to add one.

mod check;
mod cli;
mod declarations;
mod expression;
mod family;
mod file;
mod git;
mod hash;
mod index;
mod lexer;
mod parallel;
mod patterns;
mod replay;
mod resolve;
mod rules;
mod system;
#[cfg(test)]
mod tests;
mod tree;
mod types;

use cli::Command;
use rules::RULES;

fn run(arguments: &[String]) -> Result<i32, String> {
    match cli::parse(arguments)? {
        Command::Check(asked) => return check::run(&asked),
        Command::Replay(list) => return replay::run(&list),
        Command::Rules(name) => print_rules(name.as_deref()),
        Command::Help(topic) => println!("{}", cli::help(topic)),
        Command::Version => println!("opensky-lint {}", env!("CARGO_PKG_VERSION")),
    }
    Ok(0)
}

fn print_rules(name: Option<&str>) {
    for rule in RULES {
        if name.is_none() {
            println!("{:<16} {}", rule.name, rule.summary);
        } else if name == Some(rule.name) {
            println!("{}: {}\n\n{}", rule.name, rule.summary, rule.explanation);
        }
    }
}

fn main() {
    let arguments: Vec<String> = std::env::args().skip(1).collect();
    let code = run(&arguments).unwrap_or_else(|error| {
        eprintln!("[ERROR] {error}\n[INFO] 'opensky-lint --help' shows how to use it");
        2
    });
    std::process::exit(code);
}
