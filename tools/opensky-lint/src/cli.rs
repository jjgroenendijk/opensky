//! The command line: what it accepts, and the help for each command.

use crate::rules::RULES;

#[derive(Debug, PartialEq, Eq)]
pub enum Command {
    Check(Check),
    Rules(Option<String>),
    Replay(String),
    Help(Option<Topic>),
    Version,
}

/// Which files `check` reads, and how it answers.
#[derive(Debug, PartialEq, Eq, Default)]
pub struct Check {
    pub scope: Scope,
    pub rules: Vec<String>,
    pub strict: bool,
    pub timings: bool,
}

#[derive(Debug, PartialEq, Eq)]
pub enum Scope {
    /// What the branch changed since it left this commit.
    Since(String),
    Files(Vec<String>),
    Stdin,
    All,
}

impl Default for Scope {
    fn default() -> Self {
        Self::Since("origin/main".into())
    }
}

#[derive(Debug, PartialEq, Eq, Clone, Copy)]
pub enum Topic {
    Check,
    Rules,
    Replay,
    Help,
}

const MAIN: &str = "\
OpenSky's own linter: fast warnings about mistakes that would fail a build.
It changes no file.

Usage: opensky-lint [COMMAND] [OPTIONS]

Commands:
  check    Warn about mistakes in the changed Swift files (the default)
  rules    List the rules, or explain one
  replay   Measure the import rules on a tree that compiles
  help     Show the help for a command

Options:
  -h, --help      Show this help, or the help for a command
  -V, --version   Show the version

Run 'opensky-lint help COMMAND' for the options of a command.";

const CHECK: &str = "\
Warn about mistakes in the changed Swift files.

Usage: opensky-lint check [OPTIONS] [FILE]...

Without a FILE, it checks what the branch changed since it left origin/main, and the
files that git does not track yet. It always reads the whole tree to know the types.

Arguments:
  [FILE]...           Check only these files, by their path from the root of the checkout

Options:
      --base COMMIT   Compare with this commit instead of origin/main
      --all           Check every file
      --stdin         Read the paths to check from standard input, one per line
  -r, --rule RULE     Run only this rule; give it again for more rules
      --strict        Exit with 1 when there is a warning
      --timings       Print how long each step took
  -h, --help          Show this help

Exit codes: 0 done, 1 a warning with --strict, 2 the command could not run

Examples:
  opensky-lint check
  opensky-lint check --rule member --rule conformance
  opensky-lint check --base HEAD --strict";

const RULES_HELP: &str = "\
List the rules, or explain one.

Usage: opensky-lint rules [RULE]

Arguments:
  [RULE]       Explain this rule

Options:
  -h, --help   Show this help";

const REPLAY: &str = "\
Measure the import rules on a tree that compiles.

Usage: opensky-lint replay LIST

It takes each import in LIST away in turn, and prints which ones the rules find and how
many files get a false finding.

Arguments:
  LIST         A file with one 'PATH MODULE' line for each import the compiler needs,
               as tools/lint-index/needed-imports.py prints it

Options:
  -h, --help   Show this help";

const HELP: &str = "\
Show the help for a command.

Usage: opensky-lint help [COMMAND]";

pub const fn help(topic: Option<Topic>) -> &'static str {
    match topic {
        None => MAIN,
        Some(Topic::Check) => CHECK,
        Some(Topic::Rules) => RULES_HELP,
        Some(Topic::Replay) => REPLAY,
        Some(Topic::Help) => HELP,
    }
}

fn topic(name: &str) -> Result<Topic, String> {
    match name {
        "check" => Ok(Topic::Check),
        "rules" => Ok(Topic::Rules),
        "replay" => Ok(Topic::Replay),
        "help" => Ok(Topic::Help),
        _ => Err(format!(
            "there is no command '{name}'; the commands are check, rules, replay, help"
        )),
    }
}

