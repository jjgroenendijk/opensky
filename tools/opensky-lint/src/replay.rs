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
    let index = Index::new(files);
    let found = parallel(files, |file| missing(&index, file, None));
    // A branch changes some files and the rest prove what is noise. So a finding is false
    // when no file outside of its own fold has the same one.
    let mut folds: HashMap<Proof<'_>, HashSet<usize>> = HashMap::default();
    for (at, items) in found.iter().enumerate() {
        for item in items {
            folds.entry(item.proof).or_default().insert(at % FOLDS);
        }
    }
    let is_new = |proof: &Proof<'_>| folds.get(proof).is_none_or(|folds| folds.len() == 1);
    let noisy = found
        .iter()
        .filter(|items| items.iter().any(|item| item.modules.len() == 1 && is_new(&item.proof)));
    let noisy = noisy.count();
    let (mut caught, mut total) = (0, 0);
    for line in list.lines() {
        let Some((path, module)) = line.split_once(' ') else {
            continue;
        };
        let Some(file) = files.iter().find(|file| file.path == path) else {
            continue;
        };
        if !file.imports.iter().any(|import| import.module == module) {
            continue;
        }
        total += 1;
        let hit = missing(&index, file, Some(module)).iter().any(|item| {
            item.modules.len() == 1
                && item.modules.contains(module)
                && !folds.contains_key(&item.proof)
        });
        if hit {
            caught += 1;
        } else {
            println!("[INFO] not caught: {line}");
        }
    }
    let visibility: usize =
        files.iter().map(|file| public_import::mismatches(&index, file).len()).sum();
    println!("[INFO] caught {caught} of {total} missing imports");
    println!(
        "[INFO] false findings in {noisy} of {} files, and {visibility} false public warnings",
        files.len()
    );
    0
}
