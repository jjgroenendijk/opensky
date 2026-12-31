//! One file per rule. A rule reads the shared `Tree` and returns findings; it reads no file
//! itself, so one more rule costs little time.

pub mod conformance;
pub mod member;
pub mod missing_import;
pub mod public_import;
pub mod public_type;

use crate::tree::Tree;

pub struct Finding {
    pub path: &'static str,
    pub line: u32,
    pub rule: &'static str,
    pub text: String,
}

pub struct Rule {
    pub name: &'static str,
    pub summary: &'static str,
    pub explanation: &'static str,
    pub check: fn(&Tree<'static>) -> Vec<Finding>,
}

/// Every rule that runs. A new rule is a file in this folder and an entry here.
pub const RULES: &[Rule] = &[
    Rule {
        name: "missing_import",
        summary: "a file uses a module that it does not import",
        explanation: "\
Every file must import the module of each type and member it uses. The warning names the
use and the import to add, with 'public' or '@testable' when the file needs it.

    [WARNING] Probe.swift:4: Phase.lost needs 'import OpenSkyBodies' (missing_import)",
        check: missing_import::check,
    },
    Rule {
        name: "public_import",
        summary: "'public import' does not match the public code of the file",
        explanation: "\
A public signature that names a type of another module needs 'public import'. A 'public
import' that no public code needs is an error too.",
        check: public_import::check,
    },
    Rule {
        name: "member",
        summary: "a type has no such member, or the file may not use it",
        explanation: "\
Reports 'body.phse' when no declaration in the tree gives the type that member. Also
reports a private member of another file, an internal member or initializer of another
module, and a change to a 'private(set)' property. Files the branch did not touch are
checked for the members that the branch removed.

It says nothing when a part of the type comes from outside the tree, such as AppKit.",
        check: member::check,
    },
    Rule {
        name: "conformance",
        summary: "a type lacks something that its protocol asks for",
        explanation: "\
Compares each protocol with the types that adopt it, by name and by parameter labels. It
also reports a type that cannot be Equatable or Hashable, because it holds a value that
is not. The warning stands at the type.",
        check: conformance::check,
    },
    Rule {
        name: "public_type",
        summary: "a public declaration names a type that is not public",
        explanation: "\
A public function, property, or case can only name public types. Make the type public, or
the declaration internal.",
        check: public_type::check,
    },
];