/// Reads the arguments after the program name. The error says what to change.
pub fn parse(arguments: &[String]) -> Result<Command, String> {
    let words: Vec<&str> = arguments.iter().map(String::as_str).collect();
    match words.split_first() {
        None => Ok(Command::Check(Check::default())),
        Some((&("-h" | "--help"), _)) => Ok(Command::Help(None)),
        Some((&("-V" | "--version"), _)) => Ok(Command::Version),
        // `opensky-lint --strict` means `opensky-lint check --strict`.
        Some((first, _)) if first.starts_with('-') => check(&words),
        Some((name, rest)) => {
            let topic = topic(name)?;
            if topic != Topic::Help && rest.iter().any(|word| matches!(*word, "-h" | "--help")) {
                return Ok(Command::Help(Some(topic)));
            }
            command(topic, rest)
        }
    }
}

fn command(kind: Topic, rest: &[&str]) -> Result<Command, String> {
    if kind == Topic::Check {
        return check(rest);
    }
    if let Some(option) = rest.iter().find(|word| word.starts_with('-') && !is_help(word)) {
        return Err(format!("unknown option '{option}'"));
    }
    match (kind, rest) {
        (Topic::Rules, []) => Ok(Command::Rules(None)),
        (Topic::Rules, [name]) => Ok(Command::Rules(Some(rule(name)?))),
        (Topic::Replay, [list]) => Ok(Command::Replay((*list).to_owned())),
        (Topic::Replay, []) => Err("replay needs a LIST".into()),
        (Topic::Help, []) => Ok(Command::Help(None)),
        (Topic::Help, [name]) if is_help(name) => Ok(Command::Help(Some(Topic::Help))),
        (Topic::Help, [name]) => Ok(Command::Help(Some(topic(name)?))),
        (_, [.., last]) => Err(format!("unexpected argument '{last}'")),
        (Topic::Check, []) => check(rest),
    }
}

fn is_help(word: &str) -> bool {
    matches!(word, "-h" | "--help")
}

fn rule(name: &str) -> Result<String, String> {
    if RULES.iter().any(|rule| rule.name == name) {
        return Ok(name.to_owned());
    }
    let names: Vec<&str> = RULES.iter().map(|rule| rule.name).collect();
    Err(format!("there is no rule '{name}'; the rules are {}", names.join(", ")))
}

fn check(words: &[&str]) -> Result<Command, String> {
    let mut asked = Check::default();
    let mut scopes = Vec::new();
    let mut files = Vec::new();
    let mut words = words.iter();
    while let Some(word) = words.next() {
        // `--base=HEAD` and `--base HEAD` mean the same.
        let (name, inline) = match word.split_once('=') {
            Some((name, value)) if name.starts_with("--") => (name, Some(value)),
            _ => (*word, None),
        };
        let mut value = || {
            let value = inline.or_else(|| words.next().copied());
            value.filter(|value| !value.is_empty()).ok_or_else(|| format!("{name} needs a value"))
        };
        match name {
            "--base" => scopes.push(Scope::Since(value()?.to_owned())),
            "-r" | "--rule" => asked.rules.push(rule(value()?)?),
            _ if inline.is_some() => return Err(format!("unknown option '{word}'")),
            "--all" => scopes.push(Scope::All),
            "--stdin" => scopes.push(Scope::Stdin),
            "--strict" => asked.strict = true,
            "--timings" => asked.timings = true,
            "--" => files.extend(words.by_ref().map(|file| (*file).to_owned())),
            _ if name.starts_with('-') => return Err(format!("unknown option '{word}'")),
            _ => files.push(name.to_owned()),
        }
    }
    if !files.is_empty() {
        scopes.push(Scope::Files(files));
    }
    if scopes.len() > 1 {
        return Err("give only one of FILE, --base, --all, and --stdin".into());
    }
    asked.scope = scopes.pop().unwrap_or_default();
    Ok(Command::Check(asked))
}
