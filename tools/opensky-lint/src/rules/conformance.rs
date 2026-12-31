//! `conformance`: a type does not have what its protocol asks for.

use crate::family::Family;
use crate::file::{Access, Declaration, SwiftFile, What};
use crate::hash::HashSet;
use crate::index::{Index, Place};
use crate::parallel::parallel;
use crate::rules::Finding;
use crate::tree::Tree;
use crate::types::Type;

pub struct Gap<'a> {
    pub path: &'a str,
    pub line: u32,
    pub text: String,
}

pub fn check(tree: &Tree<'static>) -> Vec<Finding> {
    let gaps = gaps(&tree.index, &tree.changed);
    gaps.into_iter()
        .map(|Gap { path, line, text }| Finding { path, line, rule: "conformance", text })
        .collect()
}

/// The gaps of every type the files touch, and of every type below a protocol they touch.
pub fn gaps<'a>(index: &Index<'a>, changed: &[&'a SwiftFile<'a>]) -> Vec<Gap<'a>> {
    let touched: HashSet<&str> =
        changed.iter().flat_map(|file| file.scopes.iter().copied()).collect();
    let children: Vec<&str> = index.children().collect();
    let found = parallel(&children, |name| {
        let mut types = index.type_places(name);
        // Two types of one name share their members here, so neither can be judged.
        let (Some(place), None) = (types.next(), types.next()) else {
            return Vec::new();
        };
        if !matches!(place.what, What::Holder | What::Enum) {
            return Vec::new();
        }
        let family = index.family(name);
        if !family.is_known || !family.names.iter().any(|name| touched.contains(name)) {
            return Vec::new();
        }
        let mut texts = missing(index, place, &family);
        texts.extend(not_equatable(index, place, &family));
        texts
            .into_iter()
            .map(|text| Gap { path: place.file.path, line: place.line, text })
            .collect()
    });
    found.into_iter().flatten().collect()
}

fn missing(index: &Index<'_>, place: &Place<'_>, family: &Family<'_>) -> Vec<String> {
    let mut texts = Vec::new();
    for protocol in &family.names {
        // Two protocols of one name ask for a mix that no type has.
        if index.type_places(protocol).count() != 1 {
            continue;
        }
        for (name, places) in index.members(protocol) {
            for asked in places.iter().filter(|place| place.required) {
                let given = family.names.iter().filter_map(|owner| index.places(owner, name));
                let mut given = given.flatten().filter(|place| !place.required).peekable();
                // The compiler makes the initializer of a struct that has none.
                if given.peek().is_none() && *name == "init" {
                    continue;
                }
                if !given.any(|place| answers(asked, place)) {
                    texts.push(format!("{} lacks '{}' of {protocol}", place.name, title(asked)));
                }
            }
        }
    }
    texts
}

fn title(asked: &Declaration<'_>) -> String {
    if asked.what != What::Function {
        return asked.name.to_owned();
    }
    let labels = asked.parameters.iter().flat_map(|parameter| [parameter.label, ":"]);
    format!("{}({})", asked.name, labels.collect::<String>())
}

/// Whether a member can stand for what a protocol asks, by its labels.
fn answers(asked: &Declaration<'_>, given: &Declaration<'_>) -> bool {
    if asked.what != What::Function || asked.name == "subscript" {
        return true;
    }
    let labels = asked.parameters.iter().map(|parameter| parameter.label);
    labels.eq(given.parameters.iter().map(|parameter| parameter.label))
}

/// The compiler writes `==` only when each stored value has one.
fn not_equatable(index: &Index<'_>, place: &Place<'_>, family: &Family<'_>) -> Option<String> {
    let wanted = if family.has_system(&["Hashable"]) {
        "Hashable"
    } else if family.has_system(&["Equatable"]) {
        "Equatable"
    } else {
        return None;
    };
    let written = if wanted == "Hashable" { "hash" } else { "==" };
    // `==` can also stand outside of the type.
    let free = index.named.get(written).into_iter().flatten().any(|operator| {
        operator.parameters.iter().any(|p| p.kind == Some(Type::Named(place.name)))
    });
    if free || family.names.iter().any(|owner| index.places(owner, written).is_some()) {
        return None;
    }
    for (name, places) in index.members(place.name) {
        for member in places {
            let value = if member.stored {
                lacking(index, member.file, member.result.as_ref(), wanted)
            } else if member.what == What::Case {
                let mut values = member.parameters.iter();
                values.find_map(|value| lacking(index, member.file, value.kind.as_ref(), wanted))
            } else {
                None
            };
            if let Some(kind) = value {
                return Some(format!(
                    "{} cannot be {wanted}: '{name}' holds {kind}, which is not",
                    place.name
                ));
            }
        }
    }
    None
}

/// The name of the type inside `kind` that is certainly not `wanted`.
fn lacking<'a>(
    index: &Index<'a>,
    user: &SwiftFile<'_>,
    kind: Option<&Type<'a>>,
    wanted: &str,
) -> Option<&'a str> {
    let name = match kind? {
        Type::Named(name) => *name,
        Type::List(inner) | Type::Map(inner) | Type::Maybe(inner) => {
            return lacking(index, user, Some(inner), wanted);
        }
    };
    let mut types = index.type_places(name);
    let (Some(place), None) = (types.next(), types.next()) else {
        return None;
    };
    // A private type elsewhere only shares the name, as with the `Data` of Foundation.
    if place.access == Access::Hidden && !std::ptr::eq(place.file, user) {
        return None;
    }
    let family = index.family(name);
    let simple = place.what == What::Enum
        && !index.members(name).any(|(_, places)| {
            places.iter().any(|p| p.what == What::Case && !p.parameters.is_empty())
        });
    let has = simple
        || !family.is_known
        || family.has_system(&["Hashable"])
        || wanted == "Equatable" && family.has_system(&["Equatable", "Comparable"])
        || index.is_port_name(name)
        || place.what == What::Alias;
    (!has).then_some(name)
}
