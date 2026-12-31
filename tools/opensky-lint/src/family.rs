//! Everything a type gets its members from: itself, its parents, and their extensions. A rule
//! may say that a member does not exist only when the whole family is known.

use crate::file::{Access, SwiftFile, What};
use crate::index::{Index, Place};
use crate::types::Type;

const OPTION_SET: &[&str] = &[
    "rawValue",
    "RawValue",
    "Element",
    "contains",
    "formIntersection",
    "formSymmetricDifference",
    "formUnion",
    "insert",
    "intersection",
    "isDisjoint",
    "isEmpty",
    "isStrictSubset",
    "isStrictSuperset",
    "isSubset",
    "isSuperset",
    "remove",
    "subtract",
    "subtracting",
    "symmetricDifference",
    "union",
    "update",
];

/// The members that some system protocols and raw types give. Another system type can give
/// members we do not know.
const SYSTEM: &[(&str, &[&str])] = &[
    ("Sendable", &[]),
    ("SendableMetatype", &[]),
    ("Copyable", &[]),
    ("Escapable", &[]),
    ("BitwiseCopyable", &[]),
    ("AnyObject", &[]),
    ("Never", &[]),
    ("CustomDebugStringConvertible", &["debugDescription"]),
    (
        "LocalizedError",
        &["localizedDescription", "errorDescription", "failureReason", "recoverySuggestion"],
    ),
    ("ExpressibleByStringLiteral", &[]),
    ("ExpressibleByIntegerLiteral", &[]),
    ("ExpressibleByArrayLiteral", &[]),
    ("ExpressibleByNilLiteral", &[]),
    ("ExpressibleByBooleanLiteral", &[]),
    ("ExpressibleByDictionaryLiteral", &[]),
    ("ExpressibleByFloatLiteral", &[]),
    ("ExpressibleByStringInterpolation", &[]),
    ("OptionSet", OPTION_SET),
    ("Equatable", &[]),
    ("Comparable", &[]),
    ("Hashable", &["hashValue", "hash"]),
    ("Error", &["localizedDescription"]),
    ("CaseIterable", &["allCases", "AllCases"]),
    ("CustomStringConvertible", &["description"]),
    ("RawRepresentable", &["rawValue", "RawValue"]),
    ("Codable", &["encode"]),
    ("Encodable", &["encode"]),
    ("Decodable", &[]),
    ("Identifiable", &["id", "ID"]),
    ("String", &["rawValue", "RawValue"]),
    ("Int", &["rawValue", "RawValue"]),
    ("Int32", &["rawValue", "RawValue"]),
    ("UInt", &["rawValue", "RawValue"]),
    ("UInt8", &["rawValue", "RawValue"]),
    ("UInt16", &["rawValue", "RawValue"]),
    ("UInt32", &["rawValue", "RawValue"]),
    ("UInt64", &["rawValue", "RawValue"]),
];

/// System types whose name we also gave to a nested type.
const SHADOWED: &[&str] = &[
    "Color", "Context", "Data", "Date", "Duration", "Element", "Error", "Event", "Font", "Image",
    "Index", "Key", "Process", "Range", "Result", "Set", "Task", "Text", "Value", "View",
];

/// What every type or optional has.
const ALWAYS: &[&str] = &[
    "self",
    "Type",
    "Protocol",
    "init",
    "none",
    "some",
    "map",
    "flatMap",
    "take",
    "unsafelyUnwrapped",
];

/// A type with everything it gets members from.
pub struct Family<'a> {
    pub names: Vec<&'a str>,
    /// Some system parents, by their place in the list above.
    system: Vec<&'static str>,
    /// Every member it can have is in the tree.
    pub is_known: bool,
}

impl Family<'_> {
    pub fn has_system(&self, names: &[&str]) -> bool {
        self.system.iter().any(|name| names.contains(name))
    }

    fn gives(&self, member: &str) -> bool {
        ALWAYS.contains(&member)
            || SYSTEM
                .iter()
                .any(|(name, members)| self.system.contains(name) && members.contains(&member))
    }
}

/// What is wrong with the use of a member.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Fault {
    /// No declaration of it is in the tree.
    Unknown,
    /// The nearest declaration has this access.
    Hidden(Access),
    /// The file may read it, and not change it.
    ReadOnly,
}

