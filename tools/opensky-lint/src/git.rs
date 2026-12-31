//! Asks git what the branch changed.

use crate::hash::{HashMap, HashSet};
use std::process::Command;

/// The changed files, and the names whose declaration is gone or has another access.
#[derive(Default, Debug)]
pub struct Changes {
    pub files: HashSet<&'static str>,
    pub removed: HashSet<&'static str>,
}

const KEYWORDS: &[&str] =
    &["var", "let", "func", "case", "struct", "class", "enum", "actor", "protocol", "typealias"];

fn git(arguments: &[&str]) -> Result<&'static str, String> {
    let output = Command::new("git")
        .args(["-c", "core.quotePath=false"])
        .args(arguments)
        .output()
        .map_err(|error| format!("git does not start: {error}"))?;
    if output.status.success() {
        Ok(String::from_utf8_lossy(&output.stdout).into_owned().leak())
    } else {
        Err(String::from_utf8_lossy(&output.stderr).trim().to_owned())
    }
}

/// Goes to the root of the checkout around the current folder, because every path starts
/// there. A linked worktree has a `.git` file.
pub fn enter_root() -> Result<(), String> {
    let here = std::env::current_dir().map_err(|error| format!("the current folder: {error}"))?;
    let root = here.ancestors().find(|folder| folder.join(".git").exists());
    let root = root.ok_or_else(|| format!("{} is in no git checkout", here.display()))?;
    std::env::set_current_dir(root).map_err(|error| format!("{}: {error}", root.display()))
}

/// The changes since the branch left `base`, with the files that git does not track yet.
pub fn changes(base: &str) -> Result<Changes, String> {
    let paths = ["--", "src/Sources/*.swift", "src/Tests/*.swift"];
    let mut diff = vec!["diff", "-U0", "--no-color", "--no-ext-diff", "--no-renames"];
    diff.extend(["--src-prefix=a/", "--dst-prefix=b/", "--merge-base", base]);
    diff.extend(paths);
    let mut new = vec!["ls-files", "--others", "--exclude-standard"];
    new.extend(paths);
    let (diff, new) = std::thread::scope(|scope| {
        let new = scope.spawn(|| git(&new));
        (git(&diff), new.join().expect("a worker panicked"))
    });
    let mut changes = read(diff?);
    changes.files.extend(new?.lines());
    Ok(changes)
}

/// Reads a diff without context lines.
pub fn read(diff: &'static str) -> Changes {
    let mut changes = Changes::default();
    // A line that starts with `--` in Swift text looks like a header, so count the hunks.
    let (mut old, mut new) = (0, 0);
    let mut gone: HashMap<&str, &str> = HashMap::default();
    let mut kept: HashSet<(&str, &str)> = HashSet::default();
    for line in diff.lines() {
        if old > 0 && line.starts_with('-') {
            old -= 1;
            gone.extend(declared(&line[1..]));
        } else if new > 0 && line.starts_with('+') {
            new -= 1;
            kept.extend(declared(&line[1..]));
        } else if let Some(hunk) = line.strip_prefix("@@ -") {
            let mut parts = hunk.split(' ');
            old = count(parts.next());
            new = count(parts.next());
        } else if line.starts_with("diff ") {
            changes.close(&mut gone, &mut kept);
        } else if let Some(path) = line.strip_prefix("+++ b/") {
            changes.files.insert(path.trim_end_matches('\t'));
        }
    }
    changes.close(&mut gone, &mut kept);
    changes
}

impl Changes {
    fn close(
        &mut self,
        gone: &mut HashMap<&'static str, &'static str>,
        kept: &mut HashSet<(&'static str, &'static str)>,
    ) {
        let removed = gone.drain().filter(|declaration| !kept.contains(declaration));
        self.removed.extend(removed.map(|(name, _)| name));
        kept.clear();
    }
}

/// The lines of one side of a hunk: `12,3` holds 3, and `12` holds 1.
fn count(range: Option<&str>) -> usize {
    let range = range.unwrap_or_default();
    range.split_once(',').map_or(1, |(_, count)| count.parse().unwrap_or(0))
}

/// The member a line declares, with its access.
fn declared(line: &'static str) -> Option<(&'static str, &'static str)> {
    let mut words = line.split(|c: char| !(c.is_alphanumeric() || c == '_'));
    let mut access = "";
    while let Some(word) = words.next() {
        if matches!(word, "public" | "open" | "package" | "private" | "fileprivate") {
            access = word;
        } else if KEYWORDS.contains(&word) {
            return words
                .find(|word| !word.is_empty() && !KEYWORDS.contains(word))
                .map(|name| (name, access));
        }
    }
    None
}
