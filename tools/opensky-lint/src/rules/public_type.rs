//! `public_type`: a public declaration names a type of its module that is not public.

use crate::file::{Access, Part, SwiftFile};
use crate::hash::HashSet;
use crate::index::Index;
use crate::rules::Finding;
use crate::tree::Tree;

pub fn check(tree: &Tree<'static>) -> Vec<Finding> {
    // A type that is public no more can still have users in files the branch did not touch.
    let users = tree
        .rest
        .iter()
        .filter(|file| tree.removed.iter().any(|name| file.types.contains_key(name)));
    let old = users.flat_map(|file| {
        let mut found = hidden_types(&tree.index, file);
        found.retain(|(_, name)| tree.removed.contains(name));
        found.into_iter().map(|found| (file.path, found))
    });
    let changed = tree.changed.iter().flat_map(|file| {
        hidden_types(&tree.index, file).into_iter().map(|found| (file.path, found))
    });
    changed
        .chain(old)
        .map(|(path, (line, name))| Finding {
            path,
            line,
            rule: "public_type",
            text: format!("public code uses {name}, which is not public"),
        })
        .collect()
}

pub fn hidden_types<'a>(index: &Index<'a>, file: &SwiftFile<'a>) -> Vec<(u32, &'a str)> {
    let access = |name: &str| {
        let own = index.type_places(name).filter(|place| place.module() == file.module);
        own.map(|place| place.access).max()
    };
    let mut found = Vec::new();
    let mut seen: HashSet<&str> = HashSet::default();
    for signature in &file.signatures {
        // A public type may adopt a hidden protocol, and only its members promise anything.
        if !signature.public || matches!(signature.part, Part::Head | Part::Conformance) {
            continue;
        }
        if signature.owner.and_then(access).is_some_and(|access| access < Access::Public) {
            continue;
        }
        for name in &signature.names {
            let hidden = access(name).is_some_and(|access| access < Access::Public);
            // Another module can have a public type of the same name.
            let elsewhere = || {
                index
                    .type_places(name)
                    .any(|place| place.module() != file.module && place.access == Access::Public)
            };
            if hidden && !index.is_port_name(name) && !elsewhere() && seen.insert(name) {
                found.push((signature.line, *name));
            }
        }
    }
    found
}
