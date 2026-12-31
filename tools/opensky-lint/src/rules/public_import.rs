//! `public_import`: the `public` of an import does not match the public code of its file.

use crate::file::{Access, Part, SwiftFile};
use crate::hash::{HashMap, HashSet};
use crate::index::{Index, Place};
use crate::rules::Finding;
use crate::tree::Tree;
use std::collections::{BTreeMap, BTreeSet};

/// An import whose `public` does not match the public code of its file.
pub struct Visibility<'a> {
    pub line: u32,
    pub module: &'a str,
    /// The type public code names, or none when no public code needs the module.
    pub because: Option<&'a str>,
}

pub fn check(tree: &Tree<'static>) -> Vec<Finding> {
    let mut findings = Vec::new();
    for file in &tree.changed {
        for problem in mismatches(&tree.index, file) {
            let module = problem.module;
            let text = problem.because.map_or_else(
                || format!("no public code uses {module}, so it likely needs 'import {module}'"),
                |name| {
                    format!("public code uses {name}, so it likely needs 'public import {module}'")
                },
            );
            findings.push(Finding {
                path: file.path,
                line: problem.line,
                rule: "public_import",
                text,
            });
        }
    }
    findings
}

/// Public signatures and `public import` must match: each names what the other needs.
pub fn mismatches<'a>(index: &Index<'a>, file: &SwiftFile<'a>) -> Vec<Visibility<'a>> {
    let mut problems = Vec::new();
    let mut done: HashSet<(&str, bool)> = HashSet::default();
    let mut used: HashSet<&str> = HashSet::default();
    let mut needed: BTreeMap<&str, (u32, &str)> = BTreeMap::new();
    let imports: HashMap<&str, bool> =
        file.imports.iter().fold(HashMap::default(), |mut all, import| {
            *all.entry(import.module).or_default() |= import.public;
            all
        });
    for signature in &file.signatures {
        if !signature.public && !matches!(signature.part, Part::Layout | Part::Conformance) {
            continue;
        }
        let conforms = signature.part == Part::Conformance;
        for value in &signature.values {
            used.extend(index.homes.get(value).into_iter().flatten());
        }
        let own = |name: &str| {
            index
                .types
                .get(name)
                .into_iter()
                .flatten()
                .filter(|place| place.module() == file.module)
                .map(|place| place.access)
                .max()
        };
        let own_parents = signature.names.iter().filter(|_| conforms).map(|name| own(name));
        let conforms_inside = conforms
            && own_parents
                .clone()
                .all(|access| access.is_some_and(|access| access < Access::Public));
        let hidden = !signature.public
            || conforms_inside
            || signature.owner.and_then(own).is_some_and(|access| access < Access::Public);
        let aliased = signature.names.iter().filter_map(|name| index.aliases.get(name));
        for target in aliased.flatten() {
            used.extend(index.homes.get(target).into_iter().flatten());
        }
        for name in signature.names.iter().chain(&signature.owner).copied() {
            let Some(homes) = index.homes.get(name) else {
                continue;
            };
            let is_type = name.starts_with(|c: char| c.is_ascii_uppercase());
            if !is_type || !done.insert((name, hidden)) {
                continue;
            }
            used.extend(homes.iter().copied());
            if hidden {
                continue;
            }
            let places = || index.types.get(name).into_iter().flatten();
            if places().any(|place| place.module() == file.module) {
                continue;
            }
            let modules: BTreeSet<&str> = places()
                .filter(|place| place.access == Access::Public && place.owner.is_none())
                .map(Place::module)
                .filter(|module| imports.contains_key(module))
                .collect();
            if let (1, Some(module)) = (modules.len(), modules.first())
                && !imports[module]
            {
                needed.entry(module).or_insert((signature.line, name));
            }
        }
    }
    for (module, (line, name)) in needed {
        problems.push(Visibility { line, module, because: Some(name) });
    }
    for import in &file.imports {
        let module = import.module;
        if import.public
            && !file.opaque_public
            && !used.contains(module)
            && index.declaring.contains(module)
        {
            problems.push(Visibility { line: import.line, module, because: None });
        }
    }
    problems
}
