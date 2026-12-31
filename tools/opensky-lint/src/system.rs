//! Learns from the tree which system module a name needs. The sources of `Foundation` are not
//! ours to index, but each file that uses `Data` and compiles imports it.

use crate::file::SwiftFile;
use crate::hash::{HashMap, HashSet};
use crate::index::Index;
use crate::parallel::each_in_parallel;
use crate::resolve::Use;
use crate::rules::missing_import::{Missing, Proof};
use std::collections::BTreeSet;

/// System modules that bring no other module along. A file that imports any other one, such as
/// `AppKit`, can see more than it names, so it is no evidence against a module.
const PLAIN: &[&str] = &[
    "Foundation",
    "Testing",
    "simd",
    "Synchronization",
    "ArgumentParser",
    "HeapModule",
    "DequeModule",
];
/// The highest chance that all users of a name import a module they do not need.
const CHANCE: f64 = 1e-4;
/// One file in this many may use the name without the module, for another reason.
const ODD: u32 = 200;
/// Fewer users than this can share a rare module by accident.
const USERS: u32 = 12;
/// How many files may use a member of ours by name without seeing it.
const STRAY: u32 = 1;

/// A name, and the first label when it is a call with one.
pub type Name<'a> = (&'a str, &'a str);

fn names<'a>(file: &SwiftFile<'a>) -> impl Iterator<Item = (Name<'a>, u32)> {
    let words = file.types.iter().chain(&file.members).chain(&file.calls);
    let words = words.map(|(name, line)| ((*name, ""), *line));
    words.chain(file.labelled.iter().map(|(name, line)| (*name, *line)))
}

/// Our own C module. No system module brings it along.
fn is_ours_in_c(module: &str) -> bool {
    module.starts_with("OpenSky")
}

fn system<'a>(file: &SwiftFile<'a>, index: &Index<'a>) -> Vec<&'a str> {
    let modules = file.imports.iter().map(|import| import.module);
    modules.filter(|module| !index.declaring.contains(module)).collect()
}

/// Whether the file can see a declaration of our own with this name.
fn is_ours<'a>(
    index: &Index<'a>,
    file: &SwiftFile<'a>,
    imports: &HashSet<&str>,
    (name, label): Name<'_>,
) -> bool {
    let sees = |module: &str| module == file.module || imports.contains(module);
    if label.is_empty() {
        return index.homes.get(name).is_some_and(|homes| homes.iter().any(|home| sees(home)));
    }
    // `init` belongs to the type, so the type decides for it.
    let places = index.named.get(name).into_iter().flatten();
    places.filter(|place| sees(place.module())).any(|place| {
        place.is_type || place.parameters.iter().any(|parameter| parameter.label == label)
    })
}

/// How many files use a name, in all and without a module that sees more, and with each module.
#[derive(Default)]
struct Users<'a> {
    every: u32,
    plain: u32,
    with: HashMap<&'a str, (u32, u32)>,
}

/// The counts over some of the files.
#[derive(Default)]
struct Census<'a> {
    users: HashMap<Name<'a>, Users<'a>>,
    vouched: HashMap<&'a str, u32>,
    base: HashMap<&'a str, u32>,
}

impl<'a> Census<'a> {
    fn count(&mut self, index: &Index<'a>, file: &SwiftFile<'a>, asked: &HashSet<Name<'a>>) {
        let modules = system(file, index);
        for module in &modules {
            *self.base.entry(module).or_default() += 1;
        }
        let imports: HashSet<&str> = file.imports.iter().map(|import| import.module).collect();
        let plain = modules.iter().all(|module| PLAIN.contains(module));
        for (name, _) in names(file) {
            // The type of a property need not stand in the file that uses its members.
            let is_type = name.1.is_empty() && file.types.contains_key(name.0);
            if !is_type && !asked.contains(&name) {
                continue;
            }
            if is_ours(index, file, &imports, name) {
                let own = || index.homes.get(name.0).is_some_and(|all| all.contains(file.module));
                if name.1.is_empty() && file.members.contains_key(name.0) && !own() {
                    *self.vouched.entry(name.0).or_default() += 1;
                }
                continue;
            }
            let users = self.users.entry(name).or_default();
            users.every += 1;
            users.plain += u32::from(plain);
            for module in &modules {
                let (all, in_plain) = users.with.entry(module).or_default();
                *all += 1;
                *in_plain += u32::from(plain);
            }
        }
    }

