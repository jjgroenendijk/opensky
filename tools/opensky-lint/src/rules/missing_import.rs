//! `missing_import`: a file uses a member or a type of a module it does not import.

use crate::declarations::STRING_LITERAL;
use crate::file::{Access, Import, SwiftFile};
use crate::hash::{HashMap, HashSet};
use crate::index::{Index, Place, View};
use crate::resolve::{Resolver, Use};
use crate::rules::{Finding, public_import};
use crate::system;
use crate::{Tree, lexer, parallel};
use std::collections::{BTreeMap, BTreeSet};

/// How many files must use a member of an unknown type, with the import, before it counts.
const VOUCHERS: u32 = 3;

/// The use that proves an import is missing: a name, or a member of a known type.
#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub enum Proof<'a> {
    /// A type the file names.
    Name(&'a str),
    /// A member of a type.
    Member(&'a str, &'a str),
    /// A member of an unknown type, or a function, by its name alone.
    Loose(&'a str),
    /// A name, with the first label of a call, that the files with one system module share.
    System(&'a str, &'a str),
}

impl Proof<'_> {
    /// Whether the file can have the same proof, by its lists of names.
    fn may_be_in(&self, file: &SwiftFile<'_>) -> bool {
        match self {
            Proof::Name(name) => file.types.contains_key(name),
            // A subscript or an initializer has no name after a dot.
            Proof::Member(owner, name) => {
                let is_word = !matches!(*name, "init" | "subscript" | STRING_LITERAL);
                file.members.contains_key(if is_word { name } else { owner })
                    || !is_word && file.types.contains_key(owner)
            }
            Proof::Loose(name) => file.members.contains_key(name) || file.calls.contains_key(name),
            // What the tree taught already counts the files without the import.
            Proof::System(..) => false,
        }
    }
}

impl std::fmt::Display for Proof<'_> {
    fn fmt(&self, out: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Proof::Name(name) | Proof::Loose(name) | Proof::System(name, "") => {
                write!(out, "{name}")
            }
            Proof::System(name, label) => write!(out, "{name}({label}:)"),
            Proof::Member(owner, name) => write!(out, "{owner}.{name}"),
        }
    }
}

#[derive(Debug)]
pub struct Missing<'a> {
    pub line: u32,
    pub proof: Proof<'a>,
    /// The modules that declare it; importing one of them is the fix.
    pub modules: BTreeSet<&'a str>,
}

pub fn check(tree: &Tree<'static>) -> Vec<Finding> {
    // A run over the whole tree has no other files to tell a proof from noise.
    if tree.rest.is_empty() {
        return Vec::new();
    }
    let index = &tree.index;
    let found = parallel(&tree.changed, |file| missing(index, file, None));
    // The other files compile, so a use one of them has without the import proves nothing.
    let proofs: HashSet<Proof<'_>> = found.iter().flatten().map(|item| item.proof).collect();
    let quiet = parallel(&tree.rest, |file| {
        // Most files hold none of the names, and a look in their name lists is much cheaper.
        if proofs.iter().any(|proof| proof.may_be_in(file)) {
            missing(index, file, None)
        } else {
            Vec::new()
        }
    });
    let noise: HashSet<Proof<'_>> = quiet.into_iter().flatten().map(|item| item.proof).collect();
    let mut findings = Vec::new();
    for (file, found) in tree.changed.iter().zip(found) {
        for (module, (line, proof)) in wanted(found, &noise) {
            let import = statement(index, file, module);
            let mut text = format!("{proof} needs '{import}'");
            if !index.is_dependency(file.module, module) {
                let hint = "; check src/Package.swift, as no other file here imports it from ";
                text.push_str(hint);
                text.push_str(file.module);
            }
            findings.push(Finding { path: file.path, line, rule: "missing_import", text });
        }
    }
    findings
}

/// What the file uses and does not import, as if it did not import `without`.
pub fn missing<'a>(
    index: &Index<'a>,
    file: &'a SwiftFile<'a>,
    without: Option<&str>,
) -> Vec<Missing<'a>> {
    let tokens = lexer::tokens(file.source);
    let imports = file.imports.iter().map(|import| import.module);
    let view = View {
        module: file.module,
        imports: imports.filter(|module| Some(*module) != without).collect(),
    };
    let uses = Resolver::uses(&tokens, index, view);
    unseen(index, file, &uses, without)
}

