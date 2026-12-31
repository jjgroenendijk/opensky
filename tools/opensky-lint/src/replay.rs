//! Measures the import rules on a tree that compiles: which real errors it would have caught, and
//! how many files get a false finding.

use crate::hash::{HashMap, HashSet};
use crate::index::Index;
use crate::rules::missing_import::{Proof, missing};
use crate::rules::public_import;
use crate::{parallel, read_tree};

const FOLDS: usize = 20;

/// Each line of the list is a file and the module a compiler error said it missed.
pub fn run(list: &str) -> i32 {
    let list = match std::fs::read_to_string(list) {
        Ok(list) => list,
        Err(error) => {
            eprintln!("[ERROR] {list}: {error}");
            return 2;
        }
    };
    let files = read_tree();
    let all: Vec<_> = files.iter().collect();
    let index = Index::new(files, &all, &all);
    let found = parallel(files, |file| missing(&index, file, None));
    // A branch changes some files and the rest prove what is noise. So a finding is false
    // when no file outside of its own fold has the same one.
    let mut folds: HashMap<Proof<'_>, HashSet<usize>> = HashMap::default();
    for (at, items) in found.iter().enumerate() {
        for item in items {
            folds.entry(item.proof).or_default().insert(at % FOLDS);
        }
    }
    let is_new = |proof: &Proof<'_>| {
        matches!(proof, Proof::System(..)) || folds.get(proof).is_none_or(|folds| folds.len() == 1)
    };
    let mut noisy = HashSet::default();
    for (file, items) in files.iter().zip(&found) {
        for item in items.iter().filter(|item| item.modules.len() == 1 && is_new(&item.proof)) {
            println!("[INFO] false: {} {}:{} {:?}", item.proof, file.path, item.line, item.modules);
            noisy.insert(file.path);
        }
    }
    let noisy = noisy.len();
    let by_path: HashMap<&str, _> = files.iter().map(|file| (file.path, file)).collect();
    let real: Vec<_> = list
        .lines()
        .filter_map(|line| {
            let (path, module) = line.split_once(' ')?;
            let file = *by_path.get(path)?;
            let imports = file.imports.iter().any(|import| import.module == module);
            imports.then_some((line, file, module))
        })
        .collect();
    let missed = parallel(&real, |(line, file, module)| {
        let items = missing(&index, file, Some(module));
        let near: Vec<_> = items.iter().filter(|item| item.modules.contains(module)).collect();
        let vetoed =
            |proof: &Proof<'_>| !matches!(proof, Proof::System(..)) && folds.contains_key(proof);
        if near.iter().any(|item| item.modules.len() == 1 && !vetoed(&item.proof)) {
            return None;
        }
        // What it saw and could not use: another file has it too, or several modules do.
        let why: Vec<String> = near
            .iter()
            .map(|item| {
                let reason = if vetoed(&item.proof) { "vetoed" } else { "ambiguous" };
                format!("{} {reason}", item.proof)
            })
            .collect();
        Some(format!("{line}: {}", why.join(", ")))
    });
    let missed: Vec<String> = missed.into_iter().flatten().collect();
    for line in &missed {
        println!("[INFO] not caught: {line}");
    }
    let (caught, total) = (real.len() - missed.len(), real.len());
    let visibility: usize =
        files.iter().map(|file| public_import::mismatches(&index, file).len()).sum();
    println!("[INFO] caught {caught} of {total} missing imports");
    println!(
        "[INFO] false findings in {noisy} of {} files, and {visibility} false public warnings",
        files.len()
    );
    0
}