    fn add(&mut self, other: Self) {
        for (name, users) in other.users {
            let sum = self.users.entry(name).or_default();
            sum.every += users.every;
            sum.plain += users.plain;
            for (module, (all, in_plain)) in users.with {
                let with = sum.with.entry(module).or_default();
                *with = (with.0 + all, with.1 + in_plain);
            }
        }
        for (name, count) in other.vouched {
            *self.vouched.entry(name).or_default() += count;
        }
        for (name, count) in other.base {
            *self.base.entry(name).or_default() += count;
        }
    }
}

/// The system module each name needs, and how many files vouch for each member of our own.
/// The `sound` files compile, so they are the evidence. Only the names in the `asked` files
/// count, because no other name is ever looked up.
pub fn learn<'a>(
    sound: &[&'a SwiftFile<'a>],
    asked: &[&'a SwiftFile<'a>],
    index: &Index<'a>,
) -> (HashMap<Name<'a>, &'a str>, HashMap<&'a str, u32>) {
    let asked: HashSet<Name<'_>> =
        asked.iter().flat_map(|file| names(file)).map(|(name, _)| name).collect();
    let parts: Vec<&[&SwiftFile<'_>]> = sound.chunks(sound.len() / 16 + 1).collect();
    let counted = each_in_parallel(&parts, |part| {
        let mut census = Census::default();
        for file in *part {
            census.count(index, file, &asked);
        }
        census
    });
    let mut census = Census::default();
    for part in counted {
        census.add(part);
    }
    let total = f64::from(u32::try_from(sound.len()).unwrap_or(u32::MAX));
    let mut learned = HashMap::default();
    // Too many files that use the member and cannot see ours: it is mostly something else.
    let vouched = census.vouched.into_iter().filter(|(name, _)| {
        census.users.get(&(*name, "")).is_none_or(|users| users.every <= STRAY)
    });
    let vouched = vouched.collect();
    for (name, users) in census.users {
        let mut sure = users.with.into_iter().filter(|(module, (count, in_plain))| {
            let share = f64::from(census.base[module]) / total;
            let against =
                if is_ours_in_c(module) { users.every - count } else { users.plain - in_plain };
            // Every test imports `Testing`, needed or not.
            *module != "Testing"
                && *count >= USERS
                && against * ODD <= *count
                && share.powf(f64::from(*count)) < CHANCE
        });
        if let (Some((module, _)), None) = (sure.next(), sure.next()) {
            learned.insert(name, module);
        }
    }
    (learned, vouched)
}

/// Whether the file imports a system module that brings others along.
pub fn sees_more<'a>(index: &Index<'a>, file: &SwiftFile<'a>) -> bool {
    system(file, index).iter().any(|module| !PLAIN.contains(module))
}

pub fn missing<'a>(
    index: &Index<'a>,
    file: &SwiftFile<'a>,
    without: Option<&str>,
) -> Vec<Missing<'a>> {
    let mut modules = system(file, index);
    modules.retain(|module| Some(*module) != without);
    let sees_more = sees_more(index, file);
    let imports: HashSet<&str> = file.imports.iter().map(|import| import.module).collect();
    names(file)
        .filter_map(|(name, line)| {
            let module = *index.system.get(&name)?;
            let hidden = !sees_more || is_ours_in_c(module);
            (hidden && !modules.contains(&module) && !is_ours(index, file, &imports, name)).then(
                || Missing {
                    line,
                    proof: Proof::System(name.0, name.1),
                    modules: BTreeSet::from([module]),
                },
            )
        })
        .collect()
}

/// What `Sequence` and `Collection` give to every type; the standard library needs no import.
const STANDARD: &[&str] = &[
    "map",
    "filter",
    "reduce",
    "contains",
    "first",
    "last",
    "isEmpty",
    "sorted",
    "min",
    "max",
    "forEach",
    "allSatisfy",
    "prefix",
    "suffix",
    "dropFirst",
    "dropLast",
    "enumerated",
    "reversed",
    "elementsEqual",
    "starts",
    "compactMap",
    "flatMap",
    "split",
    "indices",
    "lazy",
    "joined",
    "firstIndex",
    "lastIndex",
    "description",
    "hash",
    "rawValue",
    "self",
    "init",
    "none",
    "some",
    "popFirst",
    "popLast",
    "removeFirst",
    "removeLast",
    "distance",
    "formIndex",
    "hashValue",
];

/// The module of a system type whose member the file uses, when the file does not import it.
pub fn owner<'a>(
    index: &Index<'a>,
    file: &SwiftFile<'a>,
    found: &Use<'a>,
    without: Option<&str>,
) -> Option<&'a str> {
    let module = *index.system.get(&(found.owner, ""))?;
    let imported = file.imports.iter().any(|i| i.module == module && Some(module) != without);
    let known = index.types.contains_key(found.owner) || STANDARD.contains(&found.name);
    (!imported && !known && !sees_more(index, file)).then_some(module)
}