impl<'a> Index<'a> {
    pub fn family(&self, name: &'a str) -> Family<'a> {
        let mut family = Family { names: Vec::new(), system: Vec::new(), is_known: true };
        let mut queue = vec![name];
        while let Some(next) = queue.pop() {
            if family.names.contains(&next) {
                continue;
            }
            if self.is_mostly_system(next) || self.type_places(next).next().is_none() {
                match SYSTEM.iter().find(|(known, _)| *known == next) {
                    Some((known, _)) => family.system.push(known),
                    None => family.is_known = false,
                }
                continue;
            }
            family.names.push(next);
            queue.extend(self.parents_of(next));
            // An associated type of the same name has what its protocols give.
            queue.extend(self.constraints_of(next));
            for place in self.type_places(next).filter(|place| place.what == What::Alias) {
                match &place.item.result {
                    Some(Type::Named(target)) if self.type_places(target).next().is_some() => {
                        queue.push(target);
                    }
                    // `Loader & Saver` stands with the parents.
                    _ => {
                        let mut parents = place.file.parents.iter();
                        family.is_known &= parents.any(|(name, _)| *name == next);
                    }
                }
            }
            // `extension Alias` adds to the type behind it.
            queue.extend(self.extended_aliases.get(next).into_iter().flatten().copied());
        }
        family
    }

    /// Whether only nested types of ours share the name of a common system type. A file that
    /// writes `Result` means the one of Swift, and our index does not know where it stands.
    fn is_mostly_system(&self, name: &str) -> bool {
        SHADOWED.contains(&name) && self.type_places(name).all(|place| place.owner.is_some())
    }

    /// Every type of this name, private ones too.
    pub fn type_places(&self, name: &str) -> impl Iterator<Item = &Place<'a>> {
        self.named.get(name).into_iter().flatten().filter(|place| place.is_type)
    }

    /// Whether code in the file may use a declaration with this access.
    pub fn may_use(&self, file: &SwiftFile<'a>, place: &Place<'a>, access: Access) -> bool {
        if std::ptr::eq(place.file, file) || access == Access::Public {
            return true;
        }
        // The app is no part of the package, but this check cannot tell which files are.
        if access == Access::Package {
            return true;
        }
        if access == Access::Hidden {
            return false;
        }
        // A module that is not imported yet is for `missing_import` to report.
        let module = place.module();
        let import = file.imports.iter().filter(|import| import.module == module);
        module == file.module
            || import.clone().any(|import| import.testable)
            || import.count() == 0 && self.testable.contains(&(file.module, module))
    }

    /// Why the file cannot use this member of a type, if that is certain.
    pub fn fault(&self, file: &SwiftFile<'a>, owner: &'a str, name: &str) -> Option<Fault> {
        // The name can also mean an associated type, or a type of a module not imported here.
        if self.is_generic(owner) || !self.sees_type(file, owner) {
            return None;
        }
        let family = self.family(owner);
        let mut nearest = None;
        for place in family.names.iter().filter_map(|owner| self.places(owner, name)).flatten() {
            if self.may_use(file, place, place.access) {
                return None;
            }
            nearest = nearest.max(Some(place.access));
        }
        if !family.is_known || family.gives(name) {
            return None;
        }
        Some(nearest.map_or(Fault::Unknown, Fault::Hidden))
    }

    /// Whether every property of this name in the family can only be read here.
    pub fn is_read_only(&self, file: &SwiftFile<'a>, owner: &'a str, name: &str) -> bool {
        let family = self.family(owner);
        let mut places =
            family.names.iter().filter_map(|owner| self.places(owner, name)).flatten().peekable();
        places.peek().is_some()
            && places.all(|place| {
                place.setter < place.access
                    && self.may_use(file, place, place.access)
                    && !self.may_use(file, place, place.setter)
            })
    }

    /// Whether the file cannot call any initializer of a type from another module.
    pub fn hides_init(&self, file: &SwiftFile<'a>, owner: &'a str) -> bool {
        let mut types = self.type_places(owner);
        let (Some(place), None) = (types.next(), types.next()) else {
            return false;
        };
        if place.what != What::Holder
            || self.is_port_name(owner)
            || !self.sees_type(file, owner)
            || self.may_use(file, place, Access::Internal)
        {
            return false;
        }
        let family = self.family(owner);
        // Without a public one, the compiler still makes one for a decoder.
        family.is_known
            && !family.has_system(&["Decodable", "Codable", "RawRepresentable", "OptionSet"])
            && !family
                .names
                .iter()
                .filter_map(|owner| self.places(owner, "init"))
                .flatten()
                .any(|place| self.may_use(file, place, place.access))
    }

    fn sees_type(&self, file: &SwiftFile<'a>, name: &str) -> bool {
        self.type_places(name).any(|place| {
            std::ptr::eq(place.file, file)
                || place.access > Access::Hidden
                    && (place.module() == file.module
                        || file.imports.iter().any(|import| import.module == place.module()))
        })
    }
}
