//! `OpenSky`'s own linter: fast checks that `SwiftFormat` and `SwiftLint` cannot do. It changes no
//! file. `docs/opensky/tools/opensky-lint.md` explains the rules and how to add one.

mod declarations;
mod file;
mod hash;
mod index;
mod lexer;
mod patterns;
mod replay;
mod resolve;
mod rules;
mod system;
#[cfg(test)]
mod tests;
mod types;

use file::SwiftFile;
use hash::HashSet;
use index::Index;
use rules::{Finding, RULES};
use std::path::Path;
use std::sync::atomic::{AtomicUsize, Ordering};

const USAGE: &str = "usage: opensky-lint < LIST   LIST holds the path of one changed file per line
       opensky-lint --replay LIST   LIST holds one 'FILE MODULE' line per real error";

fn walk(folder: &Path, paths: &mut Vec<String>) {
    for entry in std::fs::read_dir(folder).into_iter().flatten().flatten() {
        let path = entry.path();
        if path.is_dir() {
            walk(&path, paths);
        } else if path.extension().is_some_and(|extension| extension == "swift") {
            paths.push(path.to_string_lossy().into_owned());
        }
    }
}

/// Runs `work` on every item, on all cores, and keeps the order. A thread takes the next few
/// items when it is done, so a slow core does not hold up the rest.
fn parallel<'t, T: Sync, R: Send>(items: &'t [T], work: impl Fn(&'t T) -> R + Sync) -> Vec<R> {
    in_steps::<32, T, R>(items, work)
}

/// The same for a few large items.
fn each_in_parallel<'t, T: Sync, R: Send>(
    items: &'t [T],
    work: impl Fn(&'t T) -> R + Sync,
) -> Vec<R> {
    in_steps::<1, T, R>(items, work)
}

fn in_steps<'t, const STEP: usize, T: Sync, R: Send>(
    items: &'t [T],
    work: impl Fn(&'t T) -> R + Sync,
) -> Vec<R> {
    let threads = std::thread::available_parallelism().map_or(4, usize::from);
    let (next, work) = (AtomicUsize::new(0), &work);
    let run = || {
        let mut done = Vec::new();
        loop {
            let start = next.fetch_add(STEP, Ordering::Relaxed);
            let Some(some) = items.get(start..items.len().min(start + STEP)) else {
                return done;
            };
            if some.is_empty() {
                return done;
            }
            done.push((start, some.iter().map(work).collect::<Vec<_>>()));
        }
    };
    let mut parts: Vec<(usize, Vec<R>)> = Vec::new();
    std::thread::scope(|scope| {
        let mut running = Vec::with_capacity(threads);
        running.resize_with(threads, || scope.spawn(run));
        for thread in running {
            parts.extend(thread.join().expect("a worker panicked"));
        }
    });
    parts.sort_unstable_by_key(|(start, _)| *start);
    parts.into_iter().flat_map(|(_, part)| part).collect()
}

/// The module of a file is its folder below `src/Sources` or `src/Tests`.
/// The sources live as long as the process, so everything read from them borrows.
fn read_tree() -> &'static [SwiftFile<'static>] {
    let mut paths = Vec::new();
    walk(Path::new("src/Sources"), &mut paths);
    walk(Path::new("src/Tests"), &mut paths);
    paths.sort();
    let paths: &'static [String] = paths.leak();
    let read = parallel(paths, |path| {
        let source: &'static str = std::fs::read_to_string(path).ok()?.leak();
        Some(file::read(path, path.split('/').nth(2)?, source))
    });
    read.into_iter().flatten().collect::<Vec<_>>().leak()
}

/// What every rule reads: the files the branch changed, the rest, and the index over both.
pub struct Tree<'a> {
    pub index: Index<'a>,
    pub changed: Vec<&'a SwiftFile<'a>>,
    pub rest: Vec<&'a SwiftFile<'a>>,
}

fn lint(list: &str) {
    let files = read_tree();
    let named: HashSet<&str> = list.lines().collect();
    let (changed, rest): (Vec<_>, Vec<_>) =
        files.iter().partition(|file| named.contains(file.path));
    let tree = Tree { index: Index::new(files, &rest, &changed), changed, rest };
    let mut findings: Vec<Finding> = RULES.iter().flat_map(|rule| rule(&tree)).collect();
    findings.sort_by(|a, b| (a.path, a.line, a.rule).cmp(&(b.path, b.line, b.rule)));
    for Finding { path, line, rule, text } in &findings {
        println!("[WARNING] {path}:{line}: {text} ({rule})");
    }
    match findings.len() {
        0 => println!("[ OK ] opensky-lint: {} files", tree.changed.len()),
        count => println!(
            "[INFO] opensky-lint: {count} warnings in {} files; fix the real ones together, before a build",
            tree.changed.len()
        ),
    }
}

fn main() {
    let arguments: Vec<String> = std::env::args().skip(1).collect();
    let words: Vec<&str> = arguments.iter().map(String::as_str).collect();
    let code = match words[..] {
        ["--replay", list] => replay::run(list),
        [] => match std::io::read_to_string(std::io::stdin()) {
            Ok(list) => {
                lint(&list);
                0
            }
            Err(error) => {
                eprintln!("[ERROR] the list of files: {error}");
                2
            }
        },
        _ => {
            eprintln!("{USAGE}");
            2
        }
    };
    std::process::exit(code);
}
