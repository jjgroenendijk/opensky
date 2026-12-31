//! The `check` command: finds the changes, runs the rules, and prints the warnings.

use crate::cli::{Check, Scope};
use crate::file::SwiftFile;
use crate::git::{self, Changes};
use crate::rules::{Finding, RULES};
use crate::tree::{Tree, read_tree};
use std::time::Instant;

/// Prints the time since the last step to standard error, when asked.
struct Clock {
    last: Instant,
    speaks: bool,
}

impl Clock {
    fn step(&mut self, name: &str) {
        if self.speaks {
            eprintln!("[INFO] {name}: {:.1} ms", self.last.elapsed().as_secs_f64() * 1000.0);
        }
        self.last = Instant::now();
    }
}

/// Returns the exit code.
pub fn run(asked: &Check) -> Result<i32, String> {
    let mut clock = Clock { last: Instant::now(), speaks: asked.timings };
    git::enter_root()?;
    // Git and the reading run side by side. Without a change, nobody waits for the tree.
    let files = std::thread::spawn(read_tree);
    let mut changes = changes(&asked.scope)?;
    clock.step("ask git for the changes");
    if asked.scope != Scope::All && changes.files.is_empty() && changes.removed.is_empty() {
        println!("[ OK ] opensky-lint: no changed Swift file");
        return Ok(0);
    }
    let files = files.join().expect("a worker panicked");
    if asked.scope == Scope::All {
        changes.files.extend(files.iter().map(|file| file.path));
    }
    clock.step("read the tree");
    if let Scope::Files(names) = &asked.scope {
        missing_file(files, names)?;
    }
    let tree = Tree::new(files, changes);
    clock.step("index the declarations and follow the types");
    let mut findings: Vec<Finding> = Vec::new();
    for rule in RULES {
        if asked.rules.is_empty() || asked.rules.iter().any(|name| name == rule.name) {
            findings.extend((rule.check)(&tree));
            clock.step(rule.name);
        }
    }
    findings.sort_by(|a, b| (a.path, a.line, a.rule).cmp(&(b.path, b.line, b.rule)));
    for Finding { path, line, rule, text } in &findings {
        println!("[WARNING] {path}:{line}: {text} ({rule})");
    }
    let checked = tree.changed.len();
    if findings.is_empty() {
        println!("[ OK ] opensky-lint: {checked} files");
        return Ok(0);
    }
    println!(
        "[INFO] opensky-lint: {} warnings in {checked} files; fix the real ones together, before a build",
        findings.len()
    );
    Ok(i32::from(asked.strict))
}

fn changes(scope: &Scope) -> Result<Changes, String> {
    let mut changes = Changes::default();
    match scope {
        Scope::Since(base) => return git::changes(base),
        Scope::Files(names) => {
            changes.files.extend(names.iter().map(|name| &*name.clone().leak()));
        }
        Scope::Stdin => {
            let list = std::io::read_to_string(std::io::stdin());
            let list = list.map_err(|error| format!("standard input: {error}"))?;
            changes.files.extend(list.leak().lines());
        }
        Scope::All => {}
    }
    Ok(changes)
}

fn missing_file(files: &[SwiftFile<'_>], names: &[String]) -> Result<(), String> {
    let known = |name: &String| files.iter().any(|file| file.path == name.as_str());
    names
        .iter()
        .find(|name| !known(name))
        .map_or(Ok(()), |name| Err(format!("{name} is no Swift file in src/Sources or src/Tests")))
}