/// The missing imports of one file, by module, with the use that proves each.
fn wanted<'a>(
    found: Vec<Missing<'a>>,
    noise: &HashSet<Proof<'_>>,
) -> BTreeMap<&'a str, (u32, Proof<'a>)> {
    let mut modules: BTreeMap<&str, (u32, Proof<'_>)> = BTreeMap::new();
    for item in found {
        // Several modules that declare the same member leave the choice to the reader.
        let (1, Some(module)) = (item.modules.len(), item.modules.first()) else {
            continue;
        };
        // The learned names already allow for the odd file without the import.
        if noise.contains(&item.proof) && !matches!(item.proof, Proof::System(..)) {
            continue;
        }
        let first = modules.entry(*module).or_insert((item.line, item.proof));
        if item.line < first.0 {
            *first = (item.line, item.proof);
        }
    }
    modules
}

fn unseen<'a>(
    index: &Index<'a>,
    file: &'a SwiftFile<'a>,
    uses: &HashMap<Use<'a>, u32>,
    without: Option<&str>,
) -> Vec<Missing<'a>> {
    let imports: HashMap<&str, bool> = file
        .imports
        .iter()
        .filter(|import| Some(import.module) != without)
        .map(|import| (import.module, import.testable))
        .collect();
    let Some(reach) = index.reach.get(file.module) else {
        return Vec::new();
    };
    // None: a visible module declares it, or no reachable one does.
    let judge = |places: &mut dyn Iterator<Item = &Place<'a>>| -> Option<BTreeSet<&'a str>> {
        let mut modules = BTreeSet::new();
        for place in places {
            if place.module == file.module {
                return None;
            }
            if place.access == Access::Hidden {
                continue;
            }
            let public = place.access == Access::Public;
            let testable = index.testable.contains(&(file.module, place.module));
            match imports.get(place.module) {
                Some(testable) if public || *testable => return None,
                None if reach.contains(place.module) && (public || testable) => {
                    modules.insert(place.module);
                }
                _ => {}
            }
        }
        (!modules.is_empty()).then_some(modules)
    };
    let mut found = Vec::new();
    for (name, line) in &file.types {
        if index.is_associated(file, name) {
            continue;
        }
        // A bare nested name belongs to a type around it, so it proves nothing.
        let nested =
            index.types.get(name).is_some_and(|places| places.iter().any(|p| p.owner.is_some()));
        let places = index.types.get(name).into_iter().flatten();
        if let Some(modules) = judge(&mut places.filter(|_| !nested)) {
            found.push(Missing { line: *line, proof: Proof::Name(name), modules });
        }
    }
    for (found_use, line) in uses {
        // Two types share the name, and the near one is meant.
        if index.own_types.contains(&(file.module, found_use.owner)) {
            continue;
        }
        let places = index.places(found_use.owner, found_use.name);
        if places.is_none()
            && let Some(module) = system::owner(index, file, found_use, without)
        {
            let proof = Proof::System(found_use.owner, "");
            found.push(Missing { line: *line, proof, modules: BTreeSet::from([module]) });
        }
        if let Some(modules) = judge(&mut places.into_iter().flatten()) {
            let proof = Proof::Member(found_use.owner, found_use.name);
            found.push(Missing { line: *line, proof, modules });
        }
    }
    let known: HashSet<&str> = uses.keys().map(|found_use| found_use.name).collect();
    // A system module we cannot read, such as `AppKit`, may declare the same member.
    let members = file.members.iter().filter(|_| !system::sees_more(index, file));
    for (name, line) in members {
        if known.contains(name)
            || file.labels.contains(name)
            || index.vouched.get(name).is_none_or(|files| *files < VOUCHERS)
        {
            continue;
        }
        let places = index.named.get(name).into_iter().flatten();
        if let Some(modules) = judge(&mut places.filter(|place| !place.is_type))
            .filter(|m| m.iter().all(|m| index.is_dependency(file.module, m)))
        {
            found.push(Missing { line: *line, proof: Proof::Loose(name), modules });
        }
    }
    for (name, line) in &file.calls {
        let places = index.named.get(name).into_iter().flatten();
        // A property or a local before a `{` is no call.
        let is_function =
            |place: &&Place<'_>| place.owner.is_none() && !place.parameters.is_empty();
        let own = index.named.get(name).into_iter().flatten().any(|p| p.module == file.module);
        if let Some(modules) = judge(&mut places.filter(is_function)).filter(|_| !own) {
            found.push(Missing { line: *line, proof: Proof::Loose(name), modules });
        }
    }
    found.extend(system::missing(index, file, without));
    found
}

/// `import X`, `public import X`, or `@testable import X`, by what the file needs.
pub fn statement<'a>(index: &Index<'a>, file: &SwiftFile<'a>, module: &'a str) -> String {
    let mut imports: Vec<Import<'_>> = file.imports.clone();
    imports.push(Import { module, public: false, testable: false, line: 0 });
    let with = SwiftFile {
        imports,
        signatures: file.signatures.clone(),
        module: file.module,
        ..SwiftFile::default()
    };
    let public = public_import::mismatches(index, &with)
        .iter()
        .any(|found| found.module == module && found.because.is_some());
    let testable = file.path.starts_with("src/Tests/") && index.is_testable(file.module, module);
    match (testable, public) {
        (true, true) => format!("@testable public import {module}"),
        (true, false) => format!("@testable import {module}"),
        (false, true) => format!("public import {module}"),
        (false, false) => format!("import {module}"),
    }
}
