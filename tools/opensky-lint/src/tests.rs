//! Small trees with one planted mistake each.

use crate::file::{self, SwiftFile};
use crate::index::Index;
use crate::rules::missing_import::{missing, statement};
use crate::rules::public_import::mismatches;

const BODY: &str = "public struct Body {\n    public var phase: Phase = .idle\n    public var near: [Body] = []\n}\n";
const PHASE: &str = "public enum Phase { case idle, lost }\n";
const PORTS: &str = "import Bodies\nimport Phases\n";

/// The modules `code` misses, in a module that depends on `Bodies` and `Phases`.
fn found(code: &str) -> Vec<String> {
    let tree = tree(code);
    let index = Index::new(tree);
    let mut modules: Vec<String> = missing(&index, &tree[0], None)
        .iter()
        .flat_map(|item| item.modules.iter().map(ToString::to_string))
        .collect();
    modules.sort();
    modules.dedup();
    modules
}

fn tree(code: &str) -> &'static [SwiftFile<'static>] {
    let body: &'static str = format!("public import Phases\n{BODY}").leak();
    let code: &'static str = code.to_owned().leak();
    vec![
        file::read("src/Sources/Game/Probe.swift", "Game", code),
        file::read("src/Sources/Game/Ports.swift", "Game", PORTS),
        file::read("src/Sources/Bodies/Body.swift", "Bodies", body),
        file::read("src/Sources/Phases/Phase.swift", "Phases", PHASE),
    ]
    .leak()
}

fn warnings(code: &str) -> Vec<(String, bool)> {
    let tree = tree(code);
    let index = Index::new(tree);
    mismatches(&index, &tree[0])
        .into_iter()
        .map(|found| (found.module.into(), found.because.is_some()))
        .collect()
}

#[test]
fn a_type_name_needs_its_module() {
    assert_eq!(found("func f(_ body: Body) {}"), ["Bodies"]);
}

#[test]
fn a_case_needs_the_module_of_the_property_type() {
    for code in [
        "func f(_ body: Body) -> Bool { body.phase == .lost }",
        "func f(_ body: Body) { var body = body; body.phase = .lost }",
        "func f(_ body: Body) { switch body.phase { case .lost: break\n default: break } }",
        "func f(_ body: Body?) { if case .lost = body?.phase {} }",
        "func f(_ body: Body) { for other in body.near where other.phase == .lost {} }",
        "func f(_ body: Body) -> Bool { body.near.contains { $0.phase == .lost } }",
        "func f(_ body: Body) { guard let first = body.near.first else { return }\n _ = first.phase == .lost }",
        "struct S { private let body = Body()\n func f() -> Bool { body.phase == .lost } }",
        "func f(_ body: Body) -> String { \"\\(body.phase == .lost)\" }",
    ] {
        assert_eq!(found(&format!("import Bodies\n{code}")), ["Phases"], "{code}");
        assert!(found(&format!("import Bodies\nimport Phases\n{code}")).is_empty(), "{code}");
    }
}

#[test]
fn text_comments_and_own_types_need_nothing() {
    assert_eq!(found("// Body\nlet text = \"Body Phase\" /* Body */"), Vec::<String>::new());
    assert_eq!(
        found("struct Body { struct Phase {} }\nfunc f(_ body: Body) {}"),
        Vec::<String>::new()
    );
}

#[test]
fn a_local_hides_a_property() {
    let code = "import Bodies\nstruct S { let body: Body\n func f() { let body = make()\n _ = body.phase == .lost } }";
    assert_eq!(found(code), Vec::<String>::new());
}

#[test]
fn public_must_match_the_public_code() {
    assert_eq!(
        warnings("import Bodies\npublic func f(_ body: Body) {}"),
        [("Bodies".into(), true)]
    );
    assert_eq!(
        warnings("public import Bodies\npublic func f() { _ = Body() }"),
        [("Bodies".into(), false)]
    );
    // The compiler counts a stored property of a struct at any access.
    assert_eq!(
        warnings("public import Bodies\nstruct S { private let body: Body }"),
        Vec::<(String, bool)>::new()
    );
    assert_eq!(
        warnings("public import Bodies\npublic func f(_ body: Body) {}"),
        Vec::<(String, bool)>::new()
    );
}

#[test]
fn the_proposed_import_is_public_when_public_code_needs_it() {
    let tree = tree("public func f(_ body: Body) {}");
    assert_eq!(statement(&Index::new(tree), &tree[0], "Bodies"), "public import Bodies");
}
