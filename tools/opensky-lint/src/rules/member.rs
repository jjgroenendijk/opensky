//! `member`: a file uses a member that its type does not have, or that the file may not use.

use crate::family::Fault;
use crate::file::Access;
use crate::parallel::parallel;
use crate::resolve::Problem;
use crate::rules::Finding;
use crate::tree::{Tree, resolve_file};

pub fn check(tree: &Tree<'static>) -> Vec<Finding> {
    let changed = tree.changed.iter().zip(&tree.resolved);
    let mut findings: Vec<Finding> = changed
        .flat_map(|(file, resolved)| {
            resolved.problems.iter().map(|problem| finding(file.path, problem))
        })
        .collect();
    // A member the branch removed can still have users in files it did not touch.
    let users: Vec<_> = tree
        .rest
        .iter()
        .filter(|file| tree.removed.iter().any(|name| file.members.contains_key(name)))
        .collect();
    let broken = parallel(&users, |file| (file.path, resolve_file(&tree.index, file).problems));
    for (path, problems) in broken {
        let removed = problems.iter().filter(|problem| tree.removed.contains(problem.name));
        findings.extend(removed.map(|problem| finding(path, problem)));
    }
    findings
}

fn finding(path: &'static str, problem: &Problem<'_>) -> Finding {
    let Problem { line, owner, name, fault } = problem;
    let text = match fault {
        Fault::Unknown => format!("{owner} has no member '{name}'"),
        Fault::Hidden(Access::Hidden) => format!("{owner}.{name} is private"),
        Fault::Hidden(_) => format!("{owner}.{name} is internal to its module"),
        Fault::ReadOnly => format!("{owner}.{name} can only be read here, by its 'private(set)'"),
    };
    Finding { path, line: *line, rule: "member", text }
}
